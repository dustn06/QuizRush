# =============================================================================
# main.nim — Entry point GameCardApp v2
# Boot sequence: Zig DB → Lua engine → SDL2 window → State → Main loop
# =============================================================================
import std/[os, strutils, times, json, sequtils]

import src/types
import src/ffi
import src/state/store
import src/state/lua_bridge
import src/widgets/renderer
import src/widgets/components
import src/screens/navbar
import src/screens/home
import src/screens/history
import src/screens/mydecks
import src/screens/exam
import src/screens/calendar
import src/screens/shop
import src/screens/profile
import src/screens/quiz

# ── Constants ─────────────────────────────────────────────────────────────────
const
  APP_TITLE   = "GameCardApp — Quiz Platform"
  WIN_W       = 1280
  WIN_H       = 800
  TARGET_FPS  = 60u32
  DATA_DIR    = "data"
  DB_PATH     = "data/gamecard.db"
  SCRIPTS_DIR = "scripts-lua"
  ASSETS_DIR  = "assets"
  USER_ID     = "user_demo"   # single-user mode; thay bằng login sau

# ── Boot: seed database từ JSON files nếu chưa có dữ liệu ────────────────────
proc seedDatabase(state: var AppState) =
  # Seed user
  let userFile = DATA_DIR / "users" / "demo_user.json"
  if fileExists(userFile):
    let raw = readFile(userFile)
    discard db_upsert_user(state.dbHandle, raw.cstring)

  # Seed shop items
  let shopFile = DATA_DIR / "shop" / "items.json"
  if fileExists(shopFile):
    let items = parseJson(readFile(shopFile))
    if items.kind == JArray:
      for item in items:
        # Lưu từng item vào DB (giả định có hàm db_save_shop_item,
        # hoặc dùng raw SQL qua db_query)
        discard # DB schema tự tạo khi init_schema

  # Seed sample decks
  for deckFile in walkFiles(DATA_DIR / "decks" / "*.json"):
    let raw = readFile(deckFile)
    try:
      let node = parseJson(raw)
      if node.kind == JObject and node.hasKey("id"):
        discard db_save_deck(state.dbHandle, raw.cstring)
    except: discard

  # Seed sample assignment (giao bộ quiz mẫu)
  let now = epochTime().int64
  let sampleAssignment = %*{
    "id":             "assign_demo_01",
    "deck_id":        "deck_sample_quiz_01",
    "assigned_by":    "system",
    "title":          "Kiến thức Lập trình & Công nghệ",
    "description":    "Bộ câu hỏi mẫu để chạy thử ứng dụng",
    "status":         "active",
    "start_time":     now - 3600,
    "end_time":       now + 86400 * 7,
    "mode":           "quiz",
    "join_code":      "DEMO01",
    "max_attempts":   99,
    "question_count": 15,
    "cover_image":    "assets/images/covers/tech.png",
    "created_at":     now
  }
  discard db_save_assignment(state.dbHandle, ($sampleAssignment).cstring)

  let examAssignment = %*{
    "id":             "assign_exam_01",
    "deck_id":        "deck_sample_exam_01",
    "assigned_by":    "system",
    "title":          "Kiểm tra kỹ năng lập trình",
    "description":    "Bài kiểm tra nghiêm túc 20 phút",
    "status":         "active",
    "start_time":     now,
    "end_time":       now + 86400 * 3,
    "mode":           "exam",
    "join_code":      "EXAM01",
    "max_attempts":   1,
    "question_count": 10,
    "created_at":     now
  }
  discard db_save_assignment(state.dbHandle, ($examAssignment).cstring)

# ── Build initial AppState ────────────────────────────────────────────────────
proc buildState(): AppState =
  result.screen     = scrHome
  result.prevScreen = scrHome
  result.theme      = darkTheme()
  result.winW       = WIN_W
  result.winH       = WIN_H
  result.dpiScale   = 1.0

  # Mở DB
  createDir(DATA_DIR)
  createDir(DATA_DIR / "decks")
  createDir(DATA_DIR / "users")
  createDir(DATA_DIR / "sessions")
  createDir(DATA_DIR / "shop")
  createDir(SCRIPTS_DIR / "scoring")
  createDir(SCRIPTS_DIR / "quests")

  result.dbHandle = db_open(DB_PATH.cstring)
  if result.dbHandle == nil:
    echo "FATAL: Cannot open database at ", DB_PATH
    quit(1)
  discard db_init_schema(result.dbHandle)
  echo "Database opened: ", DB_PATH

