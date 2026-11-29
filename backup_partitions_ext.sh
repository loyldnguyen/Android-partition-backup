#!/system/bin/sh
# =============================================================================
#  backup_partitions_ext.sh - extended READ-ONLY partition backup for Android
#  (Qualcomm / MediaTek / Samsung / Tensor / Unisoc; temporary root, Magisk, KernelSU)
#
#  Sao lưu các phân vùng quan trọng / duy nhất của máy (EFS, IMEI, hiệu chuẩn,
#  bootloader, bảng phân vùng GPT) TRƯỚC KHI chạy bất kỳ script root nào.
#  Script chỉ ĐỌC, không ghi gì vào phân vùng.
#
#  Usage (as root):
#    su -c sh backup_partitions_ext.sh            # essential set (recommended)
#    su -c sh backup_partitions_ext.sh --full     # + bootloader/firmware/boot chain
#  Options:
#    --full            back up every partition except userdata/super/metadata/cache,
#                      up to --max-size each
#    --max-size MB     size limit per partition in --full mode (default 512)
#    --out DIR         output base directory (default /sdcard/Download)
#    --tar             also pack the result into one .tar
#    -h | --help
# =============================================================================

MODE=essential
MAX_MB=512
OUT_BASE="${OUT_BASE:-/sdcard/Download}"
MAKE_TAR=0

# Partitions that hold data unique to THIS device (cannot be downloaded anywhere).
# Names that do not exist on a device are simply skipped.
ESSENTIAL="\
persist persistbak modemst1 modemst2 fsg fsc devinfo ssd secdata keystore frp cdt \
oem_stanvbk oem_dycnvbk \
nvram nvdata nvcfg protect1 protect2 protect_f protect_s proinfo seccfg \
efs sec_efs cpefs efs_backup efs_factory modem_userdata \
prodnv miscdata l_fixnv1 l_fixnv2 l_runtimenv1 l_runtimenv2 wcnfixnv1 wcnruntimenv1"
#  Qualcomm : persist, modemst1/2, fsg, fsc (EFS / IMEI), devinfo, ssd, secdata, ...
#  MediaTek : nvram, nvdata, nvcfg, protect1/2 (protect_f/s), proinfo, seccfg
#  Samsung / Google Tensor : efs, sec_efs, cpefs, efs_backup, efs_factory, modem_userdata
#  Unisoc   : prodnv, miscdata, l_fixnv*, l_runtimenv*, wcn*nv1
# Never backed up: huge, user data or pointless to restore on their own.
EXCLUDE="userdata super metadata cache rawdump"

while [ $# -gt 0 ]; do
  case "$1" in
    --full) MODE=full ;;
    --max-size) MAX_MB="$2"; shift ;;
    --out) OUT_BASE="$2"; shift ;;
    --tar) MAKE_TAR=1 ;;
    -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
  shift
done

case "$MAX_MB" in ''|*[!0-9]*) echo "--max-size must be a number (MB)"; exit 1 ;; esac

if [ "${SKIP_ROOT_CHECK:-0}" != 1 ] && [ "$(id -u)" != "0" ]; then
  echo "Need root. Run: su -c sh $0"
  exit 1
fi

# ---------------------------------------------------------------- locate devices
BYNAME="${BYNAME_DIR:-}"
if [ -z "$BYNAME" ]; then
  for d in /dev/block/by-name /dev/block/bootdevice/by-name \
           /dev/block/platform/*/by-name /dev/block/platform/*/*/by-name; do
    [ -d "$d" ] && BYNAME="$d" && break
  done
fi
[ -n "$BYNAME" ] && [ -d "$BYNAME" ] || { echo "by-name directory not found"; exit 1; }
SYS_BLOCK="${SYS_BLOCK:-/sys/class/block}"

prop() { getprop "$1" 2>/dev/null; }
in_list() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }

# size of a block device in bytes (0 if unknown)
dev_size() {
  _n="$(basename "$(readlink -f "$1")")"
  if [ -r "$SYS_BLOCK/$_n/size" ]; then
    echo $(( $(cat "$SYS_BLOCK/$_n/size") * 512 ))
  elif command -v blockdev >/dev/null 2>&1; then
    blockdev --getsize64 "$1" 2>/dev/null || echo 0
  else
    echo 0
  fi
}

free_bytes() {
  df -k "$1" 2>/dev/null | awk 'NR>1 {v=$4} END {print (v==""?0:v)*1024}'
}

# ---------------------------------------------------------------- output dir
MODEL="$(prop ro.product.model | tr ' /' '__')"
STAMP="$(date +%Y%m%d_%H%M%S)"
OUT="$OUT_BASE/partition_backup_${MODEL:-device}_${STAMP}"
mkdir -p "$OUT/gpt" || { echo "Cannot create $OUT"; exit 1; }
LOG="$OUT/backup.log"
log() { echo "$*"; echo "$*" >> "$LOG"; }

{
  echo "model=$(prop ro.product.model)"
  echo "brand=$(prop ro.product.brand)"
  echo "device=$(prop ro.product.device)"
  echo "soc=$(prop ro.soc.model)"
  echo "build=$(prop ro.build.display.id)"
  echo "fingerprint=$(prop ro.build.fingerprint)"
  echo "security_patch=$(prop ro.build.version.security_patch)"
  echo "slot=$(prop ro.boot.slot_suffix)"
  echo "kernel=$(uname -r)"
  echo "mode=$MODE"
  echo "date=$STAMP"
} > "$OUT/info.txt"

log "Output: $OUT  (mode: $MODE)"

