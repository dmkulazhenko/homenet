# Reverse proxy: веб-имена и сертификат

Как устроено — `docs/design.md`, «DNS» (веб-интерфейсы, сертификаты). Здесь — как с ним
работать. Как собрать контейнер заново — «Восстановить с нуля» в конце.

## Коротко

- Контейнер 124 `reverse-proxy` на сервере Proxmox, адрес 10.77.10.24 (`inventory.yaml`,
  `services.reverse-proxy`). В нём Caddy: принимает HTTPS на всех именах `*.home.xionix.xyz`,
  у которых нет своей записи DNS, и передаёт запросы веб-интерфейсам.
- Конфиг — `services/reverse-proxy/Caddyfile` в репозитории. В контейнере руками не правится:
  правится здесь и применяется блоком ниже.
- Сертификат `*.home.xionix.xyz` (Let's Encrypt) Caddy получает и продлевает сам — примерно
  за треть срока до истечения. Для этого ему нужен токен Cloudflare; он лежит только
  в контейнере, в `/etc/caddy/cloudflare.env`.
- Входа по SSH в контейнер нет: всё делается с сервера через `pct`. Команды ниже — с ПК,
  запускает владелец. Claude проверяет прокси снаружи: `curl` по именам.

| Где в контейнере | Что |
|---|---|
| `/etc/caddy/Caddyfile` | конфиг, копия файла из репозитория |
| `/etc/caddy/cloudflare.env` | токен Cloudflare (root и `caddy`) |
| `/usr/local/bin/caddy` | сборка Caddy с модулем Cloudflare |
| `/var/lib/caddy` | сертификат, его ключ, учётная запись ACME |
| `/var/log/caddy/caddy.log` | журнал (5 файлов по 10 МБ); `startup.log` — сбои до его открытия |

## Новое веб-имя

1. Строка в `dns.web_names` в `inventory.yaml` (как называть — `docs/design.md`, «DNS»).
2. Блок в `services/reverse-proxy/Caddyfile` по образцу соседних: `@имя host …` и
   `handle @имя { reverse_proxy … }`. Бэкенд с самоподписанным сертификатом —
   `https://адрес:порт` и `import self_signed`; по HTTP — просто `адрес:порт`.
   HTTPS-бэкенду Caddy (с версии 2.11) передаёт в `Host` его адрес, а не имя из запроса.
   Если после входа интерфейс висит или не работает WebSocket — бэкенд сверяет `Host`
   с `Origin`: добавить в блок `header_up Host {hostport}`, как у UniFi.
3. `scripts/dns.py apply` — запись на роутере (в Cloudflare имя покрывает звёздочка).
4. Применить конфиг — следующий раздел.

## Применить Caddyfile

```
cd ~/work/dmkulazhenko/homenet
scp -q services/reverse-proxy/Caddyfile pve:/root/Caddyfile.reverse-proxy
ssh pve 'pct push 124 /root/Caddyfile.reverse-proxy /root/Caddyfile.new && pct exec 124 -- /usr/local/bin/apply-caddyfile /root/Caddyfile.new; rm -f /root/Caddyfile.reverse-proxy'
```

`ГОТОВО: конфиг применён, Caddy его перечитал` — работает новый, открытые соединения не
рвутся (кроме WebSocket: консоль Proxmox переподключится). `ОШИБКА: конфиг не прошёл
проверку` — выше причина с номером строки; работает прежний.

## Обновить Caddy и Alpine

Само ничего не обновляется. Раз в несколько месяцев или по известной уязвимости:

```
cd ~/work/dmkulazhenko/homenet
scp -qr services/reverse-proxy pve:/root/
ssh pve 'bash -s' <<'EOF'
set -eu
ID=124; D=/root/reverse-proxy
pct exec $ID -- mkdir -p $D </dev/null
for f in install.sh Caddyfile caddy.initd set-cloudflare-token apply-caddyfile; do
    pct push $ID $D/$f $D/$f
done
pct exec $ID -- sh $D/install.sh </dev/null
pct exec $ID -- rc-service caddy restart </dev/null
pct exec $ID -- rm -rf $D </dev/null
rm -rf $D
EOF
for n in pve unifi router-ui switch-main-ui; do curl --noproxy '*' -s -m 10 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
```

`install.sh` ставит свежую сборку Caddy с caddyserver.com и обновляет пакеты Alpine;
перезапуск — секунды. Проверка: строка `=== Caddy v…`, затем у всех имён `200`. Новую версию
записать в `inventory.yaml` (`services.reverse-proxy.software`).

## Страница открывается, а после входа висит

Так вёл себя UniFi, пока в его блоке не было `header_up Host {hostport}`. Проверка WebSocket
через имя:

```
curl --noproxy '*' -s -m 8 --http1.1 -o /dev/null -w '%{http_code}\n' -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Origin: https://unifi.home.xionix.xyz' https://unifi.home.xionix.xyz/api/ws/system
```

`401` — WebSocket до бэкенда доходит (без входа он и должен отказать). `500` — бэкенд
отверг `Origin`: в блоке имени нет `header_up Host {hostport}` или конфиг не применён.

## Сертификат

```
echo | openssl s_client -connect 10.77.10.24:443 -servername pve.home.xionix.xyz 2>/dev/null | openssl x509 -noout -issuer -dates
```

`notAfter` ближе двух недель — продление не идёт: смотреть журнал (`tls.renew`, `tls.obtain`).
Обычные причины — токен отозван или сменился белый IP (фильтр адреса у токена).

## Токен Cloudflare

Заменить (потерян, отозван, пересоздан): создать новый («Создать токен» ниже), затем

```
ssh -t pve 'pct exec 124 -- /usr/local/bin/set-cloudflare-token'
ssh pve 'pct exec 124 -- rc-service caddy restart'
```

Первая команда спросит токен — вставить и нажать Enter (ввод не отображается); сохранять его
где-либо ещё не нужно. Скрипт проверяет токен у Cloudflare и только принятый записывает:
`ГОТОВО: токен принят Cloudflare (зона xionix.xyz видна, записи читаются) и записан
в /etc/caddy/cloudflare.env`. Старый токен удалить в панели. Сменился белый IP — сначала
поправить фильтр адреса у токена (`runbooks/dns.md`).

- **`токен не принят`** — выше ответ Cloudflare с причиной. Вставлен не целиком — повторить
  команду. Фильтр адреса — `curl --noproxy '*' https://api.ipify.org` должен показать адрес
  из фильтра; иначе поправить фильтр в панели и повторить.
- **`токен не видит зону`** или **`не читает записи`** — у токена нет права Zone → Zone → Read
  или Zone → DNS → Edit либо выбрана не та зона: поправить в панели (Edit у токена)
  и повторить команду.

### Создать токен

Руками, в браузере: `https://dash.cloudflare.com/profile/api-tokens` → **Create Token** →
шаблон **Edit zone DNS**:

- имя токена — `homenet-reverse-proxy`;
- права: **Zone → DNS → Edit** (уже стоит в шаблоне) и добавить **Zone → Zone → Read**;
- **Zone Resources**: Include → Specific zone → `xionix.xyz`;
- **Client IP Address Filtering**: Is in (или Allow) → `217.21.60.238` (`inventory.yaml`,
  `wan.public_ip`);
- срок действия не задавать;
- **Continue to summary** → **Create Token**. Токен показывается один раз — скопировать.

Подписи — по документации Cloudflare (не проверено); важен смысл: правка DNS и чтение зоны,
только `xionix.xyz`, только с белого IP дома. Это не токен `scripts/dns.py`: у того свой.

## Если не так

- **Состояние и журнал.**
  `ssh pve 'pct status 124; pct exec 124 -- sh -c "rc-service caddy status; tail -n 40 /var/log/caddy/caddy.log"'`
- **Имя отвечает 404 «Нет такого веб-имени»** — у имени нет блока в Caddyfile или конфиг не
  применён.
- **Имя отвечает 502** — прокси жив, бэкенд не ответил: проверить его по адресу напрямую.
- **Ни одно веб-имя не открывается** — контейнер или служба не запущены:
  `ssh pve 'pct start 124'`, `ssh pve 'pct exec 124 -- rc-service caddy start'`. Роутер
  и свитч при этом доступны по именам устройств: `https://router.home.xionix.xyz/`,
  `https://switch-main.home.xionix.xyz/` (сертификат самоподписанный), Proxmox —
  `https://server.home.xionix.xyz:8006/`.
- **Войти в контейнер:** `ssh -t pve 'pct enter 124'`.
- **Контейнер потерян** — «Восстановить с нуля» ниже.

## Восстановить с нуля

Быстрее всего — из ночного архива `vzdump` (`runbooks/backup-restore.md`, «Гость Proxmox из
архива»): с ним возвращаются и токен, и сертификат. Архива нет — контейнер собирается заново;
нужен вход в панель Cloudflare. Сертификат выпустится новый. Токен — новый или прежний, если
он где-то сохранён.

**1. Остатки и аренда.** Прежний контейнер ещё числится на сервере — удалить (с ним пропадают
токен и сертификат):

```
ssh pve 'pct stop 124; pct destroy 124'
```

Аренда на роутере обычно уже есть — проверить, что строка на месте:

```
ssh rb5009 '/ip/dhcp-server/lease/print where comment=reverse-proxy'
```

Строки нет — добавить:

```
ssh rb5009 '/ip/dhcp-server/lease/add server=main mac-address=BC:24:11:77:10:24 address=10.77.10.24 comment=reverse-proxy'
```

**2. Контейнер.** Создаёт из шаблона контейнер 124 и запускает его:

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'bash -s' <<'EOF'
set -eu
ID=124; MAC=BC:24:11:77:10:24
TPL=alpine-3.24-default_20261105_amd64.tar.xz
stop() { echo "СТОП: $*" >&2; exit 1; }
[ ! -e /etc/pve/lxc/$ID.conf ] && [ ! -e /etc/pve/qemu-server/$ID.conf ] || stop "номер $ID занят"
[ -s /var/lib/vz/template/cache/$TPL ] || stop "нет шаблона $TPL"
pct create $ID local:vztmpl/$TPL --hostname reverse-proxy --ostype alpine --unprivileged 1 \
    --cores 1 --memory 256 --swap 256 --rootfs local-lvm:2 \
    --net0 "name=eth0,bridge=vmbr0,hwaddr=$MAC,ip=dhcp" --onboot 1
pct start $ID
sleep 10
pct exec $ID -- ip -4 addr show eth0 </dev/null
echo "ГОТОВО: контейнер $ID запущен"
EOF
ping -c 3 10.77.10.24
ssh rb5009 '/ip/dhcp-server/lease/print where mac-address=BC:24:11:77:10:24'
```

Проверка: у `eth0` адрес 10.77.10.24/24, `ГОТОВО: контейнер 124 запущен`; `ping` проходит;
в арендах одна строка без флага `D`, статус `bound`, имя `reverse-proxy`.

**3. Caddy.** Копирует файлы сервиса в контейнер и запускает `install.sh`: пакеты Alpine,
пользователь `caddy`, свежая сборка Caddy с caddyserver.com, служба и конфиг. Службу не
запускает:

```
cd ~/work/dmkulazhenko/homenet
scp -qr services/reverse-proxy pve:/root/
ssh pve 'bash -s' <<'EOF'
set -eu
ID=124; D=/root/reverse-proxy
pct exec $ID -- mkdir -p $D </dev/null
for f in install.sh Caddyfile caddy.initd set-cloudflare-token apply-caddyfile; do
    pct push $ID $D/$f $D/$f
done
pct exec $ID -- sh $D/install.sh </dev/null
pct exec $ID -- rm -rf $D </dev/null
rm -rf $D
EOF
```

Проверка: три последние строки — `=== Alpine 3.24.…`, `=== Caddy v2.11.9, модуль
dns.providers.cloudflare v0.2.4` (или новее), `ГОТОВО: Caddy установлен`.

**4. Токен.** Создать (или взять прежний) — «Токен Cloudflare», затем:

```
ssh -t pve 'pct exec 124 -- /usr/local/bin/set-cloudflare-token'
```

Проверка: `ГОТОВО: токен принят Cloudflare …`; отказы — там же, в «Токен Cloudflare».

**5. Запуск и сертификат.** Включает службу в автозапуск, запускает и ждёт сертификат (до трёх
минут, обычно меньше одной); затем показывает сертификат и ответы по именам:

```
ssh pve 'pct exec 124 -- sh -c "rc-update add caddy default && rc-service caddy start"'
for i in $(seq 36); do curl --noproxy '*' -s -m 5 -o /dev/null https://pve.home.xionix.xyz/ && break; sleep 5; done
echo | openssl s_client -connect 10.77.10.24:443 -servername pve.home.xionix.xyz 2>/dev/null | openssl x509 -noout -issuer -dates -ext subjectAltName
for n in pve unifi router-ui switch-main-ui ha; do curl --noproxy '*' -s -m 10 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
curl --noproxy '*' -s -m 5 -o /dev/null -w 'http %{http_code} -> %{redirect_url}\n' http://pve.home.xionix.xyz/
```

Проверка:

- служба: `Starting Caddy ... [ ok ]`;
- сертификат: `issuer` — Let's Encrypt, `notAfter` — в будущем (до 90 дней),
  в `subjectAltName` — `DNS:*.home.xionix.xyz`;
- у всех пяти имён `200`;
- `http 308 -> https://pve.home.xionix.xyz/`.

Версию Caddy и срок сертификата записать в `inventory.yaml` (`services.reverse-proxy.software`
и `certificate_now`). Записи DNS пересборка не трогает; `scripts/dns.py check` — `Всё сходится`.

Если не так:

- **«СТОП: номер 124 занят»** — остался прежний контейнер: команда удаления из пункта 1.
- **«СТОП: нет шаблона»** —
  `ssh pve 'pveam update && pveam download local alpine-3.24-default_20261105_amd64.tar.xz'`
  и повторить блок. Такого имени в списке уже нет (`ssh pve 'pveam available --section system
  | grep alpine'`) — скачать свежий шаблон Alpine и вписать его имя в `TPL=`; на другой версии
  Alpine `install.sh` не запускался (не проверено). Новое имя — в `inventory.yaml`
  (`devices.ninkear-m7.storage`).
- **Адреса у `eth0` нет или он из 10.77.10.1xx** — подождать минуту и повторить две последние
  строки блока. Не помогло — сверить аренду (пункт 1) с MAC в `ssh pve 'pct config 124'`,
  затем `ssh pve 'pct reboot 124'`.
- **«СТОП: сборка Caddy не скачалась»** — сервер сборок Caddy бывает занят: повторить блок
  пункта 3 через несколько минут (он безопасен для повтора).
- **Цикл дошёл до конца, сертификата нет** (у `openssl` пусто, коды `000`) или **служба не
  стартовала** (`[ !! ]`). Службу не перезапускать: у Let's Encrypt пять неудачных проверок
  в час, Caddy повторяет сам. Причина — в журнале:
  `ssh pve 'pct exec 124 -- sh -c "rc-service caddy status; cat /var/log/caddy/startup.log; tail -n 40 /var/log/caddy/caddy.log"' | grep -v "API token"`
  (строки с `API token` убраны: в такой строке Caddy может напечатать сам токен —
  не проверено).
- **Сертификат есть, а у одного из имён `502`** — «Если не так» выше.
