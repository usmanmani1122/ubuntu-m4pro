#!/usr/bin/env bash
# Enrolls one finger for Touch ID in Ubuntu and checks it, with the Secure Enclave state before and after.
# It does not turn on fingerprint login; that comes after the checks in macOS.
#
#   bash /opt/ubuntu-m4pro/enroll-touchid.sh [finger]   enroll (default right-index-finger), then verify
#   bash /opt/ubuntu-m4pro/enroll-touchid.sh --verify   after a restart: verify again and report the state
#
# Log in with your password after each boot first: Touch ID refuses every verify until then, as macOS does.
# It stops at an "xART guard: refused" kernel message. It writes ~/enroll-touchid-<date>.log.
set -o nounset
log="$HOME/enroll-touchid-$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$log") 2>&1
sudo -v || exit 1
section() { echo; echo "== $*"; }
state() {
  section "State: $1"
  sudo aurora-xart status 2>&1
  sudo aurora-xart list 2>&1 | grep -vE "^ *absent"
  fprintd-list "$USER" 2>&1
}
guard_check() {
  section "Kernel log since the start of this script"
  sudo dmesg --since "$start" 2>/dev/null | grep -iE "apple_sep|xart|sbio|scrd|sks|touch" | tail -40
  if sudo dmesg --since "$start" 2>/dev/null | grep -qi "xart guard: refused"; then
    echo "STOP: the xART guard refused a write. Do nothing more with Touch ID and attach this log to an issue: $log"
    exit 1
  fi
}
start="$(date '+%Y-%m-%d %H:%M:%S')"

if [[ "${1:-}" == --verify ]]; then
  state "after the restart"
  section "Verify: touch the sensor when asked"
  fprintd-verify "$USER" 2>&1
  guard_check
  echo "Log: $log"
  exit 0
fi

finger="${1:-right-index-finger}"
state "before"
section "Enroll $finger: touch the sensor (the power button) again and again until it says enroll-completed"
fprintd-enroll -f "$finger" "$USER" 2>&1
guard_check
section "Verify: touch the sensor with the same finger when asked"
fprintd-verify "$USER" 2>&1
guard_check
state "after"
echo "Log: $log"
