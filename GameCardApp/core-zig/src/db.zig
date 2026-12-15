// =============================================================================
// db.zig — SQLite wrapper + full schema + C ABI exports
// =============================================================================
const std  = @import("std");
const json = std.json;
const mem  = std.mem;
const Allocator = std.mem.Allocator;

const c = @cImport({ @cInclude("sqlite3.h"); });

var gpa = std.heap.GeneralPurposeAllocator(.{}){};
const alloc: Allocator = gpa.allocator();

pub const Handle = struct { db: *c.sqlite3 };

// ── Open / Close ──────────────────────────────────────────────────────────────
export fn db_open(path: [*:0]const u8) ?*anyopaque {
    var db: ?*c.sqlite3 = null;
    if (c.sqlite3_open(path, &db) != c.SQLITE_OK) {
        if (db) |d| _ = c.sqlite3_close(d);
        return null;
    }
    _ = c.sqlite3_exec(db.?, "PRAGMA journal_mode=WAL;", null, null, null);
    _ = c.sqlite3_exec(db.?, "PRAGMA synchronous=NORMAL;", null, null, null);
    _ = c.sqlite3_exec(db.?, "PRAGMA foreign_keys=ON;", null, null, null);
    _ = c.sqlite3_exec(db.?, "PRAGMA cache_size=-8000;", null, null, null);
    const h = alloc.create(Handle) catch return null;
    h.* = .{ .db = db.? };
    return h;
}

export fn db_close(handle: ?*anyopaque) void {
    if (handle) |h| {
        const hh: *Handle = @ptrCast(@alignCast(h));
        _ = c.sqlite3_close(hh.db);
        alloc.destroy(hh);
    }
}

export fn db_free_string(s: ?[*:0]const u8) void {
    if (s) |p| alloc.free(mem.span(p));
}

// ── Schema ────────────────────────────────────────────────────────────────────
export fn db_init_schema(handle: ?*anyopaque) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const schema =
        \\CREATE TABLE IF NOT EXISTS users (
        \\  id TEXT PRIMARY KEY, username TEXT NOT NULL,
        \\  display_name TEXT, coins INTEGER DEFAULT 0,
        \\  avatar_id TEXT DEFAULT 'avatar_default',
        \\  theme_id TEXT DEFAULT 'theme_dark',
        \\  stats TEXT DEFAULT '{}',
        \\  created_at INTEGER DEFAULT (strftime('%s','now')),
        \\  last_active INTEGER DEFAULT (strftime('%s','now'))
        \\);
        \\CREATE TABLE IF NOT EXISTS decks (
        \\  id TEXT PRIMARY KEY, owner_id TEXT, title TEXT NOT NULL,
        \\  description TEXT, cover_image TEXT, category TEXT,
        \\  tags TEXT DEFAULT '[]', lua_script TEXT DEFAULT 'default_quiz',
        \\  created_at INTEGER DEFAULT (strftime('%s','now')),
        \\  updated_at INTEGER DEFAULT (strftime('%s','now'))
        \\);
        \\CREATE TABLE IF NOT EXISTS questions (
        \\  id TEXT PRIMARY KEY, deck_id TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
        \\  type TEXT DEFAULT 'mcq', content TEXT NOT NULL,
        \\  image_path TEXT, options TEXT DEFAULT '[]',
        \\  correct_answer TEXT, explanation TEXT,
        \\  points INTEGER DEFAULT 10, time_limit INTEGER DEFAULT 30,
        \\  order_idx INTEGER DEFAULT 0,
        \\  created_at INTEGER DEFAULT (strftime('%s','now'))
        \\);
        \\CREATE TABLE IF NOT EXISTS assignments (
        \\  id TEXT PRIMARY KEY, deck_id TEXT REFERENCES decks(id),
        \\  assigned_by TEXT, title TEXT NOT NULL, description TEXT,
        \\  status TEXT DEFAULT 'active',
        \\  start_time INTEGER DEFAULT 0, end_time INTEGER DEFAULT 0,
        \\  mode TEXT DEFAULT 'quiz',
        \\  join_code TEXT UNIQUE, max_attempts INTEGER DEFAULT 1,
        \\  question_count INTEGER DEFAULT 0, cover_image TEXT,
        \\  created_at INTEGER DEFAULT (strftime('%s','now'))
        \\);
        \\CREATE TABLE IF NOT EXISTS sessions (
        \\  id TEXT PRIMARY KEY, user_id TEXT, assignment_id TEXT,
        \\  deck_id TEXT, started_at INTEGER, ended_at INTEGER,
        \\  score INTEGER DEFAULT 0, max_score INTEGER DEFAULT 0,
        \\  accuracy REAL DEFAULT 0.0, coins_earned INTEGER DEFAULT 0,
        \\  answers TEXT DEFAULT '[]',
        \\  status TEXT DEFAULT 'completed'
        \\);
        \\CREATE TABLE IF NOT EXISTS shop_items (
        \\  id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT,
        \\  type TEXT, price INTEGER DEFAULT 0,
        \\  asset_path TEXT, preview_path TEXT, is_active INTEGER DEFAULT 1
        \\);
        \\CREATE TABLE IF NOT EXISTS user_items (
        \\  user_id TEXT, item_id TEXT REFERENCES shop_items(id),
        \\  purchased_at INTEGER DEFAULT (strftime('%s','now')),
        \\  is_equipped INTEGER DEFAULT 0,
        \\  PRIMARY KEY(user_id, item_id)
        \\);
        \\CREATE TABLE IF NOT EXISTS quests (
        \\  id TEXT PRIMARY KEY, title TEXT, description TEXT,
        \\  type TEXT, target_value INTEGER DEFAULT 1,
        \\  reward_coins INTEGER DEFAULT 10, is_daily INTEGER DEFAULT 1,
        \\  lua_condition TEXT
        \\);
        \\CREATE TABLE IF NOT EXISTS user_quests (
        \\  user_id TEXT, quest_id TEXT REFERENCES quests(id),
        \\  progress INTEGER DEFAULT 0, completed_at INTEGER DEFAULT 0,
        \\  PRIMARY KEY(user_id, quest_id)
        \\);
        \\CREATE INDEX IF NOT EXISTS idx_q_deck   ON questions(deck_id);
        \\CREATE INDEX IF NOT EXISTS idx_s_user   ON sessions(user_id);
        \\CREATE INDEX IF NOT EXISTS idx_a_code   ON assignments(join_code);
        \\CREATE INDEX IF NOT EXISTS idx_a_status ON assignments(status);
    ;
    var errmsg: ?[*:0]u8 = null;
    if (c.sqlite3_exec(h.db, schema, null, null, &errmsg) != c.SQLITE_OK) {
        if (errmsg) |e| c.sqlite3_free(e);
        return -1;
    }
    return 0;
}

