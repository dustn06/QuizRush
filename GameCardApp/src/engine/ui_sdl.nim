# =============================================================================
# ui_sdl.nim — Giao diện SDL2 + Dear ImGui
# 3 màn hình: Editor | Stage/Live Host | Rules & Export
# =============================================================================
import std/[strutils, strformat, os, times]
import types
import deck_logic
import lua_engine

# ── SDL2 bindings (tối giản, đủ dùng) ────────────────────────────────────────
{.pragma: sdl, importc, cdecl, dynlib: "SDL2".}

type
  SDL_Window*  = distinct pointer
  SDL_Renderer* = distinct pointer
  SDL_Event* {.union.} = object
    kind*: uint32
    padding: array[56, uint8]

const
  SDL_INIT_VIDEO*       = 0x00000020u32
  SDL_INIT_AUDIO*       = 0x00000010u32
  SDL_WINDOWPOS_CENTERED* = 0x2FFF0000u32
  SDL_WINDOW_SHOWN*     = 0x00000004u32
  SDL_WINDOW_RESIZABLE* = 0x00000020u32
  SDL_QUIT*             = 0x100u32
  SDL_KEYDOWN*          = 0x300u32
  SDL_SCANCODE_F1*      = 58
  SDL_SCANCODE_F2*      = 59
  SDL_SCANCODE_F3*      = 60
  SDL_SCANCODE_SPACE*   = 44
  SDL_SCANCODE_RETURN*  = 40
  SDL_SCANCODE_Z*       = 29
  SDL_SCANCODE_ESCAPE*  = 41

proc SDL_Init*(flags: uint32): cint                           {.sdl.}
proc SDL_Quit*()                                              {.sdl.}
proc SDL_CreateWindow*(title: cstring, x,y,w,h: cint, flags: uint32): SDL_Window {.sdl.}
proc SDL_DestroyWindow*(w: SDL_Window)                        {.sdl.}
proc SDL_CreateRenderer*(w: SDL_Window, idx, flags: cint): SDL_Renderer {.sdl.}
proc SDL_DestroyRenderer*(r: SDL_Renderer)                    {.sdl.}
proc SDL_RenderClear*(r: SDL_Renderer): cint                  {.sdl.}
proc SDL_RenderPresent*(r: SDL_Renderer)                      {.sdl.}
proc SDL_SetRenderDrawColor*(r: SDL_Renderer, r2,g,b,a: uint8): cint {.sdl.}
proc SDL_PollEvent*(event: ptr SDL_Event): cint               {.sdl.}
proc SDL_GetTicks*(): uint32                                  {.sdl.}
proc SDL_Delay*(ms: uint32)                                   {.sdl.}

# ── Dear ImGui bindings (cimgui / nimgl/imgui) ────────────────────────────────
# Dùng nimgl wrapper. Nếu chưa cài: nimble install nimgl
{.pragma: imgui, importc, cdecl, dynlib: "cimgui".}

type ImGuiContext* = distinct pointer
type ImVec2* = object x*, y*: float32
type ImVec4* = object x*, y*, z*, w*: float32

proc igCreateContext*(shared_font_atlas: pointer = nil): ImGuiContext {.imgui.}
proc igDestroyContext*(ctx: ImGuiContext = nil)                       {.imgui.}
proc igGetIO*(): pointer                                              {.imgui.}
proc igNewFrame*()                                                    {.imgui.}
proc igRender*()                                                      {.imgui.}
proc igBegin*(name: cstring, p_open: ptr bool = nil, flags: cint = 0): bool {.imgui.}
proc igEnd*()                                                         {.imgui.}
proc igText*(fmt: cstring)                                            {.imgui.}
proc igTextWrapped*(fmt: cstring)                                     {.imgui.}
proc igButton*(label: cstring, size: ImVec2 = ImVec2()): bool        {.imgui.}
proc igSameLine*(offset: float32 = 0, spacing: float32 = -1)        {.imgui.}
proc igSeparator*()                                                   {.imgui.}
proc igPushStyleColor*(idx: cint, col: ImVec4)                       {.imgui.}
proc igPopStyleColor*(count: cint = 1)                               {.imgui.}
proc igSetNextWindowSize*(size: ImVec2, cond: cint = 0)              {.imgui.}
proc igSetNextWindowPos*(pos: ImVec2, cond: cint = 0, pivot: ImVec2 = ImVec2()) {.imgui.}

