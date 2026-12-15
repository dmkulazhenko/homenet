# Этап 8. CRS310: VLAN и trunk

Написан 2026-12-15 под RouterOS 7.25.3. Состояние обоих устройств снято перед написанием:
выгрузки совпадают с `devices/rb5009/export.rsc` и `devices/crs310/export.rsc`; на свитче —
плоский bridge из девяти портов с hardware offload, `vlan-filtering=no`, `igmp-snooping=no`,
сервисы заводские, сертификатов и DHCP-клиента нет; на роутере у ПК динамическая аренда
10.77.10.101 на сервере `main`, статических аренд нет. Команды сверены с manual.mikrotik.com,
страницы версии 7.25: `bridging-and-switching/marvell-prestera-switch-chip-features`,
`bridging-and-switching/user-guides/bridge-vlan-table`, `system-information-and-utilities/ntp`,
`firewall-and-quality-of-service/firewall/nat`, `getting-started/configuration-management/backup`,
`cli-reference/ip/dhcp-client`, `cli-reference/ip/dhcp-server/lease`; сервисы, MAC-доступ
и сертификат — те же команды, что применены на роутере в гайде 07. Выражения `find` из блоков
проверены на устройствах под `claude`. Что документация не подтверждает — помечено
«(не проверено)» и собрано в конце.

**Применён 2026-12-15.** Выгрузки после этапа — `devices/crs310/export.rsc`
и `devices/rb5009/export.rsc`; что выяснилось — раздел «Итог применения» в конце.

Адреса и имена — из `inventory.yaml`. Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- Свитч работает по дизайну: `ether1` — trunk к `rb5009/ether1` (MAIN и IOT с тегом),
  `ether2` — порт Proxmox (MAIN без тега, IOT с тегом), остальные порты bridge — MAIN.
- Адрес свитча — 10.77.10.2, аренда в MAIN; шлюз, DNS и время он берёт из неё же. Из сервисов
  остаются SSH, WinBox и WebFig по HTTPS (`https://10.77.10.2/`).
- Основной ПК — в `crs310/ether3`, в MAIN, с закреплённым адресом 10.77.10.50.
- `ssh rb5009`, `ssh crs310` и скрипты ходят по адресам MAIN; setup-порты остаются запасным
  входом до этапа 12.

Кабели после этапа:

```
старый роутер ─ ether8 RB5009 ether1 ═══ trunk ═══ ether1 CRS310 ether3 ─ основной ПК
                              ether7 ── setup-сеть ── ether8
```

## Допущения

- **Два временных правила на RB5009** — разрешение `forward` MAIN → setup-сеть и masquerade
  в сторону setup-сети, оба с комментарием `setup: temporary, remove at stage 12`. Это ответ на
  заметку из `docs/status.md`: без первого ПК в MAIN не достаёт до 192.168.77.2. Без второго
  доступ сломался бы, как только свитч получит адрес в MAIN: ответ ушёл бы на ПК напрямую, мимо
  роутера, и роутер отбросил бы продолжение соединения как `invalid` (по устройству conntrack,
  не проверено). С masquerade свитч видит запрос от 192.168.77.1 и отвечает через setup-порт —
  запасной вход не зависит от маршрутов и VLAN на свитче. Оба правила живут до этапа 12.
- **Временные маршрут по умолчанию и DNS через setup-сеть со свитча убираются сейчас** (вопрос
  из плана): шлюз и DNS он получает арендой MAIN, как в дизайне. Запасному входу они не нужны.
- **Клиент NTP на свитче включён**, сервер приходит из аренды (10.77.10.1). Дизайн этого не
  требует; так у свитча верные часы в журнале без выхода в интернет.
- **Firewall на свитче не заводится:** по дизайну фильтрует роутер. Адреса в IOT у свитча нет,
  в VLAN 20 его CPU не состоит; сервисы ограничены `available-from` — MAIN и setup-сеть
  (подсеть VPN добавит этап 15).
