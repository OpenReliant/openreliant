//! The orders of a pilot's ejection: Eject (30), the Eject that ends the ship a pilot has left
//! (106), Eject Spin (108), Eject Fighter Attack (113) and Eject Player (118). `object_destroyed`
//! ([`ai.zig`](ai.zig)) gives the player's ship Eject Player and an AI ship Eject Spin, and EJECT
//! (`input.eject`) gives the player's ship Eject. Scoop Up (107), by which a ship picks the
//! player's pod up, is [`tractor.zig`](tractor.zig)'s. **Unknown:** its source file. The code lies
//! after `airipper.cpp`'s and before `jump.cpp`'s, and no string places it; this module is named
//! for its orders. [`ejection.md`](../../../docs/engine/ejection.md) describes the ejection.

const std = @import("std");
const assert = std.debug.assert;

const shp = @import("../../formats/shp.zig");
const math = @import("../surrender/math.zig");
const Vector = math.Vector;
const ai = @import("ai.zig");
const aigeneric = @import("aigeneric.zig");
const orders = @import("ai/orders.zig");
const Context = aigeneric.Context;
const camera = @import("camera.zig");
const create = @import("create.zig");
const events = @import("mission/events.zig");
const explode = @import("explode.zig");
const gameobj = @import("gameobj.zig");
const moments = @import("moments.zig");
const guns = @import("guns.zig");
const hog_snd = @import("hog_snd.zig");
const input = @import("../input.zig");
const main = @import("main.zig");
const objects = @import("objects.zig");
const particles = @import("particles.zig");
const sound3d = @import("sound3d.zig");
const srmesh = @import("../surrender/surrenderlib/srmesh.zig");
const radio = @import("radio.zig");

/// What Eject Player keeps in the object's order state.
pub const PlayerState = extern struct {
    /// The tick after which the ship blows up.
    end: i32,
    /// How often the ship has reached its end: `object_destroyed` pops the order once it has.
    ended: i32,
    _unknown_08: [aigeneric.state_size - 0x08]u8,

    comptime {
        assert(@offsetOf(PlayerState, "ended") == 0x4);
        assert(@sizeOf(PlayerState) == aigeneric.state_size);
    }
};

/// What Eject, Eject Spin, the Eject that ends a ship its pilot has left (106) and Eject Fighter
/// Attack keep in the object's order state: when the present stage ends, which stage it is, and the
/// ship's invulnerability as its pilot ejected, which the pod has back once it is clear.
pub const State = extern struct {
    until: i32,
    stage: Stage,
    invulnerable: gameobj.Invulnerability,
    _unknown_09: [aigeneric.state_size - 0x09]u8,

    comptime {
        assert(@offsetOf(State, "stage") == 0x4);
        assert(@offsetOf(State, "invulnerable") == 0x8);
        assert(@sizeOf(State) == aigeneric.state_size);
    }
};

/// The stages of the pilot's pod under Eject (`order_eject`).
pub const Stage = enum(i32) {
    /// Shooting clear of the ship.
    clearing = 0,
    /// An AI pilot's pod, adrift for good.
    adrift = 1,
    /// The player's pod, adrift until the pilot calls.
    drifting = 2,
    /// The pilot has called, and waits to be picked up.
    called = 3,
    /// The pickup under way, as the camera watches.
    picked_up = 4,
    _,
};

// --- Eject ---------------------------------------------------------------------------------

/// `order_eject_init` (`0x00415BD0`): the pilot ejects, where the ship has a cockpit to leave in:
/// the first part of that class in its root's child list, whatever part it hangs from
/// (`objects.Model.rootChildren`), which leaves the ship as the pilot's pod (`separate`). The
/// ship's Destroyed event is posted (`events.destroyed`), and a wingman of the player's wing has
/// its words on the radio (`radio.wingmanEjected`).
///
/// Arena orders end the ejection as soon as it starts. A co-op pod has a result
/// for each pilot, even when the pilot who runs the host is still flying.
pub fn init(ctx: Context, index: u16) void {
    const all = ctx.world.objects;
    const slot = &all.slots[index];
    const model = if (slot.model) |*live| live else return;
    const cockpit = cockpitPart(model) orelse return;
    moments.open(ctx.world);
    separate(ctx, index, cockpit);
    moments.note(ctx.world, index, .{ .started = .eject });
    if (slot.object.flags.ejected) if (coopPilot(ctx, index)) |pilot| {
        pilot.ending = .ejecting;
    };
    events.destroyed(ctx.world, index, null);
    if (index >= all.players and slot.object.wing == .player) radio.wingmanEjected(ctx.world, index);
}

fn cockpitPart(model: *const objects.Model) ?usize {
    var children = model.rootChildren();
    while (children.next()) |child| if (child.part.class == .cockpit) return child.index;
    return null;
}

/// The voices `EJECT01` takes as the cockpit leaves the ship in slot `index` (`0x00415808`): the
/// guaranteed ones for the player, and any voice for another pilot.
pub fn separationClass(all: *const create.Objects, index: u16) sound3d.Class {
    return if (index == all.player) .guaranteed else .not_reserved;
}

/// Plays `EJECT01` for a cockpit that leaves the ship in slot `index`, on a multiplayer client.
/// The original plays it from the abandoned fighter, which drifts on where the pod left it
/// (`separate`). A client has no such object, so the sound stays where the cockpit separated,
/// instead of following the pod as it shoots away. **Improvement:** the client approximates the
/// abandoned fighter with a fixed point.
pub fn playSeparation(world: gameobj.World, index: u16) void {
    const all = world.objects;
    const at = all.slots[index].object.nextPosition();
    sound3d.playIn(world, at, null, null, .eject01, 1, separationClass(all, index));
}

/// Keep the same cockpit on a client that the host separates for an ejected pilot.
pub fn showPod(slot: *create.Slot) void {
    const model = if (slot.model) |*live| live else return;
    const cockpit = cockpitPart(model) orelse return;
    model.hangFromRoot(cockpit);
    model.parts[cockpit].object.face_mask &= ~srmesh.caps_hidden;
    for (model.parts, 0..) |part, index| {
        if (index != cockpit and !part.removed) objects.destroyPart(slot, .{ .model = model, .index = index });
    }
}

