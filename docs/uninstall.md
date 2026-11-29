# Remove Ubuntu

These steps remove Ubuntu, its partitions and the boot entry, and give the space back to macOS. Run them in macOS. Each command changes the disk: check the identifiers in `diskutil list` first, because macOS can number the partitions differently after a restart.

1. Make macOS the default: **System Settings → General → Startup Disk → Macintosh HD**.
2. Show the disk:
   ```bash
   diskutil list disk0
   ```
   Find the partitions that this project added after the boot entry's container: `EFI` (1.1 GB), `Linux Filesystem`, and possibly an empty `Apple_Boot` (134.2 MB). Find the boot entry's container too (`Apple_APFS`, about 2.5 GB, with the volume `Ubuntu`) and its `disk` number in the "Physical Store" lines of `diskutil list`.
3. Delete the boot entry's container. Replace `diskN` with its container disk (for example `disk4`):
   ```bash
   sudo diskutil apfs deleteContainer diskN
   ```
4. Turn the three partitions into free space. Replace `disk0sX` with each one:
   ```bash
   sudo diskutil eraseVolume free free disk0sX
   ```
5. Give the free space back to macOS. Replace `diskM` with the macOS container (the one with "Macintosh HD", for example `disk3`):
   ```bash
   sudo diskutil apfs resizeContainer diskM 0
   ```

The boot entry's security policy goes away with its container. macOS keeps "Full Security".
