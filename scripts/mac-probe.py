#!/usr/bin/env python3
"""Проверяет с ПК, отвечает ли MAC-сервер RouterOS из сети, в которой стоит ПК (MAIN).

    scripts/mac-probe.py            — все устройства из readonly_access.devices
    scripts/mac-probe.py crs310     — только названные

Для каждого устройства:
  - начинает сессию MAC Telnet и MAC WinBox (UDP 20561, широковещательно) и ждёт
    подтверждения от устройства с MAC из inventory.yaml (devices.<имя>.mac);
  - слушает объявления соседей (MNDP, UDP 5678) — по ним WinBox строит вкладку Neighbors.

На устройстве ничего не меняется: до входа дело не доходит, пароль не нужен и не передаётся,
начатая сессия сразу закрывается. Ответ есть — MAC-доступ с этого порта сети разрешён;
сам вход (логин и пароль) проба не проверяет.

MAC устройств и ПК — из inventory.yaml. Нужен yq (пакет go-yq). Права root не нужны.
"""
import random
import socket
import struct
import subprocess
import sys
import time
from pathlib import Path

INVENTORY = Path(__file__).resolve().parent.parent / "inventory.yaml"
PORT_MAC = 20561
PORT_MNDP = 5678
CLIENTS = {"MAC Telnet": b"\x00\x15", "MAC WinBox": b"\x0f\x90"}
SESSIONSTART, ACK, END = 0, 2, 255


def inv(expr):
    out = subprocess.run(["yq", "-r", expr, str(INVENTORY)], capture_output=True, text=True, check=True)
    return out.stdout.strip()


def mac_bytes(text):
    return bytes.fromhex(text.replace(":", "").replace("-", ""))


def packet(ptype, src, dst, key, client):
    # версия, тип, MAC источника, MAC назначения, ключ сессии, тип клиента, счётчик
    return bytes([1, ptype]) + src + dst + struct.pack("!H", key) + client + struct.pack("!I", 0)


def probe(src, dst, client):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    sock.bind(("", random.randint(20000, 60000)))
    sock.settimeout(0.5)
    key = random.randint(1, 65535)
    answered = False
    for _ in range(4):
        sock.sendto(packet(SESSIONSTART, src, dst, key, client), ("255.255.255.255", PORT_MAC))
        deadline = time.time() + 1.0
        while time.time() < deadline and not answered:
            try:
                data = sock.recv(2000)
            except socket.timeout:
                continue
            answered = len(data) >= 22 and data[1] == ACK and data[2:8] == dst and data[8:14] == src
        if answered:
            break
    sock.sendto(packet(END, src, dst, key, client), ("255.255.255.255", PORT_MAC))
    sock.close()
    return answered


def neighbors(seconds):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    sock.bind(("", PORT_MNDP))
    sock.settimeout(1)
    sock.sendto(b"\x00\x00\x00\x00", ("255.255.255.255", PORT_MNDP))  # запрос: ответ сразу
    seen = {}
    deadline = time.time() + seconds
    while time.time() < deadline:
        try:
            data, addr = sock.recvfrom(2000)
        except socket.timeout:
            continue
        pos, tlv = 4, {}
        while pos + 4 <= len(data):
            kind, length = struct.unpack("!HH", data[pos:pos + 4])
            tlv[kind] = data[pos + 4:pos + 4 + length]
            pos += 4 + length
        if 1 in tlv:  # 1 — MAC, 5 — identity, 16 — интерфейс устройства
            seen[tlv[1]] = (addr[0], tlv.get(5, b"").decode(errors="replace"), tlv.get(16, b"").decode(errors="replace"))
    sock.close()
    return seen


def main():
    devices = sys.argv[1:] or inv(".readonly_access.devices[]").split()
    src = mac_bytes(inv(".devices.pc.mac"))
    targets = {dev: mac_bytes(inv(f".devices.{dev}.mac")) for dev in devices}
    seen = neighbors(8)
    failed = False
    for dev, mac in targets.items():
        text = mac.hex(":")
        for name, client in CLIENTS.items():
            ok = probe(src, mac, client)
            failed |= not ok
            print(f"{dev}: {name} на {text} — {'отвечает' if ok else 'НЕТ ОТВЕТА'}")
        if mac in seen:
            addr, identity, iface = seen[mac]
            print(f"{dev}: в соседях виден — {identity}, {addr}, интерфейс {iface}")
        else:
            failed = True
            print(f"{dev}: в соседях НЕ ВИДЕН (MNDP с {text} не пришёл)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
