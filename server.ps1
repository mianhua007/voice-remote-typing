$ErrorActionPreference = 'Stop'

# ============================================================
#  语音输入 · HTTP 服务
#  所有路径都相对脚本自身，整个文件夹放到哪儿都能跑
#
#  安全模型（默认）：
#    只在家里的局域网里跑，端口首次安装随机挑一个写进 port.txt，之后固定。
#    打开网页直接用，不需要密码 —— 一个人一台电脑，别人既不知道端口也进不来。
#
#  想要更严：在项目目录里建一个空的 secure.txt，重启后就会要求配对码
#    （token.txt / 控制台打印），码存在手机浏览器本地，之后所有操作都带着它。
# ============================================================

$root = $PSScriptRoot
if (-not $root) { $root = Split-Path -Parent $MyInvocation.MyCommand.Path }

# 端口从 port.txt 读，没有就建一个默认的。
# 想换端口：改 port.txt 里的数字，重跑一次「安装.bat」让防火墙跟上，再「启动语音按钮.bat」。
$portPath = Join-Path $root 'port.txt'
$port = 8765
if (Test-Path -LiteralPath $portPath) {
    $t = (Get-Content -LiteralPath $portPath -Raw)
    if ($t) { $t = $t.Trim() }
    $n = 0
    if ([int]::TryParse($t, [ref]$n) -and $n -ge 1024 -and $n -le 65535) { $port = $n }
} else {
    [System.IO.File]::WriteAllText($portPath, '8765')
}

# ---------- AutoHotkey v2 自动探测 ----------
$ahkCandidates = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\AutoHotkey\v2\AutoHotkey64.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\AutoHotkey\v2\AutoHotkey.exe'),
    (Join-Path $env:ProgramFiles 'AutoHotkey\v2\AutoHotkey64.exe'),
    (Join-Path $env:ProgramFiles 'AutoHotkey\v2\AutoHotkey.exe'),
    (Join-Path ${env:ProgramFiles(x86)} 'AutoHotkey\v2\AutoHotkey64.exe')
)
$ahkExe = $ahkCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $ahkExe) {
    Write-Host ''
    Write-Host '  没找到 AutoHotkey v2' -ForegroundColor Red
    Write-Host '  先装一下：winget install --id AutoHotkey.AutoHotkey -e' -ForegroundColor Yellow
    Write-Host '  或者到 https://www.autohotkey.com 下载 v2 安装包' -ForegroundColor Yellow
    Write-Host ''
    exit 1
}

# ---------- 路径 ----------
$ahkScript    = Join-Path $root 'trigger.ahk'
$flagPath     = Join-Path $root 'trigger.flag'
$sendPath     = Join-Path $root 'send.flag'
$resetPath    = Join-Path $root 'reset.flag'
$statePath    = Join-Path $root 'state.txt'
$modePath     = Join-Path $root 'mode.txt'
$ahkPidPath   = Join-Path $root 'ahk.pid'
$tokenPath    = Join-Path $root 'token.txt'
$logPath      = Join-Path $root 'service.log'
$htmlPath     = Join-Path $root 'mobile.html'
$manifestPath = Join-Path $root 'manifest.json'

function Write-Log([string]$msg) {
    try {
        Add-Content -LiteralPath $logPath -Value ((Get-Date -Format 'HH:mm:ss') + '  ' + $msg) -Encoding UTF8
    } catch {}
}

# ---------- 配对码 ----------
$token = $null
if (Test-Path -LiteralPath $tokenPath) {
    try { $token = (Get-Content -LiteralPath $tokenPath -Raw -Encoding UTF8).Trim() } catch {}
}
if (-not $token -or $token.Length -lt 8) {
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
    $token = -join (1..16 | ForEach-Object { $chars[(Get-Random -Maximum $chars.Length)] })
    [System.IO.File]::WriteAllText($tokenPath, $token, (New-Object System.Text.UTF8Encoding $false))
    Write-Log '已生成新的配对码'
}
$tokenDisplay = ($token.Substring(0,4) + '-' + $token.Substring(4,4) + '-' + $token.Substring(8,4) + '-' + $token.Substring(12,4))

# ---------- 发送模式 ----------
if (-not (Test-Path -LiteralPath $modePath)) {
    [System.IO.File]::WriteAllText($modePath, 'auto')
}

# ---------- 配对码开关 ----------
# 默认不启用：家里同一台电脑、一个使用者，端口也不对外，多一道门只是碍事。
# 想要更严的，在项目目录里建一个空的 secure.txt，配对码就生效。
$authOn = Test-Path -LiteralPath (Join-Path $root 'secure.txt')

# ---------- 页面与静态资源 ----------
if (Test-Path -LiteralPath $htmlPath) {
    $html = Get-Content -LiteralPath $htmlPath -Raw -Encoding UTF8
} else {
    $html = '<!DOCTYPE html><meta charset="utf-8"><body style="background:#f4f5f7;font-family:sans-serif;padding:40px">缺少 mobile.html</body>'
}

