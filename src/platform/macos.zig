//! What the platform layer does for macOS around SDL: what it asks of AppKit, and of Core Audio.

const std = @import("std");
const assert = std.debug.assert;

extern "objc" fn objc_getClass(name: [*:0]const u8) ?*anyopaque;
extern "objc" fn sel_registerName(name: [*:0]const u8) *anyopaque;
extern "objc" fn objc_msgSend() void;
extern "objc" fn objc_autoreleasePoolPush() ?*anyopaque;
extern "objc" fn objc_autoreleasePoolPop(pool: ?*anyopaque) void;
extern "c" fn CGEventCreateKeyboardEvent(source: ?*anyopaque, key: u16, down: bool) ?*anyopaque;
extern "c" fn CGEventSetFlags(event: ?*anyopaque, flags: EventFlags) void;
extern "c" fn CFRelease(object: ?*anyopaque) void;

const Id = ?*anyopaque;
const Sel = *anyopaque;

/// Objective-C messages, each sent through `objc_msgSend` cast to the method's own signature.
const send = struct {
    fn object(receiver: Id, selector: [*:0]const u8) Id {
        const f: *const fn (Id, Sel) callconv(.c) Id = @ptrCast(&objc_msgSend);
        return f(receiver, sel_registerName(selector));
    }
    fn number(receiver: Id, selector: [*:0]const u8) f64 {
        const f: *const fn (Id, Sel) callconv(.c) f64 = @ptrCast(&objc_msgSend);
        return f(receiver, sel_registerName(selector));
    }
    fn string(text: [*:0]const u8) Id {
        const f: *const fn (Id, Sel, [*:0]const u8) callconv(.c) Id = @ptrCast(&objc_msgSend);
        return f(objc_getClass("NSString"), sel_registerName("stringWithUTF8String:"), text);
    }
    fn yes() Id {
        const f: *const fn (Id, Sel, bool) callconv(.c) Id = @ptrCast(&objc_msgSend);
        return f(objc_getClass("NSNumber"), sel_registerName("numberWithBool:"), true);
    }
    fn pair(value: Id, key: Id) Id {
        const f: *const fn (Id, Sel, Id, Id) callconv(.c) Id = @ptrCast(&objc_msgSend);
        return f(objc_getClass("NSDictionary"), sel_registerName("dictionaryWithObject:forKey:"), value, key);
    }
    fn register(defaults: Id, dictionary: Id) void {
        const f: *const fn (Id, Sel, Id) callconv(.c) void = @ptrCast(&objc_msgSend);
        f(defaults, sel_registerName("registerDefaults:"), dictionary);
    }
    fn fromCGEvent(event: ?*anyopaque) Id {
        const f: *const fn (Id, Sel, ?*anyopaque) callconv(.c) Id = @ptrCast(&objc_msgSend);
        return f(objc_getClass("NSEvent"), sel_registerName("eventWithCGEvent:"), event);
    }
    fn sendEvent(application: Id, event: Id) void {
        const f: *const fn (Id, Sel, Id) callconv(.c) void = @ptrCast(&objc_msgSend);
        f(application, sel_registerName("sendEvent:"), event);
    }
};

/// Keeps AppKit from restoring the windows of an earlier run, for this run only
/// (`ApplePersistenceIgnoreState` in the registration domain). SDL registers the same only once the
/// application is active, and until then AppKit, handling the launch, can spend seconds looking
/// for state to restore.
pub fn ignoreSavedState() void {
    const defaults = send.object(objc_getClass("NSUserDefaults"), "standardUserDefaults") orelse return;
    send.register(defaults, send.pair(send.yes(), send.string("ApplePersistenceIgnoreState")));
}

/// How many times as bright as white a screen goes: now, and at most. macOS gives more as a window
/// shows its extended range, and less as the screen's brightness rises.
pub const Headroom = struct { now: f32, most: f32 };

/// The headroom of the screen that `window`, an `NSWindow`, is on.
pub fn headroom(window: ?*anyopaque) ?Headroom {
    const screen = send.object(window orelse return null, "screen") orelse return null;
    return .{
        .now = @floatCast(send.number(screen, "maximumExtendedDynamicRangeColorComponentValue")),
        .most = @floatCast(send.number(screen, "maximumPotentialExtendedDynamicRangeColorComponentValue")),
    };
}

