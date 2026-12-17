# UniFi: обновления, новая точка, настройки контроллера, восстановление

Контроллер — UniFi OS Server в VM 122 (`inventory.yaml`, `services.unifi-controller`):
`https://unifi.home.xionix.xyz/` или `https://10.77.10.22:11443/`, вход в VM — `ssh unifi`.
Точки — `devices.ap1`…`ap4`. При остановленном контроллере Wi-Fi продолжает работать.

С домашнего адреса серверы загрузок Ubiquiti отвечают `451` (`inventory.yaml`,
`services.unifi-controller.geo_block`). Кнопки Update в контроллере поэтому не работают: ни
у точек, ни у приложения Network. Обновляем файлами, скачанными на ПК через домашний прокси
в NordVPN (`proxy-nord.home.xionix.xyz:3128`, `runbooks/wireproxy.md`). Оба способа проверены
на деле; автообновление в контроллере выключено.

Все команды — в терминале основного ПК (10.77.10.50), блоки вставляются целиком.

## Где брать версию, ссылку и контрольную сумму

Официальный список прошивок отвечает напрямую, без прокси:

```
curl --noproxy '*' -s 'https://fw-update.ubnt.com/api/firmware-latest?filter=eq~~channel~~release&limit=999' -o /tmp/fw.json
python3 - <<'EOF'
import json
want = {('unifi-firmware', 'UAPA693'),             # прошивка U7 Lite
        ('unifi', 'uos-deb13-amd64'),              # Network для UniFi OS Server
        ('unifi-matter-controller', 'uos-deb13-amd64'),
        ('temurin-25-jre', 'uos-deb13-amd64'),
        ('adoptium-ca-certificates', 'uos-deb13-amd64'),
        ('unifi-os-server', 'linux-x64')}          # установщик UniFi OS Server
for f in json.load(open('/tmp/fw.json'))['_embedded']['firmware']:
    if (f['product'], f['platform']) in want:
        print(f['product'], f['version'], f['sha256_checksum'], f['_links']['data']['href'], sep='\n  ')
EOF
```

Файл скачивается через прокси и сверяется с суммой из списка:

```
mkdir -p ~/homenet-fw && cd ~/homenet-fw
curl -x http://proxy-nord.home.xionix.xyz:3128 -fL -o <имя файла> <ссылка>
echo "<sha256>  <имя файла>" | sha256sum -c -
```

Временный HTTP-сервер на ПК — с него файл забирают точка и контейнер контроллера:

```
(cd ~/homenet-fw && nohup python3 -m http.server 8011 --bind 10.77.10.50 >/dev/null 2>&1 &)
```

После работы: `pkill -f 'http.server 8011'; rm -rf ~/homenet-fw`.

## Прошивка точки

Версия в панели точки уже та, что в списке, — обновлять нечего. Точки обновляются по одной.

1. Скачать файл прошивки (`unifi-firmware`, платформа `UAPA693`) и поднять HTTP-сервер.
   Проверка: `curl --noproxy '*' -sI http://10.77.10.50:8011/<имя файла> | head -1` —
   `HTTP/1.0 200 OK`.
2. В контроллере: UniFi Devices → точка → Settings → Manage → Custom Update — вставить
   `http://10.77.10.50:8011/<имя файла>` и подтвердить. Около пяти минут кабель точки не
   трогать; точка вернётся в Online с новой версией. (Поле может называться Custom Upgrade —
   название в Network 11 не проверено.)
3. Запасные пути, если поле не сработало (из статьи Ubiquiti «Advanced Updating Techniques»;
   не проверено). Логин и пароль — UniFi Devices → Device Updates and Settings →
   Device SSH Settings; у заводской точки — `ui`/`ui`.
   - `ssh <логин>@<адрес точки>`, в ней `upgrade http://10.77.10.50:8011/<имя файла>`;
   - либо `scp -O <файл> <логин>@<адрес точки>:/tmp/fwupdate.bin`, затем в ней
     `syswrapper.sh upgrade2 &`.
4. Точка не вернулась за пятнадцать минут — не отключать её, показать Claude вывод
   `ssh rb5009 '/interface/ethernet/poe/monitor ether2,ether3,ether4,ether5 once; /ip/dhcp-server/lease/print where comment~"^ap"'`.
   Запасного входа у точки нет; прерванное обновление лечится режимом восстановления —
   зажатый Reset при подаче питания и загрузка того же файла по TFTP (не проверено).
