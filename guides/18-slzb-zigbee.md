# Этап 18. SLZB-MR5U и Zigbee

Написан 2026-12-16 под RouterOS 7.25.3, SLZB-OS 3.4.x, Proxmox VE 9.3.1, Alpine 3.24
с Mosquitto 2.1.2, Home Assistant OS 18.4 с Core 2026.12.2, Zigbee2MQTT 2.14.4. Шаги 1–2
владелец применил 2026-12-16 между 15:30 и 16:10. После них он выбрал Zigbee2MQTT и поручил
решить, где жить брокеру MQTT, — гайд переписан в 16:36–16:55: шаги 3–6 новые, ветки ZHA
больше нет (решения и причины — `docs/decisions.md`, 2026-12-16). Шаги 3–6 владелец применил
между 17:00 и 18:50, этап закрыт 2026-12-16 — что вышло и что осталось непроверенным, записано
в «Итог применения» в конце.

Состояние, снятое под `claude` и с ПК в 16:36:

- **SLZB** в сети: аренда `slzb-mr5u` 10.77.20.11 — `bound`, адрес в `iot-internet`; линк
  100 Мбит/с, PoE 1,1 Вт (всего роутер отдаёт 8,9 Вт из 76). SLZB-OS 3.4.8, прошивка обоих
  радио 20250718, радио 1 — Zigbee Coordinator (`devices/slzb-mr5u/ha_info.json`). Пароля на
  веб-интерфейсе ещё нет.
- **Сервер:** гости 121, 122, 124; номер 212 свободен; шаблон Alpine 3.24 лежит в `local`;
  свободно 8,4 ГБ памяти.
- **Роутер:** аренды и адреса 10.77.20.12 нет.
- **Имена:** в `dns.records` имя `iot-mqtt` уже переведено на 10.77.20.12, а на роутере
  и в Cloudflare оно ещё ведёт на 10.77.20.10 — `scripts/dns.py check` показывает это
  расхождение, пока не выполнен шаг 3.
- **Проверки от прошлых этапов:** `uptime` роутера 7 ч, `link-downs=0` — суток нет (истекают
  2026-12-17 в 09:36); первого ночного архива VM 121 ещё нет (03:00). Обе сниму сам при
  закрытии, если оно будет позже этих моментов.

Сверено с документацией: руководство SLZB-OS на smlight.tech (обновлено 2026-12-15, разделы
«SLZB-OS 3.4.7 and older»); home-assistant.io — интеграция MQTT (2026.12); приложение
Zigbee2MQTT 2.14.4-1 — README, DOCS, `config.json`, скрипт запуска; zigbee2mqtt.io — первая
настройка, MQTT; mosquitto.org — `mosquitto.conf`; pve.proxmox.com — `pct(1)`.

Проверено на ПК в пробном контейнере Alpine 3.24 (Mosquitto 2.1.2 из пакета):

- `services/mqtt-broker/install.sh` ставит и запускает брокер; анонимный вход и неверный
  пароль отклоняются;
- права из `acl` работают как задумано: `homeassistant` видит всё; `zigbee2mqtt` — только
  `zigbee2mqtt/#` и `homeassistant/#`; пользователь без блока в `acl` не видит ничего и его
  публикации в чужие темы не проходят;
- retained-сообщение переживает перезапуск брокера; `mqtt-user` (в том числе ввод пароля
  с клавиатуры), `apply-config` (битый конфиг и битые права не применяются) и `probe` работают;
- страница первой настройки Zigbee2MQTT 2.14.4 получает MQTT и адаптер из настроек
  приложения; канал задаётся на вкладке Advanced (смотрел данные страницы и её код, ничего
  не отправляя).

Что известно об SLZB:

- Два радио EFR32MG24, Ethernet 10/100 — **линк 100 Мбит/с здесь норма**. Веб-интерфейс —
  только HTTP, порт 80. Радио 1 отдаётся по TCP на порту 6638; для EFR32 адаптер
  в Zigbee2MQTT — **ember**, скорость 115200.
- Подписи интерфейса SLZB-OS в шаге 5 — для 3.4.x, по руководству **(не проверено)**.
- **Кнопку на корпусе не нажимать:** короткое нажатие переводит устройство в режим USB, и оно
  пропадает из сети. Нажали — нажмите ещё раз, оно перезагрузится обратно.

## Цель

- SLZB-MR5U питается от `rb5009/ether6`, живёт в IOT на 10.77.20.11 и открывается с ПК по
  `http://iot-hub.home.xionix.xyz/` — **сделано**.
- В IOT работает брокер MQTT — контейнер `mqtt-broker`, 10.77.20.12, имя
  `iot-mqtt.home.xionix.xyz`; без логина и пароля он никого не пускает.
- Сеть Zigbee ведёт Zigbee2MQTT в Home Assistant; одно устройство привязано, видно в Home
  Assistant и работает, в том числе после перезагрузки SLZB и сервера.

## Допущения

