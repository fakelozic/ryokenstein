# The list

Everything RyOS still needs, in one place: faults, wishes and open questions, for the desktop, the apps and the system.
It is written from the list we work with. “You” is the person who decides what goes in. Nothing here is promised.

Last change: 31 December 2026.

## Done lately (10)

- [x] **Power mode and “Keep awake” in the panel** (Panel), 27 December. A sign at the right of the panel. A slider goes from Power saver over Balanced to Performance; a switch keeps the screen on, without sleep and lock, until it is turned off or you log out.
- [x] **A large PNG is refused as wallpaper** (Look), 27 December. PNG pictures up to 120 million dots are taken now, like JPEG and WebP.
- [x] **“Keep these settings?” without a change** (Settings), 27 December. Picking what is already in use asks nothing any more.
- [x] **“Developer” opens a folder called Projects** (Files), 27 December. Files no longer pins it at the left by itself. A folder can still be pinned by hand.
- [x] **Focus Sounds doesn’t make its folder** (Apps), 27 December. ~/Music/lull is there after the first start.
- [x] **Show that something was copied** (Text Editor), 27 December. The footer says “Copied”, or “Copied 2 lines”.
- [x] **How long a message stays: a slider** (Settings), 27 December. From 1 to 10 seconds, in Settings under Notifications.
- [x] **The real size of the memory** (Panel), 27 December. The panel says 15.6 GB, as the system counts it.
- [x] **Ghost Kitty: Alt+1, Alt+2 … go to a tab** (Apps), 27 December. Alt+1 to Alt+8 go to that tab, Alt+9 to the last one.
- [x] **Image Viewer names itself wrongly in a message** (Apps), 27 December. It says “This kind of picture can’t be shown”.

## To fix (9)

Something is wrong. The cause is named where it is known.

- **No message when a USB stick or phone comes or goes** (Desktop). Nothing says that a stick, a drive or a phone was connected or taken out.
- **The accent colour doesn’t reach everything** (Look). Text Editor, the memory window and the network window keep their own colours while Settings follows the accent. Cause to be found; it should be one place for all.
- **The first profile colour is missing on the lock screen** (Log in). The coloured circle everybody starts with is not seen there. A picture of one’s own is.
- **Pictures on the desktop are not in the Desktop folder** (Desktop). A picture pasted on the desktop is kept in a place of its own, so Files → Desktop is empty. Belongs together with “The desktop is a real folder”.
- **Bold changes the shape of letters and numbers** (Look). What is picked turns bold, and shapes close up: the 3 of the workspaces, Home and Recent in Files. Idea: keep the weight and show it with colour and the line in front.
- **Bottom left is hard to read** (Files). Drives lie over the moving light, and their names and boxes blend into it.
- **The dock makes the notification window narrower** (Desktop). With the dock at the right, the window gets less room. It needs a better way to share the edge.
- **Search doesn’t find Settings** (Apps). Typing “setting” shows only the file settings.zon. Seen in a screenshot. Cause not known yet.
- **Small faults from the zui review of 27 December** (System). Waits for a go. Files given to an app in a sandbox should be read-only unless it is to change them. Dragging can wait up to a quarter second for a silent system service. Comparing very large changed pictures needs a limit. Reading a PNG takes more memory than needed. A small leak when a transfer fails, a missed wake-up and a needless reread when the desktop’s look changes, and rounding in the graphics accounting.

## Designed (3)

The look is settled, not built yet.

- **Watch Later, redesigned** (Apps). A first prototype to click in: side list, Continue watching, a calmer player. Built only after your feedback.
- **Login screen and Switch user** (Log in). You see only the person who was there last. The others are behind "Switch user".
- **A changelog with every RyOS update** (System). Each update says what changed, in plain words and in colours: green for new, blue for faster, orange for fixed, purple for safer. Where something got faster, the old number stands crossed out beside the new one. Every version needs one before it goes out. Later it is shown in the window for updates and in the list of updates in Settings.

