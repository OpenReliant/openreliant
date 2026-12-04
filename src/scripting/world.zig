//! The `openreliant.world` package ([#498](https://github.com/OpenReliant/openreliant/issues/498)),
//! for global and mission scripts: the objects of the mission, its missiles in flight, the player's
//! ship and target, the mission itself, its objectives, and the game's variables its script reads
//! and sets ([#1237](https://github.com/OpenReliant/openreliant/issues/1237)) (`package`).

const openreliant = @import("openreliant");
const engine = openreliant.engine;
const engine_hooks = engine.hooks;
const Object = engine_hooks.Object;
const create = openreliant.engine.game.create;
const hud = openreliant.engine.game.hud;
const api = @import("api.zig");
const Call = api.Call;
const handles = @import("objects.zig");
const missile_handles = @import("missiles.zig");
const game = @import("game.zig");
const util = @import("util.zig");
const math = engine.surrender.math;

/// What `openreliant.world` holds.
pub const package = struct {
    pub const objects = api.Function("Every object in the mission, in the order of their slots.", &.{}, allObjects);
    pub const missiles = api.Function("Every missile in flight, newest first.", &.{}, allMissiles);
    pub const participant_ship = api.Function("The current ship for an object's `participant_id` in this session. Returns nil between missions, after the participant leaves, or while they have no bound ship.", &.{"id"}, participantShip);
    pub const set_player_target = api.Function("Makes `target`, or its component number `component`, the player's target, as a mission's SetPlayerTarget does: the display shows it, and the player stops matching speeds. Returns whether it worked: false for a target the player can't aim at, such as a destroyed component, and between missions.", &.{ "target", "component" }, setPlayerTarget);
    pub const set_primary_target = api.Function("Makes `target`, or its component number `component`, the mission's primary target, as a mission's SetPrimaryTarget does: the PRIMARY TARGET key selects it. Nil leaves the mission without one. Returns false between missions.", &.{ "target", "component" }, setPrimaryTarget);
    pub const set_objective = api.Function("Objective `objective` of the mission that runs, numbered from 0 to 9 as a mission's SetObjective numbers them, takes `state`, as SetObjective does: `hidden`, `listed`, or `current`, which the objectives window then shows. Returns whether it changed: false between missions, and in a mission whose objectives nothing names.", &.{ "objective", "state" }, setObjective);
    pub const variable = api.Function("The value of the game's variable `name` in the mission that runs, as the mission's script reads it. Nil between missions.", &.{"name"}, readVariable);
    pub const set_variable = api.Function("Sets the game's variable `name` to `value` in the mission that runs, as the mission's script sets it. The campaign keeps the value from one mission to the next where it keeps the variable. Returns false between missions.", &.{ "name", "value" }, setVariable);
    pub const set_escort_point = api.Function("Puts the escort marker, the red rings and chevrons that a mission's SetEscortPoint shows the player, on `object`: at `offset` in its frame (x to its right, y down and z forward of it), turned by `orientation` in that frame, so that the player flies through it along its z axis. The marker follows the object as it moves and turns. Without `offset` and `orientation`, it stands on the object itself, as SetEscortPoint puts it. Nil takes the marker away. A mission's SetEscortPoint for the player's ship replaces it. Returns false between missions.", &.{ "object", "offset", "orientation" }, setEscortPoint);
    pub const set_player_carrier = api.Function("Makes `ship` the player's carrier (`player_carrier`): PERMISSION TO LAND asks it, its bridge answers, and the player's ship lands on it where it offers a landing (its `landing`). Nil leaves the player without a carrier. Returns false between missions.", &.{"ship"}, setPlayerCarrier);

    pub const player = api.Field(?Object, "The player's ship, while a mission runs; nil between missions.", struct {
        pub fn get(call: Call) ?Object {
            const held = game.Game.of(call);
            if (held.mission == null) return null;
            return .of(held.objects.player);
        }
    });

    pub const mission = api.Field(?engine_hooks.Mission, "The mission that runs, with its `number` and its `file`'s name; nil between missions.", struct {
        pub fn get(call: Call) ?engine_hooks.Mission {
            const held = game.Game.of(call);
            return if (held.mission) |*running| running.view() else null;
        }
    });

    pub const player_carrier = api.Field(?Object, "The player's carrier: the ship the player launched from, unless a script sets another (`set_player_carrier`). PERMISSION TO LAND asks it, and its bridge speaks to the player. Nil where there is none, as in a mission the player starts in flight, and between missions.", struct {
        pub fn get(call: Call) ?Object {
            const orders = call.runtime().orders orelse return null;
            return .of(orders.world.player.carrierIn(orders.world.objects) orelse return null);
        }
    });
};

fn participantShip(call: Call, id: []const u8) ?Object {
    const held = game.Game.of(call);
    if (held.mission == null) return null;
    return @import("participants.zig").shipForId(held.objects, id);
}

