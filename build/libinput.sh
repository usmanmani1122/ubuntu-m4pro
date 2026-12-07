#!/bin/bash
# In the builder container: Ubuntu's libinput, rebuilt with patches/libinput. Output: /work/libinput.
# libinput drops the rest of a frame after 64 events. This trackpad sends more than 64 when six or more contacts move
# at once (a resting palm is enough), and a lost touch-up stops the pointer until the trackpad is reset.
set -o errexit -o nounset -o pipefail
. /src/versions.env
export DEBIAN_FRONTEND=noninteractive
version="$LIBINPUT_VERSION+m4pro1"
out=/work/libinput
work="$(mktemp -d /tmp/libinput.XXXXXX)"
trap 'rm -rf "$work"' EXIT

echo "== libinput $LIBINPUT_VERSION from Ubuntu"
sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources
apt-get update -qq
apt-get build-dep -y -qq "libinput=$LIBINPUT_VERSION" >/dev/null
cd "$work"
apt-get source -qq "libinput=$LIBINPUT_VERSION"
cd "libinput-${LIBINPUT_VERSION%-*}"

echo "== Patches"
for patch in /src/patches/libinput/*.patch; do
  patch -p1 --forward --quiet <"$patch"
  echo "applied $(basename "$patch")"
done
grep -q 'evdev_frame_new(256)' src/evdev.c || { echo "the frame size patch did not apply" >&2; exit 1; }
{
  printf 'libinput (%s) %s; urgency=medium\n\n' "$version" "$(dpkg-parsechangelog -S Distribution)"
  printf '  * Allow 256 events in an evdev frame (ubuntu-m4pro, patches/libinput).\n\n'
  printf ' -- ubuntu-m4pro <57341641+usmanmani1122@users.noreply.github.com>  %s\n\n' "$(date -R)"
  cat debian/changelog
} >"$work/changelog"
mv "$work/changelog" debian/changelog

echo "== Build"
DEB_BUILD_OPTIONS="nocheck parallel=$(nproc)" dpkg-buildpackage -b -uc -us >"$work/build.log" 2>&1 ||
  { tail -60 "$work/build.log"; exit 1; }
rm -rf "$out"
mkdir -p "$out"
cp "$work"/*.deb "$out/"
echo "$version" >"$out/VERSION"
echo "$LIBINPUT_VERSION" >"$out/UBUNTU_VERSION"
(cd "$out" && sha256sum ./*.deb >SHA256SUMS)
ls -l "$out"
