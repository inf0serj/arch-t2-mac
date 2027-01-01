# Setup guide

For a Mac with Arch [already installed](install/README.md). Download this repository to the Mac and
run the commands below from its folder. Make one change at a time and reboot after each, so that you
can tell which one caused a problem.

## Graphics and system

- `./install/arch-setup.sh tune` turns on a firewall, compressed swap and package cache cleanup. It also
  makes the GRUB menu text larger, adds an entry for the fallback kernel, removes the entries that
  would write to Apple's NVRAM and stops NetworkManager from trying to connect to the T2 chip. For
  another font size run `GRUB_FONT_SIZE=48 ./install/arch-setup.sh tune`.
- `./install/arch-setup.sh intel on` moves the built-in display to the Intel GPU, `intel off` moves it
  back. External monitors keep working through the AMD GPU.
- With the display on Intel, programs use the slower Intel GPU unless they pick one themselves.
  See [Run a program on the AMD GPU](#run-a-program-on-the-amd-gpu).
- `./gpu/gpu.sh off-once` cuts power to the AMD GPU during the next boot. At idle that saved about
  3 W out of 20 W here. External monitors do not work in this mode, and the script blocks sleep,
  because the Mac did not wake up with the GPU off. Another reboot brings everything back.
  `./gpu/gpu.sh undo` cancels the request before that boot and removes the service.
  `./gpu/gpu.sh measure` shows what each part of the Mac draws, and `./gpu/gpu.sh check` shows which
  GPU drives each display.
- Graphics drivers, power profiles and Wi-Fi regulatory data are separate packages:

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

This does not work after `./gpu/gpu.sh off-once`, because the AMD GPU has no power then.

## Video in Firefox

YouTube may send AV1, which the Intel GPU cannot decode, so the CPU does the work. Open
`about:config`, set `media.av1.enabled` to `false` and reload the video. YouTube then sent VP9 here.
A site that has only AV1 video may stop playing.

## Automatic brightness

Turn it on in the KDE display settings or with this command:

```sh
kscreen-doctor output.eDP-1.autoBrightness.enable
```

The screen may jump to full brightness. Set the level you like, then do it again in brighter and
darker light. KDE remembers each level together with the light around you.

## Speakers

The Mac has two woofers and a tweeter on each side. Without processing, stereo sound reaches only
one woofer per side. `./sound/sound.sh on` turns on the profile that
[KAIT2EN](https://github.com/kaiT2en/KaiT2en-Fedora) made for this model:

```sh
sudo pacman -S --needed python lsp-plugins-lv2
yay -S --needed --removemake bankstown   # from the AUR; yay is an AUR helper, install it first
./sound/sound.sh on
```

> **Warning:** wrong processing can damage speakers permanently. The script refuses other
> models and first measures all six channels without a sound. That is not a guarantee.

The volume starts at 25%. Raise it slowly. In the list of outputs pick MacBook Pro Speakers; the
other speaker entry is the unprocessed one. `./sound/sound.sh off` turns the processing off.

After an update of `lsp-plugins-lv2` or `bankstown`, run `./sound/sound.sh check`. It plays nothing
aloud. If it fails, run `./sound/sound.sh off`.

If the speakers go silent after you start the Mac with a USB sound card plugged in, the cards may
have swapped names. Run `./sound/sound.sh on` again. This case was not tested.

## Built-in microphone

`./sound/sound.sh mic on` raises the level of the built-in microphone and cuts low rumble with a
KAIT2EN profile. It needs no extra packages. The result is a new input, MacBook Pro Microphone, which
becomes the default. If a program has its own microphone setting, pick it there. To remove it, run
`./sound/sound.sh mic off`.

## Headset microphone

Only one microphone can be on, and plugging in a headset keeps the built-in one. To use the headset
microphone, open the sound settings and pick the "Headphones, Headset" profile for Apple Audio
Device.

## Trackpad, text consoles and USB 3

- `./fixes/fixes.sh trackpad on` makes quick swipes register. Log out and back in to apply it.
- `./fixes/fixes.sh console on` fixes text consoles (Control+Option+F5) that stay black or frozen
  with the display on the Intel GPU. You will need a console if the desktop does not start.
- `./fixes/fixes.sh usb on` makes USB 3 disks show up when you plug them in. It costs up to 2 W.
  A disk that shows up but is slow may have a USB 2 cable.

## CPU power and battery charge

- `./power/power.sh cpu on` lowers the CPU power limit from 100 W to 45 W. Under a long load the CPU
  then throttled for less than half as long and was no slower.
- `./power/power.sh battery on` limits short CPU bursts to 45 W while the Mac runs on battery. The
  default is 125 W, and a worn battery sagged under it. Short heavy jobs will take longer on battery.
- `./power/power.sh charge 90` stops charging a few percent below 90. Any number from 50 to 99 works
  the same way. `charge off` charges the battery fully again.

## Test sleep

Some owners of this model report that it
[does not wake up](https://github.com/t2linux/kernel/issues/21), so the setup script blocks
sleep until you have tested it. Here it worked with the display on the Intel GPU, so run
`./install/arch-setup.sh intel on` and reboot first.

1. Run `cat /sys/power/mem_sleep`. It must show `[deep]` in brackets. With `s2idle` the AMD
   GPU does not come back. If `s2idle` is in brackets, `echo deep | sudo tee /sys/power/mem_sleep`
   selects `deep` until the next reboot. That was not needed here.
2. Save your work and try one sleep by hand, while KDE still cannot start it on its own:

   ```sh
   sudo sh -c 'sync; sleep 3; echo mem > /sys/power/state'
   ```

   After a minute press a key, or briefly the power button if that does nothing. Check Wi-Fi
   and sound.
3. If the Mac woke up, run `./install/arch-setup.sh sleep on` and test the lid.
4. If it did not, hold the power button to turn it off. Sleep stays blocked unless you ran
   `sleep on`; `./install/arch-setup.sh sleep off` blocks it again. You can also try
   `./install/arch-setup.sh sleepfix on`, which adds kernel parameters that
   [helped on another T2 MacBook Pro](https://github.com/t2linux/T2-Ubuntu/issues/195).
   They were not tested here.

Do not close the lid while the Mac is asking for the disk password.

## Troubleshooting

### Black screen or hang when Arch starts

In GRUB press `e`, add `nomodeset` to the end of the `linux` line, remove
`apple_gmux.force_igd=1` if it is there, and press Ctrl+X. If the problem started after
`intel on`, removing that parameter is enough. Then run `./install/arch-setup.sh intel off`.

### A new kernel broke something

In GRUB open Advanced options and pick `linux-t2-prev`, the kernel you were running before the
upgrade. It appears after the first kernel upgrade.

If that does not start either, pick `Arch Linux LTS (repair)`, which `./install/arch-setup.sh tune`
adds to the main menu. It starts `linux-lts-t2` with `nomodeset` and the display on AMD, because that
kernel does not have the fix for the 5300M. The desktop works, at a lower resolution. Do not
start `linux-lts-t2` from Advanced options: those entries have no `nomodeset`.
`./install/arch-setup.sh lts off` removes the entry, `lts on` adds it again.

To go back to the old kernel permanently, boot `linux-t2-prev` and install the old package:

```sh
sudo pacman -U --overwrite '/usr/lib/modules/*' /var/cache/pacman/pkg/linux-t2-VERSION-x86_64.pkg.tar.zst
```

### The battery does not charge below 30%

This is a [known problem](https://github.com/t2linux/kernel/issues/26). Unplug the cable and
plug it in again. It did not happen here: charging started at 15%.
