# Этап 16. Reverse proxy и сертификат

Написан 2026-12-16 под Proxmox VE 9.3.1, Alpine 3.24, Caddy 2.11.9 и модуль
`caddy-dns/cloudflare` 0.2.4. Применён владельцем в тот же день, этап закрыт 2026-12-16 —
что вышло, записано в «Итог применения». Состояние, снятое под `claude` и с ПК в 11:07:

- **Сервер.** Контейнеров нет, VM 100 и 122; свободно 8,7 ГБ памяти; в `local` лежит шаблон
  `alpine-3.24-default_20261105_amd64.tar.xz`; номер 124 свободен.
- **Роутер.** Адрес 10.77.10.24 не занят, аренды для него нет. Правила firewall и
  `available-from` менять не нужно: прокси живёт в MAIN, откуда админки и так доступны.
- **Имена.** `scripts/dns.py check` — «Всё сходится»: `pve`, `unifi`, `router-ui`,
  `switch-main-ui` и `ha` резолвятся в 10.77.10.24 и у роутера, и снаружи.
- **С домашнего адреса напрямую открываются** `caddyserver.com`, `api.cloudflare.com`,
  `acme-v02.api.letsencrypt.org` и `dl-cdn.alpinelinux.org` — прокси в NordVPN этапу не нужен.
- **Проверка, оставшаяся от этапа 13:** `uptime` роутера 1 ч 29 мин, `link-downs=0` у
  `ether8` — суток нет, чекбокс этапа 13 остаётся открытым; сниму ещё раз при закрытии.

Сверено с документацией: caddyserver.com/docs (Caddyfile: `tls`, `reverse_proxy`, глобальные
опции, «Wildcard certificates», команды `run`, `validate`, `reload`), README модуля
`caddy-dns/cloudflare`, pve.proxmox.com `pct(1)` версии 9.3.1, служба из пакета `caddy`
Alpine 3.24, developers.cloudflare.com (создание и ограничение токена).

Проверено на ПК той же сборкой Caddy, что встанет в контейнер:

- `services/reverse-proxy/Caddyfile` проходит `caddy validate`; в итоговой конфигурации один
  сертификат `*.home.xionix.xyz`, один издатель — Let's Encrypt, проверка DNS-01 через
  Cloudflare;
- через тестовый экземпляр Caddy на ПК ответили все четыре бэкенда (код 200): Proxmox, UniFi,
  WebFig роутера и свитча; неизвестное имя — 404;
- `install.sh`, служба (`start`, `reload`, `restart`, `stop`), `set-cloudflare-token`
  и `apply-caddyfile` прогнаны в Alpine 3.24 в Docker; запрос к Cloudflare — на поддельном API.

Первый настоящий выпуск сертификата — шаг 4. Что не удалось проверить — «(не проверено)»
и раздел в конце.

Адреса и имена — из `inventory.yaml`. Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- `https://pve.home.xionix.xyz/`, `https://unifi.home.xionix.xyz/`,
  `https://router-ui.home.xionix.xyz/` и `https://switch-main-ui.home.xionix.xyz/` открываются
  без предупреждений браузера — дома и через VPN.
- Сертификат `*.home.xionix.xyz` от Let's Encrypt получает и продлевает сам прокси.
- Home Assistant (`ha`) появится на этапе 17; до него это имя отвечает 404.

## Допущения

- **Контейнер:** номер 124 (100 + последний октет), имя `reverse-proxy`, Alpine 3.24 из
  шаблона, непривилегированный, 1 ядро, 256 МБ памяти, диск 2 ГБ на `local-lvm`, автозапуск.
  Интерфейс — `vmbr0` без тега (MAIN), MAC `BC:24:11:77:10:24` задан вручную, аренда на
  роутере — с комментарием `reverse-proxy`. Часовой пояс — `Europe/Minsk`.
- **SSH в контейнере нет.** Вход — с сервера: `ssh -t pve 'pct enter 124'`. Claude в контейнер
  не входит и проверяет прокси снаружи, как контроллер UniFi.
- **Caddy — официальная сборка с caddyserver.com с модулем Cloudflare**, лежит
  в `/usr/local/bin`. Пакет `caddy` из Alpine не годится: он без модуля, и его обновление
  затирало бы сборку. Сам Caddy не обновляется — порядок в `runbooks/reverse-proxy.md`.
- **Служба работает под пользователем `caddy`**, порты 80 и 443 — через capability, как
  в пакете Alpine.
