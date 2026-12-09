const std = @import("std");

const Direction = enum {
    north,
    east,
    south,
    west,

    fn opposite(side: Direction) Direction {
        return switch (side) {
            .north => .south,
            .south => .north,
            .west => .east,
            .east => .west,
        };
    }
};

const Trace = struct { sides: [2]Direction, cost: usize };

fn trace(symbol: u8) ?Trace {
    return switch (symbol) {
        '|' => .{ .sides = .{ .north, .south }, .cost = 2 },
        '-' => .{ .sides = .{ .west, .east }, .cost = 3 },
        'F' => .{ .sides = .{ .south, .east }, .cost = 5 },
        '7' => .{ .sides = .{ .south, .west }, .cost = 7 },
        'L' => .{ .sides = .{ .north, .east }, .cost = 11 },
        'J' => .{ .sides = .{ .north, .west }, .cost = 13 },
        else => null,
    };
}

fn connects(symbol: u8, side: Direction) bool {
    const tile = trace(symbol) orelse return false;
    return tile.sides[0] == side or tile.sides[1] == side;
}

const Candidates = struct {
    symbols: [6]u8 = "|-F7LJ".*,
    count: usize = 6,

    fn init(tile: u8) !Candidates {
        if (tile == '.') return .{};
        if (tile != '#' and trace(tile) == null) return error.InvalidTile;
        return fixed(tile);
    }

    fn fixed(symbol: u8) Candidates {
        var candidates = Candidates{};
        candidates.symbols[0] = symbol;
        candidates.count = 1;
        return candidates;
    }

    fn options(self: *const Candidates) []const u8 {
        return self.symbols[0..self.count];
    }

    /// True or false when all candidates agree on this edge; null when either is possible.
    fn requiredEdge(self: *const Candidates, side: Direction) ?bool {
        const open = connects(self.symbols[0], side);
        for (self.options()[1..]) |symbol| {
            if (connects(symbol, side) != open) return null;
        }
        return open;
    }

    fn matchEdge(self: *Candidates, side: Direction, open: bool) !void {
        var kept: usize = 0;
        for (self.options()) |symbol| {
            if (connects(symbol, side) != open) continue;
            self.symbols[kept] = symbol;
            kept += 1;
        }
        if (kept == 0) return error.InconsistentCircuit;
        self.count = kept;
    }
};

const Grid = struct {
    cells: []Candidates,
    width: usize,
    trace_count: usize,

    fn parse(allocator: std.mem.Allocator, input: []const u8) !Grid {
        var lines = std.mem.tokenizeAny(u8, input, "\r\n");
        const first = lines.peek() orelse return error.EmptyGrid;
        const width = first.len;
        var cells: std.ArrayList(Candidates) = .empty;
        errdefer cells.deinit(allocator);

        var trace_count: usize = 0;
        while (lines.next()) |line| {
            if (line.len != width) return error.UnevenRows;
            for (line) |tile| {
                try cells.append(allocator, try Candidates.init(tile));
                if (tile != '#') trace_count += 1;
            }
        }
        return .{ .cells = try cells.toOwnedSlice(allocator), .width = width, .trace_count = trace_count };
    }

    fn neighbor(grid: Grid, i: usize, side: Direction) ?usize {
        const width = grid.width;
        return switch (side) {
            .north => if (i >= width) i - width else null,
            .south => if (i + width < grid.cells.len) i + width else null,
            .west => if (i % width > 0) i - 1 else null,
            .east => if (i % width + 1 < width) i + 1 else null,
        };
    }

    fn score(grid: Grid) !usize {
        var total: usize = 0;
        for (grid.cells, 0..) |cell, i| {
            if (cell.count != 1 or cell.symbols[0] == '#') continue;
            const tile = trace(cell.symbols[0]) orelse return error.NotATrace;
            const row = i / grid.width;
            const column = i % grid.width;
            const position_factor = 1 + row + 1000 * column;
            total += tile.cost * position_factor;
        }
        return total;
    }

    /// Guess where there are the fewest alternatives. A tie goes to the first cell.
    fn nextGuess(grid: Grid) ?usize {
        var choice: ?usize = null;
        for (grid.cells, 0..) |cell, i| {
            if (cell.count == 1) continue;
            if (choice == null or cell.count < grid.cells[choice.?].count) choice = i;
        }
        return choice;
    }

    /// On a fully decided, edge-matched board, every trace has two neighbors.
    /// Walk one loop: if it returns early, some tiles belong to a different loop.
    fn checkSingleLoop(grid: Grid) error{InconsistentCircuit}!void {
        const start = for (grid.cells, 0..) |cell, i| {
            if (cell.symbols[0] != '#') break i;
        } else return error.InconsistentCircuit;

        var tile = start;
        var exit = trace(grid.cells[start].symbols[0]).?.sides[0];
        var length: usize = 0;
        while (true) {
            tile = grid.neighbor(tile, exit).?;
            length += 1;
            if (tile == start) break;

            const sides = trace(grid.cells[tile].symbols[0]).?.sides;
            const entrance = exit.opposite();
            exit = if (entrance == sides[0]) sides[1] else sides[0];
        }
        if (length != grid.trace_count) return error.InconsistentCircuit;
    }
};

