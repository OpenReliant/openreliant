//! Gamepad layouts with layers, added by OpenReliant: two of the face buttons are held to give the
//! other buttons a second meaning, as the Dreamcast version of the game has it
//! ([#1232](https://github.com/OpenReliant/openreliant/issues/1232)). Holding X chooses targets, and
//! holding Y works the ship's systems. Each layout is a table (`Scheme`), which `State` reads the
//! buttons by.
//!
//! `Settings.gamepad_layout` chooses the layout. `buttons` has no table: each button has one action of
//! its own (`input.Bindings`).

const std = @import("std");

const input = @import("../input.zig");
const controls = @import("controls.zig");
const Action = controls.Action;
const Button = input.GamepadButton;
const JoystickState = input.JoystickState;

/// What a gamepad's buttons do in flight.
pub const Layout = enum {
    /// Each does the action bound to it.
    buttons,
    /// As on the Dreamcast.
    dreamcast,
    /// The Dreamcast's layers, with the roll and the throttle on the second stick, which leaves the
    /// triggers for the burns, and more of the PC's keys on the buttons the Dreamcast lacks.
    modern,

    /// Handhelds have no keyboard for the actions that one button each leaves out.
    pub const default: Layout = if (@import("builtin").target.os.tag == .@"switch") .modern else .buttons;

    pub fn scheme(layout: Layout) ?*const Scheme {
        return switch (layout) {
            .buttons => null,
            .dreamcast => &dreamcast,
            .modern => &modern,
        };
    }
};

/// A layout's table.
pub const Scheme = struct {
    chords: []const Chord,
    /// Buttons that do something else together.
    combos: []const Combo,
};

/// What the face buttons and the D-pad are for now.
pub const Layer = enum {
    flying,
    /// X is held.
    targeting,
    /// Y is held.
    systems,
    /// The radio's menu is open.
    radio,
};

/// What a button does.
pub const Command = union(enum) {
    action: Action,
    /// While held, the left stick strafes, or rolls in place of turning.
    strafe,
    roll,
    next_camera,
    previous_camera,
    /// The radio menu's: its next or previous item, and the item itself.
    next_choice,
    previous_choice,
    choose,
    /// The targeting menu's (`hud.pad_menus.Pages`): its next or previous page, and the next or
    /// previous name on the page.
    next_page,
    previous_page,
    next_name,
    previous_name,
};

pub const Chord = struct {
    layer: Layer,
    button: Button,
    command: Command,
    /// Whether it takes a double tap, the second press held.
    twice: bool = false,
};

/// Buttons held together for an action, whatever the layer, but `systems` where that uses them.
pub const Combo = struct {
    buttons: []const Button,
    action: Action,
    /// What the buttons do by themselves, which they stop doing.
    silences: []const Action = &.{},
};

fn does(layer: Layer, button: Button, action: Action) Chord {
    return .{ .layer = layer, .button = button, .command = .{ .action = action } };
}

fn twice(layer: Layer, button: Button, action: Action) Chord {
    return .{ .layer = layer, .button = button, .command = .{ .action = action }, .twice = true };
}

/// What both layouts share. A button that `radio` doesn't list does what it does in
/// `flying`.
const shared = [_]Chord{
    does(.flying, .south, .fire_lasers),
    does(.flying, .east, .launch_missile),
    does(.flying, .dpad_left, .rotate_missiles_clockwise),
    does(.flying, .dpad_right, .rotate_missiles_anticlockwise),
    does(.flying, .dpad_up, .radar_ranges),
    does(.flying, .dpad_down, .countermeasures),
    // The Dreamcast has neither button: it jumps by itself, and has no radio menu.
    does(.flying, .right_stick, .jump_drive),
    does(.flying, .back, .comms_window),

    does(.targeting, .south, .target_nearest_enemy),
    does(.targeting, .east, .target_torpedo),
    does(.targeting, .north, .target_nearest_friendly),
    .{ .layer = .targeting, .button = .dpad_left, .command = .previous_page },
    .{ .layer = .targeting, .button = .dpad_right, .command = .next_page },
    .{ .layer = .targeting, .button = .dpad_up, .command = .previous_name },
    .{ .layer = .targeting, .button = .dpad_down, .command = .next_name },

    does(.systems, .south, .toggle_blindfire),
    does(.systems, .west, .gunnery_window),
    does(.systems, .east, .cloak_ship),
    does(.systems, .east, .ecm),
    does(.systems, .east, .spectral_shields),
    does(.systems, .dpad_up, .attack_my_target),
    does(.systems, .dpad_down, .help_me),
    .{ .layer = .systems, .button = .dpad_left, .command = .previous_camera },
    .{ .layer = .systems, .button = .dpad_right, .command = .next_camera },
    .{ .layer = .systems, .button = .left_trigger, .command = .strafe },

    .{ .layer = .radio, .button = .south, .command = .choose },
    .{ .layer = .radio, .button = .dpad_up, .command = .previous_choice },
    .{ .layer = .radio, .button = .dpad_down, .command = .next_choice },
    does(.radio, .east, .comms_window),
};

