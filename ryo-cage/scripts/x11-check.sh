#!/bin/bash
# Older apps in ryo-cage, with a real Xwayland and real GTK apps, unseen: windows, menus, keys, copy and
# paste, dragging, an app that hangs, an Xwayland that crashes. In the sandbox, so nothing of the desktop is touched. About 50 seconds.
# Usage: scripts/x11-check.sh [OUT_DIR]       RYO_CAGE=/path/to/ryo-cage: another one than zig-out's
# Pictures and logs are in OUT_DIR (out/x11), one folder for each part. GTK 3 for Python is needed,
# and Qt 6 for Python, or dragging is tried with GTK only.
cd "$(dirname "$0")/.." || exit 1
out=${1:-out/x11}
bad=0
rm -rf "$out/windows" "$out/copy" "$out/life" "$out/drag" "$out/drag-qt"
mkdir -p "$out/windows" "$out/copy" "$out/life" "$out/drag" "$out/drag-qt"

# ── the app: says all that happens to it ─────────────────────────────────────────────────────────
cat >"$out/app.py" <<'END'
import hashlib, os, signal, sys, time
import gi
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk, Gdk, GdkPixbuf
me = sys.argv[1]
def say(*a): print(me, *a, flush=True)
w = Gtk.Window(title=me); w.set_default_size(500, 360)
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL); w.add(box)
bar = Gtk.MenuBar(); file = Gtk.MenuItem(label='File'); menu = Gtk.Menu(); file.set_submenu(menu); bar.append(file)
for name in ('Open', 'Save'):
    i = Gtk.MenuItem(label=name); i.connect('activate', lambda i: say('chose', i.get_label())); menu.append(i)
menu.connect('show', lambda *_: say('menu open')); menu.connect('hide', lambda *_: say('menu closed'))
box.pack_start(bar, False, False, 0)
entry = Gtk.Entry(); entry.connect('changed', lambda e: say('text', e.get_text())); box.pack_start(entry, False, False, 0)
box.pack_start(Gtk.Label(label=me), True, True, 0)
clip = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
much = ''.join('%s %d ü हि\n' % (me, i) for i in range(300000))
digest = lambda t: t and '%d %s' % (len(t), hashlib.md5(t.encode()).hexdigest())
full = False
def key(_, e):
    global full
    k = Gdk.keyval_name(e.keyval)
    if k == 'F11':
        full = not full
        w.fullscreen() if full else w.unfullscreen()
    if k == 'F1': clip.set_text(much, -1); say('copied', digest(much))
    if k == 'F2': clip.request_text(lambda c, t: say('pasted', digest(t)))
    if k == 'F3': b = GdkPixbuf.Pixbuf.new(0, False, 8, 900, 700); b.fill(0x3366ccff); clip.set_image(b); say('copied a picture')
    if k == 'F5': clip.request_image(lambda c, b: say('picture', b and (b.get_width(), b.get_height(), b.get_pixels()[:3].hex())))
    if k == 'F6': say('hangs', os.getpid()); os.kill(os.getpid(), signal.SIGSTOP)
def close(*_):
    say('asked to close')
    d = Gtk.MessageDialog(transient_for=w, modal=True, buttons=Gtk.ButtonsType.OK_CANCEL, text='Really?')
    d.connect('configure-event', lambda _, e: say('question', e.x, e.y, e.width, e.height) and False)
    d.set_default_response(Gtk.ResponseType.OK)
    if d.run() == Gtk.ResponseType.OK: say('ends'); Gtk.main_quit()
    d.destroy()
    return True
w.connect('key-press-event', key); w.connect('delete-event', close)
w.connect('configure-event', lambda _, e: say('is', e.x, e.y, e.width, e.height) and False)
w.connect('focus-in-event', lambda *_: say('has the keys') and False); w.connect('focus-out-event', lambda *_: say('lost the keys') and False)
w.show_all(); Gtk.main()
END
for part in windows copy life; do cp "$out/app.py" "$out/$part/"; done