5. Новую версию — в `inventory.yaml` (`devices.<точка>.firmware`): сказать Claude.

## Новая точка

Точки одинаковые: имя и адрес получает та, что включена в порт (`inventory.yaml`,
`devices.ap1`…`ap4`):

| Порт роутера | Имя | Адрес |
|---|---|---|
| `rb5009/ether2` | `ap1` | 10.77.10.11 |
| `rb5009/ether3` | `ap2` | 10.77.10.12 |
| `rb5009/ether4` | `ap3` | 10.77.10.13 |
| `rb5009/ether5` | `ap4` | 10.77.10.14 |

Порты уже настроены (MAIN без тега, IOT с тегом, PoE), сети Wi-Fi принятая точка раздаёт
сама. До начала: точка новая либо сброшена кнопкой Reset; патч-корд четырёхпарный; файл
прошивки скачан («Где брать версию, ссылку и контрольную сумму»).

1. Включить точку в её порт и подождать две минуты: загрузится и засветится ровным белым.
2. Закрепить адрес — до приёмки. Блок берёт MAC точки из таблицы bridge на порту, заменяет
   динамическую аренду закреплённой и перезапускает питание порта; точки с арендой и пустые
   порты пропускает, поэтому годится для любого числа новых точек сразу:

```
bash -s <<'EOF'
for a in ether2:ap1:10.77.10.11 ether3:ap2:10.77.10.12 ether4:ap3:10.77.10.13 ether5:ap4:10.77.10.14; do
  IFS=: read -r port name ip <<<"$a"
  have=$(ssh -n rb5009 ":put [:len [/ip/dhcp-server/lease/find where comment=$name]]" | tr -d '\r')
  [ "$have" = 0 ] || { echo "$name: аренда уже есть — пропущено"; continue; }
  mac=$(ssh -n rb5009 ":foreach h in=[/interface/bridge/host/find where on-interface=$port and vid=10 and !local] do={:put [/interface/bridge/host/get \$h mac-address]}" | tr -d '\r')
  if ! [[ $mac =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]]; then echo "$port: нужен ровно один MAC, а найдено: '${mac//$'\n'/ }' — пропущено"; continue; fi
  ssh -n rb5009 "/ip/dhcp-server/lease/remove [find server=main dynamic mac-address=$mac]; /ip/dhcp-server/lease/add server=main mac-address=$mac address=$ip comment=$name; /interface/ethernet/poe/power-cycle $port duration=5s"
  echo "$port: $name, MAC $mac -> $ip, питание порта перезапущено"
done
EOF
sleep 150
ssh rb5009 '/ip/dhcp-server/lease/print where comment~"^ap[0-9]"'
ssh rb5009 '/interface/ethernet/monitor ether2,ether3,ether4,ether5 once; /interface/ethernet/poe/monitor ether2,ether3,ether4,ether5 once' | grep -E "name:|status:|rate:|poe-out-(voltage|current|power):"
for i in 11 12 13 14; do ping -c 1 -W 2 10.77.10.$i >/dev/null && echo "10.77.10.$i отвечает" || echo "10.77.10.$i молчит"; done
```

   Проверка:

   - по строке на новую точку: `ether3: ap2, MAC … -> 10.77.10.12, питание порта
     перезапущено`; MAC совпадает с наклейкой на точке. У работающих точек — `аренда уже
     есть — пропущено`, у пустых портов — `нужен ровно один MAC, а найдено: ''`;
   - аренда новой точки — `bound`, без флага `D`;
   - у её порта `status: link-ok`, `rate: 1Gbps`; `poe-out-status: powered-on`, мощность —
     единицы ватт; сумма по портам — в пределах `devices.rb5009.poe_budget`;
   - адрес отвечает.

   Блок применялся с одной точкой и списком из двух портов; со списком из четырёх —
   (не проверено). При загрузке и прошивке точки линк порта несколько раз падает
   и поднимается — норма.

   Если не так:

   - **`найдено: ''` у порта с точкой** — ещё не загрузилась или не запитана: через минуту
     повторить блок целиком. Снова пусто — смотреть
     `ssh rb5009 '/interface/ethernet/poe/monitor ether2,ether3,ether4,ether5 once'`.
   - **MAC-адресов несколько** — в порт включено что-то кроме заводской точки; блок ничего
     не изменил.
   - **`rate: 100Mbps`** — кабель: заменить патч-корд на заведомо четырёхпарный и повторить
     последние три строки блока.
   - **Аренда не `bound` через пять минут** или `power-cycle` выругался — вынуть кабель
     точки из роутера на 10 секунд, через две минуты повторить последние три строки.

