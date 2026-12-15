# Этап 12. Разбор стенда и проверка перед переключением

Написан 2026-12-15 под RouterOS 7.25.3 и Proxmox VE 9.3.1. Состояние снято перед написанием
под `claude`: `scripts/snapshot.sh` — «без изменений» у всех трёх устройств, выгрузки совпадают
с `devices/`. Временное на устройствах — ровно то, что перечислено в заметках этапа 12
(`docs/plan.md`); аренд на DHCP-сервере `setup` нет; setup-порты соединены (`rb5009/ether7` ↔
`crs310/ether8`, линк 100 Мбит/с). На сервере `dhclient` запущен ifupdown2 без повторов и без
`-1`, в `/etc/dhcp/dhclient.conf` нет `timeout` и `retry` — действуют значения по умолчанию
(60 секунд и 5 минут, `man dhclient.conf` на сервере); прошлая перезагрузка сервера — минута от
команды до старта сети (журнал).

Сверено с manual.mikrotik.com, страницы версии 7.25: `management-tools/console` (Safe Mode:
`Ctrl+X`, `Ctrl+D`, откат при обрыве — до 9 минут), `management-tools/mac-server` (MAC Telnet,
аргумент `interface`, список интерфейсов), `system-information-and-utilities/services`
(`available-from`), `getting-started/configuration-management/backup`; `cli-reference`:
`tool/mac-telnet`, `interface/bridge/port`, `system/backup/save`, `system/shutdown`,
`system/reboot`. Все выражения `find` и условие `:if` из блоков проверены на устройствах под
`claude`. Что документация не подтверждает — помечено «(не проверено)» и собрано в конце.

**Применён 2026-12-15.** По ходу применения переписан шаг 1 (см. в нём). Выгрузки после
этапа — `devices/rb5009/export.rsc` и `devices/crs310/export.rsc`; что выяснилось — раздел
«Итог применения» в конце.

Адреса и имена — из `inventory.yaml`. Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- На роутере и свитче не осталось ничего временного: setup-сети 192.168.77.0/24, её правил
  и списка `SETUP` нет; `rb5009/ether7` и `crs310/ether8` — обычные порты MAIN.
- Вход на оба устройства — только из MAIN (SSH, WinBox, WebFig); запасной вход — WinBox по MAC
  из MAIN.
- Проверено целиком: порты, матрица firewall, вид «снаружи», холодный старт всей сети. Для
  переключения остаётся переставить кабель провайдера.

## Допущения

- **`available-from` у SSH, WinBox и WebFig — только 10.77.10.0/24** на обоих устройствах;
  подсеть VPN добавит этап 15.
- **Бывшие setup-порты — как остальные порты MAIN:** PVID 10, только нетегированные кадры,
  комментарий `access MAIN`. PoE на `rb5009/ether7` уже выключен.
- **MAC-доступ проверяется дважды.** До разбора — пробой с ПК в MAIN (`scripts/mac-probe.py`:
  начало сессии без входа и объявления соседей), пока setup-порт ещё есть; после — WinBox
  с макбука в порту MAIN, с паролем: это и есть запасной вход.
- **«После перезагрузки всё поднимается само» проверяется холодным стартом:** свитч
  перезагружается, роутер выключается на 4 минуты, сервер в это время перезагружается и стартует
  без DHCP (заметка этапа 9). Ожидание: сервер получает адрес сам, не позже чем через 6 минут
  после включения роутера (не проверено — это и проверяем). Интернета на ПК не будет около
  6 минут, Wi-Fi `GS` — около 8.
- **Матрица этапа 7 повторяется без временной записи со сроком жизни:** этап 12 её механизм не
  трогает. Отметка `iot-internet` на аренде проверяется заново.
- **Сканирование «снаружи»** — десять портов, как на этапе 7; полное (`nmap -p-`) — если на
  макбуке есть `nmap`.
