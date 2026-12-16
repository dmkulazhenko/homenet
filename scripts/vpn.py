#!/usr/bin/env python3
"""Клиенты домашнего WireGuard: список из inventory.yaml, ключи, peers на роутере, профили.

    scripts/vpn.py check                    — сверить роутер со списком клиентов.
                                              Ничего не меняет, секретов не читает.
    scripts/vpn.py plan                     — показать, что изменит apply (читает ключи).
    scripts/vpn.py apply                    — создать недостающие ключи и привести peers на
                                              роутере к списку. Пишет на роутер под admin.
    scripts/vpn.py add <имя> "<описание>"   — вписать клиента в inventory.yaml (следующий
                                              свободный адрес или --address) и выполнить apply.
    scripts/vpn.py remove <имя>             — убрать клиента: из inventory.yaml, с роутера,
                                              ключ и выгруженные профили.
    scripts/vpn.py show <имя> [home|full]   — QR-коды профилей: для телефона и планшета.
    scripts/vpn.py export <имя> [--to DIR]  — файлы .conf: для компьютера.

    --yes  — apply, add, remove: не спрашивать подтверждения

Источник правды — services.wireguard-server в inventory.yaml:

    peers:
      - name: xio-iph                # имя peer на роутере, строчные буквы, цифры и дефис
        address: 10.77.99.11         # адрес клиента в подсети VPN, один /32 на клиента
        device: "iPhone 14 Pro Max"  # что это за устройство

У клиента одна пара ключей и два профиля (profiles): home — в туннель идёт только дом,
full — весь трафик. Имена туннелей в приложении — client_tunnels.

Ключи создаются здесь, на ПК (решение владельца 2026-12-15): приватный ключ клиента лежит
в secrets/wireguard/<имя>.key (вне git), на роутер уходит только публичный. Профиль с
приватным ключом попадает на устройство QR-кодом (show) или файлом (export).

Что скрипт считает своим: все peers интерфейса services.wireguard-server.interface. Peer,
которого нет в списке, удаляется. Сам интерфейс, его ключ, адрес и правила firewall скрипт
не трогает — только сверяет публичный ключ и порт с inventory.yaml.

Доступы:
  - чтение роутера — scripts/ros.sh (пользователь только для чтения);
  - запись на роутер — `ssh <services.wireguard-server.host>` из ~/.ssh/config владельца.

Код возврата: 0 — расхождений нет или всё применено, 1 — расхождения есть (check, plan),
отказ или не удалось применить, 2 — ошибка в inventory.yaml или в окружении.
Нужны yq (go-yq), wg (wireguard-tools) и qrencode. Порядок работы — runbooks/vpn.md.
"""
import argparse
import ipaddress
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path
from typing import NoReturn

REPO = Path(__file__).resolve().parent.parent
INVENTORY = REPO / "inventory.yaml"
KEYS = REPO / "secrets" / "wireguard"
EXPORTS = KEYS / "export"
SECTION = "services.wireguard-server"
PEER_NAME = re.compile(r"^[a-z0-9]([a-z0-9-]{0,30}[a-z0-9])?$")
KEY = re.compile(r"^[A-Za-z0-9+/]{43}=$")
YES = ("y", "yes", "д", "да")


def die(message) -> NoReturn:
    print(f"vpn.py: {message}", file=sys.stderr)
    sys.exit(2)


def run(command, timeout=30, stdin=None):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=timeout, input=stdin)
    except FileNotFoundError:
        die(f"не найдена программа {command[0]}")
    except subprocess.TimeoutExpired:
        die(f"нет ответа за {timeout} с: {' '.join(command[:3])} …")


# --- inventory.yaml -------------------------------------------------------------------------

