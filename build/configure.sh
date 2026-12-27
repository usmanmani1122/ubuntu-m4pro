#!/bin/bash
# Runs inside the new system during the build (build/image.sh).
set -o errexit -o nounset -o pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
. /tmp/ids.env

echo "deb [trusted=yes] file:/srv/aurora aurora main" >/etc/apt/sources.list.d/aurora.list
cp /tmp/aurora.pref /etc/apt/preferences.d/aurora
apt-get update -qq
# shellcheck disable=SC2086
apt-get install -y -qq linux-image-aurora aura uboot-aurora asahi-scripts aurora-boot aurora-firmware \
  aurora-wifi-firmware aurora-kbd-light aurora-camera-denoise aurora-camera-denoise-framing $MESA
# Ubuntu's own Mesa has no driver for this GPU, so a newer Ubuntu Mesa must not replace Aurora's.
# shellcheck disable=SC2086
apt-mark hold $MESA >/dev/null
kernel="$(find /boot -name 'vmlinuz-*' | sed 's#.*/vmlinuz-##' | sort -V | tail -1)"

# The light sensor calibration of this Mac (its VD6286 reports nothing without it); the automatic keyboard backlight
# reads the sensor.
install -D -m 0644 /tmp/aop-als-cal.bin /lib/firmware/apple/aop-als-cal.bin
systemctl enable aurora-kbd-light.service

# Stage 2 (Aura's ESP Stage 2, the J616s device tree and U-Boot in one file), as Aurora's update-m1n1 makes it on the
# Mac. The board is given here because a build machine has no Apple device tree.
printf 'apple,j616s\0apple,t6040\0apple,arm-platform\0' >/tmp/compatible
mkdir -p /boot/efi/m1n1
AURORA_DEVICE_TREE_COMPATIBLE=/tmp/compatible update-m1n1 /boot/efi/m1n1/boot.bin
ls -l /boot/efi/m1n1/

# GRUB as a standalone EFI program that finds the root file system by UUID. update-grub writes the real menu at the
# first boot, because the build machine cannot see the Mac's disk. "normal" (not "configfile") reads GRUB's command
# lists from the new prefix, so the commands in Ubuntu's menu (load_env, save_env, fwsetup) load.
mkdir -p /boot/efi/EFI/BOOT /boot/grub
cp -r /usr/lib/grub/arm64-efi /boot/grub/
cat >/tmp/grub-early.cfg <<EOF
search --no-floppy --fs-uuid --set=root $ROOT_UUID
set prefix=(\$root)/boot/grub
normal
EOF
grub-mkimage -O arm64-efi -o /boot/efi/EFI/BOOT/BOOTAA64.EFI -p /boot/grub -c /tmp/grub-early.cfg \
  part_gpt ext2 fat search search_fs_uuid normal linux configfile echo test gzio zstd efi_gop all_video font gfxterm \
  loadenv efifwsetup
# The first boot shows the whole kernel log on the screen; the menu from update-grub is quiet.
cat >/boot/grub/grub.cfg <<EOF
set timeout=3
menuentry "Ubuntu 26.04 (Aurora kernel $kernel, first boot)" {
  search --no-floppy --fs-uuid --set=root $ROOT_UUID
  linux /boot/vmlinuz-$kernel root=UUID=$ROOT_UUID rw loglevel=7 plymouth.ignore-serial-consoles user4k=on
  initrd /boot/initrd.img-$kernel
}
EOF
mkdir -p /etc/default/grub.d
cat >/etc/default/grub.d/50-ubuntu-m4pro.cfg <<'EOF'
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
GRUB_DISABLE_OS_PROBER=true
EOF

