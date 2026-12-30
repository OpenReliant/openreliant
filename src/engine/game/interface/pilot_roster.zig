//! The front end's pilot roster, its screen 12 (`pilot_roster`, `0x00430490`), which SINGLE
//! PLAYER opens, drawn by `pilot_roster_draw` (`0x00430C60`), the render hook it puts in
//! `sr + 0x88`. The pilot types a call sign or picks one of the last ten, and is male or female;
//! START GAME asks the game's difficulty (`DifficultyDialog`) and starts a new campaign, LOAD GAME
//! leads to the saved games, and MAIN MENU and QUIT to what they name. The roster writes the pilot's
//! profile as the call sign changes (`gameflow.ProfileFile.saveWith`).

const std = @import("std");
const assert = std.debug.assert;

const fnt = @import("../../../formats/fnt.zig");
const input = @import("../../input.zig");
const profile = @import("../../profile.zig");
const collision = @import("../collision.zig");
const gameflow = @import("../gameflow.zig");
const hud = @import("../hud.zig");
const winmain = @import("../winmain.zig");
const canvas_module = @import("canvas.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const dialog = @import("dialog.zig");
const skin = @import("skin.zig");
const ui = @import("../../ui.zig");
const Area = ui.layout.Area;
const Sheet = ui.sheet.Sheet;
const Label = ui.sheet.Label;
const main_menu = @import("main_menu.zig");

const log = std.log.scoped(.interface);

/// What the roster shows behind itself (`background_set`) and its shapes (`interface_shapes`)
/// (`0x004E86C8`, `0x004E8358`): the pointer's, the two pilots, the buttons, and SET GAME
/// DIFFICULTY's box.
pub const background_name = "interface\\main2sin.tga";
pub const shapes_name = "interface\\frntend2.spr";

/// The roster's items, in the order of its rectangles, which `pilot_roster` lays out on the stack
/// (`0x0043049C` on): the two pilots, the buttons, the call sign's line, and the arrow that opens
/// the list of call signs.
pub const Item = enum(u3) { male, female, load_game, start_game, main_menu, call_sign, quit, list };

/// A button's shapes: the roster's large buttons and its small ones, which SET GAME DIFFICULTY's
/// are too.
const large_button: ui.skin.Lit = .{ .off = 22, .lit = 23 };
const small_button: ui.skin.Lit = .{ .off = 26, .lit = 27 };

/// A button: found in `area`, its shape at `at`, lit under the pointer, when its label turns white.
fn button(shapes: ui.skin.Lit, area: Area, at: [2]i32, label: Label) ui.sheet.Item {
    return .button(shapes, area, at, label.lighting(.bright));
}

/// The roster's items (`pilot_roster_draw`, `0x00430D07` on): where the pointer finds each
/// (`interface_hit`), the buttons with their shapes and labels, and the list's arrow, lit under
/// the pointer.
pub const sheet: Sheet(Item) = .init(.{
    .male = .{ .area = .{ .x = 62, .y = 145, .width = 111, .height = 228 } },
    .female = .{ .area = .{ .x = 239, .y = 151, .width = 102, .height = 275 } },
    .load_game = button(large_button, .{ .x = 397, .y = 295, .width = 133, .height = 20 }, .{ 398, 300 }, string(.load_game, .{ 433, 298 }, .left).in(.large)),
    .start_game = button(large_button, .{ .x = 397, .y = 249, .width = 145, .height = 20 }, .{ 398, 249 }, string(.start_game, .{ 433, 247 }, .left).in(.large)),
    .main_menu = button(small_button, .{ .x = 292, .y = 441, .width = 25, .height = 16 }, .{ 292, 441 }, string(.main_menu, .{ 288, 440 }, .right)),
    .call_sign = .{ .area = .{ .x = 397, .y = 177, .width = 138, .height = 45 } },
    .quit = button(small_button, .{ .x = 324, .y = 441, .width = 60, .height = 16 }, .{ 324, 441 }, string(.quit, .{ 353, 440 }, .left)),
    .list = .{ .area = .{ .x = 543, .y = 200, .width = 27, .height = 15 }, .shape = .{ .index = 24, .at = .{ 543, 200 } }, .lit = .{ .instead = .{ .index = 25, .at = .{ 543, 200 } } } },
});

/// The roster's titles, SELECT PILOT and CALL SIGN, in the large font.
const titles = [_]Label{
    string(.select_pilot, .{ 217, 105 }, .centre).in(.large),
    string(.call_sign, .{ 396, 168 }, .left).in(.large),
};

/// The pilot chosen, lit: the man's shape or the woman's.
const male: ui.sheet.Shape = .{ .index = 19, .at = .{ 34, 114 } };
const female: ui.sheet.Shape = .{ .index = 20, .at = .{ 200, 114 } };

/// The game's string `id` as a label at `at`.
fn string(id: String, at: [2]i32, alignment: ui.draw.Align) Label {
    return .string(@backingInt(id), at, alignment);
}

/// How many call signs the list keeps and shows, a row each (`callsign_list`).
pub const list_rows = 10;

/// Where the list's rows stand, `row_spacing` apart down from the first (`0x0043056B` on), and
/// where each is drawn: its frame (`interface_box`), the black it is wiped to, and its call sign,
/// each across from the screen's left edge and down from the row's top.
const first_row: Area = .{ .x = 400, .y = 223, .width = 136, .height = 20 };
const row_spacing = 25;
const row_box_at: [2]i32 = .{ 398, -2 };
const row_box_size: [2]i32 = .{ 140, 24 };
const row_wipe_to: [2]i32 = .{ 536, 20 };
const row_text_at: [2]i32 = .{ 404, 2 };
const row_fill_height = row_wipe_to[1] + 1;

/// Where the pointer finds the list's row `row`.
fn rowArea(row: usize) Area {
    var area = first_row;
    area.y += @intCast(row * row_spacing);
    return area;
}

/// The list's row at `at`.
fn rowAt(at: [2]i32) ?usize {
    for (0..list_rows) |row| if (rowArea(row).holds(at)) return row;
    return null;
}

/// The game's strings the roster writes.
pub const String = enum(u32) {
    select_pilot = 0xB7,
    call_sign = 0xB8,
    start_game = 0xB9,
    load_game = 0xBA,
    main_menu = 0xBB,
    quit = 0xBC,
    /// The call sign the list's first place takes where `starlancer.ini` has none, and a new
    /// campaign's pilot where there is no profile (`campaign_new`).
    player = 0xBF,
    set_game_difficulty = 0x2A6,
    easy = 0x2A7,
    medium = 0x11C,
    hard = 0x2A8,
    back = 0xF7,
    start = 0x14A,
};

/// The call sign's line: its frame (`interface_box`), where the call sign is written and how wide
/// it may grow (`text_entry_step`, `0x00430EF4`), and the cursor after it, which turns on and off
/// every `blink_ticks` while the call sign is typed (`0x00520164`).
const call_sign_box: Area = .{ .x = 398, .y = 192, .width = 140, .height = 28 };
const call_sign_at: [2]i32 = .{ 402, 197 };
const call_sign_width: u32 = 125;
const cursor = "_";
const cursor_at: [2]i32 = .{ 402, 200 };
const blink_ticks = 25;

/// **Fix:** cap roster entries at the size of their buffers when copying names.
pub const Text = @import("../language.zig").Text;

/// The call sign (`call_sign`, `0x00562DCC`, 32 bytes) and each of the list's (50 bytes each).
pub const CallSign = Text(31);
pub const ListedCallSign = Text(49);

/// The call signs of the last ten pilots (`callsign_list`, `0x005D5E8C`), which `starlancer.ini`
/// keeps as `name00` to `name09` under `[CallsignList]` (`winmain.loadCallSigns`,
/// `winmain.saveCallSigns`). Every place counts as a row of the list, an empty one too
/// (`callsign_count`, `0x00595D98`).
pub const CallSigns = struct {
    names: [list_rows]ListedCallSign = @splat(.{}),

    /// `callsign_add` (`0x00430B80`): `call_sign` in the list, unless it is there already: in the
    /// first empty place, or once the list is full in the last, the rest moved up a place and the
    /// first let go. Returns whether the list changed.
    pub fn add(list: *CallSigns, call_sign: []const u8) bool {
        for (&list.names) |*name| {
            if (std.mem.eql(u8, name.slice(), call_sign)) return false;
        }
        const place = for (&list.names, 0..) |*name, place| {
            if (name.len == 0) break place;
        } else full: {
            @memmove(list.names[0 .. list_rows - 1], list.names[1..]);
            break :full list_rows - 1;
        };
        list.names[place].set(call_sign);
        return true;
    }
};

/// What the roster sets of the pilot, which the missions flown after it go by: the call sign
/// (`call_sign`), whether the pilot is female, whose own lines the radio then plays in the female
/// voice (`pilot_female`, `0x00562F16`), and the game's difficulty (`difficulty`, `0x00562F14`).
/// As the game starts, the call sign is the profile's (`gameflow.ProfileFile.open`) or none, the
/// pilot male, and the difficulty 0, easy, until SET GAME DIFFICULTY sets it, so INSTANT ACTION
/// chosen first is flown on easy.
pub const Pilot = struct {
    call_sign: CallSign = .{},
    female: bool = false,
    difficulty: collision.Difficulty = .easy,
};

/// SET GAME DIFFICULTY (`difficulty_dialog`, `0x00430300`), which START GAME puts up over the
/// roster (`difficulty_dialog_open`, `0x0051D534`): the difficulty starts at medium, the two arrows step it down and up,
/// going round, and START or BACK closes it. A press acts once, until the button comes up.
pub const DifficultyDialog = struct {
    /// The button under the pointer (`dialog_button`, `0x00520294`), and whether its press has
    /// acted.
    under: ?Button = null,
    acted: bool = false,

    /// Its buttons: START, BACK, and the two arrows.
    pub const Button = enum { start, back, easier, harder };

    /// Its buttons, whose rectangles it lays out on the stack (`0x00430303` on): START and BACK
    /// with their labels in the large font, and the two halves of the arrows' shape, each lit
    /// under the pointer.
    pub const buttons: Sheet(Button) = .init(.{
        .start = .button(small_button, .{ .x = 276, .y = 269, .width = 25, .height = 16 }, .{ 276, 269 }, string(.start, .{ 268, 264 }, .right).in(.large)),
        .back = .button(small_button, .{ .x = 338, .y = 269, .width = 25, .height = 16 }, .{ 338, 269 }, string(.back, .{ 370, 264 }, .left).in(.large)),
        .easier = .{ .area = .{ .x = 253, .y = 222, .width = 16, .height = 26 }, .lit = .{ .over = .{ .index = 31, .at = .{ 253, 222 } } } },
        .harder = .{ .area = .{ .x = 270, .y = 222, .width = 16, .height = 26 }, .lit = .{ .over = .{ .index = 32, .at = .{ 270, 222 } } } },
    });

    /// What it shows besides: its box with its title, and the arrows' shape with the difficulty
    /// right of it.
    const box: ui.sheet.Item = .{ .shape = .{ .index = 34, .at = .{ 114, 177 } }, .label = string(.set_game_difficulty, .{ 320, 185 }, .centre).in(.large) };
    const arrows: ui.sheet.Shape = .{ .index = 30, .at = .{ 253, 222 } };
    const difficulty_at: [2]i32 = .{ 289, 222 };

    /// How it closes: to start the campaign, or back to the roster.
    pub const Answer = enum { start, back };

    /// Puts it up, the difficulty set to medium (`0x00430384`).
    pub fn open(difficulty: *collision.Difficulty) DifficultyDialog {
        difficulty.* = .medium;
        return .{};
    }

    /// A pass of its loop, `escaped` whether Escape went down since the last: Escape goes back.
    pub fn frame(shown: *DifficultyDialog, pointer: Pointer, escaped: bool, difficulty: *collision.Difficulty) ?Answer {
        if (escaped) return .back;
        shown.under = buttons.itemAt(.full, pointer.at);
        const under = shown.under orelse return null;
        if (!pointer.down) {
            shown.acted = false;
            return null;
        }
        if (shown.acted) return null;
        shown.acted = true;
        return activate(under, difficulty);
    }

    fn navigate(shown: *DifficultyDialog, focus: input.navigation.Focus, difficulty: *collision.Difficulty) ?Answer {
        if (focus.action == .back) return .back;
        if (focus.action == .left or focus.action == .right) {
            return activate(if (focus.action == .left) .easier else .harder, difficulty);
        }
        shown.under = focus.choose(Button, shown.under, &.{ .start, .back });
        return if (focus.action == .accept) activate(shown.under.?, difficulty) else null;
    }

    fn activate(under: Button, difficulty: *collision.Difficulty) ?Answer {
        switch (under) {
            .start => return .start,
            .back => return .back,
            .easier => difficulty.* = if (difficulty.* == .easy) .hard else @fromBackingInt(@backingInt(difficulty.*) - 1),
            .harder => difficulty.* = if (difficulty.* == .hard) .easy else @fromBackingInt(@backingInt(difficulty.*) + 1),
        }
        return null;
    }

    /// Its part of `pilot_roster_draw` (`0x004312E5` on): the box, the arrows and the buttons, lit
    /// under the pointer, then the title, the difficulty, BACK and START in blue.
    fn draw(shown: DifficultyDialog, canvas: Canvas, art: *hud.Art, difficulty: collision.Difficulty) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const surface = painter.surface();
        const source = canvas.strings.source();
        try surface.shape(box.shape.?.index, box.shape.?.at);
        try surface.shape(arrows.index, arrows.at);
        try buttons.paintShapes(surface, .full, shown.under);
        try box.label.?.paint(surface, source, false);
        try string(difficultyName(difficulty), difficulty_at, .left).in(.large).paint(surface, source, false);
        try buttons.paintLabels(surface, source, .full, shown.under);
    }
};

