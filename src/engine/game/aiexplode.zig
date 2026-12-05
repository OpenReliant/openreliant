//! Order 11, Explode: what a destroyed object does until it is gone. `object_destroyed`
//! ([`ai.zig`](ai.zig)) gives it, and the object runs nothing else from then on. **Unknown:** its
//! source file, which no assertion names: the code lies between `aidock.cpp`'s and
//! `aifight.cpp`'s, so this module is named for the order, as theirs are for theirs.
//!
//! `order_explode_init` (`0x00408610`) picks a mode by what the object is, and each mode has an
//! `init` and an `update` in `explode_modes` (`0x004E1798`). A ship's (`explode_ship_init`,
//! `0x004086F0`, and `explode_ship`, `0x00408A60`) picks one of three styles of going, each with
//! its own `init` and `update` in `explode_style_inits` and `explode_style_updates`
//! (`0x004E1740`, `0x004E174C`), and ends in a blast ([`explode.zig`](explode.zig)), after which
//! the ship is retired (`create.retire`).
//!
//! The styles leave fireballs, burning bits and a torpedo's shockwave behind
//! ([`explode.zig`](explode.zig), [`shockwave.zig`](shockwave.zig)).
//!
//! A ship that lists components loses its hull, or the one component the order is aimed at, to
//! the component losses (`objects.loseComponents`). An asteroid goes up in a fireball, a large one
//! leaving three smaller in its place, and the limpet car leaves its pod.
//!
//! A ship's end credits the player with the kill where the player's ship struck it last
//! (`killCredit`), takes a pilot of the player's wing off it (`pilots.Wingmen.lose`), and posts
//! its Destroyed event (`events.destroyed`).
//!
//! Order 43, Huuuuuuuge Explosion, lies with Explode (`huge`): it sets the Uber Explode off where
//! the object stands ([`explode/uber.zig`](explode/uber.zig)).

const std = @import("std");
const assert = std.debug.assert;

const math = @import("../surrender/math.zig");
const Vector = math.Vector;
const Vec3 = @import("../../formats/shp.zig").Vec3;
const ai = @import("ai.zig");
const aigeneric = @import("aigeneric.zig");
const Context = aigeneric.Context;
const camera = @import("camera.zig");
const create = @import("create.zig");
const deathmatch = @import("deathmatch.zig");
const events = @import("mission/events.zig");
const explode = @import("explode.zig");
const gameobj = @import("gameobj.zig");
const moments = @import("moments.zig");
const objects = @import("objects.zig");
const shockwave = @import("shockwave.zig");
const GameObject = gameobj.GameObject;
const Random = @import("../random.zig").Random;
const radio = @import("radio.zig");
const xtrabits = @import("xtrabits.zig");

/// What the order does, by what the object is.
pub const Mode = enum(i16) {
    /// A ship that lists no components, and the troop car.
    ship = 0,
    /// A ship that lists components, going as a whole.
    hull = 1,
    /// One of a ship's components, which the order is aimed at.
    component = 2,
    asteroid = 3,
    limpet_car = 4,

    /// `order_explode_init`'s choice.
    pub fn of(object: *const GameObject, target: aigeneric.Target) Mode {
        return switch (object.type.base()) {
            .troop_car => .ship,
            .limpet_car => .limpet_car,
            else => if (object.type.base().isAsteroid())
                .asteroid
            else if (!object.flags.components)
                .ship
            else if (!target.isWhole())
                .component
            else
                .hull,
        };
    }
};

/// How a ship goes.
pub const Style = enum(i16) {
    /// It drifts on unpowered, spinning ever slower, for two to four seconds, then blows up.
    spin_out = 0,
    /// It drifts on unpowered, no longer turning, and bursts at once.
    burst = 1,
    /// It stops dead and blows up at once.
    halt = 2,
};

/// What the order keeps in the object's order state. `init` writes the mode and the style before
/// anything reads them.
pub const State = extern struct {
    mode: Mode,
    _unknown_02: u16,
    /// The tick past which it blows up.
    end: i32,
    /// A ship's.
    style: Style,
    _unknown_0a: u16,
    /// A spinning ship's turn a step, as angles, at the full length of its spin.
    spin: Vec3,
    /// The bits a spinning ship has left to trail behind it.
    trail: i16,
    _unknown_1a: [aigeneric.state_size - 0x1A]u8,

    comptime {
        assert(@offsetOf(State, "end") == 0x4);
        assert(@offsetOf(State, "style") == 0x8);
        assert(@offsetOf(State, "spin") == 0xC);
        assert(@offsetOf(State, "trail") == 0x18);
        assert(@sizeOf(State) == aigeneric.state_size);
    }
};

/// What `object_destroyed` leaves in the order's data.
pub const Data = extern struct {
    /// Whether a ship may spin out: set by a blow to its armour, clear once its pilot has
    /// ejected.
    may_spin: bool,

    comptime {
        assert(@offsetOf(Data, "may_spin") == 0x0);
        assert(@sizeOf(Data) == 1);
    }
};

/// `order_explode_init` (`0x00408610`) picks the mode by what the object is (`Mode.of`) and runs
/// that mode's init (`explode_modes`), then what the start shows (`seen`).
///
/// In an arena, the scenario releases the ship's power-up or drops its carried objectives first
/// (`mp_pilot_release_powerup`, 0x004AF120).
pub fn init(ctx: Context, index: u16) void {
    const all = ctx.world.objects;
    if (ctx.world.damage_rules == .arena) all.arena_scenario.releaseShip(all, index);
    const slot = &all.slots[index];
    const state = &slot.state.explode;
    state.mode = .of(&slot.object, slot.orders[0].target.resolve(ctx.world.objects));
    switch (state.mode) {
        .ship => shipInit(ctx, index),
        .hull, .component => {},
        .asteroid => asteroidInit(ctx, index),
        .limpet_car => limpetCarInit(ctx, index),
    }
    seen(ctx.world, index);
    moments.note(ctx.world, index, .{ .started = .explode });
}

// --- What the order shows ----------------------------------------------------------------------

// OpenReliant's: the order splits into what it decides, which its init and update do, and what it
// shows, which they run through `heard`, `seen`, `trail` and `ended`. A network client decides
// nothing: it takes the order's state from the host, and the host's moments (`moments`), and runs
// only what the order shows (`started`, `frameShown`, `endShown`), by the same code.

