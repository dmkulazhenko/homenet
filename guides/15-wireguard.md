# Этап 15. WireGuard

Написан 2026-12-15 под RouterOS 7.25.3. В тот же день переписан по просьбе владельца: ключи
клиентов создаёт на ПК `scripts/vpn.py`, он же заводит клиентов на роутере и выдаёт профили
(`docs/decisions.md`). Шаги 1 и 2 к этому времени уже были применены и не менялись.
Применён владельцем 2026-12-15 и 2026-12-16, этап закрыт 2026-12-16 — что вышло, записано
в «Итог применения».

Состояние, снятое под `claude` и с ПК в 18:45:

- **Роутер.** Шаг 1 применён: интерфейс `wg-home` (порт 32123, MTU 1420, работает), адрес
  10.77.99.1/24, список `VPN`, девять правил `input` и десять `forward` в нужном порядке,
  `available-from` у `ssh`, `winbox`, `www-ssl` — 10.77.10.0/24 и 10.77.99.0/24. Клиентов
  (peers) на роутере нет. Публичный ключ роутера записан в `inventory.yaml`.
- **Свитч.** Шаг 2 применён: `available-from` — те же две подсети.
- **Имена.** `scripts/dns.py check` — «Всё сходится»; `vpn-home.xionix.xyz` → 217.21.60.238.
- **Журнал WAN** (проверка, оставшаяся от этапа 13): с 16:20 до 18:09 обрывов нет. Сутки не
  прошли — чекбокс этапа 13 остаётся открытым, этапу 15 это не мешает.
- **ПК.** Есть `wg`, `qrencode`, `nc`, `dig`; прокси в NordVPN на 127.0.0.1:25345 работает;
  `sshd` на ПК запущен.

Сверено с manual.mikrotik.com, страницы версии 7.25: `virtual-private-networks/wireguard`
(RoadWarrior: интерфейс, адрес, peer, правила `input`; ключ интерфейса создаётся сам),
`cli-reference/interface/wireguard` и `…/wireguard/peers` (`listen-port`, `public-key`,
`allowed-address`, `name`, `responder`).

`scripts/vpn.py`: чтение роутера (`check`) проверено на самом роутере; запись (`apply`, `add`,
`remove`) — только на поддельном роутере в копии репозитория. Первый настоящий `apply` — шаг 3.

Что взято не из документации — помечено «(не проверено)» и собрано в конце.

Адреса, порт и имена — из `inventory.yaml` (`services.wireguard-server`). Здесь они повторены,
чтобы гайд читался без репозитория.

## Цель

- С телефонов, планшета и макбука вне дома включается туннель — и домашняя сеть доступна как
  из MAIN: админки, сервер, устройства IOT, внутренние имена.
- Два туннеля на каждом клиенте: `home` — в дом идёт только 10.77.0.0/16; `home-full` — весь
  трафик, внешний адрес — домашний белый IP.
- Новый клиент добавляется одной командой на ПК, без Claude.

## Допущения

- **Адреса клиентов — по порядку вашего списка:** `xio-iph` — 10.77.99.11, `unh-iph` — .12,
  `xio-mbp` — .13, `xio-ipd` — .14.
- **Развилка «сам или через Claude» решена так:** список клиентов живёт в `inventory.yaml`
  (как имена DNS), но добавляете вы сами — `scripts/vpn.py add <имя> "<описание>"` вписывает
  строку в `inventory.yaml`, создаёт ключ и заводит клиента на роутере. Мне остаётся `check`.
- **Приватные ключи клиентов лежат на ПК** в `secrets/wireguard/` (вне git, права 600) —
  это и есть цена удобства. Профиль с ключом виден на экране QR-кодом; скрипт стирает его
  после Enter.
- **Имена:** интерфейс на роутере — `wg-home`, список интерфейсов — `VPN`, туннели на
  клиентах — `home` и `home-full`, одинаковые на всех устройствах.
- **Порт 32123/udp открыт только со стороны интернета** (список `WAN`). Из MAIN он доступен
  по общему правилу MAIN, из IOT — закрыт: по матрице IOT до роутера достаёт только за DNS,
  DHCP, NTP и ping.