- **Zigbee2MQTT** — решение владельца. **Брокер — Mosquitto в отдельном контейнере в IOT,
  а не приложение в Home Assistant** — выбрал я по вашему поручению; главная причина — права
  на темы для каждого клиента в git (пароль Qingping будет знать его облако, и он не должен
  давать управление Zigbee), у приложения это требует доступа к файлам Home Assistant,
  которого у нас намеренно нет. Плюсы, минусы и отклонённые варианты — `docs/decisions.md`.
  Не согласны — скажите до шага 3: вариант «Mosquitto приложением» — это три пункта
  в браузере вместо шага 3.
- **Брокер и его проверки переехали сюда из этапа 20**; этап 20 — Qingping и runbook.
- **Контейнер:** номер 212 (200 + последний октет адреса IOT), имя `mqtt-broker`, Alpine 3.24,
  непривилегированный, 1 ядро, 128 МБ памяти, диск 2 ГБ, автозапуск. Один интерфейс — `vmbr0`
  с тегом 20, MAC `BC:24:11:77:20:12`, аренда `mqtt-broker`. Интернета у него нет; на время
  установки — запись в `iot-internet` на 30 минут, блок сам её убирает. SSH нет: вход
  с сервера, `pct enter 212`.
- **Брокер:** порт 1883 без TLS (трафик не выходит из IOT; из MAIN и VPN — через роутер),
  анонимный вход запрещён. Два пользователя: `homeassistant` — все темы, `zigbee2mqtt` —
  `zigbee2mqtt/#` и `homeassistant/#`. Чего нет в `services/mqtt-broker/acl` — то запрещено.
- **Home Assistant и Zigbee2MQTT ходят к брокеру по адресу 10.77.20.12, а не по имени:** все
  трое на одном сервере, и связь между ними не должна зависеть от DNS и роутера. Имя
  `iot-mqtt` — для IoT-устройств.
- **Zigbee2MQTT — приложение Home Assistant** (не Edge), со своим сторожем: `watchdog:
  default` перезапускает его, когда пропадает радио. MQTT и адаптер заданы в настройках
  приложения.
- **Канал Zigbee — 20.** Wi-Fi 2,4 ГГц у нас — 20 МГц на каналах 1, 6, 11; Zigbee 15, 20 и 25
  лежат между ними. 20 оставляет 15 и 25 для Thread (этап 19). По умолчанию Zigbee2MQTT взял
  бы 11 — под Wi-Fi 1.
- **Радио 2 этап не трогает** — этап 19 (Thread).
- **Защита SLZB (шаг 5), которой в дизайне не было:** пароль на веб-интерфейс, пароль на
  запасную точку доступа Wi-Fi и список адресов для порта радио — только Home Assistant
  (10.77.20.10; Zigbee2MQTT выходит в сеть с его адреса). В IOT живут недоверенные
  устройства, а порт 6638 без списка даёт любому из них управление сетью Zigbee. В дизайн
  это уже вписано. Не согласны — пропустите пункты 1–3 шага 5 и скажите при закрытии.
- **Интеграция «SMLIGHT SLZB» в Home Assistant не добавляется:** дизайн её не требует,
  а обновление радио, запущенное из Home Assistant, на 3.4.x стирает сеть Zigbee в радио
  (Known issues). Home Assistant покажет её в Discovered — не добавляйте.
- **«Стартует вместе с хостом» и «связь восстанавливается сама» проверяются перезагрузкой
  сервера** (шаг 6), как на этапе 16: на несколько минут пропадут Home Assistant, контроллер
  UniFi и веб-имена; Wi-Fi и интернет не затронуты. Заодно закроется непроверенный автозапуск
  VM Home Assistant с этапа 17.
- **Полные бэкапы роутера и свитча не снимаются:** на роутер добавляются две аренды, свитч
  не меняется.

## До начала

- Шаги 1–2 выполнены; с ПК работают `ssh rb5009` и `ssh pve`, Home Assistant открывается.
- Одно Zigbee-устройство для проверки, с живой батарейкой, и его инструкция по сбросу.
- **Четыре новых пароля в менеджере паролей:** брокер — `homeassistant` и `zigbee2mqtt`
  (каждый — 20–30 латинских букв и цифр, без других знаков: один из них вписывается в YAML);
  веб-интерфейс SLZB и его запасная точка Wi-Fi (не короче 8 символов). В репозиторий
  и в разговор они не попадают.
- Времени — 40–60 минут. Команды — в терминале основного ПК, блоки вставляются целиком,
  кроме помеченных «по одной».

## Шаги

### 1. Включить SLZB и закрепить адрес — выполнен

> Выполнен 2026-12-16 в 15:36, ветка 1а: MAC 72:AF:09:BD:E2:7C, аренда `bound`, линк
> 100 Мбит/с, PoE 1,1 Вт. Текст шага оставлен как был.

Руками: включите SLZB в **`rb5009/ether6`** (блок питания USB не нужен). Подождите минуту.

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

