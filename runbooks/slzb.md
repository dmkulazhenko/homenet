# SLZB-MR5U: проверка, прошивки, перезагрузка, восстановление

Как устроено — `docs/design.md`, «Home Assistant и IoT» (Zigbee, Thread). Здесь — как работать
с самим устройством. Интеграции, Zigbee2MQTT и Matter — `runbooks/home-assistant.md`.

## Коротко

- SMLIGHT SLZB-MR5U питается по PoE от `rb5009/ether6` и живёт в IOT на 10.77.20.11:
  закреплённая аренда `slzb-mr5u` с отметкой `iot-internet` (интернет — для прошивок). Факты —
  `inventory.yaml`, `devices.slzb-mr5u`.
- **Радио 1 — Zigbee-координатор:** отдаётся по TCP, с ним работает Zigbee2MQTT в Home
  Assistant (`services.zigbee`). **Радио 2 — Thread border router** на самом устройстве; Home
  Assistant управляет им по REST (`services.thread-border-router`).
- Веб-интерфейс — `http://iot-hub.home.xionix.xyz/`: только HTTP, логин `admin`, пароль —
  у владельца в менеджере паролей. Подписи ниже — для SLZB-OS 3.4.x.
- Защита — страница **Security**: пароль веб-интерфейса, пароль запасной точки Wi-Fi и два
  списка адресов — для порта радио и для REST. В обоих — только Home Assistant (10.77.20.10).
  **Сменится адрес Home Assistant в IOT — поменять в обоих списках.**
- Сеть Zigbee хранит Zigbee2MQTT (в VM Home Assistant), сеть Thread — сам SLZB. Данные сети
  Thread (HEX-encoded TLVs) содержат ключ сети: копия — у владельца в менеджере паролей,
  в репозиторий и в разговор с Claude они не попадают.
- Claude видит устройство только снаружи: ping, порты, ответ веб-интерфейса без пароля,
  `services/thread-border-router/probe`, а на роутере — аренду, линк и PoE (`scripts/ros.sh`).
  Всё, что за паролем, делает и читает владелец.

| Порт | Что | Кому отвечает |
|---|---|---|
| 80 | веб-интерфейс, HTTP | всем, под паролем; без пароля — 401 |
| 6638 | радио 1, Zigbee | только 10.77.20.10; чужому — принимает соединение и сразу рвёт |
| 7638 | радио 2 по TCP | никому (connection refused): радио занято border router |
| 8080 | REST border router, без пароля | только 10.77.20.10; чужому — 403 |

В документации Home Assistant порт REST — 8081; это про другие сборки, у SLZB — 8080.

Чего не делать:

- **Кнопку на корпусе не нажимать:** короткое нажатие переводит устройство в режим USB, и оно
  пропадает из сети. Нажали — нажмите ещё раз, оно перезагрузится обратно.
- **Reset this OTBR node** (страница OTBR) и **Reset border router** (Home Assistant) не
  нажимать: создаётся новая сеть Thread, все устройства Thread привязываются заново.
- **NAT64 не включать:** Thread-устройства получат интернет в обход списка `iot-internet`.
- **Интеграция «SMLIGHT SLZB» в Home Assistant — только смотреть** (состояние, температура).
  Прошивки из Home Assistant не обновлять: обновление радио оттуда на 3.4.x стирает сеть Zigbee
  в радио. Обновлять — «Обновить прошивку» ниже. От случайного нажатия — выключить в Home
  Assistant объекты `update.iot_hub_zigbee_firmware` и `update.iot_hub_zigbee_firmware_2`
  (шестерёнка объекта → **Enabled**). Автообновление радио (Zigbee Automatic Update) не включать.

## Проверить

