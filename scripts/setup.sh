#!/usr/bin/env bash
# Клонирует нужные upstream-репозитории в work/ (в git они не попадают).
#   ./scripts/setup.sh            реально клонирует (если каталогов нет)
#   DRY_RUN=1 ./scripts/setup.sh  только печатает, что бы сделал
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK="$REPO/work"
KERNEL_URL="https://github.com/Pistachio-Project/hakios-xnu-kernel-davinci"
BOARD_URL="https://github.com/Pistachio-Project/hakios-davinci"

run() {
	if [ "${DRY_RUN:-0}" = "1" ]; then
		echo "[dry-run] $*"
	else
		echo "+ $*"
		"$@"
	fi
}

[ "${DRY_RUN:-0}" = "1" ] || mkdir -p "$WORK"

if [ -d "$WORK/hakios-xnu-kernel-davinci/.git" ]; then
	echo "ядро уже есть: $WORK/hakios-xnu-kernel-davinci"
else
	run git clone --depth 1 -b davinci "$KERNEL_URL" "$WORK/hakios-xnu-kernel-davinci"
fi

if [ -d "$WORK/hakios-davinci/.git" ]; then
	echo "пакет устройства уже есть: $WORK/hakios-davinci"
else
	run git clone --depth 1 -b master "$BOARD_URL" "$WORK/hakios-davinci"
fi

cat <<EOF

Дальше по доке docs/BUILD-27.md:
  1. cd $WORK/hakios-xnu-kernel-davinci && scripts/setup-ubuntu.sh kernel loader phone
  2. export XNU_CLANG_DIR=/usr/lib/llvm-20/bin
  3. Скачай IPSW iPhone12,1_27.2_24B119 и выполни scripts/davinci.sh unpack <IPSW>
  4. Стяни прошивки с телефона в firmware/davinci/fw/ и собери UEFI (шаги 4-5 гайда)
  5. ./scripts/check-env.sh — проверит, что всё на месте
EOF
