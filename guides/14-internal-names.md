# Этап 14. Внутренние имена

Написан 2026-12-15 под RouterOS 7.25.3. Перед написанием я снял состояние под `claude` и с ПК:

- **Зона.** `xionix.xyz` обслуживают `connie.ns.cloudflare.com` и `earl.ns.cloudflare.com`.
  Ни `home.xionix.xyz` с поддоменами, ни `vpn-home.xionix.xyz`, ни wildcard верхнего уровня
  в ней нет — серверы зоны отвечают `NXDOMAIN`. Отрицательный ответ кэшируется 30 минут.
- **Роутер.** Статических записей DNS нет, в кэше имён `xionix` нет, upstream — 1.1.1.1
  и 9.9.9.9, запросы из MAIN и IOT принимаются.
- **Серые адреса в ответах** проходят без фильтрации через 1.1.1.1, 9.9.9.9, 8.8.8.8 и роутер
  (проверено на имени `10-77-10-24.nip.io`).
- **ПК.** В профиле NetworkManager вручную заданы 8.8.8.8 и 1.1.1.1, роутер — третьим.
- **Журнал WAN** (проверка, оставшаяся от этапа 13): с 16:20 до 16:40 обрывов нет — ни
  `ether8 link down`, ни повторной выдачи адреса. Сутки ещё не прошли, чекбокс остаётся
  открытым.

Сверено с документацией:

- **MikroTik, manual.mikrotik.com** (7.25): `network-management/dns` и `cli-reference/ip/dns/static`
  — `add name= address= ttl=`, `/ip/dns/cache/flush`; для имени со статической записью `A`
  запросы других типов уходят в upstream; пересекающиеся записи (`match-subdomain` и имя
  ниже) не упорядочены.
- **Cloudflare, developers.cloudflare.com**: «Import and export records» (редакция 2026-04-16)
  — импорт файла зоны, галочка **Proxy imported DNS records**; «Wildcard DNS records» —
  wildcard многоуровневый, точная запись сильнее; «Record attributes» — комментарии есть на
  Free, теги — нет.

Что взято не из документации — помечено «(не проверено)» и собрано в конце.

**Применён 2026-12-15.** По ходу применения гайд правился: до применения имена переименованы
по роли; после шага 3а появился `scripts/dns.py` — проверки шагов 2 и 4 переведены на него,
добавлены шаги 4а (токен) и 4б (все домашние имена — и на роутер). Блоки шагов 1 и 3а — то,
как записи были созданы в первый раз; дальше их ведёт скрипт (`runbooks/dns.md`). Что
выяснилось — раздел «Итог применения» в конце.

Адреса и имена — из `inventory.yaml` (`dns.records`). Здесь они повторены, чтобы гайд читался
без репозитория.

## Цель

- Имена `router`, `switch-main`, `server`, `pc`, `proxy-nord`, `iot-hub`, `iot-mqtt` в зоне
  `home.xionix.xyz` резолвятся в адреса устройств, любое другое имя зоны — в адрес reverse
  proxy, `vpn-home.xionix.xyz` — в белый IP.
- Все эти имена и веб-имена (`ha`, `pve`, `unifi`, `router-ui`, `switch-main-ui`) роутер
  отдаёт сам, из статических записей, — они резолвятся и без интернета.

## Допущения

- **Имена — по роли** (решение владельца 2026-12-15, правило — `docs/design.md`, «DNS»):
  `router` — rb5009, `switch-main` — crs310, `server` — сервер Proxmox, `proxy-nord` —
  wireproxy, `iot-hub` — SLZB-MR5U, `iot-mqtt` — брокер MQTT. Короткие имена `ssh`
  (`ssh rb5009`), имена устройств в RouterOS и идентификаторы в `inventory.yaml` не меняются.
- **Записи в Cloudflare создаются импортом файла** — одно действие вместо девяти. Запасной
  путь — руками по таблице (1б).
- **TTL статических записей на роутере — 5 минут**, как у Cloudflare при TTL Auto (по
  умолчанию RouterOS даёт сутки): смена адреса не застревает в кэшах клиентов.
