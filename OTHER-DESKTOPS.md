# Where other desktops fall short, and what RyOS does instead

Troubles that came up with KDE, GNOME and Hyprland while zui and our apps were made and tested on them. Each is a chance to do
better here. What was only read about, and not run into, is not in this file: that is in the [list](LIST.md) under Research.

Tested with KWin 6.8.4 and Mutter 51.1 in a private session, unless it says something else. All times: lower is better.

## To do on RyOS

Not confirmed: these are suggestions.

| Trouble | Seen on | For RyOS |
|---|---|---|
| **“No animations” has two switches,** an older and a newer one. An app that knows only one of them goes on moving | GNOME | One switch in Settings that sets both. RyOS has none yet, and tells apps nothing |
| **No switch for more contrast** | KDE | One switch in Settings, told to every app. zui's apps follow it already, GTK's too |
| **Windows have only a close button from the start,** and the middle mouse button no longer pastes | newest GNOME | Apps read GNOME's settings on every desktop. So RyOS has to say both itself, or GTK apps lose their buttons here as well |
| **The first app after the login waits for the program that knows light and dark,** up to 0.15 s, and then may change its colours before your eyes | KDE, GNOME | Have that program running before the first app. To check first how it is today |
| **An app's receipt for its first picture gets lost** when the app says something else right after it. Games and video players time themselves by these receipts | KDE: 9 of 10 first pictures. GNOME: none | Read in the code: ryo-cage does as KDE here. To test, and then to do as GNOME does |
| **A panel or launcher that takes the keyboard loses it at once** to the window under the mouse | Hyprland 0.57 | To check with a program that isn't ours |
| **When the lock screen crashes, a person is stuck** before an error text | Hyprland 0.57 | ryo-cage starts it again and stays locked. To check: what one sees when it crashes again and again |

## Already right on RyOS

To keep so. A change to one of these needs the same measurement again.

| Trouble | Seen on | RyOS |
|---|---|---|
| **One slow picture makes the whole desktop slower for seconds.** The window program guesses how long the next picture takes, and after one surprise expects 18 to 26 ms where 2 are needed. So it starts too early, and a click waits for the next picture | KDE: 32.3 ms from a click to the picture. GNOME 16.5 | 16.3 ms. ryo-cage forgets one slow picture soon |
| **Every window costs twice its memory,** because the desktop keeps the app's last picture until the next one comes | KDE: 65 MB for a 4K window instead of 33 | Each picture is given back at once, so an app needs only one |
| **A window being resized gets a new size for every movement of the mouse,** far more than it can paint | KDE: 1,994 sizes for 2,000 movements. On a real KDE desktop at 60 Hz an app painted every 2 to 3 ms while it was resized, and 7 of 8 of those pictures were never shown | One size for each picture on the screen |
| **Blur sits in the wrong place** when a window draws its own shadow, as it is counted from another corner than the standard says | KDE | Counted as the standard says (read in the code) |
| **Corners stick out** where a part of the window lies below its own surface | KDE | Round everywhere, tried with zui's `strips` example |
| **Apps without a title bar of their own have none at all** | GNOME | The desktop draws one, in our look |
| **A closed menu fades twice,** once by the app and once by the desktop | KDE | The desktop leaves menus alone |
| **No place for tray icons** | GNOME | In the panel |
| **“Show the desktop” hides panels too, unless they have a certain name** | KDE | Only windows go |

## Ours alone

Where RyOS is worse than the others, so that it isn't forgotten:

- **ryo-cage does so little that the processor lowers its clock,** and then a large app at 120 or 144 Hz comes late. KDE and GNOME don't have this. It is in the
  [list](LIST.md) under To talk about, and zui 0.5.0 takes most of it away.

## How to add to this

A line goes in when the trouble was seen, with where and how large. “Already right” needs a measurement or a look at the code, and says which.
zui's [page on compositors](https://github.com/fakelozic/zui/blob/main/docs/compositors.md) has the technical side of most of these.