# ImGui_ImplSDL2 + ImGui_ImplSDLRenderer2 backend
proc ImGui_ImplSDL2_InitForSDLRenderer*(w: SDL_Window, r: SDL_Renderer): bool {.imgui.}
proc ImGui_ImplSDL2_Shutdown*()                                                {.imgui.}
proc ImGui_ImplSDL2_ProcessEvent*(event: ptr SDL_Event): bool                 {.imgui.}
proc ImGui_ImplSDL2_NewFrame*()                                                {.imgui.}
proc ImGui_ImplSDLRenderer2_Init*(r: SDL_Renderer): bool                      {.imgui.}
proc ImGui_ImplSDLRenderer2_Shutdown*()                                        {.imgui.}
proc ImGui_ImplSDLRenderer2_NewFrame*()                                        {.imgui.}
proc ImGui_ImplSDLRenderer2_RenderDrawData*(data: pointer)                    {.imgui.}

# ── UI Colors ─────────────────────────────────────────────────────────────────
let
  COL_BG_DARK*   = ImVec4(x:0.08, y:0.08, z:0.10, w:1.0)
  COL_ACCENT*    = ImVec4(x:0.20, y:0.60, z:1.00, w:1.0)
  COL_WARN*      = ImVec4(x:1.00, y:0.60, z:0.10, w:1.0)
  COL_OK*        = ImVec4(x:0.20, y:0.80, z:0.30, w:1.0)
  COL_STAGE_BG*  = ImVec4(x:0.03, y:0.03, z:0.08, w:1.0)

# ─────────────────────────────────────────────────────────────────────────────
# App window management
# ─────────────────────────────────────────────────────────────────────────────

type AppWindow* = object
  window*:   SDL_Window
  renderer*: SDL_Renderer
  running*:  bool

proc initWindow*(title: string, w, h: int): AppWindow =
  if SDL_Init(SDL_INIT_VIDEO or SDL_INIT_AUDIO) != 0:
    raise newException(CatchableError, "SDL_Init failed")
  result.window = SDL_CreateWindow(
    title.cstring,
    SDL_WINDOWPOS_CENTERED.cint, SDL_WINDOWPOS_CENTERED.cint,
    w.cint, h.cint,
    SDL_WINDOW_SHOWN or SDL_WINDOW_RESIZABLE
  )
  result.renderer = SDL_CreateRenderer(result.window, -1, 2) # SDL_RENDERER_ACCELERATED
  result.running  = true

  # Dear ImGui init
  discard igCreateContext()
  discard ImGui_ImplSDL2_InitForSDLRenderer(result.window, result.renderer)
  discard ImGui_ImplSDLRenderer2_Init(result.renderer)

proc destroy*(aw: var AppWindow) =
  ImGui_ImplSDLRenderer2_Shutdown()
  ImGui_ImplSDL2_Shutdown()
  igDestroyContext()
  SDL_DestroyRenderer(aw.renderer)
  SDL_DestroyWindow(aw.window)
  SDL_Quit()

# ─────────────────────────────────────────────────────────────────────────────
# Screen: Deck & Card Editor
# ─────────────────────────────────────────────────────────────────────────────

