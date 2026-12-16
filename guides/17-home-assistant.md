# Этап 17. Home Assistant

Написан 2026-12-16 под Proxmox VE 9.3.1, Home Assistant OS 18.4, Supervisor и Core 2026.12.2,
Caddy 2.11.9, RouterOS 7.25.3. Применён владельцем в тот же день между 14:04 и 14:54, этап
закрыт 2026-12-16 — что вышло, записано в «Итог применения». Состояние до применения, снятое
под `claude` и с ПК в 13:31–14:00:

- **Сервер.** VM 100 (тестовая) и 122, контейнер 124 — работают; свободно 8 ГБ памяти, на
  корне 62 ГБ. В `/var/lib/vz/dump` — десять архивов VM 100, 22 ГБ. Единственное задание
  `vzdump` — `backup-011e52ef-127f`, только VM 100. Номер 121 свободен.
- **Образ.** `/var/lib/vz/template/cache/haos_ova-18.4.qcow2.xz` уже лежит на сервере; его
  SHA-256 совпал с опубликованным на GitHub. 18.4 — актуальная стабильная версия для VM,
  скачивать ничего не нужно.
- **Роутер.** Аренд для 10.77.20.10 и 10.77.10.21 нет, адреса не отвечают; список
  `iot-internet` пуст. Тестовая VM держит динамическую аренду 10.77.10.102.
- **Имена.** `scripts/dns.py check` — «Всё сходится»: `ha` резолвится в прокси, `iot-mqtt` —
  в 10.77.20.10. Записи DNS этапу не нужны.
- **Проверка, оставшаяся от этапа 13:** `uptime` роутера 3 ч 55 мин, `link-downs=0` — суток
  нет, чекбокс остаётся открытым (сутки истекают 2026-12-17 в 09:36).

Сверено с документацией и исходниками: `man qm` на сервере (9.3.1: `create`, `destroy`,
`guest exec`, `import-from`), исходники Proxmox там же (что делает `--purge` с заданием
`vzdump`, формат ответа `qm guest exec`), исходники Home Assistant OS 18.4 (гостевой агент,
команда `ha`), CLI 5.6.0 (`ha network update`) и Supervisor 2026.12.2 (статический адрес без
шлюза), home-assistant.io (интеграции HTTP и Network).

Проверено в пробной VM на ПК (тот же образ 18.4, две сетевые карты, гостевой агент):

- при первом запуске оба интерфейса берут адрес по DHCP, маршрутов по умолчанию два,
  основным мог стать любой;
- пока Supervisor обновляет сам себя (первые минуты), `ha network update` отвечает
  `System is not ready` — скрипт шага 3 это пережидает;
- `ha network update <интерфейс> --ipv4-method static --ipv4-address …/24 --ipv6-method
  disabled` без шлюза принимается: маршрут по умолчанию остаётся один, основным становится
  другой интерфейс; после перезагрузки всё на месте;
- Core 2026.12.2 ставится сам за 5 минут и слушает **порт 80**; 8123 отвечает
  перенаправлением на 80. Запрос с заголовком `X-Forwarded-For` от недоверенного адреса —
  `400`;
- команды `ha` выполняются с хоста через гостевой агент — SSH в VM не нужен.

Что не удалось проверить — «(не проверено)» и раздел в конце. Адреса и имена — из
`inventory.yaml`; здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- Home Assistant открывается по `https://ha.home.xionix.xyz/` с настоящим сертификатом — с ПК
  и с телефона, дома и через VPN.
- Он установлен с нуля: основной интерфейс — в IOT (10.77.20.10, с интернетом), второй —
  в MAIN (10.77.10.21, без шлюза). Тестовой VM 100 больше нет.

## Допущения

- **VM:** номер 121 (100 + последний октет адреса MAIN), имя `home-assistant`, 2 ядра, 4 ГБ
  памяти (дизайн), диск 32 ГБ (размер образа), q35 и UEFI без Secure Boot, автозапуск. `net0` —
  `vmbr0` с тегом 20, MAC `BC:24:11:77:20:10`; `net1` — `vmbr0` без тега, MAC
  `BC:24:11:77:10:21`. Firewall Proxmox на обоих выключен.
