# Этап 10. Контроллер UniFi

Написан 2026-12-15 под Proxmox VE 9.3.1, Debian 13 и UniFi OS Server 6.0.24 (Network 10.6.109).
Перед написанием я снял состояние под `claude`: на сервере одна VM 100, контейнеров нет,
свободно 11 ГБ памяти, `local-lvm` занят на 2 %, каталог `/var/lib/vz/import` пуст, у процессора
есть AVX и AVX2; на роутере закреплены аренды `pc`, `crs310`, `ninkear-m7`, адрес 10.77.10.22
свободен. Сверено с документацией:

- Proxmox VE 9.3.1 — pve.proxmox.com/pve-docs: `qm(1)` и глава «Cloud-Init Support»
  (`import-from`, `--ide2 …:cloudinit`, `--sshkeys`, `--ipconfig0`, `--ciupgrade`,
  `qm disk resize`, `qm guest passwd`).
- Debian — cloud.debian.org: образ `debian-13-generic-amd64.qcow2` (417 МБ) и `SHA512SUMS`;
  по списку пакетов образа: cloud-init 25.1, netplan, `sudo`, `curl`, `unattended-upgrades`
  есть, `qemu-guest-agent` нет. В trixie: podman 5.4.2, slirp4netns 1.2.1, passt.
- UniFi OS Server — help.ui.com «Self-Hosting UniFi» (редакция 2026-12-10): Debian 13
  поддерживается, нужны podman 4.9.3+ и slirp4netns 1.2+, минимум 2 ГБ памяти и 10 ГБ диска,
  для 25 устройств — 2 ядра, 2 ГБ памяти, 2 ГБ swap, 50 ГБ; команды установки и `systemctl …
  uosserver`. Версия, адрес и контрольная сумма установщика — из fw-update.ubnt.com
  (официальный список прошивок), 6.0.24 от 2026-12-09. U7 Lite требует Network 9.0.114+
  (techspecs.ui.com).

Что взято из неофициальных источников или не подтверждено — помечено «(не проверено)»
и собрано в конце.

**Применён 2026-12-15.** Выгрузки после этапа — `devices/rb5009/export.rsc`
и `devices/ninkear-m7/etc/pve/qemu-server/122.conf`; что выяснилось — раздел «Итог применения»
в конце. Шаг 3 при применении переписан: скачивание установщика прямо из VM упёрлось
в региональное ограничение.

Адреса и имена — из `inventory.yaml`. Здесь они повторены, чтобы гайд читался без репозитория.

## Цель

- На сервере работает VM 122 `unifi-controller` (Debian 13, UniFi OS Server): адрес
  10.77.10.22 арендой в MAIN, запускается вместе с сервером, вход — `ssh unifi`.
- Веб-интерфейс контроллера открывается из MAIN, учётная запись локальная, без облака UI;
  автобэкап включён. Точки пока не подключаются — это этап 11.

## Допущения

- **Debian ставится из официального облачного образа** `generic` с cloud-init, а не
  установщиком с ISO: без ручной установки, ключ SSH и DHCP задаются с хоста. Вариант
  `generic`, а не `genericcloud`: у него полное ядро.
- **VM:** номер 122 (100 + последний октет адреса), 2 ядра, 4 ГБ памяти, диск 50 ГБ на
  `local-lvm` (тонкий, место занимается по мере записи), тип процессора `host`, автозапуск,
  firewall Proxmox на интерфейсе не включён. Интерфейс — `vmbr0` без тега, то есть MAIN.
- **MAC интерфейса — `BC:24:11:77:10:22`**, задан вручную (префикс Proxmox); аренда на роутере
  заводится до первого запуска, комментарий — `unifi-controller`.
- **Вход в VM** — пользователь `debian` (штатный в образе, `sudo` без пароля), только по ключу
  `~/.ssh/xio-pc` с ПК. Ключ макбука не добавляется. Пароля у `debian` нет; консоль на случай
  потери сети — раздел «Если что-то не так».
