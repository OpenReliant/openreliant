//! Own the transport and route its callbacks to the current host and pilot.
const std = @import("std");
const net = @import("transport.zig");
const wire = @import("wire.zig");
const Arena = @import("arena.zig");
const credential = @import("identity.zig");
const Host = @import("server.zig");
const LaunchWait = @import("launch_wait.zig");
const Metrics = @import("metrics.zig");
const Advertiser = @import("advertise.zig");
const faulty = @import("faulty.zig");
const HeadlessUpdates = @import("headless_updates.zig");
pub const Client = @import("client.zig");

pub const default_port = 27020;
const default_round_ticks = 250;
const max_certificate = 4096;
const max_root_key = 512;
const Role = enum { host, join };
var current: struct { host: ?*Host = null, client: ?*Client = null } = .{};

comptime {
    if (@import("network_options").enabled) {
        @export(&status, .{ .name = "session_status" });
        @export(&logTransport, .{ .name = "session_log" });
    }
}

fn status(conn: net.Connection, event: net.Status, identity: ?[*:0]const u8) callconv(.c) void {
    const name = if (identity) |value| std.mem.span(value) else null;
    if (current.client) |client| {
        if (client.conn == conn) return client.status(conn, event, name);
    }
    if (current.host) |host| return host.status(conn, event, name);
    if (current.client != null) net.session_close(conn, .none);
}

/// Logs a message of the transport's. It can come from the transport's own thread.
fn logTransport(level: net.LogLevel, message: [*:0]const u8) callconv(.c) void {
    const log = std.log.scoped(.transport);
    switch (level) {
        inline else => |tag| @field(log, @tagName(tag))("{s}", .{message}),
    }
}

fn number(value: []const u8) !u32 {
    const parsed = try std.fmt.parseInt(u32, value, 10);
    return if (parsed != 0) parsed else error.InvalidCount;
}

pub const Identity = struct {
    root_path: []const u8,
    certificate_path: []const u8,

    fn load(identity: Identity, io: std.Io, gpa: std.mem.Allocator, directory: std.Io.Dir) !void {
        const root = try directory.readFileAlloc(io, identity.root_path, gpa, .limited(max_root_key));
        defer gpa.free(root);
        const certificate = try directory.readFileAlloc(io, identity.certificate_path, gpa, .limited(max_certificate));
        defer {
            std.crypto.secureZero(u8, certificate);
            gpa.free(certificate);
        }
        if (certificate.len == 0) return error.InvalidTransportIdentity;
        try initTransport(root, certificate);
    }
};

pub const HostOptions = struct {
    address: [:0]const u8,
    game_directory: ?std.Io.Dir = null,
    mode: Arena.Mode = .training,
    mission: ?u16 = null,
    players: u8 = wire.slots,
    launch_wait: LaunchWait = .{},
    metrics: ?std.Io.net.IpAddress = null,
    ticks: ?u32,
    teams: bool = false,
    arena_options: @import("openreliant").engine.game.deathmatch.Options = .{},
    repeat_rounds: bool = false,
    /// The difficulty a co-op campaign's missions are flown at.
    difficulty: @import("openreliant").engine.game.collision.Difficulty = .easy,
    invite_address: ?std.Io.net.IpAddress = null,
    advertise: ?Advertiser.Config = null,
    /// The name the game shows in LAN lists, or null to stay out of them.
    lan_name: ?[]const u8 = null,
    check_updates: bool = false,
};

fn initTransport(root: ?[]const u8, certificate: ?[]const u8) !void {
    if (!net.session_init(if (root) |r| r.ptr else null, if (root) |r| r.len else 0, if (certificate) |cert| cert.ptr else null, @intCast(if (certificate) |cert| cert.len else 0), wire.capacity))
        return error.InvalidTransportIdentity;
}

fn initAutomatic(server: *const credential.Server, io: std.Io) !void {
    var certificate = try server.hostCertificate(io);
    defer certificate.wipe();
    try initTransport(&credential.openSshKey(server.issuer.public_key), certificate.slice());
}

