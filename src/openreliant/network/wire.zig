//! Messages used by the direct-IP session. Every message fits in one datagram.
const std = @import("std");
const version = @import("version");
const flight_input = @import("flight_input.zig");
const engine = @import("openreliant").engine;
pub const ordnance = @import("ordnance.zig");
pub const mirror = @import("mirror.zig");
pub const GatesPage = @import("gates_page.zig");
pub const JumpPage = @import("jump_page.zig");
const flight = engine.input.flight;
pub const Fighter = engine.game.dmscenarios.Fighter;
pub const Scenario = engine.game.dmscenarios.Scenario;
const campaign = @import("campaign_wire.zig");
pub const MissionView = campaign.MissionView;
pub const CampaignLoadout = campaign.CampaignLoadout;
pub const Briefed = campaign.Briefed;
pub const CampaignLine = campaign.CampaignLine;
pub const Feedback = campaign.Feedback;
pub const MissionMusic = @import("mission_music.zig");
pub const CrewRequest = campaign.CrewRequest;
pub const campaignNumber = campaign.campaignNumber;
pub const Debrief = campaign.Debrief;
pub const DebriefChoice = campaign.DebriefChoice;
pub const NextMission = campaign.NextMission;
pub const CampaignCheckpoint = campaign.Checkpoint;
pub const revision: u16 = 53;
pub const Team = engine.game.players.ArenaTeam;

fn readTeam(reader: *std.Io.Reader) !Team {
    return std.enums.fromInt(Team, try reader.takeByte()) orelse error.InvalidTeam;
}
pub const slots = engine.game.deathmatch.spawn.positions;
pub const cooperative_slots = campaign.Crew.size;
pub const step_us = engine.game.gameobj.ticks_per_step * std.time.us_per_s / engine.game.main.ticks_per_second;
pub const campaign_movie_timeout = 2 * std.time.s_per_min * std.time.us_per_s;
pub const beacon_count = engine.game.deathmatch.six_beacons.required;
const guns = engine.game.guns;
const powerups = engine.game.deathmatch.powerups;
pub const Combat = struct {
    pub const max = 8;

    const largest_effect = 1 + 1 + @sizeOf(u16) + 1 + 2 * @sizeOf(i32) + 6 * @sizeOf(f32);
    pub const capacity = 1 + @sizeOf(u32) + 1 + max * largest_effect;

    arena_floor: u32 = 0,
    entries: [max]guns.FlightEffect = undefined,
    count: usize = 0,

    pub fn items(combat: *const Combat) []const guns.FlightEffect {
        return combat.entries[0..combat.count];
    }
};
// A tag, mode, tick, pilot ships, and the largest mode payload.
const inline_pilots = @min(slots, PilotPage.width);
const snapshot_header = 2 + @sizeOf(u32) + @sizeOf(i32) + 1 + inline_pilots * Ship.encoded_size + 1 + 1;
const power_capacity = @sizeOf(powerups.Pickups.Mask) + 1 + @sizeOf(i32);
const beacon_snapshot_capacity = snapshot_header + 1 + beacon_count * (1 + 3 * @sizeOf(f32)) + Blast.encoded_size + power_capacity;
const team_scores_capacity = 1 + std.enums.values(Team).len * (@sizeOf(i32) + @sizeOf(u32));
const arena_capacity = snapshot_header + team_scores_capacity + @max(DarkReign.encoded_size, Blast.encoded_size) + power_capacity;
const campaign_capacity = snapshot_header - (inline_pilots - cooperative_slots) * (Ship.encoded_size - @sizeOf(u64)) + MissionView.capacity + CampaignCheckpoint.capacity;
const roster_capacity = 8 + @sizeOf(u32) + slots * (@sizeOf(u64) + 2 + @as(CallSign, .{}).bytes.len);
pub const capacity = @max(@max(beacon_snapshot_capacity, arena_capacity, campaign_capacity) + ordnance.Status.capacity, roster_capacity, PilotPage.capacity, Combat.capacity, ordnance.Page.capacity, 1 + mirror.capacity, GatesPage.capacity, JumpPage.capacity, Scenery.capacity, Commands.capacity);
comptime {
    std.debug.assert(capacity < 1200);
    std.debug.assert(slots <= PilotPage.width * (PilotPage.max_extra + 1));
    std.debug.assert(cooperative_slots == engine.game.gameflow.save.CoopRescues.size);
}
const max_release = 96;

fn compactRocks(scenario: ?Scenario) bool {
    return scenario == .dark_reign or scenario == .hunt_the_shadow;
}

pub const Input = struct {
    sequence: u32,
    command: flight.Command,
    arena_floor: u32 = 0,
    /// A held trigger names the ship the player saw when they pressed it.
    fire_for: ?u32 = null,
    /// The mission tick the client's own step reached flying `command`: the host flies it for
    /// the step reaching the same tick, so both simulations steer alike. Without one, the host
    /// flies it from its next step.
    tick: ?i32 = null,
    /// The presses and the trigger of the step reaching `tick`. An input without a tick carries
    /// the trigger alone here: its presses go by `flight_press`, which is reliable.
    step: flight_input.Step = .{},
    /// Steps flown before `tick`, oldest first, sent again so a lost packet costs the host none
    /// of them: the `redundancy` steps just before it, and older ones with a press the host
    /// has not acknowledged (Overwatch GDC 2017 resends every input since the last one
    /// acknowledged).
    earlier: [max_earlier]Flown = @splat(.{ .tick = 0, .command = .{} }),
    earlier_count: u8 = 0,
    /// The serials of the latest object messages the client holds, newest first, 0 for none
    /// (`mirror.Replica.serials`).
    mirror_acks: [mirror.acks]u16 = @splat(0),
    /// The host's epoch at which the client lost track of the host's objects, which asks the
    /// host to start over (`mirror.Replica.lost`).
    mirror_lost: ?u8 = null,

    /// Six steps and sixteen in all: the 120 ms and 320 ms that three and eight of the original's
    /// steps covered.
    pub const redundancy = 6;
    pub const max_earlier = 16;

    /// Compare serial numbers across a wrap. The half-range is ambiguous.
    pub fn follows(input: Input, previous: ?u32) bool {
        const accepted = previous orelse return true;
        return @as(i32, @bitCast(input.sequence -% accepted)) > 0;
    }
};
/// A step the client flew: the mission tick it reached, the command it held, and its presses and
/// trigger.
pub const Flown = struct { tick: i32, command: flight.Command, step: flight_input.Step = .{} };

/// Every pilot's held flight command at the step reaching `tick`, exactly as the host flew it,
/// so each client's simulation carries the other pilots' ships by their real commands instead of
/// the snapshot's quantized echo of them (Rocket League GDC 2018).
pub const Commands = struct {
    /// The most `flight_input.write` gives one command: a tag and three axes of steering, a tag
    /// and an axis of throttle, a strafe direction, and a drive byte.
    pub const command_capacity = 1 + 3 * @sizeOf(f32) + 1 + @sizeOf(f32) + 2;
    pub const capacity = 1 + @sizeOf(i32) + slots * command_capacity;

    tick: i32,
    /// Which slots carry a command the host flew; a slot with none, a host's own local player
    /// among them, keeps its snapshot echo.
    carried: u8 = 0,
    held: [slots]flight.Command = @splat(.{}),
};

/// The host's exact state of a pilot's own ship at the end of the step reaching `tick`, which
/// the pilot's simulation takes up and flies its later inputs on from.
pub const OwnFlight = struct {
    tick: i32,
    /// How long before its step was due the pilot's newest input arrived, in ticks of real time
    /// (hundredths of a second), negative for one that came too late: the pilot's clock runs
    /// faster below the target and slower above it.
    margin: i8,
    /// The newest of the pilot's ticks the host has received, so the pilot knows which steps
    /// need no sending again.
    received: i32 = 0,
    kinematics: engine.game.motion.Kinematics,
    controls: flight.State,
};
pub const Admission = struct { slot: u8, generation: u64 };
pub const Joined = struct {
    admission: Admission,
    /// A late join needs the round clock before its first snapshot arrives.
    arena_floor: u32 = 0,
};

fn writeAdmission(writer: *std.Io.Writer, admission: Admission) !void {
    try writer.writeByte(admission.slot);
    try writer.writeInt(u64, admission.generation, .little);
}

fn readAdmission(reader: *std.Io.Reader) !Admission {
    const slot = try reader.takeByte();
    const generation = try reader.takeInt(u64, .little);
    if (slot >= slots or generation == 0) return error.InvalidAdmission;
    return .{ .slot = slot, .generation = generation };
}
pub const chat = engine.game.chat;
pub const ChatScope = enum(u8) { lobby, flight, private };
pub const ChatRequest = struct {
    to: union(ChatScope) { lobby, flight, private: Admission },
    text: chat.Line,
};
/// A pilot's choice in the flight's COMMS window that the host does for the pilot's ship
/// (`radio.menu.act`): a taunt, a wingmen's command, What's your status?, a remark or Request
/// backup, about the ship that `addressed` names, or `radio.menu.picked` for the wingman the host
/// picks. `reuse` is the pilot's ship when the pilot chose.
pub const CommsChoice = struct {
    page: engine.game.radio.menu.Page,
    addressed: i16,
    reuse: u32,
};

/// A request from one pilot to another, or to all of them: Attack my target, Back off or Help me
/// out (`net_send_attack_my_target`, `0x004BA040`, and the two after it). As a pilot sends it,
/// `pilot` is the pilot it is for, or null for all of them; as the host passes it on, the pilot
/// who asked. `target` is the target of the pilot who asked, which Help me out leaves out.
pub const PilotRequest = struct {
    pilot: ?Admission = null,
    target: ?engine.game.gameobj.ObjectRef = null,

    fn write(request: PilotRequest, w: *std.Io.Writer) !void {
        try w.writeByte(@intFromBool(request.pilot != null));
        if (request.pilot) |pilot| try writeAdmission(w, pilot);
        try w.writeByte(@intFromBool(request.target != null));
        if (request.target) |target| try writeObject(w, target);
    }

    fn read(r: *std.Io.Reader) !PilotRequest {
        var request: PilotRequest = .{};
        request.pilot = switch (try r.takeByte()) {
            0 => null,
            1 => try readAdmission(r),
            else => return error.InvalidPilotRequest,
        };
        request.target = switch (try r.takeByte()) {
            0 => null,
            1 => try readObject(r),
            else => return error.InvalidPilotRequest,
        };
        if (request.target) |target| if (target.slot >= engine.game.gameobj.max_objects) return error.InvalidPilotRequest;
        return request;
    }
};

pub const ChatLine = struct {
    scope: ChatScope,
    sender: u8,
    name: CallSign,
    text: chat.Line,
};

fn readChat(reader: *std.Io.Reader) !chat.Line {
    const len = try reader.takeByte();
    if (len == 0 or len > chat.capacity) return error.InvalidChat;
    const bytes = try reader.take(len);
    for (bytes) |byte| if (!chat.printable(byte)) return error.InvalidChat;
    if (chat.trim(bytes).len == 0) return error.InvalidChat;
    var text: chat.Line = .{};
    text.set(chat.trim(bytes));
    return text;
}

fn writeChat(writer: *std.Io.Writer, text: *const chat.Line) !void {
    try writer.writeByte(@intCast(text.len));
    try writer.writeAll(text.slice());
}

pub const CallSign = engine.game.interface.pilot_roster.CallSign;
pub const Roster = struct {
    lobby: ?Scenario = null,
    mission: ?u16 = null,
    paused: bool = false,
    briefing: bool = false,
    /// The flight waits at its first step until every pilot is in `loaded`.
    loading: bool = false,
    loaded: std.StaticBitSet(slots) = .empty,
    dedicated: bool = false,
    arena_floor: u32 = 0,
    teams: bool = false,
    options: engine.game.deathmatch.Options = .{},
    limit: u8 = slots,
    ready: engine.game.interface.Connection.DebriefCrew.Pilots = .empty,
    pilots: [slots]?Pilot = @splat(null),

    pub const Pilot = engine.game.interface.Connection.Lobby.Pilot;

    const Phase = enum(u8) { running, paused, briefing, loading, _ };

    fn phase(roster: *const Roster) Phase {
        if (roster.briefing) return .briefing;
        if (roster.loading) return .loading;
        return if (roster.paused) .paused else .running;
    }
};

const RosterFlags = packed struct(u8) {
    teams: bool,
    ai_turrets: bool,
    no_player_targeting: bool,
    dedicated: bool,
    reserved: u4 = 0,
};

pub const BeaconNotice = struct { event: engine.game.deathmatch.six_beacons.Notice, name: CallSign };
const ParticipantRef = engine.game.players.ParticipantRef;

fn writeParticipant(w: *std.Io.Writer, pilot: ParticipantRef) !void {
    try w.writeByte(@intCast(pilot.slot));
    try w.writeInt(u64, pilot.generation, .little);
}

fn readParticipant(r: *std.Io.Reader) !ParticipantRef {
    const slot = try r.takeByte();
    const generation = try r.takeInt(u64, .little);
    if (slot >= slots or generation == 0) return error.InvalidParticipant;
    return .{ .slot = slot, .generation = generation };
}

pub const UberKillNotice = struct {
    event: engine.game.deathmatch.UberKill,
    owner_name: CallSign,
    victim_name: CallSign,

    fn write(notice: UberKillNotice, w: *std.Io.Writer) !void {
        try writeParticipant(w, notice.event.owner);
        try writeParticipant(w, notice.event.victim);
        try w.writeInt(i32, notice.event.tick, .little);
        try w.writeByte(@intFromBool(notice.event.awarded));
        try writeCallSign(w, &notice.owner_name);
        try writeCallSign(w, &notice.victim_name);
    }

    fn read(r: *std.Io.Reader) !UberKillNotice {
        const owner = try readParticipant(r);
        const victim = try readParticipant(r);
        const tick = try r.takeInt(i32, .little);
        const award = try r.takeByte();
        if (tick < 0 or award > 1) return error.InvalidBlastNotice;
        return .{
            .event = .{ .owner = owner, .victim = victim, .tick = tick, .awarded = award != 0 },
            .owner_name = try readCallSign(r),
            .victim_name = try readCallSign(r),
        };
    }
};

pub const TagBombNotice = struct {
    event: engine.game.deathmatch.tag_bomb.Notice,
    name: CallSign,
    other_name: CallSign,

    fn write(notice: TagBombNotice, w: *std.Io.Writer) !void {
        try w.writeByte(@backingInt(notice.event.kind));
        try w.writeInt(i32, notice.event.tick, .little);
        try w.writeByte(@intFromBool(notice.event.awarded));
        try writeParticipant(w, notice.event.pilot);
        try writeParticipant(w, notice.event.other);
        try writeCallSign(w, &notice.name);
        try writeCallSign(w, &notice.other_name);
    }

    fn read(r: *std.Io.Reader) !TagBombNotice {
        const kind = try r.takeEnum(engine.game.deathmatch.tag_bomb.Notice.Kind, .little);
        const tick = try r.takeInt(i32, .little);
        const award = try r.takeByte();
        if (tick < 0 or award > 1 or (kind == .passed and award != 0)) return error.InvalidTagBombNotice;
        const pilot = try readParticipant(r);
        const other = try readParticipant(r);
        return .{
            .event = .{ .kind = kind, .tick = tick, .awarded = award != 0, .pilot = pilot, .other = other },
            .name = try readCallSign(r),
            .other_name = try readCallSign(r),
        };
    }
};

pub const ShadowNotice = struct {
    event: engine.game.deathmatch.hunt_the_shadow.Notice,
    name: CallSign,
    other_name: CallSign = .{},

    fn write(notice: ShadowNotice, w: *std.Io.Writer) !void {
        try w.writeByte(@backingInt(notice.event.kind));
        try w.writeInt(i32, notice.event.tick, .little);
        try writeParticipant(w, notice.event.pilot);
        try writeCallSign(w, &notice.name);
        if (notice.event.other) |other| {
            try writeParticipant(w, other);
            try writeCallSign(w, &notice.other_name);
        }
    }

    fn read(r: *std.Io.Reader) !ShadowNotice {
        const kind = try r.takeEnum(engine.game.deathmatch.hunt_the_shadow.Notice.Kind, .little);
        const tick = try r.takeInt(i32, .little);
        if (tick < 0) return error.InvalidShadowNotice;
        const pilot = try readParticipant(r);
        const name = try readCallSign(r);
        const other = if (kind != .claimed) try readParticipant(r) else null;
        if (other != null and other.?.slot == pilot.slot) return error.InvalidShadowNotice;
        return .{
            .event = .{ .kind = kind, .pilot = pilot, .other = other, .tick = tick },
            .name = name,
            .other_name = if (other != null) try readCallSign(r) else .{},
        };
    }
};

const vampires = engine.game.deathmatch.vampires;
pub const VampiresNotice = struct {
    event: vampires.Notice,
    name: CallSign = .{},

    fn write(notice: VampiresNotice, w: *std.Io.Writer) !void {
        try w.writeByte(@backingInt(std.meta.activeTag(notice.event.change)));
        try w.writeInt(i32, notice.event.tick, .little);
        if (notice.event.change.pilot()) |pilot| {
            try writeParticipant(w, pilot);
            try writeCallSign(w, &notice.name);
        }
    }

    fn read(r: *std.Io.Reader) !VampiresNotice {
        const kind = try r.takeEnum(std.meta.Tag(vampires.Notice.Change), .little);
        const tick = try r.takeInt(i32, .little);
        if (tick < 0) return error.InvalidVampiresNotice;
        const change: vampires.Notice.Change = switch (kind) {
            .infected => .{ .infected = try readParticipant(r) },
            .last_human => .{ .last_human = try readParticipant(r) },
            .round_left => .round_left,
            .none_left => .none_left,
        };
        return .{ .event = .{ .tick = tick, .change = change }, .name = if (change.pilot() != null) try readCallSign(r) else .{} };
    }
};