- **У peer стоит `responder=yes`:** роутер только отвечает клиентам и сам соединение не
  начинает — так документация советует для сервера.
- **Без общего ключа (PSK) и без `PersistentKeepalive`.** Дизайн их не называет. Следствие:
  из дома до клиента VPN можно достучаться, только пока он сам недавно что-то слал.
- **Туннель `home-full` — `AllowedIPs = 0.0.0.0/0`**, как в `inventory.yaml`. Если мобильный
  оператор выдаёт телефону IPv6, он пойдёт мимо туннеля — развилка 5б (не проверено).
  Поэтому сначала проверяется один телефон, остальные устройства — после.
- **MTU не задаётся:** на роутере 1420 по умолчанию, на клиентах — что выберет приложение.
- **Публичные ключи роутера и клиентов попадут в выгрузку и в git** — это не секрет.
  Приватный ключ роутера в выгрузку без `show-sensitive` не попадает: под `claude` его не
  видно; шаг 8 проверяет это ещё раз.
- **«Устройство в IOT» для проверки — макбук в Wi-Fi `GS-IoT`** с однострочным веб-сервером:
  других устройств в IOT пока нет.
- **Сертификаты админок — самоподписанные:** предупреждение браузера на телефоне — норма
  (настоящий сертификат — этап 16).
- **«Снаружи» повторяется сканирование TCP с ПК через прокси.** UDP так не проверяется:
  порт WireGuard проверяет само подключение с телефона, остальное закрыто последним правилом
  `input` (по конфигурации, сканированием не проверено). Ping снаружи проверен на этапе 13,
  его правило не меняется.

## До начала

- Шаги 1 и 2 применены; бэкап `before-stage-15` на роутере есть (снят в 18:18).
- На всех четырёх устройствах — приложение **WireGuard** (App Store, автор — WireGuard
  Development Team). Телефон `xio-iph` — с мобильным интернетом.
- Терминал на ПК шириной не меньше 70 знаков: QR-код занимает 65 столбцов и около 35 строк.

## Шаги

Терминал на ПК в `~/work/dmkulazhenko/homenet`.

### 1. ⚠ RB5009: интерфейс, правила, доступ к админкам — сделано

Применён и проверен 2026-12-15; текст оставлен как запись того, что сделано.

Риск шага — потерять вход по SSH, если `available-from` не пропустит ПК. Первый терминал:
`ssh rb5009`, **`Ctrl+X`** (`[Safe Mode taken]`, в приглашении `<SAFE>`), затем блок:

```
/interface/wireguard/add name=wg-home listen-port=32123 comment="VPN: WireGuard server"
/ip/address/add address=10.77.99.1/24 interface=wg-home comment=VPN
/interface/list/add name=VPN comment="WireGuard clients"
/interface/list/member/add list=VPN interface=wg-home
/ip/firewall/filter/add chain=input action=accept protocol=udp dst-port=32123 in-interface-list=WAN place-before=[find comment="input: drop everything else"] comment="input: WireGuard from internet"
/ip/firewall/filter/add chain=input action=accept in-interface-list=VPN place-before=[find comment="input: drop everything else"] comment="input: VPN, everything"
/ip/firewall/filter/add chain=forward action=accept in-interface-list=VPN out-interface-list=WAN place-before=[find comment="forward: drop everything else"] comment="forward: VPN to internet"
/ip/firewall/filter/add chain=forward action=accept in-interface-list=VPN out-interface-list=MAIN place-before=[find comment="forward: drop everything else"] comment="forward: VPN to MAIN"
/ip/firewall/filter/add chain=forward action=accept in-interface-list=VPN out-interface-list=IOT place-before=[find comment="forward: drop everything else"] comment="forward: VPN to IOT"
/ip/firewall/filter/add chain=forward action=accept in-interface-list=MAIN out-interface-list=VPN place-before=[find comment="forward: drop everything else"] comment="forward: MAIN to VPN"
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=10.77.10.0/24,10.77.99.0/24
```

