//! What the ships' jumps show, as the host sends it with each view. The jump orders run on the
//! host alone, so a joined pilot's machine takes each jump's step from here and shows it through
//! the jump's own code (`jump.mirror`).
const std = @import("std");
const game = @import("openreliant").engine.game;
const wire = @import("wire.zig");
const Page = @This();

const Shown = game.jump.Shown;

/// How many ships' jumps a page holds: a crew and its wing jumping together. Past it, the ships in
/// the last slots go without, as `jump.capture` takes the pilots' ships first.
pub const most = 32;
const entry_capacity = @sizeOf(u16) + 2 + @sizeOf(f32) + 3 * @sizeOf(f32) + @sizeOf(wire.Facing);
pub const capacity = @sizeOf(u32) + 1 + most * entry_capacity;

tick: u32,
jumps: [most]Shown = undefined,
count: u8 = 0,

pub fn items(page: *const Page) []const Shown {
    return page.jumps[0..page.count];
}

pub fn capture(all: *const game.create.Objects, tick: u32) Page {
    var page: Page = .{ .tick = tick };
    page.count = @intCast(game.jump.capture(all, &page.jumps).len);
    return page;
}

pub fn write(page: *const Page, writer: *std.Io.Writer) !void {
    try writer.writeInt(u32, page.tick, .little);
    try writer.writeByte(page.count);
    for (page.items()) |jump| {
        try writer.writeInt(u16, jump.slot, .little);
        try writer.writeByte(@backingInt(jump.way));
        try writer.writeByte(jump.step);
        try wire.writeFloat(writer, jump.progress);
        try wire.writePlace(writer, jump.place);
    }
}

pub fn read(reader: *std.Io.Reader) !Page {
    var page: Page = .{ .tick = try reader.takeInt(u32, .little), .count = try reader.takeByte() };
    if (page.tick == 0 or page.count > most) return error.InvalidJumpPage;
    for (page.jumps[0..page.count]) |*jump| {
        const slot = try reader.takeInt(u16, .little);
        if (slot >= game.gameobj.max_objects) return error.InvalidJumpPage;
        const way = std.enums.fromInt(game.jump.Way, try reader.takeByte()) orelse return error.InvalidJumpPage;
        const step = try reader.takeByte();
        jump.* = .{ .slot = slot, .way = way, .step = step, .progress = try wire.readFloat(reader), .place = try wire.readPlace(reader) };
    }
    return page;
}

test "a jump page carries each jump's step to the machine that draws it" {
    var page: Page = .{ .tick = 6, .count = 2 };
    page.jumps[0] = .{ .slot = 3, .way = .in, .step = 2, .progress = 0.25, .place = .{ .position = .{ 1, -2, 3 } } };
    page.jumps[1] = .{ .slot = 40, .way = .out, .step = 4, .progress = 0.5, .place = .{ .position = .{ 0, 0, 7 } } };
    var buffer: [wire.capacity]u8 = undefined;
    const received = (try wire.Message.decode(try (wire.Message{ .jump_page = page }).encode(&buffer))).jump_page;
    try std.testing.expectEqual(page.tick, received.tick);
    try std.testing.expectEqual(page.count, received.count);
    for (page.items(), received.items()) |sent, got| {
        try std.testing.expectEqual(sent.slot, got.slot);
        try std.testing.expectEqual(sent.way, got.way);
        try std.testing.expectEqual(sent.step, got.step);
        try std.testing.expectEqual(sent.progress, got.progress);
        try std.testing.expectEqual(sent.place.position, got.place.position);
    }

    // A page naming more jumps than it holds is refused.
    var writer: std.Io.Writer = .fixed(&buffer);
    try page.write(&writer);
    buffer[@sizeOf(u32)] = most + 1;
    var reader: std.Io.Reader = .fixed(writer.buffered());
    try std.testing.expectError(error.InvalidJumpPage, read(&reader));
}