if (Test-Path -LiteralPath $manifestPath) {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8
} else {
    $manifest = '{}'
}
$assets = @{}
foreach ($n in @('icon.svg', 'icon-192.png', 'icon-512.png', 'icon-180.png')) {
    $fp = Join-Path $root $n
    if (Test-Path -LiteralPath $fp) {
        $assets['/' + $n] = [System.IO.File]::ReadAllBytes($fp)
    }
}

# ---------- 启动 AHK，并记住它自己的 PID ----------
$script:ahkProc = $null

# 清掉上一次遗留的 AHK：否则服务重启一次就多一个实例，两个实例抢同一批信号文件，
# 而且旧实例的相位还停在上次没走完的状态里，会把刚清零的 state.txt 又写回去。
function Stop-OldAhk {
    try {
        if (-not (Test-Path -LiteralPath $ahkPidPath)) { return }
        $oldId = 0
        if (-not [int]::TryParse((Get-Content -LiteralPath $ahkPidPath -Raw).Trim(), [ref]$oldId)) { return }
        $pr = Get-Process -Id $oldId -ErrorAction SilentlyContinue
        if ($pr -and $pr.ProcessName -like 'AutoHotkey*') {
            Stop-Process -Id $oldId -Force -ErrorAction Stop
            Write-Log ('清掉上一次遗留的 AHK PID=' + $oldId)
            Start-Sleep -Milliseconds 300
        }
    } catch {}
}

function Start-AhkIfNeeded {
    if ($null -eq $script:ahkProc -or $script:ahkProc.HasExited) {
        Stop-OldAhk
        $script:ahkProc = Start-Process -FilePath $ahkExe -ArgumentList ('"' + $ahkScript + '"') -PassThru -WindowStyle Minimized
        # 只认我们自己拉起来的这个进程，停止时绝不按进程名一把杀
        try { [System.IO.File]::WriteAllText($ahkPidPath, [string]$script:ahkProc.Id) } catch {}
        Write-Log ('AHK 已启动 PID=' + $script:ahkProc.Id)
    }
}

# ---------- 清掉上一次的残留 ----------
# 服务一重启就是干净状态：既不接着上次的录音，也不补发上次没送出去的回车。
# （以前重启后 AHK 会把旧录音状态读回来，但目标窗口已经丢了，很容易误发送。）
foreach ($fp in @($flagPath, $sendPath, $resetPath)) {
    Remove-Item -LiteralPath $fp -Force -ErrorAction SilentlyContinue
}
[System.IO.File]::WriteAllText($statePath, '0')

# ---------- 监听 ----------
try {
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, $port)
    $listener.Start()
} catch {
    Write-Host ''
    Write-Host ('  端口 ' + $port + ' 已被占用，服务可能已经在跑了。') -ForegroundColor Yellow
    Write-Host '  直接打开下面这个网址就能用，不用重复启动。' -ForegroundColor Yellow
    Write-Host ''
    exit 0
}

Start-AhkIfNeeded
Write-Log ('服务启动，端口 ' + $port)

# ---------- 打印接入信息 ----------
$lanIp = $null
try {
    $gw = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
          Sort-Object RouteMetric | Select-Object -First 1
    if ($gw) {
        $lanIp = (Get-NetIPAddress -InterfaceIndex $gw.InterfaceIndex -AddressFamily IPv4 -ErrorAction Stop |
                  Select-Object -First 1).IPAddress
    }
} catch {}
if (-not $lanIp) { $lanIp = '本机IP' }

Write-Host ''
Write-Host '  语音输入服务已启动' -ForegroundColor Green
Write-Host ('  手机访问：http://' + $lanIp + ':' + $port) -ForegroundColor Cyan
if ($authOn) {
    Write-Host ('  配对码  ：' + $tokenDisplay) -ForegroundColor Yellow
    Write-Host '  手机第一次打开会让你输这串配对码，输一次就记住了。' -ForegroundColor DarkGray
} else {
    Write-Host '  配对码  ：未启用（打开网页直接用）' -ForegroundColor DarkGray
    Write-Host '  想启用就在本目录建一个空的 secure.txt，重启服务后生效。' -ForegroundColor DarkGray
}
Write-Host '  （手机和电脑要连同一个 Wi-Fi）' -ForegroundColor DarkGray
Write-Host ''

# ---------- 请求循环 ----------
function Read-FileSafe([string]$p, [string]$fallback) {
    try {
        if (Test-Path -LiteralPath $p) { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8).Trim() }
    } catch {}
    return $fallback
}

