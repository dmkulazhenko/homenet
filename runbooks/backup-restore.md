# Бэкапы и восстановление

Что бэкапится — `docs/design.md`, «Бэкапы». Здесь — где что лежит, как снять, как проверить
и как вернуть.

**Проверено на деле:** ночной архив VM 121 и его восстановление в отдельную VM.
**Не проверялось:** загрузка полного бэкапа в роутер и свитч, восстановление контроллера
UniFi из файла, восстановление сервера целиком.

## Коротко: что где лежит

| Что | Где | Как появляется |
|---|---|---|
| Роутер и свитч, текст | `devices/<имя>/export.rsc`, в git | `scripts/snapshot.sh` — Claude при закрытии работы |
| Роутер и свитч, полный | на устройстве (`rb5009` — корень, `crs310` — `flash/`) и на ПК в `secrets/<имя>-<бэкап>.backup` | `scripts/full-backup.sh` — владелец, вручную |
| Гости Proxmox, кроме VM 122 | сервер, `/var/lib/vz/dump` | задание `backup-011e52ef-127f`: каждую ночь в 03:00, хранит 7 дневных и 4 недельных |
| VM 122, контроллер UniFi | там же | задание `backup-unifi-weekly`: воскресенье 03:30, хранит 3 последних |
| Настройки UniFi | диск VM 122 (автобэкап раз в неделю; его файлов на диске пока не находили — проверка в «Контроллер UniFi») и файл на ПК в `secrets/unifi-<дата>.unifi` | контроллер сам; файл — вручную, Settings → Control Plane → Backups |
| Хост Proxmox | `devices/ninkear-m7/`, в git | `scripts/snapshot.sh` |
| Конфиги сервисов | `services/`, в git, секреты плейсхолдерами | руками |

Чего в бэкапах нет:

- **Каталог `secrets/` на ПК не бэкапится никуда.** В нём ключи клиентов WireGuard, токен
  Cloudflare для `dns.py`, конфиг NordVPN и копии полных бэкапов. Что делать при потере —
  ниже, «ПК».
- **Архивы гостей лежат на том же SSD, что и гости**, причём на корневом разделе сервера:
  умер SSD — нет ни гостей, ни архивов (внешний диск — этап 28).
- **Настройки SLZB-MR5U** и данные сети Thread — только в самом устройстве; копия данных
  сети Thread (с ключом) должна лежать в менеджере паролей — ниже.
- **Пароли** — в менеджере паролей владельца: `admin` роутера и свитча, пароль полных
  бэкапов, Home Assistant, UniFi, SLZB, брокер MQTT (`homeassistant`, `zigbee2mqtt`,
  `qingping`), Sunshine, Wi-Fi, конфиг NordVPN.

## Менеджер паролей: чего нет ни в одном бэкапе

Каталог `secrets/` на ПК никуда не копируется, SLZB не бэкапится вовсе — поэтому в менеджере
паролей должны лежать:

| Что | Откуда взять |
|---|---|
| Данные сети Thread (в них ключ сети) | Home Assistant → Settings → Connectivity → Thread (нет раздела — Settings → Devices & services → Thread → Configure) → у сети `SLZB-be93` значок ⓘ → Active dataset TLVs **(не проверено)**. Нет такого поля — страница OTBR в SLZB, поле HEX-encoded TLVs |
| Конфиг NordVPN | содержимое `secrets/nordvpn-wg.conf`; вторая копия — только в контейнере 123, `/etc/wireproxy/nordvpn.conf` |
| Пароль полных бэкапов роутера и свитча | тот, что вводится в `scripts/full-backup.sh`; без него файлы `.backup` бесполезны |
| По желанию — файлы `secrets/*.backup` и `secrets/unifi-*` | вложениями туда же или на макбук: иначе они только на устройствах и на ПК |

Страница OTBR с ПК по умолчанию отвечает 403; как её открыть — `runbooks/slzb.md`, «Страница
OTBR». Данные сети Thread в репозиторий и в разговор с Claude не попадают.

## Проверить, что бэкапы идут

```
scripts/pve.sh ninkear-m7 'cat /etc/pve/jobs.cfg; ls -lh /var/lib/vz/dump | grep -v "\.log\|\.notes"; df -h /var/lib/vz'
scripts/pve.sh ninkear-m7 'journalctl -u pvescheduler --since -2d --no-pager | grep -E "Backup|ERROR"'
scripts/ros.sh rb5009 '/file/print where type=backup'; scripts/ros.sh crs310 '/file/print where type=backup'
```