const dreamcast: Scheme = .{
    .chords = &(shared ++ [_]Chord{
        does(.flying, .left_trigger, .decelerate),
        does(.flying, .right_trigger, .accelerate),
        twice(.flying, .left_trigger, .reverse_thrust),
        twice(.flying, .right_trigger, .afterburners),
        twice(.targeting, .west, .target_under_reticule),
        .{ .layer = .systems, .button = .right_trigger, .command = .roll },
    }),
    .combos = &.{ eject, matchSpeed(&.{ .accelerate, .decelerate, .afterburners, .reverse_thrust }) },
};

const modern: Scheme = .{
    .chords = &(shared ++ [_]Chord{
        does(.flying, .left_trigger, .reverse_thrust),
        does(.flying, .right_trigger, .afterburners),
        does(.flying, .left_shoulder, .previous_enemy_target),
        does(.flying, .right_shoulder, .next_enemy_target),
        does(.flying, .right_stick_up, .accelerate),
        does(.flying, .right_stick_down, .decelerate),
        does(.flying, .left_stick, .target_under_reticule),

        does(.targeting, .left_shoulder, .previous_friendly_target),
        does(.targeting, .right_shoulder, .next_friendly_target),
        does(.targeting, .left_stick, .smart_target),
        does(.targeting, .right_stick, .primary_target),
        does(.targeting, .right_stick_up, .accelerate),
        does(.targeting, .right_stick_down, .decelerate),
        does(.targeting, .back, .objectives_window),

        does(.systems, .right_trigger, .shield_balancing),
        does(.systems, .left_shoulder, .permission_to_land),
        does(.systems, .right_shoulder, .full_guns),
        does(.systems, .left_stick, .damage_window),
        does(.systems, .right_stick, .synchronise_guns),
        does(.systems, .right_stick_up, .full_power_to_gunnery),
        does(.systems, .right_stick_left, .full_power_to_shields),
        does(.systems, .right_stick_right, .full_power_to_engines),
        does(.systems, .right_stick_down, .equalize_power),
        does(.systems, .back, .wing_status_window),
    }),
    .combos = &.{ eject, matchSpeed(&.{ .afterburners, .reverse_thrust }) },
};

const eject: Combo = .{ .buttons = &.{ .south, .east, .left_trigger, .right_trigger }, .action = .eject };

fn matchSpeed(silences: []const Action) Combo {
    return .{ .buttons = &.{ .left_trigger, .right_trigger }, .action = .match_speed, .silences = silences };
}

/// How soon a second press follows the first for a double tap, in milliseconds (the Dreamcast
/// prototype's `0x000429A4`).
const double_tap = 300;

/// How long X or Y is held before its menu shows, in milliseconds (the Dreamcast version's
/// `0x00084D50`).
const menu_delay = 150;

/// A button held in the targeting menu counts as pressed again after `first_repeat` milliseconds, and
/// then every `next_repeat` (the Dreamcast version's `0x00042C14`). Before each, it counts as up for
/// `repeat_gap`, so that a new press is seen.
const first_repeat = 400;
const next_repeat = 150;
const repeat_gap = 50;

/// Whether a button held for `held` milliseconds counts as down, as it repeats.
fn repeats(held: u64) bool {
    if (held < first_repeat - repeat_gap) return true;
    return (held - (first_repeat - repeat_gap)) % next_repeat >= repeat_gap;
}

/// The views the camera's buttons go round.
const cameras = [_]Action{ .cockpit_camera, .external_camera, .target_camera, .flyby_camera, .missile_camera };

/// How far the left stick goes before it strafes, of its 1000.
const strafe_at = 400;

