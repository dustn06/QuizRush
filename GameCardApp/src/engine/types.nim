# =============================================================================
# types.nim — Shared data types toàn ứng dụng
# =============================================================================

type
  Difficulty* = range[1..5]

  Card* = object
    id*:         string
    question*:   string
    answer*:     string
    hints*:      seq[string]
    category*:   string
    difficulty*: Difficulty
    imagePath*:  string
    qrData*:     string
    drawn*:      bool      ## đã rút trong session hiện tại

  Deck* = object
    id*:          string
    name*:        string
    description*: string
    author*:      string
    cards*:       seq[Card]

  Team* = object
    name*:  string
    score*: int
    color*: tuple[r,g,b: uint8]

  SessionState* = object
    deck*:        Deck
    teams*:       seq[Team]
    drawnCards*:  seq[string]    ## card IDs đã rút
    currentCard*: int            ## index trong deck, -1 nếu chưa có
    showAnswer*:  bool
    roundNumber*: int
    isLive*:      bool           ## đang ở Stage Mode

  AppScreen* = enum
    screenEditor       ## Deck & Card Editor
    screenLiveHost     ## Stage / Live Host Mode
    screenRulesExport  ## Rules & Export

  AppState* = object
    screen*:         AppScreen
    session*:        SessionState
    decks*:          seq[Deck]
    selectedDeckIdx*: int
    selectedCardIdx*: int
    dbPath*:         string
    luaEngine*:      pointer      ## LuaState*, quản lý bởi Lua module
    errorMsg*:       string
    statusMsg*:      string
    isDirty*:        bool         ## có thay đổi chưa lưu