proc drawEditorScreen*(state: var AppState) =
  # Cột trái: danh sách bộ đề
  igSetNextWindowPos(ImVec2(x:0, y:30))
  igSetNextWindowSize(ImVec2(x:280, y:720))
  if igBegin("## DeckList", flags = 1 or 32): # NoTitleBar | NoResize
    igText("📚 Bộ câu hỏi")
    igSeparator()
    for i, deck in state.decks:
      let stats = deckStats(deck)
      let label = &"{deck.name} ({stats.total} thẻ)"
      let selected = i == state.selectedDeckIdx
      if selected: igPushStyleColor(0, COL_ACCENT) # ImGuiCol_Text
      if igButton(label.cstring, ImVec2(x:260, y:0)):
        state.selectedDeckIdx = i
        state.selectedCardIdx = -1
      if selected: igPopStyleColor()

      # Mini stats
      igText((&"  Khó: {stats.byDifficulty[1]}🟢 {stats.byDifficulty[3]}🟡 {stats.byDifficulty[5]}🔴").cstring)
    igSeparator()
    if igButton("+ Bộ mới", ImVec2(x:130, y:0)):
      let newDeck = Deck(id: "deck_" & $epochTime().int, name: "Bộ mới")
      state.decks.add(newDeck)
      state.selectedDeckIdx = state.decks.len - 1
      state.isDirty = true
    igSameLine()
    if igButton("📂 Mở file", ImVec2(x:120, y:0)):
      state.statusMsg = "Chọn file JSON (TODO: file dialog)"
  igEnd()

  # Vùng giữa: soạn thẻ
  igSetNextWindowPos(ImVec2(x:280, y:30))
  igSetNextWindowSize(ImVec2(x:900, y:720))
  if igBegin("## CardEditor", flags = 1 or 32):
    if state.selectedDeckIdx >= 0 and state.selectedDeckIdx < state.decks.len:
      let deck = addr state.decks[state.selectedDeckIdx]
      igText(("✏️  " & deck.name).cstring)
      igSeparator()

      # Validation strip
      let errs = validateDeck(deck[])
      if errs.len > 0:
        igPushStyleColor(0, COL_WARN)
        igText((&"⚠️  {errs.len} lỗi dữ liệu:").cstring)
        for e in errs[0..min(2, errs.len-1)]:
          igText((&"  Card[{e.cardIdx}] {e.field}: {e.message}").cstring)
        igPopStyleColor()
        igSeparator()

      # Danh sách thẻ
      for i, card in deck.cards:
        let preview = if card.question.len > 50: card.question[0..49] & "…"
                      else: card.question
        let lbl = &"[{i+1}] {preview}"
        if igButton(lbl.cstring, ImVec2(x:860, y:0)):
          state.selectedCardIdx = i
      igSeparator()
      if igButton("+ Thẻ mới", ImVec2(x:120, y:0)):
        deck.cards.add(Card(
          id:         "c_" & $epochTime().int & "_" & $deck.cards.len,
          difficulty: 3.Difficulty,
          category:   "Chung"
        ))
        state.selectedCardIdx = deck.cards.len - 1
        state.isDirty = true
    else:
      igText("← Chọn một bộ đề để bắt đầu")
  igEnd()

# ─────────────────────────────────────────────────────────────────────────────
# Screen: Stage / Live Host Mode
# ─────────────────────────────────────────────────────────────────────────────

