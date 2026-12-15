# =============================================================================
# ffi.nim — FFI Contract: Nim ↔ Zig core (C ABI) và Nim ↔ Lua
# Đây là file duy nhất biết về con trỏ C — mọi module khác dùng wrapper Nim
# =============================================================================
import std/[json, strutils, tables]
import types

# ─────────────────────────────────────────────────────────────────────────────
# Phần 1: Zig Core C ABI bindings
# ─────────────────────────────────────────────────────────────────────────────
{.pragma: zigc, importc, cdecl, dynlib: "gamecard_core".}

# -- DB lifecycle --
proc db_open*(path: cstring): pointer                                  {.zigc.}
proc db_close*(h: pointer)                                             {.zigc.}
proc db_init_schema*(h: pointer): cint                                 {.zigc.}
proc db_free_string*(s: cstring)                                       {.zigc.}

# -- User --
proc db_upsert_user*(h: pointer, json: cstring): cint                  {.zigc.}
proc db_get_user*(h: pointer, uid: cstring): cstring                   {.zigc.}
proc db_get_user_stats*(h: pointer, uid: cstring): cstring             {.zigc.}

# -- Deck --
proc db_list_decks*(h: pointer, owner_id: cstring): cstring            {.zigc.}
proc db_get_deck*(h: pointer, deck_id: cstring): cstring               {.zigc.}
proc db_save_deck*(h: pointer, json: cstring): cint                    {.zigc.}
proc db_delete_deck*(h: pointer, deck_id: cstring): cint               {.zigc.}

# -- Assignments --
proc db_list_assignments*(h: pointer, uid: cstring): cstring           {.zigc.}
proc db_get_assignment_by_code*(h: pointer, code: cstring): cstring    {.zigc.}
proc db_save_assignment*(h: pointer, json: cstring): cint              {.zigc.}

# -- Sessions --
proc db_list_sessions*(h: pointer, uid: cstring): cstring              {.zigc.}
proc db_save_session*(h: pointer, json: cstring): cint                 {.zigc.}
proc db_get_session*(h: pointer, sid: cstring): cstring                {.zigc.}

# -- Shop --
proc db_list_shop_items*(h: pointer): cstring                          {.zigc.}
proc db_purchase_item*(h: pointer, uid: cstring, iid: cstring): cint  {.zigc.}
proc db_equip_item*(h: pointer, uid: cstring, iid: cstring): cint     {.zigc.}

# -- Quests --
proc db_list_quests*(h: pointer, uid: cstring): cstring                {.zigc.}
proc db_update_quest_progress*(h: pointer, uid: cstring,
                               qid: cstring, progress: cint): cint     {.zigc.}

# -- Assets --
proc asset_gen_qr*(text: cstring, out_path: cstring, size: cint): cint {.zigc.}
proc asset_pack_deck*(deck_json: cstring, assets_dir: cstring,
                      out_path: cstring): cint                         {.zigc.}
proc asset_unpack_deck*(pkg: cstring, extract_dir: cstring): cstring   {.zigc.}

# -- Net --
proc net_host_room*(code: cstring, port: cint): pointer                {.zigc.}
proc net_room_broadcast*(room: pointer, event_json: cstring)           {.zigc.}
proc net_room_player_count*(room: pointer): cint                       {.zigc.}
proc net_room_get_players*(room: pointer): cstring                     {.zigc.}
proc net_room_close*(room: pointer)                                    {.zigc.}
proc net_join_room*(host_ip: cstring, port: cint,
                    player_json: cstring): pointer                     {.zigc.}
proc net_client_send*(conn: pointer, event_json: cstring)              {.zigc.}
proc net_client_poll*(conn: pointer): cstring                          {.zigc.}
proc net_client_disconnect*(conn: pointer)                             {.zigc.}
proc net_discover_rooms*(timeout_ms: cint): cstring                    {.zigc.}

