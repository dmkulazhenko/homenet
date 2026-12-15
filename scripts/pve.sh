#!/usr/bin/env bash
# Выполняет одну команду shell на хосте Proxmox VE под пользователем только для чтения.
#
#   scripts/pve.sh <устройство> <команда>
#   scripts/pve.sh ninkear-m7 pveversion
#   scripts/pve.sh ninkear-m7 'ip -br addr; bridge vlan show'
#
# Всё берётся из inventory.yaml:
#   readonly_access.user, .key — пользователь и приватный ключ (ключ лежит вне репозитория);
#   readonly_access.proxmox    — на какие хосты можно ходить;
#   devices.<устройство>.ip    — адрес.
# HOMENET_ADDRESS=<адрес> перекрывает адрес на один запуск (хост ещё в старой сети).
#
# Ключ хоста сверяется с devices/<устройство>/known_hosts — по имени устройства, а не по
# адресу, поэтому смена адреса проверку не ломает.
# Вывод отдаётся как есть, без преобразований: через него же snapshot.sh получает tar.
# Нужен yq (пакет go-yq).

set -euo pipefail

die() { echo "pve.sh: $*" >&2; exit 1; }

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
inventory=$repo/inventory.yaml

[[ $# -ge 2 ]] || die "нужно: pve.sh <устройство> <команда shell>"
export dev=$1
shift

command -v yq >/dev/null || die "не найден yq — sudo pacman -S go-yq"

inv() {
    local value
    value=$(yq -r "$1" "$inventory") || die "не читается $inventory"
    [[ -n $value && $value != null ]] || die "в inventory.yaml нет значения $1 (устройство: $dev)"
    printf '%s\n' "$value"
}

yq -e '.readonly_access.proxmox[] | select(. == strenv(dev))' "$inventory" >/dev/null 2>&1 ||
    die "устройства '$dev' нет в readonly_access.proxmox"

user=$(inv '.readonly_access.user')
key=$(inv '.readonly_access.key')
key=${key/#\~/$HOME}
address=${HOMENET_ADDRESS:-$(inv '.devices[strenv(dev)].ip')}

known_hosts=$repo/devices/$dev/known_hosts
[[ -r $key ]] || die "нет ключа $key"
[[ -r $known_hosts ]] || die "нет $known_hosts — ключ хоста не записан (снять: ssh-keyscan -t ed25519 <адрес>)"

# -F /dev/null: личный ~/.ssh/config не влияет.
ssh -F /dev/null -n \
    -i "$key" -o IdentitiesOnly=yes -o IdentityAgent=none \
    -o BatchMode=yes -o PreferredAuthentications=publickey \
    -o HostKeyAlias="$dev" -o UserKnownHostsFile="$known_hosts" \
    -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes -o UpdateHostKeys=no \
    -o ConnectTimeout=5 -o LogLevel=ERROR \
    "$user@$address" "$*"
