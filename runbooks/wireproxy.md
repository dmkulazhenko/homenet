# Прокси в NordVPN: пользование, сервер, обновление

Как устроено — `docs/design.md`, «Прокси в NordVPN». Здесь — как с ним работать. Как контейнер
создавался — `guides/21-wireproxy.md`.

## Коротко

- Контейнер 123 `wireproxy` на сервере Proxmox, адрес 10.77.10.23, имя
  `proxy-nord.home.xionix.xyz` (`inventory.yaml`, `services.wireproxy`). В нём wireproxy:
  клиент WireGuard к одному серверу NordVPN, целиком в пространстве пользователя.
- **HTTP-прокси — порт 3128, SOCKS5 — порт 1080**, без пароля. Доступны из MAIN и через
  домашний VPN; из IOT и из интернета закрыты firewall роутера.
- Страница состояния — `http://proxy-nord.home.xionix.xyz:9080/metrics`: сервер, время
  последнего handshake, счётчики. Ключей в ней нет.
- Конфиг привязан к одному серверу NordVPN (сейчас `pl320`, `inventory.yaml`,
  `services.wireproxy.nord_server`): недоступен сервер — недоступен прокси. Сервер меняется
  одной командой (ниже).
- Ключ NordVPN — на ПК в `secrets/nordvpn-wg.conf` и в контейнере, других копий нет.
  В репозиторий и в разговор с Claude он не попадает.
- **Основной ПК и Claude Code ходят через этот же прокси** (`HTTPS_PROXY` в
  `~/.claude/settings.json`): лежит сервер или контейнер — Claude Code не отвечает. Своего
  wireproxy на ПК больше нет — см. «Если прокси лежит».
- Входа по SSH в контейнер нет: всё делается с сервера через `pct`. Команды ниже — с ПК,
  запускает владелец. Claude проверяет прокси снаружи: `services/wireproxy/probe`
  и `services/wireproxy/nord-server list`.

| Где в контейнере | Что |
|---|---|
| `/etc/wireproxy/wireproxy.conf` | порты прокси; копия файла из репозитория, без секретов |
| `/etc/wireproxy/nordvpn.conf` | туннель: ключ, сервер, DNS (root и `wireproxy`); кладёт `nord-server` |
| `/usr/local/bin/wireproxy` | бинарник из релиза на GitHub |
| `/var/log/messages` | журнал, строки с меткой `wireproxy` (до 2 МБ и три старые копии) |

## Как пользоваться

| Где | Что вписать |
|---|---|
| Браузер, FoxyProxy | HTTP, `proxy-nord.home.xionix.xyz`, порт 3128 (или SOCKS5, порт 1080); Global Exclude — `*.home.xionix.xyz, 10.77.0.0/16` |
| `curl` | `-x http://proxy-nord.home.xionix.xyz:3128` или `-x socks5h://proxy-nord.home.xionix.xyz:1080` |
| Программа с переменными окружения | `HTTPS_PROXY=http://proxy-nord.home.xionix.xyz:3128`, `NO_PROXY=.home.xionix.xyz,10.77.0.0/16,localhost,127.0.0.1` |
| Claude Code на ПК | `~/.claude/settings.json`, раздел `env`: `HTTPS_PROXY` — тот же адрес; после правки Claude Code перезапустить |

- **Домашние имена и адреса — всегда мимо прокси.** Через прокси они не откроются: имя
  резолвится в серый адрес, и запрос уходит в сеть NordVPN.
- Для SOCKS5 имена должен резолвить прокси: в `curl` — `socks5h://`, а не `socks5://`; Chrome
  делает так всегда, в Firefox — галочка Proxy DNS. Иначе имя спросит само устройство — мимо
  NordVPN.
- Через VPN извне — то же самое, по тому же имени.
- Ограничения wireproxy 1.1.3: по нешифрованному `http://` HTTP-прокси пропускает только GET
  (HTTPS и SOCKS5 — без ограничений); UDP через SOCKS5 — см. `inventory.yaml`,
  `services.wireproxy`.

## Проверить

```
cd ~/work/dmkulazhenko/homenet
services/wireproxy/probe
```

Пять строк `ok` и `Всё в порядке.` — туннель жив, оба прокси выходят через NordVPN, имена
резолвятся через туннель. Строки `НЕ ТАК`:

- **«страница состояния не отвечает»** — контейнер или служба не работают:
  `ssh pve 'pct status 123; pct exec 123 -- rc-service wireproxy status'`.
- **«handshake ещё не было»** или **«последний handshake … с назад»** — сервер NordVPN не
  отвечает: сменить сервер (ниже). Не помогло на двух серверах — NordVPN не принимает ключ
  (ниже, «Сменить ключ»).
- **«запрос не прошёл»** при живом туннеле — журнал:
  `ssh pve 'pct exec 123 -- grep wireproxy /var/log/messages' | tail -30`.

В журнале `Received handshake response` раз в две минуты — норма. В нём же имена сайтов,
к которым ходили через SOCKS5 (`Resolving address for …`).

## Сменить сервер NordVPN

