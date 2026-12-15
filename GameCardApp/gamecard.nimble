# GameCardApp — Nimble project file
version       = "2.0.0"
author        = "GameCardApp"
description   = "Trình quản lý bộ câu hỏi/thẻ sự kiện — Zig+Nim+Lua"
license       = "MIT"
srcDir        = "app-nim/src"
bin           = @["main"]

requires "nim >= 2.0.0"
requires "sdl2 >= 2.0.5"

# Build flags chung
switch("path",        "app-nim/src")
switch("mm",          "orc")
switch("threads",     "on")
switch("nimcache",    "zig-out/nimcache")

# Thư mục chứa gamecard_core.dll / libgamecard_core.so
switch("passL", "-Lapp-nim")
switch("passL", "-lgamecard_core")

when defined(release):
  switch("opt",    "speed")
  switch("define", "release")
  switch("out",    "zig-out/bin/gamecard.exe")
else:
  switch("opt",        "none")
  switch("debugger",   "native")
  switch("stackTrace", "on")
  switch("lineTrace",  "on")
  switch("out",        "zig-out/bin/gamecard_debug.exe")

task build_core, "Build Zig core DLL before Nim":
  exec "zig build core"

task run, "Build and run GameCardApp":
  exec "zig build core"
  exec "nim c --opt:speed --mm:orc --threads:on --path:app-nim/src " &
       "--passL:\"-Lapp-nim -lgamecard_core\" " &
       "--out:zig-out/bin/gamecard.exe app-nim/src/main.nim"
  exec ".\\zig-out\\bin\\gamecard.exe"
