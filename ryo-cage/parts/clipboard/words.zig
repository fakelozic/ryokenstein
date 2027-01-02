//! What `ryo-clipboard` says to the shell, and can be asked: the list of what was copied. Passwords and private things are
//! in it, so these words go over a line that only the two of them have (`ryo_clipboard_v1.shell`), never over a socket with
//! a name. Who shows the list, and how something gets into the app in use, is the shell's.

/// What it calls itself, for who pings it.
pub const name = "clipboard";

/// No list is longer, whatever is chosen.
pub const most_things = 500;
/// So much of a text is told: more than the lines of a list ever hold.
pub const most_shown = 400;
/// Nothing is longer that is looked for.
pub const most_sought = 400;
/// A preview is kept in this shape, twice as fine: a wide screenshot fills it. Whoever asks for another gets it fitted in.
pub const preview_wide = 255;
pub const preview_high = 84;
/// No preview is asked for larger than this, in dots each way.
pub const most_px = 2048;

/// Their numbers are in the files too: new ones come last.
pub const What = enum(u8) { text, files, picture };

pub const Thing = struct {
    number: u64,
    /// When it was copied: seconds since 1970.
    at: i64,
    what: What,
    /// Its beginning. Empty for a picture.
    words: []const u8 = "",
    /// The text is a colour, and nothing else.
    color: ?u24 = null,
    /// The dots of a picture, and whether it has a preview. One that is too large has none.
    w: u32 = 0,
    h: u32 = 0,
    preview: bool = false,
};

pub const Said = union(enum) {
    /// What was asked for, the newest first. Then `done`. Said anew, and in whole, when something changes.
    thing: Thing,
    /// The answer to the question with this number is whole. Without words all things were meant.
    done: struct { question: u32 },
    /// Some rows of a preview, from the top: base64, four bytes for each dot (blue, green, red, and how solid it is).
    preview: struct { number: u64, w: u32, h: u32, y: u32, dots: []const u8 },
    /// It can't be shown.
    blank: struct { number: u64 },
    /// It is on the clipboard now: whoever pastes gets it.
    there: struct { number: u64 },
};

pub const Asked = union(enum) {
    /// What the person wants. Before it is said nothing is read, and nothing kept.
    choices: Choices,
    /// From now on the list is told, what has these words in it, until `closed`.
    find: struct { question: u32, words: []const u8 = "" },
    closed,
    /// One preview of this size. The next one is asked for when this one is there.
    look: struct { number: u64, w: u32, h: u32 },
    /// Puts it on the clipboard.
    choose: struct { number: u64 },
    /// Takes it out of the list, and off the clipboard.
    remove: struct { number: u64 },
};

pub const Choices = struct {
    /// There is a list.
    on: bool = false,
    /// It is still there after the computer was off.
    stay: bool = false,
    most: u16 = 100,
    pictures: bool = false,
    /// Also what a password manager says is a secret.
    secrets: bool = false,
    /// How often the person emptied it: another number than the last time empties it.
    cleared: u64 = 0,
};
