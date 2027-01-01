//! The list of what a gamepad's buttons do while X or Y is held, added by OpenReliant: the Dreamcast
//! version shows a picture of its controller there. It shows in the layouts with layers
//! (`input.pads`).

const std = @import("std");

const hud = @import("../hud.zig");
const input = @import("../../input.zig");
const pads = input.pads;

/// Where the list stands from the middle of the screen's left edge, how far apart its lines are, and
/// how far the actions stand from the buttons, in the display's own pixels.
const across = 8;
const line_height = 12;
const action_across = 62;

pub fn draw(pen: hud.Pen, devices: ?*const input.Devices) hud.Error!void {
    const known = devices orelse return;
    const scheme = known.scheme() orelse return;
    const layer = known.pad.listed() orelse return;
    var lines: i32 = 0;
    for (scheme.chords) |chord| lines += @intFromBool(chord.layer == layer);
    var down = -@divTrunc(lines * line_height, 2);
    for (scheme.chords) |chord| {
        if (chord.layer != layer) continue;
        _ = try pen.textIn(pen.font, pen.placed(.{ across, down }, 0, 0.5), pads.buttonName(chord.button), .left);
        _ = try pen.textIn(pen.font, pen.placed(.{ across + action_across, down }, 0, 0.5), words(chord.command, pen, known), .left);
        down += line_height;
    }
}

fn words(command: pads.Command, pen: hud.Pen, devices: *const input.Devices) []const u8 {
    return switch (command) {
        .action => |action| pen.strings.string(devices.bindings.get(action).string) orelse "",
        .strafe => "STRAFE",
        .roll => "ROLL",
        .next_camera => "NEXT VIEW",
        .previous_camera => "PREVIOUS VIEW",
        .next_choice, .previous_choice, .choose => "",
    };
}
