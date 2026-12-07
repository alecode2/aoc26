const std = @import("std");

const Point = struct { x: i64, y: i64 };

fn expectWord(words: *std.mem.TokenIterator(u8, .any), expected: []const u8) !void {
    const word = words.next() orelse return error.UnexpectedEndOfLine;
    if (!std.mem.eql(u8, word, expected)) return error.UnexpectedWord;
}

fn parsePoint(text: []const u8) !Point {
    const x, const y = std.mem.cutScalar(u8, text, ',') orelse
        return error.InvalidPoint;

    return .{
        .x = try std.fmt.parseInt(i64, x, 10),
        .y = try std.fmt.parseInt(i64, y, 10),
    };
}

const Term = struct {
    name: []const u8,
    coefficient: i64,
};

const Equation = struct {
    terms: [3]Term,
    count: usize = 0,
    rhs: Point = .{ .x = 0, .y = 0 },

    /// Append `coefficient * name` to the left-hand side. An input equation has at most three terms.
    fn addTerm(self: *Equation, name: []const u8, coefficient: i64) void {
        self.terms[self.count] = .{ .name = name, .coefficient = coefficient };
        self.count += 1;
    }
};

/// Translate one input line into a linear equation.
fn parseEquation(line: []const u8) !Equation {
    var words = std.mem.tokenizeAny(u8, line, " \t");
    const name = words.next() orelse return error.MissingName;
    try expectWord(&words, "is");
    const head = words.next() orelse return error.MissingOperation;

    var row: Equation = .{ .terms = undefined };
    if (std.mem.eql(u8, head, "at")) {
        row.addTerm(name, 1);
        row.rhs = try parsePoint(words.next() orelse return error.MissingPoint);
    } else if (std.mem.eql(u8, head, "between")) {
        // M is between A and B: 2M - A - B = 0.
        row.addTerm(name, 2);
        row.addTerm(words.next() orelse return error.MissingName, -1);
        try expectWord(&words, "and");
        row.addTerm(words.next() orelse return error.MissingName, -1);
    } else {
        // A is offset from B: A - B = offset.
        row.rhs = try parsePoint(head);
        try expectWord(&words, "from");
        row.addTerm(name, 1);
        row.addTerm(words.next() orelse return error.MissingName, -1);
    }

    if (words.next() != null) return error.TrailingInput;
    return row;
}

/// Eliminate one name from `row` using a saved equation (`pivot`). Both must have
/// a nonzero coefficient in `col`. Scale by integer factors reduced by their GCD,
/// then subtract so `row[col]` becomes zero without introducing fractions.
/// Apply the same operation to both coordinate columns; `pivot` stays unchanged.
fn cancel(row: []i128, pivot: []const i128, col: usize) !void {
    const a = row[col];
    const b = pivot[col];

    const gcd = std.math.gcd(@abs(a), @abs(b));
    const divisor = std.math.cast(i128, gcd) orelse return error.Overflow;
    const row_scale = @divExact(b, divisor);
    const pivot_scale = @divExact(a, divisor);

    for (row, pivot) |*value, pivot_value| {
        const lhs = try std.math.mul(i128, value.*, row_scale);
        const rhs = try std.math.mul(i128, pivot_value, pivot_scale);
        value.* = try std.math.sub(i128, lhs, rhs);
    }
}

/// Use Gaussian elimination to find `target`'s integer coordinates.
/// Each saved pivot eliminates one name from later equations, for x and y together.
/// Keeping `target` in the last column processed isolates `k * target = (x, y)`, so no back-substitution is needed.
fn solve(allocator: std.mem.Allocator, equations: []const Equation, target: []const u8) !Point {
    var scratch = std.heap.ArenaAllocator.init(allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();

    // Column 0 is the target. We'll eliminate from the highest column down.
    var columns = std.StringHashMap(usize).init(arena);
    try columns.put(target, 0);
    for (equations) |eq| {
        for (eq.terms[0..eq.count]) |term| {
            const next: usize = columns.count();
            const entry = try columns.getOrPut(term.name);
            if (!entry.found_existing) entry.value_ptr.* = next;
        }
    }

    const n: usize = columns.count();
    const pivots = try arena.alloc(?[]const i128, n);
    @memset(pivots, null);
    const row = try arena.alloc(i128, n + 2);

    for (equations) |eq| {
        @memset(row, 0);
        for (eq.terms[0..eq.count]) |term| {
            row[columns.get(term.name).?] += term.coefficient;
        }
        row[n] = eq.rhs.x;
        row[n + 1] = eq.rhs.y;

        var col = n;
        while (col > 0) {
            col -= 1;
            if (row[col] == 0) continue;

            if (pivots[col]) |pivot| {
                try cancel(row, pivot, col);
            } else {
                // Keep this equation to cancel this column in future rows.
                pivots[col] = try arena.dupe(i128, row);
                break;
            }
        } else {
            // All variables canceled. The remaining equation must be 0 = (0, 0).
            if (row[n] != 0 or row[n + 1] != 0)
                return error.InconsistentDefinitions;
        }
    }

    // A pivot in column 0 has no other variables left: k * target = (x, y).
    const result = pivots[0] orelse return error.TargetNotDetermined;
    const x = try std.math.divExact(i128, result[n], result[0]);
    const y = try std.math.divExact(i128, result[n + 1], result[0]);
    return .{
        .x = std.math.cast(i64, x) orelse return error.Overflow,
        .y = std.math.cast(i64, y) orelse return error.Overflow,
    };
}

pub fn main(init: std.process.Init) !void {
    var equations: std.ArrayList(Equation) = .empty;
    defer equations.deinit(init.gpa);

    var lines = std.mem.tokenizeAny(u8, @embedFile("day07.txt"), "\r\n");
    while (lines.next()) |line| {
        const row = try parseEquation(line);
        try equations.append(init.gpa, row);
    }

    for ([_][]const u8{ "SHOVEL", "X" }) |name| {
        const point = try solve(init.gpa, equations.items, name);
        std.debug.print("{s}: ({d}, {d})\n", .{ name, point.x, point.y });
    }
}