## Wanted (52)

It is wanted. Most of it has no design yet.

- **Save by itself** (Text Editor). What is typed is saved without Ctrl+S. For files that have a name; undo stays.
- **Rename the whole name** (Text Editor). The same window as for saving, so the ending can change too, for example from .txt to .md.
- **Spell checking** (Text Editor). A proven dictionary program inside, the look is ours.
- **A button that closes the preview** (Files). Today there is none.
- **The left side shrinks to icons** (Files). When the window gets narrow, as Settings does it.
- **Copy a file’s name quickly** (Files). Two ways: select the name in the preview at the right with the mouse, or double click it there, which selects all of it.
- **A bigger preview of the pointer’s colour** (Settings). Black or white is hard to judge at its real size.
- **Workspaces: “How many” looks like the panel** (Settings). It shows dots or numbers, whichever is chosen.
- **Crop and zoom for the profile picture** (Settings). When one is picked.
- **A nicer user part in the app menu** (Desktop). Name, picture and User settings, at the bottom left. Needs drawings to choose from.
- **Right click on a title bar, to pin a window** (Windows). The way to the pin on the panel leads over other windows, and as the keys follow the mouse, the window below gets picked in place of the one that was meant. (Earlier decision was: no menu on title bars. This replaces it.)
- **A blinking cursor in the password field** (Log in). On the lock screen and the login screen, while the field takes the keys.
- **Focus Sounds plays more kinds of files** (Apps). Today only .opus. MP3, FLAC, OGG and WAV are the usual others.
- **The desktop is a real folder** (Desktop). One piece of work: what lies on the desktop is what lies in the Desktop folder. Files and pictures can be dragged there from Files or any app, and several can be picked with Ctrl or by drawing a rectangle.
- **Drag a file over an app in the dock** (Desktop). Hold it there for a moment and that app’s window comes to the front, so the file can be dropped in it. For every app that takes files.
- **All windows at a glance, like Apple’s Exposé** (Windows). A switch in Settings, and below it: only this workspace, or all. Shares its work with “Show all windows of an app”.
- **Emoji picker** (Apps). A small window from a key, with search; a click puts the emoji where one is typing.
- **Gallery** (Apps). All pictures of a folder in one place. Could grow out of Image Viewer.
- **Music player** (Apps)
- **What people miss in other desktops** (Research). Read the reported issues and wishes of KDE, GNOME and others, then check each one on RyOS.
- **Features audit** (System). Before the alpha (pre-alpha): nothing in it by mistake, and everything works as intended.
- **A faster start for Ghostty** (System). It takes about a second, because our icons bring a whole second set of icons along. Without that it takes 0.2 seconds.
- **Screen saver** (Look). Before the alpha (pre-alpha).
- **New wallpapers** (Look). Before the alpha (pre-alpha).
- **A calmer System Monitor** (Apps). Before the alpha (pre-alpha). It stays beautiful, with less at once and fewer technical words.
- **Sticky notes and drawing on the desktop** (Desktop). The second half of the whiteboard. It has no design yet.
- **The app's own number and a speaker on dock icons** (Desktop). Discord and Slack say themselves how many messages are unread. That number belongs on the icon, also with an empty notification history. A small speaker shows which app is playing, and a click mutes it.
- **One settings file (ryo.conf)** (Settings). One file brings the whole feel back on a new computer. A wrong line is named, with a suggestion. The plan is written. It has no screen of its own.
- **Every app works like in KDE and GNOME** (Apps). I compare the standards RyOS supports with the full lists of KDE and GNOME, and close the gaps that apps need.
- **Install a downloaded AppImage** (Apps). It moves out of Downloads into its own folder. After that it is in the app menu, in the search and in the terminal.
- **Video player** (Apps). A look to explore (picture of 27 December, QuickTime in full screen): the film alone on black, and one small dark panel at the bottom that can be moved out of the way. In it: the time so far, the name, the time in all, one line to move through the film, the sound, back and forward, pause in the middle, and out of full screen. tape already plays videos well. The player becomes an app of its own for files on the computer.
- **Show all windows of an app** (Windows). Right click on an icon in the dock, Show all windows: all windows of that app lie side by side, and a click takes one. After this round.
- **Apps in the background show in the dock** (Desktop). An app without a window that still runs gets a place in the dock’s second section, and says so when the mouse is on it. After this round.
- **PDF viewer** (Apps). How it looks is ours. Reading the PDF format itself should be left to a proven library.
- **Letters of all languages** (Web). The letters come with RyOS, so no web page shows empty boxes. Our own apps still show boxes for Chinese and Japanese: that comes after. Typing them is under Later.
- **App manager** (Apps). One window to find, install, update and remove apps: Arch, AUR, Flatpak, AppImage, Snap. To the person it is one way: search, Install, done. It always says where an app comes from; AUR packages are made by strangers and come with a clear warning.
- **A window for updates** (System). What is new, and a button. Until then updates come from the terminal, and the snapshot is taken there too.
- **Snapshots on another drive** (System). A copy on a second drive also helps when the first drive dies.
- **A year of RyOS · Monthly bootable snapshots** (System). Save a bootable copy of RyOS on 27 December 2026 and on the 27th of each month through 27 December 2027. Check that each copy boots and keep it apart from the four rolling snapshots. Use the same VM settings and tasks each time. Save screenshots, idle memory use, app launch times, frame times and known problems alongside each copy. On 27 December 2027, boot the first and latest copies side by side. Repeat the same tasks and compare how the desktop looks, feels and performs.
- **A list of updates in Settings** (System). RyOS already writes down when it was updated. You can not see the list in Settings yet.
- **A test before installing** (System). Started from the USB stick, RyOS checks this computer: graphics, network, sound, disk, memory. Then it says whether it can be installed, and what would not work.
- **10-bit colour** (Screen). Smoother gradients on a screen that can show it. From the start of a window to the screen everything then has 1,024 steps for each colour in place of 256.
- **Installer** (System). Puts RyOS on a computer from a USB stick. Name, password, keyboard language, time zone and Wi-Fi are part of it, and nothing more is asked. It never erases a disk that has something on it without asking, and when it stops it says why and what to do.
- **144 Hz** (Screen). I test it on a screen that only pretends to be 144 Hz. The last word has your real monitor.
- **News page of the projects we use and learn from** (System). KWin, Mutter, the password safe and all others: what changed since the last time, so we can take over their fixes.
- **Words when the lock screen can't start** (Log in). If it fails again and again the screen stays dark and locked, which is safe, but nothing says how to get back in.
- **Notices: the disk is almost full, an app was closed because memory was full** (System). KDE has both. They matter most on the USB stick.
- **Better messages when something fails** (System). Every message says what happened, what RyOS did about it, and what you can do. It names the package that was to blame. The black screens with technical text get plain words too.
- **Messages for the person who reads them** (System). On the desktop: plain words. In the terminal with sudo: the exact names, numbers and commands. Astra helps with the words: we say what a message must tell and to whom, and show the one we have.
- **The big audit, right before the alpha** (System). The last step before the alpha is given out. Code: every patchwork gets its standard way. Words: every text in RyOS. Errors: clear ones in all of the code. Comments: good enough that any AI can help find a fault quickly.
- **A small ISO, under 1 GB** (System). It is 2.7 GB today. Firefox stays for the live start; the installer asks which browser you want. NVIDIA’s driver and the big fonts are fetched only where they are needed. First we look at how other small systems do it. Under 2 GB it can lie on GitHub for free.
- **Ghost Kitty (ghost-kitty) · Terminal latency** (Apps). Measure three timings in milliseconds. (1) Launch to the first visible frame of the terminal. (2) Launch to a visible shell prompt ready to accept a command. (3) Keystroke to the typed character appearing on screen. Use the same shell, configuration and display for Ghost Kitty, Ghostty and kitty. Record cold and warm launches separately.