- **Бэкапы:** `before-stage-12` перед этапом и `after-stage-12` в конце, оба с паролем, копии —
  в `secrets/`. Старые файлы на устройствах не удаляются.
- **`inventory.yaml` и `scripts/ros.sh` от следов setup-сети чищу я при закрытии** — после
  сверки выгрузок; до тех пор они нужны для отката. (Сделано: раздела `setup_net` нет,
  `scripts/ros.sh` берёт только адрес MAIN, на один запуск его перекрывает `HOMENET_ADDRESS`.)

## До начала

- Этап 11 закрыт; ПК в `crs310/ether3`, `ssh rb5009`, `ssh crs310`, `ssh pve` входят по ключу.
- Под рукой: пароль `admin` (WinBox ключи не принимает), макбук с Ethernet-адаптером и WinBox,
  патч-корд, телефон.
- 15 минут, когда отсутствие интернета на ПК и в новом Wi-Fi никому не мешает (шаг 4). Старая
  сеть не затрагивается.
- Этот файл открыт на ПК локально: на шаге 4 интернета не будет.
- Бэкапы — в терминале ПК; пароль придумайте и сохраните вне репозитория:

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 '/system/backup/save name=before-stage-12 password=<BACKUP_PASSWORD>'
ssh crs310 '/system/backup/save name=flash/before-stage-12 password=<BACKUP_PASSWORD>'
scp rb5009:before-stage-12.backup secrets/rb5009-before-stage-12.backup
scp crs310:flash/before-stage-12.backup secrets/crs310-before-stage-12.backup
ls -l secrets/
```

Проверка: дважды `Configuration backup saved`; в `secrets/` — два новых файла по 30–40 КиБ
(имя устройства в имени копии — файлы на устройствах называются одинаково). Если `scp` ответил
ошибкой — повторите с ключом `-O` (не проверено); не помогло — идите дальше, копии на самих
устройствах есть.

## Шаги

Два терминала на ПК. В первом — сессия на устройстве, во втором — проверки.

### 1. Запасной вход по MAC — до разбора

ПК:

```
cd ~/work/dmkulazhenko/homenet
scripts/mac-probe.py
```

Скрипт с ПК (он в MAIN) начинает сессию MAC Telnet и MAC WinBox с каждым устройством, не входя
в него, и слушает объявления соседей. Шесть строк: у `rb5009` и у `crs310` — `MAC Telnet …
отвечает`, `MAC WinBox … отвечает`, `в соседях виден … интерфейс vlan10-main`.

- 1а. Все шесть строк такие — дальше.
- 1б. Есть `НЕТ ОТВЕТА` или `НЕ ВИДЕН` — **дальше не идите**: setup-порт пока остаётся запасным
  входом. Пришлите мне вывод.

**Применено 2026-12-15 — ветка 1а**, проверку выполнил Claude. В первой редакции шаг
проверял то же клиентом RouterOS — `/tool/mac-telnet <MAC> interface=vlan10-main` с роутера на
свитч и обратно. В обе стороны клиент напечатал `Trying …` и вернулся к своему приглашению
(`Welcome back!`), в журналах устройств попыток входа нет. При этом ПК из MAIN получает от
обоих устройств подтверждение сессии и видит их в соседях — не работает именно клиент
RouterOS с VLAN-интерфейса, причина не выяснена. Запасной вход — WinBox с компьютера в MAIN,
вход с паролем проверяется шагом 5.

### 2. ⚠ RB5009: убрать setup-сеть, `ether7` — в MAIN

**Сначала выньте патч-корд `rb5009/ether7` ↔ `crs310/ether8`** (целиком): если любой из этих
портов попадёт в bridge при вставленном кабеле, получится петля через trunk.

Риск шага — потерять вход на роутер. Первый терминал: `ssh rb5009`, **`Ctrl+X`**
(`[Safe Mode taken]`, в приглашении `<SAFE>`), затем блок:

```
/ip/firewall/filter/remove [find comment="setup: temporary, remove at stage 12"]
/ip/firewall/nat/remove [find comment="setup: temporary, remove at stage 12"]
/ip/dhcp-server/remove [find name=setup]
/ip/dhcp-server/network/remove [find comment="setup: temporary, remove at stage 12"]
/ip/pool/remove [find name=setup]
/ip/address/remove [find comment="setup: temporary, remove at stage 12"]
/interface/list/member/remove [find comment="setup: temporary, remove at stage 12"]
/interface/list/remove [find name=SETUP]
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=10.77.10.0/24
:if ([/interface/get ether7 running]) do={:put "STOP: ether7 link is up, port NOT added"} else={/interface/bridge/port/add bridge=bridge interface=ether7 pvid=10 frame-types=admit-only-untagged-and-priority-tagged comment="access MAIN"}
```

Что это делает: удаляет три правила firewall, masquerade, DHCP-сервер, пул, адрес и список
setup-сети; оставляет админки только адресам MAIN; добавляет `ether7` в bridge портом MAIN.
Если напечаталось `STOP: …` — кабель ещё в `ether7`: выньте и повторите последнюю строку.

Проверка, **пока Safe Mode нажат**, — во втором терминале:

```
ssh rb5009 '/interface/bridge/port/print; /ip/service/print proplist=name,available-from where !dynamic; /ip/firewall/filter/print; /ip/firewall/nat/print'
ssh rb5009 /export | grep -c -i -E 'setup|192\.168\.77'
ping -c 3 1.1.1.1
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.1/
```

- первая команда вошла — новый вход по SSH из MAIN работает;
- портов bridge семь, у `ether7` флаги `IH` и PVID 10;
- у `ssh`, `winbox`, `www-ssl` в `AVAILABLE-FROM` только 10.77.10.0/24;
- `input` — семь правил: established, drop invalid, ping, MAIN, IOT DNS/DHCP/NTP, IOT DNS over
  TCP, drop everything else; `forward` — шесть: established, drop invalid, MAIN to internet,
  MAIN to IOT, IOT to internet, drop everything else; в NAT два правила — masquerade to WAN
  и IOT NTP;
- `grep` печатает `0`; `ping` проходит; `curl` — `200`.

Всё так — в первом терминале снова **`Ctrl+X`** (`[Safe Mode released]`), затем `/quit`.
Не `Ctrl+D` — он отменяет.

Если не так:

- **Новый вход не проходит, пропал интернет или команда блока ответила ошибкой** — в первом
  терминале `Ctrl+D`: шаг отменится (при оборванной сессии — сам, в течение 9 минут). Верните
  патч-корд и пришлите мне, что видели.
- **`grep` печатает не `0`** — Safe Mode отпустите, пришлите мне вывод
  `ssh rb5009 /export | grep -n -i -E 'setup|192\.168\.77'` и идите дальше.

### 3. ⚠ CRS310: убрать setup-сеть, `ether8` — в MAIN

Патч-корд из `ether8` уже вынут. Первый терминал: `ssh crs310`, **`Ctrl+X`**, блок:

```
/ip/address/remove [find comment="setup: temporary, remove at stage 12"]
/interface/list/member/remove [find comment="setup: temporary, remove at stage 12"]
/interface/list/remove [find name=SETUP]
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=10.77.10.0/24
:if ([/interface/get ether8 running]) do={:put "STOP: ether8 link is up, port NOT added"} else={/interface/bridge/port/add bridge=bridge interface=ether8 pvid=10 frame-types=admit-only-untagged-and-priority-tagged comment="access MAIN"}
```

Проверка, **пока Safe Mode нажат**, — во втором терминале:

```
ssh crs310 '/interface/bridge/port/print; /ip/service/print proplist=name,available-from where !dynamic; /ip/address/print'
ssh crs310 /export | grep -c -i -E 'setup|192\.168\.77'
ping -c 3 1.1.1.1
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.2/
```

- портов bridge десять, у всех флаг `H`, у `ether8` — `IH`;
- у `ssh`, `winbox`, `www-ssl` — только 10.77.10.0/24; адрес один — 10.77.10.2 с флагом `D`;
- `grep` — `0`; `ping` проходит; `curl` — `200`.

Всё так — **`Ctrl+X`** (`[Safe Mode released]`), `/quit`. Не так — как в шаге 2: `Ctrl+D`
и напишите мне.

### 4. ⚠ Холодный старт: свитч, роутер, сервер

Интернет на ПК пропадёт примерно на 6 минут, Wi-Fi `GS` и `GS-IoT` — на 8, контроллер UniFi
и тестовый Home Assistant перезагрузятся.

**4.1.** Второй терминал — наблюдение (остаётся работать до конца шага):

```
echo 'время    роутер свитч сервер unifi ap1 интернет'; while :; do printf '%s   ' "$(date +%T)"; for a in 10.77.10.1 10.77.10.2 10.77.10.20 10.77.10.22 10.77.10.11 1.1.1.1; do ping -c 1 -W 1 -q "$a" >/dev/null 2>&1 && printf '+      ' || printf -- '-      '; done; echo; sleep 4; done | tee /tmp/homenet-stage12-reboot.log
```

Сейчас во всех шести столбцах `+`.

**4.2. Свитч.** Первый терминал: `ssh crs310`, `/system/reboot`, ответ `y`. Линк ПК пропадёт на
1–2 минуты. Дождитесь, пока во всех столбцах снова `+`.

**4.3. Роутер выключить, сервер перезагрузить.** Первый терминал: `ssh rb5009`,
`/system/shutdown`, ответ `y`. Когда в столбце «роутер» появился `-`:

```
ssh pve reboot
date
```

Ждите **4 минуты** от этой команды. Роутер и точка в это время выключены; в столбцах `+` только
у свитча. Сервер за это время загружается без DHCP.

**4.4. Роутер включить.** Выньте штекер питания RB5009, через 5 секунд вставьте. Дальше только
смотрите на второй терминал. Ожидаемый порядок появления `+`:

| Столбец | Когда после включения роутера |
|---|---|
| роутер, интернет | около 1 минуты |
| unifi | 1–2 минуты |
| ap1 | 2–4 минуты (точка грузится около двух минут) |
| сервер | до 6 минут: он повторяет запрос DHCP раз в 5 минут |

- 4а. Все шесть `+` — остановите наблюдение (`Ctrl+C`), дальше.
- 4б. Через 10 минут после включения роутера у сервера всё ещё `-` — он не получил адрес сам.
  Коротко нажмите кнопку питания сервера (штатное выключение), дождитесь, пока погаснет,
  включите снова: при работающем DHCP он загрузится как обычно. Идите дальше и напишите мне —
  это находка для раздела «Всё на DHCP», решать будем при закрытии.
- 4в. `-` у другого столбца дольше 10 минут: роутер — проверьте питание и индикаторы; свитч —
  передёрните его питание; ap1 — подождите ещё 5 минут. Не помогло — напишите мне, что в каких
  столбцах.
- У ПК нет интернета, хотя у роутера `+`: `ip -4 -br addr show enp4s0`; адреса нет дольше
  минуты — `nmcli device connect enp4s0`.

Пока ждёте сервер, можно начинать шаг 5.

### 5. Бывшие setup-порты и WinBox по MAC

Макбук, **Wi-Fi выключен**, кабель — в **`ether8`** свитча. Макбук:

```
ifconfig | grep 'inet 10.77'
ping -c 3 1.1.1.1
```

Адрес — 10.77.10.100–199, `ping` проходит.

Не вынимая кабель: WinBox → вкладка `Neighbors`. В списке должны быть `rb5009`
(MAC `38:32:7A:55:A6:C5`) и `crs310` (`38:32:7A:53:D4:46`). Щёлкните по **MAC-адресу** роутера
(в поле `Connect To` встанет MAC, не IP), логин `admin`, пароль, `Connect` — окно открылось.
Закройте и повторите для свитча.

Затем кабель макбука — в **`ether7`** роутера, те же две команды: адрес 10.77.10.100–199,
`ping` проходит.

- 5а. Оба порта дали адрес MAIN, WinBox по MAC вошёл на оба устройства — дальше.
- 5б. Что-то не так — идите дальше (вход по адресам работает) и напишите мне, что именно:
  какой порт не дал адрес или какое устройство не видно либо не пускает по MAC.

### 6. Матрица: IOT и MAIN

Макбук, Wi-Fi выключен, кабель — в **`ether6`** роутера. Макбук:

```
ifconfig | grep 'inet 10.77'
ping -c 3 10.77.20.1
nslookup example.com
sntp 10.77.20.1
sntp 192.0.2.123
for a in 10.77.20.1 10.77.10.1 10.77.10.2; do for p in 22 443 8291; do nc -vz -G 3 $a $p; done; done
nc -vz -G 3 10.77.10.20 8006
ping -c 3 -t 5 10.77.10.50
curl -m 5 -s -o /dev/null -w '%{http_code}\n' https://example.com
```

| Команда | Что должно быть |
|---|---|
| `ifconfig` | адрес 10.77.20.200–249 |
| `ping 10.77.20.1` | проходит |
| `nslookup` | адрес получен, сервер — 10.77.20.1 |
| оба `sntp` | строка со смещением времени; на 192.0.2.123 отвечает роутер |
| десять `nc` | `Operation timed out` — админок роутера, свитча и Proxmox из IOT нет |
| `ping 10.77.10.50` | 100% потерь — MAIN из IOT закрыт |
| `curl` | `000` — интернета нет |

ПК, адрес макбука — из его `ifconfig`:

```
ping -c 3 <адрес макбука в IOT>
ssh rb5009 '/ip/dhcp-server/lease/make-static [find server=iot mac-address=00:E0:4C:68:00:9D]; /ip/dhcp-server/lease/set [find server=iot mac-address=00:E0:4C:68:00:9D] address-lists=iot-internet comment="test: stage 12"; /ip/firewall/address-list/print'
```

`ping` проходит (MAIN → IOT открыт); в списке `iot-internet` — адрес макбука. Макбук: тот же
`curl` → `200`.

ПК:

```
ssh rb5009 '/ip/dhcp-server/lease/set [find server=iot mac-address=00:E0:4C:68:00:9D] address-lists=""; /ip/firewall/address-list/print'
```

Список пуст. Макбук: `curl` → `000`. Выньте кабель макбука и уберите тестовую аренду — ПК:

```
ssh rb5009 '/ip/dhcp-server/lease/remove [find server=iot mac-address=00:E0:4C:68:00:9D !dynamic]; /ip/dhcp-server/lease/print where !dynamic; /ip/firewall/address-list/print'
```

Остались пять закреплённых аренд (`pc`, `crs310`, `ninkear-m7`, `unifi-controller`, `ap1`),
список адресов пуст.

Если `ping` с ПК на макбук не проходит — на макбуке на время выключите «Скрытый режим»
(`Системные настройки → Сеть → Брандмауэр → Параметры`). Любое другое расхождение с таблицей —
запишите строку и идите дальше; напишите мне при закрытии.

### 7. «Снаружи»

ПК — актуальный адрес роутера в старой сети (после холодного старта мог смениться):

```
ssh rb5009 '/ip/dhcp-client/print'
```

Макбук без кабеля, **Wi-Fi включён и подключён к старому роутеру**; вместо 192.168.0.109
подставьте адрес из вывода выше:

```
ping -c 3 192.168.0.109
for p in 21 22 23 53 80 443 2000 8291 8728 8729; do nc -vz -G 2 192.168.0.109 $p; done
nslookup -timeout=3 example.com 192.168.0.109
sntp 192.168.0.109
```

- `ping` проходит;
- все десять `nc` — `Operation timed out`;
- `nslookup` и `sntp` — без ответа.

Если на макбуке есть `nmap`: `nmap -Pn -T4 -p- 192.168.0.109` — открытых портов нет (несколько
минут). Делали или нет — напишите при закрытии.

### 8. Wi-Fi, сервисы, бэкапы, выгрузка

Телефон: в `GS` — страница в браузере открывается; в `GS-IoT` — подключается, страница не
открывается. В контроллере (`https://10.77.10.22:11443/`, `UniFi Devices`) точка `ap1` —
`Online`.

