# Ensure the .ps1 files carry a UTF-8 BOM.
# Windows PowerShell 5.1 reads a .ps1 without BOM using the system ANSI code page,
# which garbles Chinese text and can even break the syntax. Browsers/GitHub store
# the files without BOM, so we normalise them here once before running anything.
# This file is pure ASCII on purpose: it must run correctly even before it is fixed.

$targets = @('server.ps1', 'install.ps1', 'uninstall.ps1', 'stop.ps1')
$utf8bom = New-Object System.Text.UTF8Encoding $true
$changed = 0

foreach ($name in $targets) {
    $p = Join-Path $PSScriptRoot $name
    if (-not (Test-Path -LiteralPath $p)) { continue }
    $b = [System.IO.File]::ReadAllBytes($p)
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { continue }
    $text = [System.Text.Encoding]::UTF8.GetString($b)
    [System.IO.File]::WriteAllText($p, $text, $utf8bom)
    $changed++
}

if ($changed -gt 0) {
    Write-Host ('  fixed file encoding: ' + $changed)
}