- **Адреса `ha`, `proxy-nord`, `iot-hub`, `iot-mqtt` и reverse proxy пока никто не занимает**
  (этапы 16–21): имена резолвятся, но не отвечают — так и должно быть.
- **DNS на ПК — только роутер** (шаг 6): вручную заданные 8.8.8.8 и 1.1.1.1 убираются, по
  дизайну резолвер MAIN — роутер. Задали их намеренно — шаг пропустите, этапу это не мешает.
- **Интернет для проверки «без интернета» не отключается.** Проверяется то, что требует план:
  записи на роутере есть и отвечает ими он сам.
- **Полные бэкапы не снимаются**: на роутер добавляются только записи DNS, свитч не меняется.
- **Побочный эффект wildcard — ожидаемый.** В аренде DHCP домен поиска — та же зона, поэтому
  несуществующее имя (опечатка, `no-such-host`) получает адрес reverse proxy вместо «не
  найдено». Дизайн это не запрещает; при закрытии запишу в «Ограничения и риски».
- **Без интернета запрос `AAAA` для имени со статической записью роутер держит 10 секунд и отвечает
  `SERVFAIL`** (по документации: статическая запись закрывает только свой тип). Запись `A`
  отдаётся сразу; как на задержку `AAAA` реагируют клиенты — (не проверено). Тоже уйдёт
  в «Ограничения и риски».

## До начала

- Этап 13 закрыт; с ПК работают `ssh rb5009` и `scripts/ros.sh`.
- Вход в Cloudflare с правом править DNS зоны `xionix.xyz`.
- Макбук с Ethernet-адаптером и патч-корд до роутера — для шага 5.
- **До шага 2 не спрашивайте новые имена** (`dig`, `ping`, браузер): отказ запомнится
  резолверами на полчаса, и проверки будут врать.

## Шаги

Терминал на ПК в `~/work/dmkulazhenko/homenet`.

### 1. Записи в Cloudflare

Файл для импорта:

```
cat > /tmp/homenet-stage14.zone <<'EOF'
*.home.xionix.xyz.           1 IN A 10.77.10.24 ; homenet: web UIs via reverse proxy
iot-mqtt.home.xionix.xyz.    1 IN A 10.77.20.10 ; homenet: MQTT broker
router.home.xionix.xyz.      1 IN A 10.77.10.1 ; homenet: router RB5009
switch-main.home.xionix.xyz. 1 IN A 10.77.10.2 ; homenet: switch CRS310
server.home.xionix.xyz.      1 IN A 10.77.10.20 ; homenet: Proxmox host
proxy-nord.home.xionix.xyz.  1 IN A 10.77.10.23 ; homenet: wireproxy
pc.home.xionix.xyz.          1 IN A 10.77.10.50 ; homenet: main PC
iot-hub.home.xionix.xyz.     1 IN A 10.77.20.11 ; homenet: SLZB-MR5U
vpn-home.xionix.xyz.         1 IN A 217.21.60.238 ; homenet: WireGuard endpoint
EOF
```

В браузере: `https://dash.cloudflare.com/` → `xionix.xyz` → **DNS** → **Records** →
**Import and Export** → в **Import DNS records** выберите `/tmp/homenet-stage14.zone`,
**снимите галочку «Proxy imported DNS records»**, подтвердите импорт.

Проверка — в таблице записей (поиск по `homenet`): девять записей типа `A`, у каждой
**Proxy status — DNS only** (серое облако), TTL — Auto.

- **1а.** Девять записей, все DNS only — шаг 2.
- **У записи оранжевое облако (Proxied)** — Edit → выключите Proxy status → Save. У всех
  девяти должно быть серое.
