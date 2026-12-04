//! Bounded views of mission objects. A page covers the same slots for the whole session.
const std = @import("std");
const engine = @import("openreliant").engine;
const game = engine.game;
const wire = @import("wire.zig");
const Page = @This();

pub const Mask = u16;
pub const width = @bitSizeOf(Mask);
pub const count = std.math.divCeil(usize, game.gameobj.max_objects, width) catch unreachable;
pub const capacity = @sizeOf(u8) + @sizeOf(u32) + @sizeOf(i32) + @sizeOf(u8) + @sizeOf(Mask) + width * Pose.capacity;

tick: u32,
/// The host's mission clock at the step the page was taken, which the client's tracks keep their
/// steps by.
clock: i32 = 0,
number: u8,
objects: [width]?Pose = @splat(null),

pub const Pose = struct {
    const capacity = @sizeOf(u32) + @sizeOf(u16) + 9 * @sizeOf(f32) + @sizeOf(wire.Facing) + @sizeOf(u8);
    reuse: u32,
    kind: game.gameobj.Type,
    position: [3]f32,
    angles: wire.Facing,
    /// The object's velocity and its turn, as angles, for one original step: the client carries
    /// the object by these between two pages, as the host's step moves it (`motion.move`).
    velocity: [3]f32 = @splat(0),
    turn: [3]f32 = @splat(0),
    flags: Flags,

    /// The turn as the matrix `motion.move` turns the object by each step.
    pub fn rotation(pose: *const Pose) engine.surrender.math.Matrix {
        return engine.surrender.math.fromAngles(pose.turn[0], pose.turn[1], pose.turn[2]);
    }
};

const Flags = packed struct(u8) {
    targetable: bool,
    exploding: bool,
    reserved: u6 = 0,
};

pub fn first(page: *const Page) usize {
    return @as(usize, page.number) * width;
}

pub fn capture(all: *const game.create.Objects, tick: u32, clock: i32, number: u8) Page {
    var page: Page = .{ .tick = tick, .clock = clock, .number = number };
    for (&page.objects, page.first()..) |*entry, slot| {
        // The pilot snapshot already carries the occupied pilot slots.
        if (slot < all.players or slot >= all.count) continue;
        const object = &all.slots[slot].object;
        if (!object.created or object.flags.outOfFrame() or object.flags.hidden) continue;
        entry.* = .{
            .reuse = all.reuses[slot],
            .kind = object.type,
            .position = object.nextPosition(),
            .angles = wire.packFacing(object.root.next_orientation),
            .velocity = object.velocity.vector(),
            .turn = engine.surrender.math.angles(object.rotation),
            .flags = .{ .targetable = object.flags.targetable, .exploding = object.flags.exploding },
        };
    }
    return page;
}

pub fn mask(page: *const Page) Mask {
    var found: Mask = 0;
    for (page.objects, 0..) |entry, slot| {
        if (entry != null) found |= bit(slot);
    }
    return found;
}

fn bit(slot: usize) Mask {
    return @as(Mask, 1) << @as(std.math.Log2Int(Mask), @intCast(slot));
}

pub fn write(page: *const Page, writer: *std.Io.Writer) !void {
    try writer.writeInt(u32, page.tick, .little);
    try writer.writeInt(i32, page.clock, .little);
    try writer.writeByte(page.number);
    try writer.writeInt(Mask, page.mask(), .little);
    for (page.objects) |entry| {
        const object = entry orelse continue;
        try writer.writeInt(u32, object.reuse, .little);
        if (object.kind.number() >= game.create.ship_type_count) return error.InvalidScenePage;
        try writer.writeInt(u16, @intCast(object.kind.number()), .little);
        for (object.position ++ object.velocity ++ object.turn) |axis| try writer.writeInt(u32, @bitCast(axis), .little);
        try wire.writeFacing(writer, object.angles);
        try writer.writeByte(@bitCast(object.flags));
    }
}

