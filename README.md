# Arch Linux next to macOS on a MacBook Pro 16" 2019 (T2)

Scripts and notes for installing Arch Linux as a second system on a MacBookPro16,1
(T2 chip, Intel UHD 630 and Radeon Pro 5300M). They use the kernel, packages and ISO
from the [t2linux](https://wiki.t2linux.org/) project.

> **Warning:** repartitioning a disk can destroy your data. Make a backup and keep it
> outside the Mac. This setup was tested on one machine and comes with no warranty, so
> read the scripts before you run them.

To install Arch, follow [install/README.md](install/README.md). To set up the hardware afterwards, see
[GUIDE.md](GUIDE.md). Measurements and known problems are in [NOTES.md](NOTES.md).

| File | What it does |
|---|---|
| [install/write-usb.sh](install/write-usb.sh) | Writes the ISO to a USB stick in macOS and verifies it |
| [install/arch-install.sh](install/arch-install.sh) | Installs Arch from the live system, with or without encryption |
| [install/arch-setup.sh](install/arch-setup.sh) | Sets up KDE Plasma, sound, Touch Bar, graphics and sleep after the first boot |
| [sound/sound.sh](sound/sound.sh) | Processes the sound of the built-in speakers, which are dull without it, and raises the level of the microphone |
| [fixes/fixes.sh](fixes/fixes.sh) | Makes fast trackpad swipes register, text consoles visible and USB 3 devices show up when plugged in |
| [power/power.sh](power/power.sh) | Limits CPU power and battery charge |
| [gpu/gpu.sh](gpu/gpu.sh) | Measures power use and can turn the AMD GPU off for one boot |

The installer refuses to run on any other model. It expects exactly four partitions
with known types and labels, and writes nothing until you answer `yes`.

The T2 kernel and drivers come from the third-party `arch-mact2` repository, which is
configured with `SigLevel = Never`. Its packages are not signed, so pacman
cannot check who made them.

## What works

Tested in December 2026 with `linux-t2` 7.3.9, KDE Plasma 6.8 on Wayland and macOS 26.

| Hardware | Status |
|---|---|
| Keyboard, trackpad, camera | Work |
| Microphone | Works, but is very quiet without `sound/sound.sh mic on` |
| Speakers | Work, but need `sound/sound.sh on` to sound right |
| Bluetooth headphones | AirPods Pro 2 play music and work as a headset. Connect them by hand and pick them once in the list of outputs |
| Headphones | Work. The sound switches to them and back, and the headset microphone works after you select it |
| Wi-Fi (BCM4364), Bluetooth | Work, with firmware taken from the macOS partition |
| Touch Bar | Works after a fix that `arch-setup.sh` applies |
| Fans | Work with `t2fanrd` |
| Built-in display on the Intel GPU | Works |
| AMD GPU for programs | Works with `DRI_PRIME=1`, see [the guide](GUIDE.md#run-a-program-on-the-amd-gpu). Ran 10 minutes of full compute load without errors. Games were not tested |
| Sleep | Woke up 18 times out of 18 with both GPUs on, once after 9.5 hours on the charger, once after a night on battery and once with an external monitor |
| External monitors | One monitor works at up to 4K 60 Hz through the AMD GPU, also with the lid closed |
| USB-C ports | All four charge the Mac and drive a monitor. USB 3 reached 10 Gbit/s on both sides after `fixes/fixes.sh usb on` |
| Automatic screen brightness | KDE learned two brightness levels from the light sensor |
| Video in Firefox | The Intel GPU decodes VP9. AV1 has to be turned off, see [the guide](GUIDE.md#video-in-firefox) |
| Touch ID | Works for `sudo`, system prompts and the lock screen with fingers enrolled in macOS, see [the notes](NOTES.md#touch-id). Also worked after a night of sleep |
| Battery use during sleep | 10% in 11 hours 49 minutes, or 0.9% per hour |

## License

[MIT](LICENSE). The sound profiles are not part of this repository: `sound.sh` downloads them from
KAIT2EN, and they are under GPL-3.0-or-later.
