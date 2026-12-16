# Этап 19. Thread и Matter

Написан 2026-12-16 под SLZB-OS 3.4.8 (старый интерфейс), Home Assistant OS 18.4 с Core
2026.12.2, приложение Matter Server 9.3.0 (matter.js), приложение Home Assistant для iOS.
Роутер, свитч и сервер этап не меняет. Применён 2026-12-16; что вышло на деле —
в «Итог применения» в конце.

Состояние, снятое под `claude` и с ПК в 19:50–20:30:

- **SLZB:** аренда 10.77.20.11 `bound`, PoE 1,1 Вт; порт 8080 закрыт (connection refused) —
  border router ещё не включён. Радио 2 — заводской режим Thread (`zb_type 2`, прошивка
  20250718), радио 1 занято Zigbee2MQTT. Веб-интерфейс под паролем (401).
- **Home Assistant:** имя `ha` отвечает 200; интерфейс IOT — основной, IPv6 `auto`, адрес
  только fe80:: (`devices/home-assistant/network.txt`).
- **Роутер:** `disable-ipv6: yes`, объявлений не шлёт; в IOT три аренды — Home Assistant,
  SLZB, брокер. IGMP snooping на роутере и свитче выключен; на `vmbr0` сервера
  `multicast_snooping=1` без опросчика — multicast при этом рассылается всем.
- **Хвосты прошлых этапов:** `uptime` роутера 10 ч 14 мин, `link-downs=0` — суток нет
  (истекают 2026-12-17 в 09:36); первый ночной архив VM 121 — 2026-12-17 в 03:00. Обе сниму
  сам при закрытии, если оно будет позже.

Сверено с документацией: руководство SLZB-OS на smlight.tech (страницы «Radios and modes»,
«Thread Border Router», «Security», разделы «SLZB-OS 3.4.7 and older», снимки экрана 3.4.7)
и сервер обновлений SMLIGHT; home-assistant.io — `otbr`, `thread`, `matter`, раздел
Connectivity; исходники Core 2026.12.2 (`otbr`, `thread`), приложения Matter Server 9.3.0
и OpenThread Border Router 3.5.0; документация приложения для iOS (Internal URL, Connection
security level); openthread.io (префиксы, NAT64, REST).

Что из документации важно знать заранее:

- Режим на SLZB в 3.4.x называется **Thread+OTBR running on device (beta)**. После его
  включения в меню появляется страница **OTBR**. Устройство само включает у себя IPv6 и mDNS
  и **перезагружается** — Zigbee2MQTT на минуту теряет радио и сам возвращается (сторож).
- Сеть Thread SLZB создаёт сам при первом запуске; Home Assistant готовую сеть не трогает,
  а забирает её данные. Поэтому **канал задаётся на SLZB до добавления в Home Assistant**.
- REST у border router на SLZB — порт **8080** (в документации Home Assistant — 8081, это
  про другие сборки), **без пароля**: пароль веб-интерфейса его не защищает. Защита —
  отдельный список адресов, на две записи.
- Страница OTBR в 3.4.x ходит к REST **прямо из браузера**: компьютеру, которого нет
  в списке, она показывает 403. Через прокси не работает — открывать по `http://iot-hub…`.
- В Home Assistant 2026.12 Thread и Matter живут в **Settings → Connectivity**.
- **Кнопку на корпусе SLZB не нажимать** (уводит в режим USB).

## Цель

- Радио 2 в SLZB-MR5U — Thread border router; Home Assistant видит его и управляет им,
  сеть Thread — предпочитаемая (preferred), канал 15.
- В Home Assistant работает Matter Server; новые устройства Matter привязываются
  с телефона, подключённого к `GS-IoT`.
- REST border router открыт только Home Assistant, NAT64 выключен, IPv6 на роутере
  по-прежнему выключен.

## Допущения

- **Border router — на самом SLZB** (решение Р8). Запасной вариант из дизайна — раздел
  «Запасной вариант» в конце; к нему — только если шаг 1 не удался по развилкам.
- **Канал Thread — 15.** Zigbee — 20; 15 лежит между Wi-Fi 1 и 6, точка сейчас на 11. Это
  и канал Home Assistant по умолчанию: если сеть когда-нибудь пересоздадут из него, канал
  останется тем же. Канал 25 — равноценная замена.
