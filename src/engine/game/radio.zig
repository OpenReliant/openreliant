//! The radio's reports, the lines the pilots say with their faces in the radio's window (`Radio`).
//! The reports (`Report`) wait their time and are then said as lines: PERMISSION TO LAND's answer
//! and the wingmen's replies to their commands (`wingmen`) queue them. The remarks (`Remarks`) are
//! the lines the game has the pilots say by itself: the reminders to land and to jump, the warning
//! of a missile, and the words on a kill, a ship lost, a pilot ejecting, a hit on the player and a
//! launch. The radio's menu (`menu`), which the display's window 11 shows, reaches the wingmen,
//! the enemy and the base. [`radio.md`](../../../docs/engine/radio.md) describes it.
//!
//! **Unknown:** its source file. The code, from `0x00453A70` to `0x00456F00`, lies between
//! `videoreports.cpp`'s and `Executor.cpp`'s, after the director's camera and the missions'
//! binding, and no string places it; this module is named for what it does.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const log = std.log.scoped(.radio);

const hog = @import("../../formats/hog.zig");
const bigfile = @import("bigfile.zig");
const aigeneric = @import("aigeneric.zig");
const ailand = @import("ailand.zig");
const cbox = @import("cbox.zig");
const create = @import("create.zig");
const collision = @import("collision.zig");
const gameobj = @import("gameobj.zig");
const hog_snd = @import("hog_snd.zig");
const hudmovie = @import("hudmovie.zig");
const pilots = @import("pilots.zig");
const players = @import("players.zig");
const recordings = @import("recordings.zig");
const additions = @import("additions.zig");
const text_files = @import("language/text_files.zig");
const hooks = @import("../hooks.zig");
const Windows = @import("hud/windows.zig").Windows;
const input = @import("../input.zig");
const vm = @import("../vm.zig");
const events = @import("mission/events.zig");

pub const wingmen = @import("radio/wingmen.zig");
pub const menu = @import("radio/menu.zig");

test {
    std.testing.refAllDecls(@This());
}

/// The lines `stem` numbered from `first` to `last`, as `_amt_001.ut`, as the radio's tables list
/// them.
pub fn numbered(comptime stem: []const u8, comptime first: u16, comptime last: u16) [last - first + 1][]const u8 {
    var names: [last - first + 1][]const u8 = undefined;
    for (&names, first..) |*name, number| name.* = std.fmt.comptimePrint("{s}{d:0>3}.ut", .{ stem, number });
    return names;
}

test numbered {
    const names = comptime numbered("_amt_", 9, 13);
    try std.testing.expectEqual(5, names.len);
    try std.testing.expectEqualStrings("_amt_009.ut", names[0]);
    try std.testing.expectEqualStrings("_amt_013.ut", names[4]);
}

/// How long PERMISSION TO LAND goes unheard once heard, in the timer's ticks (`0x00453FC2`).
pub const permission_every: u32 = 500;

/// `permission_to_land` (`0x00453DE0`), as the player presses PERMISSION TO LAND outside a
/// multiplayer mission (`frame_controls`, `0x0041466A`), the timer at `game_ticks`: heard at most
/// once in `permission_every` ticks (`permission_heard_from`).
///
/// In training (`create.Objects.training`), where the script's `landing_cleared` is set, the pilot
/// asks (`playerSays`, `hud_012`), and the flight instructor answers in `report_delay` ticks
/// (`trnglnd_001`) and clears the player's ship to land. Otherwise, unless the ship is landing
/// already, the pilot asks, and the bridge of the player's carrier, the ship it launched from,
/// answers in `report_delay` ticks (`bridgeLine`): where `landing_cleared` is set it clears the
/// ship, by a line the script's `mission_success` picks at random from its lines, and otherwise it
/// refuses, by one of the refusals. A ship cleared lands on that carrier (`ailand`). A report
/// that finds the radio's reports all taken is not said, and a ship refused that way is not
/// cleared either. The radio's menu asks too (`menu.Page.permission_to_land`). Mods' scripts can
/// hook it (`permission_to_land`).
///
/// **Fix:** the game reads through a null pointer where the player's ship launched from no
/// carrier; OpenReliant asks nothing.
///
/// **Improvement:** the game records the carrier only after a launch from the Reliant or the
/// Yamato. OpenReliant asks only where the player's carrier offers a landing
/// (`ailand.landingCarrier`), and asks nothing otherwise, as where there is no carrier.
///
/// Not ported: the debug line it writes naming the mission's rating, which nothing shows; and a
/// network game's side of it, in which a remote player's ship is cleared whatever the script
/// says: OpenReliant's host asks for every pilot alike.
pub fn permissionToLand(world: gameobj.World, game_ticks: u32) void {
    if (hooks.enter(.permission_to_land, permissionToLand, .{ world, game_ticks })) |done| return done;
    const player = world.player;
    if (game_ticks < player.permission_heard_from) return;
    player.permission_heard_from = game_ticks + permission_every;
    const all = world.objects;
    const variables = world.variables orelse return;
    const radio = world.radio;
    if (all.training()) {
        if (variables.landing_cleared == 0) return;
        playerSays(world, request_line);
        if (radio) |heard| {
            const place = heard.freeReport() orelse return;
            var film: [report_text_size]u8 = undefined;
            heard.reports[place] = .{
                .speaker = .of(all, instructor),
                .about = all.player,
                .name = instructor_name,
                .due = game_ticks + report_delay,
                .film = .of(std.mem.print(&film, "pilots\\{s}.fm8", .{instructor_film}) catch hudmovie.static_film),
                .speech = .of(instructor_line),
            };
        }
        land(world);
        return;
    }
    if (landing(all)) return;
    const carrier = ailand.landingCarrier(world) orelse return;
    playerSays(world, request_line);
    const cleared = variables.landing_cleared != 0;
    if (radio) |heard| {
        const lines = if (cleared) clearances(variables.mission_success) else &refusals;
        if (!reportBridge(world, heard, carrier, lines, game_ticks)) return;
    }
    if (cleared) land(world);
}

/// The lead's PERMISSION TO LAND request in co-op (0x00454041). The host validates it and
/// gives the landing order to the wing as one operation. The radio report has its own delay.
pub fn crewLanding(world: gameobj.World, lead: u16) void {
    const all = world.objects;
    const variables = world.variables orelse return;
    if (variables.mission_over != 0 or all.slots[lead].running(.land) != null) return;
    const pilot = &all.player_states[lead];
    const now = world.clock.game_ticks;
    if (now < pilot.permission_heard_from) return;
    pilot.permission_heard_from = now + permission_every;
    const carrier = pilot.carrier orelse return;
    const at = carrier.resolve(all) orelse return;
    if (all.slots[at].landing != .reliant) return;
    const cleared = variables.landing_cleared != 0;
    playerSays(world, request_line);
    if (world.radio) |heard| {
        const lines = if (cleared) clearances(variables.mission_success) else &refusals;
        if (!reportBridge(world, heard, at, lines, now)) return;
    }
    if (!cleared) return;
    for (all.player_states[0..all.playerSlotCount()], 0..) |*state, index| {
        const slot: u16 = @intCast(index);
        if (!all.hasBoundPlayerShip(slot) or all.slots[slot].object.flags.outOfAction() or all.slots[slot].running(.land) != null) continue;
        const launched_from = state.carrier orelse continue;
        const home = launched_from.resolve(all) orelse continue;
        if (all.slots[home].landing != .reliant) continue;
        _ = aigeneric.giveShip(.of(world), slot, .land, home, null);
    }
}

/// A report of the bridge of `carrier` to the player, said `report_delay` ticks after
/// `game_ticks`: one of `lines`, as its officer says it (`bridgeLine`), under the name of the
/// Yamato's officer where the carrier is a Yamato and the Reliant's otherwise. False where the
/// radio's reports are all taken. A carrier's type can't name an officer of its own yet, so a
/// mod's carrier answers in the Reliant's voice
/// ([#1340](https://github.com/OpenReliant/openreliant/issues/1340)).
fn reportBridge(world: gameobj.World, radio: *Radio, carrier: u16, lines: []const []const u8, game_ticks: u32) bool {
    const place = radio.freeReport() orelse return false;
    const all = world.objects;
    var speech: [report_text_size]u8 = undefined;
    const said = bridgeLine(&speech, all, carrier, pick(world, lines));
    radio.reports[place] = .{
        .speaker = .of(all, if (all.slots[carrier].object.type.base() == .yamato) yamato_bridge else reliant_bridge),
        .about = all.player,
        .name = bridge_name,
        .due = game_ticks + report_delay,
        .film = .of(said.film),
        .speech = .of(said.speech),
    };
    return true;
}

/// The pilot's own line asking for backup (`0x004F0E98`).
pub const backup_request_line = "hud_013.ut";

/// The ends of the bridge's lines sending backup (`0x004EF7A4`) and refusing it (`0x004EF7C0`).
const backup_lines = struct {
    const sent = numbered("_reqbk_", 1, 7);
    const refused = numbered("_reqbk_", 8, 14);
};

/// `comms_request_backup` (`0x004558D0`), the radio menu's REQUEST BACKUP: the pilot asks
/// (`playerSays`, `hud_013`). Where the mission has backup to send (`vm.Variables.backup_available`)
/// and REQUEST BACKUP has not brought it yet this mission (`Remarks.backup_called`), the player's
/// ship has its PlayerWantsBackup, on which the script sends it (`events.wantsBackup`), and the
/// bridge of the carrier the ship launched from answers that it comes; otherwise the bridge
/// refuses. The bridge answers in `report_delay` ticks (`reportBridge`), unless the radio's reports
/// are all taken.
///
/// **Fix:** the game reads through a null pointer where the player's ship launched from no
/// carrier; OpenReliant makes no report.
pub fn requestBackup(world: gameobj.World) void {
    requestBackupBy(world, true);
}

/// `requestBackup`, with the pilot's own line said here where `says` is set. The host asks for a
/// joined pilot, whose machine says the line. The crew shares the mission's backup, as it shares
/// the mission's script.
pub fn requestBackupBy(world: gameobj.World, says: bool) void {
    if (says) playerSays(world, backup_request_line);
    const remarks = &world.player.remarks;
    const available = if (world.variables) |variables| variables.backup_available != 0 else false;
    const sent = available and !remarks.backup_called;
    if (sent) {
        events.wantsBackup(world);
        remarks.backup_called = true;
    }
    const carrier = world.player.carrierIn(world.objects) orelse return;
    const radio = world.radio orelse return;
    _ = reportBridge(world, radio, carrier, if (sent) &backup_lines.sent else &backup_lines.refused, world.clock.game_ticks);
}

/// The player's ship lands on the carrier it launched from (`order_push`, Land).
fn land(world: gameobj.World) void {
    const carrier = world.player.carrierIn(world.objects) orelse return;
    const ctx: aigeneric.Context = .of(world);
    _ = aigeneric.giveShip(ctx, world.objects.player, .land, carrier, null);
}

/// How long a report waits before it is said, in the timer's ticks (`0x00453E40`).
pub const report_delay: u32 = 300;

/// Who speaks for the carriers and the training: the Yamato's bridge officer and the Reliant's,
/// pilots `0x54` and `0x3C` of the pilots' table (`0x00453E22`, `0x00453E68`), and the flight
/// instructor, pilot `0x52` (`0x004542B8`).
const yamato_officer: u16 = 0x54;
const reliant_officer: u16 = 0x3C;
const flight_instructor: u16 = 0x52;

/// Whose PERMISSION TO LAND's answers are, and the strings that name them.
const yamato_bridge: i32 = pilot_base + yamato_officer;
const reliant_bridge: i32 = pilot_base + reliant_officer;
const bridge_name: u16 = 0x44;
const instructor: i32 = pilot_base + flight_instructor;
const instructor_name: u16 = 0x100;

/// The flight instructor's film and line (`0x00505090`, `0x004F0D6C`), and the pilot's own line
/// asking to land (`0x004F0D8C`).
const instructor_film = "VirtFlt_Ins";
const instructor_line = "trnglnd_001.ut";
const request_line = "hud_012.ut";

/// The ends of the bridge's lines clearing a ship to land, for a mission the script rates a
/// success or better (`0x004EF734`), a partial failure or a partial success (`0x004EF758`), and
/// any other (`0x004EF774`); and those refusing it (`0x004EF794`).
const clearance_lines = struct {
    const success = [_][]const u8{ "_lnd_001.ut", "_lnd_002.ut", "_lnd_003.ut", "_lnd_004.ut", "_lnd_005.ut", "_lnd_006.ut", "_lnd_007.ut", "_lnd_008.ut", "_lnd_009.ut" };
    const partial = [_][]const u8{ "_lnd_010.ut", "_lnd_011.ut", "_lnd_012.ut", "_lnd_013.ut", "_lnd_014.ut", "_lnd_015.ut", "_lnd_016.ut" };
    const failure = [_][]const u8{ "_lnd_017.ut", "_lnd_018.ut", "_lnd_019.ut", "_lnd_020.ut", "_lnd_021.ut", "_lnd_022.ut", "_lnd_023.ut", "_lnd_024.ut" };
};
const refusals = [_][]const u8{ "_lnd_den_01.ut", "_lnd_den_02.ut", "_lnd_den_03.ut", "_lnd_den_04.ut" };

/// The bridge's lines clearing a ship to land for a mission rated `outcome` (`0x00453EA5`).
fn clearances(outcome: vm.Variables.Outcome) []const []const u8 {
    return switch (outcome) {
        .partial_failure, .partial_success => &clearance_lines.partial,
        .success, .success_bonus => &clearance_lines.success,
        else => &clearance_lines.failure,
    };
}

/// `0x00453620`: the bridge's line ending in `suffix`, written into `buffer`, and the film of the
/// officer who says it: the Yamato's, `yam` and `Yam_Brdge_Off`, where the carrier is a Yamato or
/// explodes; the Reliant's, `rel` and `Rel_Brdge_Off`, otherwise.
fn bridgeLine(buffer: []u8, all: *const create.Objects, carrier: u16, suffix: []const u8) struct { speech: []const u8, film: []const u8 } {
    const object = &all.slots[carrier].object;
    const yamato = object.type.base() == .yamato or object.flags.exploding;
    const prefix = if (yamato) "yam" else "rel";
    return .{
        .speech = std.mem.print(buffer, "{s}{s}", .{ prefix, suffix }) catch suffix,
        .film = if (yamato) "pilots\\Yam_Brdge_Off.fm8" else "pilots\\Rel_Brdge_Off.fm8",
    };
}

/// `0x004566C0` with `0x004536D0`: the pilot's own line ending in `line`, said at once without the
/// window, in the male voice (`mp`) or the female one (`fp`) by the pilot's sex (`input.Player.female`),
/// ending the line playing. An arena (`multiplayer_mission`) says nothing (`0x004566C7`).
pub fn playerSays(world: gameobj.World, line: []const u8) void {
    if (world.damage_rules == .arena) return;
    const radio, const ctx = onAir(world) orelse return;
    var buffer: [report_text_size]u8 = undefined;
    const speech = std.mem.print(&buffer, "{s}{s}", .{ if (world.player.female) "fp" else "mp", line }) catch return;
    radio.playSpeech(ctx, speech);
}

/// Whether the player's ship is landing: its current order is Land.
fn landing(all: *create.Objects) bool {
    const entry = all.slots[all.player].current() orelse return false;
    return entry.order == .land;
}

// --- The remarks ---------------------------------------------------------------------------

/// What the radio's remarks keep between frames, which `radio_reset` (`0x004560F0`) clears as each
/// mission starts (`input.Player.remarks`).
pub const Remarks = struct {
    /// The enemy's taunts left unsaid (`DisableTaunts`, `0x00529CB4`), and the remarks
    /// (`DisableGenericComms`, `0x00529538`), but for the reminders to jump, the flight
    /// instructor's reminder to land and the ejection's words, as the mission's script asks.
    taunts_disabled: bool = false,
    generic_comms_disabled: bool = false,
    /// Whether the landing reminder has begun (`0x00529878`), and the frame's start past which it
    /// next speaks (`0x00529D40`).
    landing_reminded: bool = false,
    landing_next: i32 = 0,
    /// Whether the jump reminder has begun (`0x00529874`), how many of Moose's calls to jump it has
    /// made (`0x00529598`), and the game's tick from which the next comes (`0x00529D44`).
    jump_reminded: bool = false,
    jump_calls: std.math.IntFittingRange(0, jump_call_count) = 0,
    jump_next: u32 = 0,
    /// The slot of the pilot's pod that ejected last from the player's wing, until the rescue's
    /// words (`0x00529590`), and the frame's start past which they come (`0x00529880`).
    ejected: ?u16 = null,
    rescue_at: i32 = 0,
    /// Whether REQUEST BACKUP has brought backup this mission (`0x00529CB0`, `requestBackup`).
    backup_called: bool = false,
    /// Whether a kill is credited and remarked on (`kill_credit_on`, `0x00529C6C`,
    /// `aiexplode.killCredit`), which the radio menu's channels turn off and on again
    /// (`menu.Page.close_channels`).
    kill_credit: bool = true,
};

