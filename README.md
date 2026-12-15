# QuizRush

QuizRush là ứng dụng desktop làm quiz offline, gồm giao diện Nim/SDL2, thư viện lõi Zig và các luật tính điểm Lua. Mã nguồn ứng dụng nằm trong `GameCardApp/`; repo cũng giữ một prototype cũ hơn trong `GameCardApp/src/`.

## Chạy ứng dụng trên Windows

Ứng dụng cần được build sau khi tải mã nguồn; repo không chứa file `.exe` hay toàn bộ thư viện runtime. Hướng dẫn dưới đây dành cho Windows 10/11 x64.

1. Cài **Visual Studio Build Tools** hoặc Visual Studio với workload **Desktop development with C++** (MSVC và Windows SDK).
2. Clone repo, mở PowerShell tại repo, rồi cài các công cụ và thư viện:

   ```powershell
   git clone https://github.com/dustn06/QuizRush.git
   cd QuizRush\GameCardApp
   powershell -ExecutionPolicy Bypass -File .\tools\install-toolchain.ps1
   ```

   Script cài Zig, Nim, LuaJIT, SDL2, SDL2_ttf, font mẫu và tải các header STB cần thiết. Để tạo `sqlite3.lib`, hãy chạy script từ **Developer PowerShell for Visual Studio**; nếu không, cài SQLite development library riêng và đảm bảo Zig tìm thấy `sqlite3.h` cùng thư viện `sqlite3`.

3. Mở PowerShell mới để nhận PATH đã cập nhật, chuyển vào thư mục `GameCardApp` và build/chạy:

   ```powershell
   cd <đường-dẫn>\QuizRush\GameCardApp
   .\tools\build-and-run.ps1
   ```

   Script tự xác định thư mục project từ vị trí của chính nó, nên có thể được gọi khi working directory đang ở nơi khác. Ứng dụng cần giữ working directory là `GameCardApp` để tìm `data/`, `scripts-lua/` và `assets/`.

   Build bản tối ưu hoặc chỉ build thư viện Zig:

   ```powershell
   .\tools\build-and-run.ps1 -Mode release
   .\tools\build-and-run.ps1 -CoreOnly
   ```

Các lệnh trên dành cho Windows; cấu hình hiện tại liên kết các runtime SDL2/LuaJIT và chưa có hướng dẫn build portable cho Linux/macOS. Nếu DLL runtime bị thiếu, chạy lại `install-toolchain.ps1` rồi build lại.

## Dùng thử

- Mã `DEMO01`: quiz mẫu.
- Mã `EXAM01`: bài kiểm tra mẫu.
- Dữ liệu ban đầu được đọc từ `data/`, còn database được tạo tại `data/gamecard.db`.
- `scripts-lua/scoring/` chứa các luật điểm; có thể chỉnh Lua mà không cần build lại.

## Công nghệ

| Thành phần | Vai trò |
|---|---|
| Nim + SDL2/SDL2_ttf | UI desktop và luồng màn hình |
| Zig | SQLite, xử lý assets và C ABI cho Nim |
| LuaJIT | Lua scoring/quest scripts |

## Cây file đầy đủ

```text
QuizRush/
├── README.md
└── GameCardApp/
    ├── GameCardApp.sln
    ├── GameCardApp.vcxproj
    ├── GameCardCore.vcxproj
    ├── README.md
    ├── build.zig
    ├── gamecard.nimble
    ├── app-nim/
    │   └── src/
    │       ├── ffi.nim
    │       ├── main.nim
    │       ├── types.nim
    │       ├── screens/
    │       │   ├── calendar.nim
    │       │   ├── exam.nim
    │       │   ├── history.nim
    │       │   ├── home.nim
    │       │   ├── mydecks.nim
    │       │   ├── navbar.nim
    │       │   ├── profile.nim
    │       │   ├── quiz.nim
    │       │   └── shop.nim
    │       ├── state/
    │       │   ├── lua_bridge.nim
    │       │   └── store.nim
    │       └── widgets/
    │           ├── components.nim
    │           └── renderer.nim
    ├── core-zig/
    │   ├── README.md
    │   ├── build.zig
    │   ├── include/
    │   │   └── gamecard_core.h
    │   ├── src/
    │   │   ├── assets.zig
    │   │   ├── db.zig
    │   │   ├── lib.zig
    │   │   └── net.zig
    │   └── vendor/
    │       └── README.md
    ├── data/
    │   ├── decks/
    │   │   ├── sample_event.json
    │   │   ├── sample_event_cards.json
    │   │   ├── sample_exam.json
    │   │   ├── sample_quiz_v2.json
    │   │   └── sample_trivia.json
    │   ├── shop/
    │   │   └── items.json
    │   └── users/
    │       └── demo_user.json
    ├── scripts-lua/
    │   ├── init.lua
    │   ├── quests/
    │   │   ├── daily_quests.lua
    │   │   └── shop_rules.lua
    │   └── scoring/
    │       ├── default_quiz.lua
    │       ├── event_card.lua
    │       └── strict_exam.lua
    ├── src/                         # Prototype/engine cũ
    │   ├── core/
    │   │   ├── core_db.zig
    │   │   ├── core_io.zig
    │   │   ├── core_qr.zig
    │   │   └── lib.zig
    │   ├── engine/
    │   │   ├── deck_logic.nim
    │   │   ├── lua_engine.nim
    │   │   ├── main.nim
    │   │   ├── types.nim
    │   │   ├── ui_sdl.nim
    │   │   └── zig_bridge.nim
    │   └── scripts/
    │       └── rules/
    │           ├── default.lua
    │           └── minigame_quiz.lua
    └── tools/
        ├── build-and-run.ps1
        ├── install-toolchain.ps1
        ├── install-vscode-extensions.ps1
        ├── open-in-vs.ps1
        └── open-in-vscode.ps1
```