- **Список адресов REST: Home Assistant и, на время этапа, основной ПК** (10.77.20.10
  и 10.77.10.50). С ПК в списке работает страница OTBR и моя проба. В шаге 5 ПК из списка
  убирается — остаётся только Home Assistant, как требует план. Цена: после этапа страница
  OTBR с ПК показывает 403; понадобится — ПК на время возвращается в список («Если что-то
  не так»).
- **Приложение на телефоне в `GS-IoT` ходит в Home Assistant по `http://10.77.20.10`**
  (Internal URL для сети `GS-IoT`). Имя `ha` ведёт на reverse proxy в MAIN, а из IOT в MAIN
  хода нет; при привязке же телефон обязан быть в IOT и при этом видеть Home Assistant.
  Дизайн говорит «телефон подключается к `GS-IoT`», но как приложение достаёт Home
  Assistant — не описывает. Сеть для этого не меняется; при закрытии предложу строку
  в `docs/design.md`.
- **Прошивку радио 2 заранее не обновляем:** на нём заводская прошивка Thread, режим
  включается без установки. Обновление — только по развилке 1в.
- **SLZB-OS остаётся 3.4.8:** 3.5.0 — бета, сервер обновлений её не предлагает.
- **Matter Server — официальное приложение**, его ставит сама интеграция Matter. Интерфейс
  он берёт основной — у нас это IOT, настраивать нечего.
- **Интеграция «SMLIGHT SLZB» по-прежнему не добавляется** (причина — гайд этапа 18).
- **Устройства Matter может не быть** (ваша правка плана): шаг 4 тогда пропускается,
  а проверки «устройство привязано», «возвращается само» и «нужен ли телефону интернет»
  остаются открытыми — как Zigbee-устройство на этапе 18.
- **Бэкапы не снимаются:** на роутере, свитче и сервере ничего не меняется.

## До начала

- С основного ПК работают `ssh rb5009`, `ssh pve`; открываются `https://ha.home.xionix.xyz/`
  и `http://iot-hub.home.xionix.xyz/` (логин `admin`, пароль из менеджера).
- Под рукой **оба пароля SLZB** из менеджера: веб-интерфейса и запасной точки Wi-Fi — на
  случай, если страница Security попросит ввести их заново.
- iPhone с приложением Home Assistant, вход под администратором; пароль сети `GS-IoT`.
- Если есть — устройство Matter (Thread или Wi-Fi 2,4 ГГц) с QR-кодом, сброшенное
  к заводским настройкам.
- Браузер — на основном ПК (10.77.10.50): в список адресов вписывается именно он.
- Времени — 30–50 минут. Команды — в терминале основного ПК, блоки вставляются целиком.

## Шаги

### 1. ⚠ SLZB: border router на радио 2, NAT64, канал, список адресов

Устройство дважды перезагрузится; Zigbee2MQTT каждый раз возвращается сам за 1–2 минуты.
Подписи — по руководству и снимкам 3.4.7 **(не проверено на 3.4.8)**, важен смысл.

Руками, в браузере на ПК: `http://iot-hub.home.xionix.xyz/`.

1. **Mode** → карточка **Radio 2 [EFR32MG24] mode** (вторая; карточку Radio 1 не трогать)
   → переключатель **Thread+OTBR running on device (beta)** → прочитать заметку →
   **Enable**. Устройство перезагрузится; через 1–2 минуты войдите снова.
2. В меню появилась страница **OTBR**. Откройте её и дождитесь строки **OTBR state:
   leader** (сначала может быть `detached` — до двух минут, обновляйте страницу).
3. Там же, **Border routing**: снимите галочку **Enable NAT64 (IPv4 access for Thread
   devices)** → **Save** под ней. Запишите строку **On-link prefix (LAN)** — это ответ на
   вопрос плана «объявляется ли префикс».
4. Ниже, **Human-readable TLVs**: если **Channel** не `15` — впишите `15`, остальные поля не
   трогайте → **Save TLVs**. Подождите минуту, обновите страницу: Channel — 15, OTBR state —
   leader. Запишите **Network Name**.
5. **Security** (одна карточка, одна кнопка Save):
   - включите **Enable IP whitelist for OTBR REST API**;
   - **Allowed IP for OTBR REST API**: первое поле — `10.77.20.10`, второе — `10.77.10.50`;
   - остальные переключатели и поля **Allowed IP** (там 10.77.20.10) оставьте как есть;
   - ⚠ если поля **Password** или **Fallback AP Password** пусты — впишите в них прежние
     пароли из менеджера: пустое поле при сохранении может стереть пароль **(не
     проверено)**;
   - **Save**, затем **Reboot** под меню.
