//! The line to the keeper of the clipboard (`ryo_clipboard_v1`, the part ../parts/clipboard): what it needs beside
//! `ext_data_control_v1`, and its own line to the shell. Only the two of them have that one, and whenever one of them
//! begins anew both get a new one.

const std = @import("std");
const more = @import("more");
const sys = @import("zui").os.sys;
const Client = @import("client.zig").Client;
const Server = @import("server.zig").Server;
const Request = @import("wire.zig").Request;
const op = @import("wire.zig").op;
const K = more.ryo_clipboard_v1;
const D = more.ryo_desk_v1;
const Allocator = std.mem.Allocator;

pub const Keeper = struct {
    client: *Client,
    id: u32,
    /// What it puts on the clipboard next may only fill an empty one.
    filling: bool = false,

    pub fn begin(c: *Client, id: u32) void {
        const v = c.server;
        // It may have asked twice: the newest counts.
        v.keeper = .{ .client = c, .id = id };
        join(v);
    }
    pub fn onKeeper(c: *Client, r: *Request) Allocator.Error!void {
        const v = c.server;
        const k = if (v.keeper) |*k| k else return;
        if (k.client != c or k.id != r.id) return;
        if (r.opcode == op(K, "destroy")) v.keeper = null;
        if (r.opcode == op(K, "filling")) k.filling = true;
    }

    /// An app wants nothing to be on the clipboard.
    pub fn emptied(k: *const Keeper) void {
        k.client.conn.send(K, k.id, .{ .emptied = .{} });
    }
};

/// Gives the shell and the keeper two ends of a new line, if both are there.
pub fn join(v: *Server) void {
    const k = v.keeper orelse return;
    const s = v.shell orelse return;
    // The panel of an older RyOS, for as long as an update lasts, doesn't know of this.
    if (s.version() < 14) return;
    const ends = sys.socketPair() catch return;
    k.client.conn.send(K, k.id, .{ .shell = .{ .line = @fromBackingInt(ends[0]) } });
    s.client.conn.send(D, s.id, .{ .clipboard = .{ .line = @fromBackingInt(ends[1]) } });
}