## To talk about (13)

Something has to be decided first.

- **Clear or See-through** (Panel). Both should be the same, but on Clear the right side turns solid. Show both side by side, then one is chosen.
- **Everything about 10 % bigger** (Look). Some words feel small. To decide: larger small words only, or everything. Sizes stay round numbers, so nothing gets blurry.
- **What makes an operating system really good** (Research). Research: what is good about other systems, and what should be taken over to our own taste.
- **Ghost Kitty for everybody** (Apps). When you are ready: a page to download it from, and packages for other systems.
- **Windows remember their size** (Windows). The desktop remembers where a window was, not how large it was. GNOME, KDE, macOS and Windows apps open at their last size. My advice: do that too. Waits for your word.
- **Several windows of one app** (Desktop). Today a click on the dock only brings the window used last; Alt+Tab shows each window as a card. Idea: a small list above the icon with one row per window, a dot per window under the icon, and names that differ when two are called the same.
- **A calm separation inside menus, as in KDE** (Look). What works there: the part that tells you where you are is quieter and more solid than the part you act in. For us only where a window has two such parts, as the app menu’s search row, never on every menu.
- **Four ideas from the Ghostty study** (System). A sweep that lets memory run out at every place, kept as a lasting check. A check for the trap behind most of the faults found. A message when settings can’t be saved because the disk is full. All workarounds in one file.
- **Adobe programs** (Apps). Adobe makes nothing for Linux. We can’t promise that its programs run.
- **Arch or Fedora for the first release** (System). Open. Arch was chosen on 2026-12-23. Our desktop and apps would run on both; the packages, the installer and the way back would have to be made again.
- **A small firewall** (System). Nothing new gets in from outside. But it also stops printers, casting and nearby sharing until you allow them, so it needs a question window first. From the T3OS report.
- **A safe that keeps apps logged in** (System). Slack, Discord and VS Code lock their login with a secret key and ask the system to keep that key. Your website passwords are not part of it, Firefox keeps those itself. What I found: all apps ask in the same standard way, and KWallet, GNOME Keyring and a new one called oo7 all answer it. Your login password opens the safe, so normally you never see it. KDE is leaving its old way behind for this standard. Fedora plans to move its GNOME version to oo7, but oo7 is still young: its code calls itself 0.8 alpha. My advice: GNOME Keyring inside, because it has been used for many years. Only the password window is ours, for the rare moments it is needed. The same window also fits oo7, so we can move there later, and it takes the saved logins along. Do you agree with GNOME Keyring now, and oo7 once it has proven itself?
- **GitHub builds and gives out RyOS** (System). Each change is built and tested by GitHub, signed, and offered as an update in Settings. Costs nothing for public code. Waits for your go.

