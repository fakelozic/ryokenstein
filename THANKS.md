# Thanks

Ryokenstein is written by us, but not out of nothing. Many people have built desktops before and let everyone read how.
This page says from whom we learned, what, and where it is in our code.

**The rule:** whoever takes an idea from another project adds a line here, in the same change. We read other people's code
to learn from it and never copy it. Pieces that are theirs stand in a list of their own, with their licence.

[RyOS](https://github.com/fakelozic/ryos/blob/main/THANKS.md) and
[zui](https://github.com/fakelozic/zui/blob/main/THIRD_PARTY.md) have such a page too.

## Whose ideas are in here

| From | What we learned | Where it is |
|---|---|---|
| **[KDE](https://kde.org)**: KWin, Plasma, Spectacle (GPL, LGPL and others) | Where a window snaps when it is dragged to an edge | [arrange.zig](ryo-cage/src/arrange.zig) |
| | The keys for windows and workspaces, so that hands don't have to learn new ones | [shortcuts.zig](ryo-cage/src/shortcuts.zig) |
| | How an area of the screen is drawn, moved and looked at closely for a picture | [capture.zig](ryo-cage/src/capture.zig) |
| | Ask the graphics card with a test first, and go on in a simpler way when it says no | [monitor.zig](ryo-cage/src/monitor.zig) |
| | The largest colour table that goes well with Intel's graphics | [monitor.zig](ryo-cage/src/monitor.zig) |
| | Which monitors say yes to a new brightness and then do something else | [ddc.zig](ryo-cage/parts/lamp/ddc.zig) |
| | Pointers as drawings, sharp at any size | [flick.zig](ryo-cage/src/flick.zig) |
| **[GNOME](https://www.gnome.org)**: Mutter and the Shell (GPL) | Three ways to take a picture of the screen: an area, a window, everything | [capture.zig](ryo-cage/src/capture.zig) |
| | After a pause, draw at once | [pace.zig](ryo-cage/src/pace.zig) |
| | How long to wait before an app counts as stuck (KDE too) | [closing.zig](ryo-cage/src/closing.zig) |
| **[niri](https://github.com/YaLTeR/niri)** (GPL-3.0) | Each screen is always in one of a few clear states | [pace.zig](ryo-cage/src/pace.zig) |
| | X11 stays outside and starts only when an older app needs it | [x11_host.zig](ryo-cage/src/x11_host.zig) |
| **[Hyprland](https://hypr.land)** and Aquamarine (BSD-3-Clause) | Never draw what is hidden under something else | [paint.zig](ryo-cage/src/paint.zig) |
| | If the lock program crashes, the screen stays locked | [lock.zig](ryo-cage/src/lock.zig) |
| | NVIDIA's driver sometimes says a picture was shown at a time that can't be | [monitor.zig](ryo-cage/src/monitor.zig) |
| **[River](https://codeberg.org/river/river)** (GPL-3.0) | What changes together is shown together, and waited for only a short, fixed time | [window.zig](ryo-cage/src/window.zig) |
| **Unity**, Ubuntu's desktop of earlier years | How apps tell the dock how far a download is | [loads.zig](ryo-style/glow/src/loads.zig) |
| **Apple** | The curve of the corners. Measured, not taken from any code | [DESIGN.md](ryo-style/DESIGN.md) |
| **[T3 Code](https://github.com/pingdotgg/t3code)** (MIT) | One field finds things and also does them, and what failed is said where it was asked for | [deeds.zig](ryo-style/glow/src/deeds.zig), [starts.zig](ryo-style/glow/src/starts.zig) |

## What was made by others

| What | Licence | Where it is |
|---|---|---|
| The descriptions of the Wayland protocols, from [wayland-protocols](https://gitlab.freedesktop.org/wayland/wayland-protocols) | MIT and licences like it; the names and the words are in each file | [protocols](ryo-cage/protocols), all but `ryo-desk-v1.xml`, which is ours |

## What it stands on

These come with the system, not with Ryokenstein: the Linux kernel, systemd (logind), D-Bus, PipeWire and its PulseAudio
side, Mesa or NVIDIA's driver, Xwayland, xkbcommon, cairo, librsvg, libcanberra, libjpeg-turbo, libwebp and NetworkManager.
Without them there would be no desktop to build.

## Read, but nothing taken yet

Cinnamon and the tools of Linux Mint, [COSMIC](https://github.com/pop-os/cosmic-epoch),
[Smithay](https://github.com/Smithay/smithay) and [wlroots](https://gitlab.freedesktop.org/wlroots/wlroots). When something
of theirs gets into the code, it moves up.