/// How long the pod takes to shoot clear of its ship (`0x00415BB5`), and to drift before the pilot
/// calls (`0x00416038`), and how long after the call the pickup comes (`0x00415FDB`), in ticks.
const clearing_ticks = 100;
const drifting_ticks = 100;
const calling_ticks = 500;

/// Moose's words on the radio as the player's pilot calls from the pod (`0x004E3A2C`), and on the
/// pilot's fate: picked up by a nanny ship (`0x004E3A34`), by the enemy (`0x004E3A3C`), or shot
/// down (`0x004E3A44`).
const calling_lines = [_][]const u8{ "ejt_015.ut", "ejt_016.ut" };
const rescued_lines = [_][]const u8{ "nanpkup_001.ut", "nanpkup_002.ut" };
const captured_lines = [_][]const u8{ "antpkup_001.ut", "antpkup_002.ut" };
const killed_lines = [_][]const u8{ "ejtkll_001.ut", "ejtkll_002.ut" };

/// How fast the ship its pilot has left starts to tumble: this pitch, and up to half of
/// `tumble_most` of yaw and roll either way, a step (`0x004158CB`, `0x004DC518`).
const tumble_pitch: f32 = 0.02;
const tumble_most: f32 = 0.01;

/// How fast the pod shoots out along its eject point, a tick, and how much of the ship's velocity
/// the flash carries (`0x00415B9B`, `0x00415B4A`).
const kick: f32 = 50;
const flash_carried: f32 = 0.25;

/// The flash of the pilot's ejection (`eject_flash_template`, `0x0051CF94`, which `eject_init`,
/// `0x00415610`, makes as the renderer starts): puffs of half a second to a second, growing to 100
/// across, from yellow to orange to nothing, sent out in a burst of `flash_count` (`0x00415B60`),
/// flattened across the eject point's axis (`0x00415B22`), at `flash_speed` and up to
/// `flash_speed_range` more a tick (`0x00415B3C`, `0x00415B51`).
const flash: particles.Template = .{
    .life = 50,
    .life_spread = 50,
    .size = .through(0, 50, 100),
    .colour = .{ .through(1, 0.75, 0), .through(1, 0.25, 0), .through(0, 0, 0) },
};
const flash_count = 100;
const flash_spread: Vector = .{ 1, 1, 0.2 };
const flash_speed: f32 = 20;
const flash_speed_range: f32 = 5;

/// `eject_separate` (`0x004156C0`): the cockpit, part `cockpit` of the ship in slot `index`, leaves
/// the ship as the pilot's pod. The ship becomes an object of its own with every part but the
/// cockpit, made as a stand-in of type 1000 (`create_object`) that takes the ship's type, combat
/// and flight: not targetable, with no shields or armour, so that any blow destroys it, tumbling a
/// little as it drifts, and destroyed soon after (Eject, 106), `EJECT01` heard from it. The pod
/// keeps the ship's slot and the cockpit alone: its smoke, guns, missiles, shields and armour gone,
/// nothing able to harm it, and no flight of its own until it is clear. Every part of either
/// object is re-hung from its root where it stands (`objects.Model.hangFromRoot`), and shows its
/// cap faces (`srmesh.caps_hidden`), so the cockpit closes beneath into a pod, and the ship where
/// it left. A flash goes off at the cockpit's eject point, and the pod shoots out along it.
///
/// The game moves the parts' nodes from the one object to the other. OpenReliant gives the new
/// object the ship's model, as it stands, and the pod a new one of the same type, and takes out of
/// each the parts the other has (`objects.destroyPart`), which each then recentres on
/// (`gameobj.recentreObject`). **Unverified:** that the stand-in has no racks, as OpenReliant's own
/// record leaves it.
///
/// **Fix:** where the cockpit has no eject point, the game bursts the flash and kicks the pod from
/// places it never set; OpenReliant does neither, and the pod still takes its time to clear.
///
/// The game also hangs a hit's effect of kind 4 at the eject point, which draws nothing
/// (`shieldfx.componentHit`).
fn separate(ctx: Context, index: u16, cockpit: usize) void {
    const world = ctx.world;
    const all = world.objects;
    const now = ctx.world.clock.frame_start;
    const pod = &all.slots[index];
    const state = &pod.state.eject;
    state.invulnerable = pod.object.invulnerable;
    const left = create.make(world, null, pod.object.type) catch null orelse return;
    const ship = &all.slots[left];
    _ = aigeneric.giveShip(ctx, left, .abandoned, index, null);
    pod.object.smoke_level = .none;
    ship.object.flags = .{ .ejected = true, .abandoned = true };
    ship.object.side = .neutral;
    ship.object.passes_through[0] = .of(index);
    ship.object.shield_factor = 0;
    // The stand-in's empty quadrants and racks, which the game never fills.
    ship.object.shields = .all(0);
    ship.object.armor = .all(0);
    ship.object.rack_count = 0;
    ship.motion = .drift;
    ship.object.root.position = pod.object.root.position;
    ship.object.root.next_position = pod.object.root.next_position;
    ship.object.root.orientation = pod.object.root.orientation;
    ship.object.root.next_orientation = pod.object.root.next_orientation;
    ship.object.velocity = pod.object.velocity;
    ship.object.rotation = pod.object.rotation;

    const object = &pod.object;
    object.flags.unpowered = true;
    object.flags.ejected = true;
    object.passes_through[0] = .of(left);
    pod.orders[0].target = pod.orders[0].target.retarget(all, @intCast(left), pod.orders[0].target.resolve(all).component);
    disarm(object);
    pod.motion = null;
    object.invulnerable = .full;
    // The roll is drawn first, as the game draws it.
    const roll = world.random.centred() * tumble_most;
    const yaw = world.random.centred() * tumble_most;
    ship.object.rotation = math.product(ship.object.rotation, math.fromAngles(tumble_pitch, yaw, roll));
    state.stage = .clearing;
    state.until = now + clearing_ticks;

    separateShown(world, index, cockpit, left);
    const point = ejectPoint(pod, cockpit) orelse return;
    object.velocity = .of(object.velocity.vector() + math.forward(point.orientation) * @as(Vector, @splat(kick)));
}

/// A pod keeps none of its ship's missiles, shields and armour, so that any blow bursts it.
fn disarm(pod: *gameobj.GameObject) void {
    pod.rack_count = 0;
    pod.shield_factor = 0;
    pod.shields = .all(0);
    pod.armor = .all(0);
}