Норма: у каждого гостя есть архив не старше суток (у VM 122 — недели), в журнале `Backup job
finished successfully`, на `/var/lib/vz` свободно больше 30 ГБ. Место кончается — уменьшить
срок хранения: `ssh pve 'pvesh set /cluster/backup/backup-011e52ef-127f --prune-backups
keep-daily=5,keep-weekly=2'`; лишнее уберёт следующий ночной запуск.

Новый гость попадает в ночное задание сам: в нём стоит «все, кроме 122».

Снять архив гостя сейчас, не дожидаясь ночи (гость продолжает работать):

```
ssh pve "vzdump <номер> --storage local --mode snapshot --compress zstd --notes-template '{{guestname}}'"
```

## Снять полный бэкап роутера и свитча

```
scripts/full-backup.sh            # оба устройства; спросит пароль бэкапа
scripts/snapshot.sh && git diff --stat devices/
```

Когда: после любого изменения на устройстве, которое не возвращают `scripts/dns.py apply`
и `scripts/vpn.py apply`; **до и после обновления RouterOS** — бэкап загружается только
в ту версию, на которой снят. Пароль — тот же, что у прежних; он в менеджере паролей.
На устройстве скрипт оставляет два последних своих бэкапа, на ПК — пять.

Скрипт сообщил об ошибке — то же вручную (пароль подставить, строки потом убрать из истории
shell):

```
ssh rb5009 '/system/backup/save name=<имя> password=<BACKUP_PASSWORD>'
ssh crs310 '/system/backup/save name=flash/<имя> password=<BACKUP_PASSWORD>'
scp rb5009:<имя>.backup secrets/rb5009-<имя>.backup
scp crs310:flash/<имя>.backup secrets/crs310-<имя>.backup
chmod 600 secrets/*.backup
```

## Восстановление

### Гость Proxmox из архива

```
ssh pve 'ls -lh /var/lib/vz/dump/'                       # выбрать архив
ssh pve 'qm stop 121; qmrestore /var/lib/vz/dump/<архив>.vma.zst 121 --force 1'      # VM
ssh pve 'pct stop 124; pct restore 124 /var/lib/vz/dump/<архив>.tar.zst --storage local-lvm --force 1'   # контейнер
ssh pve 'qm start 121'    # или pct start 124
```

- `--force 1` заменяет существующего гостя содержимым архива. MAC-адреса, автозапуск
  и проброс USB берутся из архива — аренды на роутере подходят без правок.
- После VM 121: `services/home-assistant/set-network --show`.
- **Попробовать архив, не трогая рабочего гостя** — «Пробное восстановление в отдельную VM»
  ниже: VM 921 с `--unique 1`, без сетевых карт и USB.
- Гостя с номером из архива уже нет — те же команды без `stop` и `--force`.
- **Гостя перед восстановлением не удалять с `--purge`:** Proxmox убирает его из заданий
  `vzdump`, а задание, оставшееся без гостей (недельное для VM 122), удаляет целиком.
  Задание пропало — «Сервер Proxmox с нуля», пункт 6.

Архивов нет (умер SSD) — гости собираются заново, у каждого в runbook раздел «Восстановить
с нуля»:

| Гость | Где описано | Что теряется |
|---|---|---|
| 124 reverse-proxy | `runbooks/reverse-proxy.md`, «Восстановить с нуля» | ничего; нужен новый токен Cloudflare, сертификат выпустится заново |
| 212 mqtt-broker | `runbooks/mqtt-broker.md`, «Восстановить с нуля» | пароли пользователей — завести заново те же |
| 123 wireproxy | `runbooks/wireproxy.md`, «Восстановить с нуля» | ничего; нужен `secrets/nordvpn-wg.conf` |
| 122 unifi-controller | `runbooks/unifi-updates.md`, «Восстановить с нуля», затем в мастере — Restore из файла в `secrets/` | изменения после файла |
| 121 home-assistant | `runbooks/home-assistant.md`, «Восстановить с нуля» | вся настройка Home Assistant, сеть Zigbee в Zigbee2MQTT |

Сам сервер — «Сервер Proxmox с нуля» ниже.

### Пробное восстановление в отдельную VM

Последний архив VM 121 разворачивается в новую VM 921 с новыми MAC, у неё убираются сетевые
карты и USB (чтобы не спорила с рабочей за адреса и Bluetooth), она запускается и отвечает
изнутри. Рабочая VM 121 не затрагивается. Нужно 4 ГБ свободной памяти на сервере; минуты
полторы на восстановление и до восьми на загрузку.

