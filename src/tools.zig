//! Tool registry and dispatcher.
//!
//! For now we have one tool. Adding a second means a second case in `run` —
//! we'll reach for a vtable when the dispatch becomes a problem, not before.

const std = @import("std");
const read = @import("tools/read.zig");

pub const Definition = struct {
    name: []const u8,
    description: []const u8,
    parameters_json: []const u8,
};

pub const definitions: []const Definition = &.{
    .{ .name = read.name, .description = read.description, .parameters_json = read.parameters_json },
};

pub const RunError = error{UnknownTool} || std.mem.Allocator.Error || anyerror;

/// Dispatch a tool by name. Returns gpa-owned output bytes.
pub fn run(
    gpa: std.mem.Allocator,
    io: std.Io,
    name: []const u8,
    args_json: []const u8,
) ![]u8 {
    if (std.mem.eql(u8, name, read.name)) return read.run(gpa, io, args_json);
    return error.UnknownTool;
}
