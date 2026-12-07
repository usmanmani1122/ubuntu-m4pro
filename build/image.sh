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

echo "== Aurora's repository ($DEBIAN_AURORA_RELEASE)"
tarball="$cache/debian-aurora-$DEBIAN_AURORA_RELEASE.tar"
[ -f "$tarball" ] || curl -fL --retry 3 -sS -o "$tarball" "$DEBIAN_AURORA_URL"
echo "$DEBIAN_AURORA_SHA256  $tarball" | sha256sum -c --quiet
mkdir -p "$work/aurora" "$work/repo"
tar -xf "$tarball" -C "$work/aurora"
cp -a "$work/aurora/." "$work/repo/"
rm -f "$work/repo/dists/aurora/InRelease" "$work/repo/dists/aurora/Release.gpg"
packages_file() { cat "$work/aurora"/dists/aurora/main/binary-{arm64,all}/Packages; }
filename_of() { packages_file | awk -v name="Package: $1" '$0 == name, /^$/' | sed -n 's/^Filename: //p' | head -1; }

# Aurora builds on Debian testing. Some of its packages ask for newer libraries than Ubuntu 26.04 has, but they call
# only functions that Ubuntu's versions have. A patched copy of the repository relaxes these constraints only:
# - aurora-audio: wireplumber 0.5.16 (Ubuntu has 0.5.13).
# - alsa-utils, libspa-0.2-modules: libfftw3-single3 3.3.11 (Ubuntu's 3.3.10 exports every fftwf_ symbol they call).
# - Mesa: libdrm2 2.4.134 (Ubuntu's 2.4.131 exports every drm function that Mesa calls).
patch_deb() { # <package> <sed expression> <text that must be in the result>
  local file
  file="$(filename_of "$1")"
  [ -n "$file" ] || { echo "no package $1 in the Aurora repository" >&2; exit 1; }
  dpkg-deb -R "$work/aurora/$file" "$work/patch-$1"
  sed -i "$2" "$work/patch-$1/DEBIAN/control"
  grep -q "$3" "$work/patch-$1/DEBIAN/control" || { echo "the $1 patch did not apply" >&2; exit 1; }
  dpkg-deb -b "$work/patch-$1" "$work/repo/$file" >/dev/null
  echo "patched $1: $(grep '^Depends:' "$work/patch-$1/DEBIAN/control" | grep -o "$3" | head -1)"
}
patch_deb aurora-audio 's/^\(Depends:.*\)wireplumber ([^)]*)/\1wireplumber/' 'wireplumber'
patch_deb alsa-utils 's/libfftw3-single3 (>= 3\.3\.11)/libfftw3-single3 (>= 3.3.10)/' 'libfftw3-single3 (>= 3.3.10)'
patch_deb libspa-0.2-modules 's/libfftw3-single3 (>= 3\.3\.11)/libfftw3-single3 (>= 3.3.10)/' 'libfftw3-single3 (>= 3.3.10)'
mesa=(libgl1-mesa-dri mesa-libgallium mesa-vulkan-drivers libegl-mesa0 libglx-mesa0 libgbm1)
for p in "${mesa[@]}"; do
  if packages_file | awk -v name="Package: $p" '$0 == name, /^$/' | grep -q 'libdrm2 (>= 2\.4\.134-3~)'; then
    patch_deb "$p" 's/libdrm2 (>= 2\.4\.134-3~)/libdrm2 (>= 2.4.131)/' 'libdrm2 (>= 2.4.131)'
  fi
done
(
  cd "$work/repo"
  for arch in arm64 all; do
    dpkg-scanpackages -m pool /dev/null 2>/dev/null |
      awk -v arch="$arch" 'BEGIN { RS = ""; ORS = "\n\n" } $0 ~ "\nArchitecture: " arch "\n"' \
        >"dists/aurora/main/binary-$arch/Packages"
    xz -kf "dists/aurora/main/binary-$arch/Packages"
  done
  apt-ftparchive -o APT::FTPArchive::Release::Origin="Aurora Silicon" \
    -o APT::FTPArchive::Release::Label="Aurora, based on Debian testing" -o APT::FTPArchive::Release::Suite=aurora \
    -o APT::FTPArchive::Release::Codename=aurora -o APT::FTPArchive::Release::Architectures="arm64 all" \
    -o APT::FTPArchive::Release::Components=main release dists/aurora >"$work/Release"
  mv "$work/Release" dists/aurora/Release
)

# The Touch ID stack is optional, so the image only carries its packages (ubuntu/install-touchid.sh installs them).
mkdir -p "$work/opt/touchid"
for p in aurora-sep aurora-touchid-rearm aurora-xart fprintd libfprint-2-2 libpam-fprintd; do
  cp "$work/repo/$(filename_of "$p")" "$work/opt/touchid/"
done
(cd "$work/opt/touchid" && sha256sum ./*.deb >SHA256SUMS)
cp /src/ubuntu/install-touchid.sh /src/ubuntu/enroll-touchid.sh /src/ubuntu/collect-logs.sh /src/ubuntu/install-libinput.sh \
  "$work/opt/"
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
cp /src/build/configure.sh /src/ubuntu/journald-ubuntu-m4pro.conf "$work/"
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
  --customize-hook="copy-in $work/configure.sh $work/ids.env $work/aurora.pref $work/journald-ubuntu-m4pro.conf $work/aop-als-cal.bin $work/clock-beside-notch@ubuntu-m4pro $work/libinput /tmp" \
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
