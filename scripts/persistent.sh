#!/usr/bin/env bash
# mi9t-hackios — ПОСТОЯННАЯ загрузка iOS 27 без ПК (опциональный режим).
#
# Что делает: собирает uefi-boot.img — обычный Android boot.img, чьё "ядро" это
# BootShim + UEFI (Mu-Silicium) + XNUP-payload с loader.efi, ядром XNU, ramdisk
# и identity (те же файлы, что bench run шлёт в RAM резидентного загрузчика).
# Payload собирается БЕЗ флага --usb, поэтому loader после старта UEFI сам
# запускает ядро (one-shot режим) — компьютер у телефона больше не нужен.
# Потом образ прошивается в активный слот boot (abl НЕ трогается: fastboot на
# месте, откат с ПК — одна команда flash стокового бэкапа).
#
# Порядок безопасности в скрипте:
#   1) бэкап ОБОИХ слотов boot с телефона (adb root) + sha256;
#   2) сборка образа и проверка размера (≤ слота boot и ≤ резерва payload 64 МиБ);
#   3) ТЕСТОВАЯ загрузка fastboot boot uefi-boot.img — образ сначала едет в RAM,
#      прошивка только после твоего подтверждения, что iOS поднялась сама;
#   4) flash в активный слот + печать команды отката.
#
#   ./scripts/persistent.sh --dry-run      только показать план и команды
#   ./scripts/persistent.sh                собрать, протестировать, прошить
#   ./scripts/persistent.sh --yes          без вопросов (всё равно с бэкапом и тестом)
#   ./scripts/persistent.sh --ramdisk=FILE ramdisk для payload (по умолчанию flashboot.apfs)
#   ./scripts/persistent.sh --resident=FILE flashboot как resident-образ (entry
#                          'resident' в payload; нужен loader с патчем
#                          patches/hakios-loader-resident-payload.patch, без него
#                          entry игнорируется). С ним ramdisk по умолчанию — root26
#                          (конфигурация bench: md0=resident, md1=root26).
#   ./scripts/persistent.sh --boot-args="gpu=1 metal=1 ..."  доп. аргументы загрузки
#   ./scripts/persistent.sh --run-secs=N   через N секунд ядро вернётся и телефон
#                                          перезагрузится в iOS снова (0 = без таймера)
#   ./scripts/persistent.sh --skip-test-boot / --skip-backup   пропускают этапы
#                                          (только с --yes; не рекомендуется)
#   ./scripts/persistent.sh --img-only     только собрать uefi-boot.img и выйти:
#                                          без бэкапа, тест-boot и прошивки (для packaging
#                                          в TWRP-zip: scripts/make-flashable.sh)
#
# Переменные окружения: KERNEL_DIR, IOS_DIR, UEFI_DIR, KERNEL_BIN, LOADER_EFI.
# Входные файлы берутся из дерева после ./scripts/install.sh (work/), сами
# образы системы как обычно собираются локально из твоего IPSW.
#
# Подробности и ограничения: docs/BUILD-27.md, раздел «Постоянная загрузка без ПК».

set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK="$REPO/work"
KERNEL_DIR="${KERNEL_DIR:-$WORK/hakios-xnu-kernel-davinci}"
IOS_DIR="${IOS_DIR:-$WORK/ios27}"
UEFI_DIR="${UEFI_DIR:-$KERNEL_DIR/firmware/davinci/uefi}"
OUT_DIR="${OUT_DIR:-$WORK/persistent}"
STAMP=$(date +%Y%m%d-%H%M%S)
BACKUP_DIR="$OUT_DIR/backup-$STAMP"
OUT_IMG="$OUT_DIR/uefi-boot.img"
PAYLOAD_MAX=$((64 * 1024 * 1024))   # резерв payload в памяти UEFI (mkboot.py PAYLOAD_MAX)

DRY_RUN=${DRY_RUN:-0}
YES_MODE=0
SKIP_TEST_BOOT=0
SKIP_BACKUP=0
IMG_ONLY=0
RAMDISK_FILE=""
RESIDENT_FILE=""
EXTRA_BOOT_ARGS="gpu=1 metal=1 metal_procs=backboardd adsp=1 sound=3"   # рекомендованный запуск (BUILD-27); переопределяется --boot-args=
RUN_SECS=${RUN_SECS:-0}
declare -a PASSTHRU=()