6. Через две минуты войдите снова (пароль прежний) → **OTBR**: state — leader, галочка
   NAT64 снята, Channel — 15. Внизу страницы, **OpenThread CLI**: команда `nat64 state` →
   **Run**.

Затем на ПК:

```
cd ~/work/dmkulazhenko/homenet
services/thread-border-router/probe
curl --noproxy '*' -s -m 10 -o /dev/null -w 'веб без пароля: %{http_code}\n' http://10.77.20.11/ha_info
timeout 6 bash -c 'exec 3<>/dev/tcp/10.77.20.11/6638 || exit 7; read -t 3 -n 1 -u 3 _; [ $? -eq 1 ] && exit 8; exit 9' 2>/dev/null
case $? in 7|8|124) echo "6638 с ПК: закрыт — список радио работает";; *) echo "6638 с ПК: ОТКРЫТ";; esac
```

Проверка:

- `10.77.20.11:8080: REST отвечает, состояние — leader`, ниже — имя сети и `канал: 15`
  (ключ сети проба не печатает);
- `веб без пароля: 401`; `6638 с ПК: закрыт — список радио работает` — прежняя защита
  пережила сохранение страницы Security;
- `nat64 state` в CLI: и `PrefixManager`, и `Translator` — `Disabled` (ответ
  `InvalidCommand` тоже годится: NAT64 в сборке нет);
- Zigbee2MQTT в Home Assistant открывается.

Развилки:

- 1а. Всё так — дальше.
- 1б. **На странице OTBR «Cannot reset Thread radio!»** — на радио нет прошивки Thread.
  Mode → Radio 2 → **Thread to remote OTBR** → **Next** → **Change mode to …** (минута,
  нужен интернет), затем снова пункт 1.
- 1в. **OTBR state за три минуты не стал leader** (или «Incompatible Thread firmware»,
  «OTBR crashed») — **Reboot** и подождите ещё три минуты. Не помогло: **Settings and Tools
  → Firmware update** → карточка **второго** радио EFR32MG24 (пометка `(Installed)` у неё —
  в группе Matter-over-Thread; карточку с Zigbee Coordinator не трогать) → **Check for
  updates** → самая новая версия без `dev` в группе Matter-over-Thread → **Flash**. Снова
  не leader — остановитесь и напишите мне, что показывает страница; дальше — либо «Запасной
  вариант», либо тестовая прошивка радио, решим по симптомам.
- 1г. **После пункта 5 страница OTBR показывает 403 / access denied** — браузер не на
  10.77.10.50 (`ip -4 addr show enp4s0`) или опечатка в списке: Security → поправить →
  Save → Reboot.
- 1д. **После пункта 5 не пускает с паролем** — попробуйте пустой пароль и `admin`. Вошли —
  задайте пароли заново (шаг 5 гайда этапа 18). Не вошли — сброс кнопкой
  (`guides/18-slzb-zigbee.md`, «Если что-то не так»): режимы радио и сети он не трогает,
  после него — шаг 5 гайда 18 и пункт 5 этого шага.
- 1е. **Галочка NAT64 после перезагрузки снова стоит** или `nat64 state` не `Disabled` —
  снимите, Save, Reboot ещё раз. Повторилось — идите дальше и напишите мне.
- 1ж. **Канал после Save TLVs не сменился** — идите дальше; канал сменим из Home Assistant
  (развилка 2г).
- 1з. **`probe`: «закрыт для этого адреса»**, а страница OTBR в браузере работает — команды
  идут не с того адреса; пришлите мне вывод `ip -4 addr`.
- 1и. **`6638 с ПК: ОТКРЫТ`** — сохранение сбросило список радио: Security → **Enable IP
  whitelist for socket**, Allowed IP 1 — `10.77.20.10` → Save → Reboot.

### 2. Home Assistant: OpenThread Border Router, Thread, Matter

Руками, в браузере: `https://ha.home.xionix.xyz/`. Подписи — по документации и исходникам
2026.12 **(не проверено)**. Предложенные в Discovered **SMLIGHT SLZB** и, если появится,
border router — не добавляйте оттуда: добавляем вручную, с верным портом.

1. **Settings → Devices & services → Add integration → OpenThread Border Router.** URL —
   `http://10.77.20.11:8080` → **Submit**.
