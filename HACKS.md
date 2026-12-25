# Where we leave the standard way

The rule: everything goes the standard way. Where that isn't enough, it is written down here: what we do, why, and what
would let us take it out again. What isn't on this list must not be in the code.

| What we do | Why | It can go when |
| --- | --- | --- |
| **Every app without a title bar of ours hears that something lies at all four of its sides** (`tiled_left` and so on, `ryo-cage/src/window.zig`, `configure`), also when it lies free. | Round corners and shadows are ours. An app that rounds its own corners too leaves holes in them: Firefox did. The message is a standard one and says "draw no shadow and nothing else around you", but it is meant for windows side by side. Hyprland sends it to every window, niri if a person wants no frames from apps. | there is a standard message for "the corners are mine" |
| **Firefox: a window that changes its size waits until its page has the new size too** (`ryo-cage/src/pair.zig`), at most a moment. | Firefox draws its page as a part of its own, and sends frame and page one after the other. Seen as they come, the page jumps. | Firefox sends both together |
| **Three small messages of our own** between our panel and ryo-cage: which part of a window is glass (`ryo_frost`), and the list of windows and workspaces (`ryo_desk`). Other apps don't need them and never have to know them. | The standard ones for this can't do all that the panel shows. | the standard ones can |