pub const Wreck = engine.game.deathmatch.Wreck;
/// A late effect is useful while original debris could still be present.
pub const wreck_window = 500;
pub const PilotNotice = struct {
    pilot: Admission,
    name: CallSign,
    tick: i32,
    kind: Kind,

    pub const Kind = enum(u8) { joined_flight, left_flight, left_lobby };
};

fn validCallSignByte(byte: u8) bool {
    return chat.printable(byte) and byte != ':';
}

pub fn lobbyName(profile: []const u8) CallSign {
    var name: CallSign = .{};
    for (profile[0..@min(profile.len, name.bytes.len)]) |byte| {
        if (!validCallSignByte(byte)) continue;
        name.bytes[name.len] = byte;
        name.len += 1;
    }
    name.set(chat.trim(name.slice()));
    return name;
}

fn writeCallSign(writer: *std.Io.Writer, name: *const CallSign) !void {
    try writer.writeByte(@intCast(name.len));
    try writer.writeAll(name.slice());
}

fn readCallSign(reader: *std.Io.Reader) !CallSign {
    var name: CallSign = .{};
    const length = try reader.takeByte();
    if (length > name.bytes.len) return error.InvalidCallSign;
    const bytes = try reader.take(length);
    for (bytes) |byte| {
        // The front end uses the game's code page. Exclude control characters.
        if (!validCallSignByte(byte)) return error.InvalidCallSign;
    }
    name.set(bytes);
    return name;
}
pub const Version = struct {
    protocol: u16,
    release: []const u8,
    session: ?[16]u8 = null,

    pub const local: Version = .{ .protocol = revision, .release = version.string };

    pub fn compatible(peer: Version) bool {
        return peer.protocol == revision;
    }
};
pub const Ship = struct {
    generation: u64,
    reuse: u32 = 0,
    fighter: Fighter = .predator,
    position: [3]f32,
    // Signed half-turns keep the three angles to six bytes per ship.
    angles: Facing = @splat(0),
    speed: f32 = 0,
    throttle: f32 = 0,
    /// The ship's world velocity and its settled turn rates (pitch, yaw, roll), as the host's
    /// simulation holds them. A client flies the ship on from this state at every snapshot, so
    /// they travel exactly: a rounded state would set the two simulations apart each step
    /// (Fiedler, "State Synchronization"). **Improvement:** the original's ship update message
    /// (`0x004BB2D0`) held the velocity to 8 bits and each rate to 6.
    velocity: [3]f32 = @splat(0),
    rates: [3]f32 = @splat(0),
    // The original's ship update message carried the inputs at the scale below, so a receiving
    // machine could keep flying the ship between its messages; the snapshots carry the same.
    inputs: [3]i8 = @splat(0),
    lateral: i8 = 0,
    speed_factor: u8 = 255,
    engines: u8 = 255,
    fuel: i32 = 0,
    shields: engine.game.gameobj.Quadrants = .all(0),
    armor: engine.game.gameobj.Quadrants = .all(0),
    kills: i32 = 0,
    deaths: u32 = 0,
    cloaked: bool = false,
    /// Held still by a jump or a camera shot (`GameObject.flags.jumping`), or destroyed.
    jumping: bool = false,
    respawn: u16 = 0,
    targetable: bool = true,
    at_wall: bool = false,
    dying: bool = false,
    /// How a spinning ship goes on, while it spins out.
    spin: ?engine.game.aiexplode.Spin = null,
    pod: bool = false,
    pod_clear: bool = false,
    kamov: bool = false,
    /// It flies as its `t_` twin, as the player's wing does from mission 14 on
    /// (`gameobj.GameType.twin`).
    twin: bool = false,
    /// The side its mission puts it on. A Kamov the crew flies is on theirs, though its type is the
    /// enemy's.
    side: engine.game.gameobj.Side(u2) = .friendly,
    engine_waiting: bool = false,
    afterburner: bool = false,
    reverse_thrust: bool = false,
    ping_ms: ?u16 = null,

    pub const unknown_ping = std.math.maxInt(u16);

    /// The bytes a ship takes while it flies. A dying ship takes `spin_size` more, which the
    /// datagram's budget (`capacity`) has no room for with every pilot dying at once: a view
    /// that then doesn't fit goes without its pilot's private readings (`Message.encodeView`).
    const encoded_size = @sizeOf(u64) + @sizeOf(u32) + 1 + 19 * @sizeOf(f32) + 4 * @sizeOf(i8) + 2 * @sizeOf(u8) + 3 * @sizeOf(i16) + 3 * @sizeOf(i32) + 2 * @sizeOf(u16) + 2;
    /// A dying ship's spin-out: the ticks left, the trail and the three turns.
    const spin_size = @sizeOf(u16) + 1 + 3 * @sizeOf(i16);

    pub fn face(ship: *Ship, orientation: engine.surrender.math.Matrix) void {
        ship.angles = packFacing(orientation);
    }

    pub fn orientationMatrix(ship: Ship) engine.surrender.math.Matrix {
        return unpackFacing(ship.angles);
    }

    pub fn kind(ship: Ship) engine.game.gameobj.Type {
        if (ship.kamov) return .of(.kamov);
        const plain = ship.fighter.kind();
        return if (ship.twin) plain.twin() orelse plain else plain;
    }
};
pub const Beacon = union(enum(u8)) { loose: [3]f32, carried: u8 };
pub const Objectives = union(enum(u8)) {
    none,
    six_beacons: [beacon_count]Beacon,
    dark_reign: DarkReign,
    tag_bomb: ?ActiveBomb,
    hunt_the_shadow: ?u8,
    vampires: vampires.Roles,
};

fn acceptsObjectives(scenario: ?Scenario, tag: std.meta.Tag(Objectives)) bool {
    const mode = scenario orelse return tag == .none or tag == .six_beacons;
    const expected: std.meta.Tag(Objectives) = switch (std.meta.activeTag(mode.record().rules)) {
        .deathmatch, .asteroid_field => .none,
        inline else => |rules| @field(std.meta.Tag(Objectives), @tagName(rules)),
    };
    return tag == expected;
}

pub const ActiveBomb = struct {
    carrier: u8,
    remaining: u16,
};

pub const DarkReign = struct {
    relay: Beacon,
    yaw: i16,
    shot: ?engine.game.aiioncan.Shot = null,

    const encoded_size = 1 + 3 * @sizeOf(f32) + @sizeOf(i16) + 1 + 1 + @sizeOf(u16);
};
pub const Facing = [3]i16;
const math = engine.surrender.math;

pub fn packFacing(orientation: math.Matrix) Facing {
    const radians = math.angles(orientation);
    var packed_angles: Facing = undefined;
    inline for (&packed_angles, 0..) |*angle, i| angle.* = packAngle(radians[i]);
    return packed_angles;
}

pub fn unpackFacing(packed_angles: Facing) math.Matrix {
    var angles: math.Vector = undefined;
    inline for (packed_angles, 0..) |angle, i| angles[i] = unpackAngle(angle);
    return math.fromAngleVector(angles);
}

pub fn packAngle(radians: f32) i16 {
    return roundWithin(i16, radians * (32767.0 / std.math.pi), -32767, 32767);
}

pub fn unpackAngle(angle: i16) f32 {
    return @as(f32, @floatFromInt(angle)) * (std.math.pi / 32767.0);
}

pub const Rocks = struct {
    pub const asteroid_max: usize = 32;
    pub const max: usize = 112;
    count: u8 = 0,
    angles: [max]?Facing = @splat(null),

    fn write(rocks: *const Rocks, w: *std.Io.Writer, compact: bool) !void {
        if (rocks.count > (if (compact) max else asteroid_max)) return error.InvalidSnapshot;
        try w.writeByte(rocks.count);
        for (rocks.angles[0..rocks.count]) |entry| {
            if (compact) {
                // Ten bits per visual axis keep larger stock arenas in one packet.
                var bits: u32 = 0;
                if (entry) |facing| {
                    bits = 1 << 30;
                    inline for (facing, 0..) |axis, i| {
                        const quantized: i10 = @intCast(@divTrunc(@as(i32, axis), 64));
                        bits |= @as(u32, @as(u10, @bitCast(quantized))) << (10 * i);
                    }
                }
                try w.writeInt(u32, bits, .little);
            } else {
                try w.writeByte(@intFromBool(entry != null));
                if (entry) |facing| for (facing) |axis| try w.writeInt(i16, axis, .little);
            }
        }
    }

    fn read(r: *std.Io.Reader, compact: bool) !Rocks {
        var rocks: Rocks = .{ .count = try r.takeByte() };
        if (rocks.count > (if (compact) max else asteroid_max)) return error.InvalidSnapshot;
        for (rocks.angles[0..rocks.count]) |*entry| {
            if (compact) {
                const bits = try r.takeInt(u32, .little);
                if (bits == 0) continue;
                if (bits >> 30 != 1) return error.InvalidSnapshot;
                var facing: Facing = undefined;
                inline for (&facing, 0..) |*axis, i| {
                    const quantized: i10 = @bitCast(@as(u10, @truncate(bits >> (10 * i))));
                    axis.* = @as(i16, quantized) * 64;
                }
                entry.* = facing;
            } else {
                entry.* = switch (try r.takeByte()) {
                    0 => null,
                    1 => try readFacing(r),
                    else => return error.InvalidSnapshot,
                };
            }
        }
        return rocks;
    }
};

const Mode = struct {
    scenario: ?Scenario = null,
    mission: bool = false,

    /// Whether pilots fly armed ships. Such a ship can also be cloaked: by an arena's power-up,
    /// or in a co-op mission by the pilot of a ship that carries a cloak.
    fn hasOrdnance(mode: Mode) bool {
        return mode.scenario != null or mode.mission;
    }
};

const ShipFlags = packed struct(u8) {
    at_wall: bool,
    dying: bool,
    pod: bool,
    pod_clear: bool,
    kamov: bool,
    engine_waiting: bool,
    afterburner: bool,
    reverse_thrust: bool,
};

const ShipState = packed struct(u8) {
    cloaked: bool,
    jumping: bool,
    twin: bool,
    side: engine.game.gameobj.Side(u2),
    unused: u3 = 0,
};

// A spawn lasts at most 300 ticks. Share the existing timer word with the targeting flag.
const ShipSpawn = packed struct(u16) {
    ticks: u15,
    no_target: bool,
};

/// The scale of the inputs in the original's ship update message (`0x004BB2D0`): `sr_round`
/// against 31.0 (`0x004dcae8`). The message scales the turn rates by 4.933803081512451
/// (`0x004dcae4`) and the velocity by 127.0 over the flight model's top speed (`0x004dc6a0`);
/// the snapshots carry those two exactly (`Ship.velocity`).
const input_scale = 31;

/// A steering input, held to the message's six bits.
pub fn quantizeInput(value: f32) i8 {
    return roundWithin(i8, value * input_scale, -input_scale, input_scale);
}

pub fn dequantizeInput(quantized: i8) f32 {
    return @as(f32, @floatFromInt(quantized)) / input_scale;
}

/// The lateral input, which `player_controls` leaves at one of three states.
pub fn quantizeLateral(value: f32) i8 {
    return roundWithin(i8, value, -1, 1);
}

/// A share the original holds from 0 to 1, as the engine power and the intact engines are.
pub fn quantizeShare(value: f32) u8 {
    return roundWithin(u8, value * 255, 0, 255);
}

/// `value` rounded to the nearest whole number from `low` to `high`, which must span 0. A value
/// beyond the range gives the nearer end, and one that is not a number gives 0: converting either
/// to an integer directly is illegal behaviour, so one bad float in the simulation would take
/// the host down with every pilot on it.
pub fn roundWithin(comptime Whole: type, value: f32, comptime low: Whole, comptime high: Whole) Whole {
    comptime std.debug.assert(low <= 0 and high >= 0);
    if (std.math.isNan(value)) return 0;
    return @intFromFloat(std.math.clamp(@round(value), low, high));
}

test roundWithin {
    try std.testing.expectEqual(3, roundWithin(u8, 2.6, 0, 255));
    try std.testing.expectEqual(255, roundWithin(u8, 1e9, 0, 255));
    try std.testing.expectEqual(0, roundWithin(u8, -std.math.inf(f32), 0, 255));
    try std.testing.expectEqual(-31, roundWithin(i8, -40, -31, 31));
    try std.testing.expectEqual(0, roundWithin(i8, std.math.nan(f32), -31, 31));
    try std.testing.expectEqual(0, packAngle(std.math.nan(f32)));
    try std.testing.expectEqual(32767, packAngle(std.math.inf(f32)));
    try std.testing.expectEqual(0, quantizeShare(std.math.nan(f32)));
}

pub fn dequantizeShare(quantized: u8) f32 {
    return @as(f32, @floatFromInt(quantized)) / 255;
}

fn writeShips(w: *std.Io.Writer, ships: []const ?Ship, mode: Mode) !void {
    for (ships) |entry| {
        const ship = entry orelse {
            try w.writeInt(u64, 0, .little);
            continue;
        };
        try w.writeInt(u64, ship.generation, .little);
        try w.writeInt(u32, ship.reuse, .little);
        try w.writeByte(@backingInt(ship.fighter));
        try writePosition(w, ship.position);
        try writeFacing(w, ship.angles);
        try writeFloat(w, ship.speed);
        try writeFloat(w, ship.throttle);
        try writePosition(w, ship.velocity);
        try writePosition(w, ship.rates);
        for (ship.inputs) |input| try w.writeInt(i8, input, .little);
        try w.writeInt(i8, ship.lateral, .little);
        try w.writeByte(ship.speed_factor);
        try w.writeByte(ship.engines);
        try w.writeInt(i32, ship.fuel, .little);
        for (ship.shields.values()) |value| try writeFloat(w, value);
        for (ship.armor.values()) |value| try writeFloat(w, value);
        try w.writeInt(i32, ship.kills, .little);
        try w.writeInt(u32, ship.deaths, .little);
        if (mode.hasOrdnance()) {
            const spawn: ShipSpawn = .{ .ticks = @intCast(ship.respawn), .no_target = !ship.targetable };
            try w.writeInt(u16, @bitCast(spawn), .little);
            const flags: ShipFlags = .{
                .at_wall = ship.at_wall,
                .dying = ship.dying,
                .pod = ship.pod,
                .pod_clear = ship.pod_clear,
                .kamov = ship.kamov,
                .engine_waiting = ship.engine_waiting,
                .afterburner = ship.afterburner,
                .reverse_thrust = ship.reverse_thrust,
            };
            try w.writeByte(@bitCast(flags));
            try w.writeInt(u16, ship.ping_ms orelse Ship.unknown_ping, .little);
            if (ship.dying) {
                const spin = ship.spin orelse std.mem.zeroes(engine.game.aiexplode.Spin);
                try w.writeInt(u16, spin.left, .little);
                try w.writeByte(spin.trail);
                for (spin.turn) |angle| try w.writeInt(i16, angle, .little);
            }
        }
        if (mode.hasOrdnance()) try w.writeByte(@bitCast(ShipState{ .cloaked = ship.cloaked, .jumping = ship.jumping, .twin = ship.twin, .side = ship.side }));
    }
}

fn readShips(r: *std.Io.Reader, ships: []?Ship, mode: Mode) !void {
    for (ships) |*entry| {
        const generation = try r.takeInt(u64, .little);
        if (generation == 0) continue;
        var ship: Ship = .{ .generation = generation, .reuse = try r.takeInt(u32, .little), .fighter = try r.takeEnum(Fighter, .little), .position = try readPosition(r) };
        ship.angles = try readFacing(r);
        ship.speed = try readFloat(r);
        ship.throttle = try readFloat(r);
        ship.velocity = try readPosition(r);
        ship.rates = try readPosition(r);
        for (&ship.inputs) |*input| {
            input.* = try r.takeInt(i8, .little);
            if (@abs(input.*) > input_scale) return error.InvalidSnapshot;
        }
        ship.lateral = try r.takeInt(i8, .little);
        if (ship.lateral < -1 or ship.lateral > 1) return error.InvalidSnapshot;
        ship.speed_factor = try r.takeByte();
        ship.engines = try r.takeByte();
        ship.fuel = try r.takeInt(i32, .little);
        for (std.enums.values(engine.game.collision.Quadrant)) |quadrant| ship.shields.at(quadrant).* = try readFloat(r);
        for (std.enums.values(engine.game.collision.Quadrant)) |quadrant| ship.armor.at(quadrant).* = try readFloat(r);
        ship.kills = try r.takeInt(i32, .little);
        ship.deaths = try r.takeInt(u32, .little);
        if (mode.hasOrdnance()) {
            const spawn: ShipSpawn = @bitCast(try r.takeInt(u16, .little));
            if (spawn.ticks > engine.game.deathmatch.respawn.duration or (spawn.no_target and mode.scenario == null)) return error.InvalidSnapshot;
            ship.respawn = spawn.ticks;
            ship.targetable = !spawn.no_target;
            const flags: ShipFlags = @bitCast(try r.takeByte());
            if (!mode.mission and (flags.pod or flags.kamov or flags.engine_waiting)) return error.InvalidSnapshot;
            if (flags.pod_clear and !flags.pod) return error.InvalidSnapshot;
            ship.at_wall = flags.at_wall;
            ship.dying = flags.dying;
            ship.pod = flags.pod;
            ship.pod_clear = flags.pod_clear;
            ship.kamov = flags.kamov;
            ship.engine_waiting = flags.engine_waiting;
            ship.afterburner = flags.afterburner;
            ship.reverse_thrust = flags.reverse_thrust;
            const ping = try r.takeInt(u16, .little);
            ship.ping_ms = if (ping == Ship.unknown_ping) null else ping;
            if (flags.dying) {
                var spin: engine.game.aiexplode.Spin = .{ .left = try r.takeInt(u16, .little), .trail = try r.takeByte(), .turn = undefined };
                for (&spin.turn) |*angle| angle.* = try r.takeInt(i16, .little);
                if (!spin.valid()) return error.InvalidSnapshot;
                if (spin.left != 0) ship.spin = spin;
            }
        }
        if (mode.hasOrdnance()) {
            const state: ShipState = @bitCast(try r.takeByte());
            if (state.unused != 0) return error.InvalidSnapshot;
            ship.cloaked = state.cloaked;
            ship.jumping = state.jumping;
            ship.twin = state.twin;
            ship.side = switch (state.side) {
                .friendly, .hostile, .neutral => |side| side,
                _ => return error.InvalidSnapshot,
            };
        }
        const motion = engine.game.motion;
        if (ship.throttle < motion.reverse_throttle or ship.throttle > motion.afterburner_throttle or ship.fuel < 0)
            return error.InvalidSnapshot;
        entry.* = ship;
    }
}

