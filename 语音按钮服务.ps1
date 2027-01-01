$ErrorActionPreference = 'Stop'

# 所有路径都相对脚本自身，整个文件夹放到哪儿都能跑
$root      = $PSScriptRoot
if (-not $root) { $root = Split-Path -Parent $MyInvocation.MyCommand.Path }
$port      = 8765

# AutoHotkey v2 自动探测（winget 用户级安装 / 系统级安装 都会找一遍）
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

$ahkScript = Join-Path $root '触发语音.ahk'
$flagPath  = Join-Path $root 'trigger.flag'
$logPath   = Join-Path $root 'service.log'
$htmlPath  = Join-Path $root '手机页面.html'
$manifestPath = Join-Path $root 'manifest.json'

function Write-Log([string]$msg) {
    try {
        Add-Content -LiteralPath $logPath -Value ((Get-Date -Format 'HH:mm:ss') + '  ' + $msg) -Encoding UTF8
    } catch {}
}

$script:ahkProc = $null
function Start-AhkIfNeeded {
    if ($null -eq $script:ahkProc -or $script:ahkProc.HasExited) {
        $script:ahkProc = Start-Process -FilePath $ahkExe -ArgumentList ('"' + $ahkScript + '"') -PassThru -WindowStyle Minimized
        Write-Log ('AHK 已启动 PID=' + $script:ahkProc.Id)
    }
}

# 页面只在启动时读一次，改界面后重启服务即可生效
if (Test-Path -LiteralPath $htmlPath) {
    $html = Get-Content -LiteralPath $htmlPath -Raw -Encoding UTF8
} else {
    $html = '<!DOCTYPE html><meta charset="utf-8"><body style="background:#f4f5f7;font-family:sans-serif;padding:40px">缺少 手机页面.html</body>'
}

# 静态资源：manifest 与图标，用于把页面添加到手机桌面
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

# 端口被占用就直接说清楚，别抛一堆红色报错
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

# 自动挑一个能用局域网 IP（跟默认路由走，避开 VMware / 蓝牙等虚拟网卡）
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
Write-Host '  语音按钮服务已启动' -ForegroundColor Green
Write-Host ('  手机访问：http://' + $lanIp + ':' + $port) -ForegroundColor Cyan
Write-Host '  （手机和电脑要连同一个 Wi-Fi / 路由器）' -ForegroundColor DarkGray
Write-Host ''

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
            $path   = $tokens[1].Split('?')[0]

            $raw = $null
            if ($method -eq 'POST' -and $path.StartsWith('/go')) {
                Start-AhkIfNeeded
                [System.IO.File]::WriteAllText($flagPath, '1')
                Write-Log ('触发 来自 ' + $client.Client.RemoteEndPoint.Address)
                $status = '200 OK'
                $type   = 'application/json; charset=utf-8'
                $body   = '{"ok":true}'
            }
            elseif ($path -eq '/ping') {
                $status = '200 OK'
                $type   = 'text/plain; charset=utf-8'
                $body   = 'pong'
            }
            elseif ($path -eq '/manifest.json') {
                $status = '200 OK'
                $type   = 'application/manifest+json; charset=utf-8'
                $body   = $manifest
            }
            elseif ($assets.ContainsKey($path)) {
                $status = '200 OK'
                if ($path.EndsWith('.svg')) { $type = 'image/svg+xml' } else { $type = 'image/png' }
                $raw    = $assets[$path]
            }
            else {
                $status = '200 OK'
                $type   = 'text/html; charset=utf-8'
                $body   = $html
            }

            if ($raw) {
                $bytes = $raw
            } else {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
            }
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