const Actions = std.EnumSet(Action);

/// The menus' buttons held, or latched.
pub const Choices = struct {
    next: bool = false,
    previous: bool = false,
    choose: bool = false,
    next_page: bool = false,
    previous_page: bool = false,
    next_name: bool = false,
    previous_name: bool = false,
};

pub const State = struct {
    /// Whether the radio's menu is open, which takes some of the buttons.
    radio_open: bool = false,
    layer: Layer = .flying,
    /// When `layer` began.
    layer_from: u64 = 0,
    /// The time, in milliseconds, which the double taps go by.
    now: u64 = 0,
    /// How each button went down, whose meaning it keeps until it comes up.
    presses: [JoystickState.max_buttons]?Press = @splat(null),
    /// When each button last went down, or null once that was a double tap.
    pressed_at: [JoystickState.max_buttons]?u64 = @splat(null),
    /// Where the camera's buttons are in `cameras`.
    camera: usize = 0,
    actions: Actions = .empty,
    choices: Choices = .{},
    /// The presses this side has taken, and the other side (`input.Keyboard.taken`).
    latched: Latches = .{},
    taken: Latches = .{},

    const Press = struct { layer: Layer, twice: bool, at: u64 };

    pub const Latches = struct {
        actions: Actions = .empty,
        choices: Choices = .{},

        /// Lets go of what is up.
        fn keep(latches: *Latches, state: *const State) void {
            latches.actions.setIntersection(state.actions);
            inline for (@typeInfo(Choices).@"struct".field_names) |name| {
                if (!@field(state.choices, name)) @field(latches.choices, name) = false;
            }
        }
    };

    /// Works out what the buttons in `read` do by `scheme`, and takes from it the D-pad, which would
    /// glance to the sides, and the sticks where they do something else than steer.
    pub fn update(state: *State, scheme: *const Scheme, read: *JoystickState) void {
        read.pov = @splat(JoystickState.centred);
        state.actions = .empty;
        state.choices = .{};
        const layer = state.layerNow(read);
        if (layer != state.layer) state.layer_from = state.now;
        state.layer = layer;
        var strafing = false;
        var rolling = false;
        for (&state.presses, read.buttons, 0..) |*press, value, number| {
            if (value == 0) {
                press.* = null;
                continue;
            }
            const button: Button = @fromBackingInt(@as(u5, @intCast(number)));
            const fresh = press.* == null;
            const how = press.* orelse state.pressOf(scheme, button);
            press.* = how;
            for (scheme.chords) |chord| {
                if (chord.button != button or chord.layer != how.layer or chord.twice != how.twice) continue;
                switch (chord.command) {
                    .action => |action| state.actions.insert(action),
                    .strafe => strafing = true,
                    .roll => rolling = true,
                    .next_camera, .previous_camera => {
                        if (fresh) state.camera = (state.camera + if (chord.command == .next_camera) 1 else cameras.len - 1) % cameras.len;
                        state.actions.insert(cameras[state.camera]);
                    },
                    .next_choice => state.choices.next = true,
                    .previous_choice => state.choices.previous = true,
                    .choose => state.choices.choose = true,
                    inline .next_page, .previous_page, .next_name, .previous_name => |_, name| @field(state.choices, @tagName(name)) = repeats(state.now -| how.at),
                }
            }
        }
        if (state.layer != .systems) for (scheme.combos) |combo| {
            if (!allDown(read, combo.buttons)) continue;
            for (combo.silences) |action| state.actions.remove(action);
            state.actions.insert(combo.action);
        };
        // The second stick rolls only where the layout throttles with it, and not in a layer that
        // gives its directions something else to do.
        if (!uses(scheme, state.layer, .right_stick_up, .accelerate)) read.rz = 0;
        if (strafing) {
            state.actions.setPresent(.strafe_left, read.x < -strafe_at);
            state.actions.setPresent(.strafe_right, read.x > strafe_at);
            read.x = 0;
            read.y = 0;
        } else if (rolling) {
            read.rz = read.x;
            read.x = 0;
        }
    }

    /// How `button` goes down now: in which layer, and whether as a double tap, where the layout has
    /// one for it.
    fn pressOf(state: *State, scheme: *const Scheme, button: Button) Press {
        const number = @backingInt(button);
        const layer = if (state.layer == .radio and !has(scheme, .radio, button, false)) .flying else state.layer;
        const soon = if (state.pressed_at[number]) |last| state.now -| last < double_tap else false;
        const second = soon and has(scheme, layer, button, true);
        state.pressed_at[number] = if (second) null else state.now;
        return .{ .layer = layer, .twice = second, .at = state.now };
    }

    pub fn freeLatches(state: *State) void {
        state.latched.keep(state);
        state.taken.keep(state);
    }

    /// What the face buttons are for: X and Y change it while held, the first one pressed.
    fn layerNow(state: *const State, read: *const JoystickState) Layer {
        switch (state.layer) {
            .targeting => if (isDown(read, .west)) return .targeting,
            .systems => if (isDown(read, .north)) return .systems,
            .flying, .radio => {},
        }
        if (startsNow(state, read, .west)) return .targeting;
        if (startsNow(state, read, .north)) return .systems;
        return if (state.radio_open) .radio else .flying;
    }

    fn startsNow(state: *const State, read: *const JoystickState, button: Button) bool {
        return isDown(read, button) and state.presses[@backingInt(button)] == null;
    }

    /// Whether `action`'s buttons are down; with `once`, each press counts once.
    pub fn active(state: *State, action: Action, once: bool) bool {
        if (!state.actions.contains(action)) return false;
        if (!once) return true;
        if (state.latched.actions.contains(action) or state.taken.actions.contains(action)) return false;
        state.latched.actions.insert(action);
        return true;
    }

    /// The layer whose menu shows, once its button has been held for `menu_delay`.
    pub fn menu(state: *const State) ?Layer {
        return switch (state.layer) {
            .flying, .radio => null,
            .targeting, .systems => |layer| if (state.now -| state.layer_from >= menu_delay) layer else null,
        };
    }

    /// Whether the button for `command` in the menu of `layer` is held.
    pub fn held(state: *const State, scheme: *const Scheme, layer: Layer, command: Command) bool {
        const button = buttonFor(scheme, layer, command) orelse return false;
        const press = state.presses[@backingInt(button)] orelse return false;
        return press.layer == layer;
    }

    /// Whether a menu's button `which` was pressed, once for each press.
    pub fn chose(state: *State, comptime which: @EnumLiteral()) bool {
        const name = @tagName(which);
        if (!@field(state.choices, name) or @field(state.latched.choices, name) or @field(state.taken.choices, name)) return false;
        @field(state.latched.choices, name) = true;
        return true;
    }
};

