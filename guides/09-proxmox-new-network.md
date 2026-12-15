# Этап 9. Proxmox: переезд в новую сеть

Написан 2026-12-15 под Proxmox VE 9.3.1. Сервер стоит в старой сети, 192.168.0.111 (статика).
Его состояние я прочитал перед написанием — с разрешения владельца, вашим ключом под `root`,
только командами чтения: `/etc/network/interfaces` — заводской вид (`nic0` в `vmbr0`), имя узла
`pve` / `pve.home.arpa`, MAC `vmbr0` и `nic0` — `E0:51:D8:20:9E:CA`, ifupdown2 3.3.0
и `isc-dhcp-client` установлены, кластера нет, хранилища `local` и `local-lvm`, `sshd` пускает
только по ключу. На сервере работает VM 100 `homeassistant` — тестовая (Home Assistant OS
18.4, адрес 192.168.0.106 по DHCP, автозапуск, ежедневный `vzdump`). Преобразования файлов из шага 2
прогнаны на самом сервере с выводом на экран, без записи — результат совпал с ожидаемым.
При первом применении шаг 2 остановился на проверке синтаксиса: `ifup -s` возвращает ошибку
на `bridge-fd 0` и для действующего конфига сервера; проверка переделана на сравнение
с исходным файлом, сгенерированные файлы оказались верными.
Команды сверены с pve.proxmox.com/pve-docs той же версии 9.3.1: главы «Network Configuration»
и «pmxcfs», страницы `pct` и `pveam`; поведение DHCP и проверка синтаксиса — по исходникам
ifupdown2 (`addons/dhcp.py`, `ifupdownaddons/dhclient.py`, `ifupdownmain.py`). Состояние
роутера и свитча снято тогда же: выгрузки совпадают с `devices/`, `crs310/ether2` — MAIN без
тега (PVID 10), IOT с тегом. После шага 1 вход под `claude` через `scripts/pve.sh` проверен:
чтение и `pveversion` работают, запись и `priv/` закрыты. Снятие Proxmox в
`scripts/snapshot.sh` проверено на макете. Что не подтверждено — помечено «(не проверено)»
и собрано в конце.

**Применён 2026-12-15.** Выгрузки после этапа — `devices/ninkear-m7/`
и `devices/rb5009/export.rsc`; что выяснилось — раздел «Итог применения» в конце.

Адреса и имена — из `inventory.yaml`. Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- Сервер включён в `crs310/ether2`, адрес хоста — 10.77.10.20, аренда в MAIN; веб-интерфейс —
  `https://10.77.10.20:8006/`, `ssh pve` ходит на новый адрес.
- Bridge `vmbr0` — VLAN-aware: гость без тега попадает в MAIN, с тегом 20 — в IOT.
- У Claude на сервере пользователь `claude` только для чтения; `scripts/snapshot.sh` кладёт
  сеть хоста и конфиги гостей в `devices/ninkear-m7/`.

## Допущения

- **Как `snapshot.sh` читает Proxmox** (вопрос из плана) — так же, как роутер и свитч (U30):
  отдельный пользователь `claude`, вход по SSH только ключом `~/.ssh/homenet_claude`, без
  пароля и без `sudo`. Группа `www-data` даёт ему чтение `/etc/pve` (конфиги гостей), кроме
  `priv/`; вместе с конфигами читается ключ TLS веб-интерфейса. Группа `systemd-journal` —
  чтение журнала. Менять он ничего не может. Отклонено: ключ в `root` с принудительной
  командой (Claude видел бы только заранее заданный набор), токен API (второй секрет на ПК,
  файл сети через API не отдаётся), доступа нет.
- **Что снимается:** `/etc/network/interfaces`, `/etc/hosts`, каталоги `/etc/pve/qemu-server`
  и `/etc/pve/lxc`, вывод `pveversion`. В конфигах гостей значение `cipassword` заменяется на
  `<REDACTED>`.
- **Меняется только секция `vmbr0`:** адрес по DHCP, `bridge-vlan-aware yes`,
  `bridge-vids 2-4094` (как в примере из документации). Остальное в файле остаётся как было.
