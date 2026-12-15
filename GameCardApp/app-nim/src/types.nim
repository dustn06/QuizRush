# =============================================================================
# types.nim — Toàn bộ kiểu dữ liệu chung cho GameCardApp
# =============================================================================
import std/[tables, times]

# ── Primitives ────────────────────────────────────────────────────────────────
type
  Color* = object
    r*, g*, b*, a*: uint8

  Vec2* = object
    x*, y*: float32

  Rect* = object
    x*, y*, w*, h*: float32

# ── Màu theme ─────────────────────────────────────────────────────────────────
type
  ThemeColors* = object
    bg*:          Color  # nền chính
    bgPanel*:     Color  # nền panel/card
    bgHover*:     Color  # hover state
    accent*:      Color  # màu nhấn chính (tím/xanh)
    accentAlt*:   Color  # màu nhấn phụ
    textPrimary*: Color
    textSecondary*: Color
    textMuted*:   Color
    success*:     Color
    warning*:     Color
    danger*:      Color
    border*:      Color
    shadow*:      Color

proc darkTheme*(): ThemeColors =
  ThemeColors(
    bg:           Color(r:15,  g:15,  b:25,  a:255),
    bgPanel:      Color(r:25,  g:25,  b:40,  a:255),
    bgHover:      Color(r:35,  g:35,  b:55,  a:255),
    accent:       Color(r:124, g:77,  b:255, a:255),  # Quizizz purple
    accentAlt:    Color(r:0,   g:200, b:180, a:255),  # teal
    textPrimary:  Color(r:240, g:240, b:250, a:255),
    textSecondary:Color(r:180, g:180, b:200, a:255),
    textMuted:    Color(r:120, g:120, b:140, a:255),
    success:      Color(r:50,  g:200, b:100, a:255),
    warning:      Color(r:255, g:170, b:30,  a:255),
    danger:       Color(r:255, g:70,  b:80,  a:255),
    border:       Color(r:50,  g:50,  b:70,  a:255),
    shadow:       Color(r:0,   g:0,   b:0,   a:120),
  )

proc lightTheme*(): ThemeColors =
  ThemeColors(
    bg:           Color(r:245, g:245, b:252, a:255),
    bgPanel:      Color(r:255, g:255, b:255, a:255),
    bgHover:      Color(r:235, g:235, b:248, a:255),
    accent:       Color(r:100, g:50,  b:230, a:255),
    accentAlt:    Color(r:0,   g:170, b:155, a:255),
    textPrimary:  Color(r:20,  g:20,  b:40,  a:255),
    textSecondary:Color(r:80,  g:80,  b:100, a:255),
    textMuted:    Color(r:150, g:150, b:170, a:255),
    success:      Color(r:30,  g:170, b:80,  a:255),
    warning:      Color(r:220, g:140, b:0,   a:255),
    danger:       Color(r:220, g:40,  b:50,  a:255),
    border:       Color(r:210, g:210, b:225, a:255),
    shadow:       Color(r:0,   g:0,   b:0,   a:40),
  )

