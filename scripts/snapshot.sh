#!/usr/bin/env bash
# Снимает /export с устройств RouterOS в devices/<устройство>/export.rsc.
#
#   scripts/snapshot.sh                — все устройства из readonly_access.devices
#   scripts/snapshot.sh rb5009         — только названные
#
# Выгрузка идёт под пользователем только для чтения через scripts/ros.sh, без
# show-sensitive. От вывода устройства файл отличается двумя вещами: концы строк — LF,
# и из первой строки убраны дата и время ("# 2026-12-15 01:56:28 by RouterOS 7.25.3" ->
# "# by RouterOS 7.25.3"), иначе каждый запуск менял бы файл.
# Файл заменяется, только если пришла полная выгрузка; при ошибке остаётся прежний.

set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
inventory=$repo/inventory.yaml

if [[ $# -gt 0 ]]; then
    devices=("$@")
else
    command -v yq >/dev/null || { echo "snapshot.sh: не найден yq — sudo pacman -S go-yq" >&2; exit 1; }
    mapfile -t devices < <(yq -r '.readonly_access.devices[]' "$inventory")
    [[ ${#devices[@]} -gt 0 ]] || { echo "snapshot.sh: пуст readonly_access.devices" >&2; exit 1; }
fi

tmp=
trap '[[ -n $tmp ]] && rm -f "$tmp"' EXIT

failed=0
for dev in "${devices[@]}"; do
    target=$repo/devices/$dev/export.rsc
    if [[ ! -d $repo/devices/$dev ]]; then
        echo "$dev: ОШИБКА — нет каталога devices/$dev" >&2
        failed=1
        continue
    fi
    tmp=$(mktemp "$repo/devices/$dev/.export.XXXXXX")

    if ! "$repo/scripts/ros.sh" "$dev" /export >"$tmp"; then
        echo "$dev: ОШИБКА — выгрузка не снята, файл не тронут" >&2
        failed=1
    else
        sed -E -i '1s/^# .* by RouterOS /# by RouterOS /' "$tmp"
        if ! head -n 1 "$tmp" | grep -q '^# by RouterOS ' || [[ $(wc -l <"$tmp") -lt 5 ]]; then
            echo "$dev: ОШИБКА — ответ не похож на выгрузку, файл не тронут. Ответ устройства:" >&2
            head -n 5 "$tmp" >&2
            failed=1
        elif [[ -f $target ]] && cmp -s "$tmp" "$target"; then
            echo "$dev: без изменений"
        else
            chmod 644 "$tmp"
            mv "$tmp" "$target"
            echo "$dev: обновлён devices/$dev/export.rsc"
        fi
    fi
    rm -f "$tmp"
    tmp=
done

exit $failed
