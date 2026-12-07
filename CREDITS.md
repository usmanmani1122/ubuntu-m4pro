# Credits

This repository has no hardware support of its own. It builds Ubuntu with the work of these projects, and it would not exist without them. The scripts download each part from its source at the version in [versions.env](versions.env); this repository redistributes none of it.

| Project | What this repository uses | License |
|---|---|---|
| [Aurora Silicon](https://github.com/aurora-silicon) | The work that makes Linux run on M4 Macs, which this port depends on completely | See each project |
| [aurora-silicon/aura](https://github.com/aurora-silicon/aura) | Stage 1 and Stage 2 boot loader, and its tools that fill and pad Stage 1 (`fill_stage1_config.py`, `macho_boot_object.py`) | GPL-2.0-only for Aurora's code, MIT for the code from m1n1 |
| [aurora-silicon/linux](https://github.com/aurora-silicon/linux) | The Linux kernel with the M4 Pro drivers (through the `linux-image-aurora` package) | GPL-2.0 |
| [aurora-silicon/debian-aurora](https://github.com/aurora-silicon/debian-aurora) | The package repository: kernel, U-Boot, boot scripts, firmware tools, Mesa, speaker protection, the keyboard backlight service and the Touch ID stack | Each package's own license |
| [aurora-silicon/mesa](https://github.com/aurora-silicon/mesa) | The GPU driver (OpenGL and Vulkan), through debian-aurora | MIT and others |
| [aurora-silicon/kbd-light](https://github.com/aurora-silicon/kbd-light) | The automatic keyboard backlight service, through debian-aurora | MIT |
| [aurora-silicon/aurora-installer](https://github.com/aurora-silicon/aurora-installer) | Its firmware collection code (`asahi_firmware`): Wi-Fi, Bluetooth, the light sensor calibration and the trackpad firmware | MIT |
| [Asahi Linux](https://asahilinux.org) | The foundation of all of the above: m1n1, the Apple silicon drivers, the reverse engineering of the hardware | See each project |
| [AsahiLinux/asahi-installer](https://github.com/AsahiLinux/asahi-installer) | The installer that makes the boot entry (with the changes in `patches/asahi-installer`) | MIT |
| [AsahiLinux/asahi-installer-data](https://github.com/AsahiLinux/asahi-installer-data) | The installer's data | MIT |
| [AsahiLinux/m1n1](https://github.com/AsahiLinux/m1n1) | The boot loader that the installer enrolls first (Ubuntu's `m1n1` package) | MIT and GPL-2.0 (see the repository) |
| [AsahiLinux/artwork](https://github.com/AsahiLinux/artwork) | The installer's logo | See the repository |
| [Ubuntu](https://ubuntu.com) | The operating system: every package except the hardware stack | Each package's own license |
| [libinput](https://gitlab.freedesktop.org/libinput/libinput) | Ubuntu's libinput, rebuilt with the change in `patches/libinput` (a bigger event frame for the trackpad) | MIT |
| [mmdebstrap](https://gitlab.mister-muffin.de/josch/mmdebstrap) | Builds the root file system | MIT |

The Asahi Linux and Aurora projects do not support or endorse this Ubuntu port.

Apple's firmware (Wi-Fi, Bluetooth, trackpad) and your Mac's calibration data are not in this repository. The scripts read them from your own Mac and from Apple's public restore image, and they stay on your Mac.
