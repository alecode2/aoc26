const std = @import("std");

const NodeId = u64;
const NeighborSet = std.AutoHashMap(NodeId, void);
const Graph = std.AutoHashMap(NodeId, NeighborSet);
const DistanceMap = std.AutoHashMap(NodeId, usize);
const Point = struct { x: i64, y: i64 };
const Waypoint = struct { id: NodeId, world: Point };

const waypoints = [_]Waypoint{
    .{ .id = 1, .world = .{ .x = 47, .y = 30 } },
    .{ .id = 2, .world = .{ .x = 29, .y = 59 } },
    .{ .id = 3, .world = .{ .x = 56, .y = 35 } },
};

pub fn main(init: std.process.Init) !void {
    const graph = try parseGraph(init.arena.allocator(), @embedFile("day06.txt"));
    const corners = try findCorners(&graph);
    var corner_distances: [corners.len]DistanceMap = undefined;
    for (corners, 0..) |corner, i| {
        corner_distances[i] = try distancesFrom(&graph, corner);
    }

    // Part one: the center is farthest from its nearest corner.
    {
        var farthest: usize = 0;
        var center: std.ArrayList(NodeId) = .empty;
        defer center.deinit(graph.allocator);
        var nodes = graph.keyIterator();
        while (nodes.next()) |node| {
            var nearest: usize = std.math.maxInt(usize);
            for (&corner_distances) |*distances| {
                nearest = @min(nearest, distances.get(node.*).?);
            }
            if (nearest > farthest) {
                farthest = nearest;
                center.clearRetainingCapacity();
            }
            if (nearest == farthest) try center.append(graph.allocator, node.*);
        }
        std.debug.print("Center: {any}\n", .{center.items});
    }

    // Part two: two adjacent corners define local axes; the waypoints orient them.
    const from_a = &corner_distances[0];
    var b_index: usize = 1;
    for (corners[2..], 2..) |corner, i| {
        if (from_a.get(corner).? < from_a.get(corners[b_index]).?) b_index = i;
    }
    const side = from_a.get(corners[b_index]).?;
    const from_b = &corner_distances[b_index];

    var local_waypoints: [waypoints.len]Point = undefined;
    for (waypoints, &local_waypoints) |waypoint, *point| {
        point.* = try localPoint(waypoint.id, from_a, from_b, side);
    }

    const target_id = 2026;
    const local_target = try localPoint(target_id, from_a, from_b, side);
    const target = try alignToWaypoints(local_waypoints, local_target);
    std.debug.print("ID {d}: ({d}, {d})\n", .{ target_id, target.x, target.y });
}

fn parseGraph(arena: std.mem.Allocator, input: []const u8) !Graph {
    var graph = Graph.init(arena);
    var lines = std.mem.tokenizeAny(u8, input, "\r\n");
    while (lines.next()) |line| {
        const source_text, const neighbors_text =
            std.mem.cutScalar(u8, line, '-') orelse return error.MissingDash;
        const source = try std.fmt.parseInt(NodeId, source_text, 10);
        var neighbors = std.mem.splitScalar(u8, neighbors_text, ',');
        while (neighbors.next()) |text| {
            const neighbor = try std.fmt.parseInt(NodeId, text, 10);
            try addEdge(&graph, source, neighbor);
        }
    }
    return graph;
}

fn addNeighbor(graph: *Graph, node: NodeId, neighbor: NodeId) !void {
    const entry = try graph.getOrPut(node);
    if (!entry.found_existing) {
        entry.value_ptr.* = NeighborSet.init(graph.allocator);
    }
    try entry.value_ptr.put(neighbor, {});
}

fn addEdge(graph: *Graph, a: NodeId, b: NodeId) !void {
    try addNeighbor(graph, a, b);
    try addNeighbor(graph, b, a);
}

fn findCorners(graph: *const Graph) ![4]NodeId {
    var corners: [4]NodeId = undefined;
    var count: usize = 0;
    var nodes = graph.iterator();
    while (nodes.next()) |entry| {
        if (entry.value_ptr.count() != 2) continue;
        if (count == corners.len) return error.ExpectedFourCorners;
        corners[count] = entry.key_ptr.*;
        count += 1;
    }
    if (count != corners.len) return error.ExpectedFourCorners;
    return corners;
}

/// Shortest distance in edges from start to each reachable node.
fn distancesFrom(graph: *const Graph, start: NodeId) !DistanceMap {
    if (!graph.contains(start)) return error.UnknownNode;
    var distances = DistanceMap.init(graph.allocator);
    errdefer distances.deinit();

    var queue: std.ArrayList(NodeId) = .empty;
    defer queue.deinit(graph.allocator);

    try distances.put(start, 0);
    try queue.append(graph.allocator, start);

    var head: usize = 0;
    while (head < queue.items.len) : (head += 1) {
        const node = queue.items[head];
        const next_distance = distances.get(node).? + 1;

        var neighbors = graph.getPtr(node).?.keyIterator();
        while (neighbors.next()) |neighbor| {
            const entry = try distances.getOrPut(neighbor.*);
            if (entry.found_existing) continue;

            entry.value_ptr.* = next_distance;
            try queue.append(graph.allocator, neighbor.*);
        }
    }

    return distances;
}

fn localPoint(id: NodeId, from_a: *const DistanceMap, from_b: *const DistanceMap, side: usize) !Point {
    const da = from_a.get(id) orelse return error.UnknownNode;
    const db = from_b.get(id) orelse return error.UnknownNode;
    // da = x + y and db = (side - x) + y; subtracting cancels y.
    const x = (da + side - db) / 2;
    return .{ .x = @intCast(x), .y = @intCast(da - x) };
}

const Orientation = struct {
    swap_axes: bool,
    x_sign: i64,
    y_sign: i64,

    fn worldPoint(self: Orientation, point: Point, local_anchor: Point) Point {
        const dx = point.x - local_anchor.x;
        const dy = point.y - local_anchor.y;
        const anchor = waypoints[0].world;
        return .{
            .x = anchor.x + self.x_sign * (if (self.swap_axes) dy else dx),
            .y = anchor.y + self.y_sign * (if (self.swap_axes) dx else dy),
        };
    }
};

fn alignToWaypoints(local: [waypoints.len]Point, target: Point) !Point {
    // The first waypoint anchors the board. The others select its rotation or reflection.
    const signs = [_]i64{ -1, 1 };
    for ([_]bool{ false, true }) |swap| {
        for (signs) |sx| {
            for (signs) |sy| {
                const orientation: Orientation = .{ .swap_axes = swap, .x_sign = sx, .y_sign = sy };
                for (local[1..], waypoints[1..]) |point, waypoint| {
                    const world = orientation.worldPoint(point, local[0]);
                    if (world.x != waypoint.world.x or world.y != waypoint.world.y) break;
                } else {
                    return orientation.worldPoint(target, local[0]);
                }
            }
        }
    }
    return error.NoMatchingOrientation;
}
