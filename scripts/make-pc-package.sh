#!/usr/bin/env bash
# make-pc-package.sh — PC-пакет прошивки davinci НЕ для рекавери и БЕЗ сборки iOS.
#
# Собирает готовые артефакты (persistent boot.img + system.apfs + GPT + стоковый boot
# для отката) в один каталог/архив с манифестом и sha256sums. Дальше этот пакет
# прошивает и восстанавливает десктопное приложение (app/) по adb/fastboot с ПК:
# разметка GPT, очистка userdata при необходимости, запись boot/system, откат на Android.
#
# Использование:
#   ./scripts/make-pc-package.sh
#   ./scripts/make-pc-package.sh --boot-img=work/persistent/uefi-boot.img \
#       --system=work/ios27/system27-full.apfs --stock-boot=work/persistent/backup-*/boot.img
#   ./scripts/make-pc-package.sh --tar            # дополнительно HackiOS-davinci-pc.tar
#   ./scripts/make-pc-package.sh --tar --no-gpt --no-stock-boot
#                                                   # ПУБЛИЧНЫЙ пакет: только payload (boot.img + system.apfs).
#                                                   # Стоковый boot и GPT приложение берёт из бэкапов самого
#                                                   # телефона пользователя и генерирует новую GPT из них.
#   ./scripts/make-pc-package.sh --out=/path/to/HackiOS-davinci-pc
#   ./scripts/make-pc-package.sh --no-gpt         # пакет без разметки GPT (раздел darwin уже должен быть)
#
# Выход по умолчанию: work/pc-flash/HackiOS-davinci-pc/ (+ .tar при --tar).
# Подробности: app/README.md, docs/BUILD-27.md, docs/RESTORE.md.

set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK="$REPO/work"
IOS_DIR="$WORK/ios27"

DRY_RUN=${DRY_RUN:-0}
BOOT_IMG=""
SYSTEM_IMG=""
STOCK_BOOT=""
OUT_DIR="$WORK/pc-flash/HackiOS-davinci-pc"
MAKE_TAR=0
NO_GPT=0
NO_STOCK_BOOT=0
HAVE_GPT=0
GPT_HEAD=""
GPT_TAIL=""
for a in "$@"; do
	case "$a" in
	--dry-run) DRY_RUN=1 ;;
	--tar) MAKE_TAR=1 ;;
	--no-gpt) NO_GPT=1 ;;
	--no-stock-boot) NO_STOCK_BOOT=1 ;;
	--gpt-head=*) GPT_HEAD="${a#--gpt-head=}" ;;
	--gpt-tail=*) GPT_TAIL="${a#--gpt-tail=}" ;;
	--boot-img=*) BOOT_IMG="${a#--boot-img=}" ;;
	--system=*) SYSTEM_IMG="${a#--system=}" ;;
	--stock-boot=*) STOCK_BOOT="${a#--stock-boot=}" ;;
	--out=*) OUT_DIR="${a#--out=}" ;;
	--help | -h)
		sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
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
need_file() {
	if [ ! -s "$1" ]; then
		if [ "$DRY_RUN" = "1" ]; then warn "нет файла: $1 — $2"; else die "нет файла: $1 — $2"; fi
	fi
}
fsize() { stat -c %s "$1" 2>/dev/null || echo 0; }
fhash() { sha256sum -- "$1" | cut -d' ' -f1; }

# Генератор новой GPT из стоковых дампов (та же логика, что gen_gpt_new в make-flashable.sh):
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

# ---------------------------------------------------------------- входы
say "make-pc-package: PC-пакет davinci (без сборки, не TWRP-zip)"
need_file "$BOOT_IMG" "собери persistent-образ: ./scripts/persistent.sh --img-only"
need_file "$SYSTEM_IMG" "собери образ системы: ./scripts/install.sh (или davinci.sh system)"
if [ -s "$BOOT_IMG" ] && [ "$DRY_RUN" != "1" ]; then
	[ "$(head -c 8 "$BOOT_IMG")" = "ANDROID!" ] || die "$BOOT_IMG не выглядит как Android boot.img (нет magic ANDROID!) — нужен именно uefi-boot.img из persistent.sh"
fi
echo "boot:   $BOOT_IMG ($(fsize "$BOOT_IMG") байт)"
echo "system: $SYSTEM_IMG ($(fsize "$SYSTEM_IMG") байт)"
if [ "$(fsize "$SYSTEM_IMG" 2>/dev/null || echo 0)" -gt $((20 * 1024 * 1024 * 1024)) ]; then
	warn "system-образ больше 20 ГиБ — в раздел darwin (24 ГиБ) он целиком не влезет"
fi

# стоковый boot для отката: явный или свежий из бэкапов persistent.sh
if [ "$NO_STOCK_BOOT" = "1" ] && [ -z "$STOCK_BOOT" ]; then
	echo "стоковый boot: пропущен (--no-stock-boot)"
elif [ -z "$STOCK_BOOT" ]; then
	for cand in "$WORK"/persistent/backup-*/boot.img "$WORK"/persistent/backup-*/boot_*.img; do
		[ -s "$cand" ] && STOCK_BOOT="$cand"
	done
	[ -n "$STOCK_BOOT" ] && echo "stock boot (авто): $STOCK_BOOT" || warn "стоковый boot не нашёл (work/persistent/backup-*/) — в пакете не будет stock-boot.img; укажи вручную: --stock-boot=FILE"