- **Имя хоста остаётся `pve` (`pve.home.arpa`)** — на нём держатся каталоги узла в `/etc/pve`.
  В `/etc/hosts` меняется только адрес. Имя `m7.home.xionix.xyz` появится на этапе 14.
- **Аренда закрепляется за MAC `vmbr0`**: с ifupdown2 он равен MAC сетевой карты; сейчас это
  `E0:51:D8:20:9E:CA`.
- **Тестовая VM 100 с Home Assistant не трогается.** Вы её пробовали и разрешили удалить;
  удаление и установка заново — этап 17. Сейчас она переезжает вместе с сервером: окажется
  в MAIN с адресом из пула (10.77.10.100–199) и из старой сети и старого Wi-Fi открываться
  перестанет — только из MAIN.
- **Временный гость — контейнер Alpine** из официального шаблона, номер 101. Шаблон
  (несколько МБ) остаётся в хранилище `local`.
- **«После перезагрузки» проверяется холодным стартом** на шаге 3: сервер выключается в старой
  сети и включается в новой уже с новым конфигом.
- **Бэкап** — копии `interfaces`, `hosts` и `resolv.conf` на самом сервере
  (`/var/backups/stage-09/`), рядом готовые `rollback.sh` и `static.sh`. Полные бэкапы роутера
  и свитча не снимаются: на роутер добавляется одна аренда, свитч не меняется.
- **Сертификат веб-интерфейса и NTP на хосте не трогаются.**

## До начала

- Этап 8 закрыт. Основной ПК в MAIN, `ssh rb5009` входит по ключу.
- Пароль `root` от Proxmox — для локальной консоли и веб-интерфейса. Не помните — задайте на
  шаге 1, пока работает вход по ключу: `ssh -t pve passwd`.
- Монитор и клавиатура у сервера; кабель от сервера до `crs310/ether2` (четырёхпарный).
- Сервер включён и подключён к старому роутеру — как сейчас: с ПК он отвечает по
  192.168.0.111 через стенд. Патч-корд, которым он включён, на шаге 3 освободится.
- Все команды — в терминале основного ПК, блоки вставляются целиком. На консоли сервера
  набираются только короткие команды из развилок.

## Шаги

### 1. Сервер в старой сети: вход и пользователь `claude`

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'pveversion; hostname -f; ip -4 -br addr; qm list; pct list'
```

Проверка: `pve-manager/9.3.1/…`, `pve.home.arpa`, у `vmbr0` — 192.168.0.111, в списке VM —
`100 homeassistant running`, контейнеров нет. Команда не вошла или вывод другой — напишите мне.

```
ssh pve 'useradd -m -s /bin/bash -p "*" -c "homenet read-only" -G www-data,systemd-journal claude && install -d -m 700 -o claude -g claude /home/claude/.ssh && cat > /home/claude/.ssh/authorized_keys && chown claude:claude /home/claude/.ssh/authorized_keys && chmod 600 /home/claude/.ssh/authorized_keys' < ~/.ssh/homenet_claude.pub
HOMENET_ADDRESS=$(ssh -G pve | awk '$1 == "hostname" {print $2}') scripts/pve.sh ninkear-m7 'id; pveversion; ls /etc/pve/qemu-server /etc/pve/lxc; cat /etc/pve/priv/authkey.key; touch /etc/network/interfaces'
```

Что это делает: заводит пользователя `claude` с ключом Claude и проверяет вход под ним.

Проверка: `uid=…(claude) … groups=…,33(www-data),…(systemd-journal)`; строка `pve-manager/…`;
списки конфигов гостей без ошибок; последние две строки — `Permission denied` (секреты и запись
ему закрыты). Вход под `claude` не прошёл — идите дальше, напишите мне при закрытии: переезду
это не мешает.

### 2. Новый конфиг сети и аренда на роутере

Работающую сеть сервера блок не меняет: только готовит файлы в `/var/backups/stage-09/`.

```
ssh pve 'install -d -m 755 /var/backups/stage-09 && cat > /var/backups/stage-09/prepare.sh && bash /var/backups/stage-09/prepare.sh' <<'EOF'
#!/bin/bash
# homenet, этап 9: готовит файлы новой сети хоста. Рабочую конфигурацию не меняет.
set -eu
D=/var/backups/stage-09
IP=10.77.10.20; GW=10.77.10.1; DOMAIN=home.xionix.xyz
stop() { echo "СТОП: $*" >&2; exit 1; }

