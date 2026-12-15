#!/usr/bin/env python3
"""Сверяет DNS со списком имён из inventory.yaml (dns.records) и приводит его в порядок.

    scripts/dns.py check    — сверить: статические записи роутера и ответы резолверов.
                              Ничего не меняет, секретов не читает.
    scripts/dns.py plan     — показать, что изменит apply на роутере и в Cloudflare.
                              Ничего не меняет; для Cloudflare нужен токен.
    scripts/dns.py apply    — привести роутер и Cloudflare к inventory.yaml.
                              Запускает владелец: пишет на роутер под admin и в Cloudflare.

    --only router|cloudflare  — plan и apply: только одна сторона (роутер — и без интернета)
    --yes                     — apply: не спрашивать подтверждения

Источник правды — dns.records в inventory.yaml:

    имя: {a: <IPv4 или путь в inventory.yaml>, where: [cloudflare, router]}

  a      — адрес или путь к нему (devices.rb5009.ip, wan.public_ip): адрес задаётся один раз,
           у устройства или сервиса;
  where  — cloudflare: публичная запись A, только DNS, TTL Auto;
           router: статическая запись на роутере (dns.resolver), TTL — dns.static_ttl.

Веб-имена из dns.web_names в Cloudflare покрывает запись со звёздочкой, а на роутере скрипт
заводит каждому свою статическую запись с её адресом: звёздочку роутер не умеет, а имена
должны работать и без интернета. В dns.records их вписывать не нужно.

Что скрипт считает своим:
  - на роутере — весь /ip/dns/static: записи, которых нет в dns.records, удаляются; записи
    с regexp только показываются;
  - в Cloudflare — записи A, AAAA и CNAME на именах из dns.records и любые записи с
    комментарием, начинающимся с «homenet». Остальное в зоне не трогается; чужая запись
    внутри dns.internal_zone показывается как предупреждение. TXT (проверка сертификата)
    не трогаются никогда.

Доступы:
  - чтение роутера — scripts/ros.sh (пользователь только для чтения);
  - запись на роутер — `ssh <dns.resolver>` из ~/.ssh/config владельца (admin);
  - Cloudflare — токен с правом Zone → DNS → Edit на зону dns.owned_domain: переменная
    CLOUDFLARE_API_TOKEN или файл secrets/cloudflare-dns-token (вне git). Запросы идут
    напрямую, мимо HTTPS_PROXY: токен ограничен домашним адресом.

check сначала спрашивает серверы зоны (они ничего не кэшируют) и не задаёт публичным
резолверам и роутеру вопрос об имени, которого в зоне ещё нет: отказ кэшируется на полчаса.

Код возврата: 0 — расхождений нет, 1 — есть (check, plan) или применить не удалось (apply),
2 — ошибка в inventory.yaml или в окружении.
Нужны yq (пакет go-yq) и dig (пакет bind). Порядок работы — runbooks/dns.md.
"""
import argparse
import json
import os
import re
import shlex
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import NoReturn

REPO = Path(__file__).resolve().parent.parent
INVENTORY = REPO / "inventory.yaml"
TOKEN_FILE = REPO / "secrets" / "cloudflare-dns-token"
API = "https://api.cloudflare.com/client/v4"
MARKER = "homenet"                       # с этого начинается комментарий своей записи
CF_COMMENT = "homenet: scripts/dns.py"   # комментарий новой записи в Cloudflare
ROUTER_COMMENT = "inventory.yaml dns.records"
ADDRESS_TYPES = ("A", "AAAA", "CNAME")
PROBE = "dns-check-probe"                # заведомо не заведённое имя — для записи со звёздочкой

IPV4 = re.compile(r"^(25[0-5]|2[0-4]\d|1?\d?\d)(\.(25[0-5]|2[0-4]\d|1?\d?\d)){3}$")
NAME = re.compile(r"^(\*\.)?([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$")


