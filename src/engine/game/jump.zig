//! `C:\lancer\game\jump.cpp`: the jumps by which ships come and go. Jump Out (orders 20 and 41)
//! takes a ship away: it turns to where it goes, holds still while its jump charges, and is gone.
//! Where its order names another object, Jump In (orders 19 and 40) then brings it in beside that
//! object, flying in from far behind it. [Jumps](../../../docs/engine/jump.md) describes them.
//!
//! The orders are this file's by the assertion `order_jump_in` makes with its path (`0x004165EC`),
//! which the source map misses, as it lies in a case of a switch
//! ([#310](https://github.com/OpenReliant/openreliant/issues/310)).
//!
//! What a jump shows, the trails, the lights, the burst and the flare of its effect record, is
//! [`jump/effect.zig`](jump/effect.zig)'s.
//!
//! Left out: the countdown Jump Out keeps while the player's ship jumps, which nothing reads
//! (`jump_player_going`, `0x0051D0B0`; `jump_countdown`, `0x0051D0B4`; `jump_countdown_next`,
//! `0x0051CFA0`; `jump_countdown_step`, `0x0051D0A4`).
//!
//! A co-op game's jumps are the host's: a pilot asks, and the host jumps the crew
//! (`network/server.zig`, `crewJump`). The host applies the player's rules to every pilot's ship
//! (`pilotsJump`), and a pilot's machine shows the jumps from the steps the host sends (`capture`,
//! `mirror`).

const std = @import("std");
const assert = std.debug.assert;

const engine = @import("../../engine.zig");
const shp = @import("../../formats/shp.zig");
const math = @import("../surrender/math.zig");
const Vector = math.Vector;
const ai = @import("ai.zig");
const aigeneric = @import("aigeneric.zig");
const Order = @import("ai/orders.zig").Order;
const camera = @import("camera.zig");
const cloak = @import("cloak.zig");
const create = @import("create.zig");
const events = @import("mission/events.zig");
const explode = @import("explode.zig");
const gameobj = @import("gameobj.zig");
const objects = @import("objects.zig");
const sound3d = @import("sound3d.zig");

pub const effect = @import("jump/effect.zig");

test {
    std.testing.refAllDecls(@This());
}

const log = std.log.scoped(.jump);

/// What a jump keeps in the object's order state.
pub const State = extern struct {
    _unknown_00: u32,
    /// Its step: Jump Out's or Jump In's.
    step: Step,
    /// The frame's tick its step began, from which the jump motions count.
    since: i32,
    /// Where it goes: Jump Out's destination, Jump In's arrival (`placeOut`, `placeIn`).
    destination: shp.Vec3,
    /// How it is turned: Jump Out's as it charges, to which it turns back as it ends; Jump In's its
    /// target's.
    orientation: math.Matrix,
    /// Where it stood as Jump Out began charging, and as Jump In was placed.
    position: shp.Vec3,
    _unknown_48: [8]u8,
    /// The frame's tick of its last update, from which `progress` counts.
    updated: i32,
    /// How far through its step it is, from 0 to past 1.
    progress: f32,
    /// How many lights its effect has (`jump_effect_start`), which the lights' sweep along the hull
    /// reads (`effect.Effect.chargeLights`).
    lights: i32,
    /// Where Jump Out's motion takes it from and to (`motion.Motion.jump_out`).
    from: shp.Vec3,
    to: shp.Vec3,
    /// The motion it puts aside while it flies its own: the routine's address, which OpenReliant
    /// keeps as `create.Slot.motion_aside`.
    motion: engine.Pointer(gameobj.Routine),
    /// Its effect record (`jump_effects`, `0x0051CFA4`): its trails, lights, burst and flare.
    /// OpenReliant keeps the record's place among them, from 1 (`effectPlace`).
    effect: engine.Pointer(effect.Record),
    /// Whether it jumps out with the player's ship, in formation behind it (`placeOut`).
    with_player: bool,
    _unknown_7d: [3]u8,
    _unknown_80: [aigeneric.state_size - 0x80]u8,

    comptime {
        assert(@offsetOf(State, "step") == 0x04);
        assert(@offsetOf(State, "since") == 0x08);
        assert(@offsetOf(State, "destination") == 0x0C);
        assert(@offsetOf(State, "orientation") == 0x18);
        assert(@offsetOf(State, "position") == 0x3C);
        assert(@offsetOf(State, "updated") == 0x50);
        assert(@offsetOf(State, "progress") == 0x54);
        assert(@offsetOf(State, "lights") == 0x58);
        assert(@offsetOf(State, "from") == 0x5C);
        assert(@offsetOf(State, "to") == 0x68);
        assert(@offsetOf(State, "motion") == 0x74);
        assert(@offsetOf(State, "effect") == 0x78);
        assert(@offsetOf(State, "with_player") == 0x7C);
        assert(@sizeOf(State) == aigeneric.state_size);
    }

    /// Moves on to `step`, `progress` from nothing.
    fn next(state: *State, step: Step) void {
        state.step = step;
        state.progress = 0;
    }

    /// Moves on to `step` at `now`, `progress` from nothing.
    fn advance(state: *State, step: Step, now: i32) void {
        state.next(step);
        state.since = now;
    }

    /// Its effect record's place among `jump_effects`, where it has one: `effect` counts from 1,
    /// with 0 for none, which wraps past what a place can be.
    fn effectPlace(state: *const State) ?u8 {
        return std.math.cast(u8, @backingInt(state.effect) -% 1);
    }

    /// Keeps `place` as its effect record's, or none.
    fn keepEffect(state: *State, place: ?u8) void {
        state.effect = if (place) |kept| @fromBackingInt(@as(u32, kept) + 1) else .null;
    }
};

/// A jump's effect record, with the records' shared meshes and textures that its steps start and
/// shade it by.
const Fx = struct {
    effects: *effect.Effects,
    record: *effect.Effect,
};

/// The jump's effect record, where it has one.
fn effectOf(world: gameobj.World, state: *const State) ?Fx {
    const effects = world.jump_effects orelse return null;
    const record = effects.get(state.effectPlace() orelse return null) orelse return null;
    return .{ .effects = effects, .record = record };
}

/// `jump_effect_alloc` (`0x00418900`) for the jump of the ship in slot `index`.
///
/// **Fix:** the game stops with "Jump has overrun array." where all the records are taken;
/// OpenReliant's jump goes on without one.
fn takeEffect(world: gameobj.World, state: *State, index: u16) ?Fx {
    state.keepEffect(null);
    const effects = world.jump_effects orelse return null;
    const place = effects.alloc(index) catch null orelse {
        log.warn("every jump's effect record is taken: this jump shows nothing", .{});
        return null;
    };
    state.keepEffect(place);
    return .{ .effects = effects, .record = effects.get(place) orelse return null };
}

/// `jump_effect_free` (`0x004189A0`), as the jump ends.
fn freeEffect(world: gameobj.World, state: *State) void {
    const effects = world.jump_effects orelse return;
    if (state.effectPlace()) |place| effects.free(place);
    state.keepEffect(null);
}

/// What the jump's update adds to the scene this frame, on top of what it added already.
fn show(fx: ?Fx, what: effect.Shown) void {
    const held = fx orelse return;
    held.record.shown = held.record.shown.with(what);
}

/// A jump's step, in the word the game keeps it in: Jump Out's or Jump In's.
pub const Step = extern union {
    out: OutStep,
    in: InStep,
};

