# Брокер MQTT: пользователи, права, обновление

Как устроено — `docs/design.md`, «Home Assistant и IoT» (MQTT); почему брокер в контейнере, а не
в Home Assistant — `docs/decisions.md`, «Умный дом». Здесь — как с ним работать. Как собрать
контейнер заново — «Восстановить с нуля» в конце.

## Коротко

- Контейнер 212 `mqtt-broker` на сервере Proxmox, один интерфейс — в IOT, адрес 10.77.20.12
  (`inventory.yaml`, `services.mqtt-broker`). В нём Mosquitto на порту 1883. Интернета
  у контейнера нет.
- IoT-устройства ходят к нему по имени `iot-mqtt.home.xionix.xyz`; Home Assistant
  и Zigbee2MQTT — по адресу.
- Анонимного входа нет. У каждого клиента свой пользователь и права только на свои темы.
  **Чего нет в файле прав — то запрещено.**
- Конфиг и права — `services/mqtt-broker/mosquitto.conf` и `acl` в репозитории. В контейнере
  руками не правятся: правятся здесь и применяются блоком ниже.
- Пароли пользователей — у владельца в менеджере паролей; в контейнере — только хеши.
  В репозиторий и в разговор с Claude пароли не попадают.
- Входа по SSH в контейнер нет: всё делается с сервера через `pct`. Команды ниже — с ПК,
  запускает владелец. Claude проверяет брокер снаружи: `services/mqtt-broker/probe`.

| Где в контейнере | Что |
|---|---|
| `/etc/mosquitto/mosquitto.conf`, `/etc/mosquitto/acl` | копии файлов из репозитория |
| `/etc/mosquitto/passwd` | пользователи и хеши паролей (ведёт `mqtt-user`) |
| `/var/lib/mosquitto/mosquitto.db` | retained-сообщения и подписки |
| `/var/log/mosquitto/mosquitto.log` | журнал: входы, отказы, ошибки |

## Проверить

```
cd ~/work/dmkulazhenko/homenet
services/mqtt-broker/probe
ssh pve 'pct exec 212 -- tail -20 /var/log/mosquitto/mosquitto.log'
```

`probe`: `открыт, анонимный вход отклонён` — брокер жив и закрыт. В журнале строка
`New client connected … u'имя'` — клиент вошёл; `disconnected: not authorised` — неверные
логин или пароль. Отказ в правах на тему в журнал не пишется: сообщение просто не доходит.

## Новый клиент

1. В `services/mqtt-broker/acl` — блок `user <имя>` и строки `topic read|write|readwrite
   <тема>` только с его темами. Устройству, которое лишь шлёт данные, — `topic write`.
2. Применить права — следующий раздел.
3. Завести пользователя (спросит пароль дважды, ввод не отображается; команды — по одной).
   Пароль — 20–30 латинских букв и цифр без других знаков: он вписывается в YAML и в формы:

   ```
   ssh -t pve 'pct exec 212 -- /usr/local/bin/mqtt-user add <имя>'
   ```

4. Имя — в `services.mqtt-broker.users` в `inventory.yaml`.

Сменить пароль — та же команда `add`. Удалить — `mqtt-user del <имя>` и убрать блок из `acl`.
Список — `ssh pve 'pct exec 212 -- /usr/local/bin/mqtt-user list'`.

## Применить конфиг и права

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'mkdir -p /root/mqtt-broker.new'
scp -q services/mqtt-broker/mosquitto.conf services/mqtt-broker/acl pve:/root/mqtt-broker.new/
ssh pve 'pct exec 212 -- mkdir -p /root/mqtt-broker.new; for f in mosquitto.conf acl; do pct push 212 /root/mqtt-broker.new/$f /root/mqtt-broker.new/$f; done; pct exec 212 -- /usr/local/bin/apply-config /root/mqtt-broker.new; rm -rf /root/mqtt-broker.new'
```

`ГОТОВО: права применены, брокер их перечитал` — изменился только `acl`, соединения не
рвались. `ГОТОВО: конфиг и права применены, брокер перезапущен` — менялся `mosquitto.conf`,
клиенты переподключатся сами. `ОШИБКА: …` — выше причина; работают прежние файлы.

## Обновить Mosquitto и Alpine

Само ничего не обновляется. Раз в несколько месяцев или по известной уязвимости. Контейнеру
на это время нужен интернет — запись в `iot-internet` со сроком жизни:

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 '/ip/firewall/address-list/add list=iot-internet address=10.77.20.12 timeout=30m comment="temp: mqtt-broker update"'
scp -qr services/mqtt-broker pve:/root/
ssh pve 'bash -s' <<'EOF'
set -eu
ID=212; D=/root/mqtt-broker
pct exec $ID -- mkdir -p $D </dev/null
for f in install.sh mosquitto.conf acl mqtt-user apply-config; do
    pct push $ID $D/$f $D/$f
done
pct exec $ID -- sh $D/install.sh </dev/null
pct exec $ID -- rm -rf $D </dev/null
rm -rf $D
EOF
ssh rb5009 '/ip/firewall/address-list/remove [find list=iot-internet comment="temp: mqtt-broker update"]'
services/mqtt-broker/probe
```

`install.sh` обновляет пакеты, заново кладёт конфиг, права и скрипты и перезапускает брокер;
пользователей не трогает. Последняя строка — `ГОТОВО: брокер установлен и запущен`.

## Если не так

- **`probe`: не отвечает.** `ssh pve 'pct status 212'` — запущен ли контейнер; `ssh pve
  'pct exec 212 -- rc-service mosquitto status'` — служба; затем журнал.
- **Клиент не входит** — в журнале `not authorised`: неверный пароль (`mqtt-user add` заново)
  или пользователя нет (`mqtt-user list`).
