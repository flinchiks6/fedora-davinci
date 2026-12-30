# Сборка iOS 27 (Darwin 27) на Xiaomi Mi 9T — пошаговый гайд

Цель этого этапа: запустить **базовую iOS 27** на своём Mi 9T тем же способом,
что описан в [Pistachio-Project/hakios-davinci](https://github.com/Pistachio-Project/hakios-davinci)
и [Documentation/davinci.md](https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci/blob/davinci/Documentation/davinci.md)
ядра. Когда база заработает на твоём аппарате, следующим шагом поверх неё
ставится iPad-юзерленд (см. [PORTING.md](PORTING.md)).

> **Ленивый путь:** всё ниже автоматизировано одним скриптом `./scripts/install.sh`
> (зависимости под CachyOS/RyokuOS/Ubuntu/Debian или Distrobox, скачивание IPSW,
> прошивки с телефона, сборка). Ещё ленивее — приложение-мастер (Linux/Windows;
> на Windows само ставит WSL2 Ubuntu одной кнопкой): оно ведёт кнопками все шаги
> ниже, включая создание раздела. Новичкам — [гайд для новичков](NEWBIE.md),
> там же раздел «Как пользоваться приложением».
> Этот документ — ручная версия тех же шагов и детали, которые скрипт не делает сам
> (раздел `darwin`, запись системы, UEFI без EXTRACT).
>
> **Сначала — что важно знать** (подробно — в [NEWBIE.md](NEWBIE.md) и [STATUS.md](STATUS.md)):
> бэкап вне телефона обязателен; ради раздела `darwin` раздел `userdata` уменьшится;
> iOS не автозагружается — каждый старт с ноутбука по fastboot в RAM; Git Bash/MSYS2
> для сборки не годятся (на Windows — WSL2). Откат в любое состояние — [RESTORE.md](RESTORE.md).

Все команды ниже — для **Linux x86_64**. Быстрый путь upstream — один скрипт
`scripts/davinci.sh` в репозитории ядра: `check → unpack → build → system → run`.

## ⚠️ Сначала — предупреждения (прочитай целиком)

- Нужен Mi 9T с **разблокированным bootloader**. Разблокировка стирает данные — **сделай полный бэкап**.
- Система пишет образ в отдельный раздел телефона `darwin` (24 ГиБ). **Создание этого раздела вручную может стереть данные Android или оставить телефон незагружаемым.** Никто, кроме тебя, этот раздел не создаёт.
- **По умолчанию не пиши в boot chain и прошивки телефона** (`xbl`, `abl`, `boot` и т.д.). Обычный запуск — только `fastboot boot` из RAM; после перезагрузки телефон возвращается в Android. Единственное осознанное исключение — опциональный режим постоянной загрузки без ПК ниже: он пишет только раздел `boot` — на davinci без A/B, в единственном экземпляре (с бэкапом стока и откатом), а `abl`/`xbl` не трогает никогда.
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

Раздел создаётся **тобой вручную** (upstream специально ничего для этого не автоматизирует).
Ниже — процедура, полностью проверенная на живом Mi 9T (davinci, 64 ГБ UFS, OrangeFox).
Целевые параметры — из `board.dts` пакета `hakios-davinci`: запись **33** на LUN 0 (`/dev/block/sda`),
first `9013248`, last `15304698` (блоки по 4096, 24 GiB),
type GUID `7c3457ef-0000-11aa-aa11-00306543ecac`, unique GUID `4a311851-f8e0-4e0d-8875-8c9e3b88ad68`.
Раздел `cust` (запись 31) **не трогать**: upstream предупреждает, что его переиспользование уводит Android в бутлуп.

### 6.1. Бэкап — обязательно вне телефона

Сделай полный бэкап в recovery и скопируй его на **USB-флешку или ноутбук**. Бэкап, лежащий
внутри телефона на `/data`, будет стёрт вместе с переформатированием userdata (шаг 6.5).

### 6.2. Снять GPT и посмотреть её на ноутбуке

В OrangeFox `sgdisk` урезан (нет `-p`), `parted`/`blkid` нет — поэтому дампим начало и конец диска
и разбираем на ноутбуке обычным Python:

```sh
adb shell "dd if=/dev/block/sda of=/tmp/gpt-head.bin bs=4096 count=6; dd if=/dev/block/sda of=/tmp/gpt-tail.bin bs=4096 skip=15304699 count=5; ls -l /tmp/gpt-*.bin"
adb pull /tmp/gpt-head.bin ~/gpt-head.bin
adb pull /tmp/gpt-tail.bin ~/gpt-tail.bin
python3 - <<'EOF'
import struct, uuid
d = open('/home/flinchiks/gpt-head.bin','rb').read()
h = 4096
assert d[h:h+8] == b'EFI PART', 'GPT header not found'
e_lba, n, esz = struct.unpack_from('<QII', d, h+72)
print('entries LBA', e_lba, 'count', n, 'entry size', esz)
for i in range(n):
    e = d[e_lba*4096+i*esz : e_lba*4096+(i+1)*esz]
    if e[:16] == b'\0'*16: continue
    first, last = struct.unpack_from('<QQ', e, 32)
    name = e[56:128].decode('utf-16-le', 'ignore').rstrip('\0')
    print(f"{i+1:3} first={first} last={last} size_gib={(last-first+1)*4096/1073741824:.2f} type={uuid.UUID(bytes_le=e[0:16])} uniq={uuid.UUID(bytes_le=e[16:32])} name={name}")
EOF
```

Сверяемся с ожиданиями (64 ГБ вариант): `cust` — запись 31, блоки 1524224–1786367;
`userdata` — запись 32, начинается с 1786368 и сейчас занимает диск до конца;
диапазон будущего `darwin` (9013248–15304698) с `cust` **не пересекается**, а хвост `userdata` нужно ужать.

> ⚠️ В стоковой GPT davinci всего **32 записи**. `darwin-write.py` читает только заголовок и два блока
> таблицы и требует `num_entries * 128 ≤ 8192`, то есть **не более 64 записей**: ставить 128 нельзя,
> скрипт отклонит таблицу. Ставим ровно **33**.

### 6.3. Собрать новую GPT на ноутбуке (телефон ещё не трогаем)

Скрипт: проверяет, что блоки LBA 3–5 и хвост диска пустые, что backup-таблица совпадает с primary,
ужимает конец `userdata` до 9013247 (сохраняя её GUID'ы), добавляет запись 33 `darwin`,
пересчитывает CRC заголовков и таблицы. Если хоть одна проверка упадёт — файлы не запишутся.

```sh
cat > ~/fixgpt.py <<'EOF'
import struct, uuid, binascii, os
BS=4096; LAST=15304703; NENT=33
def P(p): return os.path.expanduser(p)
h=open(P('~/gpt-head.bin'),'rb').read()
t=open(P('~/gpt-tail.bin'),'rb').read()
assert len(h)==6*BS and len(t)==5*BS
hdr=bytearray(h[BS:2*BS]); assert hdr[:8]==b'EFI PART'
hs=struct.unpack_from('<I',hdr,12)[0]
my,alt=struct.unpack_from('<QQ',hdr,24)
fu,lu=struct.unpack_from('<QQ',hdr,40)
elba,nent,esz=struct.unpack_from('<QII',hdr,72)
print('primary: MyLBA',my,'Alt',alt,'FirstUsable',fu,'LastUsable',lu,'entriesLBA',elba,'num',nent,'size',esz)
assert (my,alt,elba,nent,esz,fu)==(1,LAST,2,32,128,6)
assert h[3*BS:6*BS]==bytes(3*BS), 'LBA3-5 NOT EMPTY - abort'
bh_off=None
for i in range(5):
    if t[i*BS:i*BS+8]==b'EFI PART': bh_off=i*BS
assert bh_off is not None
bh=bytearray(t[bh_off:bh_off+BS])
b_my,b_alt=struct.unpack_from('<QQ',bh,24)
b_ents=struct.unpack_from('<Q',bh,72)[0]
print('backup: MyLBA',b_my,'Alt',b_alt,'entriesLBA',b_ents,'num/size',struct.unpack_from('<II',bh,80))
assert (b_my,b_alt)==(LAST,1)
old_ent_blk=b_ents-15304699
assert t[old_ent_blk*BS:(old_ent_blk+1)*BS]==h[2*BS:3*BS], 'backup!=primary entries'
for i in range(5):
    if i not in (old_ent_blk, bh_off//BS):
        assert t[i*BS:(i+1)*BS]==bytes(BS), f'tail block {i} not empty'
def name(e): return e[56:128].decode('utf-16-le','ignore').rstrip('\0')
ents=[bytearray(h[2*BS+i*128:2*BS+(i+1)*128]) for i in range(nent)]
assert name(ents[30])=='cust' and name(ents[31])=='userdata'
assert struct.unpack_from('<QQ',ents[30],32)==(1524224,1786367)
assert struct.unpack_from('<Q',ents[31],32)[0]==1786368
struct.pack_into('<Q',ents[31],40,9013247)   # shrink userdata end
e=bytearray(128)
e[0:16]=uuid.UUID('7c3457ef-0000-11aa-aa11-00306543ecac').bytes_le
e[16:32]=uuid.UUID('4a311851-f8e0-4e0d-8875-8c9e3b88ad68').bytes_le
struct.pack_into('<QQ',e,32,9013248,15304698)
e[56:68]='darwin'.encode('utf-16-le')
ents.append(e); assert len(ents)==33
arr=b''.join(bytes(x) for x in ents).ljust(128*128,b'\0')
ecrc=binascii.crc32(arr[:33*128])&0xffffffff
nh=bytearray(hdr)
struct.pack_into('<Q',nh,48,15304698); struct.pack_into('<I',nh,80,NENT); struct.pack_into('<I',nh,88,ecrc)
struct.pack_into('<I',nh,16,0); struct.pack_into('<I',nh,16,binascii.crc32(bytes(nh[:hs]))&0xffffffff)
nbh=bytearray(bh)
struct.pack_into('<QQ',nbh,40,6,15304698); struct.pack_into('<Q',nbh,72,15304699)
struct.pack_into('<II',nbh,80,NENT,128); struct.pack_into('<I',nbh,88,ecrc)
struct.pack_into('<I',nbh,16,0); struct.pack_into('<I',nbh,16,binascii.crc32(bytes(nbh[:hs]))&0xffffffff)
open(P('~/gpt-head-new.bin'),'wb').write(h[0:BS]+bytes(nh)+arr)
open(P('~/gpt-tail-new.bin'),'wb').write(arr+bytes(nbh))
for i in (30,31,32):
    f,l=struct.unpack_from('<QQ',ents[i],32)
    print(i+1, name(ents[i]), f, l, f'{((l-f+1)*4096)/1073741824:.2f} GiB')
print('GPT-NEW-OK')
EOF
python3 ~/fixgpt.py
```

В конце — записи 31/32/33 и `GPT-NEW-OK`. Оригинальные `gpt-head.bin`/`gpt-tail.bin` скрипт не трогает — откат всегда возможен.

### 6.4. Записать GPT в телефон

```sh
adb push ~/gpt-head-new.bin /tmp/gpt-head-new.bin
adb push ~/gpt-tail-new.bin /tmp/gpt-tail-new.bin
adb shell "umount /data; umount /sdcard; mount | grep sda32; echo UMOUNT_DONE"
# строк про sda32 перед UMOUNT_DONE быть не должно
adb shell "dd if=/tmp/gpt-head-new.bin of=/dev/block/sda bs=4096 count=6"
adb shell "dd if=/tmp/gpt-tail-new.bin of=/dev/block/sda bs=4096 seek=15304699 count=5"
adb shell sync
adb reboot recovery
```

После загрузки OrangeFox проверяем ноды и размеры (sysfs показывает 512-байтные секторы:
`57815040` = ровно 7226880 блоков ужатого userdata, `50331608` = ровно 6291451 блок darwin):

```sh
adb shell "ls -l /dev/block/by-name/ | grep -E 'darwin|userdata|cust'"
adb shell "cat /sys/block/sda/sda32/size; cat /sys/block/sda/sda33/size"
```

### 6.5. Переформатировать ужатый userdata и восстановиться

`resize.f2fs` в recovery нет, а суперблок f2fs всё ещё описывает старый размер — поэтому:
в интерфейсе OrangeFox **Wipe → Format Data → ввести `yes`**, затем **Restore** с USB-OTG,
отметить **только Data** (system/vendor/boot не менялись). Проверка: `adb shell "df -h /data"` — размер ~28G.

Учти: бэкап OrangeFox раздела Data обычно не включает `/data/media` (фото с внутренней памяти) —
если они нужны, достань их из папки бэкапа на флешке вручную.

#### Архивный fallback: ручная очистка userdata, если OrangeFox не монтирует /data

Прецедент (OrangeFox R12.0, davinci): после ужатия `userdata` рекавери пишет
`Can't probe device /dev/block/sda32` и `Unable to mount '/data'`, в списке разделов
размер `/data` остаётся старым (~52803MB при фактических 28907520 КиБ у `sda32`), а
GUI-вайп падает с `Unable to wipe Data` / `Unable to format to remove encryption`
(внутри — `sload_f2fs ... ERROR: 255`). Причина: живой decrypted `dm-5` поверх уже
ужатого раздела; `/system/bin/make_f2fs /dev/block/sda32` в такой ситуации честно
отвечает `In use by the system!`. `adb sideload` с нашим install-zip тут не помогает
ещё и потому, что `system.apfs` лежит соседним файлом, а в sideload-потоке соседа нет.

Рабочий обход (внутренняя память будет стёрта; исходники нужны на ПК/USB):

1. На ПК из fastboot сотри раздел без генерации образа на хосте:
   `fastboot erase userdata` (не `fastboot format userdata`: на некоторых хостах он
   падает на `.../platform-tools/make_f2fs failed ... Cannot generate image for userdata`).
   Затем `fastboot reboot recovery` или Vol+ + Power.
2. Если GUI Format Data всё ещё недоступен, в shell телефона (`davinci:#`, не на ПК)
   по одной команде: `umount /data`, `umount /sdcard`, при живом `dm-5` —
   `dmsetup remove dm-5` или `dmctl delete dm-5`; проверь, что `mount | grep ' /data '`
   пустой, и только потом `/system/bin/make_f2fs /dev/block/sda32`.
3. `mkdir -p /data/media/0`, `mount -t f2fs /dev/block/sda32 /data`, проверка
   `df -h /data` (~28G). Файлы для установки класть в `/data/media/0`, не надеясь
   на GUI-«внутреннюю память».

Последствие ручной очистки обычное, а не «телефон сломан»: в `/metadata` могут остаться
старые ключи metadata-encryption под уже стёртый/plain-f2fs userdata, а GPT остаётся
кастомной 33-записной. Для iOS это неважно (система живёт в `boot`+`darwin`); чинится
при возврате на Android штатно: стоковый boot/GPT → Reboot → Recovery →
Wipe → Format Data → первый запуск Android. Если и после восстановления стоковой GPT
OrangeFox не монтирует `/data` и Format Data недоступен, точечно удали старые ключи
`rm -rf /metadata/vold/metadata_encryption/*` в recovery-shell и повтори Format Data.

### 6.6. `su` для `darwin-write.py` и файл `darwin.json`

Скрипт записи ходит в телефон через `adb shell su -c ...`, а в OrangeFox бинарника `su` нет
(adb-shell и так root). Кладём шим в `/sbin` — живёт только до перезагрузки recovery:

```sh
cat > /tmp/su <<'EOS'
#!/system/bin/sh
if [ "$1" = "-c" ]; then shift; exec /system/bin/sh -c "$*"; fi
exec /system/bin/sh
EOS
adb push /tmp/su /sbin/su
adb shell "chmod 755 /sbin/su; su -c id"   # ждём uid=0(root)
```

Файл `firmware/davinci/darwin.json` (в чекауте ядра, в git не попадает) называет раздел для
`darwin/tools/darwin-write.py`; `node` — результат `readlink -f /dev/block/by-name/darwin` на телефоне:

```json
{
  "lun": 0,
  "partition": 33,
  "first": 9013248,
  "last": 15304698,
  "type": "7c3457ef-0000-11aa-aa11-00306543ecac",
  "unique": "4a311851-f8e0-4e0d-8875-8c9e3b88ad68",
  "node": "/dev/block/sda33"
}
```

Проверка и запись системы (телефон в recovery, USB подключён; `plan` ничего не пишет,
сверяет GPT/sysfs/GUID'ы телефона с `darwin.json`, считает sha256 образа):

```sh
cd work/hakios-xnu-kernel-davinci
python3 darwin/tools/darwin-write.py plan ../ios27/system27-full.apfs 0
DARWIN_WRITE=yes python3 darwin/tools/darwin-write.py write ../ios27/system27-full.apfs 0
```

Записи — только в блоки 0..2042367 раздела (первая разрешённая ядру часть; SYSTEM_END),
после записи скрипт перечитывает раздел и сверяет sha256 (`-- the same`). Дальше — шаг 7.

## Шаг 7. Собрать и запустить

Быстрый путь без компиляции ядра и Metal: `./scripts/install.sh --prebuilt` скачивает готовые
ядро, загрузчик и Metal-плагин из GitHub Release этого репозитория (сборка CI, режим `prebuilt`
в workflow; в архиве `davinci-prebuilt.tar.gz` лежат файлы и `SHA256SUMS`, установщик их проверяет).
Файлов из IPSW в релизе нет: образы по-прежнему собираются локально из твоей копии iOS 27.2
(шаг 5 установщик качает сам с серверов Apple). UEFI (Mu-Silicium) при наличии в том же релизе
скачивается установщиком автоматически (шаг 7 сначала пробует релиз); если файла в релизе нет —
собирается локально из твоего xbl (шаг 5), один раз.

```sh
scripts/davinci.sh check     # скажет, если чего-то не хватает на шагах 2–6
scripts/davinci.sh build     # ядро, загрузчик, Metal-библиотека, малый образ (первый раз долго)
scripts/davinci.sh system    # один раз: соберёт полный образ системы и напечатает команду записи в darwin
scripts/davinci.sh run       # телефон в Android или fastboot, подключён по USB 2.0
```

- `system` **ничего не пишет в телефон** сам — он печатает команду. Запись — только после проверки `plan` вместо `write` и осознанно.
- `run` грузит систему с RAM: сессия 900 секунд (`RUN_SECS=`), потом телефон сам возвращается в Android. В конце сессии экран может погаснуть/«просесть» по яркости — это истёкший таймер, а не зависание. Длительность: `RUN_SECS=3600` — час, `RUN_SECS=0` — без таймера (тогда остановка — `./bench stop` из папки ядра). Логи — в `logs/`, при нескольких телефонах указывай `ANDROID_SERIAL=...`. Дополнительные аргументы загрузки можно передать после `run` (см. `boot-args.md` в ядре; база — `wifi=1 bl_level=400 bl_auto=0`, для Metal добавляются `gpu=1 metal=1 metal_procs=backboardd`). Рекомендуемый запуск для davinci: `scripts/davinci.sh run gpu=1 metal=1 metal_procs=backboardd adsp=1 sound=3`.

### Джейлбрейк (опционально): Sileo, ElleKit и TrollStore

С флагом `--jb` в образ системы встраивается джейлбрейк-слой, как в гайде nabu
(iPadOS на Xiaomi Pad 5): Procursus-bootstrap, **Sileo**, **ElleKit** и **TrollStore**.
У upstream-davinci сама основа уже была (`mk-jb.sh` собирает префикс, `mkimage26.py`
клал его в образ как `/jb`, init graft'ил на `/private/var/jb`) — не хватало TrollStore
и автоподготовки префикса при загрузке. Их добавляет наш патч
[`patches/hakios-jb-davinci.patch`](../patches/hakios-jb-davinci.patch) (адаптация
nabu `@27.2` под APSL-2.0): патч применяется к дереву ядра, собирает `trollinstall` + persona-shim +
свой `uicache`, ставит в малый образ job `com.hakios.jb` (apt-setup, dpkg-lists,
firmware-запись, регистрация приложений), а `mkimage26.py` кладёт TrollStore.app
из релиза opa334 с нашим set-ID инсталлятором вместо persona 99/CoreTrust.

```sh
./scripts/install.sh --prebuilt --jb   # или без --prebuilt — флаг jb работает в обоих режимах
```

Что делает `--jb` по шагам: применяет патч к дереву ядра в `work/` (повторно —
пропускает), при неполном префиксе запускает upstream `mk-jb.sh` (качает бутстрап,
Sileo 2.5.1 и ElleKit 0.4.5 с apt.procurs.us / ellekit.space; с патчем в preinstall
также `ldid` и `libplist3` — без них TrollStore не подписывает IPA), качает
`TrollStore.tar` из последнего релиза opa334 в
`work/hakios-xnu-kernel-davinci/components/tweaks/jb/trollstore/` и экспортирует
`JB=1 HAKIOS_JB=1` сборке и `system` (образу). Готовые свои префикс/архив можно
указать явно: `--jb=/path/to/jb --trollstore=/path/to/TrollStore.tar`.
Нюанс `--prebuilt --jb`: адаптер компилируется `xnu-clang` из kernel-deps, поэтому
deps должны уже существовать (полная сборка ядра хотя бы один раз).

Вручную то же самое (если собираешь шагами выше, а не установщиком):

```sh
cd work/hakios-xnu-kernel-davinci
git apply ../../patches/hakios-jb-davinci.patch
bash components/tweaks/tools/mk-jb.sh
mkdir -p components/tweaks/jb/trollstore
curl -fL https://github.com/opa334/TrollStore/releases/latest/download/TrollStore.tar \
  -o components/tweaks/jb/trollstore/TrollStore.tar
HAKIOS_JB=1 JB=1 scripts/davinci.sh build
HAKIOS_JB=1 JB=1 scripts/davinci.sh system
```

Первый запуск с JB-образом: на домашнем экране должны быть **Sileo** и
**TrollStore**, в логе загрузки — `jb-boot:`. Честные оговорки: это ещё
экспериментальная ветка (первый boot-test на davinci — за тобой, пришли лог, если
иконок нет); префикс graft'ится заново при каждой загрузке, поэтому пакеты и твики,
поставленные через Sileo, могут не переживать перезагрузку (upstream так и пишет
про `rc.jobs.jb`); приложения из App Store по-прежнему не откроются (зашифрованы
под Apple) — TrollStore ставит IPA-файлы напрямую, это другой путь, а не App Store.

## Постоянная загрузка без ПК (опционально)

Обычный запуск (`davinci.sh run`) каждый раз грузит iOS с компьютера по
`fastboot boot`, потому что телефон сам себе fastboot-команду подать не может.
Но тот же самый образ, который bench собирает для `fastboot boot`
(`mkboot.py`: BootShim + UEFI Mu-Silicium + XNUP-payload), можно прошить в
раздел `boot` — и телефон будет сам запускать iOS при каждом включении,
компьютер не нужен:

```sh
./scripts/persistent.sh --dry-run   # сначала посмотреть план
./scripts/persistent.sh             # бэкап → сборка → тест-boot → прошивка
```

Что делает скрипт (нужно дерево после `install.sh`: checkout ядра, `ios27` с
`flashboot.apfs`, `firmware/davinci/uefi`):

1. Снимает бэкап стокового `boot` с телефона (adb root; на A/B-устройствах —
   обоих слотов `boot_a`/`boot_b`, на davinci без A/B — просто `boot`),
   sha256; копия каталога должна лежать не только на этом диске).
2. Собирает payload (loader + ядро + ramdisk + identity + cmdline; без флага
   `--usb` loader запускает ядро сам, one-shot режим) и `uefi-boot.img`
   upstream-`mkboot.py`. Ramdisk-entry payload'а становится корнем md0 — это
   роль `flashboot.apfs` (в bench-режиме он стейджится резидентно; `root26` там
   второй образ md1 и корнем быть не должен: с ним ядро стартует и встаёт на
   логе loader). Payload обязан влезть в резерв UEFI — 64 МиБ суммарно; с
   flashboot (4 МиБ) обычно влезает, иначе скрипт остановится и покажет размеры.
   Образ также проверяется по размеру раздела `boot`.
3. **Тестирует образ из RAM**: `fastboot boot uefi-boot.img`. Дождись именно
   домашнего экрана iOS (лог loader в первые секунды — норма, замерший на нём
   экран дольше минуты — проваленный тест) и только тогда подтверждай.
4. Прошивает образ в раздел `boot` (на A/B — в активный слот `boot_<slot>`)
   и печатает команду отката.

> В этом режиме Android сам больше не грузится: каждое включение — iOS
> (после конца сессии или перезагрузки телефон уйдёт в iOS снова). Стоп
> сессии — удержание питания ~15 с (телефон выключится). Вернуть Android:
> выключенный телефон → Vol Down + Power (fastboot живёт в `abl`, он цел) →
> `fastboot flash boot <бэкап из work/persistent/backup-*/boot.img>`
> (на A/B имя раздела — `boot_<slot>`; точную команду пишет `ROLLBACK.txt`).
> → `fastboot reboot`. Подробно — [RESTORE.md](RESTORE.md), уровень 1.5.
> `abl`/`xbl`/`vbmeta` скрипт не трогает; если телефон не дойдёт дальше abl —
> откатывайся бэкапом, fastboot для этого всегда доступен.
>
> **Известная проблема и её патч (найдены 2026-12-30):** ядру нужны ОБА образа
> одновременно (bench-матрица на davinci): корень md0 — flashboot, второй диск
> md1 (`/hakios`, payload-root26) — для рабочего стола. По одному: без образов —
> паника `Failed to mount root device`; один payload-root26 — монтируется, но
> `exec of /sbin/launchd failed, errno 2`; один resident-flashboot — ядро без
> паники, но без root26 нет GUI (экран остаётся логом loader). В стоковом payload
> можно положить только один ramdisk, resident-образ подать нечем. Патч
> [`patches/hakios-loader-resident-payload.patch`](../patches/hakios-loader-resident-payload.patch)
> это чинит (новый entry `resident`: образ кладётся по resident-адресу, как при
> bench-стейдже). Применить в дереве ядра и пересобрать ТОЛЬКО loader:
>
> ```sh
> cd work/hakios-xnu-kernel-davinci
> git apply ../../patches/hakios-loader-resident-payload.patch
> ./arch/arm64/boot/build.sh
> cd ../..
> ./scripts/persistent.sh --resident=work/ios27/flashboot.apfs
> ```
> (ramdisk тогда автоматически root26; без патча в loader entry `resident`
> игнорируется, и тест-boot честно не пройдёт — прошивки не будет). В upstream
> issues отключены — патч лежит здесь; отправить его PR'ом можно вручную
> (форк в браузере + ветка с этим диффом, база `davinci`). До применения патча
> persistent остаётся экспериментом; рабочий способ — обычный запуск с ПК.

Дополнительно: `--boot-args="gpu=1 metal=1 ..."` (по умолчанию рекомендованный
запуск), `--run-secs=N` (таймер сессии; 0 — без таймера), `--ramdisk=FILE`.

## Установка одним zip из TWRP (как vayu, но для davinci)

По образцу flashable-установщика HackiOS для POCO X3 Pro (vayu) сделан и наш
вариант: (`scripts/make-flashable.sh`) собирает два zip'а:

- `HackiOS-davinci-install.zip` — `boot.img` (persistent-образ iOS) и разметка
  GPT (если есть дампы); образ системы `system.apfs` лежит **отдельным файлом
  рядом с zip** (не внутри): busybox-unzip в рекавери не дочитывает ZIP64-записи
  >4 ГБ целиком (проверено на OrangeFox по recovery.log — поток хешировался
  не полностью), а сырой файл читается `dd` потоково без распаковки. Оба файла
  держать в одном каталоге — установщик ищет `system.apfs` рядом с zip;
- `HackiOS-davinci-Restore-Android.zip` — стоковый `boot.img` для отката
  (берётся из последнего бэкапа `work/persistent/backup-*/` или `--stock-boot=FILE`).

Подготовка на ПК (дерево после `install.sh`, раздел `darwin` уже создан —
шаг 6 гайда или установщик с ПК):

```sh
./scripts/persistent.sh --dry-run --img-only   # план: только собрать uefi-boot.img
./scripts/persistent.sh --img-only --resident=work/ios27/flashboot.apfs
./scripts/make-flashable.sh                    # zip'ы в work/flashable/
```

Флаги `persistent.sh --img-only`: те же, что у обычной прошивки boot
(`--resident`, `--ramdisk`, `--boot-args`, `--run-secs`), но телефон не
трогается вовсе: ни бэкап, ни тест-boot, ни прошивка. Loader с
resident-патчем теперь кладётся автоматически: полная сборка `install.sh`
применяет `patches/hakios-loader-resident-payload.patch` сама, а prebuilt-релиз
собирается с ним же в CI. `persistent.sh` перед сборкой проверяет бинарь
loader'а и останавливается с подсказкой, если патча в нём нет.

Готовый дистрибутивный zip (прошить в TWRP — и у тебя iOS 27; пользовательских
данных внутри нет: system-образ собирается начисто из IPSW, а данные живут в
записываемой части раздела и в zip не попадают): собери образ как обычно
(`install.sh`, с `--jb` или без), затем `--img-only` и упаковка обычным
`make-flashable.sh` — zip маленький (boot + GPT), а `system.apfs` (~8,4 ГБ
сырого образа) кладётся рядом с zip отдельным файлом. Учти: суммарно это всё
равно больше лимита GitHub-релиза (2 ГБ) — такой комплект раздаётся файлами
(флешка/личная передача), и внутри файлы из IPSW Apple, публичная раздача —
на твоей ответственности. Образ с джейлбрейком —
собери system-образ через `install.sh --jb` и укажи его:
`./scripts/make-flashable.sh --system=work/ios27/system27-full.apfs`
(это и есть образ после `install.sh --jb`; для кастомного пути boot'а —
`--boot-img=FILE`, стокового boot'а для Restore-zip — `--stock-boot=FILE`).

Установка как у vayu: **zip не распаковывать**, `system.apfs` держать рядом
с ним в том же каталоге — перекинь оба файла на телефон (память телефона или
флешка в TWRP) → TWRP/OrangeFox → **Install** → выбери
`HackiOS-davinci-install.zip` → свайп-подтверждение. Установщик сам:

1. проверит, что устройство — именно `davinci` (Mi 9T / Redmi K20), иначе
   остановится;
2. сверит sha256 обоих образов внутри zip со списком `sha256sums.txt`
   (потоком, без распаковки);
3. сохранит текущий `boot` в `/sdcard/hackios-boot-before.img`;
4. прошьёт `boot.img` (`boot`, на A/B — `boot_<slot>`) и проверит запись
   хешем с устройства;
5. проверит, что `system.apfs` влезает в раздел `darwin`, запишет образ
   в `darwin` и так же проверит хешем.

Дальше **Reboot → System**: телефон сам загрузит iOS — в `boot` прошит
persistent-образ, отдельный экран меню не нужен (в отличие от vayu-сборки
у нас нет 15-секундного меню xnuloader; Android при этом не грузится —
см. раздел выше). TWRP живёт в отдельном разделе `recovery`, который мы не
трогаем: Vol Up + Power по-прежнему ведёт в рекавери.

Откат на Android — тот же путь: Install → `HackiOS-davinci-Restore-Android.zip`
→ Reboot System (стоковый boot вернётся с верификацией хеша).

Чем наша схема отличается от vayu-оригинала (важно понимать):

- GPT-разметку zip применяет **сам**, если собран с дампами GPT
  (автоматически, когда на месте `~/gpt-head.bin`/`gpt-tail.bin`): при
  стоковой 32-записной таблице установщик ставит 33 записи с `darwin`
  прямо во время Install (если ядро рекавери не перечитает таблицу на
  лету — попросит ребут рекавери и повторный запуск того же zip); при уже
  размеченной — пропускает шаг. Без дампов (`--no-gpt`) — старое поведение:
  нужен готовый раздел `darwin` (шаг 6 с ПК), иначе отказ с подсказкой.
- `userdata` не конвертируется в HFS+ и установщиком не форматируется.
  После применения/отката разметки перед загрузкой Android нужен ручной
  **Wipe → Format Data** (размер userdata в таблице изменился) — установщик
  печатает об этом. Если OrangeFox не монтирует `/data` и GUI-вайп недоступен,
  см. архивный fallback ручной очистки userdata в шаге 6.5. При откате Restore-zip'ом содержимое `darwin` не
  затирается, но запись о нём уйдёт из GPT вместе со стоковой таблицей;
  убрать раздел и вернуть место — [RESTORE.md](RESTORE.md), уровень 2.

### Разметка GPT без ПК: Partition.zip и RestoreGPT.zip

По умолчанию та же разметка уже **вшита в install/restore zip'ы** (если есть
дампы GPT) — отдельные zip'ы не нужны. С флагом `--with-gpt`
`make-flashable.sh` дополнительно выписывает их отдельно (нужны дампы
стоковой GPT из шага 6.1–6.2: `~/gpt-head.bin` в 6 блоков и `~/gpt-tail.bin`
в 5 блоков; другие пути — `--gpt-head=FILE --gpt-tail=FILE`); это для
переразметки телефона без установки iOS:

- `HackiOS-davinci-Partition.zip` — ставит новую GPT: 33 записи, раздел `darwin`
  (9013248–15304698), конец `userdata` ужаты до 9013247 (генератор — тот же код
  с проверками, что в шаге 6.3);
- `HackiOS-davinci-RestoreGPT.zip` — возвращает стоковую GPT (32 записи, без `darwin`).

Оба установщика сначала читают текущую GPT (head + tail с `/dev/block/sda`) и
сверяют её с эталонной из zip по sha256; если она не та, что ожидается, —
отказ без единой записи (например, Partition-zip поверх уже размеченного
телефона просто откажется). sda32 перед записью должен быть отмонтирован —
установщик сам делает `umount /data` и проверяет.

Порядок для Partition (полностью с телефона, ПК не нужен):

1. TWRP/OrangeFox → **Install** → `HackiOS-davinci-Partition.zip` → свайп.
2. **Reboot → Recovery** (не System — ядро рекавери должно перечитать таблицу).
3. Проверка: `cat /sys/block/sda/sda33/size` → `50331608`.
4. **Wipe → Format Data → `yes`**, затем **Restore → только Data** (если есть бэкап).

Откат RestoreGPT: Install → Reboot → Recovery → **Wipe → Format Data**
(userdata снова во весь диск; данные — Restore из бэкапа). Сама запись `darwin`
при откате просто уходит из таблицы, её содержимое не затирается; полный
откат с зачисткой — [RESTORE.md](RESTORE.md), уровень 2.

## Что должно получиться

По статусу upstream (2026-11-24/25): система грузится с раздела `darwin` до домашнего экрана iOS 27,
работают тач, GPU/Metal (Adreno 618), звук, микрофон, Wi-Fi, поворот, яркость, батарея.
Не работают пока: сотовая связь, камера, GPS, сон/энергосбережение, проксимити/свет, разговорный динамик, джек 3.5 мм. Полная таблица по подсистемам с нюансами (звук/DSP, автозагрузка, сток после переразметки) — [STATUS.md](STATUS.md).

## Дальше

1. Подтвердить работу базы на своём аппарате и сохранить логи (`logs/`).
2. Вернуть телефон в сток в любой момент: [RESTORE.md](RESTORE.md) — от простого выхода перезагрузкой до полной `flash_all` официальной прошивкой.
3. Следующий этап этого проекта — iPad-юзерленд поверх того же ядра: план в [PORTING.md](PORTING.md).