/// The first eight pilot slots travel with the view. Larger modes can send more
/// slots at the same tick without changing the size of any datagram.
pub const PilotPage = struct {
    pub const width = 8;
    pub const max_extra = 2;
    const capacity = 1 + @sizeOf(u32) + 1 + 1 + width * Ship.encoded_size;

    tick: u32,
    number: u8,
    scenario: ?Scenario = null,
    ships: [width]?Ship = @splat(null),

    pub fn first(page: *const PilotPage) usize {
        return @as(usize, page.number) * width;
    }

    fn write(page: *const PilotPage, w: *std.Io.Writer) !void {
        if (page.number == 0 or page.number > max_extra or page.tick == 0) return error.InvalidPilotPage;
        try w.writeInt(u32, page.tick, .little);
        try w.writeByte(page.number);
        try writeMode(w, page.scenario, false);
        try writeShips(w, &page.ships, .{ .scenario = page.scenario });
    }

    fn read(r: *std.Io.Reader) !PilotPage {
        var page: PilotPage = .{ .tick = try r.takeInt(u32, .little), .number = try r.takeByte() };
        const mode = try readMode(r);
        if (page.number == 0 or page.number > max_extra or mode.mission or page.tick == 0) return error.InvalidPilotPage;
        page.scenario = mode.scenario;
        try readShips(r, &page.ships, mode);
        return page;
    }

    pub fn apply(page: *const PilotPage, ships: []?Ship) !void {
        if (page.first() >= ships.len) return error.InvalidPilotPage;
        const dest = ships[page.first()..][0..@min(width, ships.len - page.first())];
        for (page.ships[dest.len..]) |entry| if (entry != null) return error.InvalidPilotPage;
        @memcpy(dest, page.ships[0..dest.len]);
    }
};

pub const max_pilot_pages = (slots - 1) / PilotPage.width;

pub const Snapshot = struct {
    tick: u32,
    /// The host's `mission_ticks` after the step this view was taken at; a client's own mission
    /// clock keeps to it.
    clock: i32 = 0,
    scenario: ?Scenario = null,
    ships: [slots]?Ship,
    pilot_pages: u8 = 0,
    teams: ?Teams = null,
    objectives: Objectives = .none,
    weapons: ?ordnance.Status = null,
    pickups: powerups.Pickups.Mask = 0,
    power: ?Power = null,
    blast: ?Blast = null,
    mission: ?MissionView = null,
    /// The host sends the shared checkpoint once with the reliable mission result.
    campaign_checkpoint: ?CampaignCheckpoint = null,

    fn mode(view: *const Snapshot) Mode {
        return .{ .scenario = view.scenario, .mission = view.mission != null };
    }

    pub fn hasOrdnance(view: *const Snapshot) bool {
        return view.mode().hasOrdnance();
    }

    pub fn countPilotPages(view: *Snapshot) void {
        view.pilot_pages = 0;
        for (view.ships[inline_pilots..], inline_pilots..) |ship, slot| {
            if (ship != null) view.pilot_pages = @intCast(slot / PilotPage.width);
        }
    }

    pub fn pilotPage(view: *const Snapshot, number: u8) PilotPage {
        var page: PilotPage = .{ .tick = view.tick, .number = number, .scenario = view.scenario };
        const source = view.ships[page.first()..][0..@min(PilotPage.width, slots - page.first())];
        @memcpy(page.ships[0..source.len], source);
        return page;
    }

    fn hasPilot(view: *const Snapshot, slot: usize, complete: bool) bool {
        if (slot >= slots) return false;
        if (complete or slot < inline_pilots) return view.ships[slot] != null;
        return slot / PilotPage.width <= view.pilot_pages;
    }

    pub fn checkObjectivePilots(view: *const Snapshot, complete: bool) !void {
        switch (view.objectives) {
            .none => {},
            .six_beacons => |beacons| for (beacons) |beacon| {
                if (beacon == .carried and !view.hasPilot(beacon.carried, complete)) return error.InvalidBeaconCarrier;
            },
            .dark_reign => |dark| {
                if (dark.relay == .carried and !view.hasPilot(dark.relay.carried, complete)) return error.InvalidBeaconCarrier;
                if (dark.shot) |shot| if (!view.hasPilot(shot.target, complete)) return error.InvalidSnapshot;
            },
            .tag_bomb => |active| if (active) |bomb| {
                if (!view.hasPilot(bomb.carrier, complete)) return error.InvalidSnapshot;
            },
            .hunt_the_shadow => |shadow| if (shadow) |slot| {
                if (!view.hasPilot(slot, complete)) return error.InvalidSnapshot;
            },
            .vampires => |infected| for (0..inline_pilots) |slot| {
                if (infected.isSet(slot) and !view.hasPilot(slot, complete)) return error.InvalidSnapshot;
            },
        }
    }
};

pub const Teams = std.EnumArray(Team, engine.game.deathmatch.TeamScore);

fn writeTeams(writer: *std.Io.Writer, teams: ?Teams) !void {
    try writer.writeByte(@intFromBool(teams != null));
    if (teams) |scores| for (scores.values) |score| {
        try writer.writeInt(i32, score.kills, .little);
        try writer.writeInt(u32, score.deaths, .little);
    };
}

fn readTeams(reader: *std.Io.Reader, scenario: Scenario) !?Teams {
    switch (try reader.takeByte()) {
        0 => return null,
        1 => if (scenario.record().teams == .none) return error.InvalidTeam,
        else => return error.InvalidTeam,
    }
    var teams: Teams = undefined;
    for (&teams.values) |*score| score.* = .{
        .kills = try reader.takeInt(i32, .little),
        .deaths = try reader.takeInt(u32, .little),
    };
    return teams;
}

fn writeBeacon(w: *std.Io.Writer, beacon: Beacon) !void {
    try w.writeByte(@backingInt(std.meta.activeTag(beacon)));
    switch (beacon) {
        .loose => |position| try writePosition(w, position),
        .carried => |slot| try w.writeByte(slot),
    }
}

fn readBeacon(r: *std.Io.Reader) !Beacon {
    return switch (try r.takeEnum(std.meta.Tag(Beacon), .little)) {
        .loose => .{ .loose = try readPosition(r) },
        .carried => .{ .carried = try r.takeByte() },
    };
}

pub const Blast = struct {
    owner: u8,
    started: i32,
    size: f32,
    position: [3]f32,
    angles: Facing,

    // The pilot slot also acts as the presence flag.
    const encoded_size = 1 + @sizeOf(i32) + 4 * @sizeOf(f32) + @sizeOf(Facing);

    fn write(value: ?Blast, w: *std.Io.Writer) !void {
        const blast = value orelse return w.writeByte(slots);
        try w.writeByte(blast.owner);
        try w.writeInt(i32, blast.started, .little);
        try writeFloat(w, blast.size);
        try writePosition(w, blast.position);
        try writeFacing(w, blast.angles);
    }

    fn read(r: *std.Io.Reader, tick: u32) !?Blast {
        const owner = try r.takeByte();
        if (owner == slots) return null;
        if (owner > slots) return error.InvalidSnapshot;
        const started = try r.takeInt(i32, .little);
        const size = try readFloat(r);
        const now: i32 = @intCast(@min(tick *| engine.game.gameobj.ticks_per_step, std.math.maxInt(i32)));
        const duration = engine.game.deathmatch.six_beacons.blast_ticks;
        if (started < 0 or started > now or now - started > duration + engine.game.gameobj.ticks_per_step or
            size <= 0 or !std.math.isFinite(size * size)) return error.InvalidSnapshot;
        return .{
            .owner = owner,
            .started = started,
            .size = size,
            .position = try readPosition(r),
            .angles = try readFacing(r),
        };
    }
};

pub const Power = struct {
    kind: engine.game.gameobj.PowerUp,
    since: i32,

    pub fn capture(object: *const engine.game.gameobj.GameObject) ?Power {
        _ = powerups.rule(object.power_up) orelse return null;
        return .{ .kind = object.power_up, .since = object.power_up_since };
    }
};

pub const Mine = struct {
    position: [3]f32,
    angles: Facing,
    reuse: u32,

    const encoded_size = 3 * @sizeOf(f32) + @sizeOf(Facing) + @sizeOf(u32);
};

/// Shared arena objects travel once per tick in their own datagram. Eight pilots' flight and
/// private cockpit state then fit in one datagram even when every mine is active.
pub const Scenery = struct {
    pub const capacity = 1 + @sizeOf(u32) + 1 + 1 + Rocks.max * @sizeOf(u32) + @sizeOf(u32) + powerups.mine_count * Mine.encoded_size;
    tick: u32,
    scenario: Scenario,
    rocks: Rocks,
    mines: [powerups.mine_count]?Mine = @splat(null),

    fn write(scenery: *const Scenery, w: *std.Io.Writer) !void {
        try w.writeInt(u32, scenery.tick, .little);
        try w.writeByte(@backingInt(scenery.scenario));
        try scenery.rocks.write(w, compactRocks(scenery.scenario));
        var mask: u32 = 0;
        for (scenery.mines, 0..) |entry, at| {
            if (entry != null) mask |= @as(u32, 1) << @as(u5, @intCast(at));
        }
        try w.writeInt(u32, mask, .little);
        for (scenery.mines) |entry| if (entry) |mine| {
            try writePosition(w, mine.position);
            try writeFacing(w, mine.angles);
            try w.writeInt(u32, mine.reuse, .little);
        };
    }

    fn read(r: *std.Io.Reader) !Scenery {
        const tick = try r.takeInt(u32, .little);
        const scenario = try r.takeEnum(Scenario, .little);
        if (tick == 0) return error.InvalidScenery;
        var scenery: Scenery = .{ .tick = tick, .scenario = scenario, .rocks = try .read(r, compactRocks(scenario)) };
        const mask = try r.takeInt(u32, .little);
        if (mask >> powerups.mine_count != 0) return error.InvalidArenaMines;
        for (&scenery.mines, 0..) |*entry, at| {
            if (mask & (@as(u32, 1) << @as(u5, @intCast(at))) == 0) continue;
            entry.* = .{
                .position = try readPosition(r),
                .angles = try readFacing(r),
                .reuse = try r.takeInt(u32, .little),
            };
        }
        return scenery;
    }
};

fn writePower(w: *std.Io.Writer, view: *const Snapshot) !void {
    try w.writeInt(powerups.Pickups.Mask, view.pickups, .little);
    if (view.power) |held| {
        _ = powerups.rule(held.kind) orelse return error.InvalidPowerUp;
        try w.writeByte(@intCast(@backingInt(held.kind) + 1));
        try w.writeInt(i32, held.since, .little);
    } else try w.writeByte(0);
}

fn readPower(r: *std.Io.Reader, view: *Snapshot) !void {
    view.pickups = try r.takeInt(powerups.Pickups.Mask, .little);
    const id = try r.takeByte();
    if (id == 0) return;
    const kind: engine.game.gameobj.PowerUp = @fromBackingInt(id - 1);
    _ = powerups.rule(kind) orelse return error.InvalidPowerUp;
    const since = try r.takeInt(i32, .little);
    if (since < 0 or since > view.tick *| engine.game.gameobj.ticks_per_step) return error.InvalidPowerUp;
    view.power = .{ .kind = kind, .since = since };
}

const mission_mode = 0xfe;

fn writeMode(w: *std.Io.Writer, scenario: ?Scenario, mission: bool) !void {
    if (mission and scenario != null) return error.InvalidScenario;
    try w.writeByte(if (mission) mission_mode else if (scenario) |value| @backingInt(value) + 1 else 0);
}

fn readMode(r: *std.Io.Reader) !Mode {
    const code = try r.takeByte();
    return switch (code) {
        0 => .{},
        mission_mode => .{ .mission = true },
        else => .{ .scenario = std.enums.fromInt(Scenario, code - 1) orelse return error.InvalidScenario },
    };
}

/// Writes a facing's three angles.
pub fn writeFacing(writer: *std.Io.Writer, facing: Facing) !void {
    for (facing) |angle| try writer.writeInt(i16, angle, .little);
}

pub fn readFacing(reader: *std.Io.Reader) !Facing {
    var facing: Facing = undefined;
    for (&facing) |*angle| angle.* = try reader.takeInt(i16, .little);
    return facing;
}

/// Writes a place: its position exactly, and its orientation as a facing (`packFacing`).
pub fn writePlace(writer: *std.Io.Writer, place: math.Place) !void {
    try writePosition(writer, place.position);
    try writeFacing(writer, packFacing(place.orientation));
}

pub fn readPlace(reader: *std.Io.Reader) !math.Place {
    return .{ .position = try readPosition(reader), .orientation = unpackFacing(try readFacing(reader)) };
}

pub fn writePosition(writer: *std.Io.Writer, position: [3]f32) !void {
    for (position) |axis| try writeFloat(writer, axis);
}

pub fn readPosition(reader: *std.Io.Reader) ![3]f32 {
    var position: [3]f32 = undefined;
    for (&position) |*axis| {
        axis.* = try readFloat(reader);
    }
    return position;
}

pub fn writeFloat(writer: *std.Io.Writer, value: f32) !void {
    try writer.writeInt(u32, @bitCast(value), .little);
}

pub fn readFloat(reader: *std.Io.Reader) !f32 {
    const value: f32 = @bitCast(try reader.takeInt(u32, .little));
    if (!std.math.isFinite(value)) return error.InvalidSnapshot;
    return value;
}

fn writeObject(w: *std.Io.Writer, object: engine.game.gameobj.ObjectRef) !void {
    try w.writeInt(u16, object.slot, .little);
    try w.writeInt(u32, object.reuse, .little);
}

fn readObject(r: *std.Io.Reader) !engine.game.gameobj.ObjectRef {
    return .{ .slot = try r.takeInt(u16, .little), .reuse = try r.takeInt(u32, .little) };
}

fn writeCombat(w: *std.Io.Writer, combat: *const Combat) !void {
    try w.writeInt(u32, combat.arena_floor, .little);
    try w.writeByte(@intCast(combat.count));
    for (combat.items()) |effect| {
        try w.writeByte(@backingInt(std.meta.activeTag(effect)));
        switch (effect) {
            .shot => |shot| {
                try w.writeByte(shot.index);
                try w.writeInt(u16, shot.owner, .little);
                try w.writeByte(@backingInt(shot.kind));
                try w.writeInt(i32, shot.fired_at, .little);
                try w.writeInt(i32, shot.dies_at, .little);
                try writePosition(w, shot.origin);
                try writePosition(w, shot.velocity);
            },
            .impact => |hit| {
                try w.writeByte(hit.shot);
                try w.writeInt(i32, hit.fired_at, .little);
                try writeObject(w, hit.target);
                try writePosition(w, hit.at);
                try w.writeByte(@backingInt(hit.kind));
            },
            .nova => |beam| {
                try writeObject(w, beam.owner);
                try writeFloat(w, beam.charge);
                try w.writeInt(i32, beam.fired_at, .little);
            },
            .wall => |wall| {
                try writePosition(w, wall.at);
                try writePosition(w, wall.inward);
                try w.writeInt(i32, wall.started, .little);
                try w.writeByte(@intFromBool(wall.flare));
                if (wall.shot) |shot| {
                    try w.writeByte(shot.index);
                    try w.writeInt(i32, shot.fired_at, .little);
                } else try w.writeByte(guns.max_bullets);
            },
            .knock => |knock| {
                try writeObject(w, knock.target);
                try writePosition(w, knock.at);
            },
        }
    }
}