- **Claude в VM не входит**: состояние проверяю снаружи (HTTP с ПК, конфиг VM на хосте, аренда
  на роутере). Отдельный пользователь для чтения в VM не заводится.
- **В VM до установки:** пакеты `podman`, `slirp4netns`, `passt`, `uidmap`, `qemu-guest-agent`;
  файл подкачки 2 ГБ (рекомендация Ubiquiti); `/tmp` на диске, а не в памяти; часовой пояс
  `Europe/Minsk`. IPv6 в VM не выключается: с выключенным контроллер не стартует (не проверено).
- **Установщик скачивается на ПК через локальный wireproxy** и копируется в VM по `scp`:
  с домашнего адреса серверы загрузок Ubiquiti отвечают `451` (выяснилось при применении
  2026-12-15, первая редакция шага 3 качала прямо из VM). В VM ни VPN, ни прокси не ставятся.
  Тем же ограничением, вероятно, закрыты обновления контроллера и прошивок точек из интерфейса —
  это вопрос этапа 11, записан в `docs/plan.md`.
- **Версия — 6.0.24, адрес и контрольная сумма установщика зашиты в гайд.** Network остаётся
  10.6.109 из комплекта: U7 Lite он поддерживает. На Network 11 сейчас не обновляемся;
  настройки автообновления — как предложит мастер.
- **Имя контроллера в мастере — `homenet`.** Пароль администратора придумываете вы.
- **Автобэкап — раз в неделю**, хранение по умолчанию, на диск VM (как в дизайне).
- **«Стартует вместе с хостом» проверяется перезагрузкой сервера** на шаге 5: тестовая VM
  Home Assistant перезапустится вместе с ним, роутер, свитч и интернет не затронуты.
- **Полные бэкапы роутера и свитча не снимаются:** на роутер добавляется одна аренда, свитч
  не меняется.

## До начала

- Этап 9 закрыт; с ПК работают `ssh pve` и `ssh rb5009`.
- Придуман пароль администратора контроллера; хранится вне git (менеджер паролей или
  `secrets/`).
- Браузер на ПК. Времени — около часа: образ (417 МБ) и установщик (722 МБ) качаются на
  100 Мбит/с, первый запуск контроллера — несколько минут.
- На ПК запущен wireproxy (`127.0.0.1:25345`): через него скачивается установщик.
- Все команды — в терминале основного ПК, блоки вставляются целиком.

## Шаги

### 1. Аренда и VM

```
cd ~/work/dmkulazhenko/homenet
ssh rb5009 '/ip/dhcp-server/lease/add server=main mac-address=BC:24:11:77:10:22 address=10.77.10.22 comment=unifi-controller; /ip/dhcp-server/lease/print where comment=unifi-controller'
ssh pve 'cat > /root/stage-10-key.pub' < ~/.ssh/xio-pc.pub
ssh pve 'bash -s' <<'EOF'
set -eu
ID=122; MAC=BC:24:11:77:10:22
IMG=debian-13-generic-amd64.qcow2
URL=https://cloud.debian.org/images/cloud/trixie/latest
stop() { echo "СТОП: $*" >&2; exit 1; }
[ ! -e /etc/pve/qemu-server/$ID.conf ] && [ ! -e /etc/pve/lxc/$ID.conf ] || stop "номер $ID занят"
grep -q '^ssh-' /root/stage-10-key.pub || stop "в /root/stage-10-key.pub нет ключа"
cd /var/lib/vz/import
wget -nv -O "$IMG" "$URL/$IMG"
wget -nv -O - "$URL/SHA512SUMS" | grep " $IMG\$" | sha512sum -c - || stop "контрольная сумма образа не сошлась"
qm create $ID --name unifi-controller --ostype l26 --cpu host --cores 2 --memory 4096 \
    --scsihw virtio-scsi-pci --scsi0 "local-lvm:0,import-from=/var/lib/vz/import/$IMG,discard=on,ssd=1" \
    --ide2 local-lvm:cloudinit --boot order=scsi0 --serial0 socket --vga serial0 \
    --net0 "virtio=$MAC,bridge=vmbr0" --agent enabled=1 --onboot 1 \
    --ipconfig0 ip=dhcp --sshkeys /root/stage-10-key.pub --ciupgrade 0
qm disk resize $ID scsi0 50G
qm start $ID
echo "ГОТОВО: VM $ID запущена"
EOF
sleep 60; ping -c 3 10.77.10.22
ssh rb5009 '/ip/dhcp-server/lease/print where mac-address=BC:24:11:77:10:22'
```