3. Принять: в контроллере **UniFi Devices** — точка в списке ждёт приёмки → **Adopt**. До
   пяти минут — статус **Online**, точка светит синим. В панели точки → Settings: имя — по
   адресу (`ap2` у 10.77.10.12 и т. д.). Кнопку **Update** не нажимать: качает с закрытого
   сервера.
   - **Точки нет в списке три минуты** (не встречалось: контроллер находит точки сам) —
     `ssh ui@<адрес точки>` (пароль `ui`; не пустило — `ubnt`/`ubnt`), в ней
     `set-inform http://10.77.10.22:8080/inform`, затем `exit`. Появилась — Adopt; пропала
     после Adopt — `set-inform` ещё раз (не проверено).
   - **Статус застрял на Updating / Update Failed / Adoption Failed дольше десяти минут** —
     прошивка слишком старая для приёмки (нужна 7.0.0 и новее; заводская 7.2.3 не мешала):
     обновить по SSH с заводским входом `ui`/`ui` («Прошивка точки», п. 3), затем принять
     (не проверено).
4. Обновить прошивку — «Прошивка точки».
5. Проверить: точка Online с новой версией; телефон рядом с ней подключается к `GS`.
   Автообновление устройств выключено («Настройки сетей Wi-Fi в контроллере»).
6. Сказать Claude: он снимет выгрузку (новая аренда в `devices/rb5009/export.rsc`) и впишет
   MAC, прошивку, линк и PoE точки в `inventory.yaml`.

Замена точки в том же порту (не проверено): в контроллере у прежней — Settings → Manage →
**Forget** (живая точка при этом сбросится в заводское состояние), аренду прежней удалить —
`ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=<имя точки>]'`, — иначе блок новую
пропустит; дальше с п. 1.

## Network в UniFi OS Server

Пакет `unifi` ставится внутрь контейнера контроллера вместе с зависимостями, которых там нет.
Официально для UniFi OS Server этот путь не описан; для консолей Ubiquiti описывает то же
самое — `.deb` и `apt-get install` в оболочке UniFi OS.

1. ⚠ Снимок VM — единственный откат:
   `ssh pve 'qm snapshot 122 before-network-update'`.
2. Скачать `unifi` нужной версии в `~/homenet-fw/net/` и посмотреть его зависимости:
   `ar p unifi.deb control.tar.gz | tar -xzO | grep -a -m1 -A5 '^Depends'`.
   На 11.1.61 это были `unifi-matter-controller` (= 1.0.3), `temurin-25-jre` (≥ 25.0.5,
   ему нужен `adoptium-ca-certificates`) и `unifi-core` (≥ 6.0.91). `unifi-core` — часть
   UniFi OS Server: если он старше требуемого, сначала обновляется сам UniFi OS Server.
   Остальные зависимости скачать туда же.
3. Поднять HTTP-сервер и проверить без изменений, что набор ставится:

```
uos() { ssh unifi "sudo su -s /bin/bash uosserver -c 'cd ~; podman exec -i \$(podman ps -q | head -n1) bash -s'"; }
uos <<'EOF'
dpkg-query -W -f='${Package} ${Version} (${db:Status-Abbrev})\n' unifi unifi-core 2>&1
mkdir -p /tmp/net && cd /tmp/net || exit 1
for f in <имена файлов через пробел>; do curl -fsS -m 300 -o $f http://10.77.10.50:8011/net/$f || exit 1; done
sha256sum *.deb
apt-get install --simulate --no-remove /tmp/net/*.deb 2>&1 | grep -E "^(Inst|Remv|E:)|Depends:|newest version"
EOF
```

   Суммы сверить со списком. В строках `Inst` должны быть только скачанные пакеты, строк
   `Remv` и `E:` быть не должно. Иначе не ставить.

4. ⚠ Установка (веб-интерфейс пропадёт на несколько минут, Wi-Fi работает; функция `uos` —
   из блока п. 3, в новом терминале определить её заново):

```
uos <<'EOF'
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-remove -o Dpkg::Options::=--force-confold /tmp/net/*.deb 2>&1 | tail -30
dpkg-query -W -f='${Package} ${Version} (${db:Status-Abbrev})\n' unifi
EOF
```

   Флаг `--no-download` не добавлять: с ним `apt` отказывается ставить локальные файлы
   (`Pathname to install is not absolute`).