Что это делает: находит MAC устройства на порту, закрепляет за ним 10.77.20.11 с отметкой
`iot-internet`, перезапускает питание порта и через минуту показывает аренду, линк и PoE.

Проверка:

- `ether6: slzb-mr5u, MAC … -> 10.77.20.11, питание порта перезапущено`;
- аренда `slzb-mr5u` — без флага `D`, статус `bound`; в `iot-internet` — 10.77.20.10
  и 10.77.20.11;
- `status: link-ok`, `rate: 100Mbps`; `poe-out-status: powered-on`, мощность — единицы ватт;
- `ping` проходит; `web: 200`.

Развилки:

- 1а. Всё так — дальше.
- 1б. **`СТОП: … найдено: ''`** — устройство ещё не загрузилось или не запитано. Подождите
  минуту и повторите блок. Снова пусто — пришлите мне
  `ssh rb5009 '/interface/ethernet/poe/monitor ether6 once'`.
- 1в. **MAC-адресов несколько** — в порт включено что-то ещё; пришлите мне вывод.
- 1г. **Аренда не `bound`** или `power-cycle` выругался — выньте кабель SLZB на 10 секунд,
  подождите минуту, повторите блок начиная со строки `ssh rb5009 '/ip/dhcp-server/lease/print…`.
- 1д. **`web:` не 200, а `ping` проходит** — запишите код и идите дальше: откройте адрес
  в браузере (шаг 2).

### 2. Браузер: время и прошивка — выполнен

> Выполнен 2026-12-16 к 16:10: SLZB-OS 3.4.8, прошивка обоих радио 20250718, радио 1 —
> Zigbee Coordinator; `devices/slzb-mr5u/ha_info.json` сохранён. Версии «было» не записаны.
> Текст шага оставлен как был.

Руками, в браузере на ПК: **`http://iot-hub.home.xionix.xyz/`** — именно `http://`, HTTPS
у устройства нет. Пароль не спросит.

1. **Dashboard**, таблица Device information: запишите Firmware version в колонке Core
   и версии обоих радио — «было».
2. **Mode**: у первого радио должен быть включён **Zigbee Coordinator**, Connection mode —
   **Ethernet connection**. Второе радио не трогайте.
3. **Settings and Tools → Time settings**: Time Zone — Minsk (город искать в группе GMT+3)
   → **Save**.
4. **Settings and Tools → Firmware update**: Select the firmware update channel —
   **Release** → **Save**. Карточка **SLZB OS update (OTA)** → **Check for updates** →
   **Flash** у самой новой версии (без `.dev` в имени). Не отключайте питание; страница
   вернётся сама через 1–2 минуты. Уже стоит самая новая — пропустите.
5. Там же — карточка радио с чипом **EFR32MG24** (их две; нужна та, у которой пометка
   `(Installed)` стоит в группе Zigbee Coordinator; если так у обеих — первая) → **Check for
   updates** → если в группе Zigbee Coordinator есть версия новее установленной — **Flash**.
   Галочку **Clear NVM memory** не трогайте: сети в радио ещё нет. Около минуты.

Затем на ПК:

```
cd ~/work/dmkulazhenko/homenet
mkdir -p devices/slzb-mr5u
curl --noproxy '*' -s -m 10 http://10.77.20.11/ha_info | python3 -m json.tool | tee devices/slzb-mr5u/ha_info.json
```

Проверка: JSON с `"model": "SLZB-MR5U"`, `"sw_version"` — версия из пункта 4, в `radios` —
два радио. Секретов в нём нет: модель, MAC, адрес, версии.

Развилки:

- 2а. Всё так — дальше.
- 2б. **Интерфейс другой** — слева меню с группами Radios, Network, System: на устройстве
  уже 3.5.0. Те же действия там: режим радио — Radios → Radio 1, карточка Mode; время —
  System → Time settings; прошивка — System → Firmware update (канал называется Stable,
  галочка — Erase network data). Бету не откатывайте, напишите мне версию.
- 2в. **Check for updates ничего не показывает или ошибка** — список читает браузер, файл
  качает само устройство. Проверьте `ssh rb5009 '/ip/firewall/address-list/print where list=iot-internet'`
  (должен быть 10.77.20.11) и что `https://updates.smlight.tech/firmware/slzb06x/core/`
  открывается в браузере. Не помогло — идите дальше со старой версией и напишите мне.
- 2г. **У первого радио режим не Zigbee Coordinator** — на странице Mode нажмите переключатель
  Zigbee Coordinator → **Next** → **Change mode to …**, дождитесь установки прошивки радио
  (около минуты), затем пункт 5.
- 2д. **Команда `curl` выдала не JSON** — идите дальше, вывод пришлите мне при закрытии.

