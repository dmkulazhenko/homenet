# Этап 5. SSH по ключам и `scripts/snapshot.sh`

Написан 2026-12-15 под RouterOS 7.25.3 на обоих устройствах. Команды сверены
с manual.mikrotik.com, страницы версии 7.25: `management-tools/ssh`,
`authentication-authorization-accounting/user`, `cli-reference/user/ssh-keys`,
`cli-reference/user/group`, `cli-reference/ip/ssh`, `getting-started/configuration-management`.
Что документация не подтверждает — помечено «(не проверено)» и собрано в конце.

**Применён 2026-12-15.** Выгрузки после этапа — `devices/rb5009/export.rsc`
и `devices/crs310/export.rsc`; что выяснилось — раздел «Итог применения» в конце.

Адреса — из `inventory.yaml` (`setup_net.addresses`), пользователи и ключи — оттуда же
(`readonly_access`, `owner_access`). Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- Вы входите на RB5009 и CRS310 командами `ssh rb5009` и `ssh crs310` — по ключу, без пароля.
- У Claude на обоих устройствах пользователь `claude` только для чтения со своим ключом.
- `scripts/snapshot.sh` одной командой обновляет `devices/rb5009/export.rsc`
  и `devices/crs310/export.rsc`.

## Допущения

- **Вы остаётесь пользователем `admin`**, отдельный именной пользователь не заводится. Ключ —
  ваш существующий `~/.ssh/xio-pc` (ed25519, им же вы ходите на Proxmox). Хотите другой —
  замените путь в блоках шагов 1 и 2.
- **Пользователь Claude — `claude`, группа — `readonly`** с правами `read,ssh`, как в дизайне.
  Ключ — новый `~/.ssh/homenet_claude`, вне репозитория и без пароля: скрипты запускаются без
  вопросов. Кто может читать ваш домашний каталог на ПК, тот может читать конфигурацию
  устройств (без секретов) — менять не может.
- **Пароль `claude` — случайный и нигде не сохраняется.** RouterOS требует пароль при
  создании пользователя; войти по нему нельзя никуда: у группы нет прав `winbox`, `web`,
  `telnet`, `ftp`, `api`, а SSH при наличии ключа пароль не принимает.
- **После шага 2 `admin` по SSH входит только по ключу**: RouterOS отключает вход по паролю
  через SSH тому, у кого есть ключ (`password-authentication=yes-if-no-key`, значение по
  умолчанию). Пароль `admin` остаётся для WinBox и WebFig — это запасной вход.
- **Настройки `/ip ssh` не меняются**: дизайн их не задаёт.
- **Прав `test` у группы `readonly` нет** — по дизайну. Значит, `ping` с самого устройства под
  `claude` недоступен; понадобится — отдельное решение.
- **`snapshot.sh` пишет в прежний `devices/<имя>/export.rsc`**, файл не переименовывается.
  Скрипт приводит концы строк к LF и убирает дату из первой строки — иначе каждый запуск менял
  бы файл.
- **Адреса скрипты берут из `inventory.yaml`** (`readonly_access.address_source`: сейчас
  `setup`), ключи хостов сверяют с `devices/<имя>/known_hosts`. Эти два файла уже лежат
  в репозитории: ключи сняты `ssh-keyscan` и совпали с теми, что вы приняли на этапах 3 и 4.
- **Нужен `yq`** (пакет `go-yq`) — им скрипты читают `inventory.yaml`.
- **В `~/.ssh/config` добавляется блок** с именами `rb5009` и `crs310` и адресами setup-сети.
  Адреса в нём поменяются на этапах 8 и 12 — записано в `docs/plan.md`.
- **Запасной вход проверяется через WebFig** в браузере ПК: WinBox на ПК не установлен,
  а пользователи и пароли у WinBox и WebFig общие. Проверка с макбука через WinBox — по желанию.

## До начала

- Этапы 3 и 4 закрыты. Основной ПК включён в `crs310/ether3`, адрес 192.168.77.x.
- Под рукой пароли `admin` обоих устройств — вводятся в последний раз на шаге 2.
- Бэкап не нужен: добавляются только пользователи и ключи, откат — удалить их.
- Все команды — в терминале основного ПК. Блоки вставляются целиком.

## Шаги

### 1. Подготовка на ПК