def die(message) -> NoReturn:
    print(f"dns.py: {message}", file=sys.stderr)
    sys.exit(2)


def run(command, timeout=30):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    except FileNotFoundError:
        die(f"не найдена программа {command[0]}")
    except subprocess.TimeoutExpired:
        die(f"нет ответа за {timeout} с: {' '.join(command[:3])} …")


# --- inventory.yaml -------------------------------------------------------------------------

def lookup(inventory, path):
    node = inventory
    for key in path.split("."):
        if not isinstance(node, dict) or key not in node:
            return None
        node = node[key]
    return node


def load():
    """Читает inventory.yaml и возвращает проверенные настройки и список записей."""
    result = run(["yq", "-o", "json", "explode(.)", str(INVENTORY)])
    if result.returncode != 0:
        die(f"не читается {INVENTORY}: {result.stderr.strip()}")
    inventory = json.loads(result.stdout)
    dns = inventory.get("dns") or {}
    for key in ("owned_domain", "internal_zone", "resolver", "upstream", "static_ttl", "records"):
        if not dns.get(key):
            die(f"в inventory.yaml нет dns.{key}")

    zone, internal = dns["owned_domain"], dns["internal_zone"]
    router_ip = lookup(inventory, f"devices.{dns['resolver']}.ip")
    if not router_ip:
        die(f"в inventory.yaml нет devices.{dns['resolver']}.ip")

    errors, records = [], []
    for name, spec in dns["records"].items():
        spec = spec or {}
        where = spec.get("where") or []
        target = str(spec.get("a", ""))
        address = target if IPV4.match(target) else lookup(inventory, target)
        if not NAME.match(name):
            errors.append(f"{name}: имя — строчные буквы, цифры и дефис")
        if not isinstance(address, str) or not IPV4.match(address):
            errors.append(f"{name}: a: {target!r} — не адрес IPv4 и не путь к нему")
        if not where or set(where) - {"cloudflare", "router"}:
            errors.append(f"{name}: where — непустой список из cloudflare и router")
        if "cloudflare" in where and not (name == zone or name.endswith("." + zone)):
            errors.append(f"{name}: where: cloudflare, но имя не в зоне {zone}")
        if "router" in where and name.startswith("*."):
            errors.append(f"{name}: запись со звёздочкой на роутере не поддерживается")
        if name.endswith("." + internal):
            label = name[: -len(internal) - 1]
            if "." in label:
                errors.append(f"{name}: в {internal} имена одного уровня (docs/design.md, «DNS»)")
        records.append({"name": name, "a": address, "where": where})

    # Веб-имя обслуживает reverse proxy через запись со звёздочкой; своя запись на том же
    # имени увела бы его на другой адрес. На роутере звёздочки нет — каждому веб-имени там
    # заводится своя запись с её адресом.
    by_name = {r["name"]: r for r in records}
    wildcard = by_name.get("*." + internal)
    web_names = dns.get("web_names") or {}
    if web_names and not wildcard:
        errors.append(f"dns.web_names задан, а записи *.{internal} нет")
    for web in web_names:
        name = f"{web}.{internal}"
        own = by_name.get(name)
        if not NAME.match(name) or "." in web:
            errors.append(f"dns.web_names: {web} — одно слово из строчных букв, цифр и дефиса")
        elif own and wildcard and own["a"] != wildcard["a"]:
            errors.append(f"{name}: веб-имя из dns.web_names занято записью с другим адресом")
        elif not own and wildcard:
            records.append({"name": name, "a": wildcard["a"], "where": ["router"]})

    if errors:
        die("ошибки в dns.records:\n  " + "\n  ".join(errors))
    return {
        "zone": zone, "internal": internal, "router": dns["resolver"], "router_ip": router_ip,
        "upstream": dns["upstream"], "nameservers": dns.get("nameservers") or [],
        "ttl": str(dns["static_ttl"]), "records": records,
    }


# --- роутер ---------------------------------------------------------------------------------