- **Издатель — только Let's Encrypt**, без запасного ZeroSSL и без адреса почты. Запись для
  DNS-01 Caddy проверяет через 1.1.1.1 и 9.9.9.9. HTTP/3 выключен — только TCP 443 и 80.
- **До бэкендов — HTTPS без проверки сертификата** (заметки к этапу в `docs/plan.md`):
  сертификаты у них самоподписанные. Роутер и свитч видят запросы с адреса прокси — он
  в MAIN, `available-from` не меняется.
- **Имя без правила в прокси отвечает 404** с текстом «Нет такого веб-имени».
- **Токен Cloudflare живёт только в контейнере** — `/etc/caddy/cloudflare.env`, читают root
  и `caddy`. На ПК и в git его нет, в разговор он не попадает. Потеряется — создаётся новый.
  Имя токена — `homenet-reverse-proxy`.
- **«Стартует вместе с хостом» проверяется перезагрузкой сервера** (шаг 7), как на этапе 10:
  на несколько минут пропадут контроллер UniFi и тестовая VM; Wi-Fi и интернет не затронуты.
- **Полные бэкапы роутера и свитча не снимаются:** на роутер добавляется одна аренда, свитч
  не меняется.

## До начала

- Этап 15 закрыт; с ПК работают `ssh pve` и `ssh rb5009`.
- Вход в панель Cloudflare (шаг 3).
- Телефон с Wi-Fi (шаг 6).
- Времени — около получаса. Команды — в терминале основного ПК, блоки вставляются целиком.

## Шаги

### 1. Аренда и контейнер

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 '/ip/dhcp-server/lease/add server=main mac-address=BC:24:11:77:10:24 address=10.77.10.24 comment=reverse-proxy; /ip/dhcp-server/lease/print where comment=reverse-proxy'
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

Что это делает: закрепляет аренду, создаёт из шаблона контейнер 124 и запускает его.

Проверка: у `eth0` адрес 10.77.10.24/24, `ГОТОВО: контейнер 124 запущен`; `ping` проходит;
в арендах одна строка без флага `D`, статус `bound`, имя `reverse-proxy`.

- **«СТОП: нет шаблона»** — скачайте его и повторите блок без строки с арендой:
  `ssh pve 'pveam update && pveam download local alpine-3.24-default_20261105_amd64.tar.xz'`.
  Имя другое (`pveam available --section system | grep alpine`) — пришлите мне.
- **Адреса нет или он из 10.77.10.1xx** — подождите минуту и повторите две последние строки;
  не помогло — пришлите мне их вывод и `ssh pve 'pct config 124'`.

### 2. Caddy в контейнере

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
EOF
```

Что это делает: копирует файлы сервиса в контейнер и запускает `install.sh` — пакеты Alpine,
пользователь `caddy`, сборка Caddy (52 МБ с caddyserver.com), служба и конфиг. Службу не
запускает.

Проверка: три последние строки — `=== Alpine 3.24.…`, `=== Caddy v2.11.9, модуль
dns.providers.cloudflare v0.2.4` (или новее), `ГОТОВО: Caddy установлен`.

**«СТОП: сборка Caddy не скачалась»** — сервер сборок Caddy бывает занят: повторите блок
через несколько минут (он безопасен для повтора). Другая ошибка — пришлите мне вывод.

### 3. Токен Cloudflare

Руками, в браузере: `https://dash.cloudflare.com/profile/api-tokens` → **Create Token** →
шаблон **Edit zone DNS**, как на этапе 14, и одно отличие — второе право:

- имя токена — `homenet-reverse-proxy`;
- права: **Zone → DNS → Edit** (уже стоит в шаблоне) и добавить **Zone → Zone → Read**;
- **Zone Resources**: Include → Specific zone → `xionix.xyz`;
- **Client IP Address Filtering**: Is in (или Allow) → `217.21.60.238`;
- срок действия не задавать;
- **Continue to summary** → **Create Token**. Токен показывается один раз — скопируйте.

Подписи — по документации Cloudflare, страница могла измениться (не проверено); важен смысл:
правка DNS и чтение зоны, только `xionix.xyz`, только с адреса 217.21.60.238.

```
ssh -t pve 'pct exec 124 -- /usr/local/bin/set-cloudflare-token'
```

Руками: команда спросит токен — вставьте и нажмите Enter (ввод не отображается). Сохранять
токен где-либо ещё не нужно.

