# Home Assistant: VM, сеть, доступ

Как устроено — `docs/design.md`, «Home Assistant и IoT». Здесь — как с ним работать и как
собрать VM заново — «Восстановить с нуля».

## Коротко

- VM 121 `home-assistant` на сервере Proxmox, Home Assistant OS (`inventory.yaml`,
  `services.home-assistant`). Два интерфейса: IOT 10.77.20.10 — основной, с маршрутом по
  умолчанию и интернетом (аренда с отметкой `iot-internet`); MAIN 10.77.10.21 — статический,
  без шлюза.
- Вход для людей — `https://ha.home.xionix.xyz/`, дома и через VPN: HTTPS принимает reverse
  proxy и ходит в Home Assistant по HTTP на 10.77.10.21:80.
- SSH в VM нет. Команды `ha` — с ПК через гостевой агент Proxmox, запускает владелец
  (на сервер они идут под root). Claude читает Home Assistant через MCP —
  «Claude Code (MCP)».
- С ПК адрес в IOT (10.77.20.10) не открывается, хотя ping проходит: запрос приходит в IOT
  через роутер, ответ уходит через интерфейс MAIN мимо него, и роутер отбрасывает такое
  соединение как invalid (проверено). С ПК — имя `ha` или 10.77.10.21.
- Веб-интерфейс — на порту 80; порт 8123 закрыт.
- В VM проброшен Bluetooth-адаптер сервера (`usb0: host=0bda:b85b`). Бэкап — задание `vzdump`
  каждую ночь в 03:00, архивы — в `/var/lib/vz/dump` на сервере; восстановление —
  `runbooks/backup-restore.md` (пробное восстановление прошло).

## Команды в VM

```
cd ~/work/dmkulazhenko/homenet
services/home-assistant/ha info              # версии и состояние
services/home-assistant/ha network info      # интерфейсы
services/home-assistant/ha core logs         # журнал Home Assistant
services/home-assistant/ha core restart      # перезапуск Home Assistant
```

Аргументы с пробелами не поддерживаются; долгой команде — `HA_TIMEOUT=600` перед ней.
Перезагрузка всей VM — `ssh pve 'qm reboot 121'`, не `ha host reboot`. Консоль —
`ssh -t pve 'qm terminal 121'` (вход `root` без пароля, выход `Ctrl+O`).

## Сеть

```
services/home-assistant/set-network --show   # показать и сверить с дизайном
services/home-assistant/set-network          # привести к дизайну
```

Скрипт ищет интерфейсы по MAC из `inventory.yaml` и меняет только то, что расходится. Нужен
после восстановления VM из чужого бэкапа, переустановки или смены сетевых карт VM. Вывод
`--show` при закрытии этапа сохраняется в `devices/home-assistant/network.txt`.

В самом Home Assistant (Settings → System → Network) руками заданы две вещи: оба адаптера
в разделе Network adapter и доверенный прокси в разделе HTTP server.

## Claude Code (MCP)

Claude Code на ПК читает Home Assistant через встроенный MCP-сервер: состояния, историю,
журналы, автоматизации, интеграции. Менять ничего не может — включён **Read-only**. Он
действует на адрес `/api/mcp`, а не на учётную запись: сохранённый на ПК вход
(`~/.claude/.credentials.json`) — администраторский, отзывается удалением пользователя `claude`.

**Настроить заново.** В `~/.claude/settings.json`, раздел `env`, в `NO_PROXY` должно быть
`.home.xionix.xyz` — иначе запрос уйдёт в NordVPN. Затем в Home Assistant:

1. **Settings → System → Network → Home Assistant URL**, поле **Internet** —
   `https://ha.home.xionix.xyz` → **Save**.
2. **Settings → People → Users → Add user**: `claude`, включить **Local access only**
   и **Administrator**; пароль — в менеджер.