- **Клиент вошёл, а данных нет** — нет прав на тему: сверить блок пользователя в `acl`
  с темами, которые он реально использует, применить.
- **Брокер не стартует после правки** — правки руками в контейнере: вернуть файлы из
  репозитория блоком «Применить конфиг и права».
- **Проверять конфиг командой `mosquitto --test-config` на боевом файле нельзя:** при выходе
  она записывает пустую базу поверх `/var/lib/mosquitto/mosquitto.db`. `apply-config`
  проверяет копию.
- **`mqtt-user`: «пароль не задан»** — два ввода не совпали; повторить команду.
- **Контейнер потерян** — «Восстановить с нуля» ниже.

## Восстановить с нуля

Быстрее всего — из ночного архива `vzdump` (`runbooks/backup-restore.md`, «Гость Proxmox из
архива»): с ним возвращаются и пользователи. Архива нет — контейнер собирается заново:
пользователи заводятся с теми же паролями из менеджера, retained-сообщения Zigbee2MQTT и Home
Assistant опубликуют сами после переподключения.

**1. Остатки и аренда.** Прежний контейнер ещё числится на сервере — удалить (с ним пропадают
пользователи и retained-сообщения):

```
ssh pve 'pct stop 212; pct destroy 212'
```

Аренда на роутере обычно уже есть — проверить, что строка на месте:

```
ssh rb5009 '/ip/dhcp-server/lease/print where comment=mqtt-broker'
```

Строки нет — добавить (без `address-lists`: интернета у контейнера нет):

```
ssh rb5009 '/ip/dhcp-server/lease/add server=iot mac-address=BC:24:11:77:20:12 address=10.77.20.12 comment=mqtt-broker'
```

**2. Контейнер и Mosquitto.** На полчаса даёт адресу интернет; создаёт контейнер 212 в IOT,
ставит в него Mosquitto с конфигом и правами из репозитория; забирает интернет и проверяет
брокер с ПК:

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 '/ip/firewall/address-list/add list=iot-internet address=10.77.20.12 timeout=30m comment="temp: mqtt-broker install"'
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
pct exec $ID -- ip -4 addr show eth0 </dev/null | grep -q 'inet 10\.77\.20\.12/' || stop "у контейнера нет адреса 10.77.20.12"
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

Проверка:

- у `eth0` адрес 10.77.20.12/24;
- `=== Alpine 3.24.…`, `=== mosquitto version 2.1.2` (или новее), `ГОТОВО: брокер установлен
  и запущен`;
- в `iot-internet` адреса 10.77.20.12 нет; аренда `mqtt-broker` — без флага `D`, `bound`;
- `10.77.20.12:1883: открыт, анонимный вход отклонён (код 5: не авторизован)`.

**3. Пользователи** — все из `services.mqtt-broker.users` в `inventory.yaml`, **по одной
команде**; каждая дважды спросит пароль (ввод не отображается; вставка из менеджера паролей
работает). Пароли — прежние: тогда клиенты перенастраивать не нужно.

```
ssh -t pve 'pct exec 212 -- /usr/local/bin/mqtt-user add homeassistant'
```

```
ssh -t pve 'pct exec 212 -- /usr/local/bin/mqtt-user add zigbee2mqtt'
```

```
ssh -t pve 'pct exec 212 -- /usr/local/bin/mqtt-user add qingping'
```

Проверка: после каждой — `ГОТОВО: пользователь … записан, брокер перечитал файл`, без строки
`ВНИМАНИЕ`.

**4. Клиенты и имя.**

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'pct exec 212 -- /usr/local/bin/mqtt-user list'
ssh pve 'pct exec 212 -- grep "New client connected" /var/log/mosquitto/mosquitto.log' | tail -8
scripts/dns.py check | tail -3
```

Проверка: в списке — все пользователи; в журнале — входы `u'homeassistant'` и `u'zigbee2mqtt'`
с адреса 10.77.20.10 и `u'qingping'` с адресов датчиков (клиенты возвращаются сами; после
пересборки контейнера не проверено); `check` — `Всё сходится`: запись `iot-mqtt` пересборка не
трогает. Расходится — `scripts/dns.py apply`. Версию Mosquitto записать в `inventory.yaml`
(`services.mqtt-broker.software`).

Если не так:

- **«СТОП: номер 212 занят»** — остался прежний контейнер: команда удаления из пункта 1,
  затем блок пункта 2 заново.
- **«СТОП: нет шаблона»** —
  `ssh pve 'pveam update && pveam download local alpine-3.24-default_20261105_amd64.tar.xz'`
  и повторить блок. Такого имени в списке уже нет (`ssh pve 'pveam available --section system
  | grep alpine'`) — скачать свежий шаблон Alpine и вписать его имя в `TPL=`; на другой версии
  Alpine `install.sh` не запускался (не проверено). Новое имя — в `inventory.yaml`
  (`devices.ninkear-m7.storage`).
- **«СТОП: у контейнера нет адреса 10.77.20.12»** (адреса нет или он из 10.77.20.2xx) —
  аренды нет или контейнер стартовал раньше неё. Проверить
  `ssh rb5009 '/ip/dhcp-server/lease/print where server=iot'`, затем
  `ssh pve 'pct reboot 212'`, через минуту `ssh pve 'pct exec 212 -- ip -4 addr show eth0'`;
  адрес верный — дальше как в следующем пункте.
- **«СТОП: пакеты Alpine недоступны»** или блок оборвался после создания контейнера —
  повторить только установку: блок «Обновить Mosquitto и Alpine» (он сам даёт и забирает
  интернет), затем пункт 3.
- **Клиент после пересборки не вернулся** — в журнале `not authorised`: пароль заведён не
  тот, что записан у клиента, — `mqtt-user add` заново.