/// Jump Out's steps.
pub const OutStep = enum(u32) {
    /// Turning to face where it goes, or holding its place behind the player's ship.
    aligning = 0,
    /// Held still until the next frame, when its effect begins.
    stilling = 1,
    /// Charging (`charge_rate`).
    charging = 2,
    /// Going: its motion takes it off (`motion.Motion.jump_out`) for `going_ticks`.
    going = 3,
    /// Gone: its flare fades (`flare_rate`).
    gone = 4,
    /// Its end: it jumps in at its target, or leaves the mission.
    ending = 5,
    _,
};

/// Jump In's steps.
pub const InStep = enum(u32) {
    /// Placed far behind where it arrives.
    placing = 0,
    /// Flashing in (`flash_rate`).
    flashing = 1,
    /// Flying in (`motion.Motion.jump_in`), until `fly_rate` has run.
    flying = 2,
    /// In: its order ends, or Jump In's second number first holds it `settle_ticks` in formation.
    settling = 3,
    _,
};

/// How still a ship turning to face where it jumps must be before it goes: its steering inputs
/// (`0x004DC4AC`) and its rates (`0x004DC474`) within these, its throttle not counted.
const aligned: ai.Stillness = .{ .inputs = 0.02, .rates = 0.05 };

/// How hard it steers to face where it jumps (`0x004DC410`).
const aligning_limit: f32 = 0.8;

/// How long a ship of the player's wing turns to face its jump before it goes anyway, and how long
/// a ship jumping with the player's holds its place, in ticks (`0x00416EE8`, `0x00416EBE`).
const wing_patience = 1000;
const formation_wait = 100;

/// How fast Jump Out charges, and how fast its effect fades as it goes (`0x004DC400`,
/// `0x004DC424`).
const charge_rate: f32 = 6;
const going_rate: f32 = 4;

/// How long Jump Out's motion takes the ship off, in ticks (`0x004DC448`), which the motion's
/// pace matches (`motion.jump_out_pace`).
pub const going_ticks = 250;

/// How fast Jump Out's flare fades once the ship has gone (`0x004DC520`).
const flare_rate: f32 = 10;

/// How far along its way a ship goes as Jump Out's motion takes it off (`jump_effect_start`,
/// `0x0041771F`).
const going_reach: f32 = 500000;

/// How far ahead a ship aims when its Jump Out names nothing, alone, and in the player's
/// formation (`0x00418820`, `0x004185BE`).
const nowhere_reach: f32 = 1e7;
const formation_reach: f32 = 100000;

/// The player's formation (`placeOut`): rows `formation_spacing` apart behind the player's ship
/// (`0x0041866D`), each a ship wider than the last, at most `formation_rows` (`0x0041861A`), flying
/// `formation_speed` ahead (`0x004186C8` for its velocity, `0x004DC594` for its throttle); and how
/// far ahead of it a ship in its way is marked as jumping (`0x00418743`).
const formation_spacing: f32 = 3000;
const formation_rows = 10;
const formation_speed: f32 = 150;
const clearing_reach: f32 = 500000;

/// The depth a ship that leaves the mission is put at, far below everything (`0x004175E1`).
const gone_depth: f32 = -9.9e6;

/// How far behind where it arrives a ship is placed to fly in from: one that lists components, and
/// any other (`0x00416668`, `0x0041666F`, where the game pushes their negatives).
const arrival_distance_components: f32 = 100000;
const arrival_distance: f32 = 25000;

/// How fast Jump In flashes, and flies in (`0x004DC48C`, `0x004DC3D8`).
const flash_rate: f32 = 50;
const fly_rate: f32 = 3;

/// How long Jump In's second number holds its formation once in, in ticks (`0x00416C1D`).
const settle_ticks = 200;

/// The share of a steering input a ship of Jump In's second number rolls and pitches by for each
/// place along its formation (`0x004DC408`).
const settle_input: f32 = 0.5;

/// A co-op recall runs the original's remote Jump Out in the shared world (0x00474C5A).
/// It leaves the mission independently of the ship displayed on the host.
fn recalled(world: gameobj.World, index: u16) bool {
    const object = &world.objects.slots[index].object;
    return world.damage_rules == .cooperative and object.flags.sent_off and object.sent_home != .none;
}

/// Whether the game's rules treat the jump of the ship in slot `index` as the player's: the jump
/// of a pilot's ship, unless the pilot was recalled. The original applies these rules to the ship
/// of `player_index`, on each machine to its own pilot's ship; OpenReliant's host applies them to
/// every pilot's ship (`create.Objects.flownByPlayer`).
fn pilotsJump(world: gameobj.World, index: u16) bool {
    return world.objects.flownByPlayer(index) and !recalled(world, index);
}

/// Whether this machine shows the jump of the ship in slot `index` from the jump's views: the
/// jump of its own pilot's ship, unless the pilot was recalled.
fn ownJump(world: gameobj.World, index: u16) bool {
    return index == world.objects.player and !recalled(world, index);
}

/// `order_jump_out_init` (`0x00416D50`): the ship in slot `index` jumps out. Its throttle goes, it
/// is placed for its jump (`placeOut`), and it is heard (`jumponline`, among the player's own
/// sounds for the player's ship, whose camera watches it from the jump's view, locked). A player's
/// ship uncloaks.
pub fn outInit(ctx: aigeneric.Context, index: u16) void {
    const world = ctx.world;
    const all = world.objects;
    const slot = &all.slots[index];
    const state = &slot.state.jump;
    slot.object.throttle = 0;
    state.step = .{ .out = .aligning };
    state.since = ctx.world.clock.frame_start;
    state.with_player = false;
    placeOut(ctx, index);
    sound3d.playIn(world, null, null, index, .jumponline, 1, sound3d.fxClass(all, index));
    if (ownJump(world, index)) _ = camera.switchJump(world, .jump_out, index, .of(slot), .of(slot));
    if (index < all.players) cloak.set(world, index, false);
}