5. Проверить: в браузере Settings → Updates — новая версия Network, точки Online (первый
   запуск после обновления — до десяти минут). Затем
   `ssh unifi 'sudo systemctl restart uosserver'` и та же проверка ещё раз — версия должна
   пережить перезапуск. Убрать файлы: `uos <<<'rm -rf /tmp/net'`.
6. Всё работает — удалить снимок: `ssh pve 'qm delsnapshot 122 before-network-update'`.
   Не работает (установка оборвалась с ошибкой, Network не открывается через пятнадцать
   минут или после перезапуска версия прежняя) —
   `ssh pve 'qm rollback 122 before-network-update && qm start 122'`.
7. Новую версию — в `inventory.yaml` (`services.unifi-controller.version`): сказать Claude.

## UniFi OS Server

Сам UniFi OS Server после установки не обновлялся. Установщик новой версии — тот же
список, продукт `unifi-os-server`, платформа `linux-x64`; первая установка — «Восстановить
с нуля», шаг 3. Обновление поверх работающего контроллера не проверено: перед ним — снимок VM,
как выше.

## Контроллер: проверить, остановить, запустить

```
ssh unifi 'systemctl is-enabled uosserver; systemctl is-active uosserver; sudo ss -tlnH | grep -E ":(11443|11143|8080) "; sudo ss -ulnH | grep -E ":(10001|3478) "'
for p in 11443 11143; do curl --noproxy '*' -sk -m 5 -o /dev/null -w "$p %{http_code}\n" https://10.77.10.22:$p/; done
```

Норма: `enabled`, `active`; слушаются TCP 11443 (веб) и 8080 (inform), UDP 10001 и 3478;
`11443 200`, `11143 000`.

Без входа видно и состояние консоли: `curl --noproxy '*' -sk -m 5 https://10.77.10.22:11443/api/system` —
имя `homenet`, `cloudConnected`, `remoteAccessEnabled` и `isSsoEnabled` — `false`
(`deviceState` равно `setup` и у рабочего контроллера). Версию Network так не узнать —
только в интерфейсе.

Остановить и запустить (Wi-Fi при остановленном контроллере работает; после запуска точки
снова Online в течение пяти минут):

```
ssh unifi 'sudo systemctl stop uosserver'
ssh unifi 'sudo systemctl start uosserver'
for i in $(seq 60); do curl --noproxy '*' -sk -m 3 -o /dev/null https://10.77.10.22:11443/ && break; sleep 10; done; echo "контроллер отвечает"
```

Если не так:

- **Не поднимается** — подождать пять минут и повторить проверку; затем смотреть
  `ssh unifi 'sudo systemctl status uosserver --no-pager | head -20; sudo journalctl -u uosserver -n 60 --no-pager'`.
- **VM без сети, по SSH не войти** — задать пароль и войти через консоль (нужен гостевой
  агент в VM): `ssh -t pve 'qm guest passwd 122 debian'`, затем `ssh -t pve 'qm terminal 122'`
  (выход — `Ctrl+O`) или консоль VM в веб-интерфейсе Proxmox.
- **По адресу открывается, по имени `unifi` — нет или висит после входа** —
  `runbooks/reverse-proxy.md`.

## Настройки сетей Wi-Fi в контроллере

Что должно стоять — `docs/design.md`, «Wi-Fi», и `inventory.yaml`, `wifi`; здесь — где это
в интерфейсе. Названия — Network 11.1.61; в скобках — прежние, из статей Ubiquiti и дизайна.
Нужно при настройке заново и чтобы сверить, что ничего не уехало. Браузер:
`https://unifi.home.xionix.xyz/` → Network.

### Страна, радио, автообновление

1. **Settings → WiFi**, внизу раздел Channel Plan: **Country/Region** — **Belarus**.
   Остальное на странице не трогать: Default WiFi Speeds — **Conservative** (2,4 ГГц —
   20 МГц, 5 ГГц — 40 МГц), на 2,4 ГГц разрешены каналы 1, 6, 11, DFS выключен, Wireless
   Meshing и UniFi Auto-Link — как стоят.
2. Радио у точек (канал, ширина, мощность) — Auto, не трогать (`inventory.yaml`,
   `wifi.radio`).
3. **Settings → Updates** — в строках UniFi OS Server и Network снять галочку
   **Auto-Update** (по умолчанию — Weekly, понедельник 5:00). Ссылка **Update to …**
   у Network с домашнего адреса даёт ошибку загрузки — «Network в UniFi OS Server».
