//! What the tunnels of the fixed gates and of the warping ships show, as the host sends it with
//! each view. The gates' and the warps' orders run on the host alone, so a joined pilot's machine
//! takes the tunnels' looks from here and shows them through the gates' own code
//! (`wgate.Gates.show`). The page also names the pilots riding the worm between two gates, and the
//! Rippers' beams (`airipper.Rippers.show`).
const std = @import("std");
const game = @import("openreliant").engine.game;
const wire = @import("wire.zig");
const Page = @This();

const Shown = game.wgate.Shown;
/// How many tunnels a page holds: a mission's fixed gates and a wing and its carrier warping at
/// once.
pub const most = 20;
const entry_capacity = @sizeOf(u16) + 2 + @sizeOf(i32) + 3 * @sizeOf(f32) + @sizeOf(f32) + (1 + @sizeOf(f32)) + 4 * @sizeOf(f32) + Shown.most_cut * @sizeOf(u16);
/// How many Rippers' beams a page holds.
pub const most_tethers = 8;
const tether_capacity = 1 + @sizeOf(u32) + 2 * @sizeOf(u16) + @sizeOf(f32);
pub const capacity = @sizeOf(u8) + @sizeOf(u32) + 3 + most * entry_capacity + most_tethers * tether_capacity;

tick: u32,
/// The pilots whose ships ride the worm between two gates (`wgate.Gates.riders`).
riders: u8 = 0,
tunnels: [most]Shown = undefined,
count: u8 = 0,
/// The Rippers' beams the host's game frame showed (`airipper.Rippers.capture`).
tethers: [most_tethers]game.airipper.Shown = undefined,
tether_count: u8 = 0,

/// What an entry carries besides what every one does.
const Has = packed struct(u8) {
    wiped: bool,
    flashes: bool,
    cut: u3,
    reserved: u3 = 0,
};

const WarpFlags = packed struct(u8) {
    shown: bool,
    capital: bool,
    reserved: u6 = 0,
};

pub fn items(page: *const Page) []const Shown {
    return page.tunnels[0..page.count];
}

pub fn shownTethers(page: *const Page) []const game.airipper.Shown {
    return page.tethers[0..page.tether_count];
}

pub fn capture(gates: *const game.wgate.Gates, rippers: *const game.airipper.Rippers, all: *const game.create.Objects, tick: u32) Page {
    var page: Page = .{ .tick = tick, .riders = game.wgate.Gates.riders(all) };
    page.count = @intCast(gates.capture(all, &page.tunnels).len);
    page.tether_count = @intCast(rippers.capture(&page.tethers).len);
    return page;
}

/// Whether the page shows anything.
pub fn active(page: *const Page) bool {
    return page.count != 0 or page.riders != 0 or page.tether_count != 0;
}

pub fn write(page: *const Page, writer: *std.Io.Writer) !void {
    try writer.writeInt(u32, page.tick, .little);
    try writer.writeByte(page.riders);
    try writer.writeByte(page.count);
    for (page.items()) |entry| {
        var cut: u3 = 0;
        for (entry.cut) |ship| {
            if (ship != null) cut += 1;
        }
        try writer.writeInt(u16, entry.slot, .little);
        try writer.writeByte(@intCast(@backingInt(entry.kind)));
        if (entry.kind == .warp) {
            const warp = entry.warp orelse return error.InvalidGatesPage;
            try writer.writeByte(@backingInt(warp.order));
            try writer.writeByte(warp.step);
            try writer.writeByte(@bitCast(WarpFlags{ .shown = warp.shown, .capital = warp.capital }));
            try writeFloat(writer, warp.progress);
            for (@as([3]f32, warp.place.position)) |axis| try writeFloat(writer, axis);
            for (wire.packFacing(warp.place.orientation)) |angle| try writer.writeInt(i16, angle, .little);
            try writeFloat(writer, warp.deeper);
            try writeFloat(writer, warp.size);
            continue;
        }
        try writer.writeByte(@bitCast(Has{ .wiped = entry.wiped != null, .flashes = entry.flashes != null, .cut = cut }));
        try writer.writeInt(i32, entry.made_at, .little);
        for (@as([3]f32, entry.at)) |axis| try writeFloat(writer, axis);
        try writeFloat(writer, entry.scale);
        if (entry.wiped) |wiped| {
            try writer.writeByte(@backingInt(wiped.look));
            try writeFloat(writer, wiped.portion);
        }
        if (entry.flashes) |flashes| for (flashes) |look| {
            try writeFloat(writer, look.half);
            try writeFloat(writer, look.shade);
        };
        for (entry.cut) |ship| if (ship) |index| try writer.writeInt(u16, index, .little);
    }
    try writer.writeByte(page.tether_count);
    for (page.shownTethers()) |tether| {
        try writer.writeByte(tether.place);
        try writer.writeInt(u32, tether.serial, .little);
        try writer.writeInt(u16, tether.ripper, .little);
        try writer.writeInt(u16, tether.pod orelse no_pod, .little);
        try writeFloat(writer, tether.solid);
    }
}

