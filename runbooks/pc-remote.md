# ПК из отъезда: разбудить и открыть Sunshine

Как устроено — `docs/design.md`, «VPN» (Wake-on-LAN); факты — `inventory.yaml`,
`services.wake-on-lan`, `services.sunshine`, `devices.pc`.

Кнопка и скрипт заведены, но само пробуждение не проверялось: ПК не усыпляли и не выключали.
Проверить можно в любой день — «Проверка пробуждения».

## Коротко

1. Перед отъездом ПК усыпить (`systemctl suspend`) или оставить включённым. Выключенный ПК
   после включения стоит на экране входа, и Sunshine на нём не запущен.
2. Телефон: WireGuard, профиль `home`.
3. Home Assistant → устройство Wake on LAN → **Press**.
4. Через 20–30 секунд Moonlight → `pc.home.xionix.xyz` → **Desktop**. На экране блокировки
   пароль вводится с клавиатуры Moonlight (касание тремя пальцами).
5. Закончили — в терминале на ПК `systemctl suspend`: поток оборвётся, ПК уснёт.

## Home Assistant или сервер лежит

Скрипт на роутере, от сервера Proxmox не зависит. Через VPN в Safari:
`https://router.home.xionix.xyz/` (предупреждение о сертификате — норма) → `admin` →
**System → Scripts** → `wake-pc` → **Run Script**. То же из терминала WebFig, WinBox или SSH:

```
/system/script/run wake-pc
```

Дома в Wi-Fi без VPN Safari на телефоне грузил это имя бесконечно, пока на телефоне не
выключили опцию «Помощь с подключением» (настройки Wi-Fi). Повторится — включить VPN или
открыть `https://10.77.10.1/`.

## Не просыпается

| Что видно | Что делать |
|---|---|
| От кнопки не проснулся | Запустить скрипт роутера. Проснулся — в Home Assistant у записи Wake on LAN (**Configure**, шестерёнка) проверить **Broadcast address**: `10.77.10.255` |
| Ни от кнопки, ни от скрипта | Дело в ПК. Дома: `sudo ethtool enp4s0 \| grep -i wake-on` — нужно `Wake-on: g`; `nmcli -f 802-3-ethernet.wake-on-lan connection show "Wired connection 1"` — `magic`; `cat /sys/class/net/enp4s0/device/power/wakeup` — `enabled`. Не так — «Восстановить с нуля», шаг 1. У спящего ПК должен гореть индикатор порта 3 на свитче: не горит — карта во сне без питания |
| Проснулся, Moonlight его видит, поток не стартует | `https://pc.home.xionix.xyz:47990/` → **Troubleshooting → Restart Sunshine** |
| Moonlight не находит ПК | В Safari `https://pc.home.xionix.xyz:47990/`: страница входа Sunshine есть — добавить компьютер в Moonlight ещё раз; нет и её — проверить, что VPN подключён (`https://ha.home.xionix.xyz/` открывается?) |
| Поток рвётся или рассыпается | В настройках Moonlight снизить битрейт (5–10 Мбит/с) и разрешение (720p) |
| ПК был выключен, а не спал | Включается ли он по сети — `inventory.yaml`, `devices.pc.wake_on_lan`. Если включился: Sunshine появится только после входа в систему; загрузится тот пункт GRUB, что выбирали последним. Не включается — BIOS, «Проверка пробуждения», шаг 3 |
| ПК просыпается сам, без команды | Записать время и снять `journalctl -k -b \| grep -i 'PM: suspend'` — когда засыпал и просыпался. Причина заранее неизвестна |

Доходит ли пакет до ПК, дома показывает приёмник. Запускается в терминале включённого ПК,
печатает каждый magic packet для него, остановка — Ctrl+C:

```
sudo python3 -c '
import socket
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.ntohs(3)); s.bind(("enp4s0", 0))
m = b"\xff" * 6 + bytes.fromhex("10ffe02e11d9") * 16
while True:
    f = s.recv(2000)
    if m in f: print("magic packet: от", f[6:12].hex(":"), "тип", f[12:14].hex(), flush=True)
'
```

