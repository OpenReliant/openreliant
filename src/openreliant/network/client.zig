//! The direct-IP pilot used by the connection screen and the headless client.
const std = @import("std");
const Io = std.Io;
const flight = @import("openreliant").engine.input.flight;
const game = @import("openreliant").engine.game;
const flight_input = @import("flight_input.zig");
const Presses = flight_input.Presses;
const wire = @import("wire.zig");
const net = @import("transport.zig");
const identity = @import("identity.zig");
const Rendezvous = @import("rendezvous.zig");
const Client = @This();

pub const Controls = union(enum) { keyboard, fixed: Steering };

/// Repeatable controls for the terminal client and loopback workloads.
pub const Steering = enum(i8) {
    left = -1,
    straight = 0,
    right = 1,

    fn command(steering: Steering) flight.Command {
        const axis = @as(f32, @floatFromInt(@backingInt(steering))) * 0.1;
        return .{ .steering = .{ .axes = .{ axis, 0, 0 } }, .throttle = .{ .axis = 1 } };
    }
};

const timeout = 10 * std.time.us_per_s;
const idle_input_interval = std.time.us_per_s / 2;
/// How long a connection through a rendezvous may take: the directory is asked first, and then
/// both sides try each other's addresses. Not ported: a relay for the networks where no address
/// works ([#1540](https://github.com/OpenReliant/openreliant/issues/1540)).
const rendezvous_timeout = 20 * std.time.us_per_s;
const poll_ms = 4;

expected_host: ?[]const u8,
expected_session: ?[16]u8 = null,
conn: net.Connection = 0,
/// The rendezvous an invite to a host behind a router takes the connection through.
signals: ?*Rendezvous = null,
signalling: enum {
    /// The host is reached at its address.
    off,
    /// The directory is being asked whether it takes rendezvous.
    starting,
    /// The connection is opening, or open, and its signals pass through the directory.
    passing,
} = .off,
state: enum { connecting, connected, unverified, closed, lost, dropped, under_way, full } = .connecting,

deadline: i64 = 0,
sent_join: bool = false,
joined: ?wire.Admission = null,
call_sign: ?wire.CallSign = null,
fighter: wire.Fighter = .predator,
latest: ?wire.Snapshot = null,
debrief: ?wire.Debrief = null,
result_tick: ?u32 = null,
retired: bool = false,
campaign_floor: u32 = 0,
next_mission: ?u16 = null,
second_part: bool = false,
movie_tick: ?u32 = null,
movie_pending: bool = false,
music: wire.MissionMusic.Queue = .{},
pending_view: ?PendingView = null,
pilot_pages: [wire.PilotPage.max_extra]?wire.PilotPage = @splat(null),
scenery: ?wire.Scenery = null,
roster: wire.Roster = .{},
sequence: u32 = 0,
next_input: i64 = 0,
/// The tick of the last input the client's own step flew, which a keep-alive repeats.
flown_tick: ?i32 = null,
/// The steps this pilot flew, oldest first: resent with each input and replayed over the host's
/// state of the ship.
flown: History = .{},
/// The newest host state of this pilot's ship not yet taken up by the simulation.
own_flight: ?wire.OwnFlight = null,
/// The host's newest per-step echo of every pilot's command, taken by the flight frame.
commands: ?wire.Commands = null,
leaving: bool = false,
briefed: bool = false,
flight_command: flight.Command = .{},
fire_primary: bool = false,
/// The presses and trigger of the step `flown_tick` reached, which a keep-alive repeats.
flown_step: flight_input.Step = .{},
/// The newest of this pilot's ticks the host has said it received (`OwnFlight`): steps with a
/// press are sent again until it passes them.
acked: ?i32 = null,
weapons: ?wire.ordnance.Order = null,
sent_aim: ?wire.ordnance.Aim = null,
projectiles: [wire.ordnance.Page.pages]?wire.ordnance.Page = @splat(null),
/// The host's messages of the mission's objects, until the flight takes them.
mirror: wire.mirror.Inbox = .{},
gates: ?wire.GatesPage = null,
jumps: ?wire.JumpPage = null,
presses: Presses = .{},

pub fn status(client: *Client, conn: net.Connection, event: net.Status, name: ?[]const u8) void {
    if (conn != client.conn) {
        net.session_close(conn, .none);
        return;
    }
    const accepted = switch (event) {
        .authenticated => if (client.expected_host) |expected|
            name != null and std.mem.eql(u8, name.?, expected)
        else
            true,
        .unverified => client.expected_host == null,
        .incoming, .closed, .lost, .dropped, .under_way, .full => false,
    };
    if (accepted) {
        client.state = .connected;
    } else {
        net.session_close(conn, .none);
        client.state = switch (event) {
            .closed => .closed,
            .lost => .lost,
            .dropped => .dropped,
            .under_way => .under_way,
            .full => .full,
            else => .unverified,
        };
    }
}

pub fn open(client: *Client, io: Io, address: [:0]const u8) !void {
    client.conn = net.session_open(address, false);
    if (client.conn == 0) return error.ConnectFailed;
    client.deadline = Io.Clock.awake.now(io).toMicroseconds() + timeout;
}

/// Starts a connection to the host of `invite`, which has no address to connect to: the
/// directory passes the signals of an ICE connection between the two. `poll` opens the
/// connection once the directory has answered.
pub fn openThrough(client: *Client, io: Io, invite: identity.RendezvousInvite) !void {
    var buffer: [256]u8 = undefined;
    const url = invite.url(&buffer) catch return error.ConnectFailed;
    client.signals = Rendezvous.create(url, .{ .join = .{
        .key = std.fmt.bytesToHex(invite.key.toBytes(), .lower),
        .session = std.fmt.bytesToHex(invite.session, .lower),
    } }) catch return error.ConnectFailed;
    client.signalling = .starting;
    client.deadline = Io.Clock.awake.now(io).toMicroseconds() + rendezvous_timeout;
}