Что это делает: закрепляет аренду, скачивает на сервер образ Debian 13, создаёт из него VM 122
и запускает её.

Проверка: `debian-13-generic-amd64.qcow2: OK`, `ГОТОВО: VM 122 запущена`; `ping` проходит;
в арендах одна строка без флага `D` — 10.77.10.22, статус `bound`, имя `unifi-controller`.

Если не так:

- **«СТОП»** — на сервере ничего не создано, пришлите мне вывод. Блок можно запускать повторно
  (аренду второй раз добавлять не нужно — роутер ответит ошибкой, это не страшно).
- **`ping` не проходит** — подождите минуту и повторите две последние строки. Аренда так и не
  `bound` или у этого MAC появилась вторая строка с флагом `D` и адресом 10.77.10.1xx —
  пришлите мне вывод и `ssh pve 'qm status 122; qm config 122'`.

### 2. Debian: вход, обновление, подготовка

```
cat >> ~/.ssh/config <<'EOF'

# homenet: VM контроллера UniFi (этап 10)
Host unifi
    HostName 10.77.10.22
    User debian
    IdentityFile ~/.ssh/xio-pc
    IdentitiesOnly yes
EOF
ssh -o StrictHostKeyChecking=accept-new unifi 'cloud-init status --wait; hostname; ip -4 -br addr; df -h /'
ssh unifi 'sudo bash -s' <<'EOF'
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -o DPkg::Lock::Timeout=300 -y full-upgrade
apt-get -o DPkg::Lock::Timeout=300 -y install qemu-guest-agent podman slirp4netns passt uidmap
timedatectl set-timezone Europe/Minsk
if [ ! -e /swapfile ]; then
    fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
systemctl mask tmp.mount
echo "ГОТОВО: перезагрузка"
systemctl reboot
EOF
sleep 45
ssh unifi 'podman --version; free -m | grep -i swap; findmnt -n /tmp || echo "/tmp на диске"; df -h / | tail -1; timedatectl | grep -E "Time zone|synchronized"; systemctl is-active qemu-guest-agent'
ssh pve 'qm agent 122 ping && echo "агент отвечает"'
```

Что это делает: добавляет на ПК имя `unifi` для SSH, обновляет Debian, ставит podman
и гостевой агент, готовит swap и `/tmp`, перезагружает VM.

Проверка:

- первая команда: `status: done`, `unifi-controller`, у интерфейса 10.77.10.22/24, корень —
  около 50 ГБ;
- блок заканчивается строкой `ГОТОВО: перезагрузка` (после неё `ssh` может выругаться на
  закрытое соединение — норма);
- после перезагрузки: `podman version 5.…`, swap 2047, `/tmp на диске`, пояс `Europe/Minsk`,
  `System clock synchronized: yes`, `active`, `агент отвечает`.

Если `ssh unifi` после перезагрузки отвечает `Connection refused` или молчит — подождите
полминуты и повторите две последние строки.

### 3. Установка UniFi OS Server

Установщик скачивается на ПК через локальный wireproxy и копируется в VM: с домашнего адреса
`fw-download.ubnt.com` отвечает `451` (региональное ограничение).

```
F=uos-server-6.0.24-x64
curl -x http://127.0.0.1:25345 -fL -o /tmp/$F https://fw-download.ubnt.com/data/unifi-os-server/e092-linux-x64-6.0.24-505c8a4f-4ea0-58f5-8d6b-51c934151388.24-x64 \
  && (cd /tmp && echo "521b5ba4c627ad8a67e847a7bc935927db98892c2f93188a8f88f803df1cbcd4  $F" | sha256sum -c -) \
  && scp /tmp/$F unifi: \
  && ssh unifi "sha256sum $F && chmod +x $F" \
  && rm /tmp/$F \
  && ssh -t unifi "sudo ./$F"
```

