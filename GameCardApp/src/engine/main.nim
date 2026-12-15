# =============================================================================
# main.nim — Entry point của GameCardApp
# Khởi động: Zig core → Lua engine → SDL2 UI → main loop
# =============================================================================
import std/[os, json, strutils, times]
import types
import deck_logic
import lua_engine
import ui_sdl

const
  WIN_TITLE  = "GameCardApp — Trình quản lý bộ câu hỏi & thẻ sự kiện"
  WIN_W      = 1280
  WIN_H      = 800
  DATA_DIR   = "data/decks"
  RULES_DIR  = "src/scripts/rules"
  SESSION_DIR = "data/sessions"
  TARGET_FPS = 60u32

# ── Khởi tạo AppState ─────────────────────────────────────────────────────────

proc buildInitialState(): AppState =
  result.screen           = screenEditor
  result.selectedDeckIdx  = -1
  result.selectedCardIdx  = -1
  result.isDirty          = false
  result.statusMsg        = "Sẵn sàng."

  # Load tất cả deck từ thư mục data/decks
  createDir(DATA_DIR)
  createDir(SESSION_DIR)
  result.decks = loadAllDecks(DATA_DIR)
  if result.decks.len > 0:
    result.selectedDeckIdx = 0

  # Khởi tạo session mặc định
  result.session = SessionState(
    currentCard:  -1,
    showAnswer:   false,
    roundNumber:  1,
    isLive:       false
  )

  # Thêm 2 đội mặc định
  result.session.teams = @[
    Team(name: "Đội 1", score: 0, color: (r:100u8, g:149u8, b:237u8)),
    Team(name: "Đội 2", score: 0, color: (r:255u8, g:120u8, b: 60u8))
  ]

  if result.decks.len > 0:
    result.session.deck = result.decks[0]

# ── Lưu session trước khi thoát ──────────────────────────────────────────────

proc saveSession(state: AppState) =
  let ts = epochTime().int
  let path = SESSION_DIR / &"session_{ts}.json"
  var teamsArr = newJArray()
  for t in state.session.teams:
    teamsArr.add(%*{"name": t.name, "score": t.score})
  var drawnArr = newJArray()
  for id in state.session.drawnCards:
    drawnArr.add(%id)
  let node = %*{
    "saved_at":     ts,
    "deck_name":    state.session.deck.name,
    "teams":        teamsArr,
    "drawn_cards":  drawnArr,
    "round":        state.session.roundNumber
  }
  discard writeFile(path, $node)

# ── Lua scripts loader ────────────────────────────────────────────────────────

proc loadAllScripts(eng: LuaEngine) =
  if not dirExists(RULES_DIR): return
  for f in walkFiles(RULES_DIR / "*.lua"):
    if eng.loadScript(f):
      echo "Loaded Lua script: ", f
    else:
      echo "Failed to load: ", f

# ── Main ──────────────────────────────────────────────────────────────────────

proc main() =
  echo WIN_TITLE
  echo "Build: ", CompileDate, " ", CompileTime

  # 1. Khởi tạo state
  var state = buildInitialState()
  echo &"Loaded {state.decks.len} decks from {DATA_DIR}"

  # 2. Lua engine
  let lua = newLuaEngine()
  defer: lua.close()
  setGlobalState(addr state)
  loadAllScripts(lua)
  state.luaEngine = cast[pointer](lua.L)

  # 3. SDL2 + ImGui window
  var win = initWindow(WIN_TITLE, WIN_W, WIN_H)
  defer: win.destroy()
  echo "Window initialized: ", WIN_W, "x", WIN_H

  # 4. Main loop
  let frameTime = 1000u32 div TARGET_FPS
  while win.running:
    let frameStart = SDL_GetTicks()

    # Poll events
    var event: SDL_Event
    while SDL_PollEvent(addr event) != 0:
      if handleEvent(state, event):
        win.running = false
        break

    if not win.running: break

    # Render
    renderFrame(win, state)

    # Cap FPS
    let elapsed = SDL_GetTicks() - frameStart
    if elapsed < frameTime:
      SDL_Delay(frameTime - elapsed)

  # 5. Lưu session trước khi thoát
  saveSession(state)
  echo "Session saved. Goodbye!"

when isMainModule:
  main()
