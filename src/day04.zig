const std = @import("std");
fn shortestPeriod(allocator: std.mem.Allocator, line: []const u8) !usize {
    const slots = try allocator.alloc(u8, line.len);
    defer allocator.free(slots);
    var total: usize = 0;

    for (1..line.len + 1) |size| {
        //if (line.len % size != 0) continue; // We skip non divisible subsequences
        @memset(slots[0..size], '?'); // Each candidate starts with all '?'

        var matches = true;
        for (line, 0..) |char, i| {
            if (char == '?') continue;

            const slot = i % size;
            if (slots[slot] == '?') {
                slots[slot] = char; // First known letter: remember it.
            } else if (slots[slot] != char) {
                matches = false; // Same slot, conflicting letter.
                break;
            }
        }

        if (matches) {
            total += size;
            break; // Sizes increase, so this is the smallest match.
        }
    }

    return total;
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    var combined: std.ArrayList(u8) = .empty;
    defer combined.deinit(allocator);

    var part_one: usize = 0;
    var lines = std.mem.tokenizeAny(u8, @embedFile("day04.txt"), "\r\n");
    while (lines.next()) |line| {
        part_one += try shortestPeriod(allocator, line);
        try combined.appendSlice(allocator, line);
    }
    const part_two = try shortestPeriod(allocator, combined.items);
    std.debug.print("Part One: {d}\nPart Two: {d}\n", .{ part_one, part_two });
}