- **1б.** Импорт не принял файл (ошибка разбора, нет кнопки) — создайте руками, **Add record**,
  для каждой: Type `A`, Proxy status — выключен, TTL — Auto:

  | Name | IPv4 address |
  |---|---|
  | `*.home` | 10.77.10.24 |
  | `iot-mqtt.home` | 10.77.20.10 |
  | `router.home` | 10.77.10.1 |
  | `switch-main.home` | 10.77.10.2 |
  | `server.home` | 10.77.10.20 |
  | `proxy-nord.home` | 10.77.10.23 |
  | `pc.home` | 10.77.10.50 |
  | `iot-hub.home` | 10.77.20.11 |
  | `vpn-home` | 217.21.60.238 |

- **1в.** Cloudflare отказывается сохранять запись с адресом 10.77.x.x и руками, с выключенным
  Proxy status (ошибка про private, reserved или invalid IP) (не проверено) — запасной вариант
  дизайна, split DNS: создайте только `vpn-home`, запишите текст ошибки, шаг 2 пропустите,
  вместо 3а выполните **3б**.

### 2. Ответы серверов зоны

```
scripts/dns.py check
```

Проверка — первые два блока, серверы зоны: у обоих по девять строк `ok`. Эти серверы ничего
не кэшируют: если запись только что создана и вышел `FAIL` — повторите через минуту. До шага 3а
в начале вывода будет «добавить» для `ha` и `iot-mqtt` — это и есть шаг 3а.

`FAIL` у одной записи с «пришло» другим адресом — опечатка в таблице Cloudflare, исправьте
запись. Адрес вида 104.x или 172.67.x — запись осталась Proxied, см. шаг 1.

### 3а. Статические записи на роутере

```
ssh rb5009 '/ip/dns/static/remove [find name="ha.home.xionix.xyz"]; /ip/dns/static/remove [find name="iot-mqtt.home.xionix.xyz"]; /ip/dns/static/add name=ha.home.xionix.xyz address=10.77.10.24 ttl=5m comment="ha: reverse-proxy"; /ip/dns/static/add name=iot-mqtt.home.xionix.xyz address=10.77.20.10 ttl=5m comment="iot-mqtt: home-assistant in IOT"; /ip/dns/cache/flush; /ip/dns/static/print'
```

Проверка: в выводе две записи типа `A` — `ha.home.xionix.xyz` → 10.77.10.24
и `iot-mqtt.home.xionix.xyz` → 10.77.20.10, TTL `5m`. Блок можно выполнять повторно.

### 3б. Только после 1в: все имена на роутере

`ssh rb5009`, вставьте блок целиком, затем `/quit`:

```
/ip/dns/static/remove [find name~"home.xionix.xyz"]
/ip/dns/static/add name=ha.home.xionix.xyz address=10.77.10.24 ttl=5m comment="ha: reverse-proxy"
/ip/dns/static/add name=pve.home.xionix.xyz address=10.77.10.24 ttl=5m comment="pve: reverse-proxy"
/ip/dns/static/add name=unifi.home.xionix.xyz address=10.77.10.24 ttl=5m comment="unifi: reverse-proxy"
/ip/dns/static/add name=router-ui.home.xionix.xyz address=10.77.10.24 ttl=5m comment="router-ui: reverse-proxy"
/ip/dns/static/add name=switch-main-ui.home.xionix.xyz address=10.77.10.24 ttl=5m comment="switch-main-ui: reverse-proxy"
/ip/dns/static/add name=iot-mqtt.home.xionix.xyz address=10.77.20.10 ttl=5m comment="iot-mqtt: home-assistant in IOT"
/ip/dns/static/add name=router.home.xionix.xyz address=10.77.10.1 ttl=5m comment=rb5009
/ip/dns/static/add name=switch-main.home.xionix.xyz address=10.77.10.2 ttl=5m comment=crs310
/ip/dns/static/add name=server.home.xionix.xyz address=10.77.10.20 ttl=5m comment=ninkear-m7
/ip/dns/static/add name=proxy-nord.home.xionix.xyz address=10.77.10.23 ttl=5m comment=wireproxy
/ip/dns/static/add name=pc.home.xionix.xyz address=10.77.10.50 ttl=5m comment=pc
/ip/dns/static/add name=iot-hub.home.xionix.xyz address=10.77.20.11 ttl=5m comment=slzb-mr5u
/ip/dns/cache/flush
/ip/dns/static/print
```

