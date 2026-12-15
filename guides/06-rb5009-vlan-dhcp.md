# Этап 6. RB5009: VLAN, адреса, DHCP

Написан 2026-12-15 под RouterOS 7.25.3. Состояние роутера снято перед написанием: выгрузка
совпадает с `devices/rb5009/export.rsc`, порты `ether1`–`ether6` без линка, bridge нет.
Команды сверены с manual.mikrotik.com, страницы версии 7.25: `bridging-and-switching`,
`bridging-and-switching/user-guides/bridge-vlan-table`, `network-management/dhcp/server`,
`system-information-and-utilities/ntp`, `hardware/poe-out`,
`getting-started/configuration-management` и `cli-reference` к ним. Что документация не
подтверждает — помечено «(не проверено)» и собрано в конце.

**Применён 2026-12-15.** Выгрузка после этапа — `devices/rb5009/export.rsc`; что выяснилось —
раздел «Итог применения» в конце.

Адреса, VLAN и режимы портов — из `inventory.yaml` (`vlans`, `devices.rb5009.ports`). Здесь
они повторены, чтобы гайд читался без репозитория.

## Цель

- Порты `ether1`–`ether6` RB5009 работают по дизайну: `ether1` — trunk, `ether2`–`ether5` —
  порты точек (MAIN без тега, IOT с тегом), `ether6` — IOT.
- Устройство в порту точки получает адрес MAIN, в порту SLZB — адрес IOT. Интернета и DNS
  в этих сетях ещё нет — их откроет этап 7.
- Роутер синхронизирует время и готов раздавать его; PoE включён только на `ether2`–`ether6`.
- Для основного ПК ничего не меняется: он по-прежнему ходит через `ether7`.

## Допущения

- **Имена:** bridge — `bridge` (как на свитче), VLAN-интерфейсы — `vlan10-main` и `vlan20-iot`,
  пулы и DHCP-серверы — `main` и `iot`. Записаны в `inventory.yaml`.
- **MAC bridge закреплён** равным MAC `ether1` (38:32:7A:55:A6:C5), как на свитче: MAC шлюза
  MAIN и IOT не меняется при перестановке портов.
- **Срок аренды: MAIN — 1 день, IOT — 1 час.** Дизайн его не задаёт. В MAIN длинная аренда
  переживает перезагрузку роутера (свитч и Proxmox на DHCP). В IOT короткая: устройство из
  «карантина» переходит на закреплённый адрес не позже чем через полчаса, без перезагрузки.
- **Источники времени для роутера — `time.cloudflare.com` и `pool.ntp.org`.** Дизайн их не
  задаёт. Собственные часы без синхронизации роутер не раздаёт (`use-local-clock=no`).
- **RSTP остаётся включённым** (значение по умолчанию): аппаратной коммутации он не мешает.
- **Команды вводятся в интерактивной сессии `ssh rb5009`**, блоки вставляются целиком. Так
  нужно для Safe Mode на шаге 2.
- **Бэкап перед этапом лежит на самом роутере**, с паролем. Нужен только для отката «всё
  сломалось»; обычный откат — удалить добавленное.
- **NTP в аренде проверяется по конфигурации роутера.** macOS адрес NTP у DHCP не запрашивает
  (не проверено), на макбуке его не увидеть. Фактическую выдачу покажет основной ПК на этапе 8.
- **Firewall не меняется.** DHCP-сервер RouterOS читает кадры с интерфейса напрямую, мимо
  правил `input` (по мануалу — «raw Ethernet packets»; прямой фразы про firewall там нет —
  не проверено). Если это не так — развилка в шаге 4.

## До начала

- Этап 5 закрыт. Основной ПК в `crs310/ether3`, `ssh rb5009` входит по ключу.
- Макбук с Ethernet-адаптером и патч-корд до RB5009. Wi-Fi на макбуке можно не выключать;
  пока кабель включён в RB5009, интернет на макбуке может пропадать — это ожидаемо.