/// How a set of beams that reaches for no pod names its pod.
const no_pod = std.math.maxInt(u16);

pub fn read(reader: *std.Io.Reader) !Page {
    var page: Page = .{ .tick = try reader.takeInt(u32, .little), .riders = try reader.takeByte(), .count = try reader.takeByte() };
    if (page.tick == 0 or page.count > most) return error.InvalidGatesPage;
    for (page.tunnels[0..page.count]) |*entry| {
        const slot = try reader.takeInt(u16, .little);
        if (slot >= game.gameobj.max_objects) return error.InvalidGatesPage;
        const kind: game.wgate.Kind = switch (try reader.takeByte()) {
            @backingInt(game.wgate.Kind.warp) => .warp,
            @backingInt(game.wgate.Kind.proto) => .proto,
            @backingInt(game.wgate.Kind.advanced) => .advanced,
            else => return error.InvalidGatesPage,
        };
        if (kind == .warp) {
            const order = std.enums.fromInt(game.wgate.warp_orders.Order, try reader.takeByte()) orelse return error.InvalidGatesPage;
            const step = try reader.takeByte();
            const flags: WarpFlags = @bitCast(try reader.takeByte());
            if (flags.reserved != 0) return error.InvalidGatesPage;
            const progress = try readFloat(reader);
            var position: [3]f32 = undefined;
            for (&position) |*axis| axis.* = try readFloat(reader);
            var angles: wire.Facing = undefined;
            for (&angles) |*angle| angle.* = try reader.takeInt(i16, .little);
            entry.* = .{ .slot = slot, .kind = .warp, .made_at = 0, .at = @splat(0), .warp = .{
                .order = order,
                .step = step,
                .progress = progress,
                .place = .{ .position = position, .orientation = wire.unpackFacing(angles) },
                .shown = flags.shown,
                .capital = flags.capital,
                .deeper = try readFloat(reader),
                .size = try readFloat(reader),
            } };
            continue;
        }
        const has: Has = @bitCast(try reader.takeByte());
        if (has.reserved != 0 or has.cut > Shown.most_cut) return error.InvalidGatesPage;
        entry.* = .{ .slot = slot, .kind = kind, .made_at = try reader.takeInt(i32, .little), .at = undefined };
        var at: [3]f32 = undefined;
        for (&at) |*axis| axis.* = try readFloat(reader);
        entry.at = at;
        entry.scale = try readFloat(reader);
        if (has.wiped) {
            const look = std.enums.fromInt(game.wgate.tunnel.Wipe, try reader.takeByte()) orelse return error.InvalidGatesPage;
            entry.wiped = .{ .look = look, .portion = try readFloat(reader) };
        }
        if (has.flashes) {
            var flashes: [2]game.wgate.tunnel.Square.Look = undefined;
            for (&flashes) |*look| look.* = .{ .half = try readFloat(reader), .shade = try readFloat(reader) };
            entry.flashes = flashes;
        }
        for (entry.cut[0..has.cut]) |*ship| {
            const index = try reader.takeInt(u16, .little);
            if (index >= game.gameobj.max_objects) return error.InvalidGatesPage;
            ship.* = index;
        }
    }
    page.tether_count = try reader.takeByte();
    if (page.tether_count > most_tethers) return error.InvalidGatesPage;
    for (page.tethers[0..page.tether_count]) |*tether| {
        const place = try reader.takeByte();
        if (place >= game.airipper.capacity) return error.InvalidGatesPage;
        const serial = try reader.takeInt(u32, .little);
        const ripper = try reader.takeInt(u16, .little);
        const pod = try reader.takeInt(u16, .little);
        if (ripper >= game.gameobj.max_objects or (pod != no_pod and pod >= game.gameobj.max_objects)) return error.InvalidGatesPage;
        tether.* = .{ .place = place, .serial = serial, .ripper = ripper, .pod = if (pod == no_pod) null else pod, .solid = try readFloat(reader) };
    }
    return page;
}