ПК:

```
cd ~/work/dmkulazhenko/homenet
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.20:8006/
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.22:11443/
ping -c 2 -W 1 192.168.77.1
ssh-keygen -R 192.168.77.1
ssh-keygen -R 192.168.77.2
sed -i 's/^# homenet: RB5009 и CRS310 по адресам MAIN.*/# homenet: RB5009 и CRS310 по адресам MAIN/' ~/.ssh/config
ssh rb5009 '/system/backup/save name=after-stage-12 password=<BACKUP_PASSWORD>'
ssh crs310 '/system/backup/save name=flash/after-stage-12 password=<BACKUP_PASSWORD>'
scp rb5009:after-stage-12.backup secrets/rb5009-after-stage-12.backup
scp crs310:flash/after-stage-12.backup secrets/crs310-after-stage-12.backup
ls -l secrets/
scripts/snapshot.sh
git diff --stat
```

- оба `curl` — `200` (контроллеру после загрузки VM нужно несколько минут);
- `ping 192.168.77.1` — 100% потерь: setup-адреса больше нет;
- дважды `Configuration backup saved`; в `secrets/` — файлы `…-after-stage-12.backup`;
- `rb5009: обновлён …`, `crs310: обновлён …`, `ninkear-m7: без изменений`; в `git diff --stat` —
  два `export.rsc`.

