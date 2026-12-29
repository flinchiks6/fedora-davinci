#!/usr/bin/env bash
# Проверяет окружение под сборку iOS 27 на davinci (docs/BUILD-27.md).
# Ничего не меняет. Exit 1, если не хватает обязательного; предупреждения — отдельно.
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK="$REPO/work"
KERNEL="$WORK/hakios-xnu-kernel-davinci"
IOS="$REPO/work/ios27"
FAIL=0

ok()   { echo "OK   $*"; }
miss() { echo "FAIL $*"; FAIL=1; }
warn() { echo "WARN $*"; }

echo "== Система"
[ "$(uname -s)" = "Linux" ] && ok "Linux" || miss "нужен Linux (хост сборки)"
[ "$(uname -m)" = "x86_64" ] && ok "x86_64" || warn "архитектура $($uname -m): upstream собирает на x86_64"
if [ -r /etc/os-release ]; then
	# shellcheck disable=SC1091
	. /etc/os-release 2>/dev/null || true
	case " ${ID:-} ${ID_LIKE:-} " in
	*" ubuntu "* | *" debian "*) ok "база системы ${PRETTY_NAME:-$ID}: setup-ubuntu.sh встанет нативно" ;;
	*) warn "хост не Debian/Ubuntu (${PRETTY_NAME:-${ID:-неизвестно}}): setup-ubuntu.sh нативно не встанет — собирай в Distrobox Ubuntu (docs/BUILD-27.md, шаг 2)" ;;
	esac
fi
RAM_MB=$(awk '/MemTotal/{printf "%d", $2/1024}' /proc/meminfo 2>/dev/null || echo 0)
[ "${RAM_MB:-0}" -ge 8192 ] && ok "RAM ~${RAM_MB} MB" || warn "RAM мало (${RAM_MB} MB), upstream хочет 8+ ГБ"
FREE_G=$(df -P "$REPO" 2>/dev/null | awk 'NR==2{print int($4/1024/1024)}')
[ "${FREE_G:-0}" -ge 50 ] && ok "диск: свободно ~${FREE_G} ГБ" || warn "свободно ~${FREE_G} ГБ, сборке upstream нужно ~50 ГБ"

echo "== Программы (шаг 2 гайда)"
for t in git python3 clang ld.lld make adb fastboot unzip 7z ipsw bison flex; do
	command -v "$t" >/dev/null 2>&1 && ok "$t" || miss "$t — установи (scripts/setup-ubuntu.sh ставит часть)"
done
if command -v "${LDID:-ldid}" >/dev/null 2>&1 || [ -x "${THEOS:-$HOME/theos}/toolchain/linux/iphone/bin/ldid" ]; then
	ok "ldid"
else
	miss "ldid (или укажи LDID=path/to/ldid)"
fi
if [ -d "${DARWIN_SDK:-${THEOS:-$HOME/theos}/sdks/iPhoneOS16.5.sdk}" ]; then
	ok "iPhoneOS16.5.sdk (theos)"
else
	miss "iPhoneOS16.5.sdk — github.com/theos/sdks в ~/theos/sdks (или DARWIN_SDK=DIR)"
fi

echo "== Рабочее дерево (шаг 1 гайда)"
[ -d "$KERNEL/.git" ] && ok "ядро: $KERNEL" || miss "нет ядра в work/ — выполни ./scripts/setup.sh"
[ -d "$WORK/hakios-davinci/.git" ] && ok "пакет устройства davinci" || warn "нет work/hakios-davinci (нужен для шага 5 UEFI)"

echo "== Свои материалы: IPSW, прошивки, UEFI, раздел darwin (шаги 3-6)"
[ -f "$IOS/BuildManifest.plist" ] && ok "IPSW распакован: $IOS" || miss "IPSW не распакован в $IOS (davinci.sh unpack)"
FW="$KERNEL/firmware/davinci/fw"
if [ -d "$FW" ]; then
	for f in a630_sqe.fw a618_gmu.bin a615_zap.mdt a615_zap.b00 a615_zap.b01 a615_zap.b02; do
		[ -f "$FW/$f" ] && ok "fw/$f" || miss "fw/$f — стяни с телефона из /vendor/firmware"
	done
else
	miss "нет $FW — стяни прошивки своего телефона (шаг 4 гайда)"
fi
[ -f "$KERNEL/firmware/davinci/uefi/SILICIUM_UEFI.fd" ] && ok "UEFI: SILICIUM_UEFI.fd" || miss "нет UEFI (шаг 5 гайда: Mu-Silicium, PAYLOAD_BASE=0x1F8C00000)"
[ -f "$KERNEL/firmware/davinci/darwin.json" ] && ok "darwin.json" || miss "нет firmware/davinci/darwin.json (шаг 6 гайда)"

echo
if [ "$FAIL" = 0 ]; then
	echo "Всё на месте. Дальше: scripts/davinci.sh build в $KERNEL"
else
	echo "Не хватает обязательного — см. FAIL выше и docs/BUILD-27.md."
fi
exit "$FAIL"
