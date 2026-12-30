//! The front end's dialog asking YES or NO (`interface_confirm`, `0x0042AA80`), which QUIT and the
//! screens' other questions put up over a screen.

const std = @import("std");
const Focus = @import("../../input/navigation.zig").Focus;

const hud = @import("../hud.zig");
const ui = @import("../../ui.zig");
const Sheet = ui.sheet.Sheet;
const Item = ui.sheet.Item;
const Label = ui.sheet.Label;
const canvas_module = @import("canvas.zig");
const tables = @import("tables.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const skin = @import("skin.zig");

/// The dialog's shapes (`dialog_shapes`): its box in the second palette's colours, and its buttons,
/// lit under the pointer, in the first's. The shapes and places below come from
/// `interface_confirm_draw`.
pub const shapes_name = "quit.spr";
const button_shapes: ui.skin.Lit = .{ .off = 3, .lit = 4 };

/// The dialog's box, which every dialog draws first.
pub const box: Item = .{ .shape = .{ .index = 6, .at = .{ 0x72, 0xB1 } } };

/// A button of a dialog where `rect` has it, with its label in the large font.
fn button(rect: canvas_module.Rect, label: Label) Item {
    return .button(button_shapes, rect.area(), .{ rect.x, rect.y }, label.in(.large));
}

/// How a dialog's words are laid out: centred on their point, in lines 400 wide, 14 apart, at
/// most 10.
const message_lines: ui.draw.Lines = .{ .width = 400, .height = 14, .most = 10 };

/// The question up, and how it has been answered.
pub const Confirm = struct {
    /// The question: a string (`dialog_message`), or words a screen puts together, as the controls
    /// screen's conflict writes them into `dialog_text` and asks with `interface_confirm(-1)`.
    message: ui.text.Ref,
    /// The button under the pointer (`dialog_button`).
    under: ?Answer = null,
    /// The answer given, which holds until the pointer's button comes up.
    answer: ?bool = null,

    pub const Answer = enum { yes, no };

    /// YES and NO (`dialog_buttons`, `0x004E5CB8`), with their labels against them.
    pub const sheet: Sheet(Answer) = .init(.{
        .yes = button(tables.dialog_buttons[0], .string(0x28F, .{ 0x11A, 0x107 }, .right)),
        .no = button(tables.dialog_buttons[1], .string(0x290, .{ 0x162, 0x107 }, .left)),
    });

    /// The question, centred on its point in the large font.
    fn question(confirm: Confirm) Label {
        const label: Label = .{ .ref = confirm.message, .at = .{ 0x140, 0xD0 }, .alignment = .centre, .font = .large };
        return label.wrapped(message_lines);
    }

    pub fn respond(confirm: *Confirm, pointer: Pointer, escaped: bool, focus: ?Focus) ?bool {
        const f = focus orelse return confirm.frame(pointer, escaped);
        if (escaped or f.action == .back) return false;
        confirm.under = f.choose(Answer, confirm.under, &.{ .no, .yes });
        return if (f.action == .accept) confirm.under == .yes else null;
    }

    /// A pass of `interface_confirm`'s loop (`0x0042AA80`), `escaped` whether Escape went down
    /// since the last: Escape answers NO, a click on a button answers it, and the answer holds
    /// until the button comes up, when the dialog closes with it.
    pub fn frame(confirm: *Confirm, pointer: Pointer, escaped: bool) ?bool {
        if (confirm.answer) |answer| return if (pointer.down) null else answer;
        if (escaped) {
            confirm.answer = false;
            return confirm.frame(pointer, false);
        }
        confirm.under = sheet.itemAt(.full, pointer.at);
        if (confirm.under) |answer| if (pointer.down) {
            confirm.answer = answer == .yes;
        };
        return null;
    }

    /// `interface_confirm_draw` (`0x0042AB60`), over the screen's drawing while the dialog is up
    /// (`dialog_open`): the box, the buttons with the one under the pointer lit, the question, and
    /// YES and NO.
    pub fn draw(confirm: Confirm, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const source = canvas.strings.source();
        try box.paint(painter.surface(), source, false);
        try sheet.paintShapes(painter.surface(), .full, confirm.under);
        try confirm.question().paint(painter.surface(), source, false);
        try sheet.paintLabels(painter.surface(), source, .full, confirm.under);
    }
};

/// The box saying the game could not be saved (`save_error_dialog`, `0x0042A870`), which the saved
/// games screen puts up over itself as a save fails (`save_error_open`, `0x0052026C`): the dialog's
/// box, its OK button, lit under the pointer, the message, and OK's label.
pub const SaveError = struct {
    words: ?[]const u8 = null,
    /// Whether OK is under the pointer (`dialog_button`).
    under: bool = false,
    /// Set as OK is clicked or Escape pressed, until the pointer's button comes up.
    closing: bool = false,

    /// Its OK button (`0x0042A870`), which a click closes it by, with its label
    /// (`save_error_draw`, `0x0042A950`).
    pub const ok: Item = button(.{ .x = 310, .y = 269, .width = tables.dialog_buttons[0].width, .height = tables.dialog_buttons[0].height }, .string(0x316, .{ 360, 263 }, .right));

    /// What it says: `words`, or the game's own message, in the small font.
    fn message(shown: SaveError) Label {
        const label: Label = .{ .ref = if (shown.words) |words| .{ .words = words } else .{ .string = 0x561 }, .at = .{ 320, 180 }, .alignment = .centre };
        return label.wrapped(message_lines);
    }

    /// A pass of its loop: Escape, or a click on OK, closes it once the pointer's button comes up
    /// (`0x0042A91C`). A press held as it opens counts. Whether it has closed.
    pub fn frame(shown: *SaveError, pointer: Pointer, escaped: bool) bool {
        if (shown.closing) return !pointer.down;
        shown.under = ok.area.?.holds(pointer.at);
        if (escaped or (shown.under and pointer.down)) {
            shown.closing = true;
            return !pointer.down;
        }
        return false;
    }

    pub fn draw(shown: SaveError, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const source = canvas.strings.source();
        try box.paint(painter.surface(), source, false);
        try ok.paint(painter.surface(), source, shown.under);
        try shown.message().paint(painter.surface(), source, false);
    }
};

test SaveError {
    var shown: SaveError = .{};
    // A click off OK does nothing; on it, the box closes once the button comes up.
    try std.testing.expect(!shown.frame(.{ .at = .{ 10, 10 }, .down = true }, false));
    try std.testing.expect(!shown.frame(.{ .at = .{ 315, 275 }, .down = true }, false));
    try std.testing.expect(shown.under and shown.closing);
    try std.testing.expect(shown.frame(.{ .at = .{ 315, 275 } }, false));
    // Escape closes it at once where no button is down.
    shown = .{};
    try std.testing.expect(shown.frame(.{}, true));
}

test Confirm {
    var confirm: Confirm = .{ .message = .{ .string = 0x374 } };
    // Over nothing, nothing is answered.
    try std.testing.expectEqual(null, confirm.frame(.{ .at = .{ 10, 10 }, .down = true }, false));
    // A click on NO answers it once the button comes up.
    try std.testing.expectEqual(null, confirm.frame(.{ .at = .{ 340, 275 }, .down = true }, false));
    try std.testing.expectEqual(.no, confirm.under.?);
    try std.testing.expectEqual(null, confirm.frame(.{ .at = .{ 290, 275 }, .down = true }, false));
    try std.testing.expectEqual(false, confirm.frame(.{ .at = .{ 290, 275 } }, false));
    // YES, clicked, answers yes.
    confirm = .{ .message = .{ .string = 0x374 } };
    _ = confirm.frame(.{ .at = .{ 295, 275 }, .down = true }, false);
    try std.testing.expectEqual(true, confirm.frame(.{ .at = .{ 295, 275 } }, false));
    // Escape answers no.
    confirm = .{ .message = .{ .string = 0x374 } };
    try std.testing.expectEqual(false, confirm.frame(.{}, true));
}
