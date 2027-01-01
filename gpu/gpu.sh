#!/usr/bin/env bash
# Power use of the AMD GPU. Run as a regular user:
#   ./gpu.sh check       which GPU drives what, and whether AMD has power
#   ./gpu.sh measure     measure the power the whole Mac draws, about 45 seconds
#   ./gpu.sh off-once    turn AMD off and block sleep during the next boot only
#   ./gpu.sh undo        cancel that and remove the service
set -euo pipefail
shopt -s nullglob
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PS=/sys/class/power_supply
die() { echo "[stop] $*" >&2; exit 1; }
num() { local v; v=$(cat "$1" 2>/dev/null) || v=; echo "${v:-0}"; }

amd=
for d in /sys/bus/pci/drivers/amdgpu/0000:*; do amd=$d; done

check() {
  local c
  for c in /sys/class/drm/card*-*; do
    if [[ $(<"$c/status") == connected && $(<"$c/enabled") == enabled ]]; then
      echo "display ${c##*/}: $(basename "$(readlink "${c%/*}/$(basename "$c" | cut -d- -f1)/device/driver")")"
    fi
  done
  [[ -n $amd ]] || { echo 'AMD: no driver'; return; }
  echo "AMD: PCI state $(num "$amd/power_state")"
  journalctl -b -u amd-off --no-pager -o cat 2>/dev/null | grep '^AMD GPU' || true
}

# Prints the sensor file whose label contains the given SMC key.
rail() {
  local l
  for l in /sys/class/hwmon/hwmon*/power*_label; do
    if [[ $(<"$l") == *"($1)"* ]]; then echo "${l%_label}_input"; return; fi
  done
  die "Sensor $1 not found."
}

measure() {
  local n=${1:-40} i key files=()
  [[ $n =~ ^[1-9][0-9]*$ ]] || die 'measure takes a number of seconds.'
  for key in PSTR PZ1G PZ2G PM0C POLR PORR; do files+=("$(rail "$key")"); done
  check
  echo "up $(( $(cut -d. -f1 /proc/uptime) / 60 )) min, brightness $(num /sys/class/backlight/gmux_backlight/brightness), battery $(num $PS/macsmc-battery/capacity)%, charger $(num $PS/macsmc-ac/online)"
  echo "Measuring for $n seconds, leave the Mac alone..."
  sleep 5
  for ((i = 0; i < n; i++)); do
    # Charging the battery would count as consumption.
    echo "$(num $PS/macsmc-ac/online) $(num $PS/macsmc-battery/power_now)" "$(cat "${files[@]}" | tr '\n' ' ')"
    sleep 1
  done | awk '
    function mid(c,   i, j, v) {
      for (i = 2; i <= k; i++) { v = w[c,i]; for (j = i - 1; j > 0 && w[c,j] > v; j--) w[c,j+1] = w[c,j]; w[c,j+1] = v }
      return w[c, int((k + 1) / 2)]
    }
    { src[$1] = 1 }
    ($1 == 0 || $2 == 0) && NF == 8 {
      k++
      for (c = 1; c <= 6; c++) w[c,k] = $(c + 2) / 1e6
      w[7,k] = ($3 - $4) / 1e6
    }
    END {
      if (src[0] && src[1]) { print "the charger was plugged or unplugged, measure again"; exit 1 }
      if (k < NR / 2) { print "not enough samples: is the battery charging?"; exit 1 }
      split("whole Mac,CPU,AMD,memory,Thunderbolt left,Thunderbolt right,whole Mac without CPU", name, ",")
      for (c = 1; c <= 7; c++) printf "%-22s %5.1f W\n", name[c], mid(c)
    }'
}

(( EUID != 0 )) || die 'Run this as a regular user.'
case "${1:-}" in
  check) check ;;
  measure) measure "${2:-}" ;;
  off-once)
    grep -qw 'apple_gmux.force_igd=1' /proc/cmdline || die 'The display is on AMD. Run install/arch-setup.sh intel on and reboot first.'
    sudo install -D -m755 "$HERE/amd-off" /usr/local/lib/amd-off
    sudo install -D -m644 "$HERE/amd-off.service" /etc/systemd/system/amd-off.service
    sudo systemctl daemon-reload
    sudo systemctl enable amd-off.service
    sudo install -D -m644 /dev/null /var/lib/amd-off/once
    echo 'Unplug external monitors and reboot. Closing the lid will not put the Mac to sleep.'
    echo 'The reboot after that turns AMD back on.' ;;
  undo)
    sudo systemctl disable amd-off.service 2>/dev/null || true
    sudo rm -f /etc/systemd/system/amd-off.service /usr/local/lib/amd-off /var/lib/amd-off/once
    sudo systemctl daemon-reload
    echo 'Removed. If AMD is off now, it comes back after a reboot.' ;;
  *) sed -n '2,6p' "$0"; exit 2 ;;
esac