/// Who makes the squadron's remarks: Moose, pilot 2 of the pilots' table, the 45th Tigers', where
/// the 45th fly as the Flying Tigers, and pilot 4, the 45th Volunteers', otherwise (`0x0045681C`,
/// `squadron`).
const tigers_moose: u16 = @intCast(pilots.GamePilot.moose_tigers.number());
const volunteers_moose: u16 = @intCast(pilots.GamePilot.moose_volunteers.number());

fn moose(all: *const create.Objects) u16 {
    return switch (squadron(all)) {
        .volunteers => volunteers_moose,
        .flying_tigers => tigers_moose,
    };
}

/// The name the 45th fly under in the mission played
/// (`gameflow.CampaignMission.Rules.flying_tigers`).
fn squadron(all: *const create.Objects) hudmovie.Squadron {
    return if (all.rules().flying_tigers) .flying_tigers else .volunteers;
}

/// `pick_line` (`0x00453A50`): one of `lines`, at random.
pub fn pick(world: gameobj.World, lines: []const []const u8) []const u8 {
    return world.random.pick(lines);
}

/// Keep the campaign's random draw order. A hosted remark uses the effects generator or a copy
/// of the simulation generator, so it does not advance the simulation's random sequence.
fn pickRemark(world: gameobj.World, audience: collision.HitFeedback.Audience, lines: []const []const u8) []const u8 {
    if (audience == .local) return pick(world, lines);
    var fallback = world.random.*;
    return (world.effects_random orelse &fallback).pick(lines);
}

/// The radio and what it reaches as a line is said, where the world has a radio: the lines are
/// heard where the world is heard, and timed by the game's ticks either way (`Radio.until`).
pub fn onAir(world: gameobj.World) ?struct { *Radio, Context } {
    const radio = world.radio orelse return null;
    return .{ radio, .of(world) };
}

/// `radio_busy` on the world's radio: whether a line plays or waits; never where it has none.
fn busy(world: gameobj.World) bool {
    const radio, const ctx = onAir(world) orelse return false;
    return radio.busy(ctx.frame_start);
}

/// `Radio.sayPilot` on the world's radio, where it has one.
pub fn pilotSays(world: gameobj.World, pilot: u16, head: pilots.Head, speech: []const u8, mode: Mode, flags: hudmovie.Flags, expiry: i32) void {
    pilotSaysTo(world, .local, pilot, head, speech, mode, flags, expiry);
}

pub fn pilotSaysTo(world: gameobj.World, audience: collision.HitFeedback.Audience, pilot: u16, head: pilots.Head, speech: []const u8, mode: Mode, flags: hudmovie.Flags, expiry: i32) void {
    const route = Destination.of(world, audience) orelse return;
    route.sayPilot(.of(world), pilot, head, speech, mode, flags, expiry);
}

/// `Radio.sayShip` on the world's radio, where it has one.
fn shipSays(world: gameobj.World, ship: u16, head: pilots.Head, speech: []const u8, mode: Mode, flags: hudmovie.Flags, expiry: i32) void {
    const radio, const ctx = onAir(world) orelse return;
    radio.sayShip(ctx, ship, head, speech, mode, flags, expiry);
}

/// Moose says `speech`, talking, the film looping (`radio_say_pilot`).
pub fn mooseSays(world: gameobj.World, speech: []const u8, mode: Mode, expiry: i32) void {
    mooseSaysTo(world, .local, speech, mode, expiry);
}

/// Moose says `speech` to one pilot.
pub fn mooseSaysTo(world: gameobj.World, audience: collision.HitFeedback.Audience, speech: []const u8, mode: Mode, expiry: i32) void {
    mooseTo(world, Destination.of(world, audience), speech, mode, expiry);
}

fn mooseTo(world: gameobj.World, destination: ?Destination, speech: []const u8, mode: Mode, expiry: i32) void {
    const route = destination orelse return;
    route.sayPilot(.of(world), moose(world.objects), .talking, speech, mode, .looping, expiry);
}

/// Moose says one of `lines`, picked at random (`pick`), in turn on the radio, never expiring.
pub fn mooseSaysOneOf(world: gameobj.World, lines: []const []const u8) void {
    mooseSaysOneOfTo(world, .local, lines);
}

/// Chooses a queued Moose line for this pilot. The host applies the normal radio hook.
pub fn mooseSaysOneOfTo(world: gameobj.World, audience: collision.HitFeedback.Audience, lines: []const []const u8) void {
    mooseTo(world, Destination.of(world, audience), pickRemark(world, audience, lines), .queued, no_expiry);
}

/// A report of the wingman in slot `ship` to the player, said `report_delay` ticks after the
/// game's tick: one of `lines` in the pilot's voice (`shipLine`), with the film of its face
/// talking, as the wingmen's commands answer (`0x00454DA9`). None where the radio's reports are all
/// taken; the line is picked as the report is made, even where nothing is heard.
///
/// **Fix:** the game copies the line of a pilot with no voice there from nowhere, and stops;
/// OpenReliant makes no report.
pub fn reportShip(world: gameobj.World, ship: u16, lines: []const []const u8) void {
    reportShipIn(world, ship, .{ .voiced = lines }, report_delay);
}

/// The lines a ship's report picks from: the ends of lines in its pilot's voice (`shipLine`), or
/// whole lines, as a few of the enemy's aces have their own.
pub const Lines = union(enum) {
    voiced: []const []const u8,
    named: []const []const u8,

    fn all(lines: Lines) []const []const u8 {
        return switch (lines) {
            inline else => |each| each,
        };
    }
};

/// `reportShip` of one of `lines`, said `delay` ticks after the game's tick.
pub fn reportShipIn(world: gameobj.World, ship: u16, lines: Lines, delay: u32) void {
    const radio = world.radio orelse {
        _ = pick(world, lines.all());
        return;
    };
    const place = radio.freeReport() orelse return;
    const picked = pick(world, lines.all());
    const all = world.objects;
    var buffer: [ship_line_size]u8 = undefined;
    const speech = switch (lines) {
        .voiced => shipLine(&buffer, all, ship, picked) orelse return,
        .named => picked,
    };
    var film: [film_path_size]u8 = undefined;
    radio.reports[place] = .{
        .speaker = .of(all, ship),
        .about = all.player,
        .due = world.clock.game_ticks + delay,
        .film = .of(filmPath(&film, all.faces.of(all.slots[ship].object.pilot), .talking)),
        .speech = .of(speech),
    };
}

/// The room the game gives a ship's line's name (`0x00529CC0`, up to `0x00529D40`).
const ship_line_size = 0x80;

/// `ship_line` (`0x00453710`): the name of the line ending in `suffix` that the pilot of the ship
/// in slot `ship` says, written into `buffer`: in the pilot's voice for the friendly side
/// (`pilots.Face.allied_voice`) where the ship is friendly, and in its voice for the other
/// (`pilots.Face.voice`) where the ship is hostile. A pilot the game gives no voice there has none,
/// and its line is left out. A mod's pilot with a voice of its own speaks in it on either side
/// (`pilots.Face.own_voice`).
///
/// **Fix:** the game gives a ship on any other side whatever line it made last; OpenReliant gives
/// it none.
pub fn shipLine(buffer: []u8, all: *const create.Objects, ship: u16, suffix: []const u8) ?[]const u8 {
    const object = &all.slots[ship].object;
    const face = all.faces.of(object.pilot) orelse return null;
    const prefix = switch (object.side) {
        .friendly => face.own_voice orelse @tagName(face.allied_voice orelse return null),
        .hostile => face.own_voice orelse face.voice.prefix() orelse return null,
        else => return null,
    };
    return std.mem.print(buffer, "{s}{s}", .{ prefix, suffix }) catch null;
}

/// `radio_remarks_frame` (`0x00456B90`), each frame after the reports (`Radio.stepReports`): the
/// reminders to land (`landingReminder`) and to jump (`jumpReminder`), the missile warning
/// (`missileWarning`) and the rescue's words (`rescue`). In training, which includes the
/// simulator's (`create.Objects.training`), the flight instructor gives the reminders.
pub fn remarksFrame(world: gameobj.World) void {
    landingReminder(world);
    jumpReminder(world);
    missileWarnings(world);
    rescue(world);
}

/// How long the landing reminder waits between its words, from the frame's start (`0x00456760`).
const landing_wait: i32 = 4500;

/// Moose's reminders to land (`0x004EF828`), and the flight instructor's (`0x004F0ED8`).
const landing_reminders = [_][]const u8{ "moolnd_001.ut", "moolnd_002.ut", "moolnd_003.ut" };
const training_landing_reminder = "trnprm_001.ut";

/// `radio_landing_reminder` (`0x00456710`), each frame, unless the player's ship is landing: while
/// the script's `landing_cleared` is set and the mission goes on, the reminder runs, and otherwise
/// it is over. As it begins, in training, the flight instructor reminds the pilot to ask to land,
/// and says no more. Otherwise, every `landing_wait` ticks from then, Moose reminds the pilot,
/// unless the script has the remarks unsaid.
fn landingReminder(world: gameobj.World) void {
    const all = world.objects;
    if (landing(all)) return;
    const remarks = &world.player.remarks;
    const cleared = if (world.variables) |variables| variables.landing_cleared != 0 else false;
    if (!cleared or world.player.ending != .playing) {
        remarks.landing_reminded = false;
        return;
    }
    const now = world.clock.frame_start;
    if (!remarks.landing_reminded) {
        remarks.landing_reminded = true;
        remarks.landing_next = now + landing_wait;
        if (all.training()) pilotSays(world, flight_instructor, .talking, training_landing_reminder, .queued, .looping, no_expiry);
    }
    if (all.training() or now <= remarks.landing_next) return;
    if (!remarks.generic_comms_disabled) mooseSaysOneOf(world, &landing_reminders);
    remarks.landing_next = now + landing_wait;
}

/// How long the jump reminder waits between Moose's calls to jump, in the game's ticks
/// (`0x004568A1`), how many it makes (`0x00456995`), and how long it waits after the last
/// (`0x00456A4D`).
const jump_wait: u32 = 2000;
const jump_call_count = 4;
const jump_last_wait: u32 = 300;

/// Moose's words that a jump is ready (`0x004EF8AC`), or a warp (`0x004EF8BC`); the flight
/// instructor's (`0x004F0EE8`); and Moose's calls to jump, each one's lines more pressing than the
/// last's (`0x004EF7E8` to `0x004EF818`).
const jump_lines = [_][]const u8{ "jmp_001.ut", "jmp_002.ut", "jmp_003.ut", "jmp_004.ut" };
const warp_lines = [_][]const u8{ "wrp_001.ut", "wrp_002.ut", "wrp_003.ut", "wrp_004.ut" };
const training_jump_line = "trnjmp_001.ut";
const jump_call_lines = [jump_call_count][4][]const u8{
    .{ "moo_w1001.ut", "moo_w1002.ut", "moo_w1003.ut", "moo_w1004.ut" },
    .{ "moo_w2001.ut", "moo_w2002.ut", "moo_w2003.ut", "moo_w2004.ut" },
    .{ "moo_w3001.ut", "moo_w3002.ut", "moo_w3003.ut", "moo_w3004.ut" },
    .{ "moo_w4001.ut", "moo_w4002.ut", "moo_w4003.ut", "moo_w4004.ut" },
};

/// `radio_jump_reminder` (`0x00456860`), each frame: while the mission has a jump or a warp ready
/// (`hud.Readiness`) and goes on, the reminder runs, and otherwise it is over. As it begins, the
/// flight instructor in training, or Moose in any other mission, says one is ready, a jump rather
/// than a warp where both are. Outside training, Moose then calls the pilot to jump every
/// `jump_wait` ticks, `jump_call_count` times, and `jump_last_wait` ticks after the last, the
/// player's ship jumps (`input.playerJump`). These are said whatever the script has unsaid.
fn jumpReminder(world: gameobj.World) void {
    const remarks = &world.player.remarks;
    const ready = if (world.variables) |variables| variables.ready else null;
    const jump = if (ready) |readiness| readiness.jump != .no else false;
    const warp = if (ready) |readiness| readiness.warp != .no else false;
    if (!(jump or warp) or world.player.ending != .playing) {
        remarks.jump_reminded = false;
        return;
    }
    const all = world.objects;
    const now = world.clock.game_ticks;
    if (!remarks.jump_reminded) {
        remarks.jump_reminded = true;
        remarks.jump_calls = 0;
        remarks.jump_next = now + jump_wait;
        if (all.training()) {
            pilotSays(world, flight_instructor, .talking, training_jump_line, .queued, .looping, no_expiry);
        } else {
            mooseSaysOneOf(world, if (jump) &jump_lines else &warp_lines);
        }
    }
    if (all.training() or now < remarks.jump_next) return;
    if (remarks.jump_calls == jump_call_count) {
        input.playerJump(world);
        remarks.jump_reminded = false;
        return;
    }
    mooseSaysOneOf(world, &jump_call_lines[remarks.jump_calls]);
    remarks.jump_calls += 1;
    remarks.jump_next = now + if (remarks.jump_calls == jump_call_count) jump_last_wait else jump_wait;
}

/// How long the missile warning waits before it may speak again, from the frame's start
/// (`0x00456AFE`), and how long its words may wait to be said (`0x00456ABF`).
const missile_wait: i32 = 1000;
const missile_expiry: i32 = 500;

/// Moose's warnings of a missile coming (`0x004EF834`).
const missile_warnings = [_][]const u8{ "plck_001.ut", "plck_002.ut", "plck_003.ut", "plck_004.ut", "plck_005.ut", "plck_006.ut", "plck_007.ut", "plck_008.ut" };

/// `radio_missile_warning` (`0x00456A80`) runs before the missile update, using the homing flags
/// from the preceding frame. The original suppresses the line in arenas (`radio_say_pilot`,
/// `0x00456250`).
fn missileWarnings(world: gameobj.World) void {
    const all = world.objects;
    switch (world.damage_rules) {
        .campaign => missileWarning(world, all.player, .local),
        .cooperative => {
            if (world.hit_feedback == null) return;
            for (0..@min(all.players, all.slots.len)) |slot| {
                const index: u16 = @intCast(slot);
                const recipient = all.playerBinding(index) orelse continue;
                missileWarning(world, index, .{ .participant = recipient });
            }
        },
        .arena => {},
    }
}

/// Moose warns a pilot in action when a missile is homing on their ship and the cooldown allows
/// it. The cooldown advances even if the mission silences the warning or the radio is busy.
fn missileWarning(world: gameobj.World, index: u16, audience: collision.HitFeedback.Audience) void {
    const all = world.objects;
    const object = &all.slots[index].object;
    if (object.flags.outOfAction() or object.missile_homing == 0) return;
    const now = world.clock.frame_start;
    const next = &all.player_states[index].missile_warning_next;
    if (now <= next.*) return;
    if (!world.player.remarks.generic_comms_disabled) {
        const speech = pickRemark(world, audience, &missile_warnings);
        mooseTo(world, Destination.of(world, audience), speech, .if_idle, missile_expiry);
    }
    // The hook can change the ship. A replacement keeps its own cooldown.
    if (audience == .local or audience.matches(world, index)) next.* = now +% missile_wait;
}

/// How long after a wingman's pilot ejects the rescue's words come, from the frame's start
/// (`0x00456D9A`).
const rescue_wait: i32 = 1000;

/// The place in the player's wing of the wingman who says the rescue's words (`0x00515D92`).
const rescuer_place = 5;

/// The rescue's words (`0x004EF8CC`).
const rescue_lines = [_][]const u8{ "res_001.ut", "res_002.ut", "res_003.ut" };

/// `radio_rescue` (`0x00456B10`), each frame: `rescue_wait` ticks after a wingman's pilot ejects
/// (`wingmanEjected`), the wingman in the last place of the player's wing (`rescuer_place`) says
/// the rescue's words, unless the radio is busy, the pilot's pod is exploding, or the script has
/// the remarks unsaid.
///
/// **Fix:** the game reads before its objects where the wing has no ship in that place;
/// OpenReliant says nothing.
fn rescue(world: gameobj.World) void {
    const remarks = &world.player.remarks;
    const ejected = remarks.ejected orelse return;
    if (world.clock.frame_start <= remarks.rescue_at) return;
    remarks.ejected = null;
    const all = world.objects;
    if (all.slots[ejected].object.flags.exploding or remarks.generic_comms_disabled) return;
    const suffix = pick(world, &rescue_lines);
    const rescuer = all.wing[rescuer_place] orelse return;
    var buffer: [ship_line_size]u8 = undefined;
    const speech = shipLine(&buffer, all, rescuer, suffix) orelse return;
    const pilot = std.math.cast(u16, all.slots[rescuer].object.pilot) orelse return;
    pilotSays(world, pilot, .talking, speech, .if_idle, .looping, no_expiry);
}