Напишите «закрываем этап» и что видели в развилках: 4а–4в (и через сколько минут вернулся
сервер), 5а или 5б, расхождения шага 6, делался ли `nmap`. Выгрузки, журналы, аренды, счётчики
и `/tmp/homenet-stage12-reboot.log` я сверю сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 12.

| Проверка | Где |
|---|---|
| В выгрузках и в `inventory.yaml` нет следов setup-сети | шаги 2, 3 и 8 (`grep` — `0`); `inventory.yaml` и `scripts/ros.sh` чищу я при закрытии |
| Сверка `devices/` с `inventory.yaml` и `docs/design.md` | делаю я при закрытии; перед этапом расхождений нет |
| Бывшие setup-порты выдают MAIN | шаг 5 |
| Матрица этапа 7 заново, включая «снаружи» | шаги 6 и 7; MAIN → интернет и админки — шаги 2, 3 и 8 |
| MAC-доступ из MAIN находит оба устройства | шаги 1 и 5 |
| После перезагрузки всё поднимается само | шаг 4, затем шаги 5–8 идут уже после холодного старта |
| Полные бэкапы с паролем вне git | шаг 8 |

В diff `devices/rb5009/export.rsc` ожидается:

- исчезли: список `SETUP` и оба его упоминания в `/interface list member`; сеть DHCP
  192.168.77.0/24, пул `setup`, сервер `setup`; адрес 192.168.77.1/24; правило `input`
  с `in-interface-list=SETUP`, два правила `forward` и masquerade с комментарием
  `setup: temporary…`;