/// Leaves the pod in `slot` as it is when its pickup starts: disarmed, and braked to a stop
/// (`update`). A co-op client's copy of the pod needs it, since the order ran on the host.
pub fn awaitPickup(slot: *create.Slot) void {
    disarm(&slot.object);
    slot.motion = .brake;
    slot.object.velocity = .of(@splat(0));
}

/// What the cockpit, part `cockpit` of the ship in slot `index`, leaving the ship as the pilot's pod
/// shows, with the ship left in slot `left` (`separate`): the ship takes the model the pod flew
/// with, as it stands, and the pod a new one of the same; neither has guns, smoke or the ship's
/// shield. `EJECT01` is heard from the ship. Every part of either is hung from its root where it
/// stands, and shows its caps, and each loses the parts the other has, and recentres on what it
/// keeps (`gameobj.recentreObject`). The flash goes off at the cockpit's eject point.
fn separateShown(world: gameobj.World, index: u16, cockpit: usize, left: u16) void {
    const all = world.objects;
    const pod = &all.slots[index];
    const ship = &all.slots[left];
    pod.smoke = null;
    // The ship has the model it flew with; the pod a new one of the same.
    std.mem.swap(?objects.Model, &pod.model, &ship.model);
    for ([_]*create.Slot{ pod, ship }) |gunless| gunless.dropGuns(all.gpa);
    ship.dropShield(all.gpa);
    ship.drawn = pod.drawn;
    sound3d.playIn(world, null, null, left, .eject01, 1, separationClass(all, index));

    // Every part hangs from its object's root where it stands, so that taking one out takes no
    // other with it; where the two came apart, each shows its caps: the pod's close the cockpit
    // beneath.
    for ([_]*create.Slot{ pod, ship }) |parted| if (parted.model) |*model| for (model.parts, 0..) |*part, at| {
        if (part.removed) continue;
        model.hangFromRoot(at);
        part.object.face_mask &= ~srmesh.caps_hidden;
    };
    if (pod.model) |*model| for (0..model.parts.len) |at| {
        if (at != cockpit) objects.destroyPart(pod, .{ .model = model, .index = at });
    };
    if (ship.model) |*model| objects.destroyPart(ship, .{ .model = model, .index = cockpit });
    gameobj.recentreObject(pod);
    gameobj.recentreObject(ship);

    const point = ejectPoint(pod, cockpit) orelse return;
    const object = &pod.object;
    var emitter: particles.Emitter = .{
        .born = world.clock.frame_start,
        .place = .{ .position = point.position, .orientation = object.placeAt(.now).orientation },
        .spread = flash_spread,
        .speed = flash_speed,
        .speed_range = flash_speed_range,
        .inherited = object.velocity.vector() * @as(Vector, @splat(flash_carried)),
        .template = &flash,
    };
    explode.burstFrom(world, &emitter, flash_count);
}

/// What Eject shows on a machine that learns from another that it started: the cockpit leaving
/// the ship (`separateShown`), with the ship the other machine made for it (`create.make`). The
/// ship is where that machine has it, recentred already, so its place stays.
pub fn startShown(world: gameobj.World, index: u16) void {
    const slot = &world.objects.slots[index];
    const model = if (slot.model) |*live| live else return;
    const cockpit = cockpitPart(model) orelse return;
    const left = (create.make(world, null, slot.object.type) catch null) orelse return;
    const ship = &world.objects.slots[left];
    const root = ship.object.root;
    const drawn = ship.drawn;
    separateShown(world, index, cockpit, left);
    ship.object.root = root;
    ship.drawn = drawn;
    if (ship.model) |*live| live.place(drawn.position, drawn.orientation);
}

/// Where the last eject point of the pod's cockpit, part `cockpit`, stands in the world, and which
/// way it faces; null where it has none.
fn ejectPoint(pod: *const create.Slot, cockpit: usize) ?math.Place {
    const loaded = pod.type orelse return null;
    const model = if (pod.model) |*live| live else return null;
    var found: ?math.Place = null;
    for (loaded.model.parts[cockpit].attachments) |*attachment| {
        if (attachment.kind != .eject_point) continue;
        found = objects.attachmentPlace(attachment);
    }
    const local = found orelse return null;
    return local.within(model.partPlace(cockpit, .now).within(pod.object.placeAt(.now)));
}

/// `order_eject` (`0x00415C50`): the pilot's pod. Once clear of its ship it slows to a stop, its
/// own invulnerability back; an AI pilot's then drifts for good. The player's drifts until the
/// pilot calls, as Moose speaks on the radio (`calling_lines`), then waits to be picked up
/// (`pickUp`).
///
/// An arena pops the order at once. A co-op peer hides another player's pod once clear
/// (0x00415CD6). The host keeps that pilot's call and rescue timers without starting a solo scene.
pub fn update(ctx: Context, index: u16) void {
    const all = ctx.world.objects;
    const slot = &all.slots[index];
    const state = &slot.state.eject;
    const now = ctx.world.clock.frame_start;
    if (ctx.world.damage_rules == .arena) {
        slot.object.invulnerable = .none;
        return aigeneric.end(ctx, index);
    }
    const participant = coopPilot(ctx, index);
    switch (state.stage) {
        .clearing => {
            if (state.until >= now) return;
            slot.motion = .brake;
            slot.object.flags.unpowered = false;
            slot.object.invulnerable = state.invulnerable;
            if (participant != null) {
                slot.object.flags.targetable = false;
                slot.object.flags.no_collisions = true;
            } else if (index != all.player or ctx.world.damage_rules == .cooperative) {
                state.stage = .adrift;
                return;
            }
            state.stage = .drifting;
            state.until = now + drifting_ticks;
        },
        .drifting => {
            if (state.until >= now) return;
            if (participant != null) {
                radio.mooseSaysOneOfTo(ctx.world, .{ .participant = all.playerBinding(index).? }, &calling_lines);
            } else radio.mooseSaysOneOf(ctx.world, &calling_lines);
            state.stage = .called;
            state.until += calling_ticks;
        },
        .called => {
            if (state.until >= now) return;
            if (participant) |pilot| {
                const fate = ctx.world.player.rescue_odds.fate(ctx.world.random.rand());
                pilot.ending = fate.ending();
                pilot.ending_scene = .pickup(fate);
                pilot.lost_at = ctx.world.clock.viewTime();
                state.stage = .picked_up;
                radio.mooseSaysOneOfTo(ctx.world, .{ .participant = all.playerBinding(index).? }, fate.lines());
            } else pickUp(ctx, index);
        },
        .adrift, .picked_up, _ => {},
    }
}

