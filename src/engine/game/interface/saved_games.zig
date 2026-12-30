//! The front end's saved games, its screen 13 (`saved_games`, `0x00431730`), drawn by
//! `saved_games_draw` (`0x00432480`), the render hook it puts in `sr + 0x88`: the pilot's saved
//! games, to load one, or to save the game as one (`saved_games_saving`, `0x0051D5F4`). The pilot
//! roster's LOAD GAME opens it to load; the in-game options' SAVE and LOAD open it over the rooms
//! and the briefing's loadout. It lists the saves `saved_games_scan` (`0x004315C0`) finds, with the
//! selected one's details, and shows the background the screen that opened it set.
//!
//! **Improvement:** the day's and the month's names in the date are English, where the game takes
//! the system's language's (`GetDateFormatA`).
//!

const std = @import("std");

const input = @import("../../input.zig");
const gameflow = @import("../gameflow.zig");
const save = gameflow.save;
const hud = @import("../hud.zig");
const language = @import("../language.zig");
const winmain = @import("../winmain.zig");
const canvas_module = @import("canvas.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const skin = @import("skin.zig");
const ui = @import("../../ui.zig");
const Area = ui.layout.Area;
const Sheet = ui.sheet.Sheet;
const Label = ui.sheet.Label;
const dialog = @import("dialog.zig");
const main_menu = @import("main_menu.zig");
const pilot_roster = @import("pilot_roster.zig");

const log = std.log.scoped(.interface);

/// Its shapes (`interface_shapes`), read as it starts (`0x00431980`).
pub const shapes_name = "interface\\frntend2.spr";

/// Whether it saves the game or loads one.
pub const Mode = enum { load, save };

/// What opened it, which the movies it plays as it is left go by (`in_game_options_open`,
/// `0x005202A4`): the pilot roster, or the in-game options.
pub const From = enum {
    roster,
    in_game_options,
    coop_lobby,
    coop_debrief,

    pub fn cooperative(from: From) bool {
        return from == .coop_lobby or from == .coop_debrief;
    }

    /// The multiplayer debrief sets saved_games_no_exit (0x00429C6C).
    fn shows(from: From, button: Button) bool {
        return from != .coop_debrief or (button != .main_menu and button != .quit);
    }
};

/// The movie its opener plays before it, and the background that then shows behind it: the pilot
/// roster's (`0x00430A57`) and the in-game options'.
pub fn opening(from: From) struct { movie: ?[]const u8, background: []const u8 } {
    return switch (from) {
        .roster => .{ .movie = "interface\\sinfade.bik", .background = "interface\\sinfade.tga" },
        .in_game_options => .{ .movie = "interface\\igofade.bik", .background = "interface\\igoptfad.tga" },
        .coop_lobby => .{ .movie = null, .background = "interface\\mulfade.tga" },
        .coop_debrief => .{ .movie = null, .background = "interface\\igoptfad.tga" },
    };
}

/// How it ends.
pub const End = enum {
    /// BACK, or Escape: the pilot roster or the in-game options again (`interface_screen` 12).
    back,
    /// MAIN MENU: the main menu (`interface_screen` 0).
    main_menu,
    /// QUIT, answered YES (`game_exit`).
    quit,
    /// A saved game loaded, or the game saved.
    done,
};

/// The movie played as it is left by `end` (`0x00432406`, `0x0043235B`), where one plays: back,
/// loading, `sinfade2.bik` to the roster, `igofade2.bik` to the in-game options; saving,
/// `igofade2.bik` to the in-game options. To the main menu, loading only, `sifad2mm.bik` from the
/// roster, `igof2mm.bik` from the in-game options. None after a load or a save.
pub fn leavingMovie(mode: Mode, from: From, end: End) ?[]const u8 {
    if (from.cooperative()) return null;
    return switch (end) {
        .back => switch (from) {
            .in_game_options => "interface\\igofade2.bik",
            .roster => if (mode == .load) "interface\\sinfade2.bik" else null,
            .coop_lobby, .coop_debrief => unreachable,
        },
        .main_menu => if (mode == .save) null else switch (from) {
            .in_game_options => "interface\\igof2mm.bik",
            .roster => "interface\\sifad2mm.bik",
            .coop_lobby, .coop_debrief => unreachable,
        },
        .quit, .done => null,
    };
}

/// The rows the list shows at once, 17 apart down from the first (`0x0043175B` on), and where each
/// row's name, pilot and mission stand, and its bar where it is selected.
const rows = 10;
const first_row: Area = .{ .x = 49, .y = 126, .width = 400, .height = 17 };
const row_spacing = 17;
const pilot_x = 320;
const mission_x = 570;
const stock_bar_left = 49;
const stock_bar_right = 572;
const bar_top = 2;
const bar_bottom = 19;

/// Where the pointer finds the list's row `row`.
fn rowArea(row: usize) Area {
    var area = first_row;
    area.y += @intCast(row * row_spacing);
    return area;
}

/// The list's row under `at`.
fn rowUnder(at: [2]i32) ?usize {
    for (0..rows) |row| if (rowArea(row).holds(at)) return row;
    return null;
}

/// The buttons along its foot: BACK, LOAD GAME or NEW SAVE GAME, MAIN MENU and QUIT, each drawn
/// at its corner, lit under the pointer, when its label turns white.
pub const Button = enum { back, act, main_menu, quit };

const button_shapes: ui.skin.Lit = .{ .off = 26, .lit = 27 };

fn footButton(at: [2]i32, label: Label) ui.sheet.Item {
    return .button(button_shapes, .{ .x = at[0], .y = at[1], .width = 25, .height = 16 }, at, label.lighting(.bright));
}

/// The buttons as `mode` labels them.
pub fn buttons(mode: Mode) Sheet(Button) {
    return .init(.{
        .back = footButton(.{ 292, 421 }, .string(0xF7, .{ 288, 420 }, .right)),
        .act = footButton(.{ 324, 421 }, .string(if (mode == .load) 0xBA else 0x177, .{ 353, 420 }, .left)),
        .main_menu = footButton(.{ 292, 441 }, .string(0xBB, .{ 288, 440 }, .right)),
        .quit = footButton(.{ 324, 441 }, .string(0xBC, .{ 353, 440 }, .left)),
    });
}

/// The list's arrows: one shape for both, lit up or down under the pointer.
pub const Arrow = canvas_module.Arrow;

const arrows_box: ui.sheet.Shape = .{ .index = 28, .at = .{ 579, 250 } };
pub const arrows: Sheet(Arrow) = .init(.{
    .up = .{ .area = .{ .x = 579, .y = 250, .width = 26, .height = 16 }, .lit = .{ .over = .{ .index = 29, .at = .{ 579, 250 } } } },
    .down = .{ .area = .{ .x = 579, .y = 268, .width = 26, .height = 16 }, .lit = .{ .over = .{ .index = 25, .at = .{ 579, 268 } } } },
});

/// The name's line while it is typed, saving: its frame, the name, the cursor after it, which turns
/// on and off every `blink_ticks` game ticks, and OK, which saves under it, lit under the pointer,
/// with its label.
const name_box: Area = .{ .x = 45, .y = 380, .width = 358, .height = 20 };
const name_at: [2]i32 = .{ 49, 378 };
pub const cursor = "_";
pub const blink_ticks = 25;
pub const ok: ui.sheet.Item = .{
    .area = .{ .x = 562, .y = 384, .width = 32, .height = 20 },
    .shape = .{ .index = 22, .at = .{ 566, 382 } },
    .lit = .{ .instead = .{ .index = 23, .at = .{ 566, 382 } } },
    .label = .string(0x54D, .{ 562, 384 }, .right),
};

/// The title: LOAD GAME FOR or SAVE GAME FOR, then the call sign in capitals (`0x004E8750`).
const title_at: [2]i32 = .{ 320, 86 };
const load_title = 0x55F;
const save_title = 0x560;

/// The frames of the list and of the details.
const list_frame: Area = .{ .x = 45, .y = 126, .width = 530, .height = 175 };
const details_box: Area = .{ .x = 45, .y = 321, .width = 550, .height = 38 };

/// The labels always written, in the small font: the columns' heads, GAME INFORMATION and the
/// details'.
const labels = [_]Label{
    .string(0xE3, .{ 45, 107 }, .left),
    .string(0xE4, .{ 320, 107 }, .centre),
    .string(0xE5, .{ 575, 107 }, .right),
    .string(0xE6, .{ 49, 302 }, .left),
    .string(0xE7, .{ 49, 322 }, .left),
    .string(0xE8, .{ 49, 339 }, .left),
    .string(0xE9, .{ 290, 322 }, .left),
    .string(0xEB, .{ 290, 339 }, .left),
};

/// Where the selected save's details stand: its pilot, rank and level, and the date its file was
/// last written.
const pilot_at: [2]i32 = .{ 113, 322 };
const rank_at: [2]i32 = .{ 113, 339 };
const tier_at: [2]i32 = .{ 350, 322 };
const time_at: [2]i32 = .{ 350, 339 };

/// The name NEW SAVE GAME saves the game under, for the player to rename: Empty Save Game.
const new_save_name = 0x179;

/// QUIT's question: Do you really want to Quit?
const quit_question = main_menu.quit_question;

/// A saved game as the list shows it (`saved_games_names`, `saved_games_pilots` and
/// `saved_games_missions`): its name, its pilot's call sign, and the mission it is at.
pub const Listed = struct {
    name: save.Name = .{},
    pilot: pilot_roster.CallSign = .{},
    mission: u16 = 0,
};

/// A moment on the local calendar and clock.
pub const Date = struct {
    year: i32,
    /// 1 to 12.
    month: u8,
    /// 1 to 31.
    day: u8,
    hour: u8,
    minute: u8,
    /// 0 to 6, from Sunday.
    day_of_week: u8,
};

/// The date shown (`saved_games_time`, `0x0051DAD0`): the hour and minute, two spaces, then the day
/// as `ddd',' MMM dd yyyy` has it (`0x004E872C`, `0x004E873C`).
pub const Time = struct {
    bytes: [32]u8 = undefined,
    len: usize = 0,

    pub fn of(date: Date) Time {
        const days = [7][]const u8{ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" };
        const months = [12][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
        var time: Time = .{};
        const written = std.mem.print(&time.bytes, "{d:0>2}:{d:0>2}  {s}, {s} {d:0>2} {d}", .{
            date.hour,
            date.minute,
            days[@min(date.day_of_week, days.len - 1)],
            months[std.math.clamp(date.month, 1, months.len) - 1],
            date.day,
            date.year,
        }) catch &time.bytes;
        time.len = written.len;
        return time;
    }

    pub fn slice(time: *const Time) []const u8 {
        return time.bytes[0..time.len];
    }
};

/// The name typed (`saved_games_name`, `0x0051DA5C`, 20 bytes): 18 characters at most, as
/// `text_entry_step` keeps a line with no font (`0x004813BA`).
pub const TypedName = pilot_roster.Text(typed_room);
const typed_room = 18;

/// NEW SAVE GAME, once pressed: the save it made, whose file leaving without saving removes, or
/// none where the save failed.
const NewSave = union(enum) { failed, made: u8 };

/// The saved games the screen lists, the game it saves and loads, the game's strings, which
/// Empty Save Game is, and the local date and time of a moment, in nanoseconds from 1970 in UTC,
/// which the date shown is made of, where one can be told.
pub const Saves = struct {
    gpa: std.mem.Allocator,
    folder: save.Folder,
    game: save.Game,
    strings: *const language.Language,
    local_time: ?*const fn (i96) ?Date = null,

    /// The pilot's call sign, which names the saved games.
    fn callSign(saves: Saves) []const u8 {
        return saves.game.pilot.call_sign.slice();
    }
};

/// What a pass of the screen reads, and what it saves and loads with.
pub const Context = struct {
    focus: ?input.navigation.Focus = null,
    pointer: Pointer,
    keyboard: *input.Keyboard,
    typed: *winmain.Typed,
    /// The game's ticks, which the cursor blinks by (`game_ticks`).
    ticks: u32,
    saves: Saves,
};

/// The screen's state, which the game keeps in globals and on `saved_games`' stack.
pub const SavedGames = struct {
    mode: Mode = .load,
    from: From = .roster,
    /// The saves `saved_games_scan` found.
    list: [save.slots]Listed = @splat(.{}),
    /// How many there are (`saved_games_count`, `0x00520248`), and the save the list's first row
    /// shows (`saved_games_first`, `0x0051DA1C`).
    scrolled: canvas_module.Scrolled(u8) = .{ .shown = rows },
    /// The save selected (`saved_games_selected`, `0x0051D9F8`).
    selected: ?u8 = null,
    focused: ?usize = null,
    /// The selected save's rank and level (`saved_games_rank`, `0x0051DA10`; `saved_games_tier`,
    /// `0x00520258`), and the date its file was last written (`saved_games_time_text`), where it
    /// has been read.
    rank: gameflow.Rank = 0,
    tier: u2 = 0,
    time: ?Time = null,
    /// The name typed while saving: whether it is typed (`roster_typing`, `0x0052019C`), whether
    /// its cursor shows (`roster_cursor_shown`, `0x0052016C`) and the tick the cursor next turns at
    /// (`roster_cursor_blink`, `0x00520164`).
    name: TypedName = .{},
    typing: bool = false,
    cursor_shown: bool = true,
    blink_at: u32 = 0,
    /// What is under the pointer: a row or a button (`roster_item`), an arrow
    /// (`saved_games_arrow`, `0x0051DB38`), and OK while the name is typed (`saved_games_ok_under`,
    /// `0x005202C4`).
    under: ?Under = null,
    arrow: ?Arrow = null,
    ok_under: bool = false,
    /// Whether the pointer's button, down, has been seen, so that a press acts once; and the
    /// pointer as the last pass left it, which OK goes by (`0x00431BFC`).
    held: bool = false,
    last: Pointer = .{},
    /// NEW SAVE GAME, once pressed on this visit.
    new_save: ?NewSave = null,
    /// A load, once LOAD GAME has made it, waiting for the pointer's button to come up
    /// (`0x0043232E`).
    loaded: bool = false,
    /// QUIT's question, and the box saying a save failed, while either is up.
    confirm: ?dialog.Confirm = null,
    save_error: ?dialog.SaveError = null,

    /// Under the pointer: a row of the list, by its place from the first shown, or a button.
    pub const Under = union(enum) { row: u8, button: Button };

    /// Entering the screen, as `saved_games` does before its loop (`0x0043195C` to `0x00431B45`):
    /// loading, the autosave selected where there is one, with its details and date; the list from
    /// its first row, the name empty and not typed, and the saves found.
    pub fn enter(screen: *SavedGames, mode: Mode, from: From, context: Context) void {
        screen.* = .{ .mode = mode, .from = from };
        if (mode == .load) {
            screen.selected = save.autosave_slot;
            if (!screen.readDetails(context.saves, save.autosave_slot)) screen.selected = null else screen.readTime(context.saves, save.autosave_slot);
        }
        context.typed.clear();
        screen.scan(context.saves);
    }

    /// `saved_games_scan` (`0x004315C0`): the call sign's saves from slot 0 on, up to the first
    /// file missing, each one's name, pilot and mission.
    ///
    /// **Fix:** a file with no `SAVE` form is listed with no name, pilot or mission, where the
    /// game shows whatever its buffers held.
    fn scan(screen: *SavedGames, saves: Saves) void {
        screen.scrolled.count = 0;
        for (&screen.list, 0..) |*listed, slot| {
            const bytes = saves.folder.file(saves.gpa, saves.callSign(), @intCast(slot)) orelse break;
            defer saves.gpa.free(bytes);
            var found = save.empty();
            _ = save.read(bytes, &found);
            listed.* = .{ .name = found.name, .mission = found.miss.missionNumber() };
            listed.pilot.set(std.mem.sliceTo(&found.miss.call_sign, 0));
            screen.scrolled.count += 1;
        }
    }

    /// The rank and level of save `slot`, read from its `MISS` (`0x0043199C`, `0x00431D9A` on),
    /// the nearest the game names (`save.Miss.pilotRank`); false where its file can't be read.
    fn readDetails(screen: *SavedGames, saves: Saves, slot: u8) bool {
        var found = save.empty();
        if (!saves.folder.load(saves.gpa, saves.callSign(), slot, &found)) return false;
        screen.rank = found.miss.pilotRank();
        screen.tier = found.miss.campaignTier();
        return true;
    }

    /// The date save `slot`'s file was last written, in local time (`0x00431A68` to `0x00431B0E`,
    /// `0x00431E5F` to `0x00431F1A`).
    fn readTime(screen: *SavedGames, saves: Saves, slot: u8) void {
        const local_time = saves.local_time orelse return;
        const written = saves.folder.modified(saves.callSign(), slot) orelse return;
        screen.time = if (local_time(written)) |date| .of(date) else null;
    }

    /// Starts typing the name, from `name`, the cursor shown.
    ///
    /// **Fix:** the game copies a saved game's name in whatever its length (`strcpy`,
    /// `0x00431D46`); OpenReliant keeps what fits.
    fn startTyping(screen: *SavedGames, context: Context, name: []const u8) void {
        screen.name.set(name);
        screen.blink_at = context.ticks + blink_ticks;
        screen.cursor_shown = true;
        screen.typing = true;
        context.typed.clear();
    }

    pub fn presentMenu(screen: *SavedGames, context: Context, p: *input.menu.Panel) ?End {
        if (screen.save_error != null) {
            p.begin("save_error", "Save failed", "The save could not be written");
            if (p.button("ok", "OK", "Return to saves") or p.back) screen.save_error = null;
            return null;
        }
        if (screen.confirm != null) {
            const yes = p.question("save_quit", "Exit game?", "Close OpenReliant") orelse return null;
            screen.confirm = null;
            return if (yes) screen.leave(context.saves, .quit) else null;
        }
        const saving = screen.mode == .save;
        p.begin(if (saving) "save" else "saves", if (saving) "Save Game" else "Saved games", if (screen.scrolled.count == 0) "No saved games found" else "Select a slot");
        if (screen.typing and saving) {
            if (p.field("name", "Save name", screen.name.slice(), "Enter a name for this save", typed_room)) screen.name.set(p.argument.get());
            if (p.button("write", "Save", "Write this slot")) return screen.saveAs(context.saves);
        }
        for (screen.list[0..screen.scrolled.count], 0..) |*entry, i| {
            var buf: [32]u8 = undefined;
            var desc: [96]u8 = undefined;
            const value = std.mem.print(&desc, "{s}  /  {d}", .{ entry.pilot.slice(), gameflow.displayNumber(entry.mission) }) catch "";
            if (p.row(std.mem.print(&buf, "slot{d}", .{i}) catch continue, entry.name.slice(), value, if (screen.selected == @as(u8, @intCast(i))) "Select again to confirm" else "Select this save", if (saving and i == save.autosave_slot) .disabled else .action))
                return screen.choose(context, @intCast(i));
        }
        if (saving and p.button("new", "New save", "Create a new slot")) screen.newSave(context);
        if (!saving and screen.selected != null and p.button("load", "Load", "Load the selected slot")) {
            if (screen.load(context.saves, screen.selected.?)) return .done;
        }
        if (p.button("back", "Back", "Return") or p.back) return screen.leave(context.saves, .back);
        if (screen.from.shows(.main_menu) and p.button("main", "Main Menu", "Return to the main menu")) return screen.leave(context.saves, .main_menu);
        if (screen.from.shows(.quit) and p.button("quit", "Exit Game", "Close OpenReliant")) screen.confirm = .{ .message = .{ .string = quit_question } };
        return null;
    }

    /// A pass of `saved_games`' loop (`0x00431B4A` on). The box saying a save failed and QUIT's
    /// question take the pass while up. Escape leaves; Down and Up scroll the list while held.
    /// While the name is typed, saving, the cursor blinks, and Enter or a click on OK saves the game
    /// under it in the slot selected. A press acts once, on the pass it is first seen, but for the
    /// arrows', which scroll a row each pass. A click on a row selects it, loading, with its details
    /// and date; saving, with its details, but for the autosave's, which can't be saved over. A
    /// second click on the row selected loads it, or starts typing its name. LOAD GAME loads the
    /// row selected; NEW SAVE GAME saves the game in the next slot for the player to name. The name
    /// takes a character typed each pass (`hud.typeInto`), as `saved_games_draw` has it.
    pub fn frame(screen: *SavedGames, context: Context) ?End {
        const pointer = context.pointer;
        const keyboard = context.keyboard;
        const escaped = keyboard.pressed(input.scan.escape, .none, true) or (context.focus != null and context.focus.?.action == .back);
        if (screen.loaded) return if (pointer.down) null else .done;
        if (screen.save_error) |*box| {
            if (box.frame(pointer, escaped or (context.focus != null and context.focus.?.action == .accept))) screen.save_error = null;
            return null;
        }
        if (screen.confirm) |*confirm| {
            const answer = confirm.respond(pointer, escaped, context.focus) orelse return null;
            screen.confirm = null;
            return if (answer) screen.leave(context.saves, .quit) else null;
        }
        if (escaped) return screen.leave(context.saves, .back);
        if (context.focus) |focus| {
            if (screen.typing and screen.mode == .save) {
                hud.typeInto(context.typed, &screen.name.bytes, &screen.name.len, null);
                return if (focus.action == .accept) screen.saveAs(context.saves) else null;
            }
            // Keep preview and activation separate. Moving through this list
            // must never load a game or start overwriting a slot.
            const first: usize = if (screen.mode == .save) save.autosave_slot + 1 else 0;
            const entries = screen.scrolled.count -| first;
            const footer = [_]Button{ .act, .back, .main_menu, .quit };
            const visible = if (screen.from.shows(.main_menu)) footer.len else 2;
            const start: usize = @intFromBool(screen.mode == .load and entries == 0);
            const at = focus.index(screen.focused orelse ((screen.selected orelse 0) -| first), entries + visible - start);
            screen.focused = at;
            if (at < entries) {
                const slot: u8 = @intCast(at + first);
                screen.scrolled.reveal(slot);
                screen.under = .{ .row = @intCast(slot - screen.scrolled.first) };
                if (screen.selected != slot or focus.action == .accept) return screen.choose(context, slot);
                return null;
            }
            const button = footer[at - entries + start];
            screen.under = .{ .button = button };
            if (focus.action != .accept) return null;
            return screen.press(context, button, false);
        }
        screen.focused = null;
        if (keyboard.pressed(@backingInt(input.Key.down), .none, false)) screen.scrolled.scroll(.down);
        if (keyboard.pressed(@backingInt(input.Key.up), .none, false)) screen.scrolled.scroll(.up);
        // **Improvement:** the mouse's wheel scrolls the list too.
        screen.scrolled.wheel(context.pointer.wheel);
        defer if (screen.typing and screen.mode == .save) hud.typeInto(context.typed, &screen.name.bytes, &screen.name.len, null);
        if (screen.mode == .save and screen.typing) {
            if (context.ticks > screen.blink_at) {
                screen.blink_at = context.ticks + blink_ticks;
                screen.cursor_shown = !screen.cursor_shown;
            }
            screen.ok_under = ok.area.?.holds(screen.last.at);
            if (keyboard.pressed(@backingInt(input.Key.enter), .none, true) or (screen.ok_under and screen.last.down)) {
                return screen.saveAs(context.saves);
            }
        }

        var down = pointer.down;
        if (!pointer.down) {
            screen.held = false;
        } else if (screen.held) {
            down = false;
        } else screen.held = true;
        screen.last = .{ .at = pointer.at, .down = down };

        screen.arrow = arrows.itemAt(.full, pointer.at);
        if (screen.arrow) |arrow| if (down) {
            screen.held = false;
            // `saved_games_scroll_down` (`0x00431580`) and `saved_games_scroll_up` (`0x004315A0`).
            screen.scrolled.scroll(arrow);
        };
        screen.under = if (rowUnder(pointer.at)) |row|
            .{ .row = @intCast(row) }
        else if (buttons(screen.mode).itemAt(screen.shownButtons(), pointer.at)) |pointed|
            .{ .button = pointed }
        else
            null;
        const under = screen.under orelse return null;
        if (!down) return null;
        switch (under) {
            .row => |row| {
                if (row >= @min(screen.scrolled.count, rows)) return null;
                return screen.choose(context, screen.scrolled.first + row);
            },
            .button => |button| return screen.press(context, button, pointer.down),
        }
    }

    fn press(screen: *SavedGames, context: Context, button: Button, held: bool) ?End {
        switch (button) {
            .back => return screen.leave(context.saves, .back),
            .act => switch (screen.mode) {
                .load => if (screen.selected) |slot| {
                    if (!screen.load(context.saves, slot)) return null;
                    screen.loaded = true;
                    return if (held) null else .done;
                },
                .save => screen.newSave(context),
            },
            .main_menu => return screen.leave(context.saves, .main_menu),
            .quit => screen.confirm = .{ .message = .{ .string = quit_question } },
        }
        return null;
    }

    /// A click on the row of save `slot` (`0x00431D32` on).
    fn choose(screen: *SavedGames, context: Context, slot: u8) ?End {
        if (screen.selected == slot) switch (screen.mode) {
            .load => return if (screen.load(context.saves, slot)) .done else null,
            .save => if (slot != save.autosave_slot) screen.startTyping(context, screen.list[slot].name.slice()),
        };
        switch (screen.mode) {
            .load => {
                screen.selected = slot;
                _ = screen.readDetails(context.saves, slot);
                screen.readTime(context.saves, slot);
            },
            .save => if (slot != save.autosave_slot) {
                screen.selected = slot;
                _ = screen.readDetails(context.saves, slot);
            },
        }
        return null;
    }

    /// `game_load` of save `slot` into the game; false where its file can't be read.
    fn load(screen: *SavedGames, saves: Saves, slot: u8) bool {
        var loaded = save.empty();
        if (!saves.folder.load(saves.gpa, saves.callSign(), slot, &loaded)) {
            log.warn("saved game {d} can't be loaded", .{slot});
            return false;
        }
        if (screen.from == .coop_lobby and !gameflow.campaignOrder().has(loaded.miss.missionNumber())) {
            screen.save_error = .{ .words = "This save has no playable co-op mission." };
            return false;
        }
        saves.game.apply(&loaded);
        saves.folder.loaded(saves.callSign(), slot);
        return true;
    }

    /// `game_save` of the game under the name typed, in the slot selected (`0x00431C34`): saved,
    /// the saves found again and the screen done; not saved, the box saying so.
    fn saveAs(screen: *SavedGames, saves: Saves) ?End {
        const slot = screen.selected orelse return null;
        const saved = saves.game.capture(screen.name.slice());
        saves.folder.store(saves.gpa, saves.callSign(), slot, &saved) catch |err| {
            log.warn("the game can't be saved: {s}", .{@errorName(err)});
            screen.save_error = .{};
            return null;
        };
        screen.scan(saves);
        return .done;
    }

    /// NEW SAVE GAME (`0x00432011`), once a visit: the game saved in the slot after the last found,
    /// named Empty Save Game, then selected with the game's rank and level and the file's date, the
    /// list scrolled to show it, and loaded back, which clears the game's variables as a load does;
    /// then the name typed from Empty Save Game. Not saved, the box saying so, and NEW SAVE GAME
    /// does nothing more on this visit.
    ///
    /// **Fix:** with every slot taken, NEW SAVE GAME does nothing, where the game saves over the
    /// restart point's file.
    fn newSave(screen: *SavedGames, context: Context) void {
        if (screen.new_save != null or screen.scrolled.count >= save.slots) return;
        const saves = context.saves;
        const slot = screen.scrolled.count;
        const name = saves.strings.string(new_save_name) orelse "";
        const saved = saves.game.capture(name);
        saves.folder.store(saves.gpa, saves.callSign(), slot, &saved) catch |err| {
            log.warn("the game can't be saved: {s}", .{@errorName(err)});
            screen.new_save = .failed;
            screen.save_error = .{};
            return;
        };
        screen.new_save = .{ .made = slot };
        screen.selected = slot;
        screen.scan(saves);
        _ = screen.load(saves, slot);
        screen.tier = saves.game.tier.*;
        screen.rank = saves.game.player.rank;
        screen.readTime(saves, slot);
        if (screen.scrolled.count > rows) screen.scrolled.first = screen.scrolled.count - rows;
        screen.startTyping(context, name);
    }

    /// Leaving the screen by `end`, without a save made: NEW SAVE GAME's save removed
    /// (`0x004322EC`, `0x0043238C`, `0x004323B3`, `0x004323F3`).
    ///
    /// **Fix:** where NEW SAVE GAME failed, nothing is removed; the game removes whatever file its
    /// buffer names.
    fn leave(screen: *SavedGames, saves: Saves, end: End) End {
        if (screen.new_save) |made| switch (made) {
            .made => |slot| saves.folder.remove(saves.callSign(), slot),
            .failed => {},
        };
        return end;
    }

    pub fn cancel(screen: *SavedGames, saves: Saves) void {
        _ = screen.leave(saves, .back);
        screen.new_save = null;
    }

    /// The buttons the screen shows, by where it was opened from.
    fn shownButtons(screen: *const SavedGames) Sheet(Button).Shown {
        var shown: Sheet(Button).Shown = .empty;
        for (std.enums.values(Button)) |each| shown.setPresent(each, screen.from.shows(each));
        return shown;
    }

    /// Whether the name takes what is typed.
    pub fn takesText(screen: *const SavedGames) bool {
        return screen.mode == .save and screen.typing;
    }

    /// `saved_games_draw` (`0x00432480`), over the background its opener left: the frames and the
    /// title; saving, the name's frame and, while it is typed, the name with its cursor and OK;
    /// the labels and the date; the buttons, the one under the pointer lit with its label in white;
    /// the rows shown, the selected one white over a bar; the selected save's details; the arrows;
    /// QUIT's question or the box saying a save failed; and OpenReliant's version. The pointer
    /// goes over it all, after what scripts draw (`canvas.Canvas.drawPointer`).
    /// **Improvement:** share the front end's muted row highlight. `--original` uses the retail bar.
    pub fn draw(screen: SavedGames, canvas: Canvas, art: *hud.Art, dialog_art: *hud.Art, call_sign: []const u8) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const surface = painter.surface();
        const source = canvas.strings.source();
        surface.box(list_frame);
        surface.box(details_box);
        var title_buffer: [96]u8 = undefined;
        const heading = source.words(.{ .string = if (screen.mode == .load) load_title else save_title });
        var capitals: [32]u8 = undefined;
        const upper = std.ascii.upperString(capitals[0..@min(call_sign.len, capitals.len)], call_sign[0..@min(call_sign.len, capitals.len)]);
        const title = std.mem.print(&title_buffer, "{s} {s}", .{ heading, upper }) catch heading;
        try surface.text(.large, title_at, title, .plain, .centre);
        if (screen.mode == .save) {
            surface.box(name_box);
            if (screen.typing) {
                try surface.text(.large, name_at, screen.name.slice(), .bright, .left);
                if (screen.cursor_shown) {
                    try surface.text(.large, .{ name_at[0] + surface.textWidth(.large, screen.name.slice()), name_at[1] }, cursor, .bright, .left);
                }
                try ok.paint(surface, source, screen.ok_under);
            }
        }
        for (labels) |each| try each.paint(surface, source, false);
        if (screen.time) |time| try surface.text(.small, time_at, time.slice(), .plain, .left);
        try buttons(screen.mode).paint(surface, source, screen.shownButtons(), if (screen.under) |under| switch (under) {
            .button => |pointed| pointed,
            .row => null,
        } else null);
        const bar_height = bar_bottom - bar_top + 1;
        const text_offset = if (canvas.original_look) 0 else bar_top + try canvas.rowTextOffset(canvas.fonts.small, bar_height);
        for (screen.scrolled.first..screen.scrolled.end()) |slot| {
            const y = rowArea(slot - screen.scrolled.first).y;
            const selected = if (screen.selected) |chosen| chosen == slot else false;
            const colour: ui.draw.Colour = if (selected) .bright else .plain;
            if (selected) {
                if (canvas.original_look) {
                    surface.fill(.{ .x = stock_bar_left, .y = y + bar_top, .width = stock_bar_right - stock_bar_left + 1, .height = bar_height }, .marked);
                } else {
                    surface.fill(list_frame.rowWithin(frame_line, y + bar_top, bar_height), .chosen);
                }
            }
            const listed = &screen.list[slot];
            try surface.text(.small, .{ first_row.x, y + text_offset }, listed.name.slice(), colour, .left);
            try surface.text(.small, .{ pilot_x, y + text_offset }, listed.pilot.slice(), colour, .centre);
            var number: [8]u8 = undefined;
            try surface.text(.small, .{ mission_x, y + text_offset }, std.mem.print(&number, "{d}", .{gameflow.displayNumber(listed.mission)}) catch "", colour, .right);
        }
        if (screen.selected) |slot| {
            try surface.text(.small, rank_at, source.words(.{ .string = gameflow.rank_names[screen.rank] }), .plain, .left);
            if (slot < screen.scrolled.count) try surface.text(.small, pilot_at, screen.list[slot].pilot.slice(), .plain, .left);
            try surface.text(.small, tier_at, source.words(.{ .string = gameflow.tier_names[screen.tier] }), .plain, .left);
        }
        try surface.shape(arrows_box.index, arrows_box.at);
        try arrows.paintShapes(surface, .full, screen.arrow);
        if (screen.confirm) |confirm| try confirm.draw(canvas, dialog_art);
        if (screen.save_error) |shown| try shown.draw(canvas, dialog_art);
        try canvas.drawVersion();
    }
};

/// How thick the line of the list's frame is, which a chosen row's ground stays inside.
const frame_line = 2;

test leavingMovie {
    try std.testing.expectEqualStrings("interface\\sinfade2.bik", leavingMovie(.load, .roster, .back).?);
    try std.testing.expectEqualStrings("interface\\igofade2.bik", leavingMovie(.save, .in_game_options, .back).?);
    try std.testing.expectEqual(null, leavingMovie(.save, .in_game_options, .main_menu));
    try std.testing.expectEqualStrings("interface\\igof2mm.bik", leavingMovie(.load, .in_game_options, .main_menu).?);
    try std.testing.expectEqual(null, leavingMovie(.load, .roster, .done));
}

test Time {
    const time: Time = .of(.{ .year = 2026, .month = 9, .day = 3, .hour = 7, .minute = 5, .day_of_week = 4 });
    try std.testing.expectEqualStrings("07:05  Thu, Sep 03 2026", time.slice());
}

/// A game under way, its saves folder, and what the screen's passes read, for the tests.
const Fixture = struct {
    tmp: std.testing.TmpDir,
    keyboard: input.Keyboard = .{},
    typed: winmain.Typed = .{},
    campaign: gameflow.Campaign = .begin(),
    player: input.Player = .{},
    tier: u2 = 0,
    pilot: pilot_roster.Pilot = .{},
    saved: @import("../../interface/loadout/loadout.zig").Saved = .{},
    wingmen: @import("../pilots.zig").Wingmen = .{},
    strings: language.Language = .{ .strings = &.{} },
    screen: SavedGames = .{},
    ticks: u32 = 0,

    fn init(fixture: *Fixture) void {
        fixture.* = .{ .tmp = std.testing.tmpDir(.{ .iterate = true }) };
        fixture.pilot.call_sign.set("Ace");
    }

    fn deinit(fixture: *Fixture) void {
        fixture.tmp.cleanup();
    }

    fn context(fixture: *Fixture, pointer: Pointer) Context {
        return .{
            .pointer = pointer,
            .keyboard = &fixture.keyboard,
            .typed = &fixture.typed,
            .ticks = fixture.ticks,
            .saves = .{
                .gpa = std.testing.allocator,
                .folder = fixture.folder(),
                .game = .{ .campaign = &fixture.campaign, .player = &fixture.player, .tier = &fixture.tier, .pilot = &fixture.pilot, .saved = &fixture.saved, .wingmen = &fixture.wingmen },
                .strings = &fixture.strings,
            },
        };
    }

    fn folder(fixture: *Fixture) save.Folder {
        return .{ .io = std.testing.io, .dir = fixture.tmp.dir };
    }

    fn frame(fixture: *Fixture, pointer: Pointer) ?End {
        fixture.ticks += 1;
        return fixture.screen.frame(fixture.context(pointer));
    }

    /// A click at `at`: the button down on one pass and up on the next; what either pass ended in.
    fn click(fixture: *Fixture, at: [2]i32) ?End {
        if (fixture.frame(.{ .at = at, .down = true })) |end| return end;
        return fixture.frame(.{ .at = at });
    }

    /// Saves the game as `slot`, named `name`, at mission `mission`.
    fn store(fixture: *Fixture, slot: u8, name: []const u8, mission: u16) !void {
        fixture.campaign.mission = mission;
        const game = fixture.context(.{}).saves.game;
        const saved = game.capture(name);
        try fixture.folder().store(std.testing.allocator, "Ace", slot, &saved);
    }
};

/// Where the list's row `row` is clicked, and each button.
fn rowAt(row: usize) [2]i32 {
    return .{ 100, rowArea(row).y + 5 };
}
fn buttonAt(button: Button) [2]i32 {
    const area = buttons(.load).get(button).area.?;
    return .{ area.x + 5, area.y + 5 };
}

test "loading lists the saves up to the first missing, and a second click loads" {
    var fixture: Fixture = undefined;
    fixture.init();
    defer fixture.deinit();
    try fixture.store(0, "AUTOSAVE: Mission 3", 3);
    try fixture.store(1, "Before the Ghost", 5);
    try fixture.store(3, "Never listed", 9);
    fixture.campaign.mission = 1;
    fixture.screen.enter(.load, .roster, fixture.context(.{}));
    // The autosave is selected, and the list stops at the missing slot 2.
    try std.testing.expectEqual(2, fixture.screen.scrolled.count);
    try std.testing.expectEqual(0, fixture.screen.selected);
    try std.testing.expectEqualStrings("Before the Ghost", fixture.screen.list[1].name.slice());
    try std.testing.expectEqualStrings("Ace", fixture.screen.list[1].pilot.slice());
    // A click on a row past the list does nothing; on the second row, selects it.
    try std.testing.expectEqual(null, fixture.click(rowAt(4)));
    try std.testing.expectEqual(0, fixture.screen.selected);
    try std.testing.expectEqual(null, fixture.click(rowAt(1)));
    try std.testing.expectEqual(1, fixture.screen.selected);
    try std.testing.expectEqual(1, fixture.campaign.mission);
    // A second click loads it.
    try std.testing.expectEqual(End.done, fixture.click(rowAt(1)).?);
    try std.testing.expectEqual(5, fixture.campaign.mission);
}

test "LOAD GAME waits for the button to come up" {
    var fixture: Fixture = undefined;
    fixture.init();
    defer fixture.deinit();
    try fixture.store(0, "AUTOSAVE: Mission 6", 6);
    fixture.campaign.mission = 1;
    fixture.screen.enter(.load, .roster, fixture.context(.{}));
    try std.testing.expectEqual(null, fixture.frame(.{ .at = buttonAt(.act), .down = true }));
    try std.testing.expectEqual(6, fixture.campaign.mission);
    try std.testing.expectEqual(null, fixture.frame(.{ .at = buttonAt(.act), .down = true }));
    try std.testing.expectEqual(End.done, fixture.frame(.{ .at = buttonAt(.act) }).?);
}

test "NEW SAVE GAME saves in the next slot, and leaving without a name removes it" {
    var fixture: Fixture = undefined;
    fixture.init();
    defer fixture.deinit();
    try fixture.store(0, "AUTOSAVE: Mission 2", 2);
    fixture.campaign.mission = 4;
    fixture.screen.enter(.save, .in_game_options, fixture.context(.{}));
    try std.testing.expectEqual(null, fixture.screen.selected);
    // The autosave can't be chosen to save over.
    try std.testing.expectEqual(null, fixture.click(rowAt(0)));
    try std.testing.expectEqual(null, fixture.screen.selected);
    try std.testing.expectEqual(null, fixture.click(buttonAt(.act)));
    try std.testing.expectEqual(2, fixture.screen.scrolled.count);
    try std.testing.expectEqual(1, fixture.screen.selected);
    try std.testing.expect(fixture.screen.takesText());
    // Once a visit.
    try std.testing.expectEqual(null, fixture.click(buttonAt(.act)));
    try std.testing.expectEqual(2, fixture.screen.scrolled.count);
    // BACK removes it.
    try std.testing.expectEqual(End.back, fixture.click(buttonAt(.back)).?);
    try std.testing.expectEqual(null, fixture.folder().file(std.testing.allocator, "Ace", 1));
}

test "a name typed saves the game in the slot chosen" {
    var fixture: Fixture = undefined;
    fixture.init();
    defer fixture.deinit();
    try fixture.store(0, "AUTOSAVE: Mission 2", 2);
    try fixture.store(1, "Old", 2);
    fixture.campaign.mission = 7;
    fixture.screen.enter(.save, .in_game_options, fixture.context(.{}));
    // The second slot selected, then clicked again, starts typing its name.
    _ = fixture.click(rowAt(1));
    _ = fixture.click(rowAt(1));
    try std.testing.expect(fixture.screen.typing);
    try std.testing.expectEqualStrings("Old", fixture.screen.name.slice());
    // A backspace and three letters, a pass each, then Enter.
    for ([_]u8{ hud.backspace, 'd', 'e', 'r' }) |character| {
        fixture.typed.push(character);
        _ = fixture.frame(.{});
    }
    try std.testing.expectEqualStrings("Older", fixture.screen.name.slice());
    fixture.keyboard.down[@backingInt(input.Key.enter)] = true;
    try std.testing.expectEqual(End.done, fixture.frame(.{}).?);
    var found = save.empty();
    try std.testing.expect(fixture.folder().load(std.testing.allocator, "Ace", 1, &found));
    try std.testing.expectEqualStrings("Older", found.name.slice());
    try std.testing.expectEqual(7, found.miss.mission);
}

test "the arrows scroll a row each pass they are held" {
    var fixture: Fixture = undefined;
    fixture.init();
    defer fixture.deinit();
    for (0..13) |slot| try fixture.store(@intCast(slot), "x", 2);
    fixture.screen.enter(.load, .roster, fixture.context(.{}));
    try std.testing.expectEqual(13, fixture.screen.scrolled.count);
    const down: Pointer = .{ .at = .{ 585, 272 }, .down = true };
    for (0..5) |_| _ = fixture.frame(down);
    // Three rows are past the ten shown.
    try std.testing.expectEqual(3, fixture.screen.scrolled.first);
    _ = fixture.frame(.{ .at = .{ 585, 255 }, .down = true });
    try std.testing.expectEqual(2, fixture.screen.scrolled.first);
}

test "co-op load rejects a finished campaign and debrief save keeps the crew controls out" {
    var fixture: Fixture = undefined;
    fixture.init();
    defer fixture.deinit();
    try fixture.store(0, "Finished", gameflow.story_end);
    fixture.campaign.mission = gameflow.first_mission;
    fixture.screen.enter(.load, .coop_lobby, fixture.context(.{}));
    try std.testing.expectEqual(null, fixture.click(buttonAt(.act)));
    try std.testing.expect(fixture.screen.save_error != null);
    try std.testing.expectEqual(gameflow.first_mission, fixture.campaign.mission);

    fixture.screen.enter(.save, .coop_debrief, fixture.context(.{}));
    try std.testing.expectEqual(null, fixture.click(buttonAt(.main_menu)));
    try std.testing.expectEqual(null, fixture.click(buttonAt(.quit)));
    try std.testing.expectEqual(null, fixture.screen.confirm);
}

test "Escape leaves, and QUIT asks first" {
    var fixture: Fixture = undefined;
    fixture.init();
    defer fixture.deinit();
    fixture.screen.enter(.load, .roster, fixture.context(.{}));
    try std.testing.expectEqual(null, fixture.screen.selected);
    try std.testing.expectEqual(null, fixture.click(buttonAt(.quit)));
    try std.testing.expect(fixture.screen.confirm != null);
    fixture.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(null, fixture.frame(.{}));
    try std.testing.expectEqual(null, fixture.screen.confirm);
    fixture.keyboard.latched[input.scan.escape] = false;
    try std.testing.expectEqual(End.back, fixture.frame(.{}).?);
}