```
ssh pve 'bash -s' <<'EOF'
set -e
a=$(ls -t /var/lib/vz/dump/vzdump-qemu-121-*.vma.zst | head -1)
if qm status 921 >/dev/null 2>&1; then echo "VM 921 уже есть — сначала блок уборки ниже"; exit 1; fi
echo "=== восстанавливаю $a в VM 921"
qmrestore "$a" 921 --storage local-lvm --unique 1
echo "=== из архива пришло:"; qm config 921 | grep -E '^(name|onboot|memory|usb0|net[01]|scsi0):'
qm set 921 --delete usb0,net0,net1 --onboot 0 --name restore-test
qm start 921
set +e
echo "=== жду загрузки (до 8 минут)"
for i in $(seq 60); do qm guest cmd 921 ping >/dev/null 2>&1 && break; sleep 5; done
qm guest cmd 921 ping >/dev/null 2>&1 && echo "гостевой агент: отвечает" || echo "гостевой агент: НЕ отвечает"
out=
for i in $(seq 18); do
    out=$(qm guest exec 921 --timeout 60 -- /usr/bin/ha core info 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin).get("out-data",""))' 2>/dev/null)
    echo "$out" | grep -q '^version:' && break
    sleep 10
done
echo "$out" | grep -E '^(version|machine|boot):' || echo "ha core info: НЕ ответил"
EOF
```

Проверка: в «из архива пришло» — `name: home-assistant`, `onboot: 1`, `usb0: host=0bda:b85b`,
`net0` и `net1`; затем `гостевой агент: отвечает` и строка `version:` с версией Core
(`inventory.yaml`, `services.home-assistant.version`).

- **Агент отвечает, а `ha core info` — нет** — система с восстановленного диска загрузилась,
  Home Assistant без сети не поднялся до конца. Для проверки архива этого достаточно.
- **Агент не отвечает** — консоль: `ssh -t pve 'qm terminal 921'` (Enter; выход — `Ctrl+O`).
  Есть приглашение `homeassistant login:` — система загрузилась; через пару минут
  `ssh pve 'qm guest cmd 921 ping && echo отвечает'`.
- **Ошибка `qmrestore`** — блок уборки нужен, если VM 921 появилась (`ssh pve 'qm list'`).

Уборка — сразу после проверки: ночное задание берёт всех гостей, кроме 122, значит и эту VM.

```
ssh pve 'bash -s' <<'EOF'
if [ "$(qm config 921 2>/dev/null | sed -n 's/^name: //p')" = restore-test ]; then qm stop 921; qm destroy 921; else echo "VM 921 с именем restore-test нет — не удаляю"; fi
echo "=== гости"; qm list; pct list
EOF
```

Проверка: в списке VM — только 121 и 122, обе `running`; контейнеры 123, 124, 212 —
`running`. `qm destroy` здесь без `--purge` — так и оставить.

### Сервер Proxmox с нуля

Новый SSD или переустановка. **Порядок целиком не проверялся**; по отдельности выполнялись
блок пользователя `claude`, конфиг сети (он снят с работающего сервера) и проверки после
загрузки. Кабель сервера — в `crs310/ether2`, у сервера монитор и клавиатура.

**1. Установка.** Proxmox VE с ISO (версия — `inventory.yaml`, `devices.ninkear-m7.firmware`).
В установщике: имя `pve.home.arpa` (на имени узла `pve` держатся каталоги `/etc/pve`), адрес
10.77.10.20/24, шлюз и DNS 10.77.10.1, часовой пояс Europe/Minsk, диск — разметка по
умолчанию (она даёт хранилища `local` и `local-lvm`). Пароль `root` — в менеджер паролей.

**2. Вход с ПК.** Ключ хоста у новой установки новый — «Ключ хоста SSH» ниже с
`dev=ninkear-m7; ip=10.77.10.20`. Затем ключ владельца (спросит пароль `root`)
**(не проверено)**:

```
ssh-copy-id -i ~/.ssh/xio-pc.pub pve
ssh pve 'pveversion; hostname -f; ip -4 -br addr; ip -br link'
```

Проверка: вход без пароля; `pve.home.arpa`; у `vmbr0` — 10.77.10.20; сетевая карта называется
`nic0`. Чем на прежнем сервере был закрыт вход по паролю (`inventory.yaml`,
`devices.ninkear-m7.ssh`), в репозитории не записано.

**3. Аренда на роутере.** Она уже есть и привязана к MAC сетевой карты:

```
MAC=$(ssh pve cat /sys/class/net/vmbr0/address); echo "$MAC"
ssh rb5009 '/ip/dhcp-server/lease/print where comment=ninkear-m7'
```

- MAC тот же, что в аренде, — дальше.
- MAC другой (другое железо) —
  `ssh rb5009 "/ip/dhcp-server/lease/set [find comment=ninkear-m7] mac-address=$MAC"`
  и сказать Claude: меняется `devices.ninkear-m7.mac` в `inventory.yaml`.