- В порты `ether1`–`ether6` RB5009 ничего не включено. Кабели `ether7` и `ether8` не трогаются.
- Бэкап — в терминале ПК, пароль придумайте и сохраните вне репозитория:

```
ssh rb5009 '/system/backup/save name=before-stage-06 password=<BACKUP_PASSWORD>'
```

Проверка: ответ `Configuration backup saved`.

## Шаги

Два терминала на ПК. В первом — `ssh rb5009`, в него вставляются блоки шагов 1–3. Второй —
для проверок.

### 1. PoE и время

```
/interface/ethernet/poe/set ether1 poe-out=off
/system/ntp/client/servers/add address=time.cloudflare.com
/system/ntp/client/servers/add address=pool.ntp.org
/system/ntp/client/set enabled=yes
/system/ntp/server/set enabled=yes
```

Что это делает: выключает PoE на линке к свитчу; включает синхронизацию времени и сервер
времени (до этапа 7 он отвечает только setup-сети).

Проверка — там же, через полминуты:

```
/system/ntp/client/print
/interface/ethernet/poe/monitor [find] once
```

- `status: synchronized`, заполнен `synced-server`. Если `waiting` — подождите минуту
  и повторите;
- `poe-out: off` у `ether1`, `ether7`, `ether8`; `auto-on` у `ether2`–`ether6`.

### 2. ⚠ Bridge и VLAN

По мануалу включение VLAN filtering может перезапустить чип коммутации — тогда все порты
роутера, включая `ether7` и `ether8`, пропадают на несколько секунд (на RB5009 — не
проверено). Интернет на ПК может моргнуть, открытые соединения — оборваться; SSH-сессия
к роутеру должна пережить.

В первом терминале нажмите **`Ctrl+X`**. Должно появиться `[Safe Mode taken]`, в приглашении —
`<SAFE>`. Если связь оборвётся насовсем, роутер сам отменит всё введённое после этого (через
9 минут). Затем вставьте блок:

```
/interface/bridge/add name=bridge auto-mac=no admin-mac=38:32:7A:55:A6:C5 igmp-snooping=no frame-types=admit-only-vlan-tagged vlan-filtering=no
/interface/bridge/port/add bridge=bridge interface=ether1 frame-types=admit-only-vlan-tagged comment="trunk: crs310"
/interface/bridge/port/add bridge=bridge interface=ether2 pvid=10 comment="hybrid: ap1"
/interface/bridge/port/add bridge=bridge interface=ether3 pvid=10 comment="hybrid: ap2"
/interface/bridge/port/add bridge=bridge interface=ether4 pvid=10 comment="hybrid: ap3"
/interface/bridge/port/add bridge=bridge interface=ether5 pvid=10 comment="hybrid: ap4"
/interface/bridge/port/add bridge=bridge interface=ether6 pvid=20 frame-types=admit-only-untagged-and-priority-tagged comment="access IOT: slzb-mr5u"
/interface/bridge/vlan/add bridge=bridge vlan-ids=10 tagged=bridge,ether1 comment=MAIN
/interface/bridge/vlan/add bridge=bridge vlan-ids=20 tagged=bridge,ether1,ether2,ether3,ether4,ether5 comment=IOT
/interface/vlan/add name=vlan10-main interface=bridge vlan-id=10
/interface/vlan/add name=vlan20-iot interface=bridge vlan-id=20
/interface/bridge/set bridge vlan-filtering=yes
```

Что это делает: собирает bridge из `ether1`–`ether6`; MAIN (VLAN 10) — без тега на портах
точек и с тегом на trunk; IOT (VLAN 20) — без тега на `ether6`, с тегом на trunk и портах
точек; создаёт интерфейсы роутера в обоих VLAN; последней строкой включает VLAN filtering.
`ether7` и `ether8` в bridge не входят.

Проверка, **пока Safe Mode нажат**, — во втором терминале, новым подключением:

```
ssh rb5009 '/interface/bridge/port/print; /interface/bridge/print detail'
ping -c 3 192.168.77.2
ping -c 3 1.1.1.1
```

