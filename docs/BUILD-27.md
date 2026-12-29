# Сборка iOS 27 (Darwin 27) на Xiaomi Mi 9T — пошаговый гайд

Цель этого этапа: запустить **базовую iOS 27** на своём Mi 9T тем же способом,
что описан в [Pistachio-Project/hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci)
и [Documentation/davinci.md](https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci/blob/davinci/Documentation/davinci.md)
ядра. Когда база заработает на твоём аппарате, следующим шагом поверх неё
ставится iPad-юзерленд (см. [PORTING.md](PORTING.md)).

> **Ленивый путь:** всё ниже автоматизировано одним скриптом `./scripts/install.sh`
> (зависимости под CachyOS/RyokuOS/Ubuntu/Debian или Distrobox, скачивание IPSW,
> прошивки с телефона, сборка). Новичкам — [гайд для новичков](NEWBIE.md).
> Этот документ — ручная версия тех же шагов и детали, которые скрипт не делает сам
> (раздел `darwin`, запись системы, UEFI без EXTRACT).

Все команды ниже — для **Linux x86_64**. Быстрый путь upstream — один скрипт
`scripts/davinci.sh` в репозитории ядра: `check → unpack → build → system → run`.

## ⚠️ Сначала — предупреждения (прочитай целиком)

- Нужен Mi 9T с **разблокированным bootloader**. Разблокировка стирает данные — **сделай полный бэкап**.
- Система пишет образ в отдельный раздел телефона `darwin` (24 ГиБ). **Создание этого раздела вручную может стереть данные Android или оставить телефон незагружаемым.** Никто, кроме тебя, этот раздел не создаёт.
- **Никогда не пиши в boot chain и прошивки телефона** (`xbl`, `abl`, `boot` и т.д.). Запуск — только `fastboot boot` из RAM; после перезагрузки телефон возвращается в Android.
- **Вынь SIM-карту** и держи телефон подальше от сотовой сети, пока не разберёшься с последствиями для IMEI (предупреждение upstream).
- Не оставляй телефон на неподвижном экране (выгорание AMOLED). Зависшая система снимается удержанием кнопки питания ~15 секунд.
- Аплоад через fastboot капризничает на некоторых USB 3 портах: используй **USB 2.0 хаб/порт**, один `fastboot boot` за сессию bootloader.

## Шаг 1. Подготовить рабочее дерево

Из корня этого репозитория:

```sh
./scripts/setup.sh        # склонирует ядро (ветка davinci) и пакет устройства в work/
./scripts/check-env.sh    # покажет чего не хватает на твоём ПК (ничего не меняет)
```

Структура получится такая:

```
mi9t-hackios/
├── work/
│   ├── hakios-xnu-kernel-davinci/   # ядро XNU 27 + драйверы SM7150 + scripts/davinci.sh
│   └── hakios-davinci/              # пакет устройства: board.dts, uefi/...
└── ios27/                           # сюда распакуются файлы из IPSW (шаг 3)
```

## Шаг 2. Зависимости на ПК

В чекауте ядра:

```sh
cd work/hakios-xnu-kernel-davinci
scripts/setup-ubuntu.sh kernel loader phone   # Ubuntu/Debian: часть программ
export XNU_CLANG_DIR=/usr/lib/llvm-20/bin
```