- **Версия:** Home Assistant OS 18.4 из образа, который уже лежит на сервере; Supervisor
  и Core система скачивает сама при первом запуске.
- **Сеть настраивается командой `ha network update`, а не в интерфейсе** — скриптом
  `services/home-assistant/set-network` через гостевой агент. Пункт «Не проверено» дизайна
  (принимает ли форма настроек адрес без шлюза) этим обходится: CLI принимает, форму никто
  не трогает. Запасной вариант — DHCP с метрикой — не понадобился.
- **До настройки сети у VM два маршрута по умолчанию**, а интерфейс MAIN держит адрес из
  пула — несколько минут, пока идёт шаг 3. Его динамическую аренду шаг 3 убирает.
- **Порт Home Assistant — 80, а не 8123** (так с версии 2026.8 на Home Assistant OS).
  В `inventory.yaml` исправлено; прокси ходит на `10.77.10.21:80`.
- **Доверенный прокси задаётся в интерфейсе** (Settings → System → Network), а не
  в `configuration.yaml`: с 2026.8 раздел `http:` в файле устарел.
- **Задание `vzdump` не удаляется, а переводится на VM 121:** Home Assistant с первого дня
  бэкапится каждую ночь, как раньше тестовая VM. Задание на всех гостей — этап 23.
- **Bluetooth-адаптер сервера в VM не пробрасывается:** в дизайне его нет. Нужен — одна
  команда, шаг 7. (При применении владелец шаг 7 выполнил — адаптер проброшен.)
- **SSH и дополнений в Home Assistant этап не ставит.** Команды `ha` — с ПК:
  `services/home-assistant/ha …`.
- **Сервер не перезагружается.** Перезагружается только VM (шаг 6); автозапуск вместе
  с хостом виден по конфигу, на деле проверится при следующей перезагрузке сервера.
- **Полные бэкапы роутера и свитча не снимаются:** на роутер добавляется одна аренда, свитч
  не меняется.

## До начала

- Этап 16 закрыт; с ПК работают `ssh pve` и `ssh rb5009`.
- Пароль для учётной записи Home Assistant придуман (менеджер паролей).
- Телефон с приложением Home Assistant и туннелем WireGuard `home`.
- Времени — 40–60 минут, из них 10–15 — ожидание. Команды — в терминале основного ПК, блоки
  вставляются целиком.
- Шаг 1 удаляет тестовую VM и её архивы **безвозвратно** (решение 2026-12-15). Если в ней
  всё-таки что-то нужно — заберите до шага 1.

## Шаги

### 1. Удалить тестовую VM

```
ssh pve 'bash -s' <<'EOF'
set -eu
stop() { echo "СТОП: $*" >&2; exit 1; }
[ -e /etc/pve/qemu-server/100.conf ] || stop "VM 100 уже нет — переходите к шагу 2"
grep -q '^name: homeassistant$' /etc/pve/qemu-server/100.conf || stop "VM 100 — не тестовая homeassistant"
qm stop 100 || true
qm destroy 100 --destroy-unreferenced-disks 1
rm -f /var/lib/vz/dump/vzdump-qemu-100-*
qm list
ls -A /var/lib/vz/dump/
df -h /var/lib/vz | tail -1
echo "ГОТОВО: тестовая VM и её архивы удалены"
EOF
ssh rb5009 '/ip/dhcp-server/lease/remove [find dynamic=yes mac-address=02:42:3C:04:FB:D8]'
```

Что это делает: останавливает и удаляет VM 100 с дисками, стирает её архивы, убирает её
аренду на роутере. Задание `vzdump` остаётся — шаг 2 переведёт его на новую VM.

Проверка: в `qm list` только VM 122; `ls` ничего не показывает; свободного места стало около
84 ГБ; `ГОТОВО: тестовая VM и её архивы удалены`.