/// A listener and a local pilot sharing one transport instance. The local pair is created
/// inside the process, so remote admission can never take the host pilot's reservation.
pub const LocalGame = struct {
    gpa: std.mem.Allocator,
    directory: std.Io.Dir,
    server: credential.Server,
    host: Host,
    /// Who the game is open to. Past the local network, `advertiser` takes players to it
    /// through the first of `directories`.
    reach: Reach,
    advertiser: ?Advertiser,
    directories: []const u8,
    name: wire.CallSign,
    port: u16,
    /// The listener of the players who came through the directory, kept while the game is a
    /// LAN game again, so that they stay.
    ice_listener: u32,

    pub const Reach = @import("openreliant").engine.game.interface.Connection.Lobby.Reach;
    /// What the list calls the game of a host with no call sign.
    const unnamed_game = "OpenReliant game";

    /// `directories` are the directory URLs the game can be opened through, which the caller
    /// keeps for as long as the game runs, or empty where it can only be a LAN game.
    pub fn start(io: std.Io, gpa: std.mem.Allocator, directory: std.Io.Dir, client: *Client, port: u16, call_sign: wire.CallSign, mission: ?u16, directories: []const u8) !*LocalGame {
        const game = try gpa.create(LocalGame);
        errdefer gpa.destroy(game);
        game.gpa = gpa;
        game.directory = directory;
        game.reach = .lan;
        game.advertiser = null;
        game.directories = directories;
        game.name = call_sign;
        game.port = port;
        game.ice_listener = 0;
        game.server = try .load(io, directory);
        errdefer game.server.wipe();
        try initAutomatic(&game.server, io);
        errdefer net.session_deinit();
        const arena = try Arena.create(gpa, .training, io, directory);
        errdefer arena.destroy();
        game.host = .{
            .io = io,
            .arena = arena,
            .signer = &game.server,
            .lan_only = true,
            .arena_directory = if (mission == null) directory else null,
            .start = .{ .lobby = .{ .mission = mission } },
            .player_limit = if (mission != null) wire.cooperative_slots else wire.slots,
        };

        var address_buffer: [credential.Invite.max_address]u8 = undefined;
        const address = try std.fmt.bufPrintSentinel(&address_buffer, "[::]:{d}", .{port}, 0);
        try game.host.open(address, null);
        errdefer game.host.close();
        // Players on the local network find the game in their LAN list.
        game.host.openDiscovery(try std.Io.net.IpAddress.parse("::", port), call_sign.slice());
        var server_end: net.Connection = 0;
        var client_end: net.Connection = 0;
        if (!net.session_local_pair(&server_end, &client_end)) return error.ConnectFailed;
        game.host.takeLocalPilot(server_end, call_sign);
        client.local(io, client_end);
        current = .{ .host = &game.host, .client = client };
        return game;
    }

    /// Whether the game can be opened to players beyond the local network.
    pub fn canShare(game: *const LocalGame) bool {
        return game.directories.len != 0;
    }

    /// Opens the game to the local network alone, to invited players, or to everyone. The
    /// players already in it stay.
    pub fn openTo(game: *LocalGame, reach: Reach) void {
        if (reach == game.reach or !game.canShare()) return;
        game.reach = reach;
        if (reach == .lan) return game.unpublish();
        if (game.advertiser) |*publisher| return publisher.setUnlisted(reach == .invite);
        game.advertiser = Advertiser.init(game.host.io, .{
            .origins = game.directories,
            // The list shows the game under its host's call sign.
            .name = if (game.name.slice().len != 0) game.name.slice() else unnamed_game,
            .description = "",
            .address = null,
            .port = game.port,
            .hosting = .player_hosted,
            .rendezvous = true,
            .unlisted = reach == .invite,
        }, &game.server) catch |err| {
            std.log.warn("could not open the game beyond the LAN: {t}", .{err});
            game.reach = .lan;
            return;
        };
        game.advertiser.?.ice_listener = game.ice_listener;
        game.ice_listener = 0;
        game.host.directory_session = game.advertiser.?.session;
    }

    /// Takes the game off the directory. The players who came through it stay.
    fn unpublish(game: *LocalGame) void {
        if (game.advertiser) |*publisher| {
            game.ice_listener = publisher.keepListener();
            publisher.close(game.host.io);
        }
        game.advertiser = null;
        game.host.directory_session = null;
    }

    /// Keeps the game published and passes the signals of the players coming through the
    /// directory. Call it where the host is pumped.
    pub fn share(game: *LocalGame) void {
        if (game.advertiser) |*publisher| publisher.tick(&game.host, game.host.now());
    }

    pub fn launch(game: *LocalGame) !void {
        if (!game.host.canLaunch()) return;
        const lobby = game.host.start.lobby;
        if (lobby.mission) |mission| {
            game.host.beginBriefing(mission, game.directory);
            return;
        }
        try game.host.startArena();
    }

    pub fn detachPilot(client: *Client) void {
        current.client = null;
        client.close();
    }

    pub fn stop(game: *LocalGame, client: ?*Client) void {
        current = .{};
        if (client) |local_pilot| local_pilot.close();
        game.unpublish();
        if (game.ice_listener != 0) net.session_listen_close(game.ice_listener);
        game.ice_listener = 0;
        game.host.close();
        net.session_deinit();
        game.host.arena.destroy();
        game.server.wipe();
        game.gpa.destroy(game);
    }
};

