# Бэкапы и восстановление

Что бэкапится — `docs/design.md`, «Бэкапы». Здесь — где что лежит, как снять, как проверить
и как вернуть. Заведено на этапе 23 (`guides/23-backups-acceptance.md`).

**Проверено на деле:** ночной архив VM 121 и его восстановление в отдельную VM (этап 23).
**Не проверялось:** загрузка полного бэкапа в роутер и свитч, восстановление контроллера
UniFi из файла, восстановление сервера целиком.

## Коротко: что где лежит

| Что | Где | Как появляется |
|---|---|---|
| Роутер и свитч, текст | `devices/<имя>/export.rsc`, в git | `scripts/snapshot.sh` — Claude при закрытии работы |
| Роутер и свитч, полный | на устройстве (`rb5009` — корень, `crs310` — `flash/`) и на ПК в `secrets/<имя>-<бэкап>.backup` | `scripts/full-backup.sh` — владелец, вручную |
| Гости Proxmox, кроме VM 122 | сервер, `/var/lib/vz/dump` | задание `backup-011e52ef-127f`: каждую ночь в 03:00, хранит 7 дневных и 4 недельных |
| VM 122, контроллер UniFi | там же | задание `backup-unifi-weekly`: воскресенье 03:30, хранит 3 последних |
| Настройки UniFi | диск VM 122 (автобэкап раз в неделю; на 2026-12-17 его файлов ещё не было) и файл на ПК в `secrets/unifi-<дата>.unifi` | контроллер сам; файл — вручную, Settings → Control Plane → Backups |
| Хост Proxmox | `devices/ninkear-m7/`, в git | `scripts/snapshot.sh` |
| Конфиги сервисов | `services/`, в git, секреты плейсхолдерами | руками |

Чего в бэкапах нет:

- **Каталог `secrets/` на ПК не бэкапится никуда.** В нём ключи клиентов WireGuard, токен
  Cloudflare для `dns.py`, конфиг NordVPN и копии полных бэкапов. Что делать при потере —
  ниже, «ПК».
- **Архивы гостей лежат на том же SSD, что и гости**, причём на корневом разделе сервера:
  умер SSD — нет ни гостей, ни архивов (внешний диск — этап 28).
- **Настройки SLZB-MR5U** и данные сети Thread — только в самом устройстве; копию данных
  сети Thread (с ключом) гайд этапа 23 просил положить в менеджер паролей — сделано ли,
  владелец не сообщил.
- **Пароли** — в менеджере паролей владельца: `admin` роутера и свитча, пароль полных
  бэкапов, Home Assistant, UniFi, SLZB, брокер MQTT (`homeassistant`, `zigbee2mqtt`,
  `qingping`), Sunshine, Wi-Fi, конфиг NordVPN.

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

## Снять полный бэкап роутера и свитча

```
scripts/full-backup.sh            # оба устройства; спросит пароль бэкапа
scripts/snapshot.sh && git diff --stat devices/
```

Когда: после любого изменения на устройстве, которое не возвращают `scripts/dns.py apply`
и `scripts/vpn.py apply`; **до и после обновления RouterOS** — бэкап загружается только
в ту версию, на которой снят. Пароль — тот же, что у прежних; он в менеджере паролей.
На устройстве скрипт оставляет два последних своих бэкапа, на ПК — пять.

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
- **Попробовать архив, не трогая рабочего гостя** — шаг 2 гайда этапа 23: восстановление
  в VM 921 с `--unique 1`, без сетевых карт и USB.
- Гостя с номером из архива уже нет — те же команды без `stop` и `--force`.

Архивов нет (умер SSD) — гости собираются заново по гайдам:

| Гость | Гайд | Что теряется |
|---|---|---|
| 124 reverse-proxy | `guides/16-reverse-proxy.md` | ничего; нужен новый токен Cloudflare, сертификат выпустится заново |
| 212 mqtt-broker | `guides/18-slzb-zigbee.md`, шаг 3 | пароли пользователей — завести заново те же (`runbooks/mqtt-broker.md`) |
| 123 wireproxy | `guides/21-wireproxy.md`, шаги 1–2 | ничего; нужен `secrets/nordvpn-wg.conf` |
| 122 unifi-controller | `guides/10-unifi-controller.md`, затем в мастере — Restore из файла в `secrets/` | изменения после файла |
| 121 home-assistant | `guides/17-home-assistant.md` и дальше 18–20, 22 | вся настройка Home Assistant, сеть Zigbee в Zigbee2MQTT |

Сам сервер: установить Proxmox VE, вернуть `/etc/network/interfaces` из
`devices/ninkear-m7/etc/`, пользователя `claude` — по `guides/09-proxmox-new-network.md`.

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
- сертификат `webfig` приходит с нерабочим ключом — выпустить заново
  (`guides/07-rb5009-firewall-nat-services.md`);
- `/ip/ssh/regenerate-host-key`, новый ключ хоста — в `devices/rb5009/known_hosts`
  (`ssh-keyscan -t ed25519 10.77.10.1`) и в `~/.ssh/known_hosts`.

Бэкапа нет совсем — сброс без заводской настройки и импорт текста:
`/system/reset-configuration no-defaults=yes run-after-reset=export.rsc` (файл из
`devices/rb5009/` положить на устройство). В тексте нет пользователей и паролей, ключа
WireGuard и сертификата: заново `guides/05` (пользователи и ключи SSH), `guides/07`
(сертификат), новый ключ `wg-home` и профили клиентам **(не проверено)**.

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

### Контроллер UniFi

Точки работают и без него. Восстановление — VM 122 из архива (выше); если архива нет —
новая установка и Restore из файла `secrets/unifi-*.unifi`. Обновления после восстановления —
`runbooks/unifi-updates.md`.

### SLZB-MR5U

Заново — `guides/18-slzb-zigbee.md` (шаги 1, 2, 5) и `guides/19-thread-matter.md`. Сеть Zigbee
хранит Zigbee2MQTT (в VM 121), сеть Thread — сам SLZB: чтобы устройства Thread не привязывать
заново, на странице OTBR вводятся данные сети из менеджера паролей.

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
