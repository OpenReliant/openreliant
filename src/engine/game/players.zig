//! OpenReliant's simulation-owned state for each player. The original keeps flight controls and
//! shield balancing in local globals. **Improvement:** the host owns these for each participant,
//! independently of local devices and presentation.
//! Flight controls and selected targets belong to each participant. Mission state and participant
//! lifecycle follow separately ([#1367](https://github.com/OpenReliant/openreliant/issues/1367)).

const std = @import("std");
const gameobj = @import("gameobj.zig");
const flight = @import("../input/flight.zig");
const aigeneric = @import("aigeneric.zig");
const missile_display = @import("hud/missile_display.zig");
const lock = @import("main/lock.zig");
const ship_devices = @import("ship_devices.zig");
const friendly_fire = @import("friendly_fire.zig");

/// Identifies one admission to the session. The host keeps this independently of the ship.
pub const ParticipantRef = struct {
    slot: u16,
    generation: u64,
};

/// Identifies the participant and the ship a command was sampled for.
pub const ControlRef = struct {
    participant: ParticipantRef,
    ship: gameobj.ObjectRef,
};

/// Indices into the original arena's four team scores (`mp_team_kills`, 0x005D76FC).
pub const ArenaTeam = enum(u2) { first, second, third, fourth };

/// The session name is in the game's code page. The original copies up to 32 bytes
/// into the player row at mp_first_player_name (0x005DB654).
pub const Name = @import("language.zig").Text(32);

pub const Membership = union(enum) {
    local_rules,
    vacant,
    joined: Joined,

    pub const Joined = struct {
        generation: u64,
        smart_targeting: bool = false,
        name: Name = .{},
        ship: ?gameobj.ObjectRef = null,
        team: ?ArenaTeam = null,
        kills: Kills = .{},
        deaths: u32 = 0,
        ping_ms: ?u16 = null,
        pickups_after: i32 = 0,
        ending: @import("main.zig").Ending = .playing,
        lost_at: ?u32 = null,
        ending_scene: EndingScene = .none,
    };
};

/// The stock ending scene shown only to the affected co-op pilot.
pub const EndingScene = enum(u8) {
    none,
    rescue,
    capture,
    pod_shot,
    reliant_landing,
    yamato_landing,
    jump_out,
    jump_to_reliant,
    jump_to_yamato,

    pub fn pickup(fate: @import("aieject.zig").Fate) EndingScene {
        return switch (fate) {
            .rescued => .rescue,
            .captured => .capture,
            .killed => .pod_shot,
        };
    }
};

/// The pilot's skull count and their kills in the current mission.
pub const Kills = struct {
    count: i32 = 0,
    mission: u16 = 0,

    /// `kills_add` (0x004B14F0) adds the award to the total. A mission that counts
    /// kills records one destruction regardless of the size of the award.
    pub fn add(kills: *Kills, count: i32, counts_mission: bool) void {
        kills.count +|= count;
        if (counts_mission) kills.mission +|= 1;
    }
};

