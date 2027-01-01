//! `std.Io` on the Nintendo Switch, over newlib and libnx (`horizon.c`): files and folders, clocks,
//! waiting, and tasks on threads of their own. There is no network here: those functions fail as
//! `std.Io.failing`'s do.

const std = @import("std");
const Alignment = std.mem.Alignment;
const Io = std.Io;
const Dir = Io.Dir;
const File = Io.File;

const gpa = std.heap.c_allocator;

/// The longest path the system takes, its 0 included.
pub const max_path = 1024;

const Path = [max_path]u8;

/// What `horizon.c` answers, negated, where a call fails.
const Code = enum(i64) {
    unexpected = 1,
    not_found,
    exists,
    not_dir,
    is_dir,
    access,
    no_space,
    read_only,
    not_empty,
    name_too_long,
    memory,
    too_many_files,
    input_output,
    busy,
    _,
};

const Found = extern struct {
    size: u64,
    modified: i64,
    directory: bool,
};

extern fn nx_open(path: [*:0]const u8, read: bool, write: bool, create: bool, truncate: bool, exclusive: bool) c_int;
extern fn nx_close(fd: c_int) void;
extern fn nx_read(fd: c_int, data: [*]u8, size: usize, offset: i64) i64;
extern fn nx_write(fd: c_int, data: [*]const u8, size: usize, offset: i64) i64;
extern fn nx_seek(fd: c_int, offset: i64, relative: bool) c_int;
extern fn nx_sync(fd: c_int) c_int;
extern fn nx_truncate(fd: c_int, length: i64) c_int;
extern fn nx_stat(path: [*:0]const u8, found: *Found) c_int;
extern fn nx_fstat(fd: c_int, found: *Found) c_int;
extern fn nx_list(path: [*:0]const u8, skip: usize, out: [*]u8, room: usize, count: *usize) c_int;
extern fn nx_mkdir(path: [*:0]const u8) c_int;
extern fn nx_unlink(path: [*:0]const u8) c_int;
extern fn nx_rmdir(path: [*:0]const u8) c_int;
extern fn nx_rename(from: [*:0]const u8, to: [*:0]const u8, replace: bool) c_int;
extern fn nx_cwd(out: [*]u8, room: usize) c_int;
extern fn nx_monotonic() i64;
extern fn nx_real() i64;
extern fn nx_sleep(nanoseconds: i64) void;
extern fn nx_random(out: [*]u8, size: usize) void;
extern fn nx_wait(address: *const u32, expected: u32, nanoseconds: i64) void;
extern fn nx_wake(address: *const u32, count: i32) void;
extern fn nx_thread_start(entry: *const fn (?*anyopaque) callconv(.c) void, argument: ?*anyopaque, stack: usize, game: bool) ?*Thread;
extern fn nx_thread_join(thread: *Thread) void;
extern fn nx_thread_detach(thread: *Thread) void;
extern fn nx_current_task() ?*Task;
extern fn nx_set_current_task(task: ?*Task) void;
extern fn nx_terminal(data: [*]const u8, size: usize) void;

/// One of the system's threads.
pub const Thread = opaque {
    /// Starts `entry` on a thread with `stack` bytes of stack: one of the game's own two, or a
    /// worker. Null where there is no thread left.
    pub fn start(entry: *const fn (?*anyopaque) callconv(.c) void, argument: ?*anyopaque, stack: usize, game: bool) ?*Thread {
        return nx_thread_start(entry, argument, stack, game);
    }

    pub const join = nx_thread_join;
    pub const detach = nx_thread_detach;
};

/// The folder the program starts in and the program's own path, which `setUp` finds.
var start_folder: []const u8 = "sdmc:/";
var program_path: []const u8 = "";

pub fn setUp(program: []const u8) void {
    const static = struct {
        var folder: Path = undefined;
    };
    if (nx_cwd(&static.folder, static.folder.len) == 0) start_folder = std.mem.sliceTo(&static.folder, 0);
    program_path = program;
}

const cwd_handle = -2;

pub fn cwd() Dir {
    return .{ .handle = cwd_handle };
}

pub const io: Io = .{ .userdata = null, .vtable = &vtable };

