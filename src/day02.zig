const std = @import("std");

fn pos(char: u8) !i8 {
    return switch (char) {
        'r' => 0,
        'o' => 1,
        'y' => 2,
        'g' => 3,
        'b' => 4,
        'v' => 5,
        else => error.InvalidColor,
    };
}

pub fn main(init: std.process.Init) !void {
    var prev: i8 = 0; // Start at red.
    var score: i64 = 0;
    var perfect_score: i64 = 0;
    var max_loss: i8 = 0;

    for (@embedFile("day02.txt")) |char| {
        if (char == '\r' or char == '\n') continue;
        const curr = try pos(char);
        
        //Part one
        score += if (curr > prev) curr - prev else 6 - prev + curr;
        prev = curr;
        
        //Part two
        perfect_score += 6;
        if (curr != 0) max_loss = @max(max_loss, 6 - curr);
    }

    var buf: [64]u8 = undefined;
    const text = try std.fmt.bufPrint(&buf, "{d}\n{d}\n", .{
        score,
        perfect_score - max_loss,
    });
    try std.Io.File.stdout().writeStreamingAll(init.io, text);
}

//  --- THE TRICK OF THE ALMOND TREE ---
//  the furthest distance between any two characters is 6, it happens when the two letters are the same
//  each optimal change of letter results in 5 
//      ( R -> V ) so 6 - 1 for moving to V
//  even if a letter is missing, the penalty to jump any of the letters is still -1 * number of positions
//      ( R -> B ) is 6 - 1 for V and -1 for B
//  therefore we can just store the maximum distance in letters and that is equivalent to all of the -1 changes
