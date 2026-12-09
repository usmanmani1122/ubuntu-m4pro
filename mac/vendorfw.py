"""Collects the Apple firmware that Linux needs on this Mac, with Aurora's firmware code. It only reads.

Usage: python3 vendorfw.py <aurora-installer checkout> <IPSW URL> <trackpad SHA-256> <output folder>

- Wi-Fi and Bluetooth: from macOS (/usr/share/firmware).
- Light sensor calibration (apple/aop-als-cal.bin): from this Mac's registry. It is unique to each Mac.
- Trackpad (apple/tpmtfw-j616s.bin): from the macOS restore image, read over HTTPS (about 1 MB, not the whole file).
- Camera sensor tuning (apple/isp_2224_01XX.dat): from the macOS camera program (appleh16camerad). Without it the
  camera streams without its noise reduction and colour settings.

Output: firmware.cpio and firmware.tar (the format that Aurora's boot scripts load from the EFI partition),
manifest.txt, aop-als-cal.bin and isp_2224_01XX.dat. These are Apple's files: never share or publish them.
"""

import hashlib
import os
import shutil
import sys
import tempfile

MACHINE = "j616s"
CAMERA_TUNING = "apple/isp_2224_01XX.dat"


def trackpad_files(ipsw_url, trackpad_sha256):
    from asahi_firmware.multitouch import MultitouchFWCollection
    from asahi_firmware.remotezip import RemoteZip

    with tempfile.TemporaryDirectory() as tmp:
        folder = os.path.join(tmp, MACHINE)
        os.makedirs(folder)
        member = RemoteZip(ipsw_url).members[f"Firmware/{MACHINE.capitalize()}_Multitouch.im4p"]
        with open(os.path.join(folder, "Multitouch.im4p"), "wb") as f:
            f.write(member.read())
        files = sorted(MultitouchFWCollection(tmp).files())
    names = [name for name, _ in files]
    if names != [f"apple/tpmtfw-{MACHINE}.bin"]:
        sys.exit(f"vendorfw.py: unexpected trackpad files {names}")
    digest = hashlib.sha256(files[0][1].data).hexdigest()
    if digest != trackpad_sha256:
        sys.exit(f"vendorfw.py: the trackpad firmware has SHA-256 {digest}, expected {trackpad_sha256}")
    return files


def main(ipsw_url, trackpad_sha256, out):
    from asahi_firmware.als import AlsFWCollection
    from asahi_firmware.bluetooth import BluetoothFWCollection
    from asahi_firmware.core import FWPackage
    from asahi_firmware.isp import ISPFWCollection
    from asahi_firmware.wifi import WiFiFWCollection

    if os.path.exists(out):
        shutil.rmtree(out)
    os.makedirs(out)
    als = sorted(AlsFWCollection().files())
    calibration = [fw for name, fw in als if name == "apple/aop-als-cal.bin"]
    if not calibration:
        sys.exit("vendorfw.py: no light sensor calibration in this Mac's registry")
    package = FWPackage(out)
    package.add_files(sorted(WiFiFWCollection("/usr/share/firmware/wifi/").files()))
    package.add_files(sorted(BluetoothFWCollection("/usr/share/firmware/bluetooth/").files()))
    package.add_files(als)
    package.add_files(trackpad_files(ipsw_url, trackpad_sha256))
    camera = sorted(ISPFWCollection("/").files())
    tuning = [fw for name, fw in camera if name == CAMERA_TUNING]
    if not tuning:
        sys.exit(f"vendorfw.py: no {CAMERA_TUNING} in the macOS camera program")
    package.add_files(camera)
    package.close()
    with open(os.path.join(out, "aop-als-cal.bin"), "wb") as f:
        f.write(calibration[0].data)
    with open(os.path.join(out, os.path.basename(CAMERA_TUNING)), "wb") as f:
        f.write(tuning[0].data)

    manifest = open(os.path.join(out, "manifest.txt")).read().splitlines()
    wanted = [
        "brcmfmac4388c2-pcie.apple,hostomel",
        "brcmbt4388",
        "apple/aop-als-cal.bin",
        f"apple/tpmtfw-{MACHINE}.bin",
        CAMERA_TUNING,
    ]
    for needle in wanted:
        if not any(needle in line for line in manifest):
            sys.exit(f"vendorfw.py: {needle} is missing from the firmware package")
    print(f"{out}: {len(manifest)} files, with the Wi-Fi, Bluetooth, light sensor, trackpad and camera files for this Mac")


if __name__ == "__main__":
    checkout, ipsw_url, trackpad_sha256, out = sys.argv[1:]
    sys.path.insert(0, checkout)
    main(ipsw_url, trackpad_sha256, out)
