#!/bin/bash
# Steps 6 and 7: the EFI and Linux partitions in the free space that the installer left, then the images. Each mode
# checks the disk layout first and asks for "yes" before it changes the disk.
#
#   sudo bash mac/30-disk.sh partitions   make the two partitions in the free space (and nowhere else)
#   sudo bash mac/30-disk.sh write        write the EFI and root images, read them back and compare
#   sudo bash mac/30-disk.sh esp          write only the EFI image again
#
# macOS renumbers partitions after a restart, so the script finds them by their start byte, which "partitions" saves.
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

esp_bytes=1073741824
# diskutil can put an empty 128 MiB Apple_Boot partition after a new partition, and take it from that size.
apple_boot_bytes=134217728
min_free_bytes=$((${UBUNTU_M4PRO_MIN_FREE_GB:-40} * 1000000000))
block=4194304
state="$work/disk.env"
images="$work/build/out"

# All partitions of the disk: "<start byte> <size> <identifier> <content>", sorted by start.
partitions() {
  local device id
  for device in "$dev/$disk"s*; do
    [ -e "$device" ] || continue
    id="${device##*/}"
    printf '%s %s %s %s\n' "$(field "$id" PartitionMapPartitionOffset)" "$(field "$id" Size)" "$id" \
      "$(field "$id" Content | tr ' ' _)"
  done | sort -n
}
partition_at() { partitions | awk -v start="$1" '$1 == start { print $3 }'; }
check_part() { # <id> <start> <size, or min:<size>> <content>
  local size
  [ "$(field "$1" PartitionMapPartitionOffset)" = "$2" ] || fail "$1 does not start at byte $2"
  size="$(field "$1" Size)"
  case "$3" in
    min:*) [ "$size" -ge "${3#min:}" ] || fail "$1 is smaller than ${3#min:} bytes" ;;
    *) [ "$size" = "$3" ] || fail "$1 is not $3 bytes" ;;
  esac
  [ "$(field "$1" Content)" = "$4" ] || fail "$1 is not of type $4"
}
unmount_if_mounted() {
  if [ -n "$(field "$1" MountPoint 2>/dev/null || true)" ]; then diskutil unmount "$1" >/dev/null; fi
}
read_back() { # <id> <bytes>: SHA-256 of the first <bytes> of the partition
  dd if="$dev/r$1" bs=$block count=$(($2 / block)) 2>/dev/null | shasum -a 256 | cut -d' ' -f1
}
load_state() {
  [ -f "$state" ] || fail "$state is missing; run the partitions mode first"
  # shellcheck source=/dev/null
  . "$state"
  ESP="$(partition_at "$ESP_START")"
  ROOT="$(partition_at "$ROOT_START")"
  [ -n "$ESP" ] && [ -n "$ROOT" ] || fail "no partitions start at bytes $ESP_START and $ROOT_START"
  check_part "$ESP" "$ESP_START" $esp_bytes EFI
  check_part "$ROOT" "$ROOT_START" "min:$ROOT_IMAGE_BYTES" "Linux Filesystem"
}
check_images() {
  [ -f "$images/image.env" ] || fail "no images in $images; run: bash build/build.sh image"
  # shellcheck source=/dev/null
  . "$images/image.env"
  (cd "$images" && shasum -a 256 -c SHA256SUMS.gz) || fail "an image file in $images is damaged"
}

[ "$(id -u)" = 0 ] || fail "run with sudo"
case "${1:-}" in
  partitions)
    [ ! -f "$state" ] || fail "$state exists: the partitions were made already. Use the write mode."
    layout="$(partitions)"
    echo "$layout"
    gaps="$(echo "$layout" | awk -v min="$min_free_bytes" '
      NR > 1 && $1 - end >= min { print end, $1, previous }
      { end = $1 + $2; previous = $3 " " $4 }')"
    [ -n "$gaps" ] || fail "no free space of $((min_free_bytes / 1000000000)) GB or more between partitions"
    [ "$(echo "$gaps" | wc -l | tr -d ' ')" = 1 ] || fail "more than one free space; this script does not guess. Gaps: $gaps"
    read -r free_start free_end previous previous_content <<EOF
$gaps
EOF
    [ "$previous_content" = Apple_APFS ] || fail "the free space follows $previous ($previous_content), not the boot entry's APFS container"
    [ $((free_start % 4096)) = 0 ] && [ $((free_end % 4096)) = 0 ] || fail "the free space is not 4096-byte aligned"
    linux_bytes=$((free_end - free_start - esp_bytes))
    root_image_bytes=12884901888
    [ "$linux_bytes" -gt "$root_image_bytes" ] || fail "the free space is too small"
    diskutil list "$disk"
    confirm "Make a 1 GiB EFI partition and a $((linux_bytes / 1000000000)) GB Linux partition in the free space after $previous (bytes $free_start to $free_end)."
    diskutil addPartition "$previous" %EFI% %noformat% $esp_bytes
    esp="$(partition_at "$free_start")"
    [ -n "$esp" ] || fail "no new partition at byte $free_start"
    check_part "$esp" "$free_start" $esp_bytes EFI
    diskutil addPartition "$esp" "%Linux Filesystem%" %noformat% $linux_bytes
    root_start=$((free_start + esp_bytes))
    root="$(partition_at $root_start)"
    [ -n "$root" ] || fail "no new partition at byte $root_start"
    size="$(field "$root" Size)"
    [ "$size" = $linux_bytes ] || [ "$size" = $((linux_bytes - apple_boot_bytes)) ] ||
      fail "$root is $size bytes, not $linux_bytes"
    check_part "$root" $root_start "min:$root_image_bytes" "Linux Filesystem"
    mkdir -p "$work"
    printf 'ESP_START=%s\nROOT_START=%s\nROOT_IMAGE_BYTES=%s\n' "$free_start" "$root_start" "$root_image_bytes" >"$state"
    [ -z "${SUDO_USER:-}" ] || chown "$SUDO_USER" "$state"
    diskutil list "$disk"
    echo "Partitions: OK (EFI $esp, Linux $root). Saved in $state."
    ;;
  write)
    load_state
    check_images
    [ "$(field "$ROOT" Size)" -ge "$ROOT_IMAGE_BYTES" ] || fail "$ROOT is smaller than root.img"
    unmount_if_mounted "$ESP"
    unmount_if_mounted "$ROOT"
    confirm "Write esp.img to $ESP and root.img to $ROOT (the two new partitions only)."
    gzip -dc "$images/esp.img.gz" | dd of="$dev/r$ESP" bs=$block
    gzip -dc "$images/root.img.gz" | dd of="$dev/r$ROOT" bs=$block
    echo "Reading back and comparing (a few minutes)"
    grep -q "^$(read_back "$ESP" "$ESP_IMAGE_BYTES")  esp.img$" "$images/SHA256SUMS" || fail "$ESP does not match esp.img"
    grep -q "^$(read_back "$ROOT" "$ROOT_IMAGE_BYTES")  root.img$" "$images/SHA256SUMS" || fail "$ROOT does not match root.img"
    echo "Write: OK"
    ;;
  esp)
    load_state
    check_images
    unmount_if_mounted "$ESP"
    confirm "Write esp.img to $ESP (the EFI partition only)."
    gzip -dc "$images/esp.img.gz" | dd of="$dev/r$ESP" bs=$block
    grep -q "^$(read_back "$ESP" "$ESP_IMAGE_BYTES")  esp.img$" "$images/SHA256SUMS" || fail "$ESP does not match esp.img"
    echo "EFI: OK"
    ;;
  *)
    sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
    exit 2
    ;;
esac
