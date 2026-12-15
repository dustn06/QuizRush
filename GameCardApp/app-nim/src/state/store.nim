# =============================================================================
# store.nim — Application state management + data loading từ Zig DB
# =============================================================================
import std/[json, strutils, times, tables, algorithm, sequtils]
import ../types
import ../ffi

# ── JSON → Domain types ───────────────────────────────────────────────────────

proc questionFromJson*(n: JsonNode): Question =
  result.id            = n{"id"}.getStr
  result.deckId        = n{"deck_id"}.getStr
  let qt               = n{"type"}.getStr("mcq")
  result.qtype         = case qt
    of "true_false": qtTrueFalse
    of "short":      qtShort
    of "event":      qtEvent
    else:            qtMCQ
  result.content       = n{"content"}.getStr
  result.imagePath     = n{"image_path"}.getStr
  if n.hasKey("options") and n["options"].kind == JArray:
    for o in n["options"]: result.options.add(o.getStr)
  result.correctAnswer = n{"correct_answer"}.getStr
  result.explanation   = n{"explanation"}.getStr
  result.points        = n{"points"}.getInt(10)
  result.timeLimit     = n{"time_limit"}.getInt(30)
  result.orderIdx      = n{"order_idx"}.getInt(0)

proc deckFromJson*(n: JsonNode): Deck =
  result.id          = n{"id"}.getStr
  result.ownerId     = n{"owner_id"}.getStr
  result.title       = n{"title"}.getStr
  result.description = n{"description"}.getStr
  result.coverImage  = n{"cover_image"}.getStr
  result.category    = n{"category"}.getStr
  result.luaScript   = n{"lua_script"}.getStr("default_quiz")
  result.createdAt   = n{"created_at"}.getBiggestInt(0)
  result.updatedAt   = n{"updated_at"}.getBiggestInt(0)
  if n.hasKey("tags") and n["tags"].kind == JArray:
    for t in n["tags"]: result.tags.add(t.getStr)
  if n.hasKey("questions") and n["questions"].kind == JArray:
    for q in n["questions"]:
      result.questions.add(questionFromJson(q))
    result.questions.sort(proc(a,b: Question): int = cmp(a.orderIdx, b.orderIdx))

proc assignmentFromJson*(n: JsonNode): Assignment =
  result.id           = n{"id"}.getStr
  result.deckId       = n{"deck_id"}.getStr
  result.deckTitle    = n{"title"}.getStr
  result.coverImage   = n{"cover_image"}.getStr
  result.assignedBy   = n{"assigned_by"}.getStr
  result.title        = n{"title"}.getStr
  result.description  = n{"description"}.getStr
  result.joinCode     = n{"join_code"}.getStr
  result.maxAttempts  = n{"max_attempts"}.getInt(1)
  result.questionCount = n{"question_count"}.getInt(0)
  result.startTime    = n{"start_time"}.getBiggestInt(0)
  result.endTime      = n{"end_time"}.getBiggestInt(0)
  result.createdAt    = n{"created_at"}.getBiggestInt(0)
  let st              = n{"status"}.getStr("active")
  result.status       = case st
    of "expired":   asExpired
    of "completed": asCompleted
    of "draft":     asDraft
    else:           asActive
  let md              = n{"mode"}.getStr("quiz")
  result.mode         = case md
    of "exam":  amExam
    of "event": amEvent
    else:       amQuiz

proc sessionFromJson*(n: JsonNode): Session =
  result.id           = n{"id"}.getStr
  result.userId       = n{"user_id"}.getStr
  result.assignmentId = n{"assignment_id"}.getStr
  result.deckId       = n{"deck_id"}.getStr
  result.startedAt    = n{"started_at"}.getBiggestInt(0)
  result.endedAt      = n{"ended_at"}.getBiggestInt(0)
  result.score        = n{"score"}.getInt(0)
  result.maxScore     = n{"max_score"}.getInt(0)
  result.accuracy     = n{"accuracy"}.getFloat(0.0)
  result.coinsEarned  = n{"coins_earned"}.getInt(0)
  let ss              = n{"status"}.getStr("completed")
  result.status       = case ss
    of "in_progress": ssInProgress
    of "abandoned":   ssAbandoned
    else:             ssCompleted
  if n.hasKey("answers") and n["answers"].kind == JArray:
    for a in n["answers"]:
      result.answers.add(AnswerRecord(
        questionId:  a{"question_id"}.getStr,
        chosen:      a{"chosen"}.getStr,
        correct:     a{"correct"}.getBool,
        timeTakenMs: a{"time_taken_ms"}.getInt(0)
      ))