// ── Helpers ───────────────────────────────────────────────────────────────────
fn rowsToJson(h: *Handle, sql: []const u8) !?[*:0]u8 {
    var stmt: ?*c.sqlite3_stmt = null;
    const sql_z = try alloc.dupeZ(u8, sql);
    defer alloc.free(sql_z);

    if (c.sqlite3_prepare_v2(h.db, sql_z.ptr, -1, &stmt, null) != c.SQLITE_OK)
        return error.PrepareError;
    defer _ = c.sqlite3_finalize(stmt);

    var buf = std.ArrayList(u8).init(alloc);
    defer buf.deinit();
    try buf.append('[');
    var first = true;

    while (c.sqlite3_step(stmt) == c.SQLITE_ROW) {
        if (!first) try buf.append(',');
        first = false;
        try buf.append('{');
        const ncols = c.sqlite3_column_count(stmt);
        for (0..@intCast(ncols)) |i| {
            if (i > 0) try buf.append(',');
            const name = mem.span(c.sqlite3_column_name(stmt, @intCast(i)));
            try std.fmt.format(buf.writer(), "\"{s}\":", .{name});
            switch (c.sqlite3_column_type(stmt, @intCast(i))) {
                c.SQLITE_INTEGER => {
                    const v = c.sqlite3_column_int64(stmt, @intCast(i));
                    try std.fmt.format(buf.writer(), "{d}", .{v});
                },
                c.SQLITE_FLOAT => {
                    const v = c.sqlite3_column_double(stmt, @intCast(i));
                    try std.fmt.format(buf.writer(), "{d}", .{v});
                },
                c.SQLITE_TEXT => {
                    const v = mem.span(c.sqlite3_column_text(stmt, @intCast(i)));
                    // Escape JSON string
                    try buf.append('"');
                    for (v) |ch| {
                        if (ch == '"')  try buf.appendSlice("\\\"")
                        else if (ch == '\\') try buf.appendSlice("\\\\")
                        else if (ch == '\n') try buf.appendSlice("\\n")
                        else if (ch == '\r') try buf.appendSlice("\\r")
                        else try buf.append(ch);
                    }
                    try buf.append('"');
                },
                c.SQLITE_NULL => try buf.appendSlice("null"),
                else => try buf.appendSlice("null"),
            }
        }
        try buf.append('}');
    }
    try buf.append(']');
    const result = try alloc.dupeZ(u8, buf.items);
    return result.ptr;
}