const vtable: Io.VTable = table: {
    var table = Io.failing.vtable.*;
    table.concurrent = concurrent;
    table.await = awaitTask;
    table.cancel = cancelTask;
    table.groupConcurrent = groupConcurrent;
    table.groupAwait = groupAwait;
    table.groupCancel = groupCancel;
    table.recancel = recancel;
    table.swapCancelProtection = swapCancelProtection;
    table.checkCancel = checkCancel;
    table.futexWait = futexWait;
    table.futexWaitUncancelable = futexWaitUncancelable;
    table.futexWake = futexWake;
    table.operate = operate;
    table.dirCreateDir = dirCreateDir;
    table.dirCreateDirPath = dirCreateDirPath;
    table.dirCreateDirPathOpen = dirCreateDirPathOpen;
    table.dirOpenDir = dirOpenDir;
    table.dirStatFile = dirStatFile;
    table.dirAccess = dirAccess;
    table.dirCreateFile = dirCreateFile;
    table.dirCreateFileAtomic = dirCreateFileAtomic;
    table.dirOpenFile = dirOpenFile;
    table.dirClose = dirClose;
    table.dirRead = dirRead;
    table.dirRealPath = dirRealPath;
    table.dirRealPathFile = dirRealPathFile;
    table.dirDeleteFile = dirDeleteFile;
    table.dirDeleteDir = dirDeleteDir;
    table.dirRename = dirRename;
    table.dirRenamePreserve = dirRenamePreserve;
    table.fileStat = fileStat;
    table.fileLength = fileLength;
    table.fileClose = fileClose;
    table.fileWritePositional = fileWritePositional;
    table.fileReadPositional = fileReadPositional;
    table.fileSeekBy = fileSeekBy;
    table.fileSeekTo = fileSeekTo;
    table.fileSync = fileSync;
    table.fileIsTty = fileIsTty;
    table.fileEnableAnsiEscapeCodes = fileEnableAnsiEscapeCodes;
    table.fileSupportsAnsiEscapeCodes = fileIsTty;
    table.fileSetLength = fileSetLength;
    table.processExecutablePath = processExecutablePath;
    table.processCurrentPath = processCurrentPath;
    table.lockStderr = lockStderr;
    table.tryLockStderr = tryLockStderr;
    table.unlockStderr = unlockStderr;
    table.now = now;
    table.clockResolution = clockResolution;
    table.sleep = sleep;
    table.random = random;
    table.randomSecure = randomSecure;
    break :table table;
};

/// The error of `Errors` that `answer` stands for, or error.Unexpected where the set has none.
fn failure(comptime Errors: type, answer: i64) Errors {
    const code: Code = @fromBackingInt(-answer);
    return switch (code) {
        .not_found => pick(Errors, "FileNotFound"),
        .exists => pick(Errors, "PathAlreadyExists"),
        .not_dir => pick(Errors, "NotDir"),
        .is_dir => pick(Errors, "IsDir"),
        .access => pick(Errors, "AccessDenied"),
        .no_space => pick(Errors, "NoSpaceLeft"),
        .read_only => pick(Errors, "ReadOnlyFileSystem"),
        .not_empty => pick(Errors, "DirNotEmpty"),
        .name_too_long => pick(Errors, "NameTooLong"),
        .memory => pick(Errors, "SystemResources"),
        .too_many_files => pick(Errors, "ProcessFdQuotaExceeded"),
        .input_output => pick(Errors, "InputOutput"),
        .busy => pick(Errors, "FileBusy"),
        .unexpected, _ => error.Unexpected,
    };
}

fn pick(comptime Errors: type, comptime name: []const u8) Errors {
    return if (comptime holds(Errors, name)) @field(Errors, name) else error.Unexpected;
}

fn holds(comptime Errors: type, comptime name: []const u8) bool {
    @setEvalBranchQuota(10_000);
    for (@typeInfo(Errors).error_set.error_names.?) |one| {
        if (std.mem.eql(u8, one, name)) return true;
    }
    return false;
}

fn check(comptime Errors: type, answer: i64) Errors!void {
    if (answer < 0) return failure(Errors, answer);
}

// Folders. The system opens files by their whole path, so an open folder is its path.

const Folders = struct {
    lock: Io.Mutex = .init,
    paths: [512]?[]const u8 = @splat(null),

    fn add(open: *Folders, path: []const u8) error{SystemResources}!Dir {
        const kept = gpa.dupe(u8, path) catch return error.SystemResources;
        open.lock.lockUncancelable(io);
        defer open.lock.unlock(io);
        for (&open.paths, 0..) |*slot, index| {
            if (slot.* != null) continue;
            slot.* = kept;
            return .{ .handle = @intCast(index) };
        }
        gpa.free(kept);
        return error.SystemResources;
    }

    fn remove(open: *Folders, dir: Dir) void {
        open.lock.lockUncancelable(io);
        defer open.lock.unlock(io);
        const slot = &open.paths[@intCast(dir.handle)];
        gpa.free(slot.*.?);
        slot.* = null;
    }

    fn pathOf(open: *Folders, dir: Dir) []const u8 {
        if (dir.handle == cwd_handle) return start_folder;
        open.lock.lockUncancelable(io);
        defer open.lock.unlock(io);
        return open.paths[@intCast(dir.handle)].?;
    }
};

