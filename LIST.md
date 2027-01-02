# The list

Everything RyOS still needs, in one place: faults, wishes and open questions, for the desktop, the apps and the system.
It is written from the list we work with. “You” is the person who decides what goes in. Nothing here is promised.

Last change: 2 January 2027.

## Done lately (36)

- [x] **Telegram ends when a file is attached or a story is added** (Apps), 1 January. Ember, our icon set, pointed to its pictures by their full address, and inside the sandbox of a Flatpak app that address leads nowhere. The file window then ended the whole app. Now the addresses are short ones that hold everywhere. All apps from Flatpak get this.
- [x] **Telegram can’t start with the system** (Apps), 1 January. Apps from Flatpak ask the desktop for this in the standard way. RyOS answers now, and the app is in Settings, Apps, “Open at login”.
- [x] **Chromium asks for a password for a “new keyring”** (Apps), 1 January. The login makes the safe for apps and opens it with your password, as KDE and GNOME do. A new password in Settings is the new one of the safe too. Who logs in without a password opens it at the first unlock of the lock screen. On a PC where Chromium made its safe already, it asks for that old password once more: tick “unlock automatically”.
- [x] **The memory window flickers in the bottom panel** (Panel), 1 January. The window grew while it opened, because its numbers came one after the other. At the top nobody sees that, at the bottom everything in it jumped up. Now it has its full size from the start.
- [x] **A volume slider shows another value than its number** (Settings), 1 January. The knob now stands where the number says, in every slider of Settings.
- [x] **Text Editor: a double click on the empty left side makes a new file** (Apps), 1 January. 
- [x] **Text Editor: Alt+1 to Alt+9** (Apps), 1 January. Goes to the first, second … open file, and Alt+9 to the last.
- [x] **Terminal: see through to the window behind it** (Apps), 1 January. Settings, Appearance, “Behind see-through apps”: the wallpaper or the other windows. It counts for every app that asks for glass.
- [x] **A website as an app** (Web), 1 January. Settings, Apps, “Websites as apps”. Give an address, and it is in the dock and the app menu with its own window, name and picture. It needs Chromium, Chrome, Brave or Helium, and shares their logins.
- [x] **The sound window has two halves: Devices and Applications** (Panel), 1 January. Devices has the speaker and the microphone. Applications has who plays and, apart from that, who uses the microphone, each with a slider.
- [x] **Profiles of sound devices** (Settings), 1 January. Settings, Sound, “Device profiles”: each device with the same names as in KDE. The pop-up stays free of it.
- [x] **The volume slider works on headsets that are silent below 100 %** (Settings), 1 January. Such a headset says that all its volume steps together change next to nothing (0.39 dB). Linux believes it and takes the lowest step, which is silence. RyOS notices this by itself, leaves the headset’s own volume at full and makes the sound quieter itself, in every profile.
- [x] **One app can keep others from starting** (Windows), 1 January. An app that opened files without end could fill the window program until nothing new could start. Now each app has a share that is large but ends, and while the window program is full, new apps wait a second and try again.
- [x] **A lost click on the lock screen** (Log in), 1 January. An app could open a menu just after the screen was locked, and it took the first click. While the screen is locked, no menu opens any more.
- [x] **A wrong line in ryo-cage's README** (Windows), 1 January. The line is gone: dragging between apps and pasting with the middle button work.
- [x] **The apps and the desktop are built for PCs from 2009** (System), 1 January. Now they are built for PCs since 2013 to 2015, and draw 2 to 29 % faster. On an older one, or in a virtual machine that hides what its processor can do, the screen says so in words instead of staying black, and the installer says it before it erases anything.
- [x] **Draw on a screenshot** (Apps), 2 January. Arrows, boxes, a pen, a marker, words, numbers, and hiding something, right on the frozen screen. “Draw” in the message opens the saved picture, and the first one stays as it is. The best of Flameshot and of Spectacle from KDE. Screenshots is an app of its own now: the window program only keeps the moment of the key press, and the panel has nothing to do with it. With an area chosen, P is the pen and A the arrow; the mouse pointer has its switch in the bar.
- [x] **The keyboard language chosen at installing** (Log in), 1 January. The login screen and the desktop now have the keyboard that was chosen at installing. A keyboard that doesn’t exist is refused before anything is erased.
- [x] **Power mode and “Keep awake” in the panel** (Panel), 27 December. A sign at the right of the panel. A slider goes from Power saver over Balanced to Performance; a switch keeps the screen on, without sleep and lock, until it is turned off or you log out.
- [x] **A large PNG is refused as wallpaper** (Look), 27 December. PNG pictures up to 120 million dots are taken now, like JPEG and WebP.
- [x] **“Keep these settings?” without a change** (Settings), 27 December. Picking what is already in use asks nothing any more.
- [x] **“Developer” opens a folder called Projects** (Files), 27 December. Files no longer pins it at the left by itself. A folder can still be pinned by hand.
- [x] **No message when a USB stick or phone comes or goes** (Desktop), 1 January. “USB drive connected, SanDisk Ultra” with a button that opens Files, and a word when it is gone. Phones and cameras too. It doesn’t stay in the list of messages.
- [x] **The accent colour doesn’t reach everything** (Look), 1 January. The light in the memory and internet windows has the chosen colour now; it stayed blue before. Text Editor follows the colour since 27 December, as long as its theme is “Same as system”.
- [x] **The first profile colour is missing on the lock screen** (Log in), 1 January. The coloured circle is on the lock screen now, every colour of it. It is as quiet as the name until you come.
- [x] **Pictures on the desktop are not in the Desktop folder** (Desktop), 1 January. Each pasted picture is a file in the Desktop folder now, and older ones moved there. Delete or rename it in Files, and the desktop follows. Taken off the desktop, it is in the Trash, and Undo brings it back.
- [x] **Bold changes the shape of letters and numbers** (Look), 1 January. The workspace numbers in the panel and in its menu, and the places, rows and tabs in Files, keep their shape when they are picked.
- [x] **Bottom left is hard to read** (Files), 1 January. The light behind the drives is gone. There is always a drive there, so it was always behind words.
- [x] **The dock makes the notification window narrower** (Desktop), 1 January. The window is as wide as without a dock and lies beside it.
- [x] **Focus Sounds doesn’t make its folder** (Apps), 27 December. ~/Music/lull is there after the first start.
- [x] **Search doesn’t find Settings** (Apps), 1 January. The entry for Settings said it was for a desktop with another name than ours. Now it is found, and a check keeps that from happening again with any of our apps.
- [x] **Show that something was copied** (Text Editor), 27 December. The footer says “Copied”, or “Copied 2 lines”.
- [x] **How long a message stays: a slider** (Settings), 27 December. From 1 to 10 seconds, in Settings under Notifications.
- [x] **The real size of the memory** (Panel), 27 December. The panel says 15.6 GB, as the system counts it.
- [x] **Ghost Kitty: Alt+1, Alt+2 … go to a tab** (Apps), 27 December. Alt+1 to Alt+8 go to that tab, Alt+9 to the last one.
- [x] **Image Viewer names itself wrongly in a message** (Apps), 27 December. It says “This kind of picture can’t be shown”.