/// The difficulty's name, from the dialog's table (`0x00430C6E`).
fn difficultyName(difficulty: collision.Difficulty) String {
    return switch (difficulty) {
        .easy => .easy,
        .medium, _ => .medium,
        .hard => .hard,
    };
}

/// Where the roster leads.
pub const Choice = enum {
    /// MAIN MENU, or Escape.
    main_menu,
    /// LOAD GAME: the saved games, screen 13.
    saved_games,
    /// START GAME, once SET GAME DIFFICULTY's START has been chosen: a new campaign
    /// (`campaign_new`).
    start_game,
    /// QUIT, answered YES.
    quit,
};

/// What a frame of the roster reads and changes.
pub const Context = struct {
    focus: ?input.navigation.Focus = null,
    pointer: Pointer,
    keyboard: *input.Keyboard,
    /// The characters typed, which the call sign takes while it is typed.
    typed: *winmain.Typed,
    /// The timer's ticks since the last frame.
    elapsed: i32,
    /// The small font, by which the call sign's width is measured; none leaves the call sign as
    /// it is.
    small: ?*const hud.Opened,
    /// The pilot the roster sets.
    pilot: *Pilot,
    /// `starlancer.ini`, which keeps the list; none leaves it unsaved.
    settings: ?*profile.File = null,
    /// The pilot's profile, which takes the call sign; none leaves it.
    pilot_profile: ?*gameflow.ProfileFile = null,
};

