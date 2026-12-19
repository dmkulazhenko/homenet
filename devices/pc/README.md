# ПК (`pc`, имя хоста `xio`)

Железо, сеть и роль в доме — `inventory.yaml`, `devices.pc`; сон, Wake-on-LAN и Sunshine —
`runbooks/pc-remote.md`. Здесь — ориентиры для настройки самой системы: что где лежит и что
неочевидно. Конфиги ПК в репозиторий не копируются: сессия идёт на этом же ПК, всё читается
на месте.

## Как смотреть и что можно

- `config-dump` печатает все отслеживаемые конфиги подряд, с путём перед каждым файлом
  (около 4300 строк — в файл и `grep`, не в разговор). Что отслеживается — массив `ROOTS`
  в самом скрипте (`/usr/local/bin/config-dump`), файлы с секретами отсекает `EXCLUDE`. Новый
  конфиг, за которым стоит следить, добавляется в `ROOTS`.
- `sudo` спрашивает пароль. Всё, что под root — `/etc`, `/usr/local/bin`, `pacman`, системные
  службы, — применяет владелец; читается почти всё и без root.
- Конфиги в домашнем каталоге не под git, снимков системы (timeshift и т. п.) нет: откат
  правки — только копия файла, сделанная перед ней.
- В `~/work` рядом лежат рабочие проекты владельца — к этому репозиторию не относятся.

## Система

- **Manjaro, ветка stable.** Ядра `linux618` (текущее) и `linux612`. UEFI, Secure Boot выключен,
  GRUB с os-prober; Windows — на том же NVMe.
- **Диск:** один NVMe, пополам: Windows (NTFS, не монтируется) и Manjaro — `/` ext4 без
  отдельного `/home`, swap 64 ГБ с `resume=` в параметрах ядра; `/tmp` — tmpfs.
- **NVIDIA:** открытые модули ядра `linuxNNN-nvidia-open` (mhwd `video-nvidia`), модули
  в initramfs, `nvidia-drm.modeset=1`. Новое ядро ставится вместе со своими `-nvidia-open`
  и `-headers`.
- **Пакеты:** `pacman` и `pamac`, AUR — `yay`; сторонний репозиторий один — `lizardbyte`
  (Sunshine). snapd включён, но snap-пакетов нет; flatpak нет. Python — `uv` (утилиты
  в `~/.local/bin`), Node — `fnm`, Rust — `rustup`.
- **Локаль:** язык `en_US`, форматы `ru_RU`, часовой пояс Europe/Minsk; раскладка `us,ru`,
  переключение Alt+Shift.
- **Сон и блокировка:** сам ПК не засыпает (`IdleAction=ignore`); экран блокируется через
  20 минут простоя и гаснет ещё через минуту — время задаёт скрипт `caffeine`, он же это
  отключает (Mod+c); блокировщик — `coollock` (i3lock-color) через `xss-lock`.
- **Службы:** системные — NetworkManager, sshd, docker, nordvpnd, bluetooth, cups, avahi,
  apparmor, cronie; пользователя — Sunshine, PipeWire с WirePlumber. Служба `ufw` включена,
  но сам ufw выключен (`ENABLED=no`).
- **Приложение NordVPN** (`nordvpn-bin`) — отдельная вещь, не домашний прокси
  (`services.wireproxy`): включается вручную из polybar, обычно отключено, Meshnet не используется.
  Подключённое, оно уводит через себя весь трафик ПК.

## Рабочий стол

- **Сеанс:** LightDM (slick-greeter) → i3 на X11. Конфиг i3 — `~/.i3/config`, не
  `~/.config/i3`. Вокруг него: polybar, picom, rofi и dmenu, greenclip, flameshot, autorandr.
- **Терминал:** ghostty, zsh без фреймворка (starship, zoxide, fzf; `ls` — это `eza`,
  `cat` — это `bat`), tmux. Редактор — Zed (`zeditor`), по SSH — vim; git — lazygit и delta,
  коммиты подписываются GPG.
- **Оформление:** везде Catppuccin Mocha и шрифт JetBrainsMono Nerd Font — новое оформлять
  так же.
- **Мониторы:** DP-4 — Xiaomi Mi Monitor 2560×1440, 240 Гц, основной, справа; DP-0 — Philips
  242S1 1920×1080, 75 Гц, слева. Раскладку применяет autorandr, после неё хуки из
  `~/.config/autorandr/postswitch.d/` перезапускают polybar и обои. Имена выходов зашиты
  в `polybar/launch.sh`, хуке обоев и `sunshine.conf` — при смене монитора или порта править
  все три.
- **Виджеты polybar** — `~/.config/polybar/scripts/`. Два похожих: `vpn` — приложение NordVPN
  на ПК, `proxy` — домашний прокси (`runbooks/wireproxy.md`, «Проверить»); подпись `proxy`
  берёт из `inventory.yaml` этого репозитория, путь к нему записан в `proxy.sh`.
- **Звук:** PipeWire (с pipewire-pulse); устройство по умолчанию — USB-гарнитура MCHOSE V9
  Turbo+. Bluetooth — наушники HUAWEI FreeClip 2.
- **Периферия:** клавиатура ATK Hex80 и мышь WLMOUSE Beast X Pro 8K — правило udev
  `99-devices-rw.rules` открывает их веб-настройщикам, чувствительность мыши задаёт
  `set-mouse-sensetivity`. Веб-камера Razer Kiyo Pro — правило udev `90-kiyo-pro.rules`,
  служба `kiyo-pro-apply` и скрипт `webcam` возвращают ей настройки при подключении.
- **Свои скрипты** — `/usr/local/bin` (владелец root): `caffeine`, `coollock`, `webcam`,
  `ask` (вопрос из скрипта: rofi на рабочем столе, терминал по SSH), `clip-menu`,
  `set-keyboard-layout`, `set-mouse-sensetivity`, `config-dump`. Горячие клавиши к ним —
  в конце `~/.i3/config`.
- **Вход с макбука по SSH** учтён в конфигах: без `$DISPLAY` редактор — vim, вопросы `ask`
  идут в терминал, lazygit копирует через OSC 52; `claude --tm` запускает Claude Code
  в сеансе tmux с именем по каталогу.

## Не сходится

- `~/.config/sunshine/apps.json`, приложение «Low Res Desktop», переключает выход `HDMI-1` —
  такого выхода нет (есть DP-0 и DP-4), команда не сработает.
