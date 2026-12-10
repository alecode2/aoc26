const std = @import("std");

const Position = struct { x: usize, y: usize };
const Tile = enum { path, crystal, shelter };
const Direction = enum(u8) { north = 'N', south = 'S', west = 'W', east = 'E' };
const directions = [_]Direction{ .north, .south, .west, .east };

const Region = struct {
    width: usize,
    height: usize,
    tiles: []const Tile, // Row-major: tiles[y * width + x].
    robots: []const Position,
    shelters: []const Position,

    fn move(region: Region, tile: usize, direction: Direction) usize {
        const next = switch (direction) {
            .north => if (tile >= region.width) tile - region.width else return tile,
            .south => if (tile + region.width < region.tiles.len) tile + region.width else return tile,
            .west => if (tile % region.width > 0) tile - 1 else return tile,
            .east => if (tile % region.width + 1 < region.width) tile + 1 else return tile,
        };
        return if (region.tiles[next] == .crystal) tile else next;
    }
};

/// All regions and their slices live in the caller's arena.
fn parseRegions(arena: std.mem.Allocator, input: []const u8) ![]Region {
    var regions: std.ArrayList(Region) = .empty;
    var lines = std.mem.splitScalar(u8, input, '\n');
    while (lines.next()) |first| {
        var row = std.mem.trimEnd(u8, first, "\r");
        if (row.len == 0) continue;

        const width = row.len;
        var height: usize = 0;
        var tiles: std.ArrayList(Tile) = .empty;
        var robots: std.ArrayList(Position) = .empty;
        var shelters: std.ArrayList(Position) = .empty;
        while (row.len != 0) {
            if (row.len != width) return error.UnevenRows;
            for (row, 0..) |symbol, x| {
                const position = Position{ .x = x, .y = height };
                const tile: Tile = switch (symbol) {
                    '.' => .path,
                    '#' => .crystal,
                    '@' => blk: {
                        try robots.append(arena, position);
                        break :blk .path;
                    },
                    'S' => blk: {
                        try shelters.append(arena, position);
                        break :blk .shelter;
                    },
                    else => return error.InvalidTile,
                };
                try tiles.append(arena, tile);
            }
            height += 1;
            row = std.mem.trimEnd(u8, lines.next() orelse break, "\r");
        }

        try regions.append(arena, .{
            .width = width,
            .height = height,
            .tiles = tiles.items,
            .robots = robots.items,
            .shelters = shelters.items,
        });
    }
    return regions.items;
}

const no_path = std.math.maxInt(usize);

/// One BFS from all shelters gives every tile's distance to its nearest shelter.
fn shelterDistances(allocator: std.mem.Allocator, region: Region) ![]usize {
    const distances = try allocator.alloc(usize, region.tiles.len);
    errdefer allocator.free(distances);
    @memset(distances, no_path);
    var queue: std.ArrayList(usize) = .empty;
    defer queue.deinit(allocator);
    for (region.shelters) |shelter| {
        const tile = shelter.y * region.width + shelter.x;
        distances[tile] = 0;
        try queue.append(allocator, tile);
    }
    var head: usize = 0;
    while (head < queue.items.len) : (head += 1) {
        const tile = queue.items[head];
        for (directions) |direction| {
            const next = region.move(tile, direction);
            if (distances[next] != no_path) continue;
            distances[next] = distances[tile] + 1;
            try queue.append(allocator, next);
        }
    }
    return distances;
}

/// A* heuristic: one instruction moves each robot at most one tile, so the farthest
/// robot's distance to shelter is a lower bound on the instructions still needed.
fn farthestShelterDistance(positions: []const usize, distances: []const usize) usize {
    var farthest: usize = 0;
    for (positions) |tile| farthest = @max(farthest, distances[tile]);
    return farthest;
}