/// How long after a kill's remark another's may come, in the game's ticks (`0x00456C14`); how long
/// a remark may wait to be said (`0x00456C5A`), and a dying pilot's last words (`0x00456C91`).
const kill_wait: u32 = 600;
const kill_expiry: i32 = 500;
const last_words_expiry: i32 = 200;

/// Moose's words on a pilot's pod shot (`0x004EF878`), on a fighter's kill (`0x004EF854`) and on a
/// torpedo's (`0x004EF884`); and a dying pilot's last words (`0x004EF8D8`).
const pod_kill_lines = [_][]const u8{ "enmejt_001.ut", "enmejt_002.ut", "enmejt_003.ut" };
const fighter_kill_lines = [_][]const u8{ "plyrkl_001.ut", "plyrkl_002.ut", "plyrkl_003.ut", "plyrkl_004.ut", "plyrkl_005.ut", "plyrkl_006.ut", "plyrkl_007.ut", "plyrkl_008.ut", "plyrkl_009.ut" };
const torpedo_kill_lines = [_][]const u8{ "trpkl_001.ut", "trpkl_002.ut", "trpkl_003.ut", "trpkl_004.ut", "trpkl_005.ut", "trpkl_006.ut" };
const last_words = [_][]const u8{ "dth_001.ut", "dth_002.ut", "dth_003.ut", "dth_004.ut", "dth_005.ut", "dth_006.ut" };

/// `radio_kill_remark` (`0x00456BB0`) runs when a pilot is credited with a kill. Moose can comment
/// on a pod at any time. Other remarks use a cooldown and require an idle radio. A fighter pilot
/// can speak their last words before Moose congratulates the pilot. Torpedoes have their own lines.
pub fn killRemark(world: gameobj.World, index: u16) void {
    remarkOnKill(world, index, .local, Destination.of(world, .local));
}

/// Ship destruction respects CLOSE CHANNELS. Component hull loss uses the original separate rule.
pub const KillChannels = enum { open_only, any };

pub fn hostedKillRemark(world: gameobj.World, index: u16, recipient: players.ControlRef, channels: KillChannels) void {
    const sink = world.hit_feedback orelse return;
    const audience: collision.HitFeedback.Audience = .{ .participant = recipient };
    const tick = world.clock.frame_start;
    var remarks: KillRemarks = .{
        .idle_only = !world.objects.slots[index].object.flags.ejected,
        .channels = channels,
    };
    remarkOnKill(world, index, audience, .{ .kill = &remarks });
    if (remarks.lines[0] == null or !audience.matches(world, recipient.participant.slot)) return;
    sink.send(recipient, tick, .{ .kill_remarks = remarks });
}

fn remarkOnKill(world: gameobj.World, index: u16, audience: collision.HitFeedback.Audience, destination: ?Destination) void {
    const all = world.objects;
    const slot = &all.slots[index];
    if (world.player.remarks.generic_comms_disabled) return;
    if (slot.object.flags.ejected) {
        mooseTo(world, destination, pickRemark(world, audience, &pod_kill_lines), .if_idle, no_expiry);
        return;
    }
    const killer = switch (audience) {
        .local => all.player,
        .participant => |recipient| recipient.participant.slot,
    };
    const next = &all.player_states[killer].kill_remark_next;
    const now = world.clock.game_ticks;
    if (next.* >= now) return;
    next.* = now +% kill_wait;
    if (audience == .local and busy(world)) return;
    const combat = slot.combat orelse return;
    switch (combat.class) {
        .fighter => {
            var buffer: [ship_line_size]u8 = undefined;
            if (shipLine(&buffer, all, index, pickRemark(world, audience, &last_words))) |speech| {
                if (destination) |route| route.sayShip(.of(world), index, .dying, speech, .queued, .once, last_words_expiry);
            }
            mooseTo(world, destination, pickRemark(world, audience, &fighter_kill_lines), .queued, kill_expiry);
        },
        .torpedo => mooseTo(world, destination, pickRemark(world, audience, &torpedo_kill_lines), .if_idle, kill_expiry),
        else => {},
    }
}

/// The last words of a ship of the player's wing as it is lost (`0x004EFAD8`), and Moose's after
/// them (`0x004EF89C`).
const lost_line = "dth_001.ut";
const lost_lines = [_][]const u8{ "npcdth_001.ut", "npcdth_002.ut", "npcdth_003.ut", "npcdth_004.ut" };

/// `radio_ship_lost` (`0x00456CF0`), as a ship of the player's wing is lost
/// (`aiexplode.killCredit`), but the player's own, while the radio is free and the script lets the
/// remarks be said: its pilot says its last words, its face dying, and Moose mourns it. The host
/// passes over every pilot's ship, where the game passes over the ship of the player at its own
/// machine (`player_index`).
pub fn shipLost(world: gameobj.World, index: u16) void {
    const all = world.objects;
    if (busy(world) or world.player.remarks.generic_comms_disabled or all.flownByPlayer(index)) return;
    var buffer: [ship_line_size]u8 = undefined;
    if (shipLine(&buffer, all, index, lost_line)) |speech| shipSays(world, index, .dying, speech, .if_idle, .once, no_expiry);
    mooseSaysOneOf(world, &lost_lines);
}

/// A wingman's words as its pilot ejects (`0x004E3B18`).
const eject_line = "ejt_001.ut";

/// `radio_wingman_ejected` (`0x00456D80`), as the pilot of a ship of the player's wing but the
/// player's ejects (`aieject.init`), in the pod in slot `index`: the rescue's words wait
/// `rescue_wait` ticks (`rescue`), and the pilot says it is ejecting, unless the radio is busy or
/// the script has the remarks unsaid. The host passes over every pilot's pod, as `shipLost` does.
pub fn wingmanEjected(world: gameobj.World, index: u16) void {
    const all = world.objects;
    if (all.flownByPlayer(index)) return;
    const remarks = &world.player.remarks;
    remarks.ejected = index;
    remarks.rescue_at = world.clock.frame_start + rescue_wait;
    if (remarks.generic_comms_disabled) return;
    var buffer: [ship_line_size]u8 = undefined;
    const speech = shipLine(&buffer, all, index, eject_line) orelse return;
    shipSays(world, index, .talking, speech, .if_idle, .looping, no_expiry);
}

/// How long after an enemy's taunt another may come, from the frame's start (`0x00456DFD`).
const taunt_wait: i32 = 2000;

/// The enemy's taunts (`0x004EF8F0`).
const taunts = [_][]const u8{ "tnt_001.ut", "tnt_002.ut", "tnt_003.ut", "tnt_004.ut", "tnt_005.ut", "tnt_006.ut", "tnt_007.ut", "tnt_008.ut", "tnt_009.ut", "tnt_010.ut", "tnt_011.ut", "tnt_012.ut", "tnt_013.ut" };

/// `radio_enemy_taunt` (`0x00456DD0`) lets a hostile ship taunt the pilot it hits. Ships that list
/// components are silent. A taunt uses up its cooldown before the mission flags are checked. The
/// line plays only if the radio is idle.
/// The original skips ship radio in arena missions (`radio_say_ship`, `0x004561C0`).
pub fn enemyTaunt(world: gameobj.World, attacker: u16, audience: collision.HitFeedback.Audience) void {
    if (world.damage_rules == .arena) return;
    const all = world.objects;
    if (attacker >= all.slots.len) return;
    const object = &all.slots[attacker].object;
    if (object.side != .hostile or object.flags.components) return;
    const remarks = &world.player.remarks;
    const now = world.clock.frame_start;
    const index = switch (audience) {
        .local => all.player,
        .participant => |recipient| recipient.participant.slot,
    };
    const next = &all.player_states[index].taunt_next;
    if (now <= next.*) return;
    next.* = now +% taunt_wait;
    if (remarks.generic_comms_disabled or remarks.taunts_disabled) return;
    var buffer: [ship_line_size]u8 = undefined;
    const speech = shipLine(&buffer, all, attacker, pickRemark(world, audience, &taunts)) orelse return;
    const destination = Destination.of(world, audience) orelse return;
    destination.sayShip(.of(world), attacker, .talking, speech, .if_idle, .looping, no_expiry);
}

/// The bridge officers' words as the player's ship launches, the Reliant's (`0x004EF924`) and the
/// Yamato's (`0x004EF93C`), and the flight instructor's (`0x004F0EF8`).
const reliant_launch_lines = [_][]const u8{ "relbdg_001.ut", "relbdg_002.ut", "relbdg_003.ut", "relbdg_004.ut", "relbdg_005.ut", "relbdg_006.ut" };
const yamato_launch_lines = [_][]const u8{ "yambdg_001.ut", "yambdg_002.ut", "yambdg_003.ut", "yambdg_004.ut", "yambdg_005.ut" };
const training_launch_line = "trnlch_001.ut";

/// `radio_launch_line` (`0x00456E50`), as the player's ship's launch from the ship in slot
/// `carrier` goes (`launch.update`), while the script lets the remarks be said and the radio is
/// free: the flight instructor speaks in training, and in any other mission the bridge officer
/// of the carrier, a Reliant or a Yamato. A launch from anything else goes unremarked, a mod's
/// carrier included ([#1340](https://github.com/OpenReliant/openreliant/issues/1340)).
pub fn launchLine(world: gameobj.World, carrier: u16) void {
    if (world.player.remarks.generic_comms_disabled) return;
    const all = world.objects;
    if (all.training()) return pilotSays(world, flight_instructor, .talking, training_launch_line, .if_idle, .looping, no_expiry);
    const officer: u16, const lines: []const []const u8 = switch (all.slots[carrier].object.type.base()) {
        .reliant => .{ reliant_officer, &reliant_launch_lines },
        .yamato => .{ yamato_officer, &yamato_launch_lines },
        else => return,
    };
    pilotSays(world, officer, .talking, pick(world, lines), .if_idle, .looping, no_expiry);
}

/// Where the radio's lines come from (`speech_hog`, `0x0057BC48`): `ms_speech\msspeech.hog`,
/// whose members are the lines without their `.ut` extension (`bigfile.memberName`).
pub const speech_archive = "ms_speech/msspeech.hog";

/// How many lines the radio's queue holds (`0x005295A0`, `0x74` bytes each).
pub const queue_size = 5;

/// The most of a film's path and of a speech file's name a line in the queue keeps (`0x005295A6`
/// and `0x005295D8`, the room between each and what follows).
pub const film_size = 50;
pub const name_size = 52;

/// What marks a line as said by a pilot of the pilots' table (`create.Objects.faces`) rather than
/// by the ship in a slot (`comms_object`, `0x0057BDF4`): the line's speaker is this plus the
/// pilot's number (`0x00456290`).
pub const pilot_base: i32 = 0xFFFF;

/// Whose a line is where it is nobody's (`comms_object`), as `PlayCommsMovie`'s are.
pub const nobody: i32 = -1;

/// The ticks the line said waits for the radio's window to open before it starts, with its film
/// (`hud_draw`, `0x00485335`, past `0x5B`).
pub const speech_delay: i32 = 92;

/// The expiry the commands give a line: none (`0x00458AF0`).
pub const no_expiry: i32 = -1;

/// How many reports wait their time (`0x00529D48`), and the room each gives its film's path and
/// its speech file's name (`+0x18`, `+0x4A`).
pub const report_count = 5;
const report_text_size = 50;

/// A particular ship, or one of the radio's pilot and special speaker codes.
/// **Fix:** queued and active lines cannot borrow the identity of a replacement ship.
pub const Speaker = union(enum) {
    ship: struct { object: gameobj.ObjectRef, side: gameobj.Side(u16) },
    other: i32,

    pub fn of(all: *const create.Objects, code: i32) Speaker {
        if (code >= 0 and code < pilot_base and code < all.slots.len) {
            return .{ .ship = .{ .object = .of(all, @intCast(code)), .side = sideOf(all, code) } };
        }
        return .{ .other = code };
    }

    pub fn number(speaker: Speaker) i32 {
        return switch (speaker) {
            .ship => |ship| ship.object.slot,
            .other => |value| value,
        };
    }

    pub fn shipIn(speaker: Speaker, all: *const create.Objects) ?u16 {
        const index = switch (speaker) {
            .ship => |ship| ship.object.resolve(all) orelse return null,
            .other => return null,
        };
        return if (index < all.count) index else null;
    }

    fn sideIn(speaker: Speaker, all: *const create.Objects) gameobj.Side(u16) {
        return switch (speaker) {
            .ship => |ship| if (ship.object.valid(all)) sideOf(all, ship.object.slot) else ship.side,
            .other => |value| sideOf(all, value),
        };
    }
};

/// A report (`0x00529D48`, `0x7C` bytes each): a line that waits its time, then goes to the queue
/// (`Radio.stepReports`).
pub const Report = struct {
    /// The ship or speaker code captured when the report is scheduled.
    speaker: Speaker,
    /// **Unknown.** Whom it concerns (`+0x08`): PERMISSION TO LAND and the wingmen's replies put
    /// the player's ship there, and nothing reads it.
    about: i32 = nobody,
    /// **Unknown.** What kind of report it is (`+0x0C`): only one of `said_report` is said.
    kind: u16 = said_report,
    /// The string that names a pilot of the pilots' table who says it (`+0x10`); a ship's report
    /// is named by its pilot's face instead.
    name: ?u16 = null,
    /// The timer's tick past which it is said (`+0x14`).
    due: u32,
    film: Text(report_text_size),
    speech: Text(report_text_size),
};

/// A report as the game lays it out (`0x7C` bytes), for Ghidra.
pub const ReportRecord = extern struct {
    used: u16,
    _unknown_02: u16,
    object: i32,
    about: i32,
    kind: u16,
    /// **Unknown.** `radio_reset` sets it to -1, and nothing else touches it.
    _unknown_0e: u16,
    name: u16,
    _unknown_12: u16,
    due: i32,
    film: [report_text_size]u8,
    speech: [report_text_size]u8,

    comptime {
        std.debug.assert(@offsetOf(ReportRecord, "due") == 0x14);
        std.debug.assert(@offsetOf(ReportRecord, "film") == 0x18);
        std.debug.assert(@offsetOf(ReportRecord, "speech") == 0x4A);
        std.debug.assert(@sizeOf(ReportRecord) == 0x7C);
    }
};

/// The kind of report that is said, and an object whose report is not (`0x0045607D`).
const said_report: u16 = 1;
const unsaid_object: i32 = 0x3E9;

/// How a line is said (`radio_say`, `0x004562D0`).
pub const Mode = enum(u32) {
    /// At once, ending the line playing.
    now = 0,
    /// Queued, said once the lines before it are.
    queued = 1,
    /// Queued unless a line plays or waits (`radio_busy`, `0x004561A0`).
    if_idle = 2,
    _,

    /// What scripts call it, in the hook on `radio_say`.
    pub const script_name = "RadioMode";
};

/// A line's speech or film, by name, as the scripts' hook on `radio_say` sees it: up to
/// `line_name_size` bytes, the rest zeros.
pub const LineName = [line_name_size]u8;

/// The longest name of a line's speech or film the scripts' hook keeps whole, which holds the
/// game's (`ship_line_size`, `film_path_size`).
const line_name_size = 0x80;

/// `name` as a `LineName`, cut short where it is longer.
fn keptName(name: []const u8) LineName {
    var made: LineName = @splat(0);
    const kept = @min(name.len, line_name_size - 1);
    @memcpy(made[0..kept], name[0..kept]);
    return made;
}

/// A line as `radio_say` takes it.
pub const Line = struct {
    /// The film of the speaker's face, a path as `pilots\<film>.fm8`.
    film: []const u8,
    /// The speech file.
    speech: []const u8,
    /// The string that names the speaker, which the window shows; none for a pilot past the
    /// pilots' table.
    name: ?u16,
    flags: hudmovie.Flags = .looping,
    /// Whose it is (`comms_object`): a ship's slot, a pilot of the pilots' table from `pilot_base`
    /// on, or `nobody`.
    object: i32,
    /// Captured before hooks and retained through the queue; null for an immediate input line.
    speaker: ?Speaker = null,
    /// The ticks from the frame's start past which a queued line is dropped unsaid; none below 1.
    expiry: i32 = no_expiry,
};

fn lineDeadline(tick: i32, expiry: i32) ?i32 {
    return if (expiry < 1) null else tick +% expiry;
}