fn coopPilot(ctx: Context, index: u16) ?*@import("players.zig").Membership.Joined {
    if (ctx.world.damage_rules != .cooperative) return null;
    const all = ctx.world.objects;
    if (all.playerBinding(index) == null) return null;
    return &all.player_states[index].membership.joined;
}

/// The mission's odds of how the player fares after ejecting (`rescue_odds_rescued`,
/// `rescue_odds_captured` and `rescue_odds_killed`, `0x0051CF98`, `0x0051CF90` and `0x0051CF9C`),
/// which the mission's `SetRescueProbabilities` sets (`cmd_SetRescueProbabilities`, `0x004598D0`).
/// A mission starts with the pilot always picked up. Each is the whole signed number the mission
/// gives.
pub const RescueOdds = struct {
    rescued: i32 = 100,
    captured: i32 = 0,
    killed: i32 = 0,

    /// How a roll of the game's random numbers falls (`order_eject`; the game uses the C runtime's
    /// `rand`, `0x004CF555`): its remainder over the three
    /// together, summed as the game sums them, wrapping; below `rescued` the pilot is picked up by
    /// a nanny ship, below that and `captured` more by the enemy, and otherwise killed. The
    /// remainder of the game's signed division takes the roll's sign, so it is never below zero.
    ///
    /// **Fix:** the game divides by the three together whatever they are, and stops on odds that
    /// come to nothing; OpenReliant has the pilot picked up.
    pub fn fate(odds: RescueOdds, roll: u15) Fate {
        const all = odds.rescued +% odds.captured +% odds.killed;
        if (all == 0) return .rescued;
        const fell = @rem(@as(i32, roll), all);
        if (fell < odds.rescued) return .rescued;
        if (fell < odds.rescued +% odds.captured) return .captured;
        return .killed;
    }
};

/// How the player's pilot fares after ejecting (`RescueOdds.fate`).
pub const Fate = enum {
    rescued,
    captured,
    killed,

    fn lines(fate: Fate) []const []const u8 {
        return switch (fate) {
            .rescued => &rescued_lines,
            .captured => &captured_lines,
            .killed => &killed_lines,
        };
    }

    /// The mission's ending it makes (`mission_ending` 2, 3 or 1).
    pub fn ending(fate: Fate) main.Ending {
        return switch (fate) {
            .rescued => .rescued,
            .captured => .captured,
            .killed => .destroyed,
        };
    }
};

/// Where the end of the player's ejection plays, out of everything's way (`0x00415CFE`).
const cutaway_place: Vector = .{ 0, -1e7, 0 };

/// Where the ship that picks the pod up starts, short of it along Z (`0x004DC564`), and where the
/// Sabre that shoots it down starts from it, across, above and short (`0x004DC444`, `0x004DC43C`),
/// turned a quarter turn about Y from the pod (`0x00415EFE`); and how much larger a target the pod
/// then makes, its radius added to itself (`0x00415F6C`).
const pickup_short: f32 = 15000;
const killer_across: f32 = 20000;
const killer_above: f32 = 10000;
const killer_turn: f32 = -std.math.pi / 2.0;
const killed_target_scale: f32 = 2;

/// The ship that ends the player's ejection, where it starts, the order it takes against the pod,
/// and the view that watches it.
const PickupScene = struct {
    ship: gameobj.Type,
    at: Vector,
    orientation: math.Matrix,
    order: orders.Order,
    view: camera.View,

    /// `ship`, picking the pod up: `pickup_short` short of it along Z, turned to the world's axes,
    /// under Scoop Up, watched round the ship.
    fn scoop(ship: gameobj.Type) PickupScene {
        return .{
            .ship = ship,
            .at = cutaway_place - Vector{ 0, 0, pickup_short },
            .orientation = math.identity,
            .order = .scoop_up,
            .view = .pickup,
        };
    }
};

/// `order_eject` as the pilot's wait ends: the mission's odds settle the pilot's fate
/// (`RescueOdds.fate`), and the mission shows its end alone (`main.Showing.ejection`), played out
/// of the way at `cutaway_place`, the pod turned to the world's axes. A nanny ship, or the
/// enemy's Antanov, made in the cutaway slot `pickup_short` short of the pod, picks it up (Scoop
/// Up, `tractor`), watched round the ship (`camera.View.pickup`); or a Sabre shoots it down (Eject
/// Fighter Attack), watched from behind the pod (`camera.View.pod_shot`), the pod made twice as
/// large a target. Moose's words on the pilot's fate go out on the radio first.
fn pickUp(ctx: Context, index: u16) void {
    const world = ctx.world;
    const fate = world.player.rescue_odds.fate(world.random.rand());
    beginPickup(ctx, index, fate, .local);
}

/// Starts the stock pickup scene with an outcome already chosen by the game or the co-op host.
/// In co-op this runs on the affected pilot's presentation copy of the objects.
pub fn beginPickup(ctx: Context, index: u16, fate: Fate, speech: enum { local, queued }) void {
    const world = ctx.world;
    const all = world.objects;
    const pod = &all.slots[index];
    world.player.showing = .ejection;
    world.player.ending = fate.ending();
    objects.setPlace(&pod.object, &pod.drawn, .{ .position = cutaway_place, .orientation = math.identity });
    pod.state.eject.stage = .picked_up;
    if (speech == .local) radio.mooseSaysOneOf(world, fate.lines());
    const scene: PickupScene = switch (fate) {
        .rescued => .scoop(.of(.nanny)),
        .captured => .scoop(.of(.antanov)),
        .killed => .{
            .ship = .of(.sabre),
            .at = cutaway_place + Vector{ killer_across, killer_above, -killer_across },
            .orientation = math.turned(pod.object.root.next_orientation, .y, killer_turn),
            .order = .eject_fighter_attack,
            .view = .pod_shot,
        },
    };
    const seen = create.make(world, create.cutaway_slot, scene.ship) catch null orelse return;
    const ship = &all.slots[seen];
    objects.setPlace(&ship.object, &ship.drawn, .{ .position = scene.at, .orientation = scene.orientation });
    _ = aigeneric.giveShip(ctx, seen, scene.order, index, null);
    _ = camera.switchCutaway(world, scene.view, seen, .of(ship), .of(pod));
    if (fate == .killed) pod.object.radius *= killed_target_scale;
}

