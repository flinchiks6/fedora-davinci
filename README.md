![iOS 27 Running On A Xiaomi Mi 9T](assets/banner-ios27-v4.jpg)

# Running iOS 27 on the Xiaomi Mi 9T

[![Telegram](https://img.shields.io/badge/Chat-Telegram-229ED9?style=flat-square&logo=telegram&logoColor=white)](https://t.me/oosexgangdevs)
[![Release](https://img.shields.io/github/v/release/flinchiks6/mi9t-hackios?style=flat-square&label=Latest%20release)](https://github.com/flinchiks6/mi9t-hackios/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Linux%20x64%20%7C%20Windows%20WSL2-lightgrey?style=flat-square)](https://github.com/flinchiks6/mi9t-hackios/releases/latest)

HakiOS запускает iOS 27 на Xiaomi Mi 9T (`davinci`): не эмулятор и не лаунчер, а настоящая iOS на открытом ядре Apple с драйверами под этот телефон. Android при этом остаётся — iOS грузится в память и после перезагрузки телефон снова Android.

## ⚠️ Warning

> [!NOTE]
> - Мы не отвечаем за кирпичи, потерянные данные и прочие шаманства с телефоном. Проект в активной разработке: всё здесь собрано сообществом вокруг upstream-порта, и процесс это деликатный — делай всё под свою ответственность и внимательно.
> - Файлы Apple здесь не распространяются: твой ПК качает iOS с серверов Apple сам, а прошивки телефона принадлежат их вендорам.

> [!WARNING]
> **Если ты не уверен в своих силах в моддинге телефона и его таблицы разделов — лучше отступить. Но процесс простой, мастер в установщике ведёт по нему с проверками на каждом этапе, так что справится и новичок, если следовать инструкциям.**
>
> Это только для **Xiaomi Mi 9T / Redmi K20 (`davinci`)**. Для системы нужен отдельный раздел `darwin` (24 ГиБ) — он создаётся вручную и может стереть данные Android. Boot chain и прошивки телефона не трогаем никогда. Полный бэкап до всех действий — обязателен.

> [!CAUTION]
> **НЕ СМОТРИТЕ ВИДЕО-ГАЙДЫ!** Иди по письменным гайдам из этого репозитория: видео устаревают быстрее, чем успевает обновиться порт. Скрипт ничего не пишет в телефон сам — запись системы и первый запуск ты делаешь вручную по [**гайду для новичков**](docs/NEWBIE.md).

## Get Started

- [**`📖 ВАЖНО: ПРОЧИТАЙ СНАЧАЛА!`**](docs/NEWBIE.md)
- [**`📥 Установка`** — мастер-установщик или одна команда](docs/BUILD-27.md)
- [**`📊 Статус проекта`** — что работает, а что ещё нет](docs/STATUS.md)
- [**`💾 Скачать установщик`** — приложение для Linux и Windows](https://github.com/flinchiks6/mi9t-hackios/releases/latest)
- [**`🗑️ Вернуть всё как было`** — откат раздела и стоковая прошивка](docs/RESTORE.md)

## 📱 Приложение

Мастер из шести шагов ведёт новичка от пустого компьютера до запущенной iOS:
подготовка (на Windows среда Linux ставится одной кнопкой), телефон и его
прошивки, сборка, создание раздела `darwin`, запись системы и первый запуск.
Опасные операции — только после подтверждения, запись образа — только после
успешной проверки `plan`.

Для самого телефона есть меню **Mi9T iOS** для Android (файл
`mi9t-hackios-android.apk` в том же релизе): статус раздела `darwin` и файлов
запуска, проверка root и кнопка «Перезагрузить в fastboot» прямо с телефона.
Финальную загрузку iOS по-прежнему выполняет компьютер — см.
[`android-app/`](android-app/README.md).

<table>
  <tr>
    <td><img src="assets/screenshots/app-1-prep.jpg" alt="Приложение: шаг 1 — подготовка компьютера"></td>
    <td><img src="assets/screenshots/app-2-phone.jpg" alt="Приложение: шаг 2 — телефон и прошивки"></td>
  </tr>
  <tr>
    <td align="center"><sub>1. Подготовка компьютера</sub></td>
    <td align="center"><sub>2. Телефон и его прошивки</sub></td>
  </tr>
  <tr>
    <td><img src="assets/screenshots/app-4-partition.jpg" alt="Приложение: шаг 4 — создание раздела darwin"></td>
    <td><img src="assets/screenshots/app-6-launch.jpg" alt="Приложение: шаг 6 — первый запуск iOS 27"></td>
  </tr>
  <tr>
    <td align="center"><sub>4. Раздел darwin на телефоне</sub></td>
    <td align="center"><sub>6. Первый запуск iOS 27</sub></td>
  </tr>
</table>

Подробно по шагам — [как пользоваться приложением](docs/NEWBIE.md#как-пользоваться-приложением-по-шагам).
Скачать установщик для Linux или Windows — [релизы](https://github.com/flinchiks6/mi9t-hackios/releases/latest).

## 📥 Установка

Проще всего — **приложение-мастер** из [релизов](https://github.com/flinchiks6/mi9t-hackios/releases/latest) (Linux / Windows): оно само скачает IPSW, готовые ядро и Metal, стянет прошивки с телефона и проведёт по созданию раздела с проверками. На Windows приложение само ставит WSL2 с Ubuntu одной кнопкой.

Или одной командой — скрипт сам поставит зависимости, скачает iOS и соберёт систему:

```sh
git clone https://github.com/flinchiks6/mi9t-hackios.git
cd mi9t-hackios
./scripts/install.sh --prebuilt
```

`--prebuilt` берёт готовые ядро, загрузчик и Metal из релиза — собирать из исходников заметно дольше. Работает на **CachyOS, RyokuOS, Ubuntu и Debian**; на остальных дистрибутивах скрипт всё соберёт внутри контейнера Distrobox. Первый раз? Иди по **[гайду для новичков](docs/NEWBIE.md)** — там всё расписано по шагам простым языком.

## 📊 Что работает

| ✅ Работает                          | ❌ Пока не работает                     |
| ------------------------------------ | --------------------------------------- |
| Тач, звук и микрофон                 | Сотовая связь                           |
| Wi-Fi, поворот, яркость и батарея   | Камера и GPS                            |
| Графика через GPU/Metal (Adreno 618) | Сон / энергосбережение                  |
| Настоящий домашний экран iOS 27      | Разговорный динамик, джек 3.5 мм        |
| Android остаётся на месте            | Приложения из App Store*                |

\* Приложения из App Store не откроются — они подписаны под железо Apple. Опциональная сборка с `--jb` добавляет Sileo, ElleKit и TrollStore для IPA напрямую.

Полный статус upstream-порта — в [hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci). А [iOS 18](docs/VERSIONS.md) для `davinci` не существует: версия iOS жёстко связана с версией ядра Darwin, и iOS 27 — единственный далеко зашедший путь.

## ✅ Что понадобится

- Компьютер с Linux x86_64 или Windows 10/11 (приложение само поставит WSL2) и **~50 ГБ** свободного места
- **Xiaomi Mi 9T / Redmi K20 (`davinci`)** с разблокированным bootloader
- USB-кабель (для запуска надёжнее порт/хаб USB 2.0)
- Полный бэкап телефона — обязательно, до всех действий и желательно вне телефона

## 📂 Документация

- [**`📖 Гайд для новичков`**](docs/NEWBIE.md) — всё по шагам с нуля: приложение кнопками или скрипт, что знать до старта, запуск и проблемы
- [**`🔧 Подробный гайд сборки`**](docs/BUILD-27.md) — та же сборка вручную, с деталями про UEFI и прошивки
- [**`📊 Что работает, а что нет`**](docs/STATUS.md) — статус по подсистемам и честный список неработающего
- [**`📊 iOS 18 или iOS 27?`**](docs/VERSIONS.md) — какие версии реально запустить на Mi 9T
- [**`🧩 План порта и сравнение платформ`**](docs/PORTING.md) — откуда что берётся
- [**`🧱 Восстановление стока`**](docs/RESTORE.md) — вернуть всё как было: от перезагрузки в Android до полной flash_all официальной прошивкой

Что-то пошло не так? Смотри логи в `logs/` после запуска, таблицу частых проблем в [гайде для новичков](docs/NEWBIE.md) или спроси в [Telegram](https://t.me/oosexgangdevs).

<details>
<summary><b>Для разработчиков</b></summary>

- [Автоматическая сборка](scripts/install.sh) · [подготовка дерева](scripts/setup.sh) · [проверка окружения](scripts/check-env.sh)
- [Сборка из исходников вручную](docs/BUILD-27.md)
- [Техническая документация upstream](https://github.com/Pistachio-Project/hakios-davinci/blob/master/BUILDING.md)
- Upstream: [hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci) · [ядро, ветка davinci](https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci) · [Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium)
- Референс iPadOS: [hxfuxyy/iPadOS-nabu](https://github.com/hxfuxyy/iPadOS-nabu)

</details>

## Maintainers

[![flinchiks6](https://github.com/flinchiks6.png?size=80)](https://github.com/flinchiks6)

## Credits

Built on Apple's open-source XNU and [Project Silicium](https://github.com/Project-Silicium/Mu-Silicium). Спасибо upstream-проекту HakiOS (Pistachio Project) за порт на davinci.

<sub>Независимый проект, не аффилирован с Apple и Xiaomi. Файлы Apple здесь не распространяются: твой ПК качает iOS с серверов Apple сам, а прошивки телефона принадлежат их вендорам.</sub>
