# =============================================================================
# quiz.nim — Màn hình làm bài (Quiz / Exam / Event mode)
# State machine: qpWaiting → qpQuestion → qpReveal → qpTransition → qpFinished
# =============================================================================
import std/[strutils, times, math, random]
import ../types
import ../state/store
import ../state/lua_bridge
import ../widgets/renderer
import ../widgets/components
import ../ffi

randomize()

const
  TRANSITION_DURATION = 0.4   # giây
  REVEAL_DURATION     = 1.5   # giây hiện đáp án trước khi chuyển

type QuizViewState* = object
  popupAnimT*:   float    # 0..1 score popup
  popupScore*:   int
  popupCorrect*: bool
  popupBonus*:   string
  transitionT*:  float
  revealTimer*:  float
  scoreResult*:  ScoreResult
  endResult*:    SessionEndResult
  answerTime*:   int64    # ms khi click đáp án

# ── Option colors (A/B/C/D) ───────────────────────────────────────────────────
const OPTION_COLORS: array[4, Color] = [
  Color(r:230, g:50,  b:80,  a:255),   # A - đỏ
  Color(r:50,  g:130, b:255, a:255),   # B - xanh dương
  Color(r:255, g:170, b:30,  a:255),   # C - vàng
  Color(r:50,  g:200, b:100, a:255),   # D - xanh lá
]

proc optionLabel(i: int): string =
  case i
  of 0: "A"; of 1: "B"; of 2: "C"; else: "D"

proc drawTimerArc*(ctx: DrawCtx, cx, cy, r: int, progress: float,
                   timeColor: Color) =
  ## Vẽ arc timer (approximate bằng nhiều đoạn thẳng)
  let steps = 60
  for i in 0..<int(steps.float * progress):
    let a1 = -PI / 2.0 + float(i) * 2.0 * PI / steps.float
    let a2 = -PI / 2.0 + float(i+1) * 2.0 * PI / steps.float
    let x1 = cx + int(cos(a1) * r.float)
    let y1 = cy + int(sin(a1) * r.float)
    let x2 = cx + int(cos(a2) * r.float)
    let y2 = cy + int(sin(a2) * r.float)
    ctx.drawLine(x1, y1, x2, y2, timeColor)
    # Dày hơn: vẽ thêm vài pixel offset
    ctx.drawLine(x1+1, y1, x2+1, y2, withAlpha(timeColor, 180))
    ctx.drawLine(x1, y1+1, x2, y2+1, withAlpha(timeColor, 180))