- шесть портов `ether1`–`ether6`, у каждого флаг `H` (рядом может стоять `I` — нет линка);
  PVID: `ether1` — 1, `ether2`–`ether5` — 10, `ether6` — 20;
- у bridge: `vlan-filtering=yes`, `igmp-snooping=no`, `frame-types=admit-only-vlan-tagged`;
- оба `ping` проходят.

Всё так — в первом терминале снова **`Ctrl+X`**: `[Safe Mode released]`, изменения сохранены.
Не `Ctrl+D` — он отменяет.

Если не так:

- **Второе подключение не входит или `ping` не проходит дольше минуты** — в первом терминале
  нажмите `Ctrl+D` (или просто закройте его): роутер отменит шаг 2. Дальше не идите, пришлите
  мне, что видели.
- **Команда блока ответила ошибкой** — `Ctrl+D`, шаг отменится целиком; пришлите текст ошибки.
- **У портов нет флага `H`** — Safe Mode отпустите (`Ctrl+X`), связь это не ломает; продолжайте
  и напишите мне при закрытии этапа.

### 3. Адреса и DHCP

Safe Mode уже отпущен.

```
/ip/address/add address=10.77.10.1/24 interface=vlan10-main comment=MAIN
/ip/address/add address=10.77.20.1/24 interface=vlan20-iot comment=IOT
/ip/pool/add name=main ranges=10.77.10.100-10.77.10.199
/ip/pool/add name=iot ranges=10.77.20.200-10.77.20.249
/ip/dhcp-server/network/add address=10.77.10.0/24 gateway=10.77.10.1 dns-server=10.77.10.1 ntp-server=10.77.10.1 domain=home.xionix.xyz comment=MAIN
/ip/dhcp-server/network/add address=10.77.20.0/24 gateway=10.77.20.1 dns-server=10.77.20.1 ntp-server=10.77.20.1 domain=home.xionix.xyz comment=IOT
/ip/dhcp-server/add name=main interface=vlan10-main address-pool=main lease-time=1d disabled=no
/ip/dhcp-server/add name=iot interface=vlan20-iot address-pool=iot lease-time=1h disabled=no
/ip/dhcp-server/print
/ip/dhcp-server/network/print detail
```

Что это делает: даёт роутеру адреса шлюзов MAIN и IOT и включает DHCP в обеих сетях: шлюз,
DNS и NTP — роутер, домен — `home.xionix.xyz`.

Проверка: три сервера — `setup`, `main`, `iot` — без флагов `X` и `I`; в сетях 10.77.10.0/24
и 10.77.20.0/24 заполнены `gateway`, `dns-server`, `ntp-server` и `domain`. (Без `detail`
столбца NTP в таблице нет — исправлено по факту применения.) Сессию `ssh rb5009` можно закрыть
командой `/quit`.

### 4. Проверка портов макбуком

Макбук включается по очереди в три порта RB5009. Адрес смотрите в `Системные настройки → Сеть →
адаптер Ethernet → Подробнее`: вкладка `TCP/IP` — адрес и маршрутизатор, вкладка `DNS` —
сервер и домен поиска. Ping — в терминале макбука.

| Порт | Что должно быть |
|---|---|
| **`ether2`** | адрес 10.77.10.100–199, маршрутизатор и DNS — 10.77.10.1, домен поиска `home.xionix.xyz`; `ping -c 3 10.77.10.1` проходит |
| **`ether6`** | адрес 10.77.20.200–249, маршрутизатор и DNS — 10.77.20.1, домен тот же; `ping -c 3 10.77.20.1` проходит |
| **`ether1`** | через минуту адреса нет либо он «назначен самостоятельно» (169.254.x.x) |

Сайты с макбука при этом не открываются, `ping 1.1.1.1` не проходит — так и должно быть до
этапа 7.

Пока макбук в **`ether2`**, выполните в терминале ПК:

```
ssh rb5009 '/interface/bridge/vlan/print; /ip/dhcp-server/lease/print; /interface/ethernet/poe/monitor ether2 once'
```