### 3. Брокер MQTT: контейнер, Mosquitto, пользователи, имя

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 '/ip/dhcp-server/lease/add server=iot mac-address=BC:24:11:77:20:12 address=10.77.20.12 comment=mqtt-broker; /ip/firewall/address-list/add list=iot-internet address=10.77.20.12 timeout=30m comment="temp: mqtt-broker install"; /ip/dhcp-server/lease/print where comment=mqtt-broker'
scp -qr services/mqtt-broker pve:/root/
ssh pve 'bash -s' <<'EOF'
set -eu
ID=212; MAC=BC:24:11:77:20:12; D=/root/mqtt-broker
TPL=alpine-3.24-default_20261105_amd64.tar.xz
stop() { echo "СТОП: $*" >&2; exit 1; }
[ ! -e /etc/pve/lxc/$ID.conf ] && [ ! -e /etc/pve/qemu-server/$ID.conf ] || stop "номер $ID занят"
[ -s /var/lib/vz/template/cache/$TPL ] || stop "нет шаблона $TPL"
pct create $ID local:vztmpl/$TPL --hostname mqtt-broker --ostype alpine --unprivileged 1 \
    --cores 1 --memory 128 --swap 128 --rootfs local-lvm:2 \
    --net0 "name=eth0,bridge=vmbr0,tag=20,hwaddr=$MAC,ip=dhcp" \
    --nameserver 10.77.20.1 --searchdomain home.xionix.xyz --onboot 1
pct start $ID
for i in $(seq 20); do
    pct exec $ID -- ip -4 addr show eth0 </dev/null | grep -q 'inet 10\.77\.20\.12/' && break
    sleep 3
done
pct exec $ID -- ip -4 addr show eth0 </dev/null
pct exec $ID -- ip -4 addr show eth0 </dev/null | grep -q 'inet 10\.77\.20\.12/' || stop "у контейнера нет адреса 10.77.20.12 — развилка 3г"
pct exec $ID -- mkdir -p $D </dev/null
for f in install.sh mosquitto.conf acl mqtt-user apply-config; do
    pct push $ID $D/$f $D/$f
done
pct exec $ID -- sh $D/install.sh </dev/null
pct exec $ID -- rm -rf $D </dev/null
rm -rf $D
EOF
ssh rb5009 '/ip/firewall/address-list/remove [find list=iot-internet comment="temp: mqtt-broker install"]; /ip/firewall/address-list/print where list=iot-internet; /ip/dhcp-server/lease/print where comment=mqtt-broker'
services/mqtt-broker/probe
```

Что это делает: закрепляет аренду и на полчаса даёт адресу интернет; создаёт контейнер 212
в IOT, ставит в него Mosquitto с конфигом и правами из репозитория; забирает интернет
и проверяет брокер с ПК.

Проверка:

- у `eth0` адрес 10.77.20.12/24;
- `=== Alpine 3.24.…`, `=== mosquitto version 2.1.2` (или новее), `ГОТОВО: брокер установлен
  и запущен`;
- в `iot-internet` — только 10.77.20.10 и 10.77.20.11; аренда `mqtt-broker` — без флага `D`,
  `bound`;
- `10.77.20.12:1883: открыт, анонимный вход отклонён (код 5: не авторизован)`.

Затем пользователи — **по одной команде**, каждая дважды спросит пароль (ввод не
отображается; вставка из менеджера паролей работает):

```
ssh -t pve 'pct exec 212 -- /usr/local/bin/mqtt-user add homeassistant'
```

```
ssh -t pve 'pct exec 212 -- /usr/local/bin/mqtt-user add zigbee2mqtt'
```

Проверка: после каждой — `ГОТОВО: пользователь … записан, брокер перечитал файл`, без строки
`ВНИМАНИЕ`.

И имя брокера:

```
cd ~/work/dmkulazhenko/homenet
scripts/dns.py apply
scripts/dns.py check | tail -3
```

Проверка: `apply` меняет `iot-mqtt.home.xionix.xyz` на 10.77.20.12 в Cloudflare и на роутере,
больше ничего; `check` — `Всё сходится`.

Развилки:

- 3а. Всё так — дальше.
- 3б. **«СТОП: номер 212 занят»** после неудачной попытки — `ssh pve 'pct stop 212; pct
  destroy 212'` и повторите первый блок без строки `ssh rb5009 '/ip/dhcp-server/lease/add…`
  (но запись интернета добавьте заново, если прошло больше получаса:
  `ssh rb5009 '/ip/firewall/address-list/add list=iot-internet address=10.77.20.12 timeout=30m comment="temp: mqtt-broker install"'`).
  Ошибку первой попытки пришлите мне.
- 3в. **«СТОП: нет шаблона»** — `ssh pve 'pveam update && pveam download local alpine-3.24-default_20261105_amd64.tar.xz'`,
  затем как 3б.
- 3г. **«СТОП: у контейнера нет адреса 10.77.20.12»** (адреса нет или он из 10.77.20.2xx) —
  аренда не добавилась или контейнер стартовал раньше неё. Проверьте
  `ssh rb5009 '/ip/dhcp-server/lease/print where server=iot'`, затем `ssh pve 'pct reboot 212'`,
  через минуту `ssh pve 'pct exec 212 -- ip -4 addr show eth0'`; адрес верный — дальше как 3д.
- 3д. **«СТОП: пакеты Alpine недоступны»** или блок оборвался после создания контейнера —
  повторить только установку: блок «Обновить Mosquitto и Alpine» из `runbooks/mqtt-broker.md`
  (он сам даёт и забирает интернет).
- 3е. **`probe`: не отвечает** — `ssh pve 'pct exec 212 -- rc-service mosquitto status; pct exec 212 -- tail -20 /var/log/mosquitto/mosquitto.log'`
  — пришлите мне.
- 3ж. **`mqtt-user`: «пароль не задан»** — два ввода не совпали; повторите команду.
- 3з. **`check` показывает расхождение у `iot-mqtt` у 1.1.1.1 или 9.9.9.9** — у них старый
  ответ в кэше, до пяти минут; повторите `check` позже, этап это не держит.

### 4. Home Assistant: MQTT и Zigbee2MQTT

Руками, в браузере: `https://ha.home.xionix.xyz/`. Подписи Home Assistant — по документации
2026.12 **(не проверено)**, важен смысл. В **Settings → Devices & services** под Discovered
может появиться **SMLIGHT SLZB** — не добавляйте (см. «Допущения»).

