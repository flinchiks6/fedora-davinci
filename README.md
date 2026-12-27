<img align="right" src="assets/mi9t-home.svg" width="300" alt="iOS 27 on a Xiaomi Mi 9T (davinci)">

# iPadOS on the Xiaomi Mi 9T

[![Гайд сборки](https://img.shields.io/badge/Build-Guide-229ED9?style=flat-square)](docs/BUILD-27.md)
[![Darwin 27](https://img.shields.io/badge/Darwin-27.2-555555?style=flat-square)](docs/VERSIONS.md)
[![Статус](https://img.shields.io/badge/Status-Experimental-f59e0b?style=flat-square)](docs/PORTING.md)

HakiOS запускает iOS 27 на Xiaomi Mi 9T (`davinci`): не эмулятор и не лаунчер, а настоящая iOS на открытом ядре Apple с драйверами под этот телефон. Следующий этап проекта — iPad-юзерленд поверх того же ядра Darwin 27.

## Язык

**`Русский`**

## ⚠️ Перед стартом

> [!WARNING]
> Это только для **Xiaomi Mi 9T / Redmi K20 (`davinci`)**. Всё на свой риск: сначала полный бэкап. Для системы нужен отдельный раздел `darwin` (24 ГиБ) — он создаётся вручную и может стереть данные Android. Boot chain и прошивки телефона не трогаем никогда.

> [!NOTE]
> Иди по гайдам из этого репозитория, а не по видео: видео устаревают быстрее. Запуск — только `fastboot boot` из RAM: после перезагрузки телефон возвращается в Android.

## Что работает

База iOS 27 на уровне upstream-порта davinci (первый запуск на этом конкретном телефоне ещё впереди — см. статус ниже):

- **Повседневно:** тач, звук и микрофон, Wi-Fi, поворот экрана, яркость и батарея
- **Система:** графика через GPU/Metal на Adreno 618, домашний экран грузится с собственного раздела
- **Пока нет:** сотовая связь, камера, GPS, сон и энергосбережение; проксимити/датчик света, разговорный динамик и джек 3.5 мм
- **Приложения:** из App Store не откроются — они зашифрованы под железо Apple

Полная картина по версиям — в [docs/VERSIONS.md](docs/VERSIONS.md): готовой iOS 18 для davinci нет, iOS 27 — единственный далеко зашедший путь.

## Начать

- **[`📖 Гайд сборки iOS 27`](docs/BUILD-27.md)** — от подготовки ПК до первого запуска
- **[`🛠️ Подготовка дерева`](scripts/setup.sh)** — клонирует ядро и пакет устройства в `work/`
- **[`✅ Проверка окружения`](scripts/check-env.sh)** — что есть и чего не хватает на твоём ПК
- **[`🗺️ План порта iPadOS`](docs/PORTING.md)** — что будет после рабочей базы

Что-то пошло не так? Смотри логи в `logs/` после запуска и предупреждения в [гайде сборки](docs/BUILD-27.md).

## Статус

- [x] Исследование: iOS 27 на davinci работает upstream, iPadOS-порт на этой базе реален
- [x] Выбран путь: сначала iOS 27 (Darwin 27), потом iPad-юзерленд
- [x] Целевой ПК: RyokuOS, i3-12100F, 16 ГБ RAM, ~200 ГБ свободно (сборка в Distrobox)
- [x] Bootloader на Mi 9T разблокирован
- [ ] Сборка базовой iOS 27 на личном Mi 9T
- [ ] Адаптация юзерленда iPadOS под davinci
- [ ] Первый запуск iPad-интерфейса на телефоне

<br clear="right">

<details>
<summary><b>Для разработчиков</b></summary>

- [Сборка из исходников](docs/BUILD-27.md)
- [План портирования и сравнение платформ](docs/PORTING.md)
- [Версии iOS ↔ Darwin](docs/VERSIONS.md)
- Upstream: [hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci) · [ядро, ветка davinci](https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci) · [Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium)
- Референс iPadOS: [hxfuxyy/iPadOS-nabu](https://github.com/hxfuxyy/iPadOS-nabu) (ветка `27.2`)

</details>

## Credits

Собрано поверх открытого ядра XNU от Apple и [Project Silicium](https://github.com/Project-Silicium/Mu-Silicium); порт под davinci — Pistachio-Project и сообщество HakiOS.

<sub>Независимый проект, не аффилирован с Apple и Xiaomi. Файлы Apple и прошивки здесь не распространяются: IPSW твой ПК качает с серверов Apple сам, а прошивки железа берутся с твоего телефона.</sub>
