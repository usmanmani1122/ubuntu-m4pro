#!/usr/bin/env bash
# Collects the logs that help to diagnose a problem with Ubuntu on the MacBook Pro (M4 Pro) into one file.
#
#   sudo collect-logs            writes ~/ubuntu-m4pro-logs-<date>.tar.gz
#
# Run it as soon as possible after the problem, best in the same boot. If the Mac crashed or froze, run it after the
# restart: it includes the journal of the previous boot and the crash records (pstore) of the kernel.
# It reads only. It does not include Wi-Fi passwords, browser data or files from your home folder.
set -o nounset -o pipefail
[[ $EUID -eq 0 ]] || { echo "Run it with sudo, so it can read the kernel log and the journal." >&2; exit 1; }
user_home="$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)"
stamp="$(date +%Y%m%d-%H%M%S)"
work="$(mktemp -d)"
out="$work/ubuntu-m4pro-logs-$stamp"
mkdir -p "$out"
trap 'rm -rf "$work"' EXIT

# Each command writes to its own file; a missing tool only leaves a note in that file.
save() {
  local name="$1"
  shift
  { echo "\$ $*"; "$@"; } >"$out/$name" 2>&1 || echo "(exit status $?)" >>"$out/$name"
}
save_shell() {
  local name="$1"
  { echo "\$ $2"; bash -c "$2"; } >"$out/$name" 2>&1 || echo "(exit status $?)" >>"$out/$name"
}

echo "Collecting logs..."
save system.txt bash -c 'uname -a; cat /etc/os-release; echo; cat /proc/cmdline; echo; uptime; echo; cat /proc/meminfo | head -5'
save_shell versions.txt "dpkg-query -W -f '\${Package} \${Version}\n' 'linux-*' 'mesa-*' 'libgl1-mesa*' m1n1 u-boot* 'asahi*' firmware* 2>/dev/null; ls /boot"
save_shell devicetree.txt "tr -d '\0' </proc/device-tree/compatible; echo; tr -d '\0' </proc/device-tree/model; echo; ls /proc/device-tree/chosen; for f in /proc/device-tree/chosen/asahi,*; do [ -f \"\$f\" ] && echo \"\$f: \$(tr -d '\0' <\"\$f\")\"; done"
save dmesg.txt dmesg --time-format iso
save journal-this-boot.txt journalctl -b 0 --no-pager -o short-iso
save journal-previous-boot.txt journalctl -b -1 --no-pager -o short-iso
save journal-boots.txt journalctl --list-boots --no-pager
save journal-kernel-errors.txt journalctl -k -p warning --no-pager -o short-iso -b 0
save_shell pstore.txt "ls -la /sys/fs/pstore /var/lib/systemd/pstore 2>&1; for f in /sys/fs/pstore/* /var/lib/systemd/pstore/*/*; do [ -f \"\$f\" ] && { echo \"== \$f\"; cat \"\$f\"; }; done"
save modules.txt lsmod
save_shell firmware.txt "ls -laR /lib/firmware/apple /lib/firmware/brcm 2>&1 | head -200; ls -la /lib/firmware/vendor 2>&1"
save_shell input.txt "cat /proc/bus/input/devices; libinput list-devices 2>&1"
save_shell trackpad.txt "ls /sys/bus/spi/devices /sys/bus/platform/drivers/*mtp* /sys/bus/platform/drivers/*dockchannel* 2>&1; grep -iE 'mtp|dockchannel|multitouch|trackpad|tpmtfw|z2' $out/dmesg.txt"
save_shell wifi-bluetooth.txt "ip -br link; ip -br addr; rfkill list; iw dev 2>&1; nmcli -f GENERAL,WIFI-PROPERTIES device show 2>&1 | head -80; nmcli radio all; bluetoothctl show 2>&1 | grep -v Address; grep -iE 'brcmfmac|bluetooth|hci' $out/dmesg.txt"
save_shell power.txt "for f in /sys/class/power_supply/*/uevent; do echo \"== \$f\"; cat \"\$f\"; done; upower -d 2>&1 | head -80"
save_shell cpu.txt "lscpu; for c in /sys/devices/system/cpu/cpu*/cpufreq; do [ -d \"\$c\" ] && echo \"\$c: \$(cat \$c/scaling_driver 2>/dev/null) \$(cat \$c/scaling_cur_freq 2>/dev/null) kHz, governor \$(cat \$c/scaling_governor 2>/dev/null), available: \$(cat \$c/scaling_available_frequencies 2>/dev/null)\"; done; grep . /sys/devices/system/cpu/cpu0/cpuidle/state*/name 2>&1"
save_shell sensors.txt "for h in /sys/class/hwmon/hwmon*; do echo \"== \$h \$(cat \$h/name)\"; grep . \$h/*_input \$h/*_label 2>/dev/null | head -40; done"
save_shell display-gpu.txt "ls -la /dev/dri; for c in /sys/class/drm/*/status; do echo \"\$c: \$(cat \$c)\"; done; echo \$XDG_SESSION_TYPE; glxinfo -B 2>&1 | head -20"
save_shell usb-pci.txt "lsusb -t 2>&1; lsusb 2>&1; lspci -nnk 2>&1"
save_shell storage.txt "lsblk -f; df -h; findmnt -t ext4,btrfs,vfat"
save_shell services.txt "systemctl --failed --no-pager; systemctl status NetworkManager bluetooth docker --no-pager 2>&1 | head -80"
save_shell desktop.txt "journalctl -b 0 --no-pager -o short-iso _COMM=gnome-shell 2>/dev/null | tail -300; ls -la $user_home/.local/share/xorg 2>/dev/null"

tar -C "$work" -czf "$user_home/ubuntu-m4pro-logs-$stamp.tar.gz" "ubuntu-m4pro-logs-$stamp"
chown "${SUDO_USER:-root}": "$user_home/ubuntu-m4pro-logs-$stamp.tar.gz" 2>/dev/null || true
echo "Wrote $user_home/ubuntu-m4pro-logs-$stamp.tar.gz. It can include serial numbers and network names: read it before you attach it to a public issue."
