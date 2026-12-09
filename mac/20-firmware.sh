#!/bin/bash
# Step 4: collects the Apple firmware for Linux from this Mac (Wi-Fi, Bluetooth, the light sensor calibration, the
# camera sensor tuning) and the trackpad firmware from Apple's restore image. It only reads from the Mac.
# Output: ~/ubuntu-m4pro-work/vendorfw.
#   bash mac/20-firmware.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"
need_python

say "Aurora's firmware code"
checkout="$work/src/aurora-installer"
if [ ! -d "$checkout/.git" ]; then
  git init -q "$checkout"
  git -C "$checkout" remote add origin https://github.com/aurora-silicon/aurora-installer
  git -C "$checkout" sparse-checkout set asahi_firmware
fi
if [ "$(git -C "$checkout" rev-parse HEAD 2>/dev/null || true)" != "$AURORA_INSTALLER_COMMIT" ]; then
  git -C "$checkout" fetch -q --depth 1 --filter=blob:none origin "$AURORA_INSTALLER_COMMIT"
  git -C "$checkout" checkout -q --force FETCH_HEAD
fi
[ -f "$checkout/asahi_firmware/als.py" ] || fail "the Aurora firmware code is missing in $checkout"

say "Firmware"
"$python" -I "$repo_root/mac/vendorfw.py" "$checkout" "$IPSW_URL" "$TRACKPAD_SHA256" "$work/vendorfw"
ls -l "$work/vendorfw"
echo "Done. These are Apple's files and this Mac's own calibration: keep them private."
