const std = @import("std");

fn print(io: std.Io, comptime format: []const u8, arguments: anytype) !void {
    var buffer: [256]u8 = undefined;
    var writer: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try writer.interface.print(format, arguments);
    try writer.interface.flush();
}

pub fn main(init: std.process.Init) !void {
    const limit: usize = 50_000_000;
    const flags = try init.gpa.alloc(u8, limit + 1);
    defer init.gpa.free(flags);
    @memset(flags, 1);
    flags[0] = 0;
    flags[1] = 0;
    var i: usize = 2;
    while (i * i <= limit) : (i += 1) {
        if (flags[i] == 1) {
            var j = i * i;
            while (j <= limit) : (j += i) flags[j] = 0;
        }
    }
    var count: i64 = 0;
    var k: usize = 0;
    while (k <= limit) : (k += 1) {
        if (flags[k] == 1) count += 1;
    }
    try print(init.io, "{d}\n", .{count});
}
