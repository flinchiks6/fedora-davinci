# Какие версии iOS реально запустить на Mi 9T (davinci)

Главное правило: **версия iOS жёстко связана с версией ядра Darwin (XNU)**.
iOS 18 — это Darwin 24, iOS 27 — Darwin 27, iOS 16 — Darwin 22. Юзерленд одной
версии не заведётся на ядре другой: драйверы железа davinci придётся писать
под конкретную версию Darwin. Поэтому «просто поставить iOS 18» не получится —
под каждую версию нужен свой порт ядра.

## Что есть на сегодняшний день (2026-12-30)

| Версия | Darwin | На Mi 9T (davinci) | Ближайшие родственники |
|---|---|---|---|
| **iOS 27** | 27 | ✅ Работает: грузится до домашнего экрана, тач/GPU/Metal/звук/Wi-Fi/яркость/батарея | [hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci), ядро — ветка `davinci` в hakios-xnu-kernel-davinci |
| **iPadOS 27.2** | 27 | 🎯 Цель этого репозитория: тот же Darwin 27, юзерленд от iPad | [iPadOS-nabu](https://github.com/hxfuxyy/iPadOS-nabu) ветка `27.2` (для Pad 5) |
| **iOS 18.7.8** | 24 | ❌ Порта на davinci **нет** | Порт есть на miatoll (Redmi Note 9S, SM7125, тот же Adreno 618): [qdizax-w/hakios-ios18-miatoll](https://github.com/qdizax-w/hakios-ios18-miatoll), инструменты — [hakios-ios18-tools](https://github.com/qdizax-w/hakios-ios18-tools). На nabu есть ветка iPadOS 18.6.2 (драйверы только-только перенесены с 27.2, проверен лишь старт) |
| **iOS 16.7.16** | 22 | ⚠️ Эксперимент: загрузка до экрана «Hello» и начальной настройки, домашний экран не подтверждён | [Dmitrij878/iOS-davinci-fork](https://github.com/Dmitrij878/iOS-davinci-fork) на базе [ios-sweet](https://github.com/dipa-studio/ios-sweet) (SM7150) |

## Что нужно, чтобы iOS 18 заработала именно на davinci

1. Взять работу по ядру Darwin 24 из miatoll-порта (qdizax-w: hakios-xnu-kernel,
   ветка `hakios`, устройство описано в hakios-sm7125; графика — hakios-mesa-darwin
   для Adreno 618).
2. Адаптировать под davinci: UEFI и payload base SM7150-телефона, панель
   2340×1080, тач-контроллер Mi 9T, свои прошивки железа.
3. Собрать систему из IPSW iOS 18 и загрузить через `fastboot boot`.

Это полноценный порт ядра под новую версию Darwin — работа сравнимая с созданием
ios-sweet под davinci, а не «прошивка готового образа». Готового образа iOS 18
для Mi 9T не существует и в ближайшее время не появится сам по себе.

## Практический вывод

- Самый продвинутый и реальный путь на Mi 9T сегодня — **iOS 27 (Darwin 27)**,
  а поверх него — iPadOS-юзерленд (цель этого репозитория).
- С практической стороны ставить имеет смысл только iOS 27. Приложение-мастер
  ведёт установку кнопками ([NEWBIE.md](NEWBIE.md)); что именно работает на
  davinci — [STATUS.md](STATUS.md); как вернуть всё как было — [RESTORE.md](RESTORE.md).
- iOS 18 на davinci — отдельный проект по портированию Darwin 24 с miatoll.
  Плюс в том, что GPU тот же (Adreno 618), минус — работа по ядру с нуля под davinci.
- Остерегайтесь APK «iOS 18 для Android» — это лаунчеры/темы, а не настоящая iOS.
