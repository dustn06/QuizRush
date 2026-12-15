# =============================================================================
# shop.nim — Cửa hàng: đổi xu lấy theme, sound, badge, avatar
# =============================================================================
import std/[strutils, sequtils]
import ../types
import ../state/store
import ../widgets/renderer
import ../widgets/components
import ../ffi

type ShopViewState* = object
  filterType*: string   # "" = all
  scrollY*:    float
  previewItem*: int     # -1 = none

const ITEM_TYPE_LABELS = [
  ("", "Tất cả"),
  ("theme", "🎨 Giao diện"),
  ("sound", "🔊 Âm thanh"),
  ("badge", "🏅 Huy hiệu"),
  ("avatar","👤 Avatar"),
]

proc drawShop*(ctx: DrawCtx, state: var AppState,
               vs: var ShopViewState, event: SdlEvent) =
  let W = ctx.winW; let H = ctx.winH

  ctx.fillRect(0, 80, W, H - 80, ctx.theme.bg)
  ctx.drawText("🛒  Cửa hàng", 40, 92, ctx.fonts.xl, ctx.theme.textPrimary)

  # Coin display
  drawAccuracyBadge(ctx, 1.0, W - 180, 90)   # reuse as spacer
  ctx.drawText("Số dư:", W - 230, 93, ctx.fonts.sm, ctx.theme.textSecondary)
  ctx.drawText($state.currentUser.coins & " 🪙", W - 170, 90,
    ctx.fonts.bold, Color(r:255,g:200,b:30,a:255))

  # Filter tabs
  let filterY = 138
  var fx = 40
  for (typeId, label) in ITEM_TYPE_LABELS:
    let active = vs.filterType == typeId
    let fw     = ctx.measureText(label, ctx.fonts.sm).w + 24
    ctx.fillRoundedRect(fx, filterY, fw, 32, 16,
      if active: ctx.theme.accent else: ctx.theme.bgPanel)
    if not active: ctx.drawRect(fx, filterY, fw, 32, ctx.theme.border, 1)
    ctx.drawText(label, fx + 12, filterY + 8, ctx.fonts.sm,
      if active: ctx.theme.textPrimary else: ctx.theme.textSecondary)
    if ctx.isClicked(fx, filterY, fw, 32, event):
      vs.filterType = typeId
    fx += fw + 10

  # Grid layout
  let gridY  = filterY + 50
  let cardW  = 200; let cardH = 240; let gap = 16
  let cols   = (W - 80) div (cardW + gap)

  let filtered = if vs.filterType.len == 0: state.shopItems
                 else: state.shopItems.filterIt($it.itemType == vs.filterType)

  ctx.pushClip(0, gridY, W, H - gridY)
  for i, item in filtered:
    let col = i mod cols
    let row = i div cols
    let ix  = 40 + col * (cardW + gap)
    let iy  = gridY + row * (cardH + gap) - int(vs.scrollY)
    if iy + cardH < gridY or iy > H: continue

    let hovered = ctx.isHovered(ix, iy, cardW, cardH)
    ctx.drawShadow(ix, iy, cardW, cardH, if hovered: 8 else: 3)
    ctx.fillRoundedRect(ix, iy, cardW, cardH, 12, ctx.theme.bgPanel)

    # Preview area
    let previewH = 130
    let previewCol = assignmentCardColor(i)
    ctx.fillRoundedRect(ix, iy, cardW, previewH, 12,
      withAlpha(previewCol, 80))

    # Type badge
    let typeStr = case item.itemType
      of siTheme:  "🎨 Giao diện"
      of siSound:  "🔊 Âm thanh"
      of siBadge:  "🏅 Huy hiệu"
      of siAvatar: "👤 Avatar"
    ctx.fillRoundedRect(ix + 8, iy + 8, 100, 22, 11,
      withAlpha(Color(r:0,g:0,b:0,a:255), 120))
    ctx.drawText(typeStr, ix + 14, iy + 11, ctx.fonts.xs, ctx.theme.textPrimary)

    # Owned badge
    if item.isOwned:
      ctx.fillRoundedRect(ix + cardW - 68, iy + 8, 60, 22, 11,
        withAlpha(ctx.theme.success, 150))
      ctx.drawText("Đã có", ix + cardW - 58, iy + 11, ctx.fonts.xs,
        ctx.theme.textPrimary)

    # Icon
    ctx.drawTextCentered(
      case item.itemType
        of siTheme: "🎨"; of siSound: "🔊"; of siBadge: "🏅"; of siAvatar: "👤",
      ix + cardW div 2, iy + 50, cardW, ctx.fonts.xxl, ctx.theme.textPrimary)

    # Name + desc
    ctx.drawTextCentered(item.name, ix + cardW div 2, iy + previewH + 8,
      cardW - 16, ctx.fonts.bold, ctx.theme.textPrimary)
    ctx.drawText(item.description, ix + 10, iy + previewH + 32,
      ctx.fonts.xs, ctx.theme.textSecondary, cardW - 20)

    # Price + action button
    let canAfford = state.currentUser.coins >= item.price or item.isOwned
    let btnLabel  = if item.isEquipped: "✓ Đang dùng"
                    elif item.isOwned:  "Trang bị"
                    else: "🪙 " & $item.price & " xu"
    let btnStyle  = if item.isEquipped: btnSuccess
                    elif item.isOwned:  btnSecondary
                    elif canAfford: btnPrimary
                    else: btnGhost

    if drawButton(ctx, btnLabel, ix + 10, iy + cardH - 44,
                  cardW - 20, 36, btnStyle, canAfford, event):
      if item.isOwned:
        # Trang bị
        discard db_equip_item(state.dbHandle,
          state.currentUser.id.cstring, item.id.cstring)
        for it2 in state.shopItems.mitems:
          if it2.itemType == item.itemType and it2.isEquipped:
            it2.isEquipped = false
        for it2 in state.shopItems.mitems:
          if it2.id == item.id: it2.isEquipped = true
        addToast(state, "Đã trang bị: " & item.name, toastSuccess)
      elif canAfford:
        # Mua
        if db_purchase_item(state.dbHandle,
           state.currentUser.id.cstring, item.id.cstring) == 0:
          state.currentUser.coins -= item.price
          for it2 in state.shopItems.mitems:
            if it2.id == item.id: it2.isOwned = true
          saveCurrentUser(state)
          addToast(state, "Đã mua: " & item.name & "!", toastSuccess)
        else:
          addToast(state, "Mua thất bại", toastError)
      else:
        addToast(state, "Không đủ xu! Cần " & $item.price & " xu.", toastWarning)

  ctx.popClip()

  # Scroll
  let totalH = ((filtered.len + cols - 1) div cols) * (cardH + gap)
  let visH   = H - gridY
  if totalH > visH:
    if event.kind == SDL_MOUSEWHEEL:
      let dy = cast[ptr int32](unsafeAddr event.padding[16])[]
      vs.scrollY = clamp(vs.scrollY - dy.float * 40, 0, float(totalH - visH))

proc drawAccuracyBadge*(ctx: DrawCtx, accuracy: float, x, y: int) =
  discard  # forward decl stub — defined in history.nim