# Исходные файлы — один раз, повторный запуск их не перезаписывает.
for f in /etc/network/interfaces /etc/hosts /etc/resolv.conf; do
    [ -e "$D/${f##*/}.orig" ] || cp -p "$f" "$D/${f##*/}.orig"
done
SRC=$D/interfaces.orig

command -v ifreload >/dev/null || stop "нет ifupdown2 (ifreload)"
[ -x /sbin/dhclient ] || stop "нет /sbin/dhclient"
[ ! -e /etc/pve/corosync.conf ] || stop "узел состоит в кластере"
[ "$(grep -c '^iface vmbr0 inet ' "$SRC")" = 1 ] || stop "в interfaces не ровно одна секция iface vmbr0 inet"
[ "$(grep -cE '^[[:space:]]*bridge[-_]ports' "$SRC")" = 1 ] || stop "в interfaces не ровно один bridge"
PORT=$(awk '$1 ~ /^bridge[-_]ports$/ { if (NF != 2) exit 1; print $2 }' "$SRC") || stop "у vmbr0 не один порт"
[ -e "/sys/class/net/$PORT/device" ] || stop "порт bridge $PORT — не физическая сетевая карта"
HOST=$(hostname)
OLD=$(awk -v h="$HOST" '!/^#/ && $1 !~ /^127\./ && $1 !~ /:/ { for (i = 2; i <= NF; i++) if ($i == h) { print $1; exit } }' "$D/hosts.orig")
[ -n "$OLD" ] || stop "в /etc/hosts нет строки с именем $HOST и адресом хоста"

# vmbr0: адрес по DHCP, bridge VLAN-aware; остальное в файле не трогается.
awk '
function tail() { if (inbr) { print "\tbridge-vlan-aware yes"; print "\tbridge-vids 2-4094"; inbr = 0 } }
/^iface vmbr0 inet / { tail(); print "iface vmbr0 inet dhcp"; inbr = 1; next }
inbr && /^[[:space:]]+[^[:space:]]/ {
    if ($1 ~ /^(address|netmask|gateway|broadcast|bridge[-_]vlan[-_]aware|bridge[-_]vids)$/) next
    print; next
}
{ tail(); print }
END { tail() }
' "$SRC" > "$D/interfaces.dhcp"

# Запасной вариант: тот же адрес статикой.
sed "s|^iface vmbr0 inet dhcp\$|iface vmbr0 inet static\n\taddress $IP/24\n\tgateway $GW|" "$D/interfaces.dhcp" > "$D/interfaces.static"
printf 'search %s\nnameserver %s\n' "$DOMAIN" "$GW" > "$D/resolv.conf.static"
sed -E "s/^${OLD//./\\.}([[:space:]])/$IP\\1/" "$D/hosts.orig" > "$D/hosts.new"

