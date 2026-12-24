const std = @import("std");

fn print(io: std.Io, comptime format: []const u8, arguments: anytype) !void {
    var buffer: [256]u8 = undefined;
    var writer: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try writer.interface.print(format, arguments);
    try writer.interface.flush();
}

const Node = struct {
    left: ?*Node,
    right: ?*Node,
};

fn make(gpa: std.mem.Allocator, depth: i64) !*Node {
    const node = try gpa.create(Node);
    if (depth == 0) {
        node.* = .{ .left = null, .right = null };
    } else {
        node.* = .{ .left = try make(gpa, depth - 1), .right = try make(gpa, depth - 1) };
    }
    return node;
}

fn check(node: *const Node) i64 {
    var count: i64 = 1;
    if (node.left) |child| count += check(child);
    if (node.right) |child| count += check(child);
    return count;
}

fn destroy(gpa: std.mem.Allocator, node: *Node) void {
    if (node.left) |child| destroy(gpa, child);
    if (node.right) |child| destroy(gpa, child);
    gpa.destroy(node);
}

pub fn main(init: std.process.Init) !void {
    var total: i64 = 0;
    for (0..100) |_| {
        const tree = try make(init.gpa, 16);
        defer destroy(init.gpa, tree);
        total += check(tree);
    }
    try print(init.io, "{d}\n", .{total});
}
