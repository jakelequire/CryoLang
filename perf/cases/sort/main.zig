const std = @import("std");

fn print(io: std.Io, comptime format: []const u8, arguments: anytype) !void {
    var buffer: [256]u8 = undefined;
    var writer: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try writer.interface.print(format, arguments);
    try writer.interface.flush();
}

pub fn main(init: std.process.Init) !void {
    const count: usize = 8_000_000;
    var values: std.ArrayList(i64) = try .initCapacity(init.gpa, count);
    defer values.deinit(init.gpa);
    var seed: i64 = 42;
    for (0..count) |_| {
        seed = @rem(seed * 48271, 2147483647);
        try values.append(init.gpa, seed);
    }
    std.mem.sortUnstable(i64, values.items, {}, std.sort.asc(i64));
    var checksum: i64 = 0;
    var k: usize = 0;
    while (k < count) : (k += 1000) checksum += values.items[k];
    try print(init.io, "{d} {d} {d}\n", .{ values.items[0], values.items[count - 1], checksum });
}