- **Сервисы, MAC-доступ, соседи — по образцу роутера** (гайд 07): список `MGMT` (`vlan10-main`
  и, временно, `ether8`), самоподписанный сертификат `webfig` (RSA 2048, 10 лет, имя
  `crs310.home.xionix.xyz`, адрес 10.77.10.2), TLS 1.2, REST API, MAC ping и bandwidth server
  выключены. Список `SETUP` на свитче остаётся до этапа 12, хотя после этапа им ничто не
  пользуется.
- **Порты MAIN принимают только нетегированные кадры**, как `ether6` на роутере. Комментарии
  у портов и аренд — имена из `inventory.yaml`.
- **IOT на свитче проверяется по таблице VLAN и по MAC макбука за trunk.** Устройство с тегом
  в `ether2` появится на этапе 9 — там проверка с гостем Proxmox.
- **Бэкап свитча сохраняется в `flash/`**: в `/file/print` у CRS310 есть диск `flash`, а корень
  у таких устройств — память, файл из корня не пережил бы перезагрузку (не проверено). Копии
  бэкапов обоих устройств кладутся на ПК в `secrets/` (в `.gitignore`).
- **Проверка «из IOT админка свитча закрыта» — макбуком** в `rb5009/ether6`, как на этапе 7.

## До начала

- Этап 7 закрыт. Основной ПК в `crs310/ether3`, `ssh rb5009` и `ssh crs310` входят по ключу.
- Макбук с Ethernet-адаптером и патч-корд до RB5009 (шаг 5). Порты `ether1`–`ether6` RB5009
  свободны.
- Сейчас линк ПК — 100 Мбит/с вместо 2,5 Гбит/с: упал после перестановок этапа 7 (журнал
  свитча, 10:09). Кабель ПК на шаге 6 вставьте до щелчка; скорость там проверяется.
- Бэкап — в терминале ПК; пароль придумайте и сохраните вне репозитория:

```
cd ~/work/dmkulazhenko/homenet
ssh crs310 '/system/backup/save name=flash/before-stage-08 password=<BACKUP_PASSWORD>; /file/print'
scp crs310:flash/before-stage-08.backup rb5009:before-stage-07.backup secrets/
ls -l secrets/*.backup
```

Проверка: ответ `Configuration backup saved`, в списке файлов — `flash/before-stage-08.backup`;
в `secrets/` два файла. Если `scp` ответил ошибкой — повторите с ключом `-O` (не проверено);
не помогло — идите дальше, копия на самом свитче есть.

## Шаги

Два терминала на ПК. В первом — сессия на устройстве, в неё вставляются блоки. Второй — для
проверок. До шага 6 `ssh crs310` ходит на адрес setup-порта 192.168.77.2.

### 1. RB5009: аренды и временные правила

В первом терминале `ssh rb5009`, затем блок:

```
/ip/dhcp-server/lease/remove [find server=main dynamic mac-address=10:FF:E0:2E:11:D9]
/ip/dhcp-server/lease/add server=main mac-address=10:FF:E0:2E:11:D9 address=10.77.10.50 comment=pc
/ip/dhcp-server/lease/add server=main mac-address=38:32:7A:53:D4:46 address=10.77.10.2 comment=crs310
/ip/firewall/filter/add chain=forward action=accept in-interface-list=MAIN out-interface-list=SETUP place-before=[find comment="forward: drop everything else"] comment="setup: temporary, remove at stage 12"
/ip/firewall/nat/add chain=srcnat action=masquerade out-interface-list=SETUP comment="setup: temporary, remove at stage 12"
/ip/dhcp-server/lease/print
/ip/firewall/filter/print where chain=forward
/ip/firewall/nat/print
```

Что это делает: закрепляет адреса за ПК и свитчем; разрешает из MAIN ходить на setup-адрес
свитча. Ничего работающего не меняет.

Проверка: в арендах две строки без флага `D` — 10.77.10.50 (`pc`) и 10.77.10.2 (`crs310`);
в `forward` новое правило стоит перед `drop everything else`; в NAT три правила. Сессию
закройте: `/quit`.

