# =============================================================================
# renderer.nim — SDL2 rendering primitives + font rendering
# Wrapper mỏng trên SDL2 + SDL2_ttf, cung cấp draw calls cấp cao cho UI
# =============================================================================
import std/[strutils, math]
import ../types

# ── SDL2 bindings ─────────────────────────────────────────────────────────────
{.pragma: sdl, importc, cdecl, dynlib: "SDL2".}
{.pragma: ttf, importc, cdecl, dynlib: "SDL2_ttf".}

type
  SdlWindow*    = distinct pointer
  SdlRenderer*  = distinct pointer
  SdlTexture*   = distinct pointer
  SdlSurface*   = distinct pointer
  TtfFont*      = distinct pointer

  SdlRect* {.packed.} = object
    x*, y*, w*, h*: cint

  SdlColor* {.packed.} = object
    r*, g*, b*, a*: uint8

  SdlEvent* {.union.} = object
    kind*:    uint32
    padding*: array[56, uint8]

const
  SDL_INIT_VIDEO*       = 0x00000020u32
  SDL_INIT_AUDIO*       = 0x00000010u32
  SDL_WINDOWPOS_CENTERED* = 0x2FFF0000u32
  SDL_WINDOW_SHOWN*     = 0x00000004u32
  SDL_WINDOW_RESIZABLE* = 0x00000020u32
  SDL_WINDOW_ALLOW_HIGHDPI* = 0x00002000u32
  SDL_RENDERER_ACCELERATED* = 0x00000002u32
  SDL_RENDERER_PRESENTVSYNC* = 0x00000004u32
  SDL_QUIT*             = 0x100u32
  SDL_KEYDOWN*          = 0x300u32
  SDL_MOUSEMOTION*      = 0x400u32
  SDL_MOUSEBUTTONDOWN*  = 0x401u32
  SDL_MOUSEBUTTONUP*    = 0x402u32
  SDL_MOUSEWHEEL*       = 0x403u32
  SDL_TEXTINPUT*        = 0x303u32
  SDL_WINDOWEVENT*      = 0x200u32

  # Scancodes
  SDL_SCANCODE_ESCAPE*  = 41
  SDL_SCANCODE_RETURN*  = 40
  SDL_SCANCODE_BACKSPACE* = 42
  SDL_SCANCODE_TAB*     = 43
  SDL_SCANCODE_F1*      = 58
  SDL_SCANCODE_F2*      = 59
  SDL_SCANCODE_F3*      = 60
  SDL_SCANCODE_F4*      = 61
  SDL_SCANCODE_F5*      = 62
  SDL_SCANCODE_LEFT*    = 80
  SDL_SCANCODE_RIGHT*   = 79
  SDL_SCANCODE_UP*      = 82
  SDL_SCANCODE_DOWN*    = 81
  SDL_SCANCODE_SPACE*   = 44

  # Text rendering mode
  TTF_STYLE_NORMAL*  = 0
  TTF_STYLE_BOLD*    = 1
  TTF_STYLE_ITALIC*  = 2

proc SDL_Init*(flags: uint32): cint                                           {.sdl.}
proc SDL_Quit*()                                                              {.sdl.}
proc SDL_CreateWindow*(t: cstring, x,y,w,h: cint, f: uint32): SdlWindow      {.sdl.}
proc SDL_DestroyWindow*(w: SdlWindow)                                         {.sdl.}
proc SDL_CreateRenderer*(w: SdlWindow, idx, flags: cint): SdlRenderer         {.sdl.}
proc SDL_DestroyRenderer*(r: SdlRenderer)                                     {.sdl.}
proc SDL_RenderClear*(r: SdlRenderer): cint                                   {.sdl.}
proc SDL_RenderPresent*(r: SdlRenderer)                                       {.sdl.}
proc SDL_SetRenderDrawColor*(r: SdlRenderer, r2,g,b,a: uint8): cint           {.sdl.}
proc SDL_SetRenderDrawBlendMode*(r: SdlRenderer, mode: cint): cint            {.sdl.}
proc SDL_RenderFillRect*(r: SdlRenderer, rect: ptr SdlRect): cint             {.sdl.}
proc SDL_RenderDrawRect*(r: SdlRenderer, rect: ptr SdlRect): cint             {.sdl.}
proc SDL_RenderDrawLine*(r: SdlRenderer, x1,y1,x2,y2: cint): cint            {.sdl.}
proc SDL_RenderCopy*(r: SdlRenderer, t: SdlTexture,
                     src, dst: ptr SdlRect): cint                              {.sdl.}
