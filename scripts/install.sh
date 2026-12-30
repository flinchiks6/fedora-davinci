#!/usr/bin/env bash
# mi9t-hackios — ОДИН скрипт на весь процесс: iOS 27 (Darwin 27) на Xiaomi Mi 9T (davinci).
#
#   ./scripts/install.sh                     всё по порядку: зависимости, скачивание, сборка
#   ./scripts/install.sh --dry-run           только печатать команды, ничего не делать
#   ./scripts/install.sh --skip-build        остановиться перед сборкой ядра
#   ./scripts/install.sh --prebuilt          готовые ядро/загрузчик/Metal из релиза репозитория
#                                            (IPSW и образы всё равно собираются из твоей копии iOS)
#   ./scripts/install.sh --jb                + джейлбрейк в образе: Procursus, Sileo, ElleKit, TrollStore
#                                            (патч patches/hakios-jb-davinci.patch на дерево ядра, JB=1)
#   ./scripts/install.sh --jb=/path/to/jb    готовый префикс /var/jb вместо скачивания бутстрапа
#   ./scripts/install.sh --ipsw-file FILE    использовать уже скачанный IPSW
#   XBL_EXTRACT=/path/dir ./scripts/install.sh   заодно собрать UEFI (нужен вывод UEFIReader по xbl)
#
# Системы: CachyOS / RyokuOS / Arch — нативно (pacman). Ubuntu/Debian — нативно (apt).
# Остальные дистрибутивы — автоматически внутри Distrobox с Ubuntu 24.04.
#
# Скрипт НЕ создаёт раздел darwin на телефоне и НЕ пишет ничего в телефон.
# Финальные ручные шаги он печатает в конце: docs/NEWBIE.md (для новичков),
# docs/BUILD-27.md шаги 6-7 (подробно).

set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK="$REPO/work"
KERNEL="$WORK/hakios-xnu-kernel-davinci"
BOARD="$WORK/hakios-davinci"
IOS_DIR="$WORK/ios27"   # davinci.sh: ../ios27 относительно чекаута ядра, т.е. work/ios27
IPSW_NAME="iPhone12,1_27.2_24B119_Restore.ipsw"
IPSW_URL="https://updates.cdn-apple.com/2026FallFCS/22a2de9b-5ef9-44b7-9ace-62f861167fd8/$IPSW_NAME"
IPSW_FILE="$WORK/$IPSW_NAME"
THEOS_DIR="${THEOS:-$HOME/theos}"
SUDO=""
[ "$(id -u)" != "0" ] && SUDO="sudo"

DRY_RUN=${DRY_RUN:-0}
SKIP_BUILD=0
PREBUILT=${PREBUILT:-0}
JB=${JB:-0}
TROLLSTORE=${TROLLSTORE:-}
JB_ENABLED=0
[ -n "$JB" ] && [ "$JB" != 0 ] && JB_ENABLED=1
ORIG_ARGS=("$@")
for a in "$@"; do
	case "$a" in
	--dry-run) DRY_RUN=1 ;;
	--skip-build) SKIP_BUILD=1 ;;
	--prebuilt) PREBUILT=1 ;;
	--jb) JB_ENABLED=1; [ "${JB:-0}" = "0" ] && JB=1 ;;
	--jb=*) JB_ENABLED=1; JB=${a#--jb=} ;;
	--no-jb) JB_ENABLED=0; JB=0 ;;
	--trollstore=*) TROLLSTORE=${a#--trollstore=}; JB_ENABLED=1; [ "${JB:-0}" = "0" ] && JB=1 ;;
	--ipsw-file) ;;
	--help | -h)
		sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	esac
done
while [ $# -gt 0 ]; do
	case "$1" in
	--ipsw-file)
		IPSW_FILE=${2:?--ipsw-file нужно значение}
		shift 2
		;;
	*) shift ;;
	esac
done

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