cat > "$D/static.sh" <<END
#!/bin/sh
# Запасной вариант этапа 9: адрес хоста статикой вместо DHCP.
pkill dhclient
cp $D/interfaces.static /etc/network/interfaces
cp $D/hosts.new /etc/hosts
cp $D/resolv.conf.static /etc/resolv.conf
ifreload -a
ip -4 -br addr show vmbr0
END
cat > "$D/rollback.sh" <<END
#!/bin/sh
# Откат этапа 9: сеть хоста как до этапа.
pkill dhclient
cp $D/interfaces.orig /etc/network/interfaces
cp $D/hosts.orig /etc/hosts
cp $D/resolv.conf.orig /etc/resolv.conf
ifreload -a
ip -4 -br addr show vmbr0
END
chmod 755 "$D/static.sh" "$D/rollback.sh"
chmod 644 "$D"/*.orig "$D"/interfaces.* "$D"/hosts.new "$D"/resolv.conf.static

# Проверка синтаксиса: новые файлы должны давать те же замечания, что и исходный.
# На bridge-fd 0 из заводского конфига Proxmox она ругается всегда — это не ошибка.
chk() { ifup -a -s -i "$1" 2>&1 || true; }
BASE=$(chk "$SRC")
for f in interfaces.dhcp interfaces.static; do
    [ "$(chk "$D/$f")" = "$BASE" ] || { chk "$D/$f"; stop "$f: проверка синтаксиса отвечает иначе, чем на исходный файл"; }
done
echo "=== проверка синтаксиса: как у исходного файла${BASE:+ — $BASE}"
echo "=== было -> станет: /etc/network/interfaces"
diff "$SRC" "$D/interfaces.dhcp" || true
echo "=== было -> станет: /etc/hosts"
diff "$D/hosts.orig" "$D/hosts.new" || true
echo "ГОТОВО: порт $PORT, MAC vmbr0 $(cat /sys/class/net/vmbr0/address), MAC $PORT $(cat "/sys/class/net/$PORT/address")"
EOF
```

Проверка: последняя строка — `ГОТОВО: порт nic0, MAC vmbr0 e0:51:d8:20:9e:ca, MAC nic0
e0:51:d8:20:9e:ca`. Строка `=== проверка синтаксиса: как у исходного файла — warning: vmbr0:
bridge-fd: value of out range "0" …` — норма: так ifupdown2 отзывается и на нынешний рабочий
конфиг (`bridge-fd 0` ставит установщик Proxmox). Оба diff — ровно такие:

```
7,9c7
< iface vmbr0 inet static
< 	address 192.168.0.111/24
< 	gateway 192.168.0.1
---
> iface vmbr0 inet dhcp
12a11,12
> 	bridge-vlan-aware yes
> 	bridge-vids 2-4094
```

```
2c2
< 192.168.0.111 pve.home.arpa pve
---
> 10.77.10.20 pve.home.arpa pve
```

Если вместо «ГОТОВО» — «СТОП»:

- «СТОП» или diff не такой, как выше, — дальше не идите, пришлите мне вывод блока
  и `ssh pve cat /etc/network/interfaces`. На сервере ничего не изменилось. Блок можно
  запускать повторно: исходные копии он не перезаписывает.

```
MAC=$(ssh pve cat /sys/class/net/vmbr0/address); echo "$MAC"
ssh rb5009 "/ip/dhcp-server/lease/add server=main mac-address=$MAC address=10.77.10.20 comment=ninkear-m7; /ip/dhcp-server/lease/print where server=main"
```

Проверка: `echo` печатает `e0:51:d8:20:9e:ca`; в арендах строка без флага `D` — 10.77.10.20
с этим MAC и комментарием `ninkear-m7`.

### 3. ⚠ Сервер — в новую сеть

Риск — сервер без сети. Чинится с его консоли одной командой (развилки ниже); роутер, свитч
и интернет на ПК не затронуты. Тестовая VM Home Assistant выключается и запускается вместе
с сервером.

```
ssh pve 'cp /var/backups/stage-09/interfaces.dhcp /etc/network/interfaces && cp /var/backups/stage-09/hosts.new /etc/hosts && poweroff'
sed -i '/^Host pve$/,/^Host /{s/^\([[:space:]]*Hostname\) .*/\1 10.77.10.20/I}' ~/.ssh/config
sed 's/^ninkear-m7 /10.77.10.20 /' devices/ninkear-m7/known_hosts >> ~/.ssh/known_hosts
```

Что это делает: кладёт новый конфиг (применится при загрузке) и выключает сервер;
`ssh pve` переключается на новый адрес, ключ хоста для него берётся из репозитория.

Руками: дождитесь выключения (сначала гасится VM, до пары минут); кабель сервера — из
старого роутера в **`ether2`** свитча;
включите сервер, дождитесь приглашения `login:`. Адрес в заставке на экране ни о чём не
говорит — он берётся из `/etc/hosts`.

ПК:

```
ping -c 3 10.77.10.20
ssh pve 'ip -4 -br addr show vmbr0; ip route; cat /etc/resolv.conf; bridge vlan show; ping -c 3 1.1.1.1; getent hosts download.proxmox.com; systemctl is-active pve-cluster pvedaemon pveproxy'
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.20:8006/
```

Проверка:

- `ping` проходит; `vmbr0 UP 10.77.10.20/24`; `default via 10.77.10.1 dev vmbr0`;
- в `resolv.conf` — `nameserver 10.77.10.1` и `home.xionix.xyz`;
- в `bridge vlan show` у сетевой карты — `1 PVID Egress Untagged` и `2-4094`;
- `ping` с сервера проходит, `getent` печатает адрес; три строки `active`; `curl` — `200`;
- в браузере `https://10.77.10.20:8006/` открывается (сертификат самоподписанный), вход `root`.

