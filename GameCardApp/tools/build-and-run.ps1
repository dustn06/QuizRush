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
$ROOT = Split-Path -Parent $PSScriptRoot
$OUT = Join-Path $ROOT "zig-out\bin"
Set-Location $ROOT

function Log($msg)  { Write-Host "[BUILD] $msg" -ForegroundColor Cyan }
function Ok($msg)   { Write-Host "[  OK ] $msg" -ForegroundColor Green }
function Fail($msg) { Write-Host "[ ERR ] $msg" -ForegroundColor Red; exit 1 }

# ── Kiểm tra toolchain ────────────────────────────────────────────────────────
if (-not $RunOnly) {
    Log "Checking toolchain..."
    $zig = Get-Command zig -ErrorAction SilentlyContinue
    $nim = Get-Command nim -ErrorAction SilentlyContinue
    if (-not $zig) { Fail "Zig not found. Run: .\tools\install-toolchain.ps1" }
    if (-not $nim) { Fail "Nim not found. Run: .\tools\install-toolchain.ps1" }
    Ok "zig $(zig version)  |  nim $(nim --version 2>&1 | Select-Object -First 1)"
}

New-Item -ItemType Directory -Force -Path $OUT | Out-Null

function Copy-RuntimeDll([string]$Name) {
    $destination = Join-Path $OUT $Name
    if (Test-Path $destination) { return }

    $found = Get-ChildItem (Join-Path $ROOT "tools") -Recurse -File -Filter $Name -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $found) { Fail "$Name not found. Run: .\tools\install-toolchain.ps1" }
    Copy-Item $found.FullName $destination -Force
    Ok "$Name copied"
}

Copy-RuntimeDll "SDL2.dll"
Copy-RuntimeDll "SDL2_ttf.dll"
Copy-RuntimeDll "lua51.dll"

if ($RunOnly) {
    $exe = if ($Mode -eq "release") "gamecard.exe" else "gamecard_debug.exe"
    $exePath = Join-Path $OUT $exe
    if (-not (Test-Path $exePath)) { Fail "Exe not found: $exePath — Run without -RunOnly first" }
    Log "Launching $exe..."
    & $exePath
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

    $coreDll = Get-ChildItem (Join-Path $ROOT "zig-out") -Recurse -File -Filter "gamecard_core.dll" |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $coreDll) { Fail "Zig build succeeded but gamecard_core.dll was not found under zig-out\" }
    $outputDll = Join-Path $OUT "gamecard_core.dll"
    if ($coreDll.FullName -ne $outputDll) {
        Copy-Item $coreDll.FullName $outputDll -Force
    }
    Ok "gamecard_core.dll installed to zig-out/bin"
}

if ($CoreOnly) { Ok "Core built. Done."; exit }

# ── Step 2: Build Nim executable ──────────────────────────────────────────────
Log "Building Nim application ($Mode)..."

$nimFlags = @(
    "c",
    "--mm:orc",
    "--threads:on",
    "--path:app-nim"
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

& (Join-Path $OUT $exe)
