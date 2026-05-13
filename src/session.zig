//! Conversation state.
//!
//! Holds the running list of (role, content) pairs that make up a single
//! conversation. Each `append` copies the content into gpa-owned memory, so
//! callers can free or overwrite their source buffers freely.

const std = @import("std");

pub const Role = enum { user, assistant };

pub const Message = struct {
    role: Role,
    content: []const u8,
};

pub const Session = struct {
    gpa: std.mem.Allocator,
    messages: std.ArrayList(Message),

    pub fn init(gpa: std.mem.Allocator) Session {
        return .{ .gpa = gpa, .messages = .empty };
    }

    pub fn deinit(self: *Session) void {
        for (self.messages.items) |m| self.gpa.free(m.content);
        self.messages.deinit(self.gpa);
    }

    pub fn append(self: *Session, role: Role, content: []const u8) !void {
        const owned = try self.gpa.dupe(u8, content);
        errdefer self.gpa.free(owned);
        try self.messages.append(self.gpa, .{ .role = role, .content = owned });
    }
};

// -- tests -------------------------------------------------------------------

const testing = std.testing;

test "append copies and frees on deinit" {
    var s = Session.init(testing.allocator);
    defer s.deinit();
    try s.append(.user, "hello");
    try s.append(.assistant, "world");
    try testing.expectEqual(@as(usize, 2), s.messages.items.len);
    try testing.expectEqualStrings("hello", s.messages.items[0].content);
    try testing.expectEqual(Role.assistant, s.messages.items[1].role);
}
