# =============================================================================
# mydecks.nim — Bài của tôi: tạo/sửa/xóa bộ câu hỏi
# =============================================================================
import std/[strutils, times, sequtils]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components
import ../ffi

type MyDecksViewState* = object
  mode*:          enum mdList, mdEditor, mdCardEditor
  editingDeckIdx*: int   # -1 = new
  editingCardIdx*: int
  scrollY*:       float
  titleInput*:    string
  descInput*:     string
  catInput*:      string
  confirmDelete*: bool

proc drawMyDecks*(ctx: DrawCtx, state: var AppState,
                  vs: var MyDecksViewState, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH

  # ── Deck list ─────────────────────────────────────────────────────────────
  if vs.mode == mdList:
    ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)
    ctx.drawText("📁  Bài của tôi", 40, 92, ctx.fonts.xl, ctx.theme.textPrimary)

    if drawButton(ctx, "+ Tạo bộ mới", W - 180, 90, 160, 36,
                  btnPrimary, true, event):
      state.editingDeck = Deck(
        id:        "deck_" & $epochTime().int64,
        ownerId:   state.currentUser.id,
        luaScript: "default_quiz",
        createdAt: epochTime().int64,
        updatedAt: epochTime().int64
      )
      vs.editingDeckIdx = -1
      vs.titleInput  = ""
      vs.descInput   = ""
      vs.catInput    = ""
      vs.mode = mdEditor

    if state.myDecks.len == 0:
      ctx.drawTextCentered("Chưa có bộ câu hỏi nào",
        W div 2, H div 2, W - 80, ctx.fonts.lg, ctx.theme.textMuted)
      return

    let listY = 145; let rowH = 100; let visH = H - listY
    ctx.pushClip(0, listY, W, visH)
    for i, deck in state.myDecks:
      let ry = listY + i * rowH - int(vs.scrollY)
      if ry + rowH < listY or ry > H: continue
      let hovered = ctx.isHovered(40, ry, W - 80, rowH - 10)
      ctx.fillRoundedRect(40, ry, W - 80, rowH - 10, 10,
        if hovered: ctx.theme.bgHover else: ctx.theme.bgPanel)
      ctx.fillRoundedRect(40, ry, 6, rowH - 10, 3,
        assignmentCardColor(i))

      ctx.drawText(deck.title, 60, ry + 12, ctx.fonts.bold, ctx.theme.textPrimary)
      ctx.drawText($deck.questions.len & " câu  •  " & deck.category,
        60, ry + 36, ctx.fonts.sm, ctx.theme.textSecondary)
      ctx.drawText("Chỉnh sửa: " & fromUnix(deck.updatedAt).format("dd/MM/yyyy"),
        60, ry + 56, ctx.fonts.xs, ctx.theme.textMuted)

      if drawButton(ctx, "✏ Sửa", W - 220, ry + 30, 80, 32,
                    btnSecondary, true, event):
        state.editingDeck  = deck
        vs.editingDeckIdx  = i
        vs.titleInput      = deck.title
        vs.descInput       = deck.description
        vs.catInput        = deck.category
        vs.mode = mdEditor

      if drawButton(ctx, "🗑 Xóa", W - 130, ry + 30, 80, 32,
                    btnDanger, true, event):
        vs.editingDeckIdx = i
        vs.confirmDelete  = true

    ctx.popClip()

    # Confirm delete dialog
    if vs.confirmDelete and vs.editingDeckIdx >= 0:
      let dlgW = 400; let dlgH = 160
      let dlgX = W div 2 - dlgW div 2; let dlgY = H div 2 - dlgH div 2
      ctx.fillRect(0, 0, W, H, withAlpha(Color(r:0,g:0,b:0,a:255), 150))
      ctx.fillRoundedRect(dlgX, dlgY, dlgW, dlgH, 14, ctx.theme.bgPanel)
      ctx.drawTextCentered("Xóa bộ câu hỏi?", dlgX + dlgW div 2,
        dlgY + 24, dlgW - 32, ctx.fonts.xl, ctx.theme.textPrimary)
      ctx.drawTextCentered("Hành động này không thể hoàn tác.",
        dlgX + dlgW div 2, dlgY + 60, dlgW - 32,
        ctx.fonts.sm, ctx.theme.textMuted)
      if drawButton(ctx, "Hủy", dlgX + 30, dlgY + 100, 160, 40,
                    btnSecondary, true, event):
        vs.confirmDelete = false
      if drawButton(ctx, "Xóa", dlgX + 210, dlgY + 100, 160, 40,
                    btnDanger, true, event):
        let did = state.myDecks[vs.editingDeckIdx].id
        discard db_delete_deck(state.dbHandle, did.cstring)
        state.myDecks.delete(vs.editingDeckIdx)
        vs.confirmDelete = false
    return

  # ── Deck Editor ───────────────────────────────────────────────────────────
  if vs.mode == mdEditor:
    ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)
    if drawButton(ctx, "← Danh sách", 20, 90, 140, 36, btnGhost, true, event):
      vs.mode = mdList; return

    let titleText = if vs.editingDeckIdx < 0: "Tạo bộ câu hỏi mới"
                    else: "Sửa: " & state.editingDeck.title
    ctx.drawText(titleText, 175, 95, ctx.fonts.xl, ctx.theme.textPrimary)

    # Form fields
    let formX = 60; let formW = W - 120; let fy0 = 148

    ctx.drawText("Tiêu đề:", formX, fy0, ctx.fonts.sm, ctx.theme.textSecondary)
    ctx.fillRoundedRect(formX, fy0 + 22, formW, 44, 8, ctx.theme.bgPanel)
    ctx.drawRect(formX, fy0 + 22, formW, 44, ctx.theme.border, 1)
    ctx.drawText(if vs.titleInput.len > 0: vs.titleInput
                 else: "Nhập tiêu đề...", formX + 14, fy0 + 34,
                 ctx.fonts.md,
                 if vs.titleInput.len > 0: ctx.theme.textPrimary
                 else: ctx.theme.textMuted)

    ctx.drawText("Chủ đề:", formX, fy0 + 80, ctx.fonts.sm, ctx.theme.textSecondary)
    ctx.fillRoundedRect(formX, fy0 + 100, formW div 2 - 10, 44, 8, ctx.theme.bgPanel)
    ctx.drawRect(formX, fy0 + 100, formW div 2 - 10, 44, ctx.theme.border, 1)
    ctx.drawText(if vs.catInput.len > 0: vs.catInput else: "Vd: Lịch sử, Toán...",
      formX + 14, fy0 + 112, ctx.fonts.md,
      if vs.catInput.len > 0: ctx.theme.textPrimary else: ctx.theme.textMuted)

    ctx.drawText("Script Lua:", formX + formW div 2, fy0 + 80,
      ctx.fonts.sm, ctx.theme.textSecondary)
    let scripts = ["default_quiz", "strict_exam", "event_card"]
    var sx2 = formX + formW div 2
    for sc in scripts:
      let active = state.editingDeck.luaScript == sc
      let sw = ctx.measureText(sc, ctx.fonts.sm).w + 20
      ctx.fillRoundedRect(sx2, fy0 + 100, sw, 32, 8,
        if active: ctx.theme.accent else: ctx.theme.bgPanel)
      ctx.drawText(sc, sx2 + 10, fy0 + 109, ctx.fonts.sm,
        if active: ctx.theme.textPrimary else: ctx.theme.textSecondary)
      if ctx.isClicked(sx2, fy0 + 100, sw, 32, event):
        state.editingDeck.luaScript = sc
      sx2 += sw + 8

    # Câu hỏi list
    let qListY = fy0 + 165
    ctx.drawText("Câu hỏi (" & $state.editingDeck.questions.len & "):",
      formX, qListY, ctx.fonts.lg, ctx.theme.textPrimary)
    if drawButton(ctx, "+ Thêm câu", W - 180, qListY - 4, 155, 34,
                  btnPrimary, true, event):
      state.editingDeck.questions.add(Question(
        id:        "q_" & $epochTime().int64,
        deckId:    state.editingDeck.id,
        qtype:     qtMCQ,
        points:    10,
        timeLimit: 30,
        orderIdx:  state.editingDeck.questions.len,
        options:   @["", "", "", ""]
      ))
      vs.editingCardIdx = state.editingDeck.questions.len - 1
      vs.mode = mdCardEditor

    let qLH = 48
    ctx.pushClip(formX, qListY + 32, formW, H - qListY - 80)
    for i, q in state.editingDeck.questions:
      let qy = qListY + 32 + i * qLH - int(vs.scrollY)
      if qy < qListY + 32 or qy > H: continue
      ctx.fillRoundedRect(formX, qy, formW - 110, qLH - 6, 8, ctx.theme.bgPanel)
      ctx.drawText($( i+1) & ". " & (if q.content.len > 60:
        q.content[0..59] & "…" else: q.content),
        formX + 12, qy + 14, ctx.fonts.sm, ctx.theme.textPrimary)
      if drawButton(ctx, "Sửa", formX + formW - 100, qy + 8, 55, 30,
                    btnSecondary, true, event):
        vs.editingCardIdx = i; vs.mode = mdCardEditor
      if drawButton(ctx, "✕", formX + formW - 36, qy + 8, 28, 30,
                    btnDanger, true, event):
        state.editingDeck.questions.delete(i); break
    ctx.popClip()

    # Save + Cancel
    if drawButton(ctx, "💾 Lưu bộ đề", W - 300, H - 56, 160, 44,
                  btnPrimary, true, event):
      state.editingDeck.title       = vs.titleInput
      state.editingDeck.category    = vs.catInput
      state.editingDeck.description = vs.descInput
      state.editingDeck.updatedAt   = epochTime().int64
      discard dbSaveDeck(state.dbHandle, %state.editingDeck)
      if vs.editingDeckIdx < 0:
        state.myDecks.add(state.editingDeck)
      else:
        state.myDecks[vs.editingDeckIdx] = state.editingDeck
      state.isDirty = false
      vs.mode = mdList
      addToast(state, "Đã lưu bộ đề!", toastSuccess)

    if drawButton(ctx, "Hủy", W - 128, H - 56, 100, 44,
                  btnGhost, true, event):
      state.isDirty = false; vs.mode = mdList

    # Text input handling (title)
    if event.kind == SDL_TEXTINPUT:
      vs.titleInput.add($cast[cstring](unsafeAddr event.padding[0]))
    elif event.kind == SDL_KEYDOWN:
      let sc = cast[uint32](event.padding[10])
      if sc == SDL_SCANCODE_BACKSPACE.uint32 and vs.titleInput.len > 0:
        vs.titleInput = vs.titleInput[0..^2]

proc deckToJson(d: Deck): JsonNode =
  var qs = newJArray()
  for q in d.questions:
    var opts = newJArray()
    for o in q.options: opts.add(%o)
    qs.add(%*{
      "id": q.id, "deck_id": q.deckId,
      "type": $q.qtype, "content": q.content,
      "image_path": q.imagePath, "options": opts,
      "correct_answer": q.correctAnswer,
      "explanation": q.explanation,
      "points": q.points, "time_limit": q.timeLimit,
      "order_idx": q.orderIdx
    })
  %*{
    "id": d.id, "owner_id": d.ownerId,
    "title": d.title, "description": d.description,
    "cover_image": d.coverImage, "category": d.category,
    "lua_script": d.luaScript,
    "created_at": d.createdAt, "updated_at": d.updatedAt,
    "questions": qs
  }
