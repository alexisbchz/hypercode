//! Command-line argument parsing.
//!
//! Hand-written so the moving parts stay visible: no comptime reflection,
//! no third-party flag library — just a loop over argv. We'll grow this
//! when the surface justifies it.

const std = @import("std");
const assert = std.debug.assert;

pub const Args = struct {
    help: bool = false,
    version: bool = false,
    model: ?[:0]const u8 = null,
    api_key: ?[:0]const u8 = null,
    prompt: ?[:0]const u8 = null,
};

/// The result of parsing — either a populated `Args` or one of three failure
/// modes, each carrying enough context to render a helpful error.
pub const Result = union(enum) {
    ok: Args,
    unknown_flag: [:0]const u8,
    missing_value: [:0]const u8,
    too_many_positionals,
};

/// Parse `argv` (already shifted past argv[0]) into `Args`.
pub fn parse(argv: []const [:0]const u8) Result {
    var out: Args = .{};
    var i: usize = 0;
    while (i < argv.len) : (i += 1) {
        assert(i < argv.len);
        const arg = argv[i];

        if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            out.help = true;
        } else if (std.mem.eql(u8, arg, "--version")) {
            out.version = true;
        } else if (std.mem.eql(u8, arg, "--model")) {
            const value = take_value(argv, &i) orelse return .{ .missing_value = arg };
            out.model = value;
        } else if (std.mem.eql(u8, arg, "--api-key")) {
            const value = take_value(argv, &i) orelse return .{ .missing_value = arg };
            out.api_key = value;
        } else if (std.mem.startsWith(u8, arg, "--") or std.mem.startsWith(u8, arg, "-")) {
            return .{ .unknown_flag = arg };
        } else {
            if (out.prompt != null) return .too_many_positionals;
            out.prompt = arg;
        }
    }
    assert(i == argv.len);
    return .{ .ok = out };
}

fn take_value(argv: []const [:0]const u8, i_inout: *usize) ?[:0]const u8 {
    assert(i_inout.* < argv.len);
    if (i_inout.* + 1 >= argv.len) return null;
    i_inout.* += 1;
    return argv[i_inout.*];
}

// -- tests -------------------------------------------------------------------

const testing = std.testing;

fn args_of(slice: []const [:0]const u8) []const [:0]const u8 {
    return slice;
}

test "empty argv → empty Args" {
    const r = parse(args_of(&.{}));
    try testing.expectEqualStrings("ok", @tagName(r));
    try testing.expect(r.ok.prompt == null);
    try testing.expect(r.ok.model == null);
}

test "--help and -h both set help" {
    const long = parse(args_of(&.{"--help"}));
    try testing.expect(long.ok.help);
    const short = parse(args_of(&.{"-h"}));
    try testing.expect(short.ok.help);
}

test "--model expects a value" {
    const r = parse(args_of(&.{ "--model", "poolside/poolside-1" }));
    try testing.expectEqualStrings("poolside/poolside-1", r.ok.model.?);
}

test "--model with no value reports missing_value" {
    const r = parse(args_of(&.{"--model"}));
    try testing.expectEqualStrings("--model", r.missing_value);
}

test "unknown flag is rejected" {
    const r = parse(args_of(&.{"--what"}));
    try testing.expectEqualStrings("--what", r.unknown_flag);
}

test "positional becomes prompt" {
    const r = parse(args_of(&.{"fix the bug"}));
    try testing.expectEqualStrings("fix the bug", r.ok.prompt.?);
}

test "two positionals are rejected" {
    const r = parse(args_of(&.{ "one", "two" }));
    try testing.expectEqualStrings("too_many_positionals", @tagName(r));
}

test "flags and prompt can interleave" {
    const r = parse(args_of(&.{ "--model", "x/y", "fix it", "--api-key", "sk-abc" }));
    try testing.expectEqualStrings("x/y", r.ok.model.?);
    try testing.expectEqualStrings("fix it", r.ok.prompt.?);
    try testing.expectEqualStrings("sk-abc", r.ok.api_key.?);
}
