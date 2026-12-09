#!/bin/bash
# In the builder container: the Ubuntu image for the MacBook Pro 16-inch, M4 Pro (J616s). Ubuntu's packages, with
# Aurora Silicon's kernel, boot chain, firmware tools, Mesa (GPU) and keyboard backlight service.
# Inputs: /src (this repository), /vendorfw (from mac/20-firmware.sh). Output: /work/out.
set -o errexit -o nounset -o pipefail
. /src/versions.env
out=/work/out
cache=/work/cache
work="$(mktemp -d /tmp/image.XXXXXX)"
rootfs="$work/root"
root_size=12G
root_image_bytes=12884901888
esp_image_bytes=1073741824
trap 'rm -rf "$work"' EXIT
mkdir -p "$out" "$cache"
rm -f "$out"/*

. /src/build/aurora-repo.sh
aurora_repo "$DEBIAN_AURORA_RELEASE" "$DEBIAN_AURORA_URL" "$DEBIAN_AURORA_SHA256" "$cache" "$work"
mesa=(libgl1-mesa-dri mesa-libgallium mesa-vulkan-drivers libegl-mesa0 libglx-mesa0 libgbm1)

# The Touch ID stack is optional, so the image only carries its packages (ubuntu/install-touchid.sh installs them).
mkdir -p "$work/opt/touchid"
for p in aurora-sep aurora-touchid-rearm aurora-xart fprintd libfprint-2-2 libpam-fprintd; do
  cp "$work/repo/$(filename_of "$p")" "$work/opt/touchid/"
done
(cd "$work/opt/touchid" && sha256sum ./*.deb >SHA256SUMS)
cp /src/ubuntu/install-touchid.sh /src/ubuntu/enroll-touchid.sh /src/ubuntu/collect-logs.sh /src/ubuntu/install-libinput.sh \
  /src/ubuntu/update-aurora.sh "$work/opt/"
mkdir -p "$work/opt/touchid-rollback"

# Aurora's packages win only for the hardware stack and PipeWire (its speaker protection needs the speaker graph in
# its 1.6.9 build); everything else stays Ubuntu's.
cat >"$work/aurora.pref" <<'EOF'
Package: *
Pin: release n=aurora
Pin-Priority: 100

Package: asahi-scripts aura uboot-aurora aurora-* linux-image-*aurora* linux-headers-*aurora* avd-fw speakersafetyd* speakerguardd* alsa-ucm-conf-aurora alsa-utils pipewire* libpipewire-0.3-* libspa-0.2-* gstreamer1.0-pipewire libgl1-mesa-dri mesa-libgallium mesa-vulkan-drivers libegl-mesa0 libglx-mesa0 libgbm1
Pin: release n=aurora
Pin-Priority: 990
EOF
# kdump reserves up to 1 GB at boot for a crash kernel that kexec cannot start on Apple silicon. Only a Recommends
# pulls it in, and its removal fails in a chroot, so it is never installed.
printf 'Package: kdump-tools\nPin: version *\nPin-Priority: -1\n' >"$work/no-kdump.pref"

root_uuid="$(cat /proc/sys/kernel/random/uuid)"
esp_id="$(od -An -N4 -tx4 /dev/urandom | tr -d ' ' | tr a-f A-F)"
esp_uuid="${esp_id:0:4}-${esp_id:4:4}"
cat >"$work/ids.env" <<EOF
ROOT_UUID=$root_uuid
ESP_UUID=$esp_uuid
MESA="${mesa[*]}"
EOF
cp /src/build/configure.sh /src/ubuntu/journald-ubuntu-m4pro.conf /src/ubuntu/pipewire-wait-for-sound.conf "$work/"
cp -r /src/ubuntu/clock-beside-notch@ubuntu-m4pro "$work/"
cp /vendorfw/aop-als-cal.bin "$work/"
# The patched libinput from build/libinput.sh (build/build.sh image runs it first).
cp -r /work/libinput "$work/libinput"

echo "== Root file system"
ubuntu_packages=(ubuntu-minimal ubuntu-standard ubuntu-desktop-minimal gnome-initial-setup network-manager
  grub-efi-arm64-bin grub2-common dracut zstd sudo locales tzdata curl ca-certificates dosfstools e2fsprogs
  btrfs-progs cryptsetup-bin wireless-regdb python3-cryptography liblzfse1 device-tree-compiler
  power-profiles-daemon mesa-utils vulkan-tools)
mmdebstrap --arch=arm64 --variant=apt --components="main restricted universe multiverse" \
  --aptopt='APT::Install-Recommends "true"' \
  --include="$(IFS=,; echo "${ubuntu_packages[*]}")" \
  --setup-hook='mkdir -p "$1/etc/apt/preferences.d"' \
  --setup-hook="copy-in $work/no-kdump.pref /etc/apt/preferences.d" \
  --customize-hook="mkdir -p \"\$1/srv/aurora\" \"\$1/boot/efi\" \"\$1/opt/ubuntu-m4pro\"" \
  --customize-hook="sync-in $work/repo /srv/aurora" \
  --customize-hook="sync-in $work/opt /opt/ubuntu-m4pro" \
  --customize-hook="copy-in $work/configure.sh $work/ids.env $work/aurora.pref $work/journald-ubuntu-m4pro.conf $work/pipewire-wait-for-sound.conf $work/aop-als-cal.bin $work/clock-beside-notch@ubuntu-m4pro $work/libinput /tmp" \
  --customize-hook='chroot "$1" bash /tmp/configure.sh' \
  --customize-hook="mkdir -p \"\$1/boot/efi/vendorfw\" && cp /vendorfw/firmware.cpio /vendorfw/manifest.txt \"\$1/boot/efi/vendorfw/\"" \
  --customize-hook="mkdir -p $work/esp && cp -a \"\$1/boot/efi/.\" $work/esp/ && rm -rf \"\$1\"/boot/efi/*" \
  --customize-hook='rm -rf "$1/srv/aurora" "$1"/tmp/*' \
  "$UBUNTU_SUITE" "$rootfs" "$UBUNTU_MIRROR"

echo "== EFI partition image"
# The Mac's disk has 4096-byte blocks: U-Boot refuses a FAT with another sector size, and macOS cannot mount it.
truncate -s "$esp_image_bytes" "$work/esp.img"
mkfs.vfat -F 32 -S 4096 -s 1 -n EFI -i "$esp_id" "$work/esp.img" >/dev/null
(cd "$work/esp" && mcopy -s -i "$work/esp.img" ./* ::/)
fsck.vfat -n "$work/esp.img"
mdir -/ -i "$work/esp.img" ::/ | grep -vE '^ *$' | head -40

echo "== Root image"
mkfs.ext4 -q -L ubuntu -U "$root_uuid" -d "$rootfs" "$work/root.img" "$root_size"
[ "$(stat -c %s "$work/root.img")" = "$root_image_bytes" ]
kernel="$(ls "$rootfs/boot" | sed -n 's/^vmlinuz-//p' | sort -V | tail -1)"

echo "== Output"
(cd "$work" && sha256sum root.img esp.img >"$out/SHA256SUMS")
gzip -1 -c "$work/esp.img" >"$out/esp.img.gz"
gzip -1 -c "$work/root.img" >"$out/root.img.gz"
(cd "$out" && sha256sum esp.img.gz root.img.gz >SHA256SUMS.gz)
cat >"$out/image.env" <<EOF
ROOT_UUID=$root_uuid
ESP_UUID=$esp_uuid
ROOT_IMAGE_BYTES=$root_image_bytes
ESP_IMAGE_BYTES=$esp_image_bytes
KERNEL=$kernel
DEBIAN_AURORA_RELEASE=$DEBIAN_AURORA_RELEASE
EOF
ls -l "$out"
echo "Built: kernel $kernel, root $root_uuid, EFI $esp_uuid"
