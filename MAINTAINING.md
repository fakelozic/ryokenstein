# Keeping it running

For whoever looks after this next, a person or an AI. Read this first, then the notes it points to. It says where things are,
how a change is made without breaking its neighbours, and what has already gone wrong once.

## The map

| Where | What | Its own notes |
| --- | --- | --- |
| `ryo-cage/src` | the compositor: windows, keys, mouse, drawing | [README](ryo-cage/README.md) |
| `ryo-cage/parts` | small programs and libraries with one job each: sound, apps, icons, wallpapers, accent colours, passwords | [README](ryo-cage/parts/README.md) |
| `ryo-cage/protocols` | the messages of our own between the panel and the compositor | the files themselves |
| `ryo-style/glow/src` | the shell: panel, dock, launcher, messages, questions, Settings, lock screen, desktop | [README](ryo-style/glow/README.md), with a table of every file |
| `ryo-style/DESIGN.md` | the rules every window follows: corners, sizes, colours, icons | |
| `HACKS.md` | each place where the standard way wasn't enough, and when it can go. **What isn't on it must not be in the code.** | |
| `LIST.md` | what is still to do, in one place: faults, wishes, open questions. The terminal keeps its own small steps in `TODO.md` of `ryos/apps/ghost-kitty` | |
| [ryos/os](https://github.com/fakelozic/ryos/tree/main/os) | the packages, the installation, the way back after a bad update, the test machine | `README.md` there |

All of it is drawn with [zui](https://github.com/fakelozic/zui). Every program is on the same commit of zui, and they move together.

## Where one thing is decided

Change it there and nowhere else. If a second place turns out to need the same number, let it ask the first.

| What | Where |
| --- | --- |
| Accent colours and colour sets | `ryo-cage/parts/accent/accent.zig`: one table; the wallpapers, the compositor, Settings and Qt's programs all read it |
| Greys, and what lies on them | `ryo-style/glow/src/look.zig` (`Pal`); the bars over windows: `ryo-cage/src/style.zig` |
| The colours our apps share, and their light | `ryo-style/look`. It was in zui until 1 January 2027 |
| Sizes of menus and of the heads of what opens | `look.zig` (`Menu`, `Head`). A place says which kind it is. A wish about one place changes its kind, never the others |
| Corners | `look.zig` (`round`, `inner`, `exponent`), `ryo-cage/src/style.zig` for windows |
| What a person can choose, and what it is without a choice | `ryo-cage/parts/choices`; what only the shell knows: `ryo-style/glow/src/prefs.zig` |
| Rows of Settings | `ryo-style/glow/src/settings/pages.zig` |
| What Search finds of Settings | The same file: `zig build test-settings -Dmeant=things` writes `glow/share/ryo-settings.things` out of its rows |
| What counts as broken, and what of it is told | `ryo-cage/parts/faults`. How long the log is kept: `os/files/etc/systemd` in RyOS |
| What an app may see and hear | the permission store every Linux desktop has (tables `devices` and `screencast`). Settings only writes it (`ryo-style/glow/src/settings/rights.zig`), WirePlumber obeys it (`ryo-cage/parts/uses/wireplumber/microphone.lua`). All cameras at once: `os/files/usr/lib/ryo/camera` in RyOS |
| Whether opened files are remembered | `recent` in `settings.zon`. Told to GTK's programs in `outside.zig`, to KDE's and ours in `qt.zig` |
| The pointer: its shapes, its two colours, how it is painted | `ryo-cage/parts/pointer`: the screen, the cursor theme and Settings take it from there |
| The small signs, and how they fit onto pixels | `ryo-style/glow/src/signs.zig` (`Fit`): all pieces of a sign are placed at once |
| Where windows go side by side (Super + W) | `ryo-cage/src/spread.zig` (`lay`) |
| The line around a window: its colour, and how wide it is | `ryo-cage/src/trim.zig` (`edge`, `lineOf`). It is always there and nothing shines through; the one in use has the cool colour, and side by side it gets wider (`spread.zig`, `thick`) |
| Magnets between windows and at the screen's edge | `ryo-cage/src/arrange.zig` (`stick`) |
| Which messages of apps there are, and what an app hears of them | `ryo-cage/parts/notify`. How and how long they show: `ryo-style/glow/src/notify.zig` |
| What was copied, what is kept of it and for how long | `ryo-cage/parts/clipboard`. The window that shows it: `ryo-style/glow/src/clip.zig` and `clip_view.zig` |
| Short words that grow | When: `ryo-cage/src/grow.zig`. Which: `settings.zon`, written by `settings/shorts.zig` |
| How a picture becomes a wallpaper or a face | `ryo-cage/parts/pictures/keep.zig`: Settings and `ryo-turn` both use it |
| What Qt's, KDE's and GTK's programs look like | `ryo-style/glow/src/qt.zig`, `outside.zig`, and `looks_portal.zig`, which tells them when it changes |
| Which keys do what | `ryo-cage/src/shortcuts.zig`. How they are said to a person: `settings/keylist.zig`, which Settings shows and `ryo-settings --shortcuts` prints for other programs such as Tips |
| 12 or 24 hours | `twelve` in `settings.zon`. Told to every other program as GNOME’s `clock-format`, in `looks_portal.zig` and `outside.zig` |
| What a question for the password says | `ryo-style/glow/src/polkit_words.zig` |
| Dragging in the panel, the dock and the launcher | `App.held` in `app.zig` and `hold.zig`: one hand carries apps, folders and the icons of background apps alike |

## Numbers

Sizes, distances and words are whole numbers, and even ones where something has to stand in the middle of something else.
Words are 12, 13, 14, 15, 18, 20 or 24 high. Nothing is drawn at 95 % to make it fit: choose the next whole size. Decimals
are for motion, colours, letter spacing and the drawings of signs.

## Making a change

[How we work](AGENTS.md#how-we-work) comes first. Here, step by step:

1. Find where it is decided (above), and read the notes at the top of that file. They say why it is as it is.
2. Say to yourself what else uses it: `grep` for the name.
3. If something is wrong, find out why it happens before changing anything. A change that only hides it goes on `HACKS.md` or not in.
4. Give it a test whose name is a sentence saying what must hold. If it was a fault, the test fails without the change.
5. Run the tests of what you changed, and look at pictures of it in light and dark.
6. If it was meant to look different: `zig build test -Dmeant=NAME`, with the names the test told you.
7. Update the notes that say otherwise now. Comments say why, in plain sentences; the code says what.

```sh
cd ryo-style/glow
zig build test                                  # the shell: a script uses every window
zig build shots -- FOLDER bell power            # pictures of these scenes (all without names)
zig build settings-shots -- FOLDER              # every page of Settings
zig build lock-shots -- FOLDER                  # the lock screen
cd ../../ryo-cage
zig build test                                  # the compositor, drawn by the processor
zig build test -Dcard=/dev/dri/renderD128       # and by the real graphics card
cd parts && zig build test                      # the parts
```

The compositor can break in ways no test sees. Try such a change in the virtual machine (ryos/os) before it goes anywhere.

## The protocol between panel and compositor

`ryo-cage/protocols/ryo-desk-v1.xml` has a version. A new request or a new meaning gets the next number, on both sides
(`main.zig` of glow binds 1 to the newest, `ryo-cage/src/client.zig` offers the newest), and the panel asks for the number before
it uses it. After an update an old panel can meet a new compositor until the person logs in again.

## What went wrong once

- **Files are written before anyone is told about them.** Qt reads its colours the moment the portal says they changed.
- **A setting that exists twice drifts apart.** The strength of the shadows was in the design file and as a default in the code.
- **The dock counts as if it were always at the lower edge** and is turned at the very end (`Turn` in `dock.zig`). Don't write
  "left" and "right" cases into its sums.
- **A surface with see-through corners lets what lies behind show there.** `ryo-cage/src/card.zig` fills the gap between an app's own
  round corner and ours. A new way of drawing windows has to do that too.
- **Shadows and corner fills must have an edge.** What has none makes the whole screen be drawn again.
- **Never try passwords with PAM on a computer somebody uses.** Three wrong ones lock the account for ten minutes. Use the virtual machine.
- **Never call programs with only an app id and hope.** Names of windows, desktop files and icons differ; `parts/apps` knows how.
- **Tests that start programs give them folders and a message bus of their own.** Otherwise they change the settings of whoever runs them.

## Decided, with the reason

- No wlroots, no toolkit of others for what is seen: we want to be able to mend all of it ourselves.
- Standards first: other programs only see what every Linux desktop has. Our own protocols are between our own programs.
- Windows are grey, colour means "look here". Tinted windows were tried and tired the eyes.
- Zig; C where a library is C; shell for starting things; Python only for tests.
- Proven programs do the work in the background (NetworkManager, PipeWire, greetd, Snapper), ours are what one sees.
