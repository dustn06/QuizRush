/**
 * gamecard_core.h
 * C API for the GameCardApp Zig core library.
 *
 * Build the shared library first:
 *   zig build                     → gamecard_core.dll / libgamecard_core.so
 *
 * Memory management:
 *   Functions returning `char*` allocate on an internal allocator.
 *   Always free with the matching *_free_string() call, never with libc free().
 *   Pixel data from asset_load_image must be freed with asset_free_image().
 *   WAV data must be freed with asset_free_buffer(ptr, size).
 */

#ifndef GAMECARD_CORE_H
#define GAMECARD_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ── Opaque handle typedefs ─────────────────────────────────────────────── */

typedef void* GCDbHandle;    /**< SQLite database handle */
typedef void* GCRoomHandle;  /**< LAN room host handle   */
typedef void* GCConnHandle;  /**< LAN client connection  */

/* ── Library lifecycle ──────────────────────────────────────────────────── */

/**
 * Returns the library version string (e.g. "1.0.0").
 * The returned pointer is a string literal — do NOT free it.
 */
const char* core_version(void);

/**
 * Initialize the library. Call once before any other function.
 * Returns 0 on success, non-zero on failure.
 */
int  core_init(void);

/**
 * Release global library resources. Call once at shutdown.
 */
void core_deinit(void);

/**
 * General-purpose free for opaque pointers.
 * Prefer the typed free functions (db_free_string, etc.) where possible.
 */
void core_free(void* ptr);

/* ═══════════════════════════════════════════════════════════════════════════
 * DATABASE  (db.zig)
 * ═══════════════════════════════════════════════════════════════════════════ */

/* ── DB lifecycle ────────────────────────────────────────────────────────── */

/**
 * Open or create a SQLite database at `path`.
 * Returns a GCDbHandle, or NULL on failure.
 * Always close with db_close() when done.
 */
GCDbHandle db_open(const char* path);

/**
 * Close a database handle opened with db_open().
 */
void db_close(GCDbHandle handle);

/**
 * Create all schema tables (idempotent — uses CREATE IF NOT EXISTS).
 * Returns 0 on success, -1 on failure.
 */
int db_init_schema(GCDbHandle handle);

/* ── User CRUD ───────────────────────────────────────────────────────────── */

/**
 * Insert or update a user from a JSON object.
 * Required fields: "id" (string), "username" (string).
 * Optional: "display_name", "coins" (int), "avatar_id", "theme_id".
 * Returns 0 on success, -1 on failure.
 *
 * Example JSON:
 *   {"id":"u1","username":"alice","display_name":"Alice","coins":100}
 */
int db_upsert_user(GCDbHandle handle, const char* json);

/**
 * Fetch a user by ID.
 * Returns a JSON object string, or "null" if not found.
 * Caller must free with db_free_string().
 */
char* db_get_user(GCDbHandle handle, const char* user_id);

/**
 * Get per-category accuracy statistics for a user.
 * Returns a JSON array of {category, attempts, avg_accuracy, total_score, total_coins}.
 * Caller must free with db_free_string().
 */
char* db_get_user_stats(GCDbHandle handle, const char* user_id);

/* ── Deck CRUD ───────────────────────────────────────────────────────────── */

/**
 * List all decks owned by `owner_id`, ordered by updated_at DESC.
 * Returns a JSON array (may be empty: "[]").
 * Caller must free with db_free_string().
 */
char* db_list_decks(GCDbHandle handle, const char* owner_id);

/**
 * Fetch a deck by ID, including its questions array.
 * Returns a JSON object with an extra "questions" key, or "null" if not found.
 * Caller must free with db_free_string().
 */
char* db_get_deck(GCDbHandle handle, const char* deck_id);

/**
 * Insert or update a deck from a JSON object.
 * Required fields: "id", "title".
 * Optional "questions" array is upserted atomically in the same transaction.
 * Returns 0 on success, -1 on failure.
 *
 * Question fields:
 *   id, type ("mcq"|"true_false"|"short"|"event"), content,
 *   options (JSON array string), correct_answer, points, time_limit, order_idx.
 */
int db_save_deck(GCDbHandle handle, const char* json);

/**
 * Delete a deck and its questions (CASCADE).
 * Returns 0 on success, -1 on failure.
 */
int db_delete_deck(GCDbHandle handle, const char* deck_id);

/* ── Assignments ─────────────────────────────────────────────────────────── */

/**
 * List active and upcoming assignments (status IN ('active','draft')
 * and end_time in the future or unset).
 * Returns a JSON array.
 * Caller must free with db_free_string().
 *
 * Note: `user_id` is accepted for future filtering but currently returns
 * all matching assignments.
 */
char* db_list_assignments(GCDbHandle handle, const char* user_id);