fn exec(h: *Handle, sql: []const u8) bool {
    const sql_z = alloc.dupeZ(u8, sql) catch return false;
    defer alloc.free(sql_z);
    return c.sqlite3_exec(h.db, sql_z.ptr, null, null, null) == c.SQLITE_OK;
}

fn execBind(h: *Handle, sql: [:0]const u8, params: anytype) bool {
    var stmt: ?*c.sqlite3_stmt = null;
    if (c.sqlite3_prepare_v2(h.db, sql.ptr, -1, &stmt, null) != c.SQLITE_OK)
        return false;
    defer _ = c.sqlite3_finalize(stmt);
    inline for (params, 1..) |p, i| {
        const T = @TypeOf(p);
        if (T == []const u8 or T == [*:0]const u8) {
            const s: [*:0]const u8 = if (T == []const u8)
                (alloc.dupeZ(u8, p) catch return false).ptr
            else p;
            _ = c.sqlite3_bind_text(stmt, @intCast(i), s, -1, c.SQLITE_TRANSIENT);
        } else if (T == i64 or T == i32 or T == c_int) {
            _ = c.sqlite3_bind_int64(stmt, @intCast(i), @intCast(p));
        } else if (T == f64 or T == f32) {
            _ = c.sqlite3_bind_double(stmt, @intCast(i), @floatCast(p));
        }
    }
    return c.sqlite3_step(stmt) == c.SQLITE_DONE;
}

// ── User ──────────────────────────────────────────────────────────────────────
export fn db_upsert_user(handle: ?*anyopaque, json_str: [*:0]const u8) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const s = mem.span(json_str);
    const parsed = json.parseFromSlice(json.Value, alloc, s, .{}) catch return -1;
    defer parsed.deinit();
    const obj = parsed.value.object;

    const id   = (obj.get("id")           orelse return -1).string;
    const user = (obj.get("username")     orelse json.Value{ .string = "player" }).string;
    const name = (obj.get("display_name") orelse json.Value{ .string = "Player" }).string;
    const coins = if (obj.get("coins")) |cv| cv.integer else 0;
    const avatar = (obj.get("avatar_id") orelse json.Value{ .string = "avatar_default" }).string;
    const theme  = (obj.get("theme_id")  orelse json.Value{ .string = "theme_dark" }).string;

    var stats_buf = std.ArrayList(u8).init(alloc);
    defer stats_buf.deinit();
    if (obj.get("stats")) |sv| {
        json.stringify(sv, .{}, stats_buf.writer()) catch {};
    } else {
        stats_buf.appendSlice("{}") catch {};
    }

    const sql =
        \\INSERT INTO users(id,username,display_name,coins,avatar_id,theme_id,stats)
        \\VALUES(?1,?2,?3,?4,?5,?6,?7)
        \\ON CONFLICT(id) DO UPDATE SET
        \\  username=excluded.username, display_name=excluded.display_name,
        \\  coins=excluded.coins, avatar_id=excluded.avatar_id,
        \\  theme_id=excluded.theme_id, stats=excluded.stats,
        \\  last_active=strftime('%s','now')
    ;
    var stmt: ?*c.sqlite3_stmt = null;
    if (c.sqlite3_prepare_v2(h.db, sql, -1, &stmt, null) != c.SQLITE_OK) return -1;
    defer _ = c.sqlite3_finalize(stmt);

    const id_z    = alloc.dupeZ(u8, id)    catch return -1; defer alloc.free(id_z);
    const user_z  = alloc.dupeZ(u8, user)  catch return -1; defer alloc.free(user_z);
    const name_z  = alloc.dupeZ(u8, name)  catch return -1; defer alloc.free(name_z);
    const avat_z  = alloc.dupeZ(u8, avatar) catch return -1; defer alloc.free(avat_z);
    const theme_z = alloc.dupeZ(u8, theme) catch return -1; defer alloc.free(theme_z);
    const stats_z = alloc.dupeZ(u8, stats_buf.items) catch return -1; defer alloc.free(stats_z);

    _ = c.sqlite3_bind_text(stmt, 1, id_z.ptr,    -1, c.SQLITE_TRANSIENT);
    _ = c.sqlite3_bind_text(stmt, 2, user_z.ptr,  -1, c.SQLITE_TRANSIENT);
    _ = c.sqlite3_bind_text(stmt, 3, name_z.ptr,  -1, c.SQLITE_TRANSIENT);
    _ = c.sqlite3_bind_int64(stmt, 4, coins);
    _ = c.sqlite3_bind_text(stmt, 5, avat_z.ptr,  -1, c.SQLITE_TRANSIENT);
    _ = c.sqlite3_bind_text(stmt, 6, theme_z.ptr, -1, c.SQLITE_TRANSIENT);
    _ = c.sqlite3_bind_text(stmt, 7, stats_z.ptr, -1, c.SQLITE_TRANSIENT);

    return if (c.sqlite3_step(stmt) == c.SQLITE_DONE) 0 else -1;
}