def seconds(value):
    """Время RouterOS («5m», «1d», «1w2d», «00:05:00») в секундах."""
    value = value.strip()
    units = {"w": 604800, "d": 86400, "h": 3600, "m": 60, "s": 1}
    total, rest = 0, value
    clock = re.search(r"(\d+):(\d+):(\d+)$", value)
    if clock:
        hours, minutes, secs = map(int, clock.groups())
        total += hours * 3600 + minutes * 60 + secs
        rest = value[: clock.start()]
    for number, unit in re.findall(r"(\d+)([wdhms])", rest):
        total += int(number) * units[unit]
    return total


def router_read(cfg):
    """Статические записи роутера: список словарей из `/ip/dns/static/export terse`."""
    result = run([str(REPO / "scripts" / "ros.sh"), cfg["router"], "/ip/dns/static/export terse"])
    if result.returncode != 0:
        die(f"роутер {cfg['router']} не читается: {result.stderr.strip() or result.stdout.strip()}")
    entries = []
    for line in result.stdout.splitlines():
        if line.startswith("#") or not line.strip():
            continue
        tokens = shlex.split(line)
        if "add" not in tokens:
            continue
        entry = dict(t.split("=", 1) for t in tokens[tokens.index("add") + 1:] if "=" in t)
        entries.append(entry)
    return entries


def router_diff(cfg, entries):
    """Возвращает (действия, предупреждения). Действие: (вид, имя, адрес, пояснение)."""
    want = {r["name"]: r["a"] for r in cfg["records"] if "router" in r["where"]}
    have, actions, notes = {}, [], []
    for entry in entries:
        if "name" in entry:
            have.setdefault(entry["name"], []).append(entry)
        else:
            notes.append(f"запись с regexp={entry.get('regexp', '?')} — не моя, уберите руками, если лишняя")

    for name, address in want.items():
        found = have.get(name, [])
        if not found:
            actions.append(("add", name, address, ""))
            continue
        wrong = []
        if len(found) > 1:
            wrong.append(f"записей {len(found)}")
        entry = found[0]
        if entry.get("type", "A") != "A":
            wrong.append(f"тип {entry['type']}")
        if entry.get("address") != address:
            wrong.append(f"адрес {entry.get('address', '—')}")
        if seconds(entry.get("ttl", "1d")) != seconds(cfg["ttl"]):
            wrong.append(f"TTL {entry.get('ttl', '1d')}")
        if entry.get("disabled") == "yes":
            wrong.append("выключена")
        if entry.get("match-subdomain") == "yes":
            wrong.append("match-subdomain")
        if wrong:
            actions.append(("replace", name, address, ", ".join(wrong)))
    for name, found in have.items():
        if name not in want:
            actions.append(("remove", name, found[0].get("address", ""), "нет в dns.records"))
    return actions, notes


def router_commands(cfg, actions):
    commands = []
    for kind, name, address, _ in actions:
        if kind in ("replace", "remove"):
            commands.append(f'/ip/dns/static/remove [find name="{name}"]')
        if kind in ("add", "replace"):
            commands.append(
                f'/ip/dns/static/add name={name} address={address} ttl={cfg["ttl"]} '
                f'comment="{ROUTER_COMMENT}"'
            )
    if commands:
        commands.append("/ip/dns/cache/flush")
    return commands


def router_apply(cfg, actions):
    # Команды уходят пачками: одна длинная строка может не поместиться в консоль RouterOS.
    batches, batch = [], []
    for command in router_commands(cfg, actions):
        if batch and len("; ".join(batch + [command])) > 900:
            batches.append(batch)
            batch = []
        batch.append(command)
    batches.append(batch)
    for batch in batches:
        result = run(["ssh", "-o", "BatchMode=yes", cfg["router"], "; ".join(batch)])
        output = (result.stdout + result.stderr).strip()
        if output:
            print(f"  ответ роутера: {output}")
        if result.returncode != 0:
            print(f"  ssh {cfg['router']} завершился с кодом {result.returncode}")
            return


