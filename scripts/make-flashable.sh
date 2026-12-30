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
#   ./scripts/make-flashable.sh --compress         сжимать payload'ы DEFLATED: zip намного
#                                                  меньше (для раздачи файлом), TWRP читает потоком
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
for a in "$@"; do
	case "$a" in
	--dry-run) DRY_RUN=1 ;;
	--no-restore) NO_RESTORE=1 ;;
	--compress) COMPRESS=1 ;;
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
echo "выход:  $INSTALL_ZIP"
[ "$NO_RESTORE" = "1" ] || echo "        $RESTORE_ZIP"

if [ "$DRY_RUN" = "1" ]; then
	echo "[dry-run] написать update-binary/updater-script/README/sha256sums и упаковать zip'ы (payload хранится без сжатия)"
	exit 0
fi

command -v python3 >/dev/null || die "нужен python3 для упаковки zip (есть в зависимостях install.sh)"
mkdir -p "$OUT_DIR"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

# ---------------------------------------------------------------- update-binary: установка
write_install_binary() {
	cat > "$1" <<'EOS1'
#!/sbin/sh
# HackiOS davinci — установка из TWRP/OrangeFox. Генерируется scripts/make-flashable.sh.
OUTFD=${2:-1}
ui_print() { echo "ui_print $1" >&$OUTFD; echo "$1"; }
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
	[ "$H" = "$(expect_hash "$1")" ] || abort "хеш $1 в zip не сходится со списком — zip битый, перекачай"
}
entry_hash boot.img
entry_hash system.apfs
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
BSIZE=$(entry_size system.apfs)
case "$BSIZE" in ''|*[!0-9]*) abort "не могу узнать размер system.apfs в zip";; esac
HAVE=$(blockdev --getsize64 "$DARWIN" 2>/dev/null)
case "$HAVE" in
''|*[!0-9]*) ui_print "ВНИМАНИЕ: размер раздела darwin не узнать, пишу без предварительной проверки" ;;
*) [ "$HAVE" -ge "$BSIZE" ] || abort "раздел darwin ($HAVE байт) меньше system.apfs ($BSIZE байт)" ;;
esac
ui_print "пишу system.apfs в darwin — это несколько минут, не трогай телефон..."
unzip -p "$ZIPFILE" system.apfs | dd of="$DARWIN" bs=4M 2>/dev/null || abort "запись system.apfs не удалась"
sync
verify_dev "$DARWIN" system.apfs "$BSIZE"
ui_print "Готово. Reboot System — телефон сам загрузит iOS (persistent boot)."
EOS1
}

# ---------------------------------------------------------------- update-binary: откат
write_restore_binary() {
	cat > "$1" <<'EOS2'
#!/sbin/sh
# HackiOS davinci — откат на стоковый Android boot из TWRP. Генерируется scripts/make-flashable.sh.
OUTFD=${2:-1}
ui_print() { echo "ui_print $1" >&$OUTFD; echo "$1"; }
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
[ -n "$E" ] && [ "$H" = "$E" ] || abort "хеш boot.img в zip не сходится — zip битый, перекачай"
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
ui_print "Готово. Reboot System — загрузится Android."
ui_print "Раздел darwin и разметка GPT этим zip не трогаются (см. docs/RESTORE.md, если нужен полный откат)."
EOS2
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

say "упаковываю install-zip"
ST=$(make_stage install)
write_install_binary "$ST/META-INF/com/google/android/update-binary"
chmod +x "$ST/META-INF/com/google/android/update-binary"
{
	printf '%s  %s\n' "$(fhash "$BOOT_IMG")" "boot.img"
	printf '%s  %s\n' "$(fhash "$SYSTEM_IMG")" "system.apfs"
} > "$ST/sha256sums.txt"
cat > "$ST/README.txt" <<'EOF'
HackiOS (iOS 27 / Darwin 27) для Xiaomi Mi 9T / Redmi K20 (davinci)
Установка: TWRP/OrangeFox -> Install -> этот zip -> swipe. Дальше Reboot System.
Установщик проверит модель (только davinci), сверит sha256 образов, сохранит текущий
boot в /sdcard/hackios-boot-before.img, прошьёт boot и запишет system.apfs в раздел darwin.
Требуется готовый раздел darwin (docs/BUILD-27.md, шаг 6) — без него установка остановится.
Откат на Android: HackiOS-davinci-Restore-Android.zip (стоковый boot) + docs/RESTORE.md.
EOF
rm -f "$INSTALL_ZIP"
pack_zip "$ST" "$INSTALL_ZIP" "$BOOT_IMG:boot.img" "$SYSTEM_IMG:system.apfs"
echo "install-zip: $INSTALL_ZIP ($(fsize "$INSTALL_ZIP") байт, sha256 $(fhash "$INSTALL_ZIP"))"

if [ "$NO_RESTORE" != "1" ] && [ -n "$STOCK_BOOT" ]; then
	say "упаковываю restore-zip (стоковый boot: $STOCK_BOOT)"
	ST=$(make_stage restore)
	write_restore_binary "$ST/META-INF/com/google/android/update-binary"
	chmod +x "$ST/META-INF/com/google/android/update-binary"
	printf '%s  %s\n' "$(fhash "$STOCK_BOOT")" "boot.img" > "$ST/sha256sums.txt"
	cat > "$ST/README.txt" <<'EOF'
HackiOS davinci — откат на Android: прошивает стоковый boot.img обратно.
Раздел darwin и разметка GPT не трогаются; userdata в формате Android остаётся как была
(Format Data не нужен). Полный откат, включая GPT, — docs/RESTORE.md.
EOF
	rm -f "$RESTORE_ZIP"
	pack_zip "$ST" "$RESTORE_ZIP" "$STOCK_BOOT:boot.img"
	echo "restore-zip: $RESTORE_ZIP ($(fsize "$RESTORE_ZIP") байт, sha256 $(fhash "$RESTORE_ZIP"))"
fi

cat <<EOF

========================================================================
 ГОТОВО. Дальше:
 1) Перекинь zip'ы на телефон (internal storage или флешку в TWRP):
      $INSTALL_ZIP
$( [ "$NO_RESTORE" = "1" ] || [ -z "$STOCK_BOOT" ] || echo "      $RESTORE_ZIP" )
 2) TWRP/OrangeFox -> Install -> HackiOS-davinci-install.zip -> swipe.
 3) Reboot System: телефон сам загрузит iOS (в boot прошит persistent-образ).
 Откат: тот же Install с Restore-zip'ом (стоковый boot), дальше обычный Android.
 Подробно: docs/BUILD-27.md, «Установка одним zip из TWRP».
========================================================================
EOF