Проверка: двенадцать записей. Wildcard здесь нет: запись «на всю зону» и записи имён ниже неё
RouterOS не упорядочивает, поэтому веб-имена перечислены по одному. `scripts/dns.py` после
этого покажет расхождения, а `apply` стёр бы блок — **не запускайте его** и шаги 4 и 4а
пропустите: напишите мне, что применён 3б, я перепишу `dns.records` под split DNS. Проверка
до тех пор — `dig +short router.home.xionix.xyz @10.77.10.1` → 10.77.10.1
и `dig +short vpn-home.xionix.xyz @1.1.1.1` → 217.21.60.238.

### 4. Проверка имён

```
scripts/dns.py check
dig +noall +comments AAAA ha.home.xionix.xyz @10.77.10.1 | grep -o 'status: [A-Z]*'
getent hosts router no-such-host-zz
```

Проверка:

- `dns.py check`: пять блоков — два сервера зоны, 1.1.1.1 и 9.9.9.9 (по девять строк `ok`)
  и роутер (четырнадцать: к девяти добавляются веб-имена). До шага 4б в начале вывода — десять
  строк «добавить» и в конце `Расхождений: 10`; после него — `Роутер rb5009, /ip/dns/static:
  расхождений нет` и `Всё сходится.`
- `status: NOERROR` — запрос `AAAA` для имени со статической записью роутер пересылает
  и возвращает пустой ответ.
- `getent`: `10.77.10.1 router.home.xionix.xyz` — короткое имя работает через домен поиска;
  `10.77.10.24 no-such-host-zz.home.xionix.xyz` — тот самый побочный эффект wildcard.

Если не так:

- **`FAIL` только у 1.1.1.1 или 9.9.9.9, «пришло ничего»**, а серверы зоны отвечают — имя
  спросили до создания записи, отказ в кэше. Пройдёт само за полчаса; этап это не держит,
  повторите команду перед закрытием.
- **`FAIL` у роутера, а у остальных `ok`** — `ssh rb5009 /ip/dns/cache/flush` и повторить.
- **`FAIL` у `ha` на роутере** — шаг 3а не выполнен или записан с опечаткой.

### 4а. Токен Cloudflare и `scripts/dns.py plan`

Дальше записи ведёт скрипт; ему нужен токен. В браузере:
`https://dash.cloudflare.com/profile/api-tokens` → **Create Token** → шаблон **Edit zone DNS**
→ **Zone Resources**: Include → Specific zone → `xionix.xyz` → **Client IP Address
Filtering**: Is in → `217.21.60.238` → **Continue to summary** → **Create Token**. Токен
показывается один раз.

ПК — первая команда ждёт ввода: вставьте токен, Enter, `Ctrl+D`:

```
(umask 077; cat > secrets/cloudflare-dns-token)
scripts/dns.py plan
```

Проверка: у роутера — десять строк `+ добавить` (это шаг 4б), `Cloudflare, зона xionix.xyz:
расхождений нет`, в конце `Изменений: 10`. Скрипт ничего не изменил — `plan` только читает.

- **4а-1.** Так и есть — шаг 4б.
- **4а-2.** `plan` показывает изменения в Cloudflare (`+`, `~`, `-`) — в шаге 4б добавьте
  `--only router` и пришлите мне вывод `plan`: по ответам серверов зоны записи верны, значит,
  скрипт видит в них что-то, чего я не ждал (например, TTL не Auto). Этап это не держит.
- **4а-3.** `Cloudflare отказал (401 или 403)` — токен вставлен не целиком, выдан не на ту
  зону либо в фильтре не тот адрес: `curl --noproxy '*' https://api.ipify.org` должен
  показать 217.21.60.238. Пересоздайте токен и повторите.
- **4а-4.** Строка `! чужая запись …` — в `home.xionix.xyz` есть запись, созданная не
  импортом из шага 1. Не мешает; скажите мне, что это.

### 4б. Все домашние имена — на роутер

```
scripts/dns.py apply
scripts/dns.py check
```