## Refine later (34)

Good enough for now. Another round comes later.

- **Pre-alpha · Compare shadows, translucency and blur** (Look). Open a menu over Files with one row selected and the next under the pointer. Capture the same scene four ways. (1) Opaque, no shadows. (2) Opaque with close, carefully tuned shadows. (3) Subtle translucency with the same shadows. (4) Full blur and glass effects with the same shadows. Keep the layout, type, base colours and wallpaper fixed within each set. Repeat in light and dark over a light background, a dark one, a colourful photo and a busy pattern. Compare the four side by side. Can you read the quieter text, tell the two rows apart and see the menu edge at a glance? Record where each version fails and what, if anything, the effects improve over opaque surfaces with shadows.
- **The same curve everywhere** (Look). Also the corners in Alt+Tab. A small quick fix is in, the rest comes with the next look at the design.
- **Smaller, calmer parts everywhere** (Look). Started with the background apps and the right-click menus. Still to go through one by one: Settings, the sound, network, message and clipboard windows, the calendar, and the sizes of all words together.
- **Folders in the app menu** (Desktop). Hold an app over another one and they become a folder, as on iOS. The name stands large above the open folder. Corners are tighter now and the small icons have more room. The small icons are still a little soft, because they are shown smaller than the smallest drawing; I fix that when I build it. I build it after the lock screen; the look gets another round later.
- **Dark mode: the glass menus and the folders on them** (Desktop). Reasons found so far. A closed folder is plain grey on blue glass, so it looks dirty, and it has no thin line around it; the light one has both right. An open folder is darker than the menu under it, so it looks like a hole; in light mode it is lighter and lies on top. The dark glass itself puts out most of the wallpaper: grey at the top, blue only at the bottom.
- **A see-through strip while Firefox is pulled larger** (Windows). Only for a moment, only when the mouse jumps far, and only without the graphics card. Seen in a test, never on the real screen.
- **Apple corners in every app** (Look). The desktop, the panel, the dock, all menus and Settings have the new corners. These still have the old, tighter curve: the windows of Files, Calculator, Clock, Search, System Monitor, the picture viewer, Text Editor and Tape, the boxes inside these apps, and the app icons we drew.
- **White or black mouse pointer** (Desktop). You can choose either in Settings. Later we decide whether only one of them stays.
- **GTK apps in the look of RyOS** (Apps). Ghostty, the window for opening files and KDE apps get our colours, corners and fonts, light and dark, and follow Settings. You see pictures first. From the article you sent: KDE now has a program (Union) that draws KDE apps from one plain style file, and Arch has it. So one list of our colours and corners can feed both kinds of apps. Newer GNOME apps let us change colours and corners, but not every shape.
- **What a new user sees first** (Look). For now RyOS starts dark, in Blue & orange. We look at it again once the colours are done.
- **The other menus in the smaller sizes** (Desktop). The internet and the memory menu got smaller. The other menus, the messages and the calendar still have their old sizes.
- **Pinned folders in the dock** (Desktop). They are at the side of Files and in the app menu now. The dock comes later.
- **A small window for opening and saving** (Windows). From the last design. Comes when we build that window.
- **Watch Later without a graphics card** (Apps). On a computer that draws without a graphics card, a video sometimes has a grid of black lines. With a card it is fine.
- **The page's name as a yellow tab** (Settings). Four designs are drawn: a standing tab, a page tab, soft yellow, and only a yellow line. Until you choose one, the large heading stays.
- **Small looks from the decisions page** (Look). Shadows under menus in light and dark, how a pressed button moves, how solid glass panels are, and darker grey words in Search and Clock in light mode.
- **Words on a bare bar over a busy picture** (Desktop). With the bar on Clear, the signs turn dark or white with the wallpaper. Over a busy picture a small soft shadow behind them would help more.
- **A nicer fastfetch** (Apps). RyOS shows its own ring already, with the usual list beside it. Later: arranged more nicely.
- **The dock’s movement is not smooth** (Desktop). Seen in VirtualBox, where the processor may have to draw everything. Try it on a real PC from a USB stick first, then measure.
- **A calmer light in Text Editor, Clock and Search** (Look). The dots are coarse: the light breaks into them. First drawings: the same light without the dots, and flat curves like the wallpaper on the laptop you showed.
- **Dragging a file from the dock into older apps (X11)** (Desktop). Older apps can’t take it yet. Discord and Telegram are untried.
- **A file in the dock that was moved** (Desktop). Its icon doesn’t follow the file. Clicking it says that it is gone.
- **A second window of a pinned app** (Windows). Pin Settings in front, press “View all”: Wallpapers opens behind it. KDE and GNOME do the same. Better: it opens in front.
- **How mouse acceleration behaves** (Settings). The switch "Mouse acceleration" is there, on or off. When it is on, more choices open under it: the curve (for example linear or exponential) and how strong it is.
- **Network menu without DNS** (Panel). A click on the network icon shows the connections and a Settings button. DNS is only in Settings, one click further.
- **Wallpapers: groups with nothing in them** (Settings). Without the ten photos, Landscape and Illustration say 0. They could stay away until there is something in them.
- **Ghostty’s corners don’t fill ours** (Windows). Its own corner is rounder than our window line, so the wallpaper shows through between them. Seen in dark mode at the top left and bottom right.
- **A very large text file opens nothing** (Apps). Above 64 MB, Text Editor doesn’t open the file and doesn’t say why.
- **A full disk is not mentioned** (Settings). With a full disk, Settings and the whiteboard don’t keep a change and don’t say so.
- **Whiteboard missing after a hard end** (Desktop). When the session is cut off and somebody logs in again at once, the whiteboard can stay away until the next login.
- **Many windows without a graphics card** (Windows). Opening 40 windows at once takes 10 seconds when the processor has to draw. With a card it is fast.
- **Older programs in full screen** (Apps). “xterm -fullscreen” doesn’t fill the screen. VirtualBox in full screen stays under the top bar, and then no longer gets the keys.
- **The desktop keeps its size when the screen changes** (Screen). In a virtual machine it takes the size of the window at login, not later. The same piece of work as a monitor that is swapped while RyOS runs.
- **The moving background without a graphics card** (Log in). On the login screen it takes about two thirds of a processor core while nobody does anything. It could stand still there.