# ── what is dragged: the left half of a window gives, the right half takes ──────────────────────────
cat >"$out/drag/app.py" <<'END'
import sys
import gi
gi.require_version('Gtk', '3.0')
from gi.repository import Gtk, Gdk, GLib
me = sys.argv[1]
def say(*a): print(me, *a, flush=True)
GLib.set_prgname(me); Gdk.set_program_class(me)
kinds = [Gtk.TargetEntry.new('text/uri-list', 0, 1), Gtk.TargetEntry.new('UTF8_STRING', 0, 2), Gtk.TargetEntry.new('text/plain;charset=utf-8', 0, 2)]
both = Gdk.DragAction.COPY | Gdk.DragAction.MOVE
w = Gtk.Window(title=me); w.set_default_size(300, 200)
box = Gtk.Box(homogeneous=True); w.add(box)
give = Gtk.EventBox(); give.add(Gtk.Label(label='give')); take = Gtk.EventBox(); take.add(Gtk.Label(label='take'))
box.pack_start(give, True, True, 0); box.pack_start(take, True, True, 0)
give.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, kinds, both)
give.connect('drag-data-get', lambda _, c, d, i, t: d.set_uris(['file:///home/' + me]) if i == 1 else d.set_text('words of ' + me, -1))
give.connect('drag-data-delete', lambda *_: say('deletes it'))
give.connect('drag-failed', lambda *_: say('nobody took it') and False)
give.connect('drag-end', lambda _, c: say('gave', c.get_selected_action().value_nicks))
take.drag_dest_set(Gtk.DestDefaults.ALL, kinds, both)
take.connect('drag-data-received', lambda _, c, x, y, d, i, t: say('got', d.get_uris() or d.get_text()))
w.show_all(); Gtk.main()
END
cat >"$out/drag-qt/app.py" <<'END'
import sys
from PyQt6.QtWidgets import QApplication, QWidget
from PyQt6.QtCore import QMimeData, QUrl, Qt
from PyQt6.QtGui import QDrag
me = sys.argv[1]
def say(*a): print(me, *a, flush=True)
class W(QWidget):
    def __init__(s):
        super().__init__(); s.setAcceptDrops(True); s.resize(300, 200); s.setWindowTitle(me)
    def mousePressEvent(s, e): s.from_ = e.position()
    def mouseMoveEvent(s, e):
        if s.from_.x() > 150 or (e.position() - s.from_).manhattanLength() < 10: return
        d = QDrag(s); m = QMimeData(); m.setUrls([QUrl('file:///home/' + me)]); d.setMimeData(m); s.from_ = e.position() * 1000
        did = d.exec(Qt.DropAction.CopyAction | Qt.DropAction.MoveAction, Qt.DropAction.CopyAction)
        say('nobody took it') if did == Qt.DropAction.IgnoreAction else say('gave', did.name)
    def dragEnterEvent(s, e): e.acceptProposedAction()
    def dragMoveEvent(s, e): e.acceptProposedAction() if e.position().x() > 150 else e.ignore()
    def dropEvent(s, e): say('got', [u.toString() for u in e.mimeData().urls()]); e.acceptProposedAction()