/// The roster's state, which the game keeps in globals.
pub const Roster = struct {
    /// The item under the pointer (`roster_item`, `0x00520130`).
    under: ?Item = null,
    /// Whether the call sign is typed (`roster_typing`, `0x0052019C`), whether its cursor shows
    /// (`roster_cursor_shown`, `0x0052016C`), and the ticks since it last turned on or off.
    typing: bool = true,
    cursor_shown: bool = true,
    blinked: i32 = 0,
    /// Whether the list of call signs is open (`roster_list_open`, `0x005202B8`), and whether the
    /// arrow's press has already turned it.
    list_open: bool = false,
    navigating: bool = false,
    list_focus: ?usize = null,
    list_turned: bool = false,
    /// A row picked, the button's release waited for before anything else is chosen.
    picked: bool = false,
    /// The last ten call signs.
    list: CallSigns = .{},
    /// SET GAME DIFFICULTY, while it is up.
    difficulty: ?DifficultyDialog = null,
    /// QUIT's question, while it is up.
    confirm: ?dialog.Confirm = null,

    /// Entering the roster, as `pilot_roster` does before its loop: the call sign typed afresh,
    /// its cursor on, the list closed, the pilot male, and the characters a file's name can't
    /// hold refused as they are typed (`winmain.Typed.file_names`).
    pub fn enter(roster: *Roster, typed: *winmain.Typed, pilot: *Pilot) void {
        roster.* = .{ .list = roster.list };
        pilot.female = false;
        typed.clear();
        typed.file_names = true;
    }

    /// Leaving the roster: the characters typed no longer refused.
    pub fn leave(typed: *winmain.Typed) void {
        typed.file_names = false;
    }

    /// A pass of `pilot_roster`'s loop. Escape leads to the main menu; SET GAME DIFFICULTY and
    /// QUIT's question, while up, take the frame. The cursor turns on or off every `blink_ticks`.
    /// Enter, or a click anywhere but on the call sign's line, ends the call sign's typing and
    /// puts it in the list. While the list is open, a click on a row takes its call sign, and the
    /// list covers START GAME and LOAD GAME. Otherwise the item under the pointer is chosen while
    /// the button is down: a pilot, a screen, the call sign's line to type it afresh, QUIT's
    /// question, or the list's arrow, which opens or closes it once for each press. While the
    /// call sign is typed, it takes a character typed each frame (`hud.typeInto`), as
    /// `pilot_roster_draw` has it.
    pub fn frame(roster: *Roster, context: Context) ?Choice {
        const keyboard = context.keyboard;
        const pointer = context.pointer;
        const pilot = context.pilot;
        roster.navigating = context.focus != null;
        const escaped = keyboard.pressed(input.scan.escape, .none, true) or (context.focus != null and context.focus.?.action == .back);
        if (roster.confirm) |*confirm| {
            const answer = confirm.respond(pointer, escaped, context.focus) orelse return null;
            roster.confirm = null;
            return if (answer) .quit else null;
        }
        if (roster.difficulty) |*shown| {
            const answer = (if (context.focus) |f| shown.navigate(f, &pilot.difficulty) else shown.frame(pointer, escaped, &pilot.difficulty)) orelse return null;
            roster.difficulty = null;
            return switch (answer) {
                .start => .start_game,
                .back => null,
            };
        }
        if (context.focus) |focus| {
            if (roster.list_open) {
                if (escaped) {
                    roster.list_open = false;
                    return null;
                }
                var count: usize = 0;
                var slots: [list_rows]usize = undefined;
                for (&roster.list.names, 0..) |*name, at| {
                    if (name.slice().len == 0) continue;
                    slots[count] = at;
                    count += 1;
                }
                if (count == 0) {
                    roster.list_open = false;
                    return null;
                }
                const row = focus.choose(usize, roster.list_focus, slots[0..count]);
                roster.list_focus = row;
                if (focus.action == .accept) roster.pick(context, row);
                return null;
            }
            if (escaped) return .main_menu;
            roster.under = focus.choose(Item, roster.under, &.{ .start_game, .load_game, .male, .female, .call_sign, .list, .main_menu, .quit });
            if (roster.typing) {
                if (context.small) |small| hud.typeInto(context.typed, &pilot.call_sign.bytes, &pilot.call_sign.len, .{ .font = small, .max_width = call_sign_width });
            }
            if (focus.action != .accept) return null;
            if (roster.typing and roster.under != .call_sign) {
                if (pilot.call_sign.len == 0) pilot.call_sign.set("PLAYER");
                roster.finishTyping(context);
            }
            roster.list_turned = false;
            return roster.activate(context, roster.under.?);
        }
        roster.list_focus = null;
        if (escaped) return .main_menu;
        roster.blinked += context.elapsed;
        if (roster.blinked > blink_ticks) {
            roster.blinked = 0;
            roster.cursor_shown = !roster.cursor_shown;
        }
        const enter_key = @backingInt(input.Key.enter);
        const keypad_enter = @backingInt(input.Key.keypad_enter);
        if (keyboard.pressed(enter_key, .none, true) or keyboard.pressed(keypad_enter, .none, true)) roster.finishTyping(context);

        roster.under = sheet.itemAt(.full, pointer.at);
        if (roster.under != .call_sign and pointer.down) roster.finishTyping(context);
        if (roster.list_open) {
            if (roster.under == .load_game or roster.under == .start_game) roster.under = null;
            if (rowAt(pointer.at)) |row| if (pointer.down) {
                roster.pick(context, row);
            };
        }
        defer if (roster.typing) if (context.small) |small| {
            hud.typeInto(context.typed, &pilot.call_sign.bytes, &pilot.call_sign.len, .{ .font = small, .max_width = call_sign_width });
        };
        if (roster.picked) {
            if (!pointer.down) roster.picked = false;
            return null;
        }
        const chosen = roster.under orelse {
            roster.list_turned = false;
            return null;
        };
        if (!pointer.down) {
            roster.list_turned = false;
            return null;
        }
        return roster.activate(context, chosen);
    }

    /// The themed roster exposes difficulty inline. Picking, saving and
    /// starting a campaign still use the native roster and its outcomes.
    pub fn presentMenu(roster: *Roster, context: Context, panel: *input.menu.Panel, loading: bool, saves: bool) ?Choice {
        if (roster.confirm != null) {
            const answer = panel.quit() orelse return null;
            roster.confirm = null;
            return if (answer) .quit else null;
        }
        const pilot = context.pilot;
        if (pilot.call_sign.slice().len == 0) pilot.call_sign.set("PLAYER");
        if (roster.list_open) {
            panel.begin("pilots", "Pilot roster", "Choose an existing pilot");
            for (&roster.list.names, 0..) |*name, i| {
                if (name.slice().len == 0) continue;
                var buf: [32]u8 = undefined;
                const id = std.mem.print(&buf, "name{d}", .{i}) catch unreachable;
                if (panel.button(id, name.slice(), "Select pilot")) roster.pick(context, i);
            }
            if (panel.button("back", "Back", "Return to pilot") or panel.back) roster.list_open = false;
            return null;
        }
        panel.begin(if (loading) "load" else "pilot", if (loading) "Load Game" else "New Game", "Choose a pilot");
        if (panel.field("name", "Callsign", pilot.call_sign.slice(), "Change player name", pilot.call_sign.bytes.len)) {
            const name = std.mem.trim(u8, panel.argument.get(), " ");
            if (name.len > 0 and std.mem.findAny(u8, name, winmain.Typed.file_name_refused) == null) {
                pilot.call_sign.set(name);
                roster.finishTyping(context);
            }
        }
        if (panel.button("roster", "Pilot roster", "Choose a saved callsign")) roster.list_open = true;
        if (!loading) {
            if (panel.row("pilot", "Pilot", if (pilot.female) "Female" else "Male", "Choose your pilot", .adjust))
                pilot.female = !pilot.female;
            const difficulty = switch (pilot.difficulty) {
                .medium => "Medium",
                .hard => "Hard",
                else => "Easy",
            };
            if (panel.row("difficulty", "Difficulty", difficulty, "Change mission difficulty", .adjust))
                _ = DifficultyDialog.activate(if (panel.action == .left) .easier else .harder, &pilot.difficulty);
            if (panel.button("start", "Start Game", "Begin the campaign")) {
                roster.finishTyping(context);
                return .start_game;
            }
        }
        if (saves and panel.button("saves", "Saved games", "Browse save slots")) {
            roster.finishTyping(context);
            return .saved_games;
        }
        if (panel.button("back", "Main Menu", "Return to the main menu") or panel.back) return .main_menu;
        if (panel.button("quit", "Exit Game", "Close OpenReliant")) return roster.activate(context, .quit);
        return null;
    }

    fn pick(roster: *Roster, context: Context, row: usize) void {
        context.pilot.call_sign.set(roster.list.names[row].slice());
        if (context.pilot_profile) |file| file.saveWith(context.pilot.call_sign.slice());
        roster.list_open = false;
        roster.list_focus = null;
        roster.list_turned = false;
        roster.picked = context.focus == null;
    }

    fn activate(roster: *Roster, context: Context, chosen: Item) ?Choice {
        const pilot = context.pilot;
        switch (chosen) {
            .male => pilot.female = false,
            .female => pilot.female = true,
            .load_game => return .saved_games,
            .start_game => roster.difficulty = .open(&pilot.difficulty),
            .main_menu => return .main_menu,
            .call_sign => {
                roster.typing = true;
                context.typed.clear();
            },
            .quit => roster.confirm = .{ .message = .{ .string = main_menu.quit_question } },
            .list => if (!roster.list_turned) {
                roster.list_open = !roster.list_open;
                roster.list_turned = true;
            },
        }
        return null;
    }

    /// The call sign's typing ended (`0x004307B9`): the pilot's profile written with the call sign,
    /// then the call sign put in the list, which `starlancer.ini` then keeps, where it wasn't there.
    fn finishTyping(roster: *Roster, context: Context) void {
        roster.typing = false;
        if (context.pilot_profile) |pilot_profile| pilot_profile.saveWith(context.pilot.call_sign.slice());
        if (!roster.list.add(context.pilot.call_sign.slice())) return;
        const settings = context.settings orelse return;
        winmain.saveCallSigns(&roster.list, settings) catch |err| log.warn("the call signs are not kept: {s}", .{@errorName(err)});
    }

    /// `pilot_roster_draw`: the pilot chosen, lit; the labels in blue; the call sign's frame and
    /// the call sign, white while it is typed, with its cursor; the buttons and the list's arrow,
    /// and the button under the pointer lit with its label in white; the list, where it is open;
    /// SET GAME DIFFICULTY or QUIT's question, where either is up. The roster's background is drawn
    /// behind it all (`background_set`), and the pointer over it all, after what scripts draw
    /// (`canvas.Canvas.drawPointer`).
    pub fn draw(roster: Roster, canvas: Canvas, art: *hud.Art, dialog_art: *hud.Art, pilot: Pilot) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const surface = painter.surface();
        const source = canvas.strings.source();
        const chosen = if (pilot.female) female else male;
        try surface.shape(chosen.index, chosen.at);
        for (titles) |title| try title.paint(surface, source, false);
        surface.box(call_sign_box);
        try surface.text(.small, call_sign_at, pilot.call_sign.slice(), if (roster.typing) .bright else .plain, .left);
        if (roster.typing and roster.cursor_shown) {
            try surface.text(.small, .{ cursor_at[0] + surface.textWidth(.small, pilot.call_sign.slice()), cursor_at[1] }, cursor, .plain, .left);
        }
        try sheet.paint(surface, source, .full, roster.under);
        // These three targets have no rollover shape. Mark focus separately
        // from the permanent highlight on the chosen pilot.
        if (roster.navigating) if (roster.under) |item| switch (item) {
            .male, .female, .call_sign => {
                const box = sheet.get(item).area.?;
                try surface.text(.small, .{ box.x - 4, box.y + @divTrunc(box.height, 2) }, ">", .notice, .right);
            },
            else => {},
        };
        if (roster.list_open) {
            const text_offset = if (canvas.original_look) row_text_at[1] else try canvas.rowTextOffset(canvas.fonts.small, row_fill_height);
            for (&roster.list.names, 0..) |*name, row| {
                const area = rowArea(row);
                surface.box(.{ .x = row_box_at[0], .y = area.y + row_box_at[1], .width = row_box_size[0], .height = row_box_size[1] });
                surface.fill(.{ .x = area.x, .y = area.y, .width = row_wipe_to[0] - area.x + 1, .height = row_fill_height }, .ground);
                try surface.text(.small, .{ row_text_at[0], area.y + text_offset }, name.slice(), if (roster.list_focus == row) .notice else .bright, .left);
            }
        }
        if (roster.difficulty) |shown| try shown.draw(canvas, art, pilot.difficulty);
        if (roster.confirm) |confirm| try confirm.draw(canvas, dialog_art);
        try canvas.drawVersion();
    }
};