def load():
    """Читает inventory.yaml и возвращает проверенные настройки сервера и список клиентов."""
    result = run(["yq", "-o", "json", "explode(.)", str(INVENTORY)])
    if result.returncode != 0:
        die(f"не читается {INVENTORY}: {result.stderr.strip()}")
    node = json.loads(result.stdout)
    for key in SECTION.split("."):
        node = (node or {}).get(key)
    server = node or {}
    for key in ("host", "interface", "listen_port", "endpoint", "subnet", "address",
                "client_dns", "profiles", "client_tunnels", "public_key"):
        if not server.get(key):
            die(f"в inventory.yaml нет {SECTION}.{key}")

    errors = []
    try:
        subnet = ipaddress.ip_network(server["subnet"])
        router = ipaddress.ip_address(server["address"])
    except ValueError as error:
        die(f"{SECTION}: {error}")
    profiles = {}
    for profile in ("home", "full"):
        allowed = (server["profiles"].get(profile) or {}).get("allowed_ips")
        tunnel = server["client_tunnels"].get(profile)
        if not allowed or not tunnel:
            errors.append(f"нет profiles.{profile}.allowed_ips или client_tunnels.{profile}")
        elif not re.match(r"^[A-Za-z0-9_=+.-]{1,15}$", str(tunnel)):
            errors.append(f"client_tunnels.{profile}: {tunnel!r} — до 15 знаков: буквы, цифры, _=+.-")
        else:
            profiles[profile] = {"allowed": str(allowed), "tunnel": str(tunnel)}
    if not KEY.match(str(server["public_key"])):
        errors.append("public_key — не публичный ключ WireGuard (44 знака base64)")

    peers, names, addresses = [], set(), set()
    for item in server.get("peers") or []:
        name, raw = str(item.get("name", "")), str(item.get("address", ""))
        if not PEER_NAME.match(name):
            errors.append(f"peer {name!r}: имя — строчные буквы, цифры и дефис")
        if name in names:
            errors.append(f"peer {name}: имя повторяется")
        try:
            address = ipaddress.ip_address(raw)
            if address not in subnet or address in (router, subnet.network_address, subnet.broadcast_address):
                errors.append(f"peer {name}: адрес {raw} не годится для клиента в {subnet}")
            if raw in addresses:
                errors.append(f"peer {name}: адрес {raw} повторяется")
        except ValueError:
            errors.append(f"peer {name}: {raw!r} — не адрес")
        names.add(name)
        addresses.add(raw)
        peers.append({"name": name, "address": raw, "device": str(item.get("device", ""))})
    if errors:
        die(f"ошибки в {SECTION}:\n  " + "\n  ".join(errors))
    return {
        "host": server["host"], "interface": server["interface"],
        "port": str(server["listen_port"]).split("/")[0], "endpoint": server["endpoint"],
        "subnet": subnet, "router": router, "dns": server["client_dns"],
        "public_key": server["public_key"], "profiles": profiles, "peers": peers,
    }


def peers_block(lines):
    """Границы списка peers в тексте inventory.yaml: (строка «peers:», конец блока)."""
    start = next((i for i, l in enumerate(lines) if re.match(r"^  wireguard-server:\s*(#.*)?$", l)), None)
    if start is None:
        die(f"в inventory.yaml не найден раздел {SECTION}")
    head = None
    for i in range(start + 1, len(lines)):
        if lines[i].strip() and not lines[i].startswith("    "):
            break
        if re.match(r"^    peers:\s*(#.*)?$", lines[i]):
            head = i
            break
    if head is None:
        die(f"в {SECTION} нет списка «peers:» в блочном виде — впишите клиента руками")
    end = head + 1
    while end < len(lines) and (not lines[end].strip() or lines[end].startswith("      ")):
        end += 1
    while end > head + 1 and not lines[end - 1].strip():
        end -= 1
    return head, end


def rewrite_inventory(change):
    """Меняет текст inventory.yaml функцией change(lines) и возвращает прежний текст."""
    before = INVENTORY.read_text()
    lines = before.split("\n")
    change(lines)
    INVENTORY.write_text("\n".join(lines))
    return before


# --- ключи ----------------------------------------------------------------------------------

def key_file(name):
    return KEYS / f"{name}.key"


def public_of(private):
    result = run(["wg", "pubkey"], stdin=private + "\n")
    if result.returncode != 0 or not KEY.match(result.stdout.strip()):
        die("wg pubkey не принял приватный ключ — файл ключа повреждён?")
    return result.stdout.strip()