/// Opens the ICE connection once the directory has said it takes rendezvous, and passes the
/// signals it brings. Returns whether there is a connection to poll yet.
fn signal(client: *Client) !bool {
    const signals = client.signals orelse return true;
    switch (client.signalling) {
        .off => return true,
        .starting => switch (signals.state.load(.acquire)) {
            .starting => return false,
            .failed => return error.ConnectFailed,
            .ready => {
                if (!net.session_ice_enable(signals.stun().?, signals.local)) return error.ConnectFailed;
                client.conn = net.session_ice_connect(Rendezvous.joining_exchange);
                if (client.conn == 0) return error.ConnectFailed;
                client.signalling = .passing;
                return true;
            },
        },
        .passing => {
            signals.pump();
            if (client.state == .connected) {
                signals.settle();
                // The directory refused the offer, or the host never answered it.
            } else if (client.state == .connecting and signals.state.load(.acquire) == .failed) return error.ConnectFailed;
            return true;
        },
    }
}

pub fn local(client: *Client, io: Io, client_end: net.Connection) void {
    client.* = .{
        .expected_host = null,
        .conn = client_end,
        .state = .connected,
        .deadline = Io.Clock.awake.now(io).toMicroseconds() + timeout,
    };
}

pub fn close(client: *Client) void {
    if (client.conn != 0 and (client.state == .connecting or client.state == .connected)) net.session_close(client.conn, .none);
    client.conn = 0;
    if (client.signals) |signals| signals.destroy();
    client.signals = null;
    client.signalling = .off;
}

pub fn leave(client: *Client, io: Io) !void {
    if (client.leaving) return;
    try net.send(client.conn, .leave);
    client.deadline = Io.Clock.awake.now(io).toMicroseconds() + timeout;
    client.leaving = true;
}

/// Tell the host that this pilot has finished opening the current arena.
pub fn flightReady(client: *Client, io: Io) !void {
    try net.send(client.conn, .{ .flight_ready = client.roster.arena_floor });
    client.deadline = Io.Clock.awake.now(io).toMicroseconds() + timeout;
}

pub const Event = union(enum) {
    /// Nothing waits to be read.
    idle,
    /// A message was read that leaves the caller nothing to do, such as the host's state of the
    /// pilot's own ship. More may wait behind it.
    taken,
    admitted,
    lobby,
    beacon_notice: wire.BeaconNotice,
    tag_bomb_notice: wire.TagBombNotice,
    shadow_notice: wire.ShadowNotice,
    vampires_notice: wire.VampiresNotice,
    uber_kill: wire.UberKillNotice,
    pilot_notice: wire.PilotNotice,
    chat_line: wire.ChatLine,
    /// Another pilot's request to this pilot, for the flight's COMMS window to answer.
    pilot_request: PilotAsk,
    wreck: wire.Wreck,
    combat: wire.Combat,
    projectiles,
    /// A page of what a mission shows, or a message of its objects.
    mission_page,
    scenery,
    campaign_line: wire.CampaignLine,
    /// What happened to the pilot's own ship, for the flight to show (`wire.Feedback`).
    hit_feedback: wire.Feedback,
    mission_music: wire.MissionMusic,
    campaign_result,
    debrief,
    campaign_next,
    campaign_end,
    campaign_retired,
    campaign_movie,
    arena_returned,
    snapshot,
    finished,
    closed,
};

pub fn sendChat(client: *Client, request: wire.ChatRequest) void {
    if (client.joined == null or client.leaving or wire.chat.trim(request.text.slice()).len == 0) return;
    net.send(client.conn, .{ .chat_request = request }) catch return;
}

/// A request between pilots: what it asks, and the request as the host passed it on, which names
/// the pilot who asked.
pub const PilotAsk = struct {
    kind: Kind,
    request: wire.PilotRequest,

    pub const Kind = enum { attack_my_target, back_off, help_me_out };
};

/// Sends a COMMS choice for the host to do for this pilot's ship (`wire.CommsChoice`).
pub fn sendCommsChoice(client: *Client, page: game.radio.menu.Page, addressed: i16) void {
    const admission = client.joined orelse return;
    const view = &(client.latest orelse return);
    const ship = view.ships[admission.slot] orelse return;
    if (client.leaving or client.result_tick != null or client.roster.paused or client.movie_tick != null) return;
    net.send(client.conn, .{ .comms_choice = .{ .page = page, .addressed = addressed, .reuse = ship.reuse } }) catch return;
}

/// Sends a request to another pilot, or to all of them, for the host to pass on.
pub fn sendPilotRequest(client: *Client, kind: PilotAsk.Kind, request: wire.PilotRequest) void {
    if (client.joined == null or client.latest == null or client.leaving or client.result_tick != null or client.roster.paused) return;
    const message: wire.Message = switch (kind) {
        inline else => |tag| @unionInit(wire.Message, @tagName(tag), request),
    };
    net.send(client.conn, message) catch return;
}

pub fn setLobbyReady(client: *Client, ready: bool) void {
    const pilot = client.joined orelse return;
    if ((pilot.slot == 0 and !client.roster.dedicated) or client.leaving or client.latest != null or client.roster.mission == null or client.roster.briefing) return;
    net.send(client.conn, .{ .ready_to_start = ready }) catch return;
}