### 2. Аренда и VM

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 '/ip/dhcp-server/lease/add server=iot mac-address=BC:24:11:77:20:10 address=10.77.20.10 address-lists=iot-internet comment=home-assistant; /ip/dhcp-server/lease/print where comment=home-assistant'
ssh pve 'bash -s' <<'EOF'
set -eu
ID=121
XZ=/var/lib/vz/template/cache/haos_ova-18.4.qcow2.xz
IMG=/var/lib/vz/import/haos_ova-18.4.qcow2
SUM=756ec485b1b153099ca53e88a5eebd63a801d56b791afe5c6d63ef94a35dc02d
JOB=backup-011e52ef-127f
stop() { echo "СТОП: $*" >&2; exit 1; }
[ ! -e /etc/pve/qemu-server/$ID.conf ] && [ ! -e /etc/pve/lxc/$ID.conf ] || stop "номер $ID занят"
echo "$SUM  $XZ" | sha256sum -c - || stop "образа $XZ нет или он не тот"
mkdir -p /var/lib/vz/import
xz -dc "$XZ" > "$IMG"
qm create $ID --name home-assistant --ostype l26 --machine q35 --bios ovmf \
    --efidisk0 local-lvm:1,efitype=4m,pre-enrolled-keys=0 \
    --cpu host --cores 2 --memory 4096 \
    --scsihw virtio-scsi-pci --scsi0 "local-lvm:0,import-from=$IMG,discard=on,ssd=1" \
    --boot order=scsi0 --serial0 socket --tablet 0 --agent enabled=1 --onboot 1 \
    --net0 virtio=BC:24:11:77:20:10,bridge=vmbr0,tag=20 \
    --net1 virtio=BC:24:11:77:10:21,bridge=vmbr0
rm -f "$IMG"
if grep -q "^vzdump: $JOB\$" /etc/pve/jobs.cfg 2>/dev/null && pvesh set /cluster/backup/$JOB --vmid $ID; then
    echo "задание vzdump переведено на VM $ID"
else
    echo "ВНИМАНИЕ: задание vzdump не переведено"
fi
qm start $ID
for i in $(seq 36); do qm agent $ID ping 2>/dev/null && break; sleep 5; done
qm agent $ID ping && echo "ГОТОВО: VM $ID запущена, агент отвечает"
EOF
```

Что это делает: закрепляет адрес IOT с отметкой `iot-internet`, распаковывает образ, создаёт
из него VM 121 с двумя интерфейсами, переводит на неё задание `vzdump` и запускает.

Проверка: в арендах одна строка — 10.77.20.10, `home-assistant`; `…qcow2.xz: OK`; `задание
vzdump переведено на VM 121`; `ГОТОВО: VM 121 запущена, агент отвечает`.

- 2а. Всё так — дальше.
- 2б. **«СТОП: образа … нет»** — скачайте его и повторите блок без строки с арендой:
  `ssh pve 'wget -nv -O /var/lib/vz/template/cache/haos_ova-18.4.qcow2.xz https://github.com/home-assistant/operating-system/releases/download/18.4/haos_ova-18.4.qcow2.xz'`.
- 2в. **«СТОП: номер 121 занят»** после неудачной попытки — `ssh pve 'qm destroy 121'`
  и повторите блок без строки с арендой. Ошибку первой попытки пришлите мне.
- 2г. **«ВНИМАНИЕ: задание vzdump не переведено»** — идите дальше и пришлите мне вывод
  и `ssh pve 'cat /etc/pve/jobs.cfg'`: этап это не держит. (При применении `pvesh set`
  с `--vmid` сработал.)
- 2д. **Агент не ответил за три минуты** (последней строки нет) — пришлите мне
  `ssh pve 'qm status 121; qm config 121'`; что на экране VM — консоль 121 в веб-интерфейсе
  Proxmox.

### 3. Сеть Home Assistant

```
cd ~/work/dmkulazhenko/homenet
services/home-assistant/set-network
ssh rb5009 '/ip/dhcp-server/lease/remove [find dynamic=yes mac-address=BC:24:11:77:10:21]; /ip/dhcp-server/lease/print where comment=home-assistant; /ip/firewall/address-list/print where list=iot-internet'
ping -c 3 10.77.10.21
for i in $(seq 90); do services/home-assistant/ha core info 2>/dev/null | grep -q '^version: 20' && break; sleep 20; done
services/home-assistant/ha core info | grep '^version'
curl --noproxy '*' -s -m 10 -o /dev/null -w 'ha direct: %{http_code} %{redirect_url}\n' http://10.77.10.21/
```

Что это делает: ждёт, пока Supervisor будет готов (строки `жду Supervisor: …`, до нескольких
минут), ставит интерфейсу MAIN адрес 10.77.10.21 без шлюза и выключает на нём IPv6; убирает
его временную аренду; затем ждёт, пока система скачает и запустит сам Home Assistant (5–15
минут, цикл — до получаса).

Проверка:

- `set-network`: в строке `IOT` — `основной: да`, `auto`, 10.77.20.10/24, шлюз 10.77.20.1;
  в строке `MAIN` — `основной: нет`, `static`, 10.77.10.21/24, шлюз `—`, IPv6 `disabled`;
  `Интернет: хост — да, Supervisor — да`; `ОК: сеть соответствует дизайну`;
- аренда 10.77.20.10 — без флага `D`, статус `bound`; в `iot-internet` — 10.77.20.10;
- `ping` проходит;
- `version: 2026.12.…` (не `landingpage`), `version_latest` — то же;
- `ha direct: 302 http://10.77.10.21/onboarding.html`.

