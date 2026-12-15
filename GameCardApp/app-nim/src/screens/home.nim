# =============================================================================
# home.nim — Trang chủ: Join Code + Hoạt động được giao + Quests
# =============================================================================
import std/[strutils, times, sequtils]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components

type HomeViewState* = object
  codeInput*:    string
  codeFocused*:  bool
  codeError*:    string
  scrollX*:      float   # scroll thẻ ngang
  showAllCards*: bool

proc drawHome*(ctx: DrawCtx, state: var AppState,
               hs: var HomeViewState, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH

  # ── Background gradient ───────────────────────────────────────────────────
  # Vẽ từng dải ngang để tạo gradient nhẹ từ trên xuống
  for i in 0..30:
    let alpha = uint8(15 - i div 2)
    ctx.fillRect(0, i * (H div 30), W, H div 30 + 2,
      withAlpha(ctx.theme.accent, alpha))

  # ── Hero: Join Code area ──────────────────────────────────────────────────
  let heroY = 100
  let heroH = 200

  # Tiêu đề
  ctx.drawTextCentered("Tham gia hoạt động",
    W div 2, heroY, W - 40, ctx.fonts.xl, ctx.theme.textPrimary)
  ctx.drawTextCentered("Nhập mã do người tổ chức cung cấp để bắt đầu ngay",
    W div 2, heroY + 40, 600, ctx.fonts.md, ctx.theme.textSecondary)

  # Input + nút
  let inputW = 460; let inputH = 60
  let inputX = W div 2 - inputW div 2
  let inputY = heroY + 70

  let submitted = drawJoinCodeInput(ctx, hs.codeInput, hs.codeError,
    inputX, inputY, inputW, inputH, event, hs.codeFocused)

  let btnW = 130; let btnH = 60
  let btnX = inputX + inputW + 12
  let joined = drawButton(ctx, "Tham gia →", btnX, inputY, btnW, btnH,
    btnPrimary, hs.codeInput.len >= 4, event)

  if submitted or joined:
    if hs.codeInput.len < 4:
      hs.codeError = "Mã phải có ít nhất 4 ký tự"
    else:
      hs.codeError = ""
      if not lookupAssignmentByCode(state, hs.codeInput.toUpperAscii):
        hs.codeError = "Không tìm thấy mã \"" & hs.codeInput.toUpperAscii & "\""
      else:
        navigate(state, scrQuiz)

  # ── Phân cách ─────────────────────────────────────────────────────────────
  let sep1Y = heroY + heroH + 10
  ctx.fillRect(40, sep1Y, W - 80, 1, ctx.theme.border)

  # ── Quests strip (ngang, nhỏ) ─────────────────────────────────────────────
  let questsY = sep1Y + 20
  ctx.drawText("🎯  Nhiệm vụ hôm nay", 40, questsY, ctx.fonts.lg, ctx.theme.textPrimary)

  let questW = 280; let questH = 80; let questGap = 16
  var qx = 40
  for q in state.quests:
    if qx + questW > W - 40: break
    drawQuestCard(ctx, q, qx, questsY + 36, questW, questH)
    qx += questW + questGap

  # Nút xem tất cả nhiệm vụ
  discard drawButton(ctx, "+ Xem tất cả nhiệm vụ",
    W - 200, questsY + 2, 190, 32, btnGhost, true, event)

  # ── Phân cách ─────────────────────────────────────────────────────────────
  let sep2Y = questsY + 36 + questH + 20
  ctx.fillRect(40, sep2Y, W - 80, 1, ctx.theme.border)

  # ── Hoạt động được giao ───────────────────────────────────────────────────
  let cardsY = sep2Y + 20
  ctx.drawText("📚  Hoạt động được giao", 40, cardsY, ctx.fonts.lg, ctx.theme.textPrimary)

  # Nút xem tất cả
  if drawButton(ctx, "Nhìn thấy tất cả >",
      W - 200, cardsY + 2, 190, 32, btnGhost, true, event):
    hs.showAllCards = not hs.showAllCards

  # Thẻ nằm ngang (scroll)
  let cardW = 220; let cardH = 180; let cardGap = 16
  let cardsAreaY = cardsY + 44

  # Scroll buttons
  if hs.scrollX > 0:
    if drawButton(ctx, "‹", 10, cardsAreaY + cardH div 2 - 20, 30, 40, btnSecondary, true, event):
      hs.scrollX = max(0, hs.scrollX - (cardW + cardGap).float)

  let visibleCards = if hs.showAllCards: state.assignments.len
                     else: min(state.assignments.len, 8)
  let totalW = visibleCards * (cardW + cardGap)

  if hs.scrollX + float(W - 100) < float(totalW):
    if drawButton(ctx, "›", W - 42, cardsAreaY + cardH div 2 - 20, 30, 40, btnSecondary, true, event):
      hs.scrollX += (cardW + cardGap).float

  # Clip region cho thẻ
  ctx.pushClip(40, cardsAreaY, W - 80, cardH + 10)
  for i, a in state.assignments[0..<visibleCards]:
    let cx = 40 + i * (cardW + cardGap) - int(hs.scrollX)
    if cx + cardW < 30 or cx > W - 30: continue
    let clicked = drawAssignmentCard(ctx, a, i, cx, cardsAreaY, cardW, cardH, event)
    if clicked and a.status == asActive:
      # Nạp deck và chuyển sang quiz
      let dn = ffi.dbGetDeck(state.dbHandle, a.deckId)
      if dn.kind != JNull:
        let deck = store.deckFromJson(dn)
        state.quiz = ActiveQuiz(
          deck: deck, assignment: a,
          currentIdx: 0, phase: qpWaiting,
          timeRemaining: (if deck.questions.len > 0:
            deck.questions[0].timeLimit.float else: 30.0),
          totalTime: 1200.0,
          startedAt: epochTime().int64
        )
        state.hasActiveQuiz = true
        navigate(state, scrQuiz)
  ctx.popClip()

  # Empty state
  if state.assignments.len == 0:
    ctx.drawTextCentered("Chưa có hoạt động được giao",
      W div 2, cardsAreaY + cardH div 2 - 10, W - 100,
      ctx.fonts.md, ctx.theme.textMuted)
    ctx.drawTextCentered("Nhập mã để tham gia ngay hoặc tạo bài ở mục \"Bài của tôi\"",
      W div 2, cardsAreaY + cardH div 2 + 20, 500,
      ctx.fonts.sm, ctx.theme.textMuted)
