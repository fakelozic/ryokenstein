# The parts

ryo-cage is the machinery of Ryokenstein: the compositor ([`../src`](../src)), and the parts here. A part is a small program
that does one job and knows nothing of how the desktop looks. The shell ([ryo-style](../../ryo-style/glow/README.md)) draws,
and asks the parts. Another shell can take its place and ask the same parts.

    ryo-cage ── starts ──> ryo-start ── starts, when asked for ──> ryo-sound, ryo-tray, …
                                                                      ▲
    ryo-panel, ryo-settings, ryo-ask ── lines of text over a socket ──┘

| Folder | Its one job | Program |
| --- | --- | --- |
| [`line`](line) | How a part and whoever asks it talk. | none: the others are built with it |
| [`start`](start) | Starts the parts when they are asked for, and again when they break. | `ryo-start` |
| [`ask`](ask) | Talks with a part by hand, to look into it. | `ryo-ask` |
| [`part`](part) | Which program does which job, and changing that. | `ryo-part` |
| [`password`](password) | Whether one password is right, by PAM. The lock screen starts it for each try; it is not kept running. | `ryo-password` |
| [`greet`](greet) | Logs one person in through [greetd](https://git.sr.ht/~kennylevinsen/greetd), and has it start their desktop. The login screen starts it for each try. | `ryo-greet` |
| [`passwd`](passwd) | Changes the password of whoever runs it, through `passwd`. Settings starts it when somebody wants another one. | `ryo-passwd` |
| [`site`](site) | Makes an app of a website, or takes it away: a `.desktop` file, as Chromium itself would write it, and its picture. Settings starts it for each. | `ryo-site` |
| [`apps`](apps) | Which apps are installed, how one is started, and which one a process is. | none |
| [`pictures`](pictures) | Finding, reading and writing pictures, without showing them. | none |
| [`walls`](walls) | The wallpapers that are ours, painted. | none |
| [`turn`](turn) | Takes the next picture of a folder for the wallpaper, and ends. The panel starts it when it is time. | `ryo-turn` |
| [`recent`](recent) | Which files were used lately with an app, out of the list all desktops share (`recently-used.xbel`). | none |
| [`choices`](choices) | What a person chose (`~/.config/ryo/settings.zon`): names, first values and limits, and how the file is read, watched and changed. The window program and any shell build it in; a shell's own struct is checked against it while it is built. | none |
| [`load`](load) | How busy the processor and the graphics card are and how warm, and which apps use the most memory. | none |
| [`net`](net) | The connection: which, how fast, its addresses, and whether somebody far away answers. | none |
| [`near`](near) | Bluetooth, and the power mode. Two jobs: to be parted. | none |
| [`accent`](accent) | The colour, or the two, that a person chooses, by day and by night. | none |
| [`keys`](keys) | The keyboard this computer was installed with. | none |
| [`markup`](markup) | The words apps send: read with their marks, or made plain. | none |
| [`bus`](bus) | A line to the session bus that comes back when it broke, and says who asks too much. | none |
| [`sound`](sound) | How loud everything is, through which device, what is playing, who records, and in which ways (profiles) a card can be used. | `ryo-sound` (PipeWire, PulseAudio), `ryo-sound.alsa` (no sound server) |
| [`card`](card) | Finds sound cards at USB whose own volume can't be believed, and puts it out of the way. | `ryo-card` (the kernel's ALSA; udev starts it for each card, and it ends) |
| [`chime`](chime) | Plays one short sound. It ends when nobody asks for one any more. | `ryo-chime` (libcanberra) |
| [`music`](music) | Which song is playing, and stops it or goes on. It ends when nobody listens. | `ryo-music` (MPRIS) |
| [`cast`](cast) | Passes one film, of the screen or of one window, on to PipeWire, where calls and recorders get it. The panel starts one for each, once the person said yes. | `ryo-cast` (PipeWire, GBM) |
| [`lamp`](lamp) | How bright the light behind each display is: a monitor's over its cable (DDC/CI), a laptop's through logind. It ends when nobody listens. | `ryo-lamp` |
| [`tray`](tray) | Which apps go on in the background, their icons and their menus. | `ryo-tray` |
| [`notify`](notify) | Keeps the messages of apps until somebody is done with them, and tells the app what was pressed. It is there from the start, also while nobody shows them. | `ryo-notify` |
| [`clipboard`](clipboard) | Keeps what was copied, and puts it back when it is chosen. It has a line of its own to the shell, which nobody else can call: passwords may be in it. The window program starts it (`--clipboard`), not `ryo-start`. | `ryo-clipboard` |
| [`faults`](faults) | What broke in the last month, and when, out of the log Linux keeps anyway. It runs when somebody asks, and ends. | `ryo-faults` (systemd's journal) |
| [`uses`](uses) | Which app uses a camera or the microphone, now and last. It always runs, and rests. In its folder `wireplumber` are two scripts for the sound system: one writes down who used something through it, the other keeps the microphone from apps that may not have it. `wireplumber/try.sh` tries both in a closed box. | `ryo-uses` |

## How they fit together

- Every part has a socket with its name in `$XDG_RUNTIME_DIR/ryo/`, a folder only this person can open.
- A message is one line of text: a word, then `name=value`. What a part says and what it can be asked is one union each, in
  its `words.zig`. That file is all a shell needs to know of it.
- A part says how things are in whole, then `done`, and again whenever something changed. Whoever is slow gets the newest and
  never what was in between. So nobody has to be told what they missed, and a part can begin anew at any time.
- `line.Client` connects by itself, again too. It never waits. A part that is broken costs its own news and nothing else.
- Words and names one side doesn't know are left out, so an older shell and a newer part understand each other. A value it
  doesn't know (a new kind of thing) leaves out that whole message: better not said than misunderstood.
- Any program can ask: `echo ping | socat - UNIX-CONNECT:$XDG_RUNTIME_DIR/ryo/sound`. No message is longer than 64 KB.

## Putting another program in a part's place

A job is a name and its words (`words.zig`). Any program that speaks them on the socket it is given (its number is in
`RYO_LISTEN`) can do the job, in any language. `ryo-start` takes the first one there is:

1. one on trial: `ryo-part try sound ./my-sound`, until the next login;
2. the person's choice: `ryo-part use sound ./my-sound`. It is a link in `~/.local/lib/ryo/parts/`, and nothing else;
3. the one that came with the desktop.

The change takes a moment, nobody has to log out, and whoever asks meanwhile waits in line. A new program has to answer a
ping before it counts. One that breaks three times has to go, and the next one takes its place. `ryo-part back sound` takes
it out by hand; `ryo-part` lists who does what. A program called `ryo-NAME.WORD` beside the others is known by its word:
`ryo-part use sound alsa` is all it takes to do without a sound server.

## Rules for a part

1. One job. If its first sentence needs an "and", it is two parts.
2. It imports `zui` (`os`, `dbus`), `line` and what the build file says it uses. Never anything that draws, never the shell.
3. It keeps its words (`words.zig`: no waiting, no system calls), its work, and its `main.zig` (a few lines) apart.
4. It rests when nothing happens: no timers without a reason, no asking again and again.
5. What others can send it is bounded, and tested with nonsense. It never trusts an app.
6. It has tests (`zig build test-NAME`), and `bench.zig` says how fast it is and how much memory it takes (`zig build bench-NAME`).

## What goes wrong is said

- What goes wrong is told to whoever waits for it. What nobody waits for goes to stderr, in one line that begins with the
  program's name. In RyOS that is the system's log, and `ryo-faults` counts it.
- What a person wrote, copied or named (a file, a window, a message) stands in quotation marks. `ryo-faults` leaves out what is
  in them, and every place outside the system's own folders.
- What is no complaint gets the mark of systemd for a notice, `<5>`, or isn't said at all.
- Every program has `std_options` without Zig's handler for crashes: the system notes them with the place. Programs are
  given away with the names of their functions (`ready.sh`), so that the place has a name.

## Look into one

    zig build -Doptimize=safe        # all of them, into zig-out/bin
    zig build test                   # every test; test-NAME: of one part
    zig build bench-NAME -Doptimize=safe

In a running session:

    ryo-ask                          # every part: whether it runs, its memory, its processor time, how it ended last
    ryo-ask sound                    # what it says, as it happens; what you type is sent to it
    ryo-ask sound 'volume to=40'     # one line sent, and the answer
    ryo-ask --time sound             # how fast it answers
    ryo-ask start 'restart name=sound'

Every part runs by hand too (`zig-out/bin/ryo-sound`) and then makes its socket itself.
