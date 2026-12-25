//! Everyday words for what kind of an app it is (the Categories of its .desktop file).
const std = @import("std");
const kinds = [_][2][]const u8{
    .{ "WebBrowser", "browser internet web" },
    .{ "Email", "mail email inbox" },
    .{ "InstantMessaging", "chat messages messenger" },
    .{ "FileManager", "files folders explorer" },
    .{ "TerminalEmulator", "terminal console command line cmd shell" },
    .{ "TextEditor", "text editor notes" },
    .{ "Archiving", "archive zip unzip rar 7z tar compress extract" },
    .{ "Calculator", "calculator math" },
    .{ "Calendar", "calendar dates" },
    .{ "Clock", "clock alarm timer" },
    .{ "Photography", "photos pictures images" },
    .{ "RasterGraphics", "paint draw photo picture image editor" },
    .{ "VectorGraphics", "draw drawing" },
    .{ "Music", "music songs audio" },
    .{ "Player", "player music video film movies" },
    .{ "AudioVideoEditing", "edit cut audio video" },
    .{ "Recorder", "record screen recording" },
    .{ "WordProcessor", "word document letter" },
    .{ "Spreadsheet", "spreadsheet table excel" },
    .{ "Presentation", "presentation slides powerpoint" },
    .{ "Monitor", "task manager processes cpu memory" },
    .{ "Game", "games play" },
    .{ "PackageManager", "app store software install" },
    .{ "IDE", "programming code development" },
    .{ "Settings", "settings preferences options control panel" },
};
/// Their words, each with a blank before it.
pub fn of(a: std.mem.Allocator, categories: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.tokenizeScalar(u8, categories, ';');
    while (it.next()) |c| for (kinds) |k| if (std.mem.eql(u8, c, k[0])) try out.print(a, " {s}", .{k[1]});
    return out.items;
}

test "a kind of app brings its everyday words" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings(" files folders explorer", try of(arena.allocator(), "Qt;KDE;System;FileTools;FileManager;"));
    try std.testing.expectEqualStrings("", try of(arena.allocator(), "Qt;Utility"));
}

/// A few large groups, for a folder of apps for example.
pub const Kind = enum {
    games,
    chat,
    internet,
    media,
    graphics,
    office,
    development,
    tools,
    other,

    /// The most telling one: a chat app is one of the internet too.
    pub fn of(categories: []const u8) Kind {
        const words = [_]struct { []const u8, Kind }{
            .{ "Game", .games },
            .{ "InstantMessaging", .chat },
            .{ "Chat", .chat },
            .{ "Development", .development },
            .{ "AudioVideo", .media },
            .{ "Audio", .media },
            .{ "Video", .media },
            .{ "Graphics", .graphics },
            .{ "Office", .office },
            .{ "Network", .internet },
            .{ "Settings", .tools },
            .{ "System", .tools },
            .{ "Utility", .tools },
        };
        for (words) |w| {
            var has = std.mem.tokenizeAny(u8, categories, "; ");
            while (has.next()) |q| if (std.mem.eql(u8, q, w[0])) return w[1];
        }
        return .other;
    }
};

test "an app belongs to the group that tells most" {
    const t = std.testing;
    try t.expectEqual(.chat, Kind.of("Network;InstantMessaging;"));
    try t.expectEqual(.internet, Kind.of("GTK;Network;WebBrowser"));
    try t.expectEqual(.tools, Kind.of("Qt;KDE;Utility;"));
    try t.expectEqual(.other, Kind.of("Gamer;X-Video"));
}