`apply` показывает десять строк `+ добавить` — шесть имён устройств (`router`, `switch-main`,
`server`, `proxy-nord`, `pc`, `iot-hub`) и четыре веб-имени (`pve`, `unifi`, `router-ui`,
`switch-main-ui`) — и спрашивает `Применить? [y/N]`: ответьте `y`.

Проверка: после `apply` — `Сверка после применения:` с `расхождений нет` у обеих сторон
и `Готово.`; `check` заканчивается строкой `Всё сходится.`

- **`apply` показывает что-то кроме этих десяти строк** — ответьте `n` и пришлите мне вывод.
- **Токена нет или шаг 4а не прошёл** — `scripts/dns.py apply --only router`: роутеру токен
  не нужен.
- **`Остались расхождения`** — пришлите вывод; на роутере могло примениться не всё, повторный
  `apply` доделает остальное.

### 5. Макбук в IOT: имя брокера и проверка, оставшаяся от этапа 13

Макбук, **Wi-Fi выключен**, кабель — в **`rb5009/ether6`**. Макбук:

```
ifconfig | grep 'inet 10.77'
dig +short iot-mqtt.home.xionix.xyz @10.77.20.1
curl -m 5 -s -o /dev/null -w '%{http_code}\n' https://example.com
```

Адрес — 10.77.20.200–249; `dig` — `10.77.20.10`; `curl` — `000`: в IOT интернета нет.

ПК:

```
ssh rb5009 '/ip/firewall/address-list/add list=iot-internet timeout=2m comment="test: stage 14" address=[/ip/dhcp-server/lease/get [find server=iot mac-address=00:E0:4C:68:00:9D] address]; /ip/firewall/address-list/print'
```

В списке — адрес макбука с флагом `D` и обратным отсчётом. Макбук, сразу: тот же `curl` →
`200`. Через две минуты запись исчезнет сама; макбук: `curl` → `000`. Выньте кабель макбука,
включите Wi-Fi.

- **5а.** Всё так — дальше.
- **5б.** Команда на ПК ответила `no such item` — у макбука нет аренды в IOT: проверьте, что
  кабель в `ether6`, а Wi-Fi выключен, и повторите.
- **5в.** `dig` или `curl` не тот, что ожидался, — запишите, что и когда вышло, идите дальше,
  напишите мне при закрытии.

### 6. DNS на ПК — роутер

```
nmcli connection modify "Wired connection 1" ipv4.dns "" && nmcli device reapply enp4s0; sleep 2; cat /etc/resolv.conf; getent hosts ha.home.xionix.xyz
```

Проверка: в `resolv.conf` — `search home.xionix.xyz` и единственный `nameserver 10.77.10.1`;
`getent` — `10.77.10.24`.

Если в `resolv.conf` остались 8.8.8.8 и 1.1.1.1 (не проверено, применяет ли `reapply` смену
DNS) — `nmcli connection up "Wired connection 1"`: сеть на ПК моргнёт на пару секунд.

### 7. Выгрузка

```
scripts/snapshot.sh && git status --short && git diff devices/
```

Проверка: изменён только `devices/rb5009/export.rsc` — новый раздел `/ip dns static`
с двенадцатью строками `add` (без шага 4б — с двумя).

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 14.

| Проверка | Где |
|---|---|
| Каждое имя из `dns.records` резолвится из MAIN в свой адрес; произвольное имя зоны — в адрес reverse proxy | шаг 4, блок роутера в `dns.py check` |
| Те же ответы даёт сторонний резолвер | шаг 4, блоки 1.1.1.1 и 9.9.9.9; шаг 2 |
| Записи — только DNS, без проксирования; `vpn-home` указывает на белый IP | шаг 1 (серое облако), шаги 2 и 4: адреса в ответах свои, а не Cloudflare |
| Имена с `where: router` роутер отдаёт из статических записей; имя брокера MQTT резолвится из IOT | шаги 3а и 4б, шаг 5 |
| Этап 13: в IOT адрес из динамического пула — без интернета, из `iot-internet` — с интернетом | шаг 5 |