4. Автообновление устройств — не на этой странице: UniFi Devices → **Device Updates and
   Settings** (внизу слева), выключить (название пункта не проверено).

### Сеть IOT

**Settings → Networks → Create New**: Name — `IOT`; VLAN ID — `20`; галочку **DHCP
Guarding** снять; **Create**.

- Поле Router серое (`Default`) — так и должно быть: без шлюза UniFi сеть всегда Third-party
  Gateway.
- DHCP Guarding по умолчанию включён с адресом 192.168.2.1 — это не наш DHCP-сервер (у IOT
  он 10.77.20.1); с ним клиенты `GS-IoT` могут остаться без адреса (не проверено).
- Сеть `Default` не трогать: к ней привязана `GS`, в MAIN её кладёт порт роутера.
- Надпись «Configurations will not be applied until you set up a gateway or switch» — норма,
  пока не принята ни одна точка.

### Сети `GS` и `GS-IoT`

**Settings → WiFi → Create New**, дважды. В каждой переключить Advanced в **Manual**.

| Раздел | Настройка | `GS` | `GS-IoT` |
|---|---|---|---|
| — | Name | `GS` | `GS-IoT` |
| — | Password | `<GS_PASSWORD>` | `<GS_IOT_PASSWORD>` |
| — | Network | Native Network (она же Default) | IOT |
| — | Broadcasting APs | All | All |
| — | Application | Standard | Standard |
| — | Radio Band | 2.4 GHz и 5 GHz | только 2.4 GHz |
| Roaming Assistance | Fast Roaming (802.11r) | включён | выключен |
| Roaming Assistance | Handoff Suggestions (802.11v) | выключен, как стоит | выключен |
| Hi-Capacity Tuning | Minimum Data Rate | выключен | выключен |
| Hi-Capacity Tuning | Multicast Filtering (Multicast and Broadcast Control) | Off | Off |
| Hi-Capacity Tuning | Multicast to Unicast (Multicast Enhancement) | выключен | выключен |
| Hi-Capacity Tuning | Proxy ARP | выключен | выключен |
| Hi-Capacity Tuning | Multicast Suppression | Off | Off |
| IoT Optimization | Lock 2.4 GHz to Channel 6, Force WiFi 4 Mode, DTIM Interval Lock | выключены | выключены |
| Security | Security Protocol | WPA2/WPA3 | WPA2 |
| Security | PMF | Optional | Disabled |
| Security | Hide WiFi Name, Client Device Isolation | выключены | выключены |
| Security | SAE Anti-clogging, SAE Sync Time | как стоит (5 и 5) | как стоит |
| Behavior Controls | DNS Assistance | Off | Off |
| Behavior Controls | MLO | выключен | выключен |
| Behavior Controls | Band Steering | включён | выключен |
| Behavior Controls | BSS Transition | включён | выключен |
| Behavior Controls | Auto 802.11 DTIM Period | включён, как стоит | включён, как стоит |
| Behavior Controls | UAPSD, MAC Address Filter, RADIUS MAC Authentication, WiFi Speed Limit, Group Rekey Interval, Show Access Point Name in Beacon, WiFi Blackout Schedule | выключены | выключены |

- Пароли — у владельца, вне git. При настройке заново — прежние, иначе все клиенты
  придётся подключать заново. Для `GS-IoT` — 8–63 символа, только латинские буквы и цифры:
  часть IoT-устройств не принимает другие символы.
- Раздел IoT Optimization — то, что раньше называлось Enhanced IoT Connectivity. Его,
  Handoff Suggestions и Multicast Suppression дизайн не задаёт — выключены.
- Какого-то переключателя нет (например, Band Steering при одном диапазоне) — пропустить.

Проверка: обе сети в списке WiFi, у `GS-IoT` — только 2.4 GHz и сеть IOT; через минуту
точки снова Online. Клиентами:

- телефон в `GS` — сайты открываются;
- устройство в `GS-IoT` — `ping 10.77.20.1` проходит, `ping 1.1.1.1` и `ping 10.77.10.50` —
  нет; два устройства в `GS-IoT` друг друга видят.

```
ssh rb5009 '/ip/dhcp-server/lease/print where dynamic; /interface/bridge/host/print where on-interface~"ether[2-5]"'
```

Норма: у клиента `GS` аренда `main` из 10.77.10.100–199, у нового клиента `GS-IoT` — `iot`
из 10.77.20.200–249; MAC клиентов видны на порту точки — `GS` в VID 10, `GS-IoT` в VID 20.
MAC у телефонов и ноутбуков частные (случайные), с записанными в `inventory.yaml` не
совпадают. В `GS-IoT` есть интернет или отвечает 10.77.10.50 — расхождение с дизайном:
сказать Claude.