## What you want it to be (3)

Not features. What everything we build has to live up to.

- **An app store where nothing has to be feared** (Apps, System). People install, update and remove without the fear that something might break. The design is near-final (ryos/apps/store/design). “App manager” and “A button to roll back an app” belong to it.
- **Faster than any other desktop, because all layers are ours** (System). “We should optimize as much as possible with our OS because we control the rendering engine, the UI framework, the Wayland compositor, and the style engine we have on top of it, the shell.” zui itself stays open: “If it runs Wayland, it should run.” Whoever has trouble on Hyprland or another desktop opens an issue, and it is fixed quickly.
- **Under 800 MB of memory on the first boot** (System). On a real computer with an NVIDIA card. “500, maybe no, maybe yes”: no fixed goal, but every find shaves off some, perhaps 50 MB at a time. Note: a very old version had about 950 MB to 1 GB, as htop showed it after the start. Today’s is measured first, the same way.

## To fix (2)

Something is wrong. The cause is named where it is known.

- **A click in a long text goes to the wrong letter** (Clock). After zui 0.5.0. In the search for a city and the name of an alarm, once the text is so long that it has moved to the left. The text field of zui solves it; a note at the place in the code says so.
- **Small faults from the zui review of 27 December** (System). After zui 0.5.0, because all of them are in zui. First check which are still there: dragging can wait up to a quarter second for a silent system service, comparing very large changed pictures needs a limit, a small leak when a transfer fails, and rounding when the memory of the graphics card is counted.

## Being built (1)

Somebody works on it now.

- **Crash log** (System). A small program of ours lists what crashed or went wrong in the last month: how often, when, and in which RyOS. It reads the log Linux keeps anyway and writes nothing itself. File names, and what you typed or copied, are left out.

## Designed (10)

The look is settled, not built yet.

- **An app for crashes and errors** (Apps). Shows what the crash log found, and copies it for a report. It is called Crashes, and its icon is a red warning triangle. Drawn and chosen on 2 January, and built together with the five other new apps.
- **Reminders app** (Apps). Write down what to do and when, and a message comes at that time, also when the app is closed. Lists, repeats, done. What has a date shows in the calendar too, and what is due shows in the top bar until you dismiss it there. Drawn together with the calendar, then you choose. The look was chosen on 2 January, icon included: an app of its own, with its icon and name in the title bar.
- **Calendar app** (Apps). Its own app: months, weeks, days, and entries with reminders. Everything stays on this computer first; syncing with Google comes later. The dates also show in the clock window and as messages. The look was chosen on 2 January, icon included: an app of its own, with its icon and name in the title bar.
- **Disk utility** (Apps). Every drive and stick: how full, how healthy, erase and format, check and repair, write an image onto a stick. What erases something always names the drive and asks. The look was chosen on 2 January, icon included: an app of its own, with its icon and name in the title bar.
- **In-depth system information** (Apps, System). Like System Information on the Mac: every part of this computer with all its details, which driver runs it, and a report to copy or save. The look was chosen on 2 January, icon included: an app of its own, with its icon and name in the title bar.
- **Tips: find what RyOS can do** (Apps). A small app to look up features and how things are done, with a button that takes you there. Also found from Search. The look was chosen on 2 January, icon included: an app of its own, with its icon and name in the title bar.
- **One page for privacy** (Settings). Which apps may use the camera, the microphone and the screen, with a switch for each. Linux can’t block every app this way, so the page says which ones it can’t. “Take back Don’t ask again” goes in here. The look was chosen on 2 January: by device, so one card each for camera, microphone and screen.
- **All grey, with muted pastels** (Look). Everything in quiet grey, folders and icons too, on a nearly black ground with soft white text. The colours are few and dusty, such as olive, moss, clay and a quiet purple, as in a calm code editor. One more look to choose in Settings, beside the others. Windows are grey already: new are grey folders and icons, and the pastels. You said yes to the third drawing on 2 January. Folders and app icons keep a dusty colour of their own. It is seen in the test machine before it goes in.
- **Login screen and Switch user** (Log in). You see only the person who was there last. The others are behind "Switch user".
- **A changelog with every RyOS update** (System). Each update says what changed, in plain words and in colours: green for new, blue for faster, orange for fixed, purple for safer. Where something got faster, the old number stands crossed out beside the new one. Every version needs one before it goes out. People read it inside RyOS: after an update, in the window for updates and in the list in Settings. Each one has a link. It opens the browser with the detailed explanation on our website. Until the website is there, the link is left out.

