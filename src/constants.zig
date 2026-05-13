//! All limits live in one place — easy to audit, easy to bump.

pub const KiB: u32 = 1 << 10;

/// Hard upper bound on tool-call rounds per user turn. Stops runaway loops.
pub const tool_iterations_max: u8 = 16;

/// Largest file the `read` tool will return.
pub const read_tool_bytes_max: u32 = 256 * KiB;

/// Buffers for the three standard streams.
pub const stdout_buffer_bytes: u32 = 4 * KiB;
pub const stderr_buffer_bytes: u32 = 1 * KiB;
pub const stdin_buffer_bytes: u32 = 4 * KiB;

/// Bearer token header value `"Bearer <key>"` — keys are ~75 chars, so 512 is plenty.
pub const auth_header_bytes_max: u32 = 512;
