# Обновление UniFi: прошивки точек и Network

С домашнего адреса серверы загрузок Ubiquiti отвечают `451` (`inventory.yaml`,
`services.unifi-controller.geo_block`). Кнопки Update в контроллере поэтому не работают: ни
у точек, ни у приложения Network. Обновляем файлами, скачанными на ПК через домашний прокси
в NordVPN (`proxy-nord.home.xionix.xyz:3128`, `runbooks/wireproxy.md`; до этапа 21 — через
wireproxy на самом ПК). Оба способа применены на этапе 11 (2026-12-15); автообновление
в контроллере выключено.

Все команды — в терминале основного ПК (10.77.10.50).

## Где брать версию, ссылку и контрольную сумму

Официальный список прошивок отвечает напрямую, без прокси:

```
curl --noproxy '*' -s 'https://fw-update.ubnt.com/api/firmware-latest?filter=eq~~channel~~release&limit=999' -o /tmp/fw.json
python3 - <<'EOF'
import json
want = {('unifi-firmware', 'UAPA693'),             # прошивка U7 Lite
        ('unifi', 'uos-deb13-amd64'),              # Network для UniFi OS Server
        ('unifi-matter-controller', 'uos-deb13-amd64'),
        ('temurin-25-jre', 'uos-deb13-amd64'),
        ('adoptium-ca-certificates', 'uos-deb13-amd64')}
for f in json.load(open('/tmp/fw.json'))['_embedded']['firmware']:
    if (f['product'], f['platform']) in want:
        print(f['product'], f['version'], f['sha256_checksum'], f['_links']['data']['href'], sep='\n  ')
EOF
```

Файл скачивается через прокси и сверяется с суммой из списка:

```
mkdir -p ~/homenet-fw && cd ~/homenet-fw
curl -x http://proxy-nord.home.xionix.xyz:3128 -fL -o <имя файла> <ссылка>
echo "<sha256>  <имя файла>" | sha256sum -c -
```

Временный HTTP-сервер на ПК — с него файл забирают точка и контейнер контроллера:

```
(cd ~/homenet-fw && nohup python3 -m http.server 8011 --bind 10.77.10.50 >/dev/null 2>&1 &)
```

После работы: `pkill -f 'http.server 8011'; rm -rf ~/homenet-fw`.

## Прошивка точки

1. Скачать файл прошивки (`unifi-firmware`, платформа `UAPA693`) и поднять HTTP-сервер.
2. В контроллере: UniFi Devices → точка → Settings → Manage → Custom Update — вставить
   `http://10.77.10.50:8011/<имя файла>` и подтвердить. Около пяти минут кабель точки не
   трогать; точка вернётся в Online с новой версией.
3. Запасные пути, если поле не сработало (из статьи Ubiquiti «Advanced Updating Techniques»,
   на этапе 11 не понадобились). Логин и пароль — UniFi Devices → Device Updates and Settings →
   Device SSH Settings; у заводской точки — `ui`/`ui`.
   - `ssh <логин>@<адрес точки>`, в ней `upgrade http://10.77.10.50:8011/<имя файла>`;
   - либо `scp -O <файл> <логин>@<адрес точки>:/tmp/fwupdate.bin`, затем в ней
     `syswrapper.sh upgrade2 &`.

Новая точка (этап 24): включить в свой порт роутера, закрепить адрес блоком из шага 2
`guides/11-wifi-first-aps.md` (дописав порт и имя в список), принять в контроллере, обновить.

## Network в UniFi OS Server

Пакет `unifi` ставится внутрь контейнера контроллера вместе с зависимостями, которых там нет.
Официально для UniFi OS Server этот путь не описан; для консолей Ubiquiti описывает то же
самое — `.deb` и `apt-get install` в оболочке UniFi OS.

1. ⚠ Снимок VM — единственный откат:
   `ssh pve 'qm snapshot 122 before-network-update'`.
2. Скачать `unifi` нужной версии в `~/homenet-fw/net/` и посмотреть его зависимости:
   `ar p unifi.deb control.tar.gz | tar -xzO | grep -a -m1 -A5 '^Depends'`.
   На 11.1.61 это были `unifi-matter-controller` (= 1.0.3), `temurin-25-jre` (≥ 25.0.5,
   ему нужен `adoptium-ca-certificates`) и `unifi-core` (≥ 6.0.91). `unifi-core` — часть
   UniFi OS Server: если он старше требуемого, сначала обновляется сам UniFi OS Server.
   Остальные зависимости скачать туда же.
3. Поднять HTTP-сервер и проверить без изменений, что набор ставится:

```
uos() { ssh unifi "sudo su -s /bin/bash uosserver -c 'cd ~; podman exec -i \$(podman ps -q | head -n1) bash -s'"; }
uos <<'EOF'
dpkg-query -W -f='${Package} ${Version} (${db:Status-Abbrev})\n' unifi unifi-core 2>&1
mkdir -p /tmp/net && cd /tmp/net || exit 1
for f in <имена файлов через пробел>; do curl -fsS -m 300 -o $f http://10.77.10.50:8011/net/$f || exit 1; done
sha256sum *.deb
apt-get install --simulate --no-remove /tmp/net/*.deb 2>&1 | grep -E "^(Inst|Remv|E:)|Depends:|newest version"
EOF
```

   Суммы сверить со списком. В строках `Inst` должны быть только скачанные пакеты, строк
   `Remv` и `E:` быть не должно. Иначе не ставить.

4. ⚠ Установка (веб-интерфейс пропадёт на несколько минут, Wi-Fi работает):

```
uos <<'EOF'
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-remove -o Dpkg::Options::=--force-confold /tmp/net/*.deb 2>&1 | tail -30
dpkg-query -W -f='${Package} ${Version} (${db:Status-Abbrev})\n' unifi
EOF
```

   Флаг `--no-download` не добавлять: с ним `apt` отказывается ставить локальные файлы
   (`Pathname to install is not absolute`).

5. Проверить: в браузере Settings → Updates — новая версия Network, точки Online. Затем
   `ssh unifi 'sudo systemctl restart uosserver'` и та же проверка ещё раз — версия должна
   пережить перезапуск. Убрать файлы: `uos <<<'rm -rf /tmp/net'`.
6. Всё работает — удалить снимок: `ssh pve 'qm delsnapshot 122 before-network-update'`.
   Не работает — `ssh pve 'qm rollback 122 before-network-update && qm start 122'`.

## UniFi OS Server

Сам UniFi OS Server после установки (этап 10) не обновлялся. Установщик новой версии — тот же
список, продукт `unifi-os-server`, платформа `linux-x64`; первая установка —
`guides/10-unifi-controller.md`, шаг 3. Обновление поверх работающего контроллера не проверено:
перед ним — снимок VM, как выше.
