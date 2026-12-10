#!/bin/bash
# Updates Aurora's packages (kernel, boot chain, Mesa, audio and Touch ID packages) on a Mac that runs an older image,
# from the bundle that `bash build/build.sh update` makes. Run each step with sudo.
#
#   sudo bash update-aurora.sh <bundle>              install; only the next boot starts the new kernel
#   sudo bash update-aurora.sh --commit              after a good boot with the new kernel: make it the default
#   sudo bash update-aurora.sh --rollback <bundle>   go back to the previous release (run it on the previous kernel)
#
# The previous kernel stays the default until --commit, so a boot that fails is followed by a boot of the previous
# kernel. The new Stage 2 (device trees, U-Boot) is an Aurora one-boot trial: the Mac starts the previous Stage 2 again
# unless aurora-stage2-commit.service accepts the trial boot.
set -o errexit -o nounset -o pipefail
export LC_ALL=C DEBIAN_FRONTEND=noninteractive
state=/var/lib/ubuntu-m4pro/aurora-update
grub_trial=/etc/default/grub.d/60-ubuntu-m4pro-aurora-trial.cfg
apt_source=/etc/apt/sources.list.d/ubuntu-m4pro-aurora-update.list
esp=/boot/efi
pipewire_wait=/etc/systemd/user/pipewire.service.d/ubuntu-m4pro-wait-for-sound.conf

stop() {
  echo "STOP: $*" >&2
  exit 1
}
[ "$(id -u)" = 0 ] || stop "run it with sudo"

check_bundle() { # <bundle>
  [ -f "$1/SHA256SUMS" ] && [ -d "$1/new" ] && [ -d "$1/old" ] || stop "$1 is not an update bundle (build/build.sh update)"
  echo "Checking the bundle files"
  (cd "$1" && sha256sum --quiet -c SHA256SUMS) || stop "the bundle files do not match SHA256SUMS"
}

# The bundle's bootchain.py decides: it arms the trial after the update, and it accepts more Stage 1 version names
# than the installed one.
stage1_supports_trial() { # <bundle>
  local deb lib status
  deb="$(find "$1/new/pool" -name 'asahi-scripts_*.deb' | head -1)"
  [ -n "$deb" ] || stop "the bundle has no asahi-scripts"
  lib="$(mktemp -d)"
  dpkg-deb --fsys-tarfile "$deb" | tar -x -C "$lib" ./usr/libexec/aurora/bootchain.py ||
    stop "cannot read bootchain.py from $deb"
  python3 -I - "$lib/usr/libexec/aurora" <<'EOF'
import sys
sys.path.insert(0, sys.argv[1])
from bootchain import Update
try:
    sys.exit(0 if Update(env={}).supports_trial() else 1)
except Exception as error:
    print(f'bootchain.py: {error}', file=sys.stderr)
    sys.exit(1)
EOF
  status=$?
  rm -rf "$lib"
  return $status
}

stage1_versions() {
  local name value
  for name in aura,stage1-version aurora,aura-stage1-version asahi,m1n1-stage1-version; do
    value="$(tr '\0' ' ' 2>/dev/null </proc/device-tree/chosen/"$name")"
    printf '%s=%s; ' "$name" "${value:-missing}"
  done
}

repo_versions() { # <repository folder>: "package version" for each package
  awk '/^Package: / { p = $2 } /^Version: / { print p, $2 }' "$1"/dists/aurora/main/binary-*/Packages | sort -u
}

installed_versions() {
  dpkg-query -W -f '${Package} ${Version} ${db:Status-Status}\n' | awk '$3 == "installed" { print $1, $2 }' | sort
}

use_repo() { # <repository folder>: makes it an apt source until the script ends
  echo "deb [trusted=yes] file:$(realpath "$1") aurora main" >"$apt_source"
  trap 'rm -f "$apt_source"' EXIT
  apt-get update -qq || stop "apt-get update failed; connect to the network and try again"
}