a = QApplication([me]); a.setDesktopFileName(me); w = W(); w.show(); a.exec()
END
# X11 at the left, the other at the right: a window opens where it was last.
cat >"$out/drag/hands" <<'END'
3.0 move 170 330
3.1 press left
3.2 glide 860 330 0.6
4.0 picture /out/over.png
4.1 release left
5.0 move 760 330
5.1 press left
5.2 glide 320 330 0.6
6.0 picture /out/back.png
6.1 release left
7.0 move 170 330
7.1 press left
7.2 down shift
7.3 glide 860 330 0.6
8.1 release left
8.3 up shift
9.0 move 760 330
9.1 press left
9.2 down shift
9.3 glide 320 330 0.6
10.1 release left
10.3 up shift
11.0 move 170 330
11.1 press left
11.2 glide 600 700 0.5
11.9 release left
12.6 move 170 330
12.7 press left
12.8 glide 860 330 0.3
13.2 glide 320 330 0.3
13.8 release left
END
cat >"$out/drag/run.sh" <<'END'
mkdir -p ~/.local/state/ryo
echo '.{ .{ .app = "old", .x = 100, .y = 200, .w = 300, .h = 236 }, .{ .app = "new", .x = 700, .y = 200, .w = 300, .h = 236 } }' > ~/.local/state/ryo/places.zon
GDK_BACKEND=wayland QT_QPA_PLATFORM=wayland timeout 15 python3 /out/app.py new &
GDK_BACKEND=x11 QT_QPA_PLATFORM=xcb timeout 15 python3 /out/app.py old & wait
END
cp "$out/drag/hands" "$out/drag/run.sh" "$out/drag-qt"

run() { # name, then the script it runs inside
  CARD=1 timeout 60 scripts/sandbox.sh "$out/$1" --size 1280x800 --draw card --hands /out/hands -- /bin/bash /out/run.sh >"$out/$1/log" 2>&1
}

# The window is 500 by 360, below a title bar of 36: from 390, 202.
cat >"$out/windows/hands" <<'END'
2.0 move 640 282
2.1 click left
2.2 tap a
2.4 move 410 250
2.5 click left
2.8 picture /out/menu.png
2.9 move 100 700
3.0 click left
3.3 move 600 220
3.4 twice left
4.0 picture /out/maximised.png
4.1 move 600 17
4.2 twice left
4.8 tap 87             # F11
5.4 picture /out/full.png
5.5 tap 87
6.1 down meta
6.1 down shift
6.1 tap 3              # the 2: to the second workspace
6.2 up shift
6.4 picture /out/gone.png
6.5 tap 3
6.6 up meta
6.8 move 640 282
6.9 click left
7.0 tap b
7.2 move 890 400
7.3 down left
7.3 glide 1090 400 0.5
7.9 up left
8.2 picture /out/wider.png
8.3 move 1072 220
8.4 click left
9.0 picture /out/question.png
9.1 tap enter
END
sed -i 's/ down left$/ press left/; s/ up left$/ release left/' "$out/windows/hands"
echo 'GDK_BACKEND=x11 timeout 14 python3 /out/app.py A' >"$out/windows/run.sh"

# Two windows, one of each kind; Alt+Tab goes from one to the other.
{
  t=3
  for keys in "59 60" "61 63"; do
    set -- $keys
    for _ in 1 2; do
      echo "$t.0 tap $1"
      echo "$t.3 down alt"
      echo "$t.35 tap tab"
      echo "$t.4 up alt"
      echo "$t.7 tap $2"
      t=$((t + 2))
    done
  done
} >"$out/copy/hands"
cat >"$out/copy/run.sh" <<'END'
GDK_BACKEND=wayland timeout 13 python3 /out/app.py wayland &
sleep 1; GDK_BACKEND=x11 timeout 12 python3 /out/app.py x11 & wait
END

