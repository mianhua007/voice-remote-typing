# ============================================================
#  语音输入 · 一键安装配置
#  做三件事：装依赖检查 / 放开机自启 / 放行防火墙
# ============================================================
param([switch]$Quiet)
$ErrorActionPreference = 'Stop'

$root    = $PSScriptRoot
if (-not $root) { $root = Split-Path -Parent $MyInvocation.MyCommand.Path }

# 端口以 port.txt 为准；没有就随机挑一个空闲端口写进去，之后一直用它
$portPath = Join-Path $root 'port.txt'
$port = 0
if (Test-Path -LiteralPath $portPath) {
    $t = (Get-Content -LiteralPath $portPath -Raw -ErrorAction SilentlyContinue)
    if ($t) { $t = $t.Trim() }
    $n = 0
    if ([int]::TryParse($t, [ref]$n) -and $n -ge 1024 -and $n -le 65535) { $port = $n }
}
if (-not $port) {
    $rand = New-Object System.Random
    for ($i = 0; $i -lt 50; $i++) {
        $cand = $rand.Next(20000, 60000)
        if (-not (Get-NetTCPConnection -LocalPort $cand -State Listen -ErrorAction SilentlyContinue)) { $port = $cand; break }
    }
    if (-not $port) { $port = 8765 }
    [System.IO.File]::WriteAllText($portPath, [string]$port)
    Write-Host ('  首次安装，已随机挑定端口：' + $port + '（以后一直用它，写在 port.txt）') -ForegroundColor Cyan
}
$psExe   = Join-Path $env:SystemRoot 'System32\\WindowsPowerShell\\v1.0\\powershell.exe'
$startup = [Environment]::GetFolderPath('Startup')
$vbsPath = Join-Path $startup '语音按钮.vbs'

function Line([string]$t, [string]$color = 'Gray') { Write-Host ('  ' + $t) -ForegroundColor $color }
function Step([string]$t) { Write-Host ''; Write-Host ('  ' + $t) -ForegroundColor Cyan }
function Ok([string]$t)   { Write-Host ('    √ ' + $t) -ForegroundColor Green }
function Bad([string]$t)  { Write-Host ('    × ' + $t) -ForegroundColor Red }
function Tip([string]$t)  { Write-Host ('    · ' + $t) -ForegroundColor DarkGray }

if (-not $Quiet) { try { Clear-Host } catch { Write-Host '' } }
Write-Host ''
Line '==========================================' 'DarkGray'
Line '   语音输入 · 安装配置' 'Green'
Line '   手机点一下 -> 电脑开始说话 -> 自动发送' 'DarkGray'
Line '==========================================' 'DarkGray'

# ------------------------------------------------------------
# 1. AutoHotkey v2
# ------------------------------------------------------------
Step '[1/3] 检查 AutoHotkey v2'

function Find-Ahk {
    $c = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\\AutoHotkey\\v2\\AutoHotkey64.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\\AutoHotkey\\v2\\AutoHotkey.exe'),
        (Join-Path $env:ProgramFiles 'AutoHotkey\\v2\\AutoHotkey64.exe'),
        (Join-Path $env:ProgramFiles 'AutoHotkey\\v2\\AutoHotkey.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'AutoHotkey\\v2\\AutoHotkey64.exe')
    )
    return $c | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}

$ahk = Find-Ahk
if ($ahk) {
    Ok ('已安装：' + $ahk)
} else {
    Tip '没找到，尝试用 winget 自动安装…'
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        try {
            & winget install --id AutoHotkey.AutoHotkey -e --silent --accept-source-agreements --accept-package-agreements 2>&1 | Out-Null
        } catch {}
        Start-Sleep -Seconds 2
        $ahk = Find-Ahk
    }
    if ($ahk) {
        Ok ('安装成功：' + $ahk)
    } else {
        Bad 'AutoHotkey v2 没装上'
        Tip '手动装：https://www.autohotkey.com 下载 v2'
        Tip '或者运行：winget install --id AutoHotkey.AutoHotkey -e'
        Tip '装完再重新运行本脚本。'
        Write-Host ''
        if (-not $Quiet) { Read-Host '按回车退出' }
        exit 1
    }
}

# ------------------------------------------------------------
# 2. 麦克风
# ------------------------------------------------------------
Step '[2/3] 检查录音设备'

$mics = @()
try {
    # 录音端点常常显示成「耳机 (xxx Hands-Free)」，不能只匹配「麦克风」三个字
    $mics = Get-PnpDevice -ErrorAction Stop |
            Where-Object { $_.Class -eq 'AudioEndpoint' -and $_.Status -eq 'OK' } |
            Where-Object { $_.FriendlyName -match '麦克风|Microphone|耳机|耳麦|Headset|Mic' }
} catch {}

if ($mics -and @($mics).Count -gt 0) {
    foreach ($m in $mics) { Ok $m.FriendlyName }
} else {
    Bad '没检测到麦克风'
    Tip '这个不影响安装，服务先跑起来，耳机插上就能用。'
    Tip '台式机主板一般不带麦克风，需要插一个：蓝牙耳机 / USB 麦克风 / 带麦耳机。'
    Tip '插好后到「设置 > 系统 > 声音」里确认有输入设备。'
    if (-not $Quiet) {
        Write-Host ''
        $go = Read-Host '  仍然继续安装？(y/N)'
        if ($go -ne 'y' -and $go -ne 'Y') { exit 1 }
    }
}

