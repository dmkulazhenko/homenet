# Этап 7. RB5009: firewall, NAT и сервисы управления

Написан 2026-12-15 под RouterOS 7.25.3. Состояние роутера снято перед написанием: выгрузка
совпадает с `devices/rb5009/export.rsc`; firewall — девять правил этапа 3, NAT — один
masquerade, списка `iot-internet` нет; включены сервисы ftp, ssh, telnet, www, winbox, api,
api-ssl, reverse-proxy, выключен www-ssl; сертификатов нет; IPv6 выключен. Команды сверены
с manual.mikrotik.com, страницы версии 7.25: `system-information-and-utilities/services`,
`getting-started/securing-your-router`, `management-tools/webfig`, `management-tools/mac-server`,
`firewall-and-quality-of-service/firewall/address-lists`, `…/firewall/nat`,
`authentication-authorization-accounting/certificates` и `cli-reference` к ним
(`ip/service`, `ip/service/webserver`, `interface/list`, `ip/firewall/address-list`,
`ip/dhcp-server/lease`, `certificate`). Выражения `find` из блоков проверены на роутере под
`claude`. Что документация не подтверждает — помечено «(не проверено)» и собрано в конце.

**Применён 2026-12-15.** Выгрузка после этапа — `devices/rb5009/export.rsc`; что выяснилось —
раздел «Итог применения» в конце.

Адреса и имена — из `inventory.yaml`. Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- MAIN (10.77.10.0/24) ходит в интернет и в IOT, админка роутера из MAIN открывается.
- IOT (10.77.20.0/24) закрыт: от роутера получает только DHCP, DNS, NTP и ping; интернет —
  только у адресов из списка `iot-internet`; NTP-запросы наружу отвечает роутер.
- Снаружи роутер отвечает только на ping.
- Из сервисов управления остаются SSH, WinBox и WebFig по HTTPS — из MAIN и, пока стенд, из
  setup-сети. Для основного ПК ничего не меняется, кроме адреса WebFig: `https://192.168.77.1/`
  вместо `http://`.

## Допущения

- **Списки интерфейсов:** `MAIN` (`vlan10-main`), `IOT` (`vlan20-iot`) и `MGMT` — где разрешены
  MAC-доступ и обнаружение соседей: `vlan10-main` и, временно, `ether7`.
- **Разрешения в `forward` — по парам зон**, как в матрице дизайна: MAIN → интернет, MAIN → IOT,
  IOT → интернет для `iot-internet`. Правила «MAIN куда угодно» нет.
- **В разрешение IOT → роутер включён UDP 67 (DHCP).** Этап 6 показал, что выдача адреса идёт
  мимо firewall; порт добавлен на случай, если продление аренды (адресный запрос, а не
  широковещательный) идёт иначе.
- **NTP перенаправляется у всего IOT**, включая адреса с интернетом: одно правило без
  исключений.
- **FastTrack не включается:** дизайн его не требует, запас по скорости есть.
- **WebFig по HTTPS:** самоподписанный сертификат `webfig` — RSA 2048, 10 лет, имя
  `rb5009.home.xionix.xyz` и адрес 10.77.10.1; TLS — только 1.2. Браузер покажет
  предупреждение — так и задумано дизайном.
- **REST API выключен** вместе с остальными API (он живёт внутри веб-сервера).
- **`available-from` у SSH, WinBox и WebFig — MAIN и setup-сеть.** Подсеть VPN добавит этап 15;
  setup-сеть уберёт этап 12 — комментария у этого значения нет, ищется по подсети.
- **MAC ping и bandwidth server выключены** — по рекомендациям MikroTik «Securing your router».
  MAC ping по интерфейсам не ограничивается, иначе он отвечал бы и на WAN.
- **Проверка MAIN ↔ IOT — двумя устройствами.** Основной ПК на несколько минут включается
  в `ether2` RB5009 (MAIN), макбук в это время — в `ether6` (IOT). Одним макбуком живой адрес
  «по ту сторону» не проверить.
- **Бэкап перед этапом лежит на самом роутере**, с паролем.

## До начала

- Этап 6 закрыт. Основной ПК в `crs310/ether3`, `ssh rb5009` входит по ключу.
- Макбук с Ethernet-адаптером и патч-корд до RB5009. Удобно заранее открыть этот файл на
  макбуке: часть команд выполняется на нём, а его Wi-Fi на шагах 3–4 выключен.