Проверка: `ГОТОВО: токен принят Cloudflare (зона xionix.xyz видна, записи читаются) и записан
в /etc/caddy/cloudflare.env`.

- 3а. Так и есть — дальше.
- 3б. **`токен не принят`** — в ответе Cloudflare видна причина. Вставлен не целиком —
  повторите команду. Фильтр адреса — `curl --noproxy '*' https://api.ipify.org` должен показать
  217.21.60.238; иначе поправьте фильтр в панели и повторите.
- 3в. **`токен не видит зону`** или **`не читает записи`** — в панели у токена нет права
  Zone → Zone → Read или Zone → DNS → Edit либо выбрана не та зона: поправьте (Edit у токена)
  и повторите команду.
- 3г. **Вставленный токен виден на экране** — не страшно, но очистите терминал (`clear`).

### 4. Запуск и сертификат

```
ssh pve 'pct exec 124 -- sh -c "rc-update add caddy default && rc-service caddy start"'
for i in $(seq 36); do curl --noproxy '*' -s -m 5 -o /dev/null https://pve.home.xionix.xyz/ && break; sleep 5; done
echo | openssl s_client -connect 10.77.10.24:443 -servername pve.home.xionix.xyz 2>/dev/null | openssl x509 -noout -issuer -dates -ext subjectAltName
for n in pve unifi router-ui switch-main-ui ha; do curl --noproxy '*' -s -m 10 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
curl --noproxy '*' -s -m 5 -o /dev/null -w 'http %{http_code} -> %{redirect_url}\n' http://pve.home.xionix.xyz/
```

Что это делает: включает службу в автозапуск, запускает и ждёт сертификат (до трёх минут,
обычно меньше одной); затем показывает сертификат и ответы по именам.

Проверка:

- служба: `Starting Caddy ... [ ok ]`;
- сертификат: `issuer` — Let's Encrypt, `notAfter` — в будущем (до 90 дней),
  в `subjectAltName` — `DNS:*.home.xionix.xyz`;
- `pve 200`, `unifi 200`, `router-ui 200`, `switch-main-ui 200`, `ha 404`;
- `http 308 -> https://pve.home.xionix.xyz/`.

Развилки:

- 4а. Всё так — дальше.
- 4б. **Цикл дошёл до конца, сертификата нет** (у `openssl` пусто, коды `000`). Службу не
  перезапускайте — у Let's Encrypt пять неудачных проверок в час, Caddy повторяет сам.
  Пришлите мне:
  `ssh pve 'pct exec 124 -- sh -c "rc-service caddy status; cat /var/log/caddy/startup.log; tail -n 40 /var/log/caddy/caddy.log"' | grep -v "API token"`
- 4в. **Служба не стартовала** (`[ !! ]`) — та же команда, вывод мне.
- 4г. **Сертификат есть, а у одного из имён `502`** — бэкенд не ответил прокси. Проверьте его
  напрямую (`curl --noproxy '*' -sk -o /dev/null -w '%{http_code}\n' https://10.77.10.22:11443/`
  для UniFi) и пришлите мне оба кода.

### 5. Браузер: четыре админки

Руками, в браузере на ПК — на каждой войдите как обычно:

| Адрес | Что проверить |
|---|---|
| `https://pve.home.xionix.xyz/` | замок без предупреждений; после входа откройте консоль контейнера 124 (Console) — в ней приглашение |
| `https://unifi.home.xionix.xyz/` | замок; после входа видна точка `ap1` |
| `https://router-ui.home.xionix.xyz/` | замок; после входа — список интерфейсов |
| `https://switch-main-ui.home.xionix.xyz/` | замок; после входа — список интерфейсов |

- 5а. Всё открылось — дальше.
- 5б. **Страница не открывается совсем, а `curl` из шага 4 давал 200** — браузер ходит через
  прокси: добавьте `.home.xionix.xyz` в исключения прокси браузера.
- 5в. **Вход проходит, но что-то не работает** (консоль Proxmox пустая, UniFi крутит загрузку,
  WebFig выкидывает на вход) — запишите, где именно, и идите дальше: этап это не держит,
  разберу по вашему описанию.

### 6. Из IOT прокси недоступен

Руками, на телефоне: включите авиарежим и в нём Wi-Fi (чтобы телефон не ушёл в мобильную
сеть), подключитесь к `GS-IoT`, откройте `https://pve.home.xionix.xyz/`.

