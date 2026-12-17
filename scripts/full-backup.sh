#!/usr/bin/env bash
# Снимает полные бэкапы RouterOS (/system/backup/save, с паролем) и кладёт копии на ПК
# в secrets/ — вне git. Запускает владелец: на устройства идёт под admin (имена из
# ~/.ssh/config), Claude этот скрипт не запускает.
#
#   scripts/full-backup.sh                 — все устройства из readonly_access.devices
#   scripts/full-backup.sh rb5009          — только названные
#   scripts/full-backup.sh --name after-stage-23
#
# Имя бэкапа — full-ГГГГММДД-ЧЧММ (или --name). На устройстве файл лежит в постоянном
# хранилище: у crs310 это каталог flash/, у rb5009 — корень; скрипт определяет сам.
# Копия на ПК — secrets/<устройство>-<имя>.backup, права 600.
#
# Пароль спрашивается один раз (без эха) — тот же, что у прежних бэкапов; он же понадобится
# при восстановлении. На время команды он виден в списке процессов ПК. В журнал роутера
# и в историю shell не попадает.
#
# Уборка: на устройстве остаются два самых новых full-*.backup, на ПК — пять на устройство.
# Файлы с другими именами (after-stage-NN и т. п.) скрипт не трогает.
#
# Когда запускать и как восстанавливать — runbooks/backup-restore.md.
# Нужен yq (пакет go-yq).

set -uo pipefail

die() { echo "full-backup.sh: $*" >&2; exit 1; }

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
inventory=$repo/inventory.yaml
secrets=$repo/secrets
keep_device=2
keep_pc=5

command -v yq >/dev/null || die "не найден yq — sudo pacman -S go-yq"
mapfile -t known < <(yq -r '.readonly_access.devices // [] | .[]' "$inventory")

name=full-$(date +%Y%m%d-%H%M)
devices=()
while [[ $# -gt 0 ]]; do
    case $1 in
    --name) [[ $# -ge 2 ]] || die "после --name нужно имя"; name=$2; shift 2 ;;
    -h | --help) sed -n '2,23p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "неизвестный ключ $1" ;;
    *) devices+=("$1"); shift ;;
    esac
done
[[ $name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "имя '$name': только латиница, цифры, точка, дефис, подчёркивание"
[[ ${#devices[@]} -gt 0 ]] || devices=("${known[@]}")
[[ ${#devices[@]} -gt 0 ]] || die "пуст readonly_access.devices в inventory.yaml"
for dev in "${devices[@]}"; do
    printf '%s\n' "${known[@]}" | grep -qx -- "$dev" || die "устройства '$dev' нет в readonly_access.devices"
done
[[ -d $secrets ]] || die "нет каталога secrets/"
git -C "$repo" check-ignore -q secrets/x.backup || die "secrets/ не закрыт .gitignore — бэкап попал бы в git"

if [[ -n ${HOMENET_BACKUP_PASSWORD:-} ]]; then
    password=$HOMENET_BACKUP_PASSWORD
else
    read -rs -p "Пароль бэкапа: " password; echo
    read -rs -p "Ещё раз: " again; echo
    [[ $password == "$again" ]] || die "пароли не совпали"
fi
[[ ${#password} -ge 8 ]] || die "пароль короче 8 символов — без пароля бэкап хранится открытым текстом"

# Строка RouterOS в двойных кавычках: экранируются \ " $ ?
escaped=$password
escaped=${escaped//\\/\\\\}
escaped=${escaped//\"/\\\"}
escaped=${escaped//\$/\\\$}
escaped=${escaped//\?/\\\?}

admin() { ssh -o BatchMode=yes -o ConnectTimeout=5 "$@"; }

backup_one() {
    local dev=$1 prefix= answer target size magic
    case $("$repo/scripts/ros.sh" "$dev" ':put [:len [/file/find where name="flash" and type="disk"]]') in
    0) prefix= ;;
    1) prefix=flash/ ;;
    *) echo "$dev: ОШИБКА — устройство не ответило (scripts/ros.sh)" >&2; return 1 ;;
    esac

    answer=$(admin "$dev" "/system/backup/save name=$prefix$name password=\"$escaped\"" 2>&1 | tr -d '\r')
    if [[ $answer != *"backup saved"* ]]; then
        echo "$dev: ОШИБКА — бэкап не снят. Ответ устройства: $answer" >&2
        return 1
    fi

    target=$secrets/$dev-$name.backup
    # Новый scp ходит по SFTP; не вышло — старым протоколом (-O).
    if ! scp -q -o BatchMode=yes -o ConnectTimeout=5 "$dev:$prefix$name.backup" "$target" 2>/dev/null &&
        ! scp -q -O -o BatchMode=yes -o ConnectTimeout=5 "$dev:$prefix$name.backup" "$target"; then
        echo "$dev: ОШИБКА — бэкап снят ($prefix$name.backup на устройстве), но копия на ПК не получена" >&2
        return 1
    fi
    chmod 600 "$target"
    size=$(stat -c %s "$target")
    magic=$(head -c 4 "$target" | od -An -tx1 | tr -d ' \n')
    if [[ $size -lt 10240 ]]; then
        echo "$dev: ОШИБКА — копия подозрительно мала ($size байт): $target" >&2
        return 1
    fi
    if [[ $magic == 88aca1b1 ]]; then
        echo "$dev: ОШИБКА — бэкап не зашифрован (пароль не применился): $target" >&2
        return 1
    fi
    echo "$dev: снят $prefix$name.backup, копия secrets/$dev-$name.backup ($((size / 1024)) КиБ)"

    # Уборка на устройстве: только свои full-*, остаются $keep_device самых новых по имени.
    local -a old=()
    mapfile -t old < <("$repo/scripts/ros.sh" "$dev" ':foreach f in=[/file/find where type="backup"] do={:put [/file/get $f name]}' |
        grep -E "^${prefix}full-[0-9]{8}-[0-9]{4}\.backup\$" | sort | head -n -"$keep_device")
    local f
    for f in "${old[@]}"; do
        admin "$dev" "/file/remove [find where name=\"$f\"]" && echo "$dev: удалён с устройства $f"
    done
    # Уборка на ПК: остаются $keep_pc самых новых копий этого устройства.
    find "$secrets" -maxdepth 1 -type f -name "$dev-full-*.backup" | sort | head -n -"$keep_pc" |
        while IFS= read -r f; do rm -f -- "$f" && echo "$dev: удалена с ПК ${f##*/}"; done
}

failed=0
for dev in "${devices[@]}"; do
    backup_one "$dev" || failed=1
done
[[ $failed -eq 0 ]] && echo "Готово. Пароль этого бэкапа — в менеджере паролей; без него бэкап не загрузить."
exit $failed