## Wanted (83)

It is wanted. Most of it has no design yet.

- **One zui in memory for all our apps** (System). Each app carries its own copy today. First measured: how much it saves with ten apps open, and what it costs when an app starts.
- **The window program tells an app when to paint** (Windows). So that less time passes between a click and the picture. First measured: how long it is today.
- **Temporary files in memory or on the disk** (System). The installer asks where temporary files go: in memory, which is quick but fills up, or on the disk, which has more room. The same switch is in Settings, for later.
- **A theme for the whole system** (Desktop). One choice in Settings, and the panel, the windows and all our apps wear Tokyo Night, Nord or another. The colours are ready in one place. How it looks is drawn first.
- **The panel becomes several small programs** (System). The clipboard history and the messages become programs of their own, and the panel only shows them. If one breaks, the rest goes on. Nothing you see changes.
- **Screenshots: paint with the graphics card** (Apps). After zui 0.5.0. The processor paints it today and the picture gets copied, so pulling an area on a 1440p screen shows about 85 steps a second where the old one had 143. Measured again afterwards.
- **Steam from the app store** (Games). Steam needs Arch’s source for 32-bit programs (“multilib”), which is off. It can be on from the start, and the right graphics driver for it can come along by itself.
- **Steam looks at home** (Games). It works: two games were installed and one played.
- **A short video as wallpaper** (Desktop). The trial is done, on this PC (NVIDIA) on 1 January. On a 1920x1080 screen it takes a fifth of one processor core and about 100 MB of memory, and the graphics card 2 W more; on a 4K screen two thirds of a core, about 270 MB and 4 W. The processor should unpack the video: when the card does it, it speeds up and takes up to 29 W more. You said on 2 January: later. The rules: up to 10 seconds, made as large as the screen once, 30 pictures a second, no sound. It stands still while something covers it, on battery, while the screen is locked or off, and while a game is full screen. GIFs too.
- **Discord runs better** (Apps). To be measured first: what it costs on RyOS and on KDE, on the same PC.
- **Fix in our OS what goes wrong in KDE and GNOME** (System). You: “we can fix those issues in our OS”. The specific troubles that came up while zui was made are in [OTHER-DESKTOPS.md](OTHER-DESKTOPS.md): seven to do or to check here, nine that RyOS already does better. New ones are added as they come up.
- **RyOS is friendly to AI helpers, so they can guide people** (System). Somebody installs an AI helper and has a problem. RyOS tells the helper what it can do and where it is, in little text on the computer and links to our website. When something isn’t there, the helper can say so, and how to suggest it on GitHub. It needs the website first.
- **A button to roll back an app** (Apps). An app was updated and no longer works well: one button brings its earlier version back. Written down where an AI helper finds it too. Not tested: Flatpak can do it well. Packages of the system are harder, as others may need the new version; there the snapshots help.
- **A privacy screen for apps** (Windows, Settings). Apps one picks stay blank when the screen is shared or recorded, as banking apps do. Password managers and chats could use it too.
- **An app always opens on its workspace** (Windows, Settings). Chosen in Settings: Firefox, for example, always opens on workspace 3.
- **Dots in their place** (Apps). In Watchtower, Noon and Tally small dots are up to half a pixel off, and one inside another isn’t in the middle. zui draws them exactly since 1 January 2027 (List.circle); each app changes its circle when it moves to the newest zui. Round buttons stay as they are.
- **Pasting with the middle mouse button can be switched off** (Settings). zui has the pasting since 1 January 2027, and asks the desktop whether it is wanted. The switch sets GNOME’s gtk-enable-primary-paste, which GTK apps and ours follow. Newest GNOME has it off from the start, so RyOS must switch it on, or nobody gets it.
- **Which side the window buttons are on** (Settings). Not confirmed: apps read it from GNOME’s button-layout, GTK’s and ours both. Newest GNOME shows only the close button from the start, so RyOS must set it, or those windows have no minimize and maximize.
- **Study Bazaar, the store of Bazzite** (Apps). Before our own app store gets built. Its code: https://gitlab.gnome.org/World/bazaar. It is GPL-3.0, so we read and learn, and copy nothing.
- **The text field of zui in the apps** (Apps). Clock first: the search for a city and the name of an alarm. Then the other apps, once it feels right there. The same waits for the smooth scrolling that Clock has since 1 January.
- **Apps follow 12 or 24 hours** (Clock, Settings). Settings has the choice for the panel’s clock, but Clock goes by the language of the PC. With US English the panel can say 23:01 and Clock 11:01 PM. One choice should hold for both. Found while trying the timer.
- **Menus joined or apart** (Settings). A choice: a menu and the one that opens beside it as one shape with curves, or as two that touch. zui has both since 1 January. The choice comes to Settings when all apps move to zui 0.5.0: before that it would change nothing in them.
- **The menus and tips of zui in the apps** (Apps). In zui since 1 January 2027: they go past the edge of the window, open menus in menus and work with the keyboard. Files, Text Editor and the others draw their own inside the window today, and swap them when they move to the newest zui. Buzz grows its menus open in a tenth of a second, zui’s are there at once.
- **All our apps onto zui 0.5.0** (System). It is out since 2 January. First comes 0.1.5, and that on your drive. Then one app at a time, never all at once. When an app has a fault and it is proven to come from zui, it is reported there, the move pauses, and goes on with the mended zui. Along the way: Files, Search and System Monitor let zui paint their icons and no longer need two large libraries for it. Small symbols that mean the same look the same in every app. The desktop tells its apps that it draws the window edges itself (ZUI_EDGES=desktop), before they move. The apps take RyOS's colours from ryo-style/look. The lock screen and Settings can use zui's own password field. Screenshots lets the graphics card paint (on a 4K screen the edge of an area follows the mouse 85 times a second today, 143 before), and the window program reads the pictures of apps without a copy.
- **Hardware acceleration** (System). The window program, videos, animations, blur and the apps: where the graphics card helps, and where the processor is better. zui’s side is on zui’s own list. Measured on 1 January: a 4K window that an app paints with the processor costs the window program 8 ms of processor time for each picture, most of it for copying it to the card. A small window costs 1.
- **Our website** (System). The place to get RyOS, a page for each update that explains it in detail, and help pages that people and AI helpers can read. Still open: its address, and where it lives.
- **RyOS starts with Secure Boot on** (System). A PC checks at the start whether it may run a system. Today this has to be switched off for RyOS. The tool to sign RyOS is in Arch. Some games ask for Secure Boot too.
- **Ember: the signs that are missing** (Look). File types are nearly complete. The signs for toolbars, menus, the panel and states come from other sets today. When they are there, the second set of icons can go, and programs start faster.
- **Slack, Telegram and Discord, tried with a real login** (Messages). The messages, their pictures and the field to answer are built and tested with made-up messages. Nobody has tried them with a real account yet.
- **Tried on real computers** (System). Not tried yet: sleep with an NVIDIA card, the Performance mode, a real phone on the cable, Steam, the JetBrains programs, and Windows programs through Wine.
- **Ghost Kitty: what is missing** (Apps). Opening a link with Ctrl and a click, slanted letters, Chinese, Japanese, Arabic and Hebrew letters, a message when a long command is done, and moving a tab with the mouse.
- **Files gets so good that nobody needs another file manager** (Files). Right before the alpha. First a study of Windows, Dolphin, Nautilus and Thunar: what they can do that Files can’t, and how they lay out the list. Known already: in a large window the size and the date stand far right, away from the name, so one has to look across an empty gap. They belong near the name. The real icons in the side list were the first step. The other open points for Files are done in the same round.
- **Agents feel at home in RyOS** (System). Right after 0.1.5. First T3OS and Omarchy, read in their code. Then our own history: where agents failed most often. From both comes a plan, and nothing is built before it was shown.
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
- **Apps in the background show in the dock** (Desktop). An app without a window that still runs gets a place in the dock’s second section, and says so when the mouse is on it. After this round.
- **PDF viewer** (Apps). How it looks is ours. Reading the PDF format itself should be left to a proven library.
- **Letters of all languages** (Web). The letters come with RyOS, so no web page shows empty boxes. Our own apps still show boxes for Chinese and Japanese: zui can draw them since 1 January 2027, and each app gets it with one line (fonts.others) when it moves to the newest zui. The same line brings Arabic, Hindi and the others, joined and in their direction. Folio places its letters itself (src/view/layout.zig) and has to use text.Line, or Arabic and Hebrew stay in the wrong order there. RyOS has to bring Noto Sans CJK along for it. Typing them is under Later.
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
- **Better messages when something fails** (System). Every message says what happened, what RyOS did about it, and what you can do. It names the package that was to blame. The black screens with technical text get plain words too. Maybe with a code for the phone’s camera on a crash screen, as Fedora has: it opens the page that explains it.
- **Messages for the person who reads them** (System). On the desktop: plain words. In the terminal with sudo: the exact names, numbers and commands. Astra helps with the words: we say what a message must tell and to whom, and show the one we have.
- **The big audit, right before the alpha** (System). The last step before the alpha is given out. Code: every patchwork gets its standard way. Words: every text in RyOS. Errors: clear ones in all of the code. Comments: good enough that any AI can help find a fault quickly.
- **A small ISO, under 1 GB** (System). It is 2.7 GB today. Firefox stays for the live start; the installer asks which browser you want. NVIDIA’s driver and the big fonts are fetched only where they are needed. First we look at how other small systems do it. Under 2 GB it can lie on GitHub for free.
- **Ghost Kitty (ghost-kitty) · Terminal latency** (Apps). Measure three timings in milliseconds. (1) Launch to the first visible frame of the terminal. (2) Launch to a visible shell prompt ready to accept a command. (3) Keystroke to the typed character appearing on screen. Use the same shell, configuration and display for Ghost Kitty, Ghostty and kitty. Record cold and warm launches separately.