- VLAN 10: в `CURRENT-TAGGED` — `bridge`, в `CURRENT-UNTAGGED` — `ether2`; VLAN 20:
  в `CURRENT-TAGGED` — `bridge` и `ether2`. Порты без линка в этих столбцах не показываются.
  Строки VLAN 1 быть не должно (без линков в таблице ровно две строки — VLAN 10 и 20; вид
  с включённым портом при применении не записан);
- аренда макбука (`00:E0:4C:68:00:9D`, `xio-mbp`) на сервере `main`, статус `bound`;
- `poe-out-status: waiting-for-load` — адаптеру макбука питание не подаётся.

После `ether1` верните макбук в `ether6` или выньте кабель и убедитесь командой
`ssh rb5009 /ip/dhcp-server/lease/print`, что от порта `ether1` новой аренды не появилось:
в списке ПК (`setup`), макбук в `main` и макбук в `iot`.

По желанию, попутно — модель макбука и MAC его Wi-Fi (в `inventory.yaml` они `TODO`).
В терминале макбука, вывод пришлите вместе с «закрываем этап»:

```
system_profiler SPHardwareDataType | grep -E 'Model (Name|Identifier)'
networksetup -getmacaddress Wi-Fi
```

Если макбук не получил адрес в `ether2` или `ether6`:

- **4а. Сначала** — `ssh rb5009 '/ip/dhcp-server/print; /interface/bridge/port/print; /log/print where topics~"dhcp"'`.
  Флаг `I` у сервера — нет адреса на его интерфейсе, повторите первые две строки шага 3.
  У порта нет линка (флаг `I` при включённом кабеле) — кабель или адаптер.
- **4б. Сервер и порт в порядке, а в журнале о макбуке ничего** — значит, DHCP всё же упирается
  в firewall. Временно разрешите его (в `ssh rb5009`), повторите проверку и напишите мне —
  правило уйдёт в этап 7:

```
/ip/firewall/filter/add chain=input action=accept protocol=udp dst-port=67 in-interface=vlan10-main place-before=[find comment="input: drop everything else"] comment="input: DHCP MAIN (stage 6 fallback)"
/ip/firewall/filter/add chain=input action=accept protocol=udp dst-port=67 in-interface=vlan20-iot place-before=[find comment="input: drop everything else"] comment="input: DHCP IOT (stage 6 fallback)"
```

- **Адрес есть, а `ping` шлюза не проходит** — пришлите мне вывод
  `ssh rb5009 '/ip/address/print; /ip/firewall/filter/print stats'`.

### 5. Итоговая проверка и выгрузка