3. **Settings → System → AI → Model Context Protocol → Enable**; шестерёнка у **Main URL** —
   включить **Read-only**, остальное не трогать → **Submit**.

На ПК, в обычном терминале; войти в браузере пользователем `claude`:

```
cd ~/work/dmkulazhenko/homenet
claude mcp add --transport http --client-id http://localhost:8976/ --callback-port 8976 home-assistant https://ha.home.xionix.xyz/api/mcp
claude mcp login home-assistant
claude mcp list | grep home-assistant
```

Проверка: `✔ Connected`; Claude Code перезапустить. `--client-id` обязателен: без него Home
Assistant сам идёт за описанием клиента на `claude.ai`, а с домашнего адреса тот закрыт.

- **`Needs authentication`** — вход не использовался 90 дней: `claude mcp login home-assistant`.
- **`timed out after 30000ms`** — нет `.home.xionix.xyz` в `NO_PROXY`.
- **`MCP endpoint not found`** — MCP в Home Assistant выключен.
- **`Invalid redirect URI`** — подключение добавлено без `--client-id`.

Отключить: `claude mcp logout home-assistant`, `claude mcp remove home-assistant`; в Home
Assistant — **Model Context Protocol → ⋮ → Disable** и удалить пользователя `claude`.

## Если не так

- **По имени — 400 Bad Request.** Home Assistant не доверяет прокси. Открыть
  `http://10.77.10.21/` → Settings → System → Network → HTTP server: Trust X-Forwarded-For
  включён, в Trusted proxies — 10.77.10.24 → Save. После перезапуска войти и подтвердить
  настройки в течение 5 минут, иначе вернутся прежние.
- **По имени — 502.** VM выключена или Home Assistant перезапускается:
  `ssh pve 'qm status 121'`, `services/home-assistant/ha core info`.
- **По имени — 404 «Нет такого веб-имени».** В прокси нет блока `ha`:
  `runbooks/reverse-proxy.md`, «Применить Caddyfile».
- **Нет интернета у Home Assistant** (`set-network --show`: «Интернет: хост — нет»). Адрес
  в IOT должен быть 10.77.20.10 и состоять в списке:
  `scripts/ros.sh rb5009 '/ip/firewall/address-list/print where list=iot-internet'`.
- **Прокси недоступен, а Home Assistant нужен.** С устройства в MAIN — `http://10.77.10.21/`.
- **Настройки HTTP server подтвердить не успели, и по адресу тоже не открывается.** Подождать
  5 минут: вернутся прежние настройки, затем задать их заново.
- **`ha: гостевой агент не ответил`.** VM выключена или ещё грузится: подождать минуту,
  `ssh pve 'qm status 121'`. Что на экране VM — `ssh -t pve 'qm terminal 121'` или Console
  у VM 121 в веб-интерфейсе Proxmox; в консоли команды `ha …` пишутся без префикса.
- **Скрипт `ha` повис на `ha host reboot`.** Агент выключается раньше, чем отвечает, и скрипт
  ждёт до тайм-аута. Перезагрузка VM — только `ssh pve 'qm reboot 121'`.
- **Приложение на телефоне дома не подключается, а браузер на ПК — да.** Телефон в `GS-IoT`:
  оттуда прокси недоступен, приложение ходит по `http://10.77.20.10` (Internal URL —
  «Восстановить с нуля», шаг 6). В Safari телефона `http://10.77.20.10/` открывается — дело
  в настройках приложения.

## Восстановить с нуля

Когда VM потеряна, а архива `vzdump` нет (есть — `runbooks/backup-restore.md`, «Гость Proxmox
из архива»). Теряется вся настройка Home Assistant, сеть Zigbee и привязки Matter: устройства
Zigbee и Matter привязываются заново (шаги 5 и 6). Сеть Thread хранит SLZB, брокер MQTT
и датчики Qingping своих настроек не теряют.