## Восстановить с нуля

Точки работают и без контроллера — спешить некуда. Быстрее всего — VM 122 из недельного
архива `vzdump` (`runbooks/backup-restore.md`, «Гость Proxmox из архива»). Архива нет —
шаги ниже: новая VM с Debian 13, UniFi OS Server, затем настройки из файла
`secrets/unifi-<дата>.unifi` на ПК либо заново. Около часа: образ Debian (417 МБ)
и установщик (722 МБ) качаются на 100 Мбит/с.

Под рукой: `ssh pve` и `ssh rb5009`; пароль администратора контроллера и пароли сетей Wi-Fi
из менеджера паролей; работающий домашний прокси — через него качается установщик (лежит
и он — сначала `runbooks/wireproxy.md`).

Сломанная VM 122 ещё на сервере — сначала удалить её. ⚠ Диск VM удаляется. Без `--purge`:
с ним Proxmox вычеркнул бы VM из заданий бэкапа и удалил опустевшее `backup-unifi-weekly`
(удаление без `--purge` не пробовалось):

```
ssh pve 'qm stop 122; qm destroy 122'
```

### 1. Аренда и VM

Аренда на роутере обычно уже есть (в `devices/rb5009/export.rsc` — `comment=unifi-controller`):

```
ssh rb5009 '/ip/dhcp-server/lease/print where comment=unifi-controller'
```

Строки нет (роутер сбрасывался) — добавить:

```
ssh rb5009 '/ip/dhcp-server/lease/add server=main mac-address=BC:24:11:77:10:22 address=10.77.10.22 comment=unifi-controller; /ip/dhcp-server/lease/print where comment=unifi-controller'
```

Блок скачивает на сервер образ Debian 13, создаёт из него VM 122 с прежними параметрами
(`devices/ninkear-m7/etc/pve/qemu-server/122.conf`) и запускает её:

```
ssh pve 'cat > /root/unifi-key.pub' < ~/.ssh/xio-pc.pub
ssh pve 'bash -s' <<'EOF'
set -eu
ID=122; MAC=BC:24:11:77:10:22
IMG=debian-13-generic-amd64.qcow2
URL=https://cloud.debian.org/images/cloud/trixie/latest
stop() { echo "СТОП: $*" >&2; exit 1; }
[ ! -e /etc/pve/qemu-server/$ID.conf ] && [ ! -e /etc/pve/lxc/$ID.conf ] || stop "номер $ID занят"
grep -q '^ssh-' /root/unifi-key.pub || stop "в /root/unifi-key.pub нет ключа"
cd /var/lib/vz/import
wget -nv -O "$IMG" "$URL/$IMG"
wget -nv -O - "$URL/SHA512SUMS" | grep " $IMG\$" | sha512sum -c - || stop "контрольная сумма образа не сошлась"
qm create $ID --name unifi-controller --ostype l26 --cpu host --cores 2 --memory 4096 \
    --scsihw virtio-scsi-pci --scsi0 "local-lvm:0,import-from=/var/lib/vz/import/$IMG,discard=on,ssd=1" \
    --ide2 local-lvm:cloudinit --boot order=scsi0 --serial0 socket --vga serial0 \
    --net0 "virtio=$MAC,bridge=vmbr0" --agent enabled=1 --onboot 1 \
    --ipconfig0 ip=dhcp --sshkeys /root/unifi-key.pub --ciupgrade 0
qm disk resize $ID scsi0 50G
qm start $ID
echo "ГОТОВО: VM $ID запущена"
EOF
sleep 60; ping -c 3 10.77.10.22
ssh rb5009 '/ip/dhcp-server/lease/print where mac-address=BC:24:11:77:10:22'
```

Проверка: `debian-13-generic-amd64.qcow2: OK`, `ГОТОВО: VM 122 запущена`; `ping` проходит;
в арендах одна строка без флага `D` — 10.77.10.22, статус `bound`, имя `unifi-controller`.
Client-id у VM — вида `ff:…` (DUID), аренда находит её по MAC.

Если не так:

- **«СТОП»** — на сервере ничего не создано, причина — в строке. Блок можно запускать
  повторно.
- **`ping` не проходит** — подождать минуту и повторить две последние строки. Аренда так
  и не `bound` или у этого MAC вторая строка с флагом `D` и адресом 10.77.10.1xx — показать
  Claude вывод и `ssh pve 'qm status 122; qm config 122'`.