/// What the start of the order is heard as: a ship's explosion, where the camera is close. The
/// game plays it before anything else of the ship's end.
fn heard(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    if (slot.state.explode.mode != .ship) return;
    const at = slot.drawn.position;
    if (explode.soundClass(world, at) == .guaranteed) explode.sound(world, at, .guaranteed);
}

/// What the start of the order shows once its state is decided. A ship that goes up, as a
/// spinning or halting one does, and the limpet car, set off a bang of their size; a halting
/// torpedo also sets off its chain of fireballs and its shockwave. A hull's or a component's
/// parts run out of armour, for the component losses to take them away.
fn seen(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    const state = &slot.state.explode;
    switch (state.mode) {
        .ship => {
            if (state.style == .burst) return;
            explode.fireballAt(world, slot.drawn.position, .{ .size = slot.object.radius });
            if (state.style == .halt and slot.object.type.base().isTorpedo()) torpedoGoes(world, index);
        },
        .limpet_car => explode.fireballAt(world, slot.drawn.position, .{ .size = slot.object.radius }),
        .hull => hullInit(world, index),
        .component => componentInit(world, index),
        .asteroid => {},
    }
}

/// What the start of the order shows and is heard as, on a machine that learns from another that
/// the order began (`heard`, `seen`).
pub fn started(world: gameobj.World, index: u16) void {
    heard(world, index);
    seen(world, index);
}

/// What the running order shows in a frame, on a machine that decides none of it: a spinning or
/// halting ship spins on and leaves its trail until its end (`goesOn`).
pub fn frameShown(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    if (slot.state.explode.mode == .ship) _ = goesOn(world, slot);
}

/// What the order's end shows, on a machine that learns from another that it ended: a ship's end
/// (`ended`), a rock's fireball (`rockGoes`) or the limpet car's blast (`carGoes`).
pub fn endShown(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    switch (slot.state.explode.mode) {
        .ship => ended(world, index),
        .asteroid => rockGoes(world, slot),
        .limpet_car => carGoes(world, index),
        .hull, .component => {},
    }
}

/// What a ship's end shows: a burst in its own way, a blast otherwise, and a torpedo nothing, having
/// gone up as it stopped.
fn ended(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    switch (slot.state.explode.style) {
        .burst => explode.burst(world, index),
        .spin_out, .halt => if (!slot.object.type.base().isTorpedo()) explode.blast(world, index),
    }
}

/// `order_explode` (`0x004086A0`) runs the mode's update.
pub fn update(ctx: Context, index: u16) void {
    switch (ctx.world.objects.slots[index].state.explode.mode) {
        .ship => shipUpdate(ctx, index),
        .hull => hullUpdate(ctx, index),
        // `explode_component` (`0x00409260`): the component is lost, and the order is done.
        .component => aigeneric.end(ctx, index),
        .asteroid => asteroidUpdate(ctx, index),
        .limpet_car => limpetCarUpdate(ctx, index),
    }
}

/// How far the Huuuuuuuge Explosion reaches, and for how long, in ticks (`0x004086C8`,
/// `0x004086C3`).
const huge_size: f32 = 50000;
const huge_duration = 1500;

/// `order_huuuuuuuge_explosion` (`0x004086C0`), the update of order 43, whose init does nothing:
/// sets the Uber Explode off where the object stands, the object its owner (`explode.uberExplode`),
/// and pops.
pub fn huge(ctx: Context, index: u16) void {
    explode.uberExplode(ctx.world, index, ctx.world.objects.slots[index].drawn, huge_size, huge_duration);
    moments.note(ctx.world, index, .{ .started = .huuuuuuuge_explosion });
    aigeneric.end(ctx, index);
}

/// What the Huuuuuuuge Explosion shows on a machine that learns from another that it went off at
/// tick `at`: the Uber Explode's look, its age the host's (`explode.Uber.replay`). The ships
/// it catches are the host's to decide.
pub fn hugeShown(world: gameobj.World, index: u16, at: i32) void {
    const explosions = world.explosions orelse return;
    const place = world.objects.slots[index].drawn;
    explosions.uber.replay(world, .{ .owner = index, .place = place, .size = huge_size, .started = at, .duration = huge_duration }, explosions.settings.uber);
}

// --- A ship that lists components --------------------------------------------------------------

/// `explode_hull_init` (`0x00409170`): each part of the hull in the root's child list, whatever it
/// hangs from (`objects.Model.rootChildren`), but a part of a damaged model, runs out of armour,
/// for the component losses to take its assembly away (`objects.loseComponents`).
fn hullInit(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    const model = if (slot.model) |*live| live else return;
    var children = model.rootChildren();
    while (children.next()) |child| {
        if (child.part.flags.damaged or child.part.class != .hull) continue;
        model.parts[child.index].armor = spent_armor;
        model.destroyed = true;
    }
}

/// `explode_hull` (`0x004091E0`): a disabled ship ends as its hull holding it together does
/// (`ai.hullLost`); any other's order is done, the hull left to the component losses.
fn hullUpdate(ctx: Context, index: u16) void {
    if (ctx.world.objects.slots[index].object.flags.disabled) return ai.hullLost(ctx, index);
    aigeneric.end(ctx, index);
}

/// `explode_component_init` (`0x00409200`): the component the order is aimed at, where it is
/// shown, runs out of armour, and the model holding it takes it away (`objects.loseComponents`).
fn componentInit(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    const model = if (slot.model) |*live| live else return;
    const part = slot.component(slot.orders[0].target.part() orelse return) orelse return;
    if (part.hidden) return;
    part.armor = spent_armor;
    if (model.holding(part)) |holder| holder.destroyed = true;
}

/// The armour a part is left with to be lost (`0x004091AA`, `0x00409226`).
const spent_armor: f32 = -1;

// --- An asteroid -------------------------------------------------------------------------------

/// `explode_asteroid_init` (`0x00409270`): it goes up the frame after, and moves no more.
fn asteroidInit(ctx: Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    slot.state.explode.end = ctx.world.clock.frame_start;
    slot.object.flags.unpowered = true;
    slot.object.flags.frozen = true;
}

