# Installation guide

For a MacBookPro16,1 with a Radeon Pro 5300M. Open this page on your phone, because
the Mac will be busy. The internal disk stays unchanged until
[section 4](#4-partition-the-disk).

The layout on a 500 GB SSD after the installation:

| Partition | Contents | Size | What happens to it |
|---|---|---|---|
| p1 | Apple EFI partition | 315 MB | gets one bootloader file; one already there is kept as a copy |
| p2 | macOS (APFS) | 338 GB | shrunk in macOS, not modified from Linux |
| p3 | `LINUXBOOT` | 2 GB | becomes `/boot` |
| p4 | `LINUX` | 160 GB | becomes `/`, encrypted if you want |

## 1. Prepare in macOS

1. Back up your data to somewhere outside the Mac and check that the copy opens.
2. If FileVault is on, check your recovery key with `sudo fdesetup validaterecovery`.
3. Download the ISO from the [t2linux releases](https://github.com/t2linux/archiso-t2/releases/latest).
   This guide was tested with `archlinux-t2-2026.09.16-t2-x86_64.iso`, SHA256
   `f24c52c170a5e46ef0cdb00571e83c784f47073106d436461d68e4ab56f3aa78`.
   If you use another release, take the checksum from its page.
4. Download this repository, open a terminal in its folder and write the ISO to a USB
   stick. This erases the stick. Replace `diskN` with its number from the first command
   and `SHA256` with the checksum.

   ```sh
   diskutil list external
   sudo bash install/write-usb.sh diskN ~/Downloads/archlinux-t2-2026.09.16-t2-x86_64.iso SHA256
   ```

   The script was not tested on macOS itself. `sudo CHECK_ONLY=1 bash install/write-usb.sh ...`
   runs its checks without writing. `VERIFY_ONLY=1` compares a written stick with the ISO.

   If macOS says it cannot read the disk, choose Eject or Ignore, never Initialize.

## 2. Allow Linux to boot

1. Shut down, then turn the Mac on and hold Command + R to enter Recovery.
2. In the Utilities menu open Startup Security Utility. Select No Security and
   "Allow booting from external or removable media".

From now on the Mac does not verify what it boots. Secure Boot has to stay off for as
long as you use Linux, but you can forbid external media again after the installation.

## 3. Test from the USB stick

1. Turn the Mac on holding Option and pick the orange EFI Boot. If there are two, try the
   rightmost one first.
2. In the GRUB menu press `e`, add a space and `nomodeset` to the end of the line that
   starts with `linux`, then press Ctrl+X. Without it, the kernel on the tested ISO can
   hang on this GPU.
3. Check the keyboard and listen to the fans. They should not run at full speed all the time.
4. Check Wi-Fi, entering the commands one at a time. The Wi-Fi service does not see the
   card right after boot, so restart it first and wait about 5 seconds.

   ```sh
   systemctl restart iwd
   iwctl device list
   iwctl station wlan0 scan
   iwctl station wlan0 get-networks
   iwctl station wlan0 connect "NETWORK"
   curl -I https://geo.mirror.pkgbuild.com
   ```

   If `wlan0` is still missing, reload the driver:

   ```sh
   systemctl stop iwd
   modprobe -r brcmfmac_wcc brcmfmac
   modprobe brcmfmac
   systemctl start iwd
   ```
5. Run `reboot` and go back to macOS.

## 4. Partition the disk

Plug in the charger. You can also run First Aid from Recovery first, on the Macintosh HD
and Data volumes and then on their container.

1. Check the recommended minimum size for macOS. It changes over time.

   ```sh
   diskutil list internal
   diskutil apfs resizeContainer disk1 limits
   ```
2. Shrink macOS and create the two Linux partitions. Make sure that `disk1` is your APFS
   container, and replace `338g` with the size you want to keep for macOS. Linux gets the
   rest. The command can take a long time, and you must not interrupt it.

   ```sh
   diskutil apfs resizeContainer disk1 338g ExFAT LINUXBOOT 2g ExFAT LINUX 0
   ```
3. Copy both scripts to the new `LINUXBOOT` disk. Do not rename the partitions, because the
   installer checks their labels.

   ```sh
   cp install/arch-*.sh /Volumes/LINUXBOOT/
   ```
4. Reboot into macOS once to make sure that it still starts.

## 5. Install Arch

1. Boot the USB stick with `nomodeset` again, as in [section 3](#3-test-from-the-usb-stick).
2. Copy the scripts from the disk and start the installer. It connects to Wi-Fi itself.

   ```sh
   mount /dev/nvme0n1p3 /mnt
   cp /mnt/arch-*.sh /root/
   umount /mnt
   bash /root/arch-install.sh
   ```
3. Answer the questions. If you forget the disk password, nobody can recover it. The root
   account gets the same password as your user.
4. **Read the partition list before you answer `yes`.** Only p3 and p4 may be marked `ERASED`.
5. If the installer stops with an error, take a photo of the screen and run it again. It
   starts over. Once the installation has begun, the log is in `/root/arch-install.log`.
6. When it prints `Done`, run `reboot`.

If you ever install again, get the scripts from this repository: p3 will be `/boot` by then
and will not contain them.

## 6. First boot

1. Remove the stick, hold Option and pick EFI Boot on the internal disk. Without Option the
   Mac starts macOS.
2. Log in, run the setup and reboot into KDE Plasma.

   ```sh
   ./arch-setup.sh
   sudo reboot
   ```
3. Run `./arch-setup.sh check`, then try the speakers, microphone, camera and Touch Bar.

Then [set up the hardware](../GUIDE.md).

## Troubleshooting

### Black screen or hang when Arch starts

See [the setup guide](../GUIDE.md#black-screen-or-hang-when-arch-starts).

### No Wi-Fi in the installer

Connect a phone by cable, turn on USB tethering and run the script again.

### Wi-Fi firmware not found

Follow method 1 in the [t2linux wiki](https://wiki.t2linux.org/guides/wifi-bluetooth/).

### The Mac powers off while GRUB is being installed

Boot the ISO with `nomodeset efi=noruntime`.

### macOS says the disk is not readable

macOS cannot read Linux partitions. Choose Ignore, never Initialize.

### Removing Linux

Follow the [t2linux uninstall guide](https://wiki.t2linux.org/guides/uninstall/).