- Порты `ether1`–`ether6` RB5009 свободны. Кабели `ether7` и `ether8` не трогаются.
- Бэкап — в терминале ПК, пароль придумайте и сохраните вне репозитория:

```
ssh rb5009 '/system/backup/save name=before-stage-07 password=<BACKUP_PASSWORD>'
ssh rb5009 /file/print
```

Проверка: ответ `Configuration backup saved`, в списке есть `before-stage-07.backup`. Виден ли
там же `before-stage-06.backup` — напишите при закрытии этапа.

## Шаги

Два терминала на ПК. В первом — `ssh rb5009`, в него вставляются блоки шагов 1–2. Второй —
для проверок.

### 1. Списки интерфейсов и сертификат

```
/interface/list/add name=MAIN comment="vlan MAIN"
/interface/list/add name=IOT comment="vlan IOT"
/interface/list/add name=MGMT comment="MAC access and neighbor discovery"
/interface/list/member/add list=MAIN interface=vlan10-main
/interface/list/member/add list=IOT interface=vlan20-iot
/interface/list/member/add list=MGMT interface=vlan10-main
/interface/list/member/add list=MGMT interface=ether7 comment="setup: temporary, remove at stage 12"
/certificate/add name=webfig common-name=rb5009.home.xionix.xyz subject-alt-name=DNS:rb5009.home.xionix.xyz,IP:10.77.10.1 days-valid=3650
/certificate/sign webfig
/certificate/print
```

Что это делает: заводит списки интерфейсов для правил и выпускает самоподписанный сертификат
для WebFig. На поведение роутера пока не влияет.

Проверка: `sign` отвечает `progress: done` (несколько секунд); в таблице сертификат `webfig`
с флагом `K`.

### 2. ⚠ Firewall, NAT, сервисы

Риск — потерять вход по SSH, если `available-from` не пропустит ПК. В первом терминале нажмите
**`Ctrl+X`**: `[Safe Mode taken]`, в приглашении — `<SAFE>`. Если связь оборвётся, роутер сам
отменит всё введённое после этого. Затем вставьте блок:

```
/ip/firewall/filter/add chain=input action=accept in-interface-list=MAIN place-before=[find comment="input: drop everything else"] comment="input: MAIN, everything"
/ip/firewall/filter/add chain=input action=accept in-interface-list=IOT protocol=udp dst-port=53,67,123 place-before=[find comment="input: drop everything else"] comment="input: IOT DNS, DHCP, NTP"
/ip/firewall/filter/add chain=input action=accept in-interface-list=IOT protocol=tcp dst-port=53 place-before=[find comment="input: drop everything else"] comment="input: IOT DNS over TCP"
/ip/firewall/filter/add chain=forward action=accept in-interface-list=MAIN out-interface-list=WAN place-before=[find comment="forward: drop everything else"] comment="forward: MAIN to internet"
/ip/firewall/filter/add chain=forward action=accept in-interface-list=MAIN out-interface-list=IOT place-before=[find comment="forward: drop everything else"] comment="forward: MAIN to IOT"
/ip/firewall/filter/add chain=forward action=accept in-interface-list=IOT out-interface-list=WAN src-address-list=iot-internet place-before=[find comment="forward: drop everything else"] comment="forward: IOT to internet, iot-internet only"
/ip/firewall/nat/add chain=dstnat action=redirect to-ports=123 in-interface-list=IOT protocol=udp dst-port=123 dst-address-type=!local comment="nat: IOT NTP to router"
/ip/service/disable [find where !dynamic and (name="telnet" or name="ftp" or name="www" or name="api" or name="api-ssl" or name="reverse-proxy")]
/ip/service/set [find where !dynamic and name="www-ssl"] certificate=webfig tls-version=only-1.2 disabled=no
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=10.77.10.0/24,192.168.77.0/24
/ip/service/webserver/set rest-plain=no rest-secure=no
/tool/mac-server/set allowed-interface-list=MGMT
/tool/mac-server/mac-winbox/set allowed-interface-list=MGMT
/tool/mac-server/ping/set enabled=no
/ip/neighbor/discovery-settings/set discover-interface-list=MGMT
/tool/bandwidth-server/set enabled=no
```

Что это делает: добавляет разрешения для MAIN и IOT перед запрещающими правилами; заворачивает
NTP из IOT на роутер; выключает Telnet, FTP, HTTP, API и reverse-proxy; включает WebFig по
HTTPS; ограничивает SSH, WinBox и WebFig адресами MAIN и setup-сети; MAC-доступ и обнаружение
соседей — MAIN и setup-порт.

