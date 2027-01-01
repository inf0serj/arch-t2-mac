#!/bin/bash
# Write an ISO to a USB stick on macOS and verify it by reading it back.
# Usage:  sudo bash write-usb.sh diskN path/to/file.iso SHA256
#   CHECK_ONLY=1   run the checks, write nothing
#   VERIFY_ONLY=1  skip writing, only compare the stick with the ISO
# The stick is ERASED. Find its number with: diskutil list external
set -euo pipefail
PATH=/usr/bin:/bin:/usr/sbin:/sbin
die() { echo; echo "STOP: $*"; exit 1; }

[[ $# == 3 ]] || die 'usage: sudo bash write-usb.sh diskN path/to/file.iso SHA256'
D=${1#/dev/} ISO=$2 SUM=$3
[[ $D =~ ^disk[0-9]+$ ]] || die "expected a whole disk such as disk4, got $D"
[[ $SUM =~ ^[0-9a-f]{64}$ ]] || die 'the SHA256 must be 64 lowercase hex digits'
[[ -f $ISO ]] || die "no such file: $ISO"
SIZE=$(stat -f %z "$ISO")

info=$(diskutil info "$D") || die "no disk $D"
has() { grep -qE "$1" <<<"$info" || die "$D: $2. Nothing was erased."; }
has 'Whole: +Yes' 'not a whole disk'
has 'Protocol: +USB' 'not a USB disk'
has 'Device Location: +External' 'not an external disk'
has 'Virtual: +No' 'not a physical disk'
disk_size=$(sed -nE 's/.*Disk Size:.*\(([0-9]+) Bytes\).*/\1/p' <<<"$info" | head -1)
[[ -n $disk_size ]] || die "cannot read the size of $D"
(( disk_size >= SIZE )) || die "$D is smaller than the ISO"
(( disk_size <= 260000000000 )) || die "$D is larger than 256 GB, that does not look like a USB stick"

echo "Checking the ISO..."
[[ $(shasum -a 256 "$ISO" | cut -c1-64) == "$SUM" ]] || die 'the ISO checksum does not match'
echo; grep -E 'Device / Media Name|Disk Size|Protocol' <<<"$info"
[[ ${CHECK_ONLY:-} ]] && { echo 'Checks passed, nothing was written.'; exit 0; }
[[ $EUID == 0 ]] || die 'run this with sudo'

if [[ -z ${VERIFY_ONLY:-} ]]; then
  read -rp "Everything on $D will be ERASED. Type $D to continue: " answer
  [[ $answer == "$D" ]] || die 'not confirmed, nothing was erased'
  # A stick replugged during the question can get another number.
  same='Device / Media Name|Disk Size'
  [[ $(diskutil info "$D" | grep -E "$same") == "$(grep -E "$same" <<<"$info")" ]] ||
    die "$D is another disk now, nothing was erased"
  diskutil unmountDisk "$D"
  echo 'Writing, this takes a few minutes. Do not remove the stick.'
  dd if="$ISO" of="/dev/r$D" bs=1m status=progress
  sync
fi
echo; echo 'Reading back and comparing...'
diskutil unmountDisk "$D" >/dev/null 2>&1 || true
# head stops reading at the exact byte, which is not a dd error: pipefail is off here.
count=$(( (SIZE + 1048575) / 1048576 ))
got=$(set +o pipefail; dd if="/dev/r$D" bs=1m count="$count" 2>/dev/null | head -c "$SIZE" | shasum -a 256 | cut -c1-64)
[[ $got == "$SUM" ]] || die 'the stick does not match the ISO, write it again or use another one'
diskutil eject "$D" || true
echo; echo 'DONE: the stick is written and verified, you can remove it.'
