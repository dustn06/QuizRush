// =============================================================================
// core_io.zig — File I/O helpers + JSON deck validation
// =============================================================================
const std  = @import("std");
const fs   = std.fs;
const json = std.json;
const mem  = std.mem;
const Allocator = std.mem.Allocator;

/// Đọc file, trả về null-terminated string cấp phát bởi alloc.
pub fn readFileZ(alloc: Allocator, path: [*:0]const u8) !?[*:0]u8 {
    const path_slice = mem.span(path);
    const file = try fs.cwd().openFile(path_slice, .{});
    defer file.close();

    const content = try file.readToEndAlloc(alloc, 64 * 1024 * 1024); // max 64 MB
    // append null terminator
    const result = try alloc.realloc(content, content.len + 1);
    result[content.len] = 0;
    return @ptrCast(result.ptr);
}

/// Ghi file an toàn: ghi vào .tmp trước rồi rename (atomic trên NTFS).
pub fn writeFileAtomic(alloc: Allocator, path: [*:0]const u8, content: [*:0]const u8) !void {
    const path_slice = mem.span(path);
    const content_slice = mem.span(content);

    // tạo tên temp: path + ".tmp"
    const tmp_path = try std.fmt.allocPrint(alloc, "{s}.tmp", .{path_slice});
    defer alloc.free(tmp_path);

    {
        const file = try fs.cwd().createFile(tmp_path, .{});
        defer file.close();
        try file.writeAll(content_slice);
    }

    // rename .tmp → final (overwrites existing)
    try fs.cwd().rename(tmp_path, path_slice);
}

// ─────────────────────────────────────────────────────────────────────────────
// Deck JSON schema validation
// Expected structure:
// {
//   "id": "string",
//   "name": "string",
//   "cards": [
//     {
//       "id": "string",
//       "question": "string",
//       "answer": "string",          // optional nếu có hints
//       "category": "string",
//       "difficulty": 1-5,
//       "hints": ["string"],         // optional
//       "image_url": "string"        // optional
//     }
//   ]
// }
// ─────────────────────────────────────────────────────────────────────────────
pub fn validateDeck(alloc: Allocator, path: []const u8) !?[*:0]u8 {
    const file = fs.cwd().openFile(path, .{}) catch |e| {
        const msg = try std.fmt.allocPrintZ(alloc, "Cannot open file: {}", .{e});
        return msg.ptr;
    };
    defer file.close();

    const content = try file.readToEndAlloc(alloc, 32 * 1024 * 1024);
    defer alloc.free(content);

    var errors = std.ArrayList(u8).init(alloc);
    defer errors.deinit();
    const w = errors.writer();

    // Parse JSON
    const parsed = json.parseFromSlice(json.Value, alloc, content, .{}) catch {
        try w.writeAll("JSON parse error: invalid JSON\n");
        const msg = try std.fmt.allocPrintZ(alloc, "{s}", .{errors.items});
        return msg.ptr;
    };
    defer parsed.deinit();

    const root = parsed.value;
    if (root != .object) {
        try w.writeAll("Root must be a JSON object\n");
    } else {
        // Check required top-level fields
        const obj = root.object;
        if (obj.get("id") == null)   try w.writeAll("Missing field: id\n");
        if (obj.get("name") == null) try w.writeAll("Missing field: name\n");

        const cards_val = obj.get("cards") orelse {
            try w.writeAll("Missing field: cards\n");
            const msg = try std.fmt.allocPrintZ(alloc, "{s}", .{errors.items});
            return if (errors.items.len > 0) msg.ptr else null;
        };

        if (cards_val != .array) {
            try w.writeAll("Field 'cards' must be an array\n");
        } else {
            var seen_ids = std.StringHashMap(usize).init(alloc);
            defer seen_ids.deinit();

            for (cards_val.array.items, 0..) |card, i| {
                if (card != .object) {
                    try w.print("Card[{d}]: not an object\n", .{i});
                    continue;
                }
                const c = card.object;

                // required fields
                if (c.get("id") == null)       try w.print("Card[{d}]: missing 'id'\n", .{i});
                if (c.get("question") == null) try w.print("Card[{d}]: missing 'question'\n", .{i});
                if (c.get("category") == null) try w.print("Card[{d}]: missing 'category'\n", .{i});

                // answer or hints required
                const has_answer = c.get("answer") != null;
                const has_hints  = c.get("hints") != null;
                if (!has_answer and !has_hints) {
                    try w.print("Card[{d}]: must have 'answer' or 'hints'\n", .{i});
                }

                // difficulty range
                if (c.get("difficulty")) |diff| {
                    if (diff == .integer) {
                        const d = diff.integer;
                        if (d < 1 or d > 5) try w.print("Card[{d}]: difficulty must be 1-5\n", .{i});
                    } else {
                        try w.print("Card[{d}]: difficulty must be integer\n", .{i});
                    }
                }

                // duplicate ID check
                if (c.get("id")) |id_val| {
                    if (id_val == .string) {
                        const id_str = id_val.string;
                        if (seen_ids.get(id_str)) |prev_i| {
                            try w.print("Card[{d}]: duplicate id '{s}' (also at [{d}])\n", .{i, id_str, prev_i});
                        } else {
                            try seen_ids.put(id_str, i);
                        }
                    }
                }
            }
        }
    }

    if (errors.items.len == 0) return null; // valid

    const msg = try std.fmt.allocPrintZ(alloc, "{s}", .{errors.items});
    return msg.ptr;
}

test "validate_valid_deck" {
    const alloc = std.testing.allocator;
    // write temp file
    const deck =
        \\{"id":"d1","name":"Test","cards":[
        \\  {"id":"c1","question":"Q?","answer":"A","category":"fun","difficulty":3}
        \\]}
    ;
    const path = "zig-out/test_deck_valid.json";
    std.fs.cwd().makePath("zig-out") catch {};
    const f = try std.fs.cwd().createFile(path, .{});
    try f.writeAll(deck);
    f.close();

    const err = try validateDeck(alloc, path);
    try std.testing.expectEqual(@as(?[*:0]u8, null), err);
}

test "validate_missing_answer" {
    const alloc = std.testing.allocator;
    const deck =
        \\{"id":"d1","name":"Test","cards":[
        \\  {"id":"c1","question":"Q?","category":"fun","difficulty":2}
        \\]}
    ;
    const path = "zig-out/test_deck_no_answer.json";
    std.fs.cwd().makePath("zig-out") catch {};
    const f = try std.fs.cwd().createFile(path, .{});
    try f.writeAll(deck);
    f.close();

    const err = try validateDeck(alloc, path);
    try std.testing.expect(err != null);
    if (err) |e| alloc.free(std.mem.span(e));
}