/// The approved line from the host. It keeps its names and speaker after the hook call returns.
pub const RoutedLine = struct {
    speech: LineName,
    film: LineName,
    name: ?u16,
    flags: hudmovie.Flags,
    speaker: Speaker,
    expiry: i32,
    mode: Mode,

    /// The receiving world uses simulation ticks. Keep the host's deadline for delayed lines.
    pub fn present(line: *const RoutedLine, world: gameobj.World, sent_at: i32) void {
        const radio, const ctx = onAir(world) orelse return;
        line.deliver(radio, ctx, sent_at);
    }

    fn deliver(line: *const RoutedLine, radio: *Radio, ctx: Context, sent_at: i32) void {
        const deadline = lineDeadline(sent_at, line.expiry);
        if (deadline) |expires| if (ctx.frame_start > expires) return;
        radio.deliver(ctx, .{
            .speech = std.mem.sliceTo(&line.speech, 0),
            .film = std.mem.sliceTo(&line.film, 0),
            .name = line.name,
            .flags = line.flags,
            .object = line.speaker.number(),
            .speaker = line.speaker,
        }, line.mode, deadline);
    }
};

/// The two lines from a fighter kill enter the radio together after one idle check. Either line
/// may be missing if the host's script stopped it.
pub const KillRemarks = struct {
    lines: [2]?RoutedLine = @splat(null),
    idle_only: bool,
    channels: KillChannels,

    fn append(remarks: *KillRemarks, line: RoutedLine) void {
        for (&remarks.lines) |*held| {
            if (held.* != null) continue;
            held.* = line;
            return;
        }
        unreachable;
    }

    pub fn present(remarks: *const KillRemarks, world: gameobj.World, sent_at: i32) void {
        if (remarks.channels == .open_only and !world.player.remarks.kill_credit) return;
        const radio, const ctx = onAir(world) orelse return;
        if (remarks.idle_only and radio.busy(ctx.frame_start)) return;
        for (&remarks.lines) |*held| if (held.*) |*line| line.deliver(radio, ctx, sent_at);
    }
};

/// Where a line goes after the `radio_say` hook has run.
pub const Destination = union(enum) {
    local: *Radio,
    participant: struct {
        recipient: players.ControlRef,
        sink: collision.HitFeedback.Sink,
    },
    kill: *KillRemarks,

    fn of(world: gameobj.World, audience: collision.HitFeedback.Audience) ?Destination {
        return switch (audience) {
            .local => .{ .local = world.radio orelse return null },
            .participant => |recipient| .{ .participant = .{ .recipient = recipient, .sink = world.hit_feedback orelse return null } },
        };
    }

    fn say(destination: Destination, ctx: Context, line: Line, mode: Mode) void {
        var captured = line;
        if (captured.speaker == null) captured.speaker = .of(ctx.all, line.object);
        sayIn(ctx, destination, keptName(line.speech), keptName(line.film), captured, mode);
    }

    /// The existing hook can change the line or stop it before it reaches either radio.
    fn sayIn(ctx: Context, destination: Destination, speech: LineName, film: LineName, line: Line, mode: Mode) void {
        if (hooks.enter(.radio_say, sayIn, .{ ctx, destination, speech, film, line, mode })) |_| return;
        const routed: RoutedLine = .{
            .speech = speech,
            .film = film,
            .name = line.name,
            .flags = line.flags,
            .speaker = line.speaker.?,
            .expiry = line.expiry,
            .mode = mode,
        };
        switch (destination) {
            .local => |radio| {
                var said = line;
                said.speech = std.mem.sliceTo(&speech, 0);
                said.film = std.mem.sliceTo(&film, 0);
                radio.deliver(ctx, said, mode, lineDeadline(ctx.frame_start, said.expiry));
                if (radio.output) |output| output.send(output.context, ctx.frame_start, routed);
            },
            .participant => |route| {
                const current = ctx.all.playerBinding(route.recipient.participant.slot) orelse return;
                if (!std.meta.eql(current, route.recipient)) return;
                route.sink.send(route.recipient, ctx.frame_start, .{ .radio_line = routed });
            },
            .kill => |remarks| remarks.append(routed),
        }
    }

    fn sayPilot(destination: Destination, ctx: Context, pilot: u16, head: pilots.Head, speech: []const u8, mode: Mode, flags: hudmovie.Flags, expiry: i32) void {
        const face = ctx.all.faces.of(pilot);
        var buffer: [film_path_size]u8 = undefined;
        destination.say(ctx, .{
            .film = filmPath(&buffer, face, head),
            .speech = speech,
            .name = if (face) |found| found.name else null,
            .flags = flags,
            .object = pilot_base + @as(i32, pilot),
            .expiry = expiry,
        }, mode);
    }

    fn sayShip(destination: Destination, ctx: Context, ship: u16, head: pilots.Head, speech: []const u8, mode: Mode, flags: hudmovie.Flags, expiry: i32) void {
        const all = ctx.all;
        if (ship >= all.slots.len) return;
        const object = &all.slots[ship].object;
        if (object.flags.stand_in or object.flags.exploding) return;
        const face = all.faces.of(object.pilot);
        var buffer: [film_path_size]u8 = undefined;
        destination.say(ctx, .{
            .film = filmPath(&buffer, face, head),
            .speech = speech,
            .name = if (face) |found| found.name else null,
            .flags = flags,
            .object = ship,
            .expiry = expiry,
        }, mode);
    }
};

/// What the radio reaches of the game as a line is said.
pub const Context = struct {
    /// Where the lines are asked for; null where nothing is heard, as on a server.
    sounds: ?*hog_snd.commands.Commands,
    /// The display's windows, where there is a display: window 0 is the radio's.
    windows: ?*Windows,
    all: *const create.Objects,
    /// The frame's start (`frame_start`), from which a queued line's expiry counts.
    frame_start: i32,

    fn of(world: gameobj.World) Context {
        return .{
            .sounds = world.sounds,
            .windows = if (world.display) |display| &display.windows else null,
            .all = world.objects,
            .frame_start = world.clock.frame_start,
        };
    }
};

/// Text of at most `size` bytes, kept in place, as the queue keeps a line's names.
fn Text(comptime size: usize) type {
    return struct {
        bytes: [size]u8 = undefined,
        len: usize = 0,

        fn of(text: []const u8) @This() {
            var kept: @This() = .{ .len = @min(text.len, size) };
            @memcpy(kept.bytes[0..kept.len], text[0..kept.len]);
            return kept;
        }

        pub fn slice(kept: *const @This()) []const u8 {
            return kept.bytes[0..kept.len];
        }
    };
}

/// A line waiting in the queue, with the frame's tick past which it is dropped unsaid, or none.
pub const Queued = struct {
    flags: hudmovie.Flags,
    name: ?u16,
    film: Text(film_size),
    speech: Text(name_size),
    speaker: Speaker,
    expiry: ?i32,

    /// Whether it is still to be said at `frame_start`.
    fn due(line: *const Queued, frame_start: i32) bool {
        const expiry = line.expiry orelse return true;
        return frame_start <= expiry;
    }
};

/// Reads the speech file that `speech` names into `gpa`, from a mod or from the speech archive
/// `archive` (`speech_hog`), as `hog_read_file` (`0x004C7F60`) does (`bigfile.memberName` and
/// `bigfile.readNamed`). A mod's recording of the line from `source` takes priority
/// (`recordings.Source.read`), then a mod's file in the game's format (`modLine`). Returns null if
/// there's no archive and no mod has the line, and also, with a warning, if the archive doesn't
/// have it or it can't be read.
///
/// **Fix:** the game stops with a fatal error where a line is missing (`HOG_bigread2`);
/// OpenReliant warns and leaves the line out.
pub fn readLine(gpa: Allocator, source: recordings.Source, archive: ?hog.Archive, speech: []const u8) ?[]u8 {
    var buffer: [bigfile.member_name_room]u8 = undefined;
    const name = bigfile.memberName(&buffer, speech);
    if (source.read(gpa, name)) |recording| return recording;
    const modded = modLine(gpa, source.mods, name) catch |err| {
        log.warn("can't read the line {s}: {t}", .{ name, err });
        return null;
    };
    if (modded) |bytes| return bytes;
    const lines = archive orelse return null;
    const read = bigfile.readNamed(lines, gpa, name) catch |err| {
        log.warn("can't read the line {s}: {t}", .{ name, err });
        return null;
    };
    return read orelse {
        log.warn("the line {s} is not in {s}", .{ name, speech_archive });
        return null;
    };
}

/// The line `name` (`bigfile.memberName`) from the last mod that has it: a file of that name, as
/// the speech archive names its members, or else one with the extension, as `sltool speech encode`
/// writes it (`cbox.extension`). Null if no mod has either.
fn modLine(gpa: Allocator, mods: *const bigfile.Mods, name: []const u8) bigfile.ReadError!?[]u8 {
    if (try mods.readFile(gpa, name)) |bytes| return bytes;
    var buffer: [bigfile.member_name_room + cbox.extension.len]u8 = undefined;
    const named = std.mem.print(&buffer, "{s}" ++ cbox.extension, .{name}) catch return null;
    return mods.readFile(gpa, named);
}

/// The room the game gives a pilot's film's path (`radio_say_pilot`, `0x00456255`).
const film_path_size = 128;

/// The path of `face`'s film for `head`, `pilots\<film>.fm8` (`0x004F0D7C`), written into
/// `buffer`; or the dead channel's film where there is no face, no film for `head`, or no room.
fn filmPath(buffer: []u8, face: ?*const pilots.Face, head: pilots.Head) []const u8 {
    const film = (face orelse return hudmovie.static_film).film(head) orelse return hudmovie.static_film;
    return std.mem.print(buffer, "pilots\\{s}.fm8", .{film}) catch hudmovie.static_film;
}

