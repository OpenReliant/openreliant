//! OpenReliant's: the moments of what objects show, which a machine that decides nothing learns
//! from the machine that decides. In a network game the host runs the objects' orders, and each
//! client takes their state from it (`openreliant/network/mirror.zig`). Most of what an order shows
//! follows from that state from frame to frame (`frame`), but some of it happens in one step: an
//! order starts, a ship's explosion ends, a part breaks off. The host notes each such moment
//! (`note`) as its orders run, and a client shows it when it learns of it (`show`). Both run the
//! same functions of the orders for what they show.
//!
//! What a moment decides stays on the host: when an object dies, what it drops and who gets the
//! kill, which reach the client in the objects' state.
//!
//! The original's machines each run the orders of the objects they own, and tell the others what
//! happens in gameplay messages (`net_message_names`, `0x0050CA94`): a ship destroyed
//! (`DPGMESSAGE_HOJ`, 0x3A, which runs `object_destroyed`), a part's armour or its loss
//! (`DPGMESSAGE_SUBOBJSTRENGTH`, 0x21), an eject (`DPGMESSAGE_PLAYEREJECTED`, 0x45, which pushes
//! Eject), a cloak (`DPGMESSAGE_CLOAKACTIVE`, 0x44, `object_set_cloak`) and an AI's order
//! (`DPGMESSAGE_AI_DECISION`, 0x39, `order_queue`). The sender keeps some of them in each object's
//! updates for the other players (`gameobj.NetUpdate`, `net_update_slot`, `0x004BA6B0`) until its
//! next round of updates (`net_update_frame`, `0x004BBEF0`), and the receiver handles them as they
//! come (`net_receive_game_message`, `0x004B6F80`). A moment does the same work for a machine
//! that runs no orders: it carries the order's entry and the tick it is due, as a queued order
//! does (`aigeneric.Queued`), and the state the order started with.
const std = @import("std");

const gameobj = @import("gameobj.zig");
const aigeneric = @import("aigeneric.zig");
const aiexplode = @import("aiexplode.zig");
const aifuncs = @import("aifuncs.zig");
const aieject = @import("aieject.zig");
const create = @import("create.zig");
const objects = @import("objects.zig");
const Order = @import("ai/orders.zig").Order;

/// What happened to the object.
pub const Kind = union(enum) {
    /// An order started, its init run where it has one: an explosion where the original sends
    /// `DPGMESSAGE_HOJ`, an eject where it sends `DPGMESSAGE_PLAYEREJECTED`, and any other order
    /// where it sends `DPGMESSAGE_AI_DECISION`.
    started: Order,
    /// A shown order reached its end, as a ship's explosion does.
    ended: Order,
    /// A part of the object's model ran out of armour, and the component losses took it away
    /// (`objects.loseComponents`): the part's number among the model's parts and those of the
    /// models it carries (`objects.Model.numbered`), as the original's `DPGMESSAGE_SUBOBJSTRENGTH`
    /// names a part node by its number when its armour is gone (`net_queue_subobj_destroyed`,
    /// `0x004BA980`).
    part_destroyed: u16,
};

/// The most objects a moment makes, such as the ship a pilot ejects from, or a split's other half.
pub const max_made = 2;

/// A moment of the object in a slot, with what its show reads: the current order's entry and its
/// state as they stood, and the objects made in it.
pub const Moment = struct {
    kind: Kind,
    entry: aigeneric.OrderState = .{},
    state: aigeneric.State = .{ .bytes = @splat(0) },
    /// The slots of the objects the moment made, in the order the host made them, which the
    /// client's show takes in their place (`create.make`).
    made: [max_made]?u16 = @splat(null),
};

/// Where the host sends its moments.
pub const Sink = struct {
    context: *anyopaque,
    send: *const fn (context: *anyopaque, index: u16, moment: Moment) void,
};

/// What the host keeps of the moment under way: the objects made in it so far.
pub const Recorder = struct {
    sink: Sink,
    open: bool = false,
    made: [max_made]?u16 = @splat(null),
    count: u8 = 0,
};

/// The orders a client shows (`show`, `frame`).
pub fn shown(order: Order) bool {
    return switch (order) {
        .explode,
        .huuuuuuuge_explosion,
        .turns_object_lights_on,
        .turns_object_lights_off,
        .make_boridin_section_break_away,
        .eject,
        .disrupted,
        => true,
        else => false,
    };
}

/// Starts a moment on the host, so that the objects made until it is noted go with it (`made`).
pub fn open(world: gameobj.World) void {
    const recorder = world.moments orelse return;
    recorder.* = .{ .sink = recorder.sink, .open = true };
}

/// Notes on the host that slot `slot` was made, for the moment under way.
pub fn made(world: gameobj.World, slot: u16) void {
    const recorder = world.moments orelse return;
    if (!recorder.open or recorder.count == max_made) return;
    recorder.made[recorder.count] = slot;
    recorder.count += 1;
}

/// Notes on the host a moment of the object in slot `index`, with its current order's entry and
/// state for the moments of orders.
pub fn note(world: gameobj.World, index: u16, kind: Kind) void {
    const recorder = world.moments orelse return;
    defer recorder.* = .{ .sink = recorder.sink };
    var moment: Moment = .{ .kind = kind, .made = recorder.made };
    switch (kind) {
        .started, .ended => {
            const slot = &world.objects.slots[index];
            if (slot.current()) |entry| moment.entry = entry.*;
            moment.state = slot.state;
        },
        .part_destroyed => {},
    }
    recorder.sink.send(recorder.sink.context, index, moment);
}

