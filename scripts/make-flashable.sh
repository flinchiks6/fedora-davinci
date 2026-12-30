#!/usr/bin/env bash
# mi9t-hackios — собирает flashable-zip'ы для установки из TWRP/OrangeFox, по образцу
# vayu-установщика HackiOS: один zip — проверка устройства и хешей, прошивка boot
# с верификацией и записью system.apfs в раздел darwin прямо из рекавери;
# второй zip возвращает стоковый boot.img.
#
#   ./scripts/make-flashable.sh             zip из work/persistent/uefi-boot.img + work/ios27/system27-full.apfs
#                                           (+ Restore-zip со свежим стоковым boot из work/persistent/backup-*/)
#   ./scripts/make-flashable.sh --boot-img=FILE    uefi-boot.img собрать здесь (persistent.sh --img-only)
#   ./scripts/make-flashable.sh --system=FILE      какой system-образ класть (например, собранный с --jb)
#   ./scripts/make-flashable.sh --stock-boot=FILE  стоковый boot.img для Restore-zip вручную
#   ./scripts/make-flashable.sh --no-restore       без Restore-zip
#   ./scripts/make-flashable.sh --compress         сжимать boot.img в zip (DEFLATED).
#                                                  Образ системы system.apfs с недавних пор лежит
#                                                  ОТДЕЛЬНЫМ файлом рядом с zip: busybox-unzip
#                                                  в рекавери не дочитывает ZIP64-образы >4 ГБ
#                                                  (проверено на OrangeFox по recovery.log).
#   ./scripts/make-flashable.sh --with-gpt         дополнительно выписывает отдельные zip'ы
#                                                  разметки (Partition/RestoreGPT) — по умолчанию
#                                                  разметка ВШИТА в install/restore zip'ы (если есть
#                                                  дампы GPT): установщик сам ставит 33 записи при
#                                                  стоковой таблице и возвращает сток в Restore.
#   ./scripts/make-flashable.sh --no-gpt           без разметки: zip требует готовый раздел darwin
#                                                  Дампы стоковой GPT: --gpt-head=~/gpt-head.bin
#                                                  --gpt-tail=~/gpt-tail.bin (шаг 6.1-6.2 гайда)
#   ./scripts/make-flashable.sh --out=DIR          куда класть zip'ы (по умолчанию work/flashable)
#   ./scripts/make-flashable.sh --dry-run          только план
#
# Что нужно перед этим (всё уже есть после обычного install.sh):
#   - work/persistent/uefi-boot.img: ./scripts/persistent.sh --img-only (с теми же флагами, что для обычной
#     прошивки boot: --resident=..., --ramdisk=..., --boot-args=...);
#   - work/ios27/system27-full.apfs: davinci.sh system (из install.sh; с --jb — если собирал с --jb);
#   - раздел darwin на телефоне (шаг 6 гайда) — zip его предполагает готовым и проверяет наличие;
#     разметку GPT он НЕ меняет (в отличие от vayu-схемы, userdata не конвертируется в HFS+,
#     поэтому Format Data после отката не нужен — см. docs/RESTORE.md).
#
# Подробности: docs/BUILD-27.md, раздел «Установка одним zip из TWRP».

set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK="$REPO/work"
IOS_DIR="$WORK/ios27"

DRY_RUN=${DRY_RUN:-0}
BOOT_IMG=""
SYSTEM_IMG=""
STOCK_BOOT=""
OUT_DIR="$WORK/flashable"
NO_RESTORE=0
COMPRESS=0
WITH_GPT=0
NO_GPT=0
HAVE_GPT=0
GPT_HEAD=""
GPT_TAIL=""
for a in "$@"; do
	case "$a" in
	--dry-run) DRY_RUN=1 ;;
	--no-restore) NO_RESTORE=1 ;;
	--compress) COMPRESS=1 ;;
	--with-gpt) WITH_GPT=1 ;;
	--no-gpt) NO_GPT=1 ;;
	--gpt-head=*) GPT_HEAD="${a#--gpt-head=}" ;;
	--gpt-tail=*) GPT_TAIL="${a#--gpt-tail=}" ;;
	--boot-img=*) BOOT_IMG="${a#--boot-img=}" ;;
	--system=*) SYSTEM_IMG="${a#--system=}" ;;
	--stock-boot=*) STOCK_BOOT="${a#--stock-boot=}" ;;
	--out=*) OUT_DIR="${a#--out=}" ;;
	--help | -h)
		sed -n '2,23p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*) echo "ВНИМАНИЕ: неизвестный аргумент проигнорирован: $a" >&2 ;;
	esac
done