# ─────────────────────────────────────────────────────────────────────────────
# Phần 2: Nim-side safe wrappers — tự động free C string
# ─────────────────────────────────────────────────────────────────────────────

template withZigStr(call: cstring, body: untyped) =
  let raw {.inject.} = call
  defer: (if raw != nil: db_free_string(raw))
  body

proc dbGetUser*(h: pointer, uid: string): JsonNode =
  withZigStr(db_get_user(h, uid.cstring)):
    if raw == nil: return newJNull()
    result = parseJson($raw)

proc dbGetUserStats*(h: pointer, uid: string): JsonNode =
  withZigStr(db_get_user_stats(h, uid.cstring)):
    if raw == nil: return newJNull()
    result = parseJson($raw)

proc dbListDecks*(h: pointer, ownerId: string): seq[JsonNode] =
  withZigStr(db_list_decks(h, ownerId.cstring)):
    if raw == nil: return @[]
    let arr = parseJson($raw)
    if arr.kind == JArray:
      for item in arr: result.add(item)

proc dbGetDeck*(h: pointer, deckId: string): JsonNode =
  withZigStr(db_get_deck(h, deckId.cstring)):
    if raw == nil: return newJNull()
    result = parseJson($raw)

proc dbSaveDeck*(h: pointer, deck: JsonNode): bool =
  let s = $deck
  db_save_deck(h, s.cstring) == 0

proc dbDeleteDeck*(h: pointer, deckId: string): bool =
  db_delete_deck(h, deckId.cstring) == 0

proc dbListAssignments*(h: pointer, uid: string): seq[JsonNode] =
  withZigStr(db_list_assignments(h, uid.cstring)):
    if raw == nil: return @[]
    let arr = parseJson($raw)
    if arr.kind == JArray:
      for item in arr: result.add(item)

proc dbGetAssignmentByCode*(h: pointer, code: string): JsonNode =
  withZigStr(db_get_assignment_by_code(h, code.cstring)):
    if raw == nil: return newJNull()
    result = parseJson($raw)

proc dbListSessions*(h: pointer, uid: string): seq[JsonNode] =
  withZigStr(db_list_sessions(h, uid.cstring)):
    if raw == nil: return @[]
    let arr = parseJson($raw)
    if arr.kind == JArray:
      for item in arr: result.add(item)

proc dbSaveSession*(h: pointer, session: JsonNode): bool =
  let s = $session
  db_save_session(h, s.cstring) == 0

proc dbListShopItems*(h: pointer): seq[JsonNode] =
  withZigStr(db_list_shop_items(h)):
    if raw == nil: return @[]
    let arr = parseJson($raw)
    if arr.kind == JArray:
      for item in arr: result.add(item)

proc dbListQuests*(h: pointer, uid: string): seq[JsonNode] =
  withZigStr(db_list_quests(h, uid.cstring)):
    if raw == nil: return @[]
    let arr = parseJson($raw)
    if arr.kind == JArray:
      for item in arr: result.add(item)

proc dbUnpackDeck*(h: pointer, pkgPath: string, extractDir: string): JsonNode =
  withZigStr(asset_unpack_deck(pkgPath.cstring, extractDir.cstring)):
    if raw == nil: return newJNull()
    result = parseJson($raw)

proc netDiscoverRooms*(timeoutMs: int): seq[JsonNode] =
  withZigStr(net_discover_rooms(timeoutMs.cint)):
    if raw == nil: return @[]
    let arr = parseJson($raw)
    if arr.kind == JArray:
      for item in arr: result.add(item)

# ─────────────────────────────────────────────────────────────────────────────
# Phần 3: Lua C ABI bindings (LuaJIT)
# ─────────────────────────────────────────────────────────────────────────────
{.pragma: lua, importc, cdecl, dynlib: "lua51".}

type LuaState* = distinct pointer