- **До шага 2 что-то пошло не так с VM** — проще удалить (`ssh pve 'qm stop 122; qm destroy 122'`)
  и повторить блок.

### 2. Debian: вход, обновление, подготовка

Блок забывает ключ хоста прежней VM, проверяет запись `unifi` в `~/.ssh/config` (обычно она
есть), обновляет Debian, ставит podman и гостевой агент, готовит swap 2 ГБ и `/tmp` на
диске, перезагружает VM:

```
ssh-keygen -R 10.77.10.22
grep -q '^Host unifi$' ~/.ssh/config || cat >> ~/.ssh/config <<'EOF'

# homenet: VM контроллера UniFi
Host unifi
    HostName 10.77.10.22
    User debian
    IdentityFile ~/.ssh/xio-pc
    IdentitiesOnly yes
EOF
ssh -o StrictHostKeyChecking=accept-new unifi 'cloud-init status --wait; hostname; ip -4 -br addr; df -h /'
ssh unifi 'sudo bash -s' <<'EOF'
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -o DPkg::Lock::Timeout=300 -y full-upgrade
apt-get -o DPkg::Lock::Timeout=300 -y install qemu-guest-agent podman slirp4netns passt uidmap
timedatectl set-timezone Europe/Minsk
if [ ! -e /swapfile ]; then
    fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
systemctl mask tmp.mount
echo "ГОТОВО: перезагрузка"
systemctl reboot
EOF
sleep 45
ssh unifi 'podman --version; free -m | grep -i swap; findmnt -n /tmp || echo "/tmp на диске"; df -h / | tail -1; timedatectl | grep -E "Time zone|synchronized"; systemctl is-active qemu-guest-agent'
ssh pve 'qm agent 122 ping && echo "агент отвечает"'
```

Проверка:

- первая команда `ssh`: `status: done`, `unifi-controller`, у интерфейса 10.77.10.22/24,
  корень — около 50 ГБ;
- блок заканчивается строкой `ГОТОВО: перезагрузка` (после неё `ssh` может выругаться на
  закрытое соединение — норма);
- после перезагрузки: `podman version 5.…`, swap 2047, `/tmp на диске`, пояс `Europe/Minsk`,
  `System clock synchronized: yes`, `active`, `агент отвечает`.

`ssh unifi` после перезагрузки отвечает `Connection refused` или молчит — подождать
полминуты и повторить две последние строки. Строки `ssh-keygen` и `grep … || cat` нужны
только повторной установке, при первой их не было — (не проверено). IPv6 в VM не выключать:
с выключенным контроллер не стартует (не проверено).

### 3. Установка UniFi OS Server

Версия — не старше той, на которой снят файл настроек (`inventory.yaml`,
`services.unifi-controller.version`); блок — для 6.0.24. Нужна другая или ссылка больше не
отдаётся — ссылку и сумму взять из списка («Где брать версию, ссылку и контрольную сумму»,
продукт `unifi-os-server`) и подставить в блок вместе с именем файла; установщик другой
версии не пробовался (не проверено).

```
F=uos-server-6.0.24-x64
curl -x http://proxy-nord.home.xionix.xyz:3128 -fL -o /tmp/$F https://fw-download.ubnt.com/data/unifi-os-server/e092-linux-x64-6.0.24-505c8a4f-4ea0-58f5-8d6b-51c934151388.24-x64 \
  && (cd /tmp && echo "521b5ba4c627ad8a67e847a7bc935927db98892c2f93188a8f88f803df1cbcd4  $F" | sha256sum -c -) \
  && scp /tmp/$F unifi: \
  && ssh unifi "sha256sum $F && chmod +x $F" \
  && rm /tmp/$F \
  && ssh -t unifi "sudo ./$F"
```

Блок скачивает установщик (722 МБ) на ПК через прокси, сверяет сумму, копирует в VM
и запускает; цепочка останавливается на первой ошибке. Руками: после
`uos-server-6.0.24-x64: OK` и копирования установщик спросит подтверждение (`Proceed?`) —
ответить `y`. Ждать строки `INSTALLATION COMPLETE` и адреса вида `https://10.77.10.22:…/`;
это несколько минут.

Проверка — первый блок раздела «Контроллер: проверить, остановить, запустить».

Если не так:

