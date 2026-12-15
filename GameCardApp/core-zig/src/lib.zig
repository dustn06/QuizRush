// =============================================================================
// lib.zig — Root entry for GameCardApp Zig core library
// Re-exports all submodules and provides top-level lifecycle exports.
//
// Comptime platform assertion: Windows or Linux only.
// =============================================================================
const std = @import("std");
const builtin = @import("builtin");
const mem = std.mem;

// ── Compile-time platform check ───────────────────────────────────────────────
comptime {
    const os = builtin.target.os.tag;
    if (os != .windows and os != .linux and os != .macos) {
        @compileError(
            "GameCardApp core: unsupported platform '" ++
            @tagName(os) ++
            "'. Supported: windows, linux, macos."
        );
    }
}

// ── Re-export all submodules ──────────────────────────────────────────────────
pub const db     = @import("db.zig");
pub const net    = @import("net.zig");
pub const assets = @import("assets.zig");

// ── Global allocator (shared, used by top-level exports) ─────────────────────
var gpa = std.heap.GeneralPurposeAllocator(.{}){};

// ── Version ───────────────────────────────────────────────────────────────────

export fn core_version() [*:0]const u8 {
    return "1.0.0";
}

// ── General free ─────────────────────────────────────────────────────────────
// Attempts to free memory allocated by any sub-module.
// Each sub-module has its own GPA; for safety, callers should use the
// typed free functions (db_free_string, net_free_string, asset_free_string).
// core_free is provided for interop convenience with single-GPA callers.

export fn core_free(ptr: ?*anyopaque) void {
    // We cannot safely free an opaque pointer without knowing its allocator.
    // Callers should prefer the module-specific free functions.
    // This export is provided as a no-op placeholder for ABI completeness;
    // real frees go through db_free_string / net_free_string / asset_free_string.
    _ = ptr;
}

// ── Library init / deinit ─────────────────────────────────────────────────────

/// Initialize the library. Must be called once before any other function.
/// Returns 0 on success.
export fn core_init() c_int {
    return 0;
}

/// Shut down the library and release global resources.
export fn core_deinit() void {
    _ = gpa.deinit();
}

// ── Convenience re-exports (flattened C ABI) ──────────────────────────────────
// These are already exported by their respective modules; listing them here
// documents the full public surface for the C header.

// DB
pub const db_open                 = db.db_open;
pub const db_close                = db.db_close;
pub const db_init_schema          = db.db_init_schema;
pub const db_upsert_user          = db.db_upsert_user;
pub const db_get_user             = db.db_get_user;
pub const db_get_user_stats       = db.db_get_user_stats;
pub const db_list_decks           = db.db_list_decks;
pub const db_get_deck             = db.db_get_deck;
pub const db_save_deck            = db.db_save_deck;
pub const db_delete_deck          = db.db_delete_deck;
pub const db_list_assignments     = db.db_list_assignments;
pub const db_get_assignment_by_code = db.db_get_assignment_by_code;
pub const db_save_assignment      = db.db_save_assignment;
pub const db_list_sessions        = db.db_list_sessions;
pub const db_save_session         = db.db_save_session;
pub const db_get_session          = db.db_get_session;
pub const db_list_shop_items      = db.db_list_shop_items;
pub const db_purchase_item        = db.db_purchase_item;
pub const db_equip_item           = db.db_equip_item;
pub const db_list_quests          = db.db_list_quests;
pub const db_update_quest_progress = db.db_update_quest_progress;
pub const db_free_string_db       = db.db_free_string;

// Net
pub const net_host_room           = net.net_host_room;
pub const net_room_broadcast      = net.net_room_broadcast;
pub const net_room_player_count   = net.net_room_player_count;
pub const net_room_get_players    = net.net_room_get_players;
pub const net_room_close          = net.net_room_close;
pub const net_join_room           = net.net_join_room;
pub const net_client_send         = net.net_client_send;
pub const net_client_poll         = net.net_client_poll;
pub const net_client_disconnect   = net.net_client_disconnect;
pub const net_discover_rooms      = net.net_discover_rooms;
pub const net_free_string_net     = net.net_free_string;

// Assets
pub const asset_load_image        = assets.asset_load_image;
pub const asset_free_image        = assets.asset_free_image;
pub const asset_pack_deck         = assets.asset_pack_deck;
pub const asset_unpack_deck       = assets.asset_unpack_deck;
pub const asset_gen_qr            = assets.asset_gen_qr;
pub const asset_load_wav          = assets.asset_load_wav;
pub const asset_free_wav          = assets.asset_free_wav;
pub const asset_free_buffer       = assets.asset_free_buffer;
pub const asset_free_string       = assets.asset_free_string;

// ── Tests ─────────────────────────────────────────────────────────────────────

test "core_version" {
    const ver = core_version();
    try std.testing.expectEqualStrings("1.0.0", mem.span(ver));
}

test "core_init_deinit" {
    try std.testing.expectEqual(@as(c_int, 0), core_init());
    // core_deinit not called in test to avoid GPA teardown before test runner finishes
}
