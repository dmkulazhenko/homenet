# ПК из отъезда: разбудить и открыть Sunshine

Как устроено — `docs/design.md`, «VPN» (Wake-on-LAN); факты — `inventory.yaml`,
`services.wake-on-lan`, `services.sunshine`, `devices.pc`. Заведено на этапе 22
(`guides/22-wake-on-lan-sunshine.md`).

На этапе 22 кнопка и скрипт заведены, но само пробуждение не проверялось: ПК не усыпляли
и не выключали. Проверить можно в любой день — шаги 4–6 гайда.

## Коротко

1. Перед отъездом ПК усыпить (`systemctl suspend`) или оставить включённым. Выключенный ПК
   после включения стоит на экране входа, и Sunshine на нём не запущен.
2. Телефон: WireGuard, профиль `home`.
3. Home Assistant → устройство Wake on LAN → **Press**.
4. Через 20–30 секунд Moonlight → `pc.home.xionix.xyz` → **Desktop**. На экране блокировки
   пароль вводится с клавиатуры Moonlight (касание тремя пальцами).
5. Закончили — в терминале на ПК `systemctl suspend`: поток оборвётся, ПК уснёт.

## Home Assistant или сервер лежит

Скрипт на роутере, от сервера Proxmox не зависит. Через VPN в Safari:
`https://router.home.xionix.xyz/` (предупреждение о сертификате — норма; дома в Wi-Fi без VPN
это имя в Safari на телефоне не открывается — либо включить VPN, либо `https://10.77.10.1/`,
гайд этапа 23, шаг 10) → `admin` →
**System → Scripts** → `wake-pc` → **Run Script**. То же из терминала WebFig, WinBox или SSH:

```
/system/script/run wake-pc
```

## Не просыпается

| Что видно | Что делать |
|---|---|
| От кнопки не проснулся | Запустить скрипт роутера. Проснулся — в Home Assistant у записи Wake on LAN проверить **Broadcast address**: `10.77.10.255` |
| Ни от кнопки, ни от скрипта | Дело в ПК. Дома: `sudo ethtool enp4s0 \| grep -i wake-on` — нужно `Wake-on: g`; `nmcli -f 802-3-ethernet.wake-on-lan connection show "Wired connection 1"` — `magic` |
| Проснулся, Moonlight его видит, поток не стартует | `https://pc.home.xionix.xyz:47990/` → **Troubleshooting → Restart Sunshine** |
| ПК был выключен, а не спал | Включается ли он по сети — `inventory.yaml`, `devices.pc.wake_on_lan`. Если включился: Sunshine появится только после входа в систему; загрузится тот пункт GRUB, что выбирали последним |

Доходит ли пакет до ПК, дома показывает приёмник из шага 3 гайда этапа 22: строка с типом
`0800` — от Home Assistant, `0842` — от роутера.

## Новое устройство с Moonlight

Устройство — в домашней сети или с включённым VPN. Moonlight → добавить компьютер вручную →
`pc.home.xionix.xyz` → появится PIN. На ПК: `https://localhost:47990/` → **PIN** → PIN и имя
устройства (как у клиента VPN: `xio-iph`). Список привязанных — `services.sunshine.clients`
в `inventory.yaml`; отвязать — там же, **Troubleshooting**.

Кнопка «Wake» в самом Moonlight через VPN ПК не будит — пользуйтесь кнопкой Home Assistant.
