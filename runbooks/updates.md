# Обновления

Что чем обновляется и что сделать до и после. Автообновлений в сети нет нигде, кроме
приложений Home Assistant, если их включил владелец.

| Что | Как | Подробности |
|---|---|---|
| RouterOS на `rb5009` и `crs310` | ниже | |
| Proxmox VE | `apt full-upgrade` на сервере | ниже |
| Home Assistant (OS, Core, приложения) | Settings → System → Updates | ночной архив VM — `runbooks/backup-restore.md` |
| Точки UniFi, Network, UniFi OS Server | файлами через прокси | `runbooks/unifi-updates.md` |
| Контейнеры (Alpine, Mosquitto, Caddy, wireproxy) | скрипты сервисов | `runbooks/mqtt-broker.md`, `runbooks/reverse-proxy.md`, `runbooks/wireproxy.md` |
| SLZB-MR5U | веб-интерфейс SLZB, канал Release | прошивку радио 2 не трогать, пока border router поднимается (`inventory.yaml`, `services.thread-border-router.radio_firmware`) |
| Датчики Qingping | приложение Qingping Home | |

## RouterOS

Сначала свитч, потом роутер: свитч качает пакет через роутер. ⚠ Каждое устройство
перезагружается; у роутера это 2–3 минуты без интернета, и точки с SLZB могут
перезагрузиться вместе с ним (PoE). Claude Code на это время отвалится.

1. Версия и список изменений: `ssh <устройство> '/system/package/update/check-for-updates'`.
   Новая минорная версия (7.26 и дальше) — сначала показать Claude: он сверит синтаксис
   и `docs/design.md`.
2. Бэкап до: `scripts/full-backup.sh`.
3. Установка — устройство скачает пакет и перезагрузится:
   `ssh <устройство> '/system/package/update/install'`.
4. Через три минуты: `ssh <устройство> '/system/resource/print; /system/routerboard/print'`.
   Если `current-firmware` отличается от `upgrade-firmware` — загрузчик:
   `ssh <устройство> '/system/routerboard/upgrade'`, затем `ssh <устройство> '/system/reboot'`
   (ещё одна перезагрузка).
5. Бэкап после — прежний в новую версию не загрузится: `scripts/full-backup.sh`.
6. `scripts/snapshot.sh`, `scripts/dns.py check`, `scripts/vpn.py check`; версию — в
   `inventory.yaml` (`firmware`). Diff выгрузки после обновления бывает и без наших правок:
   новая версия иначе печатает те же настройки.

Не вернулось после перезагрузки — `runbooks/backup-restore.md`, «Роутер RB5009».

На `rb5009` установлен неиспользуемый пакет `container` (выключен device-mode). Убрать его
можно в любую перезагрузку: `ssh rb5009 '/system/package/uninstall container'`, затем
`ssh rb5009 '/system/package/apply-changes'` — роутер перезагрузится.

## Proxmox VE

Репозиторий — `pve-no-subscription`. ⚠ Перезагрузка сервера останавливает Home Assistant,
веб-имена и прокси; Claude Code без прокси не работает (`runbooks/wireproxy.md`, «Если прокси
лежит»).

```
ssh pve 'apt update && apt list --upgradable'
ssh -t pve 'apt full-upgrade'
ssh pve 'reboot'            # если обновилось ядро
```

После: гости поднимаются сами (у всех `onboot`), проверка — `scripts/pve.sh ninkear-m7
'uptime; pveversion'`, `services/wireproxy/probe`, `services/mqtt-broker/probe`,
`https://ha.home.xionix.xyz/`. Затем `scripts/snapshot.sh` и версия в `inventory.yaml`.