Что это делает: создаёт интерфейс WireGuard с адресом 10.77.99.1 (ключи роутер создаёт сам);
открывает порт 32123/udp со стороны интернета; даёт VPN те же права, что MAIN, — роутер,
интернет, MAIN, IOT — и MAIN доступ к VPN; пускает адреса VPN в SSH, WinBox и WebFig.
Правила «VPN → VPN» нет: клиенты друг друга не видят.

Проверка, **пока Safe Mode нажат**, — во втором терминале:

```
ssh rb5009 '/interface/print where name=wg-home; /ip/address/print where interface=wg-home; /ip/service/print proplist=name,available-from where !dynamic; /ip/firewall/filter/print'
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.1/
ping -c 3 1.1.1.1
```

- первая команда вошла — вход по SSH из MAIN работает;
- `wg-home` с флагом `R`, тип `wg`; адрес 10.77.99.1/24;
- у `ssh`, `winbox`, `www-ssl` в `AVAILABLE-FROM` — 10.77.10.0/24 и 10.77.99.0/24;
- `input` — девять правил: established, drop invalid, ping, MAIN, IOT DNS/DHCP/NTP, IOT DNS
  over TCP, **WireGuard from internet, VPN everything**, drop everything else;
- `forward` — десять: established, drop invalid, MAIN to internet, MAIN to IOT, IOT to
  internet, **VPN to internet, VPN to MAIN, VPN to IOT, MAIN to VPN**, drop everything else;
- `curl` — `200`; `ping` проходит.

Всё так — в первом терминале снова **`Ctrl+X`** (`[Safe Mode released]`), затем `/quit`.
Не `Ctrl+D` — он отменяет.

Если не так:

- **Новый вход не проходит или пропал интернет** — в первом терминале `Ctrl+D`: роутер
  отменит блок целиком. Если и первый терминал завис — подождите до 9 минут, роутер откатит
  сам; не откатил — WinBox по MAC (вкладка Neighbors) и блок из раздела «Откат».
- **Команда блока ответила ошибкой** — `Ctrl+D`, пришлите мне текст ошибки.
- **Новое правило стоит после `drop everything else`** — `Ctrl+D`, пришлите вывод
  `/ip/firewall/filter/print`.

Вывод `/interface/wireguard/print` под `admin` мне не присылайте и никуда не копируйте: в нём
приватный ключ роутера.

### 2. ⚠ CRS310: доступ к админкам из VPN — сделано

Применён и проверен 2026-12-15.

Первый терминал: `ssh crs310`, **`Ctrl+X`**, одна строка:

```
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=10.77.10.0/24,10.77.99.0/24
```

Проверка, **пока Safe Mode нажат**, — во втором терминале:

```
ssh crs310 '/ip/service/print proplist=name,available-from where !dynamic'
```

Команда вошла; у `ssh`, `winbox`, `www-ssl` — 10.77.10.0/24 и 10.77.99.0/24. Всё так —
**`Ctrl+X`** (`[Safe Mode released]`), `/quit`. Не вошла — `Ctrl+D` в первом терминале.

### 3. Клиенты на роутере

```
scripts/vpn.py apply
```

Скрипт показывает четыре строки `+ добавить` (`xio-iph`, `unh-iph`, `xio-mbp`, `xio-ipd`,
адреса 10.77.99.11–14, у каждой «ключ будет создан») и спрашивает `Применить? [y/N]` —
ответьте `y`.

Проверка: четыре строки `создан ключ secrets/wireguard/….key`, затем `Готово.` — без строки
«Остались расхождения».

- **Показывает что-то кроме этих четырёх строк** — ответьте `n` и пришлите мне вывод.
- **`ответ роутера: …` с ошибкой или «Остались расхождения»** — пришлите вывод; ключи уже
  созданы, повторный `apply` доделает остальное.
- **`сначала исправьте: публичный ключ роутера …`** — интерфейс `wg-home` пересоздавали после
  18:45: пришлите мне вывод, я поправлю `inventory.yaml`.

### 4. Первый телефон: `xio-iph`, туннель `home`