/// Core Graphics' `CGEventFlags`: the modifier keys held for an event.
const EventFlags = packed struct(u64) {
    /// The keys' sides and the flags that aren't modifiers.
    _others: u16 = 0,
    alpha_shift: bool = false,
    shift: bool = false,
    control: bool = false,
    alternate: bool = false,
    command: bool = false,
    /// The numeric keypad, Help, Fn and the bits not used.
    _rest: u43 = 0,
};

comptime {
    // `kCGEventFlagMaskShift` and `kCGEventFlagMaskCommand`.
    assert(@as(u64, @bitCast(EventFlags{ .shift = true })) == 0x20000);
    assert(@as(u64, @bitCast(EventFlags{ .command = true })) == 0x100000);
}

/// Has AppKit fill in the menu bar's menus as the window opens, rather than at the first key
/// pressed in the game. AppKit fills in a menu the first time it looks through it for a key's
/// shortcut, which it does for every key pressed: the Apple menu, the Window menu's items for
/// moving and resizing windows, whose symbols it loads, and the Services menu, whose services it
/// reads from their bundles. That takes long enough to hold up the frame of the first key pressed
/// in flight. F19 going down and up, alone and with every modifier held, has AppKit look through
/// them all, since no menu item takes it. The key events are made from Core Graphics events, as the
/// keyboard's are, since AppKit fills in its menus only for those. SDL passes on F19 pressed and
/// released, which leaves the game's keys as they were.
pub fn fillMenus() void {
    const pool = objc_autoreleasePoolPush();
    defer objc_autoreleasePoolPop(pool);
    const application = send.object(objc_getClass("NSApplication"), "sharedApplication") orelse return;
    // `kVK_F19`.
    const f19_code = 80;
    const every_modifier: EventFlags = .{ .shift = true, .control = true, .alternate = true, .command = true };
    for ([_]EventFlags{ .{}, every_modifier }) |modifiers| {
        for ([_]bool{ true, false }) |down| {
            const made = CGEventCreateKeyboardEvent(null, f19_code, down) orelse continue;
            defer CFRelease(made);
            CGEventSetFlags(made, modifiers);
            send.sendEvent(application, send.fromCGEvent(made));
        }
    }
}

/// Core Audio's `AudioObjectPropertyAddress`.
const AudioObjectPropertyAddress = extern struct {
    selector: u32,
    scope: u32,
    element: u32,

    comptime {
        std.debug.assert(@offsetOf(AudioObjectPropertyAddress, "element") == 8);
        std.debug.assert(@sizeOf(AudioObjectPropertyAddress) == 12);
    }
};

extern "c" fn AudioObjectGetPropertyData(object: u32, address: *const AudioObjectPropertyAddress, qualifier_size: u32, qualifier: ?*const anyopaque, size: *u32, data: *anyopaque) i32;

/// A Core Audio four-character code.
fn code(comptime text: *const [4]u8) u32 {
    return std.mem.readInt(u32, text, .big);
}

/// A 32-bit property of a Core Audio object, or null where it has none.
fn property(object: u32, selector: u32, scope: u32) ?u32 {
    const address: AudioObjectPropertyAddress = .{ .selector = selector, .scope = scope, .element = 0 };
    var value: u32 = 0;
    var size: u32 = @sizeOf(u32);
    if (AudioObjectGetPropertyData(object, &address, 0, null, &size, &value) != 0) return null;
    return value;
}

/// Whether the default output is headphones: wired ones on the built-in output, whose data source
/// says so (`kIOAudioOutputPortSubTypeHeadphones`), or a Bluetooth device, which on a Mac is nearly
/// always a pair of headphones.
pub fn outputIsHeadphones() bool {
    const system_object = 1;
    const global = code("glob");
    const device = property(system_object, code("dOut"), global) orelse return false;
    if (property(device, code("tran"), global)) |transport| {
        if (transport == code("blue") or transport == code("blea")) return true;
    }
    return property(device, code("ssrc"), code("outp")) == code("hdpn");
}