/// The radio: the archive its lines come from, the line playing and the lines waiting, and the
/// film of the speaker's face.
pub const Radio = struct {
    gpa: Allocator,
    /// `speech_hog`; null if the game folder doesn't have it, which leaves the radio silent except
    /// for lines from mods.
    archive: ?hog.Archive,
    /// Added by OpenReliant: the mods, whose lines and recordings of lines take priority over the
    /// archive's, and what decodes those recordings that aren't WAVE files (`readLine`).
    recordings: recordings.Source = .none,
    /// How the lines sound.
    style: cbox.Style = .{},
    /// The films of the speakers' faces (`hudmovie.cpp`).
    movie: hudmovie.Movie,
    /// The speech file of the line said last, read as it is said, until it starts with its film
    /// (`radio_speech`, `0x005883CC`).
    line: []u8 = &.{},
    /// The string that names whoever says the line (`0x0057BC4C`), whose it is (`comms_object`,
    /// `0x0057BDF4`), and their side (`0x0056993C`), which the window shows.
    name: ?u16 = null,
    speaker: Speaker = .{ .other = nobody },
    side: gameobj.Side(u16) = .friendly,
    /// The frame's tick the line playing ends at (`speaking`), heard or not; null where none plays.
    until: ?i32 = null,
    /// Added by OpenReliant: the name of the speech file read last (`load`), and what the mods say
    /// is said in the line playing (`subtitle`), where they give its text.
    loaded: LineName = @splat(0),
    spoken: ?Spoken = null,
    /// Whether the radio holds its window, window 0, open: from the moment it says a line until the
    /// line's film has stopped (`hold`, `release`).
    held: bool = false,
    /// The queue (`0x005295A0`), how many lines wait (`0x00529594`), where the next is put
    /// (`0x00529870`) and where the next is taken from (`0x00529CBE`).
    queue: [queue_size]Queued = undefined,
    count: usize = 0,
    write: usize = 0,
    read: usize = 0,
    /// The reports waiting their time.
    reports: [report_count]?Report = @splat(null),
    /// Presents the script's radio on each listener while the host keeps the timing.
    output: ?Output = null,

    pub const Output = struct {
        context: *anyopaque,
        send: *const fn (*anyopaque, i32, RoutedLine) void,
    };

    /// The text of the line playing, the string that names who says it, where the radio's window
    /// names anyone for it, and the frame's ticks it plays from and for.
    pub const Spoken = struct {
        text: []const u8,
        name: ?u16,
        from: i32,
        ticks: i32,
    };

    /// What the display writes for a line: a piece of its text, and the string of its speaker's
    /// name.
    pub const Said = struct {
        text: []const u8,
        name: ?u16,
    };

    /// What the display writes for the line playing at the frame's tick `now`: the piece of its
    /// text that falls there (`text_files.Subtitles.part`); null where no line plays, or no mod
    /// gives its text.
    ///
    /// **Improvement:** the original shows no text for what is said.
    pub fn subtitle(radio: *const Radio, now: i32) ?Said {
        if (!radio.speaking(now)) return null;
        const spoken = radio.spoken orelse return null;
        const shown = text_files.Subtitles.part(spoken.text, now -% spoken.from, spoken.ticks);
        return if (shown.len > 0) .{ .text = shown, .name = spoken.name } else null;
    }

    /// Opens the radio, with its lines from `speech_archive` and its films from
    /// `hudmovie.archive_path` in `dir` (without either if it can't be opened), and with `mods`
    /// taking priority over both.
    pub fn open(gpa: Allocator, io: Io, dir: Io.Dir, mods: *const bigfile.Mods) Radio {
        var radio: Radio = .openAt(gpa, io, dir, speech_archive, hudmovie.archive_path);
        radio.recordings.mods = mods;
        radio.movie.mods = mods;
        return radio;
    }

    /// The radio with its lines from the archive at `lines` and its films from the one at `films`
    /// in `dir`.
    pub fn openAt(gpa: Allocator, io: Io, dir: Io.Dir, lines: []const u8, films: []const u8) Radio {
        const archive = bigfile.openArchive(gpa, io, dir, lines) catch |err| none: {
            log.warn("the radio has no lines: can't open {s}: {t}", .{ lines, err });
            break :none null;
        };
        return .{ .gpa = gpa, .archive = archive, .movie = .openAt(gpa, io, dir, films) };
    }

    pub fn deinit(radio: *Radio) void {
        radio.reset(null);
        radio.movie.deinit();
        if (radio.archive) |*archive| archive.close(radio.gpa);
        radio.archive = null;
    }

    /// `radio_reset` (`0x004560F0`), which `hud_init` calls as a mission starts: the queue emptied,
    /// and the window naming no one. OpenReliant also ends the line playing (`stopSpeech`), which
    /// the original has done as the mission before ended, and which the radio needs as it closes.
    ///
    /// **Fix:** the game leaves a film playing into the next mission, whose first line then starts
    /// before its window has opened; OpenReliant stops it.
    pub fn reset(radio: *Radio, sounds: ?*hog_snd.commands.Commands) void {
        radio.stopSpeech(sounds);
        radio.dropLine();
        radio.movie.stop();
        radio.movie.waiting = false;
        radio.name = null;
        radio.speaker = .{ .other = nobody };
        radio.held = false;
        radio.count = 0;
        radio.write = 0;
        radio.read = 0;
        radio.reports = @splat(null);
    }

    /// `speech_stop_all` (`0x004620D0`), as a mission ends (`mission_end`, at `0x00494370`): the
    /// line playing ends, and so does its sound where anything is heard (`sounds`). The queue and
    /// the window are left as they are, and the next mission's start clears them (`reset`).
    pub fn stopSpeech(radio: *Radio, sounds: ?*hog_snd.commands.Commands) void {
        radio.until = null;
        radio.spoken = null;
        if (sounds) |asked| asked.add(.speech_ended);
    }

    /// `speech_playing` (`0x004620A0`): whether a line plays at the frame's tick `now`.
    ///
    /// **Improvement:** the game asks the sound device whether the line's sample still plays, so a
    /// line lasts as long as its sound does, and without sound it ends at once. OpenReliant times
    /// every line by its speech file's length in the game's ticks (`until`, `cbox.Line.ticks`), and
    /// the sound plays alongside. The radio's lines, and the script's waits for them, then take as
    /// long with sound or without, at any frame rate.
    pub fn speaking(radio: *const Radio, now: i32) bool {
        const until = radio.until orelse return false;
        return now < until;
    }

    /// `radio_busy` (`0x004561A0`): whether a line plays at the frame's tick `now`, or waits.
    pub fn busy(radio: *const Radio, now: i32) bool {
        return radio.speaking(now) or radio.count > 0;
    }

    /// `radio_say` (`0x004562D0`), outside a multiplayer mission: `line` said as `mode` has it.
    /// Said at once (`sayNow`), it ends the line playing. Queued, it waits its turn (`frame`),
    /// dropped past its expiry from the frame's start where it has one, or where the queue is
    /// full.
    pub fn say(radio: *Radio, ctx: Context, line: Line, mode: Mode) void {
        const destination: Destination = .{ .local = radio };
        destination.say(ctx, line, mode);
    }

    /// Applies a line after the hook. Idle-only lines use the receiving radio's queue.
    fn deliver(radio: *Radio, ctx: Context, line: Line, mode: Mode, deadline: ?i32) void {
        switch (mode) {
            .now => radio.sayNow(ctx, line),
            .queued => radio.enqueue(ctx, line, deadline),
            .if_idle => if (!radio.busy(ctx.frame_start)) radio.enqueue(ctx, line, deadline),
            _ => {},
        }
    }

    /// `radio_say`'s mode 0: the window opens held unless it is open (`Windows.hold`), the line
    /// playing stops, the window names the speaker, their side found (`sideOf`), and the line's
    /// speech is read and its film played, the line starting with it (`start`).
    fn sayNow(radio: *Radio, ctx: Context, line: Line) void {
        radio.held = true;
        if (ctx.windows) |windows| if (windows.status.get(.radio).phase != .open) windows.hold(.radio);
        radio.stopSpeech(ctx.sounds);
        radio.name = line.name;
        radio.speaker = line.speaker orelse .of(ctx.all, line.object);
        radio.side = radio.speaker.sideIn(ctx.all);
        radio.load(line.speech);
        radio.start(ctx, line.film, line.flags);
    }

    /// `radio_say_pilot` (`0x00456250`): `speech` said by pilot `pilot` of the pilots' table, its
    /// face moving as `head` says, outside a multiplayer mission.
    pub fn sayPilot(radio: *Radio, ctx: Context, pilot: u16, head: pilots.Head, speech: []const u8, mode: Mode, flags: hudmovie.Flags, expiry: i32) void {
        const destination: Destination = .{ .local = radio };
        destination.sayPilot(ctx, pilot, head, speech, mode, flags, expiry);
    }

    /// `radio_say_ship` (`0x004561C0`): `speech` said by the ship in slot `ship`, its pilot's face
    /// moving as `head` says, outside a multiplayer mission: not by a stand-in, nor a ship
    /// exploding.
    ///
    /// **Fix:** the game reads beside the pilots' table for a pilot past it; OpenReliant says the
    /// line with the dead channel's film and no name. Where the game's ship has no pilot record it
    /// says nothing; every ship OpenReliant makes has a pilot.
    pub fn sayShip(radio: *Radio, ctx: Context, ship: u16, head: pilots.Head, speech: []const u8, mode: Mode, flags: hudmovie.Flags, expiry: i32) void {
        const destination: Destination = .{ .local = radio };
        destination.sayShip(ctx, ship, head, speech, mode, flags, expiry);
    }

    /// The radio's work for a game frame of `ticks`, at the game's tick `game_ticks`, as
    /// `mission_frame` does it after the controls, then `hud_draw`: the film's timer (`runFilm`),
    /// the queue (`frame`), the reports (`stepReports`), the wait for the window (`waitForWindow`),
    /// and the window's close once the line is over (`closeOver`).
    pub fn step(radio: *Radio, ctx: Context, ticks: u32, game_ticks: u32) void {
        radio.runFilm(ctx, ticks);
        radio.frame(ctx);
        radio.stepReports(ctx, game_ticks);
        radio.waitForWindow(ctx, @intCast(ticks));
        radio.closeOver(ctx);
    }

    /// `radio_frame` (`0x00456510`), each frame: while lines wait, the window is shut or closing and
    /// no line plays, the next is taken, and said unless its time has passed: the window opens
    /// held, names the speaker, and, where the line is someone's, its speech is read and its film
    /// played, the line starting with it. One that is nobody's leaves the window open with nothing
    /// in it, which then closes.
    ///
    /// The game reads the display's window to tell whether it is up. The radio holds it itself
    /// (`held`), so it works the same where nothing is drawn, as on a server. Not ported: a mission
    /// that opens the radio's window itself (`OpenInstrument` with window 0), which no shipped
    /// mission does, doesn't hold the queue.
    pub fn frame(radio: *Radio, ctx: Context) void {
        if (radio.count == 0) return;
        if (radio.held) return;
        if (radio.speaking(ctx.frame_start)) return;
        const line = &radio.queue[radio.read];
        if (line.due(ctx.frame_start)) {
            radio.hold(ctx);
            radio.dropLine();
            radio.speaker = line.speaker;
            radio.name = line.name;
            if (line.speaker.number() != nobody) {
                radio.side = line.speaker.sideIn(ctx.all);
                radio.load(line.speech.slice());
                radio.start(ctx, line.film.slice(), line.flags);
            }
        }
        radio.count -= 1;
        radio.read = (radio.read + 1) % queue_size;
    }

    /// `0x004560D0`: the first report free, or null where all are taken.
    pub fn freeReport(radio: *const Radio) ?usize {
        for (radio.reports, 0..) |report, place| {
            if (report == null) return place;
        }
        return null;
    }

    /// `0x00456050`, each frame after `frame`: each report whose time has passed at `game_ticks`
    /// goes, and one of `said_report` is said, queued, looping and never too late (`say`), unless
    /// it is nobody's or `unsaid_object`'s, or a ship's that is exploding. A ship's report is
    /// named by its pilot's face, a pilot's by the report's name.
    pub fn stepReports(radio: *Radio, ctx: Context, game_ticks: u32) void {
        for (&radio.reports) |*held| {
            const report = held.* orelse continue;
            if (game_ticks <= report.due) continue;
            held.* = null;
            if (report.kind != said_report or report.speaker.number() == nobody or report.speaker.number() == unsaid_object) continue;
            var name: ?u16 = report.name;
            if (report.speaker.number() < pilot_base) {
                if (report.speaker.number() < 0 or report.speaker.number() >= ctx.all.slots.len) continue;
                const index = report.speaker.shipIn(ctx.all) orelse continue;
                const object = &ctx.all.slots[index].object;
                if (object.flags.exploding) continue;
                name = ctx.all.faces.nameOf(object.pilot);
            }
            radio.say(ctx, .{
                .film = report.film.slice(),
                .speech = report.speech.slice(),
                .name = name,
                .object = report.speaker.number(),
                .speaker = report.speaker,
            }, .queued);
        }
    }

    /// The film's timer for a frame of `ticks` (`hudmovie.Movie.run`): a film that held for its
    /// line, which is over, has stopped, and the window closes.
    pub fn runFilm(radio: *Radio, ctx: Context, ticks: u32) void {
        if (!radio.movie.run(ticks, radio.speaking(ctx.frame_start), squadron(ctx.all))) return;
        radio.release(ctx);
    }

    /// `hud_draw` (`0x0048531D`), each frame: while the line said waits for the window to open
    /// (`hudmovie.Movie.waiting`), the frame's ticks are counted, and at `speech_delay` the line
    /// starts, and its film with it.
    ///
    /// **Improvement:** the game counts the drawn frames' ticks, and the closes below run as it
    /// draws the window; OpenReliant runs both in the game frame (`step`), so the radio's timing
    /// doesn't depend on what is drawn.
    pub fn waitForWindow(radio: *Radio, ctx: Context, ticks: i32) void {
        const movie = &radio.movie;
        if (!movie.waiting) return;
        movie.waited += ticks;
        if (movie.waited < speech_delay) return;
        radio.startLine(ctx);
        movie.waiting = false;
    }

    /// `hud_window_draw`'s case 0 (`hud.radio.frame`), while the radio holds its window: a film
    /// that has stopped closes the window, and once the line is over the window closes and the film
    /// stops.
    fn closeOver(radio: *Radio, ctx: Context) void {
        if (!radio.held) return;
        if (!radio.movie.playing) return radio.release(ctx);
        if (radio.movie.waiting or radio.speaking(ctx.frame_start)) return;
        radio.release(ctx);
        radio.movie.stop();
    }

    /// The window held open (`Windows.hold`), where there is a display to show it.
    fn hold(radio: *Radio, ctx: Context) void {
        radio.held = true;
        if (ctx.windows) |windows| windows.hold(.radio);
    }

    /// The window let go to close (`Windows.close`).
    fn release(radio: *Radio, ctx: Context) void {
        radio.held = false;
        if (ctx.windows) |windows| windows.close(.radio);
    }

    /// `cmd_PlaySpeech`'s line (`0x00458090`): the speech file `speech` played at once, without a
    /// window or a film, ending the line playing. The game reads it into a buffer of its own
    /// (`0x005883D0`), so a line waiting for the window keeps its own.
    pub fn playSpeech(radio: *Radio, ctx: Context, speech: []const u8) void {
        radio.stopSpeech(ctx.sounds);
        const bytes = radio.readSpeech(speech) orelse return;
        defer radio.gpa.free(bytes);
        radio.play(ctx, bytes, speech, null);
    }

    /// The string of the name the window writes over the speaker's face (`hud.radio.frame`): the
    /// speaker's, while their line plays; none while a line waits for the window, between lines,
    /// and for a line without a name.
    pub fn shownName(radio: *const Radio) ?u16 {
        if (!radio.movie.playing or radio.movie.waiting) return null;
        return radio.name;
    }

    /// The ship whose line the window names while it is open or opening, unless it is cloaked
    /// (`hud_comms_marker`, `0x0048B0F0`; `hud_radar`, `0x00488BDE`); none for a pilot's line or
    /// nobody's.
    ///
    /// **Fix:** the radar takes a pilot's number for a slot, and marks whatever ship lies there;
    /// OpenReliant marks only a ship whose line it is.
    pub fn speakingShip(radio: *const Radio, windows: *const Windows, all: *const create.Objects) ?u16 {
        if (!windows.up(.radio)) return null;
        const ship = radio.speaker.shipIn(all) orelse return null;
        if (all.slots[ship].object.flags.cloaked) return null;
        return ship;
    }

    fn enqueue(radio: *Radio, ctx: Context, line: Line, deadline: ?i32) void {
        if (radio.count >= queue_size) return;
        radio.queue[radio.write] = .{
            .flags = line.flags,
            .name = line.name,
            .film = .of(line.film),
            .speech = .of(line.speech),
            .speaker = line.speaker orelse .of(ctx.all, line.object),
            .expiry = deadline,
        };
        radio.count += 1;
        radio.write = (radio.write + 1) % queue_size;
    }

    /// The film at `film` played as `flags` say (`hudmovie.Movie.play`), and the line said with it
    /// started where a film was playing already; otherwise it waits for the window
    /// (`waitForWindow`).
    fn start(radio: *Radio, ctx: Context, film: []const u8, flags: hudmovie.Flags) void {
        if (radio.movie.play(film, flags, squadron(ctx.all))) radio.startLine(ctx);
    }

    /// The line said last (`line`) read from the archive, in place of the one before.
    fn load(radio: *Radio, speech: []const u8) void {
        radio.dropLine();
        radio.line = radio.readSpeech(speech) orelse &.{};
        radio.loaded = keptName(speech);
    }

    fn dropLine(radio: *Radio) void {
        radio.gpa.free(radio.line);
        radio.line = &.{};
    }

    /// `speech_start` for the line said last, which then goes.
    fn startLine(radio: *Radio, ctx: Context) void {
        if (radio.line.len == 0) return;
        defer radio.dropLine();
        radio.play(ctx, radio.line, std.mem.sliceTo(&radio.loaded, 0), radio.name);
    }

    /// Reads the speech file that `speech` names, from a mod or the archive (`readLine`).
    fn readSpeech(radio: *Radio, speech: []const u8) ?[]u8 {
        return readLine(radio.gpa, radio.recordings, radio.archive, speech);
    }

    /// Plays `bytes`, a speech file, in place of the line playing: the line lasts its length from
    /// the frame's start (`until`), and where anything is heard, the game frame asks for it
    /// (`hog_snd.commands.Commands.speak`), to play as `cbox.Player.start` plays it, at the volume
    /// of every line the game plays. A file that is not a speech file is left out with a warning.
    ///
    /// The main thread unscrambles the file in place as it parses it to play it, so the game frame
    /// only reads its length (`cbox.Line.ticksIn`) and hands it over as the archive holds it.
    ///
    /// `speech` names the file, by which the mods' text for the line is found (`subtitle`), and
    /// `name` is the string of the speaker's name, where the window shows one for the line.
    fn play(radio: *Radio, ctx: Context, bytes: []const u8, speech: []const u8, name: ?u16) void {
        const ticks = cbox.Line.ticksIn(bytes) orelse {
            log.warn("a line of the radio's is not a speech file or a recording", .{});
            return;
        };
        radio.until = ctx.frame_start +% @as(i32, @intCast(ticks));
        radio.spoken = if (text_files.subtitles.of(speech)) |text| .{ .text = text, .name = name, .from = ctx.frame_start, .ticks = @intCast(ticks) } else null;
        if (ctx.sounds) |asked| asked.speak(bytes, radio.style);
    }
};

/// The side of whoever says a line whose `object` is (`radio_say`, `0x00456475`): a ship's, a
/// pilot's face's, or the friendly side for nobody's. One past the objects or the pilots' table,
/// which the game reads beside them, is friendly too.
pub fn sideOf(all: *const create.Objects, object: i32) gameobj.Side(u16) {
    if (object >= pilot_base) {
        const face = all.faces.of(object - pilot_base) orelse return .friendly;
        return face.side;
    }
    if (object < 0 or object >= all.count) return .friendly;
    const side = @backingInt(all.slots[@intCast(object)].object.side);
    return @fromBackingInt(@as(u16, @truncate(@as(u32, @bitCast(side)))));
}

test Radio {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    // An archive of two lines, and one of films.
    var archives: testing.Archives = undefined;
    try archives.init(gpa, io, &.{ "MS1_BAN_001", "PLCK_001" }, &.{
        .{ .name = "45volntrs_plt.fm8", .frames = 2, .colour = 0x40 },
        .{ .name = "static.fm8", .frames = 2, .colour = 0x80 },
    });
    defer archives.deinit();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    mission.objects.mission_number = 1;
    const wingman = try mission.add(.of(.predator), @splat(0));
    const enemy = try mission.add(.of(.predator), .{ 0, 0, 1000 });
    mission.slot(enemy).object.side = .hostile;

    var radio = archives.radio(gpa, io);
    var speaker: hog_snd.testing.Speaker = undefined;
    try speaker.init(2, null);
    defer speaker.deinit();
    defer radio.deinit();
    try std.testing.expect(radio.archive != null and radio.movie.archive != null);
    var windows: Windows = .{};
    var ctx: Context = .{ .sounds = &speaker.asked, .windows = &windows, .all = mission.objects, .frame_start = 100 };

    // A line said at once opens the window held and names its speaker; the line waits for the
    // window, with its film, the 45th Tigers' pilot's as the Volunteers' in mission 1.
    radio.sayShip(ctx, wingman, .squadron, "ms1_ban_001.ut", .now, .looping, no_expiry);
    try std.testing.expectEqual(.opening, windows.status.get(.radio).phase);
    try std.testing.expect(windows.status.get(.radio).held and radio.held);
    try std.testing.expectEqual(pilots.faces[0].name, radio.name.?);
    try std.testing.expectEqual(@as(i32, wingman), radio.speaker.number());
    try std.testing.expect(radio.movie.playing and radio.movie.waiting);
    var picture: hudmovie.Picture = .init(gpa);
    defer picture.deinit();
    picture.follow(&radio.movie);
    try std.testing.expectEqual([4]u8{ 0x40, 0x40, 0x40, 0xFF }, picture.rgba[0..4].*);
    try std.testing.expect(!radio.speaking(ctx.frame_start));
    radio.waitForWindow(ctx, speech_delay - 1);
    try std.testing.expect(!radio.speaking(ctx.frame_start));
    radio.waitForWindow(ctx, 1);
    try std.testing.expect(!radio.movie.waiting);
    // The line lasts its 20 ticks from the frame it starts in.
    try std.testing.expect(radio.speaking(100) and radio.speaking(119) and !radio.speaking(120));
    // The game frame asks for the line's file as the archive holds it, still scrambled: the main
    // thread unscrambles it once, as it parses it to play it.
    const asked = speaker.asked.list.items;
    const archived = radio.readSpeech("ms1_ban_001.ut").?;
    defer gpa.free(archived);
    try std.testing.expectEqualSlices(u8, archived, asked[asked.len - 1].speech.bytes);

    // A line queued waits while the window is held, and until the line playing is over.
    radio.sayShip(ctx, enemy, .talking, "plck_001.ut", .queued, .looping, no_expiry);
    try std.testing.expectEqual(1, radio.count);
    radio.frame(ctx);
    try std.testing.expectEqual(1, radio.count);
    // Once it is over, the window closes and the film stops. Then the queued line is taken: it
    // opens the window again, and its line waits for it, on the hostile side.
    ctx.frame_start = 120;
    radio.closeOver(ctx);
    try std.testing.expect(!radio.held and !radio.movie.playing);
    try std.testing.expectEqual(.closing, windows.status.get(.radio).phase);
    radio.frame(ctx);
    try std.testing.expectEqual(0, radio.count);
    try std.testing.expect(radio.held and radio.movie.waiting);
    try std.testing.expectEqual(.hostile, radio.side);
    radio.waitForWindow(ctx, speech_delay);
    try std.testing.expect(radio.speaking(ctx.frame_start));
    // The ship whose line it is shows while the window is up, unless cloaked.
    try std.testing.expectEqual(enemy, radio.speakingShip(&windows, mission.objects).?);
    mission.slot(enemy).object.flags.cloaked = true;
    try std.testing.expectEqual(null, radio.speakingShip(&windows, mission.objects));

    // A line queued unless the radio is busy waits for it to go quiet; one whose time has passed
    // is dropped unsaid.
    const pilot_line: Line = .{ .film = hudmovie.static_film, .speech = "plck_001.ut", .name = null, .object = pilot_base + 3, .expiry = 50 };
    radio.say(ctx, pilot_line, .if_idle);
    try std.testing.expectEqual(0, radio.count);
    ctx.frame_start = 140;
    radio.say(ctx, pilot_line, .if_idle);
    try std.testing.expectEqual(1, radio.count);
    try std.testing.expectEqual(190, radio.queue[radio.read].expiry.?);
    radio.closeOver(ctx);
    ctx.frame_start = 200;
    radio.frame(ctx);
    try std.testing.expectEqual(0, radio.count);
    try std.testing.expect(!radio.speaking(ctx.frame_start));
    // The queue holds five; a sixth is dropped.
    for (0..queue_size + 1) |_| radio.say(ctx, pilot_line, .queued);
    try std.testing.expectEqual(queue_size, radio.count);
    radio.reset(&speaker.asked);
    try std.testing.expectEqual(0, radio.count);
    try std.testing.expect(!radio.movie.playing and !radio.held);

    // A line played by the script has no window nor film, and lasts its length; one the archive
    // lacks is left out.
    radio.playSpeech(ctx, "ms1_ban_001.ut");
    try std.testing.expect(radio.speaking(200) and !radio.speaking(220));
    try std.testing.expect(!radio.movie.playing);
    radio.playSpeech(ctx, "nothing.ut");
    try std.testing.expect(!radio.speaking(ctx.frame_start));
}