1. **Settings → Devices & services → Add integration → MQTT.** Если спросит, какой брокер, —
   свой, с вводом параметров вручную (не приложение Mosquitto). Broker — `10.77.20.12`,
   Port — `1883`, Username — `homeassistant`, Password — из менеджера → **Submit**.
2. **Settings → Apps → Install app → ⋮ → Repositories**: добавьте
   `https://github.com/zigbee2mqtt/hassio-zigbee2mqtt` → **Close**. В списке — **Zigbee2MQTT**
   (не Edge) → **Install**.
3. Вкладка **Configuration** приложения → **⋮ → Edit in YAML**. Строки `mqtt: {}`
   и `serial: {}` замените на блок ниже (остальное не трогайте), пароль — пользователя
   `zigbee2mqtt` → **Save**:

   ```yaml
   mqtt:
     server: mqtt://10.77.20.12:1883
     user: zigbee2mqtt
     password: <MQTT_ZIGBEE2MQTT_PASSWORD>
   serial:
     port: tcp://10.77.20.11:6638
     adapter: ember
     baudrate: 115200
   watchdog: default
   ```

4. Вкладка **Info**: включите **Start on boot**, **Watchdog** и **Show in sidebar** →
   **Start** → **Open Web UI**.
5. Откроется страница первой настройки (Zigbee2MQTT Onboarding). MQTT и Serial на ней уже
   заполнены значениями из пункта 3 — сверьте. Вкладка **Advanced**: **channel** — `20`;
   PAN ID, Extended PAN ID и Network key не трогайте (сгенерируются) → **Submit**. Через
   минуту обновите страницу — появится интерфейс Zigbee2MQTT.
6. В Zigbee2MQTT включите **Permit join**; на Zigbee-устройстве — сброс по его инструкции.
   Устройство появится в списке; дайте ему имя.
7. В Home Assistant: **Settings → Devices & services → MQTT** — то же устройство. Проверьте,
   что оно работает: состояние меняется (кнопка, датчик) или оно слушается команды из Home
   Assistant (лампа, розетка).

Затем на ПК:

```
ssh pve 'pct exec 212 -- grep "New client connected" /var/log/mosquitto/mosquitto.log' | tail -4
```

Проверка: есть строки с `u'homeassistant'` и с `u'zigbee2mqtt'`, адрес в обеих — 10.77.20.10.

Развилки:

- 4а. Всё так — дальше.
- 4б. **MQTT: «Failed to connect»** — неверный пароль или опечатка в адресе. Что видит
  брокер: `ssh pve 'pct exec 212 -- tail -5 /var/log/mosquitto/mosquitto.log'`;
  `not authorised` — пароль: команда `mqtt-user add homeassistant` из шага 3 заново.
- 4в. **Страница первой настройки не открылась, приложение остановилось** — вкладка **Log**
  приложения. `MQTT error` / `Not authorized` — пароль `zigbee2mqtt` (пункт 3 или `mqtt-user
  add zigbee2mqtt`); ошибка адаптера — проверьте `tcp://10.77.20.11:6638` и что в SLZB на
  странице Mode у первого радио включён Zigbee Coordinator. Не разобрались — пришлите мне
  последние 30 строк журнала **без строк с паролем**.
- 4г. **На странице первой настройки MQTT или Serial пусты** — впишите те же значения, что
  в пункте 3, там же.
- 4д. **Устройство есть в Zigbee2MQTT, но не в Home Assistant** — в Zigbee2MQTT: Settings →
  Home Assistant integration — должна быть включена; затем перезапустите приложение.

### 5. ⚠ Защита SLZB и его перезагрузка