fn readCombat(r: *std.Io.Reader) !Combat {
    var combat: Combat = .{ .arena_floor = try r.takeInt(u32, .little), .count = try r.takeByte() };
    if (combat.count == 0 or combat.count > Combat.max) return error.InvalidCombat;
    for (combat.entries[0..combat.count]) |*entry| {
        entry.* = switch (try r.takeEnum(std.meta.Tag(guns.FlightEffect), .little)) {
            .shot => shot: {
                const index = try r.takeByte();
                const owner = try r.takeInt(u16, .little);
                const kind = std.enums.fromInt(guns.GameGun, try r.takeByte()) orelse return error.InvalidCombat;
                const fired_at = try r.takeInt(i32, .little);
                const dies_at = try r.takeInt(i32, .little);
                const origin = try readPosition(r);
                const velocity = try readPosition(r);
                if (index >= guns.max_bullets or owner >= engine.game.gameobj.max_objects or fired_at < 0 or dies_at <= fired_at or
                    !std.math.isFinite(engine.surrender.math.lengthSquared(velocity)) or engine.surrender.math.lengthSquared(velocity) == 0)
                    return error.InvalidCombat;
                break :shot .{ .shot = .{
                    .index = index,
                    .owner = owner,
                    .kind = kind,
                    .fired_at = fired_at,
                    .dies_at = dies_at,
                    .origin = origin,
                    .velocity = velocity,
                } };
            },
            .impact => impact: {
                const shot = try r.takeByte();
                const fired_at = try r.takeInt(i32, .little);
                const target = try readObject(r);
                const at = try readPosition(r);
                const kind = try r.takeEnum(guns.FlightEffect.Impact.Surface, .little);
                if (shot >= guns.max_bullets or fired_at < 0) return error.InvalidCombat;
                break :impact .{ .impact = .{ .shot = shot, .fired_at = fired_at, .target = target, .at = at, .kind = kind } };
            },
            .nova => nova: {
                const owner = try readObject(r);
                const charge = try readFloat(r);
                const fired_at = try r.takeInt(i32, .little);
                if (owner.slot >= slots or charge <= 0 or charge > guns.nova.full_charge or fired_at < 0) return error.InvalidCombat;
                break :nova .{ .nova = .{ .owner = owner, .charge = charge, .fired_at = fired_at } };
            },
            .wall => wall: {
                const at = try readPosition(r);
                const inward = try readPosition(r);
                const length = math.lengthSquared(inward);
                if (length < 0.99 or length > 1.01) return error.InvalidCombat;
                const started = try r.takeInt(i32, .little);
                if (started < 0) return error.InvalidCombat;
                const flare = switch (try r.takeByte()) {
                    0 => false,
                    1 => true,
                    else => return error.InvalidCombat,
                };
                const index = try r.takeByte();
                if (index > guns.max_bullets) return error.InvalidCombat;
                const shot: ?engine.game.deathmatch.Boundary.Impact.Shot = if (index == guns.max_bullets) null else .{
                    .index = index,
                    .fired_at = try r.takeInt(i32, .little),
                };
                if (shot) |value| if (value.fired_at < 0) return error.InvalidCombat;
                break :wall .{ .wall = .{ .at = at, .inward = inward, .started = started, .flare = flare, .shot = shot } };
            },
            .knock => knock: {
                const target = try readObject(r);
                if (target.slot >= slots) return error.InvalidCombat;
                break :knock .{ .knock = .{ .target = target, .at = try readPosition(r) } };
            },
        };
    }
    return combat;
}