/// How many ticks a ship spins under Eject Spin before its pilot gets out (`0x004160F2`), and how
/// long the ship a pilot has left goes on before it is destroyed (Eject, 106, `0x0041608C`).
const spin_ticks = 200;
const abandoned_ticks = 200;

/// How fast Eject Spin sets the ship tumbling about each axis at most, either way, a tick
/// (`0x004DC3F8`).
const spin_most: f32 = 0.2;

/// `order_eject_spin_init` (`0x004160D0`): an AI ship whose pilot is about to eject spins,
/// unpowered, for `spin_ticks`, its pilot marked ejected, and its Destroyed event is posted
/// (`events.destroyed`).
pub fn spinInit(ctx: Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    const object = &slot.object;
    object.flags.unpowered = true;
    object.flags.ejected = true;
    slot.state.eject.until = ctx.world.clock.frame_start + spin_ticks;
    // The roll is drawn first and the pitch last, as the game draws them.
    object.rotation = math.fromAngleVector(ctx.world.random.centredVector(@splat(spin_most)));
    events.destroyed(ctx.world, index, null);
}

/// `order_eject_spin` (`0x00416190`): once the spin is over, the pilot ejects (Eject), the pod
/// harmed by nothing but a player's ship.
pub fn spin(ctx: Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    const object = &slot.object;
    if (slot.state.eject.until >= ctx.world.clock.frame_start) return;
    // Eject is refused an ejected ship: the game lets go of the flag for the push.
    object.flags.ejected = false;
    aigeneric.end(ctx, index);
    _ = aigeneric.give(ctx, index, .eject, .none);
    object.invulnerable = .player_can_hit;
    object.flags.ejected = true;
}

/// `order_abandoned_init` (`0x00416080`): the ship its pilot has left goes on for
/// `abandoned_ticks`.
pub fn abandonedInit(ctx: Context, index: u16) void {
    ctx.world.objects.slots[index].state.eject.until = ctx.world.clock.frame_start + abandoned_ticks;
}

/// `order_abandoned` (`0x004160A0`): then it is destroyed, as any ship is (`ai.objectDestroyed`).
pub fn abandoned(ctx: Context, index: u16) void {
    if (ctx.world.objects.slots[index].state.eject.until < ctx.world.clock.frame_start) ai.objectDestroyed(ctx, index, false, false);
}

/// How near the pod the Sabre of the pilot's end opens fire, and how nearly it must point at it to
/// roll as it does (`0x004DC444`, `0x004DC414`).
const attack_reach: f32 = 20000;
const attack_aimed: f32 = 0.95;
/// The roll the Sabre takes as it points at the pod (`0x004162DF`).
const full_roll: f32 = 1;
/// How long the Sabre holds the trigger, in ticks (`0x004162F0`).
const attack_trigger_ticks = 100;

/// `order_eject_fighter_attack` (`0x004161F0`): the Sabre that ends a pilot who was not picked up
/// flies at the pod, its target, at full throttle, and within `attack_reach` fires, rolling where
/// it points at the pod; once the pod is exploding it flies on.
pub fn fighterAttack(ctx: Context, index: u16) void {
    const all = ctx.world.objects;
    const slot = &all.slots[index];
    const object = &slot.object;
    const pod = &all.slots[slot.orders[0].target.shipIn(all) orelse return];
    if (pod.object.flags.exploding) {
        object.throttle = ai.full_throttle;
        return;
    }
    slot.state.eject.until = ctx.world.clock.frame_start;
    _ = ai.steer(ctx.world, index, pod.object.nextPosition(), ai.full_limit, ai.no_ease, .{});
    object.throttle = ai.full_throttle;
    const to = pod.drawn.position - slot.drawn.position;
    if (!(math.length(to) < attack_reach)) return;
    if (ai.noseCosine(slot.drawn.orientation, to) > attack_aimed) object.roll_input = full_roll;
    guns.fire(object, slot.trigger(ctx.world.clock.frame_start), attack_trigger_ticks);
}

/// How long the player's ship drifts after the pilot ejects: this (`0x00416339`), and up to as long
/// again as `blow_up_spread` (`0x0041632D`), in ticks.
const blow_up_after = 400;
const blow_up_spread = 200;

/// Moose's calls to eject (`0x004E3A0C`).
const eject_calls = [_][]const u8{ "ejt_001.ut", "ejt_002.ut", "ejt_003.ut", "ejt_004.ut", "ejt_005.ut", "ejt_006.ut", "ejt_007.ut", "ejt_008.ut" };

/// `order_eject_player_init` (`0x00416310`), as the player's ship's armour runs out: the ship
/// drifts on unpowered for four to six seconds before it blows up, and the pilot has that long to
/// eject (EJECT, `input.eject`). The display's eject marker flashes (`hud.State.ejected`), the
/// cockpit glows red, which drawing does as it takes up the game frames' cue
/// (`main.cues.Cue.cockpit_emergency`), and Moose calls the pilot to eject on the radio.
pub fn playerInit(ctx: Context, index: u16) void {
    const slot = &ctx.world.objects.slots[index];
    const state = &slot.state.eject_player;
    state.ended = 0;
    state.end = @as(i32, ctx.world.random.below(blow_up_spread)) + blow_up_after + ctx.world.clock.frame_start;
    slot.object.flags.unpowered = true;
    slot.object.flags.ejected = true;
    if (coopPilot(ctx, index)) |pilot| {
        pilot.ending = .ejecting;
        radio.mooseSaysOneOfTo(ctx.world, .{ .participant = ctx.world.objects.playerBinding(index).? }, &eject_calls);
        return;
    }
    ctx.world.player.ending = .ejecting;
    if (ctx.world.display) |display| {
        display.ejected = true;
        display.events.ejections.happen();
    }
    if (ctx.world.cues) |cues| cues.add(.cockpit_emergency);
    radio.mooseSaysOneOf(ctx.world, &eject_calls);
}