def router_print(cfg, actions, notes):
    words = {"add": "+ добавить", "replace": "~ заменить", "remove": "- удалить "}
    for kind, name, address, why in actions:
        detail = f" (сейчас: {why})" if kind == "replace" else f" ({why})" if why else ""
        print(f"  {words[kind]}  {name} → {address}{detail}")
    for note in notes:
        print(f"  ! {note}")


# --- Cloudflare -----------------------------------------------------------------------------

def cf_token():
    token = os.environ.get("CLOUDFLARE_API_TOKEN", "").strip()
    if not token and TOKEN_FILE.is_file():
        if TOKEN_FILE.stat().st_mode & 0o077:
            print(f"dns.py: {TOKEN_FILE} читается не только владельцем — chmod 600", file=sys.stderr)
        token = TOKEN_FILE.read_text().strip()
    if not token:
        die(
            f"нет токена Cloudflare: ни CLOUDFLARE_API_TOKEN, ни {TOKEN_FILE.relative_to(REPO)}.\n"
            "  Как создать — runbooks/dns.md; без токена: --only router или scripts/dns.py check"
        )
    return token


class Cloudflare:
    def __init__(self, zone):
        self.token = cf_token()
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))  # мимо прокси
        zones = self.call("GET", f"/zones?name={zone}")
        if not zones:
            die(f"токен не видит зону {zone} — проверьте, на какую зону он выдан")
        self.zone_id = zones[0]["id"]

    def call(self, method, path, body=None):
        request = urllib.request.Request(
            API + path, method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={"Authorization": f"Bearer {self.token}", "Content-Type": "application/json"},
        )
        try:
            with self.opener.open(request, timeout=20) as response:
                answer = json.load(response)
        except urllib.error.HTTPError as error:
            try:
                problems = json.load(error).get("errors") or []
            except ValueError:
                problems = []
            text = "; ".join(f"{p.get('code')}: {p.get('message')}" for p in problems) or error.reason
            die(
                f"Cloudflare отказал ({error.code}) на {method} {path.split('?')[0]}: {text}\n"
                "  401/403 — токен неверен, не на ту зону или запрос пришёл не с адреса,\n"
                "  которым ограничен токен (runbooks/dns.md)"
            )
        except (urllib.error.URLError, TimeoutError) as error:
            die(f"Cloudflare недоступен: {getattr(error, 'reason', error)}")
        if not answer.get("success"):
            die(f"Cloudflare: {answer.get('errors')}")
        self.info = answer.get("result_info") or {}
        return answer["result"]

    def records(self):
        found, page = [], 1
        while True:
            found += self.call("GET", f"/zones/{self.zone_id}/dns_records?per_page=100&page={page}")
            if page >= self.info.get("total_pages", 1):
                return found
            page += 1


def cf_wanted(address):
    return {"type": "A", "content": address, "proxied": False, "ttl": 1}


def cf_diff(cfg, existing):
    """Возвращает (действия, предупреждения). Действие: (вид, запись Cloudflare или None,
    имя, адрес, пояснение); виды — delete, create, update."""
    want = {r["name"]: r["a"] for r in cfg["records"] if "cloudflare" in r["where"]}
    at = {}
    for record in existing:
        if record["type"] in ADDRESS_TYPES:
            at.setdefault(record["name"].lower(), []).append(record)

    deletes, changes, notes = [], [], []
    for name, address in want.items():
        found = at.get(name, [])
        a_records = [r for r in found if r["type"] == "A"]
        keep = next((r for r in a_records if r["content"] == address), a_records[0] if a_records else None)
        for record in found:
            if record is not keep:
                deletes.append(("delete", record, name, record["content"], f"лишняя {record['type']} на имени из dns.records"))
        if keep is None:
            changes.append(("create", None, name, address, ""))
            continue
        wrong = []
        if keep["content"] != address:
            wrong.append(f"адрес {keep['content']}")
        if keep.get("proxied"):
            wrong.append("Proxied")
        if keep.get("ttl") != 1:
            wrong.append(f"TTL {keep.get('ttl')}")
        if not (keep.get("comment") or "").startswith(MARKER):
            wrong.append("нет пометки homenet")
        if wrong:
            changes.append(("update", keep, name, address, ", ".join(wrong)))

    internal = cfg["internal"]
    for name, found in at.items():
        if name in want:
            continue
        for record in found:
            if (record.get("comment") or "").startswith(MARKER):
                deletes.append(("delete", record, name, record["content"], "помечена homenet, нет в dns.records"))
            elif name == internal or name.endswith("." + internal):
                notes.append(f"чужая запись {name} {record['type']} {record['content']} — не трогаю")
    return deletes + changes, notes