test "the radio's step times its lines by the game's ticks, heard or not" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    // Lines of a fifth of a second: 20 ticks.
    var archives: testing.Archives = undefined;
    try archives.init(gpa, io, &.{ "MS1_BAN_001", "PLCK_001" }, &.{
        .{ .name = "45volntrs_plt.fm8", .frames = 2, .colour = 0x40 },
        .{ .name = "static.fm8", .frames = 2, .colour = 0x80 },
    });
    defer archives.deinit();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    mission.objects.mission_number = 1;
    const wingman = try mission.add(.of(.predator), @splat(0));

    var radio = archives.radio(gpa, io);
    // Without a driver, as with `--no-sound`: nothing is heard.
    var sound: hog_snd.Sound = .{};
    var asked: hog_snd.commands.Commands = .{ .gpa = gpa };
    defer asked.deinit(&sound);
    defer radio.deinit();
    var windows: Windows = .{};
    var ctx: Context = .{ .sounds = &asked, .windows = &windows, .all = mission.objects, .frame_start = 100 };

    // Step by step, the line waits for the window, then lasts its 20 ticks while its film loops.
    // Once it is over, the window closes and the film stops, so a script waiting for the film
    // waits that long.
    radio.sayShip(ctx, wingman, .squadron, "ms1_ban_001.ut", .now, .looping, no_expiry);
    var steps: i32 = 0;
    while (radio.movie.playing) : (steps += 1) {
        radio.step(ctx, 1, @intCast(ctx.frame_start));
        ctx.frame_start += 1;
    }
    try std.testing.expectEqual(speech_delay + 20, steps);
    try std.testing.expect(!radio.held);
    try std.testing.expectEqual(.closing, windows.status.get(.radio).phase);

    // A line said at once over a film that plays starts at once, ends the one playing and lasts
    // its own time. As a mission ends, the line playing stops at once.
    radio.sayShip(ctx, wingman, .squadron, "ms1_ban_001.ut", .now, .looping, no_expiry);
    radio.waitForWindow(ctx, speech_delay);
    ctx.frame_start += 10;
    radio.sayShip(ctx, wingman, .squadron, "ms1_ban_001.ut", .now, .looping, no_expiry);
    try std.testing.expect(radio.speaking(ctx.frame_start + 19) and !radio.speaking(ctx.frame_start + 20));
    radio.stopSpeech(&asked);
    try std.testing.expect(!radio.speaking(ctx.frame_start));
    radio.reset(&asked);
    try std.testing.expect(!radio.speaking(ctx.frame_start));

    // With no sound at all, as on a server, the world's radio is still on air, and a line lasts as
    // long; a mission's start ends it.
    var world = mission.world();
    world.radio = &radio;
    _, var unheard = onAir(world).?;
    try std.testing.expectEqual(null, unheard.sounds);
    unheard.frame_start = ctx.frame_start;
    radio.sayShip(unheard, wingman, .squadron, "ms1_ban_001.ut", .now, .looping, no_expiry);
    radio.waitForWindow(unheard, speech_delay);
    try std.testing.expect(radio.speaking(unheard.frame_start + 19) and !radio.speaking(unheard.frame_start + 20));
    radio.reset(null);
    try std.testing.expect(!radio.speaking(unheard.frame_start));
}

test sideOf {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const enemy = try mission.add(.of(.predator), @splat(0));
    mission.slot(enemy).object.side = .hostile;
    try std.testing.expectEqual(.hostile, sideOf(mission.objects, enemy));
    try std.testing.expectEqual(.friendly, sideOf(mission.objects, nobody));
    // A pilot's side is its face's, and the pilots past the table friendly.
    try std.testing.expectEqual(pilots.faces[21].side, sideOf(mission.objects, pilot_base + 21));
    try std.testing.expectEqual(.friendly, sideOf(mission.objects, pilot_base + pilots.faces.len));
}

test filmPath {
    var buffer: [film_path_size]u8 = undefined;
    const bandit = &pilots.faces[0];
    try std.testing.expectEqualStrings("pilots\\45TigersWL_Bandit_d.fm8", filmPath(&buffer, bandit, .dying));
    try std.testing.expectEqualStrings(hudmovie.static_film, filmPath(&buffer, bandit, @fromBackingInt(4)));
    try std.testing.expectEqualStrings(hudmovie.static_film, filmPath(&buffer, null, .talking));
}

test readLine {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try hog.testing.write(gpa, io, tmp.dir, "speech.hog", &.{
        .{ .name = "ABRT_001", .data = "the game's line" },
        .{ .name = "ABRT_002", .data = "the game's other line" },
        .{ .name = "ABRT_003", .data = "the game's third line" },
        // A line whose length's second byte is `FB`, which only a `10 FB` start would expand.
        .{ .name = "ABRT_004", .data = "\x00\xFB\x00\x00speech" },
        .{ .name = "x", .data = "cut at the first dot" },
    });
    try tmp.dir.createDirPath(io, "mods/voices");
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/voices/abrt_001", .data = "a mod's line" });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/voices/abrt_001.ut", .data = "the same line with the extension" });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/voices/abrt_003.ut", .data = "a mod's line with the extension" });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/voices/abrt_002.wav", .data = "a mod's recording" });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/voices/abrt_003.mp3", .data = "a recording no decoder reads" });
    var mods: bigfile.Mods = try .open(gpa, io, tmp.dir, null);
    defer mods.close(gpa);
    var archive: hog.Archive = try .open(gpa, io, tmp.dir, "speech.hog");
    defer archive.close(gpa);
    // The mods, without a decoder for recordings that aren't WAVE files.
    const source: recordings.Source = .{ .mods = &mods, .codec = null };

    // A mod's line by the name the archive uses, which wins over the same name with the extension,
    // and then a line from the archive.
    const modded = readLine(gpa, source, archive, "ms_speech\\ABRT_001.ut").?;
    defer gpa.free(modded);
    try std.testing.expectEqualStrings("a mod's line", modded);
    // A mod's recording wins over the game's line.
    const recorded = readLine(gpa, source, archive, "ABRT_002.ut").?;
    defer gpa.free(recorded);
    try std.testing.expectEqualStrings("a mod's recording", recorded);
    // A mod's line with the extension, as sltool writes it; an MP3 recording without the codec to
    // decode it is left out for it.
    const extended = readLine(gpa, source, archive, "ABRT_003.ut").?;
    defer gpa.free(extended);
    try std.testing.expectEqualStrings("a mod's line with the extension", extended);
    // Without the archive, only the mods' lines.
    const alone = readLine(gpa, source, null, "ABRT_001.ut").?;
    defer gpa.free(alone);
    try std.testing.expectEqualStrings("a mod's line", alone);
    try std.testing.expectEqual(null, readLine(gpa, source, null, "ABRT_004.ut"));
    // Read as the game reads them: as stored unless they start `10 FB`, the name cut at the first
    // dot when `ut` follows, with case.
    const stored = readLine(gpa, source, archive, "ABRT_004.ut").?;
    defer gpa.free(stored);
    try std.testing.expectEqualStrings("\x00\xFB\x00\x00speech", stored);
    const cut = readLine(gpa, source, archive, "x.ut.wav").?;
    defer gpa.free(cut);
    try std.testing.expectEqualStrings("cut at the first dot", cut);
    try std.testing.expectEqual(null, readLine(gpa, source, archive, "ABRT_002.UT"));
}

test "PERMISSION TO LAND's answers wait their time, then the radio says them" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var archives: testing.Archives = undefined;
    try archives.init(gpa, io, &.{ "MPHUD_012", "FPHUD_012" }, &.{.{ .name = "static.fm8", .frames = 1, .colour = 0x80 }});
    defer archives.deinit();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    const reliant = try mission.add(.of(.reliant), .{ 0, 0, 1000 });
    var radio = archives.radio(gpa, io);
    var speaker: hog_snd.testing.Speaker = undefined;
    try speaker.init(2, null);
    defer speaker.deinit();
    defer radio.deinit();
    var variables: vm.Variables = .{ .landing_cleared = 1, .mission_success = .success };
    var world = mission.world();
    world.variables = &variables;
    world.radio = &radio;
    speaker.hear(&world);
    mission.player.carrier = .of(mission.objects, reliant);

    // The pilot asks at once, and the Reliant's bridge answers in its time, clearing the ship by one
    // of the lines for a success.
    permissionToLand(world, 100);
    try std.testing.expect(radio.speaking(mission.clock.frame_start));
    const report = radio.reports[0].?;
    try std.testing.expectEqual(reliant_bridge, report.speaker.number());
    try std.testing.expectEqual(bridge_name, report.name);
    try std.testing.expectEqual(100 + report_delay, report.due);
    try std.testing.expectEqualStrings("pilots\\Rel_Brdge_Off.fm8", report.film.slice());
    try std.testing.expect(std.mem.startsWith(u8, report.speech.slice(), "rel_lnd_00"));
    try std.testing.expectEqual(.land, mission.slot(player).current().?.order);
    var windows: Windows = .{};
    const ctx: Context = .{ .sounds = &speaker.asked, .windows = &windows, .all = mission.objects, .frame_start = 0 };
    radio.stepReports(ctx, 100 + report_delay);
    try std.testing.expectEqual(0, radio.count);
    radio.stepReports(ctx, 101 + report_delay);
    try std.testing.expectEqual(null, radio.reports[0]);
    try std.testing.expectEqual(1, radio.count);
    try std.testing.expectEqual(reliant_bridge, radio.queue[radio.read].speaker.number());
    try std.testing.expectEqual(bridge_name, radio.queue[radio.read].name.?);

    // Not cleared, it refuses; and with the reports all taken, nothing answers and nothing lands.
    radio.reset(&speaker.asked);
    mission.slot(player).object.order_count = 0;
    variables.landing_cleared = 0;
    permissionToLand(world, 1000);
    try std.testing.expect(std.mem.startsWith(u8, radio.reports[0].?.speech.slice(), "rel_lnd_den_0"));
    try std.testing.expectEqual(0, mission.slot(player).object.order_count);
    variables.landing_cleared = 1;
    for (&radio.reports) |*held| held.* = radio.reports[0];
    permissionToLand(world, 2000);
    try std.testing.expectEqual(0, mission.slot(player).object.order_count);
    try std.testing.expectEqual(null, radio.freeReport());

    // In training, the flight instructor answers.
    radio.reset(&speaker.asked);
    mission.objects.mission_number = create.training_missions[0];
    mission.player.female = true;
    permissionToLand(world, 3000);
    try std.testing.expect(radio.speaking(mission.clock.frame_start));
    try std.testing.expectEqual(instructor, radio.reports[0].?.speaker.number());
    try std.testing.expectEqualStrings("pilots\\VirtFlt_Ins.fm8", radio.reports[0].?.film.slice());
    try std.testing.expectEqualStrings(instructor_line, radio.reports[0].?.speech.slice());
    // So does the simulator's training, whatever its mission.
    radio.reset(&speaker.asked);
    mission.objects.mission_number = 1;
    mission.objects.simulator.mode = .training;
    permissionToLand(world, 4000);
    try std.testing.expectEqual(instructor, radio.reports[0].?.speaker.number());
}

test permissionToLand {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var variables: @import("../vm.zig").Variables = .{};
    var world = mission.world();
    world.variables = &variables;
    const player = try mission.add(.of(.predator), @splat(0));
    const reliant = try mission.add(.of(.reliant), .{ 0, 0, 1000 });
    const slot = mission.slot(player);

    // Not yet cleared, the ship lands on nothing, and the key goes unheard for a while.
    mission.player.carrier = .of(mission.objects, reliant);
    permissionToLand(world, 100);
    try std.testing.expectEqual(0, slot.object.order_count);
    try std.testing.expectEqual(100 + permission_every, mission.player.permission_heard_from);
    // Cleared, it is heard again only once the while is up, and the ship lands on its carrier.
    variables.landing_cleared = 1;
    permissionToLand(world, 100 + permission_every - 1);
    try std.testing.expectEqual(0, slot.object.order_count);
    permissionToLand(world, 100 + permission_every);
    try std.testing.expectEqual(.land, slot.current().?.order);
    try std.testing.expectEqual(reliant, slot.current().?.target.slotIn(mission.objects).?);

    // A ship that launched from no carrier lands on nothing.
    slot.object.order_count = 0;
    mission.player.carrier = null;
    permissionToLand(world, 10000);
    try std.testing.expectEqual(0, slot.object.order_count);

    // Nor does one whose carrier offers no landing, as the Victorious does until a mod or a script
    // gives it one; then the ship lands on it.
    const victorious = try mission.add(.of(.victorious), .{ 0, 0, 2000 });
    mission.player.carrier = .of(mission.objects, victorious);
    permissionToLand(world, 20000);
    try std.testing.expectEqual(0, slot.object.order_count);
    mission.slot(victorious).landing = .bay;
    permissionToLand(world, 30000);
    try std.testing.expectEqual(.land, slot.current().?.order);
    try std.testing.expectEqual(victorious, slot.current().?.target.slotIn(mission.objects).?);
}

