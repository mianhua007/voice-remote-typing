# ============================================================
#  语音输入 · 卸载
#  去掉开机自启、停掉本项目进程、删掉防火墙规则
#  注意：只结束本项目自己拉起的进程，不会误杀其他 AutoHotkey 脚本
# ============================================================
$ErrorActionPreference = 'Continue'

$root    = $PSScriptRoot
if (-not $root) { $root = Split-Path -Parent $MyInvocation.MyCommand.Path }
$port    = 8765
$portPath = Join-Path $root 'port.txt'
if (Test-Path -LiteralPath $portPath) {
    $t = (Get-Content -LiteralPath $portPath -Raw -ErrorAction SilentlyContinue)
    if ($t) { $t = $t.Trim() }
    $n = 0
    if ([int]::TryParse($t, [ref]$n) -and $n -ge 1024 -and $n -le 65535) { $port = $n }
}
$startup = [Environment]::GetFolderPath('Startup')
$vbsPath = Join-Path $startup '语音按钮.vbs'
$pidPath = Join-Path $root 'ahk.pid'

try { Clear-Host } catch {}
Write-Host ''
Write-Host '   正在卸载…' -ForegroundColor Yellow
Write-Host ''

# 1. 结束本项目拉起的 AutoHotkey（按 PID，不按进程名）
if (Test-Path -LiteralPath $pidPath) {
    $ahkPid = (Get-Content -LiteralPath $pidPath -Raw -ErrorAction SilentlyContinue)
    if ($ahkPid) {
        $ahkPid = $ahkPid.Trim()
        if ($ahkPid -match '^\d+$') {
            Stop-Process -Id $ahkPid -Force -ErrorAction SilentlyContinue
            Write-Host '[OK] 本项目的按键脚本已停止'
        }
    }
    Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
} else {
    Write-Host '  · 没有找到运行记录，跳过按键脚本' -ForegroundColor DarkGray
}

# 2. 停服务（按监听端口找，精确到本服务）
$p = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($p) {
    Stop-Process -Id $p.OwningProcess -Force -ErrorAction SilentlyContinue
    Write-Host '[OK] 服务进程已停止'
}

# 3. 自启
if (Test-Path -LiteralPath $vbsPath) {
    Remove-Item -LiteralPath $vbsPath -Force
    Write-Host '[OK] 开机自启已删除'
} else {
    Write-Host '  · 本来就没有开机自启' -ForegroundColor DarkGray
}

# 4. 防火墙
try {
    Get-NetFirewallRule -DisplayName ('语音输入 ' + $port) -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
    Write-Host '[OK] 防火墙规则已删除'
} catch {
    Write-Host '  · 防火墙规则没删掉（可能需要管理员权限），不影响使用' -ForegroundColor DarkGray
}

Write-Host ''
Write-Host '   卸载完成。项目文件夹可以自己删掉。' -ForegroundColor Gray
Write-Host ''
if ($MyInvocation.InvocationName -ne '.') { Read-Host '  按回车关闭' }
