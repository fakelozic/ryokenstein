#!/bin/bash
# try.sh: our two scripts in a real PipeWire and WirePlumber, in a closed box with a made-up microphone. Nothing of this computer's
# sound is touched. It needs bwrap, pipewire, wireplumber, pipewire-pulse, parec and pw-record.
# Run with --broken: the same with two scripts that can't be read. Then everybody hears, and there is sound.
set -eu
cd "$(dirname "$0")"
if [ "${1-}" != inside ]; then
  box=$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/ryo-try-XXXXXX")
  trap 'rm -rf "$box"' EXIT
  mkdir -p "$box"/{conf/pipewire/pipewire.conf.d,conf/wireplumber/wireplumber.conf.d,data/wireplumber/scripts/ryo,data/wireplumber/scripts/lib,out}
  cp 60-ryo-privacy.conf "$box/conf/wireplumber/wireplumber.conf.d/"
  cp ryo-app.lua "$box/data/wireplumber/scripts/lib/"
  cp microphone.lua uses.lua "$box/data/wireplumber/scripts/ryo/"
  [ "${1-}" != --broken ] || for f in microphone uses; do echo 'this is ( nonsense' >"$box/data/wireplumber/scripts/ryo/$f.lua"; done
  cat >"$box/conf/pipewire/pipewire.conf.d/made-up.conf" <<'C'
context.objects = [
  { factory = adapter args = { factory.name = support.null-audio-sink node.name = "mic" node.description = "Made up" media.class = "Audio/Source/Virtual" audio.position = [ MONO ] object.linger = true } }
  { factory = adapter args = { factory.name = support.null-audio-sink node.name = "out" media.class = "Audio/Sink" audio.position = [ FL FR ] object.linger = true } }
]
C
  timeout 90 bwrap --unshare-all --die-with-parent --ro-bind / / --dev /dev --proc /proc --tmpfs /run --tmpfs /tmp --tmpfs /home --tmpfs /mnt \
    --bind "$box" /mnt/box --ro-bind "$PWD" /mnt/here --dir /run/me --dir /home/me --clearenv --setenv HOME /home/me --setenv PATH /usr/bin --setenv XDG_RUNTIME_DIR /run/me \
    --setenv XDG_CONFIG_HOME /mnt/box/conf --setenv XDG_DATA_HOME /home/me/data --setenv XDG_DATA_DIRS /mnt/box/data:/usr/share dbus-run-session -- bash /mnt/here/try.sh inside "${1-}" 2>"$box/out/errors" || { cat "$box/out/errors" >&2; exit 1; }
  exit
fi

broken=$2 bad=0
cd /mnt/box/out
trap 'kill $(jobs -p) 2>/dev/null' EXIT
/usr/libexec/xdg-permission-store 2>/dev/null || /usr/lib/xdg-permission-store & sleep .5
pipewire & sleep .7; wireplumber & sleep 1.5; pipewire-pulse & sleep 1
uses=$HOME/.local/state/wireplumber/ryo-uses
is() { if [ "$2" = "$3" ]; then echo "right  $1"; else echo "WRONG  $1: $3, not $2"; bad=1; fi; }
# Whether a recording grows.
hears() { local a b; a=$(stat -c %s "$1"); sleep 1.2; b=$(stat -c %s "$1"); [ "$b" -gt "$a" ] && echo yes || echo no; }
may() { gdbus call --session --dest org.freedesktop.impl.portal.PermissionStore --object-path /org/freedesktop/impl/portal/PermissionStore --method org.freedesktop.impl.portal.PermissionStore.SetPermission devices true microphone "$1" "['$2']" >/dev/null; sleep .5; }
used() { sleep 1.6; grep = "$uses" 2>/dev/null | sed -E 's/[0-9]{9,}/N/' | sort | tr '\n' ' '; }

parec -d mic one.raw & one=$!; sleep 1.5
pw-record --target mic two.wav & two=$!; sleep 1.5
is "both hear" "yes yes" "$(hears one.raw) $(hears two.wav)"
if [ "$broken" = --broken ]; then
  may pacat no
  is "with broken scripts there is sound, and everybody hears" "yes yes" "$(hears one.raw) $(hears two.wav)"
  exit $bad
fi
is "both are in the list" "microphone/pacat=now N microphone/pw-cat=now N " "$(used)"
may pacat no
is "one may not any more, in the middle of it" "no yes" "$(hears one.raw) $(hears two.wav)"
is "and is done" "microphone/pacat=N microphone/pw-cat=now N " "$(used)"
may pacat yes
is "it may again" "yes yes" "$(hears one.raw) $(hears two.wav)"
may '*' no
is "nobody may" "no no" "$(hears one.raw) $(hears two.wav)"
parec -d mic late.raw & late=$!; sleep 1
is "nor one that comes later" no "$(hears late.raw)"
kill $late
may '*' yes
is "everybody may again" "yes yes" "$(hears one.raw) $(hears two.wav)"
kill $one $two
is "both are done" "microphone/pacat=N microphone/pw-cat=N " "$(used)"
parec -d out.monitor loud.raw & loud=$!
is "what is played is no microphone" "microphone/pacat=N microphone/pw-cat=N " "$(used)"
kill $loud
exit $bad
