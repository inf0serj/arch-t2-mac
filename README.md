# Arch Linux next to macOS on a MacBook Pro 16" 2019 (T2)

Scripts and notes for installing Arch Linux as a second system on a MacBookPro16,1
(T2 chip, Intel UHD 630 and Radeon Pro 5300M). They use the kernel, packages and ISO
from the [t2linux](https://wiki.t2linux.org/) project.

> **Warning:** repartitioning a disk can destroy your data. Make a backup and keep it
> outside the Mac. This setup was tested on one machine and comes with no warranty, so
> read the scripts before you run them.

Start with [GUIDE.md](GUIDE.md).

| File | What it does |
|---|---|
| [write-usb.sh](write-usb.sh) | Writes the ISO to a USB stick in macOS and verifies it |
| [arch-plan/arch-install.sh](arch-plan/arch-install.sh) | Installs Arch from the live system, with or without encryption |

The installer refuses to run on any other model. It expects exactly four partitions
with known types and labels, and writes nothing until you answer `yes`.

The T2 kernel and drivers come from the third-party `arch-mact2` repository, which is
configured with `SigLevel = Never`. Its packages are not signed, so pacman
cannot check who made them.

## License

[MIT](LICENSE).
