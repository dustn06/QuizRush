# =============================================================================
# install-vscode-extensions.ps1
# Cài tất cả extension cần thiết cho GameCardApp vào VS Code
# Chạy: PowerShell (không cần Admin)
# =============================================================================

$extensions = @(
    "ziglang.vscode-zig",        # Zig language support
    "kosz78.nim",                 # Nim language support
    "sumneko.lua",                # Lua LSP (LuaJIT aware)
    "ms-vscode.cpptools",         # C/C++ debugger (cppvsdbg)
    "usernamehw.errorlens",       # Inline error display
    "ms-vscode.hexeditor",        # Binary file viewer
    "tamasfe.even-better-toml",   # TOML
    "redhat.vscode-xml",          # XML validation cho .vcxproj
    "mikeburgh.xml-format"        # XML formatter
)

$code = Get-Command code -ErrorAction SilentlyContinue
if (-not $code) {
    # Thử path cố định
    $codePath = "$env:LOCALAPPDATA\Programs\Microsoft VS Code\bin\code.cmd"
    if (Test-Path $codePath) { $code = $codePath }
    else {
        Write-Host "VS Code không tìm thấy trong PATH. Vui lòng mở VS Code thủ công." -ForegroundColor Red
        exit 1
    }
}

Write-Host "Cài VS Code extensions cho GameCardApp..." -ForegroundColor Cyan
foreach ($ext in $extensions) {
    Write-Host "  → $ext" -ForegroundColor Gray
    & code --install-extension $ext --force 2>&1 | Out-Null
    Write-Host "    ✓" -ForegroundColor Green
}

Write-Host ""
Write-Host "Xong! Mở workspace:" -ForegroundColor Green
Write-Host "  code $((Split-Path -Parent $PSScriptRoot))" -ForegroundColor Yellow