- Под рукой: пароли из менеджера — учётная запись Home Assistant, пользователи брокера
  `homeassistant` и `zigbee2mqtt`; телефон с приложением Home Assistant.
- Команды — в терминале основного ПК, блоки вставляются целиком; запускает владелец.
- Подписи интерфейса — по документации Home Assistant 2026.12 и приложения для iOS;
  отличаются — важен смысл.

### 1. Аренда и VM

Аренда адреса IOT на роутере обычно уже есть:

```
ssh rb5009 '/ip/dhcp-server/lease/print where comment=home-assistant'
```

Строки 10.77.20.10 нет — добавить, с отметкой `iot-internet`:

```
ssh rb5009 '/ip/dhcp-server/lease/add server=iot mac-address=BC:24:11:77:20:10 address=10.77.20.10 address-lists=iot-internet comment=home-assistant; /ip/dhcp-server/lease/print where comment=home-assistant'
```

Скачать образ Home Assistant OS, создать из него VM 121 с двумя интерфейсами и запустить:

```
ssh pve 'bash -s' <<'EOF'
set -eu
ID=121
VER=18.4
SUM=756ec485b1b153099ca53e88a5eebd63a801d56b791afe5c6d63ef94a35dc02d
XZ=/var/lib/vz/template/cache/haos_ova-$VER.qcow2.xz
IMG=/var/lib/vz/import/haos_ova-$VER.qcow2
URL=https://github.com/home-assistant/operating-system/releases/download/$VER/haos_ova-$VER.qcow2.xz
stop() { echo "СТОП: $*" >&2; exit 1; }
[ ! -e /etc/pve/qemu-server/$ID.conf ] && [ ! -e /etc/pve/lxc/$ID.conf ] || stop "номер $ID занят"
echo "$SUM  $XZ" | sha256sum -c - >/dev/null 2>&1 || wget -nv -O "$XZ" "$URL" || stop "образ не скачался: $URL"
echo "$SUM  $XZ" | sha256sum -c - || stop "образ $XZ не тот"
mkdir -p /var/lib/vz/import
xz -dc "$XZ" > "$IMG"
qm create $ID --name home-assistant --ostype l26 --machine q35 --bios ovmf \
    --efidisk0 local-lvm:1,efitype=4m,pre-enrolled-keys=0 \
    --cpu host --cores 2 --memory 4096 \
    --scsihw virtio-scsi-pci --scsi0 "local-lvm:0,import-from=$IMG,discard=on,ssd=1" \
    --boot order=scsi0 --serial0 socket --tablet 0 --agent enabled=1 --onboot 1 \
    --net0 virtio=BC:24:11:77:20:10,bridge=vmbr0,tag=20 \
    --net1 virtio=BC:24:11:77:10:21,bridge=vmbr0 \
    --usb0 host=0bda:b85b
rm -f "$IMG" "$XZ"
qm start $ID
for i in $(seq 36); do qm agent $ID ping 2>/dev/null && break; sleep 5; done
qm agent $ID ping && echo "ГОТОВО: VM $ID запущена, агент отвечает"
EOF
```

Проверка: `…qcow2.xz: OK`; `ГОТОВО: VM 121 запущена, агент отвечает`. В ночное задание
`vzdump` новая VM попадает сама.

- Скачивание образа в блоке и `--usb0` в `qm create` — (не проверено): VM создавалась из
  образа, уже лежавшего на сервере, а Bluetooth-адаптер добавлялся после —
  `ssh pve 'qm set 121 --usb0 host=0bda:b85b'`.
- Другая версия Home Assistant OS — `VER` и `SUM` (SHA-256 файла `haos_ova-<версия>.qcow2.xz`
  со страницы релиза на GitHub) (не проверено).
- **«СТОП: номер 121 занят»** после неудачной попытки — `ssh pve 'qm destroy 121'` и блок
  заново. ⚠ Команда удаляет VM вместе с диском: только если это остаток попытки.