var folders: Folders = .{};

/// The whole path of `sub_path` under `dir` in `buffer`, without `.`, `..` and empty names, which
/// the system's own paths don't take.
fn resolve(buffer: *Path, dir: Dir, sub_path: []const u8) error{ NameTooLong, BadPathName }![:0]const u8 {
    const device = std.mem.findScalar(u8, sub_path, ':');
    const whole = device != null or std.mem.startsWith(u8, sub_path, "/");
    const base = if (whole) "" else folders.pathOf(dir);
    const root = if (device) |end| sub_path[0 .. end + 1] else if (whole) "sdmc:" else base[0 .. (std.mem.findScalar(u8, base, ':') orelse return error.BadPathName) + 1];
    if (root.len + 1 >= buffer.len) return error.NameTooLong;
    @memcpy(buffer[0..root.len], root);
    var length = root.len;
    const parts = [2][]const u8{
        if (whole) "" else base[root.len..],
        if (device) |end| sub_path[end + 1 ..] else sub_path,
    };
    for (parts) |part| {
        var names = std.mem.tokenizeScalar(u8, part, '/');
        while (names.next()) |name| {
            if (std.mem.eql(u8, name, ".")) continue;
            if (std.mem.eql(u8, name, "..")) {
                length = @max(root.len, std.mem.findScalarLast(u8, buffer[0..length], '/') orelse root.len);
                continue;
            }
            if (length + 1 + name.len + 1 > buffer.len) return error.NameTooLong;
            buffer[length] = '/';
            @memcpy(buffer[length + 1 ..][0..name.len], name);
            length += 1 + name.len;
        }
    }
    if (length == root.len) {
        buffer[length] = '/';
        length += 1;
    }
    buffer[length] = 0;
    return buffer[0..length :0];
}

fn dirCreateDir(_: ?*anyopaque, dir: Dir, sub_path: []const u8, _: Dir.Permissions) Dir.CreateDirError!void {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    return check(Dir.CreateDirError, nx_mkdir(path));
}

fn dirCreateDirPath(_: ?*anyopaque, dir: Dir, sub_path: []const u8, _: Dir.Permissions) Dir.CreateDirPathError!Dir.CreatePathStatus {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    var found: Found = undefined;
    if (nx_stat(path, &found) == 0) return if (found.directory) .existed else error.NotDir;
    // Each folder on the way after the device's root, then the last.
    var end = std.mem.findScalar(u8, path, '/').? + 1;
    while (std.mem.findScalarPos(u8, path, end, '/')) |at| : (end = at + 1) {
        buffer[at] = 0;
        defer buffer[at] = '/';
        const answer = nx_mkdir(buffer[0..at :0]);
        if (answer < 0 and nx_stat(buffer[0..at :0], &found) != 0) return failure(Dir.CreateDirPathError, answer);
    }
    try check(Dir.CreateDirPathError, nx_mkdir(path));
    return .created;
}

fn dirCreateDirPathOpen(userdata: ?*anyopaque, dir: Dir, sub_path: []const u8, permissions: Dir.Permissions, options: Dir.OpenOptions) Dir.CreateDirPathOpenError!Dir {
    _ = try dirCreateDirPath(userdata, dir, sub_path, permissions);
    return dirOpenDir(userdata, dir, sub_path, options);
}

fn dirOpenDir(_: ?*anyopaque, dir: Dir, sub_path: []const u8, _: Dir.OpenOptions) Dir.OpenError!Dir {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    var found: Found = undefined;
    try check(Dir.OpenError, nx_stat(path, &found));
    if (!found.directory) return error.NotDir;
    return folders.add(path);
}

fn dirClose(_: ?*anyopaque, dirs: []const Dir) void {
    for (dirs) |dir| if (dir.handle >= 0) folders.remove(dir);
}

fn statOf(found: Found) File.Stat {
    const modified: Io.Timestamp = .fromNanoseconds(@as(i96, found.modified) * std.time.ns_per_s);
    return .{
        .inode = 0,
        .nlink = std.mem.zeroes(File.NLink),
        .size = found.size,
        .permissions = .default_file,
        .kind = if (found.directory) .directory else .file,
        .atime = null,
        .mtime = modified,
        .ctime = modified,
        .block_size = 1,
    };
}