Развилки:

- 3а. Всё так — дальше.
- 3б. **`РАСХОЖДЕНИЕ: IOT: адрес не 10.77.20.10/24`** — аренда шага 2 не добавилась или VM
  стартовала раньше неё: повторите первую строку шага 2, затем `ssh pve 'qm reboot 121'`,
  через две минуты — блок этого шага.
- 3в. **`РАСХОЖДЕНИЕ` с другим текстом или `СТОП`** — пришлите мне вывод и
  `services/home-assistant/ha network info`.
- 3г. **Цикл дошёл до конца, версия — `landingpage`** — Home Assistant не скачался. Пришлите
  мне `services/home-assistant/ha jobs info` и `services/home-assistant/ha resolution info`.

### 4. Имя `ha` в прокси

```
cd ~/work/dmkulazhenko/homenet
scp -q services/reverse-proxy/Caddyfile pve:/root/Caddyfile.reverse-proxy
ssh pve 'pct push 124 /root/Caddyfile.reverse-proxy /root/Caddyfile.new && pct exec 124 -- /usr/local/bin/apply-caddyfile /root/Caddyfile.new; rm -f /root/Caddyfile.reverse-proxy'
for n in pve unifi router-ui switch-main-ui ha; do curl --noproxy '*' -s -m 10 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
```

Что это делает: ставит в контейнер прокси Caddyfile с блоком `ha` (блок уже в репозитории).

Проверка: `ГОТОВО: конфиг применён, Caddy его перечитал`; четыре имени — `200`; **`ha 400`** —
прокси до Home Assistant дошёл, а тот ему пока не доверяет (шаг 5).

- `ha 404` — конфиг не применился: выше будет `ОШИБКА` с причиной, пришлите мне.
- `ha 502` — прокси не достучался до 10.77.10.21:80: повторите последнюю строку шага 3.

### 5. Браузер: первый вход и доверенный прокси

Руками, в браузере на ПК. Подписи — по документации 2026.12, в интерфейсе на русском они
будут переведены (не проверено); важен смысл.

1. Откройте **`http://10.77.10.21/`** (по адресу, не по имени). Мастер: **Create my smart
   home** → имя, логин и пароль (в менеджер паролей) → местоположение дома, страна — Belarus,
   часовой пояс — Europe/Minsk → остальное по вкусу → **Finish**. Найденные устройства
   добавлять не нужно.
2. **Settings → System → Network**, раздел **Network adapter**: снимите **Auto-configure**,
   отметьте оба адаптера — с адресами 10.77.20.10 и 10.77.10.21 → **Save**.
3. Там же, раздел **HTTP server**: включите **Trust X-Forwarded-For**, в **Trusted proxies**
   впишите `10.77.10.24` → **Save**. Home Assistant перезапустится — около минуты.
4. Откройте **`https://ha.home.xionix.xyz/`**, войдите. Home Assistant попросит подтвердить
   новые настройки HTTP — **подтвердите**. На это 5 минут после перезапуска: без
   подтверждения он сам вернёт прежние настройки.

Развилки:

- 5а. Вошли по имени, настройки подтверждены — дальше.
- 5б. **По имени — «400: Bad Request»** — настройки не сохранились или уже откатились:
  откройте `http://10.77.10.21/`, повторите пункты 3–4.
