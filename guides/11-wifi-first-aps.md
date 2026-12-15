# Этап 11. Wi-Fi: первые точки

Написан 2026-12-15 под RouterOS 7.25.3, UniFi OS Server 6.0.24 (Network 10.6.109) и U7 Lite.
Перед написанием я снял состояние под `claude` и с ПК: на роутере `ether2`–`ether5` в bridge
(MAIN без тега, IOT с тегом), PoE `auto-on`, статус `waiting-for-load`, линков нет; адреса
10.77.10.11–14 свободны; контроллер отвечает (`/api/system`: `homenet`, без облака). Сверено
с документацией:

- **Ubiquiti, help.ui.com** (редакции ноября — декабря 2026): «Device Adoption» и «Remote
  Adoption (Layer 3)» — приёмка в одном VLAN, порты TCP 8080 и UDP 10001, `set-inform`,
  заводская точка светит белым; «Connecting to UniFi with Debug Tools & SSH» — заводской вход
  `ui`/`ui`, после приёмки — логин и пароль из Device SSH Authentication; «Advanced Updating
  Techniques» — обновление по ссылке из панели устройства, `upgrade <ссылка>` и
  `syswrapper.sh upgrade2` по SSH; «Creating Virtual Networks» — сеть с Third-party Gateway;
  «UniFi WiFi SSID and AP Settings Overview» и «Creating UniFi WiFi SSIDs» — названия
  и смысл настроек сети Wi-Fi; «Ensure Your IoT Devices Work with WiFi 7 on U7 Access Points».
- **Прошивка** — официальный список fw-update.ubnt.com и база устройств static.ui.com: U7 Lite —
  платформа `UAPA693`, минимальная версия для приёмки 7.0.0, актуальная stable —
  8.8.16+20189 от 2026-12-07. Файл скачан мной через wireproxy, размер и SHA-256 совпали со
  списком.
- **MikroTik, manual.mikrotik.com** (7.25): `/interface/ethernet/poe/monitor`
  и `power-cycle` с аргументом `duration`, `/ip/dhcp-server/lease`.

Команды чтения из шагов 2 и 7 проверены на роутере под `claude`. Что взято не из документации —
помечено «(не проверено)».

**Применён 2026-12-15** с одной точкой. По ходу применения гайд правился: шаг 3 — под экраны
контроллера, шаг 4а (Network 11.1.61 вручную) добавлен по решению владельца, таблица шага 6
переписана под названия Network 11. Что выяснилось — раздел «Итог применения» в конце.

Адреса и имена — из `inventory.yaml`. Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- Одна или две точки U7 Lite запитаны от роутера, приняты контроллером, обновлены и имеют
  закреплённые адреса.
- Раздаются сети `GS` (MAIN, 2,4 и 5 ГГц) и `GS-IoT` (IOT, только 2,4 ГГц) с настройками из
  дизайна. Старый Wi-Fi работает как раньше, клиенты переводятся по желанию.

## Допущения

- **Точки и порты.** Первая точка — в `rb5009/ether2`, она становится `ap1` (10.77.10.11);
  вторая, если подключаете, — в `ether3`, это `ap2` (10.77.10.12). Точки одинаковые: имя
  получает та, что оказалась в порту. Одна точка — всё про `ether3` и `ap2` пропускайте, блоки
  команд сами это учитывают.
- **Адрес закрепляется до приёмки**: MAC берётся из таблицы bridge на порту, динамическая
  аренда заменяется закреплённой, питание порта перезапускается — точка поднимается уже со
  своим адресом.
- **Прошивка ставится вручную.** С домашнего адреса `fw-download.ubnt.com` отвечает `451`,
  а качает оттуда сама точка — кнопка Update в контроллере не сработает. Файл 8.8.16
  скачивается на ПК через wireproxy, точка забирает его с ПК по HTTP (временный сервер на
  порту 8011). Ни дизайн, ни порядок этапов это не меняет; после применения способ уйдёт
  в `runbooks/`.
- **Автообновление устройств в контроллере выключается**: скачать оно всё равно не может.
  Автообновление самого контроллера (UniFi OS Server и Network) тоже выключается — это
  отступление от «настройки автообновления — по умолчанию» из решения этапа 10; запишу при
  закрытии.
- **Network 11 — по решению владельца при применении** (шаг 4а): первая редакция гайда
  оставляла 10.6.109, как решено на этапе 10. Владелец решил обновиться сейчас, пока
  в контроллере одна точка; пакеты ставятся вручную, перед этим снят снимок VM.
