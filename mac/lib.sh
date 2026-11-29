# Shared by the mac/ scripts. macOS has bash 3.2, so these scripts use no newer bash features.
# shellcheck shell=bash
# The variables are for the scripts that source this file.
# shellcheck disable=SC2034
set -o errexit -o nounset -o pipefail

repo_root="$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
. "$repo_root/versions.env"

# Everything the scripts download or make goes here. Nothing goes into the repository folder.
# Under sudo it is still the user's folder.
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  user_home="$(eval echo "~$SUDO_USER")"
else
  user_home="$HOME"
fi
work="${UBUNTU_M4PRO_WORK:-$user_home/ubuntu-m4pro-work}"
# The name you gave the boot entry in the Asahi installer. The startup picker shows it.
stub_name="${UBUNTU_M4PRO_STUB_NAME:-Ubuntu}"
# The Python from python.org. The Asahi installer needs it, and the other scripts use the same one.
python="${UBUNTU_M4PRO_PYTHON:-/Library/Frameworks/Python.framework/Versions/3.12/bin/python3}"
# Device files of the internal disk. The tests point this at a folder of ordinary files.
dev="${UBUNTU_M4PRO_DEV:-/dev}"
disk="${UBUNTU_M4PRO_DISK:-disk0}"

say() { echo "== $*"; }
fail() {
  echo "STOP: $*" >&2
  exit 1
}
confirm() {
  local answer
  echo
  echo "$1"
  read -r -p "Type yes to continue: " answer
  [ "$answer" = yes ] || fail "not confirmed; nothing was changed by this step"
}
sha256_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# fetch <url> <sha256> <output file>: download once, and check the checksum every time.
fetch() {
  local url="$1" want="$2" out="$3"
  if [ ! -f "$out" ]; then
    mkdir -p "$(dirname "$out")"
    curl -fL --retry 3 --progress-bar -o "$out.part" "$url" || fail "cannot download $url"
    mv "$out.part" "$out"
  fi
  [ "$(sha256_of "$out")" = "$want" ] || fail "$out does not match its checksum in versions.env; delete it and run again"
}

# git_at <url> <commit> <folder>: a checkout of one exact commit.
git_at() {
  local url="$1" commit="$2" dir="$3"
  if [ ! -d "$dir/.git" ]; then
    git init -q "$dir"
    git -C "$dir" remote add origin "$url"
  fi
  if [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" != "$commit" ]; then
    git -C "$dir" fetch -q --depth 1 origin "$commit"
    git -C "$dir" checkout -q --force FETCH_HEAD
  fi
  [ "$(git -C "$dir" rev-parse HEAD)" = "$commit" ] || fail "$dir is not at $commit"
}

need_python() {
  [ -x "$python" ] || fail "no Python at $python. Install Python 3.12 from https://www.python.org/downloads/macos/"
}

# field <disk or partition> <key>: one value from "diskutil info -plist".
field() { diskutil info -plist "$1" | plutil -extract "$2" raw -; }
