//! Opt-in menu bridge. The active screen publishes named rows. A renderer can
//! select a row, but only the screen that published it can perform the action.
const std = @import("std");
const language = @import("../game/language.zig");
const Image = @import("../surrender/surrenderlib/srtexture.zig").Image;
const Action = @import("navigation.zig").Action;

pub const Kind = enum {
    page,
    action,
    adjust,
    field,
    binding,
    disabled,
    capture,
    heading,
    pub const script_name = "MenuRowKind";
};

pub const View = struct {
    pub const script_name = "MenuRow";
    id: []const u8,
    label: []const u8,
    value: []const u8,
    note: []const u8,
    kind: Kind,
    count: u32,
    revision: u32,
    selection: ?u32,
    preview_pending: bool,
    tabs: bool,
    browse: bool,
    reset_focus: bool,
    limit: u32,
    hold_seconds: u32,
    progress: f32,
};

// Scripts never borrow a screen's scratch buffers. Bound the copy and decode
// legacy game strings only when a value changes.
fn Line(comptime capacity: usize) type {
    return struct {
        bytes: [capacity]u8 = undefined,
        len: usize = 0,

        fn update(line: *@This(), words: []const u8) bool {
            if (std.mem.eql(u8, line.get(), words)) return false;
            var decoded: [capacity * language.max_utf8_bytes]u8 = undefined;
            const text = if (std.unicode.utf8ValidateSlice(words)) words else language.decode(&decoded, words[0..@min(capacity, words.len)]);
            var n = @min(capacity, text.len);
            if (n < text.len) while (n > 0 and text[n] & 0xc0 == 0x80) {
                n -= 1;
            };
            if (std.mem.eql(u8, line.get(), text[0..n])) return false;
            line.len = n;
            @memcpy(line.bytes[0..n], text[0..n]);
            return true;
        }
        pub fn get(line: *const @This()) []const u8 {
            return line.bytes[0..line.len];
        }
    };
}

// Allow a file name and a prefix that distinguishes it from a page action.
pub const id_room = 264;
const text_room = 256;
const Row = struct {
    id: Line(id_room) = .{},
    label: Line(192) = .{},
    value: Line(text_room) = .{},
    note: Line(384) = .{},
    kind: Kind = .action,
    limit: u32 = 0,

    fn update(r: *Row, id: []const u8, label: []const u8, value: []const u8, note: []const u8, kind: Kind, limit: u32) bool {
        var changed = r.kind != kind or r.limit != limit;
        r.limit = limit;
        r.kind = kind;
        changed = r.id.update(id) or changed;
        changed = r.label.update(label) or changed;
        changed = r.value.update(value) or changed;
        return r.note.update(note) or changed;
    }
};

