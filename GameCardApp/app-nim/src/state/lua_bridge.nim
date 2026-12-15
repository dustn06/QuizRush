# =============================================================================
# lua_bridge.nim — Nim ↔ Lua contract implementation
# Inject gc.* API vào Lua state, gọi scoring functions
# =============================================================================
import std/[tables, math, strutils]
import ../types
import ../ffi

# Global state pointer — Lua callbacks cần truy cập
var gState: ptr AppState = nil

proc setGlobalState*(s: ptr AppState) = gState = s

# ── gc.* API callbacks (C cdecl) ─────────────────────────────────────────────

proc gcLog(L: LuaState): cint {.cdecl.} =
  if lua_isstring(L, 1) != 0:
    echo "[Lua] ", $lua_tostring(L, 1)
  0

proc gcGetConfig(L: LuaState): cint {.cdecl.} =
  # Trả về config từ AppState hoặc assignment settings
  let key = if lua_isstring(L, 1) != 0: $lua_tostring(L, 1) else: ""
  case key
  of "pass_threshold": lua_pushnumber(L, 60.0)
  of "time_limit_total":
    if gState != nil and gState.hasActiveQuiz:
      lua_pushnumber(L, gState.quiz.totalTime)
    else: lua_pushnumber(L, 1200.0) # 20 phút default
  else: lua_pushnil(L)
  1

proc gcPlayerCount(L: LuaState): cint {.cdecl.} =
  lua_pushnumber(L, 1.0) # single player, LAN mode sẽ cập nhật
  1

proc gcRoundNumber(L: LuaState): cint {.cdecl.} =
  if gState != nil and gState.hasActiveQuiz:
    lua_pushnumber(L, (gState.quiz.currentIdx + 1).float64)
  else: lua_pushnumber(L, 1.0)
  1

proc gcStreakOf(L: LuaState): cint {.cdecl.} =
  # player_id param (ignored in single-player, return current streak)
  if gState != nil and gState.hasActiveQuiz:
    lua_pushnumber(L, gState.quiz.streak.float64)
  else: lua_pushnumber(L, 0.0)
  1

proc gcTimeLimit(L: LuaState): cint {.cdecl.} =
  if gState != nil and gState.hasActiveQuiz:
    let idx = gState.quiz.currentIdx
    if idx < gState.quiz.deck.questions.len:
      lua_pushnumber(L, gState.quiz.deck.questions[idx].timeLimit.float64)
      return 1
  lua_pushnumber(L, 30.0)
  1

proc gcGetPlayerScore(L: LuaState): cint {.cdecl.} =
  if gState != nil and gState.hasActiveQuiz:
    lua_pushnumber(L, gState.quiz.score.float64)
  else: lua_pushnumber(L, 0.0)
  1

proc gcAddCoins(L: LuaState): cint {.cdecl.} =
  let n = if lua_isnumber(L, 1) != 0: lua_tonumber(L, 1).int else: 0
  if gState != nil:
    gState.currentUser.coins += n
    if gState.hasActiveQuiz: gState.quiz.coins += n
  0

# ── LuaEngine ────────────────────────────────────────────────────────────────

type LuaEngine* = ref object
  L*:          LuaState
  loadedScripts*: seq[string]

proc newLuaEngine*(state: ptr AppState): LuaEngine =
  gState = state
  result = LuaEngine()
  result.L = luaL_newstate()
  luaL_openlibs(result.L)

  # Criar tabela gc
  discard luaL_loadstring(result.L, "gc = {}")
  discard lua_pcall(result.L, 0, 0, 0)

  # Registrar funções
  template reg(name: string, fn: LuaCFunction) =
    lua_pushcclosure(result.L, fn, 0)
    lua_setglobal(result.L, name.cstring)

  reg("_gcLog",             gcLog)
  reg("_gcGetConfig",       gcGetConfig)
  reg("_gcPlayerCount",     gcPlayerCount)
  reg("_gcRoundNumber",     gcRoundNumber)
  reg("_gcStreakOf",         gcStreakOf)
  reg("_gcTimeLimit",       gcTimeLimit)
  reg("_gcGetPlayerScore",  gcGetPlayerScore)
  reg("_gcAddCoins",        gcAddCoins)

  let setup = """
    gc.log            = _gcLog
    gc.getConfig      = _gcGetConfig
    gc.playerCount    = _gcPlayerCount
    gc.roundNumber    = _gcRoundNumber
    gc.streakOf       = _gcStreakOf
    gc.timeLimit      = _gcTimeLimit
    gc.getPlayerScore = _gcGetPlayerScore
    gc.addCoins       = _gcAddCoins
  """
  discard luaL_loadstring(result.L, setup.cstring)
  discard lua_pcall(result.L, 0, 0, 0)

proc close*(eng: LuaEngine) =
  if eng.L != LuaState(nil):
    lua_close(eng.L)

proc loadScript*(eng: LuaEngine, path: string): bool =
  let rc = luaL_loadfile(eng.L, path.cstring)
  if rc != 0:
    echo "Lua load error (", path, "): ", $lua_tostring(eng.L, -1)
    lua_pop(eng.L, 1); return false
  let rc2 = lua_pcall(eng.L, 0, 0, 0)
  if rc2 != 0:
    echo "Lua run error (", path, "): ", $lua_tostring(eng.L, -1)
    lua_pop(eng.L, 1); return false
  eng.loadedScripts.add(path)
  true

proc loadInitScript*(eng: LuaEngine, scriptsDir: string): bool =
  eng.loadScript(scriptsDir & "/init.lua")

# ── Scoring contract ──────────────────────────────────────────────────────────