/// Match each cell to its neighbors' known edges until nothing changes.
fn matchNeighborEdges(grid: Grid) !void {
    var changed = true;
    while (changed) {
        changed = false;
        for (grid.cells, 0..) |*cell, i| {
            const before = cell.count;
            for ([_]Direction{ .north, .south, .west, .east }) |side| {
                const open = if (grid.neighbor(i, side)) |j|
                    grid.cells[j].requiredEdge(side.opposite()) orelse continue
                else
                    false; // No trace can cross the grid boundary.
                try cell.matchEdge(side, open);
            }
            if (cell.count < before) changed = true;
        }
    }
}

/// Search the remaining candidates. Union-find, when supplied, only prunes the search.
fn solveCircuit(allocator: std.mem.Allocator, grid: Grid, pruning: ?[]LoopPruning.Component) error{ OutOfMemory, InconsistentCircuit }!void {
    try matchNeighborEdges(grid);
    if (pruning) |parts| {
        while (try LoopPruning.pruneShortLoops(grid, parts)) try matchNeighborEdges(grid);
    }

    const tile = grid.nextGuess() orelse return grid.checkSingleLoop();
    var branch = grid;
    branch.cells = try allocator.alloc(Candidates, grid.cells.len);
    defer allocator.free(branch.cells);

    for (grid.cells[tile].options()) |symbol| {
        @memcpy(branch.cells, grid.cells);
        branch.cells[tile] = Candidates.fixed(symbol);
        solveCircuit(allocator, branch, pruning) catch |err| switch (err) {
            error.InconsistentCircuit => continue,
            else => return err,
        };
        @memcpy(grid.cells, branch.cells);
        return;
    }
    return error.InconsistentCircuit;
}

/// Optional union-find pruning for part two.
const LoopPruning = struct {
    // Group tiles that must already be connected, so we can detect a loop closing too early.
    const Component = struct {
        parent: usize,
        size: usize = 1,

        fn root(parts: []Component, tile: usize) usize {
            var i = tile;
            while (parts[i].parent != i) {
                parts[i].parent = parts[parts[i].parent].parent;
                i = parts[i].parent;
            }
            return i;
        }

        fn join(parts: []Component, a: usize, b: usize, trace_count: usize) !void {
            var first = root(parts, a);
            var second = root(parts, b);
            if (first == second) {
                // These tiles were already connected: this forced edge closes their chain.
                if (parts[first].size != trace_count) return error.InconsistentCircuit;
                return;
            }
            if (parts[first].size < parts[second].size) std.mem.swap(usize, &first, &second);
            parts[second].parent = first;
            parts[first].size += parts[second].size;
        }
    };

    fn buildForcedChains(grid: Grid, parts: []Component) !void {
        for (parts, 0..) |*part, i| part.* = .{ .parent = i };
        for (grid.cells, 0..) |*cell, i| {
            // Visit each forced edge once (from its west or north end).
            for ([_]Direction{ .east, .south }) |side| {
                if (cell.requiredEdge(side) != true) continue;
                const neighbor = grid.neighbor(i, side).?;
                try Component.join(parts, i, neighbor, grid.trace_count);
            }
        }
    }

    fn closesShortLoop(grid: Grid, parts: []Component, i: usize, symbol: u8) bool {
        // Neighbor matching already removed symbols that point outside the grid.
        const sides = trace(symbol).?.sides;
        const first = grid.neighbor(i, sides[0]).?;
        const second = grid.neighbor(i, sides[1]).?;
        const chain = Component.root(parts, first);
        if (chain != Component.root(parts, second)) return false;

        // Both ends meet the same chain. Count this tile once in the resulting loop.
        var loop_size = parts[chain].size;
        if (Component.root(parts, i) != chain) loop_size += 1;
        return loop_size < grid.trace_count;
    }

    /// Remove guesses that would close a loop before it covers every trace tile.
    fn pruneShortLoops(grid: Grid, parts: []Component) !bool {
        try buildForcedChains(grid, parts);
        var changed = false;
        for (grid.cells, 0..) |*cell, i| {
            if (cell.count == 1) continue;
            var kept: usize = 0;
            for (cell.options()) |symbol| {
                if (closesShortLoop(grid, parts, i, symbol)) continue;
                cell.symbols[kept] = symbol;
                kept += 1;
            }
            if (kept == 0) return error.InconsistentCircuit;
            if (kept < cell.count) changed = true;
            cell.count = kept;
        }
        return changed;
    }
};

pub fn main(init: std.process.Init) !void {
    const usePruning = true;
    const arena = init.arena.allocator();
    const grid = try Grid.parse(arena, @embedFile("day09.txt"));
    try matchNeighborEdges(grid);
    std.debug.print("Part one: {d}\n", .{try grid.score()});

    if (grid.trace_count == 0) return error.InconsistentCircuit;
    const parts = if (usePruning) try arena.alloc(LoopPruning.Component, grid.cells.len) else null;
    try solveCircuit(init.gpa, grid, parts);
    std.debug.print("Part two: {d}\n", .{try grid.score()});
}