2. **Settings → Connectivity → Thread** (нет раздела Connectivity — Settings → Devices &
   services → Thread → Configure). Сеть с именем из пункта 4 шага 1 должна стоять в блоке
   **Preferred network**, в ней — маршрутизатор SMLIGHT.
   - Сеть оказалась в **Other networks** — нажмите у неё **Make preferred network**.
   - **Network information**: Channel — 15.
   - Под сетью написано **No preferred border router defined** — ⋮ у маршрутизатора →
     **Use router for Android + iOS credentials**.
3. **Settings → Devices & services → Add integration → Matter.** Галочку **Use the official
   Matter Server Supervisor app** оставить → **Submit**. Установка и запуск приложения —
   несколько минут, дождитесь конца.
4. **Settings → Apps → Matter Server**: **Start on boot** и **Watchdog** включены; вкладка
   **Log** — есть строка `Using 'enp6s18' as primary network interface.`
5. **Settings → System → Repairs**: нет записей про Thread, Matter и IPv6.

Проверка: интеграции **OpenThread Border Router**, **Thread** и **Matter** — без ошибок
(нет «Failed to set up», «Retrying»); сеть — в Preferred network, канал 15; в журнале
Matter Server интерфейс — `enp6s18`.

Развилки:

- 2а. Всё так — дальше.
- 2б. **OpenThread Border Router: «Failed to connect»** — список адресов не пускает Home
  Assistant или опечатка в URL. SLZB → Security: в **Allowed IP for OTBR REST API** должен
  быть `10.77.20.10`. Верно, а не подключается — выключите **Enable IP whitelist for OTBR
  REST API**, Save, Reboot и повторите: подключилось — значит, Home Assistant приходит
  с другого адреса; оставьте так и напишите мне.
- 2в. **Сети нет вовсе («No border routers found»)** или маршрутизатора нет в сети — до
  Home Assistant не доходит mDNS от SLZB. Settings → System → Network → **Zeroconf
  browser**: есть ли `_meshcop._udp`. Нет — пришлите мне вывод
  `ssh pve 'cat /sys/class/net/vmbr0/bridge/multicast_snooping; bridge mdb show | head -20'`.
- 2г. **Channel не 15** — ⋮ у маршрутизатора → **Change channel** → `15` → **Change
  channel**. Смена происходит через пять минут; всё это время SLZB не перезагружать и шаг 5
  не начинать.
- 2д. **Repairs: «Insecure Thread network settings detected»** — SLZB создал сеть
  с известным ключом. ⋮ у маршрутизатора → **Reset border router**: Home Assistant создаст
  новую сеть на канале 15. Затем пункт 2 заново.
- 2е. **Repairs: «IPv6 is disabled but required by Matter»** —
  `services/home-assistant/set-network --show`; вывод пришлите мне.
- 2ж. **В журнале Matter Server интерфейс не `enp6s18`** — то же, что 2е.

### 3. Телефон: вход из GS-IoT и данные сети Thread

Устройство Matter для этого шага не нужно. Подписи приложения — по его документации
**(не проверено)**.

1. Телефон в сети `GS`, приложение Home Assistant: **Settings → Companion app →** строка
   сервера **→ Internal URL**. URL — `http://10.77.20.10`; в список сетей добавьте
   `GS-IoT`. **Connection security level** не меняйте (Most secure): HTTP он разрешает
   только в перечисленных сетях. Попросит доступ к геопозиции — «Всегда» (без него
   приложение не видит имя сети).
2. Переключите Wi-Fi телефона на **`GS-IoT`**. Откройте приложение — Home Assistant должен
   открыться как обычно.
3. В приложении: **Settings → Connectivity → Thread** → внизу блока Preferred network —
   **Send credentials to phone**.
4. Настройки iPhone → Wi-Fi → ⓘ у `GS-IoT`: запишите, есть ли IPv6-адрес, начинающийся
   с `fd`.
5. Если шаг 4 не делаете — верните телефон в `GS`.

Проверка: в `GS-IoT` приложение открывает Home Assistant; отправка данных Thread прошла
без ошибки.

Развилки:

- 3а. Всё так — дальше.
- 3б. **В список сетей добавляется только текущая** — сначала перейдите в `GS-IoT`,
  откройте приложение (оно не подключится), зайдите в настройки сервера с экрана ошибки
  и добавьте сеть там. Не выходит — вернитесь в `GS`, выставьте **Connection security
  level → Less secure** и повторите; напишите мне.