pub fn requestCrewAction(client: *Client, action: enum { jump, land, eject }) void {
    const admission = client.joined orelse return;
    const view = &(client.latest orelse return);
    const mission = view.mission orelse return;
    const ship = view.ships[admission.slot] orelse return;
    if (client.leaving or client.result_tick != null or client.roster.paused or client.movie_tick != null) return;
    if (action != .eject and mission.lead != admission.slot) return;
    const request: wire.CrewRequest = .{ .view_tick = view.tick, .reuse = ship.reuse };
    const message: wire.Message = switch (action) {
        .jump => if (mission.travel.any()) .{ .jump_out_req = request } else return,
        .land => .{ .landing = request },
        .eject => .{ .player_ejected = request },
    };
    net.send(client.conn, message) catch return;
}

/// Sends the command the client's own step flew to the tick it reached, right after the step.
pub fn sendFlown(client: *Client, now: i64, tick: i32, command: flight.Command, step: flight_input.Step) !void {
    if (client.joined == null or client.leaving) return;
    client.flown_tick = tick;
    client.flown_step = step;
    client.flight_command = command;
    client.flown.push(.{ .tick = tick, .command = command, .step = step });
    try client.sendInput(now, command, tick);
}

/// Sends the step's input with the presses and the weapon order that wait. If the transport has too
/// much queued to take them, they count as lost on the way: the next input carries the steps again,
/// and the presses and the order go with it. A lost connection is reported by `status`.
fn sendInput(client: *Client, now: i64, command: flight.Command, tick: ?i32) !void {
    client.trySendInput(command, tick) catch |err| if (err != error.SendFailed) return err;
    client.sequence +%= 1;
    client.next_input = now + client.inputInterval();
}

/// How often an input goes out. Outside a flight it only tells the host that the pilot is there.
fn inputInterval(client: *const Client) i64 {
    return if (client.latest == null or client.result_tick != null) idle_input_interval else wire.step_us;
}

fn trySendInput(client: *Client, command: flight.Command, tick: ?i32) !void {
    var input: wire.Input = .{
        .sequence = client.sequence,
        .arena_floor = client.roster.arena_floor,
        .command = command,
        .tick = tick,
        // A step with a tick carries its own presses and trigger. Without one, the trigger is
        // as it holds now, and the presses go by `flight_press` below.
        .step = if (tick != null) client.flown_step else .{ .fire = client.fire_primary },
        .mirror_acks = client.mirror.serials,
        .mirror_lost = client.mirror.lost,
    };
    // Each input carries the steps before it, so the host loses none to a dropped packet
    // (Overwatch GDC 2017).
    var fires = input.step.fire;
    if (tick) |newest| {
        const earlier = client.flown.resend(newest, client.acked, &input.earlier);
        input.earlier_count = @intCast(earlier.len);
        for (earlier) |flown| fires = fires or flown.step.fire;
    }
    if (fires) if (client.latest) |view| if (view.ships[client.joined.?.slot]) |ship| {
        input.fire_for = ship.reuse;
    };
    try net.send(client.conn, .{ .input = input });
    if (client.presses.any()) {
        try net.send(client.conn, .{ .flight_press = client.presses });
        client.presses = .{};
    }
    if (client.weapons) |*pending| {
        if (pending.presses.any() or pending.cockpit.any() or !std.meta.eql(client.sent_aim, @as(?wire.ordnance.Aim, pending.aim))) {
            try net.send(client.conn, .{ .weapon_order = pending.* });
            client.sent_aim = pending.aim;
            pending.presses = .{};
            pending.cockpit = .{};
        }
    }
}

pub fn setFlight(client: *Client, command: flight.Command) void {
    client.flight_command = command;
    client.presses.take(&client.flight_command);
}

pub fn releaseFlight(client: *Client) void {
    client.flight_command = flight_input.release(client.flight_command);
    client.flown_tick = null;
    client.flown_step = .{};
    client.flown = .{};
    client.acked = null;
    client.own_flight = null;
    client.presses = .{};
    client.fire_primary = false;
    if (client.weapons) |*pending| {
        pending.presses = .{};
        pending.cockpit = .{};
    }
}

pub fn setWeapons(client: *Client, order: wire.ordnance.Order) void {
    if (client.weapons) |*pending| pending.merge(order) else client.weapons = order;
}

pub fn selectShip(client: *Client, ship: wire.Fighter) !void {
    if (client.latest != null or client.fighter == ship) return;
    if (client.sent_join) try net.send(client.conn, .{ .send_player_ship = ship });
    client.fighter = ship;
}

pub fn selectTeam(client: *Client, team: wire.Team) void {
    if (client.joined == null or client.leaving or client.roster.lobby == null or !client.roster.teams) return;
    net.send(client.conn, .{ .set_team_colour = team }) catch return;
}

pub fn chooseDebrief(client: *Client, action: @FieldType(wire.DebriefChoice, "action")) void {
    const state = client.debrief orelse return;
    const slot = (client.joined orelse return).slot;
    if (client.leaving or !state.crew.permits(slot, action)) return;
    net.send(client.conn, .{ .debrief_choice = .{ .tick = state.tick, .action = action } }) catch return;
}

fn startNextMission(client: *Client, next: wire.NextMission) void {
    client.result_tick = null;
    client.debrief = null;
    client.campaign_floor = next.after;
    client.next_mission = next.number;
    client.second_part = next.second_part;
    client.clearFlightView();
    client.briefed = next.second_part;
    client.roster.briefing = false;
    client.roster.mission = next.number;
}

fn clearFlightView(client: *Client) void {
    client.latest = null;
    client.pending_view = null;
    client.pilot_pages = @splat(null);
    client.projectiles = @splat(null);
    client.mirror = .{};
    client.gates = null;
    client.jumps = null;
    client.scenery = null;
    client.music.count = 0;
    client.releaseFlight();
    client.flight_command = .{};
    client.weapons = null;
    client.sent_aim = null;
}

