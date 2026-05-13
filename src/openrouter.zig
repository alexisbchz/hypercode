//! Minimal OpenRouter chat-completions client.
//!
//! POSTs a single-turn message to /api/v1/chat/completions and returns the
//! assistant's reply text. Streaming, tool calls and multi-turn arrive later.

const std = @import("std");

pub const endpoint = "https://openrouter.ai/api/v1/chat/completions";

const Message = struct {
    role: []const u8,
    content: []const u8,
};

const Request = struct {
    model: []const u8,
    messages: []const Message,
};

const Response = struct {
    choices: []const struct {
        message: Message,
    },
};

pub const Result = union(enum) {
    /// Assistant text, owned by the caller's allocator.
    ok: []const u8,
    /// Couldn't reach the server (DNS, TLS, connection reset, ...).
    network_error,
    /// Reached the server, got a non-2xx status.
    http_status: u16,
    /// 2xx but the body didn't look like a chat-completions response.
    bad_response,
};

pub fn call(
    gpa: std.mem.Allocator,
    io: std.Io,
    api_key: []const u8,
    model: []const u8,
    prompt: []const u8,
) !Result {
    const messages = [_]Message{.{ .role = "user", .content = prompt }};
    const req = Request{ .model = model, .messages = &messages };

    const payload = try std.json.Stringify.valueAlloc(gpa, req, .{});
    defer gpa.free(payload);

    var auth_buf: [512]u8 = undefined;
    const auth = try std.fmt.bufPrint(&auth_buf, "Bearer {s}", .{api_key});

    var response: std.Io.Writer.Allocating = .init(gpa);
    defer response.deinit();

    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const fetched = client.fetch(.{
        .location = .{ .url = endpoint },
        .method = .POST,
        .payload = payload,
        .extra_headers = &.{
            .{ .name = "authorization", .value = auth },
            .{ .name = "content-type", .value = "application/json" },
        },
        .response_writer = &response.writer,
    }) catch return .network_error;

    if (fetched.status != .ok) {
        return .{ .http_status = @intFromEnum(fetched.status) };
    }

    const body = response.writer.buffer[0..response.writer.end];
    const parsed = std.json.parseFromSlice(
        Response,
        gpa,
        body,
        .{ .ignore_unknown_fields = true },
    ) catch return .bad_response;
    defer parsed.deinit();

    if (parsed.value.choices.len == 0) return .bad_response;
    return .{ .ok = try gpa.dupe(u8, parsed.value.choices[0].message.content) };
}
