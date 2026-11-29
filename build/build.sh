#!/bin/bash
# Builds in Docker (arm64), on the Mac or on any arm64 Linux machine with Docker.
#
#   bash build/build.sh m1n1    m1n1.bin for the Asahi installer (step 2, under a minute)
#   bash build/build.sh image   the Ubuntu image (step 5, about 15 minutes; needs ~/ubuntu-m4pro-work/vendorfw)
#
# Output: ~/ubuntu-m4pro-work/build (m1n1.bin, out/). Downloads are kept in ~/ubuntu-m4pro-work/build/cache.
set -o errexit -o nounset -o pipefail
repo_root="$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="${UBUNTU_M4PRO_WORK:-$HOME/ubuntu-m4pro-work}"
vendorfw="${UBUNTU_M4PRO_VENDORFW:-$work/vendorfw}"
mode="${1:-}"
case "$mode" in
  m1n1) ;;
  image)
    for f in firmware.cpio manifest.txt aop-als-cal.bin; do
      [ -f "$vendorfw/$f" ] || { echo "STOP: $vendorfw/$f is missing; run: bash mac/20-firmware.sh" >&2; exit 1; }
    done
    ;;
  *)
    sed -n '2,7p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
    exit 2
    ;;
esac

mkdir -p "$work/build"
docker build --platform linux/arm64 -t ubuntu-m4pro-builder "$repo_root/build"
mounts=(-v "$repo_root:/src:ro" -v "$work/build:/work")
[ "$mode" = image ] && mounts+=(-v "$vendorfw:/vendorfw:ro")
# mmdebstrap mounts /proc and /dev inside the new system, so the container is privileged.
docker run --rm --platform linux/arm64 --privileged "${mounts[@]}" ubuntu-m4pro-builder bash "/src/build/$mode.sh"