/// A rock's fireball, times its radius, and how large a rock must be, as its `visibility`, for
/// three smaller to take its place (`0x004DC4E0`, `0x004DC4D8`), each so much the size of the
/// last (`0x004DC4DC`), standing its radius times `fragment_reach` from where it was, a turn of
/// `fragment_turn` apart about the X axis (`0x004DC3D8`, `0x004DC4D4`).
///
/// **Improvement:** the game turns them by 1.88496, three fifths of a half turn rounded;
/// OpenReliant computes it.
const rock_fireball: f32 = 1.5;
const least_breaking: f32 = 0.16;
const fragment_share: f32 = 0.4;
const fragment_reach: f32 = 3;
const fragment_turn: f32 = 0.6 * std.math.pi;
/// How many fragments a breaking rock leaves (`0x0040935F`).
const fragments = 3;
/// The fragments are asteroids from the third of the seven, one of the four from it: types from
/// `0x7B` (`0x0040937A`, `0x00409387`).
const fragment_first = 2;
const fragment_kinds = 4;

/// `explode_asteroid` (`0x004092A0`): once its moment has passed, a fireball as wide as
/// `rock_fireball` of its radius, lighting what is round it, and it is retired. Where it is large
/// enough, `fragments` smaller asteroids, `fragment_share` of its size, take its place, each turned
/// a further `fragment_turn` about the X axis and standing `fragment_reach` of its own radius along
/// its nose from where the rock was, still and colliding with nothing.
///
/// The game also counts the asteroids it makes, for its log alone.
fn asteroidUpdate(ctx: Context, index: u16) void {
    const world = ctx.world;
    const all = world.objects;
    const slot = &all.slots[index];
    if (!(slot.state.explode.end < ctx.world.clock.frame_start)) return;
    const at = slot.drawn.position;
    const size = slot.object.visibility * fragment_share;
    rockGoes(world, slot);
    moments.note(world, index, .{ .ended = .explode });
    create.retire(ctx, index);
    if (size < least_breaking) return;
    var turn_count: usize = fragments;
    while (turn_count > 0) : (turn_count -= 1) {
        const kind = gameobj.Type.asteroid(fragment_first + @as(usize, world.random.below(fragment_kinds)));
        const fragment = create.make(world, null, kind) catch null orelse return;
        const piece = &all.slots[fragment];
        const turn = math.fromAngles(@as(f32, @floatFromInt(turn_count)) * fragment_turn, 0, 0);
        objects.setPlace(&piece.object, &piece.drawn, .{ .position = at + math.transform(turn, .{ 0, 0, piece.object.radius * fragment_reach }), .orientation = turn });
        piece.object.throttle = 0;
        piece.object.flags.no_collisions = true;
        piece.shrink(size);
    }
}

/// A rock's end: a fireball `rock_fireball` of its radius across, lighting what is round it.
fn rockGoes(world: gameobj.World, slot: *create.Slot) void {
    explode.fireballAt(world, slot.drawn.position, .{ .size = slot.object.radius * rock_fireball, .light = true });
}

// --- The limpet car ----------------------------------------------------------------------------

/// The model of the object in `slot`, where its first part still shows.
fn shownModel(slot: *create.Slot) ?*objects.Model {
    const model = if (slot.model) |*live| live else return null;
    if (model.parts.len == 0 or model.parts[0].hidden) return null;
    return model;
}

/// `explode_limpet_car_init` (`0x004094D0`): the car's Destroyed event is posted
/// (`events.destroyed`), and the car halts as a halting ship does (`halt`), with a trail to leave
/// which its update never reaches.
fn limpetCarInit(ctx: Context, index: u16) void {
    const world = ctx.world;
    events.destroyed(world, index, null);
    halt(world, &world.objects.slots[index]);
}

/// `explode_limpet_car` (`0x004095F0`): where the car's first part still shows, it is hidden, the
/// car blows up (`explode.blast`), and a limpet pod takes its slot, where that part was going;
/// otherwise the car blows up and is retired.
///
/// In a network game the original also tells the other players of the car's end (`0x004B9C70`).
/// OpenReliant's host runs it for every pilot.
fn limpetCarUpdate(ctx: Context, index: u16) void {
    const world = ctx.world;
    const all = world.objects;
    const slot = &all.slots[index];
    const model = shownModel(slot) orelse {
        carGoes(world, index);
        moments.note(world, index, .{ .ended = .explode });
        return create.retire(ctx, index);
    };
    const place = model.partPlace(0, .next).within(slot.object.placeAt(.next));
    carGoes(world, index);
    moments.note(world, index, .{ .ended = .explode });
    create.resetSlot(ctx, index);
    const pod = create.make(world, index, .of(.limpet_pod)) catch null orelse return;
    const replaced = &all.slots[pod];
    objects.setPlace(&replaced.object, &replaced.drawn, place);
}

/// The limpet car's end: its first part, where it still shows, is hidden, and the car blows up
/// (`explode.blast`).
fn carGoes(world: gameobj.World, index: u16) void {
    if (shownModel(&world.objects.slots[index])) |model| model.parts[0].hidden = true;
    explode.blast(world, index);
}

/// A ship moving slower than this as it is destroyed is watched from behind, pulling away; one
/// faster from where the camera was (`0x004DC440`).
const slow: f32 = 100;