// A* visits the smallest estimated total first, favoring longer prefixes on a tie.
const Estimate = struct {
    index: usize,
    steps: usize,
    total: usize,

    fn compare(_: void, a: Estimate, b: Estimate) std.math.Order {
        if (a.total == b.total) return std.math.order(b.steps, a.steps);
        return std.math.order(a.total, b.total);
    }
};

fn shortestInstructions(allocator: std.mem.Allocator, region: Region, robots: []const Position, distances: []const usize) ![]u8 {
    var search_arena = std.heap.ArenaAllocator.init(allocator);
    defer search_arena.deinit();
    const arena = search_arena.allocator();

    const State = struct { positions: []const usize, parent: ?usize, instruction: Direction };
    var history: std.ArrayList(State) = .empty;
    var frontier: std.PriorityQueue(Estimate, void, Estimate.compare) = .empty;
    var best = std.StringHashMap(usize).init(arena);
    const start = try arena.alloc(usize, robots.len);
    for (robots, start) |robot, *tile| {
        tile.* = robot.y * region.width + robot.x;
    }
    const start_estimate = farthestShelterDistance(start, distances);
    if (start_estimate == no_path) return error.NoReachableShelter;
    try history.append(arena, .{ .positions = start, .parent = null, .instruction = undefined });
    try best.put(std.mem.sliceAsBytes(start), 0);
    try frontier.push(arena, .{ .index = 0, .steps = 0, .total = start_estimate });

    const next = try arena.alloc(usize, start.len);
    while (frontier.pop()) |visit| {
        const state = history.items[visit.index];
        // A shorter route to these same positions may have been queued since this one.
        if (visit.steps != best.get(std.mem.sliceAsBytes(state.positions)).?) continue;
        if (visit.total == visit.steps) { // Zero remaining distance: all robots are sheltered.
            var instructions: std.ArrayList(u8) = .empty;
            errdefer instructions.deinit(allocator);
            var index = visit.index;
            while (history.items[index].parent) |parent| {
                try instructions.append(allocator, @backingInt(history.items[index].instruction));
                index = parent;
            }
            std.mem.reverse(u8, instructions.items);
            return instructions.toOwnedSlice(allocator);
        }

        for (directions) |direction| {
            for (state.positions, next) |tile, *dest| {
                dest.* = region.move(tile, direction);
            }
            const steps = visit.steps + 1;
            // From identical robot positions, the same future instructions will work.
            // Skip this route if we already reached those positions in as few or fewer steps.
            if (best.get(std.mem.sliceAsBytes(next))) |previous| {
                if (steps >= previous) continue;
            }
            const positions = try arena.dupe(usize, next);
            try best.put(std.mem.sliceAsBytes(positions), steps);
            // The heuristic sets queue order: the smallest estimated total is tried first.
            // A move that takes a robot farther from shelter still goes in the queue.
            const estimated_total = steps + farthestShelterDistance(positions, distances);
            try frontier.push(arena, .{ .index = history.items.len, .steps = steps, .total = estimated_total });
            try history.append(arena, .{ .positions = positions, .parent = visit.index, .instruction = direction });
        }
    }
    return error.NoSharedInstructions;
}

pub fn main(init: std.process.Init) !void {
    const regions = try parseRegions(init.arena.allocator(), @embedFile("day10.txt"));
    var part_one: u128 = 1;
    var part_two: u128 = 1;
    for (regions) |region| {
        const distances = try shelterDistances(init.gpa, region);
        defer init.gpa.free(distances);
        var region_score: u128 = 0;
        for (region.robots) |robot| {
            const instructions = try shortestInstructions(init.gpa, region, &.{robot}, distances);
            defer init.gpa.free(instructions);
            region_score += instructions.len;
        }
        part_one = try std.math.mul(u128, part_one, region_score);

        const instructions = try shortestInstructions(init.gpa, region, region.robots, distances);
        defer init.gpa.free(instructions);
        part_two = try std.math.mul(u128, part_two, instructions.len);
    }
    std.debug.print("Part one: {d}\nPart two: {d}\n", .{ part_one, part_two });
}