- `/ip service` — у `ssh`, `www-ssl`, `winbox` `available-from=10.77.10.0/24`;
- `/interface bridge port` — новая строка `ether7`: `pvid=10`,
  `frame-types=admit-only-untagged-and-priority-tagged`, комментарий `access MAIN`.

В diff `devices/crs310/export.rsc`: исчезли список `SETUP`, оба его упоминания в
`/interface list member` и адрес 192.168.77.2/24 (раздел `/ip address` целиком); `/ip service` —
`available-from=10.77.10.0/24`; `/interface bridge port` — новая строка `ether8`.

## Откат

Шаги 2 и 3 по отдельности отменяет `Ctrl+D` в Safe Mode.

Полный возврат к состоянию до этапа — бэкап, снятый в «До начала»; устройство при этом
перезагружается. С ПК в MAIN, в сессии на устройстве:

```
/system/backup/load name=before-stage-12 password=<BACKUP_PASSWORD>
```

на свитче — `name=flash/before-stage-12`. После загрузки обоих верните патч-корд
`rb5009/ether7` ↔ `crs310/ether8` (не раньше: до отката оба порта в bridge) и на ПК:
`git checkout devices/`. Тестовая аренда шага 6, если бэкап загружен после неё, исчезнет сама.

Если устройство недоступно по SSH:

