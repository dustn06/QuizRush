# =============================================================================
# exam.nim — Màn hình Kiểm tra: danh sách bài kiểm tra nghiêm túc
# =============================================================================
import std/[strutils, times, sequtils]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components
import ../ffi

type ExamViewState* = object
  scrollY*: float

proc drawExam*(ctx: DrawCtx, state: var AppState,
               vs: var ExamViewState, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH

  ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)
  ctx.drawText("📝  Kiểm tra", 40, 92, ctx.fonts.xl, ctx.theme.textPrimary)
  ctx.drawText("Chế độ làm bài nghiêm túc — không gợi ý, chấm điểm tự động",
    40, 122, ctx.fonts.sm, ctx.theme.textSecondary)

  # Filter: chỉ hiện exam mode assignments
  let exams = state.assignments.filterIt(it.mode == amExam)

  if exams.len == 0:
    ctx.drawTextCentered("Chưa có bài kiểm tra nào được giao",
      W div 2, H div 2, W - 80, ctx.fonts.lg, ctx.theme.textMuted)
    ctx.drawTextCentered("Bài kiểm tra sẽ xuất hiện khi người tổ chức giao cho bạn",
      W div 2, H div 2 + 36, 480, ctx.fonts.sm, ctx.theme.textMuted)
    return

  let listY = 155; let rowH = 110; let visH = H - listY
  ctx.pushClip(0, listY, W, visH)

  for i, exam in exams:
    let ry = listY + i * rowH - int(vs.scrollY)
    if ry + rowH < listY or ry > H: continue

    let now       = epochTime().int64
    let isOpen    = exam.status == asActive and
                    (exam.startTime == 0 or exam.startTime <= now) and
                    (exam.endTime   == 0 or exam.endTime   >  now)
    let isUpcoming = exam.startTime > now
    let isExpired  = exam.endTime > 0 and exam.endTime <= now

    let statusCol = if isOpen:     ctx.theme.success
                    elif isUpcoming: ctx.theme.warning
                    else:           ctx.theme.textMuted

    ctx.drawShadow(40, ry, W - 80, rowH - 10, 3)
    ctx.fillRoundedRect(40, ry, W - 80, rowH - 10, 10, ctx.theme.bgPanel)
    ctx.fillRoundedRect(40, ry, 6, rowH - 10, 3, statusCol)

    # Status badge
    let statusStr = if isOpen:     "🟢 Đang mở"
                    elif isUpcoming:"🟡 Sắp mở"
                    elif isExpired: "🔴 Đã đóng"
                    else:           "⚫ Nháp"
    ctx.fillRoundedRect(W - 170, ry + 10, 120, 24, 12,
      withAlpha(statusCol, 40))
    ctx.drawText(statusStr, W - 158, ry + 14, ctx.fonts.sm, statusCol)

    # Title
    ctx.drawText(exam.title, 60, ry + 12, ctx.fonts.bold, ctx.theme.textPrimary)

    # Meta: câu hỏi, thời gian
    let timeStr = if exam.endTime > 0 and isOpen:
        let rem = exam.endTime - now
        "Còn " & (if rem > 3600: $(rem div 3600) & "h " else: "") &
                 $(( rem mod 3600) div 60) & "p"
      elif isUpcoming:
        let opens = exam.startTime - now
        "Mở sau " & (if opens > 3600: $(opens div 3600) & "h " else: "") &
                    $(( opens mod 3600) div 60) & "p"
      elif isExpired: "Đã đóng lúc " & fromUnix(exam.endTime).format("HH:mm dd/MM")
      else: ""

    ctx.drawText($exam.questionCount & " câu  •  " &
      (if exam.endTime > 0: "Hạn " & fromUnix(exam.endTime).format("dd/MM HH:mm")
       else: "Không giới hạn"),
      60, ry + 36, ctx.fonts.sm, ctx.theme.textSecondary)

    if timeStr.len > 0:
      let tcol = if isOpen and exam.endTime - now < 3600: ctx.theme.danger
                 elif isUpcoming: ctx.theme.warning
                 else: ctx.theme.textMuted
      ctx.drawText("⏱ " & timeStr, 60, ry + 58, ctx.fonts.sm, tcol)

    # Countdown bar (nếu có thời hạn)
    if exam.endTime > 0 and exam.startTime > 0:
      let total    = float(exam.endTime - exam.startTime)
      let elapsed  = float(now - exam.startTime)
      let progress = if isOpen: clamp(elapsed / total, 0.0, 1.0) else: 0.0
      ctx.drawProgressBar(60, ry + rowH - 24, W - 320, 6,
        progress, ctx.theme.border,
        if progress > 0.75: ctx.theme.danger elif progress > 0.5: ctx.theme.warning
        else: ctx.theme.success, 3)

    # Action button
    if isOpen:
      if drawButton(ctx, "▶ Vào làm bài", W - 230, ry + 30, 160, 44,
                    btnPrimary, true, event):
        let dn = dbGetDeck(state.dbHandle, exam.deckId)
        if dn.kind != JNull:
          let deck = deckFromJson(dn)
          state.quiz = ActiveQuiz(
            deck:          deck,
            assignment:    exam,
            currentIdx:    0,
            phase:         qpWaiting,
            timeRemaining: (if deck.questions.len > 0: deck.questions[0].timeLimit.float
                            else: 30.0),
            totalTime:     1200.0,  # 20 phút mặc định
            startedAt:     now
          )
          state.hasActiveQuiz = true
          navigate(state, scrQuiz)
    elif isUpcoming:
      discard drawButton(ctx, "⏳ Chưa mở", W - 230, ry + 30, 160, 44,
                         btnGhost, false, event)
    else:
      discard drawButton(ctx, "Đã kết thúc", W - 230, ry + 30, 160, 44,
                         btnGhost, false, event)

  ctx.popClip()

  # Scroll
  let totalH = exams.len * rowH
  let visH2  = H - listY
  if totalH > visH2 and event.kind == SDL_MOUSEWHEEL:
    let dy = cast[ptr int32](unsafeAddr event.padding[16])[]
    vs.scrollY = clamp(vs.scrollY - dy.float * 30, 0, float(totalH - visH2))