## Later (21)

After the alpha.

- **Our own small browser, for a quick search** (Apps). You type a question into Search. "Quick search" opens a small window with the answer, and Escape closes it. "Full search" opens your normal browser. To decide when we start: which engine draws the pages (we would not write one ourselves), and which search site it asks.
- **One shared zui for all our apps** (System). Today every app brings its own zui. First we measure what sharing would really save: the program code is only 1 to 6 MB per app, and fonts and pictures may take more. One shared copy also means one update fixes all apps, but a mistake in it reaches all of them too.
- **Settings that are still missing** (Settings). Ideas by Astra: Do not disturb and Night light at set times, arranging displays, switching between keyboard layouts, pointer size, sticky keys, forgetting a saved Wi-Fi network, and what closing the laptop does.
- **Crash log** (System). Our own programs write down what went wrong. Kept for one month, and never what you typed or copied.
- **Take back “Don’t ask again”** (Settings). A list in Settings of the apps that may share the screen without asking. Until then: Stop sharing takes it back.
- **A short guide in every part** (System). One page in the folder of each part. Written while RyOS is cut into parts, which gets its own time after the alpha.
- **Nightly, beta and stable** (System). Three branches, once RyOS has reached beta. Everybody gets stable, and whoever likes can choose beta.
- **HDR** (Screen). Very bright and very dark at the same time, in films and games. First I read how KDE and GNOME do it.
- **Sharing to phones and computers nearby, like AirDrop** (Apps). Your word: start it when you feel RyOS is past pre-alpha. One app that is part of the system, for example "Share" on a file, a screenshot or something copied, a list of devices nearby, and a message with Accept when something comes in. If it speaks the same open language as LocalSend, every phone and computer with LocalSend can take part from the first day. To check when we start.
- **More than one monitor** (Screen). First in line here. Also monitors that run at different speeds, for example 144 Hz beside 60 Hz.
- **Laptops** (Laptop). Battery sign, brightness keys, closing the lid, swiping with three fingers.
- **Turning the screen** (Screen)
- **Printing** (System)
- **Sleep that survives without power** (System). What is open is written to the disk, then the computer turns off fully.
- **Typing Chinese and Japanese** (Language)
- **RyOS in other languages** (Language)
- **Device manager** (System). Every part of the computer and what is plugged in, whether it works, and which driver it uses. System Monitor has a Hardware page already; whether it grows from there is open.
- **Touch screens** (Screen)
- **Help for people who see or hear less** (Settings)
- **More widgets for the bar** (Desktop). With a window of their own to choose them.
- **Firefox in the colours of RyOS** (Web). Only the colours.