Что это делает: скачивает установщик (722 МБ) на ПК, сверяет контрольную сумму, копирует в VM
и запускает. Цепочка останавливается на первой ошибке.

Руками: после `uos-server-6.0.24-x64: OK` и копирования установщик спросит подтверждение
(`Proceed?`) — ответьте `y`. Ждите до строки `INSTALLATION COMPLETE` и адреса вида
`https://10.77.10.22:…/`; это несколько минут.

Цепочка остановилась на `curl` — проверьте, что wireproxy на ПК запущен
(`curl -x http://127.0.0.1:25345 -sI https://fw-download.ubnt.com/ | head -1`).

```
ssh unifi 'systemctl is-enabled uosserver; systemctl is-active uosserver; sudo ss -tlnH | grep -E ":(11443|11143|8080) "; sudo ss -ulnH | grep -E ":(10001|3478) "'
for p in 11443 11143; do curl --noproxy '*' -sk -m 5 -o /dev/null -w "$p %{http_code}\n" https://10.77.10.22:$p/; done
```

Проверка: `enabled`, `active`; слушаются TCP 8080 и веб-порт, UDP 10001 и 3478; у одного из
двух портов код ответа не `000`.

- 3а. **Отвечает 11443** — ожидаемо, дальше.
- 3б. **Отвечает 11143** — дальше везде подставляйте его вместо 11443 и напишите мне при
  закрытии.
- 3в. **Установщик сообщил о тайм-ауте или оба порта дают `000`** — контроллер ещё
  поднимается: подождите пять минут и повторите блок проверки. Не помогло — пришлите мне
  `ssh unifi 'sudo systemctl status uosserver --no-pager | head -20; sudo journalctl -u uosserver -n 60 --no-pager'`.
- 3г. **Установщик остановился на нехватке места или памяти** — пришлите мне его вывод; VM
  не удаляйте.

### 4. Первый вход: локальная учётная запись и автобэкап

Руками, в браузере на ПК: `https://10.77.10.22:11443/` (сертификат самоподписанный —
согласиться).

1. Имя контроллера — `homenet`.
2. На экране учётной записи UI — **«Proceed Without a UI Account»**, затем **«Continue
   Anyway»** (формулировки для 6.0.24 — не проверено; смысл — продолжить без учётной записи UI).
3. Задайте пароль администратора (имя пользователя — какое предложит мастер, обычно `admin`),
   примите условия, **Finish**.
4. Спросит страну — Belarus. Предложит создать сеть Wi-Fi или подключить устройства —
   пропустите: это этап 11. Автообновление — как стоит по умолчанию.
5. После входа: **Settings → Control Plane → Console** — Remote Management выключен.
6. **Settings → Control Plane → Backups** — включите резервное копирование по расписанию:
   раз в неделю, место — локально, срок хранения по умолчанию.
7. **Settings → Control Plane → Updates** — запишите версии UniFi OS и Network. Ожидаются
   6.0.24 и 10.6.109; обновлять сейчас не нужно.

Развилки:

- 4а. Всё так — дальше.
- 4б. **Мастер не даёт продолжить без учётной записи UI** — остановитесь и напишите мне: это
  расходится с дизайном, предложу варианты.
- 4в. **Расписание бэкапов недоступно без учётной записи UI или пункта нет** — сделайте
  бэкап вручную там же, скачайте файл в `secrets/` на ПК, идите дальше и напишите мне при
  закрытии.
- 4г. **Версия Network ниже 9.0.114** — обновите Network там же, в Updates, до последней
  версии ветки 10.

### 5. Перезагрузка сервера: всё поднимается само

