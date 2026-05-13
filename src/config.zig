//! Effective runtime configuration.
//!
//! Pulls values together from three sources, in priority order:
//!   1. CLI flags  (highest priority)
//!   2. Environment variables
//!   3. Built-in defaults
//!
//! Returns a `Result` union the caller can switch on to render errors.

const std = @import("std");

const cli = @import("cli.zig");

pub const model_default: [:0]const u8 = "anthropic/claude-sonnet-4.6";

pub const env_api_key = "OPENROUTER_API_KEY";
pub const env_model = "HYPERCODE_MODEL";

pub const Config = struct {
    model: [:0]const u8,
    api_key: [:0]const u8,
    /// First user message. Required in single-shot mode, optional in interactive.
    prompt: ?[:0]const u8,
    interactive: bool,
};

pub const Result = union(enum) {
    ok: Config,
    no_api_key,
    no_prompt,
};

pub fn resolve(args: cli.Args, environ: std.process.Environ) Result {
    const model = args.model orelse environ.getPosix(env_model) orelse model_default;
    const api_key = args.api_key orelse environ.getPosix(env_api_key) orelse return .no_api_key;
    if (!args.interactive and args.prompt == null) return .no_prompt;
    return .{ .ok = .{
        .model = model,
        .api_key = api_key,
        .prompt = args.prompt,
        .interactive = args.interactive,
    } };
}