Проверка, **пока Safe Mode нажат**, — во втором терминале:

```
ssh rb5009 '/ip/service/print proplist=name,port,available-from,certificate where !dynamic; /ip/firewall/filter/print; /ip/firewall/nat/print'
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://192.168.77.1/
curl --noproxy '*' -s -m 5 -o /dev/null -w '%{http_code}\n' http://192.168.77.1/
ping -c 3 1.1.1.1
```

- первая команда вошла и что-то напечатала — новый вход по SSH работает;
- сервисы: флаг `X` у `ftp`, `telnet`, `www`, `reverse-proxy`, `api`, `api-ssl`; у `ssh`,
  `winbox`, `www-ssl` флагов нет, в `AVAILABLE-FROM` — 10.77.10.0/24 и 192.168.77.0/24,
  у `www-ssl` сертификат `webfig`;
- `input` по порядку: setup, established, drop invalid, ping, MAIN, IOT DNS/DHCP/NTP, IOT DNS
  over TCP, drop everything else; `forward`: established, drop invalid, setup, MAIN to
  internet, MAIN to IOT, IOT to internet, drop everything else; в NAT — masquerade и redirect;
- первый `curl` — `200` (или `30x`), второй — `000`; `ping` проходит.

Всё так — в первом терминале снова **`Ctrl+X`**: `[Safe Mode released]`. Не `Ctrl+D` — он
отменяет.

Если не так:

- **Новый вход по SSH не проходит** — в первом терминале `Ctrl+D` (или закройте его): шаг 2
  отменится. Дальше не идите, пришлите мне, что видели.
- **Команда блока ответила ошибкой** — `Ctrl+D`, пришлите текст ошибки.
- **HTTPS не отвечает (`000`), остальное в порядке** — в первом терминале верните HTTP как
  запасной вход: `/ip/service/enable [find where !dynamic and name="www"]`, отпустите Safe
  Mode (`Ctrl+X`), продолжайте и напишите мне при закрытии этапа.

Сессию `ssh rb5009` можно закрыть: `/quit`.

### 3. Проверка из IOT и список `iot-internet`

Макбук — в **`ether6`** RB5009, **Wi-Fi на макбуке выключен** (иначе интернет «будет» через
старый роутер). Команды с пометкой «макбук» — в его терминале, остальные — в терминале ПК.

Макбук:

```
ifconfig | grep 'inet 10.77'
ping -c 3 10.77.20.1
nslookup example.com
sntp 10.77.20.1
sntp 192.0.2.123
nc -vz -G 3 10.77.20.1 22
nc -vz -G 3 10.77.20.1 443
nc -vz -G 3 10.77.20.1 8291
curl -m 5 -s -o /dev/null -w '%{http_code}\n' https://example.com
```

| Команда | Что должно быть |
|---|---|
| `ifconfig` | адрес 10.77.20.200–249 |
| `ping` | проходит |
| `nslookup` | адрес получен, сервер — 10.77.20.1 |
| `sntp 10.77.20.1` | строка со смещением времени (`+0.0… +/- …`) |
| `sntp 192.0.2.123` | такая же строка: адрес не существует, ответил роутер |
| три `nc` | `Operation timed out` — админки из IOT нет |
| `curl` | `000` через 5 секунд — интернета нет |

Интернет дальше проверяется только этим `curl`: начатый `ping` продолжает проходить как
установленное соединение и ничего не показывает.

**Временная запись.** ПК:

```
ssh rb5009 '/ip/firewall/address-list/add list=iot-internet timeout=1m comment="test: temporary" address=[/ip/dhcp-server/lease/get [find server=iot mac-address=00:E0:4C:68:00:9D] address]; /ip/firewall/address-list/print'
```

В списке — адрес макбука с флагом `D` и обратным отсчётом. Макбук: `curl` → `200`. Через
минуту ПК: `ssh rb5009 /ip/firewall/address-list/print` — список пуст; макбук: `curl` → `000`.

**Отметка на аренде.** ПК:

```
ssh rb5009 '/ip/dhcp-server/lease/make-static [find server=iot mac-address=00:E0:4C:68:00:9D]; /ip/dhcp-server/lease/set [find server=iot mac-address=00:E0:4C:68:00:9D] address-lists=iot-internet comment="test: stage 7"; /ip/firewall/address-list/print'
```

- 3а. В списке есть адрес макбука — макбук: `curl` → `200`.
- 3б. Список пуст (при применении не понадобилось: адрес попал в список сразу) —
  выньте и вставьте кабель макбука, подождите 10 секунд, повторите
  `ssh rb5009 /ip/firewall/address-list/print`. Затем `curl` → `200`.