- 3в. **В `GS-IoT` приложение не подключается** — в Safari телефона откройте
  `http://10.77.20.10/`. Открывается — дело в настройках приложения (пункт 1). Не
  открывается — пришлите мне: `ssh rb5009 '/ip/dhcp-server/lease/print where server=iot'`.
- 3г. **Send credentials to phone — ошибка** — телефон не видит border router по mDNS через
  Wi-Fi. Идите дальше; при привязке приложение пробует ещё раз само. Напишите мне текст
  ошибки.

### 4. Устройство Matter — если есть

Нет устройства — пропустите шаг, это учтено в плане. Телефон — в `GS-IoT`, Bluetooth
включён, рядом с устройством и SLZB. **Интернета у телефона в `GS-IoT` нет — так
и задумано:** сначала пробуем без него.

1. В приложении: **Settings → Connectivity → Matter → Add device → No. It's new.** →
   отсканируйте QR-код (или **More options…** и код вручную) → **Add to Home Assistant**.
   На «Uncertified Accessory» — **Add Anyway**. В конце — **Done**, **Finish**.
2. Устройство появилось в Home Assistant; проверьте, что оно работает: состояние меняется
   или слушается команды.
3. Запишите: что за устройство, Thread или Wi-Fi, привязалось ли **без интернета
   у телефона**.

Развилки:

- 4а. Привязалось без интернета — дальше.
- 4б. **Привязка не проходит** (висит или ошибка iOS) — дайте телефону интернет на час
  и повторите. Адрес телефона — в настройках Wi-Fi (10.77.20.2xx):

  ```
  ip=10.77.20.2xx   # адрес телефона в GS-IoT
  ssh rb5009 "/ip/firewall/address-list/add list=iot-internet address=$ip timeout=1h comment=\"temp: phone matter pairing\"; /ip/firewall/address-list/print where list=iot-internet"
  ```

  Запись исчезнет сама. Привязалось — запишите «с интернетом»; снова нет — пункт 4в.
- 4в. **Не проходит и с интернетом.** Устройство Thread и сообщение «Thread Border Router
  Required» — iPhone не принял данные сети: повторите пункт 3 шага 3 рядом с SLZB. Иное —
  пришлите мне текст ошибки и последние 30 строк Settings → Apps → Matter Server → Log.
  Устройство сбросьте к заводским настройкам перед новой попыткой.
- 4г. **Устройству Wi-Fi нужен свой облачный сервис** — закреплённая аренда и интернет для
  него делаются по порядку этапа 20; здесь не трогаем.

### 5. ⚠ Только Home Assistant в списке, перезагрузка SLZB, выгрузка

После шага страница OTBR с ПК перестанет работать (403) — так и задумано. Если в шаге 2
меняли канал из Home Assistant — сначала дождитесь пяти минут.

Руками, `http://iot-hub.home.xionix.xyz/` → **Security**: очистите второе поле **Allowed IP
for OTBR REST API** (`10.77.10.50`), первое (`10.77.20.10`) оставьте; пароли — как в пункте
5 шага 1 → **Save** → **Reboot**.

Через три минуты — на ПК:

```
cd ~/work/dmkulazhenko/homenet
services/thread-border-router/probe
curl --noproxy '*' -s -m 10 -o /dev/null -w 'веб без пароля: %{http_code}\n' http://10.77.20.11/ha_info
curl --noproxy '*' -s -m 30 --digest -u admin http://10.77.20.11/ha_info | python3 -m json.tool > /tmp/ha_info.json && mv /tmp/ha_info.json devices/slzb-mr5u/ha_info.json && grep -n '"zb_type"' devices/slzb-mr5u/ha_info.json
services/home-assistant/set-network --show | tee devices/home-assistant/network.txt
ssh pve 'pct exec 212 -- ip -6 addr show dev eth0 scope global'
ssh rb5009 '/ipv6/settings/print; /ipv6/address/print; /interface/ethernet/poe/monitor ether6 once' | grep -E "disable-ipv6|fe80|poe-out-(status|power):"
scripts/snapshot.sh
git status --short
```

`curl … -u admin` спросит пароль веб-интерфейса SLZB — ввод не отображается.

Проверка:

- `10.77.20.11:8080: закрыт для этого адреса (…) — список адресов работает`;
- `веб без пароля: 401`; в `ha_info.json` три строки `zb_type`: `0`, `0` и `8` (у радио 2);
- в выводе `set-network` у IOT после `IPv6 auto` — кроме fe80::, адрес на `fd…` (префикс
  из пункта 3 шага 1); последняя строка — `ОК: сеть соответствует дизайну`;
