# =============================================================================
# components.nim — Reusable UI components
# Button, Card, Badge, Input, TabBar, Toast, Modal, ProgressRing
# =============================================================================
import std/[strutils, math, times]
import ../types
import renderer

# ─────────────────────────────────────────────────────────────────────────────
# Button
# ─────────────────────────────────────────────────────────────────────────────
type ButtonStyle* = enum
  btnPrimary    # accent fill
  btnSecondary  # border only
  btnGhost      # transparent
  btnDanger     # red fill
  btnSuccess    # green fill

proc drawButton*(ctx: DrawCtx, label: string,
                 x, y, w, h: int, style: ButtonStyle,
                 enabled: bool = true,
                 event: SdlEvent = SdlEvent()): bool =
  ## Draws a button, returns true if clicked this frame
  let hovered = ctx.isHovered(x, y, w, h) and enabled
  let clicked  = ctx.isClicked(x, y, w, h, event) and enabled

  let (bgCol, textCol, borderCol) = case style
    of btnPrimary:
      let bg = if hovered: lerp(ctx.theme.accent, Color(r:255,g:255,b:255,a:255), 0.1)
               else: ctx.theme.accent
      (bg, ctx.theme.textPrimary, ctx.theme.accent)
    of btnSecondary:
      let bg = if hovered: ctx.theme.bgHover else: ctx.theme.bgPanel
      (bg, ctx.theme.accent, ctx.theme.accent)
    of btnGhost:
      let bg = if hovered: ctx.theme.bgHover else: Color(r:0,g:0,b:0,a:0)
      (bg, ctx.theme.textSecondary, Color(r:0,g:0,b:0,a:0))
    of btnDanger:
      let bg = if hovered: lerp(ctx.theme.danger, Color(r:255,g:255,b:255,a:255), 0.1)
               else: ctx.theme.danger
      (bg, ctx.theme.textPrimary, ctx.theme.danger)
    of btnSuccess:
      let bg = if hovered: lerp(ctx.theme.success, Color(r:255,g:255,b:255,a:255), 0.1)
               else: ctx.theme.success
      (bg, ctx.theme.textPrimary, ctx.theme.success)

  let alpha: uint8 = if enabled: 255 else: 120
  ctx.drawShadow(x, y, w, h, if hovered: 6 else: 3)
  ctx.fillRoundedRect(x, y, w, h, 8, withAlpha(bgCol, alpha))
  if style == btnSecondary:
    ctx.drawRect(x, y, w, h, withAlpha(borderCol, alpha), 2)

  let (tw, th) = ctx.measureText(label, ctx.fonts.md)
  ctx.drawText(label, x + (w - tw) div 2, y + (h - th) div 2,
               ctx.fonts.md, withAlpha(textCol, alpha))
  clicked

# ─────────────────────────────────────────────────────────────────────────────
# Assignment Card (thẻ ngang trên Trang chủ)
# ─────────────────────────────────────────────────────────────────────────────
type AssignmentCardColor* = enum
  accPurple, accBlue, accGreen, accOrange, accRed, accTeal

const CARD_COLORS: array[AssignmentCardColor, Color] = [
  Color(r:124, g:77,  b:255, a:255),  # purple
  Color(r:30,  g:130, b:255, a:255),  # blue
  Color(r:30,  g:190, b:100, a:255),  # green
  Color(r:255, g:150, b:30,  a:255),  # orange
  Color(r:255, g:60,  b:80,  a:255),  # red
  Color(r:0,   g:200, b:180, a:255),  # teal
]

proc assignmentCardColor*(idx: int): Color =
  CARD_COLORS[AssignmentCardColor(idx mod 6)]

