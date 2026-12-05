@echo off
setlocal
set "SELF=%~f0"
net session >nul 2>&1
if %errorlevel% equ 0 goto runps
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:SELF -ArgumentList '--elevated' -Verb RunAs"
exit /b
:runps
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$__p=$env:SELF; $__t=Get-Content -LiteralPath $__p -Raw -Encoding UTF8; $__i=$__t.LastIndexOf('#PS-'+'BEGIN#'); if($__i -lt 0){Write-Host 'internal marker missing'; Read-Host; exit 1}; Invoke-Expression $__t.Substring($__i)"
exit /b
#PS-BEGIN#
$ErrorActionPreference = 'Stop'
$base = 'C:\Program Files (x86)\RivaTuner Statistics Server'
$files = @(
    (Join-Path $base 'ProfileTemplates\Config'),
    (Join-Path $base 'Profiles\Config')
)

function Say($msg, $color = 'Gray') { Write-Host $msg -ForegroundColor $color }

Say ''
Say '  RTSS silent mode - hide "components cannot be hooked" warning' 'Cyan'
Say '  ------------------------------------------------------------' 'DarkGray'

if (-not (Test-Path -LiteralPath $base)) {
    Say "RTSS folder not found: $base" 'Red'
    Read-Host 'Press Enter to exit'
    exit 1
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Say 'NOT running as administrator.' 'Red'
    Say 'Right-click this file and choose "Run as administrator".' 'Yellow'
    Read-Host 'Press Enter to exit'
    exit 1
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'

foreach ($f in $files) {
    if (-not (Test-Path -LiteralPath $f)) { Say "  skip (missing): $f" 'DarkGray'; continue }

    $bak = "$f.bak_$stamp"
    Copy-Item -LiteralPath $f -Destination $bak -Force
    Say "  backup: $bak" 'DarkGray'

    $text = [IO.File]::ReadAllText($f)
    $old = $null
    if ($text -match '(?m)^[ \t]*Silent[ \t]*=') {
        if ($text -match '(?m)^[ \t]*Silent[ \t]*=[ \t]*(\S*)') { $old = $Matches[1] }
        $new = [regex]::Replace($text, '(?m)^[ \t]*Silent[ \t]*=[^\r\n]*', "Silent`t`t`t`t= 1")
    } else {
        $ms = [regex]::Matches($text, '(?m)^\[(.+?)\]')
        $sec = $ms | Where-Object { $_.Groups[1].Value -eq 'Settings' } | Select-Object -First 1
        if (-not $sec) { Say "  skip: no [Settings] section in $f" 'Yellow'; continue }
        $next = $ms | Where-Object { $_.Index -gt $sec.Index } | Select-Object -First 1
        $at = if ($next) { $next.Index } else { $text.Length }
        $new = $text.Insert($at, "Silent`t`t`t`t= 1`r`n")
        $old = '(key absent)'
    }

    if ($new -eq $text) {
        Say "  unchanged: $(Split-Path $f -Leaf) already Silent=1" 'Green'
    } else {
        [IO.File]::WriteAllText($f, $new, (New-Object System.Text.UTF8Encoding -ArgumentList $false))
        Say "  written: $(Split-Path $f -Leaf)  Silent = 1  (was $old)" 'Green'
    }
}

Say ''
Say '  ---- current state ----' 'Cyan'
foreach ($f in $files) {
    if (Test-Path -LiteralPath $f) {
        $hit = Select-String -LiteralPath $f -Pattern '^\s*Silent\s*=' | Select-Object -First 1
        $v = if ($hit) { $hit.Line.Trim() } else { '(no such key)' }
        Say ("  " + $f.Replace($base + '\', '') + "  ->  " + $v) 'Cyan'
    }
}

$rtss = Join-Path $base 'RTSS.exe'
if (Get-Process RTSS -ErrorAction SilentlyContinue) {
    Get-Process RTSS -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    Say '  RTSS stopped' 'DarkGray'
}
if (Test-Path -LiteralPath $rtss) {
    Start-Process $rtss
    Start-Sleep -Seconds 3
    Say '  RTSS restarted' 'Green'
}

Say ''
Say '  Done. The warning should not appear on next boot.' 'Green'
Say '  If it still appears: uncheck "Start with Windows" in RTSS, reboot,' 'Yellow'
Say '  then check it back on. That fixes the startup timing itself.' 'Yellow'
Say ''
Read-Host 'Press Enter to close'