pub fn takeMovie(client: *Client) ?u32 {
    if (!client.movie_pending) return null;
    client.movie_pending = false;
    return client.movie_tick;
}

pub fn finishMovie(client: *Client, tick: u32) !void {
    try net.send(client.conn, .{ .campaign_movie_done = tick });
}

pub fn finishBriefing(client: *Client, briefed: wire.Briefed) !void {
    if (!client.roster.briefing or client.briefed or client.leaving) return;
    try net.send(client.conn, .{ .briefed = briefed });
    client.briefed = true;
}

/// Advance the connection without waiting for a packet or a simulation tick.
pub fn poll(client: *Client, io: Io) !Event {
    net.session_poll();
    const reachable = try client.signal();
    if (client.state == .unverified) return error.UnverifiedServer;
    if (client.state == .closed) return if (client.leaving) .closed else error.Disconnected;
    if (client.state == .dropped) return error.DroppedForLag;
    if (client.state == .under_way) return error.MissionUnderWay;
    if (client.state == .full) return error.SessionFull;
    if (client.state == .lost) return if (client.leaving) .closed else error.TransportLost;
    const now = Io.Clock.awake.now(io).toMicroseconds();
    if (now >= client.deadline) {
        // A close notice can be lost after the host receives our final receipt or leave.
        if (client.leaving) return .closed;
        // An admitted pilot can wait in the lobby or the debrief.
        if (client.joined == null or (client.latest != null and client.result_tick == null)) return error.SessionTimedOut;
    }
    if (client.state == .connected and !client.sent_join) {
        var version = wire.Version.local;
        version.session = client.expected_session;
        try net.send(client.conn, .{ .req_game_index = version });
        try net.send(client.conn, .{ .send_player_ship = client.fighter });
        client.sent_join = true;
    }
    if (client.joined != null and !client.leaving and now >= client.next_input)
        try client.sendInput(now, client.flight_command, client.flown_tick);
    if (!reachable) return .idle;
    var buffer: [wire.capacity]u8 = undefined;
    const message = try net.receive(client.conn, &buffer) orelse return .idle;
    // A message that needs no event is still one read: the caller reads on (`Event.taken`).
    const event = try client.take(message, now);
    return if (event == .idle) .taken else event;
}

/// Keeps `page`, a page of what a mission shows, in `kept` when it is newer than the one there. A
/// page that comes before the flight's view, or after the pilot leaves, is dropped.
fn keepMissionPage(client: *Client, kept: anytype, page: @typeInfo(@TypeOf(kept.*)).optional.child) Event {
    const view = &(client.latest orelse return .idle);
    if (client.leaving or view.mission == null or page.tick <= client.campaign_floor) return .idle;
    if (kept.* == null or page.tick > kept.*.?.tick) kept.* = page;
    return .mission_page;
}

