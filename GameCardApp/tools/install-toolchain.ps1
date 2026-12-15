# =============================================================================
# install-toolchain.ps1 — Cài toàn bộ toolchain cho GameCardApp v2
# Zig 0.13 · Nim 2.2 · LuaJIT 2.1 · SDL2 2.30 · SDL2_ttf · SQLite3
# Chạy: PowerShell (không cần Administrator)
# =============================================================================
param([switch]$SkipNim, [switch]$SkipZig, [switch]$Force)

$ErrorActionPreference = "Stop"
$ProgressPreference    = "SilentlyContinue"

$ROOT  = Split-Path -Parent $PSScriptRoot
$TOOLS = "$ROOT\tools"
$BIN   = "$TOOLS\bin"
New-Item -ItemType Directory -Force -Path $BIN | Out-Null

function Log($msg)  { Write-Host "[INSTALL] $msg" -ForegroundColor Cyan }
function Ok($msg)   { Write-Host "[  OK   ] $msg" -ForegroundColor Green }
function Warn($msg) { Write-Host "[ WARN  ] $msg" -ForegroundColor Yellow }
function Download($url, $dest) {
    if (-not (Test-Path $dest) -or $Force) {
        Log "Downloading $(Split-Path $url -Leaf)..."
        Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing
    } else { Ok "Already downloaded: $(Split-Path $dest -Leaf)" }
}

# ── 1. Zig 0.13.0 ─────────────────────────────────────────────────────────────
if (-not $SkipZig) {
    $ZIG_VER = "0.13.0"
    $ZIG_DIR = "$TOOLS\zig-$ZIG_VER"
    $ZIG_URL = "https://ziglang.org/download/$ZIG_VER/zig-windows-x86_64-$ZIG_VER.zip"
    if (-not (Test-Path "$ZIG_DIR\zig.exe") -or $Force) {
        Download $ZIG_URL "$TOOLS\zig.zip"
        Expand-Archive "$TOOLS\zig.zip" $TOOLS -Force
        Rename-Item "$TOOLS\zig-windows-x86_64-$ZIG_VER" $ZIG_DIR -ErrorAction SilentlyContinue
        Remove-Item "$TOOLS\zig.zip" -ErrorAction SilentlyContinue
        Ok "Zig $ZIG_VER installed"
    } else { Ok "Zig $ZIG_VER already present" }
    Copy-Item "$ZIG_DIR\zig.exe" "$BIN\zig.exe" -Force
}

# ── 2. Nim 2.2 via choosenim ───────────────────────────────────────────────────
if (-not $SkipNim) {
    $CN = "$TOOLS\choosenim.exe"
    if (-not (Test-Path $CN)) {
        Download "https://github.com/dom96/choosenim/releases/download/v0.8.4/choosenim-0.8.4_windows_amd64.exe" $CN
    }
    $env:CHOOSENIM_NO_ANALYTICS = "1"
    $env:CHOOSENIM_INSTALL_DIR  = "$TOOLS\nim"
    & $CN "2.2.0" --yes --nimbleDir "$TOOLS\nimble" 2>&1 | Out-Null
    Ok "Nim 2.2.0 installed"
}

# ── 3. LuaJIT 2.1 ─────────────────────────────────────────────────────────────
$LJ_DIR = "$TOOLS\luajit"
New-Item -ItemType Directory -Force -Path $LJ_DIR | Out-Null
if (-not (Test-Path "$LJ_DIR\lua51.dll") -or $Force) {
    Download "https://github.com/WheretIB/LuaJIT-prebuilt/releases/download/v2.1.0-beta3/LuaJIT-Windows-x64.zip" "$TOOLS\luajit.zip"
    Expand-Archive "$TOOLS\luajit.zip" $LJ_DIR -Force
    Remove-Item "$TOOLS\luajit.zip" -ErrorAction SilentlyContinue
    Ok "LuaJIT extracted"
} else { Ok "LuaJIT already present" }

# ── 4. SDL2 2.30 ──────────────────────────────────────────────────────────────
$SDL_DIR = "$TOOLS\sdl2"
if (-not (Test-Path "$SDL_DIR\lib\x64\SDL2.lib") -or $Force) {
    Download "https://github.com/libsdl-org/SDL/releases/download/release-2.30.3/SDL2-devel-2.30.3-VC.zip" "$TOOLS\sdl2.zip"
    Expand-Archive "$TOOLS\sdl2.zip" $TOOLS -Force
    if (Test-Path "$TOOLS\SDL2-2.30.3") {
        if (Test-Path $SDL_DIR) { Remove-Item $SDL_DIR -Recurse -Force }
        Rename-Item "$TOOLS\SDL2-2.30.3" $SDL_DIR
    }
    Remove-Item "$TOOLS\sdl2.zip" -ErrorAction SilentlyContinue
    Ok "SDL2 2.30 extracted"
} else { Ok "SDL2 already present" }

# SDL2.dll runtime → zig-out/bin
New-Item -ItemType Directory -Force -Path "$ROOT\zig-out\bin" | Out-Null
$sdlRuntime = "$SDL_DIR\lib\x64\SDL2.dll"
if (Test-Path $sdlRuntime) {
    Copy-Item $sdlRuntime "$ROOT\zig-out\bin\SDL2.dll" -Force
    Ok "SDL2.dll copied to zig-out/bin"
}

