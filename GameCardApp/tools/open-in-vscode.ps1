# =============================================================================
# open-in-vscode.ps1 — Mở GameCardApp trong VS Code và cài extension
# =============================================================================

$codeExe = "$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe"
$workspace = Split-Path -Parent $PSScriptRoot

if (-not (Test-Path $codeExe)) {
    $codeCommand = Get-Command code -ErrorAction SilentlyContinue
    if ($codeCommand) { $codeExe = $codeCommand.Source }
}
if (-not $codeExe) {
    Write-Host "VS Code không tìm thấy." -ForegroundColor Red
    exit 1
}

# Cài extensions nếu chưa có
$extDir = "$env:USERPROFILE\.vscode\extensions"
$needInstall = @(
    @{id="ziglang.vscode-zig";     folder="ziglang.vscode-zig*"},
    @{id="kosz78.nim";              folder="kosz78.nim*"},
    @{id="sumneko.lua";             folder="sumneko.lua*"},
    @{id="ms-vscode.cpptools";      folder="ms-vscode.cpptools*"},
    @{id="usernamehw.errorlens";    folder="usernamehw.errorlens*"}
)

foreach ($ext in $needInstall) {
    $installed = Get-ChildItem $extDir -Filter $ext.folder -ErrorAction SilentlyContinue
    if (-not $installed) {
        Write-Host "Cài extension: $($ext.id)" -ForegroundColor Cyan
        & code --install-extension $ext.id --force 2>&1 | Out-Null
    } else {
        Write-Host "✓ Đã có: $($ext.id)" -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "Mở VS Code..." -ForegroundColor Green
Start-Process $codeExe -ArgumentList $workspace

Write-Host ""
Write-Host "Phím tắt trong VS Code:" -ForegroundColor Yellow
Write-Host "  Ctrl+Shift+B  → Build All (zig build)"
Write-Host "  F5            → Build + Chạy debug"
Write-Host "  Ctrl+Shift+P → 'Tasks: Run Task' → chọn task"