/// Takes one message from the host, and says what it leaves the caller to do: `idle` for one
/// that only updates what the client holds, or that it passes over.
fn take(client: *Client, message: wire.Message, now: i64) !Event {
    switch (message) {
        .set_player => |entry| {
            if (!client.sent_join or client.joined != null) return error.UnexpectedAdmission;
            client.joined = entry.admission;
            client.roster.arena_floor = entry.arena_floor;
            try net.send(client.conn, .{ .call_sign = client.call_sign orelse .{} });
            client.deadline = now + timeout;
            return .admitted;
        },
        .campaign_seat => |admission| {
            const previous = client.joined orelse return error.UnexpectedAdmission;
            if (client.latest != null or !client.briefed or (!client.roster.briefing and !client.second_part) or
                admission.slot >= previous.slot or admission.slot >= wire.cooperative_slots or
                admission.generation <= previous.generation) return error.UnexpectedAdmission;
            client.joined = admission;
            return .admitted;
        },
        .wrong_protocol => |required| {
            std.debug.print("server requires multiplayer protocol {d} (OpenReliant {s})\n", .{ required.protocol, required.release });
            return error.IncompatibleProtocol;
        },
        .roster => |roster| {
            const admission = client.joined orelse return error.UnexpectedMessage;
            if (client.leaving) return .idle;
            if (roster.pilots[admission.slot] == null or roster.pilots[admission.slot].?.generation != admission.generation)
                return error.UnexpectedMessage;
            if (roster.arena_floor < client.roster.arena_floor) return error.UnexpectedMessage;
            const returned = roster.lobby != null and roster.arena_floor > client.roster.arena_floor;
            if (returned) client.clearFlightView();
            client.roster = roster;
            // A session that is paused or loading sends its roster while it sends no views.
            if (roster.paused or roster.loading or returned) client.deadline = now + timeout;
            if (returned) return .arena_returned;
            if (client.latest == null and !client.second_part and (roster.lobby != null or roster.mission != null)) return .lobby;
            return .idle;
        },
        .tag_bomb_notice => |notice| return if (client.joined != null and !client.leaving) .{ .tag_bomb_notice = notice } else .idle,
        .shadow_notice => |notice| return if (client.joined != null and !client.leaving) .{ .shadow_notice = notice } else .idle,
        .uber_kill => |notice| return if (client.joined != null and !client.leaving) .{ .uber_kill = notice } else .idle,
        .vampires_notice => |notice| return if (client.joined != null and !client.leaving) .{ .vampires_notice = notice } else .idle,
        .beacon_notice => |notice| return if (client.joined != null and !client.leaving) .{ .beacon_notice = notice } else .idle,
        .pilot_notice => |notice| {
            if (client.joined == null or client.leaving) return .idle;
            const entry = &client.roster.pilots[notice.pilot.slot];
            if (notice.kind != .joined_flight and entry.* != null and entry.*.?.generation == notice.pilot.generation)
                entry.* = null;
            return .{ .pilot_notice = notice };
        },
        .chat_line => |line| return if (client.joined != null and !client.leaving) .{ .chat_line = line } else .idle,
        inline .attack_my_target, .back_off, .help_me_out => |request, tag| {
            const own = client.joined orelse return .idle;
            const asking = request.pilot orelse return error.UnexpectedMessage;
            if (client.leaving or client.latest == null or client.result_tick != null or asking.slot == own.slot) return .idle;
            return .{ .pilot_request = .{ .kind = @field(PilotAsk.Kind, @tagName(tag)), .request = request } };
        },
        .wreck => |wreck| return if (client.joined != null and !client.leaving) .{ .wreck = wreck } else .idle,
        .combat => |effects| return if (client.latest != null and !client.leaving and effects.arena_floor == client.roster.arena_floor) .{ .combat = effects } else .idle,
        .projectiles => |page| {
            const view = client.latest orelse return .idle;
            if (client.leaving or !view.hasOrdnance() or page.tick <= client.roster.arena_floor or page.tick > view.tick +| wire.ordnance.Page.max_age) return .idle;
            const entry = &client.projectiles[page.index()];
            if (entry.* == null or page.tick > entry.*.?.tick) entry.* = page;
            return .projectiles;
        },
        .mirror => |bytes| {
            const view = &(client.latest orelse return .idle);
            const tick = wire.mirror.Header.tickOf(bytes) orelse return error.InvalidMirror;
            if (client.leaving or view.mission == null or tick <= client.campaign_floor) return .idle;
            client.mirror.keep(bytes);
            return .mission_page;
        },
        .gates_page => |page| return client.keepMissionPage(&client.gates, page),
        .jump_page => |page| return client.keepMissionPage(&client.jumps, page),
        .scenery => |scenery| {
            if (client.joined == null or client.leaving or scenery.tick <= client.roster.arena_floor) return .idle;
            if (client.latest) |view| {
                if (view.scenario != scenery.scenario or scenery.tick > view.tick +| wire.ordnance.Page.max_age) return .idle;
            }
            if (client.scenery == null or scenery.tick > client.scenery.?.tick) client.scenery = scenery;
            return .scenery;
        },
        .hit_feedback => |feedback| return if (client.latest != null and client.result_tick == null and !client.leaving) .{ .hit_feedback = feedback } else .idle,
        .campaign_line => |line| {
            if (client.leaving or client.joined == null or (client.latest == null and client.roster.mission == null)) return .idle;
            if (client.latest) |view| {
                if (view.mission == null or line.tick > (view.tick -| client.campaign_floor) *| game.gameobj.ticks_per_step +| 100) return .idle;
            }
            return .{ .campaign_line = line };
        },
        .mission_music => |cue| {
            if (client.joined == null or client.leaving or client.result_tick != null) return .idle;
            client.music.add(cue);
            return .{ .mission_music = cue };
        },
        .pilot_page => |page| {
            if (client.joined == null or client.leaving or page.number > wire.max_pilot_pages) return .idle;
            if (client.latest) |*latest| if (page.tick <= latest.tick) return .idle;
            const entry = &client.pilot_pages[page.number - 1];
            if (entry.* == null or page.tick > entry.*.?.tick) entry.* = page;
            return client.acceptView(now);
        },
        .debrief => |state| {
            const slot = (client.joined orelse return error.UnexpectedMessage).slot;
            if (state.tick != client.result_tick or slot >= wire.cooperative_slots or !state.crew.present.isSet(slot))
                return error.UnexpectedMessage;
            client.debrief = state;
            return .debrief;
        },
        .campaign_next => |next| {
            if (next.second_part) {
                const current = client.latest orelse return error.UnexpectedMessage;
                const mission = current.mission orelse return error.UnexpectedMessage;
                if (client.result_tick != null or mission.second_part or mission.number != next.number or next.after < current.tick)
                    return error.UnexpectedMessage;
            } else if (next.after != client.result_tick) return error.UnexpectedMessage;
            client.startNextMission(next);
            return .campaign_next;
        },
        .campaign_movie => |tick| {
            const current = client.latest orelse return error.UnexpectedMessage;
            if (current.mission == null or tick != current.tick or client.result_tick != null or client.movie_tick != null)
                return error.UnexpectedMessage;
            client.movie_tick = tick;
            client.movie_pending = true;
            client.deadline = now + wire.campaign_movie_timeout + timeout;
            client.releaseFlight();
            client.weapons = null;
            client.sent_aim = null;
            return .campaign_movie;
        },
        .campaign_end => |tick| {
            if (tick != client.result_tick) return error.UnexpectedMessage;
            try net.send(client.conn, .{ .received_final = tick });
            client.deadline = now + timeout;
            client.leaving = true;
            return .campaign_end;
        },
        .i_am_dead => |tick| {
            if (tick != client.result_tick) return error.UnexpectedMessage;
            client.retired = true;
            client.leaving = true;
            return .campaign_retired;
        },
        .own_flight => |own| {
            if (client.joined == null or client.leaving or client.result_tick != null) return .idle;
            if (client.acked == null or own.received -% client.acked.? > 0) client.acked = own.received;
            if (client.own_flight) |held| if (own.tick -% held.tick <= 0) return .idle;
            client.own_flight = own;
            return .idle;
        },
        .commands => |commands| {
            if (client.joined == null or client.leaving or client.result_tick != null) return .idle;
            if (client.commands) |held| if (commands.tick -% held.tick <= 0) return .idle;
            client.commands = commands;
            return .idle;
        },
        .view, .finished, .campaign_result => |view| {
            if (client.joined == null) {
                // Flight updates can arrive before the reliable admission.
                return if (message == .view) .idle else error.UnexpectedMessage;
            }
            if (client.leaving or client.result_tick != null or client.roster.lobby != null or view.tick <= @max(client.campaign_floor, client.roster.arena_floor)) return .idle;
            if (client.latest) |latest| if (view.tick <= latest.tick) return .idle;
            if (client.next_mission) |number| {
                if (!client.briefed or view.mission == null or view.mission.?.number != number or view.mission.?.second_part != client.second_part) return .idle;
            }
            if (client.pending_view) |*pending| if (view.tick < pending.view.tick) return .idle;
            client.pending_view = .{ .view = view, .delivery = switch (message) {
                .view => .flight,
                .finished => .final,
                .campaign_result => .debrief,
                else => unreachable,
            } };
            return client.acceptView(now);
        },
        else => return error.UnexpectedMessage,
    }
}

