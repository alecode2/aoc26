const std = @import("std");

const Input = struct {
    seed: []const u8,
    start: usize, // One-based password position.
    length: usize,
};

fn fieldValue(line: ?[]const u8, prefix: []const u8) ![]const u8 {
    const text = line orelse return error.MissingField;
    const value = std.mem.cutPrefix(u8, text, prefix) orelse return error.InvalidField;
    return std.mem.trim(u8, value, " \t");
}

fn parseInput() !Input {
    var lines = std.mem.tokenizeAny(u8, @embedFile("day08.txt"), "\r\n");
    const seed = try fieldValue(lines.next(), "Seed:");
    const start = try fieldValue(lines.next(), "Password start:");
    const length = try fieldValue(lines.next(), "Password length:");
    return .{
        .seed = seed,
        .start = try std.fmt.parseInt(usize, start, 10),
        .length = try std.fmt.parseInt(usize, length, 10),
    };
}

fn lengthAfter(seed_len: usize, block: usize) u128 {
    const k: u128 = block;
    return seed_len + k * (k + 1) / 2;
}

fn characterAt(seed: []const u8, position: usize) !u8 {
    if (position == 0) return error.InvalidStartPosition;
    if (seed.len == 0) return error.SeedTooShort;
    if (seed.len == 1 and position > 2) return error.SeedTooShort;

    var p = position;
    while (p > seed.len) {
        // Find the first block whose end reaches p through binary search
        var lo: usize = 1;
        var hi = p - seed.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (lengthAfter(seed.len, mid) < p) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }

        const block = lo;
        const before: usize = @intCast(lengthAfter(seed.len, block - 1));
        const offset = p - before; // 1 = first character in the appended block

        // The source window starts at position `block` and is `block` bytes long.
        // Reading it backwards means the last output byte maps to its start.
        p = block + (block - offset);
    }

    return seed[p - 1];
}

fn generatePassword(allocator: std.mem.Allocator, input: Input) ![]u8 {
    if (input.start == 0) return error.InvalidStartPosition;

    const password = try allocator.alloc(u8, input.length);
    errdefer allocator.free(password);

    for (password, 0..) |*char, i| {
        const position = try std.math.add(usize, input.start, i);
        char.* = try characterAt(input.seed, position);
    }
    return password;
}
pub fn main(init: std.process.Init) !void {
    var input = try parseInput();
    const password = try generatePassword(init.gpa, input);
    defer init.gpa.free(password);

    std.debug.print("Part one: {s}\n", .{password});

    input.start += 100000000000000;
    const password2 = try generatePassword(init.gpa, input);
    defer init.gpa.free(password2);

    std.debug.print("Part two: {s}\n", .{password2});
}
