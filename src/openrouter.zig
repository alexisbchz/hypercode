//! OpenRouter chat-completions client with tool-call support.
//!
//! POSTs the conversation (plus tool definitions) to /api/v1/chat/completions
//! and returns either an assistant text reply or a list of pending tool calls.

const std = @import("std");

const constants = @import("constants.zig");
const session = @import("session.zig");
const tools = @import("tools.zig");

pub const endpoint = "https://openrouter.ai/api/v1/chat/completions";

pub const ToolCall = session.ToolCall;

const WireFunctionCall = struct {
    name: []const u8,
    arguments: []const u8,
};

const WireToolCall = struct {
    id: []const u8,
    type: []const u8 = "function",
    function: WireFunctionCall,
};

const WireMessage = struct {
    content: ?[]const u8 = null,
    tool_calls: ?[]const WireToolCall = null,
};

const Choice = struct {
    message: WireMessage,
};

const Response = struct {
    choices: []const Choice,
};

pub const Result = union(enum) {
    /// Assistant returned plain text. Owned by the caller's allocator.
    text: []const u8,
    /// Assistant wants to invoke tools. Slice + every string inside are
    /// owned by the caller's allocator.
    tool_calls: []const ToolCall,
    network_error,
    http_status: u16,
    bad_response,
};

pub fn call(
    gpa: std.mem.Allocator,
    io: std.Io,
    api_key: []const u8,
    model: []const u8,
    messages: []const session.Message,
) !Result {
    var body: std.Io.Writer.Allocating = .init(gpa);
    defer body.deinit();
    try write_request_body(&body.writer, model, messages, tools.definitions);
    const payload = body.writer.buffer[0..body.writer.end];

    var auth_buf: [constants.auth_header_bytes_max]u8 = undefined;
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

    const raw = response.writer.buffer[0..response.writer.end];
    const parsed = std.json.parseFromSlice(
        Response,
        gpa,
        raw,
        .{ .ignore_unknown_fields = true },
    ) catch return .bad_response;
    defer parsed.deinit();

    if (parsed.value.choices.len == 0) return .bad_response;
    const message = parsed.value.choices[0].message;

    if (message.tool_calls) |wire_calls| if (wire_calls.len > 0) {
        return .{ .tool_calls = try dup_tool_calls(gpa, wire_calls) };
    };

    const text = message.content orelse return .bad_response;
    return .{ .text = try gpa.dupe(u8, text) };
}

fn dup_tool_calls(gpa: std.mem.Allocator, wire: []const WireToolCall) ![]const ToolCall {
    const owned = try gpa.alloc(ToolCall, wire.len);
    errdefer gpa.free(owned);
    var initialised: usize = 0;
    errdefer for (owned[0..initialised]) |c| {
        gpa.free(c.id);
        gpa.free(c.name);
        gpa.free(c.arguments_json);
    };
    for (wire, 0..) |c, i| {
        owned[i] = .{
            .id = try gpa.dupe(u8, c.id),
            .name = try gpa.dupe(u8, c.function.name),
            .arguments_json = try gpa.dupe(u8, c.function.arguments),
        };
        initialised = i + 1;
    }
    return owned;
}

fn write_request_body(
    writer: *std.Io.Writer,
    model: []const u8,
    messages: []const session.Message,
    tool_defs: []const tools.Definition,
) !void {
    var s: std.json.Stringify = .{ .writer = writer };

    try s.beginObject();
    try s.objectField("model");
    try s.write(model);

    try s.objectField("messages");
    try s.beginArray();
    for (messages) |m| try write_message(&s, m);
    try s.endArray();

    if (tool_defs.len > 0) {
        try s.objectField("tools");
        try s.beginArray();
        for (tool_defs) |d| try write_tool_def(&s, d);
        try s.endArray();
    }

    try s.endObject();
}

fn write_message(s: *std.json.Stringify, m: session.Message) !void {
    try s.beginObject();
    switch (m) {
        .user => |content| {
            try s.objectField("role");
            try s.write("user");
            try s.objectField("content");
            try s.write(content);
        },
        .assistant_text => |content| {
            try s.objectField("role");
            try s.write("assistant");
            try s.objectField("content");
            try s.write(content);
        },
        .assistant_tool_calls => |calls| {
            try s.objectField("role");
            try s.write("assistant");
            try s.objectField("tool_calls");
            try s.beginArray();
            for (calls) |c| try write_tool_call(s, c);
            try s.endArray();
        },
        .tool_result => |r| {
            try s.objectField("role");
            try s.write("tool");
            try s.objectField("tool_call_id");
            try s.write(r.tool_call_id);
            try s.objectField("content");
            try s.write(r.content);
        },
    }
    try s.endObject();
}

fn write_tool_call(s: *std.json.Stringify, c: session.ToolCall) !void {
    try s.beginObject();
    try s.objectField("id");
    try s.write(c.id);
    try s.objectField("type");
    try s.write("function");
    try s.objectField("function");
    try s.beginObject();
    try s.objectField("name");
    try s.write(c.name);
    try s.objectField("arguments");
    try s.write(c.arguments_json);
    try s.endObject();
    try s.endObject();
}

fn write_tool_def(s: *std.json.Stringify, d: tools.Definition) !void {
    try s.beginObject();
    try s.objectField("type");
    try s.write("function");
    try s.objectField("function");
    try s.beginObject();
    try s.objectField("name");
    try s.write(d.name);
    try s.objectField("description");
    try s.write(d.description);
    try s.objectField("parameters");
    try s.beginWriteRaw();
    try s.writer.writeAll(d.parameters_json);
    s.endWriteRaw();
    try s.endObject();
    try s.endObject();
}