После этого шага веб-интерфейс SLZB спрашивает пароль. Забытый пароль прочитать нельзя —
только сброс кнопкой (см. «Если что-то не так»); сеть Zigbee и прошивки сброс не трогает.

Руками, `http://iot-hub.home.xionix.xyz/` → **Security** (одна карточка, одна кнопка Save):

1. **Enable web server authentication** — включить; Login — `admin`, Password — свой пароль
   из менеджера (заводской `admin` не оставлять).
2. **Enable IP whitelist for socket** — включить; **Allowed IP 1** — `10.77.20.10`.
3. **Activate password for Fallback Wi-Fi AP** — включить, второй пароль.
4. **Disable web server when socket is connected** и список для OTBR REST API — не трогать.
5. **Save**, затем **Reboot** под меню. Подождите минуту, войдите с новым паролем.

Через три минуты после Reboot — на ПК:

```
curl --noproxy '*' -s -m 10 -o /dev/null -w 'ha_info без пароля: %{http_code}\n' http://10.77.20.11/ha_info
timeout 6 bash -c 'exec 3<>/dev/tcp/10.77.20.11/6638 || exit 7; read -t 3 -n 1 -u 3 _; [ $? -eq 1 ] && exit 8; exit 9' 2>/dev/null
case $? in 7|8|124) echo "6638 с ПК: закрыт — список работает";; *) echo "6638 с ПК: ОТКРЫТ — список не действует";; esac
```

Проверка: `ha_info без пароля: 401`; `6638 с ПК: закрыт — список работает`. И главное —
**Zigbee-устройство снова работает само**, без действий в Home Assistant: Zigbee2MQTT теряет
радио, останавливается и через минуту сторож запускает его заново (дайте до пяти минут).

Развилки:

- 5а. Всё так — дальше.
- 5б. **Zigbee-устройство не ожило за пять минут.** Settings → Apps → Zigbee2MQTT: если
  приложение остановлено — **Start**, и посмотрите вкладку **Log**. Ожило после этого —
  идите дальше и напишите мне: связь восстановилась не сама. В журнале ошибка подключения
  к адаптеру — в SLZB → Security снимите **Enable IP whitelist for socket**, Save, Reboot;
  заработало — значит, Zigbee2MQTT приходит с другого адреса: пришлите мне строки журнала
  об адаптере.
- 5в. **`6638 с ПК: ОТКРЫТ`** — список не применился: проверьте галочку и адрес, Save
  и Reboot ещё раз. Проба могла сбить связь Zigbee2MQTT с радио — подождите пару минут
  и проверьте устройство. Снова открыт — идите дальше и напишите мне.
- 5г. **`ha_info без пароля: 200`** — пароль не включился: пункт 1 заново.

### 6. Перезагрузка сервера, PoE, выгрузка