cat >"$out/life/hands" <<'END'
2.6 tap 64             # F6: it hangs
3.0 down meta
3.0 down ctrl
3.0 tap esc
3.1 up ctrl
3.1 up meta
3.2 move 640 400
3.3 click left
END
cat >"$out/life/run.sh" <<'END'
alive() { for p in /proc/[0-9]*; do tr '\0' ' ' <$p/cmdline 2>/dev/null | grep -q '^[^ ]*Xwayland' && echo ${p#/proc/}; done; }
[ -z "$(alive)" ] && echo "nothing runs before"
export GDK_BACKEND=x11
timeout 9 python3 /out/app.py first & sleep 1
python3 /out/app.py second & second=$!
sleep 3.2
kill -0 $second 2>/dev/null || echo "the second has ended"
kill -0 %1 2>/dev/null && echo "the first lives"
kill -SEGV $(alive); sleep 1.5
timeout 2 python3 /out/app.py third
[ -n "$(alive)" ] && echo "it is back"
END

run windows & run copy & wait
run life
run drag
qt=
python3 -c 'import PyQt6.QtWidgets' 2>/dev/null && qt=drag-qt && run drag-qt

# ── what must have happened ──────────────────────────────────────────────────────────────────────
want() { # part, what, pattern
  if grep -qE -- "$3" "$out/$1/log"; then echo "ok    $2"; else echo "WRONG $2"; bad=1; fi
}
never() { if [ ! -s "$out/$1/log" ] || grep -qE -- "$3" "$out/$1/log"; then echo "WRONG $2"; bad=1; else echo "ok    $2"; fi; }
same() { # part, what, two patterns whose rest must be the same
  a=$(grep -m1 "$3" "$out/$1/log" | sed "s/$3//"); b=$(grep -m1 "$4" "$out/$1/log" | sed "s/$4//")
  if [ -n "$a" ] && [ "$a" = "$b" ]; then echo "ok    $2"; else echo "WRONG $2"; bad=1; fi
}
want windows "in the middle, and it knows" '^A is 390 238 500 360'
want windows "keys" '^A text a$'
want windows "a menu opens" '^A menu open'
want windows "and closes with a click on the desktop" '^A menu closed'
never windows "without choosing anything" '^A chose'
want windows "maximised" '^A is 0 36 1280 764'
want windows "full screen" '^A is 0 0 1280 800'
want windows "keys on another workspace" '^A text ab$'
want windows "pulled wider, the left side stays" '^A is 390 238 700 360'
never windows "and never anywhere else" '^A is (39[1-9]|38.) '
want windows "its button asks it to close" '^A asked to close'
want windows "its question is above it" '^A question [456]'
want windows "and it ends" '^A ends'
same copy "much text from X11 to Wayland" '^x11 copied' '^wayland pasted'
same copy "much text from Wayland to X11" '^wayland copied' '^x11 pasted'
want copy "a picture from X11 to Wayland" "^wayland picture \(900, 700, '3366cc'\)"
want copy "a picture from Wayland to X11" "^x11 picture \(900, 700, '3366cc'\)"
want life "no Xwayland before an app needs it" 'nothing runs before'
want life "one that hangs can be ended" 'the second has ended'
want life "the others live on" 'the first lives'
want life "after a crash the next app starts it again" '^third is'
want life "and it says so" '^ryo-cage: X11 apps: it crashed'
times() { # part, what, pattern, how often
  n=$(grep -cE -- "$3" "$out/$1/log"); if [ "$n" = "$4" ]; then echo "ok    $2"; else echo "WRONG $2 ($n times)"; bad=1; fi
}
for part in drag $qt; do
  times $part "dragged from X11 to Wayland, copied and moved ($part)" "^new got .*file:///home/old" 2
  times $part "dragged from Wayland to X11, copied and moved ($part)" "^old got .*file:///home/new" 2
  times $part "an X11 app drags to itself, by way of another ($part)" "^old got .*file:///home/old" 1
  times $part "and hears what was done ($part)" "^old gave .*([Cc]opy|[Mm]ove)" 3
  times $part "the other one too ($part)" "^new gave .*([Cc]opy|[Mm]ove)" 2
  # Only the X11 one says it: GTK 3 as a Wayland app never does once another app took what it gave, in GNOME and KDE neither.
  [ $part = drag ] && times $part "what the X11 app gave away it removes, once ($part)" "^old deletes it" 1
  times $part "beside the windows nobody takes it ($part)" "^old nobody took it" 1
done
for part in windows copy drag $qt; do never $part "nothing went wrong ($part)" 'panic|WARNING \*\*|^ryo-cage: X11|Traceback'; done
never life "nothing else went wrong" 'panic|WARNING \*\*|out of memory'
exit $bad