for a in "$@"; do
	case "$a" in
	--dry-run) DRY_RUN=1 ;;
	--yes) YES_MODE=1 ;;
	--skip-test-boot) SKIP_TEST_BOOT=1 ;;
	--skip-backup) SKIP_BACKUP=1 ;;
	--img-only) IMG_ONLY=1 ;;
	--run-secs=*) RUN_SECS="${a#--run-secs=}" ;;
	--ramdisk=*) RAMDISK_FILE="${a#--ramdisk=}" ;;
	--resident=*) RESIDENT_FILE="${a#--resident=}" ;;
	--boot-args=*) EXTRA_BOOT_ARGS="${a#--boot-args=}" ;;
	--help | -h)
		sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*) PASSTHRU+=("$a") ;;
	esac
done
[ ${#PASSTHRU[@]} -eq 0 ] || echo "ВНИМАНИЕ: неизвестные аргументы проигнорированы: ${PASSTHRU[*]}" >&2

# Пути файлов от пользователя — в абсолютные: дальше run_in делает cd в дерево
# ядра, и относительный --ramdisk=work/... там не найдётся (mkpayload упадёт).
abspath() { case "$1" in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
[ -n "$RAMDISK_FILE" ] && RAMDISK_FILE=$(abspath "$RAMDISK_FILE")
[ -n "$RESIDENT_FILE" ] && RESIDENT_FILE=$(abspath "$RESIDENT_FILE")
[ -n "${KERNEL_BIN:-}" ] && KERNEL_BIN=$(abspath "$KERNEL_BIN")
[ -n "${LOADER_EFI:-}" ] && LOADER_EFI=$(abspath "$LOADER_EFI")

if [ "$SKIP_BACKUP" = "1" ] && [ "$YES_MODE" != "1" ] && [ "$DRY_RUN" != "1" ]; then
	echo "ОШИБКА: --skip-backup требует --yes (ты осознанно подтверждаешь: стоковый boot не сохранён)" >&2
	exit 1
fi

say()  { printf '\n==> %s\n' "$*"; }
warn() { echo "ВНИМАНИЕ: $*" >&2; }
die()  { echo "ОШИБКА: $*" >&2; exit 1; }

run() {
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] $*"
	else
		echo "+ $*"
		"$@"
	fi
}

run_in() {
	local dir="$1"
	shift
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] (cd $dir && $*)"
	else
		echo "+ (cd $dir && $*)"
		(cd "$dir" && "$@")
	fi
}

# вопрос человеку; в dry-run всегда «да», без --yes читаем с /dev/tty (или stdin)
confirm() {
	local q="$1"
	if [ "$DRY_RUN" = "1" ] || [ "$YES_MODE" = "1" ]; then
		echo "==> $q [автоматически: да]"
		return 0
	fi
	local reply=""
	if [ -r /dev/tty ]; then
		read -r -p "$q [y/N] " reply < /dev/tty || reply=""
	else
		read -r -p "$q [y/N] " reply || reply=""
	fi
	case "$reply" in y | Y | yes | YES) return 0 ;; *) return 1 ;; esac
}

need_file() {
	# need_file PATH "подсказка, где взять"
	if [ -s "$1" ]; then
		return 0
	fi
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] (пропущен файл: $1 — $2)"
		return 0
	fi
	die "нет файла: $1
       $2"
}

first_existing() {
	local f
	for f in "$@"; do
		[ -n "$f" ] && [ -f "$f" ] && { echo "$f"; return 0; }
	done
	return 1
}

say "persistent: постоянная загрузка iOS без ПК (boot.img с UEFI+loader+ядром)"
echo "  дерево ядра: $KERNEL_DIR"
echo "  образы iOS:  $IOS_DIR"
echo "  UEFI:        $UEFI_DIR"
echo "  выход:       $OUT_IMG"

# ---------------------------------------------------------------- входные файлы
say "Шаг 1/5: входные файлы"
[ -d "$KERNEL_DIR/arch/arm64/boot" ] || [ "$DRY_RUN" = "1" ] ||
	die "нет дерева ядра в $KERNEL_DIR — сначала запусти ./scripts/install.sh (оно клонирует ядро и собирает всё нужное)"
for py in mkboot.py mkpayload.py; do
	need_file "$KERNEL_DIR/arch/arm64/boot/$py" "файл из репозитория ядра (Pistachio-Project/hakios-xnu-kernel-davinci)"
