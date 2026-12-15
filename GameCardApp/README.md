# GameCardApp v2 — Quiz Platform

Ứng dụng desktop Windows chạy offline, phong cách Quizizz/Wayground, viết bằng **Zig + Nim + Lua**.

---

## Kiến trúc

```
┌─────────────────────────────────────────────────────────────────┐
│  Nim (UI + State Machine)         app-nim/src/                  │
│  main.nim → screens/* → widgets/renderer + components           │
│      ↕ C ABI (dynlib)                  ↕ Lua VM (lua51.dll)     │
│  Zig (Core Engine)                Lua (Rules Engine)            │
│  core-zig/src/                    scripts-lua/                  │
│  ├── db.zig      SQLite CRUD      ├── scoring/default_quiz.lua  │
│  ├── net.zig     LAN TCP/UDP      ├── scoring/strict_exam.lua   │
│  ├── assets.zig  Image/QR/Pack   ├── scoring/event_card.lua    │
│  └── lib.zig     Root + Version  ├── quests/daily_quests.lua   │
│                                   └── init.lua                 │
└─────────────────────────────────────────────────────────────────┘
```

| Ngôn ngữ | Vai trò | File chính |
|---|---|---|
| **Zig** | SQLite, file I/O atomic, QR PNG, LAN socket, asset packing | `core-zig/src/` |
| **Nim** | SDL2+SDL2_ttf UI, state machine, 5 screens, Lua bridge | `app-nim/src/` |
| **Lua** | Scoring động, streak/speed bonus, quest tracking, shop rules | `scripts-lua/` |

---

## Cấu trúc thư mục

```
GameCardApp/
├── build.zig                      ← Zig build orchestrator
├── gamecard.nimble                ← Nim package + build tasks
│
├── core-zig/                      ← Zig: thư viện lõi
│   ├── src/db.zig                 ← SQLite: 9 tables, 25 C ABI exports
│   ├── src/net.zig                ← LAN TCP room + UDP discovery
│   ├── src/assets.zig             ← Image, QR PNG, .gcpkg pack/unpack
│   ├── src/lib.zig                ← Root entry point
│   ├── include/gamecard_core.h   ← C header đầy đủ
│   ├── vendor/                    ← stb_image.h, stb_image_write.h
│   └── build.zig                  ← Zig sub-build (DLL/static/tests)
│
├── app-nim/src/                   ← Nim: logic + UI
│   ├── main.nim                   ← Entry point, main loop 60fps
│   ├── types.nim                  ← Tất cả domain types + ThemeColors
│   ├── ffi.nim                    ← C ABI bindings Zig↔Nim và Lua↔Nim
│   ├── state/
│   │   ├── store.nim              ← Load/save từ DB, navigation
│   │   └── lua_bridge.nim        ← Lua engine, inject gc.* API
│   ├── widgets/
│   │   ├── renderer.nim          ← SDL2 primitives, text, clip, easing
│   │   └── components.nim        ← Button, Card, Toast, TabBar, Input...
│   └── screens/
│       ├── navbar.nim             ← Top nav: logo + 5 tabs + coins + profile
│       ├── home.nim               ← Join code + assignment cards + quests
│       ├── quiz.nim               ← State machine làm bài (5 phases)
│       ├── history.nim            ← Lịch sử + xem chi tiết từng câu
│       ├── mydecks.nim            ← Tạo/sửa/xóa bộ đề
│       ├── exam.nim               ← Danh sách kiểm tra + countdown
│       ├── calendar.nim           ← Lịch tháng + event dots
│       ├── shop.nim               ← Cửa hàng (theme/sound/badge/avatar)
│       └── profile.nim            ← Thống kê + cài đặt theme
│
├── scripts-lua/                   ← Lua: luật chơi động
│   ├── init.lua                   ← Bootstrap + gc.* stubs
│   ├── scoring/
│   │   ├── default_quiz.lua      ← Speed bonus + streak + perfect ×1.5
│   │   ├── strict_exam.lua       ← Trừ điểm sai, grade A-F
│   │   └── event_card.lua        ← 5 loại thẻ sự kiện đặc biệt
│   └── quests/
│       ├── daily_quests.lua      ← 11 nhiệm vụ (6 daily + 5 weekly)
│       └── shop_rules.lua        ← Giá, giảm giá, bundle
│
├── data/
│   ├── decks/                     ← Bộ đề JSON mẫu
│   │   ├── sample_quiz_v2.json   ← 15 câu MCQ/true_false/event
│   │   ├── sample_exam.json      ← 10 câu kiểm tra 20 phút
│   │   └── sample_event.json     ← 8 thẻ sự kiện đặc biệt
│   ├── users/demo_user.json      ← User mẫu để test
│   └── shop/items.json            ← 12 shop items
│
├── assets/
│   ├── fonts/                     ← .ttf fonts (NotoSans tự động tải)
│   ├── sounds/                    ← Hiệu ứng âm thanh
│   └── images/covers/            ← Ảnh bìa bộ đề
│
└── tools/
    ├── install-toolchain.ps1     ← Cài Zig+Nim+LuaJIT+SDL2+SQLite3
    └── build-and-run.ps1         ← Build + chạy một lệnh
```

