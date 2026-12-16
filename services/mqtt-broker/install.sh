#!/bin/sh
# Собирает содержимое контейнера mqtt-broker (Alpine): пакеты, Mosquitto, конфиг, права на
# темы и скрипты. Запускается внутри контейнера из каталога, где рядом лежат mosquitto.conf,
# acl, mqtt-user и apply-config:
#
#   sh /root/mqtt-broker/install.sh
#
# Контейнеру на это время нужен интернет (пакеты Alpine) — временная запись в iot-internet,
# см. runbooks/mqtt-broker.md. Повторный запуск безопасен: обновляет пакеты, заново кладёт
# файлы из каталога и перезапускает брокер (клиенты переподключаются сами). Пользователей
# и их пароли (/etc/mosquitto/passwd) не трогает.

set -eu

here=$(cd "$(dirname "$0")" && pwd)
stop() { echo "СТОП: $*" >&2; exit 1; }

for f in mosquitto.conf acl mqtt-user apply-config; do
	[ -s "$here/$f" ] || stop "рядом с install.sh нет файла $f"
done

apk update -q || stop "пакеты Alpine недоступны — есть ли у контейнера интернет?"
apk upgrade -q
apk add -q mosquitto mosquitto-openrc mosquitto-clients tzdata
ln -sf /usr/share/zoneinfo/Europe/Minsk /etc/localtime

install -d -o mosquitto -g mosquitto -m 0750 /var/lib/mosquitto /var/log/mosquitto
# Файл паролей: пишет root, читает брокер (группа mosquitto) — и при перечитывании тоже.
[ -e /etc/mosquitto/passwd ] || : >/etc/mosquitto/passwd
chown root:mosquitto /etc/mosquitto/passwd
chmod 640 /etc/mosquitto/passwd

install -o root -g root -m 0755 "$here/mqtt-user" /usr/local/bin/mqtt-user
install -o root -g root -m 0755 "$here/apply-config" /usr/local/bin/apply-config

rc-update add mosquitto default >/dev/null
/usr/local/bin/apply-config "$here" >/dev/null || stop "конфиг не применён — причина выше"
# После обновления пакета нужен перезапуск, даже если конфиг не менялся.
rc-service mosquitto restart >/dev/null 2>&1
sleep 2
rc-service mosquitto status >/dev/null 2>&1 || stop "служба mosquitto не запустилась — /var/log/mosquitto/mosquitto.log"

echo "=== Alpine $(cat /etc/alpine-release), $(date '+%F %T %Z')"
echo "=== $(mosquitto -h 2>/dev/null | grep -m1 '^mosquitto version')"
echo "ГОТОВО: брокер установлен и запущен"
