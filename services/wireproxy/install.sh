#!/bin/sh
# Собирает содержимое контейнера wireproxy (Alpine): пакеты, пользователь wireproxy, бинарник
# wireproxy из релиза на GitHub, служба и конфиг. Запускается внутри контейнера из каталога,
# где рядом лежат wireproxy.conf, wireproxy.initd и set-wg-config:
#
#   sh /root/wireproxy/install.sh
#
# Версия и контрольная сумма релиза заданы ниже: другая версия — правка двух строк здесь
# (сумма — из checksums.txt релиза). Если рядом лежит wireproxy_linux_amd64.tar.gz, берётся
# он, а не GitHub. Повторный запуск безопасен: обновляет пакеты Alpine, заново кладёт файлы
# из каталога и перезапускает службу, если она уже настроена. Файл с ключом NordVPN
# (/etc/wireproxy/nordvpn.conf) не трогает. Порядок — runbooks/wireproxy.md.

set -eu

VERSION=1.1.3
SHA256=e88c1d090740373fc606c1bafd81d9a5eadc642cce5667616e20e9d7a444f51c
ASSET=wireproxy_linux_amd64.tar.gz
URL=https://github.com/windtf/wireproxy/releases/download/v$VERSION/$ASSET

here=$(cd "$(dirname "$0")" && pwd)
stop() { echo "СТОП: $*" >&2; exit 1; }

for f in wireproxy.conf wireproxy.initd set-wg-config; do
	[ -s "$here/$f" ] || stop "рядом с install.sh нет файла $f"
done

apk update -q || stop "пакеты Alpine недоступны — есть ли у контейнера интернет?"
apk upgrade -q
apk add -q ca-certificates curl tzdata
ln -sf /usr/share/zoneinfo/Europe/Minsk /etc/localtime

addgroup -S wireproxy 2>/dev/null || true
adduser -S -D -H -h /var/empty -s /sbin/nologin -G wireproxy -g wireproxy wireproxy 2>/dev/null || true
install -d -o root -g wireproxy -m 0750 /etc/wireproxy

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [ -s "$here/$ASSET" ]; then
	cp "$here/$ASSET" "$tmp/$ASSET"
else
	curl -fsSL -m 300 -o "$tmp/$ASSET" "$URL" || stop "релиз wireproxy $VERSION не скачался с github.com"
fi
echo "$SHA256  $tmp/$ASSET" | sha256sum -c - >/dev/null 2>&1 ||
	stop "контрольная сумма $ASSET не совпала с записанной в install.sh"
tar -xzf "$tmp/$ASSET" -C "$tmp" wireproxy
"$tmp/wireproxy" --version | grep -q "version $VERSION\$" || stop "в архиве не wireproxy $VERSION"
install -o root -g root -m 0755 "$tmp/wireproxy" /usr/local/bin/wireproxy

install -o root -g root -m 0755 "$here/wireproxy.initd" /etc/init.d/wireproxy
install -o root -g root -m 0755 "$here/set-wg-config" /usr/local/bin/set-wg-config
install -o root -g wireproxy -m 0644 "$here/wireproxy.conf" /etc/wireproxy/wireproxy.conf

# Журнал службы идёт в syslog; по умолчанию busybox хранит 200 КБ и одну старую копию —
# поднимаем до 2 МБ и трёх копий (в журнале имена сайтов, к которым ходят через SOCKS5).
sed -i 's|^SYSLOGD_OPTS=.*|SYSLOGD_OPTS="-t -s 2048 -b 3"|' /etc/conf.d/syslog
rc-update add syslog boot >/dev/null 2>&1 || true
rc-service syslog restart >/dev/null 2>&1 || true

rc-update add wireproxy default >/dev/null
if [ -s /etc/wireproxy/nordvpn.conf ]; then
	rc-service wireproxy restart >/dev/null 2>&1 || true
	sleep 2
	rc-service wireproxy status >/dev/null 2>&1 ||
		stop "служба wireproxy не запустилась — grep wireproxy /var/log/messages"
	state="служба перезапущена"
else
	state="служба не запущена: нет ключа и сервера NordVPN — services/wireproxy/nord-server set"
fi

echo "=== Alpine $(cat /etc/alpine-release), $(date '+%F %T %Z')"
echo "=== $(/usr/local/bin/wireproxy --version)"
echo "ГОТОВО: wireproxy установлен; $state"
