# =============================================================================
# lua_engine.nim — Nhúng LuaJIT, expose API cho Lua scripts
# Cho phép viết luật chơi (scoring, unlock, effects) bằng Lua
# =============================================================================
import std/[tables, strutils, json]
import types

# ── LuaJIT C bindings ─────────────────────────────────────────────────────────
{.pragma: lua, importc, cdecl, dynlib: "lua51".}

type
  LuaState* = distinct pointer
  LuaCFunction = proc(L: LuaState): cint {.cdecl.}

const LUA_GLOBALSINDEX* = -10002
const LUA_MULTRET*      = -1
const LUA_OK*           = 0

proc luaL_newstate*(): LuaState                              {.lua.}
proc luaL_openlibs*(L: LuaState)                             {.lua.}
proc lua_close*(L: LuaState)                                 {.lua.}
proc luaL_loadstring*(L: LuaState, s: cstring): cint         {.lua.}
proc luaL_loadfile*(L: LuaState, path: cstring): cint        {.lua.}
proc lua_pcall*(L: LuaState, nargs, nresults, errfunc: cint): cint {.lua.}
proc lua_tostring*(L: LuaState, idx: cint): cstring          {.lua, importc: "lua_tolstring".}
proc lua_tonumber*(L: LuaState, idx: cint): float64          {.lua.}
proc lua_toboolean*(L: LuaState, idx: cint): cint            {.lua.}
proc lua_gettop*(L: LuaState): cint                          {.lua.}
proc lua_settop*(L: LuaState, idx: cint)                     {.lua.}
proc lua_pushstring*(L: LuaState, s: cstring)                {.lua.}
proc lua_pushnumber*(L: LuaState, n: float64)                {.lua.}
proc lua_pushboolean*(L: LuaState, b: cint)                  {.lua.}
proc lua_pushnil*(L: LuaState)                               {.lua.}
proc lua_pushcclosure*(L: LuaState, fn: LuaCFunction, n: cint) {.lua.}
proc lua_setglobal*(L: LuaState, name: cstring)              {.lua.}
proc lua_getglobal*(L: LuaState, name: cstring)              {.lua.}
proc lua_type*(L: LuaState, idx: cint): cint                 {.lua.}
proc lua_isnumber*(L: LuaState, idx: cint): cint             {.lua.}
proc lua_isstring*(L: LuaState, idx: cint): cint             {.lua.}
proc lua_pop*(L: LuaState, n: cint) = lua_settop(L, -n - 1)
proc luaL_tolstring*(L: LuaState, idx: cint, len: ptr csize_t): cstring {.lua, importc: "lua_tolstring".}

# ── Engine wrapper ────────────────────────────────────────────────────────────

type LuaEngine* = ref object
  L*:          LuaState
  loadedFiles*: seq[string]

proc newLuaEngine*(): LuaEngine =
  result = LuaEngine()
  result.L = luaL_newstate()
  luaL_openlibs(result.L)
  result.registerGameAPI()

proc close*(eng: LuaEngine) =
  lua_close(eng.L)

# ── Expose GameCardApp API vào Lua ────────────────────────────────────────────
# Lua scripts có thể gọi:
#   gc.log(msg)
#   gc.score(teamIdx)                → số điểm hiện tại
#   gc.addScore(teamIdx, delta)
#   gc.cardDifficulty()              → 1-5
#   gc.cardCategory()                → string
#   gc.roundNumber()                 → số vòng
#   gc.drawNext()                    → trigger rút thẻ tiếp

# Global state pointer để callbacks Lua truy cập
var globalAppState: ptr AppState = nil

proc setGlobalState*(state: ptr AppState) =
  globalAppState = state

proc gcLog(L: LuaState): cint {.cdecl.} =
  let msg = $lua_tostring(L, 1)
  echo "[Lua] " & msg
  0

proc gcScore(L: LuaState): cint {.cdecl.} =
  let idx = lua_tonumber(L, 1).int
  if globalAppState != nil and idx >= 0 and idx < globalAppState.session.teams.len:
    lua_pushnumber(L, globalAppState.session.teams[idx].score.float64)
  else:
    lua_pushnumber(L, 0)
  1

