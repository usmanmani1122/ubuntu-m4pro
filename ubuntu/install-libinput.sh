#!/bin/bash
# Installs the patched libinput from build/libinput.sh, for the libinput packages that are installed now.
#
#   bash install-libinput.sh [folder]   install (default folder: ~/ubuntu-m4pro-work/build/libinput)
#   bash install-libinput.sh --rollback   go back to Ubuntu's libinput (needs the network)
#
# After either one, log out and log in again, so that GNOME loads the library.
set -o errexit -o nounset -o pipefail
export LC_ALL=C
sudo=()
[ "$(id -u)" = 0 ] || sudo=(sudo)

installed() { dpkg-query -W -f '${Package} ${db:Status-Status}\n' "$@" 2>/dev/null | awk '$2 == "installed" { print $1 }'; }

if [ "${1:-}" = --rollback ]; then
  targets=()
  for p in $(installed 'libinput*'); do
    [[ "$(dpkg-query -W -f '${Version}' "$p")" == *+m4pro* ]] || continue
    ubuntu="$(apt-cache madison "$p" | awk -F' [|] ' '$2 !~ /\+m4pro/ { print $2 }' | sort -V | tail -1 | tr -d ' ')"
    [ -n "$ubuntu" ] || { echo "STOP: apt knows no Ubuntu version of $p; run: sudo apt update" >&2; exit 1; }
    targets+=("$p=$ubuntu")
  done
  [ ${#targets[@]} -gt 0 ] || { echo "The patched libinput is not installed."; exit 0; }
  "${sudo[@]}" apt-get install -y --allow-downgrades "${targets[@]}"
  echo "Ubuntu's libinput is back. Log out and log in again."
  exit 0
fi

folder="${1:-$HOME/ubuntu-m4pro-work/build/libinput}"
[ -f "$folder/SHA256SUMS" ] || { echo "STOP: no $folder/SHA256SUMS; run: bash build/build.sh libinput" >&2; exit 1; }
(cd "$folder" && sha256sum --quiet -c SHA256SUMS)
debs=()
for deb in "$folder"/*.deb; do
  p="$(dpkg-deb -f "$deb" Package)"
  [ -n "$(installed "$p")" ] && debs+=("$(realpath "$deb")")
done
[ ${#debs[@]} -gt 0 ] || { echo "STOP: no libinput package is installed" >&2; exit 1; }
"${sudo[@]}" apt-get install -y "${debs[@]}"
installed 'libinput*' | xargs dpkg-query -W -f '${Package} ${Version}\n'
echo "The patched libinput is installed. Log out and log in again."