Устройства не затрагивает.

```
sudo pacman -S --needed go-yq
```

```
ssh-keygen -t ed25519 -N '' -C claude@homenet -f ~/.ssh/homenet_claude
cat >> ~/.ssh/config <<'EOF'

# homenet: RB5009 и CRS310 по адресам setup-сети (меняются на этапах 8 и 12)
Host rb5009
    HostName 192.168.77.1
Host crs310
    HostName 192.168.77.2
Host rb5009 crs310
    User admin
    IdentityFile ~/.ssh/xio-pc
    IdentitiesOnly yes
EOF
ssh-keygen -y -f ~/.ssh/xio-pc > /dev/null && echo "xio-pc ok"
```

Что это делает: ставит `yq`; создаёт ключ Claude; добавляет в `~/.ssh/config` имена устройств;
проверяет, что ваш ключ читается (если он с паролем — спросит его).

Проверка: последняя строка — `xio-pc ok`; `yq --version` печатает версию.

Если `pacman` не может скачать пакет (`Connection timed out` от `mirrors.manjaro.org`
и `mirrors2.manjaro.org`): эти два зеркала с ПК напрямую не отвечают по TCP, остальной интернет
работает (снято 2026-12-15). Поставьте тот же пакет с зеркала, которое отвечает, — подпись
`pacman` проверит сам:

```
sudo pacman -U https://mirror.datacenter.by/pub/mirrors/manjaro/stable/extra/x86_64/go-yq-4.54.1-1-x86_64.pkg.tar.zst
```

### 2. ⚠ Пользователи и ключи на обоих устройствах

После этого шага `admin` по SSH входит только по ключу. Запасной вход — `admin` с паролем
через WebFig (`http://192.168.77.1/`, `http://192.168.77.2/`) или WinBox.

```
RO_PW=$(openssl rand -hex 16)
for dev in rb5009 crs310; do
  ssh $dev "/user/group/add name=readonly policy=read,ssh; /user/add name=claude group=readonly password=\"$RO_PW\" comment=\"Claude Code, read-only\"; /user/ssh-keys/add user=claude key=\"$(cat ~/.ssh/homenet_claude.pub)\"; /user/ssh-keys/remove [find user=admin]; /user/ssh-keys/add user=admin key=\"$(cat ~/.ssh/xio-pc.pub)\"; /user/print; /user/group/print where name=readonly; /user/ssh-keys/print"
done
```

Что это делает: на каждом устройстве создаёт группу `readonly` и пользователя `claude`, даёт
ему ключ Claude, а `admin` — ваш ключ. Спросит пароль `admin` дважды: сначала RB5009, потом
CRS310. **Терминал не закрывайте до конца шага 3** — в нём лежит `$RO_PW`.

Проверка — для каждого устройства в выводе три таблицы:

- пользователи: `admin` (группа `full`) и `claude` (группа `readonly`);
- группа `readonly`: в политике без восклицательного знака только `ssh` и `read`;
- ключи: две строки — `admin` и `claude`, обе `ed25519`.

Если не получилось:

- **Вместо таблиц — ошибка.** Команды после ошибки не выполнились, ключа у `admin` ещё нет,
  пароль работает. Выполните блок «Пользователь `claude`» из раздела «Откат» и повторите шаг.
  Ошибка повторилась — пришлите мне её текст.
- **Пароль не спрашивает, сразу `Permission denied`.** Ключ `admin` уже установлен, но не
  подходит. Войдите в WebFig под `admin` с паролем, откройте `Terminal` и выполните
  `/user/ssh-keys/remove [find user=admin]` — вход по паролю через SSH вернётся.

### 3. Проверка входа

```
cd ~/work/dmkulazhenko/homenet
for dev in rb5009 crs310; do
  echo "== $dev"
  ssh -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no $dev /system/identity/print
  scripts/ros.sh $dev /system/identity/print
  scripts/ros.sh $dev "/system/identity/set name=$dev"
done
for ip in 192.168.77.1 192.168.77.2; do
  ssh -F /dev/null -o BatchMode=yes -o PubkeyAuthentication=no -o PreferredAuthentications=none admin@$ip
  ssh -F /dev/null -o BatchMode=yes -o PubkeyAuthentication=no -o PreferredAuthentications=none claude@$ip
done
echo $RO_PW
```