- **Агент не ответил за три минуты** (последней строки нет) —
  `ssh pve 'qm status 121; qm config 121'`; экран VM — Console у VM 121 в веб-интерфейсе
  Proxmox.

### 2. Сеть

```
cd ~/work/dmkulazhenko/homenet
services/home-assistant/set-network
ssh rb5009 '/ip/dhcp-server/lease/remove [find dynamic=yes mac-address=BC:24:11:77:10:21]; /ip/dhcp-server/lease/print where comment=home-assistant; /ip/firewall/address-list/print where list=iot-internet'
ping -c 3 10.77.10.21
for i in $(seq 90); do services/home-assistant/ha core info 2>/dev/null | grep -q '^version: 20' && break; sleep 20; done
services/home-assistant/ha core info | grep '^version'
curl --noproxy '*' -s -m 10 -o /dev/null -w 'ha direct: %{http_code} %{redirect_url}\n' http://10.77.10.21/
```

Блок ждёт Supervisor (строки `жду Supervisor: …`, несколько минут), ставит интерфейсу MAIN
адрес 10.77.10.21 без шлюза, убирает его временную аренду из пула и ждёт, пока система
скачает сам Home Assistant (5–15 минут, цикл — до получаса).

Проверка:

- `set-network`: `IOT` — `основной: да`, `auto`, 10.77.20.10/24, шлюз 10.77.20.1; `MAIN` —
  `основной: нет`, `static`, 10.77.10.21/24, шлюз `—`, IPv6 `disabled`; `Интернет: хост — да,
  Supervisor — да`; `ОК: сеть соответствует дизайну`;
- аренда 10.77.20.10 — без флага `D`, статус `bound`; в `iot-internet` есть 10.77.20.10;
- `ping` проходит; `version: 20…` (не `landingpage`);
- `ha direct: 302 http://10.77.10.21/onboarding.html`.

Если не так:

- **`РАСХОЖДЕНИЕ: IOT: адрес не 10.77.20.10/24`** — аренды нет или VM стартовала раньше неё:
  команда аренды из шага 1, `ssh pve 'qm reboot 121'`, через две минуты — блок заново.
- **Цикл дошёл до конца, версия — `landingpage`** — Home Assistant не скачался:
  `services/home-assistant/ha jobs info`, `services/home-assistant/ha resolution info`.

### 3. Прокси, первый вход, доверенный прокси

Блок `ha` в прокси и имя в DNS от VM не зависят и остаются на месте:

```
curl --noproxy '*' -s -m 10 -o /dev/null -w 'ha %{http_code}\n' https://ha.home.xionix.xyz/
```

`ha 400` — прокси до Home Assistant дошёл, а тот ему пока не доверяет. `404` и `502` — «Если
не так». Имя не резолвится — `scripts/dns.py check`; при расхождении владелец запускает
`scripts/dns.py apply`.

Руками, в браузере на ПК:

1. **`http://10.77.10.21/`** (по адресу, не по имени). Мастер: **Create my smart home** → имя,
   логин и пароль (в менеджер паролей) → местоположение дома, страна — Belarus, часовой пояс —
   Europe/Minsk → остальное по вкусу → **Finish**. Найденные устройства не добавлять.
2. **Settings → System → Network**, раздел **Network adapter**: снять **Auto-configure**,
   отметить оба адаптера — с адресами 10.77.20.10 и 10.77.10.21 → **Save**. Раздела не видно —
   включить **Advanced mode** в профиле пользователя (значок внизу слева).
3. Там же, раздел **HTTP server**: включить **Trust X-Forwarded-For**, в **Trusted proxies** —
   `10.77.10.24` → **Save**. Home Assistant перезапустится — около минуты.
4. **`https://ha.home.xionix.xyz/`** → войти → **подтвердить** новые настройки HTTP. На это
   5 минут после перезапуска, иначе вернутся прежние.