# ── Domain types ──────────────────────────────────────────────────────────────
type
  QuestionType* = enum
    qtMCQ        = "mcq"
    qtTrueFalse  = "true_false"
    qtShort      = "short"
    qtEvent      = "event"

  AssignmentMode* = enum
    amQuiz   = "quiz"
    amExam   = "exam"
    amEvent  = "event"

  AssignmentStatus* = enum
    asActive    = "active"
    asExpired   = "expired"
    asCompleted = "completed"
    asDraft     = "draft"

  SessionStatus* = enum
    ssInProgress = "in_progress"
    ssCompleted  = "completed"
    ssAbandoned  = "abandoned"

  ShopItemType* = enum
    siTheme  = "theme"
    siSound  = "sound"
    siBadge  = "badge"
    siAvatar = "avatar"

  Question* = object
    id*:            string
    deckId*:        string
    qtype*:         QuestionType
    content*:       string
    imagePath*:     string
    options*:       seq[string]   # A, B, C, D hoặc rỗng
    correctAnswer*: string
    explanation*:   string
    points*:        int
    timeLimit*:     int           # giây
    orderIdx*:      int

  Deck* = object
    id*:           string
    ownerId*:      string
    title*:        string
    description*:  string
    coverImage*:   string
    category*:     string
    tags*:         seq[string]
    questions*:    seq[Question]
    luaScript*:    string
    createdAt*:    int64
    updatedAt*:    int64

  Assignment* = object
    id*:          string
    deckId*:      string
    deckTitle*:   string         # denormalized cho UI
    coverImage*:  string
    assignedBy*:  string
    title*:       string
    description*: string
    status*:      AssignmentStatus
    startTime*:   int64          # Unix timestamp
    endTime*:     int64
    mode*:        AssignmentMode
    joinCode*:    string
    maxAttempts*: int
    questionCount*: int
    createdAt*:   int64

  AnswerRecord* = object
    questionId*:  string
    chosen*:      string
    correct*:     bool
    timeTakenMs*: int

  Session* = object
    id*:          string
    userId*:      string
    assignmentId*: string
    deckId*:      string
    startedAt*:   int64
    endedAt*:     int64
    score*:       int
    maxScore*:    int
    accuracy*:    float
    coinsEarned*: int
    answers*:     seq[AnswerRecord]
    status*:      SessionStatus

  UserStats* = object
    totalSessions*:  int
    totalCorrect*:   int
    totalQuestions*: int
    accuracyByCategory*: Table[string, float]

  User* = object
    id*:          string
    username*:    string
    displayName*: string
    coins*:       int
    avatarId*:    string
    themeId*:     string
    stats*:       UserStats
    createdAt*:   int64
    lastActive*:  int64

  ShopItem* = object
    id*:          string
    name*:        string
    description*: string
    itemType*:    ShopItemType
    price*:       int
    assetPath*:   string
    previewPath*: string
    isOwned*:     bool
    isEquipped*:  bool

  Quest* = object
    id*:          string
    title*:       string
    description*: string
    questType*:   string
    targetValue*: int
    rewardCoins*: int
    isDaily*:     bool
    progress*:    int
    isCompleted*: bool

# ── Navigation & App State Machine ───────────────────────────────────────────
type
  Screen* = enum
    scrHome        = "home"
    scrHistory     = "history"
    scrMyDecks     = "my_decks"
    scrExam        = "exam"
    scrCalendar    = "calendar"
    scrShop        = "shop"
    scrProfile     = "profile"
    scrQuiz        = "quiz"          # màn hình làm bài
    scrResult      = "result"        # màn hình kết quả
    scrDeckEditor  = "deck_editor"
    scrStageMode   = "stage_mode"    # mode chiếu cho host

  AnimState* = enum
    animNone
    animFadeIn
    animFadeOut
    animSlideLeft
    animSlideRight
    animPop        # scale bounce

  ToastKind* = enum
    toastInfo
    toastSuccess
    toastWarning
    toastError

  Toast* = object
    message*: string
    kind*:    ToastKind
    ttl*:     float   # time-to-live giây

  QuizPhase* = enum
    qpWaiting      # chờ bắt đầu
    qpQuestion     # đang hiện câu hỏi + đếm ngược
    qpReveal       # đang hiện đáp án
    qpTransition   # animation chuyển câu
    qpFinished     # kết thúc bài

  ActiveQuiz* = object
    deck*:          Deck
    assignment*:    Assignment
    currentIdx*:    int          # index câu hỏi hiện tại
    phase*:         QuizPhase
    timeRemaining*: float        # giây còn lại cho câu này
    totalTime*:     float        # thời gian tổng (exam mode)
    chosenAnswer*:  string
    answers*:       seq[AnswerRecord]
    score*:         int
    streak*:        int
    coins*:         int
    startedAt*:     int64
    lastAnswerMs*:  int64        # timestamp ms khi trả lời

  AppState* = object
    # Navigation
    screen*:        Screen
    prevScreen*:    Screen
    animState*:     AnimState
    animProgress*:  float        # 0..1

    # Data
    currentUser*:   User
    assignments*:   seq[Assignment]
    sessions*:      seq[Session]
    myDecks*:       seq[Deck]
    shopItems*:     seq[ShopItem]
    quests*:        seq[Quest]

    # Active quiz session
    quiz*:          ActiveQuiz
    hasActiveQuiz*: bool

    # UI state
    joinCodeInput*: string
    joinCodeError*: string
    toasts*:        seq[Toast]
    theme*:         ThemeColors
    isLoading*:     bool
    loadingMsg*:    string
    scrollY*:       float        # scroll offset cho list views
    selectedIdx*:   int          # selection trong list
    searchQuery*:   string
    calendarMonth*: int          # 1-12
    calendarYear*:  int

    # Editor state
    editingDeck*:   Deck
    editingCardIdx*: int
    isDirty*:       bool

    # DB handle (opaque, managed by Zig core)
    dbHandle*:      pointer
    # Lua engine
    luaHandle*:     pointer

    # Window info
    winW*, winH*:   int
    dpiScale*:      float
    fps*:           float