На несколько минут пропадут Home Assistant, контроллер UniFi и веб-имена; Wi-Fi и интернет
работают.

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'reboot'
sleep 120
for i in $(seq 40); do [ "$(curl --noproxy '*' -s -m 5 -o /dev/null -w '%{http_code}' https://ha.home.xionix.xyz/)" = 200 ] && break; sleep 10; done
for n in pve unifi router-ui switch-main-ui ha; do curl --noproxy '*' -s -m 10 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
services/mqtt-broker/probe
ssh pve 'pct exec 212 -- grep "New client connected" /var/log/mosquitto/mosquitto.log' | tail -4
ssh rb5009 '/interface/ethernet/poe/monitor ether2,ether6 once; /system/health/print' | grep -E "name:|poe-out-(status|voltage|current|power):|poe-out-consumption"
scripts/snapshot.sh
git status --short
```

Проверка:

- пять имён — `200` (`unifi` может ответить позже остальных — повторите строку через пару минут);
- `10.77.20.12:1883: открыт, анонимный вход отклонён`;
- свежие (после перезагрузки) строки входа `u'homeassistant'` и `u'zigbee2mqtt'`;
- у `ether6` — `powered-on`; суммарное `poe-out-consumption` — намного меньше 76 Вт;
- `rb5009: обновлён …`, `ninkear-m7: обновлён …`, `crs310: без изменений`; в `git status` —
  `devices/rb5009/export.rsc`, новый `devices/ninkear-m7/etc/pve/lxc/212.conf`, новый
  `devices/slzb-mr5u/` и файлы, которые менял я.

Руками: через несколько минут после загрузки **Zigbee-устройство работает само** — ничего
в Home Assistant и Zigbee2MQTT запускать не пришлось.

- 6а. Всё так.
- 6б. **Zigbee-устройство не работает через пять минут** — Settings → Apps → Zigbee2MQTT:
  запущено ли, что в Log; запишите и пришлите мне. Затем **Start** (или Restart).
- 6в. **`ha` не `200` через десять минут** — `services/home-assistant/set-network --show`;
  вывод пришлите мне.

Напишите «закрываем этап» и одной строкой: что за Zigbee-устройство привязали, версии «было»
из шага 2, какие были развилки. Остальное сниму сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 18.

| Проверка | Где |
|---|---|
| SLZB запитан по PoE, адрес закреплён, прошивка обновлена; версия, MAC и потребление записаны | шаги 1–2 — сделано; `inventory.yaml`, `ha_info.json` |
| Веб-интерфейс SLZB открывается из MAIN по имени | шаг 2 — сделано |
| Контейнер брокера получает закреплённый адрес IOT и стартует вместе с хостом; интернета нет | шаг 3: адрес, аренда, список `iot-internet`; шаг 6: `probe` после перезагрузки сервера |
| Брокер требует логин и пароль, анонимное подключение отклоняется; имя резолвится в его адрес | шаг 3: `probe`, `scripts/dns.py check` |
| Zigbee2MQTT подключён к радио и к брокеру; устройство привязано, видно в Home Assistant и работает | шаг 4 |
| После перезагрузки SLZB, брокера и Home Assistant связь восстанавливается сама | шаг 5 (SLZB) и шаг 6 (сервер целиком) |
| Суммарное потребление PoE в пределах бюджета | шаг 6: `poe-out-consumption` против 76 Вт |

В diff ожидаются:

- `devices/rb5009/export.rsc` — две новые строки в `/ip dhcp-server lease`: 10.77.20.11
  (`address-lists=iot-internet`, `comment=slzb-mr5u`) и 10.77.20.12 (`comment=mqtt-broker`,
  без `address-lists`), обе `server=iot`; в `/ip dns static` у `iot-mqtt.home.xionix.xyz`
  адрес 10.77.20.12;
- `devices/ninkear-m7/etc/pve/lxc/212.conf` — новый файл; `121.conf`, `122.conf`, `124.conf` —
  без изменений;
- `devices/crs310/` — без изменений;
- `devices/slzb-mr5u/ha_info.json` — новый файл, без секретов.

## Если что-то не так

- **Брокер** — `runbooks/mqtt-broker.md`: проверка, журнал, пользователи, права.
- **SLZB пропал из сети после нажатия кнопки** — он в режиме USB. Короткое нажатие ещё раз:
  перезагрузится в режим сети.
- **SLZB не отвечает** — перезапустить питание порта:
  `ssh rb5009 '/interface/ethernet/poe/power-cycle ether6 duration=5s'`, через минуту
  `ping 10.77.20.11`.
- **Забыт пароль веб-интерфейса SLZB** — сброс к заводским настройкам (3.4.x, модели U):
  выньте кабель, вставьте и сразу, в первую секунду, нажмите кнопку и держите около пяти
  секунд, пока не замигают индикаторы. Нажали слишком рано — не загрузится (переткните
  кабель), слишком поздно — уйдёт в режим USB (короткое нажатие вернёт). Сброс стирает
  настройки и пароли; прошивки, режимы радио и сеть Zigbee остаются. Адрес вернётся тот же —
  аренда на роутере. После сброса — шаг 2, пункт 3, и шаг 5.
- **Обновление радио SLZB** — только из его веб-интерфейса, сняв **Clear NVM memory**,
  и **сначала остановив Zigbee2MQTT** (он при остановке сохраняет свежую копию сети).
  Автообновление радио (Zigbee Automatic Update) не включать.
- **С ПК порт 6638 закрыт, а Zigbee2MQTT работает** — так и задумано (шаг 5).
- **`https://iot-hub…` не открывается** — у устройства только HTTP: `http://`.
- **Сменить канал Zigbee, адрес радио или брокера у Zigbee2MQTT** — настройки приложения
  (пункт 3 шага 4) и его Settings; смена канала может потребовать перепривязки устройств.

## Откат

Остальная сеть этапом не затронута; откат — убрать добавленное.

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'pct stop 212; pct destroy 212 --purge'
ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=mqtt-broker]'
```

Руками: в Home Assistant удалить приложение Zigbee2MQTT (Settings → Apps) и интеграцию MQTT
(Settings → Devices & services → ⋮ → Delete). Имя `iot-mqtt` после этого ведёт на незанятый
адрес — это безвредно; вернуть прежний адрес — строка `iot-mqtt` в `dns.records`
и `scripts/dns.py apply`.

SLZB целиком: `ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=slzb-mr5u]'`, вынуть
кабель из `ether6`; настройки самого SLZB — сброс кнопкой (см. выше).

## Не проверено

Список составлен до применения; что из него выяснилось — в «Итог применения».

- Подписи интерфейса SLZB-OS 3.4.x (шаг 5) и диалогов Home Assistant 2026.12 (шаг 4) — по
  документации.
- Запускается ли приложение Zigbee2MQTT без приложения Mosquitto: в его описании служба MQTT
  помечена как нужная, но скрипт запуска берёт её настройки, только если свои не заданы, —
  с чужим брокером должно работать. Не запустится — развилка 4в, журнал мне.