test CallSigns {
    var list: CallSigns = .{};
    list.names[0].set("PLAYER");
    // A call sign goes in the first empty place, once.
    try std.testing.expect(list.add("Maverick"));
    try std.testing.expect(!list.add("Maverick"));
    try std.testing.expectEqualStrings("Maverick", list.names[1].slice());
    // Full, the first is let go and the rest move up.
    for (2..list_rows) |place| {
        var buffer: [8]u8 = undefined;
        try std.testing.expect(list.add(try std.mem.print(&buffer, "pilot{d}", .{place})));
    }
    try std.testing.expect(list.add("Ace"));
    try std.testing.expectEqualStrings("Maverick", list.names[0].slice());
    try std.testing.expectEqualStrings("Ace", list.names[list_rows - 1].slice());
}

test "Text keeps what fits" {
    var call_sign: CallSign = .{};
    call_sign.set(&@as([40]u8, @splat('x')));
    try std.testing.expectEqual(31, call_sign.slice().len);
}

/// A roster entered with a pilot, and what its frames read.
const Fixture = struct {
    keyboard: input.Keyboard = .{},
    typed: winmain.Typed = .{},
    pilot: Pilot = .{},
    roster: Roster = .{},
    font: hud.Opened,
    pilot_profile: ?*gameflow.ProfileFile = null,

    fn init() !Fixture {
        var fixture: Fixture = .{ .font = .open(try fnt.Font.parse(comptime fnt.testing.font(true)), null) };
        fixture.roster.enter(&fixture.typed, &fixture.pilot);
        return fixture;
    }

    fn frame(fixture: *Fixture, pointer: Pointer) ?Choice {
        return fixture.roster.frame(.{
            .pointer = pointer,
            .keyboard = &fixture.keyboard,
            .typed = &fixture.typed,
            .elapsed = 1,
            .small = &fixture.font,
            .pilot = &fixture.pilot,
            .pilot_profile = fixture.pilot_profile,
        });
    }
};

