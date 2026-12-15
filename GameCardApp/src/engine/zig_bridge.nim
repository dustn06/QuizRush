# =============================================================================
# zig_bridge.nim — FFI bindings sang Zig core library
# Dùng {.importc, cdecl.} để gọi hàm C-ABI export từ gamecard_core.lib
# =============================================================================

{.pragma: zigcore, importc, cdecl, dynlib: "gamecard_core".}

# ── File I/O ─────────────────────────────────────────────────────────────────

proc coreReadFile*(path: cstring): cstring
  {.zigcore, importc: "core_read_file".}
  ## Đọc file text. Caller phải gọi coreFreeString sau.

proc coreWriteFile*(path: cstring, content: cstring): cint
  {.zigcore, importc: "core_write_file".}
  ## Ghi file an toàn (atomic). Trả 0 nếu OK.

proc coreFreeString*(p: cstring)
  {.zigcore, importc: "core_free_string".}
  ## Giải phóng chuỗi do Zig cấp phát.

# ── QR Code ──────────────────────────────────────────────────────────────────

proc coreGenQrPng*(text: cstring, outPath: cstring, sizePx: cint): cint
  {.zigcore, importc: "core_gen_qr_png".}
  ## Sinh QR PNG. Trả 0 nếu OK.

# ── Database ─────────────────────────────────────────────────────────────────

proc coreDbOpen*(path: cstring): pointer
  {.zigcore, importc: "core_db_open".}

proc coreDbClose*(handle: pointer)
  {.zigcore, importc: "core_db_close".}

proc coreDbQuery*(handle: pointer, sql: cstring): cstring
  {.zigcore, importc: "core_db_query".}
  ## Trả JSON string. Caller phải coreFreeString sau.

# ── Validation ───────────────────────────────────────────────────────────────

proc coreValidateDeck*(jsonPath: cstring): cstring
  {.zigcore, importc: "core_validate_deck".}
  ## Trả nil nếu valid, hoặc chuỗi mô tả lỗi.

# ─────────────────────────────────────────────────────────────────────────────
# Nim-side convenience wrappers
# ─────────────────────────────────────────────────────────────────────────────
import std/[strutils]

proc readFileZ*(path: string): string =
  let raw = coreReadFile(path.cstring)
  if raw == nil: return ""
  result = $raw
  coreFreeString(raw)

proc writeFileZ*(path: string, content: string): bool =
  coreWriteFile(path.cstring, content.cstring) == 0

proc validateDeckZ*(jsonPath: string): string =
  ## Trả chuỗi lỗi rỗng nếu valid.
  let raw = coreValidateDeck(jsonPath.cstring)
  if raw == nil: return ""
  result = $raw
  coreFreeString(raw)

proc genQrPng*(text: string, outPath: string, sizePx: int = 256): bool =
  coreGenQrPng(text.cstring, outPath.cstring, sizePx.cint) == 0
