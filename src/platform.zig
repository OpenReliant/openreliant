//! The platform OpenReliant runs on, in place of Win32 and DirectX: SDL3. Nothing here is the
//! game's; the game's code in `openreliant` reaches the platform only through what this exposes.

const std = @import("std");

pub const audio = @import("platform/audio.zig");
pub const cache_file = @import("platform/cache_file.zig");
pub const fonts = @import("platform/fonts.zig");
pub const gpu = @import("platform/gpu.zig");
pub const joystick = @import("platform/joystick.zig");
pub const keyboard = @import("platform/keyboard.zig");
pub const link = @import("platform/link.zig");
pub const logs = @import("platform/logs.zig");
pub const shader_cache = @import("platform/shader_cache.zig");
pub const shader_compiler = @import("platform/shader_compiler.zig");
pub const menu_pad = @import("platform/menu_pad.zig");
pub const memory = @import("platform/memory.zig");
pub const texture_cache = @import("platform/texture_cache.zig");
pub const texture_compressor = @import("platform/texture_compressor.zig");
pub const video = @import("platform/video.zig");
pub const window = @import("platform/window.zig");

test {
    std.testing.refAllDecls(@This());
}