fn writeFloat(writer: *std.Io.Writer, value: f32) !void {
    try writer.writeInt(u32, @bitCast(value), .little);
}

fn readFloat(reader: *std.Io.Reader) !f32 {
    const value: f32 = @bitCast(try reader.takeInt(u32, .little));
    if (!std.math.isFinite(value)) return error.InvalidGatesPage;
    return value;
}

test "a gates page carries each tunnel's look to the machine that draws it" {
    var page: Page = .{ .tick = 4, .riders = 0b10, .count = 2 };
    page.tunnels[0] = .{ .slot = 9, .kind = .advanced, .made_at = 30, .at = .{ 1, 2, 3 } };
    page.tunnels[1] = .{
        .slot = 12,
        .kind = .proto,
        .made_at = -5,
        .at = .{ 0, 0, 7 },
        .scale = 0.5,
        .wiped = .{ .portion = 0.25, .look = .fading },
        .flashes = .{ .{ .half = 100, .shade = 0.3 }, .{ .half = 2, .shade = 0.7 } },
        .cut = .{ 3, 40, null, null },
    };
    page.tether_count = 2;
    page.tethers[0] = .{ .place = 3, .serial = 70000, .ripper = 20, .pod = 21, .solid = 0.5 };
    page.tethers[1] = .{ .place = 4, .serial = 1, .ripper = 22, .pod = null, .solid = 1 };
    var buffer: [wire.capacity]u8 = undefined;
    const received = (try wire.Message.decode(try (wire.Message{ .gates_page = page }).encode(&buffer))).gates_page;
    try std.testing.expectEqual(page.tick, received.tick);
    try std.testing.expectEqual(page.riders, received.riders);
    try std.testing.expectEqualDeep(page.items(), received.items());
    try std.testing.expectEqualDeep(page.shownTethers(), received.shownTethers());

    // A warp tunnel carries its ship's order and step, and where it stands.
    var warping: Page = .{ .tick = 5, .count = 1 };
    warping.tunnels[0] = .{ .slot = 2, .kind = .warp, .made_at = 0, .at = @splat(0), .warp = .{
        .order = .in,
        .step = 2,
        .progress = 0.5,
        .place = .{ .position = .{ 10, 20, 30 } },
        .shown = true,
        .capital = true,
        .deeper = 15000,
        .size = 700,
    } };
    const warped = (try wire.Message.decode(try (wire.Message{ .gates_page = warping }).encode(&buffer))).gates_page;
    const sent = warping.tunnels[0].warp.?;
    const got = warped.tunnels[0].warp.?;
    try std.testing.expectEqual(sent.order, got.order);
    try std.testing.expectEqual(sent.step, got.step);
    try std.testing.expectEqual(sent.progress, got.progress);
    try std.testing.expectEqual(sent.place.position, got.place.position);
    try std.testing.expectEqual(sent.shown, got.shown);
    try std.testing.expectEqual(sent.capital, got.capital);
    try std.testing.expectEqual(sent.deeper, got.deeper);
    try std.testing.expectEqual(sent.size, got.size);

    // A page naming more tunnels than it holds is refused.
    var writer: std.Io.Writer = .fixed(&buffer);
    try page.write(&writer);
    buffer[@sizeOf(u32) + 1] = most + 1;
    var reader: std.Io.Reader = .fixed(writer.buffered());
    try std.testing.expectError(error.InvalidGatesPage, read(&reader));
}