proc gcAddScore(L: LuaState): cint {.cdecl.} =
  let idx   = lua_tonumber(L, 1).int
  let delta = lua_tonumber(L, 2).int
  if globalAppState != nil and idx >= 0 and idx < globalAppState.session.teams.len:
    globalAppState.session.teams[idx].score += delta
  0

proc gcCardDifficulty(L: LuaState): cint {.cdecl.} =
  if globalAppState != nil:
    let ci = globalAppState.session.currentCard
    if ci >= 0 and ci < globalAppState.session.deck.cards.len:
      lua_pushnumber(L, globalAppState.session.deck.cards[ci].difficulty.float64)
      return 1
  lua_pushnumber(L, 3.0)
  1

proc gcCardCategory(L: LuaState): cint {.cdecl.} =
  if globalAppState != nil:
    let ci = globalAppState.session.currentCard
    if ci >= 0 and ci < globalAppState.session.deck.cards.len:
      lua_pushstring(L, globalAppState.session.deck.cards[ci].category.cstring)
      return 1
  lua_pushstring(L, "")
  1

proc gcRoundNumber(L: LuaState): cint {.cdecl.} =
  if globalAppState != nil:
    lua_pushnumber(L, globalAppState.session.roundNumber.float64)
  else:
    lua_pushnumber(L, 0)
  1

proc registerGameAPI*(eng: LuaEngine) =
  let L = eng.L
  # Tạo table 'gc' trong Lua
  luaL_loadstring(L, "gc = {}") |> discard
  discard lua_pcall(L, 0, 0, 0)

  proc reg(name: string, fn: LuaCFunction) =
    lua_pushcclosure(L, fn, 0)
    lua_setglobal(L, name.cstring)

  # Đăng ký qua globals rồi Lua sẽ gán vào gc table
  reg("_gc_log",             gcLog)
  reg("_gc_score",           gcScore)
  reg("_gc_add_score",       gcAddScore)
  reg("_gc_card_difficulty", gcCardDifficulty)
  reg("_gc_card_category",   gcCardCategory)
  reg("_gc_round_number",    gcRoundNumber)

  # Bind vào gc table
  let setup = """
    gc.log             = _gc_log
    gc.score           = _gc_score
    gc.addScore        = _gc_add_score
    gc.cardDifficulty  = _gc_card_difficulty
    gc.cardCategory    = _gc_card_category
    gc.roundNumber     = _gc_round_number
  """
  discard luaL_loadstring(L, setup.cstring)
  discard lua_pcall(L, 0, 0, 0)

proc loadScript*(eng: LuaEngine, path: string): bool =
  let rc = luaL_loadfile(eng.L, path.cstring)
  if rc != 0:
    echo "Lua load error: ", $lua_tostring(eng.L, -1)
    lua_pop(eng.L, 1)
    return false
  let rc2 = lua_pcall(eng.L, 0, 0, 0)
  if rc2 != 0:
    echo "Lua run error: ", $lua_tostring(eng.L, -1)
    lua_pop(eng.L, 1)
    return false
  eng.loadedFiles.add(path)
  true

proc callFunction*(eng: LuaEngine, funcName: string, args: seq[float64] = @[]): float64 =
  ## Gọi hàm Lua toàn cục, trả về số. Trả NaN nếu không tìm thấy.
  lua_getglobal(eng.L, funcName.cstring)
  if lua_type(eng.L, -1) == 0: # LUA_TNIL
    lua_pop(eng.L, 1)
    return 0.0
  for a in args:
    lua_pushnumber(eng.L, a)
  let rc = lua_pcall(eng.L, args.len.cint, 1, 0)
  if rc != 0:
    echo "Lua call error (", funcName, "): ", $lua_tostring(eng.L, -1)
    lua_pop(eng.L, 1)
    return 0.0
  result = lua_tonumber(eng.L, -1)
  lua_pop(eng.L, 1)

proc evalString*(eng: LuaEngine, code: string): bool =
  let rc = luaL_loadstring(eng.L, code.cstring)
  if rc != 0:
    lua_pop(eng.L, 1); return false
  let rc2 = lua_pcall(eng.L, 0, 0, 0)
  if rc2 != 0:
    lua_pop(eng.L, 1); return false
  true

template discard*(x: cint) = discard x
template `|>`*(x: cint, y: untyped) = discard x
