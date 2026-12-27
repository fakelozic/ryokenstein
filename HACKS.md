# Where we leave the standard way

The rule: everything goes the standard way. Where that isn't enough, it is written down here: what we do, why, and what
would let us take it out again. What isn't on this list must not be in the code.

| What we do | Why | It can go when |
| --- | --- | --- |
| **Firefox: a window that changes its size waits until its page has the new size too** (`ryo-cage/src/pair.zig`), at most a moment. | Firefox draws its page as a part of its own, and sends frame and page one after the other. Seen as they come, the page jumps. | Firefox sends both together |
| **Four small messages of our own** between our panel, our Settings and ryo-cage: which part of a window is glass (`ryo_frost`), the list of windows and workspaces (`ryo_desk`), and whether the display can have a night light (`ryo_display`). Other apps don't need them and never have to know them. | The standard ones for this can't do all that the panel shows. | the standard ones can |
| **The panel takes the name `com.canonical.Unity` on the session bus** (`ryo-style/glow/src/loads.zig`) and listens to that old desktop's signal for progress. | It is the only way browsers and file managers tell any desktop how far a download is, and some stay silent when nobody has the name. KDE does the same. | there is a standard for it |
| **How RyOS knows that a start was good**: ryo-cage leaves an empty file, `ryo-on-screen`, in its runtime folder, and `ryo-back wait` looks for it once a second, for 100 seconds at most. | It was quick to build and does no harm: it only runs while the computer starts. | the login screen tells systemd itself that it is ready (`sd_notify`), which is the way systemd has for this |
| **KDE's programs get our colours under Breeze's name** (`ryo-style/glow/src/qt.zig`): two files, `BreezeDark.colors` and `BreezeLight.colors`, in a folder that is searched before the system's. | On any desktop but its own, KDE's library takes one of these two by name (`KColorSchemeManager`), whatever else is set. | it asks the portal, or lets a desktop name its own |
| **The panel sends KDE's signal for new icons** (`org.kde.KIconLoader.iconChanged`, `ryo-style/glow/src/looks_portal.zig`) when the colours change. | KDE's library reads its files once. Breeze takes the colours of menu bars from what was read, so in an open app they stayed as they were at its start. This signal is the one that has every app read them again; on KDE's own desktop a plugin does that. | Breeze reads the files again when the colours change |