- WebFig под `admin` с паролем — `https://10.77.10.1/` (роутер), `https://10.77.10.2/` (свитч),
  команды — в `Terminal`;
- WinBox с макбука по MAC: макбук в любой порт MAIN (`crs310/ether4`–`ether8`,
  `rb5009/ether7`), вкладка `Neighbors`;
- крайний случай — сброс кнопкой и загрузка бэкапа `before-stage-12` из `secrets/`
  (через WinBox по MAC: `Files`, затем `/system/backup/load`).

Интернет ПК от разбора стенда не зависит: он идёт через `crs310/ether3` → trunk → роутер.

## Итог применения (2026-12-15)

Владелец прошёл гайд и сообщил, что всё прошло по основным веткам развилок. Что снято Claude
под `claude` через `scripts/ros.sh` и `scripts/pve.sh`, с ПК и из журналов:

- **Выгрузки.** Diff обоих `export.rsc` — ожидаемое из раздела «Проверка этапа»; слов `setup`
  и `192.168.77` в `devices/` нет. Сверх ожидаемого: строка `www-ssl` в `/ip service`
  переехала выше `reverse-proxy` (порядок вывода, значения те же). Тестовая аренда шага 6
  сначала осталась на роутере — см. ниже; в итоговой выгрузке её нет.