```
cd ~/work/dmkulazhenko/homenet
ping -c 3 10.77.20.11
curl --noproxy '*' -s -m 10 -o /dev/null -w 'веб без пароля: %{http_code}\n' http://10.77.20.11/ha_info
timeout 6 bash -c 'exec 3<>/dev/tcp/10.77.20.11/6638 || exit 7; read -t 3 -n 1 -u 3 _; [ $? -eq 1 ] && exit 8; exit 9' 2>/dev/null
case $? in 7|8|124) echo "6638 с ПК: закрыт — список радио работает";; *) echo "6638 с ПК: ОТКРЫТ";; esac
services/thread-border-router/probe
ssh pve 'pct exec 212 -- ip -6 addr show dev eth0 scope global'
ssh rb5009 '/ip/dhcp-server/lease/print where comment=slzb-mr5u; /ip/firewall/address-list/print where list=iot-internet'
ssh rb5009 '/interface/ethernet/monitor ether6 once; /interface/ethernet/poe/monitor ether6 once' | grep -E "name:|status:|rate:|poe-out-(status|voltage|current|power):"
```

Норма:

- `ping` проходит; `веб без пароля: 401`;
- `6638 с ПК: закрыт — список радио работает`. С ПК порт закрыт, а Zigbee2MQTT работает — так
  и задумано. Проба в порт ничего не отправляет;
- `10.77.20.11:8080: закрыт для этого адреса (403) — список адресов работает`: REST слушает
  и чужих не пускает. Состояние, имя сети и канал `probe` печатает, только пока компьютер
  вписан в список («Страница OTBR»); ключ сети он не печатает никогда;
- у контейнера брокера — адрес на `fd4c:23a7:80c9:1623:…` (префикс —
  `services.thread-border-router.onlink_prefix`) со сроком жизни `valid_lft` около 1800 секунд:
  объявления border router идут. Срок, который от запуска к запуску только убывает, —
  объявлений нет;
- аренда `slzb-mr5u` — без флага `D`, статус `bound`; 10.77.20.11 есть в `iot-internet`;
- `status: link-ok`, `rate: 100Mbps` (предел устройства); `poe-out-status: powered-on`,
  мощность 1–2 Вт.

Что видно только владельцу: в шапке веб-интерфейса SLZB — плашка **OTBR** с временем работы;
в Home Assistant — Zigbee2MQTT открывается, в **Settings → Connectivity → Thread** сеть
и маршрутизатор на месте, интеграция **OpenThread Border Router** без ошибки.

Снимок для репозитория — после смены прошивки или режима радио (спросит пароль веб-интерфейса,
ввод не отображается):

```
cd ~/work/dmkulazhenko/homenet
curl --noproxy '*' -s -m 30 --digest -u admin http://10.77.20.11/ha_info | python3 -m json.tool > /tmp/ha_info.json && mv /tmp/ha_info.json devices/slzb-mr5u/ha_info.json && grep -n '"zb_type"' devices/slzb-mr5u/ha_info.json
```

Три строки `zb_type`: `0`, `0` и `8` (у радио 2). Секретов в файле нет: модель, MAC, адрес,
версии.

## Страница OTBR

Страница **OTBR** (состояние, канал, NAT64, данные сети, OpenThread CLI) ходит к REST прямо из
браузера: компьютеру, которого нет в списке адресов, она показывает 403. Через прокси не
работает — открывать по `http://iot-hub.home.xionix.xyz/`.

⚠ Каждое сохранение здесь — перезагрузка SLZB (см. «Перезагрузка»). Перед **Save** посмотрите
на поля **Password** и **Fallback AP Password**: пусты — впишите прежние пароли из менеджера;
пустое поле при сохранении может стереть пароль **(не проверено)**.

1. **Security** → **Allowed IP for OTBR REST API**: во второе поле — адрес своего компьютера
   (основной ПК — `10.77.10.50`), первое (`10.77.20.10`) не трогать → **Save** → **Reboot**
   под меню.
2. Через две минуты войдите снова → **OTBR**. С ПК теперь отвечает и проба:
   `services/thread-border-router/probe` — `REST отвечает, состояние — leader`, имя сети,
   `канал: 15`.
3. Закончили — **Security** → очистить второе поле → **Save** → **Reboot**. Через три минуты
   `services/thread-border-router/probe` — снова `закрыт для этого адреса (403)`.

Что на странице: **OTBR state** — должно быть `leader`; **Border routing** — галочка **Enable
NAT64** (снята) и **On-link prefix (LAN)**; **Human-readable TLVs** — Channel, Network Name;
внизу **OpenThread CLI**: `nat64 state` → **Run** — и `PrefixManager`, и `Translator` должны
быть `Disabled` (ответ `InvalidCommand` тоже годится: NAT64 в сборке нет).