/// `explode_ship_init` (0x004086F0) starts the ship's explosion and plays its sound if the
/// camera is close. In a stock arena, a fighter spins out and the dying pilot is protected
/// from further damage. Elsewhere torpedoes and the player's ejection pod halt, and other
/// ships take a random style. The arena host records the death before checking kill credit.
/// The simulation then marks a lost wingman and posts the ship's Destroyed event.
/// In the campaign, the camera follows the player's dying ship and the mission ends.
/// Destroying the pod during the ejection cutaway leaves the camera and mission running.
///
/// The original arena also announces the kill and immediately retires proximity mines
/// ([#1368](https://github.com/OpenReliant/openreliant/issues/1368)).
fn shipInit(ctx: Context, index: u16) void {
    const world = ctx.world;
    const slot = &world.objects.slots[index];
    const object = &slot.object;
    const state = &slot.state.explode;
    heard(world, index);

    const players = index == world.objects.player;
    const cutaway = world.player.showing != .everything;
    const stock_fighter = world.damage_rules == .arena and world.objects.arena_boundary != null and world.objects.playerBinding(index) != null;
    if (stock_fighter) object.invulnerable = ._unknown_4;
    state.style = if (stock_fighter)
        .spin_out
    else if (object.type.base().isTorpedo() or (players and cutaway))
        .halt
    else
        @fromBackingInt(@intCast(xtrabits.objectRandom15(object) % std.enums.values(Style).len));
    if (world.damage_rules == .arena) {
        const scenario = &world.objects.arena_scenario;
        switch (scenario.*) {
            .tag_bomb => |*round| round.bomb.destroyed(world, index),
            .hunt_the_shadow => |*round| round.shadow.destroyed(world, index),
            .vampires => |*round| round.infection.destroyed(world, index),
            else => {},
        }
        deathmatch.recordDeath(world.objects, index);
    }
    if (world.damage_rules == .cooperative and world.objects.playerBinding(index) != null) {
        const pilot = &world.objects.player_states[index].membership.joined;
        if (pilot.ending == .playing or pilot.ending == .ejecting) {
            pilot.ending = .destroyed;
            pilot.lost_at = world.clock.viewTime();
        }
    }
    killCredit(world, index);
    world.objects.wingmen.lose(object.pilot);
    events.destroyed(world, index, null);

    if (players and !cutaway) {
        const view: camera.View = switch (state.style) {
            .spin_out => if (movingSlowly(slot, world.view())) .pull_back else .watch,
            .burst => .watch_marker,
            .halt => .pull_back,
        };
        _ = camera.switchView(world, view, index, true, true);
        if (world.damage_rules != .arena) world.player.ending = .destroyed;
    }

    switch (state.style) {
        .spin_out => spinOutInit(ctx, index),
        .burst => burstInit(object, state),
        .halt => haltInit(ctx, index),
    }
}

/// `explode_kill_credit` (`0x00408500`) credits an eligible hostile ship or arena pilot to the last attacker.
/// The local campaign also remarks on the loss of a ship from the player's wing. Clear the
/// exploding flag while preparing the lines so that the dying pilot can speak.
///
/// The campaign skips this when the radio channels are closed. A co-op client applies its own
/// channel setting to the kill remark.
pub fn killCredit(world: gameobj.World, index: u16) void {
    const channels_open = world.player.remarks.kill_credit;
    if (!channels_open and world.damage_rules == .campaign) return;
    const all = world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    const flags = object.flags;
    object.flags.exploding = false;
    defer object.flags = flags;
    const arena_pilot = world.damage_rules == .arena and all.playerBinding(index) != null;
    if ((object.side == .hostile or arena_pilot) and credited(slot)) deathmatch.creditDestruction(world, index, .open_only);
    if (channels_open and object.wing == .player) radio.shipLost(world, index);
}

/// Whether the player's kill of the ship in `slot` counts: a fighter by its type's class, a Kamov,
/// a Kurgan or a Gurevich.
fn credited(slot: *const create.Slot) bool {
    if (slot.combat) |combat| if (combat.class == .fighter) return true;
    return switch (slot.object.type.base()) {
        .kamov, .kurgan, .gurevich => true,
        else => false,
    };
}

/// Whether the ship in `slot` was flying slower than `slow` as its end began: its cruise speed
/// (`ai.slotCruise`) times its throttle. A ship without flight stats counts as slow.
pub fn movingSlowly(slot: *const create.Slot, view: camera.View) bool {
    const cruise = ai.slotCruise(slot, view) orelse return true;
    return cruise * slot.object.throttle < slow;
}

/// `explode_ship` (`0x00408A60`): until its end the ship goes on in its style; then it blows up, a
/// burst in its own way and a torpedo not at all, having gone up as it stopped, and is retired.
///
/// The arena host captures the breakup before retiring the fighter, then spawns a replacement
/// under the same admission.
fn shipUpdate(ctx: Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    if (goesOn(ctx.world, slot)) return;
    if (ctx.world.damage_rules == .arena) deathmatch.Wreck.emit(ctx.world, index);
    ended(ctx.world, index);
    moments.note(ctx.world, index, .{ .ended = .explode });
    const all = ctx.world.objects;
    if (ctx.world.damage_rules == .arena) {
        if (all.playerBinding(index)) |pilot| {
            // explode_ship, 0x00408AD9: the respawned pilot has to wait before collecting pickups.
            all.player_states[pilot.participant.slot].membership.joined.pickups_after = ctx.world.clock.frame_start +| respawn_pickup_delay;
        }
    }
    create.retire(ctx, index);
}

const respawn_pickup_delay = 100;

/// A ship's explosion before its end: a spinning or halting ship spins on (`spin`). Returns
/// whether the end is still to come.
fn goesOn(world: gameobj.World, slot: *create.Slot) bool {
    const state = &slot.state.explode;
    if (world.clock.frame_start > state.end) return false;
    switch (state.style) {
        .spin_out, .halt => spin(world, slot),
        .burst => {},
    }
    return true;
}

/// The trail a spinning ship leaves: `trail_bits` bits (`0x00408BD4`, `0x00408D34`, `0x00409100`,
/// `0x004094F3`), a small bit of debris a frame while it has less than `trail_ticks` a bit left
/// (`0x00408F93`), from within half of `trail_spread` of it on each axis (`0x004DC4A8`), thrown out
/// backwards as `trail_throw` (`0x00409070`, `0x00409075`).
const trail_bits = 50;
const trail_ticks = 10;
const trail_spread: f32 = 500;
const trail_throw: explode.Bit.Throw = .{ .size = 0.1, .speed = 1 };

/// How long a spin-out lasts: this, and up to as long again (`0x004DC4C4`).
const spin_ticks = 200;

/// How fast a spin's turn shrinks to nothing as the end comes, a tick (`0x004DC4D0`).
const spin_fade: f32 = 0.005;

/// How far a spinning ship's turn a step ranges about its first two axes and about its third, half
/// of it either way (`0x004DC474`, `0x004DC4C0`); the limpet car's too.
const spin_range: Vector = .{ 0.05, 0.05, 0.3 };

/// `explode_spin_out_init` (`0x00408BC0`): a spinning ship drifts on unpowered for two to four
/// seconds, and goes up (`goesUp`); a torpedo, or a ship told not to spin, halts instead (`halt`).
fn spinOutInit(ctx: Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    const torpedo = if (slot.combat) |combat| combat.class == .torpedo else false;
    if (torpedo or !slot.orders[0].data.destroyed.may_spin) return halt(ctx.world, slot);
    const state = &slot.state.explode;
    state.trail = trail_bits;
    state.end = ctx.world.clock.frame_start + @as(i32, @intFromFloat(ctx.world.random.fraction() * spin_ticks)) + spin_ticks;
    goesUp(ctx.world, slot);
}