```
ssh pve reboot
sleep 90
for i in $(seq 60); do curl --noproxy '*' -sk -m 3 -o /dev/null https://10.77.10.22:11443/ && break; sleep 10; done
ssh pve 'qm list'
ssh unifi 'uptime; systemctl is-active uosserver'
curl --noproxy '*' -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.77.10.22:11443/
ssh rb5009 '/ip/dhcp-server/lease/print where server=main'
```

Что это делает: перезагружает сервер и ждёт (до 10 минут), пока контроллер ответит сам.

Проверка: в `qm list` обе VM `running`; `active`; код ответа не `000`; в арендах 10.77.10.22
без флага `D`, статус `bound`. В браузере вход прежним паролем работает.

Цикл дошёл до конца, а ответа нет — пришлите мне
`ssh pve 'qm list; qm config 122'` и `ssh unifi 'sudo systemctl status uosserver --no-pager | head -20'`.

### 6. Уборка и выгрузка

```
ssh pve 'rm -f /var/lib/vz/import/debian-13-generic-amd64.qcow2 /root/stage-10-key.pub'
ssh unifi 'rm -f ~/uos-server-6.0.24-x64'; rm -f /tmp/uos-server-6.0.24-x64
cd ~/work/dmkulazhenko/homenet
scripts/snapshot.sh
git status --short
```

Проверка: `rb5009: обновлён …`, `crs310: без изменений`, `ninkear-m7: обновлён …`;
в `git status` — `devices/rb5009/export.rsc`, `devices/ninkear-m7/etc/pve/qemu-server/122.conf`
и файлы, которые менял я (гайд, `inventory.yaml`).

Напишите «закрываем этап» и одной строкой: веб-порт (11443 или 11143), версии UniFi OS
и Network из шага 4, какие были развилки (3а–3г, 4а–4г). Остальное я сниму сам.

## Проверка этапа

Чекбоксы — в `docs/plan.md`, этап 10.

| Проверка | Где |
|---|---|
| VM с фиксированным MAC получает закреплённый адрес и стартует вместе с хостом | шаг 1: аренда `bound`; шаг 5: после перезагрузки сервера |
| Веб-интерфейс открывается из MAIN; веб-порт записан | шаг 3: `curl`; шаг 4: браузер; порт запишу в `inventory.yaml` при закрытии |
| Вход локальной учётной записью, без облака UI | шаг 4, пункты 2, 3 и 5 |
| Версия UniFi Network не ниже требуемой для U7 Lite (9.0.114) | шаг 4, пункт 7 |
| Автобэкап контроллера включён | шаг 4, пункт 6 |

В diff ожидаются:

- `devices/rb5009/export.rsc` — одна новая строка в `/ip dhcp-server lease`: 10.77.10.22,
  `comment=unifi-controller`, `mac-address=BC:24:11:77:10:22`, `server=main`;
- `devices/crs310/export.rsc` — без изменений;
- `devices/ninkear-m7/etc/pve/qemu-server/122.conf` — новый файл: конфиг VM, в нём публичный
  ключ SSH (`sshkeys`), паролей нет.

## Если что-то не так

- **VM без сети, по SSH не войти.** Задать пароль и войти через консоль (работает, если
  гостевой агент уже установлен — после шага 2):
  `ssh -t pve 'qm guest passwd 122 debian'`, затем `ssh -t pve 'qm terminal 122'` (выход —
  `Ctrl+O`) или консоль VM в веб-интерфейсе Proxmox.
- **До шага 2 что-то пошло не так с VM** — проще удалить и создать заново: первая строка
  раздела «Откат», затем блок шага 1 без строки с арендой.
- **Остановить и запустить контроллер:** `ssh unifi 'sudo systemctl stop uosserver'`,
  `… start uosserver`.

## Откат

Новая VM и одна аренда; существующее не менялось.

```
ssh pve 'qm stop 122; qm destroy 122 --purge; rm -f /var/lib/vz/import/debian-13-generic-amd64.qcow2 /root/stage-10-key.pub'
ssh rb5009 '/ip/dhcp-server/lease/remove [find comment=unifi-controller]'
ssh-keygen -R 10.77.10.22
```