**4.1. Профили на телефон.** Телефон может быть в домашнем Wi-Fi. ПК:

```
scripts/vpn.py show xio-iph
```

На экране — QR-код и над ним имя туннеля. На телефоне: WireGuard → **+** → **Create from QR
code** → наведите на код → имя туннеля **`home`** → разрешите добавить конфигурацию VPN.
Enter на ПК — код стирается и появляется второй: так же, имя **`home-full`**. Ещё раз Enter.

Код не читается — уменьшите шрифт терминала или увеличьте окно, чтобы код поместился целиком;
не помогло — `scripts/vpn.py show xio-iph home`, затем `… full` по одному.

**4.2. Устройство в IOT.** Макбук подключите к Wi-Fi **`GS-IoT`** и в терминале запустите
(остановить — `Ctrl+C`):

```
ipconfig getifaddr en0; while true; do printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\nIOT OK\n' | nc -l 8000; done
```

Первая строка вывода — адрес макбука в IOT, 10.77.20.200–249. Интернета у макбука в этой сети
нет — так и должно быть.

**4.3. Проверка.** Телефон: **Wi-Fi выключить**, мобильный интернет включён, включите туннель
`home`. В браузере телефона по очереди:

| Адрес | Что должно открыться |
|---|---|
| `https://router.home.xionix.xyz/` | предупреждение о сертификате → вход WebFig роутера |
| `https://switch-main.home.xionix.xyz/` | то же → вход WebFig свитча |
| `https://server.home.xionix.xyz:8006/` | то же → вход Proxmox |
| `http://<адрес макбука>:8000/` | текст `IOT OK` |
| `https://api.ipify.org/` | адрес мобильного оператора, **не** 217.21.60.238 |

ПК, пока туннель включён:

```
scripts/vpn.py check
ssh rb5009 '/ip/firewall/filter/print stats where comment~"VPN|WireGuard"'
```

Проверка: `Всё сходится.`; в таблице «Состояние на роутере» у `xio-iph` в `LAST-HANDSHAKE` —
меньше двух минут, в `CURRENT-ENDPOINT-ADDRESS` — адрес оператора (не 10.77.x.x); счётчики
правил `WireGuard from internet`, `VPN, everything`, `VPN to MAIN` и `VPN to IOT` не нулевые.

- **4а.** Всё так — шаг 5.
- **4б. Туннель «включён», но ничего не открывается, `LAST-HANDSHAKE` пуст.** Счётчик
  `WireGuard from internet` нулевой — пакеты до роутера не доходят: проверьте, что Wi-Fi на
  телефоне выключен, и пришлите мне вывод обеих команд. Счётчик растёт — не сходятся ключи:
  `scripts/vpn.py plan`, пришлите вывод.
- **4в. По адресу открывается (`https://10.77.10.1/`), по имени — нет.** Пришлите мне, что
  показывает браузер.
- **4г. Не открывается только `IOT OK`.** С ПК: `curl -m 5 http://<адрес макбука>:8000/`.
  Ответил `IOT OK` — дело в правиле `VPN to IOT`, пришлите мне вывод команд выше. Не ответил
  — макбук не принимает соединение (брандмауэр macOS) (не проверено): проверку IOT пропустите,
  напишите мне при закрытии.
- **4д. Страницы открываются наполовину или висят** — в туннеле на телефоне (Edit) задайте
  MTU `1280` и повторите.
- **4е. Таблица «Состояние на роутере» выглядит не так, как описано** (нет колонок, ошибка) —
  не страшно: `ssh rb5009 '/interface/wireguard/peers/print detail'` и пришлите мне вывод.

### 5. Первый телефон: туннель `home-full`

Wi-Fi выключен; включите `home-full` (`home` выключится сам). В браузере телефона:

| Адрес | Что должно открыться |
|---|---|
| `https://api.ipify.org/` | `217.21.60.238` |
| `https://api64.ipify.org/` | `217.21.60.238` |
| `https://router.home.xionix.xyz/` | вход WebFig роутера |
| любой обычный сайт | открывается |