export fn db_get_user(handle: ?*anyopaque, uid: [*:0]const u8) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql = std.fmt.allocPrint(alloc,
        "SELECT id,username,display_name,coins,avatar_id,theme_id,stats,created_at,last_active FROM users WHERE id='{s}' LIMIT 1",
        .{mem.span(uid)}) catch return null;
    defer alloc.free(sql);
    const rows = rowsToJson(h, sql) catch return null;
    // Unwrap array [{}] → {}
    if (rows) |r| {
        const s = mem.span(r);
        if (s.len > 2 and s[0] == '[') {
            const inner = s[1..s.len-1];
            const result = alloc.dupeZ(u8, inner) catch return null;
            alloc.free(mem.span(r));
            return result.ptr;
        }
    }
    return rows;
}

export fn db_get_user_stats(handle: ?*anyopaque, uid: [*:0]const u8) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql = std.fmt.allocPrint(alloc,
        \\SELECT COUNT(*) as total_sessions,
        \\  SUM(CASE WHEN status='completed' THEN 1 ELSE 0 END) as completed,
        \\  AVG(accuracy) as avg_accuracy, SUM(coins_earned) as total_coins
        \\FROM sessions WHERE user_id='{s}'
        , .{mem.span(uid)}) catch return null;
    defer alloc.free(sql);
    return rowsToJson(h, sql) catch null;
}

// ── Deck ──────────────────────────────────────────────────────────────────────
export fn db_list_decks(handle: ?*anyopaque, owner_id: [*:0]const u8) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql = std.fmt.allocPrint(alloc,
        "SELECT d.*, COUNT(q.id) as question_count FROM decks d LEFT JOIN questions q ON q.deck_id=d.id WHERE d.owner_id='{s}' GROUP BY d.id ORDER BY d.updated_at DESC",
        .{mem.span(owner_id)}) catch return null;
    defer alloc.free(sql);
    return rowsToJson(h, sql) catch null;
}

export fn db_get_deck(handle: ?*anyopaque, deck_id: [*:0]const u8) ?[*:0]u8 {
    // Trả về deck JSON với mảng questions nhúng
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const did = mem.span(deck_id);

    // Lấy deck info
    const deck_sql = std.fmt.allocPrint(alloc,
        "SELECT * FROM decks WHERE id='{s}' LIMIT 1", .{did}) catch return null;
    defer alloc.free(deck_sql);

    const q_sql = std.fmt.allocPrint(alloc,
        "SELECT * FROM questions WHERE deck_id='{s}' ORDER BY order_idx", .{did}) catch return null;
    defer alloc.free(q_sql);

    const deck_rows = rowsToJson(h, deck_sql) catch return null;
    defer if (deck_rows) |r| alloc.free(mem.span(r));
    const q_rows = rowsToJson(h, q_sql) catch return null;
    defer if (q_rows) |r| alloc.free(mem.span(r));

    if (deck_rows == null) return null;
    const deck_s = mem.span(deck_rows.?);
    if (deck_s.len < 3) return null; // empty array

    // Nhúng questions vào deck object: [{...deck..., "questions": [...]}]
    // Strip outer [] của deck, thêm questions field
    const deck_obj = deck_s[1..deck_s.len-1]; // remove [ ]
    const qs = if (q_rows) |qr| mem.span(qr) else "[]";

    const merged = std.fmt.allocPrint(alloc, "{{{s},\"questions\":{s}}}",
        .{deck_obj[1..deck_obj.len-1], qs}) catch return null; // strip {} from deck_obj then reinsert
    const result = alloc.dupeZ(u8, merged) catch return null;
    alloc.free(merged);
    return result.ptr;
}