/// Whether `scheme` has something for a press of `button` in `layer`.
fn has(scheme: *const Scheme, layer: Layer, button: Button, double: bool) bool {
    for (scheme.chords) |chord| {
        if (chord.layer == layer and chord.button == button and chord.twice == double) return true;
    }
    return false;
}

/// The button that `command` is on in `layer`.
pub fn buttonFor(scheme: *const Scheme, layer: Layer, command: Command) ?Button {
    for (scheme.chords) |chord| {
        if (chord.layer == layer and std.meta.eql(chord.command, command)) return chord.button;
    }
    return null;
}

fn uses(scheme: *const Scheme, layer: Layer, button: Button, action: Action) bool {
    const shown = if (layer == .radio) .flying else layer;
    for (scheme.chords) |chord| {
        if (chord.layer == shown and chord.button == button) return std.meta.eql(chord.command, .{ .action = action });
    }
    return false;
}

fn isDown(read: *const JoystickState, button: Button) bool {
    return read.buttons[@backingInt(button)] != 0;
}

fn allDown(read: *const JoystickState, buttons: []const Button) bool {
    for (buttons) |button| if (!isDown(read, button)) return false;
    return true;
}

/// The buttons that do `action`, as `WaitForKey`'s prompt names them.
pub fn chordOf(scheme: *const Scheme, action: Action) Chord {
    for (scheme.chords) |chord| switch (chord.command) {
        .action => |found| if (found == action) return chord,
        else => {},
    };
    return stand_in;
}

/// The button that a mission waiting for an action the layout lacks takes, so that it goes on.
const stand_in: Chord = does(.flying, .back, .comms_window);

/// Whether the buttons for `action` are held, as `WaitForKey` asks.
pub fn heldFor(state: *const State, scheme: *const Scheme, action: Action) bool {
    return state.actions.contains(action) or state.actions.contains(chordOf(scheme, action).command.action);
}