# ------------------------------------------------------------
# 3. 开机自启 + 防火墙
# ------------------------------------------------------------
Step '[3/3] 配置开机自启与防火墙'

$svc = Join-Path $root 'server.ps1'
if (-not (Test-Path -LiteralPath $svc)) {
    Bad ('找不到 ' + $svc)
    if (-not $Quiet) { Read-Host '按回车退出' }
    exit 1
}

# 3.1 自启用的 vbs（隐藏窗口启动，VBScript 必须存 UTF-16LE）
$vbs = @(
    'Set sh = CreateObject("WScript.Shell")',
    ('sh.Run """' + $psExe + '"" -NoProfile -ExecutionPolicy Bypass -File ""' + $svc + '"", 0, False')
) -join "`r`n"
[System.IO.File]::WriteAllText($vbsPath, $vbs + "`r`n", (New-Object System.Text.UnicodeEncoding($false, $true)))
Ok ('开机自启已写入：' + $vbsPath)

# 3.2 防火墙放行（局域网内手机才能连上）
$ruleName = '语音输入 ' + $port
$fwOk = $false
try {
    $exist = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
    if (-not $exist) {
        New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Action Allow `
            -Protocol TCP -LocalPort $port -Profile Any -ErrorAction Stop | Out-Null
    }
    $fwOk = $true
    Ok ('防火墙已放行 TCP ' + $port)
} catch {
    Bad '防火墙规则没加成（当前不是管理员）'
    Tip '右键「安装.bat」->「以管理员身份运行」，再执行一次就能自动放行。'
    Tip '不加也行：首次启动时系统若弹出「允许访问网络」，点「允许」即可。'
}

# 3.3 停掉旧服务再启动
$old = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($old) {
    Stop-Process -Id $old.OwningProcess -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 900
    Tip '已停掉正在运行的旧服务'
}

Start-Process -FilePath 'wscript.exe' -ArgumentList ('"' + $vbsPath + '"')
Start-Sleep -Seconds 3

$listening = [bool](Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
$ahkProc   = Get-Process AutoHotkey64 -ErrorAction SilentlyContinue

Write-Host ''
if ($listening) { Ok ('服务已启动，监听端口 ' + $port) } else { Bad '服务没起来，看同目录 service.log' }
if ($ahkProc)   { Ok '按键脚本已在后台待命' } else { Bad 'AutoHotkey 脚本没起来，看同目录 ahk.log' }

# 3.4 打印手机地址（取默认路由那块网卡，避开 VMware / 蓝牙等虚拟网卡）
$lanIp = $null
try {
    $gw = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
          Sort-Object RouteMetric | Select-Object -First 1
    if ($gw) {
        $lanIp = (Get-NetIPAddress -InterfaceIndex $gw.InterfaceIndex -AddressFamily IPv4 -ErrorAction Stop |
                  Select-Object -First 1).IPAddress
    }
} catch {}

Write-Host ''
Write-Host '  --------------------------------------------------' -ForegroundColor DarkGray
if ($lanIp) {
    Write-Host ('   手机浏览器打开：http://' + $lanIp + ':' + $port) -ForegroundColor Green
} else {
    Write-Host ('   手机浏览器打开：http://<本机局域网IP>:' + $port) -ForegroundColor Green
}
Write-Host '  --------------------------------------------------' -ForegroundColor DarkGray
Write-Host ''

# 3.5 配对码（只有建了 secure.txt 才启用；默认不启用，打开网页直接用）
$secureOn = Test-Path -LiteralPath (Join-Path $root 'secure.txt')
$tkPath = Join-Path $root 'token.txt'
$tk = $null
if (Test-Path -LiteralPath $tkPath) {
    try { $tk = (Get-Content -LiteralPath $tkPath -Raw -Encoding UTF8).Trim() } catch {}
}
if ($secureOn -and $tk -and $tk.Length -ge 16) {
    $tkShow = ($tk.Substring(0,4) + '-' + $tk.Substring(4,4) + '-' + $tk.Substring(8,4) + '-' + $tk.Substring(12,4))
    Write-Host ('   配对码：' + $tkShow) -ForegroundColor Yellow
    Write-Host '   手机第一次打开网页要输这串码，输一次就记住了。' -ForegroundColor DarkGray
    Write-Host '   它也存在项目里的 token.txt。' -ForegroundColor DarkGray
    Write-Host ''
} else {
    Write-Host '   配对码：未启用（网页打开直接用）' -ForegroundColor DarkGray
    Write-Host '   想多加一道门：在本目录建一个空的 secure.txt，重启服务后生效。' -ForegroundColor DarkGray
    Write-Host ''
}

Tip '手机和电脑要连同一个 Wi-Fi。'
Tip '第一次用之前，先在电脑上把输入法语音快捷键试通（见 README）。'
Tip '想卸载：双击「卸载语音按钮.bat」。'
Write-Host ''
if (-not $Quiet) { Read-Host '  配置完成，按回车关闭' }