# ---------------------------------------------------------------- partition map
log "Writing partition map..."
{
  printf '%-28s %-22s %s\n' NAME DEVICE BYTES
  for l in "$BYNAME"/*; do
    [ -e "$l" ] || continue
    printf '%-28s %-22s %s\n' "$(basename "$l")" "$(readlink -f "$l")" "$(dev_size "$l")"
  done
} > "$OUT/partitions.txt"

# ---------------------------------------------------------------- GPT of every disk
# Primary GPT (start of disk) and backup GPT (end of disk), 64 KiB each - enough
# for 512- and 4096-byte sectors. Lets a technician rebuild a wiped partition table.
log "Saving GPT headers..."
for s in "$SYS_BLOCK"/sd[a-z] "$SYS_BLOCK"/mmcblk[0-9]; do
  [ -e "$s/size" ] || continue
  disk="$(basename "$s")"
  dev="/dev/block/$disk"
  [ -n "${DEV_DIR:-}" ] && dev="$DEV_DIR/$disk"
  [ -e "$dev" ] || continue
  bytes=$(( $(cat "$s/size") * 512 ))
  blocks=$(( bytes / 4096 ))
  [ "$blocks" -gt 32 ] || continue
  dd if="$dev" of="$OUT/gpt/${disk}_head.bin" bs=4096 count=16 2>/dev/null &&
  dd if="$dev" of="$OUT/gpt/${disk}_tail.bin" bs=4096 skip=$(( blocks - 16 )) count=16 2>/dev/null &&
    log "  OK    gpt $disk ($bytes bytes disk)" || log "  FAIL  gpt $disk"
done

# ---------------------------------------------------------------- choose partitions
LIST=""
for l in "$BYNAME"/*; do
  [ -e "$l" ] || continue
  n="$(basename "$l")"
  base="${n%_a}"; base="${base%_b}"
  in_list "$base" "$EXCLUDE" && continue
  if [ "$MODE" = essential ]; then
    in_list "$n" "$ESSENTIAL" || in_list "$base" "$ESSENTIAL" || continue
  fi
  LIST="$LIST $n"
done

# ---------------------------------------------------------------- dump + verify
: > "$OUT/SHA256SUMS"
DONE=0; FAIL=0; SKIP=0
MAX_BYTES=$(( MAX_MB * 1024 * 1024 ))
for n in $LIST; do
  dev="$BYNAME/$n"
  size="$(dev_size "$dev")"
  if [ "$MODE" = full ] && ! in_list "$n" "$ESSENTIAL" && [ "$size" -gt "$MAX_BYTES" ]; then
    log "  skip  $n ($size bytes > --max-size ${MAX_MB}MB)"; SKIP=$((SKIP + 1)); continue
  fi
  free="$(free_bytes "$OUT")"
  if [ "$free" -gt 0 ] && [ "$size" -gt 0 ] && [ "$size" -ge "$free" ]; then
    log "  FAIL  $n (not enough free space: need $size, have $free)"; FAIL=$((FAIL + 1)); continue
  fi
  if ! dd if="$dev" of="$OUT/$n.img" bs=1048576 2>/dev/null; then
    log "  FAIL  $n (cannot read - blocked by SELinux / permissions?)"
    rm -f "$OUT/$n.img"; FAIL=$((FAIL + 1)); continue
  fi
  h_img="$(sha256sum "$OUT/$n.img" | cut -d' ' -f1)"
  h_dev="$(sha256sum "$dev" | cut -d' ' -f1)"
  if [ "$h_img" != "$h_dev" ]; then
    log "  FAIL  $n (checksum mismatch, partition may be changing)"; FAIL=$((FAIL + 1)); continue
  fi
  echo "$h_img  $n.img" >> "$OUT/SHA256SUMS"
  log "  OK    $n ($(ls -l "$OUT/$n.img" | awk '{print $5}') bytes)"
  DONE=$((DONE + 1))
done
( cd "$OUT/gpt" 2>/dev/null && for f in *.bin; do [ -e "$f" ] && sha256sum "$f"; done ) | sed 's#  #  gpt/#' >> "$OUT/SHA256SUMS"

# ---------------------------------------------------------------- restore notes
cat > "$OUT/RESTORE_NOTES.txt" <<'EOF'
READ BEFORE RESTORING ANYTHING
- These images belong to THIS device only. Never flash them on another device,
  and never share them (they contain IMEI, MAC addresses, calibration, FRP data).
- Verify first:  sha256sum -c SHA256SUMS
- Restore only what is broken. Usually that is EFS (modemst1, modemst2, fsg, fsc)
  or persist. Bootloader images (xbl, abl, tz, ...) must match the installed
  firmware version; restoring old ones over newer firmware can hard-brick.
- From a working root shell:  dd if=<name>.img of=/dev/block/by-name/<name>
  (a kernel with Baseband-guard blocks this on purpose - use recovery or a build
  without it). If the device no longer boots, give this folder (gpt/ + images)
  to a technician; with EDL they can rebuild the partition table from gpt/.
EOF

# ---------------------------------------------------------------- pack
if [ "$MAKE_TAR" = 1 ]; then
  if ( cd "$OUT_BASE" && tar -cf "$(basename "$OUT").tar" "$(basename "$OUT")" ) 2>/dev/null; then
    log "Packed: $OUT.tar"
  else
    log "tar not available or failed; folder left as is."
  fi
fi

log ""
log "Done: $DONE saved, $SKIP skipped, $FAIL failed."
log "Saved in: $OUT"
log "NOW copy this folder to a PC / cloud. A copy left on the device is lost with it."
log "Do NOT share these files: they are unique to this device."
[ "$DONE" -gt 0 ] || exit 1
[ "$FAIL" -eq 0 ] || exit 2
exit 0
