#!/usr/bin/env bash
# Выполняет одну команду RouterOS на устройстве под пользователем только для чтения.
#
#   scripts/ros.sh <устройство> <команда>
#   scripts/ros.sh rb5009 /ip/address/print
#   scripts/ros.sh crs310 '/interface/bridge/port/print; /interface/bridge/vlan/print'
#
# Всё берётся из inventory.yaml:
#   readonly_access.user, .key — пользователь и приватный ключ (ключ лежит вне репозитория);
#   readonly_access.devices    — на какие устройства можно ходить;
#   devices.<устройство>.ip    — адрес (в MAIN).
# HOMENET_ADDRESS=<адрес> перекрывает адрес на один запуск.
#
# Ключ хоста сверяется с devices/<устройство>/known_hosts — по имени устройства, а не по
# адресу, поэтому смена адреса проверку не ломает.
# Нужен yq (пакет go-yq).

set -euo pipefail

die() { echo "ros.sh: $*" >&2; exit 1; }

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
inventory=$repo/inventory.yaml

[[ $# -ge 2 ]] || die "нужно: ros.sh <устройство> <команда RouterOS>"
export dev=$1
shift

command -v yq >/dev/null || die "не найден yq — sudo pacman -S go-yq"

inv() {
    local value
    value=$(yq -r "$1" "$inventory") || die "не читается $inventory"
    [[ -n $value && $value != null ]] || die "в inventory.yaml нет значения $1 (устройство: $dev)"
    printf '%s\n' "$value"
}

yq -e '.readonly_access.devices[] | select(. == strenv(dev))' "$inventory" >/dev/null 2>&1 ||
    die "устройства '$dev' нет в readonly_access.devices"

user=$(inv '.readonly_access.user')
key=$(inv '.readonly_access.key')
key=${key/#\~/$HOME}
address=${HOMENET_ADDRESS:-$(inv '.devices[strenv(dev)].ip')}

known_hosts=$repo/devices/$dev/known_hosts
[[ -r $key ]] || die "нет ключа $key"
[[ -r $known_hosts ]] || die "нет $known_hosts — ключ хоста не записан (guides/05-ssh-keys-snapshot.md, «Если не получилось»)"

# -F /dev/null: личный ~/.ssh/config не влияет. RouterOS отдаёт строки с CRLF — CR убирается.
ssh -F /dev/null -n \
    -i "$key" -o IdentitiesOnly=yes -o IdentityAgent=none \
    -o BatchMode=yes -o PreferredAuthentications=publickey \
    -o HostKeyAlias="$dev" -o UserKnownHostsFile="$known_hosts" \
    -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes -o UpdateHostKeys=no \
    -o ConnectTimeout=5 -o LogLevel=ERROR \
    "$user@$address" "$*" | tr -d '\r'
