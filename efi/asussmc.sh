#!/bin/sh
# Switch AsusSMC.kext off (or on again) in the OpenCore config. MHelper reads the
# Fn keys (volume, brightness, touchpad, keyboard light, Fn+F5) itself when
# AsusSMC isn't loaded; while it is, AsusSMC takes the key events first.
#
#   sudo efi/asussmc.sh off|on [EFI volume]
#
# The file stays in EFI/OC/Kexts. Takes effect at the next restart.
set -eu

[ "$(id -u)" = 0 ] || { echo "run with sudo: sudo $0 off|on" >&2; exit 1; }
case "${1:-}" in off|on) ;; *) echo "usage: sudo $0 off|on [EFI volume]" >&2; exit 2 ;; esac
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/find_efi.sh"
find_efi "${2:-}"
oc="$EFI_MOUNT/EFI/OC"
echo "OpenCore: $oc ($EFI_PART)"

tmp="$(mktemp -t config.plist)"
trap 'rm -f "$tmp"' EXIT
python3 "$here/configure.py" "asussmc-$1" "$oc/config.plist" "$tmp"
plutil -lint "$tmp" >/dev/null || { echo "the new config does not parse; nothing was changed" >&2; exit 1; }
cp "$oc/config.plist" "$oc/config.plist.before-asussmc-$1"
cp "$tmp" "$oc/config.plist"
sync
echo "done (previous config: config.plist.before-asussmc-$1). Restart."