/**
 * Fetch an assignment by its join code.
 * Returns a JSON object or "null".
 * Caller must free with db_free_string().
 */
char* db_get_assignment_by_code(GCDbHandle handle, const char* code);

/**
 * Insert or update an assignment from a JSON object.
 * Required fields: "id", "deck_id", "title".
 * Returns 0 on success, -1 on failure.
 */
int db_save_assignment(GCDbHandle handle, const char* json);

/* ── Sessions / History ──────────────────────────────────────────────────── */

/**
 * List the 100 most recent sessions for `user_id`, ordered newest-first.
 * Returns a JSON array (answers field excluded for brevity).
 * Caller must free with db_free_string().
 */
char* db_list_sessions(GCDbHandle handle, const char* user_id);

/**
 * Insert or update a session from a JSON object (atomic transaction).
 * Required fields: "id".
 * When status is "completed", user coins are updated automatically.
 * Returns 0 on success, -1 on failure.
 *
 * Example JSON:
 *   {
 *     "id":"s1","user_id":"u1","deck_id":"d1",
 *     "started_at":1700000000,"ended_at":1700000060,
 *     "score":80,"max_score":100,"accuracy":0.8,
 *     "coins_earned":20,
 *     "answers":[{"question_id":"q1","chosen":"B","correct":"B","time_taken_ms":4200}],
 *     "status":"completed"
 *   }
 */
int db_save_session(GCDbHandle handle, const char* json);

/**
 * Fetch a session by ID (includes answers field).
 * Returns a JSON object or "null".
 * Caller must free with db_free_string().
 */
char* db_get_session(GCDbHandle handle, const char* session_id);

/* ── Shop ────────────────────────────────────────────────────────────────── */

/**
 * List all active shop items, ordered by type then price.
 * Returns a JSON array.
 * Caller must free with db_free_string().
 */
char* db_list_shop_items(GCDbHandle handle);

/**
 * Purchase an item for a user.
 * Deducts coins atomically; fails if user has insufficient coins or already owns the item.
 * Returns 0 on success, -1 on failure.
 */
int db_purchase_item(GCDbHandle handle, const char* user_id, const char* item_id);

/**
 * Equip an item for a user.
 * Automatically unequips other items of the same type.
 * Returns 0 on success, -1 on failure.
 */
int db_equip_item(GCDbHandle handle, const char* user_id, const char* item_id);

/* ── Quests ──────────────────────────────────────────────────────────────── */

/**
 * List all quests with the user's current progress.
 * Returns a JSON array including: id, title, description, type, target_value,
 * reward_coins, is_daily, lua_condition, progress, completed_at.
 * Caller must free with db_free_string().
 */
char* db_list_quests(GCDbHandle handle, const char* user_id);

/**
 * Update a user's progress on a quest.
 * Automatically marks the quest complete and awards coins when progress >= target_value.
 * Returns 0 on success, -1 on failure.
 */
int db_update_quest_progress(GCDbHandle handle, const char* user_id,
                             const char* quest_id, int progress);

/* ── DB memory management ────────────────────────────────────────────────── */

/**
 * Free a string returned by any db_* function.
 * Never pass pointers obtained from other sources.
 */
void db_free_string(const char* s);

/* ═══════════════════════════════════════════════════════════════════════════
 * NETWORK  (net.zig)
 * ═══════════════════════════════════════════════════════════════════════════ */

/* ── Host (server) side ──────────────────────────────────────────────────── */

/**
 * Start a TCP room server listening on `port`.
 * `join_code` is an arbitrary string identifying the room (sent in discovery replies).
 * Returns a GCRoomHandle, or NULL on failure.
 * Close with net_room_close() when done.
 *
 * The accept loop runs in a background thread.
 * Each connecting client must send a "hello" message as its first framed JSON:
 *   {"id":"player_id","name":"Display Name"}
 */
GCRoomHandle net_host_room(const char* join_code, int port);

/**
 * Broadcast a JSON event to all connected players.
 * The message is framed as: [4-byte big-endian length][UTF-8 JSON payload].
 */
void net_room_broadcast(GCRoomHandle room, const char* event_json);

/**
 * Returns the number of currently connected players.
 */
int net_room_player_count(GCRoomHandle room);

/**
 * Returns a JSON array of connected players:
 *   [{"id":"...","name":"...","ip":"..."}]
 * Caller must free with net_free_string().
 */
char* net_room_get_players(GCRoomHandle room);

/**
 * Close the room, disconnect all clients, and free resources.
 */
void net_room_close(GCRoomHandle room);

/* ── Client side ─────────────────────────────────────────────────────────── */