Копия данных сети Thread для менеджера паролей (HEX-encoded TLVs) берётся отсюда же.

## Обновить прошивку

Само ничего не обновляется. Только из веб-интерфейса SLZB, канал **Release**, версии без
`.dev` и `dev` в имени. Список версий читает браузер, файл качает само устройство.

**SLZB-OS.** ⚠ Устройство перезагрузится (см. «Перезагрузка»).

1. **Settings and Tools → Firmware update**: Select the firmware update channel — **Release**
   → **Save**.
2. Карточка **SLZB OS update (OTA)** → **Check for updates** → **Flash** у самой новой версии.
   Питание не отключать; страница вернётся сама через 1–2 минуты.
3. Блок «Проверить»: пароль и оба списка адресов должны остаться на месте (401, «закрыт», 403).

**Радио 1 (Zigbee).** В этом радио — рабочая копия сети Zigbee.

1. В Home Assistant остановите Zigbee2MQTT: **Settings → Apps → Zigbee2MQTT → Stop** — при
   остановке он сохраняет свежую копию сети.
2. **Settings and Tools → Firmware update** → карточка радио **EFR32MG24**, у которой пометка
   `(Installed)` стоит в группе Zigbee Coordinator → **Check for updates**.
3. Есть версия новее в группе Zigbee Coordinator — **снимите галочку Clear NVM memory** →
   **Flash**. Около минуты.
4. Запустите Zigbee2MQTT: **Start**.

**Радио 2 (Thread) не трогать, пока border router поднимается после перезагрузки** — причина
и версии в `inventory.yaml`, `services.thread-border-router.radio_firmware`. Если понадобилось
**(не проверено)**: карточка второго радио EFR32MG24 (пометка `(Installed)` — в группе
Matter-over-Thread; карточку с Zigbee Coordinator не трогать) → **Check for updates** → самая
новая версия без `dev` в группе Matter-over-Thread → **Flash**. Версию `dev` — только обсудив
с Claude.

После любого обновления — снимок `/ha_info` (блок в «Проверить») и версии — Claude: он
запишет их в `inventory.yaml`.

## Перезагрузка

Кнопка **Reboot** под меню веб-интерфейса. Без веб-интерфейса — питание порта:

```
ssh rb5009 '/interface/ethernet/poe/power-cycle ether6 duration=5s'
```

Вместе с роутером SLZB тоже может перезагрузиться: питание у него от роутера.

- **Zigbee:** Zigbee2MQTT теряет радио, останавливается, и через минуту сторож запускает его
  заново — дайте до пяти минут. Действий в Home Assistant не нужно.
- **Thread:** border router стартует сам, за 1–2 минуты.
- Возвращаются ли сами устройства Zigbee и Thread — **не проверено**: устройств в сети нет.

Через три минуты — блок «Проверить» и то, что там видно только владельцу.

## Восстановить с нуля

Новое или сброшенное к заводским настройкам устройство. Под рукой — менеджер паролей: пароль
веб-интерфейса, пароль запасной точки Wi-Fi (не короче 8 символов) и данные сети Thread.
Браузер — на основном ПК (10.77.10.50).

После сброса кнопкой стираются настройки и пароли, а прошивки, режимы радио и сети остаются
**(по руководству, не проверено)** — тогда нужны только пункт 2 шага 2 (время), шаги 4 и 5;
на странице OTBR сверьте NAT64 и канал.

Устройство другое — сначала остановите Zigbee2MQTT (**Settings → Apps → Zigbee2MQTT → Stop**),
чтобы он не пришёл к радио посреди настройки.

### 1. Порт и аренда

Порт на роутере уже настроен: `ether6` — access IOT, PoE (`devices/rb5009/export.rsc`).
Включите SLZB в **`rb5009/ether6`** — блок питания USB не нужен — и подождите минуту.

Устройство другое (новый MAC) — сначала уберите прежнюю аренду; у того же устройства эту
строку пропустите:

```
ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=slzb-mr5u]'
```

Закрепить адрес — находит MAC на порту, закрепляет 10.77.20.11 с отметкой `iot-internet`
и перезапускает питание порта; если аренда уже есть, только показывает состояние:

```
cd ~/work/dmkulazhenko/homenet
bash -s <<'EOF'
port=ether6; name=slzb-mr5u; ip=10.77.20.11
have=$(ssh -n rb5009 ":put [:len [/ip/dhcp-server/lease/find where comment=$name]]" | tr -d '\r')
if [ "$have" != 0 ]; then echo "$name: аренда уже есть — пропущено"; exit 0; fi
mac=$(ssh -n rb5009 ":foreach h in=[/interface/bridge/host/find where on-interface=$port and vid=20 and !local] do={:put [/interface/bridge/host/get \$h mac-address]}" | tr -d '\r')
if ! [[ $mac =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]]; then echo "СТОП: на $port нужен ровно один MAC, а найдено: '${mac//$'\n'/ }'"; exit 1; fi
ssh -n rb5009 "/ip/dhcp-server/lease/remove [find server=iot dynamic mac-address=$mac]; /ip/dhcp-server/lease/add server=iot mac-address=$mac address=$ip address-lists=iot-internet comment=$name; /interface/ethernet/poe/power-cycle $port duration=5s"
echo "$port: $name, MAC $mac -> $ip, питание порта перезапущено"
EOF
sleep 60
ssh rb5009 '/ip/dhcp-server/lease/print where comment=slzb-mr5u; /ip/firewall/address-list/print where list=iot-internet'
ssh rb5009 '/interface/ethernet/monitor ether6 once; /interface/ethernet/poe/monitor ether6 once' | grep -E "name:|status:|rate:|poe-out-(status|voltage|current|power):"
ping -c 3 10.77.20.11
curl --noproxy '*' -s -m 10 -o /dev/null -w 'web: %{http_code}\n' http://iot-hub.home.xionix.xyz/
```

Проверка: аренда `slzb-mr5u` — без флага `D`, `bound`; 10.77.20.11 есть в `iot-internet`;
`link-ok`, `100Mbps`, `powered-on`; `ping` проходит; `web: 200` (пароля ещё нет). Новый MAC —
Claude: он поправит `inventory.yaml`.

### 2. Браузер: режим радио 1, время, прошивка

`http://iot-hub.home.xionix.xyz/` — именно `http://`. Пароль не спросит.

1. **Mode**: у первого радио включён **Zigbee Coordinator**, Connection mode — **Ethernet
   connection**. Режим другой — переключатель Zigbee Coordinator → **Next** → **Change mode
   to …**, дождитесь установки прошивки радио (около минуты).
2. **Settings and Tools → Time settings**: Time Zone — Minsk (город искать в группе GMT+3)
   → **Save**.
3. Прошивка — раздел «Обновить прошивку»: SLZB-OS и радио 1. У нового устройства галочку
   **Clear NVM memory** не трогайте: сети в радио ещё нет.

### 3. ⚠ Border router на радио 2

Устройство перезагрузится. Список адресов REST ещё выключен, поэтому страница OTBR с ПК
работает.

1. **Mode** → карточка **Radio 2 [EFR32MG24] mode** (вторая; карточку Radio 1 не трогать) →
   переключатель **Thread+OTBR running on device (beta)** → **Enable**. Через 1–2 минуты
   войдите снова.
2. В меню появилась страница **OTBR**. Дождитесь строки **OTBR state: leader** (сначала может
   быть `detached` — до двух минут, обновляйте страницу).
3. **Border routing**: снимите галочку **Enable NAT64 (IPv4 access for Thread devices)** →
   **Save** под ней.
4. Сеть Thread — один из двух путей:
   - **есть данные сети в менеджере паролей** — вставьте их в поле HEX-encoded TLVs и
     сохраните **(не проверено)**. Через минуту обновите страницу: Network Name —
     `SLZB-be93`, Channel — `15`, state — leader. Устройства Thread привязывать заново не
     придётся;
   - **данных нет** — **Human-readable TLVs**: Channel — `15`, остальные поля не трогать →
     **Save TLVs** **(не проверено, что кнопка меняет канал)**. Сеть будет новой: устройства
     Thread привязываются заново. Запишите **Network Name** и **On-link prefix (LAN)** —
     Claude поправит `inventory.yaml`; новые данные сети положите в менеджер паролей.