def cf_apply(cloudflare, actions):
    base = f"/zones/{cloudflare.zone_id}/dns_records"
    for kind, record, name, address, _ in actions:   # удаления идут первыми: A и CNAME не уживаются
        if kind == "delete":
            cloudflare.call("DELETE", f"{base}/{record['id']}")
        elif kind == "create":
            cloudflare.call("POST", base, {"name": name, "comment": CF_COMMENT, **cf_wanted(address)})
        else:
            comment = record.get("comment") or ""
            body = {"name": name, "comment": comment if comment.startswith(MARKER) else CF_COMMENT}
            cloudflare.call("PATCH", f"{base}/{record['id']}", {**body, **cf_wanted(address)})


def cf_print(actions, notes):
    words = {"create": "+ создать  ", "update": "~ исправить", "delete": "- удалить  "}
    for kind, record, name, address, why in actions:
        kind_of = record["type"] if record else "A"
        detail = f" (сейчас: {why})" if kind == "update" else f" ({why})" if why else ""
        print(f"  {words[kind]}  {name} {kind_of} → {address}{detail}")
    for note in notes:
        print(f"  ! {note}")


# --- команды --------------------------------------------------------------------------------

def gather(cfg, only):
    """Читает обе стороны и возвращает их расхождения с inventory.yaml."""
    state = {}
    if only in (None, "router"):
        state["router"] = router_diff(cfg, router_read(cfg))
    if only in (None, "cloudflare"):
        cloudflare = Cloudflare(cfg["zone"])
        state["cloudflare"] = cf_diff(cfg, cloudflare.records()) + (cloudflare,)
    return state


def show(cfg, state):
    count = 0
    if "router" in state:
        actions, notes = state["router"]
        print(f"Роутер {cfg['router']}, /ip/dns/static:" + ("" if actions or notes else " расхождений нет"))
        router_print(cfg, actions, notes)
        count += len(actions)
    if "cloudflare" in state:
        actions, notes, _ = state["cloudflare"]
        print(f"Cloudflare, зона {cfg['zone']}:" + ("" if actions or notes else " расхождений нет"))
        cf_print(actions, notes)
        count += len(actions)
    return count


def command_plan(cfg, args):
    count = show(cfg, gather(cfg, args.only))
    if not count:
        print("Изменений нет.")
        return 0
    print(f"Изменений: {count}. Применить — scripts/dns.py apply")
    return 1


def command_apply(cfg, args):
    state = gather(cfg, args.only)
    if not show(cfg, state):
        print("Изменений нет.")
        return 0
    if not args.yes:
        if not sys.stdin.isatty():
            die("apply без терминала — только с --yes")
        if input("Применить? [y/N] ").strip().lower() not in ("y", "yes", "д", "да"):
            print("Отменено, ничего не изменено.")
            return 1
    if state.get("router", ([],))[0]:
        print(f"Роутер {cfg['router']}: применяю…")
        router_apply(cfg, state["router"][0])
    if state.get("cloudflare", ([],))[0]:
        print("Cloudflare: применяю…")
        cf_apply(state["cloudflare"][2], state["cloudflare"][0])
    print("Сверка после применения:")
    if show(cfg, gather(cfg, args.only)):
        print("Остались расхождения — см. выше.")
        return 1
    print("Готово. Ответы резолверов — scripts/dns.py check (новое имя публичные резолверы\n"
          "видят сразу; изменённый адрес — когда выйдет TTL, до 5 минут).")
    return 0