/// Print with `{f}`: the chord's buttons by their names, such as `X + A`.
pub const ChordName = struct {
    chord: Chord,

    pub fn format(name: ChordName, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (name.chord.layer) {
            .flying, .radio => {},
            .targeting => try writer.print("{s} + ", .{buttonName(.west)}),
            .systems => try writer.print("{s} + ", .{buttonName(.north)}),
        }
        try writer.writeAll(buttonName(name.chord.button));
        if (name.chord.twice) try writer.writeAll(" x2");
    }
};

/// What is printed on a button: the Switch's own names there, and an Xbox gamepad's elsewhere.
pub fn buttonName(button: Button) []const u8 {
    const nintendo = @import("builtin").target.os.tag == .@"switch";
    return switch (button) {
        .south => if (nintendo) "B" else "A",
        .east => if (nintendo) "A" else "B",
        .west => if (nintendo) "Y" else "X",
        .north => if (nintendo) "X" else "Y",
        .back => if (nintendo) "MINUS" else "BACK",
        .start => if (nintendo) "PLUS" else "START",
        .left_shoulder => if (nintendo) "L" else "LB",
        .right_shoulder => if (nintendo) "R" else "RB",
        .left_trigger => if (nintendo) "ZL" else "LT",
        .right_trigger => if (nintendo) "ZR" else "RT",
        .left_stick => "LS",
        .right_stick => "RS",
        .dpad_up => "UP",
        .dpad_down => "DOWN",
        .dpad_left => "LEFT",
        .dpad_right => "RIGHT",
        .right_stick_up => "RS UP",
        .right_stick_down => "RS DOWN",
        .right_stick_left => "RS LEFT",
        .right_stick_right => "RS RIGHT",
        else => @tagName(button),
    };
}

fn holding(buttons: []const Button) JoystickState {
    var read = std.mem.zeroes(JoystickState);
    for (buttons) |button| read.buttons[@backingInt(button)] = JoystickState.pressed;
    return read;
}

test "X and Y give the face buttons other actions" {
    var state: State = .{};
    var read = holding(&.{.south});
    state.update(&modern, &read);
    try std.testing.expect(state.active(.fire_lasers, false));

    // The guns go on firing as X goes down, and A aims only once pressed again.
    read = holding(&.{ .south, .west });
    state.update(&modern, &read);
    try std.testing.expect(state.active(.fire_lasers, false));
    try std.testing.expect(!state.active(.target_nearest_enemy, true));
    read = holding(&.{.west});
    state.update(&modern, &read);
    read = holding(&.{ .south, .west });
    state.update(&modern, &read);
    try std.testing.expect(!state.active(.fire_lasers, false));
    try std.testing.expect(state.active(.target_nearest_enemy, true));
    try std.testing.expect(!state.active(.target_nearest_enemy, true));

    // Y under X is the nearest friend, and doesn't open its own layer when X comes up.
    read = holding(&.{ .north, .west });
    state.update(&modern, &read);
    try std.testing.expect(state.active(.target_nearest_friendly, true));
    read = holding(&.{.north});
    state.update(&modern, &read);
    try std.testing.expectEqual(Layer.flying, state.layer);
}

test "a press counts once on both sides" {
    var state: State = .{};
    var read = holding(&.{.east});
    state.update(&modern, &read);
    state.taken.actions.insert(.launch_missile);
    state.freeLatches();
    try std.testing.expect(!state.active(.launch_missile, true));
    read = holding(&.{});
    state.update(&modern, &read);
    state.freeLatches();
    read = holding(&.{.east});
    state.update(&modern, &read);
    try std.testing.expect(state.active(.launch_missile, true));
}

test "the triggers together, and ejecting" {
    var state: State = .{};
    var read = holding(&.{.right_trigger});
    state.update(&modern, &read);
    try std.testing.expect(state.active(.afterburners, false));
    read = holding(&.{ .right_trigger, .left_trigger });
    state.update(&modern, &read);
    try std.testing.expect(!state.active(.afterburners, false) and !state.active(.reverse_thrust, false));
    try std.testing.expect(state.active(.match_speed, true));
    try std.testing.expect(!state.active(.eject, true));
    read = holding(eject.buttons);
    state.update(&modern, &read);
    try std.testing.expect(state.active(.eject, true));
}