export fn db_save_deck(handle: ?*anyopaque, json_str: [*:0]const u8) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const s = mem.span(json_str);
    const parsed = json.parseFromSlice(json.Value, alloc, s, .{}) catch return -1;
    defer parsed.deinit();
    const obj = parsed.value.object;

    const id    = (obj.get("id")          orelse return -1).string;
    const owner = (obj.get("owner_id")    orelse json.Value{ .string = "" }).string;
    const title = (obj.get("title")       orelse return -1).string;
    const desc  = (obj.get("description") orelse json.Value{ .string = "" }).string;
    const cat   = (obj.get("category")    orelse json.Value{ .string = "" }).string;
    const lua   = (obj.get("lua_script")  orelse json.Value{ .string = "default_quiz" }).string;

    const sql =
        \\INSERT INTO decks(id,owner_id,title,description,category,lua_script,updated_at)
        \\VALUES(?1,?2,?3,?4,?5,?6,strftime('%s','now'))
        \\ON CONFLICT(id) DO UPDATE SET
        \\  title=excluded.title, description=excluded.description,
        \\  category=excluded.category, lua_script=excluded.lua_script,
        \\  updated_at=excluded.updated_at
    ;
    var stmt: ?*c.sqlite3_stmt = null;
    if (c.sqlite3_prepare_v2(h.db, sql, -1, &stmt, null) != c.SQLITE_OK) return -1;
    defer _ = c.sqlite3_finalize(stmt);

    inline for (.{id, owner, title, desc, cat, lua}, 1..) |v, i| {
        const vz = alloc.dupeZ(u8, v) catch return -1;
        defer alloc.free(vz);
        _ = c.sqlite3_bind_text(stmt, @intCast(i), vz.ptr, -1, c.SQLITE_TRANSIENT);
    }
    if (c.sqlite3_step(stmt) != c.SQLITE_DONE) return -1;

    // Upsert questions
    if (obj.get("questions")) |qs| {
        if (qs == .array) {
            for (qs.array.items) |q| {
                if (q != .object) continue;
                const qobj = q.object;
                const qid  = (qobj.get("id")      orelse continue).string;
                const qcont= (qobj.get("content")  orelse continue).string;
                const qtype= (qobj.get("type")     orelse json.Value{.string="mcq"}).string;
                const qans = (qobj.get("correct_answer") orelse json.Value{.string=""}).string;
                const qexpl= (qobj.get("explanation")    orelse json.Value{.string=""}).string;
                const qpts = if (qobj.get("points")) |pv| pv.integer else 10;
                const qtim = if (qobj.get("time_limit")) |tv| tv.integer else 30;
                const qord = if (qobj.get("order_idx")) |ov| ov.integer else 0;

                var opts_buf = std.ArrayList(u8).init(alloc);
                defer opts_buf.deinit();
                if (qobj.get("options")) |optv| {
                    json.stringify(optv, .{}, opts_buf.writer()) catch {};
                } else { opts_buf.appendSlice("[]") catch {}; }

                const qsql =
                    \\INSERT INTO questions(id,deck_id,type,content,options,correct_answer,explanation,points,time_limit,order_idx)
                    \\VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)
                    \\ON CONFLICT(id) DO UPDATE SET
                    \\  content=excluded.content, options=excluded.options,
                    \\  correct_answer=excluded.correct_answer, explanation=excluded.explanation,
                    \\  points=excluded.points, time_limit=excluded.time_limit,
                    \\  order_idx=excluded.order_idx
                ;
                var qstmt: ?*c.sqlite3_stmt = null;
                if (c.sqlite3_prepare_v2(h.db, qsql, -1, &qstmt, null) != c.SQLITE_OK) continue;
                defer _ = c.sqlite3_finalize(qstmt);
                const qid_z  = alloc.dupeZ(u8, qid)   catch continue; defer alloc.free(qid_z);
                const id_z2  = alloc.dupeZ(u8, id)    catch continue; defer alloc.free(id_z2);
                const qtype_z= alloc.dupeZ(u8, qtype) catch continue; defer alloc.free(qtype_z);
                const qcont_z= alloc.dupeZ(u8, qcont) catch continue; defer alloc.free(qcont_z);
                const opts_z = alloc.dupeZ(u8, opts_buf.items) catch continue; defer alloc.free(opts_z);
                const qans_z = alloc.dupeZ(u8, qans)  catch continue; defer alloc.free(qans_z);
                const qexpl_z= alloc.dupeZ(u8, qexpl) catch continue; defer alloc.free(qexpl_z);
                _ = c.sqlite3_bind_text(qstmt, 1, qid_z.ptr,   -1, c.SQLITE_TRANSIENT);
                _ = c.sqlite3_bind_text(qstmt, 2, id_z2.ptr,   -1, c.SQLITE_TRANSIENT);
                _ = c.sqlite3_bind_text(qstmt, 3, qtype_z.ptr, -1, c.SQLITE_TRANSIENT);
                _ = c.sqlite3_bind_text(qstmt, 4, qcont_z.ptr, -1, c.SQLITE_TRANSIENT);
                _ = c.sqlite3_bind_text(qstmt, 5, opts_z.ptr,  -1, c.SQLITE_TRANSIENT);
                _ = c.sqlite3_bind_text(qstmt, 6, qans_z.ptr,  -1, c.SQLITE_TRANSIENT);
                _ = c.sqlite3_bind_text(qstmt, 7, qexpl_z.ptr, -1, c.SQLITE_TRANSIENT);
                _ = c.sqlite3_bind_int64(qstmt, 8, qpts);
                _ = c.sqlite3_bind_int64(qstmt, 9, qtim);
                _ = c.sqlite3_bind_int64(qstmt, 10, qord);
                _ = c.sqlite3_step(qstmt);
            }
        }
    }
    return 0;
}

