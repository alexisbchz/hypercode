//! Conversation state.
//!
//! `Message` is a tagged union — one variant per role/shape combination. The
//! union tag *is* the role; there are no impossible states like "assistant
//! with both content and tool_calls".
//!
//! All `append_*` methods take ownership of the bytes they're handed. The
//! caller pre-allocates with the session's `gpa`; the session frees on
//! `deinit`. No internal duplication.

const std = @import("std");

pub const ToolCall = struct {
    id: []const u8,
    name: []const u8,
    arguments_json: []const u8,
};

pub const ToolResult = struct {
    tool_call_id: []const u8,
    content: []const u8,
};

pub const Message = union(enum) {
    user: []const u8,
    assistant_text: []const u8,
    assistant_tool_calls: []const ToolCall,
    tool_result: ToolResult,
};

pub const Session = struct {
    gpa: std.mem.Allocator,
    messages: std.ArrayList(Message),

    pub fn init(gpa: std.mem.Allocator) Session {
        return .{ .gpa = gpa, .messages = .empty };
    }

    pub fn deinit(self: *Session) void {
        for (self.messages.items) |m| free_message(self.gpa, m);
        self.messages.deinit(self.gpa);
    }

    pub fn append_user(self: *Session, owned_content: []const u8) !void {
        errdefer self.gpa.free(owned_content);
        try self.messages.append(self.gpa, .{ .user = owned_content });
    }

    pub fn append_assistant_text(self: *Session, owned_content: []const u8) !void {
        errdefer self.gpa.free(owned_content);
        try self.messages.append(self.gpa, .{ .assistant_text = owned_content });
    }

    pub fn append_assistant_tool_calls(self: *Session, owned_calls: []const ToolCall) !void {
        errdefer free_tool_calls(self.gpa, owned_calls);
        try self.messages.append(self.gpa, .{ .assistant_tool_calls = owned_calls });
    }

    pub fn append_tool_result(
        self: *Session,
        owned_tool_call_id: []const u8,
        owned_content: []const u8,
    ) !void {
        errdefer self.gpa.free(owned_content);
        errdefer self.gpa.free(owned_tool_call_id);
        try self.messages.append(self.gpa, .{ .tool_result = .{
            .tool_call_id = owned_tool_call_id,
            .content = owned_content,
        } });
    }
};

fn free_message(gpa: std.mem.Allocator, m: Message) void {
    switch (m) {
        .user, .assistant_text => |content| gpa.free(content),
        .assistant_tool_calls => |calls| free_tool_calls(gpa, calls),
        .tool_result => |r| {
            gpa.free(r.tool_call_id);
            gpa.free(r.content);
        },
    }
}

fn free_tool_calls(gpa: std.mem.Allocator, calls: []const ToolCall) void {
    for (calls) |c| {
        gpa.free(c.id);
        gpa.free(c.name);
        gpa.free(c.arguments_json);
    }
    gpa.free(calls);
}

// -- tests -------------------------------------------------------------------

const testing = std.testing;

test "all four variants round-trip without leaks" {
    const gpa = testing.allocator;
    var s = Session.init(gpa);
    defer s.deinit();

    try s.append_user(try gpa.dupe(u8, "read main.zig"));

    const calls = try gpa.alloc(ToolCall, 1);
    calls[0] = .{
        .id = try gpa.dupe(u8, "c1"),
        .name = try gpa.dupe(u8, "read"),
        .arguments_json = try gpa.dupe(u8, "{\"path\":\"main.zig\"}"),
    };
    try s.append_assistant_tool_calls(calls);

    try s.append_tool_result(try gpa.dupe(u8, "c1"), try gpa.dupe(u8, "<contents>"));
    try s.append_assistant_text(try gpa.dupe(u8, "done"));

    try testing.expectEqual(@as(usize, 4), s.messages.items.len);
    try testing.expectEqualStrings("c1", s.messages.items[2].tool_result.tool_call_id);
}
