const std = @import("std");

fn print(io: std.Io, comptime format: []const u8, arguments: anytype) !void {
    var buffer: [256]u8 = undefined;
    var writer: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try writer.interface.print(format, arguments);
    try writer.interface.flush();
}

pub fn main(init: std.process.Init) !void {
    const width: i64 = 1200;
    const height: i64 = 1200;
    const max_iterations: i64 = 300;
    var inside: i64 = 0;
    var y: i64 = 0;
    while (y < height) : (y += 1) {
        const ci: f64 = @as(f64, @floatFromInt(y)) * 2.0 / @as(f64, @floatFromInt(height)) - 1.0;
        var x: i64 = 0;
        while (x < width) : (x += 1) {
            const cr: f64 = @as(f64, @floatFromInt(x)) * 3.0 / @as(f64, @floatFromInt(width)) - 2.0;
            var zr: f64 = 0.0;
            var zi: f64 = 0.0;
            var i: i64 = 0;
            while (i < max_iterations and zr * zr + zi * zi <= 4.0) : (i += 1) {
                const t = zr * zr - zi * zi + cr;
                zi = 2.0 * zr * zi + ci;
                zr = t;
            }
            if (i == max_iterations) inside += 1;
        }
    }
    try print(init.io, "{d}\n", .{inside});
}
