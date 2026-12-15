// =============================================================================
// GameCardApp — Zig Core Library
// Nhiệm vụ: I/O tệp, JSON parse/serialize, QR encode, quản lý bộ nhớ
// Expose toàn bộ qua C ABI để Nim gọi qua {.importc.}
// =============================================================================
const std    = @import("std");
const json   = std.json;
const fs     = std.fs;
const mem    = std.mem;
const Allocator = std.mem.Allocator;

pub const io     = @import("core_io.zig");
pub const qr     = @import("core_qr.zig");
pub const db     = @import("core_db.zig");

// ── Allocator toàn cục (arena per-operation) ─────────────────────────────────
var gpa = std.heap.GeneralPurposeAllocator(.{}){};
pub const global_alloc: Allocator = gpa.allocator();

// ─────────────────────────────────────────────────────────────────────────────
// C-ABI exports — Nim gọi qua pragma importc / dynlib
// ─────────────────────────────────────────────────────────────────────────────

/// Đọc toàn bộ file text, trả về con trỏ null-terminated.
/// Caller phải gọi core_free_string() sau khi dùng xong.
export fn core_read_file(path: [*:0]const u8) ?[*:0]u8 {
    return io.readFileZ(global_alloc, path) catch null;
}

/// Ghi nội dung text vào file (atomic write: ghi temp rồi rename).
/// Trả về 0 nếu thành công, khác 0 nếu lỗi.
export fn core_write_file(path: [*:0]const u8, content: [*:0]const u8) c_int {
    io.writeFileAtomic(global_alloc, path, content) catch return -1;
    return 0;
}

/// Giải phóng chuỗi do core_read_file cấp phát.
export fn core_free_string(ptr: ?[*:0]u8) void {
    if (ptr) |p| global_alloc.free(mem.span(p));
}

/// Sinh QR code từ text, lưu ra file PNG tại out_path.
/// Trả về 0 nếu OK.
export fn core_gen_qr_png(text: [*:0]const u8, out_path: [*:0]const u8, size_px: c_int) c_int {
    qr.generatePng(global_alloc, mem.span(text), mem.span(out_path), @intCast(size_px))
        catch return -1;
    return 0;
}

/// Mở hoặc tạo database SQLite tại path. Trả về handle (opaque pointer).
export fn core_db_open(path: [*:0]const u8) ?*anyopaque {
    return db.open(global_alloc, mem.span(path)) catch null;
}

/// Đóng database handle.
export fn core_db_close(handle: ?*anyopaque) void {
    if (handle) |h| db.close(h);
}

/// Thực thi câu SQL, trả về JSON string kết quả (mảng row objects).
/// Caller free bằng core_free_string.
export fn core_db_query(handle: ?*anyopaque, sql: [*:0]const u8) ?[*:0]u8 {
    const h = handle orelse return null;
    return db.query(global_alloc, h, mem.span(sql)) catch null;
}

/// Validate JSON deck file. Trả về null nếu hợp lệ, hoặc chuỗi mô tả lỗi.
export fn core_validate_deck(json_path: [*:0]const u8) ?[*:0]u8 {
    return io.validateDeck(global_alloc, mem.span(json_path)) catch null;
}

// ── Tests ────────────────────────────────────────────────────────────────────
test "core_write_and_read_roundtrip" {
    const path = "zig-out/test_roundtrip.txt";
    const content = "hello gamecard\x00";
    var result = core_write_file(path.ptr, content.ptr);
    try std.testing.expectEqual(@as(c_int, 0), result);
    const read_back = core_read_file(path.ptr) orelse return error.NullPointer;
    defer core_free_string(read_back);
    try std.testing.expectEqualStrings("hello gamecard", mem.span(read_back));
    _ = result;
}