while ($true) {
    $client = $listener.AcceptTcpClient()
    try {
        $client.ReceiveTimeout = 4000
        $stream = $client.GetStream()
        $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8)
        $requestLine = $reader.ReadLine()

        if ($requestLine) {
            while ($true) {
                $line = $reader.ReadLine()
                if ([string]::IsNullOrEmpty($line)) { break }
            }

            $tokens = $requestLine.Split(' ')
            $method = $tokens[0]
            $rawTarget = $tokens[1]

            # 拆路径与查询串
            $split  = $rawTarget.Split('?', 2)
            $path   = $split[0]
            $query  = @{}
            if ($split.Count -gt 1) {
                foreach ($kv in $split[1].Split('&')) {
                    $pair = $kv.Split('=', 2)
                    if ($pair.Count -eq 2) {
                        try { $query[$pair[0]] = [System.Uri]::UnescapeDataString($pair[1]) } catch {}
                    }
                }
            }

            $given  = ''
            if ($query.ContainsKey('t')) { $given = $query['t'] }
            $authed = ($given -eq $token)

            $raw  = $null
            $body = $null
            $type = 'text/html; charset=utf-8'
            $status = '200 OK'

            if ($path -eq '/ping') {
                # 不鉴权：只用来判断"电脑还在不在线"
                $type = 'text/plain; charset=utf-8'
                $body = 'pong'
            }
            elseif ($path -eq '/manifest.json') {
                $type = 'application/manifest+json; charset=utf-8'
                $body = $manifest
            }
            elseif ($assets.ContainsKey($path)) {
                if ($path.EndsWith('.svg')) { $type = 'image/svg+xml' } else { $type = 'image/png' }
                $raw = $assets[$path]
            }
            elseif ($authOn -and -not $authed -and $path -ne '/') {
                # 启用了配对码时，任何需要鉴权的接口码不对就一律 401
                $status = '401 Unauthorized'
                $type   = 'application/json; charset=utf-8'
                $body   = '{"ok":false,"error":"auth"}'
                Write-Log ('拒绝未鉴权请求 ' + $path + ' 来自 ' + $client.Client.RemoteEndPoint.Address)
            }
            elseif ($method -eq 'POST' -and $path -eq '/go') {
                Start-AhkIfNeeded
                [System.IO.File]::WriteAllText($flagPath, '1')
                Write-Log ('触发 来自 ' + $client.Client.RemoteEndPoint.Address)
                $type = 'application/json; charset=utf-8'
                $body = '{"ok":true}'
            }
            elseif ($method -eq 'POST' -and $path -eq '/send') {
                Start-AhkIfNeeded
                [System.IO.File]::WriteAllText($sendPath, '1')
                Write-Log ('手动发送 来自 ' + $client.Client.RemoteEndPoint.Address)
                $type = 'application/json; charset=utf-8'
                $body = '{"ok":true}'
            }
            elseif ($method -eq 'POST' -and $path -eq '/reset') {
                # 只把状态打回待命，绝不碰输入法：手机上"取消这次"走这里
                [System.IO.File]::WriteAllText($resetPath, '1')
                Write-Log ('取消/复位 来自 ' + $client.Client.RemoteEndPoint.Address)
                $type = 'application/json; charset=utf-8'
                $body = '{"ok":true}'
            }
            elseif ($method -eq 'POST' -and $path -eq '/mode') {
                $v = ''
                if ($query.ContainsKey('v')) { $v = $query['v'] }
                if ($v -ne 'auto' -and $v -ne 'manual') { $v = 'auto' }
                [System.IO.File]::WriteAllText($modePath, $v)
                Write-Log ('发送模式改为 ' + $v)
                $type = 'application/json; charset=utf-8'
                $body = '{"ok":true,"mode":"' + $v + '"}'
            }
            elseif ($path -eq '/state') {
                $st = Read-FileSafe $statePath '0'
                if ($st -eq '1') { $stateName = 'rec' }
                elseif ($st -eq '2') { $stateName = 'ready' }
                elseif ($st -eq '3') { $stateName = 'proc' }
                else { $stateName = 'idle' }
                $md  = Read-FileSafe $modePath 'auto'
                $type = 'application/json; charset=utf-8'
                $body = '{"state":"' + $stateName + '","mode":"' + $md + '"}'
            }
            else {
                $type = 'text/html; charset=utf-8'
                $body = $html
            }

            if ($raw) { $bytes = $raw } else { $bytes = [System.Text.Encoding]::UTF8.GetBytes($body) }
            $head  = "HTTP/1.1 $status`r`nContent-Type: $type`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`nCache-Control: no-store`r`n`r`n"
            $hb    = [System.Text.Encoding]::ASCII.GetBytes($head)
            $stream.Write($hb, 0, $hb.Length)
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush()
        }
    }
    catch {
        Write-Log ('错误 ' + $_.Exception.Message)
    }
    finally {
        $client.Close()
    }
}