export fn db_delete_deck(handle: ?*anyopaque, deck_id: [*:0]const u8) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const sql = std.fmt.allocPrint(alloc,
        "DELETE FROM decks WHERE id='{s}'", .{mem.span(deck_id)}) catch return -1;
    defer alloc.free(sql);
    return if (exec(h, sql)) 0 else -1;
}

// ── Assignments ───────────────────────────────────────────────────────────────
export fn db_list_assignments(handle: ?*anyopaque, user_id: [*:0]const u8) ?[*:0]u8 {
    _ = user_id; // trong MVP: trả tất cả active assignments
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql =
        \\SELECT a.*, d.title as deck_title, d.cover_image,
        \\  (SELECT COUNT(*) FROM questions WHERE deck_id=a.deck_id) as question_count
        \\FROM assignments a LEFT JOIN decks d ON d.id=a.deck_id
        \\WHERE a.status IN ('active','completed')
        \\ORDER BY a.end_time ASC, a.created_at DESC
    ;
    return rowsToJson(h, sql) catch null;
}

export fn db_get_assignment_by_code(handle: ?*anyopaque, code: [*:0]const u8) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql = std.fmt.allocPrint(alloc,
        \\SELECT a.*, d.title as deck_title, d.cover_image,
        \\  (SELECT COUNT(*) FROM questions WHERE deck_id=a.deck_id) as question_count
        \\FROM assignments a LEFT JOIN decks d ON d.id=a.deck_id
        \\WHERE a.join_code='{s}' AND a.status='active' LIMIT 1
        , .{mem.span(code)}) catch return null;
    defer alloc.free(sql);
    const rows = rowsToJson(h, sql) catch return null;
    if (rows) |r| {
        const s = mem.span(r);
        if (s.len > 4) {
            const inner = s[1..s.len-1];
            const result = alloc.dupeZ(u8, inner) catch return null;
            alloc.free(s);
            return result.ptr;
        }
        alloc.free(s);
    }
    return null;
}

export fn db_save_assignment(handle: ?*anyopaque, json_str: [*:0]const u8) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const s = mem.span(json_str);
    const parsed = json.parseFromSlice(json.Value, alloc, s, .{}) catch return -1;
    defer parsed.deinit();
    const obj = parsed.value.object;

    const id    = (obj.get("id")          orelse return -1).string;
    const deck  = (obj.get("deck_id")     orelse json.Value{.string=""}).string;
    const by    = (obj.get("assigned_by") orelse json.Value{.string=""}).string;
    const title = (obj.get("title")       orelse return -1).string;
    const desc  = (obj.get("description") orelse json.Value{.string=""}).string;
    const stat  = (obj.get("status")      orelse json.Value{.string="active"}).string;
    const mode  = (obj.get("mode")        orelse json.Value{.string="quiz"}).string;
    const code  = (obj.get("join_code")   orelse json.Value{.string=""}).string;
    const st    = if (obj.get("start_time")) |v| v.integer else 0;
    const et    = if (obj.get("end_time"))   |v| v.integer else 0;
    const ma    = if (obj.get("max_attempts")) |v| v.integer else 1;
    const qc    = if (obj.get("question_count")) |v| v.integer else 0;

    const sql =
        \\INSERT INTO assignments(id,deck_id,assigned_by,title,description,status,mode,join_code,start_time,end_time,max_attempts,question_count)
        \\VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12)
        \\ON CONFLICT(id) DO UPDATE SET
        \\  status=excluded.status, end_time=excluded.end_time
    ;
    var stmt: ?*c.sqlite3_stmt = null;
    if (c.sqlite3_prepare_v2(h.db, sql, -1, &stmt, null) != c.SQLITE_OK) return -1;
    defer _ = c.sqlite3_finalize(stmt);

    inline for (.{id, deck, by, title, desc, stat, mode, code}, 1..) |v, i| {
        const vz = alloc.dupeZ(u8, v) catch return -1; defer alloc.free(vz);
        _ = c.sqlite3_bind_text(stmt, @intCast(i), vz.ptr, -1, c.SQLITE_TRANSIENT);
    }
    _ = c.sqlite3_bind_int64(stmt, 9,  st);
    _ = c.sqlite3_bind_int64(stmt, 10, et);
    _ = c.sqlite3_bind_int64(stmt, 11, ma);
    _ = c.sqlite3_bind_int64(stmt, 12, qc);
    return if (c.sqlite3_step(stmt) == c.SQLITE_DONE) 0 else -1;
}

