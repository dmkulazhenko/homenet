# Брокер MQTT: пользователи, права, обновление

Как устроено — `docs/design.md`, «Home Assistant и IoT» (MQTT); почему брокер в контейнере, а не
в Home Assistant — `docs/decisions.md`, 2026-12-16. Здесь — как с ним работать. Как контейнер
создавался — `guides/18-slzb-zigbee.md`.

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
3. Завести пользователя (спросит пароль дважды, ввод не отображается; команды — по одной):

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
- **Контейнер потерян** — повторить шаг 3 `guides/18-slzb-zigbee.md`: пользователи заводятся
  заново с теми же паролями из менеджера, retained-сообщения Zigbee2MQTT и Home Assistant
  опубликуют сами после переподключения.
