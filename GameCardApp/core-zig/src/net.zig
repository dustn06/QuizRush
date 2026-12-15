// =============================================================================
// net.zig — LAN multiplayer socket layer for GameCardApp
// TCP with length-prefixed messages (4-byte big-endian + UTF-8 JSON payload)
// UDP broadcast for LAN room discovery
// =============================================================================
const std = @import("std");
const net = std.net;
const mem = std.mem;
const Allocator = std.mem.Allocator;

// ── Global allocator ──────────────────────────────────────────────────────────
var gpa = std.heap.GeneralPurposeAllocator(.{}){};
fn alloc() Allocator {
    return gpa.allocator();
}

// ── Constants ─────────────────────────────────────────────────────────────────
const MAX_MSG_SIZE: usize = 4 * 1024 * 1024; // 4 MB max message
const DISCOVERY_PORT: u16 = 54321;
const DISCOVERY_MAGIC = "GCAPP_DISCOVER";
const DISCOVERY_REPLY_PREFIX = "GCAPP_ROOM:";
const EVENT_QUEUE_CAP: usize = 256;

// ── Message framing helpers ───────────────────────────────────────────────────

/// Write a length-prefixed message: [4-byte big-endian len][payload]
fn writeMsg(writer: anytype, payload: []const u8) !void {
    const len = @as(u32, @intCast(payload.len));
    var hdr: [4]u8 = undefined;
    std.mem.writeInt(u32, &hdr, len, .big);
    try writer.writeAll(&hdr);
    try writer.writeAll(payload);
}

/// Read a length-prefixed message. Caller owns returned slice.
fn readMsg(a: Allocator, reader: anytype) ![]u8 {
    var hdr: [4]u8 = undefined;
    try reader.readNoEof(&hdr);
    const len = std.mem.readInt(u32, &hdr, .big);
    if (len == 0 or len > MAX_MSG_SIZE) return error.InvalidMessageLength;
    const buf = try a.alloc(u8, len);
    errdefer a.free(buf);
    try reader.readNoEof(buf);
    return buf;
}

// ── Player entry ──────────────────────────────────────────────────────────────

const Player = struct {
    id: []u8,
    name: []u8,
    ip: []u8,
    conn: net.Stream,
    mutex: std.Thread.Mutex,

    fn deinit(self: *Player, a: Allocator) void {
        a.free(self.id);
        a.free(self.name);
        a.free(self.ip);
        self.conn.close();
        a.destroy(self);
    }
};

// ── Room (host side) ──────────────────────────────────────────────────────────

pub const Room = struct {
    join_code: []u8,
    port: u16,
    name: []u8,
    server: net.Server,
    players: std.ArrayList(*Player),
    mutex: std.Thread.Mutex,
    running: std.atomic.Value(bool),
    accept_thread: ?std.Thread,

    fn init(a: Allocator, join_code: []const u8, port: u16) !*Room {
        const room = try a.create(Room);
        errdefer a.destroy(room);

        const addr = try net.Address.parseIp4("0.0.0.0", port);
        const server = try addr.listen(.{ .reuse_address = true });

        room.* = .{
            .join_code    = try a.dupe(u8, join_code),
            .port         = port,
            .name         = try a.dupe(u8, join_code),
            .server       = server,
            .players      = std.ArrayList(*Player).init(a),
            .mutex        = .{},
            .running      = std.atomic.Value(bool).init(true),
            .accept_thread = null,
        };
        return room;
    }

    fn deinit(self: *Room, a: Allocator) void {
        self.running.store(false, .release);
        self.server.deinit();
        {
            self.mutex.lock();
            defer self.mutex.unlock();
            for (self.players.items) |p| p.deinit(a);
            self.players.deinit();
        }
        a.free(self.join_code);
        a.free(self.name);
        a.destroy(self);
    }

    fn broadcast(self: *Room, msg: []const u8) void {
        self.mutex.lock();
        defer self.mutex.unlock();
        for (self.players.items) |p| {
            p.mutex.lock();
            defer p.mutex.unlock();
            writeMsg(p.conn.writer(), msg) catch {};
        }
    }

    fn addPlayer(self: *Room, player: *Player) void {
        self.mutex.lock();
        defer self.mutex.unlock();
        self.players.append(player) catch {};
    }

    fn removePlayer(self: *Room, player: *Player) void {
        self.mutex.lock();
        defer self.mutex.unlock();
        for (self.players.items, 0..) |p, i| {
            if (p == player) {
                _ = self.players.swapRemove(i);
                break;
            }
        }
    }
};