- Аренды нет —
  `ssh rb5009 "/ip/dhcp-server/lease/add server=main mac-address=$MAC address=10.77.10.20 comment=ninkear-m7"`.

**4. ⚠ Сеть хоста.** Адрес — по DHCP на самом bridge, bridge — VLAN-aware (гость без тега
попадает в MAIN, с тегом 20 — в IOT). От того, что пишет установщик, секция `vmbr0`
отличается тремя строками: `inet dhcp` вместо `inet static` с `address` и `gateway`
и две последние.

```
auto vmbr0
iface vmbr0 inet dhcp
	bridge-ports nic0
	bridge-stp off
	bridge-fd 0
	bridge-vlan-aware yes
	bridge-vids 2-4094
```

Сначала — есть ли на сервере клиент DHCP и ifupdown2:

```
ssh pve 'command -v ifreload; ls -l /sbin/dhclient'
```

Проверка: путь к `ifreload` и строка с `dhclient`, без ошибок. `dhclient` нет —
`ssh pve 'apt install isc-dhcp-client'` **(не проверено)**. Затем файлы целиком из
репозитория и перезагрузка (карта называется не `nic0` — вместо первого `scp` поправить
секцию на сервере руками):

```
ssh pve 'cp -p /etc/network/interfaces /etc/network/interfaces.orig' &&
    scp devices/ninkear-m7/etc/network/interfaces pve:/etc/network/interfaces &&
    scp devices/ninkear-m7/etc/hosts pve:/etc/hosts &&
    ssh pve reboot
```

Через две-три минуты:

```
ping -c 3 10.77.10.20
ssh pve 'ip -4 -br addr show vmbr0; ip route; cat /etc/resolv.conf; bridge vlan show; ping -c 3 1.1.1.1; getent hosts download.proxmox.com; systemctl is-active pve-cluster pvedaemon pveproxy'
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.20:8006/
```

Проверка: `vmbr0 UP 10.77.10.20/24`; `default via 10.77.10.1 dev vmbr0`; в `resolv.conf` —
`nameserver 10.77.10.1` и `home.xionix.xyz`; в `bridge vlan show` у сетевой карты —
`1 PVID Egress Untagged` и `2-4094`; `ping` проходит, `getent` печатает адрес; три строки
`active`; `curl` — `200`. Адрес в заставке на экране сервера берётся из `/etc/hosts` и
о сети ничего не говорит.

Если `ping` с ПК не проходит — на консоли сервера под `root`: `ip -4 -br addr show vmbr0`.

- **Адрес 10.77.10.100–199** — аренда не нашла сервер по MAC: поправить её (пункт 3),
  на консоли `reboot`.
- **Адреса нет, в `ip -br link` у карты `NO-CARRIER` или `DOWN`** — кабель или порт:
  `ssh crs310 '/interface/ethernet/monitor ether2 once'`.
- **Линк есть, адреса нет дольше пары минут** — вернуть статику установщика: на консоли
  `cp /etc/network/interfaces.orig /etc/network/interfaces; ifreload -a` **(не проверено)**,
  не помогло — `reboot`. Доступ вернётся; чтобы работали гости в IOT, в секцию `vmbr0`
  дописать `bridge-vlan-aware yes` и `bridge-vids 2-4094` и снова `ifreload -a`.

**5. Пользователь `claude`** — только чтение: без пароля и `sudo`, группы `www-data` (чтение
`/etc/pve`, кроме `priv/`) и `systemd-journal`.

```
ssh pve 'useradd -m -s /bin/bash -p "*" -c "homenet read-only" -G www-data,systemd-journal claude && install -d -m 700 -o claude -g claude /home/claude/.ssh && cat > /home/claude/.ssh/authorized_keys && chown claude:claude /home/claude/.ssh/authorized_keys && chmod 600 /home/claude/.ssh/authorized_keys' < ~/.ssh/homenet_claude.pub
scripts/pve.sh ninkear-m7 'id; pveversion; ls /etc/pve/qemu-server /etc/pve/lxc; cat /etc/pve/priv/authkey.key; touch /etc/network/interfaces'
```

Проверка: `uid=…(claude) … groups=…,33(www-data),…(systemd-journal)`; строка `pve-manager/…`;
списки конфигов гостей без ошибок; последние две строки — `Permission denied` (секреты
и запись ему закрыты).

**6. Задания `vzdump`** (первая строка собрана по `inventory.yaml`,
`services.backups.proxmox_guests_now`, — **не проверена**; вторая выполнялась):