pub fn serve(io: std.Io, gpa: std.mem.Allocator, directory: std.Io.Dir, identity: ?Identity, options: HostOptions) !void {
    const limit: u8 = if (options.mission != null) wire.cooperative_slots else wire.slots;
    if (options.players < Host.pilots_to_start or options.players > limit) return error.InvalidPlayerLimit;
    if (options.launch_wait.minimum < Host.pilots_to_start or options.launch_wait.minimum > options.players)
        return error.InvalidMinimumPlayers;
    var server: ?credential.Server = null;
    defer if (server) |*automatic| automatic.wipe();
    if (identity) |managed| {
        try managed.load(io, gpa, directory);
    } else {
        server = try .load(io, directory);
        try initAutomatic(&server.?, io);
    }
    defer net.session_deinit();
    const host = try gpa.create(Host);
    defer gpa.destroy(host);
    var exporter: Metrics = undefined;
    if (options.metrics) |address| try exporter.open(io, address, options.players);
    defer if (options.metrics != null) exporter.close();
    const game_directory = options.game_directory orelse directory;
    const scenario = options.mode.scenario();
    const wait_in_lobby = scenario != null and (options.launch_wait.delay_us != 0 or options.teams or options.repeat_rounds);
    const arena = try Arena.createWithOptions(gpa, if (wait_in_lobby) .training else options.mode, options.arena_options, io, game_directory);
    host.* = .{
        .io = io,
        .arena = arena,
        .player_limit = options.players,
        .launch_wait = options.launch_wait,
        .metrics = if (options.metrics != null) &exporter else null,
        .arena_directory = if (scenario != null) game_directory else null,
        .arena_teams = options.teams,
        .arena_options = options.arena_options,
        .repeat_rounds = options.repeat_rounds,
        .campaign_difficulty = options.difficulty,
        .start = if (wait_in_lobby) .{ .lobby = .{ .scenario = scenario.? } } else .automatic,
        .signer = if (server) |*automatic| automatic else null,
        .campaign_start = if (options.mission) |mission| .{ .number = mission, .directory = game_directory } else null,
    };
    defer host.arena.destroy();
    current.host = host;
    defer current.host = null;
    const invite: ?credential.Invite = if (server) |*automatic|
        if (options.invite_address) |address| .{ .address = address, .key = automatic.issuer.public_key } else null
    else
        null;
    var advertiser: ?Advertiser = if (options.advertise) |config|
        try Advertiser.init(io, config, if (server) |*automatic| automatic else return error.ManagedIdentityCannotAdvertise)
    else
        null;
    defer if (advertiser) |*publisher| publisher.close(io);
    if (advertiser) |publisher| host.directory_session = publisher.session;
    if (options.lan_name) |name| host.openDiscovery(try std.Io.net.IpAddress.parseLiteral(options.address), name);
    var update_check: HeadlessUpdates = .{};
    defer update_check.close();
    try host.run(options.address, options.ticks, invite, if (advertiser) |*publisher| publisher else null, if (options.check_updates) &update_check else null);
}

fn controls(value: []const u8) !Client.Controls {
    if (std.mem.eql(u8, value, "keyboard")) return .keyboard;
    return .{ .fixed = std.meta.stringToEnum(Client.Steering, value) orelse return error.InvalidSteering };
}

pub fn directAddress(text: []const u8) !std.Io.net.IpAddress {
    const IpAddress = std.Io.net.IpAddress;
    // An IPv6 address with an explicit port must be in brackets.
    const address = IpAddress.parse(text, default_port) catch literal: {
        var address = try IpAddress.parseLiteral(text);
        if (std.mem.endsWith(u8, text, "]")) address.setPort(default_port);
        break :literal address;
    };
    if (address.getPort() == 0 or !credential.Invite.hasAddress(address)) return error.InvalidAddress;
    return address;
}

/// The clients of `faulty.zig`, which the session check joins a host with.
const Fault = enum { stall, intrude };

fn join(io: std.Io, args: []const [:0]const u8) !void {
    if (args.len > 1) if (std.meta.stringToEnum(Fault, args[1])) |fault| switch (fault) {
        .stall => {
            if (args.len != 3) return error.InvalidSessionArguments;
            try initTransport(null, null);
            defer net.session_deinit();
            var buffer: [credential.Invite.max_address]u8 = undefined;
            const address = try std.fmt.bufPrintSentinel(&buffer, "{f}", .{try directAddress(args[0])}, 0);
            return faulty.stall(io, address, try number(args[2]));
        },
        .intrude => {
            if (args.len != 2) return error.InvalidSessionArguments;
            var client: Client = undefined;
            try connect(&client, io, args[0]);
            defer disconnect(&client);
            return faulty.intrude(&client, io);
        },
    };
    const steering = if (args.len > 1) try controls(args[1]) else .keyboard;
    const limit = if (args.len > 2) try number(args[2]) else null;
    var client: Client = undefined;
    try connect(&client, io, args[0]);
    defer disconnect(&client);
    try client.drive(io, steering, limit);
}

