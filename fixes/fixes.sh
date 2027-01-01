#!/usr/bin/env bash
# Fixes for the built-in hardware of a MacBookPro16,1. Run as a regular user.
#   ./fixes.sh trackpad on   notice light fingers sooner, so that quick swipes count (off: undo)
#   ./fixes.sh console on    make text consoles visible on the Intel GPU (off: undo)
#   ./fixes.sh usb on        detect USB 3 devices when you plug them in (off: undo)
#   ./fixes.sh cpu on        limit the CPU to 45 W, so that it throttles less (off: undo)
#   ./fixes.sh battery on    limit short CPU bursts to 45 W on battery (off: undo)
#   ./fixes.sh charge 90     stop charging a few percent below 90, on every boot (off: undo)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
# The power limits are too high for a smaller Mac.
[[ $(cat /sys/class/dmi/id/product_name) == MacBookPro16,1 ]] ||
  { echo 'These fixes are only for MacBookPro16,1.' >&2; exit 1; }
(( EUID != 0 )) || { echo 'Run this as a regular user.' >&2; exit 1; }
QUIRKS=/etc/libinput/local-overrides.quirks
REDRAW=/usr/local/lib/arch-t2-mac/console-redraw.py
GETTY=/etc/systemd/system/getty@.service.d/arch-t2-mac.conf
USB=/etc/udev/rules.d/90-usb3-hotplug.rules
CPU=/etc/udev/rules.d/90-cpu-power-limit.rules
BATTERY=/etc/udev/rules.d/90-battery-cpu-bursts.rules
BATTERY_WAKE=/etc/systemd/system/battery-cpu-bursts.service
CPU_BURST=/sys/class/powercap/intel-rapl:0/constraint_1_power_limit_uw
CHARGE=/etc/systemd/system/charge-limit.service
CHARGE_RULE=/etc/udev/rules.d/90-charge-limit.rules # from older versions of this script
CHARGE_LIMIT=/sys/class/power_supply/macsmc-battery/charge_control_end_threshold
CPU_LIMIT=/sys/class/powercap/intel-rapl:0/constraint_0_power_limit_uw

# libinput reads only this one file, so replace our section and keep all others.
set_section() { # set_section FILE on|off
  local name tmp; name=$(sed -n 1p "$1"); tmp=$(mktemp)
  {
    if [[ -e $QUIRKS ]]; then awk -v h="$name" '/^\[/ { skip = ($0 == h) } !skip' "$QUIRKS"; fi
    if [[ $2 == on ]]; then echo; cat "$1"; fi
  } | cat -s > "$tmp"
  if grep -q '[^[:space:]]' "$tmp"; then sudo install -D -m644 "$tmp" "$QUIRKS"; else sudo rm -f "$QUIRKS"; fi
  rm -f "$tmp"
}

# The rule applies on boot. Set the current state too, so that no restart is needed.
set_usb_power() { # set_usb_power on|auto
  local d
  for d in /sys/bus/pci/devices/*; do
    [[ $(<"$d/vendor") == 0x8086 && $(<"$d/device") == 0x15ec ]] || continue
    echo "$1" | sudo tee "$d/power/control" >/dev/null
  done
}

case "${1:-}:${2:-}" in
  trackpad:on|trackpad:off)
    set_section trackpad.quirks "$2"
    echo 'Done. Log out and back in.' ;;
  console:on)
    sudo install -D -m644 console-redraw.py "$REDRAW"
    sudo install -D -m644 console.conf "$GETTY"
    sudo systemctl daemon-reload
    echo 'Done. Open a console you have not used since boot, for example Control+Option+F5. Back: Control+Option+F2, or F1 if F2 shows no desktop.' ;;
  console:off)
    sudo rm -f "$GETTY" "$REDRAW"
    sudo systemctl daemon-reload
    echo 'Removed.' ;;
  usb:on)
    sudo install -D -m644 90-usb3-hotplug.rules "$USB"
    sudo udevadm control --reload
    set_usb_power on
    echo 'Done. USB 3 devices are now detected when you plug them in.' ;;
  usb:off)
    sudo rm -f "$USB"
    sudo udevadm control --reload
    set_usb_power auto
    echo 'Removed.' ;;
  cpu:on)
    sudo install -D -m644 90-cpu-power-limit.rules "$CPU"
    sudo udevadm control --reload
    echo 45000000 | sudo tee "$CPU_LIMIT" >/dev/null
    echo 'Done. The CPU limit is now 45 W.' ;;
  cpu:off)
    sudo rm -f "$CPU"
    sudo udevadm control --reload
    echo 100000000 | sudo tee "$CPU_LIMIT" >/dev/null
    echo 'Removed. The CPU limit is 100 W again.' ;;
  battery:on)
    sudo install -D -m644 90-battery-cpu-bursts.rules "$BATTERY"
    sudo install -D -m644 battery-cpu-bursts.service "$BATTERY_WAKE"
    sudo udevadm control --reload
    sudo systemctl daemon-reload
    sudo systemctl enable --quiet battery-cpu-bursts.service
    sudo udevadm trigger --settle --action=change /sys/class/power_supply/macsmc-ac
    echo "Done. The burst limit is now $(( $(<"$CPU_BURST") / 1000000 )) W. It changes when you plug in or unplug the charger." ;;
  battery:off)
    if [[ -e $BATTERY_WAKE ]]; then sudo systemctl disable --quiet battery-cpu-bursts.service; fi
    sudo rm -f "$BATTERY" "$BATTERY_WAKE"
    sudo udevadm control --reload
    sudo systemctl daemon-reload
    echo 125000000 | sudo tee "$CPU_BURST" >/dev/null
    echo 'Removed. The burst limit is 125 W again.' ;;
  charge:[5-9][0-9])
    sudo rm -f "$CHARGE_RULE"
    sed "s/LIMIT/$2/g" charge-limit.service | sudo tee "$CHARGE" >/dev/null
    sudo systemctl daemon-reload
    sudo systemctl enable --quiet charge-limit.service
    echo "$2" | sudo tee "$CHARGE_LIMIT" >/dev/null
    echo "Done. The charge limit is $2 now and after every boot." ;;
  charge:off)
    if [[ -e $CHARGE ]]; then sudo systemctl disable --quiet charge-limit.service; fi
    sudo rm -f "$CHARGE" "$CHARGE_RULE"
    sudo systemctl daemon-reload
    echo 100 | sudo tee "$CHARGE_LIMIT" >/dev/null
    echo 'Removed. The battery charges fully again.' ;;
  *) sed -n '2,8p' fixes.sh; exit 2 ;;
esac