- **Радио — Auto**: каналы, ширина и мощность. Дизайн задаёт только настройки сетей.
- **Enhanced IoT Connectivity в `GS-IoT` не трогаем** (остаётся выключенным): в дизайне его
  нет, всё, что рекомендует Ubiquiti для IoT, задаётся явно.
- **Сеть IOT в UniFi называется `IOT`**, точки — `ap1` и `ap2`.
- **Полные бэкапы роутера и свитча не снимаются**: на роутер добавляются только аренды, свитч
  не меняется.

## До начала

- Этап 10 закрыт; с ПК работают `ssh rb5009` и `ssh unifi`, открывается
  `https://10.77.10.22:11443/`.
- Пароли сетей `GS` и `GS-IoT` придуманы и лежат вне git. Для `GS-IoT` — 8–63 символа, только
  латинские буквы и цифры: часть IoT-устройств не принимает другие символы.
- Патч-корды к точкам — четырёхпарные; точки новые либо сброшены кнопкой Reset.
- На ПК запущен wireproxy (`127.0.0.1:25345`) — нужен только шагу 1.
- Под рукой телефон и макбук.
- Все команды — в терминале основного ПК, блоки вставляются целиком. Времени — около часа.

## Шаги

### 1. Прошивка — на ПК

```
mkdir -p ~/homenet-fw && cd ~/homenet-fw
curl -x http://127.0.0.1:25345 -fL -o u7lite-8.8.16.bin https://fw-download.ubnt.com/data/unifi-firmware/99d0-UAPA693-8.8.16-2783b1ea-805c-5b87-8ee3-a9d67a1dcd93.bin \
  && echo "5718b3f0353c8e7acf9f22050c85cb284e13e57e6cb21184f0a981f839cfe915  u7lite-8.8.16.bin" | sha256sum -c -
```

Что это делает: скачивает прошивку U7 Lite (43 МБ) через wireproxy и сверяет контрольную сумму.

Проверка: `u7lite-8.8.16.bin: OK`. Дальше интернет через прокси не нужен.

### 2. Подключение точек и закрепление адресов

Руками: включите первую точку в `rb5009/ether2`, вторую (если есть) — в `ether3`. Подождите
две минуты: точка загрузится и засветится ровным белым.

```
cd ~/work/dmkulazhenko/homenet
bash -s <<'EOF'
for a in ether2:ap1:10.77.10.11 ether3:ap2:10.77.10.12; do
  IFS=: read -r port name ip <<<"$a"
  have=$(ssh -n rb5009 ":put [:len [/ip/dhcp-server/lease/find where comment=$name]]" | tr -d '\r')
  [ "$have" = 0 ] || { echo "$name: аренда уже есть — пропущено"; continue; }
  mac=$(ssh -n rb5009 ":foreach h in=[/interface/bridge/host/find where on-interface=$port and vid=10 and !local] do={:put [/interface/bridge/host/get \$h mac-address]}" | tr -d '\r')
  if ! [[ $mac =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]]; then echo "$port: нужен ровно один MAC, а найдено: '${mac//$'\n'/ }' — пропущено"; continue; fi
  ssh -n rb5009 "/ip/dhcp-server/lease/remove [find server=main dynamic mac-address=$mac]; /ip/dhcp-server/lease/add server=main mac-address=$mac address=$ip comment=$name; /interface/ethernet/poe/power-cycle $port duration=5s"
  echo "$port: $name, MAC $mac -> $ip, питание порта перезапущено"
done
EOF
sleep 150
ssh rb5009 '/ip/dhcp-server/lease/print where comment~"^ap[0-9]"'
ssh rb5009 '/interface/ethernet/monitor ether2,ether3 once; /interface/ethernet/poe/monitor ether2,ether3 once' | grep -E "name:|status:|rate:|poe-out-(voltage|current|power):"
ping -c 3 10.77.10.11
```

Что это делает: находит MAC точки на порту, закрепляет за ним адрес, перезапускает питание
порта и через две с половиной минуты показывает аренды, линк и PoE.

Проверка:

- по строке на точку: `ether2: ap1, MAC … -> 10.77.10.11, питание порта перезапущено`; MAC
  совпадает с наклейкой на точке;
- аренды `ap1` (и `ap2`) — `bound`, без флага `D`;
- у порта `status: link-ok`, `rate: 1Gbps`; `poe-out-status: powered-on`, мощность — единицы
  ватт;
- `ping` проходит.

Развилки:

- 2а. Всё так — дальше.
- 2б. **`нужен ровно один MAC, а найдено: ''`** — точка ещё не загрузилась или не запитана.
  Подождите минуту и повторите блок целиком (уже закреплённые он пропустит). Снова пусто —
  пришлите мне вывод `ssh rb5009 '/interface/ethernet/poe/monitor ether2,ether3 once'`.
- 2в. **MAC-адресов несколько** — в порт включено что-то кроме заводской точки; пришлите мне
  вывод.
- 2г. **`rate: 100Mbps`** — кабель: замените патч-корд на заведомо четырёхпарный и повторите
  последние три строки блока. Остаётся 100 — идите дальше и напишите мне при закрытии.
- 2д. **Аренда не `bound` через пять минут** или `power-cycle` выругался — выньте кабель точки
  из роутера на 10 секунд, подождите две минуты, повторите последние три строки.

### 3. Контроллер: страна, автообновление, сеть IOT

Руками, в браузере: `https://10.77.10.22:11443/` → Network.

1. **Settings → WiFi**, внизу раздел Channel Plan — **Country/Region** должна быть **Belarus**;
   если другая — поменяйте. Остальное на этой странице не трогайте: Default WiFi Speeds —
   **Conservative** (2,4 ГГц — 20 МГц, 5 ГГц — 40 МГц), на 2,4 ГГц разрешены каналы 1, 6, 11,
   DFS выключен, Wireless Meshing и UniFi Auto-Link — как стоят (сверено по экрану владельца
   2026-12-15, Network 11.1.61).
2. **Settings → Updates** — в строках UniFi OS Server и Network снять галочку
   **Auto-Update** (по умолчанию — Weekly, понедельник 5:00): контроллер обновляется только
   осознанно, со снимком VM перед этим. Ссылка **Update to 11.x** у Network с домашнего
   адреса даёт ошибку загрузки; переход на 11 — шаг 4а. Автообновления устройств на этой
   странице нет: оно
   в UniFi Devices → **Device Updates and Settings** (внизу слева) — выключить там, когда
   точки приняты (название пункта — не проверено).
3. **Settings → Networks → Create New**: Name — `IOT`; VLAN ID — `20`; галочку **DHCP
   Guarding** снять; **Create**. Поле Router серое (`Default`) — так и должно быть: без шлюза
   UniFi сеть всегда Third-party Gateway. Сеть `Default` не трогайте.
   DHCP Guarding по умолчанию включён с адресом 192.168.2.1 — это не наш DHCP-сервер
   (у IOT он 10.77.20.1); с ним клиенты `GS-IoT` могут остаться без адреса (не проверено).
   Надпись «Configurations will not be applied until you set up a gateway or switch» — норма:
   точки ещё не приняты.

Пункт 1 или 2 не нашёлся — идите дальше и напишите мне при закрытии.

### 4. Приёмка точек

Руками: **UniFi Devices** — точки в списке со статусом ожидания приёмки. У каждой — **Adopt**
(Click to Adopt). Ждите статуса **Online** (до пяти минут, точка перезагрузит радио и засветит
синим). Затем в панели точки → Settings: имя — `ap1` у точки с адресом 10.77.10.11, `ap2` —
у 10.77.10.12. Запишите версию прошивки из панели — «было».

Кнопку **Update** у точек не нажимайте: она качает с закрытого сервера.

Развилки:

- 4а. Точки появились и стали Online — дальше.
- 4б. **Точек в списке нет три минуты** — контроллер не слышит их объявления. На каждой точке:
  `ssh ui@10.77.10.11` (пароль `ui`; не пустило — `ubnt`/`ubnt`), в ней
  `set-inform http://10.77.10.22:8080/inform`, затем `exit`. Точка появится в списке — Adopt;
  если после Adopt она снова пропала — повторите `set-inform`. Напишите мне при закрытии.
- 4в. **Статус застрял на Updating / Update Failed / Adoption Failed дольше десяти минут** —
  прошивка слишком старая для приёмки: выполните шаг 5 вариантом 5б с заводским входом
  `ui`/`ui`, затем вернитесь к приёмке.

### 4а. ⚠ Network 11.1.61 вручную

Добавлен при применении 2026-12-15 по решению владельца: обновиться до Network 11 сейчас, пока
в контроллере одна точка. Кнопка **Update to 11.1.61** дала ошибку загрузки — пакет лежит на
`fw-download.ubnt.com` (`451`). Ставим так, как описывает Ubiquiti для консолей («Advanced
Updating Techniques», Manually Update the Network Application): пакет `.deb` — `apt-get
install` внутри UniFi OS. Для UniFi OS Server в podman этот путь официально не описан
(не проверено).