3а. Всё так — дальше. Тестовая VM запускается сама; проверять её не нужно. Понадобится её
новый адрес — `ssh rb5009 '/ip/dhcp-server/lease/print where mac-address=02:42:3C:04:FB:D8'`.

Если `ping` с ПК не проходит через три минуты после включения — на консоли сервера войдите
под `root` и наберите `ip -4 -br addr show vmbr0`:

- 3б. **Адрес 10.77.10.100–199** — аренда не нашла сервер по MAC. ПК:

```
ssh rb5009 '/ip/dhcp-server/lease/print where server=main'
ssh rb5009 '/ip/dhcp-server/lease/set [find comment=ninkear-m7] mac-address=<MAC из строки с именем pve>; /ip/dhcp-server/lease/remove [find server=main dynamic address=<адрес из той же строки>]'
```

  На консоли — `reboot`, затем проверка заново. Напишите мне об этом при закрытии.
- 3в. **Адреса нет, в `ip -br link` у сетевой карты `NO-CARRIER` или `DOWN`** — кабель или
  порт: переткните, сверьте `ssh crs310 '/interface/ethernet/monitor ether2 once'`.
- 3г. **Линк есть, адреса нет дольше минуты** — DHCP на хосте не сработал, запасной вариант из
  плана. На консоли: `sh /var/backups/stage-09/static.sh`. Последняя строка —
  `vmbr0 UP 10.77.10.20/24`; повторите проверку с ПК и идите дальше. При закрытии напишите мне
  «статика».
- **Адрес 10.77.10.20 есть, а с ПК сервер не виден** — пришлите мне
  `ssh crs310 '/interface/bridge/host/print; /interface/bridge/vlan/print'`.
- **Ничего не помогло** — раздел «Откат», «после шага 3».

### 4. Временный гость: MAIN без тега, IOT с тегом

```
ssh pve 'bash -s' <<'EOF'
set -eu
ID=$(pvesh get /cluster/nextid)
TS=$(pvesm status --content vztmpl | awk '$3 == "active" {print $1; exit}')
RS=$(pvesm status --content rootdir | awk '$3 == "active" {print $1; exit}')
pveam update
TPL=$(pveam available --section system | awk '$2 ~ /^alpine-.*amd64/ {t = $2} END {print t}')
pveam download "$TS" "$TPL"
pct create "$ID" "$TS:vztmpl/$TPL" --hostname stage09-test --memory 128 --rootfs "$RS:1" --unprivileged 1 --net0 name=eth0,bridge=vmbr0,ip=dhcp
show() {
    sleep 20
    pct exec "$ID" -- ip -4 addr show eth0
    pct exec "$ID" -- ping -c 2 -W 2 "$1" || true
    pct exec "$ID" -- ping -c 2 -W 2 1.1.1.1 || true
}
pct start "$ID"
echo "=== MAIN"; show 10.77.10.1
pct stop "$ID"
pct set "$ID" --net0 name=eth0,bridge=vmbr0,ip=dhcp,tag=20
pct start "$ID"
echo "=== IOT"; show 10.77.20.1
echo "=== гость $ID, шаблон $TS:vztmpl/$TPL"
EOF
```

Что это делает: скачивает шаблон Alpine в `local`, создаёт на `local-lvm` контейнер 101
`stage09-test` и запускает его дважды — без тега и с тегом 20. VM 100 не трогает.

Проверка:

- после `=== MAIN`: `inet 10.77.10.1xx/24`, оба `ping` проходят;
- после `=== IOT`: `inet 10.77.20.2xx/24`, `ping 10.77.20.1` проходит, `ping 1.1.1.1` —
  `100% packet loss`.

Если не так:

- **Блок остановился до `=== MAIN`** (не скачался шаблон и т. п.) — пришлите мне вывод; сеть
  хоста уже готова, это только проверка.
