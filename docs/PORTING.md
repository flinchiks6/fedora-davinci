# План портирования iPadOS на davinci

## Платформы

| | Xiaomi Pad 5 (`nabu`) | Xiaomi Mi 9T (`davinci`) |
|---|---|---|
| SoC | Snapdragon 860 (семейство SM8150) | Snapdragon 730 (SM7150) |
| GPU | Adreno 640 | Adreno 618 |
| ОС-донор | iPadOS 27.2, IPSW от iPad12,1 | iOS 27 (текущий HakiOS) → цель: iPadOS |
| Тач, панель, прошивки | nabu | свои, из стокового Android davinci |
| Статус | iPadOS работает полностью (120 Гц, Metal, Sileo/TrollStore) | iOS 27 грузится до домашнего экрана; работают тач, Metal, звук, микрофон, Wi-Fi, поворот, яркость, батарея |

Вывод: образ nabu напрямую не заработает. Переносится **конвейер сборки и идея**, а ядро/UEFI/прошивки остаются davinci-шные.

## Что уже есть для davinci

- **hakios-davinci** (ветка `master`): `board.dts`, `soc.dtsi`, `kernel.config`, `kernel_defconfig`, `loader.cflags`, каталог `uefi/`, инструкция `BUILDING.md`. Сборка: `make phone FROM=... DEVICE=davinci`.
- **hakios-xnu-kernel-davinci** (ветка `davinci`): ядро XNU 27 с драйверами SM7150.
- **UEFI**: Mu-Silicium на базе `Platforms/Xiaomi/phoenixPkg` (Poco X2, тот же SM7150) с поправками под davinci: стоковые UFSDxe/HALIOMMUDxe, без PILDxe, `EnableUfsIOC=0`, `PAYLOAD_BASE=0x1F8C00000`.
- Запуск через `fastboot boot` из RAM: boot chain не прошивается, Android продолжает грузиться как обычно.

## Что берём из iPadOS-nabu

- Скрипты: `scripts/build-all.sh` (цели `--fetch-ipsw`, `--kernel`, `--apfs`, `--boot-img`), `hakios-firmware.sh`, `hakios-install.sh` и др.
- Подход к APFS: распаковка IPSW → pacstrip/fips26 → сборка `root26-dsu.apfs` и `system27-ipad.apfs`.
- IPSW от iPad12,1 (iPadOS 27.2) вместо iOS-IPSW.

## Шаги адаптации

1. Собрать базовую iOS 27 для davinci и подтвердить работу железа на конкретном телефоне (шаг нельзя пропускать: без него непонятно, где ломается дальше).
2. В конвейере nabu заменить источник системы: IPSW iPad12,1 → APFS-образ, но ядро собирать davinci из hakios-xnu-kernel-davinci.
3. Прошивки железа (`firmware/davinci/fw/`) брать со своего телефона из Android `/vendor/firmware` — как требует hakios-davinci. В git они не попадают.
4. Загрузить через `fastboot boot`, смотреть логи ядра/XNU, чинить несовместимости (likely места: SpringBoard ожидает iPad-железо/разрешение, identity/seed, отсутствие телефонии — iPad-юзерленд её и не ждёт, что плюс).
5. Адаптировать UI под телефонный экран 2340×1080 (портрет): масштаб, статус-бар, домашний экран.

## Известные риски

- **Экран:** iPad-интерфейс рассчитан на ≥1024×768 и альбомную ориентацию; на узком телефоне часть UI может быть недоступна без правок SpringBoard/настроек масштаба.
- **Железо:** сотовой связи, камеры, GPS и сна на davinci-порте пока нет — iPadOS это не чинит, это часть davinci-ядра.
- **Приложения:** магазинные приложения не запустятся (шифрование под Apple silicon); доступны только системные и специально собранные.
- **Время сборки:** 25–60+ минут, ~50 ГБ на диске; нужен Linux x86_64, Theos/iPhone SDK по гайду nabu (`guide/English/building.md`).

## Источники

- https://github.com/Pistachio-Project/hakios-davinci
- https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci (ветка `davinci`)
- https://github.com/hxfuxyy/iPadOS-nabu (ветка `27.2`, гайды в `guide/English/`)
- https://github.com/Project-Silicium/Mu-Silicium