Что я проверил по самим пакетам (скачал через wireproxy, суммы совпали со списком
fw-update.ubnt.com): `unifi` 11.1.61 требует `unifi-matter-controller` = 1.0.3,
`temurin-25-jre` ≥ 25.0.5 (ему нужен `adoptium-ca-certificates`) и `unifi-core` ≥ 6.0.91.
Первые три ставятся из файлов; `unifi-core` — часть самого UniFi OS Server, его версию
покажет блок проверки.

Страховка: снимок VM `before-network-11` снят до нажатия кнопки (на сервере он есть). Откат —
в конце шага.

**1. Файлы — на ПК** (290 МБ, через wireproxy):

```
mkdir -p ~/homenet-fw/net11 && cd ~/homenet-fw/net11
dl() { curl -x http://127.0.0.1:25345 -fL -o "$1" "https://fw-download.ubnt.com/data/$2"; }
dl unifi.deb unifi/80d2-uos-deb13-amd64-11.1.61-38169-1-8703feb2-9c14-5685-8c5f-6e306d29d752.deb \
 && dl matter.deb unifi-matter-controller/d60e-uos-deb13-amd64-1.0.3-947bcc79-8f91-5e3b-af36-0c5ba09f14ab.deb \
 && dl temurin.deb temurin-25-jre/517e-uos-deb13-amd64-25.0.5-749dddc7-8d85-52a4-92c9-3a714ebc3f55.deb \
 && dl adoptium.deb adoptium-ca-certificates/3200-uos-deb13-amd64-1.0.6-70b4fb09-a960-5ff1-a369-e7c69ad59fe5.deb \
 && sha256sum -c - <<'EOF'
3f83b641128fac9f8ef7516ad2d42cb7d329a5b88ce7cba7689bb0fd733ba1c2  unifi.deb
e13e0ec75340a0bcb56b900c55663382411915c57a89449677a1e1eb11b19186  matter.deb
6b49259e57f124c13913db2aa0a79cdc9a2079d3fa8c9f14f4db9b5067f143fc  temurin.deb
bd146cae76f600fedcaf0ca1776cf099b48bcd01fdaa42479c3b1f3dc0d5f2f0  adoptium.deb
EOF
```

Проверка: четыре строки `OK`.

**2. Проверка без изменений** — можно ли поставить:

```
pgrep -f 'http.server 8011' >/dev/null || (cd ~/homenet-fw && nohup python3 -m http.server 8011 --bind 10.77.10.50 >/dev/null 2>&1 &)
uos() { ssh unifi "sudo su -s /bin/bash uosserver -c 'cd ~; podman exec -i \$(podman ps -q | head -n1) bash -s'"; }
uos <<'EOF'
. /etc/os-release; echo "ОС контейнера: $PRETTY_NAME"
dpkg-query -W -f='${Package} ${Version} (${db:Status-Abbrev})\n' unifi unifi-core unifi-matter-controller temurin-25-jre adoptium-ca-certificates 2>&1
mkdir -p /tmp/net11 && cd /tmp/net11 || exit 1
for f in unifi matter temurin adoptium; do
  curl -fsS -m 300 -o $f.deb http://10.77.10.50:8011/net11/$f.deb || { echo "СТОП: $f.deb не скачался с ПК"; exit 1; }
done
sha256sum -c - <<'SUMS' || { echo "СТОП: контрольные суммы не сошлись"; exit 1; }
3f83b641128fac9f8ef7516ad2d42cb7d329a5b88ce7cba7689bb0fd733ba1c2  unifi.deb
e13e0ec75340a0bcb56b900c55663382411915c57a89449677a1e1eb11b19186  matter.deb
6b49259e57f124c13913db2aa0a79cdc9a2079d3fa8c9f14f4db9b5067f143fc  temurin.deb
bd146cae76f600fedcaf0ca1776cf099b48bcd01fdaa42479c3b1f3dc0d5f2f0  adoptium.deb
SUMS
out=$(apt-get install --simulate --no-remove ./unifi.deb ./matter.deb ./temurin.deb ./adoptium.deb 2>&1); rc=$?
echo "$out" | grep -E "^(Inst|Remv|E:)|Depends:|newest version|not going to be installed"
extra=$(echo "$out" | awk '/^Inst/{print $2}' | grep -v -x -E "unifi|unifi-matter-controller|temurin-25-jre|adoptium-ca-certificates" | tr '\n' ' ')
if [ $rc -ne 0 ]; then echo "СТОП: apt отказался (код $rc)"
elif echo "$out" | grep -q "^Remv"; then echo "СТОП: apt хочет что-то удалить"
elif [ -n "$extra" ]; then echo "СТОП: нужны ещё пакеты: $extra"
else echo "МОЖНО: ставится из четырёх файлов"; fi
EOF
```