/// A ship stops dead (`stop`), with a trail to leave, and goes up (`goesUp`): how a halting ship,
/// a ship that may not spin out and the limpet car go.
fn halt(world: gameobj.World, slot: *create.Slot) void {
    slot.state.explode.trail = trail_bits;
    stop(slot);
    goesUp(world, slot);
}

/// The ship goes unpowered with a random turn a step (`randomSpin`): how a spinning or halting
/// ship, and the limpet car, begin to go. Its bang is what the start shows (`seen`).
fn goesUp(world: gameobj.World, slot: *create.Slot) void {
    slot.object.flags.unpowered = true;
    slot.state.explode.spin = randomSpin(world.random);
}

/// `explode_burst_init` (`0x004090F0`): a bursting ship drifts on unpowered, no longer turning.
fn burstInit(object: *GameObject, state: *State) void {
    state.trail = trail_bits;
    state.end = 0;
    object.flags.unpowered = true;
    object.holdStill();
}

/// `explode_halt_init` (`0x00408D20`): a halting ship stops dead and blows up at once (`halt`); a
/// torpedo's chain of fireballs and shockwave are what its start shows (`seen`, `torpedoGoes`).
fn haltInit(ctx: Context, index: u16) void {
    halt(ctx.world, &ctx.world.objects.slots[index]);
}

/// A halting torpedo's chain of fireballs where it is drawn, and a shockwave that harms the player
/// it passes from where its next step takes it.
fn torpedoGoes(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    chain(world, slot.drawn.position);
    shockwave.setOff(world, slot.object.placeAt(.next), .{
        .kind = .torpedo,
        .size = torpedo_shockwave_size,
        .life = torpedo_shockwave_life,
        .velocity = slot.object.velocity.vector(),
        .owner = .of(world.objects, index),
    });
}

/// A halting torpedo's shockwave, which harms the player it passes: how far it spreads, over how
/// many ticks (`0x00408F4D`, `0x00408F4B`).
const torpedo_shockwave_size: f32 = 6000;
const torpedo_shockwave_life = 100;

/// A torpedo's chain of lit fireballs: `chain_length` of them `chain_step` ticks apart, in steps of
/// 30 up to 150 ticks (`0x00408F27`, `0x00408F2A`), each less a share of `chain_lag`, so up to 19
/// ticks later; within half of `chain_spread` of it on each axis, and `chain_size` and up to
/// `chain_size_range` more across (`0x004DC4B8`, `0x004DC4CC`, `0x004DC44C`, `0x004DC4A8`).
const chain_length = 5;
const chain_step = 30;
const chain_lag: f32 = -20;
const chain_spread: f32 = 1500;
const chain_size: f32 = 1000;
const chain_size_range: f32 = 500;

/// A torpedo's chain of lit fireballs about `at`, each a little later than the last.
///
/// **Improvement:** the game draws them from its own random numbers; OpenReliant draws them from
/// the effects' (`gameobj.World.effects_random`), so the game's numbers don't depend on whether a
/// machine draws them.
fn chain(world: gameobj.World, at: Vector) void {
    const random = world.effectsRandom();
    for (0..chain_length) |n| {
        const offset = random.centredVector(@splat(chain_spread));
        const lag: i32 = @intFromFloat(random.fraction() * chain_lag);
        const size = random.fraction() * chain_size_range + chain_size;
        explode.fireballAt(world, offset + at, .{ .size = size, .light = true, .delay = @as(i32, @intCast(n)) * chain_step - lag });
    }
}

/// Stops the ship dead, with the four stores each halting end makes: no velocity, speed or
/// throttle, and its end at once.
fn stop(slot: *create.Slot) void {
    slot.object.velocity = .zero;
    slot.object.speed = 0;
    slot.object.throttle = 0;
    slot.state.explode.end = 0;
}

/// A turn a step either way about each axis, within `spin_range`.
fn randomSpin(random: *Random) Vec3 {
    return .of(random.centredVector(spin_range));
}

/// `explode_spin` (`0x00408F70`), a spinning or halting ship's update: it leaves its trail, a ship
/// a pilot has left (`gameobj.GameObject.Flags.abandoned`) only every other bit, and turns by its
/// spin, less and less as its end comes.
fn spin(world: gameobj.World, slot: *create.Slot) void {
    const state = &slot.state.explode;
    carryOn(world, slot, state.end - world.clock.frame_start, state.spin.vector(), &state.trail);
}

/// The step of `explode_spin` for a ship with `left` ticks to go, `turn` a step at the full
/// length of its spin and `bits` yet to leave (`trail`).
fn carryOn(world: gameobj.World, slot: *create.Slot, left: i32, turn: Vector, bits: *i16) void {
    trail(world, slot, left, bits);
    const share = @as(f32, @floatFromInt(left)) * spin_fade;
    slot.object.rotation = math.fromAngleVector(turn * @as(Vector, @splat(share)));
}

/// A spinning ship's trail, with `left` ticks to go and `bits` yet to leave: a bit of debris a
/// frame once it has less than `trail_ticks` a bit left, a ship a pilot has left
/// (`gameobj.GameObject.Flags.abandoned`) only every other bit.
///
/// **Improvement:** the game places the bits by its own random numbers; OpenReliant by the
/// effects' (`gameobj.World.effects_random`), as `chain` does.
fn trail(world: gameobj.World, slot: *create.Slot, left: i32, bits: *i16) void {
    if (left >= @as(i32, bits.*) * trail_ticks) return;
    const at = world.effectsRandom().centredVector(@splat(trail_spread)) + slot.drawn.position;
    const behind = -math.forward(slot.drawn.orientation);
    if (!slot.object.flags.abandoned or @rem(bits.*, 2) == 0) explode.throwBit(world, at, behind, trail_throw);
    bits.* -= 1;
}