pub const Panel = struct {
    // Allocate lazily, then reuse the high-water mark across frames. A session
    // without a skin allocates no rows, including when only the HUD is active.
    const max_rows = 512;
    allocator: std.mem.Allocator,
    owner: ?*const anyopaque = null,
    rows: std.ArrayList(Row) = .empty,
    count: usize = 0,
    revision: u32 = 0,
    /// One-based row chosen by the screen, independent of the renderer's focus.
    selection: ?u32 = null,
    /// Borrowed for this frame. The screen owns both the pixels and the cache.
    preview: ?*Image = null,
    preview_pending: bool = false,
    ready: bool = false,
    pending: bool = false,
    command: Line(id_room) = .{},
    target: Line(id_room) = .{},
    expected: Kind = .page,
    argument: Line(text_room) = .{},
    action: ?Action = null,
    back: bool = false,
    tabs: bool = false,
    browse: bool = false,
    reset_focus: bool = false,
    editing: bool = false,
    chars: Line(64) = .{},
    progress: f32 = 0,
    hold_seconds: u32 = 0,

    pub fn claimed(p: *Panel) ?*Panel {
        return if (p.owner != null) p else null;
    }

    pub fn reset(p: *Panel) void {
        p.rows.deinit(p.allocator);
        p.* = .{ .allocator = p.allocator };
    }

    pub fn hide(p: *Panel) void {
        p.preview = null;
        p.ready = false;
        p.pending = false;
        p.editing = false;
        p.chars.len = 0;
    }

    pub fn view(p: *const Panel, index: usize) ?View {
        if (!p.ready or index > p.count) return null;
        const r = &p.rows.items[index];
        return .{
            .id = r.id.get(),
            .label = r.label.get(),
            .value = r.value.get(),
            .note = r.note.get(),
            .kind = r.kind,
            .count = @intCast(p.count),
            .revision = p.revision,
            .selection = p.selection,
            .preview_pending = p.preview_pending,
            .tabs = p.tabs,
            .browse = p.browse,
            .reset_focus = p.reset_focus,
            .limit = r.limit,
            .progress = p.progress,
            .hold_seconds = p.hold_seconds,
        };
    }

    /// Reject ambiguous IDs rather than choosing the first match. Indices are
    /// for reading the current order only. A nil ID addresses the page.
    pub fn select(p: *Panel, id: ?[]const u8, action: Action, arg: ?[]const u8) bool {
        if (!p.ready or p.pending) return false;
        var selected: ?*const Row = null;
        if (id) |key| {
            if (key.len == 0 or key.len > id_room) return false;
            for (p.rows.items[1 .. p.count + 1]) |*r| {
                if (!std.mem.eql(u8, key, r.id.get())) continue;
                if (selected != null) return false;
                selected = r;
            }
        } else selected = &p.rows.items[0];
        const r = selected orelse return false;
        const allowed = switch (r.kind) {
            .page => action == .back or (p.tabs and (action == .previous_page or action == .next_page)),
            .adjust => action == .accept or action == .left or action == .right,
            .action, .field, .binding => action == .accept,
            .disabled, .heading, .capture => false,
        };
        if (!allowed or (r.kind == .field) != (arg != null)) return false;
        if (arg) |text| if (text.len > r.limit or !std.unicode.utf8ValidateSlice(text) or std.mem.findScalar(u8, text, 0) != null) return false;
        _ = p.command.update(r.id.get());
        _ = p.target.update(p.rows.items[0].id.get());
        _ = p.argument.update(arg orelse "");
        p.action = action;
        p.expected = r.kind;
        p.pending = true;
        return true;
    }

    fn publish(p: *Panel, index: usize, id: []const u8, label: []const u8, value: []const u8, note: []const u8, kind: Kind, limit: u32) bool {
        if (index > max_rows or id.len == 0 or id.len > id_room) return false;
        if (index == p.rows.items.len) {
            p.rows.append(p.allocator, .{}) catch {
                p.hide();
                p.owner = null;
                return false;
            };
        }
        if (p.rows.items[index].update(id, label, value, note, kind, limit)) p.revision +%= 1;
        return true;
    }

    /// Consume a selection once. Discard it if the destination has changed.
    pub fn begin(p: *Panel, id: []const u8, title: []const u8, note: []const u8) void {
        if (!p.pending or !std.mem.eql(u8, p.target.get(), id)) {
            p.action = null;
            p.command.len = 0;
        }
        p.back = p.action == .back;
        p.pending = false;
        p.tabs = false;
        p.reset_focus = false;
        p.browse = false;
        p.count = 0;
        p.selection = null;
        p.preview = null;
        p.preview_pending = false;
        p.hold_seconds = 0;
        p.progress = 0;
        p.ready = p.publish(0, id, title, "", note, .page, 0);
    }

    pub fn row(p: *Panel, id: []const u8, label: []const u8, value: []const u8, note: []const u8, kind: Kind) bool {
        return p.add(id, label, value, note, kind, if (kind == .field) text_room else 0);
    }

    pub fn field(p: *Panel, id: []const u8, label: []const u8, value: []const u8, note: []const u8, comptime limit: usize) bool {
        comptime std.debug.assert(limit <= text_room);
        return p.add(id, label, value, note, .field, limit);
    }

    fn add(p: *Panel, id: []const u8, label: []const u8, value: []const u8, note: []const u8, kind: Kind, limit: u32) bool {
        if (!p.ready or !p.publish(p.count + 1, id, label, value, note, kind, limit)) return false;
        p.count += 1;
        if (p.expected != kind or !std.mem.eql(u8, p.command.get(), id)) return false;
        p.command.len = 0;
        return kind != .field or p.argument.len <= limit;
    }
    pub fn button(p: *Panel, id: []const u8, label: []const u8, note: []const u8) bool {
        return p.row(id, label, "", note, .action);
    }
    pub fn quit(p: *Panel) ?bool {
        return p.question("quit", "Exit game?", "Close OpenReliant");
    }

    pub fn question(p: *Panel, id: []const u8, title: []const u8, note: []const u8) ?bool {
        p.begin(id, title, note);
        p.reset_focus = true;
        if (p.button("no", "No", note) or p.back) return false;
        if (p.button("yes", "Yes", note)) return true;
        return null;
    }
};

test "named selections survive a reorder but cannot cross a page, change type or activate twice" {
    var p: Panel = .{ .allocator = std.testing.allocator };
    defer p.reset();
    p.begin("modes", "Modes", "");
    _ = p.button("alpha", "First", "");
    _ = p.row("busy", "Wait", "", "", .disabled);
    try std.testing.expect(!p.select("busy", .accept, null));
    try std.testing.expect(!p.select("alpha", .left, null));
    try std.testing.expect(p.select("alpha", .accept, null));
    try std.testing.expect(!p.select("alpha", .accept, null));
    p.begin("modes", "Modes", "");
    try std.testing.expect(!p.button("beta", "Second", ""));
    try std.testing.expect(p.button("alpha", "First", ""));
    try std.testing.expect(p.select("alpha", .accept, null));
    p.begin("modes", "Modes", "");
    try std.testing.expect(!p.field("alpha", "Name", "", "", 4));
    try std.testing.expect(!p.select("alpha", .accept, "Excess"));
    try std.testing.expect(!p.select("alpha", .accept, null));
    try std.testing.expect(p.select("alpha", .accept, "Test"));
    p.begin("quit", "Quit", "");
    try std.testing.expect(!p.row("alpha", "Name", "", "", .field));
    _ = p.button("alpha", "Duplicated", "");
    try std.testing.expect(!p.select("alpha", .accept, "Test"));
}

test "idle pages reuse storage and only changed content invalidates cached rows" {
    var p: Panel = .{ .allocator = std.testing.allocator };
    defer p.reset();
    try std.testing.expectEqual(0, p.rows.capacity);
    p.begin("options", "Options", "");
    _ = p.button("audio", "Audio", "");
    const revision = p.revision;
    const capacity = p.rows.capacity;
    for (0..1000) |_| {
        p.begin("options", "Options", "");
        _ = p.button("audio", "Audio", "");
    }
    try std.testing.expectEqual(revision, p.revision);
    try std.testing.expectEqual(capacity, p.rows.capacity);
    p.begin("options", "Options", "");
    _ = p.button("audio", "Sound", "");
    try std.testing.expect(p.revision != revision);
    p.hide();
    try std.testing.expect(!p.select("audio", .accept, null));
}