proc drawStageScreen*(state: var AppState) =
  let sess = addr state.session

  # Background tối
  igSetNextWindowPos(ImVec2(x:0, y:0))
  igSetNextWindowSize(ImVec2(x:1280, y:800))
  igPushStyleColor(10, COL_STAGE_BG) # ImGuiCol_WindowBg
  if igBegin("## Stage", flags = 1 or 32 or 64): # NoTitleBar | NoResize | NoScrollbar

    # ── Bảng điểm đội ────────────────────────────────────────────────────────
    for i, team in sess.teams:
      let col = ImVec4(x: team.color.r.float32/255,
                       y: team.color.g.float32/255,
                       z: team.color.b.float32/255, w: 1.0)
      igPushStyleColor(0, col)
      igText((&"  {team.name}: {team.score} điểm  ").cstring)
      igPopStyleColor()
      igSameLine()
    igSeparator()

    # ── Thẻ hiện tại ─────────────────────────────────────────────────────────
    if sess.currentCard >= 0 and sess.currentCard < sess.deck.cards.len:
      let card = sess.deck.cards[sess.currentCard]
      igPushStyleColor(0, COL_ACCENT)
      igText((&"  [{card.category}]  Độ khó: {'★'.repeat(card.difficulty.int)}").cstring)
      igPopStyleColor()
      igSeparator()
      igTextWrapped(card.question.cstring)
      igSeparator()
      if sess.showAnswer:
        igPushStyleColor(0, COL_OK)
        igText("💡 ĐÁP ÁN:".cstring)
        igTextWrapped(card.answer.cstring)
        if card.hints.len > 0:
          igText("Gợi ý:".cstring)
          for h in card.hints: igText(("  • " & h).cstring)
        igPopStyleColor()
      else:
        igText("   [ Nhấn SPACE hoặc nút ▶ để hiện đáp án ]".cstring)
    else:
      igText("   Chưa có thẻ. Nhấn ENTER hoặc nút Rút Thẻ.".cstring)

    igSeparator()

    # ── Nút điều khiển ───────────────────────────────────────────────────────
    if igButton("🃏 Rút thẻ [ENTER]", ImVec2(x:200, y:50)):
      discard drawRandom(sess[])
    igSameLine()
    if igButton("👁 Lật đáp án [SPACE]", ImVec2(x:200, y:50)):
      sess.showAnswer = not sess.showAnswer
    igSameLine()
    if igButton("↩ Hoàn tác [Z]", ImVec2(x:160, y:50)):
      undoLastDraw(sess[])
    igSameLine()
    if igButton("🔄 Reset bộ thẻ", ImVec2(x:160, y:50)):
      resetDrawn(sess[])

    igSeparator()

    # Cộng/trừ điểm
    igText("Điểm đội:".cstring)
    for i in 0..<sess.teams.len:
      let lbl_plus = &"+10 {sess.teams[i].name}"
      let lbl_minus = &"-5 {sess.teams[i].name}"
      if igButton(lbl_plus.cstring, ImVec2(x:140, y:35)):
        addScore(state, i, 10)
      igSameLine()
      if igButton(lbl_minus.cstring, ImVec2(x:130, y:35)):
        addScore(state, i, -5)
      igSameLine()

    # Thống kê còn lại
    var remaining = 0
    for c in sess.deck.cards:
      if not c.drawn: remaining += 1
    igText((&"\n\n  Vòng {sess.roundNumber} | Còn lại: {remaining}/{sess.deck.cards.len} thẻ").cstring)

  igEnd()
  igPopStyleColor()

# ─────────────────────────────────────────────────────────────────────────────
# Screen: Rules & Export
# ─────────────────────────────────────────────────────────────────────────────

proc drawRulesScreen*(state: var AppState) =
  igSetNextWindowPos(ImVec2(x:0, y:30))
  igSetNextWindowSize(ImVec2(x:1280, y:720))
  if igBegin("## RulesExport", flags = 1 or 32):

    igText("⚙️  Luật chơi & Script Lua".cstring)
    igSeparator()

    # Danh sách script Lua đã load
    igText("Scripts đang chạy:".cstring)
    igText("  src/scripts/rules/default.lua".cstring)
    igText("  (Thêm script bằng cách copy .lua vào src/scripts/rules/)".cstring)
    igSeparator()

    igText("📤 Xuất dữ liệu".cstring)
    if igButton("Xuất JSON (toàn bộ)", ImVec2(x:220, y:0)):
      state.statusMsg = "Đang xuất JSON..."
      # TODO: gọi saveDeckToFile
    igSameLine()
    if igButton("Xuất CSV để in thẻ", ImVec2(x:200, y:0)):
      state.statusMsg = "Đang xuất CSV..."
    igSameLine()
    if igButton("Sinh QR hàng loạt", ImVec2(x:180, y:0)):
      state.statusMsg = "Đang sinh QR..."

    igSeparator()
    igText("📥 Nhập dữ liệu".cstring)
    if igButton("Nhập từ JSON", ImVec2(x:160, y:0)):
      state.statusMsg = "Chọn file JSON..."
    igSameLine()
    if igButton("Nhập từ CSV", ImVec2(x:140, y:0)):
      state.statusMsg = "Chọn file CSV..."

    igSeparator()
    igText((&"Trạng thái: {state.statusMsg}").cstring)

  igEnd()