/// OpenReliant's: what a client needs to carry a ship's spin-out on between the host's views of
/// it, as the host's order would. The turn is held to 16 bits of its range, as `spin_range`'s.
pub const Spin = struct {
    /// The ticks until the ship blows up.
    left: u16,
    trail: u8,
    turn: [3]i16,

    pub const longest = 2 * spin_ticks;

    fn scale(axis: usize) f32 {
        const range: [3]f32 = spin_range;
        return range[axis] / 2 / std.math.maxInt(i16);
    }

    pub fn vector(spin_out: Spin) Vector {
        var turn: [3]f32 = undefined;
        for (&turn, spin_out.turn, 0..) |*component, held, axis| component.* = @as(f32, @floatFromInt(held)) * scale(axis);
        return turn;
    }

    pub fn valid(spin_out: Spin) bool {
        return spin_out.left <= longest and spin_out.trail <= trail_bits;
    }
};

/// A ship that is spinning out, as the host's view of it carries it (`Spin`).
pub fn spinning(slot: *const create.Slot, now: i32) ?Spin {
    const order = slot.current() orelse return null;
    if (order.order != .explode) return null;
    const state = &slot.state.explode;
    if (state.mode != .ship or state.style == .burst or state.end <= now) return null;
    var held: [3]i16 = undefined;
    const turn: [3]f32 = state.spin.vector();
    for (&held, 0..) |*component, axis| {
        component.* = @intFromFloat(std.math.clamp(@round(turn[axis] / Spin.scale(axis)), -std.math.maxInt(i16), std.math.maxInt(i16)));
    }
    return .{
        .left = @intCast(@min(state.end - now, Spin.longest)),
        .trail = @intCast(std.math.clamp(state.trail, 0, trail_bits)),
        .turn = held,
    };
}

/// OpenReliant's: the spin-outs a multiplayer client carries on between the host's views, by the
/// same step as the host's (`carryOn`).
pub const SpinOuts = struct {
    const Entry = struct { end: i32, trail: i16, turn: Vector };

    entries: [deathmatch.spawn.positions]?Entry = @splat(null),

    /// Takes the host's view of a spin-out at `now`, where the client keeps its own trail count
    /// once it has one.
    pub fn note(outs: *SpinOuts, index: usize, now: i32, spin_out: ?Spin) void {
        const view = spin_out orelse {
            outs.entries[index] = null;
            return;
        };
        const kept = if (outs.entries[index]) |entry| entry.trail else view.trail;
        outs.entries[index] = .{ .end = now + view.left, .trail = @min(kept, view.trail), .turn = view.vector() };
    }

    pub fn forget(outs: *SpinOuts, index: usize) void {
        outs.entries[index] = null;
    }

    /// One simulation step of every spin-out, before the objects move.
    pub fn step(outs: *SpinOuts, world: gameobj.World) void {
        for (&outs.entries, 0..) |*entry, index| {
            const held = &(entry.* orelse continue);
            const slot = &world.objects.slots[index];
            if (!slot.object.flags.exploding or !slot.object.created) {
                entry.* = null;
                continue;
            }
            carryOn(world, slot, held.end - world.clock.frame_start, held.turn, &held.trail);
        }
    }
};

test Mode {
    var object = gameobj.testing.object();
    const whole = aigeneric.Target.none;
    try std.testing.expectEqual(Mode.ship, Mode.of(&object, whole));
    object.flags.components = true;
    try std.testing.expectEqual(Mode.hull, Mode.of(&object, whole));
    try std.testing.expectEqual(Mode.component, Mode.of(&object, .at(3, 2)));
    object.type = .of(.troop_car);
    try std.testing.expectEqual(Mode.ship, Mode.of(&object, whole));
    object.type = .asteroid(2);
    try std.testing.expectEqual(Mode.asteroid, Mode.of(&object, whole));
    object.type = .of(.limpet_car);
    try std.testing.expectEqual(Mode.limpet_car, Mode.of(&object, whole));
}

test "a ship's end" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    const player = try mission.add(.of(.predator), @splat(0));
    const ship = try mission.add(.of(.sabre), .{ 0, 0, 1000 });
    const slots = &mission.objects.slots;

    // A ship takes a style, and is gone once its end has passed.
    ai.objectDestroyed(ctx, ship, true, false);
    aigeneric.objectOrders(ctx, ship);
    try std.testing.expectEqual(Mode.ship, slots[ship].state.explode.mode);
    try std.testing.expect(slots[ship].object.flags.unpowered);
    mission.clock.frame_start = 2 * spin_ticks;
    aigeneric.objectOrders(ctx, ship);
    try std.testing.expectEqual(gameobj.Type.of(.stand_in), slots[ship].object.type);

    // The player's has the camera watch it, and ends the mission.
    ai.objectDestroyed(ctx, player, true, true);
    aigeneric.objectOrders(ctx, player);
    try std.testing.expect(mission.player.viewing.view == .pull_back or mission.player.viewing.view == .watch or mission.player.viewing.view == .watch_marker);
    try std.testing.expectEqual(.destroyed, mission.player.ending);
}

test "the pod shot down in the ejection's cutaway bursts at once" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    const pod = try mission.add(.of(.predator), @splat(0));
    _ = camera.switchView(ctx.world, .pod_shot, pod, true, true);
    mission.player.showing = .ejection;
    mission.player.ending = .destroyed;
    mission.slot(pod).object.flags.ejected = true;

    // It halts, and the camera and the mission's ending stay as the cutaway set them.
    ai.objectDestroyed(ctx, pod, true, true);
    aigeneric.objectOrders(ctx, pod);
    try std.testing.expectEqual(Style.halt, mission.slot(pod).state.explode.style);
    try std.testing.expectEqual(.pod_shot, mission.player.viewing.view);
    try std.testing.expectEqual(.destroyed, mission.player.ending);
}