/// A message between the host and a pilot. The transport, its encryption and the host's authority
/// are OpenReliant's own; `docs/engine/network.md` lists the original's messages. A message that does
/// what one of the original's gameplay messages does takes its name (`net_message_names`,
/// `0x0050CA94`), such as `set_player` for `DPIMESSAGE_SETPLAYER`; the others say what they replace.
/// The tag is the message's first byte, in the order declared here.
pub const Message = union(enum(u8)) {
    /// A pilot asks the host for a ship slot, with its protocol revision, as
    /// `DPIMESSAGE_REQGAMEINDEX` (6) asks for one.
    req_game_index: Version,
    /// The host refuses a pilot whose protocol revision differs. OpenReliant's.
    wrong_protocol: Version,
    /// The host gives a pilot its slot, as `DPIMESSAGE_SETPLAYER` (2) does.
    set_player: Joined,
    /// A pilot's flight commands for the host to fly. The original sends each ship's own state in
    /// `DPGMESSAGE_POSITION` (0x1D); OpenReliant's host flies every ship.
    input: Input,
    /// The host's view of a deathmatch or co-op flight, in place of the pilots'
    /// `DPGMESSAGE_POSITION`, `DPGMESSAGE_SHIELDSTRENGTH` (0x23) and `DPGMESSAGE_KILLS` (0x3B).
    view: Snapshot,
    /// The last view of a flight that ended.
    finished: Snapshot,
    /// A pilot leaves. The original learns it from DirectPlay.
    leave,
    /// A pilot took the last view of its flight.
    received_final: u32,
    /// A pilot's flight presses, which go reliably.
    flight_press: flight_input.Presses,
    /// The lobby's pilots and their readiness, which the original keeps from DirectPlay's players
    /// and `DPIMESSAGE_SETINMAINGAME` (0x1B).
    roster: Roster,
    /// A pilot's new name. The original renames the DirectPlay player (`mp_set_player_name`).
    call_sign: CallSign,
    /// The ship a pilot flies, as `DPIMESSAGE_SENDPLAYERSHIP` (0x13) sends it.
    send_player_ship: Fighter,
    /// The team a pilot takes, as `DPIMESSAGE_SETTEAMCOLOUR` (0x19) sends it.
    set_team_colour: Team,
    /// Six Beacons' events, in place of `DPGMESSAGE_DEATHSPEWBEACONS` (0x34) and
    /// `DPGMESSAGE_TRIGGERNUKE` (0x36).
    beacon_notice: BeaconNotice,
    /// The flight's hits and blasts the pilots see, in place of `DPGMESSAGE_SUBOBJHIT` (0x20) and
    /// `DPGMESSAGE_SHIELDHIT` (0x22).
    combat: Combat,
    /// A pilot's weapon and device keys, in place of `DPGMESSAGE_LAUNCHMISSILE` (0x46),
    /// `DPGMESSAGE_CHAFF` (0x1F), `DPGMESSAGE_ECMACTIVE` (0x42), `DPGMESSAGE_CLOAKACTIVE` (0x44)
    /// and `DPGMESSAGE_SPECTRALSHIELDSACTIVE` (0x43).
    weapon_order: ordnance.Order,
    /// The shots and missiles in flight, in place of `DPGMESSAGE_CREATEBULLET` (0x1E) and
    /// `DPGMESSAGE_MISSILEPOSITION` (0x24).
    projectiles: ordnance.Page,
    /// A pilot joined or left the flight or the lobby. The original learns it from DirectPlay.
    pilot_notice: PilotNotice,
    /// A pilot's ship's wreck. OpenReliant's.
    wreck: Wreck,
    /// A pilot's chat line for the host to pass on. The original sends DirectPlay chat
    /// (`net_send_chat`).
    chat_request: ChatRequest,
    /// A chat line the host passes on.
    chat_line: ChatLine,
    /// A pilot's choice in the flight's COMMS window that the host does for the pilot. OpenReliant's:
    /// each of the original's machines did what its own pilot chose.
    comms_choice: CommsChoice,
    /// A pilot asks another pilot, or all of them, to attack the asking pilot's target, as
    /// `DPGMESSAGE_ATTACKMYTARGET` (0x3F) does. The host passes it on.
    attack_my_target: PilotRequest,
    /// A pilot asks another pilot, or all of them, to leave the asking pilot's target, as
    /// `DPGMESSAGE_BACKOFF` (0x40) does. The host passes it on.
    back_off: PilotRequest,
    /// A pilot asks another pilot, or all of them, for help, as `DPGMESSAGE_HELPMEOUT` (0x41) does.
    /// The host passes it on.
    help_me_out: PilotRequest,
    /// Tag Bomb's events, in place of `DPGMESSAGE_TAGBOMBOWNER` (0x2D) and
    /// `DPGMESSAGE_TAGBOMBEXPLODES` (0x2E).
    tag_bomb_notice: TagBombNotice,
    /// Hunt the Shadow's events, in place of `DPGMESSAGE_SETSHADOW` (0x32) and
    /// `DPGMESSAGE_KILLEDBYSHADOW` (0x33).
    shadow_notice: ShadowNotice,
    /// Vampires' events, in place of `DPGMESSAGE_DISEASED` (0x31).
    vampires_notice: VampiresNotice,
    /// A kill by an Uber Explode's blast. OpenReliant's.
    uber_kill: UberKillNotice,
    /// The host's objects, for one client (`mirror.Sender.page`): the rest of the message. It
    /// takes the place of `DPGMESSAGE_AI_DECISION` (0x39), `DPGMESSAGE_HOJ` (0x3A),
    /// `DPGMESSAGE_SUBOBJSTRENGTH` (0x21) and the objects' `DPGMESSAGE_POSITION`.
    mirror: []const u8,
    /// A pilot is ready to jump, as `DPGMESSAGE_JUMPOUT_REQ` (0x25) says.
    jump_out_req: CrewRequest,
    /// The mission lead asks to land the crew, as `DPGMESSAGE_LANDING` (0x1C) does.
    landing: CrewRequest,
    /// A pilot ejects, as `DPGMESSAGE_PLAYEREJECTED` (0x45) says.
    player_ejected: CrewRequest,
    /// A pilot finished the briefing, with its kills and loadout, in place of
    /// `DPIMESSAGE_SENDMYINDEX` (0x11) and `DPIMESSAGE_SENDLOADOUT` (0x0F).
    briefed: Briefed,
    /// The host gives a co-op pilot its seat for the mission.
    campaign_seat: Admission,
    /// The arena's shared objects. OpenReliant's.
    scenery: Scenery,
    /// A radio line of the mission's script, for the pilots it reaches. OpenReliant's: the
    /// original's pilots each run the script.
    campaign_line: CampaignLine,
    /// More pilot slots for the view.
    pilot_page: PilotPage,
    /// The last view of a co-op mission, for its debriefing, with the campaign's shared state, in
    /// place of `DPIMESSAGE_SENDEXTRAMISSSPEC` (9).
    campaign_result: Snapshot,
    /// The debriefing's crew and their choices. The original's host sends each step of the
    /// debriefing as `DPIMESSAGE_START` (1).
    debrief: Debrief,
    /// A pilot's choice on the debriefing screen, for the host to decide on.
    debrief_choice: DebriefChoice,
    /// The next co-op mission, as `DPIMESSAGE_SENDMISSSPEC` (8) sends the selected mission.
    campaign_next: NextMission,
    /// The co-op campaign ended.
    campaign_end: u32,
    /// A pilot is ready or no longer ready, as `DPIMESSAGE_READY_TO_START` (3) and
    /// `DPIMESSAGE_UNREADY_TO_START` (4) say.
    ready_to_start: bool,
    /// A pilot is out of the campaign, as `DPIMESSAGE_IAMDEAD` (0x17) says.
    i_am_dead: u32,
    /// A campaign movie starts. OpenReliant's.
    campaign_movie: u32,
    /// A pilot finished the campaign movie. OpenReliant's.
    campaign_movie_done: u32,
    /// The mission's music. OpenReliant's.
    mission_music: MissionMusic,
    /// A pilot finished opening the flight. The original's host sends `DPIMESSAGE_SYNC_START`
    /// (0x0E) once every pilot is ready.
    flight_ready: u32,
    /// The host's state of a pilot's own ship. OpenReliant's.
    own_flight: OwnFlight,
    /// Every pilot's command as the host flew it. OpenReliant's.
    commands: Commands,
    /// What happened to this pilot's ship, for this pilot alone (`Feedback`).
    hit_feedback: Feedback,
    /// What the fixed gates' tunnels show (`GatesPage`).
    gates_page: GatesPage,
    /// What the ships' jumps show (`JumpPage`).
    jump_page: JumpPage,

    pub fn encode(message: Message, buffer: []u8) ![]const u8 {
        var w = std.Io.Writer.fixed(buffer);
        try w.writeByte(@backingInt(std.meta.activeTag(message)));
        switch (message) {
            .req_game_index, .wrong_protocol => |peer| {
                if (peer.release.len == 0 or peer.release.len > max_release) return error.InvalidVersion;
                try w.writeInt(u16, peer.protocol, .little);
                try w.writeByte(@intCast(peer.release.len));
                try w.writeAll(peer.release);
                if (message == .req_game_index) if (peer.session) |session| try w.writeAll(&session);
            },
            .set_player => |entry| {
                try writeAdmission(&w, entry.admission);
                try w.writeInt(u32, entry.arena_floor, .little);
            },
            .campaign_seat => |id| try writeAdmission(&w, id),
            .input => |input| {
                try w.writeInt(u32, input.sequence, .little);
                try w.writeInt(u32, input.arena_floor, .little);
                try w.writeByte(@intFromBool(input.tick != null));
                if (input.tick) |tick| try w.writeInt(i32, tick, .little);
                if (input.earlier_count > Input.max_earlier) return error.InvalidInput;
                try w.writeByte(input.earlier_count);
                for (input.earlier[0..input.earlier_count]) |flown| {
                    try w.writeInt(i32, flown.tick, .little);
                    try flight_input.write(&w, flown.command);
                    try w.writeByte(@bitCast(flown.step));
                }
                try flight_input.write(&w, input.command);
                try w.writeByte(@bitCast(input.step));
                for (input.mirror_acks) |serial| try w.writeInt(u16, serial, .little);
                try w.writeByte(@intFromBool(input.mirror_lost != null));
                if (input.mirror_lost) |epoch| try w.writeByte(epoch);
                if (input.fire_for) |reuse| try w.writeInt(u32, reuse, .little);
            },
            .view, .finished, .campaign_result => |view| {
                if (message == .campaign_result and view.mission == null) return error.InvalidDebrief;
                try w.writeInt(u32, view.tick, .little);
                try w.writeInt(i32, view.clock, .little);
                try writeMode(&w, view.scenario, view.mission != null);
                try w.writeByte(view.pilot_pages);
                try writeShips(&w, view.ships[0..inline_pilots], view.mode());
                if (view.scenario != null) try writeTeams(&w, view.teams);
                if (!acceptsObjectives(view.scenario, std.meta.activeTag(view.objectives))) return error.InvalidSnapshot;
                try w.writeByte(@backingInt(std.meta.activeTag(view.objectives)));
                switch (view.objectives) {
                    .none => {},
                    .six_beacons => |beacons| for (beacons) |beacon| try writeBeacon(&w, beacon),
                    .dark_reign => |mode| {
                        try writeBeacon(&w, mode.relay);
                        try w.writeInt(i16, mode.yaw, .little);
                        try w.writeByte(if (mode.shot) |shot| @intCast(shot.target) else slots);
                        if (mode.shot) |shot| {
                            try w.writeByte(@intCast(@backingInt(shot.step)));
                            try w.writeInt(u16, shot.elapsed, .little);
                        }
                    },
                    .tag_bomb => |active| {
                        try w.writeByte(if (active) |bomb| bomb.carrier else slots);
                        if (active) |bomb| try w.writeInt(u16, bomb.remaining, .little);
                    },
                    .hunt_the_shadow => |shadow| {
                        try w.writeByte(shadow orelse slots);
                    },
                    .vampires => |roles| {
                        try w.writeByte(roles.mask);
                    },
                }
                if (view.scenario != null) try writePower(&w, &view);
                if (view.scenario == .nuclear_threat) try Blast.write(view.blast, &w);
                if (view.mission) |*mission| {
                    if (view.objectives != .none) return error.InvalidMissionView;
                    try mission.write(&w);
                }
                try w.writeByte(@intFromBool(view.weapons != null));
                if (view.weapons) |*status| try status.write(&w);
                if (message == .campaign_result) {
                    const checkpoint = view.campaign_checkpoint orelse return error.InvalidDebrief;
                    try checkpoint.write(&w);
                }
            },
            .leave => {},
            .received_final, .campaign_end, .i_am_dead, .campaign_movie, .campaign_movie_done, .flight_ready => |tick| try w.writeInt(u32, tick, .little),
            .own_flight => |own| try writeOwnFlight(&w, own),
            .commands => |commands| {
                try w.writeInt(i32, commands.tick, .little);
                try w.writeByte(commands.carried);
                for (commands.held) |command| try flight_input.write(&w, command);
            },
            .flight_press => |presses| try w.writeByte(@bitCast(presses)),
            .roster => |roster| {
                try writeMode(&w, roster.lobby, roster.mission != null);
                if (roster.mission) |number| try w.writeInt(u16, number, .little);
                try w.writeByte(@backingInt(roster.phase()));
                if (roster.phase() == .loading) try w.writeByte(roster.loaded.mask);
                try w.writeByte(roster.limit);
                try w.writeByte(roster.ready.mask);
                try w.writeInt(u32, roster.arena_floor, .little);
                const flags: RosterFlags = .{
                    .teams = roster.teams,
                    .ai_turrets = roster.options.ai_turrets,
                    .no_player_targeting = !roster.options.target_players,
                    .dedicated = roster.dedicated,
                };
                try w.writeByte(@bitCast(flags));
                for (roster.pilots) |entry| {
                    try w.writeInt(u64, if (entry) |pilot| pilot.generation else 0, .little);
                    if (entry) |pilot| {
                        try writeCallSign(&w, &pilot.name);
                        if (roster.teams) try w.writeByte(@backingInt(pilot.team));
                    }
                }
            },
            .call_sign => |name| try writeCallSign(&w, &name),
            .ready_to_start => |ready| try w.writeByte(@intFromBool(ready)),
            .send_player_ship => |fighter| try w.writeByte(@backingInt(fighter)),
            .set_team_colour => |team| try w.writeByte(@backingInt(team)),
            .scenery => |scenery| try scenery.write(&w),
            .pilot_page => |page| try page.write(&w),
            .debrief => |state| try state.write(&w),
            .debrief_choice => |choice| {
                try w.writeInt(u32, choice.tick, .little);
                try w.writeByte(@backingInt(choice.action));
            },
            .campaign_next => |next| {
                try w.writeInt(u32, next.after, .little);
                try w.writeInt(u16, next.number, .little);
                try w.writeByte(@intFromBool(next.second_part));
            },
            .campaign_line => |line| try line.write(&w),
            .hit_feedback => |*feedback| try feedback.write(&w),
            .gates_page => |*page| try page.write(&w),
            .jump_page => |*page| try page.write(&w),
            .mission_music => |cue| try cue.write(&w),
            .briefed => |briefed| {
                try w.writeInt(i32, briefed.kills, .little);
                if (briefed.loadout) |fit| {
                    try w.writeByte(@backingInt(fit.ship));
                    for (fit.racks) |rack| try w.writeInt(i16, @backingInt(rack), .little);
                }
            },
            .beacon_notice => |notice| {
                try w.writeByte(@intCast(notice.event.pilot.slot));
                try w.writeInt(u64, notice.event.pilot.generation, .little);
                try w.writeInt(i32, notice.event.tick, .little);
                try w.writeInt(u16, @backingInt(notice.event.kind), .little);
                try writeCallSign(&w, &notice.name);
            },
            .tag_bomb_notice => |notice| try notice.write(&w),
            .shadow_notice => |notice| try notice.write(&w),
            .uber_kill => |notice| try notice.write(&w),
            .vampires_notice => |notice| try notice.write(&w),
            .combat => |combat| try writeCombat(&w, &combat),
            .weapon_order => |order| try ordnance.writeOrder(&w, order),
            .projectiles => |page| try page.write(&w),
            .mirror => |bytes| {
                if (bytes.len > mirror.capacity) return error.InvalidMirror;
                try w.writeAll(bytes);
            },
            .jump_out_req, .landing, .player_ejected => |request| {
                try w.writeInt(u32, request.view_tick, .little);
                try w.writeInt(u32, request.reuse, .little);
            },
            .pilot_notice => |notice| {
                try w.writeByte(notice.pilot.slot);
                try w.writeInt(u64, notice.pilot.generation, .little);
                try w.writeInt(i32, notice.tick, .little);
                try w.writeByte(@backingInt(notice.kind));
                try writeCallSign(&w, &notice.name);
            },
            .chat_request => |request| {
                try w.writeByte(@backingInt(std.meta.activeTag(request.to)));
                if (request.to == .private) {
                    try w.writeByte(request.to.private.slot);
                    try w.writeInt(u64, request.to.private.generation, .little);
                }
                try writeChat(&w, &request.text);
            },
            .comms_choice => |choice| {
                if (!engine.game.radio.menu.forHost(choice.page) or choice.addressed < engine.game.radio.menu.picked) return error.InvalidCommsChoice;
                try w.writeInt(i16, @backingInt(choice.page), .little);
                try w.writeInt(i16, choice.addressed, .little);
                try w.writeInt(u32, choice.reuse, .little);
            },
            .attack_my_target, .back_off, .help_me_out => |request| try request.write(&w),
            .chat_line => |line| {
                try w.writeByte(@backingInt(line.scope));
                try w.writeByte(line.sender);
                try writeCallSign(&w, &line.name);
                try writeChat(&w, &line.text);
            },
            .wreck => |wreck| {
                try w.writeByte(@intCast(wreck.pilot.participant.slot));
                try w.writeInt(u64, wreck.pilot.participant.generation, .little);
                try w.writeInt(u32, wreck.pilot.ship.reuse, .little);
                try w.writeByte(@backingInt(wreck.fighter));
                try w.writeInt(i32, wreck.tick, .little);
                try writePlace(&w, wreck.motion.place);
                try writePosition(&w, wreck.motion.velocity);
            },
        }
        return w.buffered();
    }

    /// `encode` for a view, which always fits `buffer`, a datagram's `capacity`. Where the
    /// whole view doesn't, because pilots' ships spin out (`Ship.spin_size`), it goes without
    /// the pilot's private readings, the weapons and the power-up held, which the next view
    /// that fits brings again. Every ship still travels.
    pub fn encodeView(message: Message, buffer: *[capacity]u8) ![]const u8 {
        return message.encode(buffer) catch |err| switch (err) {
            error.WriteFailed => {
                var bare = message;
                switch (bare) {
                    .view, .finished, .campaign_result => |*view| {
                        view.weapons = null;
                        view.power = null;
                    },
                    else => return err,
                }
                return bare.encode(buffer);
            },
            else => return err,
        };
    }

    pub fn decode(bytes: []const u8) !Message {
        if (bytes.len > capacity) return error.MessageTooLarge;
        var r = std.Io.Reader.fixed(bytes);
        const tag = try r.takeEnum(std.meta.Tag(Message), .little);
        const message: Message = switch (tag) {
            .req_game_index, .wrong_protocol => pair: {
                const protocol = try r.takeInt(u16, .little);
                const length = try r.takeByte();
                if (length == 0 or length > max_release) return error.InvalidVersion;
                const release = try r.take(length);
                for (release) |byte| if (!std.ascii.isPrint(byte)) return error.InvalidVersion;
                const session: ?[16]u8 = if (tag == .req_game_index and r.bufferedLen() != 0) (try r.take(16))[0..16].* else null;
                const peer: Version = .{ .protocol = protocol, .release = release, .session = session };
                break :pair if (tag == .req_game_index) .{ .req_game_index = peer } else .{ .wrong_protocol = peer };
            },
            .set_player => .{ .set_player = .{ .admission = try readAdmission(&r), .arena_floor = try r.takeInt(u32, .little) } },
            .campaign_seat => .{ .campaign_seat = try readAdmission(&r) },
            .input => input: {
                var input: Input = .{
                    .sequence = try r.takeInt(u32, .little),
                    .arena_floor = try r.takeInt(u32, .little),
                    .tick = switch (try r.takeByte()) {
                        0 => null,
                        1 => try r.takeInt(i32, .little),
                        else => return error.InvalidInput,
                    },
                    .command = undefined,
                };
                input.earlier_count = try r.takeByte();
                if (input.earlier_count > Input.max_earlier) return error.InvalidInput;
                for (input.earlier[0..input.earlier_count]) |*flown| flown.* = .{
                    .tick = try r.takeInt(i32, .little),
                    .command = try flight_input.read(&r),
                    .step = try readStep(&r),
                };
                input.command = try flight_input.read(&r);
                input.step = try readStep(&r);
                // Only an input with a tick can be told from its repeat, so only it may carry presses.
                if (input.tick == null and input.step.pressed()) return error.InvalidInput;
                for (&input.mirror_acks) |*serial| serial.* = try r.takeInt(u16, .little);
                input.mirror_lost = switch (try r.takeByte()) {
                    0 => null,
                    1 => try r.takeByte(),
                    else => return error.InvalidInput,
                };
                input.fire_for = if (r.bufferedLen() == 0) null else try r.takeInt(u32, .little);
                break :input .{ .input = input };
            },
            .view, .finished, .campaign_result => snapshot: {
                const tick = try r.takeInt(u32, .little);
                const clock = try r.takeInt(i32, .little);
                const session_mode = try readMode(&r);
                var view: Snapshot = .{ .tick = tick, .clock = clock, .scenario = session_mode.scenario, .ships = @splat(null) };
                view.pilot_pages = try r.takeByte();
                if (view.pilot_pages > max_pilot_pages or (session_mode.mission and view.pilot_pages != 0))
                    return error.InvalidSnapshot;
                try readShips(&r, view.ships[0..inline_pilots], session_mode);
                if (view.scenario) |scenario| view.teams = try readTeams(&r, scenario);
                const objectives = try r.takeEnum(std.meta.Tag(Objectives), .little);
                if (!acceptsObjectives(view.scenario, objectives)) return error.InvalidSnapshot;
                view.objectives = switch (objectives) {
                    .none => .none,
                    .six_beacons => objectives: {
                        var beacons: [beacon_count]Beacon = undefined;
                        for (&beacons) |*beacon| beacon.* = try readBeacon(&r);
                        break :objectives .{ .six_beacons = beacons };
                    },
                    .dark_reign => objectives: {
                        var mode: DarkReign = .{ .relay = try readBeacon(&r), .yaw = try r.takeInt(i16, .little) };
                        const target = try r.takeByte();
                        if (target != slots) {
                            if (mode.relay == .carried and mode.relay.carried == target) return error.InvalidSnapshot;
                            const step = try r.takeByte();
                            if (step > @backingInt(engine.game.aiioncan.Step.destroy)) return error.InvalidSnapshot;
                            mode.shot = .{ .target = target, .step = @fromBackingInt(@intCast(step)), .elapsed = try r.takeInt(u16, .little) };
                        }
                        break :objectives .{ .dark_reign = mode };
                    },
                    .tag_bomb => objectives: {
                        const slot = try r.takeByte();
                        if (slot == slots) break :objectives .{ .tag_bomb = null };
                        const remaining = try r.takeInt(u16, .little);
                        if (remaining > engine.game.deathmatch.tag_bomb.fuse)
                            return error.InvalidSnapshot;
                        break :objectives .{ .tag_bomb = .{ .carrier = slot, .remaining = remaining } };
                    },
                    .hunt_the_shadow => shadow: {
                        const slot = try r.takeByte();
                        if (slot == slots) break :shadow .{ .hunt_the_shadow = null };
                        break :shadow .{ .hunt_the_shadow = slot };
                    },
                    .vampires => .{ .vampires = .{ .mask = try r.takeByte() } },
                };
                try view.checkObjectivePilots(false);
                if (view.scenario != null) try readPower(&r, &view);
                if (view.scenario == .nuclear_threat) view.blast = try Blast.read(&r, view.tick);
                if (session_mode.mission) {
                    if (view.objectives != .none) return error.InvalidMissionView;
                    view.mission = try .read(&r);
                    if (view.mission.?.lead) |lead| if (view.ships[lead] == null) return error.InvalidMissionView;
                    for (view.ships[view.mission.?.pilot_slots..]) |ship| {
                        if (ship != null) return error.InvalidMissionView;
                    }
                }
                view.weapons = switch (try r.takeByte()) {
                    0 => null,
                    1 => try ordnance.Status.read(&r),
                    else => return error.InvalidSnapshot,
                };
                break :snapshot switch (tag) {
                    .view => .{ .view = view },
                    .finished => .{ .finished = view },
                    .campaign_result => result: {
                        if (view.mission == null) return error.InvalidDebrief;
                        view.campaign_checkpoint = try .read(&r);
                        break :result .{ .campaign_result = view };
                    },
                    else => unreachable,
                };
            },
            .leave => .leave,
            .received_final => .{ .received_final = try r.takeInt(u32, .little) },
            .campaign_end => .{ .campaign_end = try r.takeInt(u32, .little) },
            .i_am_dead => .{ .i_am_dead = try r.takeInt(u32, .little) },
            .campaign_movie => .{ .campaign_movie = try r.takeInt(u32, .little) },
            .campaign_movie_done => .{ .campaign_movie_done = try r.takeInt(u32, .little) },
            .flight_ready => .{ .flight_ready = try r.takeInt(u32, .little) },
            .own_flight => .{ .own_flight = try readOwnFlight(&r) },
            .commands => .{ .commands = try readCommands(&r) },
            .flight_press => presses: {
                const value: flight_input.Presses = @bitCast(try r.takeByte());
                if (value.reserved != 0 or !value.any()) return error.InvalidFlightInput;
                break :presses .{ .flight_press = value };
            },
            .roster => roster: {
                const mode = try readMode(&r);
                var view: Roster = .{ .lobby = mode.scenario, .mission = if (mode.mission) try campaign.readMissionNumber(&r) else null };
                switch (@as(Roster.Phase, @fromBackingInt(try r.takeByte()))) {
                    .running => {},
                    .paused => view.paused = true,
                    .briefing => view.briefing = true,
                    .loading => {
                        view.loading = true;
                        view.loaded.mask = try r.takeByte();
                    },
                    _ => return error.InvalidRoster,
                }
                if ((view.paused or view.loading) and (view.lobby != null or view.mission != null)) return error.InvalidRoster;
                if (view.briefing and view.mission == null) return error.InvalidRoster;
                view.limit = try r.takeByte();
                const limit: u8 = if (view.mission != null) cooperative_slots else slots;
                if (view.limit < 2 or view.limit > limit) return error.InvalidRoster;
                const ready = try r.takeByte();
                if (ready >= @as(u16, 1) << @as(u4, @intCast(@min(view.limit, cooperative_slots))) or
                    (ready != 0 and view.mission == null)) return error.InvalidRoster;
                view.ready.mask = @intCast(ready);
                view.arena_floor = try r.takeInt(u32, .little);
                const flags: RosterFlags = @bitCast(try r.takeByte());
                if (flags.reserved != 0 or (view.mission != null and (flags.ai_turrets or flags.no_player_targeting))) return error.InvalidRoster;
                view.dedicated = flags.dedicated;
                view.teams = flags.teams;
                view.options = .{ .ai_turrets = flags.ai_turrets, .target_players = !flags.no_player_targeting };
                if (view.teams and (view.mission != null or (view.lobby != null and view.lobby.?.record().teams == .none))) return error.InvalidRoster;
                for (&view.pilots, 0..) |*entry, slot| {
                    const generation = try r.takeInt(u64, .little);
                    if (generation == 0) {
                        if (slot < cooperative_slots and view.ready.isSet(slot)) return error.InvalidRoster;
                        continue;
                    }
                    if (slot >= view.limit) return error.InvalidRoster;
                    entry.* = .{
                        .generation = generation,
                        .name = try readCallSign(&r),
                        .team = if (view.teams) try readTeam(&r) else .first,
                    };
                }
                if (view.paused and view.pilots[0] == null) return error.InvalidRoster;
                break :roster .{ .roster = view };
            },
            .call_sign => .{ .call_sign = try readCallSign(&r) },
            .ready_to_start => .{ .ready_to_start = switch (try r.takeByte()) {
                0 => false,
                1 => true,
                else => return error.InvalidRoster,
            } },
            .send_player_ship => .{ .send_player_ship = try r.takeEnum(Fighter, .little) },
            .set_team_colour => .{ .set_team_colour = try readTeam(&r) },
            .scenery => .{ .scenery = try .read(&r) },
            .pilot_page => .{ .pilot_page = try .read(&r) },
            .debrief => .{ .debrief = try .read(&r) },
            .debrief_choice => .{ .debrief_choice = .{
                .tick = try r.takeInt(u32, .little),
                .action = try r.takeEnum(campaign.Crew.Choice, .little),
            } },
            .campaign_next => .{ .campaign_next = .{
                .after = try r.takeInt(u32, .little),
                .number = try campaign.readMissionNumber(&r),
                .second_part = switch (try r.takeByte()) {
                    0 => false,
                    1 => true,
                    else => return error.InvalidMissionView,
                },
            } },
            .campaign_line => .{ .campaign_line = try .read(&r) },
            .hit_feedback => .{ .hit_feedback = try .read(&r) },
            .gates_page => .{ .gates_page = try GatesPage.read(&r) },
            .jump_page => .{ .jump_page = try JumpPage.read(&r) },
            .mission_music => .{ .mission_music = try .read(&r) },
            .briefed => ready: {
                const kills = try r.takeInt(i32, .little);
                if (kills < 0) return error.InvalidKills;
                if (r.bufferedLen() == 0) break :ready .{ .briefed = .{ .kills = kills } };
                var fit: CampaignLoadout = .{ .ship = try r.takeEnum(Fighter, .little), .racks = undefined };
                for (&fit.racks) |*rack| rack.* = @fromBackingInt(try r.takeInt(i16, .little));
                if (!fit.valid()) return error.InvalidCampaignLoadout;
                break :ready .{ .briefed = .{ .kills = kills, .loadout = fit } };
            },
            .beacon_notice => notice: {
                const slot = try r.takeByte();
                const generation = try r.takeInt(u64, .little);
                const tick = try r.takeInt(i32, .little);
                const kind = try r.takeEnum(engine.game.deathmatch.six_beacons.Notice.Kind, .little);
                if (slot >= slots or generation == 0 or tick < 0) return error.InvalidBeaconNotice;
                break :notice .{ .beacon_notice = .{ .event = .{ .pilot = .{ .slot = slot, .generation = generation }, .tick = tick, .kind = kind }, .name = try readCallSign(&r) } };
            },
            .tag_bomb_notice => .{ .tag_bomb_notice = try .read(&r) },
            .shadow_notice => .{ .shadow_notice = try .read(&r) },
            .uber_kill => .{ .uber_kill = try .read(&r) },
            .vampires_notice => .{ .vampires_notice = try .read(&r) },
            .combat => .{ .combat = try readCombat(&r) },
            .weapon_order => .{ .weapon_order = try ordnance.readOrder(&r, engine.game.gameobj.max_objects) },
            .projectiles => .{ .projectiles = try ordnance.Page.read(&r) },
            .mirror => .{ .mirror = try r.take(r.bufferedLen()) },
            .jump_out_req => .{ .jump_out_req = .{ .view_tick = try r.takeInt(u32, .little), .reuse = try r.takeInt(u32, .little) } },
            .landing => .{ .landing = .{ .view_tick = try r.takeInt(u32, .little), .reuse = try r.takeInt(u32, .little) } },
            .player_ejected => .{ .player_ejected = .{ .view_tick = try r.takeInt(u32, .little), .reuse = try r.takeInt(u32, .little) } },
            .pilot_notice => notice: {
                const slot = try r.takeByte();
                const generation = try r.takeInt(u64, .little);
                const tick = try r.takeInt(i32, .little);
                if (slot >= slots or generation == 0 or tick < 0) return error.InvalidPilotNotice;
                break :notice .{ .pilot_notice = .{
                    .pilot = .{ .slot = slot, .generation = generation },
                    .tick = tick,
                    .kind = try r.takeEnum(PilotNotice.Kind, .little),
                    .name = try readCallSign(&r),
                } };
            },
            .chat_request => request: {
                const scope = try r.takeEnum(ChatScope, .little);
                const to: @FieldType(ChatRequest, "to") = switch (scope) {
                    .lobby => .lobby,
                    .flight => .flight,
                    .private => private: {
                        const slot = try r.takeByte();
                        const generation = try r.takeInt(u64, .little);
                        if (slot >= slots or generation == 0) return error.InvalidChat;
                        break :private .{ .private = .{ .slot = slot, .generation = generation } };
                    },
                };
                break :request .{ .chat_request = .{ .to = to, .text = try readChat(&r) } };
            },
            .comms_choice => choice: {
                const page = std.enums.fromInt(engine.game.radio.menu.Page, try r.takeInt(i16, .little)) orelse return error.InvalidCommsChoice;
                const addressed = try r.takeInt(i16, .little);
                if (!engine.game.radio.menu.forHost(page) or addressed < engine.game.radio.menu.picked or addressed >= engine.game.gameobj.max_objects) return error.InvalidCommsChoice;
                break :choice .{ .comms_choice = .{ .page = page, .addressed = addressed, .reuse = try r.takeInt(u32, .little) } };
            },
            .attack_my_target => .{ .attack_my_target = try PilotRequest.read(&r) },
            .back_off => .{ .back_off = try PilotRequest.read(&r) },
            .help_me_out => .{ .help_me_out = try PilotRequest.read(&r) },
            .chat_line => line: {
                const scope = try r.takeEnum(ChatScope, .little);
                const sender = try r.takeByte();
                if (sender >= slots) return error.InvalidChat;
                break :line .{ .chat_line = .{
                    .scope = scope,
                    .sender = sender,
                    .name = try readCallSign(&r),
                    .text = try readChat(&r),
                } };
            },
            .wreck => wreck: {
                const slot = try r.takeByte();
                const generation = try r.takeInt(u64, .little);
                const reuse = try r.takeInt(u32, .little);
                const fighter = try r.takeEnum(Fighter, .little);
                const tick = try r.takeInt(i32, .little);
                const place = try readPlace(&r);
                const velocity = try readPosition(&r);
                if (slot >= slots or generation == 0 or tick < 0 or !std.math.isFinite(math.lengthSquared(place.position)) or
                    !std.math.isFinite(math.lengthSquared(velocity))) return error.InvalidWreck;
                break :wreck .{ .wreck = .{
                    .pilot = .{ .participant = .{ .slot = slot, .generation = generation }, .ship = .{ .slot = slot, .reuse = reuse } },
                    .fighter = fighter,
                    .tick = tick,
                    .motion = .{ .place = place, .velocity = velocity },
                } };
            },
        };
        if (r.bufferedLen() != 0) return error.TrailingData;
        return message;
    }
};

