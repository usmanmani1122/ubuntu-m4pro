# Ubuntu on the MacBook Pro 16-inch (M4 Pro)

Native Ubuntu 26.04 LTS on the MacBook Pro 16-inch with the M4 Pro chip, next to macOS. Ubuntu runs on the hardware directly; nothing is emulated. The kernel, the boot chain, the GPU driver and the Touch ID stack come from [Aurora Silicon](https://github.com/aurora-silicon), which builds on [Asahi Linux](https://asahilinux.org). This repository adds Ubuntu: scripts that build an Ubuntu image with Aurora's hardware support, and the steps to install it.

> [!WARNING]
> This is an unofficial community project, and it has no warranty. It changes your Mac's disk and the boot policy of a new boot entry. A mistake can make macOS hard to start. Back up your Mac before you start. Aurora Silicon and Asahi Linux do not support this Ubuntu port; do not report its problems to them.

## Status

Tested on one MacBook Pro 16-inch, M4 Pro (`Mac16,7`, board J616s), with macOS 26.7.

| Works | Partly | Not tested |
|---|---|---|
| Keyboard, trackpad, display, Wi-Fi | Bluetooth: the adapter starts; pairing a device is not tested | External displays over USB-C, USB-C data |
| GPU acceleration (OpenGL 4.6, Vulkan 1.4) | Screen brightness: the lowest level is about the third level on macOS | Sound over HDMI |
| Speakers (with Aurora's speaker protection) | GNOME's automatic brightness keeps the screen bright in a dark room: turn it off in Settings → Power | Microphones, headphone jack |
| Keyboard backlight, also automatic with the light sensor | Suspend: closing the lid suspends (s2idle, the only sleep mode), and the Mac wakes when you open it (one test). Battery use while asleep is not measured | |
| External display over HDMI | | |
| Touch ID (optional, see [Touch ID](#touch-id)) | | |
| Battery level, charging, CPU frequency scaling, Docker, VS Code, Chrome | | |
| Camera, with Aurora's noise filter (in Chrome, see [Camera](#camera)) | | |
| Trackpad with a resting palm: Ubuntu's libinput stops the pointer when six or more contacts move at once, so the image has a patched libinput (see [Trackpad: the pointer stops](#trackpad-the-pointer-stops)) | | |
| Top bar clock: the notch hides the middle of GNOME's top bar, so a small GNOME extension in the image moves the clock to the right | | |

### Other Macs

- **MacBook Pro 14-inch, M4 Pro (`Mac16,8`, J614s):** untested. The image is built for the 16-inch board (its device tree and trackpad firmware), so the scripts stop on the 14-inch. If you want to help to add it, open an issue.
- **Other Macs:** not supported by these scripts. For Linux on other Apple silicon Macs, see [Asahi Linux](https://asahilinux.org) and [Aurora Silicon](https://github.com/aurora-silicon/aurora-distributions).

## How it works

The Mac starts Linux through a chain of small programs. The installer makes a new boot entry with a macOS 26.6.2 boot stub and "Permissive Security" (only for that entry; macOS keeps "Full Security").

1. iBoot (Apple's boot loader) starts **Stage 1**: Aura, Aurora's boot loader, enrolled in the new boot entry. On M4 Macs, iBoot runs code only inside a locked execute window, so Stage 1 is padded to fit it.
2. Stage 1 reads **Stage 2** (`m1n1/boot-ctxr.bin`) from the EFI partition: Aura's second stage, the Mac's device tree and U-Boot.
3. U-Boot starts **GRUB** from the EFI partition.
4. GRUB starts the **Aurora kernel** (Linux 7.3) and Ubuntu from the Linux partition.

The disk gets two new partitions after the boot entry: an EFI partition (1 GiB, FAT32) and a Linux partition (ext4, the rest of the free space). macOS and its data stay as they are.

## What you need

- A MacBook Pro 16-inch, M4 Pro, with macOS 26, on its power adapter.
- About 2 hours, and your macOS administrator password.
- At least 60 GB for Ubuntu. You can give macOS's space to Ubuntu in step 3.
- A backup of your Mac (for example Time Machine).
- These tools on the Mac:
  - [Python 3.12 from python.org](https://www.python.org/downloads/macos/). The Asahi installer needs it.
  - The Command Line Tools: run `xcode-select --install`.
  - Docker: [Docker Desktop](https://www.docker.com/products/docker-desktop/), [OrbStack](https://orbstack.dev) or [Colima](https://github.com/abiosoft/colima). Give it at least 30 GB of disk.
- This repository: `git clone https://github.com/usmanmani1122/ubuntu-m4pro && cd ubuntu-m4pro`

The scripts keep everything they download and make in `~/ubuntu-m4pro-work`. Some of it is Apple's firmware and your Mac's own calibration data: do not share that folder.

## Install

Do the steps in this order. Each script checks its inputs and stops with a line that starts with `STOP:` when something is wrong. A script that changes the disk shows what it will do and asks you to type `yes` first.

### 1. Check the Mac

```bash
bash mac/00-check.sh
```

It reads only. Fix each item marked `FIX`, then run it again.

### 2. Get m1n1

```bash
bash build/build.sh m1n1
```

The Asahi installer needs m1n1 (the Asahi boot loader); the script takes it from Ubuntu's `m1n1` package. On the M4 it cannot start; Stage 1 replaces it in step 9.

### 3. Make the boot entry (Asahi installer)

```bash
bash mac/10-installer.sh
```

The script prepares the Asahi installer with the changes for the M4 Pro in `patches/asahi-installer`, then starts it after you type `yes`. Answer its questions:

1. At "Enable expert mode?", answer `y`. The M4 Pro entry is for development only, so the installer shows it only in expert mode.
2. Choose `r` to resize macOS, then choose the macOS partition (`1`).
   - The installer can warn about "a large amount of overhead space" and ask "Continue anyway?". Answer `y`. The warning only limits how small macOS can be.
   - Give macOS's new size, for example `191GB`. Keep at least 60 GB free for Ubuntu.
   - The resize takes some minutes, and the Mac can appear to freeze. The disk check can show `warning:` lines and say that a volume "needs to be repaired". Only the last lines are important: `The container ... appears to be OK` and `Storage system check exit code is 0`.
3. Choose `f` to install into the free space, then **Tethered boot (m1n1, for development)**. The entry uses only 2.5 GB; the rest stays free for Ubuntu.
4. As the name, enter `Ubuntu`. (If you use another name, set `UBUNTU_M4PRO_STUB_NAME` to it for step 8.) At the macOS version for the boot firmware, press Enter (26.6.2). The installer downloads the macOS boot files (about 3 GB).
5. The installer asks for your password, then tells you to shut down and to finish in Recovery. Do what it says:
   1. Wait until the screen is black, then wait 25 seconds more.
   2. Press and hold the power button one time, until "Loading startup options" or a spinner shows.
   3. Choose **Ubuntu** and click **Continue**.
   4. If Recovery asks you to "Select a volume to recover", choose **Macintosh HD** and sign in.
   5. Recovery opens Terminal with "Asahi Linux installer (second step)". Press Enter at each message.
   6. `bputil` asks for your password. Then it shows the new security policy of the Ubuntu entry only, for example `Security Mode: Permissive` and `Kernel CTRR Status: Disabled`. macOS keeps its own security level.
   7. `kmutil` asks "Are you sure you want to do this? (enter y or n)". Type `y`, then your password.
   8. Expected end: `installing boot object... done.` and `Installation complete! Press enter to reboot.` Press Enter.
6. The Mac restarts into the new entry. **It does not start**: the Apple logo shows several times, then a screen says that macOS must be reinstalled. This is expected, because m1n1 cannot run on the M4. The installer warns that this screen means a mistake, but that is true only if you see it before the second step in Recovery. Hold the power button until the Mac is off, then hold it again until "Loading startup options" shows, and choose **Macintosh HD**.
7. The installer made **Ubuntu** the startup disk, so each restart goes to the entry that does not start. Until step 9, set **Macintosh HD** in **System Settings → General → Startup Disk**.

If the installer stops with an error, see [troubleshooting](docs/troubleshooting.md).

### 4. Collect the firmware

```bash
bash mac/20-firmware.sh
```

It reads the Wi-Fi and Bluetooth firmware, the light sensor calibration and the camera sensor tuning from macOS, and downloads the trackpad firmware from Apple's restore image (about 1 MB of it). Output: `~/ubuntu-m4pro-work/vendorfw`. Without the camera sensor tuning, the camera picture is very grainy.

### 5. Build the Ubuntu image

```bash
bash build/build.sh image
```

Start Docker Desktop first. It does not start by itself after the restarts in step 3.

It takes about 20 to 35 minutes. It downloads Ubuntu's packages and Aurora's packages, rebuilds Ubuntu's libinput with a fix for the trackpad, and builds a root image (12 GB; it grows to the full partition at the first boot) and an EFI partition image. The image has Aurora's kernel, Mesa (GPU) and keyboard backlight service, and your firmware. Output: `~/ubuntu-m4pro-work/build/out`.

### 6. Make the partitions

```bash
sudo bash mac/30-disk.sh partitions
```

It finds the free space after the boot entry, shows it, and asks for `yes`. Then it makes a 1 GiB EFI partition and a Linux partition in that space only. `diskutil` can also add an empty 128 MiB `Apple_Boot` partition after the Linux partition; that is normal.

### 7. Write the images

```bash
sudo bash mac/30-disk.sh write
```

It writes the two images to the two new partitions, then reads them back and compares the checksums. Expected end: `Write: OK`. If macOS says that a disk is not readable, click **Ignore**, never **Initialize**.

### 8. Make Stage 1

```bash
bash mac/40-stage1.sh
```

It downloads Aura's Stage 1 release, writes the ID of your EFI partition into it, pads it for the M4 execute window, and writes `enroll.sh` for Recovery. Output: `~/ubuntu-m4pro-work/stage1`. It does not change the disk.

### 9. Enroll Stage 1 in Recovery

1. In macOS, open **System Settings → General → Startup Disk**. Select **Ubuntu** and enter your password. Do not click Restart; close the window. Recovery accepts the change only for the startup disk.
2. Choose **Apple menu → Shut Down**. Wait until the screen and the keyboard light are off (about 10 seconds).
3. Press and hold the power button until "Loading startup options" shows. Choose **Options**, sign in, and open **Utilities → Terminal**.
4. With FileVault on, Recovery keeps the macOS data volume locked, and the script on it is not available. Unlock it:
   ```bash
   diskutil apfs list | grep -E "APFS Volume Disk|Name:|FileVault"
   diskutil apfs unlockVolume <the identifier of "Macintosh HD - Data", for example disk4s1>
   ```
   Enter your macOS password at "Passphrase". Expected: `Unlocked and mounted APFS Volume`. You can also select **Macintosh HD - Data** in Disk Utility and click **Mount**.
5. Run the script. Replace `<you>` with your macOS user name:
   ```bash
   bash "/Volumes/Macintosh HD - Data/Users/<you>/ubuntu-m4pro-work/stage1/enroll.sh"
   ```
   If it says "No such file", use `/Volumes/Macintosh HD/Users/<you>/ubuntu-m4pro-work/stage1/enroll.sh`. If it says that `/Volumes/Ubuntu` is not mounted, mount the **Ubuntu** volume in Disk Utility, then run it again.
6. The script checks the MD5 of Stage 1, the Ubuntu volume and CTRR. Type `yes`. When `kmutil` asks, type `y` and your password.
7. Expected end: `kmutil exit: 0` and `Done. Restart: the Mac starts Ubuntu.` Choose **Apple menu → Restart**.

### 10. First boot

The Mac starts Ubuntu. The first boot shows the kernel log on the screen and takes a few minutes longer: it grows the file system and makes an 8 GB swap file. Then GNOME's first-time setup asks for the language, the keyboard, Wi-Fi and your user account.

## After the installation

### Choose the system at startup

- To start the other system once: hold the power button until "Loading startup options" shows, and choose **Macintosh HD** or **Ubuntu**.
- To change the default: in macOS, **System Settings → General → Startup Disk**. In the startup options, hold the Option key: the button changes to **Always Use**.

### Closing the lid

Closing the lid suspends the Mac, as on Ubuntu, unless an external display is connected. To keep the Mac awake with the lid closed on the charger, but let it sleep on battery:

```bash
sudo mkdir -p /etc/systemd/logind.conf.d
printf '[Login]\nHandleLidSwitchExternalPower=ignore\n' | sudo tee /etc/systemd/logind.conf.d/50-lid.conf
sudo systemctl reload systemd-logind
```

The reload applies the change at once; it does not end your session. To keep the Mac awake on battery too, use `printf '[Login]\nHandleLidSwitch=ignore\nHandleLidSwitchExternalPower=ignore\n'` in the second command. A Mac with the lid closed has less air flow and stays warmer, and on battery it uses power until the battery is empty. GNOME still locks the screen and turns the display off after the idle time. To undo: `sudo rm /etc/systemd/logind.conf.d/50-lid.conf && sudo systemctl reload systemd-logind`.

### Touch ID

Touch ID works on this Mac, but it is optional, because Linux uses the Secure Enclave that macOS also uses. Aurora's driver protects macOS's records: it refuses every write to a record that Linux did not create (`xART guard` level 1). On the tested Mac, macOS Touch ID still worked after Linux enrolled a finger.

1. In macOS, check that Touch ID works.
2. In Ubuntu, install the stack. It keeps Ubuntu's fingerprint packages in `~/touchid-rollback`:
   ```bash
   bash /opt/ubuntu-m4pro/install-touchid.sh
   ```
3. Restart Ubuntu, and log in with your password. (After each boot, Touch ID waits for the first password, as on macOS.)
4. Enroll a finger, then check it. The script stops if the guard refuses a write:
   ```bash
   bash /opt/ubuntu-m4pro/enroll-touchid.sh
   ```
5. Restart, log in with your password, and check the finger again: `bash /opt/ubuntu-m4pro/enroll-touchid.sh --verify`.
6. Start macOS, and check that Touch ID still works there.
7. In Ubuntu, use the finger for login, the lock screen and `sudo`: `sudo pam-auth-update --enable fprintd`.

To undo: `sudo pam-auth-update --disable fprintd`, then `bash /opt/ubuntu-m4pro/install-touchid.sh --rollback`.

### Trackpad: the pointer stops

libinput reads at most 64 events in one frame. This trackpad sends more when six or more contacts move at once, for example when a palm rests on it. libinput then drops the touch-up events, the pointer stops, and clicks still work. The image has Ubuntu's libinput, rebuilt with a 256-event frame (`patches/libinput`; the libinput maintainer agreed to this change in [issue 1365](https://gitlab.freedesktop.org/libinput/libinput/-/issues/1365)).

If you installed Ubuntu from an older image, or an Ubuntu update replaced the patched libinput:

1. Build the packages, on the Mac in macOS or on any arm64 machine with Docker. Output: `~/ubuntu-m4pro-work/build/libinput`.
   ```bash
   bash build/build.sh libinput
   ```
2. Copy that folder to Ubuntu (a USB drive works), and install it there. The script installs only the libinput packages that are installed now:
   ```bash
   bash /opt/ubuntu-m4pro/install-libinput.sh <the copied libinput folder>
   ```
   On an older image, `install-libinput.sh` is in `ubuntu/` in this repository.
3. Log out and log in again.

To check it: `journalctl --user -b | grep -c "frame overflow"` shows 0. To undo: `bash /opt/ubuntu-m4pro/install-libinput.sh --rollback`, then log out and log in again.

### Camera

The camera needs the camera sensor tuning from macOS (`apple/isp_2224_01XX.dat`, from step 4). Without it, the camera works, but the picture is very grainy. The image also has Aurora's camera filter (`aurora-camera-denoise`), which takes the remaining grain out as macOS does. The filter adds the camera "MacBook Pro Camera". The camera without the filter has "(V4L2)" at the end of its name.

Chrome opens the camera directly by default, so it does not use the filter:

1. Open `chrome://flags/#enable-webrtc-pipewire-camera`, set it to Enabled, and restart Chrome.
2. In the meeting settings, select the camera without "(V4L2)" in its name.

If you installed Ubuntu from an older image, the camera sensor tuning is not installed:

1. In macOS, run `bash mac/20-firmware.sh`.
2. Copy `~/ubuntu-m4pro-work/vendorfw/isp_2224_01XX.dat` to Ubuntu (a USB drive works), and install it there:
   ```bash
   sudo install -D -m 0644 <the copied file> /lib/firmware/apple/isp_2224_01XX.dat
   ```
3. Close the camera in every app, and open it again.

To check it: after you open the camera, `sudo dmesg | grep setfile` does not show `missing` for the last stream. The camera filter comes with [Update Aurora's packages](#update-auroras-packages). Its settings are in `/usr/share/aurora-camera-denoise/examples/denoise.conf`. To turn the filter off: `systemctl --user mask --now aurora-camera-denoise`.

### Updates

Ubuntu's own packages update as usual, from the release, its updates and the security updates (`/etc/apt/sources.list.d/ubuntu.sources`). A service of a package that you install starts at boot, as on Ubuntu. The image offers only LTS releases (`Prompt=lts` in `/etc/update-manager/release-upgrades`): do not upgrade to an interim release such as 26.10, because it replaces the 26.04 base that Aurora's packages need. A newer Ubuntu libinput replaces the patched one; if the pointer stops again, build and install it again (see [Trackpad: the pointer stops](#trackpad-the-pointer-stops)) after this repository updates `LIBINPUT_VERSION` in `versions.env`. Aurora's packages (the kernel, the boot chain, Mesa, the audio and Touch ID packages) do not update by themselves, because the image has no online source for them; Mesa is held so that Ubuntu's Mesa, which has no driver for this GPU, does not replace it. To move to the Aurora release in `versions.env`, use the update bundle (see [Update Aurora's packages](#update-auroras-packages)).

### A Mac installed before 2026-12-27

Images from before 2026-12-27 have three faults. Fix them once, in Ubuntu:

1. The image has no source for Ubuntu's updates and security updates. Add them, then update:
   ```bash
   sudo tee /etc/apt/sources.list.d/ubuntu.sources >/dev/null <<'EOF'
   Types: deb
   URIs: http://ports.ubuntu.com/ubuntu-ports
   Suites: resolute resolute-updates resolute-backports
   Components: main restricted universe multiverse
   Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

   Types: deb
   URIs: http://ports.ubuntu.com/ubuntu-ports
   Suites: resolute-security
   Components: main restricted universe multiverse
   Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
   EOF
   echo "# Ubuntu sources are in /etc/apt/sources.list.d/ubuntu.sources" | sudo tee /etc/apt/sources.list >/dev/null
   sudo apt update && sudo apt full-upgrade
   ```
   Before you answer `Y`, check that apt removes no package.
2. A service of a package that you install stays off: Aurora's `99-aurora-default.preset` turns off every service that no other preset names. Hide it, then apply the presets again to the services that you installed since the installation (Docker in this example):
   ```bash
   sudo mkdir -p /etc/systemd/system-preset && sudo ln -s /dev/null /etc/systemd/system-preset/99-aurora-default.preset
   sudo systemctl preset containerd.service docker.socket docker.service
   ```
3. Ubuntu's `libinput-tools`, which Toshy and other tools need, cannot install, because it requires exactly Ubuntu's libinput. Copy `~/ubuntu-m4pro-work/build/libinput/libinput-tools_*.deb` from step 5 to Ubuntu (a USB drive works), and install it there: `sudo apt install ./libinput-tools_*.deb`.

### Update Aurora's packages

Each time this repository moves `DEBIAN_AURORA_RELEASE` in `versions.env`, a Mac with the previous image can update to it. The update from `testing-20261125.10` to `testing-20261208.68` fixes a speaker firmware crash: the speakers stay silent until a restart, and a video with sound stops in the browser. The update also moves the speakers to Aurora's speakerguardd v2 (see step 5).

1. Build the bundle, on the Mac in macOS or on any arm64 machine with Docker. Output: `~/ubuntu-m4pro-work/build/aurora-update` (about 1 GB, with the previous release for the rollback):
   ```bash
   bash build/build.sh update
   ```
2. Copy that folder to Ubuntu (a USB drive works), and install it there:
   ```bash
   sudo bash <the copied folder>/update-aurora.sh <the copied folder>
   ```
   The script updates only the packages that came from the previous release. It removes only packages of that release that the new one replaces, and it stops before it changes anything if apt wants to remove another package. It also makes PipeWire wait at login until the session can open the sound cards, as the image does: without it, the microphone and the speakers can be missing after you log out and in again. If Aurora's camera filter is not installed, the script installs it (see [Camera](#camera)).
3. Restart. Only this boot starts the new kernel: the previous kernel stays the default. The new Stage 2 (device trees, U-Boot) is Aurora's one-boot trial, which `aurora-stage2-commit.service` accepts when the boot finishes.
4. Check the speakers, the screen, the keyboard, the trackpad, Wi-Fi and Touch ID. Then make the new kernel the default:
   ```bash
   sudo bash <the copied folder>/update-aurora.sh --commit
   ```
5. The speakers: at the first boot with network, `aurora-speaker-upgrade.service` reads this Mac's speaker tuning from Apple's restore image (about 26 MB) and moves the speakers to speakerguardd v2 after a silent self-check. This takes about 10 minutes after the boot. Until it is done, the speakers are silent and the volume stays at 100 %. When `sudo aurora-speaker-upgrade status` shows `"switched": true`, the speakers and the volume work. If the check refuses, the kernel's own volume limit protects the speakers, so they can be quieter.

If the new kernel does not start, turn the Mac off and on: the previous kernel starts. GRUB shows its menu for 5 seconds until `--commit`, but the built-in keyboard does not work there. To start the new kernel one more time, run `sudo grub-reboot "<the GRUB id of its entry>"` (the id is in `/boot/grub/grub.cfg`, for example `gnulinux-advanced-<root UUID>>gnulinux-<kernel>-advanced-<root UUID>`), then restart. If the Mac restarts by itself about 12 minutes after a boot, Aurora's guard did not accept the new Stage 2 and went back to the previous one.

To undo: `sudo bash <the copied folder>/update-aurora.sh --rollback <the copied folder>`. When the new kernel runs, the script first makes the previous kernel the default and asks you to restart; run the same command again after the restart.

### Logs for a problem report

```bash
sudo collect-logs
```

It writes `~/ubuntu-m4pro-logs-<date>.tar.gz`. Read it before you attach it to a public issue: it can include serial numbers and network names.

## Remove Ubuntu

See [docs/uninstall.md](docs/uninstall.md).

## Credits

This project only puts other people's work together for Ubuntu. See [CREDITS.md](CREDITS.md) for each project that it uses and its license.

## License

The scripts and documents in this repository are under the [MIT license](LICENSE). The patches in `patches/asahi-installer` change the Asahi Linux installer and are under its MIT license. The patch in `patches/libinput` changes libinput and is under its MIT license. The software that the scripts download keeps its own license (see [CREDITS.md](CREDITS.md)). Apple's firmware is not in this repository: the scripts read it from your own Mac and Apple's servers.