```
ssh pve 'bash -s' <<'EOF'
pvesh create /cluster/backup --id backup-011e52ef-127f --all 1 --exclude 122 --schedule '03:00' --storage local --mode snapshot --compress zstd --prune-backups keep-daily=7,keep-weekly=4 --notes-template '{{guestname}}' --enabled 1
pvesh create /cluster/backup --id backup-unifi-weekly --vmid 122 --schedule 'sun 03:30' --storage local --mode snapshot --compress zstd --prune-backups keep-last=3 --notes-template '{{guestname}}' --enabled 1
cat /etc/pve/jobs.cfg
EOF
```

Проверка: у первого задания `all 1` и `exclude 122` (строки `vmid` нет), второе —
`backup-unifi-weekly`. Пропало одно задание — выполнить только его строку.

**7. Гости.** Архивы уцелели — положить в `/var/lib/vz/dump/` и «Гость Proxmox из архива»;
нет — таблица выше. Затем проверка (она же годится после любой перезагрузки сервера):

```
scripts/pve.sh ninkear-m7 'uptime; journalctl -b -u pve-guests --no-pager | tail -8'
services/wireproxy/probe | tail -2; services/mqtt-broker/probe | tail -1
for n in ha pve unifi router-ui switch-main-ui; do curl --noproxy '*' -s -o /dev/null -m 10 -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
```

Проверка: в журнале запущены 121, 122, 123, 124, 212; прокси — «Всё в порядке»; брокер —
«открыт, анонимный вход отклонён»; пять имён — `200` (`unifi` первые минуты отвечает 502
или 000 — контроллер поднимается дольше всех). В Home Assistant, Settings → Apps:
Zigbee2MQTT и Matter Server запущены. Затем `scripts/snapshot.sh` и сказать Claude: версия,
MAC и отпечаток ключа хоста — в `inventory.yaml`.

### Роутер RB5009

Вход, если по адресу не войти: WinBox по MAC с компьютера в любом порту MAIN, вкладка
Neighbors; отвечает ли MAC-доступ — `scripts/mac-probe.py`.

**То же устройство, настройка сломана** — загрузить бэкап; роутер сразу перезагрузится,
интернет пропадёт на пару минут (в терминале WinBox команда сначала спросит подтверждение):

```
ssh rb5009 '/file/print where type=backup'
ssh rb5009 '/system/backup/load name=<имя без .backup> password=<BACKUP_PASSWORD>'
```

Файла на устройстве нет (сброс не удаляет файлы, но мало ли) — сначала
`scp secrets/rb5009-<имя>.backup rb5009:<имя>.backup` или перетащить в WinBox → Files.

После загрузки — довести до того, что записано в репозитории:

```
scripts/snapshot.sh rb5009 && git diff devices/rb5009/export.rsc   # чего в бэкапе не было
scripts/dns.py apply --only router      # записи DNS
scripts/vpn.py plan && scripts/vpn.py apply    # клиенты VPN
```

`snapshot.sh` запишет в файл то, что сейчас на роутере, а `git diff` покажет, чего не хватает
до последнего коммита. Что не вернули два скрипта (аренды, скрипт `wake-pc`) — вернуть
руками теми же строками и снять выгрузку ещё раз: diff должен стать пустым.

Что помнить про бэкапы роутера:

- **Версия.** Бэкап загружается в ту версию RouterOS, на которой снят (документация).
- **WAN.** В бэкапах с `after-stage-13` на `ether8` стоит MAC старого роутера
  (`inventory.yaml`, `wan.mac`); без него провайдер адрес не выдаёт:
  `/interface/ethernet/set ether8 mac-address=<wan.mac>`.
- **WireGuard.** Ключ интерфейса `wg-home` есть в бэкапах с `after-stage-15`. После сброса
  или более раннего бэкапа ключ новый — профили всем клиентам выдаются заново
  (`runbooks/vpn.md`, «Если не так»).
- **Device-mode** в бэкап не входит и сбросом не меняется.

**Устройство заменено.** По документации: бэкап всё равно загружается в новое устройство
той же модели, затем —

- порты получают MAC старого устройства; так и оставить (на них закреплён адрес у провайдера
  и аренда свитча) либо `/interface/ethernet/reset-mac-address`, а на `ether8` вернуть
  `wan.mac`;
- сертификат `webfig` приходит с нерабочим ключом — выпустить заново («Сертификат WebFig»
  ниже);
- `/ip/ssh/regenerate-host-key`, новый ключ хоста — в `devices/rb5009/known_hosts`
  (`ssh-keyscan -t ed25519 10.77.10.1`) и в `~/.ssh/known_hosts` («Ключ хоста SSH» ниже).

Бэкапа нет совсем — сброс без заводской настройки и импорт текста:
`/system/reset-configuration no-defaults=yes run-after-reset=export.rsc` (файл из
`devices/rb5009/` положить на устройство). В тексте нет пользователей и паролей, ключа
WireGuard и сертификата: заново «Ключ хоста SSH», «Пользователи и ключи SSH на роутере
и свитче», «Сертификат WebFig» (все — ниже), новый ключ `wg-home` и профили клиентам
**(не проверено)**.