test "campaign views name a present lead and carry the mission's readiness" {
    var view: Snapshot = .{
        .tick = 24,
        .ships = @splat(null),
        .mission = .{ .number = engine.game.gameflow.first_mission, .pilot_slots = 4, .lead = 3, .travel = .{ .warp = true } },
    };
    view.ships[3] = .{ .generation = 7, .reuse = 3, .position = @splat(0) };
    var bytes: [capacity]u8 = undefined;
    const encoded = try (Message{ .view = view }).encode(&bytes);
    try std.testing.expectEqualDeep(view, (try Message.decode(encoded)).view);
    view.mission.?.lead = 0;
    try std.testing.expectError(error.InvalidMissionView, Message.decode(try (Message{ .view = view }).encode(&bytes)));
    view.mission.?.lead = 3;
    view.ships[4] = .{ .generation = 8, .position = @splat(0) };
    try std.testing.expectError(error.InvalidMissionView, Message.decode(try (Message{ .view = view }).encode(&bytes)));
}

test "only the reliable campaign result carries the shared checkpoint" {
    var view: Snapshot = .{
        .tick = 24,
        .ships = @splat(null),
        .mission = .{ .number = 1, .pilot_slots = 1, .lead = 0 },
    };
    view.ships[0] = .{ .generation = 9, .position = @splat(0) };
    const variables: engine.vm.Variables = .{ .reliant_alive = 1, .warp_gate_alive = 3 };
    const wingmen: engine.game.pilots.Wingmen = .{};
    view.campaign_checkpoint = .capture(&variables, &wingmen);
    view.campaign_checkpoint.?.rescues.set(1, "Viper", 2);
    var buffer: [capacity]u8 = undefined;
    const result = try (Message{ .campaign_result = view }).encode(&buffer);
    try std.testing.expectEqualDeep(view, (try Message.decode(result)).campaign_result);
    try std.testing.expectError(error.EndOfStream, Message.decode(result[0 .. result.len - 1]));
    const regular_view = try (Message{ .view = view }).encode(&buffer);
    try std.testing.expectEqual(null, (try Message.decode(regular_view)).view.campaign_checkpoint);
}

test "the split campaign leg and in-flight movie use reliable phase records" {
    var buffer: [capacity]u8 = undefined;
    const phase: Message = .{ .campaign_next = .{ .after = 282, .number = 25, .second_part = true } };
    try std.testing.expectEqualDeep(phase, try Message.decode(try phase.encode(&buffer)));
    const movie: Message = .{ .campaign_movie = 294 };
    try std.testing.expectEqualDeep(movie, try Message.decode(try movie.encode(&buffer)));
    const ack: Message = .{ .campaign_movie_done = 294 };
    try std.testing.expectEqualDeep(ack, try Message.decode(try ack.encode(&buffer)));

    var view: Snapshot = .{ .tick = 284, .ships = @splat(null), .mission = .{ .number = 25, .pilot_slots = 2, .lead = 0, .second_part = true, .rescues = 2 } };
    view.ships[0] = .{ .generation = 9, .position = @splat(0), .kamov = true };
    view.ships[1] = .{ .generation = 10, .position = @splat(0), .fighter = .tempest, .twin = true, .side = .neutral };
    try std.testing.expectEqual(engine.game.gameobj.Type.of(.t_tempest), view.ships[1].?.kind());
    const snapshot: Message = .{ .view = view };
    try std.testing.expectEqualDeep(view, (try Message.decode(try snapshot.encode(&buffer))).view);
}

test "a pilot brings its kills from the briefing, with or without a loadout" {
    var buffer: [capacity]u8 = undefined;
    const fit: CampaignLoadout = .{ .ship = .predator, .racks = @splat(.of(.none)) };
    for ([_]?CampaignLoadout{ null, fit }) |loadout| {
        const sent: Message = .{ .briefed = .{ .kills = 17, .loadout = loadout } };
        try std.testing.expectEqualDeep(sent, try Message.decode(try sent.encode(&buffer)));
    }
    const tables = engine.interface.loadout.tables;
    for (std.enums.values(Fighter)) |ship| for (std.enums.values(tables.Missile)) |missile| {
        var racks: engine.game.create.Racks = @splat(.of(.none));
        racks[0] = missile.missileType();
        const later: Message = .{ .briefed = .{ .loadout = .{ .ship = ship, .racks = racks } } };
        if (missile.offeredAt(engine.game.gameflow.last_tier))
            try std.testing.expectEqualDeep(later, try Message.decode(try later.encode(&buffer)))
        else
            try std.testing.expectError(error.InvalidCampaignLoadout, Message.decode(try later.encode(&buffer)));
    };
    const less: Message = .{ .briefed = .{ .kills = -1 } };
    try std.testing.expectError(error.InvalidKills, Message.decode(try less.encode(&buffer)));
}

test "versions compare by protocol and snapshots retain slot identities" {
    var buffer: [capacity]u8 = undefined;
    const local: Message = .{ .req_game_index = .{ .protocol = revision, .release = "1.0.1" } };
    try std.testing.expect((try Message.decode(try local.encode(&buffer))).req_game_index.compatible());
    const old: Message = .{ .req_game_index = .{ .protocol = revision - 1, .release = "next" } };
    try std.testing.expect(!(try Message.decode(try old.encode(&buffer))).req_game_index.compatible());
    const listing: Message = .{ .req_game_index = .{ .protocol = revision, .release = "1.0.1", .session = @splat(9) } };
    try std.testing.expectEqualDeep(listing.req_game_index.session, (try Message.decode(try listing.encode(&buffer))).req_game_index.session);
    var view: Message = .{ .view = .{ .tick = 12, .ships = @splat(null) } };
    view.view.ships[0] = .{
        .generation = 4,
        .position = .{ 1, 2, 3 },
        .angles = .{ -1234, 5, 678 },
        .speed = 37.5,
        .throttle = engine.game.motion.afterburner_throttle,
        .fuel = 650,
    };
    const bytes = try view.encode(&buffer);
    try std.testing.expectEqualDeep(view, try Message.decode(bytes));
    try std.testing.expectError(error.EndOfStream, Message.decode(bytes[0 .. bytes.len - 1]));
}

test "co-op lobby readiness round-trips and requires a present seat" {
    var buffer: [capacity]u8 = undefined;
    var message: Message = .{ .roster = .{ .mission = 1, .limit = cooperative_slots } };
    message.roster.pilots[2] = .{ .generation = 13, .name = lobbyName("Viper") };
    message.roster.ready.set(2);
    const decoded = (try Message.decode(try message.encode(&buffer))).roster;
    try std.testing.expect(decoded.ready.isSet(2));
    message.roster.briefing = true;
    try std.testing.expectEqual(message.roster, (try Message.decode(try message.encode(&buffer))).roster);
    message.roster.ready.set(1);
    try std.testing.expectError(error.InvalidRoster, Message.decode(try message.encode(&buffer)));
    const click: Message = .{ .ready_to_start = true };
    try std.testing.expect((try Message.decode(try click.encode(&buffer))).ready_to_start);
}

test "a fighter breakup retains the destroyed ship even after a slot is reused" {
    var buffer: [capacity]u8 = undefined;
    const expected: Wreck = .{
        .pilot = .{ .participant = .{ .slot = 1, .generation = 9 }, .ship = .{ .slot = 1, .reuse = 27 } },
        .fighter = .shroud,
        .tick = 320,
        .motion = .{ .place = .{ .position = .{ 10, 20, 30 } }, .velocity = .{ 0, 0, 45 } },
    };
    const message: Message = .{ .wreck = expected };
    const bytes = try message.encode(&buffer);
    const decoded = (try Message.decode(bytes)).wreck;
    try std.testing.expectEqualDeep(expected, decoded);
    buffer[1] = slots;
    try std.testing.expectError(error.InvalidWreck, Message.decode(bytes));
}

test "pilot notices retain the callsign of the admission that left" {
    var buffer: [capacity]u8 = undefined;
    const notice: PilotNotice = .{ .pilot = .{ .slot = 2, .generation = 17 }, .tick = 125, .kind = .left_flight, .name = lobbyName("Raven") };
    const decoded = (try Message.decode(try (Message{ .pilot_notice = notice }).encode(&buffer))).pilot_notice;
    try std.testing.expectEqual(notice.pilot, decoded.pilot);
    try std.testing.expectEqual(notice.kind, decoded.kind);
    try std.testing.expectEqual(notice.tick, decoded.tick);
    try std.testing.expectEqualStrings(notice.name.slice(), decoded.name.slice());
}

test "input sequence accepts fresh commands across a wrap" {
    const input: Input = .{ .sequence = 0, .command = .{} };
    try std.testing.expect(input.follows(null));
    try std.testing.expect(input.follows(std.math.maxInt(u32)));
    try std.testing.expect(!input.follows(0));
    try std.testing.expect(!input.follows(1));
}

test "held primary input names one ship and adds no bytes when released" {
    var buffer: [capacity]u8 = undefined;
    var message: Message = .{ .input = .{ .sequence = 17, .command = .{} } };
    const released = (try message.encode(&buffer)).len;
    message.input.fire_for = 48;
    const held = try message.encode(&buffer);
    try std.testing.expectEqual(released + @sizeOf(u32), held.len);
    try std.testing.expectEqualDeep(message, try Message.decode(held));
    try std.testing.expectError(error.EndOfStream, Message.decode(held[0 .. held.len - 1]));
}

test "combat batches carry visual effects with bounded counts and pool indices" {
    var buffer: [capacity]u8 = undefined;
    var effects: Combat = .{ .count = 5 };
    effects.entries[0..5].* = .{
        .{ .shot = .{ .index = 4, .owner = slots, .kind = .turret_lasers, .fired_at = 84, .dies_at = 124, .origin = .{ 1, 2, 3 }, .velocity = .{ 0, 0, 1 } } },
        .{ .impact = .{ .shot = 4, .fired_at = 84, .target = .{ .slot = 2, .reuse = 7 }, .at = .{ 1, 2, 20 }, .kind = .shield } },
        .{ .nova = .{ .owner = .{ .slot = 2, .reuse = 7 }, .charge = 0.75, .fired_at = 85 } },
        .{ .wall = .{ .at = .{ 100, 200, 300 }, .inward = .{ 1, 0, 0 }, .started = 86, .flare = true, .shot = .{ .index = 8, .fired_at = 82 } } },
        .{ .knock = .{ .target = .{ .slot = 3, .reuse = 9 }, .at = .{ 5, 6, 7 } } },
    };
    const content = try (Message{ .combat = effects }).encode(&buffer);
    const decoded = (try Message.decode(content)).combat;
    try std.testing.expectEqualDeep(effects.items(), decoded.items());
    effects.entries[0].shot.owner = engine.game.gameobj.max_objects;
    try std.testing.expectError(error.InvalidCombat, Message.decode(try (Message{ .combat = effects }).encode(&buffer)));
    effects.entries[0].shot.owner = 0;
    effects.entries[0].shot.index = guns.max_bullets;
    try std.testing.expectError(error.InvalidCombat, Message.decode(try (Message{ .combat = effects }).encode(&buffer)));
    try std.testing.expectError(error.InvalidCombat, Message.decode(&.{ @backingInt(std.meta.Tag(Message).combat), 0, 0, 0, 0, Combat.max + 1 }));
}

test "a lobby preserves occupied slots and treats callsigns as bounded display text" {
    const host_name = lobbyName("  Falcon\x00  ");
    const guest_name = lobbyName("\xc9toile");
    var message: Message = .{ .roster = .{ .lobby = .asteroid_field, .dedicated = true } };
    message.roster.pilots[0] = .{ .generation = 1, .name = host_name };
    message.roster.pilots[2] = .{ .generation = 4, .name = guest_name };
    var buffer: [capacity]u8 = undefined;
    const decoded = (try Message.decode(try message.encode(&buffer))).roster;
    try std.testing.expectEqual(.asteroid_field, decoded.lobby);
    try std.testing.expect(decoded.dedicated);
    try std.testing.expectEqualStrings("Falcon", decoded.pilots[0].?.name.slice());
    try std.testing.expectEqual(null, decoded.pilots[1]);
    try std.testing.expectEqual(4, decoded.pilots[2].?.generation);
    try std.testing.expectEqualStrings("\xc9toile", decoded.pilots[2].?.name.slice());
    const call_sign = @backingInt(std.meta.Tag(Message).call_sign);
    try std.testing.expectError(error.InvalidCallSign, Message.decode(&.{ call_sign, 32 }));
    try std.testing.expectError(error.InvalidCallSign, Message.decode(&.{ call_sign, 1, '\n' }));
    try std.testing.expectError(error.InvalidScenario, Message.decode(&.{ @backingInt(std.meta.Tag(Message).roster), 255 }));
}

test "fighter choices and reliable beacon notices have bounded wire fields" {
    var buffer: [capacity]u8 = undefined;
    const select: Message = .{ .send_player_ship = .shroud };
    try std.testing.expectEqual(.shroud, (try Message.decode(try select.encode(&buffer))).send_player_ship);
    try std.testing.expectError(error.InvalidEnumTag, Message.decode(&.{ @backingInt(std.meta.Tag(Message).send_player_ship), 255 }));
    const sent: Message = .{ .beacon_notice = .{
        .event = .{ .pilot = .{ .slot = 1, .generation = 3 }, .tick = 120, .kind = .triggered },
        .name = lobbyName("Viper"),
    } };
    const received = (try Message.decode(try sent.encode(&buffer))).beacon_notice;
    try std.testing.expectEqual(sent.beacon_notice.event, received.event);
    try std.testing.expectEqualStrings("Viper", received.name.slice());
}

test "a final receipt names the applied tick" {
    var buffer: [capacity]u8 = undefined;
    const receipt: Message = .{ .received_final = 175 };
    try std.testing.expectEqualDeep(receipt, try Message.decode(try receipt.encode(&buffer)));
}

test "flight updates fit the direct-IP payload budget" {
    // The command, a byte for the step's presses and trigger, and what the client holds of the
    // mission's objects.
    const input_bytes = 41;
    // A fighter byte and a ship reuse count distinguish a respawn from a new admission.
    const full_snapshot_bytes = 13 + 113 * inline_pilots;
    const objective_snapshot_budget = full_snapshot_bytes + 79;
    var buffer: [capacity]u8 = undefined;
    const input: Message = .{ .input = .{ .sequence = 1, .command = .{
        .steering = .{ .axes = .{ 0.2, -0.5, 0.8 } },
        .throttle = .{ .axis = 0.75 },
        .strafe = .positive,
        .afterburner = true,
    } } };
    const view: Message = .{ .view = .{
        .tick = 1,
        .ships = @splat(.{ .generation = 1, .position = .{ 1, 2, 3 } }),
    } };
    const encoded = try input.encode(&buffer);
    try std.testing.expectEqual(input_bytes, encoded.len);
    try std.testing.expectEqualDeep(input, try Message.decode(encoded));
    // With every earlier step it may send again, an input still fits a datagram.
    var longest = input;
    longest.input.tick = 400;
    longest.input.fire_for = 3;
    longest.input.earlier = @splat(.{ .tick = 396, .command = input.input.command });
    longest.input.earlier_count = Input.max_earlier;
    try std.testing.expect((try longest.encode(&buffer)).len <= (1 + Input.max_earlier) * input_bytes);
    try std.testing.expectEqual(full_snapshot_bytes, (try view.encode(&buffer)).len);
    var with_objectives = view;
    with_objectives.view.objectives = .{ .six_beacons = @splat(.{ .loose = .{ 1, 2, 3 } }) };
    try std.testing.expect((try with_objectives.encode(&buffer)).len <= objective_snapshot_budget);
}