test "the pilot's profile takes the call sign as its typing ends, and as a row is picked" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var pilot_profile: gameflow.ProfileFile = .{ .io = std.testing.io, .dir = tmp.dir, .default_name = "PLAYER" };
    var fixture: Fixture = try .init();
    fixture.pilot_profile = &pilot_profile;
    _ = fixture.roster.list.add("Wolf");
    for ([_]u8{ 'A', 'c', 'e' }) |character| fixture.typed.push(character);
    for (0..3) |_| _ = fixture.frame(.{ .at = .{ 450, 190 } });
    // Enter ends the typing.
    fixture.keyboard.down[@backingInt(input.Key.enter)] = true;
    _ = fixture.frame(.{ .at = .{ 450, 190 } });
    fixture.keyboard.down[@backingInt(input.Key.enter)] = false;
    var again: gameflow.ProfileFile = .{ .io = std.testing.io, .dir = tmp.dir, .default_name = "PLAYER" };
    var read: CallSign = .{};
    again.open(&read);
    try std.testing.expectEqualStrings("Ace", read.slice());
    // The list's first row, Wolf.
    const arrow: Pointer = .{ .at = .{ 550, 205 }, .down = true };
    _ = fixture.frame(arrow);
    _ = fixture.frame(.{ .at = .{ 450, 230 } });
    _ = fixture.frame(.{ .at = .{ 450, 230 }, .down = true });
    again.open(&read);
    try std.testing.expectEqualStrings("Wolf", read.slice());
}