Проверка: страница не открывается (браузер ждёт и сдаётся). Верните телефон в `GS`
и выключите авиарежим.

Открылась — остановитесь и напишите мне: это расходится с матрицей firewall.

### 7. Остановленный контейнер и перезагрузка сервера

```
ssh pve 'pct stop 124'
for n in router switch-main; do curl --noproxy '*' -sk -m 5 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
curl --noproxy '*' -s -m 5 -o /dev/null -w "router-ui %{http_code}\n" https://router-ui.home.xionix.xyz/
ssh pve reboot
sleep 90
for i in $(seq 60); do [ "$(curl --noproxy '*' -s -m 5 -o /dev/null -w '%{http_code}' https://unifi.home.xionix.xyz/)" = 200 ] && break; sleep 10; done
ssh pve 'pct list; qm list'
for n in pve unifi router-ui switch-main-ui; do curl --noproxy '*' -s -m 10 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
ssh rb5009 '/ip/dhcp-server/lease/print where comment=reverse-proxy'
```

Что это делает: останавливает прокси и проверяет, что роутер и свитч открываются по именам
устройств; затем перезагружает сервер и ждёт (до 10 минут), пока контейнер и контроллер UniFi
поднимутся сами.

Проверка:

- при остановленном контейнере: `router 200`, `switch-main 200`, `router-ui 000`;
- после перезагрузки: контейнер 124 и обе VM — `running`; четыре имени — `200`; аренда
  10.77.10.24 без флага `D`, статус `bound`.

Цикл дошёл до конца, а `unifi` не `200` — посмотрите остальные три имени: если они `200`,
прокси поднялся, а контроллер ещё стартует — повторите последний `for` через пару минут. Если
не отвечает ни одно — пришлите мне `ssh pve 'pct list; pct config 124'` и вывод команды из 4б.

### 8. Уборка и выгрузка

```
ssh pve 'rm -rf /root/reverse-proxy; pct exec 124 -- rm -rf /root/reverse-proxy'
cd ~/work/dmkulazhenko/homenet
scripts/snapshot.sh
git status --short
```

Проверка: `rb5009: обновлён …`, `crs310: без изменений`, `ninkear-m7: обновлён …`;
в `git status` — `devices/rb5009/export.rsc`, `devices/ninkear-m7/etc/pve/lxc/124.conf`
и файлы, которые менял я (гайд, `services/reverse-proxy/`, `runbooks/reverse-proxy.md`,
`inventory.yaml`, `docs/plan.md`).

Напишите «закрываем этап» и одной строкой: какие были развилки (3а–3г, 4а–4г, 5а–5в) и что
увидели на шаге 6. Остальное я сниму сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 16.

| Проверка | Где |
|---|---|
| Контейнер получает закреплённый адрес и стартует вместе с хостом | шаг 1: аренда `bound`; шаг 7: после перезагрузки сервера |
| Выпущен wildcard-сертификат; Proxmox, UniFi, роутер и свитч открываются по именам без предупреждений; HTTP перенаправляется на HTTPS | шаг 4: `openssl`, коды, `308`; шаг 5: браузер |
| Из IOT прокси недоступен | шаг 6 |
| Токен ограничен зоной и белым IP; в `services/` лежит конфиг с плейсхолдером | шаг 3: настройки токена и ответ `set-cloudflare-token`; `services/reverse-proxy/Caddyfile` и `cloudflare.env.example` |
| При остановленном контейнере роутер и свитч открываются по именам устройств | шаг 7, первые три строки |

В diff ожидаются:

- `devices/rb5009/export.rsc` — одна новая строка в `/ip dhcp-server lease`: 10.77.10.24,
  `comment=reverse-proxy`, `mac-address=BC:24:11:77:10:24`, `server=main`;
- `devices/crs310/export.rsc` — без изменений;
- `devices/ninkear-m7/etc/pve/lxc/124.conf` — новый файл: конфиг контейнера, секретов в нём
  нет.

## Если что-то не так

- **Войти в контейнер:** `ssh -t pve 'pct enter 124'` (выход — `exit`).
- **Журнал Caddy:** `ssh pve 'pct exec 124 -- tail -n 40 /var/log/caddy/caddy.log'`; то, что
  Caddy написал до открытия журнала, — в `/var/log/caddy/startup.log`.
- **Остановить, запустить, перезапустить:** `ssh pve 'pct exec 124 -- rc-service caddy stop'`,
  `… start`, `… restart`.
