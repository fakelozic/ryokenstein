//! What `ryo-notify` says and can be asked: the messages of apps that nobody is done with yet, and what somebody did
//! with them. What shows for a moment, for how long and how it looks is the shell's.

/// The name of its socket.
pub const name = "notify";

/// So many are kept. The app with the most loses its oldest first.
pub const most = 100;
pub const most_actions = 8;
/// No picture is larger: it has to fit into a line.
pub const most_px = 108;
/// The part's own numbers end here. Above it a shell counts what is only its own.
pub const last_id = 0x7fff_ffff;

pub const Urgency = enum { low, normal, critical };
/// What of a message the lock screen may show, as its app wishes: all of it, only that there is one, or nothing.
pub const OnLock = enum { all, count, nothing };
/// Why one is gone.
pub const Why = enum { expired, dismissed, closed };

pub const Note = struct {
    id: u32,
    /// The app it is from: the name of its .desktop file, or what it calls itself (`foreign`).
    app: []const u8,
    name: []const u8 = "",
    /// The app's own picture, or, of a stranger, only what it told us: a name or a file.
    icon: []const u8 = "",
    foreign: bool = false,
    title: []const u8 = "",
    body: []const u8 = "",
    /// How the words look: "12:1,40:0" is bold up to byte 12, then plain up to 40 (`markup.Look` as a number).
    marks: []const u8 = "",
    /// Where its links lead, each on a line.
    links: []const u8 = "",
    /// What it is about: a face, a cover. `picture`: it was said just before (`Said.picture`).
    picture: bool = false,
    picture_file: []const u8 = "",
    /// A click on it tells the app something. Otherwise it only brings the app to the front.
    click: bool = false,
    /// What its buttons say, each on a line. They are pressed by number.
    buttons: []const u8 = "",
    /// It can be answered: what stands in the empty field, and on its button.
    reply: ?[]const u8 = null,
    send: []const u8 = "Send",
    urgency: Urgency = .normal,
    /// Only for the moment: never in a list.
    transient: bool = false,
    /// It stays after something of it was pressed.
    resident: bool = false,
    /// It tells how far something is: news of it don't show again.
    progress: bool = false,
    /// It makes no sound: its app said so, or makes its own.
    silent: bool = false,
    /// The sound its app wants for it: a name of the sound themes, or a file.
    sound: []const u8 = "",
    sound_file: []const u8 = "",
    /// So long it wants to be shown, in thousandths of a second. -1: as the shell likes. 0: until it is closed.
    expire: i32 = -1,
    /// Seconds since 1970.
    at: i64 = 0,
    on_lock: OnLock = .all,
    /// It wants to be in the list only.
    listed: bool = false,
    unread: bool = true,
    /// No shell has done anything with it yet.
    fresh: bool = false,
    /// It was at the edge of the screen when the last shell ended.
    up: bool = false,
    /// It is a shell's own (`Asked.post`): its sign, and whether it only says what became of something asked for.
    sign: []const u8 = "",
    answers: bool = false,
    /// The number this shell gave it, if it was this shell.
    mine: u32 = 0,
};

pub const Said = union(enum) {
    /// Told once to each shell, and again when it says something else: the oldest first, and a new one always last.
    note: Note,
    /// Before the message it belongs to, `px` high and wide: base64, four bytes for each point (blue, green, red, and
    /// how solid it is).
    picture: struct { px: u16, points: []const u8 },
    /// Every message there is, by its number. Whatever isn't among them is gone. So many apps want it quiet. Then `done`.
    there: struct { id: u32 },
    hush: struct { apps: u16 },
    done,
    /// The sender of what was pressed is gone: its window has to be brought by somebody else.
    nobody: struct { app: []const u8 },
};

pub const Asked = union(enum) {
    /// From now on all that is said is heard, with pictures of this size. Before it nothing is told: messages are private.
    hear: struct { px: u16 },
    /// It is at the edge of the screen, or not any more.
    shown: struct { id: u32, up: bool },
    /// Nobody has to be told of it any more.
    seen: struct { id: u32 },
    /// A button of it, or the message itself. `go`: then its window is to come to the front. With `token` it may.
    press: struct { id: u32, button: ?u8, go: bool, token: ?[]const u8 },
    reply: struct { id: u32, words: []const u8 },
    close: struct { id: u32, why: Why },
    /// Whether no message shows now. Apps can ask for it.
    quiet: struct { on: bool },
    /// What apps wished for doesn't count any more.
    loud,
    /// The shell showed one of its own for a moment. It isn't kept, but it can be turned off like those of any app.
    sent: struct { app: []const u8 },
    /// One of the shell's own, to be kept among the others.
    post: struct { mine: u32, app: []const u8, sign: []const u8, title: []const u8, body: []const u8 = "", urgency: Urgency = .normal, answers: bool = false },
};