Что это делает: поднимает на ПК HTTP-сервер с файлами, заходит в контейнер контроллера,
показывает установленные версии, скачивает туда четыре пакета и спрашивает у `apt`, что он
сделал бы. На контроллере ничего не меняется, кроме каталога `/tmp/net11` в контейнере.

Развилки:

- **`МОЖНО`** — дальше, пункт 3.
- **`СТОП`** в любом виде или блок выругался ещё до строки «ОС контейнера» — не ставьте,
  пришлите мне вывод целиком. Самый вероятный повод — `unifi-core` ниже 6.0.91: тогда
  Network 11 на этот UniFi OS Server не встанет никаким способом, остаёмся на 10.6.109.

**3. ⚠ Установка.** Веб-интерфейс контроллера пропадёт на несколько минут; точка при этом
продолжает работать.

```
uos() { ssh unifi "sudo su -s /bin/bash uosserver -c 'cd ~; podman exec -i \$(podman ps -q | head -n1) bash -s'"; }
uos <<'EOF'
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-remove -o Dpkg::Options::=--force-confold /tmp/net11/unifi.deb /tmp/net11/matter.deb /tmp/net11/temurin.deb /tmp/net11/adoptium.deb 2>&1 | tail -30
dpkg-query -W -f='${Package} ${Version} (${db:Status-Abbrev})\n' unifi unifi-matter-controller temurin-25-jre
EOF
for i in $(seq 60); do curl --noproxy '*' -sk -m 3 -o /dev/null https://10.77.10.22:11443/ && break; sleep 10; done; echo "контроллер отвечает"
```

Без `--no-download`: с ним `apt` 2026-12-15 отказался ставить локальные файлы (`Internal
Error, Pathname to install is not absolute`), ничего не изменив. Докачивать ему нечего — это
показал блок проверки.

Проверка: `unifi 11.1.61-38169-1 (ii )`; в браузере Settings → Updates — Network 11.1.61;
точка `ap1` в UniFi Devices — Online (первый запуск после обновления — до десяти минут).

**4. Переживает ли перезапуск:**

```
ssh unifi 'sudo systemctl restart uosserver'
sleep 60; for i in $(seq 60); do curl --noproxy '*' -sk -m 3 -o /dev/null https://10.77.10.22:11443/ && break; sleep 10; done
uos <<'EOF'
dpkg-query -W -f='${Package} ${Version} (${db:Status-Abbrev})\n' unifi; systemctl is-active unifi; rm -rf /tmp/net11
EOF
```

Проверка: снова `unifi 11.1.61-38169-1 (ii )`, `active`; в браузере Network открывается, точка
Online. Сервер на ПК пока не гасите — он нужен шагу 5.

Развилки:

- 4а-а. Всё так — дальше, шаг 5. Снимок удалите перед шагом 9:
  `ssh pve 'qm delsnapshot 122 before-network-11'`.
- 4а-б. **Установка оборвалась с ошибкой, Network не открывается через пятнадцать минут или
  после перезапуска версия снова 10.6.109** — откат к снимку и остаёмся на 10.6.109:
  `ssh pve 'qm rollback 122 before-network-11 && qm start 122'`. Вывод пришлите мне.

### 5. ⚠ Обновление прошивки точек

Версия в панели точки уже 8.8.16 или новее — шаг пропустите (5а).

Пока точка обновляется (около пяти минут, диод мигает), её кабель не трогайте. Запасного
входа у точки нет; прерванное обновление лечится режимом восстановления — зажатый Reset при
подаче питания и загрузка того же файла по TFTP (не проверено). Файл остаётся на ПК
в `~/homenet-fw/`.

```
(cd ~/homenet-fw && nohup python3 -m http.server 8011 --bind 10.77.10.50 >/dev/null 2>&1 &)
sleep 1; curl --noproxy '*' -sI http://10.77.10.50:8011/u7lite-8.8.16.bin | head -1
```

Что это делает: поднимает на ПК временный HTTP-сервер с файлом прошивки. Проверка:
`HTTP/1.0 200 OK`.

