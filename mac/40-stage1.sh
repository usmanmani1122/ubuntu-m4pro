#!/bin/bash
# Step 8: makes Stage 1, the boot object that the boot entry starts, and the script that enrolls it from Recovery.
# Stage 1 is Aura's release build with its configuration block filled in: the EFI partition's ID and the path of
# Stage 2 on it. It is then padded for the M4 execute window. Output: ~/ubuntu-m4pro-work/stage1. It only reads the disk.
#   bash mac/40-stage1.sh
. "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"
need_python
state="$work/disk.env"
[ -f "$state" ] || fail "$state is missing; run: sudo bash mac/30-disk.sh partitions"
# shellcheck source=/dev/null
. "$state"

say "The EFI partition"
esp=""
for device in "$dev/$disk"s*; do
  id="${device##*/}"
  if [ "$(field "$id" PartitionMapPartitionOffset)" = "$ESP_START" ]; then esp="$id"; fi
done
[ -n "$esp" ] || fail "no partition starts at byte $ESP_START"
[ "$(field "$esp" Content)" = EFI ] || fail "$esp is not an EFI partition"
esp_partuuid="$(field "$esp" DiskUUID | tr 'A-F' 'a-f')"
echo "$esp, partition ID $esp_partuuid"

say "The boot entry \"$stub_name\""
volume="$(diskutil apfs list -plist | "$python" -I -c '
import plistlib, sys
name = sys.argv[1]
found = [v["DeviceIdentifier"] for c in plistlib.loads(sys.stdin.buffer.read())["Containers"] for v in c["Volumes"]
         if v.get("Name") == name and "System" in v.get("Roles", [])]
print(found[0] if len(found) == 1 else "")' "$stub_name")"
[ -n "$volume" ] || fail "no single system volume named \"$stub_name\"; set UBUNTU_M4PRO_STUB_NAME to the name you gave the installer"
vgid="$(field "$volume" APFSVolumeGroupID)"
[ -n "$vgid" ] || fail "$volume has no volume group ID"
echo "$volume, volume group $vgid"

say "Aura $AURA_VERSION"
dl="$work/downloads"
fetch "$AURA_STAGE1_URL" "$AURA_STAGE1_SHA256" "$dl/aura-$AURA_VERSION-stage1.zip"
tools="https://raw.githubusercontent.com/aurora-silicon/aura/$AURA_COMMIT/tools"
fetch "$tools/fill_stage1_config.py" "$AURA_FILL_TOOL_SHA256" "$dl/aura-$AURA_VERSION/fill_stage1_config.py"
fetch "$tools/macho_boot_object.py" "$AURA_MACHO_TOOL_SHA256" "$dl/aura-$AURA_VERSION/macho_boot_object.py"
out="$work/stage1"
rm -rf "$out"
mkdir -p "$out"
unzip -q -o "$dl/aura-$AURA_VERSION-stage1.zip" aura.bin -d "$out/tmp"
[ "$(sha256_of "$out/tmp/aura.bin")" = "$AURA_BIN_SHA256" ] || fail "aura.bin does not match its checksum"

say "Stage 1"
"$python" -I "$dl/aura-$AURA_VERSION/fill_stage1_config.py" --input "$out/tmp/aura.bin" --output "$out/tmp/aura-filled.bin" \
  --esp-partuuid "$esp_partuuid" --stage2-path m1n1/boot-ctxr.bin
"$python" -I "$dl/aura-$AURA_VERSION/macho_boot_object.py" --execute-window "$out/tmp/aura-filled.bin" "$out/aura-boot.macho"
rm -rf "$out/tmp"
md5="$(md5 -q "$out/aura-boot.macho" 2>/dev/null || md5sum "$out/aura-boot.macho" | cut -d' ' -f1)"

# Recovery has bash 3.2 and no grep, cat or dirname: the script uses only shell builtins, md5, date, tee, bputil and kmutil.
cat >"$out/enroll.sh" <<EOF
#!/bin/bash
# Run in Recovery (Options), in Terminal: bash <this folder>/enroll.sh
# It enrolls Stage 1 for the boot entry "$stub_name". It changes only that entry's boot object; macOS stays as it is.
cd "\${0%/*}" || exit 1
VGID=$vgid
VOLUME="/Volumes/$stub_name"
OBJ=aura-boot.macho
WANT=$md5
LOG="enroll-\$(date +%Y%m%d-%H%M%S).log"
say() { echo "\$*" | tee -a "\$LOG"; }

say "== \$(date) enroll Aura $AURA_VERSION Stage 1 for EFI partition $esp_partuuid"
got=\$(md5 -q "\$OBJ")
if [ "\$got" != "\$WANT" ]; then say "STOP: \$OBJ MD5 is \$got, expected \$WANT"; exit 1; fi
say "OK: \$OBJ MD5 \$got"
if [ ! -d "\$VOLUME" ]; then say "STOP: \$VOLUME is not mounted. Mount it in Disk Utility, then run this again."; exit 1; fi
say "OK: \$VOLUME is mounted"

ctrr=""
while IFS= read -r line; do
    echo "\$line" >> "\$LOG"
    case "\$line" in *"Kernel CTRR"*) ctrr="\$line" ;; esac
done < <(bputil -d -v "\$VGID" 2>&1)
say "bputil: \${ctrr:-no Kernel CTRR line}"
case "\$ctrr" in
    *Disabled*) say "OK: Kernel CTRR is disabled" ;;
    *)
        say "Kernel CTRR is not disabled. Running bputil -nc (it asks for your password)."
        bputil -nc -v "\$VGID"
        say "bputil -nc exit: \$?"
        ;;
esac

echo
echo "Next: kmutil configure-boot -c \"\$PWD/\$OBJ\" --compress -v \"\$VOLUME\""
printf "Type yes to enroll: "
read -r answer
if [ "\$answer" != yes ]; then say "Stopped before kmutil."; exit 1; fi
kmutil configure-boot -c "\$PWD/\$OBJ" --compress -v "\$VOLUME"
rc=\$?
say "kmutil exit: \$rc"
if [ \$rc -eq 0 ]; then say "Done. Restart: the Mac starts Ubuntu."; fi
exit \$rc
EOF
chmod +x "$out/enroll.sh"
[ -z "${SUDO_USER:-}" ] || chown -R "$SUDO_USER" "$out"
ls -l "$out"
echo "Stage 1: OK (MD5 $md5). Folder for Recovery: $out"