И удалите из `~/.ssh/config` блок `# homenet: VM контроллера UniFi (этап 10)` (шесть строк
в конце файла). Удалить только контроллер, оставив VM: `ssh -t unifi 'sudo uosserver-purge'`
(не проверено).

## Итог применения (2026-12-15)

Владелец прошёл гайд: развилки 3а и 4а, версии — UniFi OS Server 6.0.24 и Network 10.6.109.
Шаг 3 в первой редакции качал установщик прямо из VM и получил `451` от
`fw-download.ubnt.com`; шаг переписан на скачивание с ПК через wireproxy и `scp`, после этого
прошёл. Что снято Claude под `claude` и с ПК:

- **Выгрузки.** `devices/rb5009/export.rsc` — одна новая аренда (10.77.10.22,
  `unifi-controller`, `BC:24:11:77:10:22`); `devices/crs310/export.rsc` без изменений;
  в `devices/ninkear-m7/` — новый `etc/pve/qemu-server/122.conf`, параметры ровно как
  в `qm create` шага 1, диск 50 ГБ. Повторный запуск `snapshot.sh` — «без изменений» у всех
  трёх.
- **Аренда.** Статус `bound`, имя `unifi-controller`. VM шлёт client-id вида DUID (`ff:…`,
  systemd-networkd) — закреплённая аренда нашла её по MAC.
- **Автозапуск.** После перезагрузки сервера (шаг 5) `pve-guests` запустил VM 100 и через три
  секунды VM 122; веб-интерфейс ответил сам. Памяти на хосте с обеими VM занято 6,2 из 15,4 ГБ.
- **Веб-порт — 11443** (`200`); 11143 не слушается. Порт 8080 отвечает (HTTP 400 на пустой
  запрос — так и должно быть).
- **Без облака.** `GET /api/system` без входа: имя `homenet`, `cloudConnected`,
  `remoteAccessEnabled` и `isSsoEnabled` — `false`, `hasInternet` — `true`. Поле `deviceState`
  равно `setup` — вероятно, так выглядит контроллер без привязки к учётной записи UI;
  не проверено, на вход это не влияет.
- **Уборка.** `/var/lib/vz/import` на сервере пуст.

Приняты по тому, что владелец прошёл гайд и закрыл этап, отдельно не записаны: вывод шагов 1–3
(пакеты, swap, `/tmp`, слушающие порты, в том числе UDP 10001 и 3478), вход локальной учётной
записью, выключенный Remote Management, включённое расписание бэкапов, версии из интерфейса.

## Не проверено

Часть закрыта применением — см. «Итог применения»: веб-порт (11443), мастер без учётной записи
UI и расписание бэкапов без неё (развилки 4б и 4в не понадобились). Остальное — как было:

- Точные формулировки мастера в 6.0.24, имя администратора и нужен ли мастеру интернет — не
  записаны: мастер пройден без развилок.
- Где на диске VM лежат файлы встроенного бэкапа и каковы расписание и срок хранения по
  умолчанию.
- Проверки установщика (место в `/home`, `/tmp`, предупреждение о swap меньше 2 ГБ) и сбой
  старта при выключенном IPv6 — из неофициальных источников; VM подготовлена с запасом.
- Региональное ограничение (проверено с ПК 2026-12-15): напрямую `451` дают
  `fw-download.ubnt.com`, `unifi.ui.com` и `apt.artifacts.ui.com`; `fw-update.ubnt.com`
  и `account.ui.com` отвечают. Мастеру первого входа это не помешало; как скажется на
  обновлениях контроллера и прошивок точек из интерфейса — выясняется на этапе 11.
- Тип процессора: с `x86-64-v2-AES` есть единичное сообщение о сбое в 6.0; взят `host`.
- Находит ли контроллер в VM точки в своей сети сам (через podman) — проверяется на этапе 11;
  запасной путь — Inform Host Override с адресом 10.77.10.22.
- Команда удаления `uosserver-purge` — из неофициального источника.