```
cd ~/work/dmkulazhenko/homenet
services/wireproxy/nord-server list                 # что советует NordVPN (Польша)
services/wireproxy/nord-server set                  # лучший сервер той же страны (Польша)
services/wireproxy/nord-server set pl128            # или конкретный
services/wireproxy/nord-server set --country de     # или другая страна
services/wireproxy/probe
```

`set` собирает файл туннеля (ключ — из `secrets/nordvpn-wg.conf`, сервер и его публичный
ключ — из открытого API NordVPN), кладёт его в контейнер и перезапускает службу; открытые
через прокси соединения рвутся — **в том числе сессии Claude Code**: запускать из обычного
терминала, а если Claude Code после этого не отвечает — перезапустить его. Новый сервер
записать в `inventory.yaml` (`services.wireproxy.nord_server`). `set --dry-run` показывает
файл без ключа и ничего не меняет.

## Сменить ключ NordVPN

Ключ у учётной записи один на все серверы; меняется он редко (смена пароля, отзыв доступа).
Свежий конфиг — в кабинете NordVPN, ручная настройка WireGuard. Положить его в
`secrets/nordvpn-wg.conf` (права 600) и выполнить `services/wireproxy/nord-server set`.

## Изменить порты или конфиг

Правится `services/wireproxy/wireproxy.conf` (и `inventory.yaml`, `services.wireproxy.ports`),
применяется блоком «Обновить» ниже. Перезапуск с негодным конфигом служба отвергает —
работает прежний.

## Обновить wireproxy и Alpine

Само ничего не обновляется. Раз в несколько месяцев или по известной уязвимости. Новая версия
wireproxy — сначала две строки в `services/wireproxy/install.sh`: `VERSION` и `SHA256`
(сумма файла `wireproxy_linux_amd64.tar.gz` из `checksums.txt` релиза на
github.com/windtf/wireproxy).

```
cd ~/work/dmkulazhenko/homenet
scp -qr services/wireproxy pve:/root/
ssh pve 'bash -s' <<'EOF'
set -eu
ID=123; D=/root/wireproxy
pct exec $ID -- mkdir -p $D </dev/null
for f in install.sh wireproxy.conf wireproxy.initd set-wg-config wireproxy_linux_amd64.tar.gz; do
    [ ! -s $D/$f ] || pct push $ID $D/$f $D/$f
done
pct exec $ID -- sh $D/install.sh </dev/null
pct exec $ID -- rm -rf $D </dev/null
rm -rf $D
EOF
services/wireproxy/probe
```

`install.sh` обновляет пакеты Alpine, ставит бинарник записанной версии, заново кладёт службу
и конфиг и перезапускает службу; файл с ключом не трогает. Если в `services/wireproxy/` на ПК
лежит скачанный архив релиза, берётся он, а не GitHub. Проверка: строка `=== wireproxy,
version …`, затем `probe` — `Всё в порядке.` Новую версию записать в `inventory.yaml`
(`services.wireproxy.software`).

## Если прокси лежит

Своего прокси на ПК нет (удалён на этапе 21), поэтому вместе с домашним прокси пропадает
и Claude Code. Сначала — без него:

```
cd ~/work/dmkulazhenko/homenet
ssh pve 'pct status 123; pct exec 123 -- rc-service wireproxy status'
ssh pve 'pct start 123'                               # контейнер остановлен
ssh pve 'pct exec 123 -- rc-service wireproxy restart'   # служба не работает
services/wireproxy/probe
```

Контейнер и служба работают, а `probe` говорит про handshake — сменить сервер (выше).

Лежит сам сервер, а Claude Code нужен, чтобы его чинить, — временный прокси прямо на ПК.
Пакет `wireproxy` на ПК остался, ключ и сервер он берёт из `secrets/nordvpn-wg.conf`
**(не проверено:** с настоящим ключом так не запускалось, проверен только разбор конфига):

```
cd ~/work/dmkulazhenko/homenet
printf 'WGConfig = %s\n\n[http]\nBindAddress = 127.0.0.1:25345\n' "$PWD/secrets/nordvpn-wg.conf" > /tmp/wireproxy-pc.conf
sed -i 's|http://proxy-nord.home.xionix.xyz:3128|http://127.0.0.1:25345|' ~/.claude/settings.json
wireproxy -c /tmp/wireproxy-pc.conf
```

Последняя команда остаётся работать в этом терминале; Claude Code запустить заново в другом.
Сервер в `secrets/nordvpn-wg.conf` — `pl320`, тот же, что у контейнера, а два подключения
NordLynx к одному серверу NordVPN не поддерживает: **временный прокси держать, только пока
прокси в контейнере не работает.** Починили — `Ctrl+C` в том терминале, затем:

```
sed -i 's|http://127.0.0.1:25345|http://proxy-nord.home.xionix.xyz:3128|' ~/.claude/settings.json
rm -f /tmp/wireproxy-pc.conf
```

и перезапустить Claude Code.

## Восстановить с нуля

Быстрее всего — из ночного архива `vzdump` (`runbooks/backup-restore.md`, «Гость Proxmox»).
Архива нет — шаги 1 и 2 гайда `guides/21-wireproxy.md` (без строки с арендой, если она на
роутере осталась) собирают контейнер заново за пять минут. Нужен только
`secrets/nordvpn-wg.conf`.