/// `order_jump_out` (`0x00416E00`): Jump Out's update, a step at a time (`OutStep`). Every update
/// of the player's ship clears the jump the mission has ready (`jump_ready`).
///
/// It turns to face where it goes, until its rates and inputs are still (`aligned`), a ship of the
/// player's wing no longer than `wing_patience`; one jumping with the player's holds its place for
/// `formation_wait` instead. Then it is heard (`jumpout`), and held still until the next frame,
/// when its course is set (`beginCourse`). It charges, and at full charge goes: its motion takes it
/// off, colliding with nothing, drawn at its finest (`showFinest`), for `going_ticks`. Then it
/// flies ahead again, jumping, while its flare fades, and collides again.
///
/// What it shows (`effect`): held still, trails stream back from its engines and lights stand
/// along its hull. As it charges the trails brighten and the lights come on, then are swept along
/// the hull; as it goes the lights are out and the trails fade; gone, a flare of its width stands
/// where it was, shrinking away.
///
/// At its end it is turned back as it was, powered and free to move, flies its own motion again,
/// and draws as it did. The player's jump ends every object's jumping. A jump that names another
/// object gives way to Jump In at it, of the matching number and the same place among its group;
/// one that names none leaves the mission: the ship stops jumping, is disabled, but for the
/// player's ship sent off (`GameObject.Flags.sent_off`), and is put far below where it went, its
/// order done.
///
/// The Boridin breakaway lets go of its core's glow as it starts to charge (`0x004170D3`,
/// `explode.extras.putOut`).
pub fn outUpdate(ctx: aigeneric.Context, index: u16) void {
    const world = ctx.world;
    const all = world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    const state = &slot.state.jump;
    const now = ctx.world.clock.frame_start;
    const dt = gameobj.progressSince(&state.updated, now);
    object.nova_charge = 0;
    if (pilotsJump(world, index)) if (world.events) |waiting| {
        waiting.script.variables.ready.jump = .no;
    };
    switch (state.step.out) {
        .aligning => {
            if (!state.with_player) {
                _ = ai.steer(world, index, state.destination.vector(), aligning_limit, ai.no_ease, .{});
                const waited = now >= state.since + wing_patience and object.wing == .player;
                if (!waited and !aligned.holds(object, false)) return;
            } else if (now < state.since + formation_wait) return;
            state.step = .{ .out = .stilling };
            state.since = now;
            _ = takeEffect(world, state, index);
            sound3d.playIn(world, null, null, index, .jumpout, 1, sound3d.fxClass(all, index));
        },
        .stilling => {
            object.holdStill();
            object.speed = 0;
            object.rotation = math.identity;
            if (now <= state.since) return;
            beginCourse(slot);
            if (effectOf(world, state)) |held| state.lights = @intCast(held.effects.start(held.record, slot));
            if (object.type.base() == .boridin_breakaway) explode.extras.putOut(world, index);
            state.next(.{ .out = .charging });
        },
        .charging => {
            const fx = effectOf(world, state);
            defer show(fx, .{ .trails = true, .lights = true });
            if (state.progress > 1) {
                slot.motion_aside = slot.motion;
                slot.motion = .jump_out;
                object.flags.no_collisions = true;
                state.advance(.{ .out = .going }, now);
                if (slot.model) |*model| showFinest(model, true);
                if (fx) |held| held.record.lightsOut();
                state.from = object.root.position;
                return;
            }
            if (fx) |held| {
                held.record.shadeTrails(state.progress);
                held.effects.chargeLights(held.record, state.progress);
            }
            state.progress += dt * charge_rate;
        },
        .going => {
            const fx = effectOf(world, state);
            defer show(fx, .{ .trails = true, .lights = true });
            if (state.since + going_ticks < now) {
                if (fx) |held| held.effects.startFlare(held.record, slot.drawn, object.width());
                slot.motion = .forward;
                object.flags.jumping = true;
                state.next(.{ .out = .gone });
                return;
            }
            if (fx) |held| held.record.shadeTrails(1 - state.progress);
            state.progress += dt * going_rate;
        },
        .gone => {
            const fx = effectOf(world, state);
            if (fx) |held| if (held.record.flare) |*flare| flare.grow(1 - state.progress);
            state.progress += dt * flare_rate;
            show(fx, .{ .flare = true, .trails = true, .lights = true });
            if (state.progress >= 1) {
                state.next(.{ .out = .ending });
                object.flags.no_collisions = false;
            }
        },
        .ending => end(ctx, index),
        _ => {},
    }
}

/// Jump Out's end, as `outUpdate` describes it.
fn end(ctx: aigeneric.Context, index: u16) void {
    const all = ctx.world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    const state = &slot.state.jump;
    objects.setOrientation(object, &slot.drawn, state.orientation);
    object.flags.thaw();
    slot.motion = slot.motion_aside;
    const entry = slot.orders[0];
    const pilots = pilotsJump(ctx.world, index);
    if (pilots) {
        for (all.slots[0..all.count]) |*each| each.object.flags.jumping = false;
    }
    freeEffect(ctx.world, state);
    if (slot.model) |*model| showFinest(model, false);
    if (entry.target.slotIn(all)) |target| if (target != index) {
        const next: Order = if (entry.order == .jump_out_spread) .jump_in_spread else .jump_in;
        aigeneric.end(ctx, index);
        const pushed = aigeneric.giveShip(ctx, index, next, target, null);
        if (pushed) slot.orders[0].sequence = entry.sequence;
        return;
    };
    object.flags.jumping = false;
    if (!pilots or !object.flags.sent_off) object.flags.disabled = true;
    state.destination.y = gone_depth;
    objects.setPosition(object, &slot.drawn, state.destination.vector());
    aigeneric.end(ctx, index);
}

/// The first part of `jump_effect_start` (`0x00417670`), Jump Out's effect's start, which sets the
/// ship's course: it keeps how it is turned and where it stands, and aims its motion `going_reach`
/// along the way to its destination (`State.to`).
fn beginCourse(slot: *create.Slot) void {
    const object = &slot.object;
    const state = &slot.state.jump;
    state.orientation = object.root.orientation;
    state.position = object.root.position;
    const here = slot.drawn.position;
    const way = math.normalize(state.destination.vector() - here);
    state.to = .of(way * @as(Vector, @splat(going_reach)) + here);
}

/// `model_show_finest` (`0x00417DC0`): each part of `model`, and of each model mounted on it,
/// drawn at its finest, or by its distance again (`srapiext.ObjectFlags.finest`).
fn showFinest(model: *objects.Model, finest: bool) void {
    for (model.parts, 0..) |*part, at| {
        part.object.flags.finest = finest;
        var mounts = model.carriedBy(at);
        while (mounts.next()) |mount| showFinest(&mount.model, finest);
    }
}

/// `jump_out_place` (`0x004184F0`): where the ship in slot `index` jumps out to. Where the player's
/// ship jumps out at the same target, the ship goes with it: it collides with nothing and takes its
/// place in a formation behind the player's ship, facing the target, or `formation_reach` ahead of
/// the player's ship where the order names nothing or the player's ship itself. Row `n` of the
/// formation stands `n` times `formation_spacing` behind, and holds `n` ships abreast, the order's
/// place among its group's (`aigeneric.Entry.sequence`) picking the row and the place in it. The
/// ship flies `formation_speed` ahead there, and each object in the way `clearing_reach` ahead of
/// it, but those jumping with it, is marked jumping (`markJumping`). Otherwise the ship goes to its
/// target, or `nowhere_reach` ahead of it where it names nothing or itself.
///
/// In a multiplayer game the original takes the formation of the player whose game it is.
/// OpenReliant's host jumps a co-op crew together (`crewJump`).
fn placeOut(ctx: aigeneric.Context, index: u16) void {
    const world = ctx.world;
    const all = world.objects;
    const slot = &all.slots[index];
    const state = &slot.state.jump;
    const entry = slot.orders[0];
    const player = &all.slots[all.player];
    const leading = !recalled(world, index) and !recalled(world, all.player) and jumpsOutAt(all, player, entry.target.resolve(all).index);
    const named = entry.target.slotIn(all);
    if (!leading) {
        if (named) |target| if (target != index) {
            state.destination = all.slots[target].object.root.next_position;
            return;
        };
        state.destination = .of(slot.object.placeAt(.next).ahead(nowhere_reach));
        return;
    }
    slot.object.flags.no_collisions = true;
    state.with_player = true;
    const from = player.object.nextPosition();
    // The player's ship jumps at the same target.
    const to = if (named) |target| if (target != all.player)
        all.slots[target].object.nextPosition()
    else
        player.object.placeAt(.next).ahead(formation_reach) else player.object.placeAt(.next).ahead(formation_reach);
    const facing = math.lookAt(to - from);
    state.destination = .of(to);
    var row: i32 = 1;
    var place: i32 = entry.sequence;
    while (row < formation_rows) : (row += 1) {
        if (place < row) {
            const across = @as(f32, @floatFromInt(place)) - (@as(f32, @floatFromInt(row)) - 1) * 0.5;
            const offset: Vector = .{ across + across, 0, @floatFromInt(-row) };
            const at = math.transform(facing, offset * @as(Vector, @splat(formation_spacing))) + from;
            objects.setPlace(&slot.object, &slot.drawn, .{ .position = at, .orientation = facing });
            ai.stop(&slot.object);
            slot.object.velocity = .of(math.transform(slot.object.root.next_orientation, .{ 0, 0, formation_speed }));
            if (ai.slotCruise(slot, world.view())) |cruise| slot.object.throttle = formation_speed / cruise;
            break;
        }
        place -= row;
    }
    const next = slot.object.placeAt(.next);
    const start = next.position;
    const end_at = next.ahead(clearing_reach);
    for (all.slots[0..all.count], 0..) |*other, at| {
        if (other.object.flags.outOfFrame()) continue;
        if (jumpsOutAt(all, other, entry.target.resolve(all).index)) continue;
        const model = if (other.model) |*live| live else continue;
        if (objects.Box.ofBounds(model, other.drawn).meetsSegment(start, end_at)) markJumping(all, @intCast(at));
    }
}