proc drawAssignmentCard*(ctx: DrawCtx, a: Assignment, idx: int,
                         x, y, w, h: int,
                         event: SdlEvent = SdlEvent()): bool =
  ## Thẻ hoạt động được giao, kiểu Quizizz. Trả true nếu click.
  let hovered = ctx.isHovered(x, y, w, h)
  let clicked  = ctx.isClicked(x, y, w, h, event)
  let accentCol = assignmentCardColor(idx)

  # Shadow + nền
  ctx.drawShadow(x, y, w, h, if hovered: 10 else: 5)
  ctx.fillRoundedRect(x, y, w, h, 12, ctx.theme.bgPanel)

  # Thanh màu trên cùng
  ctx.fillRoundedRect(x, y, w, 5, 3, accentCol)

  # Cover placeholder (gradient)
  ctx.fillRect(x, y + 5, w, 90,
    lerp(accentCol, withAlpha(accentCol, 60), 0.5))

  # Icon số câu hỏi
  let countStr = $a.questionCount & " câu"
  ctx.fillRoundedRect(x + 8, y + 70, 70, 22, 6,
    withAlpha(Color(r:0,g:0,b:0,a:255), 120))
  ctx.drawText(countStr, x + 15, y + 74, ctx.fonts.xs, ctx.theme.textPrimary)

  # Status badge
  let (badgeText, badgeCol) = case a.status
    of asActive:
      let now = epochTime().int64
      if a.endTime > 0 and (a.endTime - now) < 86400:
        ("⚡ Sắp hết hạn", ctx.theme.warning)
      else:
        ("✅ Được giao", ctx.theme.success)
    of asExpired:  ("⏰ Quá hạn",    ctx.theme.danger)
    of asCompleted:("✓ Đã làm",     ctx.theme.textMuted)
    of asDraft:    ("📝 Nháp",      ctx.theme.textMuted)
  let bw = max(80, ctx.measureText(badgeText, ctx.fonts.xs).w + 16)
  ctx.fillRoundedRect(x + w - bw - 8, y + 10, bw, 20, 10, withAlpha(badgeCol, 40))
  ctx.drawText(badgeText, x + w - bw - 4, y + 13, ctx.fonts.xs, badgeCol)

  # Mode badge
  let modeStr = case a.mode
    of amQuiz:  "📝 Quiz"
    of amExam:  "📋 Kiểm tra"
    of amEvent: "🎉 Sự kiện"
  ctx.drawText(modeStr, x + 8, y + 102, ctx.fonts.sm, ctx.theme.textSecondary)

  # Tiêu đề
  ctx.drawText(a.title, x + 8, y + 120, ctx.fonts.bold, ctx.theme.textPrimary, w - 16)

  # Deadline
  if a.endTime > 0:
    let now = epochTime().int64
    let remaining = a.endTime - now
    let deadlineStr = if remaining > 86400:
      "Hạn: " & $(remaining div 86400) & " ngày"
    elif remaining > 3600:
      "Hạn: " & $(remaining div 3600) & " giờ"
    elif remaining > 0:
      "⚡ " & $(remaining div 60) & " phút nữa"
    else:
      "Đã hết hạn"
    let dcol = if remaining < 3600 and remaining > 0: ctx.theme.warning
               elif remaining <= 0: ctx.theme.danger
               else: ctx.theme.textMuted
    ctx.drawText(deadlineStr, x + 8, y + h - 25, ctx.fonts.xs, dcol)

  # Hover overlay
  if hovered:
    ctx.fillRoundedRect(x, y, w, h, 12,
      withAlpha(Color(r:255,g:255,b:255,a:255), 8))

  clicked

# ─────────────────────────────────────────────────────────────────────────────
# Coin counter widget
# ─────────────────────────────────────────────────────────────────────────────
proc drawCoinCounter*(ctx: DrawCtx, coins: int, x, y: int,
                      event: SdlEvent): bool =
  let w = 130; let h = 36
  let hovered = ctx.isHovered(x, y, w, h)
  ctx.fillRoundedRect(x, y, w, h, 18,
    if hovered: ctx.theme.bgHover else: ctx.theme.bgPanel)
  ctx.drawRect(x, y, w, h, ctx.theme.border, 1)
  # Coin icon (vàng circle)
  ctx.fillRoundedRect(x + 8, y + 8, 20, 20, 10,
    Color(r:255, g:200, b:30, a:255))
  ctx.drawText("¢", x + 13, y + 10, ctx.fonts.sm,
    Color(r:120, g:80, b:0, a:255))
  ctx.drawText($coins, x + 34, y + 10, ctx.fonts.bold, ctx.theme.textPrimary)
  ctx.drawText("xu", x + 34 + ctx.measureText($coins, ctx.fonts.bold).w + 4,
               y + 12, ctx.fonts.sm, ctx.theme.textMuted)
  ctx.isClicked(x, y, w, h, event)