/// `world.set_player_carrier(ship)`: `gameobj.Player.carrier`, which a launch of the player's ship
/// sets (`launch.init`).
fn setPlayerCarrier(call: Call, ship: ?Object) bool {
    const orders = call.runtime().orders orelse return false;
    orders.world.player.carrier = if (ship) |carrier| .of(orders.world.objects, carrier.slot()) else null;
    return true;
}

/// `world.set_escort_point(object, offset, orientation)`: the player's escort point
/// (`GameObject.escort_point`), as a mission's `SetEscortPoint` sets it, and where the marker stands
/// in its frame (`create.Objects.escort_place`), which the marker's frame reads
/// (`create.escort.Marker.frame`).
fn setEscortPoint(call: Call, object: ?Object, offset: ?@Vector(3, f32), orientation: ?util.Orientation) bool {
    const orders = call.runtime().orders orelse return false;
    const all = orders.world.objects;
    const player = &all.slots[all.player].object;
    const on = object orelse {
        player.escort_point = .none;
        all.escort_place = null;
        return true;
    };
    // The orientation is checked before anything changes, so that an error leaves the marker as it was.
    const place: ?math.Place = if (offset == null and orientation == null) null else .{
        .position = offset orelse @splat(0),
        .orientation = if (orientation) |turned| turned.orthonormal(call) else math.identity,
    };
    player.escort_point = .of(on.slot());
    all.placeEscort(on.slot(), place);
    return true;
}

/// `world.set_objective(objective, state)`: `hud.Objectives.set`, as a mission's `SetObjective`
/// calls it.
fn setObjective(call: Call, objective: u8, state: hud.Objectives.Status) bool {
    if (objective >= hud.Objectives.per_mission) call.raise("world.set_objective: objectives are numbered from 0 to {d}", .{hud.Objectives.per_mission - 1});
    const orders = call.runtime().orders orelse return false;
    const display = orders.world.display orelse return false;
    return display.objectives.set(objective, state);
}

/// `world.variable(name)`: the mission's variable `name`, as its script reads it (`push_array`).
fn readVariable(call: Call, name: engine.vm.Variable) ?i32 {
    const variables = missionVariables(call) orelse return null;
    return @bitCast(variables.slot(@backingInt(name)).*);
}

/// `world.set_variable(name, value)`: sets the mission's variable `name`, as its script sets it
/// (`select_array`).
fn setVariable(call: Call, name: engine.vm.Variable, value: i32) bool {
    const variables = missionVariables(call) orelse return false;
    variables.slot(@backingInt(name)).* = @bitCast(value);
    return true;
}

/// The game's variables the mission that runs reads and sets; null between missions.
fn missionVariables(call: Call) ?*engine.vm.Variables {
    const orders = call.runtime().orders orelse return null;
    return orders.world.variables;
}

/// `world.set_player_target(target, component)`: `input.aimPlayer`, as a mission's
/// `SetPlayerTarget` calls it.
fn setPlayerTarget(call: Call, target: Object, component: ?u8) bool {
    const orders = call.runtime().orders orelse return false;
    return engine.input.aimPlayer(orders.world, .at(target.slot(), if (component) |part| part else null));
}

/// `world.set_primary_target(target, component)`: `input.Player.primary_target`, as a mission's
/// `SetPrimaryTarget` sets it.
fn setPrimaryTarget(call: Call, target: ?Object, component: ?u8) bool {
    const orders = call.runtime().orders orelse return false;
    orders.world.player.primary_target = if (target) |aimed| .at(orders.world.objects, aimed.slot(), if (component) |part| @as(u16, part) else null) else null;
    return true;
}

/// `world.objects()`.
fn allObjects(call: Call) handles.List {
    const held = game.Game.of(call);
    var list: handles.List = .{};
    var walk = held.objects.walk();
    while (walk.next()) |index| {
        if (inMission(held.objects, index)) list.append(.of(index));
    }
    return list;
}

/// `world.missiles()`.
fn allMissiles(call: Call) missile_handles.List {
    const held = game.Game.of(call);
    var list: missile_handles.List = .{};
    var walk = held.objects.missiles.walk();
    while (walk.next()) |record| list.append(.of(record));
    return list;
}

/// Whether the object in slot `index` is in the mission: not a stand-in for an empty slot.
pub fn inMission(all: *const create.Objects, index: u16) bool {
    return all.slots[index].object.type.base() != .stand_in;
}

/// The object in slot `index`, as the game names one by its slot, where that's one of the slots
/// and its object is in the mission; null otherwise.
pub fn objectIn(all: *const create.Objects, index: u16) ?Object {
    if (index >= all.slots.len or !inMission(all, index)) return null;
    return .of(index);
}