abspath() { case "$1" in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
[ -n "$BOOT_IMG" ] && BOOT_IMG=$(abspath "$BOOT_IMG") || BOOT_IMG="$WORK/persistent/uefi-boot.img"
[ -n "$SYSTEM_IMG" ] && SYSTEM_IMG=$(abspath "$SYSTEM_IMG") || SYSTEM_IMG="$IOS_DIR/system27-full.apfs"
[ -n "$STOCK_BOOT" ] && STOCK_BOOT=$(abspath "$STOCK_BOOT")
[ -n "$GPT_HEAD" ] && GPT_HEAD=$(abspath "$GPT_HEAD") || GPT_HEAD="$HOME/gpt-head.bin"
[ -n "$GPT_TAIL" ] && GPT_TAIL=$(abspath "$GPT_TAIL") || GPT_TAIL="$HOME/gpt-tail.bin"
OUT_DIR=$(abspath "$OUT_DIR")

say()  { printf '\n==> %s\n' "$*"; }
warn() { echo "ВНИМАНИЕ: $*" >&2; }
die()  { echo "ОШИБКА: $*" >&2; exit 1; }
run() {
	if [ "$DRY_RUN" = "1" ]; then echo "[dry-run] $*"; else echo "+ $*"; "$@"; fi
}
need_file() {
	# $1 файл, $2 подсказка что делать
	if [ ! -s "$1" ]; then
		if [ "$DRY_RUN" = "1" ]; then
			warn "нет файла: $1 — $2"
		else
			die "нет файла: $1 — $2"
		fi
	fi
}
fsize() { stat -c %s "$1" 2>/dev/null || echo 0; }
fhash() { sha256sum -- "$1" | cut -d' ' -f1; }

# ---------------------------------------------------------------- входы
say "make-flashable: zip'ы для TWRP (davinci)"
need_file "$BOOT_IMG" "собери: ./scripts/persistent.sh --img-only"
need_file "$SYSTEM_IMG" "собери: ./scripts/install.sh (или davinci.sh system)"
if [ -s "$BOOT_IMG" ] && [ "$DRY_RUN" != "1" ]; then
	[ "$(head -c 8 "$BOOT_IMG")" = "ANDROID!" ] || die "$BOOT_IMG не выглядит как Android boot.img (нет magic ANDROID!) — нужен именно uefi-boot.img из persistent.sh"
fi
[ -s "$BOOT_IMG" ] && echo "boot:   $BOOT_IMG ($(fsize "$BOOT_IMG") байт)"
[ -s "$SYSTEM_IMG" ] && echo "system: $SYSTEM_IMG ($(fsize "$SYSTEM_IMG") байт)"
SYS_SIZE=$(fsize "$SYSTEM_IMG")
[ "$SYS_SIZE" -le $((20 * 1024 * 1024 * 1024)) ] || warn "system-образ больше 20 ГиБ — в раздел darwin (24 ГиБ) он целиком не влезет"

# стоковый boot для Restore-zip: явный или свежий из бэкапов persistent.sh
# (каталоги backup-* сортируются по времени лексикографически — берём последний существующий)
if [ -z "$STOCK_BOOT" ] && [ "$NO_RESTORE" != "1" ]; then
	for cand in "$WORK"/persistent/backup-*/boot.img "$WORK"/persistent/backup-*/boot_*.img; do
		[ -s "$cand" ] && STOCK_BOOT="$cand"
	done
	[ -n "$STOCK_BOOT" ] && echo "stock boot (авто): $STOCK_BOOT" || warn "стоковый boot не нашёл (work/persistent/backup-*/) — Restore-zip без него не соберу; укажи вручную: --stock-boot=FILE (или --no-restore)"
fi
[ -n "$STOCK_BOOT" ] && need_file "$STOCK_BOOT" "стоковый boot.img для отката"

INSTALL_ZIP="$OUT_DIR/HackiOS-davinci-install.zip"
RESTORE_ZIP="$OUT_DIR/HackiOS-davinci-Restore-Android.zip"
PARTITION_ZIP="$OUT_DIR/HackiOS-davinci-Partition.zip"
RESTOREGPT_ZIP="$OUT_DIR/HackiOS-davinci-RestoreGPT.zip"
echo "выход:  $INSTALL_ZIP"
[ "$NO_RESTORE" = "1" ] || echo "        $RESTORE_ZIP"
[ "$WITH_GPT" = "1" ] && echo "        $PARTITION_ZIP"
[ "$WITH_GPT" = "1" ] && echo "        $RESTOREGPT_ZIP"
if [ "$WITH_GPT" = "1" ]; then
	need_file "$GPT_HEAD" "дамп начала стоковой GPT (шаг 6.1 гайда): --gpt-head=FILE"
	need_file "$GPT_TAIL" "дамп хвоста стоковой GPT (шаг 6.2 гайда): --gpt-tail=FILE"
fi
# Разметка вшивается в install/restore zip'ы автоматически, если есть дампы стоковой GPT
# (не нужны отдельные Partition-zip'ы). --with-gpt дополнительно выписывает их отдельно.
if [ "$NO_GPT" != "1" ] && [ -s "$GPT_HEAD" ] && [ -s "$GPT_TAIL" ]; then
	HAVE_GPT=1
elif [ "$WITH_GPT" = "1" ]; then
	HAVE_GPT=1
elif [ "$NO_GPT" != "1" ]; then
	warn "дампов GPT не нашёл ($GPT_HEAD) — zip без разметки: установщик потребует готовый раздел darwin. Дампы: шаг 6.1-6.2 гайда, пути: --gpt-head=/--gpt-tail="
fi

if [ "$DRY_RUN" = "1" ]; then
	echo "[dry-run] написать update-binary/updater-script/README/sha256sums и упаковать zip'ы (payload хранится без сжатия)"
	exit 0
fi

command -v python3 >/dev/null || die "нужен python3 для упаковки zip (есть в зависимостях install.sh)"
mkdir -p "$OUT_DIR"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
GPTGEN="$STAGE/gptgen"

# ---------------------------------------------------------------- update-binary: установка
write_install_binary() {
	cat > "$1" <<'EOS1'
#!/sbin/sh
# HackiOS davinci — установка из TWRP/OrangeFox. Генерируется scripts/make-flashable.sh.
OUTFD=${2:-1}
ui_print() { echo "ui_print $1" > /proc/self/fd/$OUTFD; echo "$1"; }
abort() { ui_print "ОШИБКА: $1"; exit 1; }
ZIPFILE=$3
[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "не нашёл zip ($ZIPFILE) — ставь через Install в TWRP"
command -v unzip >/dev/null 2>&1 || abort "в рекавери нет unzip"
DEV=$(getprop ro.product.device); [ -n "$DEV" ] || DEV=$(getprop ro.build.product)
if [ "$DEV" != "davinci" ]; then
	for mp in /proc/device-tree/model /sys/firmware/devicetree/base/model; do
		grep -qi "davinci" "$mp" 2>/dev/null && DEV=davinci
	done
fi
[ "$DEV" = "davinci" ] || abort "zip для Xiaomi Mi 9T (davinci), а устройство: ${DEV:-неизвестно}"
WORKDIR=/tmp/hackios-install
rm -rf "$WORKDIR"; mkdir -p "$WORKDIR" || abort "не создать $WORKDIR"
cd "$WORKDIR" || abort "cd $WORKDIR"
unzip -o "$ZIPFILE" sha256sums.txt >/dev/null 2>&1 || abort "в zip нет sha256sums.txt"
[ -s sha256sums.txt ] || abort "sha256sums.txt пустой"
# содержимое zip сверяем потоком (образы не распаковываем на /tmp — там tmpfs и мало места)
expect_hash() { awk -v n="$1" '$2==n {print $1}' sha256sums.txt; }
entry_hash() {
	H=$(unzip -p "$ZIPFILE" "$1" 2>/dev/null | sha256sum | cut -d' ' -f1)
	[ "$H" = "$(expect_hash "$1")" ] || abort "хеш $1 в zip не сходится со списком — повреждён или не читается целиком (проверь копию zip на носителе)"
}
entry_hash boot.img
ZIPDIR=$(dirname "$ZIPFILE")
SYS_SRC=""
if [ -f "$ZIPDIR/system.apfs" ]; then
	SYS_SRC="$ZIPDIR/system.apfs"
	H=$(sha256sum "$SYS_SRC" 2>/dev/null | cut -d' ' -f1)
	[ "$H" = "$(expect_hash system.apfs)" ] || abort "хеш файла system.apfs рядом с zip не сходится со списком — файл повреждён, перекинь заново"
else
	entry_hash system.apfs
fi
GPT_CHANGED=0
if unzip -l "$ZIPFILE" 2>/dev/null | grep -q "gpt-head-new.bin"; then
	entry_hash gpt-head-new.bin
	entry_hash gpt-tail-new.bin
	entry_hash expect-stock-head.bin
	entry_hash expect-stock-tail.bin
	unzip -o "$ZIPFILE" expect-stock-head.bin expect-stock-tail.bin >/dev/null 2>&1 || abort "не распаковались эталонные файлы GPT из zip"
	[ -s expect-stock-head.bin ] && [ -s expect-stock-tail.bin ] || abort "в zip нет эталонных файлов GPT"
	dd if=/dev/block/sda of=cur-head.bin bs=4096 count=6 2>/dev/null || abort "не читается /dev/block/sda"
	dd if=/dev/block/sda of=cur-tail.bin bs=4096 skip=15304699 count=5 2>/dev/null || abort "не читается хвост GPT"
	CUR_H=$(sha256sum cur-head.bin | cut -d' ' -f1); EXP_H=$(sha256sum expect-stock-head.bin | cut -d' ' -f1)
	CUR_T=$(sha256sum cur-tail.bin | cut -d' ' -f1); EXP_T=$(sha256sum expect-stock-tail.bin | cut -d' ' -f1)
	NEW_H=$(expect_hash gpt-head-new.bin); NEW_T=$(expect_hash gpt-tail-new.bin)
	if [ "$CUR_H" = "$EXP_H" ] && [ "$CUR_T" = "$EXP_T" ]; then
		umount /data 2>/dev/null; umount /sdcard 2>/dev/null
		if mount 2>/dev/null | grep -q sda32; then
			abort "sda32 (userdata) смонтирован — закрой доступ к данным в рекавери и повтори установку"
		fi
		ui_print "раздела darwin в таблице нет — применяю разметку GPT (33 записи)..."
		unzip -p "$ZIPFILE" gpt-head-new.bin | dd of=/dev/block/sda bs=4096 count=6 2>/dev/null || abort "запись GPT не удалась"
		unzip -p "$ZIPFILE" gpt-tail-new.bin | dd of=/dev/block/sda bs=4096 seek=15304699 count=5 2>/dev/null || abort "запись хвоста GPT не удалась"
		sync
		GPT_CHANGED=1
		command -v blockdev >/dev/null 2>&1 && blockdev --rereadpt /dev/block/sda 2>/dev/null
		sleep 1
		if [ ! -b /dev/block/bootdevice/by-name/darwin ]; then
			abort "разметка GPT применена. Теперь: Reboot -> Recovery и запусти этот же zip ещё раз (Install -> HackiOS-davinci-install.zip)"
		fi
		ui_print "разметка применена, раздел darwin виден — продолжаю установку"
	elif [ "$CUR_H" = "$NEW_H" ] && [ "$CUR_T" = "$NEW_T" ]; then
		ui_print "разметка GPT уже 33-записная — пропускаю"
	else
		abort "текущая GPT не стоковая и не наша 33-записная (хеши не сошлись) — ничего не записываю; сначала приведи таблицу по docs/BUILD-27.md шаг 6"
	fi
fi
BYNAME=/dev/block/bootdevice/by-name
SLOT=$(getprop ro.boot.slot_suffix)
BOOTPART="boot$SLOT"
[ -b "$BYNAME/$BOOTPART" ] || BOOTPART=boot
[ -b "$BYNAME/$BOOTPART" ] || abort "нет раздела boot в $BYNAME"
DARWIN="$BYNAME/darwin"
[ -b "$DARWIN" ] || abort "нет раздела darwin — сначала создай его по docs/BUILD-27.md (шаг 6) или поставь iOS через install.sh с ПК"
if dd if="$BYNAME/$BOOTPART" of=/sdcard/hackios-boot-before.img bs=4M 2>/dev/null; then
	ui_print "старый boot сохранён: /sdcard/hackios-boot-before.img"
else
	ui_print "ВНИМАНИЕ: не смог сохранить старый boot в /sdcard"
fi
entry_size() { unzip -l "$ZIPFILE" "$1" 2>/dev/null | awk -v n="$1" '$NF==n {print $1; exit}'; }
verify_dev() {
	# $1 раздел, $2 имя файла в zip, $3 размер
	A=$(head -c "$3" "$1" 2>/dev/null | sha256sum | cut -d' ' -f1)
	[ "$A" = "$(expect_hash "$2")" ] || abort "верификация $1 после записи не сошлась ($2)"
	ui_print "верификация $2 на устройстве: ok"
}
ui_print "прошиваю boot ($BOOTPART)..."
unzip -p "$ZIPFILE" boot.img | dd of="$BYNAME/$BOOTPART" bs=4M 2>/dev/null || abort "запись boot не удалась"
sync
verify_dev "$BYNAME/$BOOTPART" boot.img "$(entry_size boot.img)"
if [ -n "$SYS_SRC" ]; then BSIZE=$(stat -c %s "$SYS_SRC" 2>/dev/null); else BSIZE=$(entry_size system.apfs); fi
case "$BSIZE" in ''|*[!0-9]*) abort "не могу узнать размер system.apfs в zip";; esac
HAVE=$(blockdev --getsize64 "$DARWIN" 2>/dev/null)
case "$HAVE" in
''|*[!0-9]*) ui_print "ВНИМАНИЕ: размер раздела darwin не узнать, пишу без предварительной проверки" ;;
*) [ "$HAVE" -ge "$BSIZE" ] || abort "раздел darwin ($HAVE байт) меньше system.apfs ($BSIZE байт)" ;;
esac
ui_print "пишу system.apfs в darwin — это несколько минут, не трогай телефон..."
if [ -n "$SYS_SRC" ]; then
	dd if="$SYS_SRC" of="$DARWIN" bs=4M 2>/dev/null || abort "запись system.apfs не удалась"