# ─────────────────────────────────────────────────────────────────────────────
# Toast notifications
# ─────────────────────────────────────────────────────────────────────────────
proc drawToasts*(ctx: DrawCtx, toasts: seq[Toast]) =
  var offsetY = ctx.winH - 70
  for t in toasts:
    let msg = t.message
    let tw = min(ctx.measureText(msg, ctx.fonts.md).w + 32, 400)
    let tx = ctx.winW - tw - 20
    let alpha = uint8(min(255, int(t.ttl * 170)))
    let bgCol = case t.kind
      of toastSuccess: ctx.theme.success
      of toastWarning: ctx.theme.warning
      of toastError:   ctx.theme.danger
      else:            ctx.theme.bgHover
    ctx.fillRoundedRect(tx, offsetY, tw, 44, 8, withAlpha(bgCol, alpha))
    ctx.drawText(msg, tx + 16, offsetY + 14, ctx.fonts.md,
                 withAlpha(ctx.theme.textPrimary, alpha))
    offsetY -= 54

# ─────────────────────────────────────────────────────────────────────────────
# Tab Bar (5 tabs chính)
# ─────────────────────────────────────────────────────────────────────────────
type TabDef* = object
  label*: string
  screen*: Screen

proc drawTabBar*(ctx: DrawCtx, tabs: seq[TabDef], current: Screen,
                 x, y, w, h: int, event: SdlEvent): Screen =
  ## Vẽ tab bar, trả về screen được click (hoặc current nếu không click)
  result = current
  let tw = w div tabs.len
  for i, tab in tabs:
    let tx = x + i * tw
    let isActive = tab.screen == current
    let hovered  = ctx.isHovered(tx, y, tw, h)

    # Background
    if isActive:
      ctx.fillRect(tx, y, tw, h,
        withAlpha(ctx.theme.accent, 25))

    # Label
    let font = if isActive: ctx.fonts.bold else: ctx.fonts.md
    let col  = if isActive: ctx.theme.accent
               elif hovered: ctx.theme.textPrimary
               else: ctx.theme.textSecondary
    let (lw, lh) = ctx.measureText(tab.label, font)
    ctx.drawText(tab.label, tx + (tw - lw) div 2,
                 y + (h - lh) div 2, font, col)

    # Active indicator line
    if isActive:
      ctx.fillRect(tx + tw div 4, y + h - 3, tw div 2, 3, ctx.theme.accent)

    if ctx.isClicked(tx, y, tw, h, event):
      result = tab.screen

# ─────────────────────────────────────────────────────────────────────────────
# Join Code Input
# ─────────────────────────────────────────────────────────────────────────────
proc drawJoinCodeInput*(ctx: DrawCtx, text: var string, error: string,
                         x, y, w, h: int,
                         event: SdlEvent, focused: var bool): bool =
  ## Input field cho mã tham gia. Trả true nếu Enter/submit.
  let hovered = ctx.isHovered(x, y, w, h)
  if ctx.isClicked(x, y, w, h, event): focused = true

  let borderCol = if error.len > 0: ctx.theme.danger
                  elif focused: ctx.theme.accent
                  else: ctx.theme.border

  # Nền
  ctx.fillRoundedRect(x, y, w, h, 12, ctx.theme.bgPanel)
  ctx.drawRect(x, y, w, h, borderCol, if focused: 2 else: 1)

  # Text or placeholder
  if text.len > 0:
    let displayText = text.toUpperAscii
    ctx.drawText(displayText, x + 20, y + (h - 28) div 2,
                 ctx.fonts.xl, ctx.theme.textPrimary)
  else:
    ctx.drawText("Nhập mã tham gia...", x + 20, y + (h - 20) div 2,
                 ctx.fonts.md, ctx.theme.textMuted)

  # Cursor blink (mỗi 0.5s)
  if focused:
    let blink = (SDL_GetTicks() div 500) mod 2 == 0
    if blink and text.len < 20:
      let (tw, _) = ctx.measureText(text, ctx.fonts.xl)
      ctx.fillRect(x + 20 + tw + 2, y + 12, 2, h - 24, ctx.theme.accent)

  # Error message
  if error.len > 0:
    ctx.drawText("⚠ " & error, x, y + h + 6, ctx.fonts.sm, ctx.theme.danger)

  # Handle text input events
  if focused:
    if event.kind == SDL_TEXTINPUT:
      let ch = cast[cstring](unsafeAddr event.padding[0])
      if text.len < 12: text.add($ch)
    elif event.kind == SDL_KEYDOWN:
      let sc = cast[uint32](event.padding[10])
      if sc == SDL_SCANCODE_BACKSPACE.uint32 and text.len > 0:
        text = text[0..^2]
      elif sc == SDL_SCANCODE_RETURN.uint32:
        return true  # Submit!
      elif sc == SDL_SCANCODE_ESCAPE.uint32:
        focused = false
  false