- **Bridge.** На роутере семь портов, на свитче десять, у всех флаг `H`; `ether7` и `ether8` —
  PVID 10, только нетегированные кадры. Списки интерфейсов: на роутере `WAN`, `MAIN`, `IOT`,
  `MGMT`, на свитче `MGMT`; в `MGMT` — только `vlan10-main`. У свитча один адрес — 10.77.10.2.
- **Firewall и сервисы.** `input` — семь правил, `forward` — шесть, NAT — два, в порядке из
  шага 2. `ssh`, `winbox`, `www-ssl` на обоих устройствах — только 10.77.10.0/24; с ПК
  `https://10.77.10.1/` и `https://10.77.10.2/` — `200`, 192.168.77.1 не отвечает.
- **Холодный старт (шаг 4), по `/tmp/homenet-stage12-reboot.log` и журналам.** Свитч
  перезагружался 67 секунд (14:29:33–14:30:40), адрес взял сам. Роутер выключен в 14:31:39,
  ответил в 14:36:55 — 5 минут 16 секунд; интернета на ПК не было 5 минут 8 секунд. Свитч всё
  это время отвечал по адресу из прежней аренды, ПК адрес не терял. Точка `ap1` ответила
  в 14:37:02, сервер и VM контроллера — в 14:37:32. Адрес WAN после старта тот же —
  192.168.0.109.