done
for f in SILICIUM_UEFI.fd BootShim.bin device-tree.dtb; do
	need_file "$UEFI_DIR/$f" "UEFI собирается install.sh (шаг 7/8, нужен XBL_EXTRACT по BUILD-27 шаг 5) или качается prebuilt"
done

KERNEL_BIN="${KERNEL_BIN:-}"
if [ -z "$KERNEL_BIN" ]; then
	# Сначала прямые пути (так кладут davinci.sh build и install.sh --prebuilt).
	# find по всему work/ НЕ запускаем зря: там ios27 и клоны на десятки ГБ,
	# а на медленном диске такой поиск выглядит как зависание на шаге 1.
	KERNEL_BIN=$(first_existing \
		"$WORK/xnu-12377-hakios/BUILD/obj/mach.development.bcm2837" \
		"$KERNEL_DIR/build/mach.development.bcm2837" || true)
	if [ -z "$KERNEL_BIN" ]; then
		KERNEL_BIN=$(find "$WORK/xnu-12377-hakios" "$KERNEL_DIR" -type f \
			-name 'mach.development.bcm2837' -not -path '*/.git/*' 2>/dev/null | head -n 1 || true)
	fi
fi
need_file "${KERNEL_BIN:-$WORK/.../mach.development.bcm2837}" "ядро: собери ./scripts/install.sh или положи готовое из prebuilt"

LOADER_EFI="${LOADER_EFI:-$(first_existing \
	"$KERNEL_DIR/arch/arm64/boot/loader-davinci.efi" \
	"$KERNEL_DIR/arch/arm64/boot/loader.efi" || true)}"
need_file "${LOADER_EFI:-$KERNEL_DIR/arch/arm64/boot/loader-davinci.efi}" "загрузчик: arch/arm64/boot/build.sh в дереве ядра (davinci.sh build) или prebuilt"

if [ -n "$RESIDENT_FILE" ]; then
	need_file "$RESIDENT_FILE" "resident-образ (обычно $IOS_DIR/flashboot.apfs)"
fi
if [ -n "$RESIDENT_FILE" ] && [ -n "${LOADER_EFI:-}" ] && [ -f "$LOADER_EFI" ]; then
	# loader без resident-патча entry "resident" молча игнорирует: md0 не поднимется,
	# GUI не будет, а внешне сборка выглядит успешной. payload.c сравнивает имя entry
	# с отдельной строкой "resident" — проверяем именно её (grep -z -x по NUL-строкам),
	# чтобы не спутать с resident_rd, который есть и в обычном loader.
	if ! grep -azqx "resident" "$LOADER_EFI"; then
		die "loader $LOADER_EFI без resident-поддержки (в бинаре нет строки resident): примени patches/hakios-loader-resident-payload.patch в дереве ядра и пересобери loader (./arch/arm64/boot/build.sh), либо возьми свежий prebuilt-релиз"
	fi
fi
if [ -z "$RAMDISK_FILE" ]; then
	if [ -n "$RESIDENT_FILE" ]; then
		# Конфигурация bench: корень md0 — resident-образ, payload ramdisk — md1 (/hakios).
		RAMDISK_FILE=$(first_existing "$IOS_DIR/root26-darwin.apfs" "$IOS_DIR/root.apfs" || true)
	else
		# Без resident один payload-ramdisk становится корнем md0, но GUI всё равно
		# не поднимется (нужен второй образ md1) — эксперимент, см. BUILD-27.
		RAMDISK_FILE=$(first_existing "$IOS_DIR/flashboot.apfs" "$IOS_DIR/root26-darwin.apfs" "$IOS_DIR/root.apfs" || true)
	fi
fi
need_file "${RAMDISK_FILE:-$IOS_DIR/flashboot.apfs}" "ramdisk собирается из твоего IPSW (davinci.sh build); другой файл: --ramdisk=FILE"

IDENTITY_BLOB=""
IDENT_SRC=$(first_existing "$KERNEL_DIR/firmware/davinci/identity.bin" || true)
if [ -n "$IDENT_SRC" ] && [ "$(head -c 4 "$IDENT_SRC" 2>/dev/null)" = "IDNT" ]; then
	IDENTITY_BLOB="$IDENT_SRC"