/// Whether the current order of the ship in `slot` is Jump Out at the target of index `target`, as
/// `jump_out_place` asks of the player's ship and of those in the way.
fn jumpsOutAt(all: *const create.Objects, slot: *const create.Slot, target: i16) bool {
    const going = slot.running(.jump_out) orelse return false;
    return going.target.resolve(all).index == target;
}

/// `jump_mark` (`0x00418470`): the object in slot `index`, in the way of a jump, is marked jumping,
/// which holds it where it is and leaves it out of the frame until the player's jump ends; so is
/// each fuel pod, and each ship launching from the object or docking with it, and those in turn.
pub fn markJumping(all: *create.Objects, index: u16) void {
    all.slots[index].object.flags.jumping = true;
    for (all.slots[0..all.count], 0..) |*other, at| {
        if (other.object.flags.outOfFrame()) continue;
        const follows = if (other.current()) |running| running.target.resolve(all).slot() == index and switch (running.order) {
            .launch, .dock => true,
            else => false,
        } else false;
        if (other.object.type.base() == .fuel_pod or follows) markJumping(all, @intCast(at));
    }
}

/// `order_jump_in_init` (`0x00416540`): the ship in slot `index` jumps in, colliding with nothing
/// and jumping, at its place beside its target (`placeIn`).
pub fn inInit(ctx: aigeneric.Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    slot.object.flags.no_collisions = true;
    slot.object.flags.jumping = true;
    placeIn(ctx.world.objects, index);
    slot.state.jump.step = .{ .in = .placing };
}

/// `jump_in_place` (`0x00418850`): where the ship in slot `index` arrives: abreast of its target,
/// turned as the target is, the order's place among its group's putting it
/// `aigeneric.abreast_spacing` apart on either side in turn (`aigeneric.Entry.abreast`, counting
/// from 1): the first at the target, the second to its left, the third to its right, and so on.
fn placeIn(all: *create.Objects, index: u16) void {
    const slot = &all.slots[index];
    const target = slot.orders[0].target.slotIn(all) orelse return;
    const beside = &all.slots[target].drawn;
    const across = @as(f32, @floatFromInt(slot.orders[0].abreast(1))) * aigeneric.abreast_spacing;
    slot.state.jump.destination = .of(beside.point(.{ across, 0, 0 }));
}

/// `order_jump_in` (`0x00416570`): Jump In's update, a step at a time (`InStep`).
///
/// It is turned as its target is, and placed far behind where it arrives, stopped:
/// `arrival_distance`, or `arrival_distance_components` for a ship that lists components. It is
/// heard (`jumpin`); for the player's ship, the camera watches from one of the arrival's three
/// views at random, the mission's space takes on what its script asked of it
/// (`environfx.Environment.update`), and the stars streak shorter (`srstars`). From the same update
/// it flashes in (`flash`), and then flies in by its motion, no longer jumping, the player's view
/// shaking less and less, until it flies ahead again at full throttle, colliding again, powered and
/// free to move. Then its order ends: for the player's ship the camera goes back to the cockpit,
/// and its JumpedIn event is posted (`events.jumpedIn`). A ship of Jump In's second number first
/// holds `settle_ticks` in its formation, rolling and pitching by its place in it.
///
/// What it shows (`effect`): a flare where it appears, which grows to its width as it flashes in;
/// a burst hanging ahead of it, and trails from its engines. As it flies in, the trails and the
/// burst fade, and over the first part of the flight the flare stretches across and flattens
/// (`effect.Effect.squashFlare`).
///
/// In a network session JumpedIn is posted for the first player's ship too, as the ship of the
/// first pilot still flying jumps in (`0x00416CD7`, `events.jumpedIn`). OpenReliant's host updates
/// the mission's space as any pilot's ship jumps in (`create.Objects.flownByPlayer`).
pub fn inUpdate(ctx: aigeneric.Context, index: u16) void {
    const world = ctx.world;
    const all = world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    const state = &slot.state.jump;
    const now = ctx.world.clock.frame_start;
    const dt = gameobj.progressSince(&state.updated, now);
    object.nova_charge = 0;
    switch (state.step.in) {
        .placing => {
            const target = slot.orders[0].target.slotIn(all) orelse return;
            const fx = takeEffect(world, state, index);
            state.orientation = all.slots[target].drawn.orientation;
            state.position = object.root.position;
            objects.setPlace(object, &slot.drawn, .{ .position = state.destination.vector(), .orientation = state.orientation });
            ai.stop(object);
            const start = arrivalStart(slot);
            objects.setPosition(object, &slot.drawn, start.position);
            if (fx) |held| {
                held.effects.startFlare(held.record, start, object.width());
                held.effects.startBurst(held.record);
            }
            state.advance(.{ .in = .flashing }, now);
            hearArrival(world, index, start.position);
            if (index == all.player) watchArrival(world, index);
            if (all.flownByPlayer(index)) if (world.environment) |space| space.update(world);
            if (index == all.player) world.player.jumping_in = true;
            if (fx) |held| held.effects.startTrails(held.record, slot);
            // It flashes in from the same update, as if no time had passed (`0x0041679B`).
            flash(world, slot, 0);
        },
        .flashing => flash(world, slot, dt),
        .flying => {
            const fx = effectOf(world, state);
            defer show(fx, .{ .trails = true, .burst = true });
            if (fx) |held| {
                held.record.shadeTrails(1 - state.progress);
                held.effects.glow(held.record, 1 - state.progress);
            }
            if (index == all.player) world.shake.* = math.lerp(@as(f32, 1), 0, state.progress);
            state.progress += dt * fly_rate;
            if (fx) |held| if (held.record.squashFlare(state.progress)) show(fx, .{ .flare = true });
            if (!(state.progress > 1)) return;
            slot.motion = slot.motion_aside;
            object.throttle = ai.full_throttle;
            state.next(.{ .in = .settling });
            state.since = now + settle_ticks;
            world.player.jumping_in = false;
            object.flags.no_collisions = false;
            object.flags.thaw();
        },
        .settling => {
            const entry = slot.orders[0];
            if (entry.order != .jump_in_spread or state.since <= now) {
                if (index == all.player) _ = camera.switchView(world, .cockpit, index, false, true);
                freeEffect(world, state);
                aigeneric.end(ctx, index);
                events.jumpedIn(world, index);
                return;
            }
            object.roll_input = @as(f32, @floatFromInt(entry.abreast(1))) * settle_input;
            object.pitch_input = @as(f32, @floatFromInt(entry.placesOut(1))) * settle_input;
            show(effectOf(world, state), .{ .trails = true, .burst = true });
        },
        _ => {},
    }
}

/// Where the ship in `slot` starts its Jump In: far behind where it arrives, turned as its
/// target is (`arrival_distance`, `arrival_distance_components`).
fn arrivalStart(slot: *const create.Slot) math.Place {
    const state = &slot.state.jump;
    const arrival: math.Place = .{ .position = state.destination.vector(), .orientation = state.orientation };
    const back = if (slot.object.flags.components) arrival_distance_components else arrival_distance;
    return .{ .position = arrival.ahead(-back), .orientation = state.orientation };
}