### 4. ⚠ Страница Security

После этого шага веб-интерфейс спрашивает пароль. Забытый пароль прочитать нельзя — только
сброс кнопкой («Если не так»).

**Security** — одна карточка, одна кнопка Save:

1. **Enable web server authentication** — включить; Login — `admin`, Password —
   `<SLZB_WEB_PASSWORD>` (заводской `admin` не оставлять).
2. **Enable IP whitelist for socket** — включить; **Allowed IP 1** — `10.77.20.10`.
3. **Activate password for Fallback Wi-Fi AP** — включить, пароль — `<SLZB_AP_PASSWORD>`.
4. **Enable IP whitelist for OTBR REST API** — включить; **Allowed IP for OTBR REST API**:
   первое поле — `10.77.20.10`, второе — `10.77.10.50` (на время проверки).
5. **Disable web server when socket is connected** — не трогать.
6. **Save**, затем **Reboot** под меню.

Через две минуты войдите с новым паролем → **OTBR**: state — leader, галочка NAT64 снята,
Channel — 15; **OpenThread CLI**: `nat64 state` → **Run** — `Disabled`. Затем уберите ПК из
списка — пункт 3 раздела «Страница OTBR».

### 5. Проверка и дальше

Через три минуты после последнего Reboot — блок «Проверить» и снимок `/ha_info` оттуда же.
С новым устройством или новой сетью Thread префикс у контейнера брокера может оказаться
другим — сверьте с записанным On-link prefix.

Дальше:

- Home Assistant — запуск Zigbee2MQTT, интеграция OpenThread Border Router, сеть Thread,
  Matter: `runbooks/home-assistant.md`, «Восстановить с нуля». Сеть Zigbee в радио нового
  устройства Zigbee2MQTT записывает сам из своей копии **(не проверено)**.
- Привязка устройств — `runbooks/iot-device.md`.

## Запасной вариант: border router в Home Assistant

Только если border router на самом SLZB перестал подниматься и обновление прошивки радио 2
не помогло. Радио 2 тогда отдаётся по TCP, а border router — приложение в Home Assistant. Его
документация помечает сетевое радио «Not recommended»: при обрыве TCP устройства Thread могут
быть недоступны до 30 минут. Шаги — по документации **(не проверено)**.

1. SLZB → **Mode** → Radio 2 → **Thread to remote OTBR** → **Next** → **Change mode to …**.
   Порт радио 2 — 7638; список адресов порта радио (10.77.20.10) действует и на него. Список
   для REST на Security можно выключить — REST на SLZB больше нет.
2. Home Assistant: удалите интеграцию OpenThread Border Router с адресом
   `http://10.77.20.11:8080` (⋮ → Delete).
3. **Settings → Apps → Install app → OpenThread Border Router → Install.** Вкладка
   Configuration: **Device** — любой из списка (например `/dev/ttyS3`: при сетевом радио он не
   используется, но обязателен); **Baudrate** — `460800`; **Hardware flow control** —
   выключить; показать необязательные поля: **Network Device** — `10.77.20.11:7638`,
   **Backbone Network Interface** — `enp6s18`; **NAT64** — выключен; **OTBR firewall** —
   включён → **Save**. Info: Start on boot, Watchdog → **Start**.
4. Интеграция OpenThread Border Router появится сама; сеть Thread в Home Assistant —
   `runbooks/home-assistant.md`. `services/thread-border-router/probe` ответит «не отвечает» —
   это верно.

Скажите Claude, что применён запасной вариант: это запись в `docs/decisions.md` и правка
`inventory.yaml`.

## Если не так

- **SLZB пропал из сети после нажатия кнопки** — он в режиме USB. Короткое нажатие ещё раз:
  перезагрузится в режим сети.
- **SLZB не отвечает** — перезапустить питание порта (блок в «Перезагрузка»), через две
  минуты `ping 10.77.20.11`. Не помогло — `ssh rb5009 '/interface/ethernet/poe/monitor ether6
  once'` и вывод — Claude.