## To talk about (48)

Something has to be decided first.

- **A small, roomy scale** (Look). Everything small and a lot of empty space, as on light desktops like Obarun's: a 20 px bar, menu rows of 15 px. Settings can already make everything smaller (90 and 75 per cent), but at 75 the letters shrink too. To look at: a compact way where the bar and the rows get lower and the letters stay readable.
- **A clean title bar for websites** (Web). Back and reload at the left, the title in the middle without a box, copy at the right. Tried in the test machine: only a tiny helper inside the browser can know the real address. It is asked at the moment of a click on Copy, and sends nothing anywhere. Whether RyOS may put this helper into Chromium is decided before the pre-alpha.
- **Window buttons that come at the top edge** (Windows). No title bar at all: minimize, maximize and close appear when the mouse touches the top of a window. An experiment to try, not a decision. A thinner bar is out: it breaks the consistency.
- **A dot while an app listens** (Panel). A small dot in the panel while an app uses the microphone or the camera. An idea from the pictures of the Mac.
- **Folders open while you drag** (Apps). Hold a file over a folder for a moment and it opens. An idea from the pictures of the Mac.
- **An app’s windows by name in the dock menu** (Panel). A right click on its icon lists them. An idea from the pictures of the Mac.
- **What fills the disk** (Settings). Apps, videos, pictures, the system: how much each takes. An idea from the pictures of the Mac.
- **Corners inside corners in the panel, the dock and Settings** (Look). In the apps the space between a menu’s corner and its lit row is now as wide round the corner as along the sides, as you wanted and as macOS has it. RyOS’s own design rule still says “outer radius less the space”, which is right for circles only: with our curve it is the outer one less 1.55 times the space. Changing it makes inner corners a little sharper or outer ones a little rounder.
- **Large memory pages for the pictures of all apps** (System). An idea, not confirmed. One setting of Linux (`shmem_enabled`) hands out memory for pictures in pieces of 2 MB instead of 4 KB. Arch has it on, Fedora doesn't. Measured on 1 January 2027 with a 4K picture: painted again 2.4 → 2.1 ms, read by the desktop 2.1 → 1.5. But on a PC that has run for a day the first picture sometimes takes a little longer. To test first on a fresh and on a busy PC, and what it costs in memory.
- **Show an app's picture without copying it** (Windows). An idea, not confirmed. KDE does it since 6.7 for AMD graphics, for apps that paint with the processor, as all of ours do. On an AMD laptop it took KDE from over 80 to 20 % of one core while scrolling (their numbers). ryo-cage could do it as well, and zui's pictures would need two small changes. It needs a PC with AMD or newer Intel graphics to test: with NVIDIA the picture stays black.
- **Tell the processor that pictures are due** (Screen, System). An idea, not confirmed. Measured on 1 January 2027: ryo-cage does so little that the processor lowers its clock to a fifth, and then a large window at 120 or 144 Hz gets stuck at half the pictures. zui shares its work between threads since then, which takes most of it away, but 3 to 8 in a hundred still come late. Under KWin and Mutter none did. Linux lets the system ask for a higher lowest clock while something moves, and for a low one right after. To test first what it costs in power.
- **Older apps without a title bar of their own beside ours** (Windows). An idea, not confirmed. GTK 3 and Firefox may only know KDE's older way to ask who draws the title bar. ryo-cage could offer it too. To test first with real apps.
- **A switch for less motion, and one for less glass** (Settings). Not confirmed. Apps made with zui follow the desktop for less motion since 1 January 2027, but RyOS has no such switch and doesn't tell them (reduced-motion, as KDE and GNOME do).
- **What an app hears after something is dropped on it** (Windows). A test, not confirmed. Another desktop says some apps want one more message then. To try with GTK, Qt and Firefox.
- **Letting go of a swipe** (Windows). An idea, not confirmed, for windows in a row: the finger's speed says where the row comes to rest, and it glides there with that speed.
- **Messages sent by an app** (System, Windows). A message on the desktop, and a click on it brings the app to the front. It is no part of a UI library, so it belongs to the desktop or to a small part of its own. To check then. Today Lull sends its own.
- **Clipboard for password managers** (System, Windows). What is copied can be marked secret, and is gone from the clipboard after a while. Taken off zui's list on 1 January for the same reason, to check together with the messages. Nothing of ours needs it until there is a password manager.
- **A web card on the desktop** (Desktop). Cut a part out of a web page and keep it on the desktop: a calendar, a score, a graph. Links open in your browser. It would use the same engine as our small browser. It sleeps when nobody sees it, or it costs memory all day.
- **Tasks and reminders on the desktop** (Desktop). Two small cards of our own, light and quick, beside the notes. They need no web page. A reminder comes as a normal message.
- **Names for our kinds of icons** (Look). Six kinds, with a proposed name each: App icons, File icons (Ember), Desktop signs, Window signs, Menu signs, Badges. Shown on 1 January, to be discussed later.
- **A second style beside Glow** (Look). The shell can hold more than one style. First look: the paper feel of Matcha and Android 7. Solid sheets, a short shadow, one honest colour, no glass. A small demo exists.
- **Five ideas left from the T3OS report** (System). Installing RyOS is tested every night by itself. A health check one can send to somebody who helps. A plain message when Linux itself crashed. Charging stops at 80 %. Hidden screens where an AI helper can try things.
- **The disk locked with a password** (System). Who steals the laptop can’t read the files. The installer offers it, with a second key to keep in a safe place. RyOS has none today. From the Omarchy report, not decided.
- **The Trash empties itself** (Files). After some days, or when it gets too big. Also open: programs in the terminal and apps in a sandbox use the same Trash.
- **Three small ideas from T3 Code** (System). The mouse wheel over an app makes it quieter. One key puts two windows side by side. Whatever takes longer than a moment says that it is still working.
- **A stranger tries RyOS for 15 minutes** (Research). Before the alpha: somebody who has never seen it, and nobody helps. We only watch where they get stuck. From the KDE study.
- **Windows come back after a restart** (Windows). The apps that were open open again, each on its workspace and in its place. The report calls it the clearest thing people wait for in KDE and GNOME. RyOS doesn’t have it. My pick of the report. From the report of 1 January, not decided.
- **Keys that work in every app** (Windows). Push to talk in Discord while a game is in front. There is a standard for it, and RyOS doesn’t speak it yet. From the report of 1 January, not decided.
- **One password, and the fingerprint** (Log in). The password of the disk, the login and the safe for apps are three things on Linux, and people get asked twice. A fingerprint can’t open the safe at all. Belongs to “A safe that keeps apps logged in”. From the report of 1 January, not decided.
- **The lock screen against the faults of others** (Log in). Try on a real PC after sleep: the first key is never lost, the right password works the first time, and the keyboard’s language is the chosen one, also where the disk asks for its password. From the report of 1 January, not decided.
- **An older version of my own file** (Files). The snapshots bring the system back, not one lost document. People want what Time Machine does on a Mac: open a folder as it was last week, and take a file out. From the report of 1 January, not decided.
- **Use the computer from somewhere else** (System). See and use the desktop from another computer, also when nobody is logged in. RyOS can share its screen, but not be controlled. From the report of 1 January, not decided.
- **Pick the second window** (Windows). A window goes to the left half, and the others are offered for the right half, as Windows does it. From the report of 1 January, not decided.
- **Say honestly what doesn’t run** (Apps). Microsoft Office, Adobe and games with strict anti-cheat send most people back to Windows. We can’t fix that. We can say it before they install, and show the way: Windows beside RyOS, or in a virtual machine. From the report of 1 January, not decided.
- **Windows beside RyOS** (System). Updates of Windows can push another system out of the start menu. The installer should keep both safe, and remind people to save Windows’ recovery key first. From the report of 1 January, not decided.
- **The phone and the computer together** (Apps). Messages of the phone on the desktop, answering them, one clipboard, without an account. KDE Connect does it for Android. Belongs near “Sharing to phones and computers nearby”. From the report of 1 January, not decided.
- **Clear or See-through** (Panel). Both should be the same, but on Clear the right side turns solid. Show both side by side, then one is chosen.
- **Everything about 10 % bigger** (Look). Some words feel small. To decide: larger small words only, or everything. Sizes stay round numbers, so nothing gets blurry.
- **What makes an operating system really good** (Research). Research: what is good about other systems, and what should be taken over to our own taste.
- **Ghost Kitty for everybody** (Apps). When you are ready: a page to download it from, and packages for other systems.
- **Several windows of one app** (Desktop). Today a click on the dock only brings the window used last; Alt+Tab shows each window as a card. Idea: a small list above the icon with one row per window, a dot per window under the icon, and names that differ when two are called the same.
- **A calm separation inside menus, as in KDE** (Look). What works there: the part that tells you where you are is quieter and more solid than the part you act in. For us only where a window has two such parts, as the app menu’s search row, never on every menu.
- **Four ideas from the Ghostty study** (System). A sweep that lets memory run out at every place, kept as a lasting check. A check for the trap behind most of the faults found. A message when settings can’t be saved because the disk is full. All workarounds in one file.
- **Adobe programs** (Apps). Adobe makes nothing for Linux. We can’t promise that its programs run.
- **Arch or Fedora for the first release** (System). Open. Arch was chosen on 2026-12-23. Our desktop and apps would run on both; the packages, the installer and the way back would have to be made again.
- **A small firewall** (System). Nothing new gets in from outside. But it also stops printers, casting and nearby sharing until you allow them, so it needs a question window first. From the T3OS report.
- **A safe that keeps apps logged in** (System). Slack, Discord and VS Code lock their login with a secret key and ask the system to keep that key. Your website passwords are not part of it, Firefox keeps those itself. What I found: all apps ask in the same standard way, and KWallet, GNOME Keyring and a new one called oo7 all answer it. Your login password opens the safe, so normally you never see it. KDE is leaving its old way behind for this standard. Fedora plans to move its GNOME version to oo7, but oo7 is still young: its code calls itself 0.8 alpha. My advice: GNOME Keyring inside, because it has been used for many years. Only the password window is ours, for the rare moments it is needed. The same window also fits oo7, so we can move there later, and it takes the saved logins along. Do you agree with GNOME Keyring now, and oo7 once it has proven itself?
- **GitHub builds and gives out RyOS** (System). Each change is built and tested by GitHub, signed, and offered as an update in Settings. Costs nothing for public code. Waits for your go.