/// What the tests of the radio's users share.
pub const testing = struct {
    /// The radio's archives, in a directory of their own: a line of silence under each name of
    /// `lines` in `speech.hog`, as the game's archive holds them, without extensions, and `films`
    /// in `pilots.hog`.
    pub const Archives = struct {
        tmp: std.testing.TmpDir,

        pub fn init(archives: *Archives, gpa: Allocator, io: Io, lines: []const []const u8, films: []const hudmovie.testing.Film) !void {
            archives.tmp = std.testing.tmpDir(.{});
            errdefer archives.tmp.cleanup();
            const silence = try cbox.testFile(gpa, 4410, 200);
            defer gpa.free(silence);
            const members = try gpa.alloc(hog.Member, lines.len);
            defer gpa.free(members);
            for (members, lines) |*member, name| member.* = .{ .name = name, .data = silence };
            try hog.testing.write(gpa, io, archives.tmp.dir, "speech.hog", members);
            try hudmovie.testing.write(gpa, io, archives.tmp.dir, "pilots.hog", films);
        }

        /// The radio on them (`Radio.openAt`).
        pub fn radio(archives: *const Archives, gpa: Allocator, io: Io) Radio {
            return .openAt(gpa, io, archives.tmp.dir, "speech.hog", "pilots.hog");
        }

        pub fn deinit(archives: *Archives) void {
            archives.tmp.cleanup();
        }
    };

    /// A world heard through a radio, in mission 1: the player's ship, a fighter of the player's
    /// wing flown by Bandit, and an enemy fighter whose pilot speaks in the Russian voice.
    pub const Heard = struct {
        archives: Archives,
        mission: gameobj.testing.Mission,
        speaker: hog_snd.testing.Speaker,
        radio: Radio,
        variables: vm.Variables,
        wingman: u16,
        enemy: u16,

        /// Bandit, the pilot of the wingman and of the enemy, whose voice is the Russian one.
        pub const bandit = 0;

        pub fn init(heard: *Heard) !void {
            const gpa = std.testing.allocator;
            const io = std.testing.io;
            // A line of Moose's, and the pilot's own asking the wingmen.
            try heard.archives.init(gpa, io, &.{ "PLCK_001", "MPHUD_001", "MPHUD_002", "MPHUD_003" }, &.{.{ .name = "static.fm8", .frames = 1, .colour = 0x80 }});
            errdefer heard.archives.deinit();
            const mission = &heard.mission;
            try mission.init(gpa);
            errdefer mission.deinit();
            mission.objects.mission_number = 1;
            mission.tables.combat[@backingInt(gameobj.GameType.predator)].class = .fighter;
            _ = try mission.add(.of(.predator), @splat(0));
            heard.wingman = try mission.add(.of(.predator), .{ 0, 0, 1000 });
            heard.enemy = try mission.add(.of(.predator), .{ 0, 0, 2000 });
            for ([_]u16{ heard.wingman, heard.enemy }) |ship| mission.slot(ship).object.pilot = bandit;
            mission.slot(heard.wingman).object.wing = .player;
            mission.slot(heard.enemy).object.side = .hostile;
            try heard.speaker.init(2, null);
            heard.radio = heard.archives.radio(gpa, io);
            heard.variables = .{};
        }

        /// `init`, with the player's ship first in the player's wing and the wingman second, and
        /// the player's ship targeting the enemy under its controls.
        pub fn initWing(heard: *Heard) !gameobj.World {
            try heard.init();
            errdefer heard.deinit();
            const all = heard.mission.objects;
            all.wing[0] = 0;
            all.wing[1] = heard.wingman;
            all.slots[heard.enemy].object.flags.targetable = true;
            _ = try aigeneric.pushShip(heard.mission.orders(), 0, .player_control, heard.enemy, null);
            return heard.world();
        }

        pub fn deinit(heard: *Heard) void {
            heard.radio.deinit();
            heard.speaker.deinit();
            heard.mission.deinit();
            heard.archives.deinit();
        }

        pub fn world(heard: *Heard) gameobj.World {
            var seen = heard.mission.world();
            seen.radio = &heard.radio;
            heard.speaker.hear(&seen);
            seen.variables = &heard.variables;
            return seen;
        }

        /// The line `back` places behind the next to be said.
        pub fn queued(heard: *const Heard, back: usize) *const Queued {
            return &heard.radio.queue[(heard.radio.read + back) % queue_size];
        }

        /// Whether the line `back` places behind the next is `speaker`'s, and one of `lines`, as it
        /// starts: the suffix a ship's pilot's voice ends.
        pub fn expectLine(heard: *const Heard, back: usize, speaker: i32, lines: []const []const u8) !void {
            const line = heard.queued(back);
            try std.testing.expectEqual(speaker, line.speaker.number());
            const speech = line.speech.slice();
            for (lines) |suffix| {
                if (std.mem.endsWith(u8, speech, suffix)) return;
            }
            std.debug.print("{s} is none of the lines\n", .{speech});
            return error.TestUnexpectedResult;
        }
    };
};

test shipLine {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ship = try mission.add(.of(.predator), @splat(0));
    const object = &mission.slot(ship).object;
    var buffer: [ship_line_size]u8 = undefined;

    // A friendly ship's pilot speaks in its voice for the friendly side: Bandit's, and Moose none.
    object.pilot = 0;
    try std.testing.expectEqualStrings("banres_001.ut", shipLine(&buffer, mission.objects, ship, "res_001.ut").?);
    object.pilot = tigers_moose;
    try std.testing.expectEqual(null, shipLine(&buffer, mission.objects, ship, "res_001.ut"));
    // A hostile ship's pilot speaks in the Russian voice, but a pilot the game gives none.
    object.side = .hostile;
    object.pilot = 0;
    try std.testing.expectEqualStrings("rustnt_001.ut", shipLine(&buffer, mission.objects, ship, "tnt_001.ut").?);
    object.pilot = 21;
    try std.testing.expectEqual(pilots.Voice.prefix(@fromBackingInt(4)), null);
    try std.testing.expectEqual(null, shipLine(&buffer, mission.objects, ship, "tnt_001.ut"));
    // Any other side's has no line, nor a pilot past the table.
    object.side = .neutral;
    object.pilot = 0;
    try std.testing.expectEqual(null, shipLine(&buffer, mission.objects, ship, "tnt_001.ut"));
    object.side = .friendly;
    object.pilot = pilots.faces.len;
    try std.testing.expectEqual(null, shipLine(&buffer, mission.objects, ship, "tnt_001.ut"));
    // A mod's pilot with a voice of its own speaks in it on either side, though its base has none.
    var face = pilots.faces[21];
    face.own_voice = "trp";
    var list = [_]additions.pilots.Added{.{ .name = "a:trooper", .mod = "a", .base = 21, .extra = .{ .face = face } }};
    additions.pilots.install(&list);
    defer additions.pilots.reset();
    const records = try pilots.faceRecords(std.testing.allocator);
    defer std.testing.allocator.free(records);
    mission.objects.faces.load(records);
    object.pilot = additions.pilots.first;
    try std.testing.expectEqualStrings("trpres_001.ut", shipLine(&buffer, mission.objects, ship, "res_001.ut").?);
    object.side = .hostile;
    try std.testing.expectEqualStrings("trptnt_001.ut", shipLine(&buffer, mission.objects, ship, "tnt_001.ut").?);
}

test "the missile warning and the landing reminder" {
    var heard: testing.Heard = undefined;
    try heard.init();
    defer heard.deinit();
    const world = heard.world();
    const clock = &heard.mission.clock;
    const radio = &heard.radio;
    const moose_line = pilot_base + volunteers_moose;

    // A missile homing on the player's ship has Moose warn the pilot, at most once a while, and
    // never once the pilot has ejected.
    const player = heard.mission.slot(0);
    player.object.missile_homing = 1;
    clock.frame_start = 10;
    remarksFrame(world);
    try std.testing.expectEqual(1, radio.count);
    try heard.expectLine(0, moose_line, &missile_warnings);
    try std.testing.expectEqual(10 + missile_expiry, heard.queued(0).expiry.?);
    radio.reset(&heard.speaker.asked);
    clock.frame_start = 10 + missile_wait;
    remarksFrame(world);
    try std.testing.expectEqual(0, radio.count);
    clock.frame_start += 1;
    player.object.flags.ejected = true;
    remarksFrame(world);
    try std.testing.expectEqual(0, radio.count);
    player.object.missile_homing = 0;

    // Once the ship is cleared to land, Moose reminds the pilot to ask, a while on and a while
    // after; unless the script has the remarks unsaid.
    heard.variables.landing_cleared = 1;
    clock.frame_start = 100;
    remarksFrame(world);
    try std.testing.expect(heard.mission.player.remarks.landing_reminded);
    try std.testing.expectEqual(0, radio.count);
    clock.frame_start = 100 + landing_wait + 1;
    remarksFrame(world);
    try std.testing.expectEqual(1, radio.count);
    try heard.expectLine(0, moose_line, &landing_reminders);
    heard.mission.player.remarks.generic_comms_disabled = true;
    clock.frame_start += landing_wait + 1;
    remarksFrame(world);
    try std.testing.expectEqual(1, radio.count);
    try std.testing.expectEqual(clock.frame_start + landing_wait, heard.mission.player.remarks.landing_next);
    // Cleared no more, the reminder is over.
    heard.variables.landing_cleared = 0;
    remarksFrame(world);
    try std.testing.expect(!heard.mission.player.remarks.landing_reminded);

    // In training, the flight instructor reminds the pilot once, whatever the script has unsaid.
    radio.reset(&heard.speaker.asked);
    heard.mission.objects.mission_number = create.training_missions[0];
    heard.variables.landing_cleared = 1;
    remarksFrame(world);
    try std.testing.expectEqual(1, radio.count);
    try std.testing.expectEqual(instructor, heard.queued(0).speaker.number());
    try std.testing.expectEqualStrings(training_landing_reminder, heard.queued(0).speech.slice());
    clock.frame_start += 2 * landing_wait;
    remarksFrame(world);
    try std.testing.expectEqual(1, radio.count);
}

test "hosted missile warnings keep their recipient, cooldown and expiry" {
    var heard: testing.Heard = undefined;
    try heard.init();
    defer heard.deinit();
    const mission = &heard.mission;
    var host = mission.world();
    host.damage_rules = .cooperative;
    const all = host.objects;
    const first = all.player;
    const second = heard.wingman;
    all.players = 2;
    all.player = heard.enemy;
    const first_pilot = all.joinParticipant(first).?;
    const second_pilot = all.joinParticipant(second).?;
    const first_binding = all.bindParticipant(first_pilot, .of(all, first)).?;
    const second_binding = all.bindParticipant(second_pilot, .of(all, second)).?;

    const Notice = collision.HitFeedback.Addressed;
    const Recorded = struct {
        lines: [2]Notice = undefined,
        count: usize = 0,

        fn enqueue(context: *anyopaque, notice: Notice) void {
            const recorded: *@This() = @ptrCast(@alignCast(context));
            recorded.lines[recorded.count] = notice;
            recorded.count += 1;
        }
    };
    var recorded: Recorded = .{};
    host.hit_feedback = .{ .context = &recorded, .enqueue = Recorded.enqueue };
    const before = mission.random.fingerprint();
    const first_state = all.playerState(first).?;
    const second_state = all.playerState(second).?;
    mission.slot(heard.enemy).object.missile_homing = 1;
    mission.slot(first).object.missile_homing = 1;
    mission.clock.frame_start = 10;
    remarksFrame(host);
    try std.testing.expectEqual(1, recorded.count);
    try std.testing.expectEqual(first_binding, recorded.lines[0].recipient);
    try std.testing.expectEqual(0, second_state.missile_warning_next);

    mission.slot(second).object.missile_homing = 1;
    mission.clock.frame_start = 20;
    remarksFrame(host);
    try std.testing.expectEqual(2, recorded.count);
    try std.testing.expectEqual(second_binding, recorded.lines[1].recipient);
    try std.testing.expectEqual(before, mission.random.fingerprint());
    try std.testing.expectEqual(10 + missile_wait, first_state.missile_warning_next);
    try std.testing.expectEqual(20 + missile_wait, second_state.missile_warning_next);

    mission.clock.frame_start = 10 + missile_wait;
    remarksFrame(host);
    mission.clock.frame_start += 1;
    mission.slot(first).object.flags.ejected = true;
    remarksFrame(host);
    try std.testing.expectEqual(10 + missile_wait, first_state.missile_warning_next);
    mission.slot(first).object.flags.ejected = false;
    host.player.remarks.generic_comms_disabled = true;
    remarksFrame(host);
    host.player.remarks.generic_comms_disabled = false;
    const silenced_until = mission.clock.frame_start + missile_wait;
    try std.testing.expectEqual(silenced_until, first_state.missile_warning_next);

    host.damage_rules = .{ .arena = null };
    mission.clock.frame_start = silenced_until + 1;
    remarksFrame(host);
    try std.testing.expectEqual(2, recorded.count);
    try std.testing.expectEqual(silenced_until, first_state.missile_warning_next);

    const client = heard.world();
    all.player = first;
    mission.clock.frame_start = 10 + missile_expiry - 1;
    try std.testing.expect(!recorded.lines[1].present(client));
    try std.testing.expect(recorded.lines[0].present(client));
    try heard.expectLine(0, pilot_base + volunteers_moose, &missile_warnings);
    try std.testing.expectEqual(10 + missile_expiry, heard.queued(0).expiry.?);
    heard.radio.reset(client.sounds);
    mission.clock.frame_start = 10 + missile_expiry + 1;
    try std.testing.expect(recorded.lines[0].present(client));
    try std.testing.expectEqual(0, heard.radio.count);

    all.player = second;
    mission.clock.frame_start = 20 + missile_expiry;
    try std.testing.expect(recorded.lines[1].present(client));
    try std.testing.expect(recorded.lines[1].present(client));
    try std.testing.expectEqual(1, heard.radio.count);
    try std.testing.expectEqual(20 + missile_expiry, heard.queued(0).expiry.?);
    create.resetSlot(mission.orders(), second);
    _ = try create.createObject(all, &mission.tables, create.testing.no_models, second, .of(.predator), 0, @splat(0), &mission.random);
    _ = all.bindParticipant(second_pilot, .of(all, second)).?;
    try std.testing.expect(!recorded.lines[1].present(client));
    try std.testing.expectEqual(0, second_state.missile_warning_next);
}

test "hosted kill remarks keep the shooter, idle check and line deadlines" {
    var heard: testing.Heard = undefined;
    try heard.init();
    defer heard.deinit();
    const mission = &heard.mission;
    var host = mission.world();
    host.damage_rules = .cooperative;
    const all = host.objects;
    const first = all.player;
    const second = heard.wingman;
    all.players = 2;
    const first_pilot = all.joinParticipant(first).?;
    const second_pilot = all.joinParticipant(second).?;
    const first_binding = all.bindParticipant(first_pilot, .of(all, first)).?;
    const second_binding = all.bindParticipant(second_pilot, .of(all, second)).?;

    const Notice = collision.HitFeedback.Addressed;
    const Recorded = struct {
        all: *const create.Objects,
        kills_at_notice: [2]i32 = undefined,
        lines: [2]Notice = undefined,
        count: usize = 0,

        fn enqueue(context: *anyopaque, notice: Notice) void {
            if (notice.effect != .kill_remarks) return;
            const recorded: *@This() = @ptrCast(@alignCast(context));
            const state = &recorded.all.player_states[notice.recipient.participant.slot];
            recorded.kills_at_notice[recorded.count] = state.membership.joined.kills.count;
            recorded.lines[recorded.count] = notice;
            recorded.count += 1;
        }
    };
    var recorded: Recorded = .{ .all = all };
    host.hit_feedback = .{ .context = &recorded, .enqueue = Recorded.enqueue };
    host.player.remarks.kill_credit = false;
    const other = try mission.add(.of(.sabre), .{ 0, 0, 3000 });
    mission.slot(other).object.pilot = testing.Heard.bandit;
    mission.clock.frame_start = 20;
    mission.clock.game_ticks = 50;
    const before = mission.random.fingerprint();
    const old_shot: gameobj.DamageSource = .of(all, second);
    const aiexplode = @import("aiexplode.zig");
    collision.armorDamageFrom(host, heard.enemy, .fore, 1, old_shot, .collision);
    mission.slot(heard.enemy).object.flags.exploding = true;
    aiexplode.killCredit(host, heard.enemy);
    collision.armorDamage(host, other, .fore, 1, first, .collision);
    aiexplode.killCredit(host, other);
    aiexplode.killCredit(host, other);
    try std.testing.expectEqual(2, recorded.count);
    try std.testing.expectEqual([2]i32{ 1, 1 }, recorded.kills_at_notice);
    try std.testing.expectEqual(second_binding, recorded.lines[0].recipient);
    try std.testing.expectEqual(first_binding, recorded.lines[1].recipient);
    try std.testing.expectEqual(50 + kill_wait, all.playerState(first).?.kill_remark_next);
    try std.testing.expectEqual(50 + kill_wait, all.playerState(second).?.kill_remark_next);
    try std.testing.expectEqual(before, mission.random.fingerprint());
    try std.testing.expect(mission.slot(heard.enemy).object.flags.exploding);

    const notice = recorded.lines[0];
    const client = heard.world();
    try std.testing.expect(!notice.present(client));
    all.player = second;
    try std.testing.expect(notice.present(client));
    try std.testing.expectEqual(0, heard.radio.count);
    client.player.remarks.kill_credit = true;
    try std.testing.expect(notice.present(client));
    try std.testing.expect(notice.present(client));
    try std.testing.expectEqual(2, heard.radio.count);
    try heard.expectLine(0, heard.enemy, &last_words);
    try heard.expectLine(1, pilot_base + volunteers_moose, &fighter_kill_lines);
    try std.testing.expectEqual(20 + last_words_expiry, heard.queued(0).expiry.?);
    try std.testing.expectEqual(20 + kill_expiry, heard.queued(1).expiry.?);

    heard.radio.reset(client.sounds);
    mission.clock.frame_start = 20 + last_words_expiry + 1;
    try std.testing.expect(notice.present(client));
    try std.testing.expectEqual(1, heard.radio.count);
    try heard.expectLine(0, pilot_base + volunteers_moose, &fighter_kill_lines);

    // Reusing the same ship for a new admission cannot credit a shot fired before reconnecting.
    try std.testing.expect(create.Objects.leaveParticipant(host, second_pilot));
    const rejoined = all.joinParticipant(second).?;
    _ = all.bindParticipant(rejoined, second_binding.ship).?;
    try std.testing.expect(!notice.present(client));
    collision.armorDamageFrom(host, other, .fore, 1, old_shot, .collision);
    try std.testing.expectEqual(second, mission.slot(other).attacker(all).?);
    aiexplode.killCredit(host, other);
    try std.testing.expectEqual(2, recorded.count);
    try std.testing.expectEqual(0, all.playerState(second).?.kill_remark_next);
    try std.testing.expectEqual(0, all.playerState(second).?.membership.joined.kills.count);
}