grub_entry() { # <kernel version>: the GRUB id of that kernel's entry in Ubuntu's "Advanced options" menu
  local submenu entry
  submenu="$(grep -o "'gnulinux-advanced-[^']*'" /boot/grub/grub.cfg | head -1 | tr -d "'")"
  entry="$(grep -o "'gnulinux-$1-advanced-[^']*'" /boot/grub/grub.cfg | head -1 | tr -d "'")"
  [ -n "$submenu" ] && [ -n "$entry" ] || stop "GRUB's menu has no entry for kernel $1"
  echo "$submenu>$entry"
}

make_stage2() { # <kernel version> <trial|any>: Stage 2 with that kernel's device trees, as a trial if asked
  local output
  output="$(update-m1n1 2>&1)" || {
    echo "$output"
    stop "update-m1n1 did not make the Stage 2 of kernel $1"
  }
  echo "$output"
  grep -q "DTBs from kernel $1" <<<"$output" || stop "Stage 2 does not have the device trees of kernel $1"
  # A chroot (the image tests) has no Apple device tree, so update-m1n1 writes Stage 2 there without a trial.
  if [ "$2" = trial ] && [ -z "${UBUNTU_M4PRO_TEST_NO_TRIAL:-}" ]; then
    grep -q "Stage 2 trial armed for kernel $1" <<<"$output" || stop "update-m1n1 did not arm a Stage 2 trial for $1"
  fi
}