- **5а.** Всё так — выключите туннель, включите Wi-Fi; на макбуке остановите сервер
  (`Ctrl+C`) и верните Wi-Fi в `GS`. Шаг 6.
- **5б. `api64.ipify.org` показывает адрес с двоеточиями** — оператор выдал IPv6, и он идёт
  мимо туннеля (не проверено). ПК:

  ```
  sed -i 's|full: {allowed_ips: 0.0.0.0/0}|full: {allowed_ips: "0.0.0.0/0, ::/0"}|' inventory.yaml
  scripts/vpn.py show xio-iph full
  ```

  На телефоне удалите туннель `home-full` и отсканируйте код заново с тем же именем. Обе
  строки таблицы должны показать 217.21.60.238. Напишите мне, что вышло: если с `::/0`
  перестали открываться сайты — верните строку в `inventory.yaml` как была (`git diff`
  покажет) и выдайте профиль ещё раз.
- **5в. Адрес верный, но сайты не открываются** — MTU `1280` в туннеле, как в 4д.

### 6. Остальные устройства

Профили у всех собираются одинаково; если в 5б менялся `inventory.yaml` — уже с `::/0`.

**`unh-iph` и `xio-ipd`** — как в 4.1, по очереди:

```
scripts/vpn.py show unh-iph
scripts/vpn.py show xio-ipd
```

**`xio-mbp`** — макбук QR-код не читает, ему нужны файлы. ПК:

```
scripts/vpn.py export xio-mbp
```

Макбук (в домашнем Wi-Fi `GS`), терминал:

```
scp -r xionix@pc.home.xionix.xyz:work/dmkulazhenko/homenet/secrets/wireguard/export/xio-mbp ~/Downloads/
```

Затем WireGuard (Mac App Store) → **Import tunnel(s) from file…** → выберите оба файла из
`~/Downloads/xio-mbp/`: появятся туннели `home` и `home-full`. После импорта удалите файлы:
на макбуке — `rm -r ~/Downloads/xio-mbp`, на ПК — `rm -r secrets/wireguard/export`.

- **`scp` или `ssh` на ПК молча висит** — так и было 2026-12-15. В профиле NetworkManager
  «Wired connection 1» на ПК осталось правило от старой сети: всё с исходным портом 22, то
  есть ответы `sshd`, уходит на шлюз 192.168.0.1, которого больше нет. Ключ макбука на ПК
  разрешён, `sshd` работает, брандмауэра на ПК нет — мешает только это правило. ПК:

  ```
  nmcli connection modify "Wired connection 1" ipv4.routing-rules "" ipv4.routes ""
  nmcli device reapply enp4s0
  ip rule
  ```

  Проверка: в выводе `ip rule` нет строки с `sport 22`. Если строка осталась —
  `nmcli connection up "Wired connection 1"`: сеть на ПК пропадёт на пару секунд. После этого
  повторите `scp`. Вернуть как было:
  `nmcli connection modify "Wired connection 1" ipv4.routes "0.0.0.0/0 192.168.0.1 table=100, 192.168.0.0/24 table=100" ipv4.routing-rules "priority 100 from 0.0.0.0/0 sport 22 table 100"`.
- **`scp` отвечает отказом или не выходит никак** — перенесите два файла
  из `secrets/wireguard/export/xio-mbp/` любым способом, например флешкой. В файлах приватный
  ключ: в мессенджеры и почту не кладите.

**Проверка каждого устройства:** вне домашнего Wi-Fi (мобильная сеть или раздача интернета
с телефона, на котором туннель выключен) включите `home` и откройте
`https://router.home.xionix.xyz/` — вход WebFig. Затем на ПК:

```
scripts/vpn.py check
```

Проверка: `Всё сходится.`; у каждого проверенного устройства есть `LAST-HANDSHAKE`.
Устройство, которого сейчас нет под рукой, можно настроить позже той же командой `show` —
этап это не держит; напишите при закрытии, какие остались.

### 7. «Снаружи»: повтор сканирования

ПК; занимает около минуты:

```
timeout 8 nc -X connect -x 127.0.0.1:25345 -z 1.1.1.1 53 && echo 'прокси работает' || echo 'прокси НЕ работает'
for p in 21 22 23 2000 8291 8728 8729 32123; do timeout 5 nc -X connect -x 127.0.0.1:25345 -z 217.21.60.238 $p 2>/dev/null && echo "$p ОТКРЫТ" || echo "$p закрыт"; done
for u in http https; do curl -sk -m 8 -x http://127.0.0.1:25345 -o /dev/null -w "$u: %{http_code}\n" $u://217.21.60.238/; done
```

Проверка: `прокси работает`; восемь строк `закрыт` (32123 открыт только по UDP); `http: 000`
и `https: 000`. Любая строка `ОТКРЫТ` — напишите мне сразу. `прокси НЕ работает` — пропустите
шаг: эту проверку я повторю сам при закрытии.

### 8. Бэкапы и выгрузка

ПК; пароль бэкапа — тот же, что у `before-stage-15`:

```
ssh rb5009 '/system/backup/save name=after-stage-15 password=<BACKUP_PASSWORD>'
ssh crs310 '/system/backup/save name=flash/after-stage-15 password=<BACKUP_PASSWORD>'
scp rb5009:after-stage-15.backup secrets/rb5009-after-stage-15.backup
scp crs310:flash/after-stage-15.backup secrets/crs310-after-stage-15.backup
scripts/snapshot.sh
git diff --stat devices/; grep -c -i -E 'private-key|preshared' devices/rb5009/export.rsc; git status --short
```

Проверка: дважды `Configuration backup saved`; в `secrets/` — два новых файла; `rb5009:
обновлён`, `crs310: обновлён`, `ninkear-m7: без изменений`; `grep` печатает `0`; в `git status`
нет ничего из `secrets/`.

- **`grep` печатает не `0`** — в выгрузку попал ключ: **не коммитьте**, напишите мне.

В бэкапе `after-stage-15` лежит приватный ключ роутера. После сброса роутера или
восстановления из более раннего бэкапа ключ будет новым — профили придётся выдать заново
всем клиентам (`runbooks/vpn.md`, «Если не так»). Ключи клиентов есть только на ПК,
в `secrets/wireguard/`: держите каталог в резервной копии вместе с остальным `secrets/`.

Напишите «закрываем этап» и что вышло в развилках: 4а–4е, 5а–5в, какие устройства настроены
и проверены, как переносились файлы на макбук.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 15.

| Проверка | Где |
|---|---|
| Соединение по имени `vpn-home.xionix.xyz:32123` устанавливается | шаг 4.3: `LAST-HANDSHAKE`, счётчик `WireGuard from internet` |
| `home`: админки роутера, свитча, Proxmox и устройство в IOT; имена резолвятся; внешний IP — оператора | шаг 4.3, таблица |
| `home-full`: внешний IP — белый IP дома | шаг 5 |
| Снаружи открыты только порт WireGuard и ping | шаг 7; порт WireGuard — шаг 4.3 |
| На роутере только публичные ключи клиентов; в выгрузке и в git приватных ключей нет | шаг 8 (`grep`, `git status`) |
| Клиенты записаны в `inventory.yaml`, `scripts/vpn.py check` расхождений не находит | шаги 3 и 6 |

Ожидаемый diff выгрузок: `devices/rb5009/export.rsc` — `/interface wireguard` (одна строка),
`/interface wireguard peers` (четыре строки), список `VPN` и его участник, адрес
10.77.99.1/24, шесть правил firewall, `available-from` у трёх сервисов;
`devices/crs310/export.rsc` — `available-from` у трёх сервисов.

## Откат

Только клиенты — на устройствах удалить туннели `home` и `home-full`, на ПК по одной команде
на клиента (или все peers разом — блоком роутера ниже):

```
scripts/vpn.py remove xio-iph
```

Свитч — `ssh crs310`, `Ctrl+X`, строка, проверка входа из второго терминала, `Ctrl+X`:

```
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=10.77.10.0/24
```