# ─────────────────────────────────────────────────────────────────────────────
# Quest card
# ─────────────────────────────────────────────────────────────────────────────
proc drawQuestCard*(ctx: DrawCtx, q: Quest, x, y, w, h: int) =
  ctx.fillRoundedRect(x, y, w, h, 10, ctx.theme.bgPanel)
  ctx.drawRect(x, y, w, h, ctx.theme.border, 1)

  # Icon
  let icon = if q.isCompleted: "✅" elif q.isDaily: "📅" else: "🏆"
  ctx.drawText(icon, x + 12, y + 12, ctx.fonts.lg, ctx.theme.textPrimary)

  # Title + desc
  ctx.drawText(q.title, x + 50, y + 10, ctx.fonts.bold, ctx.theme.textPrimary)
  ctx.drawText(q.description, x + 50, y + 32, ctx.fonts.sm, ctx.theme.textSecondary, w - 60)

  # Progress bar
  let progress = if q.targetValue > 0:
    clamp(q.progress.float / q.targetValue.float, 0.0, 1.0)
  else: 1.0
  ctx.drawProgressBar(x + 12, y + h - 24, w - 90, 8,
    progress, ctx.theme.border, ctx.theme.accent, 4)
  ctx.drawText($q.progress & "/" & $q.targetValue,
               x + w - 80, y + h - 26, ctx.fonts.xs, ctx.theme.textMuted)

  # Reward
  ctx.drawText("+" & $q.rewardCoins & " xu",
               x + w - 78, y + 12, ctx.fonts.sm,
               Color(r:255,g:200,b:30,a:255))

# ─────────────────────────────────────────────────────────────────────────────
# Score popup (khi trả lời đúng/sai)
# ─────────────────────────────────────────────────────────────────────────────
proc drawScorePopup*(ctx: DrawCtx, score: int, correct: bool,
                     bonus: string, animT: float) =
  ## animT 0→1: scale + fade in, sau đó fade out
  let alpha = uint8(clamp(sin(animT * PI) * 255, 0, 255))
  let scale = 0.5 + easeOutCubic(min(animT * 2, 1.0)) * 0.6
  let baseW = 160; let baseH = 80
  let w = int(baseW.float * scale)
  let h = int(baseH.float * scale)
  let cx = ctx.winW div 2
  let cy = ctx.winH div 3

  let bgCol = if correct: ctx.theme.success else: ctx.theme.danger
  ctx.fillRoundedRect(cx - w div 2, cy - h div 2, w, h, 12,
    withAlpha(bgCol, alpha))

  let mainText = if correct: "+" & $score else: "Sai!"
  ctx.drawTextCentered(mainText, cx, cy - 14, w,
    ctx.fonts.bxl, withAlpha(ctx.theme.textPrimary, alpha))

  if bonus.len > 0:
    ctx.drawTextCentered(bonus, cx, cy + 20, w,
      ctx.fonts.sm, withAlpha(ctx.theme.textPrimary, alpha))

# ─────────────────────────────────────────────────────────────────────────────
# Loading spinner
# ─────────────────────────────────────────────────────────────────────────────
proc drawLoadingSpinner*(ctx: DrawCtx, cx, cy, r: int, msg: string) =
  let t = SDL_GetTicks().float / 1000.0
  for i in 0..7:
    let angle = (t * 2.0 + i.float * PI / 4.0)
    let sx = cx + int(cos(angle) * r.float)
    let sy = cy + int(sin(angle) * r.float)
    let alpha = uint8(30 + i * 28)
    ctx.fillRoundedRect(sx - 4, sy - 4, 8, 8, 4,
      withAlpha(ctx.theme.accent, alpha))
  if msg.len > 0:
    let (mw, _) = ctx.measureText(msg, ctx.fonts.sm)
    ctx.drawText(msg, cx - mw div 2, cy + r + 16,
                 ctx.fonts.sm, ctx.theme.textMuted)