Руками, по очереди для каждой точки: UniFi Devices → точка → **Settings** → внизу раздел
Manage → поле **Custom Update** (Custom Upgrade) — вставьте
`http://10.77.10.50:8011/u7lite-8.8.16.bin` и подтвердите. Ждите, пока точка вернётся в Online
с версией 8.8.16. Вторую точку обновляйте после первой.

```
pkill -f 'http.server 8011'; ping -c 3 10.77.10.11
```

Развилки:

- 5б. **Поля для ссылки нет или обновление по ней не началось** — по SSH. Логин и пароль:
  UniFi Devices → **Device Updates and Settings** (внизу слева) → Device SSH Settings →
  Device SSH Authentication. Затем `ssh <логин>@10.77.10.11`, в ней
  `upgrade http://10.77.10.50:8011/u7lite-8.8.16.bin`; точка перезагрузится сама.
- 5в. **`upgrade` не смог скачать файл** — копией:
  `scp -O ~/homenet-fw/u7lite-8.8.16.bin <логин>@10.77.10.11:/tmp/fwupdate.bin`, затем
  `ssh <логин>@10.77.10.11` и в ней `syswrapper.sh upgrade2 &`.
- 5г. **Точка не вернулась за пятнадцать минут** — не отключайте её, пришлите мне
  `ssh rb5009 '/interface/ethernet/poe/monitor ether2,ether3 once; /ip/dhcp-server/lease/print where comment~"^ap"'`.

### 6. Сети Wi-Fi

Руками: **Settings → WiFi → Create New**, дважды. В каждой переключите Advanced в **Manual**.
Названия — как в Network 11.1.61 (сверено по экрану владельца 2026-12-15); в скобках — прежние
названия из статей Ubiquiti и из `docs/design.md`.

| Раздел | Настройка | `GS` | `GS-IoT` |
|---|---|---|---|
| — | Name | `GS` | `GS-IoT` |
| — | Password | пароль `GS` | пароль `GS-IoT` |
| — | Network | Native Network (она же Default) | IOT |
| — | Broadcasting APs | All | All |
| — | Application | Standard | Standard |
| — | Radio Band | 2.4 GHz и 5 GHz | только 2.4 GHz |
| Roaming Assistance | Fast Roaming (802.11r) | включён | выключен |
| Roaming Assistance | Handoff Suggestions (802.11v) | выключен, как стоит | выключен |
| Hi-Capacity Tuning | Minimum Data Rate | выключен | выключен |
| Hi-Capacity Tuning | Multicast Filtering (Multicast and Broadcast Control) | Off | Off |
| Hi-Capacity Tuning | Multicast to Unicast (Multicast Enhancement) | выключен | выключен |
| Hi-Capacity Tuning | Proxy ARP | выключен | выключен |
| Hi-Capacity Tuning | Multicast Suppression | Off | Off |
| IoT Optimization | Lock 2.4 GHz to Channel 6, Force WiFi 4 Mode, DTIM Interval Lock | выключены | выключены |
| Security | Security Protocol | WPA2/WPA3 | WPA2 |
| Security | PMF | Optional | Disabled |
| Security | Hide WiFi Name, Client Device Isolation | выключены | выключены |
| Security | SAE Anti-clogging, SAE Sync Time | как стоит (5 и 5) | как стоит |
| Behavior Controls | DNS Assistance | Off | Off |
| Behavior Controls | MLO | выключен | выключен |
| Behavior Controls | Band Steering | включён | выключен |
| Behavior Controls | BSS Transition | включён | выключен |
| Behavior Controls | Auto 802.11 DTIM Period | включён, как стоит | включён, как стоит |
| Behavior Controls | UAPSD, MAC Address Filter, RADIUS MAC Authentication, WiFi Speed Limit, Group Rekey Interval, Show Access Point Name in Beacon, WiFi Blackout Schedule | выключены | выключены |

Раздел IoT Optimization — то, что раньше называлось Enhanced IoT Connectivity; дизайн его не
задаёт, остаётся выключенным. Handoff Suggestions и Multicast Suppression в дизайне тоже нет —
как стоят.

Настройки радио у точек (канал, ширина, мощность) не трогайте — Auto. Ширина 40 МГц на 5 ГГц
из профиля Conservative выбрана под четыре точки: без DFS в Беларуси доступны только каналы
36–48, это два непересекающихся канала по 40 МГц или один на 80.

Проверка: обе сети в списке WiFi, у `GS-IoT` — только 2.4 GHz и сеть IOT; через минуту точки
снова Online.