**Снятие отметки.** ПК:

```
ssh rb5009 '/ip/dhcp-server/lease/set [find server=iot mac-address=00:E0:4C:68:00:9D] address-lists=""; /ip/firewall/address-list/print'
```

- 3в. Список пуст — макбук: `curl` → `000`.
- 3г. Адрес ещё в списке (при применении не понадобилось: адрес ушёл сразу) — переткните
  кабель макбука и повторите `print`. Если адрес остался
  и после этого — уберите его вручную (`ssh rb5009 '/ip/firewall/address-list/remove [find list=iot-internet]'`)
  и напишите мне: это меняет порядок «забрать интернет».

Запомните, какая ветка сработала (3а или 3б, 3в или 3г), — напишите при закрытии этапа.
Макбук остаётся в `ether6`.

### 4. Проверка из MAIN: ПК в `ether2`

Кабель ПК — из `crs310/ether3` в **`ether2`** RB5009. Интернет на ПК моргнёт. Если на ПК что-то
не работает дольше минуты — верните кабель в `crs310/ether3` и напишите мне.

ПК:

```
cd ~/work/dmkulazhenko/homenet
ip -4 -br addr show enp4s0
ping -c 3 1.1.1.1
curl --noproxy '*' -m 5 -s -o /dev/null -w '%{http_code}\n' https://example.com
HOMENET_ADDRESS_SOURCE=main scripts/ros.sh rb5009 '/system/identity/print; /ip/dhcp-server/lease/print'
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.1/
nmcli -f DHCP4 device show enp4s0 | grep -i ntp
```

- адрес ПК — 10.77.10.100–199; `ping` проходит, `curl` — `200`: интернет из MAIN есть;
- `name: rb5009` — SSH на адрес роутера в MAIN работает; в арендах — ПК на сервере `main`
  и макбук на сервере `iot`;
- `curl` на 10.77.10.1 — `200` (или `30x`): WebFig из MAIN открывается;
- в строке `nmcli` — 10.77.10.1: адрес NTP пришёл в аренде (заметка этапа 8; если строки нет —
  просто напишите мне).

Теперь оба направления, адреса возьмите из вывода выше:

```
ping -c 3 <адрес макбука в IOT>
```

Макбук:

```
ping -c 3 -t 5 <адрес ПК в MAIN>
nc -vz -G 3 10.77.10.1 22
```

- с ПК `ping` макбука проходит — MAIN → IOT открыт;
- с макбука `ping` ПК — 100% потерь, `nc` — `Operation timed out`: IOT → MAIN закрыт.

Если `ping` с ПК на макбук не проходит — проверьте на макбуке `Системные настройки → Сеть →
Брандмауэр → Параметры`: «Скрытый режим» на время выключить. Не помогло — пришлите мне вывод
`ssh rb5009 '/ip/firewall/filter/print stats'`.

Верните кабель ПК в **`crs310/ether3`**, выньте кабель макбука из `ether6` и уберите тестовую
аренду. ПК:

```
ping -c 3 1.1.1.1
ssh rb5009 '/ip/dhcp-server/lease/remove [find server=iot mac-address=00:E0:4C:68:00:9D !dynamic]; /ip/dhcp-server/lease/print; /ip/firewall/address-list/print'
```

Проверка: `ping` проходит; у аренд нет строк без флага `D`; список адресов пуст.

### 5. Проверка «снаружи»

Макбук без кабеля, **Wi-Fi включён и подключён к старому роутеру**. Адрес RB5009 в старой сети
сейчас 192.168.0.109; актуальный — `ssh rb5009 /ip/dhcp-client/print` на ПК.

Макбук:

```
ping -c 3 192.168.0.109
for p in 21 22 23 53 80 443 2000 8291 8728 8729; do nc -vz -G 2 192.168.0.109 $p; done
nslookup -timeout=3 example.com 192.168.0.109
sntp 192.168.0.109
```

- `ping` проходит;
- все десять `nc` — `Operation timed out`;
- `nslookup` и `sntp` — без ответа (тайм-аут).

Полное сканирование — если на макбуке есть `nmap` (`brew install nmap`, интернет через старый
Wi-Fi есть): `nmap -Pn -T4 -p- 192.168.0.109` — открытых портов нет, все `filtered`. Нет
`nmap` — достаточно списка выше: запрещающее правило `input` общее и с этапа 3 не менялось.