fn acceptLoop(room: *Room) void {
    while (room.running.load(.acquire)) {
        const a = alloc();
        const connection = room.server.accept() catch break;
        const player = a.create(Player) catch {
            connection.stream.close();
            continue;
        };

        // Read player hello: first message is their JSON
        const hello = readMsg(a, connection.stream.reader()) catch {
            connection.stream.close();
            a.destroy(player);
            continue;
        };
        defer a.free(hello);

        // Parse player JSON for id/name
        var pid: []u8 = a.dupe(u8, "unknown") catch {
            connection.stream.close();
            a.destroy(player);
            continue;
        };
        var pname: []u8 = a.dupe(u8, "Player") catch {
            a.free(pid);
            connection.stream.close();
            a.destroy(player);
            continue;
        };

        if (std.json.parseFromSlice(std.json.Value, a, hello, .{})) |parsed| {
            defer parsed.deinit();
            if (parsed.value == .object) {
                const obj = parsed.value.object;
                if (obj.get("id")) |v| {
                    if (v == .string) {
                        a.free(pid);
                        pid = a.dupe(u8, v.string) catch pid;
                    }
                }
                if (obj.get("name")) |v| {
                    if (v == .string) {
                        a.free(pname);
                        pname = a.dupe(u8, v.string) catch pname;
                    }
                }
            }
        } else |_| {}

        const ip_buf = std.fmt.allocPrint(a, "{}", .{connection.address}) catch
            (a.dupe(u8, "unknown") catch {
                a.free(pid); a.free(pname);
                connection.stream.close();
                a.destroy(player);
                continue;
            });

        player.* = .{
            .id    = pid,
            .name  = pname,
            .ip    = ip_buf,
            .conn  = connection.stream,
            .mutex = .{},
        };
        room.addPlayer(player);

        // Notify all players about new joiner
        const join_event = std.fmt.allocPrint(a,
            "{{\"event\":\"player_joined\",\"id\":\"{s}\",\"name\":\"{s}\"}}",
            .{ pid, pname }) catch continue;
        defer a.free(join_event);
        room.broadcast(join_event);
    }
}

// ── C ABI: Host ───────────────────────────────────────────────────────────────

export fn net_host_room(join_code: ?[*:0]const u8, port: c_int) ?*anyopaque {
    const a = alloc();
    const code = join_code orelse return null;
    const room = Room.init(a, mem.span(code), @intCast(port)) catch return null;

    // Start accept loop in background thread
    const thread = std.Thread.spawn(.{}, acceptLoop, .{room}) catch {
        room.deinit(a);
        return null;
    };
    room.accept_thread = thread;
    thread.detach();

    return room;
}

export fn net_room_broadcast(room_ptr: ?*anyopaque, event_json: ?[*:0]const u8) void {
    const room: *Room = @ptrCast(@alignCast(room_ptr orelse return));
    const msg = event_json orelse return;
    room.broadcast(mem.span(msg));
}

export fn net_room_player_count(room_ptr: ?*anyopaque) c_int {
    const room: *Room = @ptrCast(@alignCast(room_ptr orelse return 0));
    room.mutex.lock();
    defer room.mutex.unlock();
    return @intCast(room.players.items.len);
}

export fn net_room_get_players(room_ptr: ?*anyopaque) ?[*:0]u8 {
    const room: *Room = @ptrCast(@alignCast(room_ptr orelse return null));
    const a = alloc();

    room.mutex.lock();
    defer room.mutex.unlock();

    var buf = std.ArrayList(u8).init(a);
    defer buf.deinit();
    buf.append('[') catch return null;
    for (room.players.items, 0..) |p, i| {
        if (i > 0) buf.append(',') catch return null;
        std.fmt.format(buf.writer(),
            "{{\"id\":\"{s}\",\"name\":\"{s}\",\"ip\":\"{s}\"}}",
            .{ p.id, p.name, p.ip }) catch return null;
    }
    buf.append(']') catch return null;

    const result = a.dupeZ(u8, buf.items) catch return null;
    return result.ptr;
}