- **До шага 3 что-то пошло не так с контейнером** — проще удалить и создать заново: первая
  строка раздела «Откат», затем блок шага 1 без строки с арендой.
- **Заменить токен:** команда шага 3, затем `ssh pve 'pct exec 124 -- rc-service caddy restart'`.

## Откат

Новый контейнер и одна аренда; существующее не менялось. Админки остаются доступны по адресам
и именам устройств, как до этапа.

```
ssh pve 'pct stop 124; pct destroy 124 --purge; rm -rf /root/reverse-proxy'
ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=reverse-proxy]'
```

Токен `homenet-reverse-proxy` — удалить на странице API Tokens в Cloudflare. Сертификат
отзывать не нужно: его ключ исчезает вместе с контейнером.

## Итог применения (2026-12-16)

Владелец прошёл гайд между 12:00 и 13:05 и закрыл этап словами «везде всё прошло гладко по
основным направлениям развилок»: ветки 3а, 4а и шаги 5–6 без отклонений, гайд по ходу не
правился. Что снято Claude под `claude` и с ПК в 13:07–13:09:

- **Шаг 1.** Контейнер 124 создан в 12:03, конфиг — как в команде (`124.conf` в выгрузке).
  Аренда 10.77.10.24 на роутере — `bound`, `host-name=reverse-proxy`.
- **Шаг 4.** Сертификат `*.home.xionix.xyz`: издатель — Let's Encrypt, промежуточный центр
  YE2, ключ ECDSA P-256, действует с 2026-12-16 по 2027-03-16. `pve`, `unifi`, `router-ui`,
  `switch-main-ui` — код 200 без `-k`; `ha` — 404 с текстом «Нет такого веб-имени»; HTTP —
  `308` на HTTPS. Служебной записи `_acme-challenge` в зоне после выпуска не осталось.
- **Шаг 7.** Сервер перезагружен в 13:03: `pve-guests` запустил VM 100, VM 122 и в 13:03:55 —
  контейнер 124; в 13:08 все четыре имени отвечали 200 без чьих-либо действий. `router`
  и `switch-main` (мимо прокси) — 200.
- **Шаг 8.** `scripts/snapshot.sh`: в diff — аренда на роутере и новый `124.conf`, свитч без
  изменений, как и ожидалось. `scripts/dns.py check` и `scripts/vpn.py check` — «Всё сходится».
- **Сверх гайда.** На 10.77.10.24 с ПК открыты только 80 и 443/tcp; 22 и 2019 (управление
  Caddy) закрыты. Ответы идут по HTTP/2, заголовка `alt-svc` (HTTP/3) нет. Запрос WebSocket
  к Proxmox через прокси доходит до бэкенда (401 без входа).

Что выяснилось:

- Служба под пользователем `caddy` с capability в непривилегированном контейнере Proxmox
  слушает 80 и 443 — правок `caddy.initd` не понадобилось.
- Let's Encrypt выдал сертификат на 90 дней с ключом ECDSA.
- Пользователь `claude` на сервере не может `pct exec` и не видит `/root`: изнутри контейнера
  Claude ничего не читает, только снаружи.

Приняты со слов владельца, вывод не записан: настройки токена в панели Cloudflare (зона,
фильтр адреса) и ответ `set-cloudflare-token`; работа четырёх админок в браузере после входа
(шаг 5); недоступность прокси из `GS-IoT` (шаг 6); коды при остановленном контейнере (шаг 7,
начало); уборка `/root/reverse-proxy` (шаг 8). Версии Alpine и Caddy в контейнере — по
`install.sh` (на ПК в тот же день та же сборка — 2.11.9), из контейнера не сняты.

Проверка, оставшаяся от этапа 13: в 13:07 `uptime` роутера 3 ч 32 мин, `link-downs=0` —
суток нет, переносится дальше (`docs/plan.md`, этап 13).

## Не проверено

- **Продление сертификата.** Caddy продлевает сам примерно за 30 дней до конца срока — первое
  продление ждать в середине февраля 2027; до тех пор не проверить. Как смотреть —
  `runbooks/reverse-proxy.md`, «Сертификат».
- **Снаружи прокси не сканировался:** порты 80 и 443 через прокси в NordVPN не проверяются,
  правила firewall на этапе не менялись.
- **Подписи на странице создания токена Cloudflare** — по документации; замечаний от
  владельца не было.
- **Скрытый ввод токена, работа админок после входа, IOT** — со слов владельца, см. «Итог
  применения».