fn dirStatFile(_: ?*anyopaque, dir: Dir, sub_path: []const u8, _: Dir.StatFileOptions) Dir.StatFileError!File.Stat {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    var found: Found = undefined;
    try check(Dir.StatFileError, nx_stat(path, &found));
    return statOf(found);
}

fn dirAccess(_: ?*anyopaque, dir: Dir, sub_path: []const u8, _: Dir.AccessOptions) Dir.AccessError!void {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    var found: Found = undefined;
    return check(Dir.AccessError, nx_stat(path, &found));
}

fn dirOpenFile(_: ?*anyopaque, dir: Dir, sub_path: []const u8, options: Dir.OpenFileOptions) File.OpenError!File {
    return openFile(dir, sub_path, .{ .read = options.mode != .write_only, .write = options.mode != .read_only });
}

fn dirCreateFile(_: ?*anyopaque, dir: Dir, sub_path: []const u8, options: Dir.CreateFileOptions) File.OpenError!File {
    return openFile(dir, sub_path, .{ .read = options.read, .write = true, .create = true, .truncate = options.truncate, .exclusive = options.exclusive });
}

const OpenAs = struct {
    read: bool,
    write: bool,
    create: bool = false,
    truncate: bool = false,
    exclusive: bool = false,
};

fn openFile(dir: Dir, sub_path: []const u8, as: OpenAs) File.OpenError!File {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    const fd = nx_open(path, as.read, as.write, as.create, as.truncate, as.exclusive);
    try check(File.OpenError, fd);
    return .{ .handle = fd, .flags = .{ .nonblocking = false } };
}

var next_temporary: std.atomic.Value(u32) = .init(0);

fn dirCreateFileAtomic(userdata: ?*anyopaque, dir: Dir, sub_path: []const u8, options: Dir.CreateFileAtomicOptions) Dir.CreateFileAtomicError!File.Atomic {
    const folder = Dir.path.dirname(sub_path) orelse ".";
    if (options.make_path) _ = dirCreateDirPath(userdata, dir, folder, .default_dir) catch |err| return narrowed(err);
    const parent = dirOpenDir(userdata, dir, folder, .{}) catch |err| return narrowed(err);
    errdefer parent.close(io);
    const name = @as(u64, @truncate(@as(u96, @bitCast(now(null, .real).nanoseconds)))) +% next_temporary.fetchAdd(1, .monotonic);
    const file = openFile(parent, &std.fmt.hex(name), .{ .read = true, .write = true, .create = true, .exclusive = true }) catch |err| return narrowed(err);
    return .{
        .file = file,
        .file_basename_hex = name,
        .file_open = true,
        .file_exists = true,
        .dir = parent,
        .close_dir_on_deinit = true,
        .dest_sub_path = Dir.path.basename(sub_path),
    };
}

fn narrowed(err: anyerror) Dir.CreateFileAtomicError {
    return switch (err) {
        error.FileNotFound => error.FileNotFound,
        error.NotDir => error.NotDir,
        error.AccessDenied => error.AccessDenied,
        error.NoSpaceLeft => error.NoSpaceLeft,
        error.NameTooLong => error.NameTooLong,
        error.SystemResources => error.SystemResources,
        else => error.Unexpected,
    };
}

/// Each read takes as many entries as the reader's buffer holds, and the buffer's first word counts
/// those taken, since a reader is never closed and so can't keep the system's folder open.
fn dirRead(_: ?*anyopaque, reader: *Dir.Reader, out: []Dir.Entry) Dir.Reader.Error!usize {
    const first = @sizeOf(usize);
    const taken: *usize = @ptrCast(reader.buffer.ptr);
    if (reader.state == .finished) return 0;
    if (reader.state == .reset or reader.index < first) {
        taken.* = 0;
        reader.index = first;
        reader.end = first;
        reader.state = .reading;
    }
    if (reader.index == reader.end) {
        var buffer: Path = undefined;
        const path = resolve(&buffer, reader.dir, ".") catch return error.Unexpected;
        var count: usize = 0;
        const room = reader.buffer[first..];
        const used = nx_list(path, taken.*, room.ptr, room.len, &count);
        try check(Dir.Reader.Error, used);
        if (used == 0) {
            reader.state = .finished;
            return 0;
        }
        taken.* += count;
        reader.index = first;
        reader.end = first + @as(usize, @intCast(used));
    }
    var filled: usize = 0;
    while (filled < out.len and reader.index < reader.end) : (filled += 1) {
        const directory = reader.buffer[reader.index] != 0;
        const name = std.mem.sliceTo(reader.buffer[reader.index + 1 .. reader.end], 0);
        out[filled] = .{
            .name = reader.buffer[reader.index + 1 ..][0..name.len :0],
            .kind = if (directory) .directory else .file,
            .inode = 0,
        };
        reader.index += 1 + name.len + 1;
    }
    return filled;
}