pub const History = struct {
    pub const length = 64;
    entries: [length]wire.Flown = undefined,
    count: usize = 0,

    fn push(history: *History, flown: wire.Flown) void {
        if (history.count == length) {
            std.mem.copyForwards(wire.Flown, history.entries[0 .. length - 1], history.entries[1..]);
            history.count -= 1;
        }
        history.entries[history.count] = flown;
        history.count += 1;
    }

    /// The steps to send again with the one reaching `tick`, oldest first, in `out`: those
    /// just before it, and older ones whose press the host has not acknowledged (`acked`), the
    /// newest of them while there is room.
    fn resend(history: *const History, tick: i32, acked: ?i32, out: *[wire.Input.max_earlier]wire.Flown) []const wire.Flown {
        var end = history.count;
        while (end > 0 and history.entries[end - 1].tick -% tick >= 0) end -= 1;
        const recent = history.entries[end -| wire.Input.redundancy..end];
        const room = out.len - recent.len;
        var older: usize = 0;
        if (acked) |received| {
            var at = end - recent.len;
            while (at > 0 and older < room) {
                at -= 1;
                const flown = history.entries[at];
                if (flown.tick -% received <= 0) break;
                if (!flown.step.pressed()) continue;
                // Filled from the back, so the oldest ends up first.
                out[room - 1 - older] = flown;
                older += 1;
            }
        }
        std.mem.copyForwards(wire.Flown, out[0..older], out[room - older .. room]);
        @memcpy(out[older..][0..recent.len], recent);
        return out[0 .. older + recent.len];
    }

    /// The steps flown after `tick`, oldest first, and forgets the rest.
    pub fn after(history: *History, tick: i32) []const wire.Flown {
        var start: usize = 0;
        while (start < history.count and history.entries[start].tick -% tick <= 0) start += 1;
        std.mem.copyForwards(wire.Flown, history.entries[0 .. history.count - start], history.entries[start..history.count]);
        history.count -= start;
        return history.entries[0..history.count];
    }
};

test "the host's echo of the commands is taken without an event, and an older one is passed over" {
    var client: Client = .{ .expected_host = null, .joined = .{ .slot = 1, .generation = 7 } };
    try std.testing.expectEqual(.idle, try client.take(.{ .commands = .{ .tick = 40, .carried = 2 } }, 0));
    try std.testing.expectEqual(40, client.commands.?.tick);
    try std.testing.expectEqual(.idle, try client.take(.{ .commands = .{ .tick = 38, .carried = 1 } }, 0));
    try std.testing.expectEqual(2, client.commands.?.carried);
}

test "the flown history hands out the steps before and after a tick" {
    var history: History = .{};
    var tick: i32 = 4;
    while (tick <= 40) : (tick += 4) history.push(.{ .tick = tick, .command = .{} });
    var out: [wire.Input.max_earlier]wire.Flown = undefined;
    const earlier = history.resend(40, null, &out);
    try std.testing.expectEqual(wire.Input.redundancy, earlier.len);
    try std.testing.expectEqual(40 - 4 * wire.Input.redundancy, earlier[0].tick);
    try std.testing.expectEqual(36, earlier[earlier.len - 1].tick);

    // A press the host has not acknowledged is sent again, however old, oldest first.
    history.entries[1].step = .{ .toggle = true };
    history.entries[3].step = .{ .match_speed = true };
    history.entries[4].step = .{ .fire = true };
    const unacked = history.resend(40, 4, &out);
    // The press at 8 is older than the steps just before, which take in the one at 16.
    try std.testing.expectEqual(1 + wire.Input.redundancy, unacked.len);
    try std.testing.expectEqual(8, unacked[0].tick);
    try std.testing.expectEqual(16, unacked[1].tick);
    try std.testing.expectEqual(20, unacked[2].tick);
    // Once the host has it, only the steps just before go again.
    try std.testing.expectEqual(wire.Input.redundancy, history.resend(40, 8, &out).len);
    const later = history.after(32);
    try std.testing.expectEqual(2, later.len);
    try std.testing.expectEqual(36, later[0].tick);
}

const PendingView = struct { view: wire.Snapshot, delivery: enum { flight, final, debrief } };

