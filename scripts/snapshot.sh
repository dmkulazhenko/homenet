#!/usr/bin/env bash
# Снимает конфигурацию устройств в devices/<устройство>/.
#
#   scripts/snapshot.sh                — все устройства из readonly_access.devices
#                                        и readonly_access.proxmox
#   scripts/snapshot.sh rb5009         — только названные
#
# RouterOS (readonly_access.devices) — /export в devices/<устройство>/export.rsc.
# Выгрузка идёт под пользователем только для чтения через scripts/ros.sh, без
# show-sensitive. От вывода устройства файл отличается двумя вещами: концы строк — LF,
# и из первой строки убраны дата и время ("# 2026-12-15 01:56:28 by RouterOS 7.25.3" ->
# "# by RouterOS 7.25.3"), иначе каждый запуск менял бы файл.
# Файл заменяется, только если пришла полная выгрузка; при ошибке остаётся прежний.
#
# Proxmox VE (readonly_access.proxmox) — через scripts/pve.sh, тем же пользователем:
#   devices/<устройство>/etc/…       — копии файлов из PVE_FILES, пути как на хосте;
#   devices/<устройство>/pveversion  — вывод pveversion.
# От файлов на хосте копии отличаются одним: значение cipassword в конфигах гостей заменено
# на <REDACTED>. Каталог etc/ заменяется целиком и только если пришёл полный набор —
# конфиг удалённого гостя из него исчезает.

set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
inventory=$repo/inventory.yaml

# Что снимается с хоста Proxmox VE, пути относительно /. Каталоги — целиком.
# /etc/pve/qemu-server и /etc/pve/lxc — ссылки на каталоги узла, tar идёт по ссылкам.
PVE_FILES=(
    etc/network/interfaces
    etc/hosts
    etc/pve/qemu-server
    etc/pve/lxc
)
# Без этого файла ответ хоста полным не считается.
PVE_REQUIRED=etc/network/interfaces

command -v yq >/dev/null || { echo "snapshot.sh: не найден yq — sudo pacman -S go-yq" >&2; exit 1; }

mapfile -t routeros < <(yq -r '.readonly_access.devices // [] | .[]' "$inventory")
mapfile -t proxmox < <(yq -r '.readonly_access.proxmox // [] | .[]' "$inventory")

if [[ $# -gt 0 ]]; then
    devices=("$@")
else
    devices=("${routeros[@]}" "${proxmox[@]}")
    [[ ${#devices[@]} -gt 0 ]] || { echo "snapshot.sh: пусты readonly_access.devices и .proxmox" >&2; exit 1; }
fi

in_list() {
    local item=$1 candidate
    shift
    for candidate in "$@"; do [[ $candidate == "$item" ]] && return 0; done
    return 1
}

tmp=
trap '[[ -n $tmp ]] && rm -rf "$tmp"' EXIT

snapshot_routeros() {
    local dev=$1 target=$repo/devices/$1/export.rsc
    if [[ ! -d $repo/devices/$dev ]]; then
        echo "$dev: ОШИБКА — нет каталога devices/$dev" >&2
        return 1
    fi
    tmp=$(mktemp "$repo/devices/$dev/.export.XXXXXX")

    if ! "$repo/scripts/ros.sh" "$dev" /export >"$tmp"; then
        echo "$dev: ОШИБКА — выгрузка не снята, файл не тронут" >&2
        return 1
    fi
    sed -E -i '1s/^# .* by RouterOS /# by RouterOS /' "$tmp"
    if ! head -n 1 "$tmp" | grep -q '^# by RouterOS ' || [[ $(wc -l <"$tmp") -lt 5 ]]; then
        echo "$dev: ОШИБКА — ответ не похож на выгрузку, файл не тронут. Ответ устройства:" >&2
        head -n 5 "$tmp" >&2
        return 1
    fi
    if [[ -f $target ]] && cmp -s "$tmp" "$target"; then
        echo "$dev: без изменений"
    else
        chmod 644 "$tmp"
        mv "$tmp" "$target"
        echo "$dev: обновлён devices/$dev/export.rsc"
    fi
}

snapshot_proxmox() {
    local dev=$1 dir=$repo/devices/$1 remote changed=0
    if [[ ! -d $dir ]]; then
        echo "$dev: ОШИБКА — нет каталога devices/$dev" >&2
        return 1
    fi
    tmp=$(mktemp -d "$dir/.snapshot.XXXXXX")
    mkdir "$tmp/root"

    # Список — только существующие пути; имена отдаются tar через stdin.
    remote="cd / && for f in ${PVE_FILES[*]}; do [ -e \"\$f\" ] && echo \"\$f\"; done | tar -chf - -T -"
    if ! "$repo/scripts/pve.sh" "$dev" "$remote" >"$tmp/files.tar"; then
        echo "$dev: ОШИБКА — файлы не сняты, каталог не тронут" >&2
        return 1
    fi
    if ! tar -xf "$tmp/files.tar" -C "$tmp/root" --no-same-owner --no-same-permissions 2>/dev/null ||
        [[ ! -s $tmp/root/$PVE_REQUIRED ]]; then
        echo "$dev: ОШИБКА — ответ не похож на набор файлов (нет $PVE_REQUIRED), каталог не тронут" >&2
        return 1
    fi
    if ! "$repo/scripts/pve.sh" "$dev" "pveversion 2>/dev/null || dpkg-query -W -f 'pve-manager/\${Version}\n' pve-manager" >"$tmp/pveversion" ||
        ! grep -q '^pve-manager/' "$tmp/pveversion"; then
        echo "$dev: ОШИБКА — pveversion не ответил, каталог не тронут" >&2
        return 1
    fi

    # Только обычные файлы и каталоги с правами по умолчанию; хеш пароля cloud-init — вон.
    find "$tmp/root" ! -type f ! -type d -delete
    find "$tmp/root" -type d -exec chmod 755 {} +
    find "$tmp/root" -type f -exec chmod 644 {} +
    find "$tmp/root/etc/pve" -type f -name '*.conf' \
        -exec sed -E -i 's/^(cipassword:).*/\1 <REDACTED>/' {} + 2>/dev/null

    if [[ ! -d $dir/etc ]] || ! diff -rq "$tmp/root/etc" "$dir/etc" >/dev/null 2>&1; then
        rm -rf "$dir/etc"
        mv "$tmp/root/etc" "$dir/etc"
        changed=1
    fi
    if [[ ! -f $dir/pveversion ]] || ! cmp -s "$tmp/pveversion" "$dir/pveversion"; then
        chmod 644 "$tmp/pveversion"
        mv "$tmp/pveversion" "$dir/pveversion"
        changed=1
    fi
    if [[ $changed -eq 1 ]]; then
        echo "$dev: обновлён devices/$dev/ (etc/, pveversion)"
    else
        echo "$dev: без изменений"
    fi
}

failed=0
for dev in "${devices[@]}"; do
    if in_list "$dev" "${routeros[@]}"; then
        snapshot_routeros "$dev" || failed=1
    elif in_list "$dev" "${proxmox[@]}"; then
        snapshot_proxmox "$dev" || failed=1
    else
        echo "$dev: ОШИБКА — устройства нет в readonly_access.devices и .proxmox" >&2
        failed=1
    fi
    [[ -n $tmp ]] && rm -rf "$tmp"
    tmp=
done

exit $failed