proc userFromJson*(n: JsonNode): User =
  result.id          = n{"id"}.getStr
  result.username    = n{"username"}.getStr
  result.displayName = n{"display_name"}.getStr
  result.coins       = n{"coins"}.getInt(0)
  result.avatarId    = n{"avatar_id"}.getStr("avatar_default")
  result.themeId     = n{"theme_id"}.getStr("theme_dark")
  result.createdAt   = n{"created_at"}.getBiggestInt(0)
  result.lastActive  = n{"last_active"}.getBiggestInt(0)
  if n.hasKey("stats"):
    let s = n["stats"]
    result.stats.totalSessions  = s{"total_sessions"}.getInt
    result.stats.totalCorrect   = s{"total_correct"}.getInt
    result.stats.totalQuestions = s{"total_questions"}.getInt
    if s.hasKey("accuracy_by_category") and s["accuracy_by_category"].kind == JObject:
      for k, v in s["accuracy_by_category"]:
        result.stats.accuracyByCategory[k] = v.getFloat

proc shopItemFromJson*(n: JsonNode): ShopItem =
  result.id          = n{"id"}.getStr
  result.name        = n{"name"}.getStr
  result.description = n{"description"}.getStr
  result.price       = n{"price"}.getInt(0)
  result.assetPath   = n{"asset_path"}.getStr
  result.previewPath = n{"preview_path"}.getStr
  result.isOwned     = n{"is_owned"}.getBool
  result.isEquipped  = n{"is_equipped"}.getBool
  let it             = n{"type"}.getStr("badge")
  result.itemType    = case it
    of "theme":  siTheme
    of "sound":  siSound
    of "avatar": siAvatar
    else:        siBadge

proc questFromJson*(n: JsonNode): Quest =
  result.id          = n{"id"}.getStr
  result.title       = n{"title"}.getStr
  result.description = n{"description"}.getStr
  result.questType   = n{"type"}.getStr
  result.targetValue = n{"target_value"}.getInt(1)
  result.rewardCoins = n{"reward_coins"}.getInt(10)
  result.isDaily     = n{"is_daily"}.getBool(true)
  result.progress    = n{"progress"}.getInt(0)
  result.isCompleted = n{"completed_at"}.getInt(0) > 0

# ── Domain → JSON ─────────────────────────────────────────────────────────────

proc toJson*(u: User): JsonNode =
  var statsNode = %*{
    "total_sessions":  u.stats.totalSessions,
    "total_correct":   u.stats.totalCorrect,
    "total_questions": u.stats.totalQuestions
  }
  var accNode = newJObject()
  for k, v in u.stats.accuracyByCategory:
    accNode[k] = %v
  statsNode["accuracy_by_category"] = accNode
  %*{
    "id": u.id, "username": u.username, "display_name": u.displayName,
    "coins": u.coins, "avatar_id": u.avatarId, "theme_id": u.themeId,
    "stats": statsNode, "created_at": u.createdAt, "last_active": u.lastActive
  }

proc toJson*(s: Session): JsonNode =
  var answersArr = newJArray()
  for a in s.answers:
    answersArr.add(%*{
      "question_id": a.questionId, "chosen": a.chosen,
      "correct": a.correct, "time_taken_ms": a.timeTakenMs
    })
  %*{
    "id": s.id, "user_id": s.userId,
    "assignment_id": s.assignmentId, "deck_id": s.deckId,
    "started_at": s.startedAt, "ended_at": s.endedAt,
    "score": s.score, "max_score": s.maxScore,
    "accuracy": s.accuracy, "coins_earned": s.coinsEarned,
    "answers": answersArr,
    "status": $s.status
  }

