const std = @import("std");

fn print(io: std.Io, comptime format: []const u8, arguments: anytype) !void {
    var buffer: [256]u8 = undefined;
    var writer: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try writer.interface.print(format, arguments);
    try writer.interface.flush();
}

pub fn main(init: std.process.Init) !void {
    const lines: i64 = 2_000_000;
    const directory = std.Io.Dir.cwd();
    var total: i64 = 0;
    var round: i64 = 0;
    while (round < 3) : (round += 1) {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(init.gpa);
        var i: i64 = 0;
        while (i < lines) : (i += 1) {
            try text.print(init.gpa, "line {d}\n", .{i + round});
        }
        try directory.writeFile(init.io, .{ .sub_path = "bench_io.txt", .data = text.items });
        const content = try directory.readFileAlloc(init.io, "bench_io.txt", init.gpa, .unlimited);
        defer init.gpa.free(content);
        var iterator = std.mem.tokenizeScalar(u8, content, '\n');
        while (iterator.next()) |line| {
            total += try std.fmt.parseInt(i64, line[5..], 10);
        }
    }
    try directory.deleteFile(init.io, "bench_io.txt");
    try print(init.io, "{d}\n", .{total});
}