- 5в. **Раздела Network adapter не видно** — включите **Advanced mode** в профиле
  пользователя (значок внизу слева) и вернитесь. Нет и тогда — пропустите пункт 2 и напишите
  мне: этап это не держит, адаптеры понадобятся на этапе 19.
- 5г. **Подтвердить не успели и по адресу тоже не открывается** — подождите 5 минут: вернутся
  прежние настройки, затем пункты 3–4 заново.

### 6. Проверки

```
cd ~/work/dmkulazhenko/homenet
curl --noproxy '*' -s -m 10 -o /dev/null -w 'ha %{http_code}\n' https://ha.home.xionix.xyz/
curl --noproxy '*' -s -m 10 -o /dev/null -w 'http %{http_code} -> %{redirect_url}\n' http://ha.home.xionix.xyz/
services/home-assistant/ha refresh-updates
ssh pve 'qm reboot 121'
sleep 60
for i in $(seq 30); do [ "$(curl --noproxy '*' -s -m 5 -o /dev/null -w '%{http_code}' https://ha.home.xionix.xyz/)" = 200 ] && break; sleep 10; done
curl --noproxy '*' -s -m 10 -o /dev/null -w 'после перезагрузки: ha %{http_code}\n' https://ha.home.xionix.xyz/
services/home-assistant/set-network --show
```

Что это делает: проверяет имя, обращение Supervisor за обновлениями (маршрут по умолчанию —
только через IOT), затем перезагружает VM и показывает, что настройки её пережили.

Проверка: `ha 200`; `http 308 -> https://ha.home.xionix.xyz/`; `Command completed
successfully.`; `после перезагрузки: ha 200`; таблица — как в шаге 3, `ОК: сеть соответствует
дизайну`.

Руками:

| Откуда | Что сделать | Что должно быть |
|---|---|---|
| ПК, браузер | `https://ha.home.xionix.xyz/` | замок без предупреждений, вход проходит |
| Телефон, Wi-Fi `GS` | приложение Home Assistant → адрес `https://ha.home.xionix.xyz` (найденный автоматически не выбирать) → вход | панель открывается |
| Телефон, Wi-Fi выключен, мобильная сеть, туннель `home` включён | открыть приложение | панель открывается |
| То же, туннель выключен | открыть приложение | не подключается |

- 6а. Всё так — дальше.
- 6б. **После перезагрузки VM `ha` не `200`** — `services/home-assistant/set-network --show`:
  если `ha: гостевой агент не ответил` — VM ещё грузится, подождите минуту; иначе пришлите
  мне вывод.
- 6в. **Приложение не подключается дома, а браузер на ПК — да** — проверьте, что телефон
  в `GS`, а не в `GS-IoT` (из IOT прокси недоступен); запишите, что показывает приложение.

### 7. Bluetooth — только если нужен

Пропустите, если Bluetooth-устройств для Home Assistant нет. Нужен — пробросьте адаптер
сервера, как было в тестовой VM:

```
ssh pve 'qm set 121 --usb0 host=0bda:b85b'
```

Home Assistant найдёт адаптер сам (Settings → Devices & services). Сделали — напишите мне при
закрытии.

### 8. Выгрузка

```
cd ~/work/dmkulazhenko/homenet
mkdir -p devices/home-assistant
services/home-assistant/set-network --show | tee devices/home-assistant/network.txt
scripts/snapshot.sh
git status --short
```

Проверка: `rb5009: обновлён …`, `crs310: без изменений`, `ninkear-m7: обновлён …`;
в `git status` — `devices/rb5009/export.rsc`, удалённый `…/qemu-server/100.conf`, новые
`…/qemu-server/121.conf` и `devices/home-assistant/`, и файлы, которые менял я (гайд,
`services/home-assistant/`, `services/reverse-proxy/Caddyfile`, `runbooks/home-assistant.md`,
`inventory.yaml`, `docs/plan.md`).

Напишите «закрываем этап» и одной строкой: какие были развилки (2а–2д, 3а–3г, 5а–5г, 6а–6в),
что показали проверки с телефона и делали ли шаг 7. Остальное я сниму сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 17.