### 6. Итоговая проверка и выгрузка

ПК:

```
cd ~/work/dmkulazhenko/homenet
ping -c 3 192.168.77.1 && ping -c 3 192.168.77.2 && ping -c 3 1.1.1.1
scripts/snapshot.sh rb5009
git diff --stat devices/
```

- все три `ping` проходят;
- `rb5009: обновлён devices/rb5009/export.rsc`; в `git diff --stat` — только этот файл.

Напишите «закрываем этап» и что видели в развилках шагов 3 и 5 — diff выгрузки, правила,
сервисы, списки и IPv6 я сверю сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 7.

| Проверка | Где |
|---|---|
| Из MAIN — интернет, адрес в IOT, админка роутера | шаг 4 |
| Из IOT — нет интернета, MAIN и админки; DNS, NTP и ping роутера работают | шаги 3 и 4; DHCP — адрес в `ifconfig` |
| Отметка `iot-internet` даёт интернет, снятие забирает; временная запись исчезает | шаг 3 |
| NTP-запрос из IOT на внешний сервер отвечает роутер | шаг 3, `sntp 192.0.2.123` |
| «Снаружи» — только ping | шаг 5 |
| Лишние сервисы выключены; MAC-доступ и соседи — MAIN и setup-сеть | шаг 2; сверяю я |
| Интернет основного ПК — как до этапа | шаги 2, 4 и 6 |

В diff `devices/rb5009/export.rsc` ожидаются:

- `/interface list` — `MAIN`, `IOT`, `MGMT`; `/interface list member` — `vlan10-main` в `MAIN`
  и `MGMT`, `vlan20-iot` в `IOT`, `ether7` в `MGMT` с комментарием `setup: temporary…`;
- `/ip neighbor discovery-settings` — `discover-interface-list=MGMT`;
- `/ip firewall filter` — шесть новых правил перед запрещающими, в порядке из шага 2;
- `/ip firewall nat` — `action=redirect … comment="nat: IOT NTP to router"`;
- `/ip service` — `disabled=yes` у `ftp`, `telnet`, `www`, `reverse-proxy`, `api`, `api-ssl`;
  `available-from=10.77.10.0/24,192.168.77.0/24` у `ssh`, `winbox`, `www-ssl`; у `www-ssl` ещё
  `certificate=webfig disabled=no tls-version=only-1.2`;
- `/ip service webserver` — `rest-plain=no rest-secure=no`;
- `/tool mac-server` и `/tool mac-server mac-winbox` — `allowed-interface-list=MGMT`;
  `/tool mac-server ping` — `enabled=no`; `/tool bandwidth-server` — `enabled=no`.

Сертификат, аренды и записи списка адресов в выгрузку не попадают.

## Откат

В сессии `ssh rb5009` нажмите `Ctrl+X`, вставьте блок, проверьте из второго терминала
`ssh rb5009 /system/identity/print` и `ping -c 3 1.1.1.1`, затем снова `Ctrl+X`.

```
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=""
/ip/service/enable [find where !dynamic and (name="telnet" or name="ftp" or name="www" or name="api" or name="api-ssl" or name="reverse-proxy")]
/ip/service/set [find where !dynamic and name="www-ssl"] disabled=yes certificate=none tls-version=any
/ip/service/webserver/set rest-plain=yes rest-secure=yes
/tool/mac-server/set allowed-interface-list=SETUP
/tool/mac-server/mac-winbox/set allowed-interface-list=SETUP
/tool/mac-server/ping/set enabled=yes
/ip/neighbor/discovery-settings/set discover-interface-list=SETUP
/tool/bandwidth-server/set enabled=yes
/ip/firewall/nat/remove [find comment="nat: IOT NTP to router"]
/ip/firewall/filter/remove [find comment~"MAIN" or comment~"IOT"]
/ip/firewall/address-list/remove [find list=iot-internet]
/ip/dhcp-server/lease/remove [find server=iot !dynamic]
/interface/list/member/remove [find list=MAIN or list=IOT or list=MGMT]
/interface/list/remove [find name=MAIN or name=IOT or name=MGMT]
/certificate/remove [find name=webfig]
```

На ПК: `git checkout devices/rb5009/export.rsc`.

Если роутер недоступен по SSH: WebFig `https://192.168.77.1/` (если шаг 2 отменён —
`http://192.168.77.1/`) под `admin` с паролем, тот же блок в `Terminal`; либо WinBox с макбука
в `crs310`. Крайний случай — вернуть бэкап (роутер перезагрузится):
`/system/backup/load name=before-stage-07 password=<BACKUP_PASSWORD>`.

