# Installation guide

For a MacBookPro16,1 with a Radeon Pro 5300M. Open this page on your phone, because
the Mac will be busy. The internal disk stays unchanged until
[section 4](#4-partition-the-disk).

This is the layout you will end up with on a 500 GB SSD:

| Partition | Contents | Size | What happens to it |
|---|---|---|---|
| p1 | Apple EFI partition | 315 MB | gets one bootloader file |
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

## 7. Tune the system

Make one change at a time and reboot after each, so that you can tell which one caused a problem.

The installer copied only `arch-setup.sh` to your home folder. For the other scripts below,
download this repository to the Mac and run them from its folder.

- `./arch-setup.sh tune` turns on a firewall, compressed swap and package cache cleanup. It also
  makes the GRUB menu text larger, adds an entry for the fallback kernel, removes the entries that
  would write to Apple's NVRAM and stops NetworkManager from trying to connect to the T2 chip. For
  another font size run `GRUB_FONT_SIZE=48 ./arch-setup.sh tune`.
- `./arch-setup.sh intel on` moves the built-in display to the Intel GPU, `intel off` moves it
  back. External monitors keep working through the AMD GPU.
- With the display on Intel, programs use the slower Intel GPU unless they pick one themselves.
  See [Run a program on the AMD GPU](#run-a-program-on-the-amd-gpu).
- `gpu/gpu.sh off-once` cuts power to the AMD GPU during the next boot. At idle that saved about
  3 W out of 20 W here. External monitors do not work in this mode, and the script blocks sleep,
  because the Mac did not wake up with the GPU off. Another reboot brings everything back.
  `gpu/gpu.sh measure` shows what each part of the Mac draws.
- Graphics drivers and power profiles are separate packages:

  ```sh
  sudo pacman -S --needed power-profiles-daemon wireless-regdb vulkan-radeon vulkan-intel intel-media-driver
  sudo systemctl enable --now power-profiles-daemon
  ```

### Run a program on the AMD GPU

Put `DRI_PRIME=1` before the command. To check it, compare the names that these two print. The
second must be the AMD one.

```sh
glxinfo -B | grep Device
DRI_PRIME=1 glxinfo -B | grep Device
```

`glxinfo` comes from the `mesa-utils` package. Vulkan programs also need `vulkan-radeon` from the
list above.

For a Steam game, open Properties, General and enter this in Launch Options:

```
DRI_PRIME=1 %command%
```

For a program in the KDE menu, right-click it, choose Edit Application and add `DRI_PRIME=1` to
the environment variables. Steam and the KDE menu entry were not tested here.

This does not work after `gpu/gpu.sh off-once`, because the AMD GPU has no power then.

### Video in Firefox

YouTube may send AV1, which the Intel GPU cannot decode, so the CPU does the work. Open
`about:config`, set `media.av1.enabled` to `false` and reload the video. YouTube then sent VP9 here.
A site that has only AV1 video may stop playing.

### Automatic brightness

Turn it on in the KDE display settings or with this command:

```sh
kscreen-doctor output.eDP-1.autoBrightness.enable
```

The screen may jump to full brightness. Set the level you like, then do it again in brighter and
darker light. KDE remembers each level together with the light around you.

### Speakers

The Mac has two woofers and a tweeter on each side. Without processing, stereo sound reaches only
one woofer per side. `sound/sound.sh on` turns on the profile that
[KAIT2EN](https://github.com/kaiT2en/KaiT2en-Fedora) made for this model:

```sh
sudo pacman -S --needed python lsp-plugins-lv2
yay -S --needed --removemake bankstown   # from the AUR; yay is an AUR helper, install it first
./sound/sound.sh on
```

> **Warning:** wrong processing can damage speakers permanently. The script refuses other
> models and first measures all six channels without a sound. That is not a guarantee.

The volume starts at 25%. Raise it slowly. In the list of outputs pick MacBook Pro Speakers; the
other speaker entry is the unprocessed one. `sound/sound.sh off` turns the processing off.

After an update of `lsp-plugins-lv2` or `bankstown`, run `./sound/sound.sh check`. It plays nothing
aloud. If it fails, run `./sound/sound.sh off`.

If the speakers go silent after you start the Mac with a USB sound card plugged in, the cards may
have swapped names. Run `./sound/sound.sh on` again. This case was not tested.

### Built-in microphone

`./sound/sound.sh mic on` raises the level of the built-in microphone and cuts low rumble with a
KAIT2EN profile. It needs no extra packages. The result is a new input, MacBook Pro Microphone, which
becomes the default. If a program has its own microphone setting, pick it there. To remove it, run
`./sound/sound.sh mic off`.

### Headset microphone

Only one microphone can be on, and plugging in a headset keeps the built-in one. To use the headset
microphone, open the sound settings and pick the "Headphones, Headset" profile for Apple Audio
Device.

### Trackpad, text consoles, USB 3 and CPU power

- `./fixes/fixes.sh trackpad on` makes quick swipes register. Log out and back in to apply it.
- `./fixes/fixes.sh console on` fixes text consoles (Control+Option+F5) that stay black or frozen
  with the display on the Intel GPU. You will need a console if the desktop does not start.
- `./fixes/fixes.sh usb on` makes USB 3 disks show up when you plug them in. It costs up to 2 W.
  A disk that shows up but is slow may have a USB 2 cable.
- `./fixes/fixes.sh cpu on` lowers the CPU power limit from 100 W to 45 W. Under a long load the CPU
  then throttled for less than half as long and was no slower.
- `./fixes/fixes.sh battery on` limits short CPU bursts to 45 W while the Mac runs on battery. The
  default is 125 W, and a worn battery sagged under it. Short heavy jobs will take longer on battery.
- `./fixes/fixes.sh charge 90` stops charging a few percent below 90. Any number from 50 to 99 works
  the same way. `charge off` charges the battery fully again.

## 8. Test sleep

Some owners of this model report that it
[does not wake up](https://github.com/t2linux/kernel/issues/21), so the setup script blocks
sleep until you have tested it. Here it worked with the display on the Intel GPU, so run
`./arch-setup.sh intel on` and reboot first.

1. Run `cat /sys/power/mem_sleep`. It must show `[deep]` in brackets. With `s2idle` the AMD
   GPU does not come back.
2. Save your work and try one sleep by hand, while KDE still cannot start it on its own:

   ```sh
   sudo sh -c 'sync; sleep 3; echo mem > /sys/power/state'
   ```

   After a minute press a key, or briefly the power button if that does nothing. Check Wi-Fi
   and sound.
3. If the Mac woke up, run `./arch-setup.sh sleep on` and test the lid.
4. If it did not, hold the power button to turn it off. Sleep stays blocked unless you ran
   `sleep on`; `./arch-setup.sh sleep off` blocks it again. You can also try
   `./arch-setup.sh sleepfix on`, which adds kernel parameters that
   [helped on another T2 MacBook Pro](https://github.com/t2linux/T2-Ubuntu/issues/195).
   They were not tested here.

Do not close the lid while the Mac is asking for the disk password.

## Troubleshooting

### Black screen or hang when Arch starts

In GRUB press `e`, add `nomodeset` to the end of the `linux` line, remove
`apple_gmux.force_igd=1` if it is there, and press Ctrl+X. If the problem started after
`intel on`, removing that parameter is enough. Then run `./arch-setup.sh intel off`.

### A new kernel broke something

In GRUB open Advanced options and pick `linux-t2-prev`, the kernel you were running before the
upgrade. It appears after the first kernel upgrade.

If that does not start either, pick `Arch Linux LTS (repair)`, which `./arch-setup.sh tune` adds
to the main menu. It starts `linux-lts-t2` with `nomodeset` and the display on AMD, because that
kernel does not have the fix for the 5300M. The desktop works, at a lower resolution. Do not
start `linux-lts-t2` from Advanced options: those entries have no `nomodeset`.

To go back to the old kernel permanently, boot `linux-t2-prev` and install the old package:

```sh
sudo pacman -U --overwrite '/usr/lib/modules/*' /var/cache/pacman/pkg/linux-t2-VERSION-x86_64.pkg.tar.zst
```

### No Wi-Fi in the installer

Connect a phone by cable, turn on USB tethering and run the script again.

### Wi-Fi firmware not found

Follow method 1 in the [t2linux wiki](https://wiki.t2linux.org/guides/wifi-bluetooth/).

### The Mac powers off while GRUB is being installed

Boot the ISO with `nomodeset efi=noruntime`.

### macOS says the disk is not readable

macOS cannot read Linux partitions. Choose Ignore, never Initialize.

### The battery does not charge below 30%

This is a [known problem](https://github.com/t2linux/kernel/issues/26). Unplug the cable and
plug it in again.

### Removing Linux

Follow the [t2linux uninstall guide](https://wiki.t2linux.org/guides/uninstall/).
