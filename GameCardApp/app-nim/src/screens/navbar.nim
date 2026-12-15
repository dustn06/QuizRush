# =============================================================================
# navbar.nim — Top Navigation Bar
# Logo + 5 tabs + Coin counter + Shop button + Profile button
# =============================================================================
import std/[strutils]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components

const NAV_H* = 64

proc drawNavbar*(ctx: DrawCtx, state: var AppState, event: SdlEvent): Screen =
  result = state.screen
  let W = ctx.winW

  # Nền navbar
  ctx.fillRect(0, 0, W, NAV_H, ctx.theme.bgPanel)
  ctx.drawLine(0, NAV_H, W, NAV_H, ctx.theme.border)

  # ── Logo ──────────────────────────────────────────────────────────────────
  ctx.fillRoundedRect(16, 14, 36, 36, 10, ctx.theme.accent)
  ctx.drawTextCentered("🃏", 34, 20, 36, ctx.fonts.lg, ctx.theme.textPrimary)
  ctx.drawText("GameCard", 60, 10, ctx.fonts.bold, ctx.theme.textPrimary)
  ctx.drawText("Quiz Platform", 60, 30, ctx.fonts.xs, ctx.theme.textMuted)

  # ── 5 tabs trung tâm ──────────────────────────────────────────────────────
  const TABS: array[5, tuple[label: string, screen: Screen]] = [
    ("🏠 Trang chủ",    scrHome),
    ("📋 Bài đã làm",   scrHistory),
    ("📁 Bài của tôi",  scrMyDecks),
    ("📝 Kiểm tra",     scrExam),
    ("📅 Lịch làm bài", scrCalendar),
  ]
  let tabAreaW = W - 460   # trừ logo (140) + right area (320)
  let tabAreaX = 148
  let tabW     = tabAreaW div 5

  for i, tab in TABS:
    let tx = tabAreaX + i * tabW
    let isActive = state.screen == tab.screen
    let hovered  = ctx.isHovered(tx, 0, tabW, NAV_H)

    # Active background
    if isActive:
      ctx.fillRect(tx, 0, tabW, NAV_H,
        withAlpha(ctx.theme.accent, 20))

    # Label
    let font = if isActive: ctx.fonts.bold else: ctx.fonts.md
    let col  = if isActive: ctx.theme.accent
               elif hovered: ctx.theme.textPrimary
               else: ctx.theme.textSecondary
    let (lw, lh) = ctx.measureText(tab.label, font)
    ctx.drawText(tab.label, tx + (tabW - lw) div 2,
                 (NAV_H - lh) div 2, font, col)

    # Active underline
    if isActive:
      ctx.fillRoundedRect(tx + tabW div 4, NAV_H - 3,
        tabW div 2, 3, 2, ctx.theme.accent)

    if ctx.isClicked(tx, 0, tabW, NAV_H, event):
      result = tab.screen

  # ── Phần phải: Coins + Shop + Profile ─────────────────────────────────────
  let rightX = W - 310

  # Coin counter
  if drawCoinCounter(ctx, state.currentUser.coins, rightX, 14, event):
    result = scrShop

  # Shop button
  if drawButton(ctx, "🛒 Cửa hàng", rightX + 138, 14, 110, 36,
                btnSecondary, true, event):
    result = scrShop

  # Profile / avatar button
  let profileX = W - 50
  let hovered  = ctx.isHovered(profileX - 2, 10, 44, 44)
  ctx.fillRoundedRect(profileX - 2, 10, 44, 44, 22,
    if hovered: ctx.theme.bgHover else: ctx.theme.bgPanel)
  ctx.drawRect(profileX - 2, 10, 44, 44, ctx.theme.border, 1)
  ctx.drawTextCentered("👤", profileX + 20, 22, 44,
    ctx.fonts.lg, ctx.theme.textPrimary)

  if ctx.isClicked(profileX - 2, 10, 44, 44, event):
    result = scrProfile

  # Dirty indicator (unsaved changes)
  if state.isDirty:
    ctx.fillRoundedRect(W - 14, 8, 10, 10, 5, ctx.theme.warning)
