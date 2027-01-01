//! Finding, reading and writing pictures, without showing them.

/// An icon's file by its name, as the icon themes say.
pub const theme = @import("icon_theme.zig");
/// The apps' own pictures, drawn at the size asked for.
pub const icons = @import("icons.zig");
/// Pictures that apps name in messages: a file, or a name.
pub const named = @import("named.zig");
/// Writes a picture as a PNG, quickly.
pub const write = @import("write.zig");
/// Reads every kind of PNG there is.
pub const png = @import("png.zig");
/// Reads a picture of somebody's own: PNG, JPEG or WebP.
pub const photo = @import("photo.zig");
/// Keeps a copy of one, as a wallpaper or as a person's picture.
pub const keep = @import("keep.zig");

test {
    _ = named.ico;
    _ = theme;
    _ = icons;
    _ = named;
    _ = write;
    _ = png;
    _ = photo;
    _ = keep;
}
