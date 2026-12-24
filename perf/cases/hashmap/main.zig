const std = @import("std");

fn print(io: std.Io, comptime format: []const u8, arguments: anytype) !void {
    var buffer: [256]u8 = undefined;
    var writer: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try writer.interface.print(format, arguments);
    try writer.interface.flush();
}

pub fn main(init: std.process.Init) !void {
    const operations: i64 = 5_000_000;
    const key_space: i64 = 1_000_000;
    var counts: std.AutoHashMapUnmanaged(i64, i64) = .empty;
    defer counts.deinit(init.gpa);
    var seed: i64 = 42;
    var i: i64 = 0;
    while (i < operations) : (i += 1) {
        seed = @rem(seed * 48271, 2147483647);
        const entry = try counts.getOrPut(init.gpa, @rem(seed, key_space));
        if (!entry.found_existing) entry.value_ptr.* = 0;
        entry.value_ptr.* += 1;
    }
    var checksum: i64 = 0;
    var k: i64 = 0;
    while (k < key_space) : (k += 1) {
        if (counts.get(k)) |value| checksum += value * k;
    }
    try print(init.io, "{d} {d}\n", .{ counts.count(), checksum });
}
