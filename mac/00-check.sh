#!/bin/bash
# Step 1: checks this Mac and the tools that the next steps need. It only reads; it changes nothing.
#   bash mac/00-check.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

problems=0
ok() { echo "  OK    $*"; }
bad() {
  echo "  FIX   $*"
  problems=$((problems + 1))
}

say "Mac model"
model="$(sysctl -n hw.model)"
case "$model" in
  Mac16,7) ok "$model: MacBook Pro 16-inch, M4 Pro (J616s). This is the tested model." ;;
  Mac16,8) bad "$model: MacBook Pro 14-inch, M4 Pro (J614s) is untested, and the image is built for the 16-inch board. See \"Other Macs\" in README.md." ;;
  *) bad "$model is not supported. Only the MacBook Pro 16-inch, M4 Pro (Mac16,7) is tested." ;;
esac

say "macOS"
echo "  macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
fdesetup status | sed 's/^/  /'

say "Space"
free_bytes="$(diskutil info -plist / | plutil -extract APFSContainerFree raw - 2>/dev/null || echo 0)"
echo "  Free in the macOS container: $((free_bytes / 1000000000)) GB"
if [ "$free_bytes" -lt 80000000000 ]; then
  bad "Ubuntu needs at least 60 GB, and macOS needs room after the resize. Free some space first."
else
  ok "enough free space to give Ubuntu 60 GB or more"
fi

say "Tools"
if [ -x "$python" ]; then ok "Python: $("$python" --version)"; else bad "Python 3.12 from https://www.python.org/downloads/macos/"; fi
if xcode-select -p >/dev/null 2>&1 && command -v swiftc >/dev/null; then
  ok "Command Line Tools ($(xcode-select -p))"
else
  bad "Command Line Tools: run xcode-select --install"
fi
if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  ok "Docker: $(docker version --format '{{.Server.Version}} {{.Server.Arch}}' 2>/dev/null)"
else
  bad "Docker Desktop, OrbStack or Colima, started (docker info must work)"
fi

say "Power"
if pmset -g batt | grep -q "AC Power"; then ok "on power"; else bad "connect the power adapter"; fi

echo
if [ "$problems" -eq 0 ]; then
  echo "Ready for the next step."
else
  echo "Fix the $problems item(s) marked FIX, then run this again."
  exit 1
fi
