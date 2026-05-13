//! Hypercode — entry point.

const std = @import("std");
const Io = std.Io;

const cli = @import("cli.zig");
const config = @import("config.zig");
const constants = @import("constants.zig");
const openrouter = @import("openrouter.zig");
const session_mod = @import("session.zig");
const tools = @import("tools.zig");

const version = "0.1.0";

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();

    var stdout_buffer: [constants.stdout_buffer_bytes]u8 = undefined;
    var stdout_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout = &stdout_writer.interface;

    var stderr_buffer: [constants.stderr_buffer_bytes]u8 = undefined;
    var stderr_writer: Io.File.Writer = .init(.stderr(), io, &stderr_buffer);
    const stderr = &stderr_writer.interface;

    const argv_all = try init.minimal.args.toSlice(arena);
    const argv = if (argv_all.len > 0) argv_all[1..] else argv_all;

    const args = switch (cli.parse(argv)) {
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
    var session = session_mod.Session.init(gpa);
    defer session.deinit();

    if (cfg.prompt) |p| try session.append_user(try gpa.dupe(u8, p));

    if (cfg.interactive) {
        try repl(gpa, io, cfg, &session, stdout, stderr);
    } else {
        try answer(gpa, io, cfg, &session, stdout, stderr);
    }
}

fn answer(
    gpa: std.mem.Allocator,
    io: std.Io,
    cfg: config.Config,
    session: *session_mod.Session,
    stdout: *Io.Writer,
    stderr: *Io.Writer,
) !void {
    var i: u8 = 0;
    while (i < constants.tool_iterations_max) : (i += 1) {
        const result = try openrouter.call(gpa, io, cfg.api_key, cfg.model, session.messages.items);
        switch (result) {
            .text => |text| {
                try stdout.writeAll(text);
                try stdout.writeAll("\n");
                try stdout.flush();
                try session.append_assistant_text(text);
                return;
            },
            .tool_calls => |calls| {
                try session.append_assistant_tool_calls(calls);
                for (calls) |c| try run_one_tool(gpa, io, session, stderr, c);
            },
            .network_error => fail(stderr, "could not reach {s}", .{openrouter.endpoint}),
            .http_status => |code| fail(stderr, "{s} returned HTTP {d}", .{ openrouter.endpoint, code }),
            .bad_response => fail(stderr, "unexpected response shape from {s}", .{openrouter.endpoint}),
        }
    }
    fail(stderr, "agent loop exceeded {d} iterations", .{constants.tool_iterations_max});
}

fn run_one_tool(
    gpa: std.mem.Allocator,
    io: std.Io,
    session: *session_mod.Session,
    stderr: *Io.Writer,
    c: session_mod.ToolCall,
) !void {
    try stderr.print("→ {s}({s})\n", .{ c.name, c.arguments_json });
    try stderr.flush();

    const id = try gpa.dupe(u8, c.id);
    if (tools.run(gpa, io, c.name, c.arguments_json)) |out| {
        try session.append_tool_result(id, out);
    } else |err| {
        try stderr.print("× {s} failed: {s}\n", .{ c.name, @errorName(err) });
        try stderr.flush();
        const msg = try std.fmt.allocPrint(gpa, "tool '{s}' failed: {s}", .{ c.name, @errorName(err) });
        try session.append_tool_result(id, msg);
    }
}

fn repl(
    gpa: std.mem.Allocator,
    io: std.Io,
    cfg: config.Config,
    session: *session_mod.Session,
    stdout: *Io.Writer,
    stderr: *Io.Writer,
) !void {
    if (session.messages.items.len > 0) try answer(gpa, io, cfg, session, stdout, stderr);

    var stdin_buffer: [constants.stdin_buffer_bytes]u8 = undefined;
    var stdin_reader: Io.File.Reader = .init(.stdin(), io, &stdin_buffer);
    const stdin = &stdin_reader.interface;

    while (true) {
        try stdout.writeAll("> ");
        try stdout.flush();

        const raw = stdin.takeDelimiterInclusive('\n') catch |err| switch (err) {
            error.EndOfStream => {
                try stdout.writeAll("\n");
                try stdout.flush();
                return;
            },
            else => return err,
        };
        const trimmed = std.mem.trim(u8, raw, " \t\r\n");
        if (trimmed.len == 0) continue;
        if (std.mem.eql(u8, trimmed, "/quit") or std.mem.eql(u8, trimmed, "/exit")) return;

        try session.append_user(try gpa.dupe(u8, trimmed));
        try answer(gpa, io, cfg, session, stdout, stderr);
    }
}

fn print_help(stdout: *Io.Writer) !void {
    try stdout.writeAll(
        \\hypercode — an LLM coding agent
        \\
        \\Usage:
        \\  hypercode [options] <prompt>      single-shot
        \\  hypercode -i [<prompt>]           interactive REPL
        \\
        \\Options:
        \\  -i, --interactive  Start a REPL. /quit or Ctrl-D to exit.
        \\  --model <name>     Model to use (default: anthropic/claude-sonnet-4.6,
        \\                     or HYPERCODE_MODEL)
        \\  --api-key <key>    OpenRouter API key (or OPENROUTER_API_KEY)
        \\  --version          Print the version and exit
        \\  -h, --help         Print this help and exit
        \\
        \\Tools (always available to the model):
        \\  read    Read the contents of a UTF-8 text file.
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
    _ = @import("session.zig");
    _ = @import("tools.zig");
}
