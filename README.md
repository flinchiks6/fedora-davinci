<img align="right" src="assets/mi9t-ios27.jpg" width="300" alt="iOS 27 on a Xiaomi Mi 9T">

# iOS 27 on the Xiaomi Mi 9T

[![Telegram](https://img.shields.io/badge/Chat-Telegram-229ED9?style=flat-square&logo=telegram&logoColor=white)](https://t.me/oosexgangdevs)

HakiOS запускает iOS 27 на Xiaomi Mi 9T (`davinci`): не эмулятор и не лаунчер, а настоящая iOS на открытом ядре Apple с драйверами под этот телефон.

## Язык

**`Русский`**

## ⚠️ Перед стартом

> [!WARNING]
> Это только для **Xiaomi Mi 9T / Redmi K20 (`davinci`)**. Всё на свой риск: сначала полный бэкап. Для системы нужен отдельный раздел `darwin` (24 ГиБ) — он создаётся вручную и может стереть данные Android. Boot chain и прошивки телефона не трогаем никогда.

> [!NOTE]
> Иди по гайдам из этого репозитория, а не по видео: видео устаревают быстрее. Запуск — только `fastboot boot` из RAM: после перезагрузки телефон возвращается в Android.

## Что работает

- **Повседневно:** тач, звук и микрофон, Wi-Fi, поворот экрана, яркость и батарея
- **Система:** графика через GPU/Metal на Adreno 618, домашний экран грузится с собственного раздела
- **Приложения:** стоковые приложения iOS; из App Store не откроются — они зашифрованы под железо Apple
- **Пока нет:** сотовая связь, камера, GPS и сон; проксимити/датчик света, разговорный динамик и джек 3.5 мм

Полный статус upstream-порта — в [hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci). А [iOS 18](docs/VERSIONS.md) для `davinci` не существует: версия iOS жёстко связана с версией ядра Darwin.

## Начать

- **[`📖 Гайд сборки iOS 27`](docs/BUILD-27.md)**
- **[`🛠️ Подготовка дерева`](scripts/setup.sh)**
- **[`✅ Проверка окружения`](scripts/check-env.sh)**
- **[`🗺️ Документация порта`](docs/PORTING.md)**

Что-то пошло не так? Смотри логи в `logs/` после запуска и предупреждения в [гайде сборки](docs/BUILD-27.md) или спроси в [Telegram](https://t.me/oosexgangdevs).

<br clear="right">

<details>
<summary><b>Для разработчиков</b></summary>

- [Сборка из исходников](docs/BUILD-27.md)
- [Техническая документация upstream](https://github.com/Pistachio-Project/hakios-davinci/blob/master/BUILDING.md)
- [Версии iOS ↔ Darwin](docs/VERSIONS.md)
- [Референс: iPadOS-nabu](https://github.com/hxfuxyy/iPadOS-nabu)

</details>

## Credits

Built on Apple's open-source XNU and [Project Silicium](https://github.com/Project-Silicium/Mu-Silicium).

<sub>Независимый проект, не аффилирован с Apple и Xiaomi. Файлы Apple здесь не распространяются: твой ПК качает iOS с серверов Apple сам, а прошивки телефона принадлежат их вендорам.</sub>
