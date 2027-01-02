# Glow, the first ryo-style

A ryo-style is a complete design for RyOS: the panel, what opens from it, and its colours. ryo-cage does the windows and says what
happens; a ryo-style shows it. This one is called Glow. `ryo-panel`, `ryo-settings`, `ryo-lock` and `ryo-board` are its programs, made with zui.

    zig build -Doptimize=safe       # zig-out/bin/ryo-panel, for `ryo-cage --panel`, zig-out/bin/ryo-settings [page], and
                                    # zig-out/bin/ryo-lock, for `ryo-cage --lock`, and zig-out/bin/ryo-board
    zig build test                  # every window of it is used by a script and compared with what it must do
    zig build test-settings         # only Settings; test-lock: only the lock screen, test-board: only the desktop
    zig build test -Dmeant=gear     # that sign was meant to look different (see below)
    zig build settings-shots -- DIR # a picture of every page of Settings, in four looks

**Nothing looks different unnoticed.** How each named part of every scene looks, and where it is, is kept in `looks/`. If one
changes, the tests fail and say which it is and where it is seen. Name what was meant, and only that. A part that several
places share has kinds (`look.Menu`, `look.Head`): a wish about one place changes its kind, never the others.

| File | What it does |
| --- | --- |
| `main.zig`, `app.zig`, `view.zig`, `sheet.zig` | the loop, what is open, which surfaces there are and what each shows |
| `look.zig`, `kit.zig`, `field.zig`, `signs.zig` | the colours and sizes; buttons, sliders and lists; the field to type in; the small signs |
| `bar.zig`, `launcher.zig`, `menu.zig`, `hold.zig`, `hands.zig` | the panel; the apps; right-click menus; dragging; the mouse |
| `links.zig`, `trail.zig` | files and folders kept on the panel or in the dock; following one that gets another name or goes to another folder on the same drive |
| `power.zig` | the button at the left of the bar: lock, sleep, restart, shut down, log out |
| `question.zig`, `end.zig` | every question, also those of Settings; restart, shut down and log out |
| `memory.zig` | memory, processor and graphics card; the numbers come from `ryo-cage/parts/load` |
| `clock.zig` | the clock and the calendar |
| `sound.zig` | sound and microphone; asks the part [`sound`](../../ryo-cage/parts/README.md) |
| `energy.zig` | the power mode, and the switch that keeps the screen on; the sign for both on the panel |
| `timer.zig` | a timer of the Clock app in the bar: what is left, and Pause, a minute more and Stop. It hears from the app's folder that something changed, asks `noon --next`, and says `noon --timer WORD` |
| `agenda.zig` | what is due, under the calendar: reminders that were missed or are for today, and the entries of today. [`ryo-agenda`](https://github.com/fakelozic/ryos) knows them and does what is pressed here; without it nothing of this is there |
| `folder.zig` | hears that something changed in a folder of another program of ours, and in the folders in it |
| `chimes.zig` | when the desktop makes a sound: a new message, the volume after a change, the start of the computer; the part [`chime`](../../ryo-cage/parts/README.md) plays it |
| `tray.zig` | apps in the background, on the panel or behind its arrow, and their menus; asks the part [`tray`](../../ryo-cage/parts/README.md) |
| `plugged.zig` | the message when a stick, a phone or a camera comes or goes; the kernel tells it |
| `internet.zig`, `job.zig` (and `ryo-cage/parts/net`) | the connection, its speed, DNS and Wi-Fi (through NetworkManager's `nmcli`); running other programs |
| `admin.zig`, `scopes.zig` | opening an app with sudo; one group per app for systemd |
| `clip.zig`, `clip_view.zig` | the window of the clipboard history: what it asks the part [`clipboard`](../../ryo-cage/parts/clipboard) and what it was told, only while it is open; drawing it |
| `notify.zig`, `notify_view.zig` | messages from apps: which show at the edge of the screen and for how long, and the list behind the bell; drawing them |
| `mail.zig` | the line to the part [`notify`](../../ryo-cage/parts/README.md), which keeps the messages and talks with the apps |
| `session.zig` | the panel's place on the session bus: what only whoever draws the desktop can answer. Each of those services is a file of its own |
| `behind.zig` | apps from Flatpak that want to start with the computer or go on without a window: they ask the portal (`org.freedesktop.impl.portal.Background`), and this answers |
| `waiting.zig` | the line on which the panel tells the lock screen which messages wait: with previews off never their words |
| `grabs.zig` | apps that want a picture of the screen or a colour from it: they ask the portal (`org.freedesktop.impl.portal.Screenshot`). The panel has the program for screenshots started, and hands on what it answers |
| `fonts.zig`, `outside.zig` | the chosen fonts for our own words; the same choice for programs that aren't ours |
| `qt.zig` | the colours, words and icons for Qt's and KDE's programs, which are Breeze inside |
| `looks_portal.zig` | tells all programs, through the portal, when any of that changes |
| `desk.zig`, `prefs.zig` | talks to ryo-cage; this shell’s own settings in `~/.config/ryo/settings.zon`; those the window program knows too, and the file itself: `ryo-cage/parts/choices` |

Which apps are installed, how they are started, finding their icons, and writing a picture as a PNG are
[parts of ryo-cage](../../ryo-cage/parts/README.md): `apps` and `pictures`.

Settings is `settings.zig` (its window and all it hears) and the folder `settings/`:

| File | What it does |
| --- | --- |
| `state.zig` | what is open, chosen, typed and asked; every change goes through `set` |
| `pages.zig`, `search.zig` | the rows of each page; finding them |
| `view.zig`, `parts.zig`, `pal.zig`, `fonts.zig` | drawing it: the pages, the controls, the colours, the fonts |
| `hands.zig` | keys and the wheel |
| `book.zig` | the window with all wallpapers: `ryo-settings walls`, a second one of the same program |
| `pictures.zig` | the wallpapers: painted ones (the part `walls`), the photos that come with RyOS, and the person's own |
| `families.zig` | the fonts there are to choose from |
| `files.zig` | default apps, what starts at login, time zones, keyboards, what the panel and ryo-cage wrote down |
| `sites.zig` | “Websites as apps”: the list, adding one and taking it away; the part [`site`](../../ryo-cage/parts/README.md) does the work |
| `shorts.zig` | “Text replacement”: the two fields, and what can’t be in them |
| `things.zig` | writes the list of all rows, for Search |
| `share.zig`, `share_view.zig` | apps that want to show the screen in a call or record it: the portal's calls, what they may see, and "Stop sharing" |
| `awake.zig` | apps that keep the screen on or the computer awake and say so over D-Bus (browsers, games, Flatpaks) |
| `talk.zig` (and `ryo-cage/parts/near`) | Bluetooth and the power mode; the test message and choosing a picture |
| `screens.zig`, `pc.zig`, `one.zig` | what the displays can do; this PC; only one Settings at a time |
| `scenes.zig`, `tests.zig` | a pretend Settings to draw and to play with |

The lock screen is `lock.zig` (its surfaces and all it hears) and the folder `lock/`. It never sees whether a password is
right: `ryo-password` of [ryo-cage](../../ryo-cage/parts/password) asks PAM, with the rules in `/etc/pam.d/ryo-lock`.

It is the login screen too, when [greetd](https://git.sr.ht/~kennylevinsen/greetd) starts it: then somebody chooses who they are
and which desktop, and [`ryo-greet`](../../ryo-cage/parts/greet) logs them in.

| File | What it does |
| --- | --- |
| `state.zig` | resting, asked, tried, wrong, too many tries; the password, which is wiped after each try |
| `people.zig` | who can log in, who did the last time, and the desktops that are installed |
| `shared.zig` | how the login screen should look for each person: the panel lays that where it can read it, `/var/lib/ryo/people` |
| `waits.zig`, `song.zig` | the messages that wait; what is playing, with its buttons |
| `view.zig`, `places.zig` | drawing it; where clock, date, person and field stand in the three layouts |
| `sky.zig`, `behind.zig` | the slow light, or the chosen wallpaper with its shade; painted once, then only faded |
| `minute.zig`, `fonts.zig` | when the clock changes next; the fonts |
| `scenes.zig`, `tests.zig` | a pretend lock screen to draw and to play with |

What it asks others: while the internet window is open, your DNS server or 1.1.1.1 gets one ping a second. The speed test
downloads from and uploads to speed.cloudflare.com, only after a click.

## What the RyOS image has to bring

- `share/ryo/wallpapers` as `/usr/share/ryo/wallpapers`: both programs and ryo-cage look in `$XDG_DATA_DIRS`. A file is called
  `NN-kind-Title.png`, with a `.small.png` beside it (`scripts/wallpapers.sh` makes them). Nobody knows yet whether these photos may be given away.
- The sound theme `ryos` as `/usr/share/sounds/ryos` ([the sounds of RyOS](https://github.com/fakelozic/ryos/tree/main/sounds)). Without it Glow is silent.
- The fonts Inter and JetBrains Mono as fontconfig's `sans-serif`, `system-ui` and `monospace`, and as GTK's defaults.
- Ghostty's settings with `font-family = monospace`, so that it follows the choice.
- `ryokenstein-portals.conf` (`XDG_CURRENT_DESKTOP=Ryokenstein`), so that apps ask our portal for the look.

The desktop is `board.zig` (its surfaces and all it hears) and the folder `board/`: a place under the windows where pictures are
pasted, moved and made larger or smaller, and the menu of the right mouse button there. It is a program of its own: without it the
desktop is only the wallpaper, and when it breaks it is started again without anything else noticing.

| File | What it does |
| --- | --- |
| `state.zig` | which pictures there are and where; what the mouse does to them; undo; the list in `~/.local/share/ryo/board` |
| `files.zig` | each picture is a file in the person's Desktop folder: a new one goes there, one taken away goes to the trash, and what others do with it there is followed |
| `shelf.zig` | their dots, only as large as they are shown |
| `view.zig` | drawing them |
| `../photo.zig` | reads PNG, JPEG and WebP; Settings has it for wallpapers too |