/// The camera watches the player's ship in slot `index` jump in, from one of the arrival's views
/// at random (`arrivalView`).
fn watchArrival(world: gameobj.World, index: u16) void {
    const all = world.objects;
    const pick = arrivalView(world.random.fraction());
    _ = camera.switchJump(world, pick, index, .of(&all.slots[index]), .of(&all.slots[all.player]));
}

/// Jump In's flashing step, which its placing runs on into in the same update: the flare grows to
/// the ship's width as it flashes in (`flash_rate`); then the ship flies in by its motion, jumping
/// no more. Its trails and its burst show throughout.
fn flash(world: gameobj.World, slot: *create.Slot, dt: f32) void {
    const object = &slot.object;
    const state = &slot.state.jump;
    const fx = effectOf(world, state);
    if (fx) |held| if (held.record.flare) |*flare| flare.grow(state.progress);
    show(fx, .{ .flare = true, .trails = true, .burst = true });
    state.progress += dt * flash_rate;
    if (state.progress > 1) {
        state.next(.{ .in = .flying });
        slot.motion_aside = slot.motion;
        slot.motion = .jump_in;
        object.flags.jumping = false;
    }
}

/// When the player hears their own ship jump in.
pub const ArrivalSound = enum {
    /// **Improvement:** the player's own jump-in sound is measured from the ship as it arrives, so
    /// that it is heard however long the jump was.
    heard,
    /// As the game measures it: from the camera before it moves to the arrival, so that after a
    /// jump longer than the sound reaches, it is not heard.
    original,
};

/// The ship in slot `index` heard jumping in (`jumpin`), from the camera (`0x004167CF`). For the
/// player's ship the camera still watches where the jump began, as the game moves it to the
/// arrival only after (`0x0041683B`), so after a jump longer than the sound reaches (250,000), the
/// player doesn't hear their own. With `ArrivalSound.heard`, the player's own is measured from
/// `start`, where the ship starts its Jump In; from then on it is heard from the camera, which by
/// then watches the arrival.
fn hearArrival(world: gameobj.World, index: u16, start: Vector) void {
    const all = world.objects;
    const class = sound3d.fxClass(all, index);
    if (index != all.player or world.arrival_sound == .original) return sound3d.playIn(world, null, null, index, .jumpin, 1, class);
    sound3d.playHeardFrom(world, start, index, .jumpin, 1, class);
}

/// The view the player's arrival is watched from, by `share`, a random number divided by the
/// largest (`Random.fraction`; the game uses the C runtime's `rand`, `0x004CF555`): twice it,
/// rounded (`sr_round`), picks one of three, the middle one half the time.
fn arrivalView(share: f32) camera.View {
    return switch (math.round(share + share)) {
        0 => .jump_in_close,
        1 => .jump_in_ahead,
        else => .jump_in_aside,
    };
}

/// Which of the two jumps a ship makes.
pub const Way = effect.Way;

/// What a jump shows, as the host sends it to a pilot's machine (`capture`, `mirror`): the jump
/// the ship makes, its step and how far through the step the ship is, and a place. For Jump In,
/// the place is where the ship starts and its flare stands (`arrivalStart`). For Jump Out, it is
/// where the ship is drawn, which is where its flare stands once it has gone.
pub const Shown = struct {
    slot: u16,
    way: Way,
    step: u8,
    progress: f32,
    place: math.Place,
};

/// OpenReliant's: on the host, what the jumps of the ships in `all` show, into `room`, as many as
/// fit. The pilots' ships take the first slots, so their jumps come first.
pub fn capture(all: *const create.Objects, room: []Shown) []Shown {
    var count: usize = 0;
    for (all.slots[0..all.count], 0..) |*slot, index| {
        if (count == room.len) break;
        const running = slot.current() orelse continue;
        const way: Way = switch (running.order) {
            .jump_out, .jump_out_spread => .out,
            .jump_in, .jump_in_spread => .in,
            else => continue,
        };
        const state = &slot.state.jump;
        room[count] = .{
            .slot = @intCast(index),
            .way = way,
            .step = std.math.cast(u8, @backingInt(state.step.out)) orelse continue,
            .progress = state.progress,
            .place = if (way == .in) arrivalStart(slot) else slot.drawn,
        };
        count += 1;
    }
    return room[0..count];
}

/// OpenReliant's: on a pilot's machine, shows the jumps that the host runs (`capture`). At each
/// step it makes the same calls to the jump's effect as `outUpdate` and `inUpdate` make on the
/// host, and plays the jump's sounds. For the pilot's own ship it also switches the views and
/// shakes the view as those do for the player's ship. When the host's ship no longer jumps, its
/// record goes (`mirrorEnds`).
pub fn mirror(world: gameobj.World, taken: []const Shown) void {
    const effects = world.jump_effects orelse return;
    const all = world.objects;
    for (&effects.records, 0..) |*held, place| {
        const record = held.* orelse continue;
        const before = record.mirrored orelse continue;
        for (taken) |entry| {
            if (entry.slot == record.owner) break;
        } else {
            mirrorEnds(world, record.owner, before);
            effects.free(@intCast(place));
        }
    }
    for (taken) |entry| {
        if (entry.slot >= all.count or !all.slots[entry.slot].object.created) continue;
        const record = mirroredOf(effects, entry.slot) orelse continue;
        var before = record.mirrored;
        if (before) |last| if (last.way != entry.way) {
            // Jump Out has given way to Jump In. The host frees the record and takes a new one.
            mirrorEnds(world, entry.slot, last);
            record.* = .{ .owner = entry.slot };
            before = null;
        };
        record.mirrored = .{ .way = entry.way, .step = entry.step };
        record.shown = .{};
        const fx: Fx = .{ .effects = effects, .record = record };
        const was: ?u8 = if (before) |last| last.step else null;
        switch (entry.way) {
            .out => mirrorOut(world, fx, entry, was),
            .in => mirrorIn(world, fx, entry, was),
        }
    }
}

/// The record that shows the host's jump of the ship in slot `owner`, or a new one. Null when
/// every record is taken.
fn mirroredOf(effects: *effect.Effects, owner: u16) ?*effect.Effect {
    for (effects.records) |held| {
        const record = held orelse continue;
        if (record.owner == owner and record.mirrored != null) return record;
    }
    const place = effects.alloc(owner) catch null orelse return null;
    return effects.get(place);
}

/// Whether a jump that the host runs has reached `step` since the last frame: it is at `step` or
/// past it now, and it was before `step` or is new. `was` and `now` are steps as numbers.
fn reached(was: ?u8, now: u8, step: anytype) bool {
    const mark: u32 = @backingInt(step);
    return now >= mark and (was == null or was.? < mark);
}

/// Jump Out on a pilot's machine (`mirror`): what `outInit` and `outUpdate` show at each step.
/// `was` is the step shown in the last frame, null for a new jump.
fn mirrorOut(world: gameobj.World, fx: Fx, entry: Shown, was: ?u8) void {
    const all = world.objects;
    const index = entry.slot;
    const slot = &all.slots[index];
    const class = sound3d.fxClass(all, index);
    if (was == null) {
        sound3d.playIn(world, null, null, index, .jumponline, 1, class);
        if (index == all.player) _ = camera.switchJump(world, .jump_out, index, .of(slot), .of(slot));
    }
    if (reached(was, entry.step, OutStep.stilling)) sound3d.playIn(world, null, null, index, .jumpout, 1, class);
    if (reached(was, entry.step, OutStep.charging)) _ = fx.effects.start(fx.record, slot);
    if (reached(was, entry.step, OutStep.going)) {
        if (slot.model) |*model| showFinest(model, true);
        fx.record.lightsOut();
    }
    if (reached(was, entry.step, OutStep.gone)) fx.effects.startFlare(fx.record, entry.place, slot.object.width());
    switch (@as(OutStep, @fromBackingInt(@as(u32, entry.step)))) {
        .charging => {
            // Past full charge, the host's ship only moves on to going.
            if (!(entry.progress > 1)) {
                fx.record.shadeTrails(entry.progress);
                fx.effects.chargeLights(fx.record, entry.progress);
            }
            show(fx, .{ .trails = true, .lights = true });
        },
        .going => {
            fx.record.shadeTrails(1 - entry.progress);
            show(fx, .{ .trails = true, .lights = true });
        },
        .gone => {
            if (fx.record.flare) |*flare| flare.grow(1 - entry.progress);
            show(fx, .{ .flare = true, .trails = true, .lights = true });
        },
        else => {},
    }
}

