#!/usr/bin/env bash
# Install Arch Linux next to macOS on a MacBookPro16,1 (T2, Radeon Pro 5300M).
# Run as root from the t2linux live system: bash arch-install.sh
#
# Formats only p3 (LINUXBOOT) and p4 (LINUX). Adds one bootloader file to p1 and
# leaves p2 (macOS) alone. Writes nothing to the disk until you answer "yes".
# If it gets interrupted, run it again: it starts over.
set -Eeuo pipefail
umask 022

DISK=${DISK:-/dev/nvme0n1}
ESP=${DISK}p1 MACOS=${DISK}p2 BOOT=${DISK}p3 ROOT=${DISK}p4
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LOG=/root/arch-install.log
STEP='checks'

GUID_ESP=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
GUID_APFS=7c3457ef-0000-11aa-aa11-00306543ecac

say()  { STEP=$*; printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mok\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31m[stop] %s\033[0m\n' "$*" >&2; trap - ERR; sleep 1; exit 1; }
trap 'die "Failed at line $LINENO, step: $STEP. Take a photo of the screen, then run the script again."' ERR

fstype() { blkid -p -s TYPE  -o value "$1" 2>/dev/null || true; }
label()  { blkid -p -s LABEL -o value "$1" 2>/dev/null || true; }
guid()   { sfdisk --part-type "$DISK" "$1" | tr '[:upper:]' '[:lower:]'; }
gib()    { echo $(( $(blockdev --getsize64 "$1") / 1073741824 )); }
mib()    { echo $(( $(blockdev --getsize64 "$1") / 1048576 )); }

# A partition is accepted if macOS has just created it or a previous run left it.
check_parts() {
  local p count
  for p in "$ESP" "$MACOS" "$BOOT" "$ROOT"; do
    [[ -b $p ]] || die "Partition $p is missing. Make room for Linux in macOS first."
  done
  count=$(sfdisk --dump "$DISK" | grep -c '^/dev/')
  (( count == 4 )) || die "$DISK has $count partitions, expected 4. Unknown layout."

  [[ $(guid 1) == "$GUID_ESP"  && $(fstype "$ESP")   == vfat ]] || die "$ESP does not look like the Apple EFI partition."
  [[ $(guid 2) == "$GUID_APFS" && $(fstype "$MACOS") == apfs ]] || die "$MACOS does not look like the macOS partition."
  [[ $(guid 3) != "$GUID_APFS" && $(guid 3) != "$GUID_ESP" ]]   || die "$BOOT belongs to Apple."
  [[ $(guid 4) != "$GUID_APFS" && $(guid 4) != "$GUID_ESP" ]]   || die "$ROOT belongs to Apple."

  case "$(fstype "$BOOT"):$(label "$BOOT")" in
    exfat:LINUXBOOT|ext4:archboot) ;;
    *) die "$BOOT: expected label LINUXBOOT, found '$(fstype "$BOOT") $(label "$BOOT")'." ;;
  esac
  case "$(fstype "$ROOT"):$(label "$ROOT")" in
    exfat:LINUX|ext4:archroot|crypto_LUKS:archluks) ;;
    *) die "$ROOT: expected label LINUX, found '$(fstype "$ROOT") $(label "$ROOT")'." ;;
  esac
  (( $(mib "$BOOT") >= 1500 && $(mib "$BOOT") <= 4096 )) || die "$BOOT: unexpected size, $(mib "$BOOT") MiB."
  (( $(gib "$ROOT") >= 20 )) || die "$ROOT is too small: $(gib "$ROOT") GiB."
}

# The only place where a filesystem is created.
format() {
  local dev=$1 name=$2
  case $dev in
    "$BOOT"|"$ROOT"|/dev/mapper/root) ;;
    *) die "Refusing to format $dev." ;;
  esac
  mkfs.ext4 -F -q -L "$name" "$dev"
}

ask() { # ask VARIABLE "question" "default" "regex"
  local value
  while :; do
    read -rp "$2${3:+ [$3]}: " value
    value=${value:-$3}
    [[ $value =~ $4 ]] && break
    warn 'Not a valid value, try again.'
  done
  printf -v "$1" '%s' "$value"
}