const
  LUA_OK*           = 0
  LUA_YIELD*        = 1
  LUA_ERRRUN*       = 2
  LUA_MULTRET*      = -1
  LUA_REGISTRYINDEX* = -10000
  LUA_GLOBALSINDEX*  = -10002
  LUAI_MAXSTACK*    = 65500

  # Lua types
  LUA_TNIL*     = 0
  LUA_TBOOLEAN* = 1
  LUA_TNUMBER*  = 3
  LUA_TSTRING*  = 4
  LUA_TTABLE*   = 5
  LUA_TFUNCTION*= 6

type LuaCFunction* = proc(L: LuaState): cint {.cdecl.}

proc luaL_newstate*(): LuaState                                        {.lua.}
proc luaL_openlibs*(L: LuaState)                                       {.lua.}
proc lua_close*(L: LuaState)                                           {.lua.}
proc luaL_loadstring*(L: LuaState, s: cstring): cint                   {.lua.}
proc luaL_loadfile*(L: LuaState, path: cstring): cint                  {.lua.}
proc lua_pcall*(L: LuaState, nargs,nresults,errfunc: cint): cint       {.lua.}
proc lua_gettop*(L: LuaState): cint                                    {.lua.}
proc lua_settop*(L: LuaState, idx: cint)                               {.lua.}
proc lua_type*(L: LuaState, idx: cint): cint                           {.lua.}
proc lua_tostring*(L: LuaState, idx: cint): cstring
  {.lua, importc: "lua_tolstring".}
proc lua_tonumber*(L: LuaState, idx: cint): float64                    {.lua.}
proc lua_toboolean*(L: LuaState, idx: cint): cint                      {.lua.}
proc lua_pushstring*(L: LuaState, s: cstring)                          {.lua.}
proc lua_pushnumber*(L: LuaState, n: float64)                          {.lua.}
proc lua_pushboolean*(L: LuaState, b: cint)                            {.lua.}
proc lua_pushnil*(L: LuaState)                                         {.lua.}
proc lua_pushvalue*(L: LuaState, idx: cint)                            {.lua.}
proc lua_pushcclosure*(L: LuaState, fn: LuaCFunction, n: cint)         {.lua.}
proc lua_setglobal*(L: LuaState, name: cstring)                        {.lua.}
proc lua_getglobal*(L: LuaState, name: cstring)                        {.lua.}
proc lua_getfield*(L: LuaState, idx: cint, k: cstring)                 {.lua.}
proc lua_setfield*(L: LuaState, idx: cint, k: cstring)                 {.lua.}
proc lua_newtable*(L: LuaState)                                        {.lua.}
proc lua_rawset*(L: LuaState, idx: cint)                               {.lua.}
proc lua_rawget*(L: LuaState, idx: cint)                               {.lua.}
proc lua_next*(L: LuaState, idx: cint): cint                           {.lua.}
proc lua_createtable*(L: LuaState, narr, nrec: cint)                   {.lua.}
proc lua_objlen*(L: LuaState, idx: cint): csize_t                      {.lua.}
proc lua_isnil*(L: LuaState, idx: cint): cint                          {.lua.}
proc lua_isnumber*(L: LuaState, idx: cint): cint                       {.lua.}
proc lua_isstring*(L: LuaState, idx: cint): cint                       {.lua.}
proc lua_istable*(L: LuaState, idx: cint): cint                        {.lua.}

proc lua_pop*(L: LuaState, n: cint) {.inline.} = lua_settop(L, -n - 1)

# ─────────────────────────────────────────────────────────────────────────────
# Phần 4: Nim ↔ Lua contract — Score result types
# ─────────────────────────────────────────────────────────────────────────────
type
  ScoreResult* = object
    score*:        int
    coins*:        int
    streakBonus*:  int
    speedBonus*:   int

  SessionEndResult* = object
    finalScore*:   int
    coinsTotal*:   int
    rankLabel*:    string

  EventCardResult* = object
    updatedScores*: seq[int]
    message*:       string
    animationId*:   string

  QuestProgress* = object
    questId*:      string
    oldProgress*:  int
    newProgress*:  int
    completed*:    bool