Bluetooth-адаптер Home Assistant находит сам (Settings → Devices & services). Предложит по
Bluetooth встроенную интеграцию **Qingping** — **Ignore**: датчики подключаются в шаге 7.

### 4. Проверки

```
cd ~/work/dmkulazhenko/homenet
curl --noproxy '*' -s -m 10 -o /dev/null -w 'ha %{http_code}\n' https://ha.home.xionix.xyz/
curl --noproxy '*' -s -m 10 -o /dev/null -w 'http %{http_code} -> %{redirect_url}\n' http://ha.home.xionix.xyz/
services/home-assistant/ha refresh-updates
ssh pve 'qm reboot 121'
sleep 60
for i in $(seq 30); do [ "$(curl --noproxy '*' -s -m 5 -o /dev/null -w '%{http_code}' https://ha.home.xionix.xyz/)" = 200 ] && break; sleep 10; done
curl --noproxy '*' -s -m 10 -o /dev/null -w 'после перезагрузки: ha %{http_code}\n' https://ha.home.xionix.xyz/
services/home-assistant/set-network --show
```

Проверка: `ha 200`; `http 308 -> https://ha.home.xionix.xyz/`; `Command completed
successfully.` (обновления скачиваются через IOT); `после перезагрузки: ha 200`; таблица — как
в шаге 2, `ОК: сеть соответствует дизайну`.

Телефон: в приложении Home Assistant удалить прежний сервер (не проверено) и добавить
`https://ha.home.xionix.xyz` — найденный автоматически не выбирать. В Wi-Fi `GS` панель
открывается; из мобильной сети — только с туннелем `home`.

### 5. MQTT и Zigbee2MQTT

Пользователи `homeassistant` и `zigbee2mqtt` в брокере остались, пароли — из менеджера
(утеряны — `runbooks/mqtt-broker.md`, «Новый клиент»: сменить пароль). Под Discovered
появится **SMLIGHT SLZB** — добавить можно, но прошивки из неё не обновлять: обновление радио
из Home Assistant на SLZB-OS 3.4.x стирает сеть Zigbee в радио (`runbooks/slzb.md`).

1. **Settings → Devices & services → Add integration → MQTT.** Спросит, какой брокер, — свой,
   параметры вручную (не приложение Mosquitto). Broker — `10.77.20.12`, Port — `1883`,
   Username — `homeassistant`, Password — из менеджера → **Submit**.
2. **Settings → Apps → Install app → ⋮ → Repositories**: добавить
   `https://github.com/zigbee2mqtt/hassio-zigbee2mqtt` → **Close**. В списке — **Zigbee2MQTT**
   (не Edge) → **Install**.
3. Вкладка **Configuration** приложения → **⋮ → Edit in YAML**. Строки `mqtt: {}`
   и `serial: {}` заменить блоком (остальное не трогать), пароль — пользователя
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

4. Вкладка **Info**: включить **Start on boot**, **Watchdog** и **Show in sidebar** →
   **Start** → **Open Web UI**.
5. Страница первой настройки (Zigbee2MQTT Onboarding): MQTT и Serial уже заполнены из
   пункта 3 (пусты — вписать те же значения). Вкладка **Advanced**: **channel** — `20`; PAN ID,
   Extended PAN ID и Network key не трогать (сгенерируются) → **Submit**. Через минуту
   обновить страницу — появится интерфейс Zigbee2MQTT.

```
ssh pve 'pct exec 212 -- grep "New client connected" /var/log/mosquitto/mosquitto.log' | tail -4
```

Проверка: есть строки с `u'homeassistant'` и с `u'zigbee2mqtt'`, адрес в обеих — 10.77.20.10.
Zigbee-устройства привязываются заново — `runbooks/iot-device.md`, «Zigbee-устройство».

Если не так:

- **MQTT: «Failed to connect»** — пароль или опечатка в адресе. Что видит брокер:
  `ssh pve 'pct exec 212 -- tail -5 /var/log/mosquitto/mosquitto.log'`; `not authorised` —
  пароль: `ssh -t pve 'pct exec 212 -- /usr/local/bin/mqtt-user add homeassistant'`.
- **Страница первой настройки не открылась, приложение остановилось** — вкладка **Log**
  приложения. `MQTT error` / `Not authorized` — пароль `zigbee2mqtt` (пункт 3 или `mqtt-user
  add zigbee2mqtt`); ошибка адаптера — проверить `tcp://10.77.20.11:6638`, что в SLZB на
  странице Mode у первого радио включён Zigbee Coordinator, а на странице Security в списке
  адресов порта радио стоит `10.77.20.10`.

### 6. Thread и Matter

Сеть Thread живёт в SLZB (`inventory.yaml`, `services.thread-border-router`): Home Assistant
её забирает, на SLZB ничего менять не нужно. Border router из Discovered не добавлять:
он добавляется вручную, с верным портом.

1. **Settings → Devices & services → Add integration → OpenThread Border Router.** URL —
   `http://10.77.20.11:8080` → **Submit**.
2. **Settings → Connectivity → Thread** (нет раздела — Settings → Devices & services → Thread →
   Configure). Сеть `SLZB-be93` — в блоке **Preferred network**, в ней маршрутизатор SMLIGHT;
   **Network information**: Channel — 15.
   - Сеть в **Other networks** — **Make preferred network**.
   - Под сетью **No preferred border router defined** — ⋮ у маршрутизатора → **Use router for
     Android + iOS credentials**.
3. **Settings → Devices & services → Add integration → Matter.** Галочку **Use the official
   Matter Server Supervisor app** оставить → **Submit**. Установка — несколько минут.
4. **Settings → Apps → Matter Server**: **Start on boot** и **Watchdog** включены; вкладка
   **Log** — строка `Using 'enp6s18' as primary network interface.`
5. **Settings → System → Repairs**: нет записей про Thread, Matter и IPv6.
6. Телефон в сети `GS`, приложение Home Assistant: **Settings → Companion app →** строка
   сервера **→ Internal URL**: URL — `http://10.77.20.10`, в список сетей добавить `GS-IoT`.
   **Connection security level** не менять (Most secure); доступ к геопозиции — «Всегда»
   (иначе приложение не видит имя сети). Переключить Wi-Fi на `GS-IoT` — приложение
   открывается. Затем в приложении: **Settings → Connectivity → Thread** → внизу блока
   Preferred network — **Send credentials to phone**.

Проверка: интеграции **OpenThread Border Router**, **Thread** и **Matter** — без ошибок
(«Failed to set up», «Retrying»). Устройства Matter привязываются заново —
`runbooks/iot-device.md`, «Устройство Matter или Thread».

Если не так:

- **OpenThread Border Router: «Failed to connect»** — опечатка в URL или SLZB не пускает:
  SLZB → Security, в **Allowed IP for OTBR REST API** должен быть `10.77.20.10`. Жив ли border
  router — `services/thread-border-router/probe` (с ПК ответ «закрыт (403)» — норма).
- **Сети нет («No border routers found»)** — до Home Assistant не доходит mDNS от SLZB.
  Settings → System → Network → **Zeroconf browser**: есть ли `_meshcop._udp`. Нет — показать
  Claude вывод `ssh pve 'cat /sys/class/net/vmbr0/bridge/multicast_snooping; bridge mdb show | head -20'`.
- **Channel не 15** — ⋮ у маршрутизатора → **Change channel** → `15`. Смена идёт пять минут;
  SLZB в это время не перезагружать.
- **Repairs: «IPv6 is disabled but required by Matter»** или в журнале Matter Server
  интерфейс не `enp6s18` — `services/home-assistant/set-network --show`.
