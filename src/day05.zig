const std = @import("std");

const Operation = union(enum) {
    append_digit: u8,
    multiply: u64,
    divide: u64,
    replace: struct { from: u8, to: u8 },
    octal,
    backspace,

    fn apply(op: Operation, curr: u64) !u64 {
        var buf: [32]u8 = undefined;

        return switch (op) {
            .append_digit => |digit| std.math.add(u64, try std.math.mul(u64, curr, 10), digit),
            .multiply => |factor| std.math.mul(u64, curr, factor),
            .divide => |divisor| if (divisor == 0) error.DivisionByZero else curr / divisor,
            .backspace => curr / 10,
            .replace => |digits| blk: {
                const text = try std.fmt.bufPrint(&buf, "{d}", .{curr});
                for (text) |*char| {
                    if (char.* == '0' + digits.from) char.* = '0' + digits.to;
                }
                break :blk std.fmt.parseInt(u64, text, 10);
            },
            .octal => blk: {
                const text = try std.fmt.bufPrint(&buf, "{o}", .{curr});
                break :blk std.fmt.parseInt(u64, text, 10);
            },
        };
    }
};

fn parseDigit(text: []const u8) !u8 {
    if (text.len != 1 or !std.ascii.isDigit(text[0]))
        return error.InvalidDigit;
    return text[0] - '0';
}

fn parseOperation(token: []const u8) !Operation {
    if (token.len < 3 or token[0] != '[' or token[token.len - 1] != ']')
        return error.InvalidInstruction;

    const body = token[1 .. token.len - 1];
    if (std.mem.eql(u8, body, "oct")) return .octal;
    if (std.mem.eql(u8, body, "bksp")) return .backspace;

    if (body.len == 4 and std.mem.eql(u8, body[1..3], "->")) {
        return .{ .replace = .{
            .from = try parseDigit(body[0..1]),
            .to = try parseDigit(body[3..4]),
        } };
    }

    return switch (body[0]) {
        '*' => .{ .multiply = try std.fmt.parseInt(u64, body[1..], 10) },
        '/' => .{ .divide = try std.fmt.parseInt(u64, body[1..], 10) },
        else => .{ .append_digit = try parseDigit(body) },
    };
}

const ResultSet = std.AutoHashMap(u64, void);

/// Sum distinct values reachable in zero to `remaining` moves, including `curr`.
fn sumSequences(
    ops: []const Operation,
    curr: u64,
    remaining: usize,
    seen: *ResultSet,
) anyerror!u64 {
    // Count a value once, but keep exploring: this path may have more moves left.
    const entry = try seen.getOrPut(curr);
    var total: u64 = if (entry.found_existing) 0 else curr;

    if (remaining == 0) return total;

    for (ops) |op| {
        const next = try op.apply(curr);
        const branch_sum = try sumSequences(ops, next, remaining - 1, seen);
        total = try std.math.add(u64, total, branch_sum);
    }
    return total;
}

/// Sum distinct values reachable in any number of moves without exceeding four digits.
fn sumReachable(ops: []const Operation, curr: u64, seen: *ResultSet) anyerror!u64 {
    if (curr > 9999) return 0;

    // With no move limit, revisiting a value offers the same next moves. Stop here to break cycles.
    const entry = try seen.getOrPut(curr);
    if (entry.found_existing) return 0;

    var total = curr;
    for (ops) |op| {
        if (op == .multiply and curr != 0 and op.multiply > 9999 / curr) continue;

        const next = try op.apply(curr);
        total += try sumReachable(ops, next, seen);
    }
    return total;
}

pub fn main(init: std.process.Init) !void {
    var operations: std.ArrayList(Operation) = .empty;
    defer operations.deinit(init.gpa);

    var tokens = std.mem.tokenizeAny(u8, @embedFile("day05.txt"), " \t\r\n");
    while (tokens.next()) |token| {
        const op = try parseOperation(token);
        try operations.append(init.gpa, op);
    }

    var seen = ResultSet.init(init.gpa);
    defer seen.deinit();
    const total_1 = try sumSequences(operations.items, 0, 3, &seen);

    seen.clearRetainingCapacity();
    const total_2 = try sumReachable(operations.items, 0, &seen);

    std.debug.print("Part One: {d}\nPart Two: {d}\n", .{ total_1, total_2 });
}