Два места в тексте ссылаются на то, чего после сброса нет, — импорт может на них остановиться
**(не проверено)**. В копии файла, которая кладётся на устройство, убрать `certificate=webfig`
у `www-ssl` и секцию `/user ssh-keys`; сам `devices/rb5009/export.rsc` не править.

**Пока RB5009 мёртв — интернет через старый роутер.** TP-Link лежит несброшенным как
аварийный: кабель провайдера — в его WAN (RB5009 от провайдера отключить: у них один MAC),
свитч — в его LAN. Дом получает адреса 192.168.0.x и интернет; внутренние имена, VPN, IoT
и Wi-Fi точек UniFi при этом не работают, Wi-Fi — старая сеть самого TP-Link. Claude Code —
`runbooks/wireproxy.md`, «Если прокси лежит».

### Свитч CRS310

То же, что роутер; файлы — в `flash/`:

```
ssh crs310 '/system/backup/load name=flash/<имя> password=<BACKUP_PASSWORD>'
```

Пока свитч мёртв: сервер — в свободный порт точки на роутере (`ether3`–`ether5`, там MAIN без
тега и IOT с тегом — ровно то, что нужно Proxmox), ПК — в `ether7`.

### Ключ хоста SSH

Ключ хоста меняется при сбросе и замене устройства, после `/ip/ssh/regenerate-host-key`,
у сервера — при переустановке. Признаки: `Host key verification failed`, `REMOTE HOST
IDENTIFICATION HAS CHANGED`, `ros.sh: нет devices/<имя>/known_hosts — ключ хоста не записан`.
Новый ключ записывается в репозиторий (с ним сверяются `scripts/ros.sh`, `scripts/pve.sh`
и `scripts/snapshot.sh`) и в `~/.ssh/known_hosts` (для `ssh rb5009`, `ssh crs310`, `ssh pve`):

```
dev=rb5009; ip=10.77.10.1        # crs310 — 10.77.10.2; ninkear-m7 — 10.77.10.20
ssh-keyscan -t ed25519 $ip 2>/dev/null | sed "s/^[^ ]*/$dev/" > devices/$dev/known_hosts
ssh-keygen -lf devices/$dev/known_hosts
ssh-keygen -R $ip
sed "s/^$dev /$ip /" devices/$dev/known_hosts >> ~/.ssh/known_hosts
```