### 2. ⚠ Кабели: ПК — в MAIN роутера, trunk и setup-порт

Интернет на ПК моргнёт. Если на любом из подшагов что-то не работает дольше минуты — верните
кабели как были (ПК в `crs310/ether3`, uplink в `rb5009/ether7`, патч-корд в `crs310/ether7`)
и напишите мне.

**2.1.** Кабель ПК — из `crs310/ether3` в **`ether2`** RB5009. ПК:

```
ip -4 -br addr show enp4s0
ping -c 3 1.1.1.1
nmcli -f DHCP4 device show enp4s0 | grep -i ntp
ssh rb5009 /system/identity/print
ssh crs310 /system/identity/print
```

- адрес ПК — 10.77.10.50; `ping` проходит; в строке `nmcli` — `ntp_servers = 10.77.10.1`;
- `name: rb5009` и `name: crs310` — setup-адреса обоих устройств из MAIN доступны.

Развилка по адресу ПК:

- 2а. 10.77.10.50 — дальше.
- 2б. Адрес из пула (10.77.10.100–199) — закреплённая аренда не подошла. Этапу это не мешает:
  идите дальше и пришлите мне при закрытии вывод
  `ssh rb5009 '/ip/dhcp-server/lease/print detail where server=main'`.

**2.2.** Два кабеля:

1. кабель, который идёт из `crs310/ether1`: на роутере из `ether7` — в **`ether1`**;
2. патч-корд из `crs310/ether8`: второй конец из `crs310/ether7` — в **`ether7`** RB5009.

Важен результат: `rb5009/ether1` ↔ `crs310/ether1`, `rb5009/ether7` ↔ `crs310/ether8`,
`crs310/ether7` пуст. Не хватает длины — возьмите любые другие кабели.

ПК:

```
ssh crs310 /system/identity/print
ssh rb5009 '/interface/ethernet/monitor ether1,ether7 once; /ip/neighbor/print'
```

- `name: crs310`;
- у обоих портов `status: link-ok`; `rate` у `ether1` — `2.5Gbps`, у `ether7` — `1Gbps`;
  в соседях — `crs310` на `ether7`.

Если у `ether1` скорость ниже 2,5 Гбит/с — кабель двухпарный или плохо вставлен. Работать
будет; замените, когда удобно, и напишите мне при закрытии.

### 3. ⚠ CRS310: VLAN, адрес в MAIN

Риск — потерять вход на свитч. В первом терминале `ssh crs310` и **`Ctrl+X`**:
`[Safe Mode taken]`, в приглашении — `<SAFE>`. Если связь оборвётся, свитч сам отменит всё
введённое после этого. По мануалу при включении VLAN filtering bridge перезапускается — сессия
может замереть на несколько секунд (не проверено). Затем блок:

```
/interface/bridge/port/set [find interface=ether1] frame-types=admit-only-vlan-tagged comment="trunk: rb5009"
/interface/bridge/port/set [find interface=ether2] pvid=10 comment="hybrid: ninkear-m7"
/interface/bridge/port/set [find interface=ether3] pvid=10 frame-types=admit-only-untagged-and-priority-tagged comment="access MAIN: pc"
/interface/bridge/port/set [find where interface~"^(ether[4-7]|sfp-sfpplus[12])\$"] pvid=10 frame-types=admit-only-untagged-and-priority-tagged comment="access MAIN"
/interface/bridge/vlan/add bridge=bridge vlan-ids=10 tagged=bridge,ether1 comment=MAIN
/interface/bridge/vlan/add bridge=bridge vlan-ids=20 tagged=ether1,ether2 comment=IOT
/interface/vlan/add name=vlan10-main interface=bridge vlan-id=10
/interface/bridge/set bridge frame-types=admit-only-vlan-tagged vlan-filtering=yes
/ip/route/remove [find where static and dst-address=0.0.0.0/0]
/ip/dns/set servers=""
/ip/dhcp-client/add interface=vlan10-main comment=MAIN disabled=no
/system/ntp/client/set enabled=yes
```