pub fn read(reader: *std.Io.Reader) !Page {
    var page: Page = .{ .tick = try reader.takeInt(u32, .little), .clock = try reader.takeInt(i32, .little), .number = try reader.takeByte() };
    if (page.tick == 0 or page.number >= count) return error.InvalidScenePage;
    const present = try reader.takeInt(Mask, .little);
    for (&page.objects, 0..) |*entry, slot| {
        if (present & bit(slot) == 0) continue;
        if (page.first() + slot >= game.gameobj.max_objects) return error.InvalidScenePage;
        const reuse = try reader.takeInt(u32, .little);
        const kind = try reader.takeInt(u16, .little);
        if (kind >= game.create.ship_type_count) return error.InvalidScenePage;
        var motion: [9]f32 = undefined;
        for (&motion) |*axis| {
            axis.* = @bitCast(try reader.takeInt(u32, .little));
            if (!std.math.isFinite(axis.*)) return error.InvalidScenePage;
        }
        const angles = try wire.readFacing(reader);
        const flags: Flags = @bitCast(try reader.takeByte());
        if (flags.reserved != 0) return error.InvalidScenePage;
        entry.* = .{
            .reuse = reuse,
            .kind = @fromBackingInt(kind),
            .position = motion[0..3].*,
            .angles = angles,
            .velocity = motion[3..6].*,
            .turn = motion[6..9].*,
            .flags = flags,
        };
    }
    return page;
}

/// Keeps host reuse counts separate from local object references used by the HUD and scripts.
pub const Replica = struct {
    ticks: [count]u32 = @splat(0),
    reuses: [game.gameobj.max_objects]?u32 = @splat(null),

    /// Makes and removes the page's objects. A new object stands where the page has it and moves
    /// by its velocity and turn. The client corrects one it already has by the page through its
    /// own simulation (`FlightFrame.presentScene`), so that it never jumps. Returns the objects
    /// the page made, by their place in it, or null for a page no newer than the last one with
    /// its number.
    pub fn apply(replica: *Replica, world: game.gameobj.World, page: *const Page) !?Mask {
        const applied = &replica.ticks[page.number];
        if (page.tick <= applied.*) return null;
        var made_objects: Mask = 0;
        const spawn = world.spawn orelse return error.MissingSceneModels;
        const all = world.objects;
        for (page.objects, page.first()..) |entry, index| {
            if (index < all.players or index >= all.slots.len) continue;
            const slot: u16 = @intCast(index);
            const place = index - page.first();
            const current = &replica.reuses[slot];
            if (current.* != null and (entry == null or current.* != entry.?.reuse)) {
                game.create.leavesWorld(world, slot);
                game.create.resetSlot(.of(world), slot);
                current.* = null;
            }
            const seen = entry orelse continue;
            var made = false;
            if (current.* == null) {
                _ = try game.create.createObject(all, spawn.tables, spawn.types, slot, seen.kind, 0, seen.position, world.random);
                all.count = @max(all.count, slot + 1);
                current.* = seen.reuse;
                made = true;
            }
            const shown = &all.slots[slot];
            shown.object.flags.targetable = seen.flags.targetable;
            shown.object.flags.exploding = seen.flags.exploding;
            if (!made) continue;
            made_objects |= bit(place);
            game.objects.setPlace(&shown.object, &shown.drawn, .{ .position = seen.position, .orientation = wire.unpackFacing(seen.angles) });
            if (shown.model) |*model| model.place(shown.drawn.position, shown.drawn.orientation);
            // The client gives the object no orders, so its flight model would only slow it
            // down. It moves by what the host's step moved it by.
            shown.motion = null;
            shown.object.velocity = .of(seen.velocity);
            shown.object.rotation = seen.rotation();
            // A planet, a gate or a wreck is set up where it stands, as a mission's script sets
            // it up on the host.
            game.create.madeInWorld(world, slot);
        }
        applied.* = page.tick;
        return made_objects;
    }
};