# ── 5. SDL2_ttf (font rendering) ───────────────────────────────────────────────
$TTF_DIR = "$TOOLS\sdl2_ttf"
if (-not (Test-Path "$TTF_DIR\lib\x64\SDL2_ttf.lib") -or $Force) {
    Download "https://github.com/libsdl-org/SDL_ttf/releases/download/release-2.22.0/SDL2_ttf-devel-2.22.0-VC.zip" "$TOOLS\sdl2ttf.zip"
    Expand-Archive "$TOOLS\sdl2ttf.zip" $TOOLS -Force
    if (Test-Path "$TOOLS\SDL2_ttf-2.22.0") {
        if (Test-Path $TTF_DIR) { Remove-Item $TTF_DIR -Recurse -Force }
        Rename-Item "$TOOLS\SDL2_ttf-2.22.0" $TTF_DIR
    }
    Remove-Item "$TOOLS\sdl2ttf.zip" -ErrorAction SilentlyContinue
    Ok "SDL2_ttf extracted"
} else { Ok "SDL2_ttf already present" }

$ttfRuntime = "$TTF_DIR\lib\x64\SDL2_ttf.dll"
if (Test-Path $ttfRuntime) {
    Get-ChildItem "$TTF_DIR\lib\x64" -Filter "*.dll" -File |
        ForEach-Object { Copy-Item $_.FullName "$ROOT\zig-out\bin" -Force }
    Ok "SDL2_ttf runtime DLLs copied"
}

# Copy luajit DLL
$luaRuntime = "$LJ_DIR\lua51.dll"
if (-not (Test-Path $luaRuntime)) {
    $luaRuntime = Get-ChildItem $LJ_DIR -Recurse -Filter "lua51.dll" -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
}
if ($luaRuntime -and (Test-Path $luaRuntime)) {
    Copy-Item $luaRuntime "$ROOT\zig-out\bin\lua51.dll" -Force
    Ok "lua51.dll copied"
}

# ── 6. SQLite3 (amalgamation) ──────────────────────────────────────────────────
$SQLITE_DIR = "$TOOLS\sqlite3"
New-Item -ItemType Directory -Force -Path $SQLITE_DIR | Out-Null
if (-not (Test-Path "$SQLITE_DIR\sqlite3.h") -or $Force) {
    Download "https://www.sqlite.org/2024/sqlite-amalgamation-3460100.zip" "$TOOLS\sqlite.zip"
    Expand-Archive "$TOOLS\sqlite.zip" $SQLITE_DIR -Force
    # Flatten
    Get-ChildItem $SQLITE_DIR -Recurse -File | ForEach-Object {
        Move-Item $_.FullName $SQLITE_DIR -Force -ErrorAction SilentlyContinue
    }
    Remove-Item "$TOOLS\sqlite.zip" -ErrorAction SilentlyContinue
    Ok "SQLite3 amalgamation extracted"
}

if (-not (Test-Path "$SQLITE_DIR\sqlite3.lib") -or $Force) {
    # Compile sqlite3.c → sqlite3.lib when run from a Visual Studio developer shell.
    $cl = Get-Command cl -ErrorAction SilentlyContinue
    $libTool = Get-Command lib -ErrorAction SilentlyContinue
    if ($cl -and $libTool) {
        Log "Compiling sqlite3 with MSVC..."
        Push-Location $SQLITE_DIR
        try {
            & $cl.Source /c /O2 /nologo sqlite3.c /Fosqlite3.obj
            if ($LASTEXITCODE -ne 0) { throw "sqlite3.c compilation failed" }
            & $libTool.Source /nologo /OUT:sqlite3.lib sqlite3.obj
            if ($LASTEXITCODE -ne 0) { throw "sqlite3.lib creation failed" }
        } finally {
            Pop-Location
        }
        Ok "sqlite3.lib compiled"
    } else {
        Warn "MSVC not found in PATH — sqlite3.lib not compiled. Run from Developer PowerShell or provide SQLite development files."
    }
} else { Ok "SQLite3 already present" }

# ── STB headers required by the Zig asset module ──────────────────────────────
$VENDOR = "$ROOT\core-zig\vendor"
New-Item -ItemType Directory -Force -Path $VENDOR | Out-Null
Download "https://raw.githubusercontent.com/nothings/stb/master/stb_image.h" "$VENDOR\stb_image.h"
Download "https://raw.githubusercontent.com/nothings/stb/master/stb_image_write.h" "$VENDOR\stb_image_write.h"

# ── 7. Download a free font (Noto Sans) ───────────────────────────────────────
$FONT_DIR = "$ROOT\assets\fonts"
New-Item -ItemType Directory -Force -Path $FONT_DIR | Out-Null
if (-not (Test-Path "$FONT_DIR\NotoSans-Regular.ttf") -or $Force) {
    Download "https://github.com/google/fonts/raw/main/ofl/notosans/NotoSans%5Bwdth%2Cwght%5D.ttf" "$FONT_DIR\NotoSans-Regular.ttf"
    Ok "NotoSans font downloaded"
} else { Ok "Font already present" }