Вручную доустанавливается то, что скрипт не ставит: **7z (p7zip), `uuid-dev`, `libncurses-dev`, `libssl-dev`, `zlib1g-dev`, `python3-venv`, [ipsw](https://github.com/blacktop/ipsw), ldid, theos**. Пакеты `uuid-dev`, `libncurses-dev`, `libssl-dev`, `zlib1g-dev`, `python3-venv` upstream `setup-ubuntu.sh` не ставит, а без них сборка падает: первые два — на `exporthdrs` ядра, `libssl-dev` — на сборке утилиты pacstrip (`openssl/sha.h`), `python3-venv` — на создании venv в `mk-mesa.sh` (этап Metal).
Полный список проверяет `scripts/davinci.sh check`: clang, lld, python3, make, adb, fastboot, unzip, 7z, ipsw, bison, flex, ldid — плюс theos с SDK:

```sh
git clone --depth 1 https://github.com/theos/theos ~/theos
# SDK iPhoneOS16.5.sdk положить в ~/theos/sdks/ (или указать THEOS= / DARWIN_SDK=)
export THEOS=~/theos DARWIN_SDK=~/theos/sdks/iPhoneOS16.5.sdk
```

> ⚠️ Экспорт обязателен: в git-клоне theos нет каталога `toolchain/linux/iphone`
> (тулчейн ставится отдельным инсталлятором), и без явного `THEOS` upstream
> `kernel/env.sh` уводит поиск SDK в `darwin-renoir/build-tools/theos`, где пусто,
> — сборка падает с `no iPhoneOS16.5.sdk at .../darwin-renoir/...`.

### Если хост — RyokuOS (immutable/atomic)

Нативный `setup-ubuntu.sh` не встанет: хост не Debian/Ubuntu, apt на нём нет.
Решение: вся сборка — внутри Distrobox с Ubuntu 24.04, хост-систему не трогаем
(USB-устройства Distrobox видит сама):

```sh
distrobox create --name hakios --image ubuntu:24.04
distrobox enter hakios
# внутри контейнера — всё как в шаге 2 выше:
cd ~/mi9t-hackios/work/hakios-xnu-kernel-davinci
scripts/setup-ubuntu.sh kernel loader phone
export XNU_CLANG_DIR=/usr/lib/llvm-20/bin
```

Если Distrobox нет — подойдёт голый podman/docker с пробросом каталога репозитория и USB:
`podman run -it --rm -v $HOME/mi9t-hackios:$HOME/mi9t-hackios -v /dev/bus/usb:/dev/bus/usb --privileged ubuntu:24.04`.
Телефон внутри контейнера должен находиться через `adb devices` / `fastboot devices`;
права на USB-устройства задаёт udev хоста — если телефон не виден, это решается правилами udev на хосте, а не в контейнере.

## Шаг 3. IPSW iOS 27.2 — свой, с серверов Apple

Нужна прошивка **iPhone 11 (iPhone12,1) 27.2 (24B119)**:

```sh
curl -LO https://updates.cdn-apple.com/2026FallFCS/22a2de9b-5ef9-44b7-9ace-62f861167fd8/iPhone12,1_27.2_24B119_Restore.ipsw
scripts/davinci.sh unpack /path/to/iPhone12,1_27.2_24B119_Restore.ipsw   # один раз
```

Файлы Apple никуда не коммитятся — они лягут в `work/ios27/` рядом с чекаутом ядра:
переменная `IOS` у davinci.sh по умолчанию — `../ios27` относительно чекаута ядра.

## Шаг 4. Прошивки железа — со своего телефона

В репозиториях их нет и чужие не подойдут. Сними со своего Mi 9T — либо из Android (`adb root`, либо через `su` при Magisk), либо из recovery (TWRP/OrangeFox: adb там сразу root, раздел vendor может потребовать предварительного `mount`):

```sh
# минимум для GPU/Metal (полный список — Documentation/drivers.md в репозитории ядра):
#   a630_sqe.fw  a618_gmu.bin  a615_zap.mdt  a615_zap.b00..b02
adb root
mkdir -p firmware/davinci/fw
# нет adb root (production-прошивка) — через su, нужен Magisk/root; для каждого файла:
#   adb exec-out su -c "cat /vendor/firmware/<файл>" > firmware/davinci/fw/<файл>
adb pull /vendor/firmware/a630_sqe.fw firmware/davinci/fw/
adb pull /vendor/firmware/a618_gmu.bin firmware/davinci/fw/
adb pull /vendor/firmware/a615_zap.mdt firmware/davinci/fw/
adb pull /vendor/firmware/a615_zap.b00 firmware/davinci/fw/
adb pull /vendor/firmware/a615_zap.b01 firmware/davinci/fw/
adb pull /vendor/firmware/a615_zap.b02 firmware/davinci/fw/
```

Если файла нет по этому пути — ищи по имени: `adb shell find /vendor/firmware -name 'a618_gmu.bin'`.
Каталог `firmware/` внутри чекаута ядра в git не попадает — так и задумано.

## Шаг 5. UEFI для davinci (Mu-Silicium)

Самый хитрый шаг. UEFIReader — Windows-программа (C#): запускай в Windows или под Wine на Linux; нативной Linux-версии нет, а UEFITool даёт другую структуру вывода, которую `apply.sh` не примет. По [BUILDING.md](https://github.com/Pistachio-Project/hakios-davinci/blob/master/BUILDING.md)
пакета устройства:

```sh
# EXTRACT — результат UEFIReader по твоему xbl
../hakios-davinci/uefi/apply.sh ../mu-silicium EXTRACT
cd ../mu-silicium && PAYLOAD_BASE=0x1F8C00000 python3 build_uefi.py -d davinci -r RELEASE
cp Build/davinciPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd BootShim/BootShim.bin ../hakios-xnu-kernel-davinci/firmware/davinci/uefi/
cp Resources/DTBs/davinci.dtb ../hakios-xnu-kernel-davinci/firmware/davinci/uefi/device-tree.dtb
```

`PAYLOAD_BASE=0x1F8C00000` (топ-64МБ RAM) должна совпадать в UEFI, BootShim и загрузчике ядра —
иначе не заведётся. `EnableUfsIOC=0` уже выставлен в пакете davinciPkg — это важно для davinci.

> Твой репозиторий [flinchiks6/davinci-uefi](https://github.com/flinchiks6/davinci-uefi) ведёт параллельную
> работу по EDK2+rEFInd и полезен как запасной вариант/исследование, но HakiOS нужен именно этот
> Mu-Silicium билд с XnuLoader.

## Шаг 6. Раздел `darwin` на телефоне (24 ГиБ) — вручную и осторожно

- Создаётся **тобой вручную** (upstream специально ничего для этого не автоматизирует), с полным бэкапом до этого.
- Файл `firmware/davinci/darwin.json` (в чекауте ядра, не коммитится) называет раздел для `darwin/tools/darwin-write.py`. Формат и детали — в `darwin/tools/darwin-write.py` и `Documentation/images.md` ядра.
- Система пишется только в этот раздел; identity образа создаётся из твоего IPSW при записи.

## Шаг 7. Собрать и запустить

```sh
scripts/davinci.sh check     # скажет, если чего-то не хватает на шагах 2–6
scripts/davinci.sh build     # ядро, загрузчик, Metal-библиотека, малый образ (первый раз долго)
scripts/davinci.sh system    # один раз: соберёт полный образ системы и напечатает команду записи в darwin
scripts/davinci.sh run       # телефон в Android или fastboot, подключён по USB 2.0
```

- `system` **ничего не пишет в телефон** сам — он печатает команду. Запись — только после проверки `plan` вместо `write` и осознанно.
- `run` грузит систему с RAM: сессия 900 секунд (`RUN_SECS=`), потом телефон сам возвращается в Android. Логи — в `logs/`, при нескольких телефонах указывай `ANDROID_SERIAL=...`. Дополнительные аргументы загрузки можно передать после `run` (см. `boot-args.md` в ядре; база — `wifi=1 bl_level=400 bl_auto=0`, для Metal добавляются `gpu=1 metal=1 metal_procs=backboardd`).

## Что должно получиться

По статусу upstream (2026-11-24/25): система грузится с раздела `darwin` до домашнего экрана iOS 27,
работают тач, GPU/Metal (Adreno 618), звук, микрофон, Wi-Fi, поворот, яркость, батарея.
Не работают пока: сотовая связь, камера, GPS, сон/энергосбережение, проксимити/свет, разговорный динамик, джек 3.5 мм.

## Дальше

1. Подтвердить работу базы на своём аппарате и сохранить логи (`logs/`).
2. Следующий этап этого проекта — iPad-юзерленд поверх того же ядра: план в [PORTING.md](PORTING.md).