install_update() { # <bundle>
  local bundle new_kernel old_kernel p v
  bundle="$(realpath "$1")"
  [ ! -e "$state" ] || stop "an update is already installed ($state); run --commit or --rollback"
  rm -rf "$state.tmp"
  [ ! -e "$esp/aura-try" ] || stop "a Stage 2 trial is already waiting ($esp/aura-try); restart the Mac first"
  [ $(($(stat -f -c '%a * %S' /boot))) -gt 1073741824 ] || stop "less than 1 GB is free on the root file system"
  check_bundle "$bundle"
  if [ -z "${UBUNTU_M4PRO_TEST_NO_TRIAL:-}" ]; then
    # update-m1n1 arms the one-boot trial only when Aurora's bootchain.py accepts this Mac's Stage 1.
    stage1_supports_trial "$bundle" ||
      stop "Aurora's bootchain.py does not accept this Mac's Stage 1 for a Stage 2 trial ($(stage1_versions))"
    for unit in aurora-stage2-commit.service aurora-stage2-guard.timer; do
      systemctl -q is-enabled "$unit" 2>/dev/null || systemctl enable "$unit"
    done
  fi

  old_kernel="$(uname -r)"
  [ -n "${UBUNTU_M4PRO_TEST_KERNEL:-}" ] && old_kernel="$UBUNTU_M4PRO_TEST_KERNEL"
  new_kernel="$(awk '/^Package: linux-image-aurora$/ { f = 1 } f && /^Depends: / { print; exit }' \
    "$bundle"/new/dists/aurora/main/binary-arm64/Packages | grep -o 'linux-image-[^ ,]*-aurora' | sed 's/^linux-image-//')"
  [ -n "$new_kernel" ] || stop "the bundle has no linux-image-aurora"
  [ "$new_kernel" != "$old_kernel" ] || stop "kernel $new_kernel already runs"

  # The update changes the packages that came from the previous release and that the new release has in another
  # version. apt adds the new dependencies.
  mkdir -p "$state.tmp"
  repo_versions "$bundle/old" >"$state.tmp/old-release.txt"
  repo_versions "$bundle/new" >"$state.tmp/new-release.txt"
  installed_versions >"$state.tmp/installed-before.txt"
  join "$state.tmp/installed-before.txt" "$state.tmp/old-release.txt" | awk '$2 == $3 { print $1, $2 }' \
    >"$state.tmp/from-aurora.txt"
  join "$state.tmp/from-aurora.txt" "$state.tmp/new-release.txt" | awk '$2 != $3 { print $1 "=" $3 }' \
    >"$state.tmp/targets.txt"
  [ -s "$state.tmp/targets.txt" ] || stop "no installed package has a new version in the bundle"
  # The image has Aurora's camera filter, so a Mac from an older image gets it with the update.
  for p in aurora-camera-denoise aurora-camera-denoise-framing; do
    awk -v p="$p" '$1 == p { found = 1 } END { exit !found }' "$state.tmp/installed-before.txt" ||
      awk -v p="$p" '$1 == p { print $1 "=" $2 }' "$state.tmp/new-release.txt" >>"$state.tmp/targets.txt"
  done
  apt-mark showhold >"$state.tmp/held.txt"
  printf '%s\n' "$old_kernel" >"$state.tmp/old-kernel"
  printf '%s\n' "$new_kernel" >"$state.tmp/new-kernel"
  cp "$bundle/RELEASE" "$bundle/PREVIOUS_RELEASE" "$state.tmp/"
  echo "Packages to update: $(wc -l <"$state.tmp/targets.txt")"

  # A new package can replace an old one: aurora-audio replaces the legacy speaker daemons. The update removes only
  # packages of the previous release, and --rollback installs them again.
  use_repo "$bundle/new"
  mapfile -t targets <"$state.tmp/targets.txt"
  apt-get install -s --allow-change-held-packages "${targets[@]}" >"$state.tmp/simulation.txt" ||
    { cat "$state.tmp/simulation.txt"; stop "apt cannot install the update"; }
  awk '/^Remv / { print $2 }' "$state.tmp/simulation.txt" >"$state.tmp/removals.txt"
  while read -r p; do
    awk -v p="$p" '$1 == p' "$state.tmp/from-aurora.txt" | grep -q . ||
      stop "the update would remove $p, which is not an Aurora package"
  done <"$state.tmp/removals.txt"
  [ ! -s "$state.tmp/removals.txt" ] || echo "The update replaces: $(tr '\n' ' ' <"$state.tmp/removals.txt")"

  # From here on, --rollback can undo what the install changed, also after a failure.
  rm -rf "$state"
  mv "$state.tmp" "$state"

  # Held packages (Mesa, the Touch ID stack) are released for the update and held again after it.
  [ ! -s "$state/held.txt" ] || xargs apt-mark unhold <"$state/held.txt" >/dev/null
  # Stage 2 is made once, below, after GRUB knows both kernels.
  M1N1_UPDATE_DISABLED=1 apt-get install -y "${targets[@]}" ||
    stop "the package install failed; run: sudo bash $0 --rollback $bundle"
  [ ! -s "$state/held.txt" ] || xargs apt-mark hold <"$state/held.txt" >/dev/null

  for f in "/boot/vmlinuz-$new_kernel" "/boot/initrd.img-$new_kernel"; do
    [ -s "$f" ] || stop "$f is missing; run: sudo bash $0 --rollback $bundle"
  done
  if [ -d "$bundle/libinput" ] && [[ "$(dpkg-query -W -f '${Version}' libinput10 2>/dev/null)" != *+m4pro* ]]; then
    bash "$bundle/install-libinput.sh" "$bundle/libinput"
  fi
  install -D -m 0644 "$bundle/pipewire-wait-for-sound.conf" "$pipewire_wait"

  # The previous kernel stays the default; only the next boot starts the new one. A short menu, also after a boot
  # that failed, lets you choose a kernel with the keyboard.
  mkdir -p "$(dirname "$grub_trial")"
  printf 'GRUB_DEFAULT=saved\nGRUB_TIMEOUT_STYLE=menu\nGRUB_TIMEOUT=5\nGRUB_RECORDFAIL_TIMEOUT=10\n' >"$grub_trial"
  update-grub
  grub-set-default "$(grub_entry "$old_kernel")"
  grub-reboot "$(grub_entry "$new_kernel")"
  grub-editenv list

  make_stage2 "$new_kernel" trial
  cat <<EOF

The update is installed. Next steps:
1. Restart the Mac. This boot starts kernel $new_kernel.
2. Check that the speakers, the screen, the keyboard, the trackpad, Wi-Fi and Touch ID work.
3. Run: sudo bash $0 --commit
If the boot fails, turn the Mac off and on: kernel $old_kernel starts. Then run:
  sudo bash $0 --rollback $bundle
EOF
}