## Откат

Сеть этапом не меняется; убирается только добавленное.

```
ssh rb5009 '/ip/dns/static/remove [find name~"home.xionix.xyz"]; /ip/dns/cache/flush; /ip/dns/static/print'
nmcli connection modify "Wired connection 1" ipv4.dns "8.8.8.8 1.1.1.1" && nmcli device reapply enp4s0
```

В Cloudflare: DNS → Records, поиск по `homenet` — удалить девять записей; токен из шага 4а —
удалить на странице API Tokens, файл `secrets/cloudflare-dns-token` — стереть.

## Итог применения (2026-12-15)

Владелец прошёл гайд по основным веткам: 1а, 4а-1, 5а; шаги 3б и запасные пути не
понадобились. Что снято Claude под `claude` и с ПК при закрытии (17:58):

- **Выгрузка.** `devices/rb5009/export.rsc` — новый раздел `/ip dns static`, двенадцать строк:
  `ha` и `iot-mqtt` из шага 3а (17:25) и десять из шага 4б (17:50, комментарий
  `inventory.yaml dns.records`). Свитч и сервер без изменений.
- **Имена.** `scripts/dns.py check` — «Всё сходится»: у обоих серверов зоны, 1.1.1.1 и 9.9.9.9
  по девять верных ответов, у роутера — четырнадцать. Адреса в ответах свои — записи не
  проксируются. `AAAA` для `ha` — `NOERROR`. На ПК `router` и `iot-hub` резолвятся коротким
  именем, `no-such-host-zz` — в 10.77.10.24.
- **Первый `apply`.** В журнале роутера десять записей добавлены под `admin` в 17:50:20–21;
  повторная сверка расхождений не нашла.
- **IOT** (и проверка, оставшаяся от этапа 13). Макбук в `ether6` в 17:54 получил 10.77.20.249
  из динамического пула, линк 100 Мбит/с; через минуту — вход `admin` (отметка `iot-internet`),
  по правилу «IOT to internet, iot-internet only» прошло 42 пакета, по правилу DNS, DHCP и NTP
  из IOT — 61; после проверки список `iot-internet` пуст.
- **ПК.** В `resolv.conf` — только 10.77.10.1 и домен поиска; в профиле NetworkManager своих
  DNS нет. Файл токена есть, права 600 (содержимое Claude не читал).
- **WAN.** С 16:20 до 17:58 обрывов нет.

Что выяснилось:

- Cloudflare принял и серые адреса, и запись со звёздочкой.
- В выгрузке роутер пишет у статической записи `type=A` явно, хотя в команде типа не было.
- `scripts/dns.py apply` шлёт команды роутеру пачками до 900 знаков; двенадцать записей — две
  пачки.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: серое облако
у девяти записей в панели Cloudflare, настройки токена (шаблон, зона, фильтр адреса), вывод
`scripts/dns.py plan` с токеном, вывод `dig` и `curl` на макбуке.

## Не проверено

- Закрыто применением: Cloudflare принял записи с серыми адресами и запись со звёздочкой —
  развилки 1в и 3б не понадобились.
- `scripts/dns.py` с настоящим токеном: чтение Cloudflare (`plan`, сверка в `apply`) прошло
  у владельца без ошибок, вывод не записан. Запись в Cloudflare (создать, исправить, удалить)
  проверена только на поддельном API — изменений там ещё не требовалось.
- Хватает ли шаблона **Edit zone DNS** для поиска зоны по имени — по справочнику API хватает
  (`GET /zones` принимает право DNS Write); подписи на странице создания токена — по
  документации.
- Подписи в окне импорта Cloudflare и TTL `1` в файле как «Auto» — по документации и по виду
  экспорта.
- Поведение без интернета на деле: документация говорит, что запись `A` роутер отдаёт сам,
  а `AAAA` для того же имени — `SERVFAIL` через `query-total-timeout` (10 секунд). Интернет
  для проверки не отключался.
- Меняет ли `nmcli device reapply` список DNS без переподключения (шаг 6).
