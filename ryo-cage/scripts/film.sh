#!/bin/bash
# Tries films for real: the window program with the graphics card, ryo-cast, a PipeWire of its own, and GStreamer as the
# app that shows the screen in a call. Away from the desktop (scripts/sandbox.sh), nothing is heard or seen. ~35 s.
# First: zig build install spin film -Doptimize=safe && (cd parts && zig build cast -Doptimize=safe)
# Usage: scripts/film.sh [OUT_DIR]
set -u
cd "$(dirname "$0")/.."
out=${1:-out/film}
rm -rf "$out" && mkdir -p "$out/screen" "$out/window" "$out/quick"
cc -O1 -Wall -Wextra -Wno-missing-field-initializers -o "$out/quick/quick" scripts/quick.c $(pkg-config --cflags --libs libpipewire-0.3 egl) || exit 1

both() {
  cp zig-out/bin/{film,spin} parts/zig-out/bin/ryo-cast "$1/"
  cat > "$1/pw.sh" <<'E'
pipewire > /out/pipewire.txt 2>&1 & echo $! > /out/pipewire.pid
sleep 0.5; wireplumber -p policy > /out/wireplumber.txt 2>&1 & wait
E
  { cat <<'E'
exec > /out/watch.txt 2>&1
src="pipewiresrc target-object=$1"
card="! video/x-raw(memory:DMABuf) ! glupload ! glcolorconvert ! gldownload ! videoconvert"
gst() { local s=$1; shift; timeout "$s" gst-launch-1.0 "$@"; }
# When each picture was seen, in whole milliseconds.
times() { grep 'chain ' | sed 's/.*pts: 0:00:\([0-9]*\)\.\([0-9]\{3\}\).*/\1\2/' | sed 's/^0*\(.\)/\1/'; }
size() { grep 'src: caps' | sed 's/.*width=(int)\([0-9]*\), height=(int)\([0-9]*\).*/\1x\2/' | uniq | tr '\n' ' '; }
cost() { local i; i=$(pgrep ryo-cast); echo "$(awk '/VmRSS/{print $2}' /proc/$i/status) kB, $(ls /proc/$i/fd | wc -l) files"; }
E
  cat; } > "$1/watch.sh"
}

both "$out/screen" <<'E'
echo "steady: $(gst 6 -v $src num-buffers=90 ! videoconvert ! fakesink sync=false silent=false | times | awk 'NR>1{d=$1-l; if(d>most)most=d} {l=$1} NR==1{f=$1} END{print NR, "pictures in", l-f, "ms, most", most}')"
gst 5 -q $src num-buffers=3 ! videoconvert ! pngenc ! multifilesink location=/out/film.png
kill $(cat /out/pipewire.pid)
E
both "$out/window" <<'E'
echo "slow: $(gst 6 -v $src num-buffers=20 ! video/x-raw,max-framerate=10/1 ! fakesink sync=false silent=false | times | awk 'NR==1{f=$1} {l=$1} END{print NR, "pictures in", l-f, "ms"}')"
gst 4 -q $src num-buffers=3 $card ! pngenc ! multifilesink location=/out/film.png
echo "before: $(cost)"
for i in 1 2 3 4 5 6 7 8; do [ $((i % 2)) = 0 ] && how=$card || how="! videoconvert"; gst 4 -q $src num-buffers=4 $how ! fakesink sync=false || echo "bad: watcher $i"; done
echo "after: $(cost)"
echo "sizes: $(gst 6 -v $src ! videoconvert ! fakesink | size)"
E
both "$out/quick" <<'E'
/out/quick "$1" 3
/out/quick "$1" 3
E
# The mouse goes over a screen that stands still.
cat > "$out/quick/hands.txt" <<'E'
5 move 300 300
8.5 move 900 400
9 move 910 420
10 move 700 1000
E
cat > "$out/window/hands.txt" <<'E'
10.5 move 960 390
10.6 twice left
11.7 move 800 14
11.9 twice left
17 down alt
17.1 tap f4
17.2 up alt
E

one() { # FILM SECONDS OPTIONS…
  local d=$out/$1 title=$1 s=$2 app=/out/spin
  [ "$1" = window ] && title=Spin
  [ "$1" = quick ] && title=screen app="sleep 60"
  shift 2
  CARD=1 SET="FILM=$title POINTER=${POINTER:---pointer}" timeout 60 scripts/sandbox.sh "$d" --size 1920x1080 --hz 60 --after "$s" --draw card "$@" --panel /out/film -- bash /out/pw.sh -- $app > "$d/log.txt" 2>&1
}
one screen 10 & one window 19 --hands /out/hands.txt
wait
POINTER=--pointer-apart one quick 11 --hands /out/hands.txt
wait

bad=0
check() { # WHAT FILE PATTERN
  if grep -Eq "$3" "$2"; then echo "good  $1: $(grep -Em1 "$3" "$2")"; else echo "BAD   $1"; bad=1; fi
}
check "every picture comes" "$out/screen/watch.txt" 'steady: 90 pictures in 14[6789][0-9] ms, most 1[678]$'
check "PipeWire ends" "$out/screen/log.txt" 'over why=pipewire'
check "ten a second" "$out/window/watch.txt" 'slow: 20 pictures in 19[0-9][0-9] ms'
check "sizes" "$out/window/watch.txt" 'sizes: 600x334 1920x1080 600x334'
check "a quick one, and the pointer by itself" "$out/quick/watch.txt" 'quick: some pictures, some of the pointer alone, at 910 420, clicks at [1-9][0-9]* [1-9][0-9]*, [0-9]+x[0-9]+, to be seen'
grep -h "error" "$out"/*/pipewire.txt && { echo "BAD   PipeWire complains"; bad=1; }
check "the window closes" "$out/window/log.txt" 'over why=gone'
for d in screen window; do [ -s "$out/$d/film.png" ] && echo "good  $out/$d/film.png" || { echo "BAD   no picture of the $d"; bad=1; }; done
grep bad: "$out"/*/watch.txt && bad=1
files() { sed -n "s/^$1: .* \([0-9]*\) files/\1/p" "$out/window/watch.txt"; }
[ -n "$(files after)" ] && [ "$(files after)" -le "$(files before)" ] && echo "good  nothing is left open: $(grep after: "$out/window/watch.txt")" || { echo "BAD   files stay open"; bad=1; }
exit $bad
