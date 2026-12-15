# =============================================================================
# build-and-run.ps1 — Script build + chạy GameCardApp đầy đủ
# Thứ tự: Zig core DLL → copy DLL → Nim exe → Run
# =============================================================================
param(
    [string]$Mode = "debug",   # "debug" hoặc "release"
    [switch]$RunOnly,
    [switch]$CoreOnly
)

$ErrorActionPreference = "Stop"
$ROOT = "C:\Users\thai\GameCardApp"
Set-Location $ROOT

function Log($msg)  { Write-Host "[BUILD] $msg" -ForegroundColor Cyan }
function Ok($msg)   { Write-Host "[  OK ] $msg" -ForegroundColor Green }
function Fail($msg) { Write-Host "[ ERR ] $msg" -ForegroundColor Red; exit 1 }

# ── Kiểm tra toolchain ────────────────────────────────────────────────────────
Log "Checking toolchain..."
$zig = Get-Command zig -ErrorAction SilentlyContinue
$nim = Get-Command nim -ErrorAction SilentlyContinue
if (-not $zig) { Fail "Zig not found. Run: .\tools\install-toolchain.ps1" }
if (-not $nim -and -not $RunOnly) { Fail "Nim not found. Run: .\tools\install-toolchain.ps1" }
Ok "zig $(zig version)  |  nim $(nim --version 2>&1 | Select-Object -First 1)"

# ── SDL2 DLL check ────────────────────────────────────────────────────────────
$sdlDll = "zig-out\bin\SDL2.dll"
if (-not (Test-Path $sdlDll)) {
    Log "Looking for SDL2.dll..."
    $found = Get-ChildItem "$ROOT\tools" -Recurse -Filter "SDL2.dll" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -like "*x64*" } | Select-Object -First 1
    if ($found) {
        New-Item -ItemType Directory -Force -Path "zig-out\bin" | Out-Null
        Copy-Item $found.FullName "zig-out\bin\SDL2.dll" -Force
        Ok "SDL2.dll copied"
    } else {
        Write-Host "[ WARN ] SDL2.dll not found in tools\. Download SDL2 runtime and place in zig-out\bin\" -ForegroundColor Yellow
    }
}

# LuaJIT DLL
$luaDll = "zig-out\bin\lua51.dll"
if (-not (Test-Path $luaDll)) {
    $found = Get-ChildItem "$ROOT\tools" -Recurse -Filter "lua51.dll" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($found) { Copy-Item $found.FullName $luaDll -Force; Ok "lua51.dll copied" }
}

if ($RunOnly) {
    $exe = if ($Mode -eq "release") "zig-out\bin\gamecard.exe" else "zig-out\bin\gamecard_debug.exe"
    if (-not (Test-Path $exe)) { Fail "Exe not found: $exe  — Run without -RunOnly first" }
    Log "Launching $exe..."
    Set-Location "zig-out\bin"
    & ".\$(Split-Path $exe -Leaf)"
    exit
}

# ── Step 1: Build Zig core DLL ────────────────────────────────────────────────
if (-not $RunOnly) {
    Log "Building Zig core library..."
    $zigResult = & zig build core 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host $zigResult; Fail "Zig build failed"
    }
    Ok "gamecard_core.dll built"

    # Copy DLL cho Nim linker và runtime
    New-Item -ItemType Directory -Force -Path "zig-out\bin" | Out-Null
    Copy-Item "zig-out\lib\gamecard_core.dll" "zig-out\bin\gamecard_core.dll" -Force -ErrorAction SilentlyContinue
    Copy-Item "zig-out\lib\gamecard_core.dll" "app-nim\gamecard_core.dll"     -Force -ErrorAction SilentlyContinue
    Ok "DLL copied to output dirs"
}

if ($CoreOnly) { Ok "Core built. Done."; exit }

# ── Step 2: Build Nim executable ──────────────────────────────────────────────
Log "Building Nim application ($Mode)..."

$nimFlags = @(
    "c",
    "--mm:orc",
    "--threads:on",
    "--path:app-nim/src",
    "--passL:-Lapp-nim",
    "--passL:-lgamecard_core"
)

if ($Mode -eq "release") {
    $nimFlags += @("--opt:speed", "--define:release", "--out:zig-out/bin/gamecard.exe")
} else {
    $nimFlags += @(
        "--opt:none", "--debugger:native",
        "--stackTrace:on", "--lineTrace:on",
        "--out:zig-out/bin/gamecard_debug.exe"
    )
}

$nimFlags += "app-nim/src/main.nim"

$nimResult = & nim @nimFlags 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host ($nimResult | Out-String); Fail "Nim build failed"
}
Ok "Nim build complete"

# ── Step 3: Run ───────────────────────────────────────────────────────────────
$exe = if ($Mode -eq "release") "gamecard.exe" else "gamecard_debug.exe"
Log "Starting $exe..."
Write-Host ""
Write-Host "════════════════════════════════════════" -ForegroundColor Magenta
Write-Host "  GameCardApp — Quiz Platform" -ForegroundColor Magenta
Write-Host "  Mode: $Mode" -ForegroundColor Magenta
Write-Host "════════════════════════════════════════" -ForegroundColor Magenta
Write-Host ""

Set-Location "$ROOT\zig-out\bin"
& ".\$exe"
