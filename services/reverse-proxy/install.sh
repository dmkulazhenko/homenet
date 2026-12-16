#!/bin/sh
# Собирает содержимое контейнера reverse-proxy (Alpine): пакеты, пользователь caddy, сборка
# Caddy с модулем Cloudflare, служба и конфиг. Запускается внутри контейнера из каталога,
# где рядом лежат Caddyfile, caddy.initd, set-cloudflare-token и apply-caddyfile:
#
#   sh /root/reverse-proxy/install.sh
#
# Повторный запуск безопасен: обновляет пакеты Alpine и Caddy, заново кладёт файлы из
# каталога. Токен и сертификат не трогает, службу не запускает и не перезапускает —
# после обновления: rc-service caddy restart. Порядок — runbooks/reverse-proxy.md.

set -eu

here=$(cd "$(dirname "$0")" && pwd)
stop() { echo "СТОП: $*" >&2; exit 1; }

for f in Caddyfile caddy.initd set-cloudflare-token apply-caddyfile; do
	[ -s "$here/$f" ] || stop "рядом с install.sh нет файла $f"
done

apk update -q
apk upgrade -q
apk add -q ca-certificates curl jq tzdata
ln -sf /usr/share/zoneinfo/Europe/Minsk /etc/localtime

addgroup -S caddy 2>/dev/null || true
adduser -S -D -H -h /var/lib/caddy -s /sbin/nologin -G caddy -g caddy caddy 2>/dev/null || true
install -d -o caddy -g caddy -m 0700 /var/lib/caddy
install -d -o caddy -g caddy -m 0750 /var/log/caddy
install -d -o root -g caddy -m 0750 /etc/caddy

# Официальная сборка с сайта Caddy: последняя версия Caddy и модуля Cloudflare.
curl -fsSL -m 300 -o /usr/local/bin/caddy.new \
	'https://caddyserver.com/api/download?os=linux&arch=amd64&p=github.com%2Fcaddy-dns%2Fcloudflare' ||
	stop "сборка Caddy не скачалась с caddyserver.com"
chmod 755 /usr/local/bin/caddy.new
/usr/local/bin/caddy.new list-modules | grep -q '^dns\.providers\.cloudflare' ||
	stop "в скачанной сборке нет модуля Cloudflare"
mv /usr/local/bin/caddy.new /usr/local/bin/caddy

install -o root -g root -m 0755 "$here/caddy.initd" /etc/init.d/caddy
install -o root -g root -m 0755 "$here/set-cloudflare-token" /usr/local/bin/set-cloudflare-token
install -o root -g root -m 0755 "$here/apply-caddyfile" /usr/local/bin/apply-caddyfile
install -o root -g caddy -m 0644 "$here/Caddyfile" /etc/caddy/Caddyfile

echo "=== Alpine $(cat /etc/alpine-release), $(date '+%F %T %Z')"
echo "=== Caddy $(/usr/local/bin/caddy version | cut -d' ' -f1), модуль $(/usr/local/bin/caddy list-modules --versions | grep '^dns\.providers\.cloudflare')"
echo "ГОТОВО: Caddy установлен"