- **Аренда не `bound`** — выньте кабель SLZB на 10 секунд, подождите минуту.
- **Блок аренды: «СТОП: … найдено: ''»** — устройство ещё не загрузилось или не запитано:
  подождите минуту и повторите. MAC-адресов несколько — в порт включено что-то ещё.
- **`https://iot-hub…` не открывается** — у устройства только HTTP: `http://`.
- **Не пускает с паролем после сохранения Security** — попробуйте пустой пароль и `admin`.
  Вошли — задайте пароли заново («Восстановить с нуля», шаг 4). Не вошли — сброс.
- **Забыт пароль веб-интерфейса — сброс к заводским настройкам** (3.4.x, модели U): выньте
  кабель, вставьте и сразу, в первую секунду, нажмите кнопку и держите около пяти секунд, пока
  не замигают индикаторы. Нажали слишком рано — не загрузится (переткните кабель), слишком
  поздно — уйдёт в режим USB (короткое нажатие вернёт). Адрес вернётся тот же — аренда на
  роутере. Дальше — «Восстановить с нуля».
- **`веб без пароля: 200`** — пароль не включён: «Восстановить с нуля», шаг 4, пункт 1.
- **`6638 с ПК: ОТКРЫТ`** (порт принял соединение и держит его) — список порта радио не
  действует: Security → **Enable IP whitelist for socket**, Allowed IP 1 — `10.77.20.10` →
  Save → Reboot.
- **`probe`: «REST отвечает», а страница OTBR не нужна** — компьютер остался в списке REST:
  «Страница OTBR», пункт 3.
- **Страница OTBR показывает 403 / access denied** — браузер не на том адресе, что вписан
  в список (`ip -4 addr show enp4s0`), опечатка в списке или браузер ходит через прокси.
- **Zigbee2MQTT не вернулся за пять минут после перезагрузки SLZB** — Settings → Apps →
  Zigbee2MQTT: остановлен — **Start**, вкладка **Log**. Ошибка подключения к адаптеру —
  на странице Mode у первого радио должен быть Zigbee Coordinator, а в **Allowed IP 1** — адрес,
  с которого приходит Home Assistant (10.77.20.10). Для проверки список можно на время
  выключить: Security → снять **Enable IP whitelist for socket** → Save → Reboot; заработало —
  строки журнала об адаптере — Claude, список включить обратно.
- **OpenThread Border Router в Home Assistant — ошибка, сеть Thread пропала** — в шапке SLZB
  должна быть плашка **OTBR** с временем работы. Нет её и через пять минут — **Reboot** ещё
  раз. Повторяется — «Страница OTBR» и что на ней — Claude: у прошивки радио 2 известна
  проблема запуска после перезагрузки, лечится её обновлением («Обновить прошивку»).
- **OTBR state за три минуты не стал leader** (или «Incompatible Thread firmware», «OTBR
  crashed») — **Reboot** и ещё три минуты. Не помогло — обновление радио 2; снова нет —
  «Запасной вариант».
- **На странице OTBR «Cannot reset Thread radio!»** — на радио нет прошивки Thread. Mode →
  Radio 2 → **Thread to remote OTBR** → **Next** → **Change mode to …** (минута, нужен
  интернет), затем снова включить **Thread+OTBR running on device (beta)**.
- **Галочка NAT64 после перезагрузки снова стоит** или `nat64 state` не `Disabled` — снимите,
  Save, Reboot ещё раз. Повторилось — скажите Claude.
- **Канал после Save TLVs не сменился** — сменить из Home Assistant: Settings → Connectivity
  → Thread → ⋮ у маршрутизатора → **Change channel** → `15`. Смена происходит через пять
  минут; всё это время SLZB не перезагружать.
- **Check for updates ничего не показывает или ошибка** — проверьте, что 10.77.20.11 есть
  в `iot-internet` (блок «Проверить») и что `https://updates.smlight.tech/firmware/slzb06x/core/`
  открывается в браузере.
- **Интерфейс другой** — слева меню с группами Radios, Network, System: на устройстве уже
  3.5.x. Те же действия там: режим радио — Radios → Radio 1, карточка Mode; время — System →
  Time settings; прошивка — System → Firmware update (канал называется Stable, галочка — Erase
  network data). Скажите Claude версию: подписи в этом файле надо сверить заново.