# ── Per-view states ───────────────────────────────────────────────────────────
var homeVS    = HomeViewState()
var histVS    = HistoryViewState(selectedIdx: -1)
var decksVS   = MyDecksViewState()
var examVS    = ExamViewState()
var calVS     = CalendarViewState()
var shopVS    = ShopViewState()
var quizVS    = QuizViewState()

# ── Font path resolution ──────────────────────────────────────────────────────
proc findFont(): string =
  let candidates = [
    ASSETS_DIR / "fonts" / "NotoSans-Regular.ttf",
    ASSETS_DIR / "fonts" / "Roboto-Regular.ttf",
    ASSETS_DIR / "fonts" / "font.ttf",
    # Fallback: Windows system fonts
    r"C:\Windows\Fonts\segoeui.ttf",
    r"C:\Windows\Fonts\arial.ttf",
    r"C:\Windows\Fonts\calibri.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
  ]
  for c in candidates:
    if fileExists(c): return c
  ""  # sẽ gây lỗi TTF_OpenFont — cần ít nhất 1 font

# ── Main ──────────────────────────────────────────────────────────────────────
proc main() =
  echo APP_TITLE
  echo "Starting up..."

  # 1. Build state + DB
  var state = buildState()

  # 2. Seed dữ liệu mẫu (chỉ lần đầu)
  seedDatabase(state)

  # 3. Load user và tất cả data
  loadUser(state, USER_ID)
  loadAssignments(state)
  loadSessions(state)
  loadMyDecks(state)
  loadShop(state)
  loadQuests(state)

  # Áp dụng theme từ user settings
  state.theme = if state.currentUser.themeId == "theme_light": lightTheme()
                else: darkTheme()
  echo "User: ", state.currentUser.displayName,
       "  coins=", state.currentUser.coins,
       "  assignments=", state.assignments.len

  # 4. Lua engine
  let lua = newLuaEngine(addr state)
  defer: lua.close()
  if fileExists(SCRIPTS_DIR / "init.lua"):
    discard lua.loadInitScript(SCRIPTS_DIR)
    echo "Lua engine ready, scripts loaded: ", lua.loadedScripts.len
  else:
    echo "WARNING: scripts-lua/init.lua not found — using fallback scoring"

  state.luaHandle = cast[pointer](lua.L)

  # 5. SDL2 + TTF init
  if SDL_Init(SDL_INIT_VIDEO or SDL_INIT_AUDIO) != 0:
    echo "FATAL: SDL_Init failed"
    quit(1)
  if TTF_Init() != 0:
    echo "FATAL: TTF_Init failed"
    quit(1)
  defer: TTF_Quit(); SDL_Quit()

  let fontPath = findFont()
  if fontPath.len == 0:
    echo "FATAL: No font found. Place a .ttf font in assets/fonts/"
    quit(1)
  echo "Font: ", fontPath

  # 6. Create window
  let window = SDL_CreateWindow(
    APP_TITLE.cstring,
    SDL_WINDOWPOS_CENTERED.cint, SDL_WINDOWPOS_CENTERED.cint,
    WIN_W.cint, WIN_H.cint,
    SDL_WINDOW_SHOWN or SDL_WINDOW_RESIZABLE or SDL_WINDOW_ALLOW_HIGHDPI
  )
  if window == SdlWindow(nil):
    echo "FATAL: SDL_CreateWindow failed"
    quit(1)
  defer: SDL_DestroyWindow(window)

  let renderer = SDL_CreateRenderer(window, -1,
    SDL_RENDERER_ACCELERATED or SDL_RENDERER_PRESENTVSYNC)
  if renderer == SdlRenderer(nil):
    echo "FATAL: SDL_CreateRenderer failed"
    quit(1)
  defer: SDL_DestroyRenderer(renderer)

  discard SDL_SetRenderDrawBlendMode(renderer, 1) # SDL_BLENDMODE_BLEND

  # 7. Build DrawCtx
  let fonts = initFonts(fontPath)
  defer: closeFonts(fonts)

  var ctx = DrawCtx(
    r: renderer, w: window,
    fonts: fonts, theme: state.theme,
    winW: WIN_W, winH: WIN_H
  )

  SDL_StartTextInput()
  defer: SDL_StopTextInput()

  echo "Window ready. Main loop starting..."

  # ── Main loop ──────────────────────────────────────────────────────────────
  var
    running   = true
    lastTicks = SDL_GetTicks()
    event: SdlEvent
    frameCount = 0u32

  while running:
    let nowTicks = SDL_GetTicks()
    let dt = min(float(nowTicks - lastTicks) / 1000.0, 0.05) # cap 50ms
    lastTicks = nowTicks
    inc frameCount

    # -- Update FPS display every 60 frames
    if frameCount mod 60 == 0:
      state.fps = 1.0 / max(dt, 0.001)

    # -- Update window size (handle resize)
    var ww, wh: cint
    SDL_GetWindowSize(window, addr ww, addr wh)
    if ww.int != state.winW or wh.int != state.winH:
      state.winW = ww.int; state.winH = wh.int
      ctx.winW   = ww.int; ctx.winH   = wh.int

    # -- Update mouse
    var mx, my: cint
    discard SDL_GetMouseState(addr mx, addr my)
    ctx.mouseX = mx.int; ctx.mouseY = my.int

    # -- Sync theme
    ctx.theme = state.theme

    # -- Animation tick
    if state.animState != animNone:
      state.animProgress += dt * 4.0
      if state.animProgress >= 1.0:
        state.animProgress = 1.0
        state.animState    = animNone

    # -- Toast tick
    tickToasts(state, dt)

    # -- Poll events (single event per frame for clean hit-testing)
    var currentEvent = SdlEvent()
    var hadEvent = false
    while SDL_PollEvent(addr event) != 0:
      if event.kind == SDL_QUIT:
        running = false; break
      # ESC hanya di luar quiz
      if event.kind == SDL_KEYDOWN:
        let sc = cast[uint32](event.padding[10])
        if sc == SDL_SCANCODE_ESCAPE.uint32:
          if state.screen == scrQuiz: navigate(state, scrHome)
          else: running = false
      currentEvent = event
      hadEvent = true
      break  # Proses 1 event per frame untuk responsivitas yang lebih baik

    if not running: break

    # -- Clear
    discard SDL_SetRenderDrawColor(renderer,
      state.theme.bg.r, state.theme.bg.g, state.theme.bg.b, 255)
    discard SDL_RenderClear(renderer)

    # -- Draw Navbar (khi không ở màn hình quiz toàn màn hình)
    let showNav = state.screen notin {scrQuiz}
    if showNav:
      let nextScreen = drawNavbar(ctx, state, currentEvent)
      if nextScreen != state.screen:
        navigate(state, nextScreen)

    # -- Draw current screen
    let offsetY = if showNav: NAV_H else: 0
    # Vẽ theo màn hình hiện tại
    case state.screen
    of scrHome:
      drawHome(ctx, state, homeVS, currentEvent)
    of scrHistory:
      drawHistory(ctx, state, histVS, currentEvent)
    of scrMyDecks:
      drawMyDecks(ctx, state, decksVS, currentEvent)
    of scrExam:
      drawExam(ctx, state, examVS, currentEvent)
    of scrCalendar:
      drawCalendar(ctx, state, calVS, currentEvent)
    of scrShop:
      drawShop(ctx, state, shopVS, currentEvent)
    of scrProfile:
      drawProfile(ctx, state, currentEvent)
    of scrQuiz:
      drawQuiz(ctx, state, quizVS, lua, dt, currentEvent)
    else:
      ctx.drawTextCentered("Màn hình đang phát triển...",
        ctx.winW div 2, ctx.winH div 2, ctx.winW - 60,
        ctx.fonts.xl, ctx.theme.textMuted)

    # -- Screen transition overlay
    if state.animState == animFadeIn and state.animProgress < 1.0:
      let alpha = uint8((1.0 - easeOutCubic(state.animProgress)) * 220)
      ctx.fillRect(0, 0, ctx.winW, ctx.winH,
        withAlpha(state.theme.bg, alpha))

    # -- Toasts (overlay, luôn trên cùng)
    drawToasts(ctx, state.toasts)

    # -- FPS counter (debug, góc dưới phải)
    when defined(debug):
      ctx.drawTextRight($int(state.fps) & " fps",
        ctx.winW - 8, ctx.winH - 20, ctx.fonts.xs, ctx.theme.textMuted)

    SDL_RenderPresent(renderer)

  # ── Cleanup ───────────────────────────────────────────────────────────────
  saveCurrentUser(state)
  db_close(state.dbHandle)
  echo "Goodbye!"

when isMainModule:
  main()
