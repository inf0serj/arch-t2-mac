#!/usr/bin/env bash
# Speaker and microphone processing for a MacBookPro16,1. Run as a regular user.
#   ./sound.sh check  run test signals through it silently and measure every speaker channel
#   ./sound.sh on     run the check, then turn it on
#   ./sound.sh off    back to unprocessed sound
#   ./sound.sh mic on    make the built-in microphone louder (off: undo)
# Speakers need lsp-plugins-lv2 (Arch) and bankstown (AUR).
# The profiles are made by KAIT2EN (GPL-3.0-or-later) and are downloaded, not copied here:
# https://github.com/kaiT2en/KaiT2en-Fedora/tree/1cda9f9dd576accd71a20a077f04daf7d9f30f8b/dsp
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
URL=https://raw.githubusercontent.com/kaiT2en/KaiT2en-Fedora/1cda9f9dd576accd71a20a077f04daf7d9f30f8b/dsp
FILES=${XDG_DATA_HOME:-$HOME/.local/share}/arch-t2-mac/speakers
HOOK=${XDG_DATA_HOME:-$HOME/.local/share}/wireplumber/scripts/arch-t2-mac-output.lua
PIPEWIRE=${XDG_CONFIG_HOME:-$HOME/.config}/pipewire/pipewire.conf.d/50-arch-t2-mac-speakers.conf
WIREPLUMBER=${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber/wireplumber.conf.d/50-arch-t2-mac-speakers.conf
MIC=${PIPEWIRE%speakers.conf}mic.conf
MIC_RULE=${WIREPLUMBER%speakers.conf}mic.conf
(( EUID != 0 )) || { echo 'Run this as a regular user.' >&2; exit 1; }

restart() { systemctl --user restart wireplumber pipewire pipewire-pulse; sleep 3; }

check_model() {
  # A profile for another model can damage the speakers.
  [[ $(cat /sys/class/dmi/id/product_name) == MacBookPro16,1 ]] ||
    { echo 'This profile is only for MacBookPro16,1.' >&2; exit 1; }
}

fetch() {
  check_model
  local p
  for p in lsp-plugins bankstown; do
    [[ -d /usr/lib/lv2/$p.lv2 ]] || { echo "Missing plugin: $p. Install lsp-plugins-lv2 and bankstown." >&2; exit 1; }
  done
  mkdir -p "$FILES"
  if ! (cd "$FILES" && sha256sum --status -c "$OLDPWD/profile.sha256" 2>/dev/null); then
    for p in graph.json XTC-side-44k.wav XTC-side-48k.wav XTC-side-96k.wav; do
      curl -fsSL -m 60 -o "$FILES/$p" "$URL/profiles/16_1/$p"
    done
    curl -fsSL -m 60 -o "$FILES/t2-default-output.lua" "$URL/integration/wireplumber/t2-default-output.lua"
    (cd "$FILES" && sha256sum --quiet -c "$OLDPWD/profile.sha256")
  fi
}

fetch_mic() {
  check_model
  mkdir -p "$FILES"
  if ! (cd "$FILES" && sha256sum --status -c "$OLDPWD/mic.sha256" 2>/dev/null); then
    curl -fsSL -m 60 -o "$FILES/mic.json" "$URL/profiles/16_1/mic.json"
    (cd "$FILES" && sha256sum --quiet -c "$OLDPWD/mic.sha256")
  fi
}

case "${1:-}${2:+ $2}" in
  check) fetch; python3 speakers.py check "$FILES" ;;
  on)
    fetch; python3 speakers.py check "$FILES"
    first=yes; [[ ! -e $PIPEWIRE ]] || first=no
    mkdir -p "$(dirname "$PIPEWIRE")" "$(dirname "$WIREPLUMBER")" "$(dirname "$HOOK")"
    settings=$(python3 speakers.py config "$FILES")
    printf '%s\n' "$settings" > "$PIPEWIRE"
    cp wireplumber.conf "$WIREPLUMBER"
    # Switch to headphones when they are plugged in. The original looks for a renamed card.
    sed -e 's/local alsa_id = props\["alsa.id"\]/local card = props["alsa.card_name"]/' \
        -e 's/return alsa_id ~= nil and alsa_id:match ("^t2%-") ~= nil and/return card == "Apple T2 Audio" and/' \
        "$FILES/t2-default-output.lua" > "$HOOK"
    restart
    if ! pactl list short sinks | grep 'audio_effect.t2-161-speakers' >/dev/null; then
      rm -f "$PIPEWIRE" "$WIREPLUMBER" "$HOOK"; restart
      echo 'The processed output did not appear, everything is back as it was.' >&2; exit 1
    fi
    if [[ $first == yes ]]; then
      pactl set-sink-volume audio_effect.t2-161-speakers 25%
      echo 'On, volume 25%. Raise it slowly the first time.'
    else echo 'On.'; fi ;;
  off) rm -f "$PIPEWIRE" "$WIREPLUMBER" "$HOOK"; restart; echo 'Off.' ;;
  'mic on')
    fetch_mic
    mkdir -p "$(dirname "$MIC")" "$(dirname "$MIC_RULE")"
    settings=$(python3 speakers.py mic "$FILES")
    printf '%s\n' "$settings" > "$MIC"
    cp wireplumber-mic.conf "$MIC_RULE"
    restart
    if ! pactl list short sources | grep 'audio_effect.t2-161-mic' >/dev/null; then
      rm -f "$MIC" "$MIC_RULE"; restart
      echo 'The processed microphone did not appear, everything is back as it was.' >&2; exit 1
    fi
    echo 'On. Pick MacBook Pro Microphone in programs that do not use the default one.' ;;
  'mic off') rm -f "$MIC" "$MIC_RULE"; restart; echo 'Off.' ;;
  *) sed -n '2,7p' sound.sh; exit 2 ;;
esac