/// `order_eject_player` (`0x00416450`): the player's controls run on until the ship's end, when it
/// is destroyed once more, now to explode, and its new order runs at once.
pub fn player(ctx: Context, index: u16) void {
    const state = &ctx.world.objects.slots[index].state.eject_player;
    if (state.end < ctx.world.clock.frame_start) {
        state.ended += 1;
        ai.objectDestroyed(ctx, index, false, false);
        aigeneric.objectOrders(ctx, index);
        return;
    }
    input.playerControlOrder(ctx, index);
}

test player {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var cues: main.cues.Cues = .{ .gpa = std.testing.allocator };
    defer cues.deinit();
    var ctx = mission.orders();
    ctx.world.cues = &cues;
    const index = try mission.add(.of(.predator), @splat(0));
    const slot = &mission.objects.slots[index];

    // The player's ship ejects, and drifts until its end, which comes four to six seconds later.
    // Drawing is asked to light the cockpit red.
    try std.testing.expect(try aigeneric.push(ctx, index, .eject_player, .none));
    aigeneric.objectOrders(ctx, index);
    try std.testing.expect(slot.object.flags.ejected and slot.object.flags.unpowered);
    try std.testing.expectEqual(.ejecting, mission.player.ending);
    try std.testing.expect(for (cues.list.items) |cue| {
        if (cue == .cockpit_emergency) break true;
    } else false);
    const end = slot.state.eject_player.end;
    try std.testing.expect(end >= 400 and end < 600);

    // Past it, the ship explodes, and may not spin out.
    mission.clock.frame_start = end + 1;
    aigeneric.objectOrders(ctx, index);
    try std.testing.expect(slot.object.flags.exploding);
    try std.testing.expect(!slot.orders[0].data.destroyed.may_spin);
    try std.testing.expectEqual(.destroyed, mission.player.ending);
}

/// A ship of two parts, its hull and its cockpit, whose eject point stands on the cockpit facing
/// along Z, for the tests of the ejection.
const TestShip = struct {
    parts: objects.testing.Parts(2),
    point: [1]shp.Attachment,
    type: create.Type,

    const hull = 0;
    const cockpit = 1;

    /// Where its second part is a cockpit: not at all, hanging from the root, or from the hull.
    const Cockpit = enum { none, at_root, on_hull };

    fn init(ship: *TestShip, cockpit_at: Cockpit) void {
        ship.parts.init();
        ship.point = .{std.mem.zeroes(shp.Attachment)};
        ship.point[0].kind = .eject_point;
        ship.point[0].orientation = math.identity;
        const part = &ship.parts.data[cockpit].part;
        switch (cockpit_at) {
            .none => {},
            .at_root => part.class = .cockpit,
            .on_hull => {
                part.class = .cockpit;
                part.parent = hull;
            },
        }
        ship.parts.data[cockpit].attachments = &ship.point;
        ship.type = .{ .model = &ship.parts.source, .loaded = &ship.parts.loaded };
    }

    /// Answers every ship type with the one model.
    fn types(ship: *TestShip) create.Types {
        return create.testing.oneType(&ship.type);
    }
};

test "a pilot ejects in the cockpit, which leaves the ship as the pod" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var fixture: TestShip = undefined;
    fixture.init(.at_root);
    var ctx = mission.orders();
    ctx.world.spawn = mission.spawn(fixture.types());
    _ = try mission.add(.of(.predator), @splat(0));
    const all = mission.objects;
    const index = try mission.addWith(fixture.types(), .of(.sabre), .{ 0, 0, 5000 });
    const pod = mission.slot(index);
    pod.object.invulnerable = .player_can_hit;
    mission.clock.frame_start = 30;

    init(ctx, index);
    // The ship it leaves is an object of its own, with every part but the cockpit, which the pod
    // passes through and which is destroyed soon after. It has no shields or armour, as the
    // game's stand-in has none.
    try std.testing.expectEqual(index + 2, all.count);
    const left: u16 = index + 1;
    const ship = mission.slot(left);
    try std.testing.expectEqual(gameobj.Slot.of(left), pod.object.passes_through[0]);
    try std.testing.expectEqual(gameobj.Slot.of(index), ship.object.passes_through[0]);
    try std.testing.expectEqual(.abandoned, ship.orders[0].order);
    try std.testing.expect(ship.object.flags.ejected and ship.object.flags.abandoned);
    try std.testing.expectEqual(.drift, ship.motion.?);
    try std.testing.expect(ship.model.?.parts[TestShip.cockpit].removed);
    try std.testing.expect(!ship.model.?.parts[TestShip.hull].removed);
    try std.testing.expectEqual(gameobj.Quadrants.all(0), ship.object.shields);
    try std.testing.expectEqual(gameobj.Quadrants.all(0), ship.object.armor);
    // The pod keeps the slot and the cockpit alone, unpowered and harmed by nothing until it is
    // clear, and shoots out along its eject point.
    try std.testing.expect(pod.model.?.parts[TestShip.hull].removed);
    try std.testing.expect(!pod.model.?.parts[TestShip.cockpit].removed);
    try std.testing.expect(pod.object.flags.unpowered and pod.object.flags.ejected);
    try std.testing.expectEqual(.full, pod.object.invulnerable);
    try std.testing.expectEqual(.player_can_hit, pod.state.eject.invulnerable);
    try std.testing.expectEqual(left, pod.orders[0].target.shipIn(all));
    try std.testing.expectEqual(null, pod.motion);
    try std.testing.expectEqual(kick, pod.object.velocity.z);
    try std.testing.expectEqual(.clearing, pod.state.eject.stage);
    try std.testing.expectEqual(30 + clearing_ticks, pod.state.eject.until);
    try std.testing.expectEqual(math.identity, ejectPoint(pod, TestShip.cockpit).?.orientation);
}

test "EJECT01 takes the guaranteed voices for the player and plays where the cockpit separates" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const pilot = try mission.add(.of(.predator), @splat(0));
    const other = try mission.add(.of(.sabre), .{ 0, 0, 5000 });
    const all = mission.objects;
    try std.testing.expectEqual(.guaranteed, separationClass(all, pilot));
    try std.testing.expectEqual(.not_reserved, separationClass(all, other));

    // A client has no abandoned fighter, so the sound is a point at the separation.
    var speaker: hog_snd.testing.Speaker = undefined;
    try speaker.init(4, null);
    defer speaker.deinit();
    var world = mission.world();
    speaker.hear(&world);
    playSeparation(world, other);
    const effect = speaker.asked.list.items[0].effect;
    try std.testing.expectEqual(.eject01, effect.which);
    try std.testing.expectEqual(null, effect.owner);
    try std.testing.expectEqual(all.slots[other].object.nextPosition(), effect.placed.position);
    try std.testing.expectEqual(.not_reserved, effect.class);
}