Какого-то переключателя нет (например, Band Steering пропадает при одном диапазоне) или
значение не выставляется — идите дальше и напишите мне при закрытии, какого именно.

### 7. Проверка клиентами

Руками, затем блок:

1. Телефон → `GS`. Откройте любой сайт.
2. Макбук → `GS-IoT` (кабель из макбука вынут). На макбуке в терминале:
   `ping -c 3 10.77.20.1` — проходит; `ping -c 3 1.1.1.1` и `ping -c 3 10.77.10.50` — нет;
   сайты не открываются. Значок Wi-Fi с зажатым Option: канал 1–13, 2,4 ГГц.
3. В списке сетей на телефоне рядом с точкой `GS-IoT` видна; на устройстве, умеющем только
   5 ГГц, её не было бы — достаточно пункта 2 и столбца диапазона у клиента в контроллере
   (Client Devices).

```
ssh rb5009 '/ip/dhcp-server/lease/print where dynamic; /interface/bridge/host/print where on-interface~"ether[23]"'
```

Проверка: у телефона аренда `main` из 10.77.10.100–199, у макбука — `iot` из
10.77.20.200–249; их MAC видны на порту точки, телефон — в VID 10, макбук — в VID 20.
MAC макбука в аренде может не совпасть с записанным `80:D1:CE:03:29:C6` — это частный адрес
macOS, так и должно быть.

4. Телефон тоже → `GS-IoT`. С макбука: `ping -c 3 <адрес телефона из аренды iot>` — проходит.
   Не проходит — `arp -n <тот же адрес>`: строка с MAC телефона значит, что устройства друг
   друга видят, а на ping не отвечает сам телефон.
5. Верните телефон в `GS`, макбук — куда удобно.

Развилки:

- 7а. Всё так — дальше.
- 7б. **Клиент не подключается к `GS-IoT` или не получает адрес** — пришлите мне вывод блока
  и `ssh rb5009 '/interface/bridge/vlan/print'`.
- 7в. **В `GS-IoT` есть интернет или отвечает 10.77.10.50** — остановитесь и напишите мне: это
  расходится с дизайном.

### 8. Wi-Fi без контроллера

```
ssh unifi 'sudo systemctl stop uosserver'
```

Руками: на телефоне выключите и включите Wi-Fi — он подключается к `GS`, сайты открываются.

```
ssh unifi 'sudo systemctl start uosserver'
for i in $(seq 60); do curl --noproxy '*' -sk -m 3 -o /dev/null https://10.77.10.22:11443/ && break; sleep 10; done; echo "контроллер отвечает"
```

Проверка: после запуска точки в UniFi Devices снова Online (до пяти минут).

### 9. Выгрузка

```
cd ~/work/dmkulazhenko/homenet
scripts/snapshot.sh
git status --short
```

Проверка: `rb5009: обновлён …`, остальные — без изменений; в `git status` —
`devices/rb5009/export.rsc` и файлы, которые менял я.

Напишите «закрываем этап» и одной строкой: сколько точек, версия прошивки «было → стало»,
какие были развилки (2а–2д, 4а–4в, 5а–5г, 7а–7в) и чего не нашлось в шагах 3 и 6. Аренды, линк
и PoE я сниму сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 11.

| Проверка | Где |
|---|---|
| Точки запитаны по PoE, приняты, обновлены, адреса закреплены; линк и потребление записаны | шаги 2, 4, 5; цифры сниму с роутера при закрытии |
| Телефон в основной сети получает адрес MAIN, интернет есть | шаг 7, пункт 1 и блок |
| Устройство в сети IoT — адрес из динамического пула IOT, нет интернета и MAIN, только 2,4 ГГц | шаг 7, пункты 2 и 3 |
| Два устройства в сети IoT видят друг друга | шаг 7, пункт 4 |
| Настройки радио и сетей совпадают с таблицей дизайна | шаг 6 |
| При остановленном контроллере Wi-Fi продолжает работать | шаг 8 |

В diff ожидается только `devices/rb5009/export.rsc`: по одной новой строке в
`/ip dhcp-server lease` на точку — `comment=ap1` (10.77.10.11) и `comment=ap2` (10.77.10.12),
`server=main`. Снимок VM из шага 4а к этому времени удалён, иначе он попадёт
в `devices/ninkear-m7/etc/pve/qemu-server/122.conf`.

## Откат

Старая сеть не менялась; убирается только добавленное.

