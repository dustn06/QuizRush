# =============================================================================
# profile.nim — Bảng điều khiển cá nhân: thống kê, hồ sơ, cài đặt theme
# =============================================================================
import std/[strutils, times, tables, sequtils, math]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components

proc drawProfile*(ctx: DrawCtx, state: var AppState, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH

  ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)

  # ── Header: avatar + tên + xu ─────────────────────────────────────────────
  let hdrH = 160
  ctx.fillRect(0, 80, W, hdrH,
    withAlpha(ctx.theme.accent, 30))

  # Avatar circle
  ctx.fillRoundedRect(40, 92, 80, 80, 40,
    withAlpha(ctx.theme.accent, 80))
  ctx.drawTextCentered("👤", 80, 118, 80, ctx.fonts.xxl, ctx.theme.textPrimary)

  # Name
  ctx.drawText(state.currentUser.displayName,
    140, 100, ctx.fonts.bxl, ctx.theme.textPrimary)
  ctx.drawText("@" & state.currentUser.username,
    140, 138, ctx.fonts.sm, ctx.theme.textSecondary)
  ctx.drawText("🪙 " & $state.currentUser.coins & " xu",
    140, 162, ctx.fonts.md, Color(r:255,g:200,b:30,a:255))

  # Level badge (đơn giản: dựa trên số session)
  let level = max(1, state.sessions.len div 5 + 1)
  ctx.fillRoundedRect(W - 120, 110, 100, 36, 18,
    withAlpha(ctx.theme.accentAlt, 60))
  ctx.drawTextCentered("Cấp " & $level, W - 70, 120, 100,
    ctx.fonts.bold, ctx.theme.accentAlt)

  # ── Thống kê tổng quan ────────────────────────────────────────────────────
  let statsY = 80 + hdrH + 20
  ctx.drawText("📊 Thống kê tổng quan", 40, statsY,
    ctx.fonts.lg, ctx.theme.textPrimary)

  let u = state.currentUser
  let totalAcc = if u.stats.totalQuestions > 0:
    u.stats.totalCorrect.float / u.stats.totalQuestions.float else: 0.0

  let overallStats = [
    ("📚", "Bài đã làm",    $u.stats.totalSessions),
    ("✅", "Câu đúng",      $u.stats.totalCorrect),
    ("🎯", "Độ chính xác",  $int(totalAcc * 100) & "%"),
    ("🪙", "Tổng xu",       $u.coins),
  ]
  let swStat = (W - 80) div 4
  for i, s in overallStats:
    let sx = 40 + i * swStat
    ctx.fillRoundedRect(sx, statsY + 32, swStat - 10, 80, 10, ctx.theme.bgPanel)
    ctx.drawTextCentered(s[0] & " " & s[1], sx + (swStat-10) div 2,
      statsY + 44, swStat - 20, ctx.fonts.sm, ctx.theme.textSecondary)
    ctx.drawTextCentered(s[2], sx + (swStat-10) div 2, statsY + 68,
      swStat - 20, ctx.fonts.xl, ctx.theme.textPrimary)

  # ── Chính xác theo chủ đề ─────────────────────────────────────────────────
  let catY = statsY + 130
  ctx.drawText("🏷 Chính xác theo chủ đề", 40, catY,
    ctx.fonts.lg, ctx.theme.textPrimary)
  ctx.fillRect(40, catY + 28, W - 80, 1, ctx.theme.border)

  var catY2 = catY + 38
  if u.stats.accuracyByCategory.len == 0:
    ctx.drawText("Chưa có dữ liệu", 60, catY2, ctx.fonts.sm, ctx.theme.textMuted)
  else:
    for cat, acc in u.stats.accuracyByCategory:
      let barW = W - 300
      ctx.drawText(cat, 60, catY2, ctx.fonts.sm, ctx.theme.textSecondary)
      let pct = int(acc * 100)
      let barCol = if pct >= 80: ctx.theme.success
                   elif pct >= 60: ctx.theme.warning
                   else: ctx.theme.danger
      ctx.drawProgressBar(200, catY2, barW, 20, acc,
        ctx.theme.border, barCol, 10)
      ctx.drawText($pct & "%", barW + 210, catY2, ctx.fonts.sm, barCol)
      catY2 += 32

  # ── Cài đặt giao diện ─────────────────────────────────────────────────────
  let settY = catY2 + 20
  ctx.drawText("⚙ Cài đặt", 40, settY, ctx.fonts.lg, ctx.theme.textPrimary)
  ctx.fillRect(40, settY + 28, W - 80, 1, ctx.theme.border)

  # Dark / Light theme toggle
  ctx.drawText("Giao diện:", 60, settY + 40, ctx.fonts.sm, ctx.theme.textSecondary)
  if drawButton(ctx, "🌙 Tối", 160, settY + 36, 90, 32,
                if state.currentUser.themeId == "theme_dark": btnPrimary
                else: btnSecondary, true, event):
    state.currentUser.themeId = "theme_dark"
    state.theme = darkTheme()
    saveCurrentUser(state)
  if drawButton(ctx, "☀ Sáng", 260, settY + 36, 90, 32,
                if state.currentUser.themeId == "theme_light": btnPrimary
                else: btnSecondary, true, event):
    state.currentUser.themeId = "theme_light"
    state.theme = lightTheme()
    saveCurrentUser(state)