test "a pilot ejects in a cockpit hanging from the hull" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var fixture: TestShip = undefined;
    fixture.init(.on_hull);
    var ctx = mission.orders();
    ctx.world.spawn = mission.spawn(fixture.types());
    _ = try mission.add(.of(.predator), @splat(0));
    const all = mission.objects;
    const index = try mission.addWith(fixture.types(), .of(.sabre), .{ 0, 0, 5000 });
    try std.testing.expectEqual(TestShip.hull, mission.slot(index).model.?.parts[TestShip.cockpit].parent);

    // The cockpit is found, and hangs from the pod's root, so that the hull taken out of the pod
    // takes nothing with it; the ship left loses the cockpit alone.
    init(ctx, index);
    try std.testing.expectEqual(index + 2, all.count);
    const pod = &mission.slot(index).model.?;
    const ship = &mission.slot(index + 1).model.?;
    try std.testing.expect(!pod.parts[TestShip.cockpit].removed);
    try std.testing.expectEqual(null, pod.parts[TestShip.cockpit].parent);
    try std.testing.expect(pod.parts[TestShip.hull].removed);
    try std.testing.expect(!ship.parts[TestShip.hull].removed);
    try std.testing.expect(ship.parts[TestShip.cockpit].removed);
    // Each shows its caps where the two came apart.
    for ([_]*const objects.Model{ pod, ship }) |model| for (model.parts) |part| {
        if (!part.removed) try std.testing.expectEqual(0, part.object.face_mask & srmesh.caps_hidden);
    };
}

test "a cockpit without an eject point still takes its time to clear" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var fixture: TestShip = undefined;
    fixture.init(.at_root);
    fixture.parts.data[TestShip.cockpit].attachments = &.{};
    var ctx = mission.orders();
    ctx.world.spawn = mission.spawn(fixture.types());
    _ = try mission.add(.of(.predator), @splat(0));
    const index = try mission.addWith(fixture.types(), .of(.sabre), .{ 0, 0, 5000 });
    const pod = mission.slot(index);
    mission.clock.frame_start = 30;

    // No flash and no kick, but the pod clears as one with a point does.
    init(ctx, index);
    try std.testing.expectEqual(.clearing, pod.state.eject.stage);
    try std.testing.expectEqual(30 + clearing_ticks, pod.state.eject.until);
    try std.testing.expectEqual(0, pod.object.velocity.z);
    mission.clock.frame_start = 31;
    update(ctx, index);
    try std.testing.expect(pod.object.flags.unpowered);
}

test "a ship with no cockpit to leave in keeps its pilot" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var fixture: TestShip = undefined;
    fixture.init(.none);
    var ctx = mission.orders();
    ctx.world.spawn = mission.spawn(fixture.types());
    _ = try mission.add(.of(.predator), @splat(0));
    const index = try mission.addWith(fixture.types(), .of(.sabre), .{ 0, 0, 5000 });
    const count = mission.objects.count;
    init(ctx, index);
    try std.testing.expectEqual(count, mission.objects.count);
    try std.testing.expect(!mission.slot(index).object.flags.ejected);
}

test "RescueOdds.fate" {
    // Each roll falls to the three in turn, over the three together.
    const even: RescueOdds = .{ .rescued = 1, .captured = 1, .killed = 1 };
    try std.testing.expectEqual(.rescued, even.fate(0));
    try std.testing.expectEqual(.captured, even.fate(1));
    try std.testing.expectEqual(.killed, even.fate(2));
    try std.testing.expectEqual(.rescued, even.fate(3));
    // A mission starts with the pilot always picked up, and odds of nothing pick the pilot up too.
    const start: RescueOdds = .{};
    for ([_]u15{ 0, 99, std.math.maxInt(u15) }) |roll| try std.testing.expectEqual(.rescued, start.fate(roll));
    const none: RescueOdds = .{ .rescued = 0 };
    try std.testing.expectEqual(.rescued, none.fate(5));
    // The odds are the mission's whole numbers: beyond what a halfword holds, every roll falls
    // below the second; and with the three summing to -1, none falls below the first two.
    const wide: RescueOdds = .{ .rescued = 0, .captured = 65536, .killed = 1 };
    for ([_]u15{ 0, std.math.maxInt(u15) }) |roll| try std.testing.expectEqual(.captured, wide.fate(roll));
    const negative: RescueOdds = .{ .rescued = -1 };
    for ([_]u15{ 0, 7, std.math.maxInt(u15) }) |roll| try std.testing.expectEqual(.killed, negative.fate(roll));
}

test Fate {
    try std.testing.expectEqual(.rescued, Fate.rescued.ending());
    try std.testing.expectEqual(.captured, Fate.captured.ending());
    try std.testing.expectEqual(.destroyed, Fate.killed.ending());
}

