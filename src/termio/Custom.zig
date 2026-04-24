//! Custom I/O backend for external data sources (e.g., libssh2).
//!
//! This backend does not create a PTY or spawn a process. Instead, it provides:
//! - `feedData()`: push bytes into the terminal as if they came from a PTY
//! - A write callback: captures bytes the terminal wants to send (keystrokes)
//!
//! This enables the host application to bridge an external data source
//! (like an SSH channel) to the terminal renderer.
const Custom = @This();

const std = @import("std");
const Allocator = std.mem.Allocator;
const renderer = @import("../renderer.zig");
const terminal = @import("../terminal/main.zig");
const termio = @import("../termio.zig");
const ProcessInfo = @import("../pty.zig").ProcessInfo;

const log = std.log.scoped(.io_custom);

/// C callback type for write events (keystrokes from the terminal).
pub const WriteFn = *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void;

/// The resize callback — notifies the host of grid size changes.
pub const ResizeFn = *const fn (?*anyopaque, u32, u32) callconv(.c) void;

/// Configuration for the custom backend (currently empty).
pub const Config = struct {};

/// Thread data for the custom backend (minimal — no PTY, no process).
pub const ThreadData = struct {
    pub fn deinit(self: *ThreadData, alloc: Allocator) void {
        _ = self;
        _ = alloc;
    }
};

/// The write callback and its userdata.
write_fn: ?WriteFn = null,
write_fn_ud: ?*anyopaque = null,

/// The resize callback and its userdata.
resize_fn: ?ResizeFn = null,
resize_fn_ud: ?*anyopaque = null,

/// Pointer to the parent Termio, set during threadEnter.
io: ?*termio.Termio = null,

pub fn init(
    alloc: Allocator,
    cfg: Config,
) !Custom {
    _ = alloc;
    _ = cfg;
    return .{};
}

pub fn deinit(self: *Custom) void {
    _ = self;
}

pub fn initTerminal(self: *Custom, term: *terminal.Terminal) void {
    _ = self;
    _ = term;
}

pub fn threadEnter(
    self: *Custom,
    alloc: Allocator,
    io: *termio.Termio,
    td: *termio.Termio.ThreadData,
) !void {
    _ = alloc;
    self.io = io;
    td.backend = .{ .custom = .{} };
}

pub fn threadExit(self: *Custom, td: *termio.Termio.ThreadData) void {
    _ = self;
    _ = td;
}

pub fn focusGained(
    self: *Custom,
    td: *termio.Termio.ThreadData,
    focused: bool,
) !void {
    _ = self;
    _ = td;
    _ = focused;
}

pub fn resize(
    self: *Custom,
    grid_size: renderer.GridSize,
    screen_size: renderer.ScreenSize,
) !void {
    _ = screen_size;
    if (self.resize_fn) |cb| {
        cb(self.resize_fn_ud, grid_size.columns, grid_size.rows);
    }
}

pub fn queueWrite(
    self: *Custom,
    alloc: Allocator,
    td: *termio.Termio.ThreadData,
    data: []const u8,
    linefeed: bool,
) !void {
    _ = alloc;
    _ = td;

    if (self.write_fn) |cb| {
        if (linefeed) {
            // Send data with linefeed appended
            cb(self.write_fn_ud, data.ptr, data.len);
            const lf: [1]u8 = .{'\n'};
            cb(self.write_fn_ud, &lf, 1);
        } else {
            cb(self.write_fn_ud, data.ptr, data.len);
        }
    }
}

pub fn childExitedAbnormally(
    self: *Custom,
    gpa: Allocator,
    t: *terminal.Terminal,
    exit_code: u32,
    runtime_ms: u64,
) !void {
    _ = self;
    _ = gpa;
    _ = t;
    _ = exit_code;
    _ = runtime_ms;
}

pub fn getProcessInfo(self: *Custom, comptime info: ProcessInfo) ?ProcessInfo.Type(info) {
    _ = self;
    return null;
}

/// Feed data into the terminal as if it arrived from a PTY.
/// Called from the host application (e.g., from libssh2 channel read).
/// This must be called from the main/render thread.
pub fn feedData(self: *Custom, data: []const u8) void {
    if (self.io) |io| {
        io.processOutput(data);
    }
}