pub fn connect(client: *Client, io: std.Io, target: []const u8) !void {
    if (std.mem.startsWith(u8, target, credential.RendezvousInvite.prefix)) {
        const shared = try credential.RendezvousInvite.parse(target);
        try initTransport(&credential.openSshKey(shared.key), null);
        errdefer net.session_deinit();
        client.* = .{ .expected_host = credential.host_name, .expected_session = shared.session };
        try client.openThrough(io, shared);
        current.client = client;
        return;
    }
    const listing = if (std.mem.startsWith(u8, target, credential.DirectoryInvite.prefix)) try credential.DirectoryInvite.parse(target) else null;
    const invite = if (listing) |entry| entry.invite else if (std.mem.startsWith(u8, target, credential.Invite.prefix))
        try credential.Invite.parse(target)
    else
        null;
    const endpoint = if (invite) |value| value.address else directAddress(target) catch resolved: {
        var job = try @import("resolve.zig").parse(target, default_port);
        var progress: @import("openreliant").engine.web.Progress = .{};
        break :resolved try job.run(io, &progress);
    };
    var buffer: [credential.Invite.max_address]u8 = undefined;
    const address = try std.fmt.bufPrintSentinel(&buffer, "{f}", .{endpoint}, 0);
    try initTransport(if (invite) |value| &credential.openSshKey(value.key) else null, null);
    errdefer net.session_deinit();
    client.* = .{ .expected_host = if (invite != null) credential.host_name else null, .expected_session = if (listing) |entry| entry.session else null };
    try client.open(io, address);
    current.client = client;
}

pub fn disconnect(client: *Client) void {
    client.close();
    current.client = null;
    net.session_deinit();
}

fn play(io: std.Io, address: [:0]const u8, expected_host: ?[]const u8, steering: Client.Controls, limit: ?u32) !void {
    var client: Client = .{ .expected_host = expected_host };
    current.client = &client;
    defer current.client = null;
    try client.run(io, address, steering, limit);
}

pub fn run(io: std.Io, gpa: std.mem.Allocator, args: []const [:0]const u8) !u8 {
    if (args.len == 0) return error.InvalidSessionArguments;
    const role = std.meta.stringToEnum(Role, args[0]) orelse return error.InvalidSessionRole;
    if (role == .join and args.len >= 2 and args.len <= 4) {
        try join(io, args[1..]);
        return 0;
    }
    const min_args: usize = if (role == .host) 4 else 6;
    if (args.len < min_args or args.len > min_args + 1) return error.InvalidSessionArguments;
    const limit = if (args.len > min_args) try number(args[min_args]) else null;
    const identity: Identity = .{ .root_path = args[2], .certificate_path = args[3] };

    switch (role) {
        .host => try serve(io, gpa, .cwd(), identity, .{ .address = args[1], .ticks = limit orelse default_round_ticks }),
        .join => {
            try identity.load(io, gpa, .cwd());
            defer net.session_deinit();
            try play(io, args[1], args[4], try controls(args[5]), limit);
        },
    }
    return 0;
}

test "a client can trust a different host after disconnecting" {
    if (!@import("network_options").enabled) return error.SkipZigTest;
    const KeyPair = std.crypto.sign.Ed25519.KeyPair;
    const first = try KeyPair.generateDeterministic(@splat(1));
    const second = try KeyPair.generateDeterministic(@splat(2));
    const first_key = credential.openSshKey(first.public_key);
    const second_key = credential.openSshKey(second.public_key);
    try initTransport(&first_key, null);
    net.session_deinit();
    try initTransport(&second_key, null);
    net.session_deinit();
}

test "direct addresses accept an optional port" {
    for ([_][]const u8{ "127.0.0.1", "::1", "[::1]" }) |text|
        try std.testing.expectEqual(default_port, (try directAddress(text)).getPort());
    for ([_][]const u8{ "127.0.0.1:27200", "[::1]:27200" }) |text|
        try std.testing.expectEqual(27200, (try directAddress(text)).getPort());
    try std.testing.expectError(error.InvalidAddress, directAddress("127.0.0.1:0"));
}

test {
    std.testing.refAllDecls(wire);
}