test pickUp {
    for (std.enums.values(Fate)) |fate| {
        var mission: gameobj.testing.Mission = undefined;
        try mission.init(std.testing.allocator);
        defer mission.deinit();
        var ctx = mission.orders();
        ctx.world.spawn = mission.spawn(create.testing.no_models);
        const index = try mission.add(.of(.predator), @splat(0));
        const pod = mission.slot(index);
        pod.state.eject = std.mem.zeroes(State);
        pod.state.eject.stage = .called;
        pod.object.radius = 100;
        mission.player.rescue_odds = switch (fate) {
            .rescued => .{},
            .captured => .{ .rescued = 0, .captured = 1 },
            .killed => .{ .rescued = 0, .killed = 1 },
        };
        mission.clock.frame_start = 1;
        update(ctx, index);

        // The scene is played out of the way, alone, the ship of the pilot's fate made in the
        // cutaway slot and set against the pod.
        try std.testing.expectEqual(.picked_up, pod.state.eject.stage);
        try std.testing.expectEqual(.ejection, mission.player.showing);
        try std.testing.expectEqual(fate.ending(), mission.player.ending);
        try std.testing.expectEqual(cutaway_place, pod.drawn.position);
        const ship = mission.slot(create.cutaway_slot);
        try std.testing.expectEqual(index, ship.orders[0].target.shipIn(mission.objects));
        try std.testing.expectEqual(create.cutaway_slot, mission.player.viewing.objectIn(mission.objects));
        switch (fate) {
            // A nanny ship, or the Antanov, short of the pod along Z, scoops it up, watched round
            // the ship.
            .rescued, .captured => {
                try std.testing.expectEqual(if (fate == .rescued) gameobj.Type.of(.nanny) else gameobj.Type.of(.antanov), ship.object.type);
                try std.testing.expectEqual(cutaway_place - Vector{ 0, 0, pickup_short }, ship.drawn.position);
                try std.testing.expectEqual(.scoop_up, ship.orders[0].order);
                try std.testing.expectEqual(.pickup, mission.player.viewing.view);
                try std.testing.expectEqual(100, pod.object.radius);
            },
            // A Sabre, across, above and short of it, shoots it down, watched from behind the
            // pod, which makes twice as large a target.
            .killed => {
                try std.testing.expectEqual(gameobj.Type.of(.sabre), ship.object.type);
                try std.testing.expectEqual(cutaway_place + Vector{ killer_across, killer_above, -killer_across }, ship.drawn.position);
                try std.testing.expectEqual(.eject_fighter_attack, ship.orders[0].order);
                try std.testing.expectEqual(.pod_shot, mission.player.viewing.view);
                try std.testing.expectEqual(100 * killed_target_scale, pod.object.radius);
            },
        }
    }
}

test update {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    const index = try mission.add(.of(.predator), @splat(0));
    const slot = mission.slot(index);
    const state = &slot.state.eject;

    // A pod shooting clear stays unpowered until its time is up, then brakes with its
    // invulnerability back.
    state.* = std.mem.zeroes(State);
    state.until = 100;
    state.invulnerable = .player_can_hit;
    slot.object.flags.unpowered = true;
    mission.clock.frame_start = 100;
    update(ctx, index);
    try std.testing.expectEqual(.clearing, state.stage);
    mission.clock.frame_start = 101;
    update(ctx, index);
    try std.testing.expect(!slot.object.flags.unpowered);
    try std.testing.expectEqual(.brake, slot.motion.?);
    try std.testing.expectEqual(.player_can_hit, slot.object.invulnerable);
    // The player's drifts, calls, and is picked up once the call has waited its time.
    try std.testing.expectEqual(.drifting, state.stage);
    try std.testing.expectEqual(101 + drifting_ticks, state.until);
    mission.clock.frame_start = 102 + drifting_ticks;
    update(ctx, index);
    try std.testing.expectEqual(.called, state.stage);
    mission.clock.frame_start = 102 + drifting_ticks + calling_ticks;
    update(ctx, index);
    try std.testing.expectEqual(.picked_up, state.stage);
    // Played out of the way, alone, the pilot rescued by the mission's own odds.
    try std.testing.expectEqual(.ejection, mission.player.showing);
    try std.testing.expectEqual(.rescued, mission.player.ending);
    try std.testing.expectEqual(cutaway_place, slot.drawn.position);
    try std.testing.expectEqual(math.identity, slot.drawn.orientation);

    // An AI pilot's pod drifts for good.
    const other = try mission.addOther(@splat(0));
    const adrift = &mission.slot(other).state.eject;
    adrift.* = std.mem.zeroes(State);
    update(ctx, other);
    try std.testing.expectEqual(.adrift, adrift.stage);
}

test "a pilot's ship spins before the pilot ejects, and is destroyed once left" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    const index = try mission.addOther(@splat(0));
    const slot = mission.slot(index);

    // Eject Spin: unpowered and marked ejected, turning, until its time is up.
    try std.testing.expect(try aigeneric.push(ctx, index, .eject_spin, .none));
    aigeneric.objectOrders(ctx, index);
    try std.testing.expect(slot.object.flags.unpowered and slot.object.flags.ejected);
    try std.testing.expect(!std.meta.eql(slot.object.rotation, std.mem.zeroes(math.Matrix)));
    try std.testing.expectEqual(spin_ticks, slot.state.eject.until);
    // Then the pilot ejects, the pod harmed by nothing but a player's ship.
    mission.clock.frame_start = spin_ticks + 1;
    spin(ctx, index);
    try std.testing.expectEqual(.eject, slot.orders[0].order);
    try std.testing.expectEqual(.player_can_hit, slot.object.invulnerable);
    try std.testing.expect(slot.object.flags.ejected);

    // The ship a pilot has left goes on for a while, then is destroyed.
    const left = try mission.addOther(.{ 0, 0, 5000 });
    const hull = mission.slot(left);
    mission.clock.frame_start = 1000;
    abandonedInit(ctx, left);
    abandoned(ctx, left);
    try std.testing.expect(hull.orders[0].order != .explode);
    mission.clock.frame_start = 1001 + abandoned_ticks;
    abandoned(ctx, left);
    try std.testing.expectEqual(.explode, hull.orders[0].order);
}

test fighterAttack {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ctx = mission.orders();
    const pod = try mission.add(.of(.predator), @splat(0));
    const sabre = try mission.addOther(.{ 0, 0, -30000 });
    const slot = mission.slot(sabre);
    try std.testing.expect(try aigeneric.pushShip(ctx, sabre, .eject_fighter_attack, pod, null));

    // Far off, it flies at the pod at full throttle, holding its fire.
    fighterAttack(ctx, sabre);
    try std.testing.expectEqual(ai.full_throttle, slot.object.throttle);
    try std.testing.expectEqual(0, slot.object.roll_input);
    // Within reach and pointing at the pod, it rolls and fires.
    objects.setPosition(&slot.object, &slot.drawn, .{ 0, 0, -10000 });
    fighterAttack(ctx, sabre);
    try std.testing.expectEqual(full_roll, slot.object.roll_input);
    // Once the pod is exploding it flies on.
    mission.slot(pod).object.flags.exploding = true;
    slot.object.throttle = 0;
    fighterAttack(ctx, sabre);
    try std.testing.expectEqual(ai.full_throttle, slot.object.throttle);
}