| Проверка | Где |
|---|---|
| Тестовая VM 100 удалена, Home Assistant поставлен с нуля | шаги 1–3; `121.conf` в выгрузке |
| Адрес в IOT закреплён и состоит в `iot-internet`; адрес в MAIN — статический без шлюза | шаг 3: аренда, список, таблица `set-network` |
| Маршрут по умолчанию идёт через IOT, обновления скачиваются | шаг 3: `основной: да` у IOT, шлюза у MAIN нет; шаг 6: `refresh-updates` |
| Открывается по имени из MAIN и через VPN с настоящим сертификатом; приложение подключается | шаг 6: `ha 200` без `-k`, таблица с телефоном |
| Включены оба адаптера; IPv6 на IOT — авто, на MAIN — выключен | шаг 5, пункт 2; таблица `set-network` |
| Firewall Proxmox на интерфейсах VM выключен | `121.conf`: у `net0` и `net1` нет `firewall=1` |

В diff ожидаются:

- `devices/rb5009/export.rsc` — одна новая строка в `/ip dhcp-server lease`: 10.77.20.10,
  `address-lists=iot-internet`, `comment=home-assistant`, `mac-address=BC:24:11:77:20:10`,
  `server=iot`;
- `devices/crs310/export.rsc` — без изменений;
- `devices/ninkear-m7/etc/pve/qemu-server/` — нет `100.conf`, есть `121.conf`;
- `devices/home-assistant/network.txt` — новый файл, вывод шага 8; секретов в нём нет.

## Если что-то не так

- **Команда `ha` в VM:** `services/home-assistant/ha <команда>` — например `ha info`,
  `ha network info`, `ha core logs`, `ha core restart`.
- **Консоль VM:** `ssh -t pve 'qm terminal 121'` — вход `root` без пароля, дальше команды
  `ha …` без префикса; выход — `Ctrl+O`. Или Console у VM 121 в веб-интерфейсе Proxmox.
- **Перезагрузить VM:** `ssh pve 'qm reboot 121'`. Команду `ha host reboot` через скрипт не
  запускать: агент выключится раньше, чем ответит, и скрипт повиснет до тайм-аута.
- **Сеть разъехалась** (после восстановления, смены сетевой карты VM): повторите
  `services/home-assistant/set-network` — он меняет только то, что расходится.
- **`ha` по имени отвечает 400** — Home Assistant не доверяет прокси: шаг 5, пункты 3–4.
  **502** — VM выключена или Home Assistant перезапускается. **404** — в прокси нет блока
  `ha`: шаг 4.
- **Адрес 10.77.20.10 с ПК не открывается** (ping проходит, веб-интерфейс — нет) — это
  ожидаемо: запрос приходит в IOT через роутер, а ответ уходит через интерфейс MAIN мимо
  него, и роутер отбрасывает такое соединение. С ПК — имя `ha` или 10.77.10.21.
- **Порт 8123 закрыт** — так и должно быть: веб-интерфейс на порту 80.

## Откат