fn dirRealPath(userdata: ?*anyopaque, dir: Dir, out: []u8) Dir.RealPathError!usize {
    return dirRealPathFile(userdata, dir, ".", out) catch |err| switch (err) {
        error.BadPathName => error.Unexpected,
        else => |other| other,
    };
}

fn dirRealPathFile(_: ?*anyopaque, dir: Dir, sub_path: []const u8, out: []u8) Dir.RealPathFileError!usize {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    var found: Found = undefined;
    try check(Dir.RealPathFileError, nx_stat(path, &found));
    return copied(path, out);
}

fn copied(path: []const u8, out: []u8) error{NameTooLong}!usize {
    if (path.len > out.len) return error.NameTooLong;
    @memcpy(out[0..path.len], path);
    return path.len;
}

fn dirDeleteFile(_: ?*anyopaque, dir: Dir, sub_path: []const u8) Dir.DeleteFileError!void {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    var found: Found = undefined;
    try check(Dir.DeleteFileError, nx_stat(path, &found));
    if (found.directory) return error.IsDir;
    return check(Dir.DeleteFileError, nx_unlink(path));
}

fn dirDeleteDir(_: ?*anyopaque, dir: Dir, sub_path: []const u8) Dir.DeleteDirError!void {
    var buffer: Path = undefined;
    const path = try resolve(&buffer, dir, sub_path);
    return check(Dir.DeleteDirError, nx_rmdir(path));
}

fn dirRename(_: ?*anyopaque, old_dir: Dir, old_sub_path: []const u8, new_dir: Dir, new_sub_path: []const u8) Dir.RenameError!void {
    return rename(Dir.RenameError, old_dir, old_sub_path, new_dir, new_sub_path, true);
}

fn dirRenamePreserve(_: ?*anyopaque, old_dir: Dir, old_sub_path: []const u8, new_dir: Dir, new_sub_path: []const u8) Dir.RenamePreserveError!void {
    return rename(Dir.RenamePreserveError, old_dir, old_sub_path, new_dir, new_sub_path, false);
}

fn rename(comptime Errors: type, old_dir: Dir, old_sub_path: []const u8, new_dir: Dir, new_sub_path: []const u8, replace: bool) Errors!void {
    var old_buffer: Path = undefined;
    var new_buffer: Path = undefined;
    const old_path = try resolve(&old_buffer, old_dir, old_sub_path);
    const new_path = try resolve(&new_buffer, new_dir, new_sub_path);
    return check(Errors, nx_rename(old_path, new_path, replace));
}

// Files.

/// Standard output and standard error, which go to the terminal's file.
fn isTerminal(file: File) bool {
    return file.handle == 1 or file.handle == 2;
}

fn fileStat(_: ?*anyopaque, file: File) File.StatError!File.Stat {
    var found: Found = undefined;
    try check(File.StatError, nx_fstat(file.handle, &found));
    return statOf(found);
}

fn fileLength(_: ?*anyopaque, file: File) File.LengthError!u64 {
    var found: Found = undefined;
    try check(File.LengthError, nx_fstat(file.handle, &found));
    return found.size;
}

fn fileClose(_: ?*anyopaque, files: []const File) void {
    for (files) |file| if (file.handle > 2) nx_close(file.handle);
}

/// Reads into each of `data` in turn: from `offset`, or from where the file stands where it is null.
fn readInto(comptime Errors: type, file: File, data: []const []u8, offset: ?u64) Errors!usize {
    var total: usize = 0;
    for (data) |part| {
        if (part.len == 0) continue;
        const got = nx_read(file.handle, part.ptr, part.len, if (offset) |from| @intCast(from + total) else -1);
        if (got < 0) return if (total > 0) total else failure(Errors, got);
        total += @intCast(got);
        if (got < part.len) break;
    }
    return total;
}

fn fileReadPositional(_: ?*anyopaque, file: File, data: []const []u8, offset: u64) File.ReadPositionalError!usize {
    return readInto(File.ReadPositionalError, file, data, offset);
}