## Refine later (37)

Good enough for now. Another round comes later.

- **Ghost Kitty: a settings page** (Apps). What the settings file can say, in a window with switches and lists, for those who don’t want to write it.
- **Restart into another system** (System). The power menu offers the other systems on this computer, for example Fedora or Windows. First idea of 2 January: Restart restarts as always, and a small arrow on its row opens the other systems. Not sure yet, so it is looked at again before it is built.
- **An app asks for a picture of the whole screen** (Look). When an app wants the whole screen without you choosing, Linux asks you first, in a window that still looks like GTK and may open behind others. It should be ours.
- **Pre-alpha · Compare shadows, translucency and blur** (Look). Open a menu over Files with one row selected and the next under the pointer. Capture the same scene four ways. (1) Opaque, no shadows. (2) Opaque with close, carefully tuned shadows. (3) Subtle translucency with the same shadows. (4) Full blur and glass effects with the same shadows. Keep the layout, type, base colours and wallpaper fixed within each set. Repeat in light and dark over a light background, a dark one, a colourful photo and a busy pattern. Compare the four side by side. Can you read the quieter text, tell the two rows apart and see the menu edge at a glance? Record where each version fails and what, if anything, the effects improve over opaque surfaces with shadows.
- **Pre-alpha · Dark mode, and how strong blur and see-through are** (Look). The pictures of the Mac are the reference when there is doubt: how dark its greys are, how much shines through, how strong the blur is. Measured there, compared with ours side by side, then you choose. Inspiration from all systems, a copy of none.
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

