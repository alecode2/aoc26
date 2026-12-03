const std = @import("std");

pub fn main(init: std.process.Init) !void {
    // Dump the file into a 2d array
    const arena = init.arena.allocator();
    var rows: std.ArrayList([]u8) = .empty;
    var lines = std.mem.tokenizeAny(u8, @embedFile("day03.txt"), "\r\n");

    while (lines.next()) |line| {
        try rows.append(arena, try arena.dupe(u8, line));
    }

    const grid = rows.items;
    if (grid.len == 0) return;

    var axis_aligned: usize = 0;
    var all_squares: usize = 0;

    for (grid, 0..) |row, ay| {
        for (row, 0..) |cell, ax| {
            if (cell != '#') continue;

            // Choose B to the right of A, on the same row or below.
            for (grid[ay..], ay..) |candidate_row, by| {
                const ab_y = by - ay;
                if (ab_y > ax) break; // C would be off the left edge.
                if (candidate_row.len <= ax + 1) continue;

                for (ax + 1..candidate_row.len) |bx| {
                    const ab_x = bx - ax;
                    if (ab_x >= grid.len - by) break; // D would be below the grid.
                    if (candidate_row[bx] != '#') continue;

                    // Rotate AB = (ab_x, ab_y) by 90° to get (-ab_y, ab_x).
                    // Adding that vector to A and B gives corners C and D.
                    const cx = ax - ab_y;
                    const cy = ay + ab_x;
                    const dx = bx - ab_y;
                    const dy = by + ab_x;

                    if (cx >= grid[cy].len or dx >= grid[dy].len) continue;
                    if (grid[cy][cx] == '#' and grid[dy][dx] == '#') {
                        all_squares += 1;
                        if (ab_y == 0) axis_aligned += 1;
                    }
                }
            }
        }
    }

    std.debug.print("Part One Squares: {d}\nPart Two Squares: {d}\n", .{ axis_aligned, all_squares });
}
