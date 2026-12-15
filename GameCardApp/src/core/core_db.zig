// =============================================================================
// core_db.zig — SQLite wrapper (dùng Zig's C interop)
// Wrap sqlite3 C API, trả kết quả query dưới dạng JSON string
// =============================================================================
const std = @import("std");
const Allocator = std.mem.Allocator;

// Link sqlite3 — cần sqlite3.lib / libsqlite3.a khi build
// Zig build.zig sẽ thêm linkSystemLibrary("sqlite3")
const c = @cImport({
    @cInclude("sqlite3.h");
});

pub const DbHandle = struct {
    db: *c.sqlite3,
    alloc: Allocator,
};

pub fn open(alloc: Allocator, path: []const u8) !*anyopaque {
    var db: ?*c.sqlite3 = null;
    const path_z = try alloc.dupeZ(u8, path);
    defer alloc.free(path_z);

    const rc = c.sqlite3_open(path_z.ptr, &db);
    if (rc != c.SQLITE_OK) {
        if (db) |d| _ = c.sqlite3_close(d);
        return error.DbOpenFailed;
    }

    // Tối ưu: WAL mode cho ghi an toàn, faster reads
    _ = c.sqlite3_exec(db.?, "PRAGMA journal_mode=WAL;", null, null, null);
    _ = c.sqlite3_exec(db.?, "PRAGMA synchronous=NORMAL;", null, null, null);
    _ = c.sqlite3_exec(db.?, "PRAGMA foreign_keys=ON;", null, null, null);

    const handle = try alloc.create(DbHandle);
    handle.* = .{ .db = db.?, .alloc = alloc };
    return handle;
}

pub fn close(handle: *anyopaque) void {
    const h: *DbHandle = @ptrCast(@alignCast(handle));
    _ = c.sqlite3_close(h.db);
    h.alloc.destroy(h);
}

/// Chạy SQL query, trả về JSON array của rows.
pub fn query(alloc: Allocator, handle: *anyopaque, sql: []const u8) !?[*:0]u8 {
    const h: *DbHandle = @ptrCast(@alignCast(handle));

    var stmt: ?*c.sqlite3_stmt = null;
    const sql_z = try alloc.dupeZ(u8, sql);
    defer alloc.free(sql_z);

    const rc = c.sqlite3_prepare_v2(h.db, sql_z.ptr, -1, &stmt, null);
    if (rc != c.SQLITE_OK) return error.PrepareError;
    defer _ = c.sqlite3_finalize(stmt);

    var result = std.ArrayList(u8).init(alloc);
    defer result.deinit();
    try result.append('[');
    var first_row = true;

    while (c.sqlite3_step(stmt) == c.SQLITE_ROW) {
        if (!first_row) try result.append(',');
        first_row = false;
        try result.append('{');

        const col_count = c.sqlite3_column_count(stmt);
        for (0..@intCast(col_count)) |i| {
            if (i > 0) try result.append(',');
            // column name
            const col_name = std.mem.span(c.sqlite3_column_name(stmt, @intCast(i)));
            try std.fmt.format(result.writer(), "\"{s}\":", .{col_name});
            // column value
            const col_type = c.sqlite3_column_type(stmt, @intCast(i));
            switch (col_type) {
                c.SQLITE_INTEGER => {
                    const v = c.sqlite3_column_int64(stmt, @intCast(i));
                    try std.fmt.format(result.writer(), "{d}", .{v});
                },
                c.SQLITE_FLOAT => {
                    const v = c.sqlite3_column_double(stmt, @intCast(i));
                    try std.fmt.format(result.writer(), "{d}", .{v});
                },
                c.SQLITE_TEXT => {
                    const v = std.mem.span(c.sqlite3_column_text(stmt, @intCast(i)));
                    try std.fmt.format(result.writer(), "\"{s}\"", .{v});
                },
                c.SQLITE_NULL => try result.appendSlice("null"),
                else => try result.appendSlice("null"),
            }
        }
        try result.append('}');
    }

    try result.append(']');

    const output = try alloc.dupeZ(u8, result.items);
    return output.ptr;
}

/// Khởi tạo schema database cho GameCardApp
pub fn initSchema(handle: *anyopaque) !void {
    const h: *DbHandle = @ptrCast(@alignCast(handle));

    const schema =
        \\CREATE TABLE IF NOT EXISTS decks (
        \\  id         TEXT PRIMARY KEY,
        \\  name       TEXT NOT NULL,
        \\  description TEXT,
        \\  author     TEXT,
        \\  created_at INTEGER DEFAULT (strftime('%s','now')),
        \\  updated_at INTEGER DEFAULT (strftime('%s','now'))
        \\);
        \\CREATE TABLE IF NOT EXISTS cards (
        \\  id          TEXT PRIMARY KEY,
        \\  deck_id     TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
        \\  question    TEXT NOT NULL,
        \\  answer      TEXT,
        \\  category    TEXT,
        \\  difficulty  INTEGER CHECK(difficulty BETWEEN 1 AND 5) DEFAULT 3,
        \\  hints       TEXT,     -- JSON array
        \\  image_path  TEXT,
        \\  qr_data     TEXT,
        \\  created_at  INTEGER DEFAULT (strftime('%s','now'))
        \\);
        \\CREATE TABLE IF NOT EXISTS sessions (
        \\  id          TEXT PRIMARY KEY,
        \\  deck_id     TEXT REFERENCES decks(id),
        \\  started_at  INTEGER,
        \\  ended_at    INTEGER,
        \\  scores      TEXT,     -- JSON object {team_name: score}
        \\  cards_drawn TEXT      -- JSON array of card IDs drawn
        \\);
        \\CREATE INDEX IF NOT EXISTS idx_cards_deck   ON cards(deck_id);
        \\CREATE INDEX IF NOT EXISTS idx_cards_diff   ON cards(difficulty);
        \\CREATE INDEX IF NOT EXISTS idx_cards_cat    ON cards(category);
    ;

    var errmsg: ?[*:0]u8 = null;
    const rc = c.sqlite3_exec(h.db, schema.ptr, null, null, &errmsg);
    if (rc != c.SQLITE_OK) {
        if (errmsg) |e| c.sqlite3_free(e);
        return error.SchemaInitFailed;
    }
}
