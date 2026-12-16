# Статус

Обновлено: 2026-12-16.

## Последний закрытый этап

Этап 19 — «Thread и Matter», закрыт 2026-12-16; этапы 15–18 закрыты в тот же день,
этапы 0–14 — 2026-12-15.

Радио 2 в SLZB-MR5U — Thread border router, в Home Assistant стоит Matter Server. Ни одного
устройства Matter, Thread или Zigbee ещё не привязано.

- **Thread:** border router на самом SLZB (SLZB-OS 3.4.8, режим beta), сеть `SLZB-be93`,
  канал 15, NAT64 выключен. REST — `10.77.20.11:8080`, без пароля, в списке адресов только
  Home Assistant: с ПК `services/thread-border-router/probe` отвечает «закрыт (403)» — это
  норма. Страница OTBR в веб-интерфейсе SLZB с ПК не работает, пока его адрес не вписан
  в список на время (гайд этапа 19, «Если что-то не так»).
- **IPv6 в IOT:** border router объявляет префикс `fd4c:23a7:80c9:1623::/64`; адреса из
  него взяли Home Assistant, контейнер брокера и телефон в `GS-IoT`. На роутере IPv6
  выключен, за пределы IOT префикс не выходит.
- **Home Assistant:** интеграции OpenThread Border Router, Thread и Matter, приложение
  Matter Server — настроены владельцем по гайду, снаружи не видны. Приложение на телефоне
  в `GS-IoT` ходит по `http://10.77.20.10` (Internal URL), в остальных сетях — по имени `ha`.
- **SLZB:** `rb5009/ether6`, PoE 1,1–1,8 Вт, IOT 10.77.20.11; веб под паролем (401). Радио
  1 — Zigbee2MQTT, порт 6638, канал 20, открыт только Home Assistant; порт 7638 закрыт.
- Остальное — как после этапа 18: брокер MQTT в контейнере 212 (10.77.20.12, `iot-mqtt`,
  порт 1883, без интернета, пользователи `homeassistant` и `zigbee2mqtt`); RB5009 (7.25.3)
  на провайдера через `ether8`, WireGuard с четырьмя клиентами; CRS310, сервер Proxmox
  (10.77.10.20), контроллер UniFi (10.77.10.22), reverse proxy (10.77.10.24), Home Assistant
  (VM 121: IOT 10.77.20.10, MAIN 10.77.10.21), точка `ap1` с сетями `GS` и `GS-IoT`.
- Полные бэкапы роутера и свитча — прежние, `after-stage-15`: с тех пор на роутер добавлены
  четыре аренды (прокси, Home Assistant, SLZB, брокер), запись `iot-mqtt` переведена на
  10.77.20.12 (её возвращает `scripts/dns.py apply`); этап 19 роутер и свитч не менял.

Гайд — `guides/19-thread-matter.md` («Итог применения»), выгрузки — `devices/`.

## Следующий этап

Этап 20 — «MQTT и Qingping», описание и заметки — `docs/plan.md`.

## Что ему мешает

Ничего не блокирует. **Сначала — хвосты прошлых этапов:**

- **Этап 13** (чекбокс): сутки без обрывов WAN —
  `scripts/ros.sh rb5009 '/system/resource/print; /interface/print detail where name=ether8'`,
  нужны `uptime` больше суток и `link-downs=0`. Роутер перезагружался 2026-12-16 в 09:36:
  сутки истекают 2026-12-17 в 09:36. Если `uptime` меньше — проверка переносится.
- **Этап 17:** первый ночной архив VM 121 —
  `scripts/pve.sh ninkear-m7 'ls -l /var/lib/vz/dump'` после 2026-12-17 03:00. Нет архива —
  сказать владельцу.
- **Этапы 18 и 19, устройства** (открытые чекбоксы): Zigbee-устройство (пункты 6–7 шага 4
  гайда 18) и устройство Matter (шаг 4 гайда 19: привязка с телефона в `GS-IoT`, сначала без
  интернета; возврат после перезагрузки SLZB) владелец привяжет позже сам и напишет, если
  что-то не так. Напоминать не нужно; если расскажет — отметить чекбоксы и записать, нужен ли
  был телефону интернет (`docs/design.md`, «Не проверено»).

К гайду `guides/20-…`:

- Чтение: роутер и свитч — `scripts/ros.sh <устройство> '<команда>'`, сервер —
  `scripts/pve.sh ninkear-m7 '<команда>'` (в том числе `journalctl` и `ps`; `pct` и `qm` —
  нет), выгрузка — `scripts/snapshot.sh`, имена — `scripts/dns.py check`, клиенты VPN —
  `scripts/vpn.py check`, брокер — `services/mqtt-broker/probe`, border router —
  `services/thread-border-router/probe`.
- Home Assistant, Zigbee2MQTT и SLZB Claude видит только снаружи: `curl` по имени `ha`,
  аренды и счётчики на роутере, конфиги гостей в `/etc/pve`. Всё, что в интерфейсах Home
  Assistant и SLZB, — шаги владельца и проверки с его слов. Пароли — в его менеджере,
  в разговор не просить; данные сети Thread (HEX TLVs) содержат ключ — тоже не просить.
- Новый клиент брокера: блок `user …` в `services/mqtt-broker/acl`, применить, затем
  `mqtt-user add` — `runbooks/mqtt-broker.md`. Интернет устройству IOT — закреплённая аренда
  с `address-lists=iot-internet`; префикс IPv6 от border router интернета не даёт.
- **Кнопку на корпусе SLZB не нажимать** — уводит его в режим USB. Кнопки «Reset this OTBR
  node» (SLZB) и «Reset border router» (Home Assistant) создают новую сеть Thread.
- Из MAIN адрес Home Assistant в IOT (10.77.20.10) по TCP не открывается, ping проходит —
  так и должно быть (`runbooks/home-assistant.md`).
- С ПК домашние адреса проверять мимо прокси: `curl --noproxy '*'`. Документация RouterOS —
  `https://manual.mikrotik.com/docs/7.25/<раздел>/`, тоже только напрямую.