test "the left stick strafes with Y and the left trigger" {
    var state: State = .{};
    var read = holding(&.{.north});
    state.update(&modern, &read);
    read = holding(&.{ .north, .left_trigger });
    read.x = -900;
    read.rz = 500;
    state.update(&modern, &read);
    try std.testing.expect(state.active(.strafe_left, false) and !state.active(.strafe_right, false));
    try std.testing.expectEqual(0, read.x);
    try std.testing.expectEqual(0, read.rz);
}

test "the cameras go round" {
    var state: State = .{};
    var read = holding(&.{.north});
    state.update(&modern, &read);
    read = holding(&.{ .north, .dpad_right });
    state.update(&modern, &read);
    state.update(&modern, &read);
    try std.testing.expect(state.active(.external_camera, true));
    read = holding(&.{.north});
    state.update(&modern, &read);
    read = holding(&.{ .north, .dpad_left });
    state.update(&modern, &read);
    try std.testing.expect(state.active(.cockpit_camera, true));
}

test "the radio's menu takes the D-pad and A, and leaves the throttle" {
    var state: State = .{ .radio_open = true };
    var read = holding(&.{ .dpad_down, .right_stick_up });
    state.update(&modern, &read);
    try std.testing.expect(state.chose(.next));
    try std.testing.expect(!state.chose(.next));
    try std.testing.expect(!state.active(.countermeasures, true));
    try std.testing.expect(state.active(.accelerate, false));
}

test "WaitForKey takes the action's buttons, or Back for one without any" {
    var state: State = .{};
    var read = holding(&.{.back});
    state.update(&modern, &read);
    try std.testing.expect(heldFor(&state, &modern, .key_config));
    try std.testing.expect(!heldFor(&state, &modern, .fire_lasers));
    var buffer: [64]u8 = undefined;
    if (@import("builtin").target.os.tag != .@"switch") {
        try std.testing.expectEqualStrings("X + A", try std.mem.print(&buffer, "{f}", .{ChordName{ .chord = chordOf(&modern, .target_nearest_enemy) }}));
    }
}

test "the Dreamcast layout's double taps and its roll" {
    var state: State = .{ .now = 1000 };
    var read = holding(&.{.right_trigger});
    state.update(&dreamcast, &read);
    try std.testing.expect(state.active(.accelerate, false));
    read = holding(&.{});
    state.update(&dreamcast, &read);
    state.now += 200;
    read = holding(&.{.right_trigger});
    state.update(&dreamcast, &read);
    try std.testing.expect(state.active(.afterburners, false) and !state.active(.accelerate, false));
    // A third quick press is not another double tap.
    read = holding(&.{});
    state.update(&dreamcast, &read);
    state.now += 200;
    read = holding(&.{.right_trigger});
    state.update(&dreamcast, &read);
    try std.testing.expect(!state.active(.afterburners, false));

    read = holding(&.{.north});
    state.update(&dreamcast, &read);
    read = holding(&.{ .north, .right_trigger });
    read.x = 700;
    state.update(&dreamcast, &read);
    try std.testing.expectEqual(700, read.rz);
    try std.testing.expectEqual(0, read.x);
}

test "the second stick rolls in the modern layout alone" {
    for ([_]struct { *const Scheme, i32 }{ .{ &modern, 500 }, .{ &dreamcast, 0 } }) |case| {
        var state: State = .{};
        var read = holding(&.{});
        read.rz = 500;
        state.update(case[0], &read);
        try std.testing.expectEqual(case[1], read.rz);
    }
}

test "the menu of X shows once it is held, and its D-pad turns the pages" {
    var state: State = .{ .now = 1000 };
    var read = holding(&.{.west});
    state.update(&modern, &read);
    try std.testing.expectEqual(null, state.menu());
    state.now += menu_delay;
    read = holding(&.{ .west, .dpad_right });
    state.update(&modern, &read);
    try std.testing.expectEqual(Layer.targeting, state.menu());
    try std.testing.expect(state.held(&modern, .targeting, .next_page) and !state.held(&modern, .targeting, .previous_page));
    try std.testing.expect(state.chose(.next_page) and !state.chose(.next_page));
}

test repeats {
    var presses: usize = 0;
    var down = false;
    for (0..701) |held| {
        const now = repeats(held);
        if (now and !down) presses += 1;
        down = now;
    }
    // At 0, 400, 550 and 700 milliseconds.
    try std.testing.expectEqual(4, presses);
}