else
	unzip -p "$ZIPFILE" system.apfs | dd of="$DARWIN" bs=4M 2>/dev/null || abort "запись system.apfs не удалась"
fi
sync
verify_dev "$DARWIN" system.apfs "$BSIZE"
[ "$GPT_CHANGED" = "1" ] && ui_print "Разметка GPT применена только что: userdata ужата — перед загрузкой Android нужен Wipe -> Format Data."
ui_print "Готово. Reboot System — телефон сам загрузит iOS (persistent boot)."
EOS1
}

# ---------------------------------------------------------------- update-binary: откат
write_restore_binary() {
	cat > "$1" <<'EOS2'
#!/sbin/sh
# HackiOS davinci — откат на стоковый Android boot из TWRP. Генерируется scripts/make-flashable.sh.
OUTFD=${2:-1}
ui_print() { echo "ui_print $1" > /proc/self/fd/$OUTFD; echo "$1"; }
abort() { ui_print "ОШИБКА: $1"; exit 1; }
ZIPFILE=$3
[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "не нашёл zip ($ZIPFILE) — ставь через Install в TWRP"
command -v unzip >/dev/null 2>&1 || abort "в рекавери нет unzip"
DEV=$(getprop ro.product.device); [ -n "$DEV" ] || DEV=$(getprop ro.build.product)
if [ "$DEV" != "davinci" ]; then
	for mp in /proc/device-tree/model /sys/firmware/devicetree/base/model; do
		grep -qi "davinci" "$mp" 2>/dev/null && DEV=davinci
	done
fi
[ "$DEV" = "davinci" ] || abort "zip для Xiaomi Mi 9T (davinci), а устройство: ${DEV:-неизвестно}"
WORKDIR=/tmp/hackios-restore
rm -rf "$WORKDIR"; mkdir -p "$WORKDIR" || abort "не создать $WORKDIR"
cd "$WORKDIR" || abort "cd $WORKDIR"
unzip -o "$ZIPFILE" sha256sums.txt >/dev/null 2>&1 || abort "в zip нет sha256sums.txt"
H=$(unzip -p "$ZIPFILE" boot.img 2>/dev/null | sha256sum | cut -d' ' -f1)
E=$(awk '$2=="boot.img" {print $1}' sha256sums.txt)
[ -n "$E" ] && [ "$H" = "$E" ] || abort "хеш boot.img в zip не сходится — повреждён или не читается целиком (проверь копию zip на носителе)"
GPT_CHANGED=0
if unzip -l "$ZIPFILE" 2>/dev/null | grep -q "gpt-head.bin"; then
	for f in gpt-head.bin gpt-tail.bin expect-new-head.bin expect-new-tail.bin; do
		H=$(unzip -p "$ZIPFILE" "$f" 2>/dev/null | sha256sum | cut -d' ' -f1)
		E=$(awk -v n="$f" '$2==n {print $1}' sha256sums.txt)
		[ -n "$E" ] && [ "$H" = "$E" ] || abort "хеш $f в zip не сходится — повреждён или не читается целиком (проверь копию zip на носителе)"
	done
	unzip -o "$ZIPFILE" expect-new-head.bin expect-new-tail.bin >/dev/null 2>&1 || abort "не распаковались эталонные файлы GPT из zip"
	[ -s expect-new-head.bin ] && [ -s expect-new-tail.bin ] || abort "в zip нет эталонных файлов GPT"
	dd if=/dev/block/sda of=cur-head.bin bs=4096 count=6 2>/dev/null || abort "не читается /dev/block/sda"
	dd if=/dev/block/sda of=cur-tail.bin bs=4096 skip=15304699 count=5 2>/dev/null || abort "не читается хвост GPT"
	CUR_H=$(sha256sum cur-head.bin | cut -d' ' -f1); EXP_H=$(sha256sum expect-new-head.bin | cut -d' ' -f1)
	CUR_T=$(sha256sum cur-tail.bin | cut -d' ' -f1); EXP_T=$(sha256sum expect-new-tail.bin | cut -d' ' -f1)
	STOCK_H=$(awk '$2=="gpt-head.bin" {print $1}' sha256sums.txt); STOCK_T=$(awk '$2=="gpt-tail.bin" {print $1}' sha256sums.txt)
	if [ "$CUR_H" = "$EXP_H" ] && [ "$CUR_T" = "$EXP_T" ]; then
		umount /data 2>/dev/null; umount /sdcard 2>/dev/null
		if mount 2>/dev/null | grep -q sda32; then
			abort "sda32 (userdata) смонтирован — закрой доступ к данным в рекавери и повтори"
		fi
		ui_print "возвращаю стоковую GPT (32 записи)..."
		unzip -p "$ZIPFILE" gpt-head.bin | dd of=/dev/block/sda bs=4096 count=6 2>/dev/null || abort "запись GPT не удалась"
		unzip -p "$ZIPFILE" gpt-tail.bin | dd of=/dev/block/sda bs=4096 seek=15304699 count=5 2>/dev/null || abort "запись хвоста GPT не удалась"
		sync
		GPT_CHANGED=1
	elif [ "$CUR_H" = "$STOCK_H" ] && [ "$CUR_T" = "$STOCK_T" ]; then
		ui_print "GPT уже стоковая — пропускаю"
	else
		abort "текущая GPT не стоковая и не наша 33-записная (хеши не сошлись) — ничего не записываю"
	fi
fi
BYNAME=/dev/block/bootdevice/by-name
SLOT=$(getprop ro.boot.slot_suffix)
BOOTPART="boot$SLOT"
[ -b "$BYNAME/$BOOTPART" ] || BOOTPART=boot
[ -b "$BYNAME/$BOOTPART" ] || abort "нет раздела boot в $BYNAME"
if dd if="$BYNAME/$BOOTPART" of=/sdcard/hackios-boot-before-restore.img bs=4M 2>/dev/null; then
	ui_print "текущий boot сохранён: /sdcard/hackios-boot-before-restore.img"
else
	ui_print "ВНИМАНИЕ: не смог сохранить текущий boot в /sdcard"
fi
ui_print "возвращаю стоковый boot ($BOOTPART)..."
unzip -p "$ZIPFILE" boot.img | dd of="$BYNAME/$BOOTPART" bs=4M 2>/dev/null || abort "запись boot не удалась"
sync
BSIZE=$(unzip -l "$ZIPFILE" boot.img 2>/dev/null | awk '$NF=="boot.img" {print $1; exit}')
A=$(head -c "$BSIZE" "$BYNAME/$BOOTPART" 2>/dev/null | sha256sum | cut -d' ' -f1)
[ "$A" = "$E" ] || abort "верификация boot после записи не сошлась"
[ "$GPT_CHANGED" = "1" ] && ui_print "GPT возвращена к стоковой. Дальше: Reboot -> Recovery -> Wipe -> Format Data (userdata снова во весь размер; данные — Restore из бэкапа)."
[ "$GPT_CHANGED" = "1" ] || ui_print "Разметка GPT уже была стоковой — не трогалась."
ui_print "Готово. Reboot System — загрузится Android. Содержимое darwin не затирается (полный откат: docs/RESTORE.md)."
EOS2
}

# ---------------------------------------------------------------- update-binary: разметка GPT
write_partition_binary() {
	cat > "$1" <<'EOS3'
#!/sbin/sh
# HackiOS davinci — разметка GPT из TWRP: 33 записи, раздел darwin, ужатый userdata.
# Генерируется scripts/make-flashable.sh. Текущая GPT сверяется с эталонной по хешам:
# если она не стоковая — отказ без записей.
OUTFD=${2:-1}
ui_print() { echo "ui_print $1" > /proc/self/fd/$OUTFD; echo "$1"; }
abort() { ui_print "ОШИБКА: $1"; exit 1; }
ZIPFILE=$3
[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "не нашёл zip ($ZIPFILE) — ставь через Install в TWRP"
command -v unzip >/dev/null 2>&1 || abort "в рекавери нет unzip"
DEV=$(getprop ro.product.device); [ -n "$DEV" ] || DEV=$(getprop ro.build.product)
if [ "$DEV" != "davinci" ]; then
	for mp in /proc/device-tree/model /sys/firmware/devicetree/base/model; do
		grep -qi "davinci" "$mp" 2>/dev/null && DEV=davinci
	done
fi
[ "$DEV" = "davinci" ] || abort "zip для Xiaomi Mi 9T (davinci), а устройство: ${DEV:-неизвестно}"
WORKDIR=/tmp/hackios-gpt
rm -rf "$WORKDIR"; mkdir -p "$WORKDIR" || abort "не создать $WORKDIR"
cd "$WORKDIR" || abort "cd $WORKDIR"
unzip -o "$ZIPFILE" sha256sums.txt expect-stock-head.bin expect-stock-tail.bin gpt-head-new.bin gpt-tail-new.bin >/dev/null 2>&1 || abort "в zip нет нужных файлов GPT"
sha256sum -c sha256sums.txt >/dev/null 2>&1 || abort "файлы GPT в zip битые (хеш не сошёлся)"
dd if=/dev/block/sda of=cur-head.bin bs=4096 count=6 2>/dev/null || abort "не читается /dev/block/sda"
dd if=/dev/block/sda of=cur-tail.bin bs=4096 skip=15304699 count=5 2>/dev/null || abort "не читается хвост GPT"
CUR_H=$(sha256sum cur-head.bin | cut -d' ' -f1); EXP_H=$(sha256sum expect-stock-head.bin | cut -d' ' -f1)
CUR_T=$(sha256sum cur-tail.bin | cut -d' ' -f1); EXP_T=$(sha256sum expect-stock-tail.bin | cut -d' ' -f1)
[ "$CUR_H" = "$EXP_H" ] && [ "$CUR_T" = "$EXP_T" ] || abort "текущая GPT не стоковая — разметка уже применена или таблица изменена вручную; ничего не записано"
umount /data 2>/dev/null; umount /sdcard 2>/dev/null
if mount 2>/dev/null | grep -q sda32; then
	abort "раздел sda32 (userdata) смонтирован — закрой доступ к данным в рекавери и повтори"
fi
ui_print "записываю GPT: 33 записи, darwin добавлен, userdata ужат до LBA 9013247..."
dd if=gpt-head-new.bin of=/dev/block/sda bs=4096 count=6 2>/dev/null || abort "запись начала GPT не удалась"
dd if=gpt-tail-new.bin of=/dev/block/sda bs=4096 seek=15304699 count=5 2>/dev/null || abort "запись хвоста GPT не удалась"
sync
ui_print "Готово. ВАЖНО: Reboot -> Recovery (не System!), проверить sda33, затем Wipe -> Format Data и Restore только Data."
EOS3
}

write_restoregpt_binary() {
	cat > "$1" <<'EOS4'
#!/sbin/sh
# HackiOS davinci — откат GPT к стоковой (32 записи, без darwin) из TWRP.
# Генерируется scripts/make-flashable.sh. Текущая GPT сверяется с эталонной по хешам:
# если она не та, что ставит Partition-zip, — отказ без записей.
OUTFD=${2:-1}
ui_print() { echo "ui_print $1" > /proc/self/fd/$OUTFD; echo "$1"; }
abort() { ui_print "ОШИБКА: $1"; exit 1; }
ZIPFILE=$3
[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "не нашёл zip ($ZIPFILE) — ставь через Install в TWRP"
command -v unzip >/dev/null 2>&1 || abort "в рекавери нет unzip"
DEV=$(getprop ro.product.device); [ -n "$DEV" ] || DEV=$(getprop ro.build.product)
if [ "$DEV" != "davinci" ]; then
	for mp in /proc/device-tree/model /sys/firmware/devicetree/base/model; do
		grep -qi "davinci" "$mp" 2>/dev/null && DEV=davinci
	done
fi
[ "$DEV" = "davinci" ] || abort "zip для Xiaomi Mi 9T (davinci), а устройство: ${DEV:-неизвестно}"
WORKDIR=/tmp/hackios-gpt-restore
rm -rf "$WORKDIR"; mkdir -p "$WORKDIR" || abort "не создать $WORKDIR"
cd "$WORKDIR" || abort "cd $WORKDIR"
unzip -o "$ZIPFILE" sha256sums.txt expect-new-head.bin expect-new-tail.bin gpt-head.bin gpt-tail.bin >/dev/null 2>&1 || abort "в zip нет нужных файлов GPT"
sha256sum -c sha256sums.txt >/dev/null 2>&1 || abort "файлы GPT в zip битые (хеш не сошёлся)"
dd if=/dev/block/sda of=cur-head.bin bs=4096 count=6 2>/dev/null || abort "не читается /dev/block/sda"
dd if=/dev/block/sda of=cur-tail.bin bs=4096 skip=15304699 count=5 2>/dev/null || abort "не читается хвост GPT"
CUR_H=$(sha256sum cur-head.bin | cut -d' ' -f1); EXP_H=$(sha256sum expect-new-head.bin | cut -d' ' -f1)
CUR_T=$(sha256sum cur-tail.bin | cut -d' ' -f1); EXP_T=$(sha256sum expect-new-tail.bin | cut -d' ' -f1)
[ "$CUR_H" = "$EXP_H" ] && [ "$CUR_T" = "$EXP_T" ] || abort "текущая GPT не та, что ставит Partition-zip, — уже стоковая или изменена вручную; ничего не записано"
umount /data 2>/dev/null; umount /sdcard 2>/dev/null
if mount 2>/dev/null | grep -q sda32; then
	abort "раздел sda32 (userdata) смонтирован — закрой доступ к данным в рекавери и повтори"
fi
umount /dev/block/sda33 2>/dev/null
ui_print "возвращаю стоковую GPT: 32 записи, без darwin, userdata во весь диск..."
dd if=gpt-head.bin of=/dev/block/sda bs=4096 count=6 2>/dev/null || abort "запись начала GPT не удалась"
dd if=gpt-tail.bin of=/dev/block/sda bs=4096 seek=15304699 count=5 2>/dev/null || abort "запись хвоста GPT не удалась"
sync
ui_print "Готово. Reboot -> Recovery, затем Wipe -> Format Data (userdata снова во весь размер; данные — из бэкапа Restore)."
EOS4
}

# Генератор новой GPT из стоковых дампов (та же логика, что шаг 6.3 в docs/BUILD-27.md):
# проверяет стоковость, ужимает userdata до 9013247, добавляет запись 33 darwin, CRC.
gen_gpt_new() {
	python3 - "$1" "$2" "$3" "$4" <<'PYEOF'
import struct, uuid, binascii, sys
BS=4096; LAST=15304703; NENT=33
h=open(sys.argv[1],'rb').read(); t=open(sys.argv[2],'rb').read()
assert len(h)==6*BS and len(t)==5*BS, 'дампы GPT не того размера (head 6 блоков, tail 5)'
hdr=bytearray(h[BS:2*BS]); assert hdr[:8]==b'EFI PART', 'нет EFI PART в head'
hs=struct.unpack_from('<I',hdr,12)[0]
my,alt=struct.unpack_from('<QQ',hdr,24)
fu,lu=struct.unpack_from('<QQ',hdr,40)
elba,nent,esz=struct.unpack_from('<QII',hdr,72)
print('primary: MyLBA',my,'Alt',alt,'FirstUsable',fu,'LastUsable',lu,'entriesLBA',elba,'num',nent,'size',esz)
assert (my,alt,elba,nent,esz,fu)==(1,LAST,2,32,128,6), 'head не стоковая GPT davinci на 32 записи'
assert h[3*BS:6*BS]==bytes(3*BS), 'LBA3-5 NOT EMPTY - abort'
bh_off=None
for i in range(5):
    if t[i*BS:i*BS+8]==b'EFI PART': bh_off=i*BS
assert bh_off is not None, 'нет backup header в tail'
bh=bytearray(t[bh_off:bh_off+BS])
b_my,b_alt=struct.unpack_from('<QQ',bh,24)
b_ents=struct.unpack_from('<Q',bh,72)[0]
print('backup: MyLBA',b_my,'Alt',b_alt,'entriesLBA',b_ents,'num/size',struct.unpack_from('<II',bh,80))
assert (b_my,b_alt)==(LAST,1), 'backup header не на месте'
old_ent_blk=b_ents-15304699
assert t[old_ent_blk*BS:(old_ent_blk+1)*BS]==h[2*BS:3*BS], 'backup!=primary entries'
for i in range(5):
    if i not in (old_ent_blk, bh_off//BS):
        assert t[i*BS:(i+1)*BS]==bytes(BS), f'tail block {i} not empty'
def name(e): return e[56:128].decode('utf-16-le','ignore').rstrip('\0')
ents=[bytearray(h[2*BS+i*128:2*BS+(i+1)*128]) for i in range(nent)]
assert name(ents[30])=='cust' and name(ents[31])=='userdata', 'записи 31/32 не cust/userdata'
assert struct.unpack_from('<QQ',ents[30],32)==(1524224,1786367), 'cust не на своём месте'
assert struct.unpack_from('<Q',ents[31],32)[0]==1786368, 'userdata не на своём месте'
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
open(sys.argv[3],'wb').write(h[0:BS]+bytes(nh)+arr)
open(sys.argv[4],'wb').write(arr+bytes(nbh))
for i in (30,31,32):
    f,l=struct.unpack_from('<QQ',ents[i],32)
    print(i+1, name(ents[i]), f, l, f'{((l-f+1)*4096)/1073741824:.2f} GiB')
print('GPT-NEW-OK')
PYEOF
}

# ---------------------------------------------------------------- сборка zip'ов
pack_zip() {
	# $1 staging-каталог с META-INF (и README), $2 выходной zip, $3... пары "исходник:имяВzip"
	local stage=$1 out=$2; shift 2
	PACK_COMPRESS="$COMPRESS" python3 - "$stage" "$out" "$@" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1], sys.argv[2]
ct = zipfile.ZIP_DEFLATED if os.environ.get('PACK_COMPRESS') == '1' else zipfile.ZIP_STORED
with zipfile.ZipFile(out, 'w') as z:
    for root, dirs, files in os.walk(stage):
        for name in files:
            p = os.path.join(root, name)
            z.write(p, os.path.relpath(p, stage), compress_type=zipfile.ZIP_DEFLATED)
    for pair in sys.argv[3:]:
        src, arc = pair.rsplit(':', 1)
        z.write(src, arc, compress_type=ct)
PY
}

make_stage() {
	# $1 имя подкаталога стадии
	local st="$STAGE/$1"
	mkdir -p "$st/META-INF/com/google/android"
	printf 'ui_print("HackiOS davinci");\n' > "$st/META-INF/com/google/android/updater-script"
	echo "$st"
}

if [ "$HAVE_GPT" = "1" ]; then
	mkdir -p "$GPTGEN"
	gen_gpt_new "$GPT_HEAD" "$GPT_TAIL" "$GPTGEN/gpt-head-new.bin" "$GPTGEN/gpt-tail-new.bin" || die "генерация новой GPT из дампов не прошла — дампы не стоковые? Пересними по шагу 6.1-6.2 гайда"
fi

say "упаковываю install-zip"
ST=$(make_stage install)
write_install_binary "$ST/META-INF/com/google/android/update-binary"
chmod +x "$ST/META-INF/com/google/android/update-binary"
{
	printf '%s  %s\n' "$(fhash "$BOOT_IMG")" "boot.img"
	printf '%s  %s\n' "$(fhash "$SYSTEM_IMG")" "system.apfs"
	if [ "$HAVE_GPT" = "1" ]; then
		printf '%s  %s\n' "$(fhash "$GPTGEN/gpt-head-new.bin")" "gpt-head-new.bin"
		printf '%s  %s\n' "$(fhash "$GPTGEN/gpt-tail-new.bin")" "gpt-tail-new.bin"
		printf '%s  %s\n' "$(fhash "$GPT_HEAD")" "expect-stock-head.bin"
		printf '%s  %s\n' "$(fhash "$GPT_TAIL")" "expect-stock-tail.bin"
	fi
} > "$ST/sha256sums.txt"
cat > "$ST/README.txt" <<'EOF'
HackiOS (iOS 27 / Darwin 27) для Xiaomi Mi 9T / Redmi K20 (davinci)
Установка: TWRP/OrangeFox -> Install -> этот zip -> swipe. Дальше Reboot System.
Установщик проверит модель (только davinci), сверит sha256 образов, сохранит текущий
boot в /sdcard/hackios-boot-before.img, прошьёт boot и запишет system.apfs в раздел darwin.
Образ системы лежит ОТДЕЛЬНЫМ файлом system.apfs рядом с zip — держать их в одном каталоге.
Раздел darwin: если в zip вшита разметка GPT и таблица стоковая, установщик применит её сам
(может попросить ребут рекавери и повторный запуск этого zip); без разметки нужен готовый
раздел darwin (docs/BUILD-27.md, шаг 6).
Откат на Android: HackiOS-davinci-Restore-Android.zip (стоковый boot) + docs/RESTORE.md.
EOF
rm -f "$INSTALL_ZIP"
if [ "$HAVE_GPT" = "1" ]; then
	pack_zip "$ST" "$INSTALL_ZIP" "$BOOT_IMG:boot.img" "$GPTGEN/gpt-head-new.bin:gpt-head-new.bin" "$GPTGEN/gpt-tail-new.bin:gpt-tail-new.bin" "$GPT_HEAD:expect-stock-head.bin" "$GPT_TAIL:expect-stock-tail.bin"
else
	pack_zip "$ST" "$INSTALL_ZIP" "$BOOT_IMG:boot.img"
fi
echo "install-zip: $INSTALL_ZIP ($(fsize "$INSTALL_ZIP") байт, sha256 $(fhash "$INSTALL_ZIP"))"
# образ системы — отдельным файлом рядом с zip (busybox-unzip в рекавери не тянет ZIP64 >4 ГБ)
[ "$SYSTEM_IMG" = "$OUT_DIR/system.apfs" ] || cp "$SYSTEM_IMG" "$OUT_DIR/system.apfs" || die "не скопировался system.apfs рядом с zip"
echo "system (файл рядом с zip): $OUT_DIR/system.apfs ($(fsize "$OUT_DIR/system.apfs") байт, sha256 $(fhash "$OUT_DIR/system.apfs"))"

if [ "$NO_RESTORE" != "1" ] && [ -n "$STOCK_BOOT" ]; then
	say "упаковываю restore-zip (стоковый boot: $STOCK_BOOT)"
	ST=$(make_stage restore)
	write_restore_binary "$ST/META-INF/com/google/android/update-binary"
	chmod +x "$ST/META-INF/com/google/android/update-binary"
	printf '%s  %s\n' "$(fhash "$STOCK_BOOT")" "boot.img" > "$ST/sha256sums.txt"
	if [ "$HAVE_GPT" = "1" ]; then
		printf '%s  %s\n' "$(fhash "$GPT_HEAD")" "gpt-head.bin" >> "$ST/sha256sums.txt"
		printf '%s  %s\n' "$(fhash "$GPT_TAIL")" "gpt-tail.bin" >> "$ST/sha256sums.txt"
		printf '%s  %s\n' "$(fhash "$GPTGEN/gpt-head-new.bin")" "expect-new-head.bin" >> "$ST/sha256sums.txt"
		printf '%s  %s\n' "$(fhash "$GPTGEN/gpt-tail-new.bin")" "expect-new-tail.bin" >> "$ST/sha256sums.txt"
	fi
	cat > "$ST/README.txt" <<'EOF'
HackiOS davinci — откат на Android: прошивает стоковый boot.img обратно.
Если в zip вшита разметка GPT и таблица сейчас 33-записная — вернёт стоковую
(32 записи) сам; содержимое darwin при этом не затирается. После возврата GPT:
Reboot -> Recovery -> Wipe -> Format Data (userdata снова во весь размер).
Полный откат с удалением данных darwin — docs/RESTORE.md.
EOF
	rm -f "$RESTORE_ZIP"
	if [ "$HAVE_GPT" = "1" ]; then
		pack_zip "$ST" "$RESTORE_ZIP" "$STOCK_BOOT:boot.img" "$GPT_HEAD:gpt-head.bin" "$GPT_TAIL:gpt-tail.bin" "$GPTGEN/gpt-head-new.bin:expect-new-head.bin" "$GPTGEN/gpt-tail-new.bin:expect-new-tail.bin"
	else
		pack_zip "$ST" "$RESTORE_ZIP" "$STOCK_BOOT:boot.img"
	fi
	echo "restore-zip: $RESTORE_ZIP ($(fsize "$RESTORE_ZIP") байт, sha256 $(fhash "$RESTORE_ZIP"))"
fi

if [ "$WITH_GPT" = "1" ]; then
	say "собираю отдельные zip'ы разметки GPT (стоковый head: $GPT_HEAD; файлы уже сгенерированы)"

	say "упаковываю partition-zip (33 записи, раздел darwin)"
	ST=$(make_stage partition)
	write_partition_binary "$ST/META-INF/com/google/android/update-binary"
	chmod +x "$ST/META-INF/com/google/android/update-binary"
	cp "$GPTGEN/gpt-head-new.bin" "$ST/gpt-head-new.bin"
	cp "$GPTGEN/gpt-tail-new.bin" "$ST/gpt-tail-new.bin"
	cp "$GPT_HEAD" "$ST/expect-stock-head.bin"
	cp "$GPT_TAIL" "$ST/expect-stock-tail.bin"
	{
		printf '%s  %s\n' "$(fhash "$ST/gpt-head-new.bin")" "gpt-head-new.bin"
		printf '%s  %s\n' "$(fhash "$ST/gpt-tail-new.bin")" "gpt-tail-new.bin"
		printf '%s  %s\n' "$(fhash "$ST/expect-stock-head.bin")" "expect-stock-head.bin"
		printf '%s  %s\n' "$(fhash "$ST/expect-stock-tail.bin")" "expect-stock-tail.bin"
	} > "$ST/sha256sums.txt"
	cat > "$ST/README.txt" <<'EOF2'
HackiOS davinci — разметка GPT из рекавери (без ПК): 33 записи, раздел darwin
(9013248-15304698), userdata ужата до LBA 9013247. Установщик сначала сверит
текущую GPT с эталонной стоковой по хешам и откажется, если она уже изменена.
Порядок после Install: Reboot -> Recovery (не System!), проверить sda33
(50331608 секторов), затем Wipe -> Format Data и Restore только Data.
Подробно: docs/BUILD-27.md, шаг 6.
EOF2
	rm -f "$PARTITION_ZIP"
	pack_zip "$ST" "$PARTITION_ZIP"
	echo "partition-zip: $PARTITION_ZIP ($(fsize "$PARTITION_ZIP") байт, sha256 $(fhash "$PARTITION_ZIP"))"

	say "упаковываю restore-gpt-zip (стоковая GPT, 32 записи)"
	ST=$(make_stage restoregpt)
	write_restoregpt_binary "$ST/META-INF/com/google/android/update-binary"
	chmod +x "$ST/META-INF/com/google/android/update-binary"
	cp "$GPT_HEAD" "$ST/gpt-head.bin"
	cp "$GPT_TAIL" "$ST/gpt-tail.bin"
	cp "$GPTGEN/gpt-head-new.bin" "$ST/expect-new-head.bin"
	cp "$GPTGEN/gpt-tail-new.bin" "$ST/expect-new-tail.bin"
	{
		printf '%s  %s\n' "$(fhash "$ST/gpt-head.bin")" "gpt-head.bin"
		printf '%s  %s\n' "$(fhash "$ST/gpt-tail.bin")" "gpt-tail.bin"
		printf '%s  %s\n' "$(fhash "$ST/expect-new-head.bin")" "expect-new-head.bin"
		printf '%s  %s\n' "$(fhash "$ST/expect-new-tail.bin")" "expect-new-tail.bin"
	} > "$ST/sha256sums.txt"
	cat > "$ST/README.txt" <<'EOF3'
HackiOS davinci — откат GPT к стоковой (32 записи, без darwin) из рекавери.
Установщик сверит текущую GPT с эталоном от Partition-zip и откажется, если
она другая. После Install: Reboot -> Recovery, затем Wipe -> Format Data
(userdata снова во весь размер; данные — Restore из бэкапа, если нужен).
Раздел darwin при этом не затирается как данные — просто уходит из таблицы;
полный откат с удалением GPT-записей и данных: docs/RESTORE.md.
EOF3
	rm -f "$RESTOREGPT_ZIP"
	pack_zip "$ST" "$RESTOREGPT_ZIP"
	echo "restoregpt-zip: $RESTOREGPT_ZIP ($(fsize "$RESTOREGPT_ZIP") байт, sha256 $(fhash "$RESTOREGPT_ZIP"))"
fi

cat <<EOF

========================================================================
 ГОТОВО. Дальше:
 1) Перекинь zip'ы на телефон (internal storage или флешку в TWRP):
      $INSTALL_ZIP
      $OUT_DIR/system.apfs (образ системы отдельным файлом — держать рядом с zip!)
$( [ "$HAVE_GPT" = "1" ] && echo "      (внутри также разметка GPT: применится автоматически при стоковой таблице)" )
$( [ "$NO_RESTORE" = "1" ] || [ -z "$STOCK_BOOT" ] || echo "      $RESTORE_ZIP" )
$( [ "$WITH_GPT" = "1" ] && echo "      $PARTITION_ZIP
      $RESTOREGPT_ZIP (разметка GPT из TWRP, без ПК)" )
 2) TWRP/OrangeFox -> Install -> HackiOS-davinci-install.zip -> swipe.
 3) Reboot System: телефон сам загрузит iOS (в boot прошит persistent-образ).
 Откат: тот же Install с Restore-zip'ом (стоковый boot), дальше обычный Android.
 Подробно: docs/BUILD-27.md, «Установка одним zip из TWRP».
========================================================================
EOF
