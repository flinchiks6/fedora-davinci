<img align="right" src="assets/mi9t-ios27.jpg" width="300" alt="iOS 27 on a Xiaomi Mi 9T">

# iOS 27 on the Xiaomi Mi 9T

[![Telegram](https://img.shields.io/badge/Chat-Telegram-229ED9?style=flat-square&logo=telegram&logoColor=white)](https://t.me/oosexgangdevs)

HakiOS запускает iOS 27 на Xiaomi Mi 9T (`davinci`): не эмулятор и не лаунчер, а настоящая iOS на открытом ядре Apple с драйверами под этот телефон. Android при этом остаётся — iOS грузится в память и после перезагрузки телефон снова Android.

## 🚀 Быстрый старт

Одна команда — скрипт сам поставит зависимости, скачает iOS и соберёт систему:

```sh
git clone https://github.com/flinchiks6/mi9t-hackios.git
cd mi9t-hackios
./scripts/install.sh
```

Работает на **CachyOS, RyokuOS, Ubuntu и Debian**; на остальных дистрибутивах скрипт всё соберёт внутри контейнера Distrobox. Первый раз? Иди по **[гайду для новичков](docs/NEWBIE.md)** — там всё расписано по шагам простым языком.

## ✅ Что понадобится

- Компьютер с Linux и **~50 ГБ** свободного места
- **Xiaomi Mi 9T / Redmi K20 (`davinci`)** с разблокированным bootloader
- USB-кабель (для запуска надёжнее порт/хаб USB 2.0)
- Полный бэкап телефона — обязательно, до всех действий

## ⚠️ Перед стартом

> [!WARNING]
> Это только для **Xiaomi Mi 9T (`davinci`)**. Всё на свой риск. Для системы нужен отдельный раздел `darwin` (24 ГиБ) — он создаётся вручную и может стереть данные Android. Boot chain и прошивки телефона не трогаем никогда.

> [!NOTE]
> Иди по гайдам из этого репозитория, а не по видео: видео устаревают быстрее. Скрипт ничего не пишет в телефон сам — запись системы и первый запуск ты делаешь вручную по [гайду для новичков](docs/NEWBIE.md).

## Что работает

- ✅ Тач, звук и микрофон, Wi-Fi, поворот экрана, яркость и батарея
- ✅ Графика через GPU/Metal на Adreno 618, настоящий домашний экран iOS 27
- ❌ Сотовая связь, камера, GPS и сон — ещё не заведены на davinci
- ❌ Приложения из App Store не откроются — они зашифрованы под железо Apple

Полный статус upstream-порта — в [hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci). А [iOS 18](docs/VERSIONS.md) для `davinci` не существует: версия iOS жёстко связана с версией ядра Darwin, и iOS 27 — единственный далеко зашедший путь.

## 📖 Документация

- **[Гайд для новичков](docs/NEWBIE.md)** — всё по шагам с нуля, одним скриптом
- **[Подробный гайд сборки](docs/BUILD-27.md)** — та же сборка вручную, с деталями про UEFI и прошивки
- **[iOS 18 или iOS 27?](docs/VERSIONS.md)** — какие версии реально запустить на Mi 9T
- **[План порта и сравнение платформ](docs/PORTING.md)** — откуда что берётся

Что-то пошло не так? Смотри логи в `logs/` после запуска, таблицу частых проблем в [гайде для новичков](docs/NEWBIE.md) или спроси в [Telegram](https://t.me/oosexgangdevs).

<br clear="right">

<details>
<summary><b>Для разработчиков</b></summary>

- [Автоматическая сборка](scripts/install.sh) · [подготовка дерева](scripts/setup.sh) · [проверка окружения](scripts/check-env.sh)
- [Сборка из исходников вручную](docs/BUILD-27.md)
- [Техническая документация upstream](https://github.com/Pistachio-Project/hakios-davinci/blob/master/BUILDING.md)
- Upstream: [hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci) · [ядро, ветка davinci](https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci) · [Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium)
- Референс iPadOS: [hxfuxyy/iPadOS-nabu](https://github.com/hxfuxyy/iPadOS-nabu)

</details>

## Credits

Built on Apple's open-source XNU and [Project Silicium](https://github.com/Project-Silicium/Mu-Silicium).

<sub>Независимый проект, не аффилирован с Apple и Xiaomi. Файлы Apple здесь не распространяются: твой ПК качает iOS с серверов Apple сам, а прошивки телефона принадлежат их вендорам.</sub>