export fn net_room_close(room_ptr: ?*anyopaque) void {
    const room: *Room = @ptrCast(@alignCast(room_ptr orelse return));
    room.deinit(alloc());
}

// ── Client connection ─────────────────────────────────────────────────────────

pub const ClientConn = struct {
    stream: net.Stream,
    event_queue: std.ArrayList([]u8),
    mutex: std.Thread.Mutex,
    running: std.atomic.Value(bool),

    fn deinit(self: *ClientConn, a: Allocator) void {
        self.running.store(false, .release);
        self.stream.close();
        self.mutex.lock();
        defer self.mutex.unlock();
        for (self.event_queue.items) |item| a.free(item);
        self.event_queue.deinit();
        a.destroy(self);
    }
};

fn clientRecvLoop(conn: *ClientConn) void {
    const a = alloc();
    while (conn.running.load(.acquire)) {
        const msg = readMsg(a, conn.stream.reader()) catch break;
        conn.mutex.lock();
        if (conn.event_queue.items.len < EVENT_QUEUE_CAP) {
            conn.event_queue.append(msg) catch {
                a.free(msg);
                conn.mutex.unlock();
                continue;
            };
        } else {
            a.free(msg); // drop if queue full
        }
        conn.mutex.unlock();
    }
}

// ── C ABI: Client ─────────────────────────────────────────────────────────────

export fn net_join_room(
    host_ip: ?[*:0]const u8,
    port: c_int,
    player_json: ?[*:0]const u8,
) ?*anyopaque {
    const a = alloc();
    const ip_str = host_ip orelse return null;
    const pj = player_json orelse return null;

    const addr = net.Address.parseIp4(mem.span(ip_str), @intCast(port)) catch return null;
    const stream = net.tcpConnectToAddress(addr) catch return null;

    // Send hello
    writeMsg(stream.writer(), mem.span(pj)) catch {
        stream.close();
        return null;
    };

    const conn = a.create(ClientConn) catch {
        stream.close();
        return null;
    };
    conn.* = .{
        .stream      = stream,
        .event_queue = std.ArrayList([]u8).init(a),
        .mutex       = .{},
        .running     = std.atomic.Value(bool).init(true),
    };

    const thread = std.Thread.spawn(.{}, clientRecvLoop, .{conn}) catch {
        conn.deinit(a);
        return null;
    };
    thread.detach();

    return conn;
}

export fn net_client_send(conn_ptr: ?*anyopaque, event_json: ?[*:0]const u8) void {
    const conn: *ClientConn = @ptrCast(@alignCast(conn_ptr orelse return));
    const msg = event_json orelse return;
    writeMsg(conn.stream.writer(), mem.span(msg)) catch {};
}

export fn net_client_poll(conn_ptr: ?*anyopaque) ?[*:0]u8 {
    const conn: *ClientConn = @ptrCast(@alignCast(conn_ptr orelse return null));
    const a = alloc();
    conn.mutex.lock();
    defer conn.mutex.unlock();
    if (conn.event_queue.items.len == 0) return null;
    const msg = conn.event_queue.orderedRemove(0);
    defer a.free(msg);
    const result = a.dupeZ(u8, msg) catch return null;
    return result.ptr;
}

export fn net_client_disconnect(conn_ptr: ?*anyopaque) void {
    const conn: *ClientConn = @ptrCast(@alignCast(conn_ptr orelse return));
    conn.deinit(alloc());
}

// ── C ABI: LAN discovery ──────────────────────────────────────────────────────

