//! What `ryo-music` says and can be asked: the song that is playing, and whose.

const line = @import("line");

pub const Song = struct {
    /// What the player calls itself: "Spotify".
    player: line.Short(80) = .{},
    title: line.Short(240) = .{},
    artist: line.Short(240) = .{},
    /// Its picture, a file on this computer. What lies on the internet isn't fetched.
    art: line.Short(1024) = .{},
    playing: bool = false,
    /// Whether it can be stopped and go on, and whether there is another one after it.
    can: bool = false,
    next: bool = false,
};

/// The song, if there is one, and then `done`. Again whenever something is different.
pub const Said = union(enum) { song: Song, done };

/// Goes on, or stops; and the next song. Both are for the song that was told last.
pub const Asked = union(enum) { toggle, next };
