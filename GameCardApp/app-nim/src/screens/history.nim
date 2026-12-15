# =============================================================================
# history.nim — Màn hình Bài đã làm: lịch sử sessions + xem chi tiết
# =============================================================================
import std/[strutils, times, sequtils, math]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components

type HistoryViewState* = object
  selectedIdx*: int    # -1 = danh sách, >= 0 = xem chi tiết session idx
  scrollY*:     float

proc formatDate*(ts: int64): string =
  let dt = fromUnix(ts)
  dt.format("dd/MM/yyyy HH:mm")

proc drawAccuracyBadge*(ctx: DrawCtx, accuracy: float, x, y: int) =
  let pct = int(accuracy * 100)
  let col = if pct >= 80: ctx.theme.success
            elif pct >= 60: ctx.theme.warning
            else: ctx.theme.danger
  ctx.fillRoundedRect(x, y, 56, 24, 12, withAlpha(col, 40))
  ctx.drawText($pct & "%", x + 8, y + 5, ctx.fonts.sm, col)

proc drawHistory*(ctx: DrawCtx, state: var AppState,
                  hs: var HistoryViewState, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH

  # ── Detail view ───────────────────────────────────────────────────────────
  if hs.selectedIdx >= 0 and hs.selectedIdx < state.sessions.len:
    let sess = state.sessions[hs.selectedIdx]

    ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)

    # Back button
    if drawButton(ctx, "← Quay lại", 20, 90, 120, 36, btnGhost, true, event):
      hs.selectedIdx = -1
      return

    ctx.drawText("Chi tiết bài làm", 160, 95, ctx.fonts.xl, ctx.theme.textPrimary)
    ctx.drawText(formatDate(sess.startedAt), W - 200, 97,
      ctx.fonts.sm, ctx.theme.textMuted)

    # Header stats
    let hY = 145
    let statDefs = [
      ("🏆", "Điểm",    $sess.score & "/" & $sess.maxScore),
      ("✅", "Chính xác", $int(sess.accuracy * 100) & "%"),
      ("🪙", "Xu nhận", "+" & $sess.coinsEarned),
      ("⏱",  "Thời gian", block:
        let secs = int(sess.endedAt - sess.startedAt)
        (if secs >= 60: $( secs div 60) & "p " else: "") & $(secs mod 60) & "s"),
    ]
    let sw = (W - 80) div 4
    for i, s in statDefs:
      let sx = 40 + i * sw
      ctx.fillRoundedRect(sx, hY, sw - 10, 80, 10, ctx.theme.bgPanel)
      ctx.drawTextCentered(s[0] & " " & s[1], sx + (sw-10) div 2, hY + 10,
        sw - 20, ctx.fonts.sm, ctx.theme.textSecondary)
      ctx.drawTextCentered(s[2], sx + (sw-10) div 2, hY + 36,
        sw - 20, ctx.fonts.xl, ctx.theme.textPrimary)

    # Per-question answers
    ctx.drawText("Từng câu hỏi:", 40, hY + 100, ctx.fonts.lg, ctx.theme.textPrimary)
    ctx.fillRect(40, hY + 128, W - 80, 1, ctx.theme.border)

    let listY = hY + 138
    let rowH   = 54
    ctx.pushClip(40, listY, W - 80, H - listY - 10)

    for i, ans in sess.answers:
      let ry = listY + i * rowH - int(hs.scrollY)
      if ry + rowH < listY or ry > H: continue

      ctx.fillRoundedRect(40, ry, W - 80, rowH - 4, 8, ctx.theme.bgPanel)

      # Đúng / sai indicator
      let icon = if ans.correct: "✓" else: "✗"
      let icol = if ans.correct: ctx.theme.success else: ctx.theme.danger
      ctx.fillRoundedRect(44, ry + 12, 30, 30, 15, withAlpha(icol, 40))
      ctx.drawTextCentered(icon, 59, ry + 20, 30, ctx.fonts.bold, icol)

      # Question id + chosen
      ctx.drawText("Câu " & $(i+1) & ": ID=" & ans.questionId,
        84, ry + 8, ctx.fonts.sm, ctx.theme.textSecondary)
      let chosenText = if ans.chosen.len > 0:
        "Đã chọn: " & ans.chosen
      else: "Bỏ qua (hết giờ)"
      ctx.drawText(chosenText, 84, ry + 26, ctx.fonts.sm,
        if ans.correct: ctx.theme.success else: ctx.theme.danger)

      # Time
      let tStr = $( ans.timeTakenMs div 1000) & "." &
                 $(( ans.timeTakenMs mod 1000) div 100) & "s"
      ctx.drawText(tStr, W - 90, ry + 18, ctx.fonts.sm, ctx.theme.textMuted)

    ctx.popClip()

    # Scroll
    let totalH = sess.answers.len * rowH
    let visH   = H - listY - 10
    if totalH > visH:
      if event.kind == SDL_MOUSEWHEEL:
        let dy = cast[ptr int32](unsafeAddr event.padding[16])[]
        hs.scrollY = clamp(hs.scrollY - dy.float * 30, 0,
          float(totalH - visH))
    return

  # ── List view ─────────────────────────────────────────────────────────────
  ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)
  ctx.drawText("📋  Bài đã làm", 40, 92, ctx.fonts.xl, ctx.theme.textPrimary)

  if state.sessions.len == 0:
    ctx.drawTextCentered("Chưa có bài làm nào",
      W div 2, H div 2, W - 80, ctx.fonts.lg, ctx.theme.textMuted)
    ctx.drawTextCentered("Tham gia một hoạt động từ Trang chủ để bắt đầu",
      W div 2, H div 2 + 36, 400, ctx.fonts.sm, ctx.theme.textMuted)
    return

  let listY  = 140
  let rowH   = 90
  let visH   = H - listY
  ctx.pushClip(0, listY, W, visH)

  for i, sess in state.sessions:
    let ry = listY + i * rowH - int(hs.scrollY)
    if ry + rowH < listY or ry > H: continue

    let hovered = ctx.isHovered(0, ry, W, rowH - 8)
    ctx.drawShadow(40, ry, W - 80, rowH - 8, if hovered: 6 else: 2)
    ctx.fillRoundedRect(40, ry, W - 80, rowH - 8, 10,
      if hovered: ctx.theme.bgHover else: ctx.theme.bgPanel)

    # Accuracy color strip
    let col = if sess.accuracy >= 0.8: ctx.theme.success
              elif sess.accuracy >= 0.6: ctx.theme.warning
              else: ctx.theme.danger
    ctx.fillRoundedRect(40, ry, 6, rowH - 8, 3, col)

    # Deck title / id
    ctx.drawText("Bộ: " & sess.deckId, 60, ry + 10,
      ctx.fonts.bold, ctx.theme.textPrimary)
    ctx.drawText(formatDate(sess.startedAt), 60, ry + 32,
      ctx.fonts.sm, ctx.theme.textMuted)

    # Stats inline
    drawAccuracyBadge(ctx, sess.accuracy, W - 320, ry + 12)
    ctx.drawText($sess.score & " điểm", W - 250, ry + 14,
      ctx.fonts.bold, ctx.theme.textPrimary)
    ctx.drawText("+" & $sess.coinsEarned & " 🪙", W - 160, ry + 14,
      ctx.fonts.sm, Color(r:255,g:200,b:30,a:255))

    # Buttons
    if drawButton(ctx, "Chi tiết", W - 170, ry + 42, 90, 30,
                  btnSecondary, true, event):
      hs.selectedIdx = i

    if drawButton(ctx, "Làm lại", W - 68, ry + 42, 70, 30,
                  btnGhost, true, event):
      discard # TODO: load deck và navigate scrQuiz

  ctx.popClip()

  # Scroll
  let totalH = state.sessions.len * rowH
  if totalH > visH:
    if event.kind == SDL_MOUSEWHEEL:
      let dy = cast[ptr int32](unsafeAddr event.padding[16])[]
      hs.scrollY = clamp(hs.scrollY - dy.float * 30,
        0, float(totalH - visH))

  # Scrollbar
  if totalH > visH:
    let sbH = int(visH.float / totalH.float * visH.float)
    let sbY = listY + int(hs.scrollY / float(totalH - visH) * float(visH - sbH))
    ctx.fillRoundedRect(W - 8, sbY, 4, sbH, 2, ctx.theme.border)