Что это делает: `ether1` — trunk, `ether2` — MAIN без тега и IOT с тегом, остальные порты
bridge — MAIN; включает VLAN filtering; убирает временные маршрут и DNS через setup-сеть;
свитч получает адрес, шлюз, DNS и сервер времени арендой в MAIN. `ether8` не трогается.

Проверка, **пока Safe Mode нажат**, — через 10 секунд во втором терминале:

```
ssh crs310 '/interface/bridge/port/print; /interface/bridge/vlan/print; /ip/dhcp-client/print; /ip/route/print; :put [/ip/dns/get dynamic-servers]; /ping 1.1.1.1 count=3; :put [:resolve mikrotik.com]'
ping -c 3 10.77.10.2
```

- команда вошла — setup-порт работает;
- девять портов, у каждого флаг `H`; PVID: `ether1` — 1, у остальных — 10;
- таблица VLAN: строки VLAN 10 (в `CURRENT-TAGGED` — `bridge` и `ether1`) и VLAN 20
  (`ether1`); порты без линка в этих столбцах не показываются;
- клиент DHCP — `bound`, адрес 10.77.10.2/24; маршрут `0.0.0.0/0` — через 10.77.10.1 с флагом
  `D`, маршрута через 192.168.77.1 нет; строка DNS — 10.77.10.1;
- `ping` со свитча проходит, последняя строка — IP-адрес; `ping` свитча с ПК проходит.

Всё так — в первом терминале снова **`Ctrl+X`**: `[Safe Mode released]`. Не `Ctrl+D` — он
отменяет. Сессию не закрывайте.

Если не так:

- **Новый вход не проходит дольше минуты или команда блока ответила ошибкой** — в первом
  терминале `Ctrl+D` (или закройте его): шаг отменится. Пришлите мне, что видели.
- **Клиент DHCP дольше полминуты `searching...`** — VLAN 10 не доходит по trunk. Соберите
  `ssh rb5009 '/interface/bridge/vlan/print; /log/print where topics~"dhcp"'` и
  `ssh crs310 '/interface/bridge/vlan/print; /interface/bridge/host/print'`, затем `Ctrl+D`
  и пришлите мне.
- 3б. **Адрес свитча из пула (10.77.10.100–199), остальное в порядке** — Safe Mode отпустите
  (`Ctrl+X`) и перевесьте аренду на MAC, который показал свитч:

```
ssh rb5009 '/ip/dhcp-server/lease/print where server=main'
ssh rb5009 '/ip/dhcp-server/lease/set [find comment=crs310] mac-address=<MAC из строки с именем crs310>; /ip/dhcp-server/lease/remove [find server=main dynamic host-name=crs310]'
ssh crs310 '/ip/dhcp-client/release [find]; :delay 5s; /ip/dhcp-client/print'
```

  Адрес стал 10.77.10.2 — дальше; напишите мне об этом при закрытии.
- **У портов нет флага `H`** — Safe Mode отпустите, продолжайте, напишите мне при закрытии.

### 4. ⚠ CRS310: сервисы управления

В той же сессии `ssh crs310`, Safe Mode отпущен:

```
/interface/list/add name=MGMT comment="MAC access and neighbor discovery"
/interface/list/member/add list=MGMT interface=vlan10-main
/interface/list/member/add list=MGMT interface=ether8 comment="setup: temporary, remove at stage 12"
/certificate/add name=webfig common-name=crs310.home.xionix.xyz subject-alt-name=DNS:crs310.home.xionix.xyz,IP:10.77.10.2 days-valid=3650
/certificate/sign webfig
/certificate/print
```

Проверка: `sign` отвечает `progress: done` (на свитче — до полуминуты); в таблице сертификат
`webfig` с флагом `K`.

Риск следующего блока — потерять вход по SSH. Нажмите **`Ctrl+X`** (`<SAFE>`), затем:

```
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

Что это делает: выключает Telnet, FTP, HTTP, API и reverse-proxy; включает WebFig по HTTPS;
ограничивает SSH, WinBox и WebFig адресами MAIN и setup-сети; MAC-доступ и обнаружение
соседей — MAIN и setup-порт.

Проверка, **пока Safe Mode нажат**, — во втором терминале:

```
cd ~/work/dmkulazhenko/homenet
ssh crs310 '/ip/service/print proplist=name,port,available-from,certificate where !dynamic'
HOMENET_ADDRESS_SOURCE=main scripts/ros.sh crs310 /system/identity/print
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.2/
curl --noproxy '*' -s -m 5 -o /dev/null -w '%{http_code}\n' http://10.77.10.2/
```

- первая команда вошла — вход через setup-порт работает; флаг `X` у `ftp`, `telnet`, `www`,
  `reverse-proxy`, `api`, `api-ssl`; у `ssh`, `winbox`, `www-ssl` в `AVAILABLE-FROM` —
  10.77.10.0/24 и 192.168.77.0/24, у `www-ssl` сертификат `webfig`;
- `name: crs310` — SSH на адрес MAIN работает;
- первый `curl` — `200` (или `30x`), второй — `000`.

Всё так — в первом терминале **`Ctrl+X`** (`[Safe Mode released]`), затем `/quit`.

Если не так:

- **Ни один из двух входов по SSH не проходит** — `Ctrl+D`: блок отменится. Пришлите мне, что
  видели.
- **Один вход работает, другой нет** — Safe Mode отпустите, идите дальше и напишите мне:
  доступ есть, чинится без спешки.
- **HTTPS не отвечает (`000`), остальное в порядке** — в первом терминале верните HTTP:
  `/ip/service/enable [find where !dynamic and name="www"]`, отпустите Safe Mode, продолжайте
  и напишите мне при закрытии.

### 5. Проверка из IOT

Макбук — в **`ether6`** RB5009, **Wi-Fi на макбуке выключен**. Макбук:

```
ifconfig | grep 'inet 10.77'
ping -c 3 -t 5 10.77.10.2
nc -vz -G 3 10.77.10.2 22
nc -vz -G 3 10.77.10.2 443
nc -vz -G 3 10.77.10.2 8291
```

Адрес — 10.77.20.200–249; `ping` — 100% потерь; три `nc` — `Operation timed out`.

Пока макбук включён, на ПК:

```
ssh crs310 '/interface/bridge/host/print where vid=20'
```

В таблице — MAC макбука `00:E0:4C:68:00:9D` на `ether1`: VLAN 20 доходит до свитча по trunk
(вид таблицы не проверен; пусто — не останавливайтесь, напишите мне при закрытии). Кабель
макбука выньте.

### 6. ⚠ ПК — в свой порт свитча, адреса MAIN в скриптах

Кабель ПК — из `rb5009/ether2` в **`ether3`** свитча, до щелчка. Интернет моргнёт. Если через
минуту адреса или интернета нет — верните кабель в `rb5009/ether2` и пришлите мне вывод
`ssh crs310 '/interface/bridge/port/print; /interface/bridge/vlan/print; /interface/bridge/host/print'`.

ПК:

```
cd ~/work/dmkulazhenko/homenet
ip -4 -br addr show enp4s0
cat /sys/class/net/enp4s0/speed
ping -c 3 1.1.1.1
sed -i 's/^\(  address_source: \)setup /\1main  /' inventory.yaml
sed -i -e 's/^# homenet: .*/# homenet: RB5009 и CRS310 по адресам MAIN; setup-адреса 192.168.77.1 и .2 — до этапа 12/' -e 's/HostName 192\.168\.77\.1$/HostName 10.77.10.1/' -e 's/HostName 192\.168\.77\.2$/HostName 10.77.10.2/' ~/.ssh/config
sed 's/^rb5009 /10.77.10.1 /' devices/rb5009/known_hosts >> ~/.ssh/known_hosts
sed 's/^crs310 /10.77.10.2 /' devices/crs310/known_hosts >> ~/.ssh/known_hosts
ssh rb5009 /system/identity/print
ssh crs310 '/system/identity/print; /interface/bridge/port/print; /interface/bridge/vlan/print; /system/ntp/client/print'
HOMENET_ADDRESS_SOURCE=setup scripts/ros.sh rb5009 /system/identity/print
HOMENET_ADDRESS_SOURCE=setup scripts/ros.sh crs310 /system/identity/print
scripts/snapshot.sh
git diff --stat
```

Что это делает: переключает скрипты (`inventory.yaml`) и `ssh rb5009` / `ssh crs310`
(`~/.ssh/config`) на адреса MAIN; ключи хостов для новых адресов берутся из репозитория,
вопроса о подлинности не будет; снимает выгрузки.

Проверка:

- адрес ПК — 10.77.10.50; скорость — `2500`; `ping` проходит;
- четыре раза имя устройства: `rb5009`, `crs310` (по адресам MAIN), `rb5009`, `crs310` (по
  setup-адресам);
- у `ether3` свитча флаг `H` без `I`; у VLAN 10 в `CURRENT-UNTAGGED` — `ether3` (в той же
  строке или в отдельной с флагом `D`); NTP — `status: synchronized` (если `waiting` —
  нормально, сверю при закрытии);
- `rb5009: обновлён …`, `crs310: обновлён …`; в `git diff --stat` — оба `export.rsc`
  и `inventory.yaml`.

Скорость `100` или `1000` — переткните кабель ПК с обоих концов; не помогло — замените кабель,
когда удобно. Этап это не останавливает, напишите мне при закрытии.

Напишите «закрываем этап» и что видели в развилках (2а или 2б, 3б, скорости линков) —
выгрузки, bridge, сервисы и аренды я сверю сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 8.

| Проверка | Где |
|---|---|
| ПК в своём порту свитча — закреплённый адрес MAIN, интернет | шаг 6; модель и MAC ПК в `inventory.yaml` уже записаны |
| Свитч получил закреплённый адрес; админка из MAIN открывается, из IOT — нет | шаги 3, 4 и 5 |
| Hardware offload активен, IGMP snooping выключен; лишние сервисы выключены | шаги 3 и 4; IGMP snooping сверяю я |
| `snapshot.sh` снимает оба устройства по адресам MAIN | шаг 6 |
| Setup-порты обоих устройств отвечают | шаг 6, две команды с `HOMENET_ADDRESS_SOURCE=setup` |

В diff `devices/crs310/export.rsc` ожидаются:

- `/interface bridge` — у `bridge` добавились `frame-types=admit-only-vlan-tagged`
  и `vlan-filtering=yes`; `/interface vlan` — `vlan10-main` (`vlan-id=10`) на `bridge`;
- `/interface bridge port` — `ether1`: `frame-types=admit-only-vlan-tagged`, комментарий
  `trunk: rb5009`; `ether2`: `pvid=10`, `hybrid: ninkear-m7`; остальные семь: `pvid=10`
  и `frame-types=admit-only-untagged-and-priority-tagged`, `access MAIN` (у `ether3` —
  `access MAIN: pc`);
- `/interface bridge vlan` — `vlan-ids=10 tagged=bridge,ether1` и `vlan-ids=20
  tagged=ether1,ether2`;
- `/interface list` — `MGMT`; `/interface list member` — `vlan10-main` и `ether8`
  (с комментарием `setup: temporary…`) в `MGMT`;
- `/ip dhcp-client` — клиент на `vlan10-main` с комментарием `MAIN`;
- исчезли раздел `/ip dns` и раздел `/ip route`;
- `/ip neighbor discovery-settings`, `/tool mac-server`, `/tool mac-server mac-winbox` —
  `MGMT` вместо `SETUP`; `/tool mac-server ping` и `/tool bandwidth-server` — `enabled=no`;
- `/ip service` и `/ip service webserver` — как на роутере после этапа 7;
- `/system ntp client` — `set enabled=yes`.

В diff `devices/rb5009/export.rsc`: `/ip dhcp-server lease` — две аренды (`pc`, `crs310`);
`/ip firewall filter` — правило MAIN → `SETUP` перед запретом; `/ip firewall nat` — masquerade
с `out-interface-list=SETUP`.

## Откат

Шаги 3 и 4 по отдельности отменяет `Ctrl+D` в Safe Mode. Полный возврат к состоянию до этапа,
ПК в это время в MAIN (`rb5009/ether2` или `crs310/ether3`):

**Свитч.** `ssh -o HostName=192.168.77.2 crs310`, `Ctrl+X`, блок, из второго терминала
`ssh -o HostName=192.168.77.2 crs310 /system/identity/print`, снова `Ctrl+X`:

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
/interface/list/member/remove [find list=MGMT]
/interface/list/remove [find name=MGMT]
/certificate/remove [find name=webfig]
/system/ntp/client/set enabled=no
/ip/dhcp-client/remove [find interface=vlan10-main]
/ip/route/add dst-address=0.0.0.0/0 gateway=192.168.77.1 comment="setup: temporary, remove at stage 12"
/ip/dns/set servers=192.168.77.1
/interface/bridge/set bridge vlan-filtering=no frame-types=admit-all
/interface/vlan/remove [find name=vlan10-main]
/interface/bridge/vlan/remove [find bridge=bridge dynamic=no]
/interface/bridge/port/set [find bridge=bridge] pvid=1 frame-types=admit-all comment=""
```

