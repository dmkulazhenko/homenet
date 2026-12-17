# Home Assistant: VM, сеть, доступ

Как устроено — `docs/design.md`, «Home Assistant и IoT». Здесь — как с ним работать. Как VM
создавалась — `guides/17-home-assistant.md`.

## Коротко

- VM 121 `home-assistant` на сервере Proxmox, Home Assistant OS (`inventory.yaml`,
  `services.home-assistant`). Два интерфейса: IOT 10.77.20.10 — основной, с маршрутом по
  умолчанию и интернетом (аренда с отметкой `iot-internet`); MAIN 10.77.10.21 — статический,
  без шлюза.
- Вход для людей — `https://ha.home.xionix.xyz/`, дома и через VPN: HTTPS принимает reverse
  proxy и ходит в Home Assistant по HTTP на 10.77.10.21:80.
- SSH в VM нет. Команды `ha` — с ПК через гостевой агент Proxmox, запускает владелец
  (на сервер они идут под root). Claude проверяет Home Assistant снаружи: `curl` по имени
  и по адресу MAIN, аренды на роутере.
- С ПК адрес в IOT (10.77.20.10) не открывается, хотя ping проходит: запрос приходит в IOT
  через роутер, ответ уходит через интерфейс MAIN мимо него, и роутер отбрасывает такое
  соединение как invalid (проверено 2026-12-16). С ПК — имя `ha` или 10.77.10.21.
- Веб-интерфейс — на порту 80; порт 8123 закрыт.
- В VM проброшен Bluetooth-адаптер сервера (`usb0: host=0bda:b85b`). Бэкап — задание `vzdump`
  каждую ночь в 03:00, архивы — в `/var/lib/vz/dump` на сервере; восстановление —
  `runbooks/backup-restore.md` (пробное прошло 2026-12-17).

## Команды в VM

```
cd ~/work/dmkulazhenko/homenet
services/home-assistant/ha info              # версии и состояние
services/home-assistant/ha network info      # интерфейсы
services/home-assistant/ha core logs         # журнал Home Assistant
services/home-assistant/ha core restart      # перезапуск Home Assistant
```

Аргументы с пробелами не поддерживаются; долгой команде — `HA_TIMEOUT=600` перед ней.
Перезагрузка всей VM — `ssh pve 'qm reboot 121'`, не `ha host reboot`. Консоль —
`ssh -t pve 'qm terminal 121'` (вход `root` без пароля, выход `Ctrl+O`).

## Сеть

```
services/home-assistant/set-network --show   # показать и сверить с дизайном
services/home-assistant/set-network          # привести к дизайну
```

Скрипт ищет интерфейсы по MAC из `inventory.yaml` и меняет только то, что расходится. Нужен
после восстановления VM из чужого бэкапа, переустановки или смены сетевых карт VM. Вывод
`--show` при закрытии этапа сохраняется в `devices/home-assistant/network.txt`.

В самом Home Assistant (Settings → System → Network) руками заданы две вещи: оба адаптера
в разделе Network adapter и доверенный прокси в разделе HTTP server.

## Если не так

- **По имени — 400 Bad Request.** Home Assistant не доверяет прокси. Открыть
  `http://10.77.10.21/` → Settings → System → Network → HTTP server: Trust X-Forwarded-For
  включён, в Trusted proxies — 10.77.10.24 → Save. После перезапуска войти и подтвердить
  настройки в течение 5 минут, иначе вернутся прежние.
- **По имени — 502.** VM выключена или Home Assistant перезапускается:
  `ssh pve 'qm status 121'`, `services/home-assistant/ha core info`.
- **По имени — 404 «Нет такого веб-имени».** В прокси нет блока `ha`:
  `runbooks/reverse-proxy.md`, «Применить Caddyfile».
- **Нет интернета у Home Assistant** (`set-network --show`: «Интернет: хост — нет»). Адрес
  в IOT должен быть 10.77.20.10 и состоять в списке:
  `scripts/ros.sh rb5009 '/ip/firewall/address-list/print where list=iot-internet'`.
- **Прокси недоступен, а Home Assistant нужен.** С устройства в MAIN — `http://10.77.10.21/`.
