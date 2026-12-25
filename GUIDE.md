# Installation guide

For a MacBookPro16,1 with a Radeon Pro 5300M. Open this page on your phone, because
the Mac will be busy.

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
   sudo bash write-usb.sh diskN ~/Downloads/archlinux-t2-2026.09.16-t2-x86_64.iso SHA256
   ```

   The script was not tested on macOS itself. `sudo CHECK_ONLY=1 bash write-usb.sh ...` runs its
   checks without writing.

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