def ask(resolver, name, recurse=True):
    command = ["dig", "+short", "+time=3", "+tries=2", "A", name, f"@{resolver}"]
    if not recurse:
        command.insert(1, "+norecurse")
    lines = run(command).stdout.split()
    return ",".join(sorted(line for line in lines if IPV4.match(line)))


def command_check(cfg, args):
    failed = 0
    actions, notes = router_diff(cfg, router_read(cfg))
    print(f"Роутер {cfg['router']}, /ip/dns/static:" + ("" if actions or notes else " расхождений нет"))
    router_print(cfg, actions, notes)
    failed += len(actions)

    listed = run(["dig", "+short", "+time=3", "+tries=2", "NS", cfg["zone"], f"@{cfg['upstream'][0]}"])
    nameservers = sorted(line.rstrip(".") for line in listed.stdout.split()) or cfg["nameservers"]
    if not nameservers:
        die(f"не удалось узнать серверы имён зоны {cfg['zone']}")

    def query_name(name):
        return f"{PROBE}.{name[2:]}" if name.startswith("*.") else name

    def report(label, rows):
        nonlocal failed
        print(f"== {label}")
        for name, expected, got in rows:
            if got is None:
                print(f"  --    {name:<30} не спрашиваю: в зоне записи нет")
            elif got == expected:
                print(f"  ok    {name:<30} {got}")
            else:
                print(f"  FAIL  {name:<30} ждали {expected}, пришло {got or 'ничего'}")
                failed += 1

    public = [r for r in cfg["records"] if "cloudflare" in r["where"]]
    in_zone = {r["name"]: True for r in public}
    for server in nameservers:
        rows = []
        for record in public:
            got = ask(server, query_name(record["name"]), recurse=False)
            in_zone[record["name"]] &= got == record["a"]
            rows.append((record["name"], record["a"], got))
        report(f"{server} (сервер зоны {cfg['zone']})", rows)

    # Имя, которого нет в зоне, у кэширующих резолверов не спрашивается; своё роутер знает сам.
    for resolver in cfg["upstream"]:
        report(f"{resolver} (публичный резолвер)", [
            (r["name"], r["a"], ask(resolver, query_name(r["name"])) if in_zone[r["name"]] else None)
            for r in public
        ])
    report(f"{cfg['router_ip']} (роутер)", [
        (r["name"], r["a"],
         ask(cfg["router_ip"], query_name(r["name"])) if "router" in r["where"] or in_zone[r["name"]] else None)
        for r in cfg["records"]
    ])

    if failed:
        print(f"Расхождений: {failed}. Что изменить — scripts/dns.py plan")
        return 1
    print("Всё сходится.")
    return 0


def main():
    parser = argparse.ArgumentParser(
        description="DNS по inventory.yaml (dns.records): сверка и приведение в порядок.",
        epilog="Подробности — в начале файла и в runbooks/dns.md.",
    )
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("check", help="сверить записи роутера и ответы резолверов; без секретов")
    for name, text in (("plan", "показать, что изменит apply"), ("apply", "привести к inventory.yaml (владелец)")):
        sub = commands.add_parser(name, help=text)
        sub.add_argument("--only", choices=("router", "cloudflare"), help="только одна сторона")
        if name == "apply":
            sub.add_argument("--yes", action="store_true", help="не спрашивать подтверждения")
    args = parser.parse_args()
    cfg = load()
    return {"check": command_check, "plan": command_plan, "apply": command_apply}[args.command](cfg, args)


if __name__ == "__main__":
    sys.exit(main())