- у контейнера брокера — тоже адрес на `fd…` (объявление доходит до соседей по IOT);
- `disable-ipv6: yes`; адресов IPv6 на роутере, кроме fe80:: у `wg-home`, нет;
- `rb5009`, `crs310`, `ninkear-m7` — `без изменений`; в `git status` —
  `devices/slzb-mr5u/ha_info.json`, `devices/home-assistant/network.txt` и файлы, которые
  менял я.

Руками, в Home Assistant: **Settings → Connectivity → Thread** — сеть и маршрутизатор на
месте; интеграция **OpenThread Border Router** — без ошибки; Zigbee2MQTT открывается. Если
привязывали устройство — оно **снова работает само** в течение пяти минут.

Развилки:

- 5а. Всё так.
- 5б. **`probe`: «REST отвечает»** — ПК остался в списке: проверьте второе поле, Save,
  Reboot.
- 5в. **OpenThread Border Router в Home Assistant — ошибка, сеть пропала** — на SLZB
  в шапке должна быть плашка **OTBR** с временем работы. Нет её и через пять минут —
  **Reboot** ещё раз; повторяется — верните 10.77.10.50 во второе поле, посмотрите страницу
  OTBR и напишите мне, что на ней (у прошивки радио есть известная проблема запуска после
  перезагрузки, лечится тестовой версией).
- 5г. **Устройство Thread не вернулось за десять минут** — запишите и напишите мне; само
  устройство выключите и включите.
- 5д. **У IOT нет адреса на `fd…`** — этап это не останавливает, но запишите: префикс до
  Home Assistant не доходит или не объявляется.

Напишите «закрываем этап» и одной строкой: какие были развилки; строку On-link prefix;
привязывали ли устройство (какое, Thread или Wi-Fi, с интернетом у телефона или без);
был ли у iPhone адрес на `fd…`. Остальное сниму сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 19.

| Проверка | Где |
|---|---|
| Home Assistant видит border router | шаг 2: Thread — Preferred network; шаг 5 — после перезагрузки SLZB |
| REST открыт только адресу Home Assistant | шаг 5: `probe` с ПК — «закрыт», интеграция в Home Assistant работает |
| NAT64 выключен | шаг 1: галочка снята после перезагрузки, `nat64 state` — Disabled |
| Устройство привязано с телефона в `GS-IoT`, управляется, возвращается после перезагрузки SLZB | шаги 4 и 5 — можно отложить |
| Объявляется ли префикс IPv6 | шаг 1 (On-link prefix), шаг 5 (адреса `fd…` у Home Assistant и брокера), шаг 3 (iPhone) |
| Нужен ли телефону интернет при привязке | шаг 4 — только с устройством |
| IPv6 на роутере выключен | шаг 5: `disable-ipv6: yes` |
| Запасной вариант, если border router на SLZB не заработал | раздел ниже; итог — в `docs/decisions.md` |

В diff ожидаются: `devices/slzb-mr5u/ha_info.json` (у радио 2 `zb_type` 2 → 8),
`devices/home-assistant/network.txt` (адрес `fd…` у IOT), новый
`services/thread-border-router/probe`; `devices/rb5009/`, `devices/crs310/`,
`devices/ninkear-m7/` — без изменений.

## Если что-то не так

- **Нужна страница OTBR после этапа** (канал, состояние, CLI) — SLZB → Security → во второе
  поле Allowed IP for OTBR REST API впишите адрес своего компьютера → Save → Reboot;
  закончили — уберите так же.
- **Состояние border router без страницы OTBR** — плашка OTBR в шапке веб-интерфейса SLZB;
  Home Assistant → Settings → Connectivity → Thread.
- **Zigbee2MQTT не вернулся после перезагрузки SLZB** — Settings → Apps → Zigbee2MQTT →
  Start; вкладку Log — мне.
- **SLZB не отвечает** — `ssh rb5009 '/interface/ethernet/poe/power-cycle ether6 duration=5s'`,
  через две минуты `ping 10.77.20.11`.
- **Данные сети Thread (HEX-encoded TLVs)** содержат ключ сети: в репозиторий и в разговор
  не попадают. Копию храните в менеджере паролей — в бэкап SLZB они не входят; без них
  после сброса border router устройства Thread привязываются заново.
- **Кнопки Reset this OTBR node (SLZB) и Reset border router (Home Assistant)** создают
  новую сеть — все устройства Thread придётся привязать заново. Без нужды не нажимать.