- **Сервер без DHCP.** Сеть стартовала в 14:32:52, `dhclient` — в 14:32:55; в 14:33:56 —
  `vmbr0: dhclient: timeout failed to detect new ip addresses` (61 секунда), загрузка пошла
  дальше, VM 100 и 122 запущены в 14:34:02–14:34:05 без адреса у хоста. Адрес 10.77.10.20
  появился в 14:37:31 — `dhclient` повторил запрос сам, через 3 минуты 35 секунд после отказа
  и через 40 секунд после того, как роутер начал отвечать. Ветка 4а; статика не нужна.
- **Бывшие setup-порты (шаг 5).** Макбук в `crs310/ether8` (линк с 14:38:42) и в
  `rb5009/ether7` (с 14:42:02) оба раза получил 10.77.10.100 на сервере `main`.
- **WinBox по MAC.** В журналах обоих устройств — входы `admin` «from 00:E0:4C:68:00:9D via
  winbox» (адрес входа — MAC макбука): на роутер в 14:41:30 и 14:42:25, на свитч в 14:41:39
  и 14:42:18. `scripts/mac-probe.py` после этапа — шесть строк «отвечает» и «виден».
- **Матрица (шаг 6).** Макбук в `ether6` получил 10.77.20.201 на сервере `iot`; отметка
  `iot-internet` поставлена в 14:44:42 и снята в 14:44:58. Счётчики после проверок ненулевые:
  MAIN → IOT — 3 пакета, IOT → интернет — 43, перенаправление NTP — 3, IOT → роутер (DNS, DHCP,
  NTP) — 105. Список `iot-internet` пуст.
- **Тестовая аренда шага 6 после прохода осталась на роутере** (10.77.20.201, комментарий
  `test: stage 12`, без `iot-internet`): команды удаления в истории роутера не было — это
  было единственное расхождение выгрузки с ожидаемым. Владелец удалил аренду при закрытии
  (15:01:50); закреплённых аренд пять, как в `inventory.yaml`.
- **Wi-Fi и сервисы.** `ap1` — аренда 10.77.10.11, линк 1 Гбит/с, PoE 5,7 Вт; в арендах после
  старта — клиенты `GS` (MAIN) и `GS-IoT` (IOT). Контроллер отвечает (`/api/system`), веб
  Proxmox — `200`. Время на роутере и свитче синхронизировано.
- **Бэкапы.** На роутере — `before-stage-12.backup` и `after-stage-12.backup`, на свитче — они
  же в `flash/`; в `secrets/` на ПК — четыре копии с именем устройства. `after-stage-12`
  роутера переснят в 15:01:51, после удаления тестовой аренды. `~/.ssh/config`
  и `known_hosts` на ПК от setup-адресов очищены.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: вывод команд
на макбуке (IOT и «снаружи»), ping между ПК и макбуком, сообщения Safe Mode, телефон в `GS`
и `GS-IoT`, статус `ap1` в контроллере, делался ли `nmap`.

## Не проверено

Часть закрыта применением — см. «Итог применения». Осталось без ответа:

- Почему клиент `/tool/mac-telnet` с `interface=vlan10-main` не соединяется ни в одну сторону
  (шаг 1): запасному входу это не мешает, с setup-порта не проверялось.
- Вызывает ли добавление порта в bridge с hardware offload краткий перерыв на остальных
  портах: проверки шагов 2 и 3 прошли, отдельно не измерялось.
- Полное сканирование портов «снаружи» (`nmap -p-`): делалось или нет — не записано.
- Загрузка свитча при выключенном роутере: в шаге 4 свитч перезагружался при работающем DHCP.
- Работает ли `scp` с RouterOS 7.25 без ключа `-O` — при применении не записано.
- Вид вывода `sntp`, `nc` и WinBox на macOS и поведение RB5009 после `/system/shutdown` — при
  применении не записаны.