Строка `bandwidth-server` может ответить отказом из-за device-mode — это не мешает.

**Кабели.** Uplink на роутере из `ether1` — в `ether7`; патч-корд из `rb5009/ether7` —
в `crs310/ether7`; ПК — в `crs310/ether3`. ПК снова в setup-сети.

**ПК и роутер:**

```
cd ~/work/dmkulazhenko/homenet
sed -i 's/^\(  address_source: \)main  /\1setup /' inventory.yaml
sed -i -e 's/HostName 10\.77\.10\.1$/HostName 192.168.77.1/' -e 's/HostName 10\.77\.10\.2$/HostName 192.168.77.2/' ~/.ssh/config
ssh rb5009 '/ip/firewall/filter/remove [find chain=forward in-interface-list=MAIN out-interface-list=SETUP]; /ip/firewall/nat/remove [find chain=srcnat out-interface-list=SETUP]; /ip/dhcp-server/lease/remove [find server=main !dynamic]'
git checkout devices/rb5009/export.rsc devices/crs310/export.rsc
```

Если свитч недоступен по SSH:

- WebFig под `admin` с паролем — `https://192.168.77.2/` (до шага 4 — `http://`), блок
  в `Terminal`. С ПК в MAIN он открывается через временные правила роутера;
- WinBox с макбука по MAC: макбук — в `crs310/ether8` вместо кабеля к роутеру, вкладка
  `Neighbors`;