proc SDL_RenderCopyEx*(r: SdlRenderer, t: SdlTexture,
                       src, dst: ptr SdlRect, angle: float64,
                       center: pointer, flip: cint): cint                      {.sdl.}
proc SDL_DestroyTexture*(t: SdlTexture)                                       {.sdl.}
proc SDL_CreateTextureFromSurface*(r: SdlRenderer, s: SdlSurface): SdlTexture {.sdl.}
proc SDL_FreeSurface*(s: SdlSurface)                                          {.sdl.}
proc SDL_PollEvent*(e: ptr SdlEvent): cint                                    {.sdl.}
proc SDL_GetTicks*(): uint32                                                  {.sdl.}
proc SDL_Delay*(ms: uint32)                                                   {.sdl.}
proc SDL_GetMouseState*(x, y: ptr cint): uint32                               {.sdl.}
proc SDL_SetWindowTitle*(w: SdlWindow, t: cstring)                            {.sdl.}
proc SDL_GetWindowSize*(w: SdlWindow, x, y: ptr cint)                         {.sdl.}
proc SDL_RenderSetClipRect*(r: SdlRenderer, rect: ptr SdlRect): cint          {.sdl.}
proc SDL_RenderGetClipRect*(r: SdlRenderer, rect: ptr SdlRect)                {.sdl.}
proc SDL_QueryTexture*(t: SdlTexture, fmt,acc: ptr cint,
                       w,h: ptr cint): cint                                    {.sdl.}
proc SDL_SetTextureAlphaMod*(t: SdlTexture, a: uint8): cint                   {.sdl.}
proc SDL_SetTextureColorMod*(t: SdlTexture, r,g,b: uint8): cint               {.sdl.}
proc SDL_SetTextureBlendMode*(t: SdlTexture, mode: cint): cint                {.sdl.}
proc SDL_StartTextInput*()                                                    {.sdl.}
proc SDL_StopTextInput*()                                                     {.sdl.}

# SDL2_ttf
proc TTF_Init*(): cint                                                        {.ttf.}
proc TTF_Quit*()                                                              {.ttf.}
proc TTF_OpenFont*(path: cstring, ptsize: cint): TtfFont                      {.ttf.}
proc TTF_CloseFont*(f: TtfFont)                                               {.ttf.}
proc TTF_RenderUTF8_Blended*(f: TtfFont, t: cstring, c: SdlColor): SdlSurface {.ttf.}
proc TTF_RenderUTF8_Blended_Wrapped*(f: TtfFont, t: cstring,
                                      c: SdlColor, w: uint32): SdlSurface     {.ttf.}
proc TTF_SizeUTF8*(f: TtfFont, t: cstring, w, h: ptr cint): cint             {.ttf.}
proc TTF_SetFontStyle*(f: TtfFont, style: cint)                               {.ttf.}
proc TTF_GetFontHeight*(f: TtfFont): cint                                     {.ttf.}

# ── DrawContext — toàn bộ draw calls đi qua đây ──────────────────────────────
type
  FontSet* = object
    xs*:    TtfFont   # 11px — muted labels
    sm*:    TtfFont   # 13px — body small
    md*:    TtfFont   # 16px — body
    lg*:    TtfFont   # 20px — subheading
    xl*:    TtfFont   # 28px — heading
    xxl*:   TtfFont   # 42px — hero / question text
    bold*:  TtfFont   # 18px bold
    bxl*:   TtfFont   # 32px bold

  DrawCtx* = ref object
    r*:       SdlRenderer
    w*:       SdlWindow
    fonts*:   FontSet
    theme*:   ThemeColors
    mouseX*:  int
    mouseY*:  int
    winW*:    int
    winH*:    int
    # Texture cache (path → SdlTexture)
    texCache*: seq[tuple[path: string, tex: SdlTexture]]