/// Jump In on a pilot's machine (`mirror`): what `inUpdate` shows at each step. `was` is the step
/// shown in the last frame, null for a new jump.
fn mirrorIn(world: gameobj.World, fx: Fx, entry: Shown, was: ?u8) void {
    const all = world.objects;
    const index = entry.slot;
    const slot = &all.slots[index];
    const own = index == all.player;
    if (was == null) {
        fx.effects.startFlare(fx.record, entry.place, slot.object.width());
        fx.effects.startBurst(fx.record);
        hearArrival(world, index, entry.place.position);
        if (own) {
            watchArrival(world, index);
            world.player.jumping_in = true;
        }
        fx.effects.startTrails(fx.record, slot);
    }
    switch (@as(InStep, @fromBackingInt(@as(u32, entry.step)))) {
        .placing, .flashing => {
            if (fx.record.flare) |*flare| flare.grow(entry.progress);
            show(fx, .{ .flare = true, .trails = true, .burst = true });
        },
        .flying => {
            fx.record.shadeTrails(1 - entry.progress);
            fx.effects.glow(fx.record, 1 - entry.progress);
            show(fx, .{ .trails = true, .burst = true });
            if (own) world.shake.* = math.lerp(@as(f32, 1), 0, entry.progress);
            if (fx.record.squashFlare(entry.progress)) show(fx, .{ .flare = true });
        },
        .settling => {
            if (own and reached(was, entry.step, InStep.settling)) world.player.jumping_in = false;
            show(fx, .{ .trails = true, .burst = true });
        },
        _ => {},
    }
}

/// On a pilot's machine, a jump that the host ran has ended for the ship in slot `index`. `last`
/// is the jump's step in the last frame. After Jump Out the ship is drawn by its distance again,
/// as `end` does. After Jump In the pilot's own view goes back to the cockpit, as the last step of
/// `inUpdate` does.
fn mirrorEnds(world: gameobj.World, index: u16, last: effect.Mirrored) void {
    const all = world.objects;
    switch (last.way) {
        .out => if (all.slots[index].model) |*model| showFinest(model, false),
        .in => if (index == all.player) {
            _ = camera.switchView(world, .cockpit, index, false, true);
            world.player.jumping_in = false;
        },
    }
}

/// How long a test's frames are, in ticks.
const test_frame = 10;

/// Moves the test mission's clock on by a frame and runs the orders of the ship in slot `index`.
fn nextFrame(mission: *gameobj.testing.Mission, ctx: aigeneric.Context, index: u16) void {
    mission.clock.frame_start += test_frame;
    mission.clock.mission_ticks = mission.clock.frame_start;
    mission.clock.frame_duration = test_frame;
    aigeneric.objectOrders(ctx, index);
}

/// Whether `actual` is `expected`, each of its axes within a hundredth.
fn expectVector(expected: Vector, actual: Vector) !void {
    return math.testing.expectVectorWithin(expected, actual, 1e-2);
}

test "a jump out that names nothing leaves the mission" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    const ship = try mission.add(.of(.predator), .{ 0, 0, 10000 });
    const slot = mission.slot(ship);
    slot.motion = .forward;
    slot.object.throttle = 1;
    const ctx = mission.orders();
    _ = try aigeneric.push(ctx, ship, .jump_out, .none);
    nextFrame(&mission, ctx, ship);
    // It lets its throttle go and aims far ahead, which it faces already, so it holds still.
    try std.testing.expectEqual(0, slot.object.throttle);
    try expectVector(.{ 0, 0, 10000 + nowhere_reach }, slot.state.jump.destination.vector());
    try std.testing.expectEqual(OutStep.stilling, slot.state.jump.step.out);
    // It charges, then goes by its own motion, colliding with nothing.
    while (slot.motion != .jump_out) nextFrame(&mission, ctx, ship);
    try std.testing.expectEqual(.forward, slot.motion_aside);
    try std.testing.expect(slot.object.flags.no_collisions);
    try expectVector(.{ 0, 0, 10000 + going_reach }, slot.state.jump.to.vector());
    // Gone, it flies ahead, jumping, and then leaves the mission, far below.
    while (slot.state.jump.step.out == .going) nextFrame(&mission, ctx, ship);
    try std.testing.expectEqual(.forward, slot.motion);
    try std.testing.expect(slot.object.flags.jumping);
    while (slot.object.order_count > 0) nextFrame(&mission, ctx, ship);
    try std.testing.expect(slot.object.flags.disabled);
    try std.testing.expect(!slot.object.flags.jumping);
    try std.testing.expect(!slot.object.flags.no_collisions);
    try std.testing.expectEqual(gone_depth, slot.object.root.position.y);
}

test "the Boridin breakaway lets go of its core's glow as it charges" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    const ship = try mission.add(.of(.boridin_breakaway), .{ 0, 0, 10000 });
    const slot = mission.slot(ship);
    slot.extra = try create.extra.makeGlow(gpa, &create.extra.testing.images, null, @splat(0), &explode.breakaway_core_sparks);
    const ctx = mission.orders();
    _ = try aigeneric.push(ctx, ship, .jump_out, .none);
    // Held still, it keeps its glow; as it starts to charge, the glow goes.
    nextFrame(&mission, ctx, ship);
    try std.testing.expectEqual(OutStep.stilling, slot.state.jump.step.out);
    try std.testing.expect(slot.extra != null);
    while (slot.state.jump.step.out == .stilling) nextFrame(&mission, ctx, ship);
    try std.testing.expectEqual(null, slot.extra);
}

test "a jump out that names a ship gives way to a jump in beside it" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    const target = try mission.add(.of(.predator), .{ 0, 0, 80000 });
    const turned = math.rotation(.y, std.math.pi / 2.0);
    objects.setOrientation(&mission.slot(target).object, &mission.slot(target).drawn, turned);
    const ship = try mission.add(.of(.predator), .{ 0, 0, 10000 });
    const slot = mission.slot(ship);
    slot.motion = .forward;
    const ctx = mission.orders();
    _ = try aigeneric.pushShip(ctx, ship, .jump_out_spread, target, null);
    slot.orders[0].sequence = 1;
    while (slot.orders[0].order == .jump_out_spread) nextFrame(&mission, ctx, ship);
    // Jump In of the matching number takes over, at the same place in the group.
    try std.testing.expectEqual(Order.jump_in_spread, slot.orders[0].order);
    try std.testing.expectEqual(1, slot.orders[0].sequence);
    try std.testing.expectEqual(target, slot.orders[0].target.slotIn(mission.objects));
    try std.testing.expect(!slot.object.flags.disabled);

    // It arrives to the target's left, turned as the target is, and is placed far behind that to
    // fly in from.
    nextFrame(&mission, ctx, ship);
    const arrival = mission.slot(target).drawn.point(.{ -aigeneric.abreast_spacing, 0, 0 });
    try expectVector(arrival, slot.state.jump.destination.vector());
    try expectVector(arrival - math.forward(turned) * @as(Vector, @splat(arrival_distance)), slot.drawn.position);
    try std.testing.expectEqual(turned, slot.drawn.orientation);
    try std.testing.expect(slot.object.flags.jumping);
    try std.testing.expect(slot.object.flags.no_collisions);
    // It flashes in, then flies in by its own motion, no longer jumping.
    while (slot.motion != .jump_in) nextFrame(&mission, ctx, ship);
    try std.testing.expect(!slot.object.flags.jumping);
    // Once in, it flies ahead again at full throttle, colliding again, and holds its place in the
    // formation a while, rolling and pitching by it, before its order ends.
    while (slot.state.jump.step.in == .flying) nextFrame(&mission, ctx, ship);
    try std.testing.expectEqual(.forward, slot.motion);
    try std.testing.expectEqual(ai.full_throttle, slot.object.throttle);
    try std.testing.expect(!slot.object.flags.no_collisions);
    nextFrame(&mission, ctx, ship);
    try std.testing.expectEqual(-settle_input, slot.object.roll_input);
    try std.testing.expectEqual(settle_input, slot.object.pitch_input);
    const settled = mission.clock.frame_start;
    while (slot.object.order_count > 0) nextFrame(&mission, ctx, ship);
    try std.testing.expect(mission.clock.frame_start >= settled + settle_ticks - test_frame);
}

