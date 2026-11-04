#!/bin/sh
# Stage a built kext as root:wheel and load it into the running kernel.
#
#   sudo tools/load.sh          MHelper.kext
#   sudo tools/load.sh probe    MHelperProbe.kext
#
# Only a person runs this: a bad load can panic the machine. Nothing is
# installed; the staged copy lives under /private/var/tmp and is gone after
# a reboot.
set -eu

[ "$(id -u)" = 0 ] || { echo "run with sudo: sudo tools/load.sh" >&2; exit 1; }

if [ "${1:-}" = probe ]; then
    name=MHelperProbe; id=org.franciumos.mhelper.probe; tag=AsusWMIProbe
else
    name=MHelper; id=org.franciumos.mhelper.driver; tag=AsusWMIControl
fi
here="$(cd "$(dirname "$0")" && pwd)"
# The kext: a build, or in a release beside Extras/ (the probe is inside it)
src=
for d in "$here/../build/out" "$here/.." "$here"; do
    if [ -f "$d/$name.kext/Contents/MacOS/$name" ]; then
        src="$(cd "$d" && pwd)/$name.kext"
        break
    fi
done
stage=/private/var/tmp/MHelper.stage
[ -n "$src" ] || { echo "$name.kext not found next to $here; in a checkout run: make" >&2; exit 1; }

if kmutil showloaded 2>/dev/null | grep -q "$id"; then
    echo "$id is already loaded; run sudo tools/unload.sh first" >&2
    exit 1
fi

rm -rf "$stage"
mkdir -p "$stage"
cp -R "$src" "$stage/"
chown -R root:wheel "$stage"
chmod -R go-w "$stage"
sync

echo "loading $stage/$name.kext"
kmutil load -p "$stage/$name.kext"
sleep 3
echo "--- kernel log"
/usr/bin/log show --last 1m --style compact --predicate "eventMessage CONTAINS \"$tag\"" | tail -60
if [ "$name" = MHelperProbe ]; then
    echo "--- registry"
    ioreg -r -c AsusWMIProbe -k AsusWMI -w0 | grep -A60 '"AsusWMI"' | tr ',' '\n'
else
    echo "--- status"
    for m in "$here/../build/out/mhelper" "$here/mhelper" "$here/../mhelper"; do
        [ -x "$m" ] && { "$m" || true; break; }
    done
fi