fn writeOne(comptime Errors: type, file: File, bytes: []const u8, offset: ?u64) Errors!usize {
    if (bytes.len == 0) return 0;
    if (isTerminal(file)) {
        nx_terminal(bytes.ptr, bytes.len);
        return bytes.len;
    }
    const put = nx_write(file.handle, bytes.ptr, bytes.len, if (offset) |from| @intCast(from) else -1);
    try check(Errors, put);
    return @intCast(put);
}

/// Writes `header`, then each of `data`, the last of them `splat` times.
fn writeFrom(comptime Errors: type, file: File, header: []const u8, data: []const []const u8, splat: usize, offset: ?u64) Errors!usize {
    var total = try writeOne(Errors, file, header, offset);
    for (data, 0..) |part, index| {
        for (0..if (index + 1 == data.len) splat else 1) |_| {
            total += writeOne(Errors, file, part, if (offset) |from| from + total else null) catch |err| return if (total > 0) total else err;
        }
    }
    return total;
}

fn fileWritePositional(_: ?*anyopaque, file: File, header: []const u8, data: []const []const u8, splat: usize, offset: u64) File.WritePositionalError!usize {
    return writeFrom(File.WritePositionalError, file, header, data, splat, offset);
}

fn operate(_: ?*anyopaque, operation: Io.Operation) Io.Cancelable!Io.Operation.Result {
    return switch (operation) {
        .file_read_streaming => |asked| .{ .file_read_streaming = read: {
            var wanted: usize = 0;
            for (asked.data) |part| wanted += part.len;
            const got = readInto(Io.Operation.FileReadStreaming.UnendingError, asked.file, asked.data, null) catch |err| break :read err;
            break :read if (got == 0 and wanted > 0) error.EndOfStream else got;
        } },
        .file_write_streaming => |asked| .{
            .file_write_streaming = writeFrom(Io.Operation.FileWriteStreaming.Error, asked.file, asked.header, asked.data, asked.splat, null),
        },
        else => Io.failing.vtable.operate(null, operation),
    };
}

fn fileSeekBy(_: ?*anyopaque, file: File, offset: i64) File.SeekError!void {
    return check(File.SeekError, nx_seek(file.handle, offset, true));
}

fn fileSeekTo(_: ?*anyopaque, file: File, offset: u64) File.SeekError!void {
    return check(File.SeekError, nx_seek(file.handle, @intCast(offset), false));
}

fn fileSync(_: ?*anyopaque, file: File) File.SyncError!void {
    if (isTerminal(file)) return;
    return check(File.SyncError, nx_sync(file.handle));
}

fn fileSetLength(_: ?*anyopaque, file: File, length: u64) File.SetLengthError!void {
    return check(File.SetLengthError, nx_truncate(file.handle, @intCast(length)));
}

fn fileIsTty(_: ?*anyopaque, _: File) Io.Cancelable!bool {
    return false;
}

fn fileEnableAnsiEscapeCodes(_: ?*anyopaque, _: File) File.EnableAnsiEscapeCodesError!void {
    return error.NotTerminalDevice;
}

fn processExecutablePath(_: ?*anyopaque, out: []u8) std.process.ExecutablePathError!usize {
    if (program_path.len == 0) return error.FileNotFound;
    return copied(program_path, out);
}

fn processCurrentPath(_: ?*anyopaque, out: []u8) std.process.CurrentPathError!usize {
    return copied(start_folder, out);
}

// The terminal's lock, which the thread that holds it can take again.

const Terminal = struct {
    lock: Io.Mutex = .init,
    owner: std.atomic.Value(usize) = .init(0),
    depth: usize = 0,
    writer: File.Writer = undefined,

    /// Tells the threads apart by where their stacks are: each has its own register for that.
    fn self() usize {
        return asm ("mrs %[id], tpidrro_el0"
            : [id] "=r" (-> usize),
        );
    }

    fn taken(held: *Terminal, mode: ?Io.Terminal.Mode) Io.LockedStderr {
        held.owner.store(self(), .monotonic);
        if (held.depth == 0) held.writer = .initStreaming(.{ .handle = 2, .flags = .{ .nonblocking = false } }, io, &.{});
        held.depth += 1;
        return .{ .file_writer = &held.writer, .terminal_mode = mode orelse .no_color };
    }
};

var terminal: Terminal = .{};