commit_update() {
  local new_kernel running
  [ -d "$state" ] || stop "no update is installed"
  new_kernel="$(cat "$state/new-kernel")"
  running="$(uname -r)"
  [ -n "${UBUNTU_M4PRO_TEST_KERNEL:-}" ] && running="$UBUNTU_M4PRO_TEST_KERNEL"
  [ "$running" = "$new_kernel" ] || stop "kernel $running runs, not $new_kernel; restart the Mac with the new kernel first"
  [ ! -e "$esp/aura-try" ] ||
    stop "the new Stage 2 is not committed yet; see: journalctl -b -u aurora-stage2-commit.service"
  rm -f "$grub_trial"
  grub-editenv - unset saved_entry next_entry
  update-grub
  date -u +%FT%TZ >"$state/committed"
  echo "Kernel $new_kernel is the default now. Kernel $(cat "$state/old-kernel") stays in GRUB's Advanced options."
}

rollback_update() { # <bundle>
  local bundle old_kernel new_kernel running
  bundle="$(realpath "${1:?Give the update bundle}")"
  [ -d "$state" ] || stop "no update is installed"
  old_kernel="$(cat "$state/old-kernel")"
  new_kernel="$(cat "$state/new-kernel")"
  running="$(uname -r)"
  [ -n "${UBUNTU_M4PRO_TEST_KERNEL:-}" ] && running="$UBUNTU_M4PRO_TEST_KERNEL"
  if [ "$running" != "$old_kernel" ]; then
    # The running kernel cannot be removed, so the rollback runs on the previous kernel.
    mkdir -p "$(dirname "$grub_trial")"
    printf 'GRUB_DEFAULT=saved\nGRUB_TIMEOUT_STYLE=menu\nGRUB_TIMEOUT=5\nGRUB_RECORDFAIL_TIMEOUT=10\n' >"$grub_trial"
    update-grub
    grub-set-default "$(grub_entry "$old_kernel")"
    echo "Restart the Mac. Kernel $old_kernel starts. Then run this command again."
    exit 0
  fi
  check_bundle "$bundle"

  # Each package goes back to its version before the update; packages that the update added go away.
  local targets=() added=()
  while read -r p v; do
    [ "$(dpkg-query -W -f '${Version}' "$p" 2>/dev/null)" = "$v" ] || targets+=("$p=$v")
  done <"$state/from-aurora.txt"
  # Only packages of the new release: a package that you installed after the update stays.
  mapfile -t added < <(join -v 2 "$state/installed-before.txt" <(installed_versions) |
    join - "$state/new-release.txt" | awk '$2 == $3 { print $1 }')

  use_repo "$bundle/old"
  # One apt step: a downgrade breaks the packages that the update added (the new kernel needs the new aurora-audio),
  # so apt removes those in the same step, and nothing else.
  local changes=("${targets[@]}" "${added[@]/%/-}") simulation
  if [ ${#changes[@]} -gt 0 ]; then
    simulation="$(apt-get install -s --allow-downgrades --allow-change-held-packages "${changes[@]}")" ||
      { echo "$simulation"; stop "apt cannot install the previous release"; }
    while read -r p; do
      printf '%s\n' "${added[@]}" | grep -qxF "$p" || stop "the rollback would remove $p, which the update did not add"
    done < <(awk '/^Remv / { print $2 }' <<<"$simulation")
    [ ! -s "$state/held.txt" ] || xargs apt-mark unhold <"$state/held.txt" >/dev/null
    M1N1_UPDATE_DISABLED=1 apt-get install -y --allow-downgrades "${changes[@]}"
    [ ! -s "$state/held.txt" ] || xargs apt-mark hold <"$state/held.txt" >/dev/null
  fi

  rm -f "$grub_trial"
  grub-editenv - unset saved_entry next_entry
  update-grub
  make_stage2 "$old_kernel" any
  mv "$state" "$state.rolled-back-$(date -u +%Y%m%dT%H%M%SZ)"
  echo "The previous release is back. Restart the Mac, so that the previous Stage 2 is committed again."
}

case "${1:-}" in
  --commit) commit_update ;;
  --rollback) rollback_update "${2:-}" ;;
  '' | -*) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
  *) install_update "$1" ;;
esac