test "the player's arrival is watched from a cutaway, and ends in the cockpit" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    const target = try mission.add(.of(.predator), .{ 0, 0, 80000 });
    const slot = mission.slot(player);
    slot.motion = .forward;
    const ctx = mission.orders();
    _ = try aigeneric.pushShip(ctx, player, .jump_in, target, null);
    nextFrame(&mission, ctx, player);
    try std.testing.expect(switch (mission.player.viewing.view) {
        .jump_in_close, .jump_in_ahead, .jump_in_aside => true,
        else => false,
    });
    try std.testing.expect(mission.player.viewing.locked);
    try std.testing.expect(mission.player.jumping_in);
    // As it flies in, the view shakes less and less.
    while (slot.state.jump.step.in != .flying) nextFrame(&mission, ctx, player);
    nextFrame(&mission, ctx, player);
    try std.testing.expectEqual(1, mission.shake);
    nextFrame(&mission, ctx, player);
    try std.testing.expect(mission.shake < 1);
    while (slot.object.order_count > 0) nextFrame(&mission, ctx, player);
    try std.testing.expect(!mission.player.jumping_in);
    try std.testing.expectEqual(camera.View.cockpit, mission.player.viewing.view);
    try std.testing.expect(!mission.player.viewing.locked);
}

test "the host applies the player's jump rules to a joined pilot's ship" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), @splat(0));
    const pilot = try mission.add(.of(.predator), .{ 0, 0, 10000 });
    const other = try mission.add(.of(.predator), .{ 0, 0, 20000 });
    const marked = try mission.add(.of(.predator), .{ 0, 0, 30000 });
    all.players = 2;
    _ = all.bindParticipant(all.joinParticipant(pilot).?, .of(all, pilot)).?;
    const ctx = mission.orders();
    for ([_]u16{ pilot, other }) |ship| {
        try std.testing.expect(try aigeneric.push(ctx, ship, .jump_out, .none));
        mission.slot(ship).object.flags.sent_off = true;
    }
    mission.slot(marked).object.flags.jumping = true;
    while (mission.slot(pilot).object.order_count > 0) {
        nextFrame(&mission, ctx, pilot);
        aigeneric.objectOrders(ctx, other);
    }
    // As the player's jump does, the pilot's jump ends every object's jumping, and leaves the
    // pilot's ship sent off rather than disabled.
    try std.testing.expect(!mission.slot(marked).object.flags.jumping);
    try std.testing.expect(!mission.slot(pilot).object.flags.disabled);
    // Any other ship that leaves is disabled.
    while (mission.slot(other).object.order_count > 0) nextFrame(&mission, ctx, other);
    try std.testing.expect(mission.slot(other).object.flags.disabled);
}

/// Runs a frame of the host's mission `host`: the orders of the ship in slot `index`, against
/// `ctx`. Then the pilot's machine `here` shows the host's jumps in `world`.
fn mirroredFrame(host: *gameobj.testing.Mission, ctx: aigeneric.Context, index: u16, here: *gameobj.testing.Mission, world: gameobj.World) void {
    nextFrame(host, ctx, index);
    here.clock.frame_start = host.clock.frame_start;
    var room: [4]Shown = undefined;
    mirror(world, capture(host.objects, &room));
}

test "a pilot's machine shows the host's jump of its ship" {
    const gpa = std.testing.allocator;
    var host: gameobj.testing.Mission = undefined;
    try host.init(gpa);
    defer host.deinit();
    var here: gameobj.testing.Mission = undefined;
    try here.init(gpa);
    defer here.deinit();
    for ([_]*gameobj.testing.Mission{ &host, &here }) |mission| {
        _ = try mission.add(.of(.predator), @splat(0));
        _ = try mission.add(.of(.predator), .{ 0, 0, 10000 });
        _ = try mission.add(.of(.predator), .{ 0, 0, 80000 });
    }
    const pilot: u16 = 1;
    const target: u16 = 2;
    host.objects.players = 2;
    _ = host.objects.bindParticipant(host.objects.joinParticipant(pilot).?, .of(host.objects, pilot)).?;
    // The pilot's machine shows the pilot's ship as the player's.
    here.objects.player = pilot;
    var effects: effect.Effects = undefined;
    try effect.testing.init(&effects, gpa);
    defer effect.testing.deinit(&effects);
    var world = here.world();
    world.jump_effects = &effects;
    const ctx = host.orders();
    _ = try aigeneric.pushShip(ctx, pilot, .jump_out, target, null);

    // The pilot watches its ship jump out from the jump's view. As the ship charges, its trails
    // and lights show, and once it has gone, its flare.
    mirroredFrame(&host, ctx, pilot, &here, world);
    try std.testing.expectEqual(camera.View.jump_out, here.player.viewing.view);
    const record = mirroredOf(&effects, pilot).?;
    var shown: effect.Shown = .{};
    while (host.slot(pilot).running(.jump_out) != null) {
        mirroredFrame(&host, ctx, pilot, &here, world);
        if (host.slot(pilot).running(.jump_out) != null) shown = shown.with(record.shown);
    }
    try std.testing.expectEqual(effect.Shown{ .trails = true, .lights = true, .flare = true }, shown);

    // Its jump in beside the target is watched from a cutaway, and the flare, the burst and the
    // trails show where the host's ship starts.
    try std.testing.expect(switch (here.player.viewing.view) {
        .jump_in_close, .jump_in_ahead, .jump_in_aside => true,
        else => false,
    });
    try std.testing.expect(here.player.jumping_in);
    try std.testing.expectEqual(effect.Shown{ .trails = true, .burst = true, .flare = true }, record.shown);
    try std.testing.expectEqual(arrivalStart(host.slot(pilot)).position, record.flare.?.object.position);
    // As the ship flies in, the pilot's view shakes less and less.
    while (host.slot(pilot).state.jump.step.in != .flying) mirroredFrame(&host, ctx, pilot, &here, world);
    try std.testing.expectEqual(1, here.shake);
    mirroredFrame(&host, ctx, pilot, &here, world);
    try std.testing.expect(here.shake > 0 and here.shake < 1);
    // Once the host's order ends, the view goes back to the cockpit and the record goes.
    while (host.slot(pilot).object.order_count > 0) mirroredFrame(&host, ctx, pilot, &here, world);
    try std.testing.expect(!here.player.jumping_in);
    try std.testing.expectEqual(camera.View.cockpit, here.player.viewing.view);
    for (effects.records) |held| try std.testing.expectEqual(null, held);
}