fi
[ -n "$STOCK_BOOT" ] && need_file "$STOCK_BOOT" "стоковый boot.img для отката"

if [ "$NO_GPT" != "1" ] && [ -s "$GPT_HEAD" ] && [ -s "$GPT_TAIL" ]; then
	HAVE_GPT=1
	echo "GPT:    $GPT_HEAD + $GPT_TAIL (разметка вшивается в пакет)"
else
	warn "дампы стоковой GPT не нашёл или задан --no-gpt — пакет без разметки (нужен уже созданный раздел darwin): $GPT_HEAD / $GPT_TAIL"
fi

# ---------------------------------------------------------------- пакет
say "упаковываю PC-пакет в $OUT_DIR"
if [ "$DRY_RUN" = "1" ]; then
	echo "[dry-run] mkdir -p $OUT_DIR; cp boot/system/stock/gpt; sha256sums.txt; manifest.txt"
else
	mkdir -p "$OUT_DIR"
	cp "$BOOT_IMG" "$OUT_DIR/boot.img"
	cp "$SYSTEM_IMG" "$OUT_DIR/system.apfs"
	[ -n "$STOCK_BOOT" ] && cp "$STOCK_BOOT" "$OUT_DIR/stock-boot.img"
	if [ "$HAVE_GPT" = "1" ]; then
		cp "$GPT_HEAD" "$OUT_DIR/gpt-head.bin"
		cp "$GPT_TAIL" "$OUT_DIR/gpt-tail.bin"
		gen_gpt_new "$GPT_HEAD" "$GPT_TAIL" "$OUT_DIR/gpt-head-new.bin" "$OUT_DIR/gpt-tail-new.bin"
	fi
	{
		printf '%s  %s\n' "$(fhash "$OUT_DIR/boot.img")" "boot.img"
		printf '%s  %s\n' "$(fhash "$OUT_DIR/system.apfs")" "system.apfs"
		[ -s "$OUT_DIR/stock-boot.img" ] && printf '%s  %s\n' "$(fhash "$OUT_DIR/stock-boot.img")" "stock-boot.img"
		if [ "$HAVE_GPT" = "1" ]; then
			for f in gpt-head.bin gpt-tail.bin gpt-head-new.bin gpt-tail-new.bin; do
				printf '%s  %s\n' "$(fhash "$OUT_DIR/$f")" "$f"
			done
		fi
	} > "$OUT_DIR/sha256sums.txt"
	cat > "$OUT_DIR/manifest.txt" <<EOF
device=davinci
format=hackios-pc-package-v1
boot.img=$(fsize "$OUT_DIR/boot.img")
system.apfs=$(fsize "$OUT_DIR/system.apfs")
stock-boot.img=$([ -s "$OUT_DIR/stock-boot.img" ] && fsize "$OUT_DIR/stock-boot.img" || echo missing)
gpt=$([ "$HAVE_GPT" = "1" ] && echo embedded-33 || echo none)
darwin_first=9013248
darwin_last=15304698
userdata_new_last=9013247
source_boot=$BOOT_IMG
source_system=$SYSTEM_IMG
source_stock_boot=${STOCK_BOOT:-none}
source_gpt_head=$GPT_HEAD
source_gpt_tail=$GPT_TAIL
EOF
	cat > "$OUT_DIR/README.txt" <<'EOF'
HackiOS davinci — PC-пакет (НЕ TWRP-zip). Содержимое:
- boot.img       persistent-образ iOS (прошивается приложением с ПК и пишется в boot);
- system.apfs    образ системы iOS (пишется в раздел darwin);
- stock-boot.img стоковый Android boot для отката (если в пакете есть; приложение предпочитает boot из бэкапов телефона);
- gpt-*.bin      стоковая GPT и 33-записная (если в пакете есть разметка; иначе приложение генерирует новую GPT из дампов бэкапов телефона);
- sha256sums.txt контрольные суммы всех файлов пакета;
- manifest.txt   описание пакета.

Пакет НЕ собирается приложением и НЕ ставится через Install в рекавери:
его открывает десктопное приложение mi9t-hackios (app/), которое само с ПК по
adb/fastboot: проверит пакет и телефон, снимет бэкапы разделов в отдельную папку,
применит разметку GPT, при необходимости очистит userdata, запишет boot+system
и так же восстановит Android из бэкапов разделов телефона. Файлы пакета держать вместе.
EOF
fi

TAR_PATH=""
if [ "$MAKE_TAR" = "1" ]; then
	TAR_PATH="$(dirname "$OUT_DIR")/$(basename "$OUT_DIR").tar"
	say "архивирую в $TAR_PATH"
	if [ "$DRY_RUN" != "1" ]; then
		tar -cf "$TAR_PATH" -C "$(dirname "$OUT_DIR")" "$(basename "$OUT_DIR")"
	fi
fi

echo
echo "========================================================================"
echo " ГОТОВО: PC-пакет: $OUT_DIR"
[ -n "$TAR_PATH" ] && echo " архив:           $TAR_PATH"
echo " Дальше: открой приложение mi9t-hackios, во вкладке «Архив и бэкапы» укажи"
echo " этот каталог (или .tar); plan прошивки сам снимет бэкапы телефона — жми «Прошить всё с ПК»."
echo "========================================================================"