test "hosted combat taunts follow each pilot's cooldown and radio" {
    var heard: testing.Heard = undefined;
    try heard.init();
    defer heard.deinit();
    const mission = &heard.mission;
    var host = mission.world();
    host.damage_rules = .cooperative;
    const all = host.objects;
    const first = all.player;
    const second = heard.wingman;
    all.players = 2;
    const first_pilot = all.joinParticipant(first).?;
    const second_pilot = all.joinParticipant(second).?;
    const first_binding = all.bindParticipant(first_pilot, .of(all, first)).?;
    const second_binding = all.bindParticipant(second_pilot, .of(all, second)).?;
    const enemy = heard.enemy;

    const Notice = collision.HitFeedback.Addressed;
    const Recorded = struct {
        lines: [2]Notice = undefined,
        count: usize = 0,

        fn enqueue(context: *anyopaque, notice: Notice) void {
            if (notice.effect != .radio_line) return;
            const recorded: *@This() = @ptrCast(@alignCast(context));
            recorded.lines[recorded.count] = notice;
            recorded.count += 1;
        }
    };
    var recorded: Recorded = .{};
    host.hit_feedback = .{ .context = &recorded, .enqueue = Recorded.enqueue };
    const before = mission.random.fingerprint();
    mission.clock.frame_start = 10;
    collision.armorDamage(host, first, .fore, 1, enemy, .bullet);
    collision.armorDamage(host, second, .fore, 1, enemy, .missile);
    try std.testing.expectEqual(2, recorded.count);
    try std.testing.expectEqual(first_binding, recorded.lines[0].recipient);
    try std.testing.expectEqual(second_binding, recorded.lines[1].recipient);
    try std.testing.expectEqual(10, recorded.lines[1].tick);
    try std.testing.expectEqual(before, mission.random.fingerprint());

    const first_state = all.playerState(first).?;
    const second_state = all.playerState(second).?;
    mission.clock.frame_start = 10 + taunt_wait;
    collision.armorDamage(host, first, .fore, 1, enemy, .bullet);
    try std.testing.expectEqual(2, recorded.count);
    try std.testing.expectEqual(10 + taunt_wait, first_state.taunt_next);

    mission.clock.frame_start += 1;
    host.player.remarks.taunts_disabled = true;
    collision.armorDamage(host, first, .fore, 1, enemy, .bullet);
    host.player.remarks.taunts_disabled = false;
    host.player.remarks.generic_comms_disabled = true;
    collision.armorDamage(host, second, .fore, 1, enemy, .bullet);
    host.player.remarks.generic_comms_disabled = false;
    try std.testing.expectEqual(2, recorded.count);
    try std.testing.expectEqual(mission.clock.frame_start + taunt_wait, first_state.taunt_next);
    try std.testing.expectEqual(first_state.taunt_next, second_state.taunt_next);

    host.damage_rules = .{ .arena = null };
    mission.clock.frame_start += taunt_wait + 1;
    collision.armorDamage(host, first, .fore, 1, enemy, .bullet);
    try std.testing.expectEqual(2, recorded.count);

    const client = heard.world();
    try std.testing.expect(!recorded.lines[1].present(client));
    try std.testing.expect(recorded.lines[0].present(client));
    try std.testing.expect(recorded.lines[0].present(client));
    try std.testing.expectEqual(1, heard.radio.count);
    try heard.expectLine(0, enemy, &taunts);

    // A delayed line keeps the original speaker and its recorded voice when that slot is reused.
    const old_speaker = recorded.lines[1].effect.radio_line.speaker;
    create.resetSlot(mission.orders(), enemy);
    _ = try create.createObject(all, &mission.tables, create.testing.no_models, enemy, .of(.sabre), 0, @splat(0), &mission.random);
    all.player = second;
    heard.radio.reset(client.sounds);
    try std.testing.expect(recorded.lines[1].present(client));
    try heard.expectLine(0, enemy, &taunts);
    try std.testing.expectEqual(old_speaker, heard.queued(0).speaker);
    try std.testing.expectEqual(null, heard.queued(0).speaker.shipIn(all));

    create.resetSlot(mission.orders(), second);
    _ = try create.createObject(all, &mission.tables, create.testing.no_models, second, .of(.predator), 0, @splat(0), &mission.random);
    _ = all.bindParticipant(second_pilot, .of(all, second)).?;
    try std.testing.expect(!recorded.lines[1].present(client));
    try std.testing.expectEqual(0, second_state.taunt_next);
}

test "the jump reminder calls the pilot to jump, then jumps" {
    const gpa = std.testing.allocator;
    var heard: testing.Heard = undefined;
    try heard.init();
    defer heard.deinit();
    var fixture: vm.machine.testing.Fixture = undefined;
    try fixture.init(gpa, &.{}, .{});
    defer fixture.deinit();
    var queue: events.Events = .init(gpa, &fixture.machine);
    defer queue.deinit();
    var world = heard.world();
    world.events = &queue;
    world.variables = &fixture.machine.variables;
    const clock = &heard.mission.clock;
    const radio = &heard.radio;
    const moose_line = pilot_base + volunteers_moose;
    const remarks = &heard.mission.player.remarks;

    // A jump ready, Moose says so, and calls the pilot to jump four times, a while apart.
    fixture.machine.variables.ready.jump = .newly;
    remarksFrame(world);
    try heard.expectLine(0, moose_line, &jump_lines);
    for (jump_call_lines, 0..) |lines, call| {
        radio.reset(&heard.speaker.asked);
        clock.game_ticks = @intCast(jump_wait * (call + 1) - 1);
        remarksFrame(world);
        try std.testing.expectEqual(0, radio.count);
        clock.game_ticks += 1;
        remarksFrame(world);
        try heard.expectLine(0, moose_line, &lines);
    }
    // A moment after the last, the player's ship jumps, which ends the reminder.
    clock.game_ticks += jump_last_wait - 1;
    remarksFrame(world);
    try std.testing.expectEqual(.newly, fixture.machine.variables.ready.jump);
    clock.game_ticks += 1;
    remarksFrame(world);
    try std.testing.expectEqual(.no, fixture.machine.variables.ready.jump);
    try std.testing.expect(!remarks.jump_reminded);

    // A warp's words are a warp's; and in training, the flight instructor's, and no call follows.
    radio.reset(&heard.speaker.asked);
    fixture.machine.variables.ready.warp = .newly;
    remarksFrame(world);
    try heard.expectLine(0, moose_line, &warp_lines);
    radio.reset(&heard.speaker.asked);
    remarks.jump_reminded = false;
    heard.mission.objects.mission_number = create.training_missions[0];
    remarksFrame(world);
    try std.testing.expectEqualStrings(training_jump_line, heard.queued(0).speech.slice());
    clock.game_ticks += 10 * jump_wait;
    remarksFrame(world);
    try std.testing.expectEqual(1, radio.count);
}

test "a kill, a loss, an ejection, a taunt and a launch have their words" {
    var heard: testing.Heard = undefined;
    try heard.init();
    defer heard.deinit();
    const world = heard.world();
    const clock = &heard.mission.clock;
    const radio = &heard.radio;
    const asked = &heard.speaker.asked;
    const moose_line = pilot_base + volunteers_moose;
    const remarks = &heard.mission.player.remarks;
    const enemy = heard.enemy;
    const wingman = heard.wingman;

    // A fighter's kill: its pilot's last words, in its voice, and Moose's; then none for a while.
    clock.game_ticks = 1000;
    killRemark(world, enemy);
    try std.testing.expectEqual(2, radio.count);
    try heard.expectLine(0, enemy, &last_words);
    try std.testing.expect(std.mem.startsWith(u8, heard.queued(0).speech.slice(), "rusdth_00"));
    try std.testing.expectEqual(hudmovie.Flags.once, heard.queued(0).flags);
    try heard.expectLine(1, moose_line, &fighter_kill_lines);
    radio.reset(asked);
    clock.game_ticks += kill_wait;
    killRemark(world, enemy);
    try std.testing.expectEqual(0, radio.count);
    // A torpedo's has Moose's words alone; a pilot's pod has Moose's at any time.
    heard.mission.tables.combat[@backingInt(gameobj.GameType.predator)].class = .torpedo;
    clock.game_ticks += 1;
    killRemark(world, enemy);
    try heard.expectLine(0, moose_line, &torpedo_kill_lines);
    radio.reset(asked);
    heard.mission.slot(enemy).object.flags.ejected = true;
    killRemark(world, enemy);
    try heard.expectLine(0, moose_line, &pod_kill_lines);
    heard.mission.slot(enemy).object.flags.ejected = false;

    // A wingman lost: its pilot's last words, and Moose's.
    radio.reset(asked);
    shipLost(world, wingman);
    try std.testing.expectEqualStrings("bandth_001.ut", heard.queued(0).speech.slice());
    try heard.expectLine(1, moose_line, &lost_lines);

    // A wingman's pilot ejecting says so, and a while later the wingman in the wing's last place
    // says the rescue's words; there being none, nothing is said.
    radio.reset(asked);
    clock.frame_start = 100;
    wingmanEjected(world, wingman);
    try std.testing.expectEqualStrings("banejt_001.ut", heard.queued(0).speech.slice());
    radio.reset(asked);
    clock.frame_start = 100 + rescue_wait;
    remarksFrame(world);
    try std.testing.expectEqual(wingman, remarks.ejected.?);
    heard.mission.objects.wing[rescuer_place] = wingman;
    clock.frame_start += 1;
    remarksFrame(world);
    try std.testing.expectEqual(null, remarks.ejected);
    try heard.expectLine(0, pilot_base + testing.Heard.bandit, &rescue_lines);
    try std.testing.expect(std.mem.startsWith(u8, heard.queued(0).speech.slice(), "banres_00"));
    radio.reset(asked);
    wingmanEjected(world, wingman);
    heard.mission.objects.wing[rescuer_place] = null;
    radio.reset(asked);
    clock.frame_start += rescue_wait + 1;
    remarksFrame(world);
    try std.testing.expectEqual(null, remarks.ejected);
    try std.testing.expectEqual(0, radio.count);

    // An enemy's hit taunts the pilot, at most once a while, and never once the script has the
    // taunts unsaid.
    enemyTaunt(world, enemy, .local);
    try heard.expectLine(0, enemy, &taunts);
    try std.testing.expect(std.mem.startsWith(u8, heard.queued(0).speech.slice(), "rustnt_0"));
    radio.reset(asked);
    clock.frame_start += taunt_wait;
    enemyTaunt(world, enemy, .local);
    try std.testing.expectEqual(0, radio.count);
    remarks.taunts_disabled = true;
    clock.frame_start += 1;
    enemyTaunt(world, enemy, .local);
    try std.testing.expectEqual(0, radio.count);
    try std.testing.expectEqual(clock.frame_start + taunt_wait, world.objects.localPlayerState().taunt_next);

    // A launch from the Reliant has its bridge officer's words; from anything else, none.
    const reliant = try heard.mission.add(.of(.reliant), .{ 0, 0, 5000 });
    launchLine(world, reliant);
    try heard.expectLine(0, reliant_bridge, &reliant_launch_lines);
    radio.reset(asked);
    launchLine(world, enemy);
    try std.testing.expectEqual(0, radio.count);

    // The script's switch leaves them all unsaid.
    remarks.generic_comms_disabled = true;
    launchLine(world, reliant);
    shipLost(world, wingman);
    wingmanEjected(world, wingman);
    clock.game_ticks += kill_wait + 1;
    killRemark(world, enemy);
    try std.testing.expectEqual(0, radio.count);
}

test "a joined pilot's ship lost or ejected has no wingman's words" {
    var heard: testing.Heard = undefined;
    try heard.init();
    defer heard.deinit();
    const world = heard.world();
    const all = heard.mission.objects;
    const wingman = heard.wingman;
    all.players = wingman + 1;
    _ = all.bindParticipant(all.joinParticipant(wingman).?, .of(all, wingman)).?;
    shipLost(world, wingman);
    wingmanEjected(world, wingman);
    try std.testing.expectEqual(0, heard.radio.count);
    try std.testing.expectEqual(null, heard.mission.player.remarks.ejected);
}

test "the display gets the mods' text of the line playing, with its speaker's name" {
    const gpa = std.testing.allocator;
    var archives: testing.Archives = undefined;
    try archives.init(gpa, std.testing.io, &.{ "PLCK_001", "PLCK_002" }, &.{.{ .name = "static.fm8", .frames = 2, .colour = 0x40 }});
    defer archives.deinit();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const ship = try mission.add(.of(.predator), @splat(0));
    var radio = archives.radio(gpa, std.testing.io);
    defer radio.deinit();
    var windows: Windows = .{};
    const ctx: Context = .{ .all = mission.objects, .windows = &windows, .sounds = null, .frame_start = 100 };

    defer text_files.subtitles = .none;
    var lines: std.StringHashMapUnmanaged([]const u8) = .empty;
    defer lines.deinit(gpa);
    try lines.put(gpa, "plck_001", "Now. | Break right.");
    text_files.subtitles = .{ .lines = lines };

    // Nothing is shown before the line starts with its film, nor once it is over.
    radio.say(ctx, .{ .film = hudmovie.static_film, .speech = "plck_001.ut", .name = 42, .object = ship }, .now);
    try std.testing.expectEqual(null, radio.subtitle(100));
    radio.waitForWindow(ctx, speech_delay);
    const until = radio.until.?;
    const first = radio.subtitle(100).?;
    try std.testing.expectEqualStrings("Now.", first.text);
    try std.testing.expectEqual(42, first.name);
    try std.testing.expectEqualStrings("Break right.", radio.subtitle(until - 1).?.text);
    try std.testing.expectEqual(null, radio.subtitle(until));

    // A line no mod gives a text for shows nothing, and neither does one stopped.
    radio.say(ctx, .{ .film = hudmovie.static_film, .speech = "plck_002.ut", .name = 42, .object = ship }, .now);
    try std.testing.expectEqual(null, radio.subtitle(100));
    // `PlaySpeech`'s line has no window, so it names no one.
    radio.playSpeech(ctx, "PLCK_001.ut");
    try std.testing.expectEqual(null, radio.subtitle(100).?.name);
    radio.stopSpeech(null);
    try std.testing.expectEqual(null, radio.subtitle(100));
}

test "active and queued radio lines keep their speaker when its slot is reused" {
    const gpa = std.testing.allocator;
    var archives: testing.Archives = undefined;
    try archives.init(gpa, std.testing.io, &.{"PLCK_001"}, &.{.{ .name = "static.fm8", .frames = 2, .colour = 0x40 }});
    defer archives.deinit();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const ship = try mission.add(.of(.predator), @splat(0));
    mission.slot(ship).object.side = .hostile;
    var radio = archives.radio(gpa, std.testing.io);
    defer radio.deinit();
    var windows: Windows = .{};
    var ctx: Context = .{ .all = mission.objects, .windows = &windows, .sounds = null, .frame_start = 100 };
    const line: Line = .{ .film = hudmovie.static_film, .speech = "plck_001.ut", .name = 42, .object = ship };
    radio.say(ctx, line, .now);
    radio.waitForWindow(ctx, speech_delay);
    try std.testing.expectEqual(ship, radio.speakingShip(&windows, mission.objects).?);
    const until = radio.until.?;
    radio.say(ctx, line, .queued);
    radio.reports[0] = .{ .speaker = .of(mission.objects, ship), .due = 100, .film = .of(hudmovie.static_film), .speech = .of("plck_001.ut") };
    create.resetSlot(mission.orders(), ship);
    _ = try create.createObject(mission.objects, &mission.tables, create.testing.no_models, ship, .of(.predator), 0, @splat(0), &mission.random);
    try std.testing.expectEqual(null, radio.speakingShip(&windows, mission.objects));
    try std.testing.expectEqual(until, radio.until);
    try std.testing.expectEqual(.hostile, radio.side);
    try std.testing.expectEqual(42, radio.name.?);
    try std.testing.expect(radio.speaking(100));
    radio.stepReports(ctx, 101);
    try std.testing.expectEqual(null, radio.reports[0]);
    try std.testing.expectEqual(1, radio.count);
    ctx.frame_start = until;
    radio.closeOver(ctx);
    radio.frame(ctx);
    radio.waitForWindow(ctx, speech_delay);
    try std.testing.expectEqual(0, radio.count);
    try std.testing.expectEqual(.hostile, radio.side);
    try std.testing.expectEqual(42, radio.name.?);
    try std.testing.expectEqual(null, radio.speakingShip(&windows, mission.objects));
    try std.testing.expectEqual(until + 20, radio.until);
}