fn lockStderr(_: ?*anyopaque, mode: ?Io.Terminal.Mode) Io.Cancelable!Io.LockedStderr {
    if (terminal.owner.load(.monotonic) != Terminal.self()) terminal.lock.lockUncancelable(io);
    return terminal.taken(mode);
}

fn tryLockStderr(_: ?*anyopaque, mode: ?Io.Terminal.Mode) Io.Cancelable!?Io.LockedStderr {
    if (terminal.owner.load(.monotonic) != Terminal.self() and !terminal.lock.tryLock()) return null;
    return terminal.taken(mode);
}

fn unlockStderr(_: ?*anyopaque) void {
    terminal.writer.interface.flush() catch {};
    terminal.writer.interface.end = 0;
    terminal.writer.interface.buffer = &.{};
    terminal.depth -= 1;
    if (terminal.depth > 0) return;
    terminal.owner.store(0, .monotonic);
    terminal.lock.unlock(io);
}

// Clocks, waiting and random numbers.

fn now(_: ?*anyopaque, clock: Io.Clock) Io.Timestamp {
    return .fromNanoseconds(if (clock == .real) nx_real() else nx_monotonic());
}

fn clockResolution(_: ?*anyopaque, _: Io.Clock) Io.Clock.ResolutionError!Io.Duration {
    return .fromNanoseconds(53);
}

/// The time by `nx_monotonic` at which `timeout` is over, or null for one that never is.
fn deadlineOf(timeout: Io.Timeout) ?i64 {
    const left: i96 = switch (timeout) {
        .none => return null,
        .duration => |duration| duration.raw.nanoseconds,
        .deadline => |deadline| deadline.raw.nanoseconds - now(null, deadline.clock).nanoseconds,
    };
    return nx_monotonic() +| std.math.lossyCast(i64, @max(left, 0));
}

/// How long a task waits before it looks whether it is cancelled.
const cancel_interval = 20 * std.time.ns_per_ms;

fn sleep(_: ?*anyopaque, timeout: Io.Timeout) Io.Cancelable!void {
    const deadline = deadlineOf(timeout);
    while (true) {
        try checkCancel(null);
        const left = if (deadline) |at| at - nx_monotonic() else std.math.maxInt(i64);
        if (left <= 0) return;
        nx_sleep(if (nx_current_task() == null) left else @min(left, cancel_interval));
    }
}

fn futexWait(_: ?*anyopaque, address: *const u32, expected: u32, timeout: Io.Timeout) Io.Cancelable!void {
    const deadline = deadlineOf(timeout);
    while (true) {
        try checkCancel(null);
        const left = if (deadline) |at| at - nx_monotonic() else std.math.maxInt(i64);
        if (left <= 0 or @atomicLoad(u32, address, .acquire) != expected) return;
        if (nx_current_task() == null) return nx_wait(address, expected, if (deadline == null) -1 else left);
        const before = nx_monotonic();
        nx_wait(address, expected, @min(left, cancel_interval));
        // Woken before the interval was over: what it waited for may have happened.
        if (nx_monotonic() - before < cancel_interval) return;
    }
}

fn futexWaitUncancelable(_: ?*anyopaque, address: *const u32, expected: u32) void {
    nx_wait(address, expected, -1);
}

fn futexWake(_: ?*anyopaque, address: *const u32, most: u32) void {
    if (most > 0) nx_wake(address, std.math.cast(i32, most) orelse -1);
}

fn random(_: ?*anyopaque, out: []u8) void {
    nx_random(out.ptr, out.len);
}

fn randomSecure(_: ?*anyopaque, out: []u8) Io.RandomSecureError!void {
    nx_random(out.ptr, out.len);
}

// Tasks, each on a thread of its own.