- вернуть бэкап (свитч перезагрузится в состояние до этапа; кабели — как в «Откате»):
  `/system/backup/load name=flash/before-stage-08 password=<BACKUP_PASSWORD>`;
- крайний случай — сброс кнопкой и повтор гайдов 04, 05 (часть про свитч) и этого.

Интернет на ПК от свитча не зависит, пока ПК в `rb5009/ether2`.

## Итог применения (2026-12-15)

Владелец прошёл гайд; сработала ветка 2а, ветка 3б не понадобилась. Что снято с устройств под
`claude` через `scripts/ros.sh`, видно из выгрузок и из журналов:

- **Выгрузки.** Diff обоих `export.rsc` — ровно ожидаемое из раздела «Проверка этапа». Клиент
  DHCP на свитче получил имя `client1`.
- **Bridge свитча.** `vlan-filtering=yes`, `frame-types=admit-only-vlan-tagged`,
  `igmp-snooping=no`, RSTP; у всех девяти портов флаг `H`, в журнале — `hardware offloading
  activated`. При включении VLAN filtering (10:32:58) линки портов не падали, сессия через
  `ether8` не прерывалась.
- **Таблица VLAN при включённых портах.** Статические строки: VLAN 10 — `bridge` и `ether1`
  с тегом, VLAN 20 — `ether1` с тегом (`ether2` без линка не показывается). Нетегированный
  `ether3` — в отдельной динамической строке VLAN 10 с комментарием `added by pvid`.