- **Строки `inet` нет** — гость не успел получить адрес. Подождите и повторите:
  `ssh pve 'pct exec $(pct list | awk "/stage09-test/ {print \$1}") -- ip -4 addr show eth0'`.
  Адреса так и нет в IOT при том, что в MAIN он был, — не идёт тег 20; гостя не удаляйте,
  пришлите мне `ssh crs310 '/interface/bridge/vlan/print; /interface/bridge/host/print'`.
- **В IOT `ping 1.1.1.1` проходит** — не останавливайтесь, напишите мне при закрытии.

### 5. Уборка и выгрузка

```
ssh pve 'bash -s' <<'EOF'
ID=$(pct list | awk '$NF == "stage09-test" {print $1}')
pct stop "$ID"; pct destroy "$ID" --purge
pct list; qm list
EOF
cd ~/work/dmkulazhenko/homenet
scripts/pve.sh ninkear-m7 'id -un; ip -4 -br addr show vmbr0'
scripts/snapshot.sh
git status --short
```

Проверка:

- контейнеров в списке нет, VM 100 на месте;
- `claude` и строка `vmbr0 UP 10.77.10.20/24` — Claude читает сервер по новому адресу;
- `rb5009: обновлён …`, `crs310: без изменений`, `ninkear-m7: обновлён devices/ninkear-m7/ …`;
- в `git status` — `devices/ninkear-m7/` и `devices/rb5009/export.rsc` (и файлы, которые
  менял я: гайд, `inventory.yaml`, `scripts/`).

Напишите «закрываем этап» и что видели в развилках: 3а / 3б / 3г.
Сеть хоста, аренды и таблицы свитча я сниму сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 9.

| Проверка | Где |
|---|---|
| Веб-интерфейс открывается из MAIN по 10.77.10.20, в том числе после перезагрузки | шаг 3: `curl` и браузер после холодного старта |
| У хоста работают интернет и DNS | шаг 3: `ping` и `getent`; шаг 4: `pveam update` и загрузка шаблона |
| Гость без тега — адрес MAIN, с тегом IOT — адрес IOT без интернета; гость удалён | шаги 4 и 5 |
| Адрес хоста по DHCP работает либо применена статика | шаг 3: 3а или 3г |
| Версия Proxmox VE и MAC записаны в `inventory.yaml` | уже записаны, сняты с сервера 2026-12-15 |
| `snapshot.sh` создаёт `devices/ninkear-m7/` | шаг 5 |

В diff ожидаются:

- `devices/rb5009/export.rsc` — одна новая строка в `/ip dhcp-server lease`: 10.77.10.20,
  `comment=ninkear-m7`, `server=main`;
- `devices/crs310/export.rsc` — без изменений;
- `devices/ninkear-m7/` — к `known_hosts` добавляются `pveversion`, `etc/network/interfaces`
  (секция `vmbr0` — как в diff шага 2), `etc/hosts`, `etc/pve/qemu-server/100.conf` — конфиг
  тестовой VM как есть; он уйдёт из выгрузки, когда VM удалят.

## Откат

**До шага 3** сеть сервера не менялась. Убрать добавленное:

```
ssh pve 'userdel -r claude; rm -r /var/backups/stage-09'
ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=ninkear-m7]'
rm -rf devices/ninkear-m7/etc devices/ninkear-m7/pveversion
```

**После шага 3.** На консоли сервера под `root`:

```
sh /var/backups/stage-09/rollback.sh
```

Кабель сервера — обратно в старый роутер. Последняя строка скрипта — прежний адрес; если
адреса нет — `reboot`. Затем на ПК:

```
sed -i '/^Host pve$/,/^Host /{s/^\([[:space:]]*Hostname\) .*/\1 192.168.0.111/I}' ~/.ssh/config
ssh pve 'ip -4 -br addr show vmbr0'
```

и блок «До шага 3». Временный гость, если
остался: `ssh pve 'pct stop 101; pct destroy 101 --purge'`. Тестовая VM после отката снова
получит адрес от старого роутера.