test "the call sign is typed, and a click elsewhere puts it in the list" {
    var fixture: Fixture = try .init();
    try std.testing.expect(fixture.roster.typing and fixture.typed.file_names);
    // A character typed each frame: the fixture's font has a glyph for code 1 alone, and a code
    // with no glyph has no width.
    for ([_]u8{ 'A', 'c', 'e' }) |character| fixture.typed.push(character);
    for (0..3) |_| _ = fixture.frame(.{ .at = .{ 450, 190 } });
    try std.testing.expectEqualStrings("Ace", fixture.pilot.call_sign.slice());
    // A click on the female pilot ends the typing, puts the call sign in the list, and makes the
    // pilot female.
    _ = fixture.frame(.{ .at = .{ 280, 300 }, .down = true });
    try std.testing.expect(!fixture.roster.typing and fixture.pilot.female);
    try std.testing.expectEqualStrings("Ace", fixture.roster.list.names[0].slice());
}

test "the list opens once for each press, and a row picks its call sign" {
    var fixture: Fixture = try .init();
    _ = fixture.roster.list.add("Wolf");
    _ = fixture.roster.list.add("Ace");
    const arrow: Pointer = .{ .at = .{ 550, 205 }, .down = true };
    _ = fixture.frame(arrow);
    _ = fixture.frame(arrow);
    try std.testing.expect(fixture.roster.list_open);
    _ = fixture.frame(.{ .at = .{ 550, 205 } });
    // The list covers START GAME: a click there picks the second row, Ace, and the list closes.
    try std.testing.expectEqual(null, fixture.frame(.{ .at = .{ 450, 255 }, .down = true }));
    try std.testing.expectEqual(null, fixture.roster.difficulty);
    try std.testing.expectEqualStrings("Ace", fixture.pilot.call_sign.slice());
    try std.testing.expect(!fixture.roster.list_open);
    // Until the button comes up, nothing else is chosen.
    try std.testing.expectEqual(null, fixture.frame(.{ .at = .{ 450, 255 }, .down = true }));
    try std.testing.expectEqual(null, fixture.roster.difficulty);
    _ = fixture.frame(.{ .at = .{ 550, 205 } });
    // Opened again, the first row picks Wolf.
    _ = fixture.frame(arrow);
    _ = fixture.frame(.{ .at = .{ 450, 230 } });
    _ = fixture.frame(.{ .at = .{ 450, 230 }, .down = true });
    try std.testing.expectEqualStrings("Wolf", fixture.pilot.call_sign.slice());
}