- **Устройства Matter «недоступны» при работающем border router** — пришлите мне
  `ssh pve 'cat /sys/class/net/vmbr0/bridge/multicast_snooping; bridge mdb show | head -20'`
  и журнал Matter Server.
- **Обновление радио SLZB** — только из его веб-интерфейса; у радио 1 — сняв Clear NVM
  memory и остановив Zigbee2MQTT. Автообновление радио не включать.

## Запасной вариант: border router в Home Assistant

Только если border router на SLZB не заработал после развилок 1б–1в. Это вариант из дизайна
(приложение OpenThread Border Router, SLZB — радио по TCP); его документация помечает
сетевое радио «Not recommended»: при обрыве TCP устройства Thread могут быть недоступны до
30 минут. Шаги — по документации **(не проверено)**.

1. SLZB → **Mode** → Radio 2 → **Thread to remote OTBR** → **Next** → **Change mode to …**.
   Порт радио 2 — 7638; список адресов радио (10.77.20.10) на него уже действует. Список
   для REST на Security можно выключить — REST на SLZB больше нет.
2. Home Assistant: если добавляли — удалите интеграцию OpenThread Border Router с адресом
   `http://10.77.20.11:8080` (⋮ → Delete).
3. **Settings → Apps → Install app → OpenThread Border Router → Install.** Вкладка
   Configuration: **Device** — любой из списка (например `/dev/ttyS3`: при сетевом радио
   он не используется, но обязателен); **Baudrate** — `460800`; **Hardware flow control** —
   выключить; показать необязательные поля: **Network Device** — `10.77.20.11:7638`,
   **Backbone Network Interface** — `enp6s18`; **NAT64** — выключен; **OTBR firewall** —
   включён → **Save**. Info: Start on boot, Watchdog → **Start**.
4. Интеграция OpenThread Border Router появится сама. Дальше — шаг 2 с пункта 2, шаги 3–4;
   в шаге 5 пункт про список REST не нужен, `probe` ответит «не отвечает» — это верно.

Скажите при закрытии, что применён запасной вариант: запишу в `docs/decisions.md`.

## Откат

Остальная сеть этапом не затронута.

- Home Assistant: удалить устройства Matter; Settings → Devices & services → **Matter**
  и **OpenThread Border Router** → ⋮ → Delete; Settings → Apps → Matter Server → Uninstall.
- SLZB: **Mode** → Radio 2 → **Thread to remote OTBR** → Next → Change mode to … (заводской
  режим радио 2, страница OTBR пропадёт); **Security** → выключить **Enable IP whitelist
  for OTBR REST API** → Save → Reboot.
- Телефон: Companion app → сервер → Internal URL — убрать адрес и сеть `GS-IoT`.
- Роутер: если осталась — `ssh rb5009 '/ip/firewall/address-list/remove [find comment="temp: phone matter pairing"]'`.

## Не проверено

Список составлен до применения; что из него выяснилось — в «Итог применения».

- Подписи интерфейсов: SLZB-OS 3.4.8 (сверено по снимкам 3.4.7), Home Assistant 2026.12,
  приложение для iOS.
- Включается ли режим на радио 2 одной кнопкой Enable с заводской прошивкой Thread
  (развилки 1б, 1в) и запускается ли border router сам после перезагрузки SLZB (5в).
- Сохраняет ли страница Security пароли при повторном Save (пункт 5 шага 1, развилка 1д).
- Как SLZB отказывает чужому адресу на 8080 — 403 или разрыв соединения; проба понимает оба.
- Какие пути REST реализует SLZB: проба читает `/node/state` и `/node/dataset/active`;
  Home Assistant нужен ещё `/node/ba-id`.
- Меняет ли канал кнопка Save TLVs и принимает ли SLZB смену канала из Home Assistant.
- Объявляет ли border router префикс в сеть без IPv6-роутера, доходит ли объявление до
  Home Assistant, контейнера и телефона через точку Wi-Fi.
- Нужен ли iPhone интернет при привязке: официальная документация молчит, отзывы
  расходятся. Принимает ли свежая iOS сторонний border router для устройств Thread.
- Слушает ли Home Assistant порт 80 на адресе IOT для клиентов из самого IOT (шаг 3).

## Итог применения (2026-12-16)

