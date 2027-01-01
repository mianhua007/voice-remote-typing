# ============================================================
#  语音输入 · 卸载
#  去掉开机自启、停掉服务、删掉防火墙规则
# ============================================================
$ErrorActionPreference = 'Continue'

$port    = 8765
$startup = [Environment]::GetFolderPath('Startup')
$vbsPath = Join-Path $startup '语音按钮.vbs'

Clear-Host
Write-Host ''
Write-Host '   正在卸载…' -ForegroundColor Yellow
Write-Host ''

# 1. 停服务
$p = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($p) {
    Stop-Process -Id $p.OwningProcess -Force -ErrorAction SilentlyContinue
    Write-Host '   √ 服务进程已停止' -ForegroundColor Green
}
Get-Process AutoHotkey64 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Write-Host '   √ AutoHotkey 脚本已停止' -ForegroundColor Green

# 2. 自启
if (Test-Path -LiteralPath $vbsPath) {
    Remove-Item -LiteralPath $vbsPath -Force
    Write-Host '   √ 开机自启已删除' -ForegroundColor Green
} else {
    Write-Host '   · 本来就没有开机自启' -ForegroundColor DarkGray
}

# 3. 防火墙
try {
    Get-NetFirewallRule -DisplayName '语音输入 8765' -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
    Write-Host '   √ 防火墙规则已删除' -ForegroundColor Green
} catch {
    Write-Host '   · 防火墙规则没删掉（可能需要管理员权限），不影响使用' -ForegroundColor DarkGray
}

Write-Host ''
Write-Host '   卸载完成。项目文件夹可以自己删掉。' -ForegroundColor Gray
Write-Host ''
if ($MyInvocation.InvocationName -ne '.') { Read-Host '  按回车关闭' }