test "an asteroid goes up, a large one leaving smaller ones" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var ctx = mission.orders();
    ctx.world.spawn = mission.spawn(create.testing.no_models);
    const all = mission.objects;
    _ = try mission.add(.of(.predator), @splat(0));
    const rock = try mission.add(.asteroid(0), .{ 0, 0, 5000 });
    mission.clock.frame_start = 10;

    // It stops, and goes the frame after.
    ai.objectDestroyed(ctx, rock, true, false);
    aigeneric.objectOrders(ctx, rock);
    try std.testing.expectEqual(Mode.asteroid, all.slots[rock].state.explode.mode);
    try std.testing.expect(all.slots[rock].object.flags.frozen);
    mission.ordersAfter(ctx, rock, 1);
    try std.testing.expectEqual(gameobj.Type.of(.stand_in), all.slots[rock].object.type);

    // Three fragments of the next asteroids take its place, smaller, colliding with nothing.
    try std.testing.expectEqual(rock + 1 + fragments, all.count);
    const fragment = &all.slots[rock + 1];
    try std.testing.expect(fragment.object.type.base().isAsteroid());
    try std.testing.expectEqual(fragment_share, fragment.object.visibility);
    try std.testing.expect(fragment.object.flags.no_collisions);

    // A fragment breaks once more; the smallest leave nothing.
    const smaller = rock + 1;
    ai.objectDestroyed(ctx, smaller, true, false);
    aigeneric.objectOrders(ctx, smaller);
    mission.ordersAfter(ctx, smaller, 1);
    const smallest: u16 = @intCast(all.count - 1);
    try std.testing.expectApproxEqAbs(fragment_share * fragment_share, all.slots[smallest].object.visibility, 1e-6);
    const count = all.count;
    ai.objectDestroyed(ctx, smallest, true, false);
    aigeneric.objectOrders(ctx, smallest);
    mission.ordersAfter(ctx, smallest, 1);
    try std.testing.expectEqual(count, all.count);
}

test "a ship listing components loses its hull, or a component" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const ctx = mission.orders();
    var hull: create.testing.Model = undefined;
    try hull.init(gpa);
    defer hull.deinit(gpa);
    hull.withComponent();
    hull.data[0].part.class = .hull;
    const all = mission.objects;
    _ = try mission.add(.of(.predator), @splat(0));
    const ship = try mission.addWith(hull.types(), .of(.reaper), .{ 0, 0, 1000 });
    try std.testing.expect(all.slots[ship].object.flags.components);
    const model = &all.slots[ship].model.?;

    // As a whole, its hull runs out of armour for the losses to take, and the order is done.
    _ = try aigeneric.push(ctx, ship, .explode, .none);
    aigeneric.objectOrders(ctx, ship);
    try std.testing.expectEqual(spent_armor, model.parts[0].armor);
    try std.testing.expect(model.destroyed);
    try std.testing.expectEqual(0, all.slots[ship].object.order_count);

    // Aimed at a component, that one does, and again the order is done.
    model.destroyed = false;
    model.parts[0].armor = 100;
    _ = try aigeneric.push(ctx, ship, .explode, .at(ship, 0));
    aigeneric.objectOrders(ctx, ship);
    try std.testing.expectEqual(spent_armor, model.parts[0].armor);
    try std.testing.expect(model.destroyed);
    try std.testing.expectEqual(0, all.slots[ship].object.order_count);

    // A disabled ship ends as its hull holding it together does.
    all.slots[ship].object.flags.disabled = true;
    _ = try aigeneric.push(ctx, ship, .explode, .none);
    aigeneric.objectOrders(ctx, ship);
    try std.testing.expect(all.slots[ship].object.flags.exploding);
}

test "a ship going as a whole loses each part of its hull, whatever it hangs from" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    var parts: objects.testing.Parts(2) = undefined;
    parts.init();
    parts.source.header.flags.components = true;
    for (&parts.data) |*data| data.part.class = .hull;
    parts.data[1].part.parent = 0;
    const kind: create.Type = .{ .model = &parts.source, .loaded = &parts.loaded };
    _ = try mission.add(.of(.predator), @splat(0));
    const ship = try mission.addWith(create.testing.oneType(&kind), .of(.reaper), .{ 0, 0, 1000 });
    const model = &mission.slot(ship).model.?;
    try std.testing.expectEqual(0, model.parts[1].parent);

    // The part hanging from the other runs out of armour too.
    _ = try aigeneric.push(ctx, ship, .explode, .none);
    aigeneric.objectOrders(ctx, ship);
    for (model.parts) |part| try std.testing.expectEqual(spent_armor, part.armor);
    try std.testing.expect(model.destroyed);
}

test "the limpet car leaves its pod" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    var ctx = mission.orders();
    var car: create.testing.Model = undefined;
    try car.init(gpa);
    defer car.deinit(gpa);
    ctx.world.spawn = mission.spawn(car.types());
    const all = mission.objects;
    _ = try mission.add(.of(.predator), @splat(0));
    const index = try mission.addWith(car.types(), .of(.limpet_car), .{ 0, 0, 2000 });

    // It stops dead and, the same step as its order starts, blows up, and a limpet pod takes its
    // slot where it was.
    ai.objectDestroyed(ctx, index, true, false);
    aigeneric.objectOrders(ctx, index);
    try std.testing.expectEqual(gameobj.Type.of(.limpet_pod), all.slots[index].object.type);
    try std.testing.expectEqual(@as(Vector, .{ 0, 0, 2000 }), all.slots[index].drawn.position);
}

test huge {
    var stage: explode.testing.Stage = undefined;
    try stage.init();
    defer stage.deinit();
    const ctx: Context = .of(stage.world());
    _ = try stage.mission.add(.of(.predator), @splat(0));
    const ship = try stage.mission.add(.of(.sabre), .{ 0, 0, 1000 });
    _ = try aigeneric.push(ctx, ship, .do_nothing, .none);
    _ = try aigeneric.push(ctx, ship, .huuuuuuuge_explosion, .none);

    // It sets the Uber Explode off where the ship stands, the ship its owner, and gives way to the
    // order below.
    aigeneric.objectOrders(ctx, ship);
    const blast = &stage.explosions.uber.blast.?;
    try std.testing.expectEqual(ship, blast.owner.object.slot);
    try std.testing.expectEqual(@as(Vector, .{ 0, 0, 1000 }), blast.place.position);
    try std.testing.expectEqual(huge_size, blast.size);
    try std.testing.expectEqual(.do_nothing, stage.mission.objects.slots[ship].current().?.order);
}

test spin {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ship = try mission.add(.of(.sabre), @splat(0));
    const slot = &mission.objects.slots[ship];
    const state = &slot.state.explode;
    const world = mission.orders().world;
    state.spin = .{ .x = 0, .y = 0, .z = 0.1 };
    state.end = 200;
    state.trail = 2;

    // A spin turns the ship less and less as its end comes, and leaves its trail once it has
    // less than the trail's time left.
    spin(world, slot);
    const early = math.angles(slot.object.rotation);
    try std.testing.expectEqual(2, state.trail);
    mission.clock.frame_start = 185;
    spin(world, slot);
    spin(world, slot);
    const late = math.angles(slot.object.rotation);
    try std.testing.expect(@abs(late[2]) < @abs(early[2]));
    try std.testing.expectEqual(1, state.trail);
}