Владелец прошёл гайд между 20:30 и 20:45 и закрыл этап строкой: On-link prefix (LAN) —
`fd4c:23a7:80c9:1623::/64`, Network Name — `SLZB-be93`, у iPhone в `GS-IoT` есть адрес IPv6
на `fd…`, устройства Thread под рукой нет. О развилках он не писал — принято, что шаги шли
по основным веткам; гайд по ходу не правился. **Шаг 4 не выполнялся:** привязку устройства,
его возврат после перезагрузки SLZB и вопрос «нужен ли телефону интернет» владелец проверит
с первым устройством Matter и напишет, если что-то не так.

Что видно из вывода блока шага 5 (владелец, 20:44) и снято Claude под `claude` и с ПК
в 21:18–21:20:

- **Выгрузка** совпала с ожидаемой: `rb5009`, `crs310`, `ninkear-m7` — «без изменений» оба
  раза; в diff — `devices/slzb-mr5u/ha_info.json` (у радио 2 `zb_type` 2 → 8, прошивка радио
  прежняя, 20250718) и `devices/home-assistant/network.txt` (у IOT появился адрес
  `fd4c:23a7:80c9:1623:…/64`, последняя строка — «ОК: сеть соответствует дизайну»).
- **Border router включился на заводской прошивке радио** одной кнопкой и **поднялся после
  перезагрузки SLZB** (шаг 5): порт 8080 слушает, у контейнера брокера срок жизни адреса
  1749 из 1800 секунд — объявление пришло меньше минуты назад. Развилки 1б, 1в и 5в не
  понадобились.
- **REST закрыт для ПК:** проба отвечает `закрыт для этого адреса (403)` — и в 20:44,
  и в 21:19. Чужому адресу SLZB отвечает именно кодом 403, соединение не рвёт.
- **Прежняя защита SLZB пережила два сохранения страницы Security:** веб без пароля — 401;
  порт 6638 с ПК принимает соединение и закрывает его за 0,1 секунды.
- **Порт 7638 (радио 2 по TCP) теперь закрыт** — connection refused с ПК: радио занято
  border router на самом устройстве. До этапа он принимал соединение.
- **Префикс IPv6 объявляется и доходит до всех:** `fd4c:23a7:80c9:1623::/64` — у Home
  Assistant (`set-network --show`), у контейнера брокера (адрес из MAC, `…be24:11ff:fe77:2012`)
  и, со слов владельца, у iPhone через точку Wi-Fi. Mosquitto слушает и этот адрес; логин
  обязателен и на нём.
- **Роутер:** `disable-ipv6: yes`, из адресов IPv6 — только fe80:: у `wg-home`; в
  `iot-internet` по-прежнему 10.77.20.10 и 10.77.20.11, временной записи для телефона нет.
  Телефон получил аренду из динамического пула IOT (10.77.20.249).
- **PoE** `ether6`: 1,8 Вт в 20:44, 1,3 Вт (48,4 В, 28 мА) в 21:19; `ap1` — 5,5 Вт.
- Имя `ha` отвечает 200; `scripts/dns.py check` и `scripts/vpn.py check` — «Всё сходится».

Чего снаружи не видно и владелец отдельно не подтверждал — считается сделанным по гайду:

- шаг 1: галочка NAT64 снята и `nat64 state` — Disabled; канал 15 (имя сети и префикс он
  прислал — страницу OTBR видел);
- шаг 2: интеграции OpenThread Border Router, Thread и Matter, сеть в Preferred network,
  приложение Matter Server и строка журнала про `enp6s18`;
- шаг 3: Internal URL `http://10.77.20.10` для `GS-IoT` и отправка данных Thread на телефон
  (телефон в `GS-IoT` был — аренда и адрес IPv6 это подтверждают).

Из списка «Не проверено» закрыто: режим включается одной кнопкой; border router стартует
после перезагрузки; защита паролем после повторного Save осталась (веб — 401; пришлось ли
вписывать пароли заново, владелец не писал); чужому адресу REST отвечает 403; префикс
объявляется без IPv6-роутера и доходит до Home Assistant, контейнера и телефона. Осталось
открытым: подписи интерфейсов (замечаний не было), какие пути REST реализует SLZB, меняет ли
канал кнопка Save TLVs, нужен ли iPhone интернет при привязке и принимает ли iOS этот border
router для устройств Thread.

Хвосты прошлых этапов на 21:18: `uptime` роутера 11 ч 42 мин, `link-downs=0` у `ether8` —
суток нет (истекают 2026-12-17 в 09:36); `/var/lib/vz/dump` пуст — первый ночной архив
VM 121 будет в 03:00.