test "stock team scores and a new lobby preserve the round boundary" {
    var buffer: [capacity]u8 = undefined;
    const admitted: Message = .{ .set_player = .{ .admission = .{ .slot = 0, .generation = 3 }, .arena_floor = 155 } };
    try std.testing.expectEqualDeep(admitted, try Message.decode(try admitted.encode(&buffer)));
    var roster: Message = .{ .roster = .{
        .lobby = .dark_reign,
        .teams = true,
        .arena_floor = 155,
        .options = .{ .ai_turrets = true, .target_players = false },
    } };
    roster.roster.pilots[0] = .{ .generation = 3, .team = .fourth };
    try std.testing.expectEqualDeep(roster, try Message.decode(try roster.encode(&buffer)));
    roster.roster.lobby = .vampires;
    try std.testing.expectError(error.InvalidRoster, Message.decode(try roster.encode(&buffer)));

    var scores: Teams = .initFill(.{});
    scores.set(.fourth, .{ .kills = 3, .deaths = 1 });
    const view: Message = .{ .view = .{
        .tick = 156,
        .scenario = .dark_reign,
        .ships = @splat(.{ .generation = 3, .position = @splat(0), .targetable = false, .respawn = 300 }),
        .objectives = .{ .dark_reign = .{ .relay = .{ .carried = 0 }, .yaw = 0 } },
        .teams = scores,
    } };
    try std.testing.expectEqualDeep(view, try Message.decode(try view.encode(&buffer)));
}

test "pilot continuation datagrams retain every ship in a twenty-four pilot view" {
    const count = PilotPage.width * (PilotPage.max_extra + 1);
    var ships: [count]?Ship = @splat(null);
    for (1..PilotPage.max_extra + 1) |number| {
        var page: PilotPage = .{ .tick = 42, .number = @intCast(number), .scenario = .asteroid_field };
        for (&page.ships, page.first()..) |*ship, slot| ship.* = .{
            .generation = slot + 1,
            .reuse = @intCast(slot),
            .position = .{ 1, 2, 3 },
            .cloaked = true,
            .jumping = slot % 2 == 0,
        };
        var buffer: [PilotPage.capacity]u8 = undefined;
        const bytes = try (Message{ .pilot_page = page }).encode(&buffer);
        try std.testing.expectEqual(PilotPage.capacity, bytes.len);
        const received = (try Message.decode(bytes)).pilot_page;
        try std.testing.expectEqualDeep(page, received);
        try received.apply(&ships);
        try std.testing.expectError(error.InvalidPilotPage, received.apply(ships[0 .. received.first() + 1]));
    }
    for (ships[PilotPage.width..], PilotPage.width..) |ship, slot| {
        try std.testing.expectEqual(slot + 1, ship.?.generation);
    }
}

test "the objective view fits one packet and a carrier needs a current ship" {
    var buffer: [capacity]u8 = undefined;
    var view: Message = .{ .view = .{
        .tick = 3,
        .scenario = .nuclear_threat,
        .ships = @splat(.{ .generation = 2, .position = @splat(0), .respawn = 289, .ping_ms = 72 }),
        .objectives = .{ .six_beacons = @splat(.{ .loose = .{ 2, 3, 4 } }) },
        .blast = .{ .owner = 1, .started = 6, .size = 2200, .position = .{ 8, 9, 10 }, .angles = .{ 4, -5, 6 } },
        .pickups = 0b101,
        .power = .{ .kind = .mine, .since = 2 },
    } };
    const full = try view.encode(&buffer);
    try std.testing.expectEqual(beacon_snapshot_capacity, full.len);
    try std.testing.expectEqualDeep(view, try Message.decode(full));
    view.view.objectives.six_beacons[0] = .{ .carried = 1 };
    try std.testing.expectEqualDeep(view, try Message.decode(try view.encode(&buffer)));
    view.view.ships[1] = null;
    try std.testing.expectError(error.InvalidBeaconCarrier, Message.decode(try view.encode(&buffer)));
}

test "ship angles round-trip the host orientation" {
    const facing = math.fromAngles(0.42, -0.91, 2.1);
    var ship: Ship = .{ .generation = 1, .position = @splat(0) };
    ship.face(facing);
    for (facing, ship.orientationMatrix()) |expected, actual| {
        try std.testing.expectApproxEqAbs(expected, actual, 0.0002);
    }
}

test "asteroid views include the stock mode and keep absent rock slots" {
    var buffer: [capacity]u8 = undefined;
    var view: Snapshot = .{ .tick = 7, .scenario = .asteroid_field, .ships = @splat(null) };
    view.pickups = 0b1011;
    view.power = .{ .kind = .missile, .since = 1 };
    const bytes = try (Message{ .view = view }).encode(&buffer);
    try std.testing.expectEqualDeep(view, (try Message.decode(bytes)).view);
    try std.testing.expectError(error.EndOfStream, Message.decode(bytes[0 .. bytes.len - 1]));

    var scenery: Scenery = .{ .tick = view.tick, .scenario = .asteroid_field, .rocks = .{ .count = Rocks.asteroid_max } };
    @memset(scenery.rocks.angles[0..Rocks.asteroid_max], .{ 123, 456, -789 });
    scenery.rocks.angles[1] = null;
    scenery.mines[powerups.mine_count - 1] = .{ .position = .{ 100, 200, -300 }, .angles = .{ 10, -15, 20 }, .reuse = 19 };
    try std.testing.expectEqualDeep(scenery, (try Message.decode(try (Message{ .scenery = scenery }).encode(&buffer))).scenery);
}

test "a view too large for a datagram goes without its private readings, and keeps every ship" {
    var buffer: [capacity]u8 = undefined;
    const spin: engine.game.aiexplode.Spin = .{ .left = 300, .trail = 40, .turn = .{ 100, -200, 300 } };
    const ship: Ship = .{ .generation = 1, .position = @splat(0), .dying = true, .spin = spin, .cloaked = true, .ping_ms = 40 };
    // The fullest private readings: every missile entry, and a lock held.
    var weapons: ordnance.Status = .{ .countermeasures = 3, .incoming = true, .armed = 1 };
    for (&weapons.ammo) |*entry| entry.* = .{ .kind = .raptor, .count = 2 };
    weapons.held = .{ .phase = .locked, .count = 0, .ticks = 12, .point = .{ 3, 8, 21 } };
    // Dark Reign with teams carries the most beside the ships: the scores, the relay, the
    // cannon's shot and a power-up.
    var teams: Teams = undefined;
    for (&teams.values) |*score| score.* = .{ .kills = 1, .deaths = 1 };
    const dark_reign: Snapshot = .{
        .tick = 900,
        .scenario = .dark_reign,
        .ships = @splat(ship),
        .teams = teams,
        .objectives = .{ .dark_reign = .{ .relay = .{ .loose = .{ 1, 2, 3 } }, .yaw = 5, .shot = .{ .target = 1, .step = .destroy, .elapsed = 9 } } },
        .weapons = weapons,
        .power = .{ .kind = .cloak, .since = 4 },
    };
    // Eight dying ships and the fullest readings are more than a datagram holds.
    try std.testing.expectError(error.WriteFailed, (Message{ .view = dark_reign }).encode(&buffer));
    var bare = dark_reign;
    bare.weapons = null;
    bare.power = null;
    try std.testing.expectEqualDeep(bare, (try Message.decode(try (Message{ .view = dark_reign }).encodeView(&buffer))).view);
    // A view that fits keeps its readings.
    var flying = dark_reign;
    flying.ships = @splat(.{ .generation = 1, .position = @splat(0) });
    try std.testing.expectEqualDeep(flying, (try Message.decode(try (Message{ .view = flying }).encodeView(&buffer))).view);
    // Every stock arena, as full, still sends every ship.
    for (std.enums.values(Scenario)) |scenario| {
        var view = dark_reign;
        view.scenario = scenario;
        view.teams = if (scenario.record().teams == .none) null else teams;
        // Every arena has power-ups, so each sends the pilot's power-up and the ships' cloaks.
        for (&view.ships) |*entry| entry.*.?.cloaked = true;
        view.objectives = switch (scenario.record().rules) {
            .deathmatch, .asteroid_field => .none,
            .six_beacons => .{ .six_beacons = @splat(.{ .loose = .{ 1, 2, 3 } }) },
            .dark_reign => dark_reign.objectives,
            .tag_bomb => .{ .tag_bomb = .{ .carrier = 1, .remaining = 9 } },
            .hunt_the_shadow => .{ .hunt_the_shadow = 1 },
            .vampires => .{ .vampires = .{ .mask = 3 } },
        };
        if (scenario == .nuclear_threat) view.blast = .{ .owner = 1, .started = 1700, .size = 2, .position = .{ 1, 2, 3 }, .angles = .{ 1, 2, 3 } };
        const sent = (try Message.decode(try (Message{ .view = view }).encodeView(&buffer))).view;
        try std.testing.expectEqualDeep(view.ships, sent.ships);
    }
}

test "a dying ship's spin-out round-trips and a spin past its longest is refused" {
    var buffer: [capacity]u8 = undefined;
    var view: Snapshot = .{ .tick = 7, .scenario = .asteroid_field, .ships = @splat(null) };
    view.ships[0] = .{ .generation = 1, .position = @splat(0), .dying = true, .spin = .{ .left = 321, .trail = 40, .turn = .{ 100, -200, 32767 } } };
    view.ships[1] = .{ .generation = 2, .position = @splat(0), .dying = true };
    const bytes = try (Message{ .view = view }).encode(&buffer);
    try std.testing.expectEqualDeep(view, (try Message.decode(bytes)).view);

    view.ships[0].?.spin.?.left = engine.game.aiexplode.Spin.longest + 1;
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
}

test "ordnance orders address both ship lifetimes and carry bounded cockpit commands" {
    var buffer: [capacity]u8 = undefined;
    const order: Message = .{ .weapon_order = .{
        .aim = .{ .reuse = 17, .target = .{ .slot = 1, .reuse = 23 } },
        .presses = .from(.{ .launch_missile = true, .rotate_missiles = .anticlockwise }),
        .cockpit = .{ .next_guns = true, .sync_guns = true, .power = .equal },
    } };
    const bytes = try order.encode(&buffer);
    try std.testing.expectEqualDeep(order, try Message.decode(bytes));
    try std.testing.expectError(error.EndOfStream, Message.decode(bytes[0 .. bytes.len - 1]));
    const presses_at = 1 + 2 * @sizeOf(u32);
    buffer[presses_at + 1] = 0b1000_0000;
    try std.testing.expectError(error.InvalidWeaponOrder, Message.decode(bytes));
    buffer[presses_at] = 0xff;
    try std.testing.expectError(error.InvalidWeaponOrder, Message.decode(bytes));
}

test "COMMS choices and the requests between pilots round-trip and refuse the rest" {
    var buffer: [capacity]u8 = undefined;
    const choice: Message = .{ .comms_choice = .{ .page = .attack_my_target, .addressed = 9, .reuse = 4 } };
    try std.testing.expectEqualDeep(choice, try Message.decode(try choice.encode(&buffer)));
    // The host does only what a pilot's ship could ask for itself.
    const message: Message = .{ .comms_choice = .{ .page = .open_channels, .addressed = 0, .reuse = 4 } };
    try std.testing.expectError(error.InvalidCommsChoice, message.encode(&buffer));
    const bytes = try choice.encode(&buffer);
    buffer[1] = @intCast(@backingInt(engine.game.radio.menu.Page.permission_to_land));
    try std.testing.expectError(error.InvalidCommsChoice, Message.decode(bytes));
    buffer[1] = @intCast(@backingInt(engine.game.radio.menu.Page.attack_my_target));
    std.mem.writeInt(i16, buffer[3..5], -2, .little);
    try std.testing.expectError(error.InvalidCommsChoice, Message.decode(bytes));

    const requests = [_]Message{
        .{ .attack_my_target = .{ .pilot = .{ .slot = 3, .generation = 8 }, .target = .{ .slot = 40, .reuse = 2 } } },
        .{ .back_off = .{ .target = .{ .slot = 41, .reuse = 1 } } },
        .{ .help_me_out = .{ .pilot = .{ .slot = 0, .generation = 1 } } },
    };
    for (requests) |request| try std.testing.expectEqualDeep(request, try Message.decode(try request.encode(&buffer)));
    const sent = try requests[1].encode(&buffer);
    buffer[2] = 2;
    try std.testing.expectError(error.InvalidPilotRequest, Message.decode(sent));
    buffer[2] = 1;
    std.mem.writeInt(u16, buffer[3..5], engine.game.gameobj.max_objects, .little);
    try std.testing.expectError(error.InvalidPilotRequest, Message.decode(sent));
}

test "a view can carry private ordnance and cockpit panel readings" {
    var buffer: [capacity]u8 = undefined;
    var view: Snapshot = .{ .tick = 1, .scenario = .asteroid_field, .ships = @splat(null) };
    view.weapons = .{ .countermeasures = 3, .incoming = true, .armed = 1, .ecm = true, .spectral_shields = true };
    view.weapons.?.ammo[0] = .{ .kind = .screamer, .count = 0 };
    view.weapons.?.ammo[1] = .{ .kind = .raptor, .count = 2 };
    view.weapons.?.held = .{ .phase = .locked, .count = 0, .ticks = 12, .point = .{ 3, 8, 21 } };
    view.weapons.?.panels = .{
        .power = engine.input.power.presets.get(.engines),
        .conditions = .{ 0.45, 0.75, 0.95 },
        .guns = .created(2),
        .rounds = 195,
    };
    const transmitted = try (Message{ .view = view }).encode(&buffer);
    const status = (try Message.decode(transmitted)).view.weapons.?;
    try std.testing.expectEqualDeep(view.weapons.?, status);
    var ring = status.ring();
    try std.testing.expectEqual(engine.game.missiles.Type.of(.raptor), ring.armedEntry().type);
    try std.testing.expectEqual(0, ring.entries[0].count);
    try std.testing.expectEqual(2, ring.left);
}

test "projectile pages preserve slot reuse and reject entries past the end of the pool" {
    var buffer: [capacity]u8 = undefined;
    const Page = ordnance.Page;
    var page: Page = .{ .tick = 8, .family = .missile, .number = Page.missiles_pages - 1 };
    page.entries[0] = .{ .reuse = 22, .kind = .raptor, .position = .{ 10, 20, 30 }, .angles = .{ 0, 12, 3 }, .flight = .{ .burn = 32, .launched = true } };
    try std.testing.expectEqualDeep(page, (try Message.decode(try (Message{ .projectiles = page }).encode(&buffer))).projectiles);
    page.entries[Page.width - 1] = page.entries[0];
    try std.testing.expectError(error.InvalidProjectilePage, Message.decode(try (Message{ .projectiles = page }).encode(&buffer)));
}

test "chat requests carry a destination and bounded text without a sender field" {
    var buffer: [capacity]u8 = undefined;
    var words: chat.Line = .{};
    words.set("  caf\xe9 ");
    const request: Message = .{ .chat_request = .{ .to = .{ .private = .{ .slot = 2, .generation = 51 } }, .text = words } };
    const encoded = try request.encode(&buffer);
    const decoded = (try Message.decode(encoded)).chat_request;
    try std.testing.expectEqual(request.chat_request.to.private, decoded.to.private);
    try std.testing.expectEqualStrings("caf\xe9", decoded.text.slice());
    try std.testing.expectError(error.TrailingData, Message.decode(buffer[0 .. encoded.len + 1]));
    buffer[2] = slots;
    try std.testing.expectError(error.InvalidChat, Message.decode(encoded));

    const tag = @backingInt(std.meta.Tag(Message).chat_request);
    const lobby = @backingInt(ChatScope.lobby);
    try std.testing.expectError(error.InvalidChat, Message.decode(&.{ tag, lobby, 0 }));
    try std.testing.expectError(error.InvalidChat, Message.decode(&.{ tag, lobby, chat.capacity + 1 }));
    try std.testing.expectError(error.InvalidChat, Message.decode(&.{ tag, lobby, 2, ' ', 0xa0 }));
    for ([_]u8{ 0, '\r', '\n', 0x7f, 0x81, 0xad }) |control|
        try std.testing.expectError(error.InvalidChat, Message.decode(&.{ tag, lobby, 2, 'a', control }));

    const line: Message = .{ .chat_line = .{ .scope = .flight, .sender = 1, .name = lobbyName("Viper"), .text = decoded.text } };
    const delivered = (try Message.decode(try line.encode(&buffer))).chat_line;
    try std.testing.expectEqual(.flight, delivered.scope);
    try std.testing.expectEqual(1, delivered.sender);
    try std.testing.expectEqualStrings("Viper", delivered.name.slice());
    try std.testing.expectEqualStrings("caf\xe9", delivered.text.slice());
}

test "a paused roster names the host and cannot describe a waiting lobby" {
    var buffer: [capacity]u8 = undefined;
    var roster: Message = .{ .roster = .{ .paused = true } };
    roster.roster.pilots[0] = .{ .generation = 19, .name = lobbyName("Falcon") };
    const encoded = try roster.encode(&buffer);
    const decoded = (try Message.decode(encoded)).roster;
    try std.testing.expect(decoded.paused);
    try std.testing.expectEqual(19, decoded.pilots[0].?.generation);
    roster.roster.lobby = .asteroid_field;
    try std.testing.expectError(error.InvalidRoster, Message.decode(try roster.encode(&buffer)));
    roster.roster.lobby = null;
    roster.roster.pilots[0] = null;
    try std.testing.expectError(error.InvalidRoster, Message.decode(try roster.encode(&buffer)));
}