/// A participant's simulation state, kept by `create.Objects` beside the simulated ships.
/// A managed participant keeps their membership across a ship replacement. Each new ship
/// starts with fresh input and weapons. The local path keeps its existing control persistence.
pub const State = struct {
    membership: Membership = .local_rules,
    controls: flight.State = .{},
    weapons: Weapons = .{},
    charges: ship_devices.Charges = ship_devices.full,
    /// Validated input from the bound participant. Held input lasts across game frames and steps.
    command: ?Command = null,

    /// What SHIELD BALANCING has shifted beyond the fore and aft shields' full charge
    /// (`shield_reserve_fore`, `0x0051CF78`, and `shield_reserve_aft`, `0x0051CF34`).
    shield_reserves: gameobj.ShieldReserves = .{},
    /// Tick of the last armour warning (`0x00588334`). The standalone campaign keeps it across
    /// missions. A newly bound ship starts with a fresh cooldown.
    armor_warned_at: i32 = 0,
    /// Tick of the last sound on this pilot's hull (`0x00593794`). It resets with the armour
    /// warning cooldown when a hosted ship is replaced.
    hull_heard_at: i32 = 0,
    /// The frame tick past which an enemy may taunt this pilot again (`0x005297EC`).
    taunt_next: i32 = 0,
    /// The frame tick past which this pilot can receive another missile warning (`0x005297E4`).
    missile_warning_next: i32 = 0,
    /// The game tick past which this pilot can receive another kill remark (`0x00529CB8`).
    kill_remark_next: u32 = 0,
    friendly_fire: friendly_fire.Warnings = .{},
    /// A recall waiting for the bound ship's current order to give way.
    recall: gameobj.SentHome = .none,
    carrier: ?gameobj.ObjectRef = null,
    /// A co-op pilot's view and completion of an authorised carrier landing.
    landing_view: ?@import("camera.zig").View = null,
    landed: bool = false,
    permission_heard_from: u32 = 0,
    /// Advances when the mission script selects a target for this pilot.
    script_aim: u32 = 0,
    scanner_target: ?gameobj.ObjectRef = null,
    scanner_command: u32 = 0,

    /// Drops all state tied to the old ship while keeping the participant's admission.
    pub fn unbindShip(state: *State) void {
        if (state.membership != .joined) return;
        var pilot = state.membership.joined;
        pilot.ship = null;
        state.* = .{ .membership = .{ .joined = pilot } };
    }

    pub fn resetMission(state: *State) void {
        if (state.membership == .joined) {
            state.membership.joined.kills.mission = 0;
            state.membership.joined.ending = .playing;
            state.membership.joined.lost_at = null;
            state.membership.joined.ending_scene = .none;
            return state.unbindShip();
        }
        state.shield_reserves = .{};
        state.command = null;
        state.weapons.lock.reset();
        state.charges = ship_devices.full;
        state.taunt_next = 0;
        state.missile_warning_next = 0;
        state.kill_remark_next = 0;
        state.friendly_fire = .{};
    }
};

/// A flight command and one-time requests, with retained identities for selected targets.
/// Transport sequencing and buffering belong to [#954](https://github.com/OpenReliant/openreliant/issues/954);
/// this record is simulation input.
pub const Command = struct {
    flight: flight.Command = .{},
    match_speed: bool = false,
    /// Set the preference for this admission. A missing value keeps the previous setting.
    smart_targeting: ?bool = null,
    weapons: WeaponCommand = .{},
    cockpit: CockpitCommand = .{},
    devices: ship_devices.Requests = .empty,
    target: union(enum) { keep, clear, aim: Target } = .keep,

    pub fn consumePresses(command: *Command) void {
        command.flight.consumePresses();
        command.match_speed = false;
        command.target = .keep;
        command.devices = .empty;
        command.cockpit = .{};
        command.weapons = .{ .fire_guns = command.weapons.fire_guns };
    }
};

/// A pilot can request a live object and one of its components.
pub const Target = struct {
    object: gameobj.ObjectRef,
    component: ?u15 = null,

    pub fn resolve(target: Target, all: *const @import("create.zig").Objects) ?aigeneric.Target {
        const slot = target.object.resolve(all) orelse return null;
        return .of(.ship, slot, if (target.component) |part| @intCast(part) else aigeneric.Target.whole);
    }
};

/// Weapon input addresses the participant that owns the command. The host picks the rack and
/// checks the target, lock and ammunition.
pub const WeaponCommand = struct {
    fire_guns: bool = false,
    launch_missile: bool = false,
    rotate_missiles: ?missile_display.Turn = null,
    countermeasures: bool = false,
};

/// Cockpit commands change the host's fitted guns and power allocation.
pub const CockpitCommand = struct {
    next_guns: bool = false,
    full_guns: bool = false,
    sync_guns: bool = false,
    power: ?@import("../input/power.zig").Preset = null,

    pub fn any(command: CockpitCommand) bool {
        return command.next_guns or command.full_guns or command.sync_guns or command.power != null;
    }

    pub fn merge(pending: *CockpitCommand, next: CockpitCommand) void {
        pending.next_guns = pending.next_guns or next.next_guns;
        pending.full_guns = pending.full_guns != next.full_guns;
        pending.sync_guns = pending.sync_guns != next.sync_guns;
        if (next.power) |preset| pending.power = preset;
    }
};

pub const Weapons = struct {
    ring: missile_display.Ring = .{},
    lock: lock.Lock = .{},
};

test "a kill award counts one destruction in a mission that records kills" {
    var kills: Kills = .{};
    kills.add(2, true);
    kills.add(3, false);
    try std.testing.expectEqual(Kills{ .count = 5, .mission = 1 }, kills);
    // A pilot brings its own total, so it can be any number.
    kills.count = std.math.maxInt(i32);
    kills.add(1, true);
    try std.testing.expectEqual(std.math.maxInt(i32), kills.count);
}

test {
    std.testing.refAllDecls(@This());
}