ask_secret() { # ask_secret VARIABLE "prompt" min_length
  local a b
  while :; do
    IFS= read -rsp "$2: " a; echo
    if (( ${#a} < $3 )); then warn "At least $3 characters."; continue; fi
    # The boot prompt always uses the US layout, so allow only what it can type.
    if LC_ALL=C grep -q '[^ -~]' <<<"$a"; then warn 'Only Latin letters, digits and plain ASCII symbols.'; continue; fi
    IFS= read -rsp 'Again: ' b; echo
    [[ $a == "$b" ]] && break
    warn 'They do not match.'
  done
  printf -v "$1" '%s' "$a"
}

# Probe package mirrors, not the website: archlinux.org is sometimes down.
online() {
  curl -fsI --max-time 10 https://geo.mirror.pkgbuild.com/core/os/x86_64/core.db >/dev/null 2>&1 ||
    curl -fsI --max-time 10 https://mirror.funami.tech/arch-mact2/os/x86_64/arch-mact2.db >/dev/null 2>&1
}

# Does iwd see the card? iwctl wraps the name in color codes, hence no grep -w.
wifi_seen() { timeout --foreground 10 iwctl device list 2>/dev/null | grep wlan0 >/dev/null; }
wait_wifi() { local i; for i in 1 2 3 4 5 6; do sleep 2; wifi_seen && return 0; done; return 1; }

# In the live system iwd loses the card when the firmware fetcher reloads the driver.
# Restarting the service fixes that. The rest are fallbacks.
wake_wifi() {
  wifi_seen && return 0
  warn 'The Wi-Fi service does not see the card, restarting it.'
  systemctl restart iwd || true
  wait_wifi && return 0
  warn 'That did not help, fetching the firmware from macOS again.'
  apple-bcm-firmware-fetcher || true
  systemctl restart iwd || true
  wait_wifi && return 0
  warn 'That did not help, reloading the driver.'
  systemctl stop iwd || true
  modprobe -r brcmfmac_wcc brcmfmac || true
  modprobe brcmfmac || true
  systemctl start iwd || true
  wait_wifi
}

connect_wifi() {
  local ssid
  wake_wifi || die 'No Wi-Fi. Connect a phone by cable with USB tethering and run the script again.'
  while ! online; do
    iwctl station wlan0 scan || true
    sleep 3
    iwctl station wlan0 get-networks || true
    ask ssid 'Wi-Fi network name' '' '.+'
    iwctl station wlan0 connect "$ssid" || warn 'Could not connect.'
    sleep 5
  done
}

BUSY='The partition is busy. Run cd /root, then bash /root/arch-install.sh.'
release_target() {
  # pacstrap leaves a gpg-agent behind that keeps the disk from unmounting.
  if [[ -d /mnt/etc/pacman.d/gnupg ]]; then
    gpgconf --homedir /mnt/etc/pacman.d/gnupg --kill all || true
    sleep 1
  fi
  if mountpoint -q /mnt; then umount -R /mnt || die "$BUSY"; fi
  if [[ -e /dev/mapper/root ]]; then cryptsetup close root; fi
}

(( EUID == 0 )) || die 'Run this as root.'
# The default console font is tiny on a Retina display.
if [[ $(tty 2>/dev/null) == /dev/tty* ]]; then setfont ter-v32b 2>/dev/null || true; fi

say 'Checking the Mac and the disk'
command -v pacstrap >/dev/null || die 'This is not the Arch live system.'
[[ -d /sys/firmware/efi ]] || die 'The system was not booted through EFI.'
model=$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo '?')
[[ $model == MacBookPro16,1 ]] || die "This script is for MacBookPro16,1, but this is $model."
ok "$model"
if grep -qw nomodeset /proc/cmdline; then
  ok 'nomodeset is set'
else
  warn 'nomodeset is missing: the GPU may hang the Mac. Reboot and add it (press e in the menu).'
  ask go 'Continue anyway? yes/no' 'no' '^(yes|no)$'
  [[ $go == yes ]] || exit 1
fi
# The script may be running from LINUXBOOT, which is about to be erased.
if [[ $(findmnt -no SOURCE -T "$HERE") == "$BOOT" ]]; then
  cp "$HERE"/arch-*.sh /root/
  cd /root
  exec bash /root/arch-install.sh
fi
release_target
for p in "$BOOT" "$ROOT"; do
  if findmnt -rn -S "$p" >/dev/null; then umount "$p" || die "$BUSY"; fi
done
check_parts
ok 'partition layout is as expected'

say 'Checking the internet connection'
online || connect_wifi
ok 'online'
timedatectl set-ntp true 2>/dev/null || true

say 'A few questions'
while :; do
  ask USERNAME 'User name (lowercase Latin letters)' '' '^[a-z][a-z0-9_-]{0,30}$'
  getent passwd "$USERNAME" >/dev/null || getent group "$USERNAME" >/dev/null || break
  warn "The name $USERNAME is taken by the system, pick another."
done
ask_secret PASSWORD 'Password for login and sudo' 8
ask HOST 'Computer name' 'archmac' '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$'
while :; do
  ask ZONE 'Time zone, for example Europe/Berlin' 'UTC' '^[A-Za-z0-9_+/-]+$'
  [[ $(head -c4 "/usr/share/zoneinfo/$ZONE" 2>/dev/null) == TZif ]] && break
  warn 'No such time zone.'
done
echo 'Encryption protects your files if the Mac is lost. You will type the password at'
echo 'every boot, and a forgotten password cannot be recovered.'
ask CRYPT 'Encrypt Linux? yes/no' '' '^(yes|no)$'
if [[ $CRYPT == yes ]]; then ask_secret LUKSPW 'Disk password' 8; fi

echo
lsblk -o NAME,SIZE,FSTYPE,LABEL "$DISK" || true
cat <<END

  $ESP  Apple EFI   one file will be added
  $MACOS  macOS       not touched
  $BOOT  $(mib "$BOOT") MiB    ERASED, becomes /boot
  $ROOT  $(gib "$ROOT") GiB     ERASED, becomes Arch (encryption: $CRYPT)

  User $USERNAME, computer $HOST, time zone $ZONE. root gets the same password.
END
ask go 'Erase these two partitions and install Arch? yes/no' '' '^(yes|no)$'
[[ $go == yes ]] || { echo 'Nothing was changed.'; exit 0; }

exec > >(tee "$LOG") 2>&1

say 'Updating the live system keyring'
pacman -Sy --noconfirm --needed archlinux-keyring

say 'Formatting the Linux partitions'
check_parts
format "$BOOT" archboot
if [[ $CRYPT == yes ]]; then
  printf %s "$LUKSPW" | cryptsetup luksFormat --type luks2 --label archluks -q --key-file - "$ROOT"
  printf %s "$LUKSPW" | cryptsetup open --allow-discards --key-file - "$ROOT" root
  unset LUKSPW
  udevadm settle || true
  TARGET=/dev/mapper/root
else
  TARGET=$ROOT
fi
format "$TARGET" archroot
mount "$TARGET" /mnt
mount --mkdir "$BOOT" /mnt/boot
mount --mkdir "$ESP" /mnt/efi
findmnt -R /mnt

say 'Preparing the early boot configuration'
# These must exist before the kernel is installed: the initramfs is built from them.
# keyboard comes before autodetect so that it works at the disk password prompt.
mkdir -p /mnt/etc/mkinitcpio.conf.d
crypt_hook=; [[ $CRYPT == yes ]] && crypt_hook='sd-encrypt '
# udev loads hid_apple too late for that prompt, so it is listed here.
cat > /mnt/etc/mkinitcpio.conf.d/t2.conf <<END
MODULES=(t2bce_dma t2bce_core t2bce_vhci hid_apple)
HOOKS=(base systemd keyboard autodetect microcode modconf kms sd-vconsole block ${crypt_hook}filesystems fsck)
END
printf 'KEYMAP=us\nFONT=ter-v32b\n' > /mnt/etc/vconsole.conf

say 'Installing the system, this is the longest step'
pacstrap -K /mnt base mkinitcpio linux-firmware intel-ucode \
  linux-t2 linux-lts-t2 \
  apple-t2-audio-config apple-bcm-firmware-fetcher \
  arch-mact2-mirrorlist t2fanrd \
  networkmanager iwd bluez bluez-utils \
  grub efibootmgr sudo nano git terminus-font
uuid_of() { blkid -p -s UUID -o value "$1"; }
# nofail: trouble with the Apple partition must not stop Linux from booting.
cat > /mnt/etc/fstab <<END
UUID=$(uuid_of "$TARGET")  /      ext4  rw,relatime                      0 1
UUID=$(uuid_of "$BOOT")  /boot  ext4  rw,relatime                      0 2
UUID=$(uuid_of "$ESP")  /efi   vfat  rw,relatime,umask=0077,nofail    0 2
END
cat /mnt/etc/fstab

say 'Checking the Wi-Fi firmware'
has_fw() { compgen -G "$1/usr/lib/firmware/brcm/*4364b3*" >/dev/null; }
if ! has_fw /mnt && has_fw ''; then
  mkdir -p /mnt/usr/lib/firmware/brcm
  cp /usr/lib/firmware/brcm/*4364b3* /mnt/usr/lib/firmware/brcm/
fi
WIFI=yes
if has_fw /mnt; then ok 'in place'; else WIFI=no; warn 'No firmware, Wi-Fi will not work in the new system.'; fi

say 'Configuring the system'
ln -sf "/usr/share/zoneinfo/$ZONE" /mnt/etc/localtime
arch-chroot /mnt hwclock --systohc || warn 'Could not write the hardware clock, this is harmless.'
sed -i 's/^#\(en_US.UTF-8\)/\1/' /mnt/etc/locale.gen
arch-chroot /mnt locale-gen
echo 'LANG=en_US.UTF-8' > /mnt/etc/locale.conf
echo "$HOST" > /mnt/etc/hostname

arch-chroot /mnt useradd -m -G wheel "$USERNAME"
printf 'root:%s\n%s:%s\n' "$PASSWORD" "$USERNAME" "$PASSWORD" | arch-chroot /mnt chpasswd
unset PASSWORD
echo '%wheel ALL=(ALL:ALL) ALL' > /mnt/etc/sudoers.d/wheel
chmod 440 /mnt/etc/sudoers.d/wheel

cat >> /mnt/etc/pacman.conf <<'END'

[arch-mact2]
Include = /etc/pacman.d/arch-mact2-mirrorlist
SigLevel = Never
END

cat > /mnt/etc/NetworkManager/conf.d/wifi_backend.conf <<'END'
[device]
wifi.backend=iwd
END

say 'Setting up a backup of the previous kernel on upgrades'
mkdir -p /mnt/etc/pacman.d/hooks
cat > /mnt/usr/local/bin/keep-kernel <<'END'
#!/usr/bin/env bash
# Before linux-t2 is upgraded, saves the kernel the Mac is running now
# and puts it back into the GRUB menu as linux-t2-prev.
set -euo pipefail
shopt -s nullglob
STASH=/usr/lib/modules/.keep-kernel

find_kernel() { # module directory by kernel package name
  local f
  for f in /usr/lib/modules/*/pkgbase; do
    if [[ $(<"$f") == "$1" ]]; then dirname "$f"; return; fi
  done
}

case ${1:-} in
  save)
    rm -rf "$STASH"
    cur=$(find_kernel linux-t2)
    # Keep only a kernel known to work: the one the Mac is booted from.
    if [[ -z $cur || ${cur##*/} != "$(uname -r)" ]]; then
      echo 'keep-kernel: booted from another kernel, leaving the previous copy as is'
      exit 0
    fi
    mkdir -p "$STASH"
    cp -al "$cur" "$STASH/"
    cp /boot/vmlinuz-linux-t2 "$STASH/vmlinuz"
    cp /boot/initramfs-linux-t2.img "$STASH/initramfs"
    ;;
  restore)
    saved=("$STASH"/*/)
    if (( ${#saved[@]} == 1 )); then
      dir=${saved[0]%/} ver=$(basename "${saved[0]}")
      if [[ ! -e /usr/lib/modules/$ver/pkgbase ]]; then
        old=$(find_kernel linux-t2-prev)
        if [[ -n $old ]]; then rm -rf "$old"; fi
        rm -rf "/usr/lib/modules/$ver"
        mv "$dir" "/usr/lib/modules/$ver"
        rm -f "/usr/lib/modules/$ver/pkgbase"
        echo linux-t2-prev > "/usr/lib/modules/$ver/pkgbase"
        mv "$STASH/vmlinuz" /boot/vmlinuz-linux-t2-prev
        mv "$STASH/initramfs" /boot/initramfs-linux-t2-prev.img
        echo "keep-kernel: previous kernel $ver stays in the GRUB menu"
      fi
    fi
    rm -rf "$STASH"
    grub-mkconfig -o /boot/grub/grub.cfg
    ;;
  *) echo 'keep-kernel save|restore' >&2; exit 2 ;;
esac
END
chmod 755 /mnt/usr/local/bin/keep-kernel
cat > /mnt/etc/pacman.d/hooks/05-keep-kernel-save.hook <<'END'
[Trigger]
Operation = Upgrade
Type = Package
Target = linux-t2

[Action]
Description = Saving the working T2 kernel...
When = PreTransaction
Exec = /usr/local/bin/keep-kernel save
AbortOnFail
END
cat > /mnt/etc/pacman.d/hooks/zz-keep-kernel-restore.hook <<'END'
[Trigger]
Operation = Upgrade
Type = Package
Target = linux-t2

[Action]
Description = Adding the previous T2 kernel to the boot menu...
When = PostTransaction
Exec = /usr/local/bin/keep-kernel restore
END

say 'Installing the bootloader'
args='intel_iommu=on iommu=pt pm_async=off'
if [[ $CRYPT == yes ]]; then
  uuid=$(uuid_of "$ROOT")
  # tries=0: keep asking. After three wrong passwords systemd would show a locked emergency shell.
  args="rd.luks.name=$uuid=root rd.luks.options=$uuid=discard,tries=0 $args"
fi
sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"$args\"|" /mnt/etc/default/grub
# Always boot the current linux-t2 by default, other kernels are in Advanced options.
echo 'GRUB_TOP_LEVEL="/boot/vmlinuz-linux-t2"' >> /mnt/etc/default/grub
if [[ -f /mnt/efi/EFI/BOOT/BOOTX64.EFI && ! -f /mnt/efi/EFI/BOOT/BOOTX64.before-arch ]]; then
  cp /mnt/efi/EFI/BOOT/BOOTX64.EFI /mnt/efi/EFI/BOOT/BOOTX64.before-arch
fi
# --removable: do not write to Apple's firmware NVRAM.
arch-chroot /mnt grub-install --target=x86_64-efi --efi-directory=/efi --boot-directory=/boot --removable
arch-chroot /mnt grub-mkconfig -o /boot/grub/grub.cfg

say 'Enabling services'
arch-chroot /mnt systemctl enable NetworkManager bluetooth t2fanrd systemd-timesyncd fstrim.timer

say 'Checking the result'
for f in vmlinuz-linux-t2 initramfs-linux-t2.img vmlinuz-linux-lts-t2 initramfs-linux-lts-t2.img grub/grub.cfg; do
  [[ -s /mnt/boot/$f ]] || die "/boot/$f is missing, the system will not boot."
done
[[ -s /mnt/efi/EFI/BOOT/BOOTX64.EFI ]] || die 'The bootloader was not written.'
grep -q 'vmlinuz-linux-t2 ' /mnt/boot/grub/grub.cfg || die 'The GRUB menu has no linux-t2 kernel.'
lsinitcpio /mnt/boot/initramfs-linux-t2.img > /tmp/initramfs.lst
grep -q 't2bce_vhci' /tmp/initramfs.lst || die 'The initramfs has no keyboard driver.'
if [[ $CRYPT == yes ]]; then
  grep -q 'systemd-cryptsetup' /tmp/initramfs.lst || die 'The initramfs cannot decrypt the disk.'
fi
ok 'kernels, bootloader and menu are in place'

if [[ -f $HERE/arch-setup.sh ]]; then
  install -m 755 "$HERE/arch-setup.sh" "/mnt/home/$USERNAME/arch-setup.sh"
  arch-chroot /mnt chown "$USERNAME:" "/home/$USERNAME/arch-setup.sh"
  ok 'arch-setup.sh is in the home directory'
else
  warn 'arch-setup.sh is not next to this script, copy it over yourself later.'
fi

say 'Done'
[[ $WIFI == yes ]] || warn 'No Wi-Fi firmware: on first boot connect a phone by cable and run sudo apple-bcm-firmware-fetcher.'
cat <<END
  1. Run: reboot
  2. Remove the USB stick, hold Option and pick EFI Boot on the internal disk.
  3. Log in as $USERNAME and run: ./arch-setup.sh
END
install -m600 "$LOG" /mnt/var/log/arch-install.log
sync
release_target