# ---------------------------------------------------------------- JB (опционально, --jb)
# Ставит на дерево ядра патч patches/hakios-jb-davinci.patch (TrollStore-адаптер с nabu:
# trollinstall/persona/custom uicache + jb-boot job в root26), готовит Procursus-префикс
# (mk-jb.sh из davinci: бутстрап + Sileo + ElleKit, с нашим патчем — ещё ldid/libplist3)
# и TrollStore.tar из релиза opa334, затем экспортирует JB/HAKIOS_JB/TROLLSTORE сборке.
prepare_jb() {
	[ "$JB_ENABLED" = "1" ] || return 0
	say "JB: Sileo + ElleKit + TrollStore в образе (патч davinci из nabu)"
	local jb_patch="$REPO/patches/hakios-jb-davinci.patch"
	local jb_cache="$KERNEL/components/tweaks/jb/root/var/jb"
	local jb_prefix="$JB"
	case "$jb_prefix" in
	''|1) jb_prefix="$jb_cache" ;;
	/*) ;;
	*) jb_prefix="$PWD/$jb_prefix" ;;
	esac
	local troll_tar="$TROLLSTORE"
	case "$troll_tar" in
	'') troll_tar="$KERNEL/components/tweaks/jb/trollstore/TrollStore.tar" ;;
	/*) ;;
	*) troll_tar="$PWD/$troll_tar" ;;
	esac
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] git -C $KERNEL apply $jb_patch (если ещё не применён)"
	else
		[ -f "$jb_patch" ] || die "нет патча $jb_patch"
		if git -C "$KERNEL" apply --check "$jb_patch" 2>/dev/null; then
			git -C "$KERNEL" apply "$jb_patch" || die "патч JB не применился к дереву ядра — оно изменено вручную? Проверь: git -C $KERNEL status"
			echo "JB: патч применён к дереву ядра"
		elif git -C "$KERNEL" apply --reverse --check "$jb_patch" 2>/dev/null; then
			echo "JB: патч уже применён к дереву ядра"
		else
			die "патч JB не применился и не отменён обратно чисто — дерево ядра изменено вручную? Проверь: git -C $KERNEL status"
		fi
	fi
	# бутстрап: пересобирать только неполный префикс (mk-jb.sh заново качает недостающее и пересобирает root/)
	local jb_need=0
	[ -x "$jb_prefix/usr/bin/uicache" ] || jb_need=1
	[ -x "$jb_prefix/usr/bin/ldid" ] || jb_need=1
	[ -f "$jb_prefix/Applications/Sileo.app/giveMeRoot" ] || jb_need=1
	[ -f "$jb_prefix/usr/lib/libellekit.dylib" ] || jb_need=1
	if [ "$jb_need" = "1" ]; then
		if [ "$jb_prefix" = "$jb_cache" ]; then
			say "JB: собираю Procursus-префикс (mk-jb.sh: бутстрап + Sileo + ElleKit + ldid)"
			run_in "$KERNEL" bash components/tweaks/tools/mk-jb.sh
		else
			die "JB-префикс $jb_prefix неполный (нет uicache/ldid/Sileo/ElleKit). Собери его mk-jb.sh в дереве ядра (получится .../jb/root/var/jb) или запусти с --jb без пути"
		fi
	fi
	if [ "$DRY_RUN" != "1" ]; then
		[ -x "$jb_prefix/usr/bin/uicache" ] && [ -x "$jb_prefix/usr/bin/ldid" ] && \
		[ -f "$jb_prefix/Applications/Sileo.app/giveMeRoot" ] && [ -f "$jb_prefix/usr/lib/libellekit.dylib" ] || \
			die "JB-префикс $jb_prefix неполный после mk-jb.sh — смотри лог выше"
	fi
	if [ ! -s "$troll_tar" ]; then
		say "JB: качаю TrollStore.tar (opa334, последний релиз) -> $troll_tar"
		run mkdir -p "$(dirname "$troll_tar")"
		run curl -fL --retry 3 -o "$troll_tar" "https://github.com/opa334/TrollStore/releases/latest/download/TrollStore.tar" || die "не скачался TrollStore.tar — скачай вручную с https://github.com/opa334/TrollStore/releases и запусти с --trollstore=/path/to/TrollStore.tar"
	fi
	if [ "$DRY_RUN" != "1" ]; then
		# без пайплайна: tar | grep -q при pipefail ловит SIGPIPE у tar после match'а grep'а — ложный отказ на медленных дисках
		local troll_list
		troll_list=$(tar -tf "$troll_tar" 2>/dev/null) || die "не могу прочитать $troll_tar как tar-архив — он битый?"
		case "$troll_list" in
		*"TrollStore.app/TrollStore"*) ;;
		*)
			echo "первые записи в архиве:"; printf '%s\n' "$troll_list" | head -20 || true
			die "в $troll_tar нет TrollStore.app/TrollStore — архив битый или не тот релиз TrollStore"
			;;
		esac
		command -v ldid >/dev/null 2>&1 || [ -x "$THEOS_DIR/toolchain/linux/iphone/bin/ldid" ] || die "для JB нужен ldid на хосте (шаг 4 его качает) — поставь ldid и запусти снова"
	fi
	if [ "$jb_prefix" = "$jb_cache" ]; then
		export JB=1
	else
		export JB="$jb_prefix"
	fi
	export HAKIOS_JB=1
	export TROLLSTORE="$troll_tar"
	echo "JB: префикс $jb_prefix; TrollStore.tar $troll_tar"
}

prepare_resident() {
	say "loader: resident-патч (persistent без ПК: flashboot резидентно + root26 вторым образом)"
	local p="$REPO/patches/hakios-loader-resident-payload.patch"
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] git -C $KERNEL apply $p (если ещё не применён)"
		return 0
	fi
	[ -f "$p" ] || die "нет патча $p"
	if git -C "$KERNEL" apply --check "$p" 2>/dev/null; then
		git -C "$KERNEL" apply "$p" || die "resident-патч loader не применился к дереву ядра — оно изменено вручную? Проверь: git -C $KERNEL status"
		echo "resident-патч loader применён"
	elif git -C "$KERNEL" apply --reverse --check "$p" 2>/dev/null; then
		echo "resident-патч loader уже применён"
	else
		die "resident-патч не применился и не отменён обратно чисто — дерево ядра изменено вручную? Проверь: git -C $KERNEL status"
	fi
}

# ---------------------------------------------------------------- семья системы
detect_family() {
	if command -v pacman >/dev/null 2>&1; then
		echo arch
	elif [ -r /etc/os-release ] && grep -qE '^(ID|ID_LIKE)=.*(debian|ubuntu)' /etc/os-release; then
		echo debian
	else
		echo box
	fi
}

case "$(uname -s)" in
MSYS* | MINGW* | CYGWIN*)
	die "Похоже на Git Bash / MSYS2. Сборке нужен настоящий Linux: в Windows приложение mi9t-hackios само поставит WSL2 Ubuntu одной кнопкой (шаг 1), в Linux всё работает нативно."
	;;
esac

FAMILY=$(detect_family)

if [ "$FAMILY" = "box" ]; then
	if [ "${MI9T_BOX:-0}" = "1" ]; then
		die "внутри контейнера, но apt не нашёлся — что-то странное с образом"
	fi
	say "Хост не Arch и не Debian/Ubuntu — собираем внутри Distrobox (Ubuntu 24.04)"
	if ! command -v distrobox >/dev/null 2>&1; then
		die "нет distrobox. Поставь distrobox и podman/docker из центра приложений твоей системы и запусти скрипт снова."
	fi
	if [ "$DRY_RUN" = "1" ]; then
		echo "[dry-run] distrobox create --name mi9t-hackios --image ubuntu:24.04"
		echo "[dry-run] distrobox enter mi9t-hackios -- env MI9T_BOX=1 $REPO/scripts/install.sh ${ORIG_ARGS[*]}"
		exit 0
	fi
	if ! distrobox list 2>/dev/null | grep -q "mi9t-hackios"; then
		distrobox create --name mi9t-hackios --image ubuntu:24.04
	fi
	exec distrobox enter mi9t-hackios -- env MI9T_BOX=1 "$REPO/scripts/install.sh" "${ORIG_ARGS[@]}"
fi

# ---------------------------------------------------------------- префлайт
say "Проверка машины (подробно: ./scripts/check-env.sh)"
[ "$(uname -s)" = "Linux" ] || die "нужен Linux"
[ "$(uname -m)" = "x86_64" ] || warn "архитектура $(uname -m): upstream собирает на x86_64"
RAM_MB=$(awk '/MemTotal/{printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)
[ "${RAM_MB:-0}" -ge 8192 ] || warn "RAM ${RAM_MB} MB — сборке надо 8+ ГБ"
FREE_G=$(df -P "$REPO" 2>/dev/null | awk 'NR==2{print int($4/1024/1024)}')
[ "${FREE_G:-0}" -ge 50 ] || warn "свободно ~${FREE_G} ГБ — сборке и IPSW надо ~50 ГБ суммарно"

# ---------------------------------------------------------------- git/curl, клоны
say "Шаг 1/8: исходники в work/ (ядро и пакет устройства)"
if ! command -v git >/dev/null 2>&1; then
	case "$FAMILY" in
	arch)   run $SUDO pacman -Sy --noconfirm git curl ;;
	debian) run $SUDO apt-get update -q && run $SUDO apt-get install -y -q git curl ;;
	esac
fi
run env DRY_RUN="$DRY_RUN" bash "$REPO/scripts/setup.sh"

# ---------------------------------------------------------------- зависимости хоста
say "Шаг 2/8: зависимости ($FAMILY)"
if [ "$FAMILY" = "arch" ]; then
	# shellcheck disable=SC2086
	run $SUDO pacman -Sy --needed --noconfirm \
		base-devel clang lld llvm python git perl xz flex bison m4 autoconf automake gawk \
		curl unzip p7zip android-tools meson ninja openssl zlib file zstd
elif [ "$FAMILY" = "debian" ]; then
	run_in "$KERNEL" ./scripts/setup-ubuntu.sh kernel loader phone
	# setup-ubuntu.sh (kernel loader phone) не ставит пакеты, без которых сборка
	# падает (все проверены на практике — в CI и локально): libncurses-dev и uuid-dev
	# нужны этапу exporthdrs ядра (kconfig conf, hostcompat.h: 'uuid/uuid.h'),
	# libssl-dev — утилите pacstrip (openssl/sha.h), python3-venv — mk-mesa.sh на
	# этапе Metal (python3 -m venv). На Arch они уже есть в базе.
	# shellcheck disable=SC2086
	run $SUDO apt-get install -y -q p7zip-full uuid-dev libncurses-dev libssl-dev zlib1g-dev python3-venv zstd
fi

# ---------------------------------------------------------------- theos + SDK
say "Шаг 3/8: theos и iPhoneOS16.5.sdk"
if [ -d "$THEOS_DIR/sdks/iPhoneOS16.5.sdk" ]; then
	echo "theos с SDK уже есть: $THEOS_DIR"
else
	run git clone --depth 1 --recursive https://github.com/theos/theos "$THEOS_DIR"
	SDKTMP="$WORK/theos-sdks"
	run git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks "$SDKTMP"
	run_in "$SDKTMP" git sparse-checkout set iPhoneOS16.5.sdk
	run mkdir -p "$THEOS_DIR/sdks"
	run cp -a "$SDKTMP/iPhoneOS16.5.sdk" "$THEOS_DIR/sdks/"
	if [ "$DRY_RUN" = "0" ]; then rm -rf "$SDKTMP"; fi
fi

# ---------------------------------------------------------------- ipsw tool
say "Шаг 4/8: утилита ipsw (blacktop)"
export PATH="$HOME/.local/bin:$PATH"
if command -v ipsw >/dev/null 2>&1; then
	echo "ipsw уже есть"
elif [ "$DRY_RUN" = "1" ]; then
	echo "[dry-run] скачать ipsw с GitHub releases (blacktop/ipsw, linux x86_64) в ~/.local/bin"
else
	TMPD=$(mktemp -d)
	URL=$(curl -fsSL https://api.github.com/repos/blacktop/ipsw/releases/latest \
		| grep -o '"browser_download_url": *"[^"]*"' \
		| sed 's/.*: *"//;s/"$//' \
		| grep -E '/ipsw_[^/]*linux_x86_64[^/]*\.tar\.gz$' | head -n 1 || true)
	if [ -n "${URL:-}" ]; then
		curl -fsSL "$URL" -o "$TMPD/ipsw.tar.gz"
		tar -xzf "$TMPD/ipsw.tar.gz" -C "$TMPD"
		BIN=$(find "$TMPD" -type f -name ipsw | head -n 1)
		mkdir -p "$HOME/.local/bin"
		install -m 0755 "$BIN" "$HOME/.local/bin/ipsw"
		echo "ipsw установлен в ~/.local/bin"
	else
		warn "не смог найти ipsw в релизах blacktop/ipsw — поставь вручную: https://github.com/blacktop/ipsw/releases"
	fi
	rm -rf "$TMPD"
fi

# ldid нужен inj26/root26 для подписей; в git-клоне theos тулчейна нет (он ставится инсталлятором),
# поэтому берём релизный бинарь Procursus, если ldid ещё нет ни в PATH, ни в theos
if ! command -v ldid >/dev/null 2>&1 && [ ! -x "$THEOS_DIR/toolchain/linux/iphone/bin/ldid" ]; then
	say "ldid: скачиваю релизный бинарь Procursus..."
	mkdir -p "$HOME/.local/bin"
	LDID_URL=$(curl -fsSL https://api.github.com/repos/ProcursusTeam/ldid/releases/latest | grep -o '"browser_download_url": *"[^"]*"' | sed 's/.*: *"//;s/"$//' | grep '/ldid_linux_x86_64$' | head -n 1 || true)
	if [ -n "${LDID_URL:-}" ]; then
		curl -fsSL "$LDID_URL" -o "$HOME/.local/bin/ldid" && chmod +x "$HOME/.local/bin/ldid" && echo "ldid установлен: $HOME/.local/bin/ldid"
	else
		warn "не смог скачать ldid — поставь вручную: https://github.com/ProcursusTeam/ldid/releases"
	fi
fi
export PATH="$HOME/.local/bin:$PATH"

# ---------------------------------------------------------------- IPSW
say "Шаг 5/8: IPSW iOS 27.2 (iPhone 11) — это ~10 ГБ"
[ -s "$IPSW_FILE" ] && echo "IPSW уже скачан: $IPSW_FILE" || run curl -L -C - -o "$IPSW_FILE" "$IPSW_URL"
[ "$DRY_RUN" = "1" ] || [ -s "$IPSW_FILE" ] || die "IPSW не скачался: $IPSW_FILE"

if [ -f "$IOS_DIR/BuildManifest.plist" ]; then
	echo "IPSW уже распакован в $IOS_DIR"
else
	say "Распаковка IPSW в ios27/ (один раз)"
	run_in "$KERNEL" ./scripts/davinci.sh unpack "$IPSW_FILE"
fi

# ---------------------------------------------------------------- прошивки с телефона
say "Шаг 6/8: прошивки железа с твоего телефона (GPU)"
FWDIR="$KERNEL/firmware/davinci/fw"
GPUFW="a630_sqe.fw a618_gmu.bin a615_zap.mdt a615_zap.b00 a615_zap.b01 a615_zap.b02"
# device — Android, recovery — OrangeFox/TWRP (adb там сразу root, тянуть можно и оттуда)
ADB_STATE=$(adb get-state 2>/dev/null || true)
if [ "$DRY_RUN" = "1" ]; then
	for f in $GPUFW; do echo "[dry-run] adb pull /vendor/firmware/$f $FWDIR/"; done
elif ! command -v adb >/dev/null 2>&1; then
	warn "нет adb — прошивки стянешь позже вручную (docs/BUILD-27.md, шаг 4)"
elif [ "$ADB_STATE" != "device" ] && [ "$ADB_STATE" != "recovery" ]; then
	warn "телефон не виден adb (состояние: ${ADB_STATE:-нет устройства}). В Android включи отладку по USB и подтверди её на телефоне, или оставь телефон в recovery (OrangeFox/TWRP) — прошивки стянутся и оттуда. Затем повтори шаг 6."
	warn "Инструкция и ручная команда: docs/BUILD-27.md, шаг 4."
else
	mkdir -p "$FWDIR"
	pulled=0
	for f in $GPUFW; do
		if adb shell "test -f /vendor/firmware/$f" 2>/dev/null && adb pull "/vendor/firmware/$f" "$FWDIR/$f" >/dev/null 2>&1 && [ -s "$FWDIR/$f" ]; then
			pulled=$((pulled + 1))
		elif adb exec-out su -c "cat /vendor/firmware/$f" > "$FWDIR/$f" 2>/dev/null && [ -s "$FWDIR/$f" ]; then
			# shell-адб часто не может читать /vendor/firmware (права/SELinux) — через su (нужен root)
			pulled=$((pulled + 1))
			echo "стянул через su: $f"
		elif [ -s "$FWDIR/$f" ]; then
			# телефон сейчас недоступен для чтения, но файл уже стянут раньше (например, из recovery) — не трогаем
			pulled=$((pulled + 1))
			echo "оставляю уже стянутый файл: $f"
		else
			rm -f "$FWDIR/$f"
			warn "не стянулся /vendor/firmware/$f: файла нет или нет доступа без root — проверь: adb shell ls /vendor/firmware"
		fi
	done
	cfg=$(adb shell "find /vendor/firmware -name 'goodix*cfg*.bin' 2>/dev/null | head -n 1" | tr -d '\r' || true)
	[ -n "${cfg:-}" ] || cfg=$(adb exec-out su -c "find /vendor/firmware -name 'goodix*cfg*.bin' 2>/dev/null | head -n 1" 2>/dev/null | tr -d '\r' || true)
	if [ -n "${cfg:-}" ]; then
		adb pull "$cfg" "$FWDIR/$(basename "$cfg")" >/dev/null 2>&1 || adb exec-out su -c "cat $cfg" > "$FWDIR/$(basename "$cfg")" 2>/dev/null
		echo "стянул конфиг тача: $cfg"
	fi
	echo "прошивок получено: $pulled из 6 (GPU)"
fi

# ---------------------------------------------------------------- UEFI (если задан EXTRACT)
say "Шаг 7/8: UEFI для davinci"
UEDIR="$KERNEL/firmware/davinci/uefi"
if [ ! -f "$UEDIR/SILICIUM_UEFI.fd" ] && [ "$PREBUILT" = "1" ]; then
	# Готовый UEFI (Mu-Silicium, сообщество; EDK2 BSD) может лежать в релизе репозитория
	# рядом с prebuilt-ядром — забираем, если есть; нет — собираем локально ниже как обычно.
	say "prebuilt: пробую скачать готовый UEFI (Mu-Silicium) из релиза..."
	if [ -n "${PREBUILT_TAG:-}" ]; then
		PB_UEFI_BASE="https://github.com/flinchiks6/mi9t-hackios/releases/download/$PREBUILT_TAG"
	else
		PB_UEFI_BASE="https://github.com/flinchiks6/mi9t-hackios/releases/latest/download"
	fi
	if [ "$DRY_RUN" = "1" ]; then
		for f in SILICIUM_UEFI.fd BootShim.bin device-tree.dtb; do echo "[dry-run] curl -fsSL -o $UEDIR/$f $PB_UEFI_BASE/$f"; done
	else
		mkdir -p "$UEDIR"; PB_UEFI_OK=1
		for f in SILICIUM_UEFI.fd BootShim.bin device-tree.dtb; do
			curl -fsSL -o "$UEDIR/$f" "$PB_UEFI_BASE/$f" || PB_UEFI_OK=0
		done
		if [ "$PB_UEFI_OK" = "1" ] && [ -s "$UEDIR/SILICIUM_UEFI.fd" ] && [ -s "$UEDIR/BootShim.bin" ] && [ -s "$UEDIR/device-tree.dtb" ]; then
			echo "prebuilt UEFI установлен в $UEDIR — локальная сборка Mu-Silicium пропущена"
		else
			warn "готового UEFI в релизе пока нет — соберём локально (нужен XBL_EXTRACT, шаг 5 гайда)"
			rm -f "$UEDIR/SILICIUM_UEFI.fd" "$UEDIR/BootShim.bin" "$UEDIR/device-tree.dtb"
		fi
	fi
fi
if [ -f "$UEDIR/SILICIUM_UEFI.fd" ]; then
	echo "UEFI готов: $UEDIR"
elif [ -n "${XBL_EXTRACT:-}" ] && [ -d "${XBL_EXTRACT:-}" ]; then
	MU="$WORK/mu-silicium"
	# apply.sh сам клонирует Mu-Silicium в $MU (полный клон + checkout BASE + подмодули)
	# и отказывается работать в существующем каталоге — заранее не клонируем (прежний
	# depth-1 клон установщика и ломал шаг, и давал не ту ревизию). Остатки от прошлых
	# запусков сносим: это генерируемый клон в work/, сюда доходим, только если UEFI ещё не собран.
	if [ -d "$MU/Binaries/davinci" ]; then
		echo "Mu-Silicium уже применён под davinci ($MU/Binaries/davinci есть) — apply.sh пропускаю"
	elif [ -e "$MU" ]; then
		warn "уже есть $MU без Binaries/davinci — удаляю перед apply.sh (он требует отсутствующий каталог)"
		run rm -rf "$MU"
		run bash "$BOARD/uefi/apply.sh" "$MU" "$XBL_EXTRACT"
	else
		run bash "$BOARD/uefi/apply.sh" "$MU" "$XBL_EXTRACT"
	fi
	# сборке Mu-Silicium нужны системные пакеты (setup_env.sh upstream) и pip-пакеты
	# из его pip-requirements.txt (coloredlogs, edk2-pytool-* — без них build_uefi.py
	# падает с ModuleNotFoundError). Ставим лениво, только когда UEFI собирается.
	if [ "$FAMILY" = "debian" ]; then
		# shellcheck disable=SC2086
		run $SUDO apt-get install -y -q mono-devel nasm gcc-aarch64-linux-gnu
	elif [ "$FAMILY" = "arch" ]; then
		# shellcheck disable=SC2086
		run $SUDO pacman -S --needed --noconfirm mono nasm aarch64-linux-gnu-gcc
	else
		warn "поставь пакеты для сборки Mu-Silicium своим пакетным менеджером: mono-devel, nasm, gcc-aarch64-linux-gnu"
	fi
	MUVENV="$WORK/mu-venv"
	if [ ! -x "$MUVENV/bin/python" ]; then
		run python3 -m venv "$MUVENV"
	fi
	run "$MUVENV/bin/pip" install -q -r "$MU/pip-requirements.txt"
	run_in "$MU" env PATH="$MUVENV/bin:$PATH" CLANGPDB_AARCH64_PREFIX=aarch64-linux-gnu- PAYLOAD_BASE=0x1F8C00000 "$MUVENV/bin/python" build_uefi.py -d davinci -r RELEASE
	run mkdir -p "$UEDIR"
	run cp "$MU/Build/davinciPkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd" "$MU/BootShim/BootShim.bin" "$UEDIR/"
	run cp "$MU/Resources/DTBs/davinci.dtb" "$UEDIR/device-tree.dtb"
else
	warn "UEFI не собран: нужен вывод UEFIReader по xbl твоего телефона."
	warn "Дальше: сделай EXTRACT по docs/BUILD-27.md (шаг 5), затем запусти:"
	warn "  XBL_EXTRACT=/path/to/extract $REPO/scripts/install.sh"
fi

# ---------------------------------------------------------------- сборка ядра и системы
say "Шаг 8/8: сборка ядра, загрузчика и образа системы (25-60 минут)"
# theos ставим git-клоном в ~/theos, а каталога toolchain/linux/iphone в клоне нет
# (тулчейн ставится отдельным инсталлятором theos). upstream kernel/env.sh без явно
# заданного THEOS уводит THEOS в darwin-renoir/build-tools/theos, где SDK нет, и
# сборка падает на "no iPhoneOS16.5.sdk at .../darwin-renoir/...". Задаём явно (как в CI).
export THEOS="$THEOS_DIR"
export DARWIN_SDK="$THEOS_DIR/sdks/iPhoneOS16.5.sdk"
if [ -d /usr/lib/llvm-20/bin ]; then
	export XNU_CLANG_DIR=/usr/lib/llvm-20/bin
	# mk-mesa.sh (meson) и Makefile Metal зовут llvm-ar/llvm-ranlib/llvm-strip без версии,
	# а пакет llvm-20 кладёт их в /usr/lib/llvm-20/bin (не в PATH) — даём симлинки в ~/.local/bin
	if [ "${DRY_RUN:-0}" != "1" ]; then
		mkdir -p "$HOME/.local/bin"
		for t in ar ranlib strip objdump nm objcopy; do
			if [ -x "/usr/lib/llvm-20/bin/llvm-$t" ] && ! command -v "llvm-$t" >/dev/null 2>&1; then
				ln -sf "/usr/lib/llvm-20/bin/llvm-$t" "$HOME/.local/bin/llvm-$t"
			fi
		done
	fi
	export PATH="$HOME/.local/bin:$PATH"
fi
if [ "$SKIP_BUILD" = "1" ]; then
	warn "--skip-build: сборку пропускаю. Команда: (cd $KERNEL && scripts/davinci.sh build)"
	[ "$JB_ENABLED" = "1" ] && warn "--jb с --skip-build не работает: JB собирается внутри сборки образов. Запусти без --skip-build"
elif [ "$PREBUILT" = "1" ]; then
	prepare_jb
	# Быстрый путь: ядро, загрузчик и Metal-плагин — готовым релизом репозитория
	# (собраны CI из открытых исходников: XNU BSD, Metal — Hakios/Mesa).
	# Образы из IPSW (inj26/strip/root26/system) собираются локально как обычно:
	# файлов Apple в релизе нет и быть не может.
	say "prebuilt: качаю готовые ядро, загрузчик и Metal из релиза..."
	PB_TAR="$WORK/davinci-prebuilt.tar.gz"; PB_OK=1
	if [ -n "${PREBUILT_TAG:-}" ]; then
		PB_URL="https://github.com/flinchiks6/mi9t-hackios/releases/download/$PREBUILT_TAG/davinci-prebuilt.tar.gz"
	else
		PB_URL="https://github.com/flinchiks6/mi9t-hackios/releases/latest/download/davinci-prebuilt.tar.gz"
	fi
	if ! run curl -fsSL -o "$PB_TAR" "$PB_URL"; then PB_OK=0; fi
	if [ "$PB_OK" = "1" ] && [ "$DRY_RUN" != "1" ]; then
		PB_TMP=$(mktemp -d)
		tar -xzf "$PB_TAR" -C "$PB_TMP" || PB_OK=0
		if [ "$PB_OK" = "1" ]; then
			for f in mach.development.bcm2837 loader-davinci.efi HakiosMetal; do
				[ -f "$PB_TMP/$f" ] || PB_OK=0
			done
		fi
		if [ "$PB_OK" = "1" ] && [ -f "$PB_TMP/SHA256SUMS" ]; then
			(cd "$PB_TMP" && sha256sum -c SHA256SUMS >/dev/null) || die "prebuilt: SHA256SUMS не сошёлся — релиз битый или подменён, остановился"
		fi
		if [ "$PB_OK" = "1" ]; then
			mkdir -p "$WORK/xnu-12377-hakios/BUILD/obj" "$KERNEL/arch/arm64/boot" "$IOS_DIR/obj"
			install -m 0644 "$PB_TMP/mach.development.bcm2837" "$WORK/xnu-12377-hakios/BUILD/obj/mach.development.bcm2837"
			install -m 0644 "$PB_TMP/loader-davinci.efi" "$KERNEL/arch/arm64/boot/loader-davinci.efi"
			install -m 0644 "$PB_TMP/HakiosMetal" "$IOS_DIR/obj/HakiosMetal"
			echo "prebuilt установлен: ядро, loader-davinci.efi, HakiosMetal — компиляции ядра и Metal пропущены"
		fi
		rm -rf "$PB_TMP"
	fi
	if [ "$PB_OK" != "1" ]; then
		warn "prebuilt не скачался (релиз ещё не опубликован?) — собираю из исходников как обычно"
		prepare_resident
		run_in "$KERNEL" ./scripts/davinci.sh build
	else
		# Пакет устройства (board() в davinci.sh) — нужен bench/root26
		if [ ! -f "$KERNEL/arch/arm64/boot/dts/davinci/board.dts" ]; then
			run_in "$KERNEL" ./tools/device.py add davinci --from https://github.com/Pistachio-Project/hakios-davinci
		fi
		# strip_cache из davinci.sh — копия логики (dyld cache без PAC, один раз на IPSW)
		if [ ! -f "$IOS_DIR/dyld-strip/.done" ]; then
			say "prebuilt: strip dyld shared cache (один раз)"
			if [ "$DRY_RUN" = "1" ]; then
				echo "[dry-run] pacstrip cache + fips26 check"
			else
				(
					cd "$KERNEL"
					cc -O2 -o arch/arm64/tools/pacstrip arch/arm64/tools/pacstrip.c -lcrypto
					rm -rf "$IOS_DIR/dyld-strip"; mkdir -p "$IOS_DIR/dyld-strip"
					c=()
					for f in "$IOS_DIR"/dyld/dyld_shared_cache_arm64e{,.[0-9]*}; do
						case "$f" in *.symbols | *.atlas | *.map) ;; *) [ -f "$f" ] && c+=("$f") ;; esac
					done
					arch/arm64/tools/pacstrip cache "$IOS_DIR/dyld-strip" "${c[@]}"
					python3 darwin/tools/fips26.py "$IOS_DIR/dyld-strip" AE2C707EB9149A03BA76C9B332CA5C2FBF758191271C221E28EACA40D8065C18 F0BBB5196E13FC74FEF80014965B915B0882AD557535BCAA07E34BA4959771D1
					touch "$IOS_DIR/dyld-strip/.done"
				)
			fi
		fi
		run_in "$KERNEL" bash darwin/userland/inj26.sh
		run_in "$KERNEL" env BOARD=davinci EDRSERVER=1 bash darwin/userland/root26-darwin.sh
	fi
	run_in "$KERNEL" ./scripts/davinci.sh system
else
	prepare_jb
	prepare_resident
	run_in "$KERNEL" ./scripts/davinci.sh build
	run_in "$KERNEL" ./scripts/davinci.sh system
fi

# ---------------------------------------------------------------- итог
say "Итоговая проверка окружения"
bash "$REPO/scripts/check-env.sh" || true

cat <<EOF

========================================================================
 АВТОМАТИЧЕСКАЯ ЧАСТЬ ГОТОВА. Скрипт ничего не писал в телефон
 и не создавал раздел. Осталось сделать вручную (по порядку):

 1) ПОЛНЫЙ БЭКАП телефона.
 2) Создать раздел darwin (24 ГиБ) и файл firmware/davinci/darwin.json
    в каталоге ядра. Как: docs/BUILD-27.md, шаг 6 (или docs/NEWBIE.md, п.5).
 3) Записать систему в раздел (команду выше напечатал davinci.sh system;
    телефон в Android с adb root):
      cd $KERNEL
      DARWIN_WRITE=yes python3 darwin/tools/darwin-write.py write $IOS_DIR/system27-full.apfs 0
 4) Первый запуск (телефон по USB 2.0, SIM лучше вынуть):
      scripts/davinci.sh run
    Сессия — 900 секунд, потом телефон сам вернётся в Android.

 5) Опционально: загрузка без ПК (телефон сам грузит iOS при включении;
    Android до отката с ПК недоступен):
      ./scripts/persistent.sh --dry-run   (сначала посмотреть план)
    Подробно: docs/BUILD-27.md, «Постоянная загрузка без ПК».

 Если на шагах 6-7 выше были ВНИМАНИЕ про прошивки/UEFI — закрой их
 по docs/BUILD-27.md и просто перезапусти этот скрипт: он докачает
 и дособирает только недостающее.
========================================================================
EOF

if [ "$JB_ENABLED" = "1" ]; then
	echo ""
	echo "JB включён: в системе должны быть Sileo, ElleKit и TrollStore. Если после первого запуска их нет — смотри лог загрузки (jb-boot) и docs/BUILD-27.md, раздел «Джейлбрейк (опциональный)»."
fi