- **Reset border router** не нажимать: создаёт новую сеть Thread.
- **В список сетей приложения добавляется только текущая** — перейти в `GS-IoT`, открыть
  приложение (не подключится), зайти в настройки сервера с экрана ошибки и добавить сеть там.

### 7. Датчики Qingping

Датчики шлют данные в брокер как раньше — на них и на портале Qingping ничего менять не
нужно. Какой MAC у какой комнаты — столбец **MAC ДЛЯ HA**:

```
services/qingping/sensor status
```

1. **Settings → Marketplace** (при первом входе — предупреждение о стороннем коде: принять).
   Поиск `qingping` → репозиторий **`mash2k3/qingping_cgs1`** (в списке — «Qingping Pro AQM»)
   → **Install** → версия `v.1.3.2` или новее → **Install**.
2. Откроется настройка интеграции. Не открылась — **Settings → System → Repairs** (просит
   перезапуск — перезапустить), затем **Settings → Devices & services → Add integration →
   Qingping** — пункт, помеченный как сторонний (не встроенный Bluetooth).
3. Интеграция десять секунд слушает брокер и показывает датчики — «Qingping JSON (<MAC>)».
   Выбрать один; имя — по ключу устройства в `inventory.yaml`: `Air Monitor Lounge`,
   `Air Monitor Kitchen`, `Air Monitor Bedroom`, `Air Monitor Office Sus`, `Air Monitor Office
   Gus`; модель — **`CGS2`**; Area — комната. Списка нет — на датчике **Settings →
   Privatization** → отправка текущих данных (RealTime) и повторить, либо ввести MAC руками,
   без двоеточий.
4. Остальные — так же: на странице интеграции **Add entry**.
5. У каждого устройства в течение пяти минут появляются Temperature, Humidity, CO2, PM2.5,
   PM10, eTVOC, Noise, Battery; Status — online. Чаще, чем раз в 300 секунд, — число **Update
   Interval** у устройства (на батарее датчик от этого разряжается быстрее).

Если не так:

- **Десять минут значений нет** — Settings → Devices & services → **MQTT** → Configure →
  **Listen to a topic** → `qingping/#` → Start listening, на датчике — отправка RealTime.
  Сообщения идут, но MAC в теме другой — удалить устройство в интеграции и добавить с этим
  MAC. Сообщений нет — датчик не входит в брокер: столбец последнего входа в `sensor status`.
- **PM2.5 и PM10 показывают 99999** — сенсор пыли выключен в настройках датчика.
- **Marketplace: «GitHub limit reached»** — подождать час или подключить GitHub по подсказке
  на экране.
- **В боковой панели появился пункт Qingping Alarms** — убирается в настройках устройства
  интеграции (**Configure**), галочка про боковую панель.

### 8. Кнопка Wake on LAN

1. **Settings → Devices & services → Add integration → Wake on LAN**.
2. **MAC address** — `10:FF:E0:2E:11:D9`; **Broadcast address** — `10.77.10.255` (без него
   пакет уйдёт через IOT, мимо ПК); **SecureOn password** и **Broadcast port** — пустые →
   **Submit**.
3. Появится запись `Wake on LAN 10:ff:e0:2e:11:d9` с устройством и кнопкой. По желанию —
   переименовать и добавить кнопку на панель (**Add to dashboard**).

Проверка кнопки и что делать, если ПК не просыпается, — `runbooks/pc-remote.md`.

### 9. Выгрузка

```
cd ~/work/dmkulazhenko/homenet
services/home-assistant/set-network --show | tee devices/home-assistant/network.txt
```

Доступ Claude настраивается заново — «Claude Code (MCP)», на ПК достаточно `claude mcp login
home-assistant`.

Затем сказать Claude: он снимет `scripts/snapshot.sh` и сверит выгрузку — в `121.conf` у новой
VM другие только `meta`, `smbios1` и `vmgenid`, на роутере изменений нет (если аренда была);
версии — в `inventory.yaml`.