Что это делает: входит под `admin` и под `claude` по ключу; под `claude` пробует изменить имя
устройства на то же самое; спрашивает у устройств, какие способы входа они предлагают; печатает
пароль `claude` для проверки в браузере.

Ожидаемое:

- под каждым `== имя` — две строки `name: имя` (вход `admin` и вход `claude`) и отказ на третью
  команду, вида `not enough permissions` (точный текст не проверен);
- четыре строки `Permission denied (publickey).` — без слова `password` в скобках.

Затем в браузере ПК откройте `http://192.168.77.1/` и `http://192.168.77.2/`:

- логин `claude`, пароль — последняя строка вывода: **вход отклонён**;
- логин `admin` со своим паролем: **вход работает**.

После этого терминал можно закрыть — пароль `claude` больше не нужен.

Если видите другое:

- **`claude` смог сменить имя** (ошибки нет) или **WebFig пустил `claude`** — пришлите мне
  вывод `ssh rb5009 /user/group/print`; дальше не идите.
- **В скобках есть `password`** у `admin` или `claude` — пришлите мне вывод
  `ssh rb5009 /ip/ssh/print`.
- **`ros.sh: ...`** — текст ошибки говорит, чего не хватает. `Host key verification failed`
  значит, что у устройства сменился ключ хоста (так бывает после сброса). Сверьте отпечаток
  из сообщения с `ssh rb5009 /ip/ssh/print` (`host-key-fingerprint`) и перезапишите файл:
  `ssh-keyscan -t ed25519 192.168.77.1 2>/dev/null | sed 's/^[^ ]*/rb5009/' > devices/rb5009/known_hosts`
  (для свитча — `192.168.77.2` и `crs310`).

### 4. Выгрузка скриптом

```
cd ~/work/dmkulazhenko/homenet
scripts/snapshot.sh
scripts/snapshot.sh
for dev in rb5009 crs310; do
  diff <(ssh $dev /export | tr -d '\r' | tail -n +2) <(tail -n +2 devices/$dev/export.rsc) && echo "$dev - export под claude совпадает с export под admin"
done
git status --short
```

Что это делает: дважды снимает выгрузку под `claude`; сравнивает её с выгрузкой под `admin`;
показывает изменённые файлы.

Ожидаемое:

- первый запуск: `rb5009: обновлён …`, `crs310: обновлён …`; второй: оба `без изменений`;
- две строки `… совпадает с export под admin`;
- в `git status` среди изменённых — `devices/rb5009/export.rsc` и `devices/crs310/export.rsc`;
  файлов ключей в списке нет.

Если `diff` что-то напечатал — прав `read` для полной выгрузки не хватает. Пришлите мне этот
вывод: по плану этап на этом останавливается, варианты предложу я.

Напишите «закрываем этап» — содержимое выгрузок и всё остальное я проверю сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 5.

| Проверка | Где |
|---|---|
| Вход по SSH под обоими пользователями на оба устройства — по ключу | шаг 3, строки `name:` |
| `claude`: export выполняется, изменяющая команда отклоняется | шаги 3 и 4 |
| `claude`: вход по паролю закрыт — SSH, WinBox, WebFig | шаг 3: `(publickey)`, WebFig; политика группы — шаг 2 |
| Прав `read,ssh` хватает для export (не проверено) | шаг 4, `diff` с выгрузкой под `admin` |
| `snapshot.sh` пишет в `devices/`, повторный запуск файлы не меняет | шаг 4 |
| В выгрузках нет секретов, приватные ключи вне репозитория | `git status` в шаге 4; diff читаю я |
| Вход `admin` по паролю остаётся запасным | шаг 3, WebFig |
| Пользователь записан в `inventory.yaml` | уже записано, `readonly_access` |

В diff выгрузок ожидается (смотреть `git diff --ignore-cr-at-eol devices/`, иначе из-за смены
концов строк изменённым покажется весь файл):

- первая строка без даты: `# by RouterOS 7.25.3`;
- новая секция `/user group` со строкой `add name=readonly policy=…`;
- новая секция `/user ssh-keys` с двумя публичными ключами — `claude` и `admin` (исправлено по
  факту применения: на 7.25.3 публичные ключи в выгрузку попадают). Публичные ключи — не секрет.