test "START GAME asks the difficulty, which the arrows step round" {
    var fixture: Fixture = try .init();
    try std.testing.expectEqual(null, fixture.frame(.{ .at = .{ 450, 255 }, .down = true }));
    try std.testing.expect(fixture.roster.difficulty != null);
    try std.testing.expectEqual(.medium, fixture.pilot.difficulty);
    // The press that opened it has come up; the harder arrow twice goes round to easy.
    const harder: Pointer = .{ .at = .{ 275, 230 }, .down = true };
    _ = fixture.frame(.{ .at = .{ 275, 230 } });
    _ = fixture.frame(harder);
    _ = fixture.frame(harder);
    try std.testing.expectEqual(.hard, fixture.pilot.difficulty);
    _ = fixture.frame(.{ .at = .{ 275, 230 } });
    _ = fixture.frame(harder);
    try std.testing.expectEqual(.easy, fixture.pilot.difficulty);
    // The press held onto START does nothing; START pressed afresh starts the campaign.
    try std.testing.expectEqual(null, fixture.frame(.{ .at = .{ 280, 275 }, .down = true }));
    _ = fixture.frame(.{ .at = .{ 280, 275 } });
    try std.testing.expectEqual(Choice.start_game, fixture.frame(.{ .at = .{ 280, 275 }, .down = true }).?);
}

test "Escape and MAIN MENU lead back, and QUIT asks first" {
    var fixture: Fixture = try .init();
    try std.testing.expectEqual(Choice.main_menu, fixture.frame(.{ .at = .{ 300, 445 }, .down = true }).?);
    try std.testing.expectEqual(null, fixture.frame(.{ .at = .{ 330, 445 }, .down = true }));
    try std.testing.expect(fixture.roster.confirm != null);
    fixture.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(null, fixture.frame(.{}));
    try std.testing.expectEqual(null, fixture.frame(.{}));
    try std.testing.expectEqual(null, fixture.roster.confirm);
    fixture.keyboard.down[input.scan.escape] = false;
    fixture.keyboard.latched[input.scan.escape] = false;
    fixture.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(Choice.main_menu, fixture.frame(.{}).?);
}