def read_private(name):
    path = key_file(name)
    if not path.is_file():
        return None
    if path.stat().st_mode & 0o077:
        print(f"vpn.py: {path.relative_to(REPO)} читается не только владельцем — chmod 600", file=sys.stderr)
    private = path.read_text().strip()
    if not KEY.match(private):
        die(f"{path.relative_to(REPO)} — не ключ WireGuard")
    return private


def create_key(name):
    KEYS.mkdir(mode=0o700, parents=True, exist_ok=True)
    result = run(["wg", "genkey"])
    if result.returncode != 0 or not KEY.match(result.stdout.strip()):
        die(f"wg genkey не сработал: {result.stderr.strip()}")
    descriptor = os.open(key_file(name), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w") as handle:
        handle.write(result.stdout.strip() + "\n")
    return result.stdout.strip()


def public_keys(cfg):
    """Публичные ключи клиентов по файлам в secrets/; None — ключа ещё нет."""
    keys = {}
    for peer in cfg["peers"]:
        private = read_private(peer["name"])
        keys[peer["name"]] = public_of(private) if private else None
    return keys


# --- роутер ---------------------------------------------------------------------------------

def ros(cfg, command):
    result = run([str(REPO / "scripts" / "ros.sh"), cfg["host"], command])
    if result.returncode != 0:
        die(f"роутер {cfg['host']} не читается: {result.stderr.strip() or result.stdout.strip()}")
    return result.stdout


def router_read(cfg):
    """Peers интерфейса: список словарей из `/interface/wireguard/peers/export terse`."""
    entries = []
    for line in ros(cfg, "/interface/wireguard/peers/export terse").splitlines():
        if line.startswith("#") or not line.strip():
            continue
        tokens = shlex.split(line)
        if "add" not in tokens:
            continue
        entry = dict(t.split("=", 1) for t in tokens[tokens.index("add") + 1:] if "=" in t)
        if entry.get("interface") == cfg["interface"]:
            entries.append(entry)
    return entries


def interface_notes(cfg):
    """Расхождения самого интерфейса с inventory.yaml: скрипт их не чинит, только называет."""
    answer = ros(cfg, f':put [/interface/wireguard/get [find name={cfg["interface"]}] public-key]; '
                      f':put [/interface/wireguard/get [find name={cfg["interface"]}] listen-port]').split()
    if len(answer) != 2:
        return [f"интерфейс {cfg['interface']} не читается: {' '.join(answer) or 'пустой ответ'}"]
    notes = []
    if answer[0] != cfg["public_key"]:
        notes.append(f"публичный ключ роутера {answer[0]}, в inventory.yaml {cfg['public_key']} — "
                     "профили клиентов собраны бы с неверным ключом; исправьте inventory.yaml")
    if answer[1] != cfg["port"]:
        notes.append(f"порт на роутере {answer[1]}, в inventory.yaml {cfg['port']}")
    return notes


def diff(cfg, entries, keys=None):
    """Действия, которые приведут роутер к списку: (вид, имя, адрес, пояснение).
    keys=None — ключи не сверяются (check); иначе {имя: публичный ключ или None}."""
    have, actions = {}, []
    for entry in entries:
        have.setdefault(entry.get("name", ""), []).append(entry)
    for peer in cfg["peers"]:
        name, found = peer["name"], have.get(peer["name"], [])
        if not found:
            note = "ключ будет создан" if keys is not None and keys[name] is None else ""
            actions.append(("add", name, peer["address"], note))
            continue
        wrong, entry = [], found[0]
        if len(found) > 1:
            wrong.append(f"записей {len(found)}")
        if entry.get("allowed-address") != f"{peer['address']}/32":
            wrong.append(f"адрес {entry.get('allowed-address', '—')}")
        if entry.get("responder") != "yes":
            wrong.append("responder=no")
        if entry.get("disabled") == "yes":
            wrong.append("выключен")
        if keys is not None and keys[name] is None:
            wrong.append("ключа в secrets/ нет — будет создан новый, профиль на устройстве придётся выдать заново")
        elif keys is not None and entry.get("public-key") != keys[name]:
            wrong.append("ключ не тот, что в secrets/")
        if wrong:
            actions.append(("replace", name, peer["address"], "; ".join(wrong)))
    wanted = {peer["name"] for peer in cfg["peers"]}
    for name, found in have.items():
        if name not in wanted:
            for entry in found:
                actions.append(("remove", name, entry.get("allowed-address", ""),
                                f"нет в inventory.yaml; ключ {entry.get('public-key', '?')}"))
    return actions


def print_actions(actions):
    words = {"add": "+ добавить", "replace": "~ заменить", "remove": "- удалить "}
    for kind, name, address, why in actions:
        detail = f" (сейчас: {why})" if kind == "replace" else f" ({why})" if why else ""
        print(f"  {words[kind]}  {name or '<без имени>'} → {address}{detail}")


def router_commands(cfg, actions, entries, keys):
    base, iface, commands = "/interface/wireguard/peers", cfg["interface"], []
    for kind, name, address, _ in actions:
        if kind in ("replace", "remove"):
            if name:
                commands.append(f'{base}/remove [find interface={iface} name="{name}"]')
            else:   # peer без имени находится по ключу
                for entry in entries:
                    if not entry.get("name") and entry.get("public-key"):
                        commands.append(f'{base}/remove [find interface={iface} public-key="{entry["public-key"]}"]')
        if kind in ("add", "replace"):
            commands.append(f'{base}/add interface={iface} name={name} comment={name} '
                            f'allowed-address={address}/32 responder=yes public-key="{keys[name]}"')
    return commands


def router_apply(cfg, commands):
    # Команды уходят пачками: одна длинная строка может не поместиться в консоль RouterOS.
    batches, batch = [], []
    for command in commands:
        if batch and len("; ".join(batch + [command])) > 900:
            batches.append(batch)
            batch = []
        batch.append(command)
    batches.append(batch)
    for batch in batches:
        result = run(["ssh", "-o", "BatchMode=yes", cfg["host"], "; ".join(batch)])
        output = (result.stdout + result.stderr).strip()
        if output:
            print(f"  ответ роутера: {output}")
        if result.returncode != 0:
            print(f"  ssh {cfg['host']} завершился с кодом {result.returncode}")
            return


# --- профили --------------------------------------------------------------------------------

def profile_text(cfg, peer, profile):
    private = read_private(peer["name"])
    if not private:
        die(f"у {peer['name']} ещё нет ключа — сначала scripts/vpn.py apply")
    return (
        "[Interface]\n"
        f"PrivateKey = {private}\n"
        f"Address = {peer['address']}/32\n"
        f"DNS = {cfg['dns']}\n"
        "\n"
        "[Peer]\n"
        f"PublicKey = {cfg['public_key']}\n"
        f"Endpoint = {cfg['endpoint']}\n"
        f"AllowedIPs = {cfg['profiles'][profile]['allowed']}\n"
    )


def find_peer(cfg, name):
    peer = next((p for p in cfg["peers"] if p["name"] == name), None)
    if not peer:
        known = ", ".join(p["name"] for p in cfg["peers"]) or "список пуст"
        die(f"клиента {name} нет в inventory.yaml ({known})")
    return peer


# --- команды --------------------------------------------------------------------------------

def confirm(args, question):
    if args.yes:
        return True
    if not sys.stdin.isatty():
        die("без терминала — только с --yes")
    return input(f"{question} [y/N] ").strip().lower() in YES


def command_check(cfg, args):
    notes = interface_notes(cfg)
    actions = diff(cfg, router_read(cfg))
    clean = not notes and not actions
    print(f"Роутер {cfg['host']}, peers {cfg['interface']}:" + (" расхождений нет" if clean else ""))
    for note in notes:
        print(f"  ! {note}")
    print_actions(actions)
    print("Клиенты по inventory.yaml (ключи check не сверяет — это делает plan):")
    for peer in cfg["peers"]:
        print(f"  {peer['name']:<12} {peer['address']:<14} {peer['device']}")
    state = run([str(REPO / "scripts" / "ros.sh"), cfg["host"],
                 "/interface/wireguard/peers/print proplist=name,allowed-address,current-endpoint-address,last-handshake"])
    print("Состояние на роутере:")
    print("  " + ((state.stdout + state.stderr).strip().replace("\n", "\n  ") or "peers нет"))
    if clean:
        print("Всё сходится.")
        return 0
    print(f"Расхождений: {len(notes) + len(actions)}. Что изменить — scripts/vpn.py plan")
    return 1


def command_plan(cfg, args):
    notes = interface_notes(cfg)
    actions = diff(cfg, router_read(cfg), public_keys(cfg))
    print(f"Роутер {cfg['host']}, peers {cfg['interface']}:" + ("" if notes or actions else " расхождений нет"))
    for note in notes:
        print(f"  ! {note}")
    print_actions(actions)
    if not actions:
        print("Изменений нет.")
        return 1 if notes else 0
    print(f"Изменений: {len(actions)}. Применить — scripts/vpn.py apply")
    return 1


def command_apply(cfg, args):
    notes = interface_notes(cfg)
    if notes:
        die("сначала исправьте:\n  " + "\n  ".join(notes))
    entries = router_read(cfg)
    actions = diff(cfg, entries, public_keys(cfg))
    print(f"Роутер {cfg['host']}, peers {cfg['interface']}:" + ("" if actions else " расхождений нет"))
    print_actions(actions)
    if not actions:
        print("Изменений нет.")
        return 0
    if not confirm(args, "Применить?"):
        print("Отменено, ничего не изменено.")
        return 1
    for peer in cfg["peers"]:
        if not key_file(peer["name"]).is_file():
            create_key(peer["name"])
            print(f"  создан ключ {key_file(peer['name']).relative_to(REPO)}")
    keys = public_keys(cfg)
    print(f"Роутер {cfg['host']}: применяю…")
    router_apply(cfg, router_commands(cfg, actions, entries, keys))
    left = diff(cfg, router_read(cfg), keys)
    if left:
        print("Остались расхождения:")
        print_actions(left)
        return 1
    print("Готово." + (" Профиль на устройство — scripts/vpn.py show <имя> (QR-код) или export <имя> (файлы)."
                       if any(kind != "remove" for kind, *_ in actions) else ""))
    return 0


def command_add(cfg, args):
    name = args.name
    if not PEER_NAME.match(name):
        die(f"имя {name!r}: строчные буквы, цифры и дефис")
    if any(p["name"] == name for p in cfg["peers"]):
        die(f"клиент {name} уже есть в inventory.yaml")
    used = {p["address"] for p in cfg["peers"]}
    if args.address:
        address = args.address
    else:   # следующий свободный, начиная с .11 (client_addresses)
        address = next((str(a) for a in list(cfg["subnet"].hosts())[10:] if str(a) not in used), None)
        if not address:
            die(f"в {cfg['subnet']} не осталось свободных адресов")
    item = [f"      - name: {name}", f"        address: {address}",
            f"        device: {json.dumps(args.device, ensure_ascii=False)}"]

    def change(lines):
        _, end = peers_block(lines)
        lines[end:end] = item

    before = rewrite_inventory(change)
    try:
        cfg = load()
        find_peer(cfg, name)
    except SystemExit:
        INVENTORY.write_text(before)
        print("vpn.py: inventory.yaml возвращён как был", file=sys.stderr)
        raise
    print(f"В inventory.yaml вписан клиент {name}, адрес {address}.")
    code = command_apply(cfg, args)
    if code:
        print(f"Клиент остался в inventory.yaml; повторить — scripts/vpn.py apply, отказаться — scripts/vpn.py remove {name}")
    return code


def command_remove(cfg, args):
    find_peer(cfg, args.name)
    if not confirm(args, f"Убрать {args.name}: из inventory.yaml, с роутера и удалить ключ?"):
        print("Отменено, ничего не изменено.")
        return 1

    def change(lines):
        head, end = peers_block(lines)
        first = next((i for i in range(head + 1, end)
                      if re.match(rf"^      - name: [\"']?{re.escape(args.name)}[\"']?\s*(#.*)?$", lines[i])), None)
        if first is None:
            die(f"не нашёл строку «- name: {args.name}» в inventory.yaml — уберите клиента руками")
        last = first + 1
        while last < end and not lines[last].startswith("      - "):
            last += 1
        del lines[first:last]

    before = rewrite_inventory(change)
    try:
        cfg = load()
    except SystemExit:
        INVENTORY.write_text(before)
        print("vpn.py: inventory.yaml возвращён как был", file=sys.stderr)
        raise
    if any(p["name"] == args.name for p in cfg["peers"]):
        INVENTORY.write_text(before)
        die(f"{args.name} не убрался из inventory.yaml — файл возвращён как был")
    key_file(args.name).unlink(missing_ok=True)
    shutil.rmtree(EXPORTS / args.name, ignore_errors=True)
    print(f"{args.name} убран из inventory.yaml, ключ удалён.")
    args.yes = True
    return command_apply(cfg, args)


def command_show(cfg, args):
    peer = find_peer(cfg, args.name)
    wanted = [args.profile] if args.profile else ["home", "full"]
    for number, profile in enumerate(wanted, 1):
        tunnel = cfg["profiles"][profile]["tunnel"]
        code = run(["qrencode", "-t", "ansiutf8"], stdin=profile_text(cfg, peer, profile))
        if code.returncode != 0:
            die(f"qrencode не сработал: {code.stderr.strip()}")
        print(f"{peer['name']} ({peer['device']}) — профиль {number} из {len(wanted)}")
        print(f"В приложении WireGuard: «+» → Create from QR code; имя туннеля — {tunnel}")
        print(code.stdout)
        if sys.stdin.isatty() and sys.stdout.isatty():
            input("В QR-коде приватный ключ. Enter — стереть его с экрана" +
                  (" и показать следующий" if number < len(wanted) else "") + " ")
            print("\033[H\033[2J\033[3J", end="")
    return 0


def command_export(cfg, args):
    peer = find_peer(cfg, args.name)
    target = Path(args.to).expanduser() if args.to else EXPORTS / peer["name"]
    target.mkdir(mode=0o700, parents=True, exist_ok=True)
    for profile in ("home", "full"):
        path = target / f"{cfg['profiles'][profile]['tunnel']}.conf"
        descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(descriptor, "w") as handle:
            handle.write(profile_text(cfg, peer, profile))
        print(f"  {path}")
    print("Имя файла станет именем туннеля. В файлах приватный ключ: после импорта на устройстве\n"
          f"удалите их и там, и здесь — rm -r {target}")
    return 0


def main():
    parser = argparse.ArgumentParser(
        description="Клиенты WireGuard по inventory.yaml: ключи, peers на роутере, профили.",
        epilog="Подробности — в начале файла и в runbooks/vpn.md.",
    )
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("check", help="сверить роутер со списком клиентов; без секретов")
    commands.add_parser("plan", help="показать, что изменит apply")
    sub = commands.add_parser("apply", help="создать ключи и привести peers к списку (владелец)")
    sub.add_argument("--yes", action="store_true", help="не спрашивать подтверждения")
    sub = commands.add_parser("add", help="новый клиент: inventory.yaml, ключ, peer")
    sub.add_argument("name", help="имя клиента, например xio-iph")
    sub.add_argument("device", help="что это за устройство, в кавычках")
    sub.add_argument("--address", help="адрес в подсети VPN; по умолчанию — следующий свободный")
    sub.add_argument("--yes", action="store_true", help="не спрашивать подтверждения")
    sub = commands.add_parser("remove", help="убрать клиента отовсюду")
    sub.add_argument("name")
    sub.add_argument("--yes", action="store_true", help="не спрашивать подтверждения")
    sub = commands.add_parser("show", help="QR-коды профилей клиента")
    sub.add_argument("name")
    sub.add_argument("profile", nargs="?", choices=("home", "full"), help="только один профиль")
    sub = commands.add_parser("export", help="файлы .conf профилей клиента")
    sub.add_argument("name")
    sub.add_argument("--to", help="каталог; по умолчанию secrets/wireguard/export/<имя>/")
    args = parser.parse_args()
    handlers = {"check": command_check, "plan": command_plan, "apply": command_apply,
                "add": command_add, "remove": command_remove, "show": command_show,
                "export": command_export}
    return handlers[args.command](load(), args)


if __name__ == "__main__":
    sys.exit(main())