/**
 * Connect to a room at `host_ip:port` and send the hello message `player_json`.
 * Returns a GCConnHandle, or NULL on failure.
 * A background thread receives incoming events into an internal queue.
 * Disconnect with net_client_disconnect() when done.
 */
GCConnHandle net_join_room(const char* host_ip, int port, const char* player_json);

/**
 * Send a JSON event to the server (framed).
 */
void net_client_send(GCConnHandle conn, const char* event_json);

/**
 * Dequeue and return the next received event JSON, or NULL if the queue is empty.
 * Caller must free with net_free_string().
 * Non-blocking — call in your game loop.
 */
char* net_client_poll(GCConnHandle conn);

/**
 * Disconnect and free client connection resources.
 */
void net_client_disconnect(GCConnHandle conn);

/* ── LAN discovery ───────────────────────────────────────────────────────── */

/**
 * Broadcast a UDP discovery packet and collect replies for `timeout_ms` milliseconds.
 * Returns a JSON array: [{"ip":"...","port":N,"code":"...","name":"..."}]
 * Returns "[]" if no rooms found.
 * Caller must free with net_free_string().
 */
char* net_discover_rooms(int timeout_ms);

/* ── Net memory management ───────────────────────────────────────────────── */

/**
 * Free a string returned by any net_* function.
 */
void net_free_string(char* s);

/* ═══════════════════════════════════════════════════════════════════════════
 * ASSETS  (assets.zig)
 * ═══════════════════════════════════════════════════════════════════════════ */

/* ── Image ───────────────────────────────────────────────────────────────── */

/**
 * Load an image file and decode it to RGBA pixels (4 bytes per pixel).
 * Sets *w and *h to the image dimensions.
 * Returns a pointer to the pixel data, or NULL on failure.
 * Free with asset_free_image().
 *
 * Supported formats: PNG, JPG, BMP, TGA, GIF (via stb_image).
 */
unsigned char* asset_load_image(const char* path, int* w, int* h);

/**
 * Free pixel data returned by asset_load_image().
 */
void asset_free_image(unsigned char* pixels);

/* ── Deck bundle ─────────────────────────────────────────────────────────── */

/**
 * Pack a deck into a .gcpkg bundle archive.
 *
 * @param deck_json_path  Path to the deck JSON file (becomes "manifest.json" in archive).
 * @param assets_dir      Directory of asset files to include (may be empty or missing).
 * @param out_path        Output .gcpkg file path.
 *
 * Archive format: magic "GCPK" + 4-byte entry count, then per-entry:
 *   [2-byte name length][name][4-byte data length][data].
 * First entry is always "manifest.json".
 *
 * Returns 0 on success, -1 on failure.
 */
int asset_pack_deck(const char* deck_json_path, const char* assets_dir, const char* out_path);

/**
 * Unpack a .gcpkg bundle to `extract_dir`.
 * Returns the manifest.json content as a string, or "{}" on failure.
 * Caller must free with asset_free_string().
 *
 * File names are sanitized (path traversal is prevented).
 */
char* asset_unpack_deck(const char* pkg_path, const char* extract_dir);

/* ── QR code ─────────────────────────────────────────────────────────────── */

/**
 * Generate a QR code for `text` and save it as a PNG to `out_path`.
 * `size_px` is the desired image width/height in pixels (minimum ~10×version modules;
 * the actual size is rounded to a whole number of modules × scale).
 *
 * Uses error correction level L, byte mode, automatic version 1–10.
 * Maximum input length: ~274 bytes.
 *
 * Returns 0 on success, -1 on failure (data too long, write error, etc.).
 */
int asset_gen_qr(const char* text, const char* out_path, int size_px);

/* ── Audio ───────────────────────────────────────────────────────────────── */

/**
 * Load a WAV file and return raw PCM sample data.
 * Sets *size (byte count), *freq (sample rate Hz), *channels (1=mono, 2=stereo).
 * Returns a pointer to the sample buffer, or NULL on failure.
 *
 * Supports standard RIFF/PCM WAV files only (audio_format = 1).
 * Free with asset_free_buffer(ptr, size).
 */
unsigned char* asset_load_wav(const char* path, int* size, int* freq, int* channels);

/**
 * Free WAV sample data returned by asset_load_wav().
 * @param data  Pointer returned by asset_load_wav().
 * @param size  The *size value set by asset_load_wav().
 */
void asset_free_wav(unsigned char* data);

/**
 * Free a buffer of known size (generic; use for asset_load_wav data).
 */
void asset_free_buffer(unsigned char* data, int size);

/* ── Asset memory management ─────────────────────────────────────────────── */

/**
 * Free a string returned by asset_unpack_deck() or similar asset functions.
 */
void asset_free_string(const char* s);

#ifdef __cplusplus
}
#endif

#endif /* GAMECARD_CORE_H */
