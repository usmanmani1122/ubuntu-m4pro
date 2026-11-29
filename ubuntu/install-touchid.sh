#!/usr/bin/env bash
# Sets up Touch ID with Aurora's Secure Enclave stack: aurora-sep (loads the apple_sep driver, carves this Mac's sensor
# calibration from the iBoot System Container, read only), aurora-xart, aurora-touchid-rearm, and Aurora's libfprint,
# fprintd and libpam-fprintd, which replace Ubuntu's and are held so Ubuntu updates do not put Ubuntu's back (Ubuntu's
# libfprint has no driver for this sensor). The image keeps this script in /opt/ubuntu-m4pro and the packages in
# /opt/ubuntu-m4pro/touchid. Run it as your user:
#
#   bash /opt/ubuntu-m4pro/install-touchid.sh             install, start the enclave service and report its state
#   bash /opt/ubuntu-m4pro/install-touchid.sh --rollback  remove Aurora's stack and put Ubuntu's fingerprint packages back
#
# It enrolls no finger. On this Mac (T6040) the driver keeps xart_guard=1: Linux may not rewrite an xART record it did
# not create, so a write that would touch macOS's records fails instead. It writes ~/install-touchid-<date>.log.
set -o errexit -o nounset -o pipefail
here="$(cd "$(dirname "$0")" && pwd)"
fprint=(libfprint-2-2 fprintd libpam-fprintd)

if [[ "${1:-}" == --rollback ]]; then
  shopt -s nullglob
  saved=(~/touchid-rollback/*.deb)
  sudo systemctl disable --now aurora-sep.service aurora-sep.timer 2>/dev/null || true
  sudo apt-mark unhold "${fprint[@]}"
  sudo apt-get remove -y -q aurora-sep aurora-touchid-rearm aurora-xart
  if [[ ${#saved[@]} -gt 0 ]]; then
    sudo apt-get install -y -q --allow-downgrades "${saved[@]}"
  else
    sudo apt-get install -y -q --allow-downgrades "${fprint[@]/%//resolute}"
  fi
  dpkg-query -W -f '${Package} ${Version}\n' "${fprint[@]}"
  echo "Rolled back. Enrolled Linux fingerprints stay in the enclave; delete them before this step with fprintd-delete if wanted."
  exit 0
fi

log="$HOME/install-touchid-$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$log") 2>&1
(cd "$here/touchid" && sha256sum -c --quiet SHA256SUMS) || { echo "install-touchid.sh: a package file is damaged" >&2; exit 1; }
sudo -v

echo "== Before"
echo "sleep states: $(cat /sys/power/state); mem_sleep: $(cat /sys/power/mem_sleep)"
iboot=""
for label in /dev/disk/by-partlabel/*; do
  case "${label##*/}" in iBootSystemContainer) iboot="$label" ;; esac
done
[[ -n "$iboot" ]] || { echo "No iBootSystemContainer partition label; stopping." >&2; exit 1; }
ls -l "$iboot"
dpkg-query -W -f '${Package} ${Version}\n' "${fprint[@]}" 2>/dev/null || true

echo "== Saving Ubuntu's fingerprint packages in ~/touchid-rollback"
mkdir -p ~/touchid-rollback
sudo apt-get update -qq
(cd ~/touchid-rollback && for p in "${fprint[@]}"; do
  v="$(dpkg-query -W -f '${Version}' "$p" 2>/dev/null || apt-cache policy "$p" | sed -n 's/ *Candidate: //p')"
  apt-get download -q "$p=$v"
done)
ls -1 ~/touchid-rollback

echo "== Installing Aurora's Touch ID stack"
sudo apt-get install -y -q --allow-downgrades "$here"/touchid/*.deb
sudo apt-mark hold "${fprint[@]}"

echo "== Starting the enclave service"
sudo systemctl start aurora-sep.service || true
sleep 5
systemctl status aurora-sep.service aurora-touchid-setup.service aurora-sep-ready.service --no-pager --lines=15 2>&1 || true
echo "== Kernel and service log"
sudo dmesg | grep -iE "apple[_-]sep|xart|sep-bio|keybag|identity" | tail -30
sudo journalctl -b --no-pager -u aurora-sep -u aurora-touchid-setup -u aurora-sep-ready | tail -40
echo "== State"
ls -l /dev/sep-bio 2>&1
sudo aurora-xart status 2>&1 | tail -30
echo "Log: $log"
