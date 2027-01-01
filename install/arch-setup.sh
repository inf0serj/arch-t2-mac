#!/usr/bin/env bash
# Post-install setup for Arch on a MacBookPro16,1. Run as a regular user:
#   ./arch-setup.sh             desktop, sound, Touch Bar; sleep stays blocked
#   ./arch-setup.sh intel on    drive the display from Intel instead of AMD (off: undo)
#   ./arch-setup.sh sleep on    allow sleep so you can test it (off: block it)
#   ./arch-setup.sh sleepfix on kernel parameters to try if the Mac does not wake (off: undo)
#   ./arch-setup.sh tune        firewall, zram, cache cleanup, larger GRUB font
#   ./arch-setup.sh lts on      boot menu entry for the fallback kernel, part of tune (off: remove)
#   ./arch-setup.sh check       show hardware status
set -Eeuo pipefail

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32mok\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31m[stop] %s\033[0m\n' "$*" >&2; trap - ERR; exit 1; }
trap 'die "Failed at line $LINENO. You can run the script again."' ERR

GRUB=/etc/default/grub
LTS=/etc/grub.d/11_lts_repair
IGD='apple_gmux.force_igd=1'
ORDER=/etc/modprobe.d/gpu-order.conf
SLEEPFIX="$IGD pcie_ports=native pci=aer mem_sleep_default=deep i915.enable_guc=2"
SLEEP_UNITS=(sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target)

# Probe package mirrors, not the website: archlinux.org is sometimes down.
online() {
  curl -fsI --max-time 10 https://geo.mirror.pkgbuild.com/core/os/x86_64/core.db >/dev/null 2>&1 ||
    curl -fsI --max-time 10 https://mirror.funami.tech/arch-mact2/os/x86_64/arch-mact2.db >/dev/null 2>&1
}

set_params() { # set_params on|off "parameters"
  local line w words=()
  grep -q '^GRUB_CMDLINE_LINUX=".*"$' "$GRUB" || die "Cannot parse GRUB_CMDLINE_LINUX in $GRUB."
  line=$(sed -n 's/^GRUB_CMDLINE_LINUX="\(.*\)"$/\1/p' "$GRUB")
  for w in $line; do
    if [[ " $2 " != *" $w "* ]]; then words+=("$w"); fi
  done
  if [[ $1 == on ]]; then words+=($2); fi
  sudo cp "$GRUB" "$GRUB.bak"
  sudo sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"${words[*]}\"|" "$GRUB"
  sudo grub-mkconfig -o /boot/grub/grub.cfg
  ok "parameters: ${words[*]}"
  echo 'Reboot to apply them.'
}

# With the display on Intel, the login screen waits about 8 s longer if amdgpu loads before i915.
igd_params() { # igd_params on|off "parameters"
  if [[ $1 == on ]]; then
    echo 'softdep amdgpu pre: i915' | sudo install -D -m644 /dev/stdin "$ORDER"
  else
    sudo rm -f "$ORDER"
  fi
  # Both drivers load from the initramfs, which has its own copy of this file.
  sudo mkinitcpio -P
  set_params "$1" "$2"
}

# linux-lts-t2 lacks the 5300M fix, so it needs nomodeset. Without the Intel driver the
# display must stay on AMD, so force_igd goes.
lts_entry() {
  sudo install -D -m755 /dev/stdin "$LTS" <<'END'
#!/bin/sh
set -e
. "$pkgdatadir/grub-mkconfig_lib"
kernel=/boot/vmlinuz-linux-lts-t2
image=/boot/initramfs-linux-lts-t2.img
[ -s "$kernel" ] && [ -s "$image" ] || exit 0
args=$(echo "$GRUB_CMDLINE_LINUX" | sed 's/apple_gmux\.force_igd=[^ ]*//g')
echo "Found fallback kernel: $kernel" >&2
cat <<EOF
menuentry 'Arch Linux LTS (repair)' --class arch --class gnu-linux --class gnu --class os \$menuentry_id_option 'arch-lts-repair' {
	load_video
	set gfxpayload=keep
	insmod gzio
$(prepare_grub_to_access_device "$GRUB_DEVICE_BOOT")
	linux $(make_system_path_relative_to_its_root "$kernel") root=UUID=$GRUB_DEVICE_UUID rw $args nomodeset
	initrd $(make_system_path_relative_to_its_root "$image")
}
EOF
END
}

# KDE checks whether sleep is available only when its power service starts.
reload_powerdevil() { systemctl --user try-restart plasma-powerdevil 2>/dev/null || true; }

check() {
  say 'Hardware status'
  local v; v=$(uname -r)
  if [[ $v == *lts* ]]; then
    warn "Kernel $v is the fallback without the 5300M fix. Use it for repairs only."
  elif [[ $(printf '7.3.5\n%s\n' "${v%%[-_]*}" | sort -V | head -1) == 7.3.5 ]]; then
    ok "kernel $v"
  else
    warn "Kernel $v is older than 7.3.5, the GPU may hang the Mac."
  fi
  if systemctl is-active -q t2fanrd; then ok 'fans: t2fanrd is running'
  else warn 'Fans: t2fanrd is not running, keep the load low. Details: systemctl status t2fanrd'; fi
  if compgen -G '/sys/class/net/wl*' >/dev/null; then ok 'Wi-Fi found'; else warn 'Wi-Fi not found.'; fi
  if compgen -G '/sys/class/bluetooth/hci*' >/dev/null; then ok 'Bluetooth found'; else warn 'Bluetooth not found.'; fi
  if grep -qi 'apple' /proc/asound/cards 2>/dev/null; then ok 'sound card found'; else warn 'Sound card not found.'; fi
  if [[ $(systemctl is-enabled suspend.target 2>/dev/null || true) == masked* ]]; then ok 'sleep is blocked'; else ok 'sleep is allowed'; fi
}

base() {
  check
  if ! online; then
    say 'Connecting to Wi-Fi'
    nmcli device wifi rescan 2>/dev/null || true
    sleep 3
    nmcli --colors no device wifi list | cat
    read -rp 'Network name: ' ssid
    nmcli --ask device wifi connect "$ssid"
    sleep 3
    online || die 'No internet connection.'
  fi

  # Sleep first: the desktop triggers it on a timer and when the lid closes.
  # With the desktop already installed, keep what was chosen with "sleep on".
  if pacman -Q plasma-meta >/dev/null 2>&1; then
    ok 'the desktop is already installed, sleep settings stay as they are'
  else
    say 'Blocking sleep until it has been tested'
    sudo systemctl mask "${SLEEP_UNITS[@]}"
  fi

  say 'Installing the desktop, sound and Touch Bar'
  # Providers are named explicitly so that pacman asks nothing.
  sudo pacman -Syu --needed --noconfirm \
    plasma-meta sddm konsole dolphin firefox \
    pipewire pipewire-pulse pipewire-alsa pipewire-jack wireplumber rtkit \
    qt6-multimedia-ffmpeg noto-fonts noto-fonts-emoji tiny-dfr
  # As packaged (0.3.8), the service cannot write the brightness to /sys and crashes.
  printf '[Service]\nProtectKernelTunables=no\n' |
    sudo install -D -m644 /dev/stdin /etc/systemd/system/tiny-dfr.service.d/sysfs-write.conf
  sudo systemctl daemon-reload
  # Another login screen may have been chosen since the first run.
  if [[ ! -e /etc/systemd/system/display-manager.service ]]; then sudo systemctl enable sddm; fi

  say 'Done'
  echo 'Run: sudo reboot'
  echo "After logging in to KDE check sound, Touch Bar and Wi-Fi: $0 check"
}

tune() { # safe to run more than once
  say 'Installing packages'
  sudo pacman -Syu --needed --noconfirm ufw zram-generator pacman-contrib man-db bash-completion noto-fonts

  say 'Enabling the firewall: incoming denied, outgoing allowed'
  sudo ufw default deny incoming
  sudo ufw default allow outgoing
  sudo ufw --force enable
  sudo systemctl enable --now ufw

  say 'Enabling compressed swap in RAM (zram)'
  printf '[zram0]\nzram-size = min(ram / 2, 8192)\ncompression-algorithm = zstd\n' |
    sudo install -D -m644 /dev/stdin /etc/systemd/zram-generator.conf
  sudo systemctl daemon-reload
  sudo systemctl start systemd-zram-setup@zram0.service

  say 'Enabling the weekly pacman cache cleanup'
  sudo systemctl enable --now paccache.timer

  say 'Hiding the internal T2 network interface from NetworkManager'
  # It is not a real network: NetworkManager keeps waiting for an address on it.
  local dev t2net=
  for dev in /sys/class/net/*; do
    if grep -qs '^PRODUCT=5ac/8233/' "$dev/device/uevent"; then t2net=${dev##*/}; fi
  done
  if [[ -n $t2net ]]; then
    printf '[keyfile]\nunmanaged-devices=interface-name:%s\n' "$t2net" |
      sudo install -D -m644 /dev/stdin /etc/NetworkManager/conf.d/t2-internal.conf
    sudo nmcli general reload conf
    ok "$t2net"
  else
    warn 'Interface not found, skipping.'
  fi

  say 'Removing the EFI BootNext entries from the GRUB menu'
  # They would write to Apple's firmware NVRAM; boot macOS by holding Option instead.
  if ! grep -q GRUB_DISABLE_BOOTNEXT "$GRUB"; then
    echo 'export GRUB_DISABLE_BOOTNEXT=true' | sudo tee -a "$GRUB" >/dev/null
  fi

  say 'Making the GRUB menu font larger'
  # /boot is not encrypted, so GRUB can read the font before the disk is unlocked.
  sudo grub-mkfont -s "${GRUB_FONT_SIZE:-40}" -o /boot/grub/fonts/menu.pf2 \
    /usr/share/fonts/noto/NotoSansMono-Bold.ttf
  if ! grep -q '^GRUB_FONT=' "$GRUB"; then
    echo 'GRUB_FONT=/boot/grub/fonts/menu.pf2' | sudo tee -a "$GRUB" >/dev/null
  fi

  say 'Adding the fallback kernel to the GRUB menu'
  lts_entry
  sudo grub-mkconfig -o /boot/grub/grub.cfg

  say 'Done'
  sudo ufw status verbose
  swapon --show
}

(( EUID != 0 )) || die 'Run this as a regular user, sudo will ask for the password.'
case "${1:-}:${2:-}" in
  :)            base ;;
  check:)       check ;;
  tune:)        tune ;;
  intel:on)     igd_params on  "$IGD" ;;
  intel:off)    igd_params off "$IGD" ;;
  sleepfix:on)  igd_params on  "$SLEEPFIX" ;;
  sleepfix:off) igd_params off "$SLEEPFIX"; warn "The display is back on AMD too. To use Intel run: $0 intel on" ;;
  lts:on)       lts_entry; sudo grub-mkconfig -o /boot/grub/grub.cfg ;;
  lts:off)      sudo rm -f "$LTS"; sudo grub-mkconfig -o /boot/grub/grub.cfg ;;
  sleep:on)     sudo systemctl unmask "${SLEEP_UNITS[@]}"; reload_powerdevil; echo 'Save your work and run: systemctl suspend' ;;
  sleep:off)    sudo systemctl mask "${SLEEP_UNITS[@]}"; reload_powerdevil ;;
  *)            sed -n '2,9p' "$0"; exit 2 ;;
esac