test "a client's spin-out goes as the host's order does" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    const player = try mission.add(.of(.predator), @splat(0));
    _ = player;
    const ship = try mission.add(.of(.sabre), .{ 0, 0, 1000 });
    const slot = &mission.objects.slots[ship];
    const state = &slot.state.explode;
    const world = ctx.world;
    ai.objectDestroyed(ctx, ship, true, false);
    aigeneric.objectOrders(ctx, ship);
    mission.clock.frame_start = 100;
    state.end = 300;

    // The view carries the order's end, trail and turn, to a step of the turn's size.
    const view = spinning(slot, 100) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(200, view.left);
    try std.testing.expectEqual(state.trail, view.trail);
    const turn: [3]f32 = view.vector();
    const held: [3]f32 = state.spin.vector();
    for (turn, held) |carried, expected| try std.testing.expectApproxEqAbs(expected, carried, 0.0001);
    try std.testing.expect(spinning(slot, 300) == null);

    // A client given it turns the ship by the host's step, and spends its trail as the host does.
    spin(world, slot);
    const hosted: [3]f32 = math.angles(slot.object.rotation);
    const hosted_trail = state.trail;
    slot.object.rotation = math.identity;
    var outs: SpinOuts = .{};
    slot.object.flags.exploding = true;
    outs.note(ship, 100, view);
    outs.step(world);
    const carried: [3]f32 = math.angles(slot.object.rotation);
    for (hosted, carried) |expected, actual| try std.testing.expectApproxEqAbs(expected, actual, 0.0005);
    try std.testing.expectEqual(hosted_trail, outs.entries[ship].?.trail);

    // It stops when the ship is no longer dying.
    slot.object.flags.exploding = false;
    outs.step(world);
    try std.testing.expect(outs.entries[ship] == null);
}

test "a client's spin-out carries on past a lost view and drops a replaced ship" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    _ = try mission.add(.of(.predator), @splat(0));
    const ship = try mission.add(.of(.sabre), .{ 0, 0, 1000 });
    const slot = &mission.objects.slots[ship];
    const world = ctx.world;
    slot.object.flags.exploding = true;
    const turn: Spin = .{ .left = 150, .trail = 4, .turn = .{ 100, 20, -30 } };

    // A client that joins during the death takes the host's view as it stands.
    var outs: SpinOuts = .{};
    mission.clock.frame_start = 100;
    outs.note(ship, 100, turn);
    try std.testing.expectEqual(250, outs.entries[ship].?.end);
    try std.testing.expectEqual(4, outs.entries[ship].?.trail);

    // Views that are lost leave it carrying on from the last, and a later view can only shorten
    // the client's own trail count, never refill it.
    mission.clock.frame_start = 120;
    outs.step(world);
    try std.testing.expect(outs.entries[ship] != null);
    outs.entries[ship].?.trail = 2;
    outs.note(ship, 130, .{ .left = 120, .trail = 3, .turn = turn.turn });
    try std.testing.expectEqual(2, outs.entries[ship].?.trail);
    try std.testing.expectEqual(250, outs.entries[ship].?.end);

    // Once the slot's ship is no longer dying, as when a new ship takes the slot, it stops.
    slot.object.flags.exploding = false;
    outs.step(world);
    try std.testing.expect(outs.entries[ship] == null);
}

test "a halting torpedo's shockwave" {
    const gpa = std.testing.allocator;
    var built: shockwave.testing.Built = try .init(gpa);
    defer built.deinit(gpa);
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    var ctx = mission.orders();
    ctx.world.shockwaves = &built.waves;
    _ = try mission.add(.of(.predator), @splat(0));
    const torpedo = try mission.add(.of(.torpedo), .{ 0, 0, 1000 });
    mission.slot(torpedo).object.root.next_position.z = 1100;

    // It halts, and goes up in a shockwave that harms the player it passes, from where its next
    // step takes it.
    haltInit(ctx, torpedo);
    torpedoGoes(ctx.world, torpedo);
    const wave = built.waves.waves[0].?;
    try std.testing.expectEqual(shockwave.Kind.torpedo, wave.kind);
    try std.testing.expectEqual(torpedo_shockwave_size, wave.size);
    try std.testing.expectEqual(torpedo, wave.owner.object.slot);
    try std.testing.expectEqual(1100, wave.at[2]);
    try std.testing.expectEqual(0, mission.slot(torpedo).state.explode.end);
    try std.testing.expect(mission.slot(torpedo).object.flags.unpowered);
}

test randomSpin {
    var random: Random = .{};
    for (0..100) |_| {
        const turn = randomSpin(&random);
        const most = spin_range / @as(Vector, @splat(2));
        try std.testing.expect(@abs(turn.x) <= most[0] and @abs(turn.y) <= most[1] and @abs(turn.z) <= most[2]);
    }
}

test killCredit {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    const world = mission.world();
    const credit = struct {
        fn of(m: *gameobj.testing.Mission, w: gameobj.World, ship_type: gameobj.Type, by: u16) !i32 {
            const index = try m.add(ship_type, .{ 0, 0, 1000 });
            m.slot(index).setAttacker(.of(m.objects, by));
            const before = m.player.kills.count;
            killCredit(w, index);
            return m.player.kills.count - before;
        }
    }.of;
    // A hostile fighter the player's ship struck last is the player's kill.
    try std.testing.expectEqual(1, try credit(&mission, world, .of(.sabre), player));
    // So are a Kamov and a Kurgan, which are not fighters by their class.
    try std.testing.expectEqual(1, try credit(&mission, world, .of(.kamov), player));
    try std.testing.expectEqual(1, try credit(&mission, world, .of(.kurgan), player));
    // A Kronstadt, of the support class like the Kurgan, is not; nor is a friend, nor another's
    // kill.
    try std.testing.expectEqual(0, try credit(&mission, world, .of(.kronstadt), player));
    try std.testing.expectEqual(0, try credit(&mission, world, .of(.predator), player));
    const other = try mission.add(.of(.predator), .{ 0, 0, 2000 });
    try std.testing.expectEqual(0, try credit(&mission, world, .of(.sabre), other));
    try std.testing.expectEqual(3, mission.player.kills.count);
}
