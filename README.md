# Ryokenstein

Ryokenstein is a desktop for Linux, as Plasma, GNOME and Cinnamon are. [RyOS](https://github.com/fakelozic/ryos) is the
system that comes with it. It is written in Zig, and has two sides: the machinery, and how it looks.

| Side | What it is |
| --- | --- |
| [ryo-cage](ryo-cage/README.md) | The machinery. The Wayland compositor: windows, snapping, workspaces, motion, the mouse and the keys, screenshots, older X11 apps. What KWin and Mutter are elsewhere. And beside it [the parts](ryo-cage/parts/README.md): small programs with one job each, such as sound. |
| [ryo-style](ryo-style/glow/README.md) | The shell, what Plasma is elsewhere: panel, dock, app launcher, notifications, clipboard history, questions, Settings, the lock and the login screen. It draws, and asks the machinery. The first design is called Glow; another can take its place. |

The colours our apps share, and the light some of them have, are in [ryo-style/look](ryo-style/look/README.md): apps take them from
here, beside zui. [AGENTS.md](AGENTS.md) shows how this repo, zui, the apps and RyOS hang together.

The split is under way. Sound, the apps in the background, messages and the clipboard are parts already; the network and the rest are
still inside Glow and move out one by one.

Apps see only the protocols and services every Linux desktop has. What works in KDE or GNOME is meant to work here.

It is being built and changes every day. Daily use isn't advised yet: only one monitor works
([what is missing](ryo-cage/README.md#not-there-yet)).

## Build and look at it

Zig 0.17.1. This builds all of it and puts it into `ryo-cage/out/real`:

```sh
cd ryo-cage
scripts/ready.sh
```

[`ryo-cage/README.md`](ryo-cage/README.md) shows how to run it unseen, in memory, or on a text screen.
[RyOS](https://github.com/fakelozic/ryos/tree/main/os) installs it on Arch Linux in a virtual machine.

[LIST.md](LIST.md) is everything RyOS still needs: faults, wishes and open questions.
[MAINTAINING.md](MAINTAINING.md) is for whoever changes something: where it is decided, how it is tried, and what went wrong once.

The code is GPL-3.0. [Thanks](THANKS.md) says from whom we learned, what, and where it is.