test "the player hears their own ship jump in, however long the jump" {
    const hog_snd = @import("hog_snd.zig");
    const sounds = @import("sound3d/sounds.zig");
    var speaker: hog_snd.testing.Speaker = undefined;
    try speaker.init(4, null);
    defer speaker.deinit();
    const bank = comptime hog_snd.testing.bank(80);
    speaker.sound.open3D(try @import("../../formats/fat.zig").Bank.parse(&bank), &.{});
    for ([_]ArrivalSound{ .heard, .original }) |arrival_sound| {
        var mission: gameobj.testing.Mission = undefined;
        try mission.init(std.testing.allocator);
        defer mission.deinit();
        // The listener stays at the start, far beyond the sound's reach from the arrival.
        const player = try mission.add(.of(.predator), @splat(0));
        const target = try mission.add(.of(.predator), .{ 0, 0, 1000000 });
        var ctx = mission.orders();
        speaker.hear(&ctx.world);
        ctx.world.arrival_sound = arrival_sound;
        _ = try aigeneric.pushShip(ctx, player, .jump_in, target, null);
        nextFrame(&mission, ctx, player);
        speaker.heard();
        const heard = for (speaker.sound.voices_3d[0..speaker.sound.voice_3d_count]) |voice| {
            if (voice.owner == player and voice.sound == @backingInt(sounds.Sound.jumpin)) break true;
        } else false;
        try std.testing.expectEqual(arrival_sound == .heard, heard);
        sound3d.endAll(&speaker.sound);
    }
}

test "the ships that jump out with the player's form up behind it" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    const target = try mission.add(.of(.predator), .{ 0, 0, 100000 });
    const wing = [_]u16{ try mission.add(.of(.predator), .{ 5000, 0, 0 }), try mission.add(.of(.predator), .{ -5000, 0, 0 }) };
    const ctx = mission.orders();
    for ([_]u16{ player, wing[0], wing[1] }, 0..) |index, sequence| {
        _ = try aigeneric.pushShip(ctx, index, .jump_out, target, null);
        mission.slot(index).orders[0].sequence = @intCast(sequence);
    }
    mission.clock.frame_start = test_frame;
    for ([_]u16{ player, wing[0], wing[1] }) |index| aigeneric.objectOrders(ctx, index);
    // The player's ship leads, a row ahead of the next, which holds two abreast.
    try expectVector(.{ 0, 0, -formation_spacing }, mission.slot(player).drawn.position);
    try expectVector(.{ -formation_spacing, 0, -3 * formation_spacing }, mission.slot(wing[0]).drawn.position);
    try expectVector(.{ formation_spacing, 0, -3 * formation_spacing }, mission.slot(wing[1]).drawn.position);
    for (wing) |index| {
        const slot = mission.slot(index);
        try std.testing.expect(slot.state.jump.with_player);
        try std.testing.expect(slot.object.flags.no_collisions);
        try std.testing.expectEqual(formation_speed, slot.object.velocity.z);
        try std.testing.expectEqual(formation_speed / gameobj.testing.flight.max_speed, slot.object.throttle);
        try expectVector(.{ 0, 0, 100000 }, slot.state.jump.destination.vector());
    }
    // They hold their places a while before they go.
    for (0..formation_wait / test_frame - 1) |_| nextFrame(&mission, ctx, wing[0]);
    try std.testing.expectEqual(OutStep.aligning, mission.slot(wing[0]).state.jump.step.out);
    nextFrame(&mission, ctx, wing[0]);
    try std.testing.expectEqual(OutStep.stilling, mission.slot(wing[0]).state.jump.step.out);
}

test "a ship that lists components flies in from farther behind" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    const target = try mission.add(.of(.predator), .{ 0, 0, 80000 });
    const ship = try mission.add(.of(.predator), .{ 0, 0, 10000 });
    const slot = mission.slot(ship);
    slot.object.flags.components = true;
    const ctx = mission.orders();
    _ = try aigeneric.pushShip(ctx, ship, .jump_in, target, null);
    nextFrame(&mission, ctx, ship);
    try expectVector(.{ 0, 0, 80000 - arrival_distance_components }, slot.drawn.position);
}

test markJumping {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    const base = try mission.add(.of(.predator), .{ 0, 0, 5000 });
    const launching = try mission.add(.of(.predator), .{ 0, 0, 5000 });
    const pod = try mission.add(.of(.predator), .{ 90000, 0, 0 });
    mission.slot(pod).object.type = .of(.fuel_pod);
    const other = try mission.add(.of(.predator), .{ 0, 0, 9000 });
    _ = try aigeneric.pushShip(mission.orders(), launching, .launch, base, null);
    // What is in the way holds, with what launches from it, and every fuel pod.
    markJumping(mission.objects, base);
    for ([_]u16{ base, launching, pod }) |index| try std.testing.expect(mission.slot(index).object.flags.jumping);
    try std.testing.expect(!mission.slot(other).object.flags.jumping);
}

test arrivalView {
    const Random = @import("../random.zig").Random;
    const Draw = struct {
        /// The share `rand` gives with `random`.
        fn share(random: u15) f32 {
            return @as(f32, @floatFromInt(random)) / Random.max;
        }
    };
    // A quarter of the time the close view, half the time the view ahead, and a quarter the view
    // aside.
    try std.testing.expectEqual(camera.View.jump_in_close, arrivalView(Draw.share(0)));
    try std.testing.expectEqual(camera.View.jump_in_close, arrivalView(Draw.share(8191)));
    try std.testing.expectEqual(camera.View.jump_in_ahead, arrivalView(Draw.share(8192)));
    try std.testing.expectEqual(camera.View.jump_in_ahead, arrivalView(Draw.share(24575)));
    try std.testing.expectEqual(camera.View.jump_in_aside, arrivalView(Draw.share(24576)));
    try std.testing.expectEqual(camera.View.jump_in_aside, arrivalView(Draw.share(32767)));
}

test "State.effectPlace" {
    // A zeroed state has no record; a record kept is found again, and let go is gone.
    var state = std.mem.zeroes(State);
    try std.testing.expectEqual(null, state.effectPlace());
    state.keepEffect(0);
    try std.testing.expectEqual(1, @backingInt(state.effect));
    try std.testing.expectEqual(0, state.effectPlace());
    state.keepEffect(effect.max_records - 1);
    try std.testing.expectEqual(effect.max_records - 1, state.effectPlace());
    state.keepEffect(null);
    try std.testing.expectEqual(.null, state.effect);
    try std.testing.expectEqual(null, state.effectPlace());
}

test showFinest {
    const gpa = std.testing.allocator;
    var gun: create.testing.Model = undefined;
    try gun.init(gpa);
    defer gun.deinit(gpa);
    var carrier: objects.testing.Carrier = undefined;
    carrier.init(.{ 0, 0, 1000 });
    var model = try carrier.build(gpa, &gun);
    defer model.deinit(gpa);
    gameobj.linkParts(&model, &carrier.parts.source);
    const mounted = &model.mounts[0].model;
    // Each part, the model's own and those of the model mounted on it, is drawn at its finest, and
    // then by its distance again.
    showFinest(&model, true);
    for (model.parts) |part| try std.testing.expect(part.object.flags.finest);
    for (mounted.parts) |part| try std.testing.expect(part.object.flags.finest);
    showFinest(&model, false);
    for (model.parts) |part| try std.testing.expect(!part.object.flags.finest);
    for (mounted.parts) |part| try std.testing.expect(!part.object.flags.finest);
}