test "scene pages preserve a reused slot's new identity" {
    var mission: game.gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    mission.objects.players = 1;
    mission.objects.count = width;
    const slot = try mission.add(.of(.predator), .{ 100, 200, 300 });
    const previous = capture(mission.objects, 1, 1, 1);
    game.create.resetSlot(mission.orders(), slot);
    _ = try game.create.createObject(mission.objects, &mission.tables, game.create.testing.no_models, slot, .of(.shroud), 0, .{ 500, 600, 700 }, &mission.random);
    mission.slot(slot).object.velocity = .of(.{ 1, 2, 3 });
    mission.slot(slot).object.rotation = engine.surrender.math.fromAngles(0.01, 0.02, 0);
    const next = capture(mission.objects, 2, 2, 1);
    try std.testing.expect(next.objects[0].?.reuse != previous.objects[0].?.reuse);
    var buffer: [capacity]u8 = undefined;
    const message: wire.Message = .{ .scene_page = next };
    const received = try wire.Message.decode(try message.encode(&buffer));
    try std.testing.expectEqualDeep(next, received.scene_page);

    var display: game.gameobj.testing.Mission = undefined;
    try display.init(std.testing.allocator);
    defer display.deinit();
    var world = display.world();
    world.spawn = display.spawn(game.create.testing.no_models);
    var replica: Replica = .{};
    _ = try replica.apply(world, &previous);
    const first_ship_ref: game.gameobj.ObjectRef = .of(display.objects, slot);
    try std.testing.expectEqual(1, try replica.apply(world, &received.scene_page));
    // An older page than the last one with its number changes nothing.
    try std.testing.expectEqual(null, try replica.apply(world, &previous));
    try std.testing.expectEqual(null, first_ship_ref.resolve(display.objects));
    try std.testing.expectEqual(game.gameobj.Type.of(.shroud), display.slot(slot).object.type);
    try std.testing.expectEqual(next.objects[0].?.position, display.slot(slot).object.nextPosition());
    // The new object moves by the host's velocity and turn, not by a flight model.
    try std.testing.expectEqual(next.objects[0].?.velocity, @as([3]f32, display.slot(slot).object.velocity.vector()));
    try std.testing.expectEqual(null, display.slot(slot).motion);

    const empty: Page = .{ .tick = 3, .number = next.number };
    _ = try replica.apply(world, &empty);
    _ = try replica.apply(world, &next);
    try std.testing.expectEqual(null, replica.reuses[slot]);
    try std.testing.expect(!display.slot(slot).object.created);
}

test "a planet a scene page makes is set up as a mission's script sets it up" {
    var mission: game.gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    mission.objects.players = 1;
    mission.objects.count = width;
    const slot = try mission.add(.of(.jupiter_hi), .{ 100, 200, 300 });
    const page = capture(mission.objects, 1, 1, 1);

    var display: game.gameobj.testing.Mission = undefined;
    try display.init(std.testing.allocator);
    defer display.deinit();
    var cues: game.main.cues.Cues = .{ .gpa = std.testing.allocator };
    defer cues.deinit();
    var world = display.world();
    world.spawn = display.spawn(game.create.testing.no_models);
    world.cues = &cues;
    var replica: Replica = .{};
    _ = try replica.apply(world, &page);
    // It stands still and collides with nothing (`create.planetMade`), and drawing hears of it
    // for its atmosphere.
    try std.testing.expect(display.slot(slot).object.flags.frozen);
    try std.testing.expect(display.slot(slot).object.flags.no_collisions);
    try std.testing.expectEqual(slot, cues.list.items[0].planet_made.slot);
    // Applied again, the page makes nothing, so drawing hears nothing more.
    _ = try replica.apply(world, &page);
    try std.testing.expectEqual(1, cues.list.items.len);
    // Drawing hears when it goes.
    const empty: Page = .{ .tick = 2, .number = page.number };
    _ = try replica.apply(world, &empty);
    try std.testing.expectEqual(slot, cues.list.items[1].planet_gone);
}
