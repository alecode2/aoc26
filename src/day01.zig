const std = @import("std");

const Frequency = struct {
    number: i64,
    count: usize,

    fn before(_: void, a: Frequency, b: Frequency) bool {
        if (a.count != b.count) return a.count > b.count;
        return a.number < b.number;
    }
};

fn product(entries: []const Frequency) i64 {
    var result: i64 = 1;
    for (entries) |entry| {
        result *= entry.number;
    }
    return result;
}

pub fn main(init: std.process.Init) !void {
    var counts = std.AutoHashMap(i64, usize).init(init.gpa);
    defer counts.deinit();

    //Embedding the file as its comp-time static
    var lines = std.mem.tokenizeAny(u8, @embedFile("day01.txt"), "\r\n");

    while (lines.next()) |line| {
        const number = try std.fmt.parseInt(i64, line, 10);
        const entry = try counts.getOrPut(number);
        if (!entry.found_existing) entry.value_ptr.* = 0;
        entry.value_ptr.* += 1;
    }

    //Copy the hashmap into a slice (sortable)
    const ranked = try init.gpa.alloc(Frequency, counts.count());
    defer init.gpa.free(ranked);

    var it = counts.iterator();
    for (ranked) |*item| {
        const entry = it.next().?;
        item.* = .{ .number = entry.key_ptr.*, .count = entry.value_ptr.* };
    }

    //Sort the slice based on frequency
    std.mem.sort(Frequency, ranked, {}, Frequency.before);

    const n = @min(3, ranked.len);
    const top = ranked[0..n];
    const bottom = ranked[ranked.len - n..];

    //I guess this is how its supposed to be done??
    var buf: [64]u8 = undefined;
    const text = try std.fmt.bufPrint(&buf, "{d}\n{d}\n", .{
        product(top),
        product(bottom),
    });
    try std.Io.File.stdout().writeStreamingAll(init.io, text);
}
