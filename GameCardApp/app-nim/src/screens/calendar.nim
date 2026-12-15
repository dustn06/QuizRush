# =============================================================================
# calendar.nim — Lịch làm bài: lịch tháng + danh sách sự kiện theo ngày
# =============================================================================
import std/[times, strutils, sequtils, algorithm]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components

type CalendarViewState* = object
  viewYear*:  int
  viewMonth*: int   # 1-12
  selectedDay*: int # 0 = none

proc daysInMonth*(year, month: int): int =
  let dt = dateTime(year, Month(month), 1)
  if month == 12: 31
  else: (dateTime(year, Month(month + 1), 1) - dt).inDays.int

proc firstWeekday*(year, month: int): int =
  ## 0 = Monday ... 6 = Sunday
  let dt = dateTime(year, Month(month), 1)
  dt.weekday.int

proc assignmentsOnDay*(state: AppState, year, month, day: int): seq[Assignment] =
  let dayStart = dateTime(year, Month(month), day).toTime.toUnix
  let dayEnd   = dayStart + 86400
  for a in state.assignments:
    if (a.startTime >= dayStart and a.startTime < dayEnd) or
       (a.endTime >= dayStart and a.endTime < dayEnd) or
       (a.startTime < dayStart and a.endTime >= dayEnd):
      result.add(a)

proc drawCalendar*(ctx: DrawCtx, state: var AppState,
                   vs: var CalendarViewState, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH

  # Init
  if vs.viewYear == 0:
    let now = now()
    vs.viewYear  = now.year
    vs.viewMonth = now.month.int

  ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)
  ctx.drawText("📅  Lịch làm bài", 40, 92, ctx.fonts.xl, ctx.theme.textPrimary)

  # Month navigation
  let navY = 90
  if drawButton(ctx, "‹", W div 2 - 160, navY, 36, 36, btnGhost, true, event):
    vs.viewMonth -= 1
    if vs.viewMonth < 1: vs.viewMonth = 12; vs.viewYear -= 1
  if drawButton(ctx, "›", W div 2 + 124, navY, 36, 36, btnGhost, true, event):
    vs.viewMonth += 1
    if vs.viewMonth > 12: vs.viewMonth = 1; vs.viewYear += 1

  const MONTHS = ["Tháng 1","Tháng 2","Tháng 3","Tháng 4","Tháng 5","Tháng 6",
                  "Tháng 7","Tháng 8","Tháng 9","Tháng 10","Tháng 11","Tháng 12"]
  let monthLabel = MONTHS[vs.viewMonth - 1] & " " & $vs.viewYear
  ctx.drawTextCentered(monthLabel, W div 2, navY + 6, 300,
    ctx.fonts.bold, ctx.theme.textPrimary)

  # Weekday headers
  const WD = ["T2","T3","T4","T5","T6","T7","CN"]
  let calX  = 40; let calY = 148
  let cellW = (W - 80) div 7
  let cellH = 80

  for i, wd in WD:
    let hx = calX + i * cellW
    ctx.drawTextCentered(wd, hx + cellW div 2, calY, cellW,
      ctx.fonts.sm,
      if i == 6: ctx.theme.danger else: ctx.theme.textSecondary)
  ctx.fillRect(calX, calY + 22, W - 80, 1, ctx.theme.border)

  # Days grid
  let firstWD = firstWeekday(vs.viewYear, vs.viewMonth) # 0=Mon
  let daysInM  = daysInMonth(vs.viewYear, vs.viewMonth)
  let today    = now()

  for day in 1..daysInM:
    let col = (firstWD + day - 1) mod 7
    let row = (firstWD + day - 1) div 7
    let cx  = calX + col * cellW
    let cy  = calY + 28 + row * cellH

    let isToday    = day == today.monthday and
                     vs.viewMonth == today.month.int and
                     vs.viewYear  == today.year
    let isSelected = day == vs.selectedDay
    let isWeekend  = col >= 5

    # Cell background
    ctx.fillRoundedRect(cx + 2, cy + 2, cellW - 4, cellH - 4, 8, block:
      if isSelected: withAlpha(ctx.theme.accent, 60)
      elif isToday:  withAlpha(ctx.theme.accent, 25)
      elif ctx.isHovered(cx, cy, cellW, cellH): ctx.theme.bgHover
      else: ctx.theme.bgPanel)

    # Today ring
    if isToday:
      ctx.drawRect(cx + 2, cy + 2, cellW - 4, cellH - 4,
        ctx.theme.accent, 2)

    # Day number
    let dayCol = if isWeekend: ctx.theme.danger
                 elif isToday: ctx.theme.accent
                 else: ctx.theme.textPrimary
    ctx.drawText($day, cx + 8, cy + 6, ctx.fonts.bold, dayCol)

    # Event dots
    let evts = assignmentsOnDay(state, vs.viewYear, vs.viewMonth, day)
    for ei, ev in evts[0..min(2, evts.len - 1)]:
      let dotCol = assignmentCardColor(ei)
      ctx.fillRoundedRect(cx + 8 + ei * 12, cy + cellH - 18, 8, 8, 4, dotCol)
    if evts.len > 3:
      ctx.drawText("+" & $(evts.len - 3), cx + 44, cy + cellH - 18,
        ctx.fonts.xs, ctx.theme.textMuted)

    # Click
    if ctx.isClicked(cx, cy, cellW, cellH, event):
      vs.selectedDay = day

  # Selected day events sidebar
  let sideX = calX
  let sideY  = calY + 28 + 6 * cellH + 16
  if vs.selectedDay > 0:
    ctx.fillRect(sideX, sideY, W - 80, 1, ctx.theme.border)
    ctx.drawText("Hoạt động ngày " & $vs.selectedDay & "/" &
      $vs.viewMonth & "/" & $vs.viewYear & ":",
      sideX, sideY + 12, ctx.fonts.lg, ctx.theme.textPrimary)

    let evts = assignmentsOnDay(state, vs.viewYear, vs.viewMonth, vs.selectedDay)
    if evts.len == 0:
      ctx.drawText("Không có hoạt động nào", sideX + 20, sideY + 42,
        ctx.fonts.sm, ctx.theme.textMuted)
    else:
      for i, ev in evts:
        let ey = sideY + 42 + i * 54
        let col = assignmentCardColor(i)
        ctx.fillRoundedRect(sideX, ey, W - 80, 46, 8, ctx.theme.bgPanel)
        ctx.fillRoundedRect(sideX, ey, 5, 46, 3, col)
        ctx.drawText(ev.title, sideX + 16, ey + 6,
          ctx.fonts.bold, ctx.theme.textPrimary)
        let deadline = if ev.endTime > 0:
          "Hạn: " & fromUnix(ev.endTime).format("HH:mm dd/MM")
        else: "Không giới hạn"
        ctx.drawText(deadline & "  •  " & $ev.questionCount & " câu",
          sideX + 16, ey + 26, ctx.fonts.sm, ctx.theme.textSecondary)
        # Mode badge
        let modeStr = case ev.mode
          of amQuiz: "Quiz"; of amExam: "Kiểm tra"; of amEvent: "Sự kiện"
        ctx.fillRoundedRect(W - 120, ey + 10, 80, 24, 12,
          withAlpha(col, 50))
        ctx.drawText(modeStr, W - 108, ey + 15,
          ctx.fonts.xs, col)