# ─────────────────────────────────────────────────────────────────────────────
# Menu bar
# ─────────────────────────────────────────────────────────────────────────────

proc drawMenuBar*(state: var AppState) =
  igSetNextWindowPos(ImVec2(x:0, y:0))
  igSetNextWindowSize(ImVec2(x:1280, y:30))
  if igBegin("## MenuBar", flags = 1 or 32 or 64):
    if igButton("[F1] Biên soạn", ImVec2(x:140, y:0)):
      state.screen = screenEditor
    igSameLine()
    if igButton("[F2] Điều phối", ImVec2(x:130, y:0)):
      state.screen = screenLiveHost
    igSameLine()
    if igButton("[F3] Luật & Xuất", ImVec2(x:130, y:0)):
      state.screen = screenRulesExport
    igSameLine()
    let dirty = if state.isDirty: " *" else: ""
    igText((&"  |  GameCardApp{dirty}  |  " & state.statusMsg).cstring)
  igEnd()

# ─────────────────────────────────────────────────────────────────────────────
# Event handling
# ─────────────────────────────────────────────────────────────────────────────

proc handleEvent*(state: var AppState, event: SDL_Event): bool =
  ## Trả true nếu nên thoát
  discard ImGui_ImplSDL2_ProcessEvent(unsafeAddr event)
  case event.kind
  of SDL_QUIT: return true
  of SDL_KEYDOWN:
    # Keyboard shortcuts
    let sc = cast[uint32](event.padding[10]) # scancode offset trong SDL_KeyboardEvent
    if sc == SDL_SCANCODE_F1.uint32: state.screen = screenEditor
    elif sc == SDL_SCANCODE_F2.uint32: state.screen = screenLiveHost
    elif sc == SDL_SCANCODE_F3.uint32: state.screen = screenRulesExport
    elif sc == SDL_SCANCODE_SPACE.uint32 and state.screen == screenLiveHost:
      state.session.showAnswer = not state.session.showAnswer
    elif sc == SDL_SCANCODE_RETURN.uint32 and state.screen == screenLiveHost:
      discard drawRandom(state.session)
    elif sc == SDL_SCANCODE_Z.uint32 and state.screen == screenLiveHost:
      undoLastDraw(state.session)
    elif sc == SDL_SCANCODE_ESCAPE.uint32:
      return true
  else: discard
  false

# ─────────────────────────────────────────────────────────────────────────────
# Main render loop iteration
# ─────────────────────────────────────────────────────────────────────────────

proc renderFrame*(aw: AppWindow, state: var AppState) =
  ImGui_ImplSDLRenderer2_NewFrame()
  ImGui_ImplSDL2_NewFrame()
  igNewFrame()

  drawMenuBar(state)

  case state.screen
  of screenEditor:      drawEditorScreen(state)
  of screenLiveHost:    drawStageScreen(state)
  of screenRulesExport: drawRulesScreen(state)

  igRender()
  discard SDL_SetRenderDrawColor(aw.renderer, 15, 15, 20, 255)
  discard SDL_RenderClear(aw.renderer)
  ImGui_ImplSDLRenderer2_RenderDrawData(nil) # igGetDrawData()
  SDL_RenderPresent(aw.renderer)