proc drawQuiz*(ctx: DrawCtx, state: var AppState, qs: var QuizViewState,
               lua: LuaEngine, dt: float, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH
  let quiz = addr state.quiz

  # ── Waiting phase ─────────────────────────────────────────────────────────
  if quiz.phase == qpWaiting:
    ctx.fillRect(0, 0, W, H, ctx.theme.bg)
    ctx.drawTextCentered("🎯 " & quiz.assignment.title,
      W div 2, H div 2 - 80, W - 60, ctx.fonts.bxl, ctx.theme.textPrimary)
    ctx.drawTextCentered($quiz.deck.questions.len & " câu hỏi  •  " &
      quiz.assignment.description,
      W div 2, H div 2 - 20, W - 60, ctx.fonts.md, ctx.theme.textSecondary)
    ctx.drawTextCentered("Chế độ: " & (case quiz.assignment.mode
      of amQuiz: "Quiz thông thường"
      of amExam: "Kiểm tra nghiêm túc"
      of amEvent: "Thẻ sự kiện"),
      W div 2, H div 2 + 20, W - 60, ctx.fonts.md, ctx.theme.accent)

    if drawButton(ctx, "▶  Bắt đầu ngay", W div 2 - 110, H div 2 + 70,
                  220, 55, btnPrimary, true, event):
      quiz.phase = qpQuestion
      quiz.startedAt = epochTime().int64
    if drawButton(ctx, "← Quay lại", 20, 20, 110, 36, btnGhost, true, event):
      navigate(state, scrHome)
    return

  # ── Finished phase ────────────────────────────────────────────────────────
  if quiz.phase == qpFinished:
    ctx.fillRect(0, 0, W, H, ctx.theme.bg)
    let er = qs.endResult

    # Confetti effect (đơn giản: colorful dots)
    let t = SDL_GetTicks().float / 1000.0
    for i in 0..40:
      let cx = int((sin(t * 1.3 + i.float * 0.7) * 0.4 + 0.5) * W.float)
      let cy = int(((t * 0.15 + i.float * 0.07).mod(1.0)) * H.float)
      let col = OPTION_COLORS[i mod 4]
      ctx.fillRoundedRect(cx, cy, 8, 8, 2, withAlpha(col, 180))

    ctx.drawTextCentered(er.rankLabel, W div 2, 80, W - 40,
      ctx.fonts.bxl, ctx.theme.accent)

    # Score ring
    let accuracy = if quiz.answers.len > 0:
      quiz.answers.filterIt(it.correct).len.float / quiz.answers.len.float
    else: 0.0

    let ringCX = W div 2; let ringCY = 220; let ringR = 80
    ctx.fillRoundedRect(ringCX - ringR - 10, ringCY - ringR - 10,
      (ringR + 10) * 2, (ringR + 10) * 2, ringR + 10, ctx.theme.bgPanel)
    drawTimerArc(ctx, ringCX, ringCY, ringR, accuracy, ctx.theme.success)
    ctx.drawTextCentered($int(accuracy * 100) & "%",
      ringCX, ringCY - 20, 160, ctx.fonts.bxl, ctx.theme.textPrimary)
    ctx.drawTextCentered("chính xác", ringCX, ringCY + 22, 160,
      ctx.fonts.sm, ctx.theme.textMuted)

    # Stats cards
    let statY = 340; let statW = 160; let statGap = 20
    let totalStats = 3
    let startX = W div 2 - (totalStats * (statW + statGap) - statGap) div 2

    let stats = [
      ("🏆 Điểm", $er.finalScore),
      ("🪙 Xu nhận", "+" & $er.coinsTotal),
      ("✅ Đúng", $quiz.answers.filterIt(it.correct).len &
                  "/" & $quiz.answers.len),
    ]
    for i, s in stats:
      let sx = startX + i * (statW + statGap)
      ctx.fillRoundedRect(sx, statY, statW, 90, 12, ctx.theme.bgPanel)
      ctx.drawTextCentered(s[0], sx + statW div 2, statY + 12,
        statW - 8, ctx.fonts.sm, ctx.theme.textSecondary)
      ctx.drawTextCentered(s[1], sx + statW div 2, statY + 38,
        statW - 8, ctx.fonts.xl, ctx.theme.textPrimary)

    # Action buttons
    if drawButton(ctx, "🔄 Làm lại", W div 2 - 240, 460, 220, 50,
                  btnSecondary, true, event):
      quiz.currentIdx = 0
      quiz.phase = qpWaiting
      quiz.score = 0; quiz.coins = 0; quiz.streak = 0
      quiz.answers = @[]
      for q in quiz.deck.questions.mitems: discard # reset nếu cần

    if drawButton(ctx, "🏠 Trang chủ", W div 2 + 20, 460, 220, 50,
                  btnPrimary, true, event):
      navigate(state, scrHome)

    if drawButton(ctx, "📊 Xem chi tiết", W div 2 - 110, 525, 220, 44,
                  btnGhost, true, event):
      navigate(state, scrHistory)
    return

  # ── Question phase ────────────────────────────────────────────────────────
  if quiz.currentIdx >= quiz.deck.questions.len:
    # Kết thúc bài
    let er = lua.callSessionEnd("player",
      quiz.answers.filterIt(it.correct).len,
      quiz.answers.len, quiz.score)
    qs.endResult = er
    state.currentUser.coins += er.coinsTotal
    # Lưu session
    let sess = Session(
      id:           "sess_" & $epochTime().int64,
      userId:       state.currentUser.id,
      assignmentId: quiz.assignment.id,
      deckId:       quiz.deck.id,
      startedAt:    quiz.startedAt,
      endedAt:      epochTime().int64,
      score:        er.finalScore,
      maxScore:     quiz.deck.questions.mapIt(it.points).foldl(a + b, 0),
      accuracy:     if quiz.answers.len > 0:
                      quiz.answers.filterIt(it.correct).len.float /
                      quiz.answers.len.float
                    else: 0.0,
      coinsEarned:  er.coinsTotal,
      answers:      quiz.answers,
      status:       ssCompleted
    )
    saveSession(state, sess)
    state.sessions.insert(sess, 0)
    saveCurrentUser(state)
    quiz.phase = qpFinished
    addToast(state, "+" & $er.coinsTotal & " xu đã được cộng! " & er.rankLabel, toastSuccess)
    return

  let q = quiz.deck.questions[quiz.currentIdx]

  # ── Top bar: progress + timer ─────────────────────────────────────────────
  ctx.fillRect(0, 0, W, 70, ctx.theme.bgPanel)

  # Progress bar tổng
  let progressFraction = quiz.currentIdx.float / quiz.deck.questions.len.float
  ctx.drawProgressBar(0, 60, W, 8, progressFraction,
    ctx.theme.border, ctx.theme.accent, 0)
  ctx.drawText($quiz.currentIdx & "/" & $quiz.deck.questions.len,
    W div 2 - 20, 20, ctx.fonts.sm, ctx.theme.textSecondary)

  # Timer
  let timerFraction = quiz.timeRemaining / q.timeLimit.float
  let timerColor = if timerFraction > 0.5: ctx.theme.success
                   elif timerFraction > 0.25: ctx.theme.warning
                   else: ctx.theme.danger
  drawTimerArc(ctx, W - 50, 35, 26, timerFraction, timerColor)
  ctx.drawTextCentered($int(quiz.timeRemaining), W - 50, 27, 60,
    ctx.fonts.bold, timerColor)

  # Score + streak
  ctx.drawText("🏆 " & $quiz.score, 16, 20, ctx.fonts.bold, ctx.theme.textPrimary)
  if quiz.streak >= 3:
    ctx.drawText("🔥 x" & $quiz.streak, 100, 20, ctx.fonts.bold, ctx.theme.warning)
  ctx.drawText("🪙 " & $quiz.coins, 200, 20, ctx.fonts.sm, Color(r:255,g:200,b:30,a:255))

  # Question number badge
  let qNumStr = "Câu " & $(quiz.currentIdx + 1)
  ctx.fillRoundedRect(W - 170, 15, 100, 28, 14,
    withAlpha(ctx.theme.accent, 50))
  ctx.drawText(qNumStr, W - 155, 21, ctx.fonts.sm, ctx.theme.accent)

  # ── Question content ──────────────────────────────────────────────────────
  let qAreaY = 90
  let qAreaH = H div 3

  # Category tag
  ctx.fillRoundedRect(40, qAreaY, 120, 26, 13,
    withAlpha(ctx.theme.accentAlt, 60))
  ctx.drawText(quiz.deck.category, 54, qAreaY + 5,
    ctx.fonts.sm, ctx.theme.accentAlt)

  # Points badge
  let pStr = $q.points & " điểm"
  let pw = ctx.measureText(pStr, ctx.fonts.sm).w + 16
  ctx.fillRoundedRect(W - pw - 44, qAreaY, pw, 26, 13,
    withAlpha(ctx.theme.warning, 40))
  ctx.drawText(pStr, W - pw - 36, qAreaY + 5, ctx.fonts.sm, ctx.theme.warning)

  # Question text
  ctx.drawText(q.content, 40, qAreaY + 36, ctx.fonts.xxl,
    ctx.theme.textPrimary, W - 80)

  # ── Options ───────────────────────────────────────────────────────────────
  let optsY = qAreaY + qAreaH + 20
  let optsW = W - 80
  let optW  = (optsW - 20) div 2
  let optH  = 80

  for i, opt in q.options:
    let col  = OPTION_COLORS[i mod 4]
    let ox   = 40 + (i mod 2) * (optW + 20)
    let oy   = optsY + (i div 2) * (optH + 14)
    let isChosen  = quiz.chosenAnswer == opt
    let isCorrect = opt == q.correctAnswer
    let hovered   = ctx.isHovered(ox, oy, optW, optH)

    # Màu nền option
    let bgCol = block:
      if quiz.phase == qpReveal:
        if isCorrect: ctx.theme.success
        elif isChosen: ctx.theme.danger
        else: withAlpha(ctx.theme.bgPanel, 120)
      elif isChosen: col
      elif hovered: lerp(ctx.theme.bgPanel, col, 0.25)
      else: ctx.theme.bgPanel

    ctx.drawShadow(ox, oy, optW, optH, if hovered and quiz.phase == qpQuestion: 6 else: 2)
    ctx.fillRoundedRect(ox, oy, optW, optH, 14, bgCol)

    # Border: màu option
    ctx.drawRect(ox, oy, optW, optH,
      if isChosen or hovered: col else: ctx.theme.border, 2)

    # Label chữ cái
    ctx.fillRoundedRect(ox + 14, oy + 24, 32, 32, 8, withAlpha(col, 180))
    ctx.drawTextCentered(optionLabel(i), ox + 30, oy + 32, 32,
      ctx.fonts.bold, ctx.theme.textPrimary)

    # Option text
    ctx.drawText(opt, ox + 58, oy + 24, ctx.fonts.md,
      ctx.theme.textPrimary, optW - 70)

    # Reveal: check/X icon
    if quiz.phase == qpReveal:
      let icon = if isCorrect: "✓" elif isChosen: "✗" else: ""
      if icon.len > 0:
        ctx.drawText(icon, ox + optW - 36, oy + 24, ctx.fonts.xl,
          if isCorrect: ctx.theme.success else: ctx.theme.danger)

    # Click detection (chỉ khi đang ở phase question)
    if quiz.phase == qpQuestion:
      if ctx.isClicked(ox, oy, optW, optH, event):
        quiz.chosenAnswer = opt
        qs.answerTime = int64(SDL_GetTicks())
        let timeTaken = int(qs.answerTime - (quiz.startedAt +
          int64(quiz.currentIdx) * int64(q.timeLimit) * 1000))
        let correct = opt == q.correctAnswer
        let sr = lua.callCalcScore("player", correct,
          max(0, int(timeTaken)), q.points div 10, q.points)
        qs.scoreResult = sr
        qs.popupScore   = sr.score
        qs.popupCorrect = correct
        qs.popupBonus   = block:
          var b = ""
          if sr.speedBonus > 0: b &= "⚡ Nhanh +" & $sr.speedBonus & " "
          if sr.streakBonus > 0: b &= "🔥 Streak +" & $sr.streakBonus
          b
        qs.popupAnimT = 0.001

        if correct:
          quiz.score  += sr.score
          quiz.coins  += sr.coins
          quiz.streak += 1
        else:
          quiz.streak = 0

        quiz.answers.add(AnswerRecord(
          questionId:  q.id,
          chosen:      opt,
          correct:     correct,
          timeTakenMs: max(0, int(timeTaken))
        ))
        quiz.phase = qpReveal
        qs.revealTimer = REVEAL_DURATION

  # True/False layout (2 lớn)
  if q.qtype == qtTrueFalse and q.options.len == 2:
    discard # đã handled ở vòng for trên, layout 2 cột là đủ

  # ── Explanation (khi reveal) ──────────────────────────────────────────────
  if quiz.phase == qpReveal and q.explanation.len > 0:
    let exY = optsY + (((q.options.len + 1) div 2) * (optH + 14)) + 10
    ctx.fillRoundedRect(40, exY, W - 80, 50, 10,
      withAlpha(ctx.theme.bgHover, 200))
    ctx.drawText("💡 " & q.explanation, 56, exY + 15,
      ctx.fonts.sm, ctx.theme.textSecondary, W - 100)

  # ── State machine ticks ───────────────────────────────────────────────────
  if quiz.phase == qpQuestion:
    quiz.timeRemaining -= dt
    if quiz.timeRemaining <= 0:
      quiz.timeRemaining = 0
      # Hết giờ → tự động coi như sai
      if quiz.chosenAnswer.len == 0:
        quiz.answers.add(AnswerRecord(
          questionId: q.id, chosen: "", correct: false, timeTakenMs: q.timeLimit * 1000
        ))
        quiz.streak = 0
      quiz.phase = qpReveal
      qs.revealTimer = REVEAL_DURATION

  elif quiz.phase == qpReveal:
    qs.revealTimer -= dt
    if qs.revealTimer <= 0:
      quiz.phase = qpTransition
      qs.transitionT = 0.0

  elif quiz.phase == qpTransition:
    qs.transitionT += dt / TRANSITION_DURATION
    if qs.transitionT >= 1.0:
      quiz.currentIdx    += 1
      quiz.chosenAnswer   = ""
      quiz.phase          = qpQuestion
      if quiz.currentIdx < quiz.deck.questions.len:
        quiz.timeRemaining = quiz.deck.questions[quiz.currentIdx].timeLimit.float

  # ── Score popup ───────────────────────────────────────────────────────────
  if qs.popupAnimT > 0:
    qs.popupAnimT += dt * 1.2
    drawScorePopup(ctx, qs.popupScore, qs.popupCorrect,
      qs.popupBonus, qs.popupAnimT)
    if qs.popupAnimT >= 1.0:
      qs.popupAnimT = 0

  # ── Transition overlay ────────────────────────────────────────────────────
  if quiz.phase == qpTransition:
    let alpha = uint8(sin(qs.transitionT * PI) * 180)
    ctx.fillRect(0, 0, W, H, withAlpha(ctx.theme.bg, alpha))

  # ── Exam mode: tổng bộ đếm ngược ──────────────────────────────────────────
  if quiz.assignment.mode == amExam:
    quiz.totalTime -= dt
    if quiz.totalTime <= 0:
      # Hết giờ toàn bài → kết thúc
      quiz.phase = qpFinished
    let totalMins = int(quiz.totalTime) div 60
    let totalSecs = int(quiz.totalTime) mod 60
    let timeStr = (if totalMins < 10: "0" else: "") & $totalMins & ":" &
                  (if totalSecs < 10: "0" else: "") & $totalSecs
    let tcol = if quiz.totalTime < 300: ctx.theme.danger
               elif quiz.totalTime < 600: ctx.theme.warning
               else: ctx.theme.textMuted
    ctx.drawText("⏱ " & timeStr, W div 2 - 40, 20, ctx.fonts.bold, tcol)