Норма: после кнопки Home Assistant — строка `от bc:24:11:77:10:21 тип 0800` (его интерфейс
MAIN), после скрипта роутера — `от 38:32:7a:55:a6:c5 тип 0842`. Кнопка нажата, а строки нет —
пакет ушёл не в MAIN: **Broadcast address**, первая строка таблицы.

## Новое устройство с Moonlight

Устройство — в домашней сети или с включённым VPN. Moonlight → добавить компьютер вручную →
`pc.home.xionix.xyz` → появится PIN. На ПК: `https://localhost:47990/` → **PIN** → PIN и имя
устройства (как у клиента VPN: `xio-iph`). Список привязанных — `services.sunshine.clients`
в `inventory.yaml`; отвязать — там же, **Troubleshooting**.

Кнопка «Wake» в самом Moonlight через VPN ПК не будит — пользуйтесь кнопкой Home Assistant.

## Проверка пробуждения

Не делалась ни разу. Отвечает на четыре вопроса: просыпается ли спящий ПК от кнопки и от
скрипта; включается ли выключенный; открывается ли Sunshine через VPN из мобильной сети;
стартует ли поток после сна без перезапуска Sunshine.

До начала:

- iPhone: Home Assistant, WireGuard (профиль `home`) и Moonlight, в котором ПК уже добавлен;
  мобильная сеть работает.
- Под рукой: пароль входа в ПК, пароль `admin` роутера, логин и пароль веб-интерфейса
  Sunshine.
- ПК усыпляется и выключается — этот файл и Claude Code в это время недоступны. Шпаргалку
  сфотографировать или открыть файл на макбуке. Перед шагом 3 сохранить работу.
- Не проснулся — короткое нажатие кнопки питания или клавиша на клавиатуре; дальше
  «Не просыпается».
- По желанию, пока ПК включён: приёмник из «Не просыпается», затем кнопка и скрипт с телефона
  — две строки. Так доставка пакета проверена отдельно от самого пробуждения.

### Шпаргалка

Телефон — **Wi-Fi выключен**, мобильная сеть и VPN `home`; так до конца шага 3.

| Шаг | На ПК | На телефоне | Что должно произойти |
|---|---|---|---|
| 1 | `systemctl suspend`, подождать 30 с после того, как погас экран | Home Assistant → кнопка **Press**; через 20–30 с Moonlight → **Desktop** | ПК проснулся; в Moonlight — экран блокировки, пароль вводится (клавиатура — касание тремя пальцами) |
| 2 | `systemctl suspend`, подождать 30 с | Safari → `https://router.home.xionix.xyz/` → System → Scripts → `wake-pc` → Run Script | ПК проснулся |
| 3 | сохранить работу, `systemctl poweroff`, подождать минуту после выключения | Home Assistant → кнопка; за минуту ничего — скрипт роутера | включился сам или нет — запомнить |

### 1. ⚠ Сон → кнопка Home Assistant → Sunshine

По шпаргалке, строка 1. Разблокировать ПК через Moonlight (или с клавиатуры), выйти из потока.

- Проснулся, рабочий стол в Moonlight есть — дальше.
- **Не проснулся за минуту** — запустить скрипт роутера (строка 2). Проснулся — дело в кнопке
  («Не просыпается», первая строка); нет — разбудить клавишей и смотреть «Не просыпается».
- **Проснулся, Moonlight видит ПК, но поток не стартует** — в Safari
  `https://pc.home.xionix.xyz:47990/` → **Troubleshooting → Restart Sunshine**, повторить.
  Запомнить: поток после сна сам не поднимается, это чинится отдельно.

### 2. ⚠ Сон → скрипт роутера

По шпаргалке, строка 2.

- Проснулся — дальше.
- **От кнопки в шаге 1 проснулся, а от скрипта нет** — после проверки снять на ПК
  `ssh rb5009 '/system/script/print detail; /log/print where topics~"script"'`: есть ли
  скрипт и чем кончился запуск.

### 3. ⚠ Выключенный ПК

Claude Code закроется. По шпаргалке, строка 3.

- **Включился** — меню GRUB, затем экран входа LightDM. Sunshine до входа в систему
  недоступен — это ожидаемо. Войти.
