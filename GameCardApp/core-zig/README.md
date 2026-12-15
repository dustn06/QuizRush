# GameCardApp — Zig Core Library

Shared library exposing database, networking, and asset management via a C ABI,
consumable by the Nim frontend or any FFI-capable host.

## Directory layout

```
core-zig/
├── build.zig               Build script
├── include/
│   └── gamecard_core.h     C header (all exported functions)
├── src/
│   ├── lib.zig             Root — re-exports all modules, core_version/core_free
│   ├── db.zig              SQLite layer (users, decks, questions, sessions, shop, quests)
│   ├── net.zig             LAN TCP room + UDP discovery
│   └── assets.zig          Image load, deck pack/unpack, QR PNG, WAV load
└── vendor/
    └── README.md           Dependency instructions (stb_image, sqlite3)
```

## Build

```sh
# Debug build (DLL/SO)
zig build

# Release
zig build -Doptimize=ReleaseFast

# Run all unit tests
zig build test

# Copy C header to zig-out/include/
zig build header

# Static library variant
zig build static
```

Output is placed in `zig-out/lib/` and `zig-out/include/`.

## Dependencies

| Dependency       | Version | Notes                                        |
|------------------|---------|----------------------------------------------|
| Zig              | 0.14.x  | `zig build` toolchain                        |
| SQLite           | 3.x     | System library (`-lsqlite3`)                 |
| stb_image        | latest  | Header-only, place in `vendor/`              |
| stb_image_write  | latest  | Header-only, place in `vendor/`              |

## C API summary

### Database (`db_*`)
| Function                    | Description                                      |
|-----------------------------|--------------------------------------------------|
| `db_open(path)`             | Open/create SQLite DB                            |
| `db_close(h)`               | Close DB handle                                  |
| `db_init_schema(h)`         | Create all tables (idempotent)                   |
| `db_upsert_user(h, json)`   | Insert or update user                            |
| `db_get_user(h, id)`        | Fetch user JSON                                  |
| `db_get_user_stats(h, id)`  | Category accuracy stats JSON                     |
| `db_list_decks(h, owner)`   | List decks JSON array                            |
| `db_get_deck(h, id)`        | Fetch deck + questions JSON                      |
| `db_save_deck(h, json)`     | Upsert deck + questions (atomic)                 |
| `db_delete_deck(h, id)`     | Delete deck (cascade questions)                  |
| `db_list_assignments(h, u)` | Active/upcoming assignments JSON                 |
| `db_get_assignment_by_code` | Fetch by join code                               |
| `db_save_assignment(h, j)`  | Upsert assignment                                |
| `db_list_sessions(h, u)`    | Last 100 sessions JSON                           |
| `db_save_session(h, j)`     | Upsert session, award coins on complete (atomic) |
| `db_get_session(h, id)`     | Fetch session JSON                               |
| `db_list_shop_items(h)`     | Active shop items JSON                           |
| `db_purchase_item(h,u,i)`   | Deduct coins + add to user_items (atomic)        |
| `db_equip_item(h,u,i)`      | Equip item, unequip same-type items              |
| `db_list_quests(h, u)`      | Quests with user progress JSON                   |
| `db_update_quest_progress`  | Update progress, award coins on completion       |
| `db_free_string(s)`         | Free any `char*` returned by db_* functions      |

### Network (`net_*`)
| Function                      | Description                                   |
|-------------------------------|-----------------------------------------------|
| `net_host_room(code, port)`   | Start TCP room server (background thread)     |
| `net_room_broadcast(r, json)` | Send JSON to all connected players            |
| `net_room_player_count(r)`    | Number of connected players                   |
| `net_room_get_players(r)`     | JSON array of players                         |
| `net_room_close(r)`           | Shut down room                                |
| `net_join_room(ip, port, j)`  | Connect as client, send hello JSON            |
| `net_client_send(c, json)`    | Send event to server                          |
| `net_client_poll(c)`          | Dequeue next received event (non-blocking)    |
| `net_client_disconnect(c)`    | Disconnect client                             |
| `net_discover_rooms(ms)`      | UDP broadcast discovery, returns JSON array   |
| `net_free_string(s)`          | Free strings returned by net_* functions      |

### Assets (`asset_*`)
| Function                           | Description                              |
|------------------------------------|------------------------------------------|
| `asset_load_image(path, w, h)`     | Decode image to RGBA pixels              |
| `asset_free_image(pixels)`         | Free pixel buffer                        |
| `asset_pack_deck(json, dir, out)`  | Pack deck + assets → .gcpkg             |
| `asset_unpack_deck(pkg, dir)`      | Unpack .gcpkg → directory + manifest    |
| `asset_gen_qr(text, path, size)`   | Generate QR PNG (versions 1–10, ECL L)  |
| `asset_load_wav(path, s, f, c)`    | Load WAV PCM data                        |
| `asset_free_buffer(ptr, size)`     | Free WAV data                            |
| `asset_free_string(s)`             | Free strings returned by asset_* functions |

## Wire format (net)

All TCP messages are length-prefixed:
```
[4 bytes: big-endian uint32 payload length][UTF-8 JSON payload]
```

## .gcpkg archive format

```
Offset  Size  Description
  0       4   Magic: "GCPK"
  4       4   Entry count (big-endian uint32)
  For each entry:
    0     2   Filename length (big-endian uint16)
    2     N   Filename (UTF-8)
    N     4   Data length (big-endian uint32)
    N+4   M   Data bytes
```
First entry is always `manifest.json`.
