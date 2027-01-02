#!/bin/sh
# Builds the window program, the parts, the panel, Settings, the lock screen and the desktop, and puts them where try.sh takes them from.
# They are given away as they lie there (RyOS's os/pack.sh), so they are not only for this one: Zig alone builds
# for the processor it runs on, and then a program ends at once on another ("illegal instruction").
#   CPU=x86_64_v2 ready.sh      for any PC since about 2009, and a virtual machine that hides what its processor can do.
# Without a word for PCs since 2013 to 2015 (x86-64-v3): they draw up to a third faster with it.
set -eu
# The names of the functions stay in (a tenth of a program's size, and never in memory): with them the system's log says
# where one of ours broke (parts/faults). Everything else for a debugger goes.
how="-Doptimize=safe -Dstrip=false -Dcpu=${CPU:-x86_64_v3}"
cd "$(dirname "$0")/.."
glow=../ryo-style/glow
zig build $how
(cd parts && zig build $how)
(cd "$glow" && zig build $how)
mkdir -p out/real/parts
# In a new file each: one that runs can't be written over.
for f in zig-out/bin/ryo-cage "$glow/zig-out/bin/ryo-panel" "$glow/zig-out/bin/ryo-settings" "$glow/zig-out/bin/ryo-lock" "$glow/zig-out/bin/ryo-board" "$glow"/share/ryo-settings.*; do
  cp --remove-destination "$f" out/real/
done
# ryo-start and the parts it starts lie side by side. ryo-ask, ryo-part and ryo-faults are for people, ryo-password, ryo-passwd, ryo-site and ryo-greet for the lock screen, Settings and the login screen, ryo-cast and ryo-turn for the panel, ryo-card for udev.
rm -f out/real/parts/ryo-*
cp parts/zig-out/bin/ryo-* out/real/parts/
strip --strip-debug out/real/ryo-cage out/real/ryo-panel out/real/ryo-settings out/real/ryo-lock out/real/ryo-board out/real/parts/ryo-*
mv out/real/parts/ryo-ask out/real/parts/ryo-part out/real/parts/ryo-password out/real/parts/ryo-passwd out/real/parts/ryo-site out/real/parts/ryo-greet out/real/parts/ryo-cast out/real/parts/ryo-turn out/real/parts/ryo-card out/real/parts/ryo-faults out/real/
rm -rf out/real/icons
install -Dm644 "$glow/share/ryo-settings.svg" out/real/icons/hicolor/scalable/apps/ryo-settings.svg
# Flick, our pointer, for apps that draw it themselves.
zig build flick -- out/real/icons
# The photos among the wallpapers. They aren't in the repository: whether they may be given away is still open.
rm -rf out/real/share
mkdir -p out/real/share/ryo
[ ! -d ../ryo-style/share ] || cp -r ../ryo-style/share/. out/real/share/
ls -l out/real/ryo-* out/real/parts