Роутер — `ssh rb5009`, `Ctrl+X`, блок, из второго терминала `ssh rb5009 /system/identity/print`
и `ping -c 3 1.1.1.1`, снова `Ctrl+X`:

```
/ip/service/set [find where !dynamic and (name="ssh" or name="winbox" or name="www-ssl")] available-from=10.77.10.0/24
/ip/firewall/filter/remove [find comment~"VPN" or comment~"WireGuard"]
/interface/wireguard/peers/remove [find interface=wg-home]
/interface/list/member/remove [find list=VPN]
/interface/list/remove [find name=VPN]
/ip/address/remove [find interface=wg-home]
/interface/wireguard/remove [find name=wg-home]
```

Удаление интерфейса уничтожает ключ роутера: при повторе этапа в `inventory.yaml` меняется
`services.wireguard-server.public_key`, профили выдаются заново. Полный возврат — бэкап
`before-stage-15`.

## Итог применения (2026-12-16)

Владелец прошёл шаги 3–8 2026-12-15 и утром 2026-12-16 и закрыл этап словами «всё прошло
гладко»; какими ветками развилок шёл — не записано. Что снято Claude под `claude` и с ПК:

- **Шаг 3.** Первый настоящий `scripts/vpn.py apply` завёл четыре peers; 2026-12-15 около
  20:00 `check` — «Всё сходится», у `xio-iph` рукопожатие с адреса мобильной сети.
- **Шаги 4–5.** Тогда же счётчики правил: «VPN to internet» — 173 пакета, «VPN to MAIN» — 17,
  «VPN to IOT» — 19; макбук был в `GS-IoT` с адресом 10.77.20.248.
- **Развилка 5б не понадобилась:** `profiles.full` в `inventory.yaml` остался `0.0.0.0/0`.
- **Шаг 6, макбук.** `ssh` и `scp` с макбука на ПК молча висели — мешало правило
  маршрутизации от старой сети в профиле NetworkManager на ПК (описано в шаге 6). Владелец
  убрал его; 2026-12-16 в `ip rule` и в профиле его нет. В `secrets/wireguard/` — четыре
  файла ключей, каталога `export` нет.
- **Шаг 7** повторён Claude 2026-12-16 в 10:10: прокси работает, восемь портов TCP закрыты,
  `http: 000`, `https: 000`.
- **Шаг 8.** Бэкапы `after-stage-15` сняты 2026-12-16 в 09:14 на обоих устройствах, копии —
  в `secrets/`. Выгрузка совпала с ожидаемым diff; в ней `0` строк с `private-key`
  и `preshared`. У peers роутер дописал `!client-listen-port` — в команде этого не было.
- **Перезагрузка.** В 09:36 владелец перезагрузил роутер (`/reboot` по SSH с ПК) и свитч.
  Выгрузка в 10:09 — без изменений: WireGuard, правила и `available-from` перезагрузку
  пережили. Счётчики правил и peers после неё нулевые, журнал до неё не сохранился.
- **Сверка при закрытии.** `scripts/vpn.py check` и `scripts/dns.py check` — «Всё сходится».

Что выяснилось:

- `scripts/vpn.py` читает и пишет настоящий роутер без правок: строка peer в `export terse`
  и колонки таблицы в `check` — такие, как ожидалось.
- Колонки `CURRENT-ENDPOINT-ADDRESS` и `LAST-HANDSHAKE` роутер печатает, только пока они
  хоть у кого-то заполнены: после перезагрузки в таблице `check` остаются имя и адрес.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: таблица
шага 4.3 и внешние адреса в туннелях `home` и `home-full`, настройка и проверка `unh-iph`,
`xio-mbp` и `xio-ipd` (их рукопожатий Claude не видел), перенос файлов на макбук, вывод
сканирования у владельца.

## Не проверено

- Другие UDP-порты снаружи — закрыты по конфигурации, сканированием не проверялись.
- Сработал ли `nmcli device reapply` без переподключения (шаг 6) — правило на ПК снято,
  каким из двух способов, не записано.
- Действие `::/0` в `home-full` (развилка 5б) — не понадобилось.