// ── Sessions ──────────────────────────────────────────────────────────────────
export fn db_list_sessions(handle: ?*anyopaque, user_id: [*:0]const u8) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql = std.fmt.allocPrint(alloc,
        "SELECT * FROM sessions WHERE user_id='{s}' ORDER BY started_at DESC LIMIT 100",
        .{mem.span(user_id)}) catch return null;
    defer alloc.free(sql);
    return rowsToJson(h, sql) catch null;
}

export fn db_save_session(handle: ?*anyopaque, json_str: [*:0]const u8) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const s = mem.span(json_str);
    const parsed = json.parseFromSlice(json.Value, alloc, s, .{}) catch return -1;
    defer parsed.deinit();
    const obj = parsed.value.object;

    const id    = (obj.get("id")            orelse return -1).string;
    const uid   = (obj.get("user_id")       orelse return -1).string;
    const aid   = (obj.get("assignment_id") orelse json.Value{.string=""}).string;
    const did   = (obj.get("deck_id")       orelse json.Value{.string=""}).string;
    const stat  = (obj.get("status")        orelse json.Value{.string="completed"}).string;
    const st    = if (obj.get("started_at"))    |v| v.integer else 0;
    const et    = if (obj.get("ended_at"))      |v| v.integer else 0;
    const score = if (obj.get("score"))         |v| v.integer else 0;
    const maxsc = if (obj.get("max_score"))     |v| v.integer else 0;
    const acc   = if (obj.get("accuracy"))      |v| v.float   else 0.0;
    const coins = if (obj.get("coins_earned"))  |v| v.integer else 0;

    var ans_buf = std.ArrayList(u8).init(alloc); defer ans_buf.deinit();
    if (obj.get("answers")) |av| json.stringify(av, .{}, ans_buf.writer()) catch {}
    else ans_buf.appendSlice("[]") catch {};

    const sql =
        \\INSERT OR REPLACE INTO sessions
        \\(id,user_id,assignment_id,deck_id,started_at,ended_at,score,max_score,accuracy,coins_earned,answers,status)
        \\VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12)
    ;
    var stmt: ?*c.sqlite3_stmt = null;
    if (c.sqlite3_prepare_v2(h.db, sql, -1, &stmt, null) != c.SQLITE_OK) return -1;
    defer _ = c.sqlite3_finalize(stmt);

    inline for (.{id, uid, aid, did, stat}, 1..) |v, i| {
        const vz = alloc.dupeZ(u8, v) catch return -1; defer alloc.free(vz);
        _ = c.sqlite3_bind_text(stmt, @intCast(i), vz.ptr, -1, c.SQLITE_TRANSIENT);
    }
    _ = c.sqlite3_bind_int64(stmt, 5,  st);
    _ = c.sqlite3_bind_int64(stmt, 6,  et);
    _ = c.sqlite3_bind_int64(stmt, 7,  score);
    _ = c.sqlite3_bind_int64(stmt, 8,  maxsc);
    _ = c.sqlite3_bind_double(stmt, 9, acc);
    _ = c.sqlite3_bind_int64(stmt, 10, coins);
    const ans_z = alloc.dupeZ(u8, ans_buf.items) catch return -1; defer alloc.free(ans_z);
    _ = c.sqlite3_bind_text(stmt, 11, ans_z.ptr, -1, c.SQLITE_TRANSIENT);
    const stat_z = alloc.dupeZ(u8, stat) catch return -1; defer alloc.free(stat_z);
    _ = c.sqlite3_bind_text(stmt, 12, stat_z.ptr, -1, c.SQLITE_TRANSIENT);
    return if (c.sqlite3_step(stmt) == c.SQLITE_DONE) 0 else -1;
}