Тестовую VM вернуть нельзя: её диски и архивы удалены на шаге 1. Откат — к серверу без Home
Assistant; остальная сеть этапом не затронута.

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'qm stop 121; qm destroy 121 --purge --destroy-unreferenced-disks 1'
ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=home-assistant]'
git checkout services/reverse-proxy/Caddyfile
scp -q services/reverse-proxy/Caddyfile pve:/root/Caddyfile.reverse-proxy
ssh pve 'pct push 124 /root/Caddyfile.reverse-proxy /root/Caddyfile.new && pct exec 124 -- /usr/local/bin/apply-caddyfile /root/Caddyfile.new; rm -f /root/Caddyfile.reverse-proxy'
```

`--purge` уберёт VM и из задания `vzdump` — задание при этом исчезнет целиком (так устроен
Proxmox, когда в задании больше никого нет). `git checkout` возвращает Caddyfile без блока
`ha`, пока этап не закоммичен; после коммита — убрать блок руками.

## Итог применения (2026-12-16)

Владелец прошёл гайд между 14:04 и 14:54 и закрыл этап словами «шаг 7 делал, все прошло по
основным веткам развилок»: ветки 2а, 3а, 5а, 6а без отклонений, шаг 7 (Bluetooth) выполнен,
гайд по ходу не правился. Что снято Claude под `claude` и с ПК в 14:54–15:00:

- **Шаг 1.** `100.conf` на сервере нет, `/var/lib/vz/dump` пуст (изменён в 14:04), на корне
  свободно 83 ГБ. Аренды тестовой VM на роутере нет.
- **Шаг 2.** VM 121 создана в 14:12, конфиг — как в команде (`121.conf` в выгрузке), на
  `net0` и `net1` нет `firewall=1`; процесс `kvm` работает. Распакованного образа
  в `/var/lib/vz/import` не осталось. Задание `backup-011e52ef-127f` — `vmid 121`. Аренда
  10.77.20.10 — `bound`, `host-name=homeassistant`; адрес в `iot-internet` с 14:13.
- **Шаг 3.** `devices/home-assistant/network.txt`: IOT — `enp6s18`, основной, `auto`,
  10.77.20.10/24, шлюз 10.77.20.1; MAIN — `enp6s19`, `static`, 10.77.10.21/24, без шлюза,
  IPv6 `disabled`; «Интернет: хост — да, Supervisor — да»; Core и Supervisor 2026.12.2,
  OS 18.4. Динамической аренды у MAC интерфейса MAIN нет. Счётчик правила «IOT to internet»
  на роутере — 311 пакетов.
- **Шаги 4–5.** `ha` — 200 без `-k`, сертификат `*.home.xionix.xyz` от Let's Encrypt, HTTP —
  `308` на HTTPS; остальные четыре имени — 200. Через прокси отдаётся сам Home Assistant
  (`manifest.json`). Напрямую `http://10.77.10.21/` — 200; тот же запрос с заголовком
  `X-Forwarded-For` — 400: доверен только прокси.
- **Шаг 6.** VM перезагружена в 14:30 (`qmreboot` в журнале задач Proxmox), таблица
  в `network.txt` снята в 14:54 — настройки сети перезагрузку пережили.
  На роутере у клиента `xio-iph` свежее рукопожатие WireGuard, счётчик «VPN to MAIN» не
  нулевой — с проверкой телефона через туннель сходится.
- **Шаг 7.** В `121.conf` — `usb0: host=0bda:b85b`.
- **Шаг 8.** `scripts/snapshot.sh`: в diff — аренда на роутере, нет `100.conf`, есть
  `121.conf`, свитч без изменений, как и ожидалось. `scripts/dns.py check` и `scripts/vpn.py
  check` — «Всё сходится».

Что выяснилось:

- `pvesh set /cluster/backup/<id> --vmid 121` переводит задание на другую VM — пересоздавать
  его не пришлось.
- Интерфейсы в Home Assistant OS на Proxmox (q35) называются `enp6s18` (`net0`) и `enp6s19`
  (`net1`).
- Порт 8123 на VM 121 закрыт (соединение отклоняется), хотя в пробной VM до первого входа он
  отвечал перенаправлением на 80.
- С ПК адрес в IOT: ping проходит, порт 80 — тайм-аут. За одну попытку счётчик «forward —
  drop invalid» на роутере вырос на 9: роутер видит только половину соединения.

Приняты со слов владельца, вывод не записан: мастер первого входа, оба адаптера в Network
adapter и подтверждение настроек HTTP (шаг 5); `refresh-updates` и код 200 после перезагрузки
VM (шаг 6); вход из браузера ПК, приложение на телефоне в `GS` и через туннель `home`, отказ
без туннеля (таблица шага 6). Подписи интерфейса от написанных в шаге 5 не отличались —
замечаний не было.

Проверка, оставшаяся от этапа 13: в 14:54 `uptime` роутера 5 ч 19 мин, `link-downs=0` —
суток нет, переносится дальше (`docs/plan.md`, этап 13).

## Не проверено

- **Действует ли выбор обоих адаптеров** (обнаружение устройств в MAIN) — проверить нечем до
  появления устройств; Matter и Thread — этап 19.
- **Автозапуск VM вместе с сервером** — `onboot: 1` в конфиге есть, сервер после создания VM
  не перезагружался.
- **Первый ночной архив VM 121** — задание переведено, архив появится 2026-12-17 в 03:00.
- **Работа Bluetooth-адаптера в Home Assistant** — проброс в конфиге VM есть; что видит сам
  Home Assistant, Claude не снимал.
- **Интерфейс Home Assistant, приложение на телефоне, VPN** — со слов владельца, см. «Итог
  применения».