1. В контроллере: Settings → WiFi — удалить `GS` и `GS-IoT`; UniFi Devices → точка →
   Settings → Manage → **Forget** (точка сбросится в заводское состояние); Settings →
   Networks — удалить `IOT`.
2. Вынуть кабели точек и выполнить:

```
ssh rb5009 '/ip/dhcp-server/lease/remove [find comment~"^ap[0-9]\$"]; /ip/dhcp-server/lease/print'
pkill -f 'http.server 8011'; rm -rf ~/homenet-fw
```

Прошивка точек назад не откатывается и не должна: 8.8.16 — актуальная stable.

## Итог применения (2026-12-15)

Владелец прошёл гайд с одной точкой: развилки 2а, 4а, 7а, шаг 4а — до конца, прошивка точки
7.2.3 → 8.8.16 основным путём шага 5; контроллер — UniFi OS Server 6.0.24 и Network 11.1.61.
Что снято Claude под `claude` и с ПК:

- **Выгрузки.** `devices/rb5009/export.rsc` — одна новая аренда: 10.77.10.11, `ap1`,
  `74:F9:2C:BE:0C:FF`. Свитч и сервер без изменений; снимка VM в `122.conf` нет — удалён.
- **Точка.** Аренда `bound`, имя хоста в ней — `ap1`; линк `rb5009/ether2` — 1 Гбит/с, полный
  дуплекс; PoE — `powered-on`, 48,4 В, 5,1 Вт до создания сетей и 5,6 Вт с ними; `ping`
  проходит. В журнале роутера при загрузке и прошивке точки линк по нескольку раз падал
  и поднимался, всегда на 1 Гбит/с.
- **Клиенты.** В арендах: телефон в `GS` — 10.77.10.105 (пул MAIN), телефон в `GS-IoT` —
  10.77.20.203 и второе устройство — 10.77.20.202 (динамический пул IOT). MAC клиентов `GS`
  видны на `ether2` в VID 10. Все адреса клиентов — частные (случайные) MAC; аппаратный MAC
  Wi-Fi макбука в арендах не появлялся.
- **Контроллер.** Отвечает на 11443, `/api/system` — без облака, как после этапа 10. Версию
  Network без входа снаружи не видно — принята со слов владельца.

Что выяснилось при применении:

- Контроллер в podman нашёл точку сам, `set-inform` не понадобился.
- Заводская прошивка U7 Lite — 7.2.3; приёмке на Network 10.6.109 она не мешала.
- У новой сети в UniFi по умолчанию включён DHCP Guarding с адресом 192.168.2.1 — выключен.
- Страна — в Settings → WiFi, Channel Plan; автообновление контроллера — Settings → Updates,
  отдельно для UniFi OS Server и Network.
- Network 11 из интерфейса не ставится (ошибка загрузки). Вручную встал: в контейнере уже
  были `temurin-25-jre` нужной версии и подходящий `unifi-core`, обновились `unifi`
  и `adoptium-ca-certificates`, добавился `unifi-matter-controller`. Вход в контейнер через
  `podman exec` под пользователем `uosserver` работает. Первая попытка с `--no-download`
  остановилась на ошибке `apt`, ничего не изменив.
- В Network 11 настройки сети Wi-Fi названы иначе, чем в статьях Ubiquiti, — шаг 6.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: настройки обеих
сетей в интерфейсе, выключенное автообновление (контроллера и устройств), отсутствие интернета
и доступа в MAIN из `GS-IoT`, диапазон 2,4 ГГц у `GS-IoT`, видимость двух устройств в `GS-IoT`,
работа Wi-Fi при остановленном контроллере, перезапуск контроллера после обновления Network.

Способ обновления прошивок и Network вынесен в `runbooks/unifi-updates.md`.

## Не проверено

Часть закрыта применением — см. «Итог применения»: приёмка без `set-inform`, заводская версия
прошивки, линк на гигабитном порту, путь к стране. Остальное — как было:

- Поле Custom Update: как оно называется в Network 11 и что обновление шло именно через
  него, отдельно не записано — шаг 5 пройден без развилок.
- Точный путь в интерфейсе к автообновлению устройств (шаг 3).
- Что делают Handoff Suggestions и Multicast Suppression в Network 11 — оставлены выключенными.
- Режет ли DHCP Guarding ответы DHCP на точке — не проверялось, выключен.
- Режим восстановления U7 Lite по TFTP — из общих сведений о точках UniFi, статья не читалась.
- Запасные пути: `set-inform`, `upgrade` и `scp` по SSH — из документации, не понадобились.