proc initFonts*(fontPath: string): FontSet =
  result.xs   = TTF_OpenFont(fontPath.cstring, 11)
  result.sm   = TTF_OpenFont(fontPath.cstring, 13)
  result.md   = TTF_OpenFont(fontPath.cstring, 16)
  result.lg   = TTF_OpenFont(fontPath.cstring, 20)
  result.xl   = TTF_OpenFont(fontPath.cstring, 28)
  result.xxl  = TTF_OpenFont(fontPath.cstring, 42)
  let boldPath = fontPath.replace(".ttf", "-Bold.ttf").replace(".otf", "-Bold.otf")
  let boldActual = if boldPath != fontPath: boldPath else: fontPath
  result.bold = TTF_OpenFont(boldActual.cstring, 18)
  result.bxl  = TTF_OpenFont(boldActual.cstring, 32)
  if result.bold == TtfFont(nil): result.bold = TTF_OpenFont(fontPath.cstring, 18)
  if result.bxl  == TtfFont(nil): result.bxl  = TTF_OpenFont(fontPath.cstring, 32)

proc closeFonts*(f: FontSet) =
  for fnt in [f.xs, f.sm, f.md, f.lg, f.xl, f.xxl, f.bold, f.bxl]:
    if fnt != TtfFont(nil): TTF_CloseFont(fnt)

# ── Color helpers ─────────────────────────────────────────────────────────────
proc toSdlColor*(c: Color): SdlColor =
  SdlColor(r: c.r, g: c.g, b: c.b, a: c.a)

proc withAlpha*(c: Color, a: uint8): Color =
  Color(r: c.r, g: c.g, b: c.b, a: a)

proc lerp*(a, b: Color, t: float): Color =
  let tt = clamp(t, 0.0, 1.0)
  Color(
    r: (a.r.float * (1-tt) + b.r.float * tt).uint8,
    g: (a.g.float * (1-tt) + b.g.float * tt).uint8,
    b: (a.b.float * (1-tt) + b.b.float * tt).uint8,
    a: (a.a.float * (1-tt) + b.a.float * tt).uint8,
  )

# ── Core draw calls ───────────────────────────────────────────────────────────

proc setColor*(ctx: DrawCtx, c: Color) {.inline.} =
  discard SDL_SetRenderDrawColor(ctx.r, c.r, c.g, c.b, c.a)

proc fillRect*(ctx: DrawCtx, x, y, w, h: int, c: Color) =
  ctx.setColor(c)
  var rect = SdlRect(x: x.cint, y: y.cint, w: w.cint, h: h.cint)
  discard SDL_RenderFillRect(ctx.r, addr rect)

proc drawRect*(ctx: DrawCtx, x, y, w, h: int, c: Color, thickness: int = 1) =
  ctx.setColor(c)
  for i in 0..<thickness:
    var rect = SdlRect(x: (x+i).cint, y: (y+i).cint,
                       w: (w-i*2).cint, h: (h-i*2).cint)
    discard SDL_RenderDrawRect(ctx.r, addr rect)

proc fillRoundedRect*(ctx: DrawCtx, x, y, w, h, radius: int, c: Color) =
  ## Rounded rectangle dùng nhiều fillRect (approximate)
  let r = min(radius, min(w, h) div 2)
  ctx.fillRect(x + r, y, w - r*2, h, c)
  ctx.fillRect(x, y + r, w, h - r*2, c)
  # Góc tròn (circles)
  for dy in 0..r:
    let dx = int(sqrt(float(r*r - dy*dy)))
    ctx.fillRect(x + r - dx, y + r - dy, dx, 1, c)
    ctx.fillRect(x + w - r, y + r - dy, dx, 1, c)
    ctx.fillRect(x + r - dx, y + h - r + dy - 1, dx, 1, c)
    ctx.fillRect(x + w - r, y + h - r + dy - 1, dx, 1, c)

proc drawLine*(ctx: DrawCtx, x1, y1, x2, y2: int, c: Color) =
  ctx.setColor(c)
  discard SDL_RenderDrawLine(ctx.r, x1.cint, y1.cint, x2.cint, y2.cint)

# ── Text rendering ────────────────────────────────────────────────────────────

proc measureText*(ctx: DrawCtx, text: string, font: TtfFont): tuple[w, h: int] =
  if font == TtfFont(nil) or text.len == 0: return (0, 0)
  var tw, th: cint
  discard TTF_SizeUTF8(font, text.cstring, addr tw, addr th)
  (tw.int, th.int)