- Что отвечает веб-интерфейс SLZB без пароля после шага 5 (ожидается 401) и как именно
  список адресов отказывает чужому клиенту на порту 6638. Проба шага 5 считает порт закрытым,
  если соединение отклонено, сразу разорвано или не устанавливается; принятое и молча
  удерживаемое соединение она называет «ОТКРЫТ».
- С какого адреса Zigbee2MQTT приходит к SLZB и к брокеру (ожидается 10.77.20.10) — покажут
  журнал брокера в шаге 4 и проверка шага 5.
- Возвращается ли Zigbee2MQTT сам после перезагрузки SLZB и после перезагрузки сервера —
  проверяют шаги 5 и 6.

## Итог применения (2026-12-16)

Шаги 1–2 владелец прошёл между 15:30 и 16:10, шаги 3–6 — между 17:00 и 18:50, и закрыл этап
словами «всё шло по основным веткам развилок из гайда»; гайд по ходу не правился.
**Zigbee-устройство не привязывалось** — у владельца его не было под рукой: пункты 6–7 шага 4
и проверки «устройство снова работает само» в шагах 5 и 6 не выполнены. Этап закрыт без них
решением владельца; он сделает их позже и напишет, если что-то не так. Версии прошивок «было»
(шаг 2) и тип устройства владелец не называл.

Что снято Claude под `claude` и с ПК в 18:54–19:00:

- **Выгрузка** совпала с ожидаемой. `devices/rb5009/export.rsc`: аренды 10.77.20.11
  (`slzb-mr5u`, `address-lists=iot-internet`) и 10.77.20.12 (`mqtt-broker`, без
  `address-lists`), запись `iot-mqtt.home.xionix.xyz` — 10.77.20.12, теперь с комментарием
  `inventory.yaml dns.records` (прежняя, с комментарием этапа 17, заменена скриптом). Новый
  `devices/ninkear-m7/etc/pve/lxc/212.conf` — как в команде шага 3. Свитч и остальные гости —
  без изменений. Повторный `scripts/snapshot.sh` — «без изменений» у всех трёх.
- **Шаг 3.** Аренда `mqtt-broker` — `bound`, `host-name=mqtt-broker`; в `iot-internet` только
  10.77.20.10 и 10.77.20.11 — временная запись установки убрана. `probe`: «открыт, анонимный
  вход отклонён (код 5: не авторизован)». `scripts/dns.py check` — «Всё сходится», с ПК имя
  `iot-mqtt` резолвится в 10.77.20.12. Версии Alpine и Mosquitto видел владелец, вывод не
  записан.
- **Шаг 4.** Снаружи не виден: интеграция MQTT, приложение Zigbee2MQTT, канал 20 и входы обоих
  пользователей в журнале брокера — со слов владельца. Приложение Zigbee2MQTT с чужим
  брокером, без приложения Mosquitto, запустилось.
- **Шаг 5.** Веб-интерфейс SLZB без пароля отвечает 401 — и страница, и `/ha_info`.
  **Список адресов порта радио не подтверждён:** в 18:54 и 18:58 с ПК (10.77.10.50, роутер
  между MAIN и IOT адрес не подменяет) порт 6638 принял соединение и не закрыл его за 20
  секунд, порт 7638 — так же за 3 секунды. Проба шага 5 на такое отвечает «6638 с ПК:
  ОТКРЫТ». Данные в порт Claude не отправлял (это вмешательство в радио), поэтому неясно,
  пускает ли SLZB чужого клиента к радио или принимает соединение и молча его игнорирует.
  Причина нашлась: пункт 2 шага 5 (список адресов) владелец пропустил. Около 19:17 он его
  включил и перезагрузил SLZB; в 19:18 порты 6638 и 7638 принимают соединение с ПК и сами
  закрывают его через 0,3 секунды, проба шага 5 отвечает «6638 с ПК: закрыт — список
  работает», `/ha_info` без пароля — по-прежнему 401. Zigbee2MQTT после этой перезагрузки
  поднялся сам, интерфейс открывается (со слов владельца) — сторож работает, и к радио он
  приходит с адреса 10.77.20.10.
- **Шаг 6.** Сервер загрузился в 18:43; по журналу `pve-guests` сама запустила VM 121, VM 122,
  контейнеры 124 и 212 за девять секунд. Пять веб-имён — 200, `probe` проходит. Свежие входы
  `homeassistant` и `zigbee2mqtt` в журнале брокера — со слов владельца. Заодно закрыта
  непроверенная с этапа 17 строка: VM Home Assistant стартует вместе с сервером.
- **PoE.** `ether6` — `powered-on`, 48,4 В, 27 мА, 1,3 Вт; всего роутер отдаёт 7 Вт из 76.
- **Проверки прошлых этапов.** `uptime` роутера 9 ч 18 мин, `link-downs=0` у `ether8` — суток
  нет (истекают 2026-12-17 в 09:36); `/var/lib/vz/dump` пуст — первый ночной архив VM 121
  будет в 03:00.

В корне репозитория лежал файл владельца `notes.txt` с паролями — он добавлен в `.gitignore`,
в коммит не входит.