- **Цепочка остановилась на `curl`** — прокси:
  `curl -x http://proxy-nord.home.xionix.xyz:3128 -sI https://fw-download.ubnt.com/ | head -1`,
  `services/wireproxy/probe`.
- **Отвечает 11143, а не 11443** — веб-порт другой: дальше подставлять его и сказать
  Claude (порт записан в `inventory.yaml` и в конфиге reverse proxy).
- **Установщик сообщил о тайм-ауте или оба порта дают `000`** — контроллер ещё поднимается:
  через пять минут повторить проверку; дальше — «Если не так» того же раздела.
- **Установщик остановился на нехватке места или памяти** — VM не удалять, показать вывод
  Claude.
- **Удалить только контроллер, оставив VM** — `ssh -t unifi 'sudo uosserver-purge'`
  (не проверено).

### 4. Первый вход: локальная учётная запись и автобэкап

Руками, в браузере на ПК: `https://10.77.10.22:11443/` (сертификат самоподписанный —
согласиться). Региональное ограничение мастеру не мешает.

1. Имя контроллера — `homenet`.
2. На экране учётной записи UI — **«Proceed Without a UI Account»**, затем **«Continue
   Anyway»** (формулировки не проверены; смысл — продолжить без учётной записи UI).
3. Задать пароль администратора — прежний, из менеджера паролей (имя пользователя — какое
   предложит мастер, обычно `admin`), принять условия, **Finish**.
4. Спросит страну — Belarus. Предложит создать сеть Wi-Fi или подключить устройства —
   пропустить.
5. **Settings → Control Plane → Console** — Remote Management выключен.
6. **Settings → Control Plane → Backups** — резервное копирование по расписанию: раз
   в неделю, место — локально, срок хранения по умолчанию.
7. **Settings → Updates** — снять **Auto-Update** у UniFi OS Server и Network; записать
   версии. У 6.0.24 в комплекте Network 10.6.109.

Если не так:

- **Мастер не даёт продолжить без учётной записи UI** — остановиться: это расходится
  с дизайном, сказать Claude.
- **Расписание бэкапов недоступно без учётной записи UI или пункта нет** — бэкап вручную там
  же, файл — в `secrets/` на ПК.

### 5. Network и настройки

Сначала Network — до версии из `inventory.yaml` (`services.unifi-controller.version`) по
разделу «Network в UniFi OS Server»: файл настроек снят на ней, и названия в таблице
настроек — от неё.

Затем одно из двух.

**Из файла** (не проверено — восстановление из файла не пробовалось): **Settings → Control
Plane → Backups → Restore**, файл — `secrets/unifi-<дата>.unifi` с ПК (самый свежий).
Контроллер перезапустится; вход — паролем, который действовал, когда снят файл. Точки
должны вернуться в Online сами: адрес контроллера прежний. Затем сверить настройки
с разделом «Настройки сетей Wi-Fi в контроллере» и пп. 5–7 шага 4. Восстановление с первой
страницы мастера вместо шага 4 не использовать: в установщике Network старше, чем в файле,
а докачать новую версию контроллер не может (`451`).

**Заново** (файла нет или он не принят):

1. Раздел «Настройки сетей Wi-Fi в контроллере» целиком, пароли сетей — прежние.
2. Точки помнят прежний контроллер и продолжают раздавать Wi-Fi со старыми настройками.
   Каждую сбросить кнопкой Reset (держать около десяти секунд; пока точка не принята, Wi-Fi
   от неё нет) и принять — «Новая точка», с п. 3: аренда у неё уже есть (не проверено).

### 6. Уборка и проверка

```
ssh pve 'rm -f /var/lib/vz/import/debian-13-generic-amd64.qcow2 /root/unifi-key.pub'
ssh unifi 'rm -f ~/uos-server-6.0.24-x64'; rm -f /tmp/uos-server-6.0.24-x64
curl --noproxy '*' -s -o /dev/null -m 10 -w "unifi %{http_code}\n" https://unifi.home.xionix.xyz/
```

Проверка: `unifi 200`; вход по имени работает, точки Online. Затем:

- задания бэкапа — `runbooks/backup-restore.md`, «Проверить, что бэкапы идут»: VM 122 —
  в `backup-unifi-weekly` и вне ночного задания;
- свежий файл настроек — Settings → Control Plane → Backups → Download, положить в
  `secrets/unifi-<дата>.unifi` (в нём пароли Wi-Fi — в git не идёт);
- сказать Claude: он снимет выгрузку (в `122.conf` сменятся идентификаторы VM) и сверит
  версии в `inventory.yaml`.