- **Не включился ни от кнопки, ни от скрипта** — включить кнопкой питания. Это тоже итог.
  Нужно, чтобы включался: в BIOS (Del при старте) — **Settings → Platform Power → ErP:
  Disabled** и **Wake on LAN: Enabled** **(не проверено)**, загрузиться в Manjaro, выключить
  командой `systemctl poweroff` и повторить строку 3 один раз. Подсказка: если у выключенного
  ПК не горит индикатор порта 3 на свитче, карта обесточена — это и есть ErP.

### После проверки

Wi-Fi на телефоне включить, VPN выключить; Claude Code — `claude --continue`.

Итог — в `inventory.yaml`, `devices.pc.wake_on_lan` и `services.wake-on-lan.status`: шаги 1
и 2 — проснулся или нет; шаг 3 — включился или нет, менялся ли BIOS; пришлось ли перезапускать
Sunshine. Оговорку о непроверенном пробуждении тогда убрать из начала этого файла и из
`docs/design.md`. Запуски скрипта видны в журнале роутера:

```
ssh rb5009 '/log/print where message~"wake-pc"'
```

## Восстановить с нуля

Четыре части, по порядку. MAC ПК — `devices.pc.mac`; при другой сетевой карте заменить его
в шагах 2 и 3 и в приёмнике, имя `enp4s0` — в шаге 1 и в приёмнике.

### 1. ПК: Wake-on-LAN в NetworkManager

В терминале ПК, блок целиком; сеть мигнёт на секунду **(не проверено: настройка на ПК стояла
заранее, первая строка здесь не применялась)**:

```
sudo nmcli connection modify "Wired connection 1" 802-3-ethernet.wake-on-lan magic && sudo nmcli connection up "Wired connection 1"
sudo ethtool enp4s0 | grep -i 'wake-on'
cat /sys/class/net/enp4s0/device/power/wakeup
```

Проверка: `Supports Wake-on:` содержит `g`, `Wake-on: g`, последняя строка — `enabled`.
В `Supports Wake-on` нет `g` — карта или драйвер не умеют, дальше идти незачем.

### 2. Роутер: скрипт `wake-pc`

В терминале ПК под владельцем (`ssh rb5009` — вход `admin`), блок целиком: заводит скрипт
заново и один раз запускает, включённому ПК пакет безвреден.

```
ssh rb5009 '/system/script/remove [find name=wake-pc]; /system/script/add name=wake-pc comment="Wake-on-LAN: pc" policy=read,write,test source="/tool/wol interface=vlan10-main mac=10:FF:E0:2E:11:D9; :log info \"wake-pc: magic packet sent to pc\""'
ssh rb5009 '/system/script/run wake-pc; /system/script/print detail where name=wake-pc; /log/print where message~"wake-pc"'
```

Проверка: скрипт в выводе есть, флага `I` нет; в журнале строка
`wake-pc: magic packet sent to pc`. На `run-count` не смотреть: он остаётся 0, запуск виден
только по журналу.

### 3. Home Assistant: кнопка

Руками, в браузере, `https://ha.home.xionix.xyz/`:

1. **Settings → Devices & services → Add integration → Wake on LAN**.
2. **MAC address** — `10:FF:E0:2E:11:D9`; **Broadcast address** — `10.77.10.255`;
   **SecureOn password** и **Broadcast port** — пустые. **Submit**.
3. Появилась запись `Wake on LAN 10:ff:e0:2e:11:d9` с одним устройством и кнопкой. По желанию:
   переименовать устройство в «ПК» и добавить кнопку на панель (**Add to dashboard**).

Проверка: приёмник из «Не просыпается», **Press** — строка с типом `0800`. Без адреса
рассылки пакет уходит через интерфейс IOT, мимо ПК.

### 4. Moonlight и Sunshine

Сам Sunshine (пакет, служба пользователя, `~/.config/sunshine/sunshine.conf`) в репозитории
не описан — что должно получиться, записано в `services.sunshine`. Клиенты привязываются
к нему заново по PIN — «Новое устройство с Moonlight», каждый из `services.sunshine.clients`.

Проверка: в Moonlight → `pc.home.xionix.xyz` → **Desktop** — виден рабочий стол.