## Later (38)

After the alpha.

- **A big study of everything that uses the network** (System). Comes before the two below. Which language is safest for it, what happens on a bad network, and above all how updates are signed and checked, so that a forged one never gets in. First test on 2 January: Zig’s own code accepts a forged website, while curl, Go and Rust refuse it. None of our programs use it.
- **The calendar syncs with Google and others** (Apps). After the network study. A small program of its own fetches the entries, and the calendar reads them. If the sync breaks, the calendar still opens.
- **Google Drive in Files** (Files). After the network study. Your Google Drive shows in the side list of Files, like a cloud drive in Windows. Only Google Drive for now.
- **Typing Chinese, Japanese and Korean** (System). These languages are written with a helper that turns several keys into one sign. Our window program doesn’t know such helpers yet, so they can’t be typed. Found on 2 January while the short words were built. Needed before people who write them can use RyOS.
- **After zui 0.5.0: three small things of 2 January** (System). The windows of our own apps get the darker ground of the colour Muted. The icons in Search get greyer with it. The list of files used lately is read and written in one place for all apps.
- **A line of your own on the lock screen** (Laptop). For example “If you find this laptop, please call…”. Together with the work on laptops.
- **Copy text out of a picture** (Apps). Mark a part of the screen and get the words in it. It belongs to the Screenshots app.
- **Speak instead of typing** (System). Hold a key and talk, and the words appear in any app, without the internet. First its speed on a computer of 2020 gets measured.
- **Windows in a row, moved to by a click** (Windows). A new window opens beside the others and never changes their size. A click in the dock slides to its window. Floating stays. It needs a page to click through first: eight questions are open.
- **All workspaces at a glance** (Windows). Super+W shows every workspace with its windows. For the beta. Shares its work with “All windows at a glance”.
- **True black for OLED screens** (Look). A third choice beside light and dark.
- **RyOS as a machine of parts** (System). Blur first, then one part after the other. Each part can be tried alone, replaced, or held at an older version. One part may run as a nightly while the rest stays stable. After the alpha.
- **See and install fonts** (Settings). Look at all fonts, try a sentence in them, install one with a click, remove it again. For the beta.
- **More for Files** (Files). A view by days, a terminal inside the window, folders on other computers and servers, tags, and comparing two folders.
- **GTK and Qt against zui** (Research). Point by point and measured: controls, text, languages, screen readers, drawing, memory. What RyOS needs of it, and what we leave out on purpose.
- **Our own small browser, for a quick search** (Apps). You type a question into Search. "Quick search" opens a small window with the answer, and Escape closes it. "Full search" opens your normal browser. To decide when we start: which engine draws the pages (we would not write one ourselves), and which search site it asks.
- **One shared zui for all our apps** (System). Today every app brings its own zui. First we measure what sharing would really save: the program code is only 1 to 6 MB per app, and fonts and pictures may take more. One shared copy also means one update fixes all apps, but a mistake in it reaches all of them too.
- **Settings that are still missing** (Settings). Ideas by Astra: Do not disturb and Night light at set times, arranging displays, switching between keyboard layouts, pointer size, sticky keys, forgetting a saved Wi-Fi network, and what closing the laptop does.
- **Take back “Don’t ask again”** (Settings). A list in Settings of the apps that may share the screen without asking. Until then: Stop sharing takes it back.
- **A short guide in every part** (System). One page in the folder of each part. Written while RyOS is cut into parts, which gets its own time after the alpha.
- **Nightly, beta and stable** (System). Three branches, once RyOS has reached beta. Everybody gets stable, and whoever likes can choose beta.
- **HDR** (Screen). Very bright and very dark at the same time, in films and games. First we read how KDE and GNOME do it. Also for zui.
- **Sharing to phones and computers nearby, like AirDrop** (Apps). Your word: start it when you feel RyOS is past pre-alpha. One app that is part of the system, for example "Share" on a file, a screenshot or something copied, a list of devices nearby, and a message with Accept when something comes in. If it speaks the same open language as LocalSend, every phone and computer with LocalSend can take part from the first day. To check when we start.
- **More than one monitor** (Screen). First in line here. Also monitors that run at different speeds, for example 144 Hz beside 60 Hz. Cases to test then, from the faults of another desktop: the last monitor is unplugged and no window may be lost; one is unplugged while its picture is on the way, or while it is filmed; another monitor comes on the same plug and needs its own size; an app is just asking about a monitor that goes.
- **Laptops** (Laptop). Battery sign, brightness keys, closing the lid, swiping with three fingers.
- **Turning the screen** (Screen)
- **Printing** (System)
- **Sleep that survives without power** (System). What is open is written to the disk, then the computer turns off fully.
- **Typing Chinese and Japanese** (Language)
- **RyOS in other languages** (Language)
- **Device manager** (System). Every part of the computer and what is plugged in, whether it works, and which driver it uses. System Monitor has a Hardware page already; whether it grows from there is open.
- **Touch screens** (Screen)
- **Help for people who see or hear less** (Settings). With it: making the whole screen larger.
- **Corners that do something** (Desktop). The mouse in a corner of the screen shows all windows, or locks it. Off unless you choose it.
- **Film the screen** (Apps). Record the screen or a part of it as a video.
- **Crop and turn pictures** (Apps). In the picture viewer, and saved.
- **More widgets for the bar** (Desktop). With a window of their own to choose them.
- **Firefox in the colours of RyOS** (Web). Only the colours.