const Task = struct {
    thread: *Thread,
    start: Start,
    context: Block,
    result: Block,
    cancelled: std.atomic.Value(bool) = .init(false),
    /// Whether the task was told of its cancellation, which it is once.
    told: bool = false,
    protection: Io.CancelProtection = .unblocked,
    /// The next task of its group.
    next: ?*Task = null,

    const stack_size = 4 * 1024 * 1024;

    const Start = union(enum) {
        future: *const fn (*const anyopaque, *anyopaque) void,
        member: *const fn (*const anyopaque) void,
    };

    const Block = struct {
        bytes: []u8,
        alignment: Alignment,

        fn make(length: usize, alignment: Alignment) error{OutOfMemory}!Block {
            if (length == 0) return .{ .bytes = &.{}, .alignment = alignment };
            const bytes = gpa.rawAlloc(length, alignment, @returnAddress()) orelse return error.OutOfMemory;
            return .{ .bytes = bytes[0..length], .alignment = alignment };
        }

        fn free(block: Block) void {
            if (block.bytes.len > 0) gpa.rawFree(block.bytes, block.alignment, @returnAddress());
        }
    };

    fn spawn(begin: Start, context: []const u8, context_alignment: Alignment, result_length: usize, result_alignment: Alignment) Io.ConcurrentError!*Task {
        const task = make(begin, context, context_alignment, result_length, result_alignment) catch return error.ConcurrencyUnavailable;
        task.thread = Thread.start(run, task, stack_size, true) orelse {
            task.free();
            return error.ConcurrencyUnavailable;
        };
        return task;
    }

    fn make(begin: Start, context: []const u8, context_alignment: Alignment, result_length: usize, result_alignment: Alignment) error{OutOfMemory}!*Task {
        const task = try gpa.create(Task);
        errdefer gpa.destroy(task);
        const kept: Block = try .make(context.len, context_alignment);
        errdefer kept.free();
        @memcpy(kept.bytes, context);
        task.* = .{ .thread = undefined, .start = begin, .context = kept, .result = try .make(result_length, result_alignment) };
        return task;
    }

    fn free(task: *Task) void {
        task.context.free();
        task.result.free();
        gpa.destroy(task);
    }

    fn run(raw: ?*anyopaque) callconv(.c) void {
        const task: *Task = @ptrCast(@alignCast(raw.?));
        nx_set_current_task(task);
        switch (task.start) {
            .future => |start| start(task.context.bytes.ptr, task.result.bytes.ptr),
            .member => |start| start(task.context.bytes.ptr),
        }
    }

    fn finish(task: *Task, result: []u8) void {
        task.thread.join();
        @memcpy(result, task.result.bytes);
        task.free();
    }
};

fn concurrent(_: ?*anyopaque, result_length: usize, result_alignment: Alignment, context: []const u8, context_alignment: Alignment, start: *const fn (*const anyopaque, *anyopaque) void) Io.ConcurrentError!*Io.AnyFuture {
    return @ptrCast(try Task.spawn(.{ .future = start }, context, context_alignment, result_length, result_alignment));
}

fn awaitTask(_: ?*anyopaque, future: *Io.AnyFuture, result: []u8, _: Alignment) void {
    const task: *Task = @ptrCast(@alignCast(future));
    task.finish(result);
}

fn cancelTask(_: ?*anyopaque, future: *Io.AnyFuture, result: []u8, _: Alignment) void {
    const task: *Task = @ptrCast(@alignCast(future));
    task.cancelled.store(true, .release);
    task.finish(result);
}

/// Adds a task to a group, whose token is the last one added.
fn groupConcurrent(_: ?*anyopaque, group: *Io.Group, context: []const u8, context_alignment: Alignment, start: *const fn (*const anyopaque) void) Io.ConcurrentError!void {
    const task = try Task.spawn(.{ .member = start }, context, context_alignment, 0, .@"1");
    var head = group.token.load(.monotonic);
    while (true) {
        task.next = @ptrCast(@alignCast(head));
        head = group.token.cmpxchgWeak(head, task, .release, .monotonic) orelse return;
    }
}

fn groupAwait(_: ?*anyopaque, group: *Io.Group, _: *anyopaque) Io.Cancelable!void {
    finishGroup(group, false);
}

fn groupCancel(_: ?*anyopaque, group: *Io.Group, _: *anyopaque) void {
    finishGroup(group, true);
}

fn finishGroup(group: *Io.Group, cancelled: bool) void {
    while (group.token.swap(null, .acquire)) |head| {
        const first: *Task = @ptrCast(@alignCast(head));
        if (cancelled) {
            var each: ?*Task = first;
            while (each) |task| : (each = task.next) task.cancelled.store(true, .release);
        }
        var each: ?*Task = first;
        while (each) |task| {
            each = task.next;
            task.finish(&.{});
        }
    }
}

fn recancel(_: ?*anyopaque) void {
    if (nx_current_task()) |task| task.told = false;
}

fn swapCancelProtection(_: ?*anyopaque, new: Io.CancelProtection) Io.CancelProtection {
    const task = nx_current_task() orelse return .unblocked;
    defer task.protection = new;
    return task.protection;
}

fn checkCancel(_: ?*anyopaque) Io.Cancelable!void {
    const task = nx_current_task() orelse return;
    if (task.protection == .blocked or task.told or !task.cancelled.load(.acquire)) return;
    task.told = true;
    return error.Canceled;
}
