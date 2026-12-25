//! What `ryo-chime` can be asked. It says nothing: whoever asks doesn't wait for a sound.

const line = @import("line");

pub const Play = struct {
    /// What happened, in the words of the freedesktop sound names: "message-new-instant", "audio-volume-change".
    /// The theme knows the file. An app can name what it likes; what no theme knows is silent.
    name: line.Name = .{},
    /// The theme it is looked for in first. The one every theme falls back to is `freedesktop`.
    theme: line.Name = .{},
    /// A sound file of an app, with its whole path. It goes before the name.
    file: line.Short(1024) = .{},
    /// How loud, in the steps of a volume slider: 100 is as it was recorded, 0 is nothing.
    loud: u8 = 100,
    /// It is cut off after so many thousandths of a second. 0: it is played to its end.
    long: u16 = 0,
    /// When it was asked for, by the clock that only goes up, in nanoseconds: a sound that comes late is worse than
    /// none. 0: now, for people who ask by hand.
    at: u64 = 0,
};

pub const Asked = union(enum) { play: Play };
