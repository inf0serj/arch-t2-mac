#!/usr/bin/env bash
# Fixes for the built-in hardware of a MacBookPro16,1. Run as a regular user.
#   ./fixes.sh trackpad on   notice light fingers sooner, so that quick swipes count (off: undo)
#   ./fixes.sh console on    make text consoles visible on the Intel GPU (off: undo)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
(( EUID != 0 )) || { echo 'Run this as a regular user.' >&2; exit 1; }
QUIRKS=/etc/libinput/local-overrides.quirks
REDRAW=/usr/local/lib/arch-t2-mac/console-redraw.py
GETTY=/etc/systemd/system/getty@.service.d/arch-t2-mac.conf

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
  *) sed -n '2,4p' fixes.sh; exit 2 ;;
esac