export fn db_get_session(handle: ?*anyopaque, sid: [*:0]const u8) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql = std.fmt.allocPrint(alloc,
        "SELECT * FROM sessions WHERE id='{s}' LIMIT 1", .{mem.span(sid)}) catch return null;
    defer alloc.free(sql);
    return rowsToJson(h, sql) catch null;
}

// ── Shop ──────────────────────────────────────────────────────────────────────
export fn db_list_shop_items(handle: ?*anyopaque) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    return rowsToJson(h, "SELECT * FROM shop_items WHERE is_active=1 ORDER BY type, price") catch null;
}

export fn db_purchase_item(handle: ?*anyopaque, uid: [*:0]const u8, iid: [*:0]const u8) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const sql = std.fmt.allocPrint(alloc,
        "INSERT OR IGNORE INTO user_items(user_id,item_id) VALUES('{s}','{s}')",
        .{mem.span(uid), mem.span(iid)}) catch return -1;
    defer alloc.free(sql);
    return if (exec(h, sql)) 0 else -1;
}

export fn db_equip_item(handle: ?*anyopaque, uid: [*:0]const u8, iid: [*:0]const u8) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    // Lấy type của item
    const type_sql = std.fmt.allocPrint(alloc,
        "SELECT type FROM shop_items WHERE id='{s}'", .{mem.span(iid)}) catch return -1;
    defer alloc.free(type_sql);

    var stmt: ?*c.sqlite3_stmt = null;
    if (c.sqlite3_prepare_v2(h.db, type_sql.ptr, -1, &stmt, null) != c.SQLITE_OK) return -1;
    defer _ = c.sqlite3_finalize(stmt);
    var item_type: []const u8 = "badge";
    if (c.sqlite3_step(stmt) == c.SQLITE_ROW) {
        item_type = mem.span(c.sqlite3_column_text(stmt, 0));
    }

    // Unequip same type
    const unequip = std.fmt.allocPrint(alloc,
        "UPDATE user_items SET is_equipped=0 WHERE user_id='{s}' AND item_id IN (SELECT id FROM shop_items WHERE type='{s}')",
        .{mem.span(uid), item_type}) catch return -1;
    defer alloc.free(unequip);
    _ = exec(h, unequip);

    // Equip new
    const equip = std.fmt.allocPrint(alloc,
        "UPDATE user_items SET is_equipped=1 WHERE user_id='{s}' AND item_id='{s}'",
        .{mem.span(uid), mem.span(iid)}) catch return -1;
    defer alloc.free(equip);
    return if (exec(h, equip)) 0 else -1;
}

// ── Quests ────────────────────────────────────────────────────────────────────
export fn db_list_quests(handle: ?*anyopaque, uid: [*:0]const u8) ?[*:0]u8 {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return null));
    const sql = std.fmt.allocPrint(alloc,
        \\SELECT q.*, COALESCE(uq.progress,0) as progress,
        \\  COALESCE(uq.completed_at,0) as completed_at
        \\FROM quests q
        \\LEFT JOIN user_quests uq ON uq.quest_id=q.id AND uq.user_id='{s}'
        \\ORDER BY q.is_daily DESC, q.reward_coins DESC
        , .{mem.span(uid)}) catch return null;
    defer alloc.free(sql);
    return rowsToJson(h, sql) catch null;
}

export fn db_update_quest_progress(handle: ?*anyopaque, uid: [*:0]const u8,
                                    qid: [*:0]const u8, progress: c_int) c_int {
    const h: *Handle = @ptrCast(@alignCast(handle orelse return -1));
    const sql = std.fmt.allocPrint(alloc,
        \\INSERT INTO user_quests(user_id,quest_id,progress)
        \\VALUES('{s}','{s}',{d})
        \\ON CONFLICT(user_id,quest_id) DO UPDATE SET
        \\  progress=MAX(excluded.progress, user_quests.progress),
        \\  completed_at=CASE WHEN excluded.progress >= (SELECT target_value FROM quests WHERE id='{s}') THEN strftime('%s','now') ELSE user_quests.completed_at END
        , .{mem.span(uid), mem.span(qid), progress, mem.span(qid)}) catch return -1;
    defer alloc.free(sql);
    return if (exec(h, sql)) 0 else -1;
}
