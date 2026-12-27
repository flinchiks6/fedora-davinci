# mi9t-hackios — iPadOS на Xiaomi Mi 9T (davinci)

> Цель проекта: запустить **iPadOS 27** (юзерленд Darwin 27 от iPad) на телефоне **Xiaomi Mi 9T (кодовое имя `davinci`)** — тем же способом, что проект [hxfuxyy/iPadOS-nabu](https://github.com/hxfuxyy/iPadOS-nabu) делает это для планшета Xiaomi Pad 5 (`nabu`).

## Почему это вообще реально

- На Mi 9T уже работает **iOS 27 / Darwin 27** проектом [Pistachio-Project/hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci): система грузится с собственного раздела до домашнего экрана, работают тач, GPU/Metal, звук, микрофон, Wi-Fi, поворот экрана, яркость и батарея.
- iPadOS и iOS 27 — один и тот же Darwin 27. Разница — в юзерленде (SpringBoard, системные приложения, разрешение/масштаб) и в IPSW-прошивке, из которой он собирается.
- Значит задача порта: **оставить davinci-ядро, драйверы, UEFI и прошивки железа, а систему собрать из iPadOS IPSW** вместо iOS.

## А что насчёт iOS 18?

Коротко: готовой iOS 18 для Mi 9T не существует. Версия iOS жёстко привязана к версии ядра Darwin (iOS 18 = Darwin 24), а davinci-драйверы сегодня есть только под Darwin 27 (и экспериментально под Darwin 22 / iOS 16). Порт iOS 18 существует на близком железе (Redmi Note 9S, тот же Adreno 618) — теоретически его можно перенести, но это отдельный порт ядра. Детали и сравнение всех версий: [docs/VERSIONS.md](docs/VERSIONS.md).

## Чего здесь пока нет

⚠️ Готового образа iPadOS для Mi 9T **не существует**. Образ от iPadOS-nabu прошить на davinci нельзя: разные SoC (SM8150 vs SM7150), GPU (Adreno 640 vs 618), панели и драйверы. Этот репозиторий — точка входа и план работ; первым шагом всегда собирается рабочий iOS 27 из hakios-davinci, и только потом поверх него меняется юзерленд.

## Откуда берутся составные части

| Часть | Источник |
|---|---|
| Рабочая сборка iOS 27 для davinci (UEFI, board.dts, прошивки, инструкции) | [Pistachio-Project/hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci) |
| Ядро XNU ветка `davinci` | [Pistachio-Project/hakios-xnu-kernel-davinci](https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci) |
| Референс iPadOS: скрипты сборки, IPSW iPad12,1, APFS-образы | [hxfuxyy/iPadOS-nabu](https://github.com/hxfuxyy/iPadOS-nabu) ветка `27.2` |
| UEFI (Mu-Silicium, порт phoenixPkg под SM7150) | [Project-Silicium/Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium) |

## Что понадобится тебе

- Xiaomi Mi 9T с **разблокированным bootloader** (свои данные могут пропасть — делай бэкап).
- Компьютер с Linux x86_64, ~50 ГБ свободного места, 8+ ГБ RAM.
- **Собственные** прошивки железа с твоего телефона (`firmware/davinci/fw/` из Android `/vendor/firmware`) — они не лежат в git и не должны коммититься.
- **Собственный IPSW** с серверов Apple (для iOS-базы и отдельно — iPadOS от iPad12,1).
- Терпение: сборка занимает 25–60+ минут, и первый запуск iPad-юзерленда на телефоне — эксперимент, а не готовый продукт.

## План работ

1. **База:** собрать и запустить iOS 27 по инструкции hakios-davinci (`make phone FROM=... DEVICE=davinci`), убедиться, что железо работает именно на твоём аппарате.
2. **iPad-юзерленд:** адаптировать конвейер iPadOS-nabu (`scripts/build-all.sh`: `--fetch-ipsw --kernel --apfs --boot-img`) под davinci — ядро и прошивки davinci, APFS-образ из iPad IPSW.
3. **Адаптация под телефонный экран:** iPad SpringBoard рассчитан на большой экран и альбомную ориентацию — масштаб интерфейса, статус-бар и жесты на 2340×1080 в портрете потребуют правок/экспериментов.
4. **Запуск без прошивки boot chain:** как и в hakios-davinci, загрузка через `fastboot boot` из RAM — Android остаётся рабочим.

Подробности и сравнение платформ — в [docs/PORTING.md](docs/PORTING.md).

## Предупреждения

- Это **экспериментальная** система: на davinci пока не работают сотовая связь, камера, GPS, разговорный динамик, 3.5-мм джек, проксимити/датчик света и энергосбережение сна (статус iOS-порта на 2026-12-13).
- Приложения из App Store не откроются: они зашифрованы под железо Apple.
- Файлы Apple (IPSW, .dyld, прошивки) и вендорные бинарники не коммитятся в репозиторий — см. `.gitignore`.
- Всё делаешь на свой риск: разблокировка bootloader и эксперименты с загрузчиком могут окирпичить устройство.

## Статус

- [x] Исследование: iOS 27 на davinci работает, iPadOS-порт на этой базе реален
- [x] Выбран путь: сначала iOS 27 (Darwin 27), потом iPad-юзерленд
- [x] Гайд сборки базы и скрипты окружения готовы (`docs/BUILD-27.md`, `scripts/`)
- [x] Целевой ПК подтверждён: RyokuOS, i3-12100F, 16 ГБ RAM, ~200 ГБ свободно (сборка — в Distrobox Ubuntu)
- [x] Bootloader на Mi 9T разблокирован
- [ ] Сборка базовой iOS 27 на личном Mi 9T
- [ ] Адаптация скриптов iPadOS-nabu под davinci
- [ ] Первый запуск iPad-юзерленда на телефоне
