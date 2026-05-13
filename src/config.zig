//! Effective runtime configuration.
//!
//! Pulls values together from three sources, in priority order:
//!   1. CLI flags  (highest priority)
//!   2. Environment variables
//!   3. Built-in defaults
//!
//! Returns a `Result` union the caller can switch on to render errors.

const std = @import("std");
const assert = std.debug.assert;

const cli = @import("cli.zig");

pub const model_default: [:0]const u8 = "anthropic/claude-sonnet-4.6";

pub const env_api_key = "OPENROUTER_API_KEY";
pub const env_model = "HYPERCODE_MODEL";

pub const Config = struct {
    model: [:0]const u8,
    api_key: [:0]const u8,
    prompt: [:0]const u8,
};

pub const Result = union(enum) {
    ok: Config,
    no_api_key,
    no_prompt,
};

pub fn resolve(args: cli.Args, environ: std.process.Environ) Result {
    const model = pick(args.model, environ.getPosix(env_model), model_default);
    const api_key = args.api_key orelse environ.getPosix(env_api_key) orelse return .no_api_key;
    const prompt = args.prompt orelse return .no_prompt;

    assert(model.len > 0);
    assert(api_key.len > 0);
    assert(prompt.len > 0);

    return .{ .ok = .{ .model = model, .api_key = api_key, .prompt = prompt } };
}

fn pick(
    cli_value: ?[:0]const u8,
    env_value: ?[:0]const u8,
    fallback: [:0]const u8,
) [:0]const u8 {
    if (cli_value) |v| return v;
    if (env_value) |v| return v;
    return fallback;
}

// -- tests -------------------------------------------------------------------

const testing = std.testing;

test "pick prefers CLI, then env, then default" {
    try testing.expectEqualStrings("cli", pick("cli", "env", "def"));
    try testing.expectEqualStrings("env", pick(null, "env", "def"));
    try testing.expectEqualStrings("def", pick(null, null, "def"));
}