fn acceptView(client: *Client, now: i64) !Event {
    const pending = if (client.pending_view) |*pending| pending else return .idle;
    const view = &pending.view;
    for (client.pilot_pages[0..view.pilot_pages]) |*entry| {
        const page = if (entry.*) |*page| page else return .idle;
        if (page.tick != view.tick or page.scenario != view.scenario) return .idle;
        try page.apply(&view.ships);
    }
    const delivery = pending.delivery;
    defer client.pending_view = null;
    if (view.pilot_pages != 0) try view.checkObjectivePilots(true);
    const admission = client.joined.?;
    // A flight view can overtake the reliable campaign seat update.
    if (delivery == .flight and view.mission != null and client.latest == null and (client.roster.briefing or client.next_mission != null)) {
        const ship = view.ships[admission.slot] orelse return .idle;
        if (ship.generation != admission.generation) return .idle;
    }
    if (client.latest) |*last| {
        const Leg = struct { number: u16, second_part: bool };
        const mission: ?Leg = if (view.mission) |state| .{ .number = state.number, .second_part = state.second_part } else null;
        const previous: ?Leg = if (last.mission) |state| .{ .number = state.number, .second_part = state.second_part } else null;
        if (last.scenario != view.scenario) return error.UnexpectedMessage;
        // The first moving view can overtake the reliable split transition.
        if (!std.meta.eql(previous, mission)) return if (delivery == .flight) .idle else error.UnexpectedMessage;
    }
    const ship = view.ships[admission.slot] orelse return error.MissingShip;
    if (ship.generation != admission.generation) return error.WrongShip;
    client.latest = view.*;
    client.next_mission = null;
    client.deadline = now + timeout;
    if (client.movie_tick) |tick| if (view.tick > tick) {
        client.movie_tick = null;
        client.movie_pending = false;
    };
    if (delivery == .debrief) {
        client.result_tick = view.tick;
        client.releaseFlight();
        return .campaign_result;
    }
    if (delivery == .final) {
        try net.send(client.conn, .{ .received_final = view.tick });
        client.leaving = true;
        return .finished;
    }
    return .snapshot;
}

pub fn run(client: *Client, io: Io, address: [:0]const u8, controls: Controls, leave_after: ?u32) !void {
    try client.open(io, address);
    defer client.close();
    try client.drive(io, controls, leave_after);
}

/// For the co-op checks: prints each ship's jump step that `page` shows and `last` didn't, as
/// `jump <tick> <slot> <out|in> <step>`, and `jump-end <tick> <slot>` for a jump that `page` no
/// longer shows.
fn reportJumps(last: *const wire.JumpPage, page: *const wire.JumpPage) void {
    for (page.items()) |jump| {
        const before = for (last.items()) |held| {
            if (held.slot == jump.slot) break held;
        } else null;
        if (before) |held| if (held.way == jump.way and held.step == jump.step) continue;
        std.debug.print("jump {d} {d} {t} {d}\n", .{ page.tick, jump.slot, jump.way, jump.step });
    }
    for (last.items()) |held| {
        for (page.items()) |jump| {
            if (jump.slot == held.slot) break;
        } else std.debug.print("jump-end {d} {d}\n", .{ page.tick, held.slot });
    }
}