proc callCalcScore*(eng: LuaEngine,
    playerId: string, isCorrect: bool, timeTakenMs: int,
    difficulty: int, pointsBase: int): ScoreResult =
  ## Gọi hàm Lua: calc_score(player_id, is_correct, time_taken_ms, difficulty, points_base)
  ## → {score, coins, streak_bonus, speed_bonus}
  let L = eng.L
  lua_getglobal(L, "calc_score")
  if lua_type(L, -1) != LUA_TFUNCTION:
    lua_pop(L, 1)
    # Fallback tính điểm đơn giản
    return ScoreResult(
      score: if isCorrect: pointsBase else: 0,
      coins: if isCorrect: max(1, pointsBase div 10) else: 0
    )

  lua_pushstring(L, playerId.cstring)
  lua_pushboolean(L, if isCorrect: 1 else: 0)
  lua_pushnumber(L, timeTakenMs.float64)
  lua_pushnumber(L, difficulty.float64)
  lua_pushnumber(L, pointsBase.float64)

  if lua_pcall(L, 5, 1, 0) != 0:
    echo "calc_score error: ", $lua_tostring(L, -1)
    lua_pop(L, 1)
    return ScoreResult(score: if isCorrect: pointsBase else: 0)

  # Đọc kết quả table
  if lua_istable(L, -1) != 0:
    lua_getfield(L, -1, "score")
    result.score = lua_tonumber(L, -1).int; lua_pop(L, 1)
    lua_getfield(L, -1, "coins")
    result.coins = lua_tonumber(L, -1).int; lua_pop(L, 1)
    lua_getfield(L, -1, "streak_bonus")
    result.streakBonus = lua_tonumber(L, -1).int; lua_pop(L, 1)
    lua_getfield(L, -1, "speed_bonus")
    result.speedBonus = lua_tonumber(L, -1).int; lua_pop(L, 1)
  lua_pop(L, 1)

proc callSessionEnd*(eng: LuaEngine,
    playerId: string, totalCorrect: int,
    totalQuestions: int, totalScore: int): SessionEndResult =
  ## Gọi hàm Lua: on_session_end → {final_score, coins_total, rank_label}
  let L = eng.L
  lua_getglobal(L, "on_session_end")
  if lua_type(L, -1) != LUA_TFUNCTION:
    lua_pop(L, 1)
    let acc = if totalQuestions > 0: totalCorrect.float / totalQuestions.float else: 0.0
    let label = if acc >= 0.9: "⭐ Xuất sắc"
                elif acc >= 0.7: "✅ Tốt"
                elif acc >= 0.5: "📈 Khá"
                else: "💪 Cố lên"
    return SessionEndResult(finalScore: totalScore,
      coinsTotal: max(0, totalScore div 10), rankLabel: label)

  lua_pushstring(L, playerId.cstring)
  lua_pushnumber(L, totalCorrect.float64)
  lua_pushnumber(L, totalQuestions.float64)
  lua_pushnumber(L, totalScore.float64)

  if lua_pcall(L, 4, 1, 0) != 0:
    lua_pop(L, 1)
    return SessionEndResult(finalScore: totalScore, rankLabel: "✅ Tốt")

  if lua_istable(L, -1) != 0:
    lua_getfield(L, -1, "final_score")
    result.finalScore = lua_tonumber(L, -1).int; lua_pop(L, 1)
    lua_getfield(L, -1, "coins_total")
    result.coinsTotal = lua_tonumber(L, -1).int; lua_pop(L, 1)
    lua_getfield(L, -1, "rank_label")
    if lua_isstring(L, -1) != 0: result.rankLabel = $lua_tostring(L, -1)
    lua_pop(L, 1)
  lua_pop(L, 1)

proc callCheckQuests*(eng: LuaEngine,
    sessionsToday, sessionsWeek, bestStreak: int,
    avgAccuracy: float): seq[QuestProgress] =
  ## Gọi hàm Lua: check_quest_progress(user_stats) → array
  let L = eng.L
  lua_getglobal(L, "check_quest_progress")
  if lua_type(L, -1) != LUA_TFUNCTION:
    lua_pop(L, 1); return @[]

  lua_newtable(L)
  lua_pushnumber(L, sessionsToday.float64)
  lua_setfield(L, -2, "sessions_today")
  lua_pushnumber(L, sessionsWeek.float64)
  lua_setfield(L, -2, "sessions_week")
  lua_pushnumber(L, bestStreak.float64)
  lua_setfield(L, -2, "best_streak_today")
  lua_pushnumber(L, avgAccuracy)
  lua_setfield(L, -2, "avg_accuracy_today")

  if lua_pcall(L, 1, 1, 0) != 0:
    lua_pop(L, 1); return @[]

  if lua_istable(L, -1) != 0:
    var i = 1
    while true:
      lua_pushnumber(L, i.float64)
      lua_rawget(L, -2)
      if lua_isnil(L, -1) != 0: lua_pop(L, 1); break
      var qp: QuestProgress
      lua_getfield(L, -1, "quest_id")
      if lua_isstring(L, -1) != 0: qp.questId = $lua_tostring(L, -1)
      lua_pop(L, 1)
      lua_getfield(L, -1, "old_progress")
      qp.oldProgress = lua_tonumber(L, -1).int; lua_pop(L, 1)
      lua_getfield(L, -1, "new_progress")
      qp.newProgress = lua_tonumber(L, -1).int; lua_pop(L, 1)
      lua_getfield(L, -1, "completed")
      qp.completed = lua_toboolean(L, -1) != 0; lua_pop(L, 1)
      result.add(qp)
      lua_pop(L, 1)
      inc i
  lua_pop(L, 1)