## Research (22)

What was read, what came out of it, and what is still open.

- **Telegram thinks a screen reader is on** (Apps). It is Telegram’s own mistake, RyOS has nothing switched on. One click on “Disable” in that line ends it for good.
- **What people on Linux love, miss and complain about** (Research). 1 January 2027. People stay for a quiet computer that is theirs: no ads, no account, updates when they want, quick search, a way back. They leave over sleep, NVIDIA, two passwords, windows that don’t come back, and programs that only run on Windows. We have the quiet part and the way back. Ten points for us are under “To talk about”. It is built on forum posts, not on a count.
- **What people say about GTK, Qt and other libraries** (Research). 1 January 2027. The same question for what apps are built with. It belongs to zui, and its points are on zui’s own list.
- **KDE, read from end to end** (Research). 18 reports on KDE’s desktop. What we lacked was checked point by point, and most of it is built. Before each new piece I read its chapter.
- **KWin, Mutter, Hyprland, niri and River** (Research). How the big window programs work, above all with NVIDIA. ryo-cage is built on what we learned, with no line of theirs. Open: windows in a row, and watching their fixes on a news page.
- **oxwc, a small window program** (Research). 31 December. It showed one fault of our own: one app can use up all open files. That is under “To fix”. Its story also gave the cases to test with a second monitor.
- **T3OS** (Research). The way back after a bad update, the second kernel and the version number come from it. Open: the installer that looks before it erases, a test before installing, and five smaller ideas.
- **Omarchy** (Research). A ready-made Arch system. Only half read: install, repairs and hardware. Updates, everyday use and safety are still to be read. Open from it: the keyboard language chosen at installing has to reach the login screen too, files of an older version get repaired after an update, and the disk can be locked with a password. Read the rest before we build the installer.
- **COSMIC** (Research). A new desktop by System76. Ten ideas. Done since: letters of all languages in zui, our own window for opening files, real pop-up menus. Open: a friendly first start, typing Chinese and Japanese, remembering each monitor.
- **Bazaar and our app store** (Research). Not read yet. Our own store has a near-final design to click through since 27 December. Bazaar is read before it gets built.
- **Ghostty and kitty** (Research). Ghost Kitty is built on it. Seven faults found in our own apps on the way are fixed. Four ideas are open.
- **Letters: clearstem and Microsoft’s text library** (Research). Both confirm how zui draws letters. We take nothing of their code. If you want stronger letters, that is one number.
- **KDE’s new style system (Union)** (Research). One plain style file can give KDE apps our look. GTK takes nearly the same kind of file, so one list of our colours can feed both. It is under Refine later.
- **Atmos** (Research). We can’t use it directly. It has good ideas for Settings. The best one: a key that shows all shortcuts.
- **tokam.ac** (Research). Not read for RyOS yet.
- **Matcha and Android 7: the paper feel** (Research). 1 January 2027. Collected and measured, with a small demo. Only to talk about. See “A second style beside Glow”.
- **Haiku** (Research). One flat, quiet blue, tiny strong colours, everything at the edges. A reference for calm wallpapers and empty screens, not a new direction.
- **Pictures of the Mac** (Research). A collection of how its windows, menus and dock look. The folders and the curve of our corners came from there.
- **Colours by lutzvis** (Research). Ten of them are in Settings as colour sets. Their pictures are not ours, so RyOS never ships them.
- **Our papers on drawing** (Research). 24 December: blur, contrast, shadows, colour, sharp icons, safe use of the graphics card, and how to write questions and errors. All are used. The one on words is read before any text is written.
- **The checks of zui** (Research). 24 and 27 December, 1 January. Most faults are fixed. What is left is on zui’s own list.
- **What an AI said about our Settings, sounds and words** (Research). Astra’s missing settings are under “Later”. The sounds are in RyOS. Help with the words of messages waits for your go.
