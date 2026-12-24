const std = @import("std");

fn print(io: std.Io, comptime format: []const u8, arguments: anytype) !void {
    var buffer: [256]u8 = undefined;
    var writer: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try writer.interface.print(format, arguments);
    try writer.interface.flush();
}

pub fn main(init: std.process.Init) !void {
    const count: i64 = 5_000_000;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(init.gpa);
    var i: i64 = 0;
    while (i < count) : (i += 1) {
        if (i > 0) try text.append(init.gpa, ',');
        try text.print(init.gpa, "{d}", .{i});
    }
    var sum: i64 = 0;
    var parts: i64 = 0;
    var iterator = std.mem.splitScalar(u8, text.items, ',');
    while (iterator.next()) |part| {
        sum += try std.fmt.parseInt(i64, part, 10);
        parts += 1;
    }
    try print(init.io, "{d} {d} {d}\n", .{ text.items.len, parts, sum });
}