/// The objects the host made in a moment, which a client's show takes in turn where the host's
/// made one (`create.make`).
pub const Replay = struct {
    made: [max_made]?u16,
    next: u8 = 0,

    pub fn take(replay: *Replay) ?u16 {
        if (replay.next == max_made) return null;
        defer replay.next += 1;
        return replay.made[replay.next];
    }
};

/// Where an object is and how it moves.
const Course = struct {
    root: @FieldType(gameobj.GameObject, "root"),
    velocity: @FieldType(gameobj.GameObject, "velocity"),
    rotation: @FieldType(gameobj.GameObject, "rotation"),
    drawn: objects.Model.Local,

    fn of(slot: *const create.Slot) Course {
        return .{ .root = slot.object.root, .velocity = slot.object.velocity, .rotation = slot.object.rotation, .drawn = slot.drawn };
    }

    fn put(course: *const Course, slot: *create.Slot) void {
        slot.object.root = course.root;
        slot.object.velocity = course.velocity;
        slot.object.rotation = course.rotation;
        slot.drawn = course.drawn;
    }
};

/// Shows `moment` of the object in slot `index` on a machine that decides nothing, due at mission
/// tick `due`, the host's when it noted it. The moment's entry and state stand in the slot first.
/// The objects it made keep the course the host sent: a piece is thrown off at random.
pub fn show(world: gameobj.World, index: u16, moment: *const Moment, due: i32) void {
    var courses: [max_made]Course = undefined;
    for (moment.made, &courses) |made_slot, *course| if (made_slot) |at| {
        course.* = .of(&world.objects.slots[at]);
    };
    defer for (moment.made, &courses) |made_slot, *course| if (made_slot) |at| {
        course.put(&world.objects.slots[at]);
    };
    var replay: Replay = .{ .made = moment.made };
    var replaying = world;
    replaying.replay = &replay;
    const slot = &world.objects.slots[index];
    switch (moment.kind) {
        .started, .ended => {
            if (slot.object.order_count <= 0) slot.object.order_count = 1;
            slot.orders[0] = moment.entry;
            slot.state = moment.state;
        },
        .part_destroyed => {},
    }
    switch (moment.kind) {
        .started => |order| started(replaying, index, order, due),
        .ended => |order| switch (order) {
            .explode => aiexplode.endShown(replaying, index),
            else => {},
        },
        .part_destroyed => |number| objects.partDestroyedShown(replaying, index, number),
    }
}

/// What the start of `order` shows.
fn started(world: gameobj.World, index: u16, order: Order, due: i32) void {
    switch (order) {
        .explode => aiexplode.started(world, index),
        .huuuuuuuge_explosion => aiexplode.hugeShown(world, index, due),
        .turns_object_lights_on => _ = aifuncs.lightsShown(world, index),
        .turns_object_lights_off => aifuncs.lightsOffShown(world, index),
        .make_boridin_section_break_away => aifuncs.breakAwayShown(world, index),
        .eject => aieject.startShown(world, index),
        .disrupted => aifuncs.disruptedShown(world, index),
        else => {},
    }
}

/// What the current order of the object in slot `index` shows in a frame, on a machine that
/// decides nothing: a ship's explosion's trail, and the rogue base's lights coming on.
pub fn frame(world: gameobj.World, index: u16) void {
    const entry = world.objects.slots[index].current() orelse return;
    switch (entry.order) {
        .explode => aiexplode.frameShown(world, index),
        .turns_object_lights_on => _ = aifuncs.lightsShown(world, index),
        else => {},
    }
}

test Replay {
    var replay: Replay = .{ .made = .{ 40, null } };
    try std.testing.expectEqual(40, replay.take());
    try std.testing.expectEqual(null, replay.take());
    try std.testing.expectEqual(null, replay.take());
}

test "the host notes a moment with the objects made in it" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const index = try mission.add(.of(.predator), @splat(0));
    const Capture = struct {
        index: ?u16 = null,
        moment: ?Moment = null,
        fn send(context: *anyopaque, at: u16, moment: Moment) void {
            const capture: *@This() = @ptrCast(@alignCast(context));
            capture.index = at;
            capture.moment = moment;
        }
    };
    var capture: Capture = .{};
    var recorder: Recorder = .{ .sink = .{ .context = &capture, .send = Capture.send } };
    var world = mission.world();
    world.moments = &recorder;
    // A slot made outside a moment goes with none.
    made(world, 30);
    open(world);
    made(world, 31);
    note(world, index, .{ .part_destroyed = 2 });
    try std.testing.expectEqual(index, capture.index.?);
    try std.testing.expectEqual(31, capture.moment.?.made[0]);
    try std.testing.expectEqual(null, capture.moment.?.made[1]);
    try std.testing.expect(!recorder.open);
    // A world that sends no moments notes none.
    world.moments = null;
    capture = .{};
    note(world, index, .{ .part_destroyed = 2 });
    try std.testing.expect(capture.moment == null);
}