elif [ -n "$IDENT_SRC" ] || [ -f "$IOS_DIR/DeviceTree.bin" ]; then
	IDENT_SRC="${IDENT_SRC:-$IOS_DIR/DeviceTree.bin}"
	IDENTITY_BLOB="$OUT_DIR/identity.bin"
	need_file "$KERNEL_DIR/arch/arm64/boot/mkidentity.py" "файл из репозитория ядра"
	echo "identity: соберу blob из $IDENT_SRC через mkidentity.py"
else
	warn "identity не нашлась (firmware/davinci/identity.bin и IOS_DIR/DeviceTree.bin нет) — payload без неё, как bench без BENCH_IDENTITY"
fi

# bootargs платы — тем же способом, что bench (tools/boards.py из дерева ядра)
BOARD_ARGS=""
CPUS=""
if [ -d "$KERNEL_DIR/tools" ]; then
	BOARD_INFO=$(run_in "$KERNEL_DIR" python3 - davinci <<'PY' 2>/dev/null || true
import sys
sys.path.insert(0, 'tools')
import boards
boot = boards.load()[1]['davinci'].get('boot', {})
print('bootargs=' + ' '.join(boot.get('bootargs', [])))
print('cpus=' + str(boot.get('cpus', '')))
PY
)
	BOARD_ARGS=$(sed -n 's/^bootargs=//p' <<< "${BOARD_INFO:-}")
	CPUS=$(sed -n 's/^cpus=//p' <<< "${BOARD_INFO:-}")
fi
[ -n "$BOARD_ARGS" ] || warn "bootargs платы не прочитались из board.dts — в cmdline только базовые и --boot-args"
echo "kernel:  ${KERNEL_BIN:-<нет>}"
echo "loader:  ${LOADER_EFI:-<нет>}"
echo "ramdisk: ${RAMDISK_FILE:-<нет>}"
[ -n "$RESIDENT_FILE" ] && echo "resident: $RESIDENT_FILE (нужен loader с patches/hakios-loader-resident-payload.patch)"
echo "bootargs платы: ${BOARD_ARGS:-<пусто>}${CPUS:+ cpus=$CPUS}"
echo "дополнительно: ${EXTRA_BOOT_ARGS:-<нет>}  run-secs: $RUN_SECS"

# ---------------------------------------------------------------- бэкап стокового boot
SLOT_SIZE=""
if [ "$IMG_ONLY" = "1" ]; then
	warn "--img-only: образ только собирается, в телефон ничего не пишется (бэкап boot не снимается)"
elif [ "$SKIP_BACKUP" = "1" ]; then
	warn "--skip-backup: стоковый boot НЕ сохраняю. Откат прошивки может стать недоступен!"