Проверка: третья строка печатает отпечаток `SHA256:…`. Он должен совпасть с тем, что
показывает само устройство: роутер и свитч — `/ip/ssh/print`, поле `host-key-fingerprint`,
в терминале WinBox **(не проверено)**; сервер — на его консоли
`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. Отпечаток — в `inventory.yaml`:
`readonly_access.host_key_fingerprints`, у сервера — `devices.ninkear-m7.host_key_fingerprint`.

Вместо отпечатка ошибка — устройство не ответило и файл пуст:
`git checkout devices/$dev/known_hosts`, проверить адрес и повторить.

### Пользователи и ключи SSH на роутере и свитче

Нужно после сброса и импорта текста: пользователей и паролей в выгрузке нет. После загрузки
полного бэкапа в то же устройство — не нужно. Сначала «Ключ хоста SSH», затем в одном
терминале (спросит пароль `admin`):

```
dev=rb5009; ip=10.77.10.1        # crs310 — 10.77.10.2
ssh $dev ':do {/user/ssh-keys/remove [find user=claude]} on-error={}; /user/remove [find name=claude]; /user/group/remove [find name=readonly]'
```

Что это делает: убирает группу `readonly`, пришедшую из текста выгрузки, и остатки неудачной
попытки; блок безопасно повторять **(не проверено)**.

```
RO_PW=$(openssl rand -hex 16)
ssh $dev "/user/group/add name=readonly policy=read,ssh; /user/add name=claude group=readonly password=\"$RO_PW\" comment=\"Claude Code, read-only\"; /user/ssh-keys/add user=claude key=\"$(cat ~/.ssh/homenet_claude.pub)\"; /user/ssh-keys/remove [find user=admin]; /user/ssh-keys/add user=admin key=\"$(cat ~/.ssh/xio-pc.pub)\"; /user/print; /user/group/print where name=readonly; /user/ssh-keys/print"
```

Что это делает: создаёт группу `readonly` и пользователя `claude` с ключом Claude, а `admin`
даёт ключ владельца. Пароль `claude` случайный и нигде не сохраняется: RouterOS требует его
при создании, а войти по нему некуда. После блока `admin` по SSH входит только по ключу;
его пароль остаётся для WinBox и WebFig.

Проверка — три таблицы: пользователи `admin` (группа `full`) и `claude` (группа `readonly`);
у группы `readonly` в политике без восклицательного знака только `ssh` и `read`; ключи — две
строки, `admin` и `claude`, обе `ed25519`. Затем вход:

```
ssh -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no $dev /system/identity/print
scripts/ros.sh $dev /system/identity/print
scripts/ros.sh $dev "/system/identity/set name=$dev"
ssh -F /dev/null -o BatchMode=yes -o PubkeyAuthentication=no -o PreferredAuthentications=none admin@$ip
ssh -F /dev/null -o BatchMode=yes -o PubkeyAuthentication=no -o PreferredAuthentications=none claude@$ip
```

Проверка: две строки `name: <имя>` (вход `admin` и вход `claude`); отказ на третью команду,
вида `not enough permissions` (точный текст не проверен); две строки
`Permission denied (publickey).` — без слова `password` в скобках.

Если не получилось:

- **Вместо таблиц — ошибка.** Команды после ошибки не выполнились, ключа у `admin` ещё нет,
  пароль работает. Повторить оба блока.
- **Пароль не спрашивает, сразу `Permission denied`.** Ключ `admin` уже установлен, но не
  подходит. Войти в WinBox или WebFig под `admin` с паролем, в `Terminal` —
  `/user/ssh-keys/remove [find user=admin]`: вход по паролю через SSH вернётся.
- **`claude` смог сменить имя** (ошибки нет) — `ssh $dev /user/group/print`: у `readonly`
  лишние права; убрать и завести заново.
- **В скобках есть `password`** — `ssh $dev /ip/ssh/print`: должно быть заводское
  `password-authentication=yes-if-no-key`.
- **`Host key verification failed`** или `ros.sh: нет …known_hosts` — «Ключ хоста SSH».

### Сертификат WebFig

Самоподписанный сертификат `webfig` в текст выгрузки не попадает, а с бэкапом в другое
устройство приходит без рабочего ключа. Выпустить заново — в сессии `ssh rb5009`:

```
/ip/service/set [find where !dynamic and name="www-ssl"] certificate=none
/certificate/remove [find name=webfig]
/certificate/add name=webfig common-name=router.home.xionix.xyz subject-alt-name=DNS:router.home.xionix.xyz,IP:10.77.10.1 days-valid=3650
/certificate/sign webfig
/ip/service/set [find where !dynamic and name="www-ssl"] certificate=webfig tls-version=only-1.2 disabled=no
/certificate/print
```

Свитч — то же в сессии `ssh crs310`, третья строка другая:

```
/certificate/add name=webfig common-name=switch-main.home.xionix.xyz subject-alt-name=DNS:switch-main.home.xionix.xyz,IP:10.77.10.2 days-valid=3650
```

Проверка: `sign` отвечает `progress: done` (роутер — несколько секунд, свитч — до
полуминуты); в таблице сертификат `webfig` с флагом `K`; с ПК
`curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.1/` — `200`
(свитч — `https://10.77.10.2/`).

- Первые две строки убирают прежний сертификат; выпуск и привязка выполнялись, снятие
  и удаление — **не проверены**.
- Имена в блоках — нынешние имена устройств. Действующие сертификаты выпущены на прежние
  `rb5009.home.xionix.xyz` и `crs310.home.xionix.xyz`; с нынешними именами команда
  **не проверена**. Сертификат — RSA 2048 на 10 лет; новый срок — в `inventory.yaml`,
  `devices.<имя>.management.certificate`.
- Браузер о самоподписанном сертификате предупреждает — так задумано; исключение после
  перевыпуска подтверждается заново.

### Контроллер UniFi

Точки работают и без него. Восстановление — VM 122 из архива (выше); если архива нет —
новая установка (`runbooks/unifi-updates.md`, «Восстановить с нуля») и Restore из файла
`secrets/unifi-*.unifi`. Обновления после восстановления — `runbooks/unifi-updates.md`.

**Снять файл настроек.** В браузере `https://unifi.home.xionix.xyz/` → Settings → Control
Plane → Backups → Download **(названия пунктов не проверены)**; нет на месте — поиск
в настройках по слову «Backup». Файл попадёт в `~/Downloads`; переложить, из каталога
репозитория:

```
f=$(find ~/Downloads -maxdepth 1 \( -name '*.unifi' -o -name '*.unf' \) -mmin -60 | head -1)
[ -n "$f" ] && mv -v "$f" "secrets/unifi-$(date +%Y%m%d).${f##*.}" && chmod 600 secrets/unifi-* || echo "свежего бэкапа в ~/Downloads нет"
ls -l secrets/ | grep unifi
```