pub fn drive(client: *Client, io: Io, controls: Controls, leave_after: ?u32) !void {
    if (client.call_sign == null) client.call_sign = wire.lobbyName("Rook");
    var steering: Steering = switch (controls) {
        .keyboard => .straight,
        .fixed => |value| value,
    };
    var firing = false;
    if (controls == .keyboard) std.debug.print("A steers left, S flies straight, D steers right, F fires, and Q leaves. Press Enter to send a key.\n", .{});
    var views: u32 = 0;
    var dying: [wire.slots]?u64 = @splat(null);
    var objectives: wire.Objectives = .none;
    var mission_view: ?wire.MissionView = null;
    var arena_floor: ?u32 = null;
    var ready_floor: ?u32 = null;
    var jumps_seen: wire.JumpPage = .{ .tick = 0 };
    while (true) {
        if (controls == .keyboard and client.joined != null and !client.leaving) switch (net.session_key()) {
            'a', 'A' => steering = .left,
            's', 'S' => steering = .straight,
            'd', 'D' => steering = .right,
            'f', 'F' => firing = !firing,
            '1'...'4' => |key| client.selectTeam(@fromBackingInt(@as(u2, @intCast(key - '1')))),
            'j', 'J' => client.requestCrewAction(.jump),
            'l', 'L' => client.requestCrewAction(.land),
            'e', 'E' => client.requestCrewAction(.eject),
            'q', 'Q' => try client.leave(io),
            'y', 'Y' => client.chooseDebrief(.ready),
            'r', 'R' => client.chooseDebrief(.replay),
            'n', 'N' => client.chooseDebrief(.advance),
            'c', 'C' => {
                var line: wire.chat.Line = .{};
                line.set("Check my six");
                const lobby = client.latest == null or client.result_tick != null;
                client.sendChat(.{ .to = if (lobby) .lobby else .flight, .text = line });
            },
            else => {},
        };
        client.fire_primary = firing;
        client.setFlight(steering.command());
        const event = try client.poll(io);
        if (client.jumps) |*page| if (page.tick != jumps_seen.tick) {
            reportJumps(&jumps_seen, page);
            jumps_seen = page.*;
        };
        switch (event) {
            .combat => std.debug.print("combat page\n", .{}),
            .projectiles => std.debug.print("projectiles page\n", .{}),
            .idle, .taken, .mission_page, .scenery, .campaign_line, .hit_feedback => {},
            .mission_music => |cue| {
                _ = client.music.take();
                std.debug.print("mission music {s} {s}\n", .{ if (cue.now) "now" else "fade", cue.track.slice() });
            },
            .chat_line => |line| std.debug.print("chat {t} {d} {s}\n", .{ line.scope, line.sender, line.text.slice() }),
            .pilot_request => |asked| std.debug.print("pilot request {t} {d}\n", .{ asked.kind, asked.request.pilot.?.slot }),
            .lobby => {
                if (client.roster.briefing) try client.finishBriefing(.{});
                // The pilot is ready at once in a co-op lobby, as it finishes the briefing at once.
                if (!client.roster.briefing and client.roster.mission != null and !client.roster.ready.isSet(client.joined.?.slot))
                    client.setLobbyReady(true);
                if (client.roster.lobby != null and client.roster.teams) std.debug.print("arena setup {d}\n", .{client.roster.arena_floor});
            },
            .tag_bomb_notice => |notice| std.debug.print("notice {s} {d} {d}\n", .{ @tagName(notice.event.kind), notice.event.pilot.slot, notice.event.other.slot }),
            .shadow_notice => |notice| std.debug.print("shadow-notice {s} {d}\n", .{ @tagName(notice.event.kind), notice.event.pilot.slot }),
            .uber_kill => |notice| std.debug.print("nuclear-strike {d} {d}\n", .{ notice.event.owner.slot, notice.event.victim.slot }),
            .vampires_notice => |notice| std.debug.print("vampires-notice {s}\n", .{@tagName(notice.event.change)}),
            .beacon_notice => |notice| std.debug.print("notice {s} {d}\n", .{ @tagName(notice.event.kind), notice.event.pilot.slot }),
            .pilot_notice => |notice| std.debug.print("pilot-notice {s} {d} {d}\n", .{ @tagName(notice.kind), notice.pilot.slot, notice.pilot.generation }),
            .wreck => |wreck| std.debug.print("wreck {d} {d} {d}\n", .{ wreck.pilot.participant.slot, wreck.pilot.ship.reuse, wreck.tick }),
            .campaign_result => {
                const result = client.latest.?.mission.?;
                std.debug.print("debrief {d} {d} {t}\n", .{ client.latest.?.tick, result.number, result.rating });
                if (result.finale()) {
                    std.debug.print("campaign finale\n", .{});
                    try client.leave(io);
                }
            },
            .campaign_movie => {
                const tick = client.takeMovie().?;
                std.debug.print("campaign movie {d}\n", .{tick});
                try client.finishMovie(tick);
            },
            .debrief => {
                const crew = client.debrief.?.crew;
                std.debug.print("debrief-crew {d} {d} {d} {d}\n", .{ crew.lead, crew.present.mask, crew.eligible.mask, crew.ready.mask });
            },
            .campaign_next => std.debug.print("{s} {d}\n", .{ if (client.second_part) "second part" else "briefing", client.next_mission.? }),
            .arena_returned => {
                objectives = .none;
                std.debug.print("arena lobby {d} {t}\n", .{ client.roster.arena_floor, client.roster.lobby.? });
            },
            .campaign_retired => {
                std.debug.print("campaign retired\n", .{});
                return;
            },
            .campaign_end, .closed => return,
            .admitted => {
                const admission = client.joined.?;
                std.debug.print("admitted {d} {d}\n", .{ admission.slot, admission.generation });
            },
            .snapshot, .finished => {
                if (event == .snapshot and ready_floor != client.roster.arena_floor) {
                    try client.flightReady(io);
                    ready_floor = client.roster.arena_floor;
                }
                const view = client.latest.?;
                if (view.scenario) |scenario| if (arena_floor != client.roster.arena_floor) {
                    const team = if (view.teams != null) client.roster.pilots[client.joined.?.slot] else null;
                    if (view.teams == null or team != null) {
                        arena_floor = client.roster.arena_floor;
                        std.debug.print("arena flight {d} {t} {s}\n", .{ arena_floor.?, scenario, if (team) |pilot| @tagName(pilot.team) else "free-for-all" });
                    }
                };
                views += 1;
                std.debug.print("view {d}", .{view.tick});
                for (view.ships) |entry| {
                    if (entry) |seen| {
                        std.debug.print(" {d} {d:.3} {d:.3}", .{ seen.generation, seen.position[0], seen.position[2] });
                    } else std.debug.print(" 0 0 0", .{});
                }
                std.debug.print("\n", .{});
                // A ship's death as this pilot sees it, for the session check: each view of a
                // dying ship with what is left of its spin-out, and the view it is gone in.
                for (view.ships, &dying, 0..) |entry, *was, slot| {
                    const now: ?u64 = if (entry) |seen| (if (seen.dying) seen.generation else null) else null;
                    if (was.*) |generation| if (now == null or now.? != generation) std.debug.print("death over {d} {d} {d}\n", .{ view.tick, slot, generation });
                    if (now) |generation| {
                        const left: i32 = if (entry.?.spin) |spin| spin.left else -1;
                        std.debug.print("dying {d} {d} {d} {d}\n", .{ view.tick, slot, generation, left });
                    }
                    was.* = now;
                }
                if (!std.meta.eql(objectives, view.objectives)) {
                    objectives = view.objectives;
                    showObjectives(view);
                }
                if (view.mission) |mission| {
                    if (!std.meta.eql(mission_view, @as(?wire.MissionView, mission))) {
                        std.debug.print("mission {d} lead {d} jump {any} warp {any}\n", .{
                            mission.number, mission.lead orelse wire.slots, mission.travel.jump, mission.travel.warp,
                        });
                        mission_view = mission;
                    }
                }
                if (event == .finished) {
                    std.debug.print("finished {d}\n", .{view.tick});
                } else if (leave_after == views) try client.leave(io);
            },
        }
        try io.sleep(.fromMilliseconds(poll_ms), .awake);
    }
}

fn showObjectives(view: wire.Snapshot) void {
    if (view.objectives != .six_beacons) return;
    for (view.objectives.six_beacons, 0..) |beacon, index| switch (beacon) {
        .carried => |slot| std.debug.print("beacon {d} {d} carried {d} {d}\n", .{ view.tick, index, slot, view.ships[slot].?.generation }),
        .loose => |p| std.debug.print("beacon {d} {d} loose {d:.3} {d:.3} {d:.3}\n", .{ view.tick, index, p[0], p[1], p[2] }),
    };
}
