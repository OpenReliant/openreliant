//! The game type chooser between the multiplayer browser and a host's lobby.
const std = @import("std");
const canvas_module = @import("../canvas.zig");
const ui = @import("../../../ui.zig");
const Area = ui.layout.Area;
const dialog = @import("../dialog.zig");
const skin = @import("../skin.zig");
const hud = @import("../../hud.zig");
const input = @import("../../../input.zig");
const HostChoice = @This();

pub const Kind = enum { deathmatch, cooperative };
const Action = enum { deathmatch, cooperative, cancel };
const deathmatch: Area = .{ .x = 329, .y = 239, .width = 153, .height = 20 };
const cooperative: Area = .{ .x = 158, .y = 239, .width = 153, .height = 20 };
const cancel: Area = .{ .x = 270, .y = 274, .width = 100, .height = 20 };
const heading: ui.text.Ref = .stringOr(0x139, "GAME TYPE");
const coop_label: ui.text.Ref = .stringOr(0x13D, "CO-OP");
const deathmatch_label: ui.text.Ref = .stringOr(0x13E, "DEATHMATCH");
const cancel_label: ui.text.Ref = .stringOr(0xF7, "BACK");

pub const help = [_]@import("../../itac/tooltips.zig").Tooltip{
    .{ .rect = .of(cooperative), .string = 0x587, .fallback = "Host a co-op game." },
    .{ .rect = .of(deathmatch), .string = 0x588, .fallback = "Host a deathmatch game." },
};

hover: ?Action = null,

pub fn navigate(choice: *HostChoice, focus: input.navigation.Focus) ?Action {
    choice.hover = focus.choose(Action, choice.hover, &.{ .cooperative, .deathmatch, .cancel });
    return if (focus.action == .back) .cancel else if (focus.action == .accept) choice.hover else null;
}

pub fn frame(choice: *HostChoice, pointer: canvas_module.Pointer, keys: *input.Keyboard) ?Action {
    choice.hover = if (deathmatch.holds(pointer.at)) .deathmatch else if (cooperative.holds(pointer.at)) .cooperative else if (cancel.holds(pointer.at)) .cancel else null;
    if (keys.pressed(input.scan.escape, .none, true)) return .cancel;
    if (keys.pressed(@backingInt(input.Key.enter), .none, true) or keys.pressed(@backingInt(input.Key.keypad_enter), .none, true)) return .deathmatch;
    return if (pointer.down) choice.hover else null;
}

pub fn draw(choice: HostChoice, canvas: canvas_module.Canvas, art: *hud.Art, dialog_art: *hud.Art) canvas_module.Error!void {
    try skin.paintItem(canvas, dialog_art, dialog.box, false);
    const painter: skin.Painter = .{ .canvas = canvas, .art = art };
    const surface = painter.surface();
    const source = canvas.strings.source();
    try surface.text(.large, .{ 320, 203 }, source.words(heading), .bright, .centre);
    try skin.button(cooperative).paint(surface, source.words(coop_label), true, choice.hover == .cooperative);
    try skin.button(deathmatch).paint(surface, source.words(deathmatch_label), true, choice.hover == .deathmatch);
    try skin.button(cancel).paint(surface, source.words(cancel_label), true, choice.hover == .cancel);
}

test "the host chooser selects either game type" {
    var keys: input.Keyboard = .{};
    var choice: HostChoice = .{};
    try std.testing.expectEqual(.cooperative, choice.frame(.{ .at = cooperative.middle(), .down = true }, &keys).?);
    try std.testing.expectEqual(.deathmatch, choice.frame(.{ .at = deathmatch.middle(), .down = true }, &keys).?);
    try std.testing.expectEqual(.cancel, choice.frame(.{ .at = cancel.middle(), .down = true }, &keys).?);
}