Если на консоль не войти (забыт пароль `root`) и `static.sh` не запускался — верните кабель
в старый роутер: сервер ждёт DHCP и получит адрес от старого роутера; какой — видно в его
списке клиентов (`http://192.168.0.1/`).

## Итог применения (2026-12-15)

Владелец прошёл гайд; на шаге 3 — ветка 3а, запасная статика не понадобилась. Шаг 2 запускался
дважды: в первой редакции блок останавливался на проверке синтаксиса (см. ниже), после правки
прошёл. Что снято Claude под `claude` через `scripts/pve.sh` и `scripts/ros.sh`:

- **Выгрузки.** `devices/rb5009/export.rsc` — одна новая аренда (10.77.10.20, `ninkear-m7`,
  `E0:51:D8:20:9E:CA`); `devices/crs310/export.rsc` без изменений; в `devices/ninkear-m7/` —
  `interfaces` с секцией `vmbr0` ровно как в diff шага 2, `hosts` с новым адресом, конфиг
  VM 100, `pveversion`. Повторный запуск `snapshot.sh` — «без изменений» у всех трёх.
- **Адрес хоста по DHCP работает.** При загрузке ifupdown2 запустил `/sbin/dhclient` на
  `vmbr0` в 11:31:26, адрес появился в 11:31:42 — через 16 секунд, из них 12 ушло на
  поднятие линка. Аренда нашла сервер по MAC, имя в аренде — `pve`. Шлюз, DNS и домен —
  из аренды: `resolv.conf` — `home.xionix.xyz` и 10.77.10.1. Имена резолвятся, время
  синхронизировано (chrony).
- **Проверка синтаксиса ifupdown2 ложно срабатывает на заводской конфиг.** `ifup -a -s`
  возвращает код 1 и предупреждение `bridge-fd: value of out range "0"` на `bridge-fd 0`,
  который ставит установщик Proxmox, — в том числе на действовавший конфиг. Проверка в блоке
  шага 2 переделана: ответ на новые файлы сравнивается с ответом на исходный.
- **Bridge.** `vmbr0` VLAN-aware: у `nic0` — VLAN 1 без тега (PVID) и 2–4094 с тегом.
- **Временный гость.** Контейнер `stage09-test` без тега получил 10.77.10.103 (сервер `main`),
  с тегом 20 — 10.77.20.201 (сервер `iot`); на свитче его MAC виден на `ether2` в VLAN 20 —
  тег IOT на порту сервера проверен устройством. Между запусками MAC сменился: `pct set
  --net0` без `hwaddr` выдаёт новый. Контейнер удалён, в `/etc/pve/lxc` пусто.
- **Тестовая VM 100** запустилась сама и получила 10.77.10.102. Через 10 минут после старта
  отвечали ping и порт 4357, веб-интерфейс на 8123 — нет; причина не выяснялась.
- **Веб-интерфейс** `https://10.77.10.20:8006/` с ПК — `200`; `ssh pve` и `scripts/pve.sh`
  ходят на новый адрес.
- **Линк сервера — 100 Мбит/с** и на свитче, и на сервере (в журнале ядра — `downshifted`):
  вероятно, кабель, как у ПК. Этапу не мешает.
- **Пользователь `claude`:** чтение `/etc/pve`, журнала и `pveversion` работает, запись
  и `priv/` закрыты. `bridge` и `ethtool` ему нужно звать полным путём (`/usr/sbin/…`),
  `pvesm`, `qm` и `pct` недоступны.
- **Осталось на сервере:** `/var/backups/stage-09/` (исходные файлы, `rollback.sh`,
  `static.sh`) и шаблон Alpine 3.24 в `local`.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: вывод `ping`
из гостя (в том числе отсутствие интернета в IOT), вход в веб-интерфейс в браузере, вывод
шага 1.

## Не проверено

Часть закрыта применением — см. «Итог применения». Осталось без ответа:

- Загрузка сервера при недоступном DHCP: ожидается задержка старта сети и адрес после
  появления сервера DHCP — проверить на этапе 12 (риск «Всё на DHCP» из `docs/design.md`).
- `ifreload -a` при переходе с DHCP на статику и обратно (`static.sh`, `rollback.sh`) — не
  запускались.
- Отсутствие интернета у гостя в IOT записано не было — принято со слов владельца.