# ── Store operations ──────────────────────────────────────────────────────────

proc loadUser*(state: var AppState, userId: string) =
  let n = dbGetUser(state.dbHandle, userId)
  if n.kind != JNull:
    state.currentUser = userFromJson(n)
  else:
    # Tạo user mới nếu chưa tồn tại
    state.currentUser = User(
      id: userId, username: "player",
      displayName: "Người chơi", coins: 0,
      avatarId: "avatar_default", themeId: "theme_dark",
      createdAt: epochTime().int64, lastActive: epochTime().int64
    )
    discard db_upsert_user(state.dbHandle, ($toJson(state.currentUser)).cstring)

proc loadAssignments*(state: var AppState) =
  let now = epochTime().int64
  state.assignments = @[]
  for n in dbListAssignments(state.dbHandle, state.currentUser.id):
    var a = assignmentFromJson(n)
    # Cập nhật status theo thời gian thực
    if a.status == asActive and a.endTime > 0 and a.endTime < now:
      a.status = asExpired
    state.assignments.add(a)
  # Sort: active trước, rồi theo endTime
  state.assignments.sort(proc(a, b: Assignment): int =
    if a.status == asActive and b.status != asActive: return -1
    if b.status == asActive and a.status != asActive: return 1
    cmp(a.endTime, b.endTime)
  )

proc loadSessions*(state: var AppState) =
  state.sessions = @[]
  for n in dbListSessions(state.dbHandle, state.currentUser.id):
    state.sessions.add(sessionFromJson(n))
  state.sessions.sort(proc(a, b: Session): int = cmp(b.startedAt, a.startedAt))

proc loadMyDecks*(state: var AppState) =
  state.myDecks = @[]
  for n in dbListDecks(state.dbHandle, state.currentUser.id):
    state.myDecks.add(deckFromJson(n))

proc loadShop*(state: var AppState) =
  state.shopItems = @[]
  for n in dbListShopItems(state.dbHandle):
    state.shopItems.add(shopItemFromJson(n))

proc loadQuests*(state: var AppState) =
  state.quests = @[]
  for n in dbListQuests(state.dbHandle, state.currentUser.id):
    state.quests.add(questFromJson(n))

proc saveCurrentUser*(state: AppState) =
  discard db_upsert_user(state.dbHandle, ($toJson(state.currentUser)).cstring)

proc saveSession*(state: AppState, session: Session) =
  discard dbSaveSession(state.dbHandle, toJson(session))

proc lookupAssignmentByCode*(state: var AppState, code: string): bool =
  let n = dbGetAssignmentByCode(state.dbHandle, code)
  if n.kind == JNull: return false
  let a = assignmentFromJson(n)
  # Kiểm tra còn hiệu lực
  let now = epochTime().int64
  if a.endTime > 0 and a.endTime < now: return false
  # Nạp deck
  let dn = dbGetDeck(state.dbHandle, a.deckId)
  if dn.kind == JNull: return false
  let deck = deckFromJson(dn)
  state.quiz = ActiveQuiz(
    deck: deck, assignment: a,
    currentIdx: 0, phase: qpWaiting,
    timeRemaining: deck.questions[0].timeLimit.float,
    startedAt: epochTime().int64
  )
  state.hasActiveQuiz = true
  true

proc addToast*(state: var AppState, msg: string, kind: ToastKind = toastInfo) =
  state.toasts.add(Toast(message: msg, kind: kind, ttl: 3.0))

proc tickToasts*(state: var AppState, dt: float) =
  var alive: seq[Toast]
  for t in state.toasts.mitems:
    t.ttl -= dt
    if t.ttl > 0: alive.add(t)
  state.toasts = alive

proc navigate*(state: var AppState, to: Screen) =
  state.prevScreen = state.screen
  state.screen     = to
  state.animState  = animFadeIn
  state.animProgress = 0.0
  state.scrollY    = 0.0

proc goBack*(state: var AppState) =
  navigate(state, state.prevScreen)