---

## Cài đặt & Build (lần đầu)

### Bước 1 — Cài toolchain

```powershell
cd C:\Users\thai\GameCardApp
powershell -ExecutionPolicy Bypass -File tools\install-toolchain.ps1
```

Tự động cài: Zig 0.13 · Nim 2.2 · LuaJIT 2.1 · SDL2 2.30 · SDL2_ttf 2.22 · SQLite3 · font NotoSans

### Bước 2 — STB headers (cần 1 lần)

```powershell
# Tải 2 file header vào core-zig/vendor/
Invoke-WebRequest "https://raw.githubusercontent.com/nothings/stb/master/stb_image.h" -OutFile "core-zig\vendor\stb_image.h"
Invoke-WebRequest "https://raw.githubusercontent.com/nothings/stb/master/stb_image_write.h" -OutFile "core-zig\vendor\stb_image_write.h"
```

### Bước 3 — Build & chạy

```powershell
# Mở PowerShell mới (để PATH có hiệu lực) rồi:
.\tools\build-and-run.ps1

# Hoặc từng bước:
zig build core                                          # Build Zig DLL
nim c --mm:orc --threads:on --path:app-nim/src `
  --passL:"-Lapp-nim -lgamecard_core" `
  --out:zig-out/bin/gamecard.exe app-nim/src/main.nim   # Build Nim exe
.\zig-out\bin\gamecard.exe                              # Chạy
```

---

## Giao diện — 5 màn hình chính

| Phím | Màn hình | Mô tả |
|---|---|---|
| **Tab Trang chủ** | `scrHome` | Nhập mã tham gia + thẻ hoạt động được giao + nhiệm vụ |
| **Tab Bài đã làm** | `scrHistory` | Lịch sử sessions, xem từng câu đúng/sai, làm lại |
| **Tab Bài của tôi** | `scrMyDecks` | Tạo/sửa bộ đề, thêm câu hỏi, chọn Lua script |
| **Tab Kiểm tra** | `scrExam` | Danh sách bài kiểm tra, countdown, trạng thái mở/đóng |
| **Tab Lịch làm bài** | `scrCalendar` | Lịch tháng với dot event + chi tiết ngày |
| **Coin → Cửa hàng** | `scrShop` | Mua theme/sound/badge/avatar bằng xu |
| **Avatar → Hồ sơ** | `scrProfile` | Thống kê accuracy theo chủ đề + cài đặt |

---

## Mã tham gia mẫu

| Mã | Bộ đề | Chế độ |
|---|---|---|
| `DEMO01` | Kiến thức Lập trình & Công nghệ (15 câu) | Quiz |
| `EXAM01` | Kiểm tra kỹ năng lập trình (10 câu, 20 phút) | Kiểm tra |

---

## Lua scoring scripts

```
scripts-lua/scoring/default_quiz.lua   → Quiz thông thường
  calc_score(player, correct, time_ms, diff, base) → {score, coins, streak_bonus, speed_bonus}

scripts-lua/scoring/strict_exam.lua    → Kiểm tra nghiêm túc  
  calc_score(...)  trừ 25% khi sai, grade A-F

scripts-lua/scoring/event_card.lua     → Thẻ sự kiện
  process_event_card(type, scores) → {updated_scores, message, animation_id}
```

Chỉnh `scripts-lua/scoring/default_quiz.lua` → thay đổi điểm ngay, **không cần build lại**.

---

## FFI Contract tóm tắt

```
Zig → Nim (C ABI, dynlib gamecard_core):
  db_open/close/init_schema
  db_upsert_user / db_get_user / db_get_user_stats
  db_list_decks / db_get_deck / db_save_deck / db_delete_deck
  db_list_assignments / db_get_assignment_by_code / db_save_assignment
  db_list_sessions / db_save_session / db_get_session
  db_list_shop_items / db_purchase_item / db_equip_item
  db_list_quests / db_update_quest_progress
  asset_gen_qr / asset_pack_deck / asset_unpack_deck
  net_host_room / net_room_broadcast / net_client_send...
  db_free_string (giải phóng mọi chuỗi Zig cấp phát)

Nim → Lua (LuaJIT VM):
  gc.log / gc.getConfig / gc.playerCount / gc.roundNumber
  gc.streakOf / gc.timeLimit / gc.getPlayerScore / gc.addCoins
  → Lua gọi: calc_score / on_session_end / check_quest_progress
             process_event_card / can_purchase / apply_discount
```