cat >/etc/fstab <<EOF
UUID=$ROOT_UUID / ext4 defaults,x-systemd.growfs 0 1
UUID=$ESP_UUID /boot/efi vfat umask=0077,nofail 0 2
EOF
echo ubuntu-m4pro >/etc/hostname
printf '127.0.0.1 localhost\n127.0.1.1 ubuntu-m4pro\n::1 localhost ip6-localhost ip6-loopback\n' >/etc/hosts
sed -i 's/^# *\(en_US.UTF-8\)/\1/' /etc/locale.gen && locale-gen >/dev/null && update-locale LANG=en_US.UTF-8
install -D -m 0644 /tmp/journald-ubuntu-m4pro.conf /etc/systemd/journald.conf.d/ubuntu-m4pro.conf
install -D -m 0644 /tmp/pipewire-wait-for-sound.conf /etc/systemd/user/pipewire.service.d/ubuntu-m4pro-wait-for-sound.conf
ln -sf /opt/ubuntu-m4pro/collect-logs.sh /usr/local/sbin/collect-logs
chmod 0755 /opt/ubuntu-m4pro/*.sh

# libinput drops a frame's events after the 64th, and this trackpad sends more when a palm rests on it. A lost touch-up
# stops the pointer, so the image has libinput with a bigger frame (build/libinput.sh).
bash /opt/ubuntu-m4pro/install-libinput.sh /tmp/libinput
# Ubuntu's libinput-tools requires exactly Ubuntu's libinput10, so it cannot install next to the patched one. Tools
# such as Toshy need it, so the image has the patched build of it too.
apt-get install -y -qq /tmp/libinput/libinput-tools_*.deb >/dev/null

# The notch hides the middle of GNOME's top bar, where the clock is. This GNOME extension moves the clock to the right.
clock="clock-beside-notch@ubuntu-m4pro"
install -D -m 0644 -t "/usr/share/gnome-shell/extensions/$clock" "/tmp/$clock/metadata.json" "/tmp/$clock/extension.js"
printf "[org.gnome.shell]\nenabled-extensions=['%s']\n" "$clock" >/usr/share/glib-2.0/schemas/90_ubuntu-m4pro.gschema.override
glib-compile-schemas /usr/share/glib-2.0/schemas

# As Ubuntu's desktop installer leaves it: NetworkManager manages every device, and cloud-init is off.
install -m 0600 /dev/stdin /etc/netplan/01-network-manager-all.yaml <<'EOF'
network:
  version: 2
  renderer: NetworkManager
EOF
touch /etc/cloud/cloud-init.disabled

# Only LTS releases are offered. An interim release would replace the 26.04 base that Aurora's packages are pinned to.
if [ -f /etc/update-manager/release-upgrades ]; then
  sed -i 's/^Prompt=.*/Prompt=lts/' /etc/update-manager/release-upgrades
else
  printf '[DEFAULT]\nPrompt=lts\n' | install -D -m 0644 /dev/stdin /etc/update-manager/release-upgrades
fi
grep -qx 'Prompt=lts' /etc/update-manager/release-upgrades

# First boot: an 8 GB swap file once the file system has grown, and the real GRUB menu.
cat >/usr/local/sbin/ubuntu-m4pro-firstboot <<'EOF'
#!/bin/bash
set -o errexit -o nounset -o pipefail
if [ ! -e /swapfile ]; then
  fallocate -l 8G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null
  echo '/swapfile none swap sw 0 0' >>/etc/fstab
  swapon /swapfile
fi
update-grub
EOF
chmod 0755 /usr/local/sbin/ubuntu-m4pro-firstboot
cat >/etc/systemd/system/ubuntu-m4pro-firstboot.service <<'EOF'
[Unit]
Description=ubuntu-m4pro first-boot setup (swap file, GRUB menu)
After=local-fs.target systemd-growfs-root.service
ConditionPathExists=!/var/lib/ubuntu-m4pro/firstboot-done

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ubuntu-m4pro-firstboot
ExecStartPost=/bin/sh -c 'mkdir -p /var/lib/ubuntu-m4pro && touch /var/lib/ubuntu-m4pro/firstboot-done'

[Install]
WantedBy=multi-user.target
EOF
systemctl enable ubuntu-m4pro-firstboot.service NetworkManager.service gdm3.service 2>/dev/null || true

# Aurora's aurora-boot ships 99-aurora-default.preset ("disable *") for its own images. Ubuntu's packages enable their
# services through the presets, so with it every service installed later (Docker, for example) stays off. The link
# hides it; Aurora's explicit rules in the other preset files stay. Units that the image set up keep their state.
mkdir -p /etc/systemd/system-preset
ln -sf /dev/null /etc/systemd/system-preset/99-aurora-default.preset

# mmdebstrap writes only the release itself. As Ubuntu's installer leaves it: the release, its updates and backports,
# and the security updates.
mirror="$(awk '$1 == "deb" { print $2; exit }' /etc/apt/sources.list)"
suite="$(awk '$1 == "deb" { print $3; exit }' /etc/apt/sources.list)"
[ -n "$mirror" ] && [ -n "$suite" ] || { echo "configure.sh: no Ubuntu source in /etc/apt/sources.list" >&2; exit 1; }
cat >/etc/apt/sources.list.d/ubuntu.sources <<EOF
Types: deb
URIs: $mirror
Suites: $suite $suite-updates $suite-backports
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: $mirror
Suites: $suite-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
echo "# Ubuntu sources are in /etc/apt/sources.list.d/ubuntu.sources" >/etc/apt/sources.list

rm -f /etc/apt/sources.list.d/aurora.list
apt-get clean