export fn net_discover_rooms(timeout_ms: c_int) ?[*:0]u8 {
    // UDP broadcast discovery uses POSIX sockets; return empty array on Windows.
    const os = @import("builtin").target.os.tag;
    if (comptime (os == .windows)) {
        const a = alloc();
        const r = a.dupeZ(u8, "[]") catch return null;
        return r.ptr;
    }
    return discoverRooms(@intCast(timeout_ms)) catch null;
}

fn discoverRooms(timeout_ms: u64) !?[*:0]u8 {
    // This function body uses std.posix and is only reachable on non-Windows.
    if (comptime (@import("builtin").target.os.tag == .windows))
        @compileError("discoverRooms: unreachable on Windows");
    const a = alloc();
    var rooms = std.ArrayList(u8).init(a);
    defer rooms.deinit();
    try rooms.append('[');

    // Create UDP socket
    const sock = try std.posix.socket(
        std.posix.AF.INET,
        std.posix.SOCK.DGRAM,
        std.posix.IPPROTO.UDP,
    );
    defer std.posix.close(sock);

    // Enable broadcast
    const broadcast_val: c_int = 1;
    _ = std.posix.setsockopt(
        sock,
        std.posix.SOL.SOCKET,
        std.posix.SO.BROADCAST,
        mem.asBytes(&broadcast_val),
    ) catch {};

    // Bind to any
    const bind_addr = net.Address.initIp4(.{0,0,0,0}, 0);
    try std.posix.bind(sock, &bind_addr.any, bind_addr.getOsSockLen());

    // Set recv timeout
    const tv = std.posix.timeval{
        .sec  = @intCast(timeout_ms / 1000),
        .usec = @intCast((timeout_ms % 1000) * 1000),
    };
    _ = std.posix.setsockopt(
        sock,
        std.posix.SOL.SOCKET,
        std.posix.SO.RCVTIMEO,
        mem.asBytes(&tv),
    ) catch {};

    // Send broadcast
    const bcast_addr = net.Address.initIp4(.{255,255,255,255}, DISCOVERY_PORT);
    _ = std.posix.sendto(
        sock,
        DISCOVERY_MAGIC,
        0,
        &bcast_addr.any,
        bcast_addr.getOsSockLen(),
    ) catch {};

    // Collect replies
    const deadline = std.time.milliTimestamp() + @as(i64, @intCast(timeout_ms));
    var first = true;
    var recv_buf: [1024]u8 = undefined;
    var src_addr: std.posix.sockaddr = undefined;
    var src_len: std.posix.socklen_t = @sizeOf(std.posix.sockaddr);

    while (std.time.milliTimestamp() < deadline) {
        const n = std.posix.recvfrom(
            sock, &recv_buf, 0, &src_addr, &src_len,
        ) catch break;

        const reply = recv_buf[0..n];
        if (!mem.startsWith(u8, reply, DISCOVERY_REPLY_PREFIX)) continue;

        // Reply format: "GCAPP_ROOM:{port}:{code}:{name}"
        const data = reply[DISCOVERY_REPLY_PREFIX.len..];
        var parts = mem.splitScalar(u8, data, ':');
        const port_str = parts.next() orelse continue;
        const code     = parts.next() orelse continue;
        const name     = parts.next() orelse "";

        // Get IP from sender address
        const sender_addr = net.Address{ .any = src_addr };
        const ip_str = try std.fmt.allocPrint(a, "{}", .{sender_addr});
        defer a.free(ip_str);
        // Strip port from "ip:port"
        const ip_only = if (mem.lastIndexOfScalar(u8, ip_str, ':')) |idx|
            ip_str[0..idx]
        else
            ip_str;

        if (!first) try rooms.append(',');
        first = false;
        try std.fmt.format(rooms.writer(),
            "{{\"ip\":\"{s}\",\"port\":{s},\"code\":\"{s}\",\"name\":\"{s}\"}}",
            .{ ip_only, port_str, code, name });
    }

    try rooms.append(']');
    const result = try a.dupeZ(u8, rooms.items);
    return result.ptr;
}

/// Free a string returned by net_room_get_players, net_client_poll, net_discover_rooms.
export fn net_free_string(s: ?[*:0]u8) void {
    if (s) |p| alloc().free(mem.span(p));
}
