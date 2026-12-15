# =============================================================================
# deck_logic.nim — Nghiệp vụ bộ đề: load, lưu, trộn, lọc, kiểm tra
# =============================================================================
import std/[json, sequtils, algorithm, random, strutils, tables, os]
import types
import zig_bridge

randomize()

# ── JSON ↔ Nim types ──────────────────────────────────────────────────────────

proc cardFromJson*(node: JsonNode): Card =
  result.id         = node{"id"}.getStr
  result.question   = node{"question"}.getStr
  result.answer     = node{"answer"}.getStr
  result.category   = node{"category"}.getStr
  let diff          = node{"difficulty"}.getInt(3)
  result.difficulty = clamp(diff, 1, 5).Difficulty
  result.imagePath  = node{"image_path"}.getStr
  result.qrData     = node{"qr_data"}.getStr
  if node.hasKey("hints"):
    for h in node["hints"]: result.hints.add(h.getStr)

proc cardToJson*(c: Card): JsonNode =
  result = %*{
    "id":         c.id,
    "question":   c.question,
    "answer":     c.answer,
    "category":   c.category,
    "difficulty": c.difficulty.int,
    "image_path": c.imagePath,
    "qr_data":    c.qrData,
    "hints":      c.hints
  }

proc deckFromJson*(node: JsonNode): Deck =
  result.id          = node{"id"}.getStr
  result.name        = node{"name"}.getStr
  result.description = node{"description"}.getStr
  result.author      = node{"author"}.getStr
  if node.hasKey("cards"):
    for c in node["cards"]: result.cards.add(cardFromJson(c))

proc deckToJson*(d: Deck): JsonNode =
  var cardsArr = newJArray()
  for c in d.cards: cardsArr.add(cardToJson(c))
  result = %*{
    "id":          d.id,
    "name":        d.name,
    "description": d.description,
    "author":      d.author,
    "cards":       cardsArr
  }

# ── Load / Save ───────────────────────────────────────────────────────────────

proc loadDeckFromFile*(path: string): Deck =
  let raw = readFileZ(path)
  if raw.len == 0: raise newException(IOError, "Cannot read: " & path)
  let node = parseJson(raw)
  result = deckFromJson(node)

proc saveDeckToFile*(deck: Deck, path: string): bool =
  let json_str = $deckToJson(deck)
  writeFileZ(path, json_str)

proc loadAllDecks*(dir: string): seq[Deck] =
  for f in walkFiles(dir / "*.json"):
    try:
      result.add(loadDeckFromFile(f))
    except: discard  # skip invalid files

# ── Filtering ─────────────────────────────────────────────────────────────────

proc filterByCategory*(deck: Deck, cat: string): seq[Card] =
  deck.cards.filterIt(it.category.toLower == cat.toLower)

proc filterByDifficulty*(deck: Deck, minD, maxD: Difficulty): seq[Card] =
  deck.cards.filterIt(it.difficulty >= minD and it.difficulty <= maxD)

proc filterAvailable*(cards: seq[Card]): seq[Card] =
  cards.filterIt(not it.drawn)

# ── Shuffle ───────────────────────────────────────────────────────────────────

proc shuffleDeck*(deck: var Deck) =
  shuffle(deck.cards)

proc shuffleFiltered*(cards: var seq[Card]) =
  shuffle(cards)

# ── Draw (không lặp) ──────────────────────────────────────────────────────────

proc drawRandom*(session: var SessionState): int =
  ## Rút ngẫu nhiên 1 thẻ chưa rút. Trả index trong deck, -1 nếu hết.
  var available: seq[int]
  for i, c in session.deck.cards:
    if not c.drawn: available.add(i)
  if available.len == 0: return -1
  let idx = available[rand(available.len - 1)]
  session.deck.cards[idx].drawn = true
  session.drawnCards.add(session.deck.cards[idx].id)
  session.currentCard = idx
  session.showAnswer  = false
  idx

proc drawByCategory*(session: var SessionState, cat: string): int =
  var available: seq[int]
  for i, c in session.deck.cards:
    if not c.drawn and c.category.toLower == cat.toLower:
      available.add(i)
  if available.len == 0: return -1
  let idx = available[rand(available.len - 1)]
  session.deck.cards[idx].drawn = true
  session.drawnCards.add(session.deck.cards[idx].id)
  session.currentCard = idx
  session.showAnswer  = false
  idx

proc resetDrawn*(session: var SessionState) =
  for c in session.deck.cards.mitems: c.drawn = false
  session.drawnCards = @[]
  session.currentCard = -1

# ── Scoring ───────────────────────────────────────────────────────────────────

proc addScore*(state: var AppState, teamIdx: int, delta: int) =
  if teamIdx >= 0 and teamIdx < state.session.teams.len:
    state.session.teams[teamIdx].score += delta

proc undoLastDraw*(session: var SessionState) =
  if session.drawnCards.len == 0: return
  let lastId = session.drawnCards.pop()
  for c in session.deck.cards.mitems:
    if c.id == lastId:
      c.drawn = false
      break
  session.currentCard = -1
  session.showAnswer  = false

# ── Validation (Nim side, bổ sung kiểm tra logic) ────────────────────────────

type ValidationError* = object
  cardIdx*: int
  field*:   string
  message*: string

proc validateDeck*(deck: Deck): seq[ValidationError] =
  var seen = initTable[string, int]()
  for i, c in deck.cards:
    if c.id.len == 0:
      result.add(ValidationError(cardIdx: i, field: "id", message: "Empty ID"))
    if c.question.len == 0:
      result.add(ValidationError(cardIdx: i, field: "question", message: "Empty question"))
    if c.answer.len == 0 and c.hints.len == 0:
      result.add(ValidationError(cardIdx: i, field: "answer", message: "No answer or hints"))
    if c.id.len > 0:
      if seen.hasKey(c.id):
        result.add(ValidationError(cardIdx: i, field: "id",
          message: "Duplicate ID (also at card " & $seen[c.id] & ")"))
      else:
        seen[c.id] = i

# ── Statistics ────────────────────────────────────────────────────────────────

type DeckStats* = object
  total*:          int
  byDifficulty*:   array[1..5, int]
  byCategory*:     Table[string, int]
  avgDifficulty*:  float
  drawnCount*:     int

proc deckStats*(deck: Deck): DeckStats =
  result.total = deck.cards.len
  var sumDiff = 0
  for c in deck.cards:
    result.byDifficulty[c.difficulty] += 1
    if not result.byCategory.hasKey(c.category):
      result.byCategory[c.category] = 0
    result.byCategory[c.category] += 1
    sumDiff += c.difficulty.int
    if c.drawn: result.drawnCount += 1
  if result.total > 0:
    result.avgDifficulty = sumDiff.float / result.total.float
