# Troubleshooting

| Symptom | Cause and what to do |
|---|---|
| A script stops with `STOP:` | The line says what is wrong. The script stopped before the change, so the disk is as it was before that step. |
| The Asahi installer stops with an error before the resize | Nothing changed. Run `bash mac/10-installer.sh` again. |
| The Asahi installer stops after the resize | macOS is smaller and the space is free. This is safe. Run the installer again, and choose `f` for the free space. If a partial container of the boot entry exists, delete it first (see [uninstall](uninstall.md), step 3). |
| Recovery says "did not boot in One True RecoveryOS" | You released the power button too early. Press Enter, shut down, and do step 3.5 again. |
| `enroll.sh` or the installer's Recovery step fails with `code pairing (17)` | Recovery checks the startup disk. In macOS, set **Ubuntu** as the startup disk (System Settings → General → Startup Disk), shut down fully, then enter Recovery again. |
| In Recovery, `enroll.sh` says "No such file" | FileVault keeps the macOS data volume locked. Unlock it with `diskutil apfs unlockVolume` (README step 9.4), then run the script again. |
| `kmutil` says that it could not change the boot policy | Recovery was not started from a full power-off. Shut down, wait 10 seconds, then hold the power button. |
| After step 3, the new entry shows the Apple logo several times and asks to reinstall macOS | Expected: m1n1 cannot run on the M4. Choose **Macintosh HD** in the startup options. Stage 1 replaces m1n1 in step 9. |
| The Mac does not start macOS | Hold the power button until "Loading startup options", and choose **Macintosh HD**. If that fails, choose **Options**, then **Startup Disk** in Recovery. |
| The screen stays black or shows only `=>` after Stage 1 | U-Boot did not find GRUB. Check that step 7 ended with `Write: OK`. Write the EFI image again with `sudo bash mac/30-disk.sh esp`. |
| Ubuntu starts, but Wi-Fi or Bluetooth is missing | The firmware from step 4 is not on the EFI partition. Run steps 4, 5 and `sudo bash mac/30-disk.sh esp` again. |
| The keyboard backlight never turns on by itself | Check the light sensor: `cat /sys/bus/iio/devices/iio:device*/in_illuminance_input` in a bright and a dark place. It reads 0 without the calibration from step 4. |
| The screen stays bright in a dark room | GNOME's automatic brightness: turn it off in **Settings → Power**, then set the brightness by hand. |

To report a problem, run `sudo collect-logs` in Ubuntu and open an issue with the file. Read the file first: it can include serial numbers and network names.
