#!/bin/bash
# Step 3: makes the boot entry with the Asahi Linux installer: it shrinks macOS and adds a small macOS 26.6.2 boot stub
# with "Permissive Security". Nothing is installed on the Mac: the installer runs from a folder, with the python.org
# Python. Needs build/build.sh m1n1 first.
#   bash mac/10-installer.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"
need_python
command -v swiftc >/dev/null || fail "no swiftc; run xcode-select --install"
m1n1="$work/build/m1n1.bin"
[ -f "$m1n1" ] || fail "$m1n1 is missing; run: bash build/build.sh m1n1"

say "Sources"
src="$work/src"
git_at https://github.com/AsahiLinux/asahi-installer "$ASAHI_INSTALLER_COMMIT" "$src/asahi-installer"
if ! grep -q '"j616sap"' "$src/asahi-installer/src/main.py"; then
  for patch in "$repo_root"/patches/asahi-installer/*.patch; do
    git -C "$src/asahi-installer" apply "$patch" || fail "$(basename "$patch") does not apply"
  done
fi
git_at https://github.com/AsahiLinux/asahi-installer-data "$ASAHI_INSTALLER_DATA_COMMIT" "$src/asahi-installer-data"
fetch "$ARTWORK_URL" "$ARTWORK_SHA256" "$src/AsahiLinux_logomark.icns"

say "Installer folder"
out="$work/installer"
rm -rf "$out"
mkdir -p "$out/boot"
cp -R "$src/asahi-installer/src/." "$out/"
# aea-key unwraps the key of the restore image's encrypted BaseSystem (macOS 26 stubs need it).
swiftc -O -o "$out/aea-key" "$out/aea-key.swift"
rm "$out/aea-key.swift"
rm -rf "$out/asahi_firmware"
cp -R "$src/asahi-installer/asahi_firmware" "$out/"
cp "$src/asahi-installer-data/data/installer_data.json" "$out/"
cp "$src/AsahiLinux_logomark.icns" "$out/logo.icns"
cp "$m1n1" "$out/boot/m1n1.bin"
echo "ubuntu-m4pro-$(git -C "$src/asahi-installer" rev-parse --short HEAD)" >"$out/version.tag"
cat >"$out/run.sh" <<RUN
#!/bin/sh
# Expert mode shows the M4 Pro entry. No REPORT variable, so the installer sends no statistics.
cd "\$(dirname "\$0")" || exit 1
exec sudo env LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 EXPERT=1 PATH=/usr/bin:/bin:/usr/sbin:/sbin \\
  arch -arm64 "$python" main.py
RUN
chmod +x "$out/run.sh"
echo "Installer folder: $out"

cat <<EOF

The installer asks questions. Answer them as README.md step 3 says:
  - "Enable expert mode?": y
  - r: resize macOS. Keep at least 60 GB free for Ubuntu.
  - f: install into the free space, then "Tethered boot (m1n1, for development)".
  - Name: $stub_name
It asks for your password, then tells you how to shut down and finish in Recovery.
EOF
confirm "Start the installer now? It changes the disk and adds a boot entry."
exec "$out/run.sh"