Последний пункт — выгрузка: `scripts/snapshot.sh` из шага 4.

## Откат

Пользователь `claude` (можно и до завершения шага 2; блок безопасно повторять):

```
for dev in rb5009 crs310; do
  ssh $dev ':do {/user/ssh-keys/remove [find user=claude]} on-error={}; /user/remove [find name=claude]; /user/group/remove [find name=readonly]'
done
```

Ключ `admin` — после этого SSH снова спрашивает пароль:

```
for dev in rb5009 crs310; do
  ssh $dev '/user/ssh-keys/remove [find user=admin]'
done
```

Если SSH недоступен — те же команды (текст в кавычках) выполняются в `Terminal` WebFig или
WinBox под `admin` с паролем.

На ПК:

```
rm ~/.ssh/homenet_claude ~/.ssh/homenet_claude.pub
cd ~/work/dmkulazhenko/homenet
git checkout devices/rb5009/export.rsc devices/crs310/export.rsc
```

Блок `# homenet: …` в конце `~/.ssh/config` удаляется руками. `go-yq` можно оставить.

## Итог применения (2026-12-15)

Владелец прошёл гайд и о расхождениях не сообщал; единственная заминка — шаг 1, зеркала
Manjaro. Что снято с устройств под `claude` через `scripts/ros.sh` и видно из выгрузок:

- **Шаг 1.** `pacman -S go-yq` не скачал пакет: `mirrors.manjaro.org` и `mirrors2.manjaro.org`
  с ПК напрямую не отвечают по TCP 80/443 (ping проходит, остальной интернет работает).
  Запасной путь добавлен в шаг; `go-yq 4.54.1` установлен.
- **Пользователи.** На обоих устройствах: `admin` (группа `full`) и `claude` (группа
  `readonly`, комментарий `Claude Code, read-only`) — параметр `comment` у `/user/add` работает.
  Политика группы: `ssh,read`, всё остальное с `!`, включая `write`, `winbox`, `web`,
  `sensitive`, `reboot`.
- **Ключи.** По одному ключу ed25519 у `claude` и у `admin`; отпечатки совпадают с
  `~/.ssh/homenet_claude.pub` и `~/.ssh/xio-pc.pub` на ПК (значения — `inventory.yaml`).
  `/user/ssh-keys/add key=…` на 7.25.3 работает, загружать файл не понадобилось.
- **Вход по паролю через SSH закрыт.** Оба устройства отвечают `Permission denied (publickey)`
  и для `admin`, и для `claude`; для несуществующего пользователя —
  `(publickey,password)`. Настройки `/ip ssh` заводские, `password-authentication=yes-if-no-key`.
- **Вход по ключу.** `claude` — проверено: все чтения этого раздела сделаны под ним. `admin` —
  по `last-logged-in` на устройствах: входы на RB5009 и CRS310 с разницей в секунду, уже после
  установки ключей.
- **Прав `read,ssh` для `/export` хватает.** Выгрузка под `claude` содержит все строки
  выгрузок, снятых под `admin` на этапах 3 и 4, и новые секции. Прямое сравнение с выгрузкой
  под `admin` (шаг 4) делал владелец.
- **Выгрузка.** Diff с этапами 3 и 4 — ровно ожидаемый: первая строка без даты, секция
  `/user group` (`add name=readonly policy="ssh,read,!local,…"`) и секция `/user ssh-keys`
  с двумя публичными ключами. Пользователей и паролей в выгрузке нет. Повторный запуск
  `snapshot.sh` через пять часов после первого файлы не изменил.
- **Вне репозитория:** приватный ключ `~/.ssh/homenet_claude` (права `600`); блок `homenet`
  в `~/.ssh/config` на месте.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: отказ на
изменяющую команду под `claude` (шаг 3; политика группы `!write` снята с устройств), проверки
в WebFig — отказ `claude` и вход `admin` по паролю, строки «совпадает с export под admin»
в шаге 4.

## Не проверено

Часть закрыта применением — см. «Итог применения». Осталось без ответа:

- точный текст отказа на изменяющую команду под `claude`: при применении не записан;
- отменяет ли ошибка в цепочке команд, переданной через SSH, остальные команды цепочки:
  ошибок при применении не было.