## Итог применения (2026-12-15)

Владелец прошёл гайд; в шаге 3 сработали ветки 3а и 3в, о других расхождениях не сообщал. Что
снято с роутера под `claude` через `scripts/ros.sh`, видно из выгрузки и из журнала:

- **Выгрузка.** Diff `devices/rb5009/export.rsc` — ровно ожидаемое из раздела «Проверка этапа».
  У `www-ssl` строка выглядит как `certificate=webfig disabled=no tls-version=only-1.2`.
- **Правила.** `input`: setup, established, drop invalid, ping, MAIN, IOT DNS/DHCP/NTP, IOT DNS
  over TCP, drop; `forward`: established, drop invalid, setup, MAIN → интернет, MAIN → IOT,
  IOT → интернет для `iot-internet`, drop. Счётчики после проверок ненулевые у всех новых
  правил, кроме «IOT DNS over TCP»: MAIN → интернет — 145 пакетов, MAIN → IOT — 6,
  IOT → интернет — 59, перенаправление NTP — 19.
- **Сервисы.** Выключены `ftp`, `telnet`, `www`, `reverse-proxy`, `api`, `api-ssl`; работают
  `ssh`, `winbox`, `www-ssl` с `available-from` 10.77.10.0/24 и 192.168.77.0/24. С ПК:
  `https://192.168.77.1/` — `200`, `http://` и порты 21, 23, 80, 2000, 8728, 8729 закрыты.
  REST API выключен (`rest-plain=no`, `rest-secure=no`).
- **Сертификат `webfig`.** Флаги `KAT`, RSA 2048, действует до 2036-12-12; в журнале —
  `generated CA certificate`. В выгрузку не попадает.
- **Вход из MAIN.** ПК в `ether2` получил 10.77.10.101; в журнале — вход `claude` по SSH
  с 10.77.10.101. ПК возвращён в `crs310/ether3`, адрес прежний — 192.168.77.198.
- **`iot-internet` срабатывает сразу.** Отметка на уже выданной аренде поставлена в 10:00:12,
  снята в 10:01:01; линк `ether6` между этими моментами не падал — адрес попал в список
  и ушёл из него без повторного обращения клиента к DHCP (ветки 3а и 3в). После проверок
  список пуст, статических аренд нет.
- **MAC-доступ и соседи** — список `MGMT` (`vlan10-main`, `ether7`); MAC ping и bandwidth
  server выключены. IPv6 выключен, время синхронизировано.
- **Бэкап.** `before-stage-07.backup` (33 КиБ) под `claude` виден — файлы бэкапов права
  `sensitive` не требуют. Значит, `before-stage-06.backup` на роутере нет: на этапе 6 он не
  был снят либо удалён.
- **ПК запрашивает NTP у DHCP.** В setup-сети NetworkManager получил `ntp_servers =
  192.168.77.1`, хотя в сети DHCP `setup` адрес NTP не задан: при включённом сервере NTP
  роутер подставляет свой адрес сам.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: вывод команд на
макбуке в IOT (DNS, `sntp`, тайм-ауты `nc`, `curl`), ping между ПК и макбуком в обе стороны,
проверки «снаружи» из старой сети, строка NTP в аренде MAIN на ПК, сообщения Safe Mode.

## Не проверено

Часть закрыта применением — см. «Итог применения». Осталось без ответа:

- Нужен ли UDP 67 в разрешении IOT → роутер для продления аренды: счётчик у правила общий
  с DNS и NTP, по нему не видно.
- Рвёт ли снятие отметки `iot-internet` уже установленные соединения: по устройству правил —
  нет (ответы на установленные соединения проходят первым правилом); отдельно не проверялось.
- Вид вывода `sntp` и `nc` на macOS и сообщений Safe Mode по SSH — при применении не записаны.
- Принимает ли Safari самоподписанный сертификат на 10 лет после подтверждения исключения;
  если нет — сертификат перевыпускается на меньший срок, на правила это не влияет.
- Полное сканирование портов «снаружи» (`nmap -p-`): делалось или нет — не записано; список
  из десяти портов закрыт общим запрещающим правилом.

Замечено при подготовке, не меняется: `/ip/cloud` в заводском состоянии — `ddns-enabled=auto`
(без Back To Home имя в облаке MikroTik не регистрируется), `update-time=yes` (при включённом
клиенте NTP не действует).
