#!/usr/bin/env bash
export LC_ALL=C
n=${1:-20}
file=$(pacman -Sddp --print-format %f firefox) || exit 1

grep -oP '^Server\s*=\s*\K\S+' /etc/pacman.d/mirrorlist | head -n "$n" |
while read -r url; do
  base=${url%/\$repo/\$arch}
  out=$(curl -fsSL -o /dev/null --connect-timeout 3 --max-time 6 \
        -w '%{speed_download} %{time_namelookup} %{time_connect}' \
        "$base/extra/x86_64/$file" 2>/dev/null)
  awk -v u="$base" '{p=($3-$2)*1000; printf "%8.1f MB/s  %4d ms  %s\n", $1/1e6, (p>0?p:0), u}' <<< "$out"
done | sort -rn