else
	say "Шаг 2/5: бэкап стокового boot с телефона (adb root; boot_a/boot_b или один boot)"
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] посмотреть by-name, снять boot/boot_a/boot_b (что реально есть) в $BACKUP_DIR + SHA256SUMS"
	else
		command -v adb >/dev/null || die "нет adb — поставь platform-tools (install.sh шаг зависимостей их ставит)"
		adb get-state >/dev/null 2>&1 || die "телефон не виден по adb. Подключи, включи отладку по USB, разреши этому компьютеру (и root для su)."
		# Root двумя путями: в recovery (OrangeFox) adb-shell уже root и su нет;
		# в Android нужен su (Magisk). В обоих случаях дальше работаем одинаково.
		SU_CMD=()
		if adb shell id 2>/dev/null | grep -q 'uid=0'; then
			echo "adb уже root (recovery) — su не нужен"
		elif adb shell 'su -c id' 2>/dev/null | grep -q 'uid=0'; then
			SU_CMD=(su -c)
		else
			die "нужен root: бэкап boot читается только root'ом. В Android — Magisk/su; в OrangeFox adb уже root, просто запусти скрипт оттуда. Либо --skip-backup --yes на свой страх."
		fi
		mkdir -p "$BACKUP_DIR"
		# Разделы boot бывают по-разному: A/B (boot_a+boot_b) или один boot
		# (davinci — без A/B). Снимаем то, что РЕАЛЬНО есть в by-name.
		BYNAME=""
		for d in /dev/block/bootdevice/by-name /dev/block/by-name; do
			if adb shell "${SU_CMD[@]}" "test -d $d" >/dev/null 2>&1; then
				BYNAME=$d
				break
			fi
		done
		[ -n "$BYNAME" ] || die "не нашёл каталог by-name устройств — бэкап невозможен, остановился"
		PARTS=$(adb shell "${SU_CMD[@]}" "ls $BYNAME" 2>/dev/null | tr -d '\r' | tr ' ' '\n' | grep -E '^boot(_[ab])?$' || true)
		[ -n "$PARTS" ] || die "в $BYNAME нет разделов boot/boot_a/boot_b — бэкап невозможен, остановился"
		echo "разделы boot на телефоне: $(echo $PARTS | tr '\n' ' ')"
		for part in $PARTS; do
			echo "снимаю $part: $BYNAME/$part"
			adb exec-out "${SU_CMD[@]}" "cat $BYNAME/$part" > "$BACKUP_DIR/$part.img"
			[ -s "$BACKUP_DIR/$part.img" ] || die "не снялся $part — бэкап неполный, остановился. Откат без него не гарантирован."
		done
		printf '%s\n' $PARTS > "$BACKUP_DIR/partitions.txt"
		SLOT_SIZE=$(stat -c %s "$BACKUP_DIR/$(echo "$PARTS" | head -n 1).img")
		for part in $PARTS; do
			SZ=$(stat -c %s "$BACKUP_DIR/$part.img")
			[ "$SZ" = "$SLOT_SIZE" ] || die "размеры разделов разошлись ($part: $SZ, остальные: $SLOT_SIZE) — что-то не так, остановился"
		done
		(cd "$BACKUP_DIR" && sha256sum ./*.img > SHA256SUMS)
		echo "бэкап: $BACKUP_DIR ($(echo $PARTS | tr '\n' ' ')— по $((SLOT_SIZE / 1024 / 1024)) МиБ, sha256 в SHA256SUMS)"
		echo "СОХРАНИ КОПИЮ ЭТОГО КАТАЛОГА НЕ ТОЛЬКО НА ЭТОМ ДИСКЕ (надёжнее на флешку/second disk)."
	fi
fi

# ---------------------------------------------------------------- сборка образа
say "Шаг 3/5: сборка payload и uefi-boot.img"
run mkdir -p "$OUT_DIR"
CMDLINE="loader_return_after=$RUN_SECS epoch=$(date +%s)"
[ -n "$BOARD_ARGS" ] && CMDLINE="$CMDLINE $BOARD_ARGS"
[ -n "$CPUS" ] && CMDLINE="$CMDLINE cpus=$CPUS"
CMDLINE="$CMDLINE wifi=1 bl_level=400 bl_auto=0"
[ -n "$EXTRA_BOOT_ARGS" ] && CMDLINE="$CMDLINE $EXTRA_BOOT_ARGS"
echo "cmdline payload: $CMDLINE"

if [ -n "$IDENTITY_BLOB" ] && [ "$IDENTITY_BLOB" != "$IDENT_SRC" ]; then
	run_in "$KERNEL_DIR" python3 arch/arm64/boot/mkidentity.py --blob "$IDENTITY_BLOB" "$IDENT_SRC"
fi

if [ "$DRY_RUN" = "1" ]; then
	echo "[dry-run] (cd $KERNEL_DIR && python3 arch/arm64/boot/mkpayload.py -o $OUT_DIR/payload.bin loader.efi=${LOADER_EFI:-<loader>} kernel=${KERNEL_BIN:-<kernel>} ramdisk=${RAMDISK_FILE:-<ramdisk>} ${RESIDENT_FILE:+resident=$RESIDENT_FILE} ${IDENTITY_BLOB:+identity=$IDENTITY_BLOB} --cmdline \"$CMDLINE\")"
	echo "[dry-run] (cd $KERNEL_DIR && python3 arch/arm64/boot/mkboot.py --board davinci --uefi $UEFI_DIR -p $OUT_DIR/payload.bin -o $OUT_IMG)"
else
	# размер payload — до сборки: резерв в UEFI всего 64 МиБ, mkboot всё равно откажет,
	# но с разбивкой по файлам понятнее, что именно не влезает.
	TOTAL=0
	for f in "$LOADER_EFI" "$KERNEL_BIN" "$RAMDISK_FILE" ${RESIDENT_FILE:+"$RESIDENT_FILE"} ${IDENTITY_BLOB:+"$IDENTITY_BLOB"}; do
		[ -n "$f" ] && [ -f "$f" ] && TOTAL=$((TOTAL + $(stat -c %s "$f")))
	done
	echo "payload по частям: loader+kernel+ramdisk+identity ≈ $TOTAL байт (резерв 64 МиБ = $PAYLOAD_MAX)"
	if [ "$TOTAL" -gt $((PAYLOAD_MAX - 4096)) ]; then
		die "payload не влезает в резерв UEFI (64 МиБ): образ без ПК с этим ramdisk не собрать.
       Варианты: --ramdisk=$IOS_DIR/flashboot.apfs (меньше), или ждать поднятия резерва в upstream loader.
       Обычный запуск с ПК (davinci.sh run) от этого не страдает — там образы шлются по USB."
	fi
	run_in "$KERNEL_DIR" python3 arch/arm64/boot/mkpayload.py -o "$OUT_DIR/payload.bin" \
		loader.efi="$LOADER_EFI" kernel="$KERNEL_BIN" ramdisk="$RAMDISK_FILE" \
		${RESIDENT_FILE:+resident="$RESIDENT_FILE"} \
		${IDENTITY_BLOB:+identity="$IDENTITY_BLOB"} --cmdline "$CMDLINE"
	run_in "$KERNEL_DIR" python3 arch/arm64/boot/mkboot.py --board davinci --uefi "$UEFI_DIR" \
		-p "$OUT_DIR/payload.bin" -o "$OUT_IMG"
	IMG_SIZE=$(stat -c %s "$OUT_IMG")
	echo "образ: $OUT_IMG ($IMG_SIZE байт)"
	if [ -n "$SLOT_SIZE" ] && [ "$IMG_SIZE" -gt "$SLOT_SIZE" ]; then
		die "uefi-boot.img ($IMG_SIZE) больше слота boot ($SLOT_SIZE) — в телефон не влезет, остановился"
	fi
	(cd "$OUT_DIR" && sha256sum uefi-boot.img payload.bin > SHA256SUMS)
fi

if [ "$IMG_ONLY" = "1" ]; then
	echo ""
	echo "ГОТОВО (--img-only): $OUT_IMG собран, в телефон ничего не прошито."
	echo "Дальше: ./scripts/make-flashable.sh (TWRP-zip) или ручной тест-boot:"
	echo "  fastboot boot $OUT_IMG"
	exit 0
fi

# ---------------------------------------------------------------- тестовая загрузка
say "Шаг 4/5: тестовая загрузка из RAM (fastboot boot) — прошивка только после неё"
if [ "$SKIP_TEST_BOOT" = "1" ]; then
	warn "--skip-test-boot: пропускаю проверку в RAM. Если образ не рабочий — телефон уйдёт в цикл, спасёт только откат с ПК (fastboot в abl цел)."
else
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] adb reboot bootloader (если телефон в Android) + fastboot boot $OUT_IMG, затем вопрос пользователю"
	else
		command -v fastboot >/dev/null || die "нет fastboot — поставь platform-tools"
		if adb get-state >/dev/null 2>&1; then
			run adb reboot bootloader
		fi
		echo "жду телефон в fastboot (Vol Down + Power, если не ушёл сам)..."
		for _ in $(seq 1 60); do
			fastboot devices 2>/dev/null | grep -q . && break
			sleep 2
		done
		fastboot devices 2>/dev/null | grep -q . || die "телефон в fastboot не появился — подключи по USB 2.0 и запусти скрипт ещё раз (образ уже собран: $OUT_IMG)"
		echo "телефон в fastboot. Загружаю образ в RAM..."
		fb_out=$(fastboot boot "$OUT_IMG" 2>&1) && echo "$fb_out" | tail -2 || die "fastboot boot отказал: $fb_out
       Образ НЕ прошит. Проверь кабель/порт USB 2.0 и попробуй ещё раз."
		cat <<'EOF'

Теперь смотри на телефон: iOS должна подняться САМА, без следующих команд
с компьютера (loader в one-shot режиме запускает ядро из образа).
Лог загрузчика на экране в первые секунды — нормально; дальше должен
появиться домашний экран iOS. Если экран замер на тексте loader дольше
минуты — тест ПРОВАЛЕН (ядро не поднялось), ниже отвечай n.
Не подтверждай прошивку, не увидев домашний экран!
Сессия с --run-secs=0 бесконечная — останови её удержанием питания ~15 с,
телефон выключится (образ ещё не прошит, включится стоковый Android).

EOF
		confirm "iOS загрузилась автономно из тестового образа?" ||
			die "тест не пройден — НЕ прошиваю. Подсказки: попробуй второй ramdisk --ramdisk=$IOS_DIR/root26-darwin.apfs (если брался flashboot) или наоборот, --boot-args, ещё раз fastboot boot вручную: fastboot boot $OUT_IMG. Если оба варианта встают на логе loader — пришли фото экрана после jumping to kernel."
	fi
fi

# ---------------------------------------------------------------- прошивка
say "Шаг 5/5: прошивка uefi-boot.img в раздел boot"
if [ "$DRY_RUN" = "1" ]; then
	echo "[dry-run] определить раздел (boot_<slot> на A/B или boot) и fastboot flash <раздел> $OUT_IMG; fastboot reboot"
	echo "[dry-run] откат: fastboot flash <раздел> $BACKUP_DIR/<раздел>.img"
else
	echo "Перевожу телефон в fastboot: если он сейчас в iOS — удержание питания ~15 с (выкл), затем Vol Down + Power."
	for _ in $(seq 1 90); do
		fastboot devices 2>/dev/null | grep -q . && break
		sleep 2
	done
	fastboot devices 2>/dev/null | grep -q . ||
		die "телефон в fastboot не появился. Образ собран ($OUT_IMG), не прошит. Когда телефон будет в fastboot — запусти скрипт ещё раз (или прошей руками, команды ниже)."
	SLOT=$(fastboot getvar current-slot 2>&1 | sed -n 's/.*current-slot: *//p' | tr -d '\r')
	[ -n "$SLOT" ] || SLOT=$(fastboot getvar slot-current 2>&1 | sed -n 's/.*slot-current: *//p' | tr -d '\r')
	if [ "$SLOT" = "a" ] || [ "$SLOT" = "b" ]; then
		TARGET="boot_$SLOT"
	else
		TARGET="boot"
	fi
	# если бэкап снимался — сверяемся с тем, что реально есть на телефоне
	if [ -f "$BACKUP_DIR/partitions.txt" ]; then
		if grep -qx "$TARGET" "$BACKUP_DIR/partitions.txt"; then
			:
		elif grep -qx "boot" "$BACKUP_DIR/partitions.txt"; then
			TARGET="boot"
		else
			die "раздел $TARGET не найден в бэкапе ($BACKUP_DIR/partitions.txt) — остановился, ничего не пишу"
		fi
	fi
	echo "раздел назначения: $TARGET"
	confirm "Прошить $OUT_IMG в $TARGET? abl и fastboot не трогаются, откат — flash стокового бэкапа." ||
		die "отменено перед прошивкой. Образ: $OUT_IMG. Бэкап: ${BACKUP_DIR:-<пропущен>}"
	run fastboot flash "$TARGET" "$OUT_IMG"
	run fastboot reboot
	# памятка отката рядом с бэкапом и на экране
	if [ "$SKIP_BACKUP" = "1" ]; then
		ROLLBACK_TXT="Откат persistent (бэкап boot пропускался!): телефон выкл -> Vol Down + Power -> fastboot, ПК по USB:
  fastboot flash $TARGET <стоковый boot.img твоей версии прошивки davinci>
  fastboot reboot"
	else
		ROLLBACK_TXT="Откат persistent (телефон: выкл -> Vol Down + Power -> fastboot, ПК по USB):
  fastboot flash $TARGET $BACKUP_DIR/$TARGET.img
  fastboot reboot
После этого телефон грузит стоковый Android как раньше."
	fi
	echo "$ROLLBACK_TXT" > "$OUT_DIR/ROLLBACK.txt"
	cat <<EOF

========================================================================
 ГОТОВО: телефон теперь грузит iOS сам, без ПК.
 - abl/fastboot не тронуты: Vol Down + Power всегда даёт fastboot.
 - Стоп сессии iOS: удержание питания ~15 с (или таймер --run-secs).
 - Вернуться в Android: откат стокового boot с ПК (см. ниже), либо
   просто прошивка обратно — одна команда.
========================================================================
$ROLLBACK_TXT
========================================================================
EOF
fi