- **Адрес свитча.** Аренда выдана через две секунды после включения клиента: 10.77.10.2, шлюз,
  DNS и NTP — 10.77.10.1; маршрут по умолчанию — динамический, статических маршрута и DNS нет.
  NTP — `synchronized` с 10.77.10.1.
- **Закреплённые аренды находят клиента по MAC**, хотя и ПК, и свитч шлют client-id: ПК
  получил 10.77.10.50 сразу в `rb5009/ether2` и сохранил его в `crs310/ether3`.
- **Сервисы свитча.** Выключены `ftp`, `telnet`, `www`, `reverse-proxy`, `api`, `api-ssl`;
  `ssh`, `winbox`, `www-ssl` — с `available-from` 10.77.10.0/24 и 192.168.77.0/24. С ПК:
  `https://10.77.10.2/` — `200`, `http://` закрыт. Сертификат `webfig` — флаги `KAT`,
  RSA 2048, до 2036-12-12. MAC-доступ и соседи — список `MGMT`.
- **Временные правила роутера работают.** Входы на свитч по setup-адресу в его журнале идут
  с 192.168.77.1; счётчики правила `forward` MAIN → `SETUP` и masquerade ненулевые. После
  того как свитч получил адрес в MAIN, вход по 192.168.77.2 с ПК в MAIN продолжил работать.
- **Соседи.** Роутер видит `crs310` на `ether7` (192.168.77.2) и на `vlan10-main`
  (10.77.10.2), свитч — `rb5009` на `ether8` и на `vlan10-main`.
- **Линки.** Trunk `rb5009/ether1` ↔ `crs310/ether1` — 2,5 Гбит/с; setup-порты — 1 Гбит/с;
  ПК в `crs310/ether3` — 100 Мбит/с (так же было в `rb5009/ether2`). Владелец считает причиной
  кабель и разберётся сам; этап это не останавливает.
- **IOT за trunk.** Пока макбук был в `rb5009/ether6` (адрес 10.77.20.200), его MAC появился
  в таблице свитча на `ether1` в VLAN 20 — с hardware offload запись видна, флаги `D E`.
- **Бэкап.** `flash/before-stage-08.backup` (30 КиБ) на свитче есть; в `secrets/` на ПК — два
  файла `.backup`.
- **ПК в MAIN.** В аренде пришли `ntp_servers = 10.77.10.1` и домен `home.xionix.xyz`;
  `~/.ssh/config` и `readonly_access.address_source` переключены на адреса MAIN, скрипты
  снимают оба устройства по ним; по setup-адресам оба отвечают.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: вывод команд на
макбуке в IOT (тайм-ауты `nc` и `ping` до 10.77.10.2), сообщения Safe Mode, понадобился ли
`scp` ключ `-O`.

## Не проверено

Часть закрыта применением — см. «Итог применения». Осталось без ответа:

- Причина masquerade в сторону setup-сети (отбрасывание несимметричного соединения как
  `invalid`) — вывод из устройства conntrack; вариант без masquerade не пробовался.
- Теряются ли файлы из корня CRS310 при перезагрузке: бэкап сразу сохранён в `flash/`.
- Работает ли `scp` с RouterOS 7.25 без ключа `-O` — при применении не записано.
- Тег IOT на `ether2` свитча проверен только по таблице VLAN — устройством проверяется на
  этапе 9.
- Вид вывода `nc` и `ping` на макбуке из IOT — при применении не записан.