Проверка: файл в `secrets/` больше нуля (в нём пароли Wi-Fi — в git не идёт). «свежего бэкапа
в ~/Downloads нет» — браузер сохранил файл в другое место или с другим расширением:
`mv <файл> secrets/unifi-<дата>.<расширение> && chmod 600 secrets/unifi-*`.

**Проверить встроенный автобэкап.** Он включён, раз в неделю; его файлов на диске VM пока
не находили. Пять самых свежих файлов бэкапов на диске VM:

```
ssh unifi 'sudo find / -xdev \( -name "*.unf" -o -name "*.unifi" \) -printf "%TY-%Tm-%Td %TH:%TM %s %p\n" 2>/dev/null | sort | tail -5'
```

Не автобэкап: `…/unifi-core/local-backups/*.unifi` — копии файлов, скачанных вручную,
и `…/unifi/data/backup/<версия>.unf` — копия, которую делает обновление Network. Автобэкап —
любой другой файл; есть ли он, видно и в списке на странице Backups. Нашёлся — сказать Claude
путь и дату: запишутся в `inventory.yaml` (`services.unifi-controller.backup`). Других
файлов нет — автобэкап ещё не прошёл или пишет туда, куда `find` не достаёт; контроллер при
этом закрыт недельным `vzdump` и файлом на ПК.

### SLZB-MR5U

Заново — `runbooks/slzb.md`, «Восстановить с нуля». Сеть Zigbee хранит Zigbee2MQTT (в VM 121),
сеть Thread — сам SLZB: чтобы устройства Thread не привязывать заново, на странице OTBR
вводятся данные сети из менеджера паролей.

### Сервер лежит, остальное работает

Сеть, Wi-Fi и VPN от сервера не зависят. Не работают веб-имена (`ha`, `pve`, `unifi`,
`router-ui`, `switch-main-ui`), Home Assistant, прокси в NordVPN. Роутер и свитч —
`https://router.home.xionix.xyz/`, `https://switch-main.home.xionix.xyz/`, WinBox, SSH.
ПК будится скриптом на роутере (`runbooks/pc-remote.md`). Claude Code —
`runbooks/wireproxy.md`, «Если прокси лежит».

### ПК: потерян `secrets/`

| Файл | Что делать |
|---|---|
| `wireguard/*.key` | `scripts/vpn.py apply` создаст новые ключи — профили всем клиентам заново (`runbooks/vpn.md`) |
| `cloudflare-dns-token` | новый токен — `runbooks/dns.md`, «Один раз: токен Cloudflare» |
| `nordvpn-wg.conf` | из менеджера паролей или из учётной записи NordVPN; копия есть в контейнере 123 |
| `*.backup` | `scripts/full-backup.sh` — снять заново |
| `unifi-*.unifi` | скачать заново из контроллера |

### ПК: потеряны ключи SSH

Ключи лежат в `~/.ssh` на ПК, вне репозитория и вне `secrets/`: `xio-pc` — владельца (`admin`
на роутере и свитче, `root` на сервере, `debian` в VM 122), `homenet_claude` — Claude.
Ключ Claude и блок в `~/.ssh/config` заново:

```
ssh-keygen -t ed25519 -N '' -C claude@homenet -f ~/.ssh/homenet_claude
cat >> ~/.ssh/config <<'EOF'

# homenet: RB5009 и CRS310 по адресам MAIN
Host rb5009
    HostName 10.77.10.1
Host crs310
    HostName 10.77.10.2
Host rb5009 crs310
    User admin
    IdentityFile ~/.ssh/xio-pc
    IdentitiesOnly yes
EOF
```

Раздать новые ключи **(не проверено)**:

- роутер и свитч — в WinBox под `admin` с паролем, `Terminal`:
  `/user/ssh-keys/remove [find user=admin]`, затем оба блока из «Пользователи и ключи SSH
  на роутере и свитче»;
- сервер — на консоли под `root` вписать новый `xio-pc.pub` в `/root/.ssh/authorized_keys`,
  затем с ПК
  `ssh pve 'cat > /home/claude/.ssh/authorized_keys' < ~/.ssh/homenet_claude.pub`;
- записи `Host pve` (`root`, 10.77.10.20) и `Host unifi` (`debian`, 10.77.10.22) в
  `~/.ssh/config` — по `inventory.yaml`, `owner_access` и `services.unifi-controller.ssh`;
- отпечатки новых ключей — в `inventory.yaml`: `readonly_access.key_fingerprint`,
  `owner_access.key_fingerprint` (`ssh-keygen -lf ~/.ssh/homenet_claude.pub`).