# ── 8. Nimble packages ────────────────────────────────────────────────────────
$nimble = "$TOOLS\nim\toolchains\nim-2.2.0\bin\nimble.exe"
if (-not (Test-Path $nimble)) {
    $nimbleCommand = Get-Command nimble -ErrorAction SilentlyContinue
    $nimble = if ($nimbleCommand) { $nimbleCommand.Source } else { $null }
}
if ($nimble) {
    Log "Installing Nimble packages..."
    foreach ($pkg in @("sdl2", "zippy")) {
        & $nimble install $pkg --accept --nimbleDir:"$TOOLS\nimble" 2>&1 | Out-Null
        Ok "nimble: $pkg"
    }
}

# ── 9. Configure Nim compiler paths from the installed Visual Studio ──────────
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
$vsInstall = if (Test-Path $vswhere) {
    & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
}
$VS_ROOT = if ($vsInstall) { $vsInstall.Trim() }
$msvcDir = if ($VS_ROOT) {
    Get-ChildItem "$VS_ROOT\VC\Tools\MSVC" -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
}
$sdkInclude = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\Include" -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1
$sdkLib = if ($sdkInclude) { Join-Path $sdkInclude.FullName "Lib" }
$nimCfgDir = "$TOOLS\nim\toolchains\nim-2.2.0\config"
if (-not (Test-Path $nimCfgDir)) { New-Item -ItemType Directory -Force -Path $nimCfgDir | Out-Null }

$nimCfg = if ($VS_ROOT -and $msvcDir -and $sdkInclude -and (Test-Path "$sdkLib\ucrt\x64")) {
@"
# Nim compiler config — tự động tạo bởi install-toolchain.ps1

@if vcc:
  vcc.exe = r"$($msvcDir.FullName)\bin\Hostx64\x64\cl.exe"
  vcc.linkerexe = r"$($msvcDir.FullName)\bin\Hostx64\x64\link.exe"
  vcc.options.always = "/nologo /EHsc"
  passC = "/I\"$($msvcDir.FullName)\include\""
  passC = "/I\"$($sdkInclude.FullName)\ucrt\""
  passC = "/I\"$($sdkInclude.FullName)\um\""
  passL = "/LIBPATH:\"$($msvcDir.FullName)\lib\x64\""
  passL = "/LIBPATH:\"$sdkLib\ucrt\x64\""
  passL = "/LIBPATH:\"$sdkLib\um\x64\""
  passL = "/LIBPATH:\"$TOOLS\sdl2\lib\x64\""
  passL = "/LIBPATH:\"$TOOLS\sdl2_ttf\lib\x64\""
  passL = "/LIBPATH:\"$TOOLS\sqlite3\""
@end

@if not vcc:
  # MinGW / GCC fallback paths
  passL = "-L\"$TOOLS\sdl2\lib\x64\""
  passL = "-L\"$TOOLS\sdl2_ttf\lib\x64\""
@end
"@
}
if ($nimCfg) {
    Set-Content "$nimCfgDir\nim.cfg" $nimCfg -Encoding UTF8
    Ok "Nim compiler config written"
} else {
    Warn "Visual Studio C++ Build Tools or Windows SDK not found; configure a C compiler before building."
}

# ── 10. Update PATH ───────────────────────────────────────────────────────────
$ZIG_DIR2 = "$TOOLS\zig-0.13.0"
$NIM_BIN  = "$TOOLS\nim\toolchains\nim-2.2.0\bin"
$pathAdd  = @($ZIG_DIR2, $NIM_BIN, $BIN) | Where-Object { Test-Path $_ }
$curPath  = [Environment]::GetEnvironmentVariable("PATH", "User")
foreach ($p in $pathAdd) {
    if ($curPath -notlike "*$p*") { $curPath = "$p;$curPath" }
}
[Environment]::SetEnvironmentVariable("PATH", $curPath, "User")
$env:PATH = ($pathAdd -join ";") + ";$env:PATH"
Ok "PATH updated"

# ── Summary ───────────────────────────────────────────────────────────────────
Write-Host ""
Write-Host "════════════════════════════════════════" -ForegroundColor Magenta
Write-Host "  Toolchain installation complete!" -ForegroundColor Magenta
Write-Host "════════════════════════════════════════" -ForegroundColor Magenta
Write-Host ""
try { $v = & "$ZIG_DIR2\zig.exe" version; Ok "zig $v" } catch { Warn "zig not in PATH yet — open new terminal" }
try { $v = & "$NIM_BIN\nim.exe" --version 2>&1 | Select-Object -First 1; Ok $v } catch { Warn "nim not in PATH yet" }
Write-Host ""
Write-Host "Bước tiếp theo:" -ForegroundColor Yellow
Write-Host "  1. Mở PowerShell mới (để PATH có hiệu lực)"
Write-Host "  2. cd <đường-dẫn>\QuizRush\GameCardApp"
Write-Host "  3. .\tools\build-and-run.ps1"
