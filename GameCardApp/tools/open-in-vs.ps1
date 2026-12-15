# =============================================================================
# open-in-vs.ps1 — Mở GameCardApp trong Visual Studio 18 Insiders
# =============================================================================

$folder  = Split-Path -Parent $PSScriptRoot
$sln     = Join-Path $folder "GameCardApp.sln"
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
$vsInstall = if (Test-Path $vswhere) {
    & $vswhere -latest -products '*' -property installationPath
}
$devenv = if ($vsInstall) {
    Join-Path $vsInstall.Trim() "Common7\IDE\devenv.exe"
}
if (-not (Test-Path $devenv)) {
    $devenvCommand = Get-Command devenv -ErrorAction SilentlyContinue
    if ($devenvCommand) { $devenv = $devenvCommand.Source }
}

if (-not (Test-Path $devenv)) {
    Write-Host "Không tìm thấy Visual Studio. Cài Visual Studio hoặc thêm devenv.exe vào PATH." -ForegroundColor Red
    exit 1
}

Write-Host "Chọn chế độ mở:" -ForegroundColor Cyan
Write-Host "  1) Mở Solution (.sln) — có build Zig + Nim qua MSBuild"
Write-Host "  2) Mở Folder — dùng tasks.vs.json để build"
Write-Host ""
$choice = Read-Host "Nhập 1 hoặc 2 (mặc định: 1)"

if ($choice -eq "2") {
    Write-Host "Mở thư mục trong Visual Studio..." -ForegroundColor Green
    Start-Process $devenv -ArgumentList $folder
} else {
    Write-Host "Mở Solution file..." -ForegroundColor Green
    Start-Process $devenv -ArgumentList $sln
}

Write-Host ""
Write-Host "Sau khi VS mở:" -ForegroundColor Yellow
Write-Host "  Build > Build Solution  (Ctrl+Shift+B)"
Write-Host "  Chọn Debug|x64 → Nim+gcc debug"
Write-Host "  Chọn Release|x64 → Nim+MSVC (cl.exe)"
Write-Host "  F5 để build + chạy"
