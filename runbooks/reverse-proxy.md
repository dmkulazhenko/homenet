# Reverse proxy: веб-имена и сертификат

Как устроено — `docs/design.md`, «DNS» (веб-интерфейсы, сертификаты). Здесь — как с ним
работать. Как контейнер создавался — `guides/16-reverse-proxy.md`.

## Коротко

- Контейнер 124 `reverse-proxy` на сервере Proxmox, адрес 10.77.10.24 (`inventory.yaml`,
  `services.reverse-proxy`). В нём Caddy: принимает HTTPS на всех именах `*.home.xionix.xyz`,
  у которых нет своей записи DNS, и передаёт запросы веб-интерфейсам.
- Конфиг — `services/reverse-proxy/Caddyfile` в репозитории. В контейнере руками не правится:
  правится здесь и применяется блоком ниже.
- Сертификат `*.home.xionix.xyz` (Let's Encrypt) Caddy получает и продлевает сам — примерно
  за треть срока до истечения. Для этого ему нужен токен Cloudflare; он лежит только
  в контейнере, в `/etc/caddy/cloudflare.env`.
- Входа по SSH в контейнер нет: всё делается с сервера через `pct`. Команды ниже — с ПК,
  запускает владелец. Claude проверяет прокси снаружи: `curl` по именам.

| Где в контейнере | Что |
|---|---|
| `/etc/caddy/Caddyfile` | конфиг, копия файла из репозитория |
| `/etc/caddy/cloudflare.env` | токен Cloudflare (root и `caddy`) |
| `/usr/local/bin/caddy` | сборка Caddy с модулем Cloudflare |
| `/var/lib/caddy` | сертификат, его ключ, учётная запись ACME |
| `/var/log/caddy/caddy.log` | журнал (5 файлов по 10 МБ); `startup.log` — сбои до его открытия |

## Новое веб-имя

1. Строка в `dns.web_names` в `inventory.yaml` (как называть — `docs/design.md`, «DNS»).
2. Блок в `services/reverse-proxy/Caddyfile` по образцу соседних: `@имя host …` и
   `handle @имя { reverse_proxy … }`. Бэкенд с самоподписанным сертификатом —
   `https://адрес:порт` и `import self_signed`; по HTTP — просто `адрес:порт`.
   HTTPS-бэкенду Caddy (с версии 2.11) передаёт в `Host` его адрес, а не имя из запроса.
   Если после входа интерфейс висит или не работает WebSocket — бэкенд сверяет `Host`
   с `Origin`: добавить в блок `header_up Host {hostport}`, как у UniFi.
3. `scripts/dns.py apply` — запись на роутере (в Cloudflare имя покрывает звёздочка).
4. Применить конфиг — следующий раздел.

## Применить Caddyfile

```
cd ~/work/dmkulazhenko/homenet
scp -q services/reverse-proxy/Caddyfile pve:/root/Caddyfile.reverse-proxy
ssh pve 'pct push 124 /root/Caddyfile.reverse-proxy /root/Caddyfile.new && pct exec 124 -- /usr/local/bin/apply-caddyfile /root/Caddyfile.new; rm -f /root/Caddyfile.reverse-proxy'
```

`ГОТОВО: конфиг применён, Caddy его перечитал` — работает новый, открытые соединения не
рвутся (кроме WebSocket: консоль Proxmox переподключится). `ОШИБКА: конфиг не прошёл
проверку` — выше причина с номером строки; работает прежний.

## Обновить Caddy и Alpine

Само ничего не обновляется. Раз в несколько месяцев или по известной уязвимости:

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
pct exec $ID -- rc-service caddy restart </dev/null
pct exec $ID -- rm -rf $D </dev/null
rm -rf $D
EOF
for n in pve unifi router-ui switch-main-ui; do curl --noproxy '*' -s -m 10 -o /dev/null -w "$n %{http_code}\n" https://$n.home.xionix.xyz/; done
```

`install.sh` ставит свежую сборку Caddy с caddyserver.com и обновляет пакеты Alpine;
перезапуск — секунды. Проверка: строка `=== Caddy v…`, затем у всех имён `200`. Новую версию
записать в `inventory.yaml` (`services.reverse-proxy.software`).

## Страница открывается, а после входа висит

Так вёл себя UniFi до 2026-12-17 (гайд этапа 23, шаг 9). Проверка WebSocket через имя:

```
curl --noproxy '*' -s -m 8 --http1.1 -o /dev/null -w '%{http_code}\n' -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Origin: https://unifi.home.xionix.xyz' https://unifi.home.xionix.xyz/api/ws/system
```

`401` — WebSocket до бэкенда доходит (без входа он и должен отказать). `500` — бэкенд
отверг `Origin`: в блоке имени нет `header_up Host {hostport}` или конфиг не применён.

## Сертификат

```
echo | openssl s_client -connect 10.77.10.24:443 -servername pve.home.xionix.xyz 2>/dev/null | openssl x509 -noout -issuer -dates
```

`notAfter` ближе двух недель — продление не идёт: смотреть журнал (`tls.renew`, `tls.obtain`).
Обычные причины — токен отозван или сменился белый IP (фильтр адреса у токена).

## Токен Cloudflare

Заменить (потерян, отозван, пересоздан): создать новый, как в шаге 3 гайда этапа 16, затем

```
ssh -t pve 'pct exec 124 -- /usr/local/bin/set-cloudflare-token'
ssh pve 'pct exec 124 -- rc-service caddy restart'
```

Скрипт проверяет токен у Cloudflare и только принятый записывает. Старый токен удалить
в панели. Сменился белый IP — сначала поправить фильтр адреса у токена (`runbooks/dns.md`).

## Если не так

- **Состояние и журнал.**
  `ssh pve 'pct status 124; pct exec 124 -- sh -c "rc-service caddy status; tail -n 40 /var/log/caddy/caddy.log"'`
- **Имя отвечает 404 «Нет такого веб-имени»** — у имени нет блока в Caddyfile или конфиг не
  применён.
- **Имя отвечает 502** — прокси жив, бэкенд не ответил: проверить его по адресу напрямую.
- **Ни одно веб-имя не открывается** — контейнер или служба не запущены:
  `ssh pve 'pct start 124'`, `ssh pve 'pct exec 124 -- rc-service caddy start'`. Роутер
  и свитч при этом доступны по именам устройств: `https://router.home.xionix.xyz/`,
  `https://switch-main.home.xionix.xyz/` (сертификат самоподписанный), Proxmox —
  `https://server.home.xionix.xyz:8006/`.
- **Войти в контейнер:** `ssh -t pve 'pct enter 124'`.
- **Контейнер потерян.** Создать заново по шагам 1–4 гайда этапа 16 (аренда на роутере уже
  есть — её строку пропустить); сертификат выпустится новый. Токен — новый или прежний, если
  он где-то сохранён.
