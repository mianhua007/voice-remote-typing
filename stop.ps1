# 只结束本项目自己的进程，不会误杀其他 AutoHotkey 脚本
$root    = $PSScriptRoot
$port    = 8765
$pidPath = Join-Path $root 'ahk.pid'

# 1. 按键脚本（按 PID）
if (Test-Path -LiteralPath $pidPath) {
    $a = (Get-Content -LiteralPath $pidPath -Raw -ErrorAction SilentlyContinue)
    if ($a) {
        $a = $a.Trim()
        if ($a -match '^\d+$') {
            if (Get-Process -Id $a -ErrorAction SilentlyContinue) {
                Stop-Process -Id $a -Force -ErrorAction SilentlyContinue
                Write-Host '[OK] 按键脚本已停止'
            }
        }
    }
    Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
}

# 2. 服务（按端口找，精确到本服务）
$c = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($c) {
    Stop-Process -Id $c.OwningProcess -Force -ErrorAction SilentlyContinue
    Write-Host '[OK] 服务已停止'
}

Write-Host ''
Write-Host '语音按钮已关闭（只结束了本项目的进程）。'
Write-Host ''