test "a loading roster names the pilots who have loaded the flight" {
    var buffer: [capacity]u8 = undefined;
    var roster: Roster = .{ .loading = true };
    for ([_]usize{ 0, 5 }, 19..) |slot, generation| roster.pilots[slot] = .{ .generation = generation, .name = lobbyName("Falcon") };
    roster.loaded.set(5);
    const decoded = (try Message.decode(try (Message{ .roster = roster }).encode(&buffer))).roster;
    try std.testing.expect(decoded.loading and !decoded.paused);
    try std.testing.expectEqual(roster.loaded, decoded.loaded);
    roster.lobby = .asteroid_field;
    try std.testing.expectError(error.InvalidRoster, Message.decode(try (Message{ .roster = roster }).encode(&buffer)));
}

test "Dark Reign views carry the live relay and cannon phase with bounded scenery" {
    var buffer: [capacity]u8 = undefined;
    var view: Snapshot = .{
        .tick = 400,
        .scenario = .dark_reign,
        .ships = @splat(.{ .generation = 1, .position = @splat(1) }),
        .objectives = .{ .dark_reign = .{ .relay = .{ .carried = 0 }, .yaw = -2500, .shot = .{ .target = 2, .step = .fire, .elapsed = 50 } } },
    };
    const bytes = try (Message{ .view = view }).encode(&buffer);
    try std.testing.expect(bytes.len < 1200);
    try std.testing.expectEqualDeep(view, (try Message.decode(bytes)).view);
    view.objectives.dark_reign.shot.?.target = 0;
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));

    const scenery: Scenery = .{
        .tick = 400,
        .scenario = .dark_reign,
        .rocks = .{ .count = Rocks.max, .angles = @splat(.{ 256, -1024, 2048 }) },
        .mines = @splat(.{ .position = @splat(1), .angles = @splat(0), .reuse = 19 }),
    };
    const scenery_bytes = try (Message{ .scenery = scenery }).encode(&buffer);
    try std.testing.expect(scenery_bytes.len < 1200);
    try std.testing.expectEqualDeep(scenery, (try Message.decode(scenery_bytes)).scenery);
}

test "Tag Bomb snapshots require a present carrier and cap the remaining fuse" {
    var buffer: [capacity]u8 = undefined;
    var view: Snapshot = .{ .tick = 97, .scenario = .tag_bomb, .ships = @splat(null), .objectives = .{ .tag_bomb = null } };
    try std.testing.expectEqualDeep(view, (try Message.decode(try (Message{ .view = view }).encode(&buffer))).view);
    view.ships[1] = .{ .generation = 2, .position = @splat(0) };
    view.objectives.tag_bomb = .{ .carrier = 1, .remaining = 3188 };
    try std.testing.expectEqualDeep(view, (try Message.decode(try (Message{ .view = view }).encode(&buffer))).view);
    view.objectives.tag_bomb.?.remaining = engine.game.deathmatch.tag_bomb.fuse + 1;
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
    view.objectives.tag_bomb = .{ .carrier = 0, .remaining = 1 };
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
}

test "a Tag Bomb detonation notice retains both names and the scorer's admission" {
    var buffer: [capacity]u8 = undefined;
    const sent: Message = .{ .tag_bomb_notice = .{
        .event = .{ .kind = .detonated, .tick = 4551, .pilot = .{ .slot = 0, .generation = 1 }, .other = .{ .slot = 2, .generation = 5 }, .awarded = true },
        .name = lobbyName("Falcon"),
        .other_name = lobbyName("Rook"),
    } };
    const received = (try Message.decode(try sent.encode(&buffer))).tag_bomb_notice;
    try std.testing.expectEqualDeep(sent.tag_bomb_notice, received);
}

test "Shadow snapshots carry an admitted slot and the arena's thirty-three rocks" {
    var buffer: [capacity]u8 = undefined;
    var view: Snapshot = .{
        .tick = 62,
        .scenario = .hunt_the_shadow,
        .ships = @splat(null),
        .objectives = .{ .hunt_the_shadow = null },
    };
    try std.testing.expectEqualDeep(view, (try Message.decode(try (Message{ .view = view }).encode(&buffer))).view);
    view.ships[1] = .{ .generation = 2, .position = @splat(0), .cloaked = true };
    view.objectives = .{ .hunt_the_shadow = 1 };
    try std.testing.expectEqualDeep(view, (try Message.decode(try (Message{ .view = view }).encode(&buffer))).view);
    view.objectives = .{ .hunt_the_shadow = 2 };
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
}

test "Shadow notices retain only the pilots involved in the event" {
    var buffer: [capacity]u8 = undefined;
    const sent: Message = .{ .shadow_notice = .{
        .event = .{
            .kind = .transferred,
            .tick = 303,
            .pilot = .{ .slot = 2, .generation = 9 },
            .other = .{ .slot = 0, .generation = 4 },
        },
        .name = lobbyName("Rook"),
        .other_name = lobbyName("Falcon"),
    } };
    try std.testing.expectEqualDeep(sent, try Message.decode(try sent.encode(&buffer)));
    var claim = sent;
    claim.shadow_notice.event.kind = .claimed;
    claim.shadow_notice.event.other = null;
    claim.shadow_notice.other_name = .{};
    try std.testing.expectEqualDeep(claim, try Message.decode(try claim.encode(&buffer)));
}

test "Vampires snapshots can show two roles and reject absent pilots" {
    var buffer: [capacity]u8 = undefined;
    var view: Snapshot = .{
        .tick = 97,
        .scenario = .vampires,
        .ships = @splat(null),
        .objectives = .{ .vampires = .{ .mask = 0b101 } },
    };
    view.ships[0] = .{ .generation = 1, .position = @splat(0) };
    view.ships[2] = .{ .generation = 3, .position = @splat(0) };
    try std.testing.expectEqualDeep(view, (try Message.decode(try (Message{ .view = view }).encode(&buffer))).view);
    view.objectives.vampires.set(1);
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
    view.objectives.vampires.unset(1);
    view.objectives.vampires.set(slots - 1);
    view.ships[slots - 1] = .{ .generation = 8, .position = @splat(0) };
    try std.testing.expectEqualDeep(view, (try Message.decode(try (Message{ .view = view }).encode(&buffer))).view);
}

test "Vampires notices carry a last human or a departure without a pilot" {
    var buffer: [capacity]u8 = undefined;
    const last: Message = .{ .vampires_notice = .{
        .event = .{ .tick = 401, .change = .{ .last_human = .{ .slot = 1, .generation = 7 } } },
        .name = lobbyName("Viper"),
    } };
    const sent = try last.encode(&buffer);
    try std.testing.expectEqualDeep(last, try Message.decode(sent));
    try std.testing.expectError(error.EndOfStream, Message.decode(sent[0 .. sent.len - 1]));
    const left: Message = .{ .vampires_notice = .{ .event = .{ .tick = 500, .change = .round_left } } };
    try std.testing.expectEqualDeep(left, try Message.decode(try left.encode(&buffer)));
}

test "stock objectives belong to their mission and the small headless arena can carry beacons" {
    try std.testing.expect(!acceptsObjectives(.nuclear_threat, .none));
    try std.testing.expect(!acceptsObjectives(.asteroid_field, .six_beacons));
    try std.testing.expect(acceptsObjectives(null, .six_beacons));
    try std.testing.expect(!acceptsObjectives(null, .vampires));
}

test "a nuclear strike carries both admissions and its scorer's award" {
    var buffer: [capacity]u8 = undefined;
    const message: Message = .{ .uber_kill = .{
        .event = .{ .owner = .{ .slot = 0, .generation = 9 }, .victim = .{ .slot = 2, .generation = 3 }, .tick = 450, .awarded = true },
        .owner_name = lobbyName("Falcon"),
        .victim_name = lobbyName("Viper"),
    } };
    try std.testing.expectEqualDeep(message, try Message.decode(try message.encode(&buffer)));
}

test "a snapshot carries a ship's motion state at the message's scales" {
    var view: Snapshot = .{ .tick = 8, .ships = @splat(null) };
    view.ships[1] = .{
        .generation = 5,
        .position = @splat(0),
        .velocity = .{ 64.25, -0.001, 1270.5 },
        .rates = .{ 0.0125, -8, 3.5 },
        .inputs = .{ -31, 31, 0 },
        .lateral = -1,
        .speed_factor = 128,
        .engines = 0,
    };
    var buffer: [capacity]u8 = undefined;
    const decoded = (try Message.decode(try (Message{ .view = view }).encode(&buffer))).view;
    const ship = decoded.ships[1].?;
    // The velocity and the turn rates cross exactly.
    try std.testing.expectEqual(view.ships[1].?.velocity, ship.velocity);
    try std.testing.expectEqual(view.ships[1].?.rates, ship.rates);
    try std.testing.expectEqualSlices(i8, &view.ships[1].?.inputs, &ship.inputs);
    try std.testing.expectEqual(@as(i8, -1), ship.lateral);
    try std.testing.expectEqual(@as(u8, 128), ship.speed_factor);
    try std.testing.expectEqual(@as(u8, 0), ship.engines);
    view.ships[1].?.lateral = 2;
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
    view.ships[1].?.lateral = 0;
    view.ships[1].?.rates[0] = std.math.inf(f32);
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
    view.ships[1].?.rates[0] = 0;
    view.ships[1].?.velocity[2] = std.math.nan(f32);
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
    view.ships[1].?.velocity[2] = 0;
    view.ships[1].?.inputs[1] = 32;
    try std.testing.expectError(error.InvalidSnapshot, Message.decode(try (Message{ .view = view }).encode(&buffer)));
}

test "the ship message's quantizers keep the original's scales" {
    try std.testing.expectEqual(@as(i8, 31), quantizeInput(1.0));
    try std.testing.expectEqual(@as(i8, -31), quantizeInput(-2.0));
    try std.testing.expectEqual(@as(i8, 16), quantizeInput(0.5));
    try std.testing.expectEqual(@as(i8, 1), quantizeLateral(0.6));
    try std.testing.expectEqual(@as(u8, 128), quantizeShare(0.5));
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), dequantizeShare(quantizeShare(0.5)), 0.01);
}

fn readStep(r: *std.Io.Reader) !flight_input.Step {
    const step: flight_input.Step = @bitCast(try r.takeByte());
    if (step.reserved != 0) return error.InvalidInput;
    return step;
}

fn writeOwnFlight(w: *std.Io.Writer, own: OwnFlight) !void {
    const k = own.kinematics;
    try w.writeInt(i32, own.tick, .little);
    try w.writeInt(i8, own.margin, .little);
    try w.writeInt(i32, own.received, .little);
    for (k.position ++ k.orientation ++ k.velocity ++ [_]f32{k.speed} ++ k.rates ++ k.inputs ++
        [_]f32{ k.lateral_input, k.throttle, k.last_throttle, k.speed_factor, own.controls.throttle, own.controls.throttle_before_match }) |value|
        try w.writeInt(u32, @bitCast(value), .little);
    try w.writeInt(i32, k.afterburner_fuel, .little);
    try w.writeByte(@as(u8, @intFromBool(k.afterburner)) | @as(u8, @intFromBool(k.reverse_thrust)) << 1 |
        @as(u8, @intFromBool(own.controls.matching_speed)) << 2 | @as(u8, @intFromBool(own.controls.afterburner_toggled)) << 3);
}

fn readOwnFlight(r: *std.Io.Reader) !OwnFlight {
    const tick = try r.takeInt(i32, .little);
    const margin = try r.takeInt(i8, .little);
    const received = try r.takeInt(i32, .little);
    var values: [3 + 9 + 3 + 1 + 3 + 3 + 6]f32 = undefined;
    // The pilot's simulation takes this state as it is, so it gets the checks a snapshot's ship
    // does: finite values, a facing whose parts a rotation can hold, and a throttle and fuel
    // the flight model can reach.
    for (&values) |*value| {
        value.* = @bitCast(try r.takeInt(u32, .little));
        if (!std.math.isFinite(value.*)) return error.InvalidOwnFlight;
    }
    for (values[3..12]) |part| if (@abs(part) > 1.01) return error.InvalidOwnFlight;
    const motion = engine.game.motion;
    for (values[23..25]) |throttle| {
        if (throttle < motion.reverse_throttle or throttle > motion.afterburner_throttle) return error.InvalidOwnFlight;
    }
    const fuel = try r.takeInt(i32, .little);
    const flags = try r.takeByte();
    if (flags >> 4 != 0 or fuel < 0) return error.InvalidOwnFlight;
    return .{
        .tick = tick,
        .margin = margin,
        .received = received,
        .kinematics = .{
            .position = values[0..3].*,
            .orientation = values[3..12].*,
            .velocity = values[12..15].*,
            .speed = values[15],
            .rates = values[16..19].*,
            .inputs = values[19..22].*,
            .lateral_input = values[22],
            .throttle = values[23],
            .last_throttle = values[24],
            .speed_factor = values[25],
            .afterburner_fuel = fuel,
            .afterburner = flags & 1 != 0,
            .reverse_thrust = flags & 2 != 0,
        },
        .controls = .{
            .throttle = values[26],
            .throttle_before_match = values[27],
            .matching_speed = flags & 4 != 0,
            .afterburner_toggled = flags & 8 != 0,
        },
    };
}

fn readCommands(r: *std.Io.Reader) !Commands {
    var commands: Commands = .{ .tick = try r.takeInt(i32, .little) };
    commands.carried = try r.takeByte();
    for (&commands.held) |*command| command.* = try flight_input.read(r);
    return commands;
}

test "an own flight state crosses the wire exactly" {
    const own: OwnFlight = .{
        .tick = 1234,
        .margin = -3,
        .received = 1240,
        .kinematics = .{
            .position = .{ 1.5, -2.25, 1e6 },
            .orientation = .{ 0, 1, 0, -1, 0, 0, 0, 0, 1 },
            .velocity = .{ 0.1, 0.2, -300 },
            .speed = 300.125,
            .rates = .{ 0.01, -0.02, 0.03 },
            .inputs = .{ 1, -0.5, 0 },
            .lateral_input = 0.25,
            .throttle = 0.75,
            .last_throttle = 0.5,
            .speed_factor = 1,
            .afterburner_fuel = 4321,
            .afterburner = true,
            .reverse_thrust = false,
        },
        .controls = .{ .throttle = 0.75, .matching_speed = true, .throttle_before_match = 0.3, .afterburner_toggled = true },
    };
    var buffer: [capacity]u8 = undefined;
    const bytes = try (Message{ .own_flight = own }).encode(&buffer);
    try std.testing.expectEqualDeep(Message{ .own_flight = own }, try Message.decode(bytes));

    // A state the simulation could not have reached is refused.
    var bad = own;
    bad.kinematics.position[1] = std.math.nan(f32);
    try std.testing.expectError(error.InvalidOwnFlight, Message.decode(try (Message{ .own_flight = bad }).encode(&buffer)));
    bad = own;
    bad.kinematics.velocity[2] = std.math.inf(f32);
    try std.testing.expectError(error.InvalidOwnFlight, Message.decode(try (Message{ .own_flight = bad }).encode(&buffer)));
    bad = own;
    bad.kinematics.orientation[4] = 3;
    try std.testing.expectError(error.InvalidOwnFlight, Message.decode(try (Message{ .own_flight = bad }).encode(&buffer)));
    bad = own;
    bad.kinematics.throttle = 5;
    try std.testing.expectError(error.InvalidOwnFlight, Message.decode(try (Message{ .own_flight = bad }).encode(&buffer)));
    bad = own;
    bad.kinematics.afterburner_fuel = -1;
    try std.testing.expectError(error.InvalidOwnFlight, Message.decode(try (Message{ .own_flight = bad }).encode(&buffer)));
}

test "an input carries the steps flown before it" {
    var input: Input = .{ .sequence = 7, .command = .{}, .tick = 40 };
    input.earlier[0] = .{ .tick = 32, .command = .{}, .step = .{ .toggle = true } };
    input.earlier[1] = .{ .tick = 36, .command = .{} };
    input.earlier_count = 2;
    input.step = .{ .match_speed = true, .fire = true };
    input.fire_for = 9;
    var buffer: [capacity]u8 = undefined;
    const decoded = (try Message.decode(try (Message{ .input = input }).encode(&buffer))).input;
    try std.testing.expectEqual(2, decoded.earlier_count);
    try std.testing.expectEqual(32, decoded.earlier[0].tick);
    try std.testing.expectEqual(36, decoded.earlier[1].tick);
    try std.testing.expectEqual(40, decoded.tick.?);
    try std.testing.expect(decoded.earlier[0].step.toggle and !decoded.earlier[1].step.pressed());
    try std.testing.expectEqual(flight_input.Step{ .match_speed = true, .fire = true }, decoded.step);

    // A press needs a tick, and the reserved bits stay clear.
    input.tick = null;
    input.earlier_count = 0;
    const untimed = try (Message{ .input = input }).encode(&buffer);
    try std.testing.expectError(error.InvalidInput, Message.decode(untimed));
    input.step = .{ .fire = true };
    var bytes = (try (Message{ .input = input }).encode(&buffer)).len;
    try std.testing.expect((try Message.decode(buffer[0..bytes])).input.step.fire);
    input.step.reserved = 1;
    bytes = (try (Message{ .input = input }).encode(&buffer)).len;
    try std.testing.expectError(error.InvalidInput, Message.decode(buffer[0..bytes]));
}