proc drawText*(ctx: DrawCtx, text: string, x, y: int,
               font: TtfFont, color: Color,
               maxWidth: int = 0, alpha: uint8 = 255) =
  if font == TtfFont(nil) or text.len == 0: return
  let col = SdlColor(r: color.r, g: color.g, b: color.b, a: alpha)
  let surface = if maxWidth > 0:
    TTF_RenderUTF8_Blended_Wrapped(font, text.cstring, col, maxWidth.uint32)
  else:
    TTF_RenderUTF8_Blended(font, text.cstring, col)
  if surface == SdlSurface(nil): return
  defer: SDL_FreeSurface(surface)
  let texture = SDL_CreateTextureFromSurface(ctx.r, surface)
  if texture == SdlTexture(nil): return
  defer: SDL_DestroyTexture(texture)
  var tw, th: cint
  discard SDL_QueryTexture(texture, nil, nil, addr tw, addr th)
  discard SDL_SetTextureAlphaMod(texture, alpha)
  var dst = SdlRect(x: x.cint, y: y.cint, w: tw, h: th)
  discard SDL_RenderCopy(ctx.r, texture, nil, addr dst)

proc drawTextCentered*(ctx: DrawCtx, text: string,
                       cx, cy, maxW: int, font: TtfFont, color: Color,
                       alpha: uint8 = 255) =
  let (tw, _) = ctx.measureText(text, font)
  let x = cx - min(tw, maxW) div 2
  ctx.drawText(text, x, cy, font, color, maxW, alpha)

proc drawTextRight*(ctx: DrawCtx, text: string,
                    rx, y: int, font: TtfFont, color: Color) =
  let (tw, _) = ctx.measureText(text, font)
  ctx.drawText(text, rx - tw, y, font, color)

# ── Clipping ─────────────────────────────────────────────────────────────────

proc pushClip*(ctx: DrawCtx, x, y, w, h: int) =
  var rect = SdlRect(x: x.cint, y: y.cint, w: w.cint, h: h.cint)
  discard SDL_RenderSetClipRect(ctx.r, addr rect)

proc popClip*(ctx: DrawCtx) =
  discard SDL_RenderSetClipRect(ctx.r, nil)

# ── Texture/Image ─────────────────────────────────────────────────────────────

proc getTexture*(ctx: DrawCtx, path: string): SdlTexture =
  for entry in ctx.texCache:
    if entry.path == path: return entry.tex
  SdlTexture(nil)

proc drawImage*(ctx: DrawCtx, path: string, x, y, w, h: int, alpha: uint8 = 255) =
  let tex = ctx.getTexture(path)
  if tex == SdlTexture(nil): return
  discard SDL_SetTextureAlphaMod(tex, alpha)
  var dst = SdlRect(x: x.cint, y: y.cint, w: w.cint, h: h.cint)
  discard SDL_RenderCopy(ctx.r, tex, nil, addr dst)

# ── Progress bar ─────────────────────────────────────────────────────────────

proc drawProgressBar*(ctx: DrawCtx, x, y, w, h: int,
                      progress: float, bgColor, fillColor: Color,
                      radius: int = 4) =
  ctx.fillRoundedRect(x, y, w, h, radius, bgColor)
  let fw = max(0, int(w.float * clamp(progress, 0.0, 1.0)))
  if fw > 0:
    ctx.fillRoundedRect(x, y, fw, h, radius, fillColor)

# ── Shadow ────────────────────────────────────────────────────────────────────

proc drawShadow*(ctx: DrawCtx, x, y, w, h: int, blur: int = 8) =
  for i in 1..blur:
    let alpha = uint8(40 - i * 4)
    let expand = i
    ctx.fillRect(x - expand, y + expand, w + expand*2, h + expand*2,
                 Color(r:0, g:0, b:0, a:alpha))

# ── Hit testing ───────────────────────────────────────────────────────────────

proc isHovered*(ctx: DrawCtx, x, y, w, h: int): bool =
  ctx.mouseX >= x and ctx.mouseX < x + w and
  ctx.mouseY >= y and ctx.mouseY < y + h

proc isClicked*(ctx: DrawCtx, x, y, w, h: int, event: SdlEvent): bool =
  if event.kind == SDL_MOUSEBUTTONDOWN:
    # event.padding[8..11] = x, [12..15] = y cho SDL_MouseButtonEvent
    let ex = cast[ptr int32](unsafeAddr event.padding[8])[]
    let ey = cast[ptr int32](unsafeAddr event.padding[12])[]
    return ex >= x and ex < x + w and ey >= y and ey < y + h
  false

# ── Easing ────────────────────────────────────────────────────────────────────
proc easeOutCubic*(t: float): float =
  1.0 - pow(1.0 - t, 3.0)

proc easeInOutQuad*(t: float): float =
  if t < 0.5: 2.0 * t * t
  else: 1.0 - pow(-2.0 * t + 2.0, 2.0) / 2.0