Макбук отключён от RB5009. В терминале ПК:

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 ':put [:resolve example.com]; /system/ntp/client/print; /system/clock/print; /interface/ethernet/poe/monitor [find] once'
ping -c 3 192.168.77.1 && ping -c 3 192.168.77.2 && ping -c 3 1.1.1.1
scripts/snapshot.sh rb5009
git diff --stat devices/
```

- первая строка — IP-адрес (роутер резолвит имена); `status: synchronized`; время и дата
  верные, пояс `Europe/Minsk`;
- `poe-out: off` только у `ether1`, `ether7`, `ether8`;
- все три `ping` проходят;
- `rb5009: обновлён devices/rb5009/export.rsc`; в `git diff --stat` — только этот файл.

Напишите «закрываем этап» — diff выгрузки и состояние роутера я сверю сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 6.

| Проверка | Где |
|---|---|
| Макбук в порту точки — адрес MAIN, в порту SLZB — адрес IOT; шлюз, DNS, домен; ping шлюза | шаг 4, `ether2` и `ether6` |
| NTP в аренде | шаг 3, поле `ntp-server`; фактическая выдача — этап 8 |
| В trunk-порту без тега адрес не выдаётся | шаг 4, `ether1` |
| Hardware offload активен, IGMP snooping выключен | шаг 2, флаг `H` и `igmp-snooping=no` |
| PoE включён только на портах точек и SLZB | шаги 1 и 5 |
| Роутер резолвит имена, время синхронизировано | шаг 5 |
| Setup-порт и интернет основного ПК — как до этапа | шаги 2 и 5, `ping` |
| Diff `devices/rb5009/` совпадает с гайдом | сверяю я; ожидаемое — ниже |

В diff `devices/rb5009/export.rsc` ожидаются только добавления:

- `/interface bridge` — `add admin-mac=38:32:7A:55:A6:C5 auto-mac=no frame-types=admit-only-vlan-tagged name=bridge vlan-filtering=yes`;
- `/interface vlan` — `vlan10-main` (`vlan-id=10`) и `vlan20-iot` (`vlan-id=20`) на `bridge`;
- `/interface ethernet` — новая строка `set [ find default-name=ether1 ] poe-out=off`;
- `/ip pool` — `main` и `iot`;
- `/interface bridge port` — шесть строк: `ether1` с `frame-types=admit-only-vlan-tagged`,
  `ether2`–`ether5` с `pvid=10`, `ether6` с `pvid=20`
  и `frame-types=admit-only-untagged-and-priority-tagged`;
- `/interface bridge vlan` — `vlan-ids=10 tagged=bridge,ether1` и
  `vlan-ids=20 tagged=bridge,ether1,ether2,ether3,ether4,ether5`;
- `/ip address` — 10.77.10.1/24 на `vlan10-main`, 10.77.20.1/24 на `vlan20-iot`;
- `/ip dhcp-server` — `main` (`lease-time=1d`) и `iot` (`lease-time=1h`);
- `/ip dhcp-server network` — 10.77.10.0/24 и 10.77.20.0/24 с `dns-server`, `gateway`,
  `ntp-server`, `domain`;
- `/system ntp client` — `set enabled=yes`; `/system ntp server` — `set enabled=yes`;
  `/system ntp client servers` — два адреса.

Выгрузка — `scripts/snapshot.sh rb5009` из шага 5.

## Откат

⚠ Удаление bridge, как и его создание, может на несколько секунд уронить все порты роутера.
В сессии `ssh rb5009` нажмите `Ctrl+X`, вставьте блок, проверьте из второго терминала
`ssh rb5009 /system/identity/print` и `ping -c 3 1.1.1.1`, затем снова `Ctrl+X`.

```
/ip/dhcp-server/remove [find name=main]
/ip/dhcp-server/remove [find name=iot]
/ip/dhcp-server/network/remove [find address=10.77.10.0/24]
/ip/dhcp-server/network/remove [find address=10.77.20.0/24]
/ip/pool/remove [find name=main]
/ip/pool/remove [find name=iot]
/ip/address/remove [find interface=vlan10-main]
/ip/address/remove [find interface=vlan20-iot]
/ip/firewall/filter/remove [find comment~"stage 6 fallback"]
/interface/vlan/remove [find interface=bridge]
/interface/bridge/vlan/remove [find bridge=bridge dynamic=no]
/interface/bridge/port/remove [find bridge=bridge]
/interface/bridge/remove [find name=bridge]
/system/ntp/server/set enabled=no
/system/ntp/client/set enabled=no
/system/ntp/client/servers/remove [find dynamic=no]
/interface/ethernet/poe/set ether1 poe-out=auto-on
```

На ПК: `git checkout devices/rb5009/export.rsc`.

Если роутер недоступен по SSH: WebFig `http://192.168.77.1/` под `admin` с паролем, тот же блок
в `Terminal`. Крайний случай — вернуть бэкап (роутер перезагрузится):
`/system/backup/load name=before-stage-06 password=<BACKUP_PASSWORD>`.

## Итог применения (2026-12-15)

Владелец прошёл гайд и о расхождениях не сообщал. Что снято с роутера под `claude` через
`scripts/ros.sh` и видно из выгрузки:

- **Выгрузка.** Diff `devices/rb5009/export.rsc` — ровно ожидаемые добавления из раздела
  «Проверка этапа», с комментариями из блоков. Firewall не менялся: те же девять правил,
  запасные правила шага 4б не понадобились.
- **Bridge.** Шесть портов `ether1`–`ether6`, у всех флаг `H`; в журнале — `hardware offloading
  activated on bridge "bridge"`. `vlan-filtering=yes`, `igmp-snooping=no`,
  `protocol-mode=rstp`, `frame-types=admit-only-vlan-tagged`, MAC bridge и обоих
  VLAN-интерфейсов — 38:32:7A:55:A6:C5.
- **Порты не моргнули.** При создании bridge и включении VLAN filtering (09:22) в журнале нет
  `link down` ни у `ether7`, ни у `ether8`; аренда WAN та же (192.168.0.109). Чип на RB5009
  при этих командах линки не роняет.
- **DHCP работает мимо firewall.** Макбук (`00:E0:4C:68:00:9D`, `xio-mbp`) в `ether2` получил
  10.77.10.100 от сервера `main`, в `ether6` — 10.77.20.200 от `iot`, при том что в `input`
  разрешены только setup-сеть, ответы и ping. Обе аренды `bound`.
- **Trunk.** Макбук был в `ether1` минуту (09:29:47–09:30:47) — аренды от этого порта нет.
- **Сети DHCP.** В обеих — `gateway`, `dns-server`, `ntp-server` — адрес роутера в этой сети,
  `domain=home.xionix.xyz`. Столбца NTP в обычном `print` нет — в шаге 3 теперь `print detail`.
- **PoE.** `off` у `ether1`, `ether7`, `ether8` (статус `disabled`); `auto-on` у
  `ether2`–`ether6`, статус `waiting-for-load` — адаптер макбука питание не получал.
- **Время и DNS.** `status: synchronized`, источник — `pool.ntp.org`; оба имени серверов NTP
  разрешены в адреса — роутер резолвит через `dns.upstream`. Сервер NTP включён,
  `use-local-clock=no`.
- **Setup-порт и интернет ПК.** С ПК проверено при закрытии: SSH на 192.168.77.1, ping
  192.168.77.2 и 1.1.1.1 проходят.
- **Таблица VLAN без линков** — две статические строки, VLAN 10 и VLAN 20, в `current-tagged`
  только `bridge`; строки VLAN 1 и динамических строк нет.

Замечено попутно:

- **Макбук поднимал линк 100 Мбит/с** во всех трёх портах (`ether1`, `ether2`, `ether6`); на
  этапах 3 и 4 в `ether7` тот же адаптер давал 1 Гбит/с. Причина не выяснена — вероятно,
  патч-корд. Для точек такой кабель не годится — заметка в `docs/plan.md`, этап 11.
- **Файла `before-stage-06.backup` под `claude` на роутере не видно** (`/file/print`
  показывает только `skins`). Не снят ли бэкап или файл скрыт пользователю без права
  `sensitive` — не выяснено; откат не понадобился. Бэкап перед этапом 7 проверять под `admin`.
- **Макбук:** MacBook Pro, `Mac17,2`; аппаратный MAC Wi-Fi — `80:d1:ce:03:29:c6`. Записано
  в `inventory.yaml`.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: ping шлюзов
с макбука (10.77.10.1 и 10.77.20.1), маршрутизатор, DNS и домен в настройках сети макбука,
вид таблицы VLAN при включённом `ether2`, сообщения Safe Mode.

## Не проверено

Часть закрыта применением — см. «Итог применения». Осталось без ответа:

- запрашивает ли macOS у DHCP адрес NTP (опция 42) и приходит ли он клиенту: проверяется
  основным ПК на этапе 8;
- вид `/interface/bridge/vlan/print` при включённых портах: динамические строки и их
  комментарии;
- виден ли файл бэкапа пользователю без права `sensitive`;
- текст ответа `/system/backup/save` и сообщений Safe Mode при работе через SSH — взяты из
  мануала, при применении не записаны.
