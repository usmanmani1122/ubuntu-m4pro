#!/bin/bash
# In the builder container: the update bundle for a Mac that runs an older image (ubuntu/update-aurora.sh installs it).
# It has Aurora's repository of this release and of the previous one (for the rollback), both patched for Ubuntu as
# in the image, and the patched libinput. Inputs: /src (this repository), /work/libinput. Output: /work/aurora-update.
set -o errexit -o nounset -o pipefail
. /src/versions.env
. /src/build/aurora-repo.sh
out=/work/aurora-update
cache=/work/cache
work="$(mktemp -d /tmp/update.XXXXXX)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$cache"
rm -rf "$out"
mkdir -p "$out"

aurora_repo "$DEBIAN_AURORA_RELEASE" "$DEBIAN_AURORA_URL" "$DEBIAN_AURORA_SHA256" "$cache" "$work/new"
mv "$work/new/repo" "$out/new"
aurora_repo "$DEBIAN_AURORA_PREVIOUS_RELEASE" "$DEBIAN_AURORA_PREVIOUS_URL" "$DEBIAN_AURORA_PREVIOUS_SHA256" \
  "$cache" "$work/old"
mv "$work/old/repo" "$out/old"
cp -r /work/libinput "$out/libinput"
cp /src/ubuntu/update-aurora.sh /src/ubuntu/install-libinput.sh /src/ubuntu/pipewire-wait-for-sound.conf "$out/"
printf '%s\n' "$DEBIAN_AURORA_RELEASE" >"$out/RELEASE"
printf '%s\n' "$DEBIAN_AURORA_PREVIOUS_RELEASE" >"$out/PREVIOUS_RELEASE"
(cd "$out" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum >SHA256SUMS)
echo "== $out: $DEBIAN_AURORA_PREVIOUS_RELEASE -> $DEBIAN_AURORA_RELEASE, $(du -sh "$out" | cut -f1)"
