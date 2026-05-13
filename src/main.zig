//! Hypercode — entry point.
//!
//! Post 02: parse CLI args, resolve config, and dry-run print the effective
//! request shape. The actual model call lands in Post 03.

const std = @import("std");
const Io = std.Io;

const cli = @import("cli.zig");
const config = @import("config.zig");
const openrouter = @import("openrouter.zig");

const version = "0.1.0";

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout = &stdout_writer.interface;

    var stderr_buffer: [1024]u8 = undefined;
    var stderr_writer: Io.File.Writer = .init(.stderr(), io, &stderr_buffer);
    const stderr = &stderr_writer.interface;

    const argv_all = try init.minimal.args.toSlice(arena);
    const argv = if (argv_all.len > 0) argv_all[1..] else argv_all;

    const parsed = cli.parse(argv);
    const args = switch (parsed) {
        .ok => |a| a,
        .unknown_flag => |f| fail(stderr, "unknown flag '{s}'", .{f}),
        .missing_value => |f| fail(stderr, "'{s}' requires a value", .{f}),
        .too_many_positionals => fail(stderr, "too many positional arguments", .{}),
    };

    if (args.help) {
        try print_help(stdout);
        try stdout.flush();
        return;
    }
    if (args.version) {
        try stdout.print("hypercode {s}\n", .{version});
        try stdout.flush();
        return;
    }

    const cfg = switch (config.resolve(args, init.minimal.environ)) {
        .ok => |c| c,
        .no_api_key => fail(
            stderr,
            "no API key. Set {s} or pass --api-key.",
            .{config.env_api_key},
        ),
        .no_prompt => fail(
            stderr,
            "missing prompt. Usage: hypercode [options] <prompt>",
            .{},
        ),
    };

    const gpa = init.gpa;
    const result = try openrouter.call(gpa, io, cfg.api_key, cfg.model, cfg.prompt);
    switch (result) {
        .ok => |text| {
            defer gpa.free(text);
            try stdout.writeAll(text);
            try stdout.writeAll("\n");
            try stdout.flush();
        },
        .network_error => fail(stderr, "could not reach {s}", .{openrouter.endpoint}),
        .http_status => |code| fail(stderr, "{s} returned HTTP {d}", .{ openrouter.endpoint, code }),
        .bad_response => fail(stderr, "unexpected response shape from {s}", .{openrouter.endpoint}),
    }
}

fn print_help(stdout: *Io.Writer) !void {
    try stdout.writeAll(
        \\hypercode — an LLM coding agent
        \\
        \\Usage: hypercode [options] <prompt>
        \\
        \\Options:
        \\  --model <name>     Model to use (default: anthropic/claude-sonnet-4.6,
        \\                     or HYPERCODE_MODEL)
        \\  --api-key <key>    OpenRouter API key (or OPENROUTER_API_KEY)
        \\  --version          Print the version and exit
        \\  -h, --help         Print this help and exit
        \\
        \\Environment:
        \\  OPENROUTER_API_KEY   Required unless --api-key is given.
        \\  HYPERCODE_MODEL      Default model.
        \\
    );
}

fn fail(stderr: *Io.Writer, comptime fmt: []const u8, args: anytype) noreturn {
    stderr.print("error: " ++ fmt ++ "\n", args) catch {};
    stderr.writeAll("Run `hypercode --help` for usage.\n") catch {};
    stderr.flush() catch {};
    std.process.exit(2);
}

test "version is non-empty" {
    try std.testing.expect(version.len > 0);
}

// Pull sibling modules into the test runner so their `test` blocks execute.
test {
    _ = @import("cli.zig");
    _ = @import("config.zig");
    _ = @import("openrouter.zig");
}
