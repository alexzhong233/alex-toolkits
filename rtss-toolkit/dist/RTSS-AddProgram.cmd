@echo off
rem ===========================================================
rem  RTSS Add-Program  (single-file edition)
rem  Double-click to open the window (UAC prompt appears once).
rem  Or drag exe / shortcut files straight onto this file icon.
rem  Log: %LOCALAPPDATA%\RTSS-DragAdd\app.log
rem ===========================================================
setlocal
set "SELF=%~f0"
set "RTSS_FILES=%*"
set "RTSS_CLI="
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$__p=$env:SELF; $__t=Get-Content -LiteralPath $__p -Raw -Encoding UTF8; $__k='#PS-'+'BEGIN#'; $__i=$__t.LastIndexOf($__k); if($__i -lt 0){exit 1}; Invoke-Expression $__t.Substring($__i)"
exit /b
#PS-BEGIN#
<#
.SYNOPSIS
    把程序加入 RTSS 的排除列表（应用程序检测级别 = 无），支持拖拽添加。

.DESCRIPTION
    拖入 exe 或快捷方式，在 RTSS 的 Profiles 目录写一份 <程序名>.cfg，
    内容为 EnableHooking=0 / EnableOSD=0，与在界面里把「应用程序检测级别」设为「无」等价。

    三种运行方式：
      1. 直接运行 ps1：powershell -ExecutionPolicy Bypass -File .\Add-RTSSProgram.ps1
      2. 作为单文件 cmd 的内嵌脚本（由 build\make-cmd.ps1 生成，通过环境变量传参）
      3. 编译成 exe（见 docs\PACKAGING.md）

.PARAMETER Files
    要处理的文件路径。省略则打开窗口等待拖拽。

.PARAMETER Cli
    命令行模式：不开窗口，直接处理并打印结果。

.PARAMETER DryRun
    配合 -Cli 使用：只预览会写哪些文件，不实际写入。

.PARAMETER ProfilesOverride
    覆盖 RTSS 的 Profiles 目录（用于测试，或 RTSS 装在非默认路径）。

.EXAMPLE
    .\Add-RTSSProgram.ps1 -Cli -DryRun -Files 'C:\Windows\System32\notepad.exe'

.EXAMPLE
    .\Add-RTSSProgram.ps1 -Files 'C:\Program Files\SomeApp\app.exe'
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Files,
    [switch]$Cli,
    [switch]$DryRun,
    [string]$ProfilesOverride = ''
)

$ErrorActionPreference = 'Stop'

$RtssDir     = 'C:\Program Files (x86)\RivaTuner Statistics Server'
$RtssExe     = Join-Path $RtssDir 'RTSS.exe'
$ProfilesDir = if ($ProfilesOverride) { $ProfilesOverride } else { Join-Path $RtssDir 'Profiles' }
$LogDir      = Join-Path $env:LOCALAPPDATA 'RTSS-DragAdd'
$LogFile     = Join-Path $LogDir 'app.log'

# 自身路径：cmd 包装器用 SELF，编译后的 exe 用 Command.Path，直接跑 ps1 用 PSCommandPath
$SelfPath = if ($env:SELF) { $env:SELF }
            elseif ($MyInvocation.MyCommand.CommandType -eq 'Application') { $MyInvocation.MyCommand.Path }
            elseif ($PSCommandPath) { $PSCommandPath }
            else { $null }
$IsCompiledExe = [bool]($SelfPath -and ([IO.Path]::GetExtension($SelfPath).ToLowerInvariant() -eq '.exe'))

function Write-Log {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) {
            New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
        }
        $line = "[{0}] {1}`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        [IO.File]::AppendAllText($LogFile, $line, (New-Object System.Text.UTF8Encoding -ArgumentList $false))
    } catch {}
}

trap {
    Write-Log ("FATAL: " + ($_ | Out-String) + "`r`n" + $_.ScriptStackTrace)
    break
}

$fileList = @()
if ($Files) {
    foreach ($f in $Files) {
        if (-not [string]::IsNullOrWhiteSpace($f)) { $fileList += $f }
    }
}
if ($env:RTSS_FILES) {
    $ms = [regex]::Matches($env:RTSS_FILES, '"([^"]+)"|(\S+)')
    foreach ($m in $ms) {
        $v = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
        if ($v) { $fileList += $v }
    }
}
$CliFlag = [bool]($Cli -or ($env:RTSS_CLI -eq '1'))
$DryFlag = [bool]($DryRun -or ($env:RTSS_DRYRUN -eq '1'))

Write-Log ("启动 | 管理员=" + ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrator') + " | 文件数=" + $fileList.Count + " | cli=" + $CliFlag)

function Test-IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $pr = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $id
        return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Resolve-ExePath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $null }
    if ($item.PSIsContainer) { return $null }

    $target = $Path
    if ([IO.Path]::GetExtension($target).ToLowerInvariant() -eq '.lnk') {
        try {
            $sh = New-Object -ComObject WScript.Shell
            $t  = $sh.CreateShortcut($target).TargetPath
            if ($t) { $target = $t }
        } catch { return $null }
    }
    if ([IO.Path]::GetExtension($target).ToLowerInvariant() -ne '.exe') { return $null }
    return $target
}

$FallbackTemplate = @'
[OSD]
EnableOSD=0
EnableBgnd=1
EnableFill=0
EnableStat=0
BaseColor=00FF8000
BgndColor=00000000
FillColor=80000000
PositionX=-1
PositionY=1
ZoomRatio=2
CoordinateSpace=0
EnableFrameColorBar=0
FrameColorBarMode=0
RefreshPeriod=500
IntegerFramerate=1
MaximumFrametime=0
EnableFrametimeHistory=0
FrametimeHistoryWidth=-32
FrametimeHistoryHeight=-4
FrametimeHistoryStyle=0
ScaleToFit=0
[Statistics]
FramerateAveragingInterval=1000
PeakFramerateCalc=0
PercentileCalc=0
FrametimeCalc=0
PercentileBuffer=0
[Framerate]
Limit=0
LimitDenominator=1
LimitTime=0
LimitTimeDenominator=1
SyncDisplay=0
SyncScanline0=0
SyncScanline1=0
SyncPeriods=0
SyncLimiter=0
PassiveWait=1
ReflexSleep=0
ReflexSetLatencyMarker=1
[Hooking]
EnableHooking=0
EnableFloatingInjectionAddress=0
EnableDynamicOffsetDetection=0
HookLoadLibrary=0
HookDirectDraw=0
HookDirect3D8=0
HookDirect3D9=0
HookDirect3DSwapChain9Present=1
HookDXGI=0
HookDirect3D12=0
HookOpenGL=0
HookVulkan=0
InjectionDelay=15000
UseDetours=0
[Font]
Height=-9
Weight=400
Face=Unispace
Load=
[RendererDirect3D8]
Implementation=2
[RendererDirect3D9]
Implementation=2
[RendererDirect3D10]
Implementation=2
[RendererDirect3D11]
Implementation=2
[RendererDirect3D12]
Implementation=2
[RendererOpenGL]
Implementation=2
[RendererVulkan]
Implementation=2
'@

$script:_tpl = $null

function Get-ProfileTemplate {
    if ($script:_tpl) { return $script:_tpl }
    $cands = New-Object System.Collections.Generic.List[string]
    foreach ($n in @('msedgewebview2.exe.cfg', 'Global')) {
        $p = Join-Path $ProfilesDir $n
        if (Test-Path -LiteralPath $p) { $cands.Add($p) }
    }
    try {
        $first = Get-ChildItem -LiteralPath $ProfilesDir -Filter '*.cfg' -File -ErrorAction SilentlyContinue |
                 Sort-Object Name | Select-Object -First 1
        if ($first) { $cands.Add($first.FullName) }
    } catch {}
    foreach ($c in $cands) {
        try {
            $t = [IO.File]::ReadAllText($c)
            if ($t -match '\[Hooking\]') { $script:_tpl = $t; return $t }
        } catch {}
    }
    Write-Log '模板：使用内置兜底模板'
    $script:_tpl = $FallbackTemplate
    return $script:_tpl
}

function New-ProfileText {
    $t = Get-ProfileTemplate
    $t = [regex]::Replace($t, '(?m)^EnableHooking=\d+', 'EnableHooking=0')
    $t = [regex]::Replace($t, '(?m)^EnableOSD=\d+',     'EnableOSD=0')
    $ts = (Get-Date).ToString('dd-MM-yyyy, HH:mm:ss')
    if ($t -match '(?m)^Timestamp=') {
        $t = [regex]::Replace($t, '(?m)^Timestamp=.*$', ('Timestamp=' + $ts))
    } else {
        if ($t -notmatch '(?m)^\[Info\]') { $t = $t.TrimEnd() + "`r`n[Info]`r`n" }
        $t = $t.TrimEnd() + "`r`nTimestamp=$ts`r`n"
    }
    return $t
}

function Get-ProfilePath {
    param([string]$ExePath)
    return (Join-Path $ProfilesDir ([IO.Path]::GetFileName($ExePath) + '.cfg'))
}

function Write-ProfileText {
    param([string]$ExePath)
    $target = Get-ProfilePath $ExePath
    [IO.File]::WriteAllText($target, (New-ProfileText), (New-Object System.Text.UTF8Encoding -ArgumentList $false))
    return $target
}

function Restart-Rtss {
    try {
        Get-Process -Name RTSS -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    } catch {}
    Start-Sleep -Milliseconds 1500
    if (Test-Path -LiteralPath $RtssExe) {
        try { Start-Process -FilePath $RtssExe -WorkingDirectory $RtssDir } catch {}
        Start-Sleep -Milliseconds 2500
    }
    return [bool](Get-Process -Name RTSS -ErrorAction SilentlyContinue)
}

if ($CliFlag) {
    $tpl = Get-ProfileTemplate
    $src = if ($tpl -eq $FallbackTemplate) { '内置模板' } else { 'RTSS 现有 profile' }
    Write-Output "模板来源：$src"
    Write-Output "Profiles 目录：$ProfilesDir"
    Write-Output ('-' * 60)
    foreach ($f in $fileList) {
        $exe = Resolve-ExePath $f
        if (-not $exe) { Write-Output ("[跳过] {0}  ->  不是 exe 或快捷方式" -f $f); continue }
        $name   = [IO.Path]::GetFileName($exe)
        $target = Get-ProfilePath $exe
        $exists = Test-Path -LiteralPath $target
        if ($DryFlag) {
            $tag = if ($exists) { '[预览·将覆盖]' } else { '[预览·将新建]' }
            Write-Output ("{0} {1}  ->  {2}" -f $tag, $name, $target)
            continue
        }
        try {
            $p = Write-ProfileText $exe
            $tag = if ($exists) { '[已覆盖]' } else { '[已新建]' }
            Write-Log ("CLI 写入 " + $name + " -> " + $p)
            Write-Output ("{0} {1}  ->  {2}" -f $tag, $name, $p)
        } catch {
            Write-Log ("CLI 失败 " + $name + " : " + $_.Exception.Message)
            Write-Output ("[失败] {0}  ->  {1}" -f $name, $_.Exception.Message)
        }
    }
    return
}

if (-not (Test-IsAdmin)) {
    Write-Log '非管理员，尝试提权重启'
    if (-not $SelfPath) {
        Write-Log '无法确定自身路径，跳过提权'
        return
    }
    try {
        if ($IsCompiledExe) {
            # 编译后的 exe：直接以管理员身份重启自己
            $argList = @()
            foreach ($f in $fileList) { $argList += ('"' + $f + '"') }
            Start-Process -FilePath $SelfPath -Verb RunAs -ArgumentList $argList
        } elseif ([IO.Path]::GetExtension($SelfPath).ToLowerInvariant() -eq '.cmd') {
            # 单文件 cmd 包装器：交给 cmd.exe 重新执行自己
            $argList = @('/c', ('"' + $SelfPath + '"'))
            foreach ($f in $fileList) { $argList += ('"' + $f + '"') }
            Start-Process -FilePath "$env:ComSpec" -Verb RunAs -ArgumentList $argList
        } else {
            # 直接把 ps1 当脚本提权运行
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $SelfPath + '"'))
            foreach ($f in $fileList) { $argList += ('"' + $f + '"') }
            Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList
        }
    } catch {
        Write-Log ('提权被取消: ' + $_.Exception.Message)
    }
    return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$bg       = [Drawing.Color]::FromArgb(247, 248, 250)
$accent   = [Drawing.Color]::FromArgb(43, 96, 176)
$muted    = [Drawing.Color]::FromArgb(110, 122, 138)
$okColor  = [Drawing.Color]::FromArgb(22, 122, 66)
$badColor = [Drawing.Color]::FromArgb(186, 42, 42)
$warnCol  = [Drawing.Color]::FromArgb(160, 108, 12)

$form = New-Object Windows.Forms.Form
$form.Text          = 'RTSS 拖拽添加 · 把程序加进排除列表'
$form.ClientSize    = New-Object Drawing.Size -ArgumentList 880, 620
$form.StartPosition = 'CenterScreen'
$form.MinimumSize   = New-Object Drawing.Size -ArgumentList 800, 540
$form.BackColor     = $bg
$form.Font          = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 9
try { $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon($RtssExe) } catch {}

function Place($ctrl, $x, $y, $w, $h, $anchor) {
    $ctrl.Location = New-Object Drawing.Point -ArgumentList $x, $y
    $ctrl.Size     = New-Object Drawing.Size  -ArgumentList $w, $h
    $ctrl.Anchor   = $anchor
    return $ctrl
}

$lblTitle = New-Object Windows.Forms.Label
$lblTitle.Text      = '把程序拖进来，一键设为「不注入」'
$lblTitle.Font      = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 13, ([Drawing.FontStyle]::Bold)
$lblTitle.ForeColor = [Drawing.Color]::FromArgb(32, 40, 52)
[void](Place $lblTitle 14 14 852 32 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))

$lblSub = New-Object Windows.Forms.Label
$lblSub.Text      = '支持 .exe 和快捷方式，可一次拖入多个。写入内容 = RTSS 界面里的「应用程序检测级别：无」'
$lblSub.ForeColor = $muted
[void](Place $lblSub 14 46 852 22 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))

$drop = New-Object Windows.Forms.Panel
$drop.BackColor = [Drawing.Color]::White
$drop.AllowDrop = $true
[void](Place $drop 14 76 852 150 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))

$drop.Add_Paint({
    param($sender, $ev)
    $g = $ev.Graphics
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $rect = New-Object Drawing.Rectangle -ArgumentList 10, 10, ($sender.Width - 25), ($sender.Height - 25)
    $pen  = New-Object Drawing.Pen -ArgumentList ([Drawing.Color]::FromArgb(168, 182, 202)), 2
    $pen.DashStyle = [Drawing.Drawing2D.DashStyle]::Dash
    $g.DrawRectangle($pen, $rect)
    $pen.Dispose()
    $fmt = New-Object Drawing.StringFormat
    $fmt.Alignment     = [Drawing.StringAlignment]::Center
    $fmt.LineAlignment = [Drawing.StringAlignment]::Center
    $f1 = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 12, ([Drawing.FontStyle]::Bold)
    $f2 = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 9
    $b1 = New-Object Drawing.SolidBrush -ArgumentList ([Drawing.Color]::FromArgb(40, 56, 80))
    $b2 = New-Object Drawing.SolidBrush -ArgumentList ([Drawing.Color]::FromArgb(126, 138, 154))
    $half = [float]($rect.Height / 2)
    $r1 = New-Object Drawing.RectangleF -ArgumentList @(0.0, ($half - 30), [float]$rect.Width, [float]38)
    $r2 = New-Object Drawing.RectangleF -ArgumentList @(0.0, ($half + 8),  [float]$rect.Width, [float]34)
    $g.DrawString('把 .exe 或快捷方式拖到这里', $f1, $b1, $r1, $fmt)
    $g.DrawString('也可以点下面的「浏览文件…」挑选', $f2, $b2, $r2, $fmt)
    $f1.Dispose(); $f2.Dispose(); $b1.Dispose(); $b2.Dispose(); $fmt.Dispose()
})
$drop.Add_SizeChanged({ param($s, $e) $s.Invalidate() })

$list = New-Object Windows.Forms.ListView
$list.View          = 'Details'
$list.FullRowSelect = $true
$list.GridLines     = $false
$list.CheckBoxes    = $true
$list.HideSelection = $false
$list.BorderStyle   = 'FixedSingle'
$list.BackColor     = [Drawing.Color]::White
$list.Font          = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 9
[void]$list.Columns.Add('程序', 200)
[void]$list.Columns.Add('路径', 258)
[void]$list.Columns.Add('状态', 190)
[void](Place $list 14 236 852 300 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))

function New-Btn {
    param($Text, $Left, $Width, $Kind)
    $b = New-Object Windows.Forms.Button
    $b.Text      = $Text
    $b.Location  = New-Object Drawing.Point -ArgumentList $Left, 0
    $b.Size      = New-Object Drawing.Size -ArgumentList $Width, 34
    $b.FlatStyle = 'Flat'
    $b.Cursor    = 'Hand'
    if ($Kind -eq 'primary') {
        $b.BackColor = $accent
        $b.ForeColor = [Drawing.Color]::White
        $b.Font = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 9, ([Drawing.FontStyle]::Bold)
        $b.FlatAppearance.BorderSize = 0
    } elseif ($Kind -eq 'info') {
        $b.BackColor = [Drawing.Color]::FromArgb(226, 240, 250)
        $b.ForeColor = [Drawing.Color]::FromArgb(20, 78, 120)
        $b.Font = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 9, ([Drawing.FontStyle]::Bold)
        $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(150, 190, 222)
        $b.FlatAppearance.BorderSize = 1
    } else {
        $b.BackColor = [Drawing.Color]::FromArgb(238, 241, 246)
        $b.ForeColor = [Drawing.Color]::FromArgb(52, 62, 78)
        $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(206, 214, 226)
        $b.FlatAppearance.BorderSize = 1
    }
    return $b
}

$actionBar = New-Object Windows.Forms.Panel
$actionBar.BackColor = $bg
[void](Place $actionBar 14 544 852 40 ([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))
$btnApply   = New-Btn '添加到 RTSS'   0   150 'primary'
$btnBrowse  = New-Btn '浏览文件…'     158 110 'normal'
$btnOpen    = New-Btn '打开 RTSS 目录' 276 130 'normal'
$btnRestart = New-Btn '重启 RTSS'     414 105 'normal'
$btnMonitor = New-Btn '注入监控…'     527 120 'info'
$btnClear   = New-Btn '清空列表'      655 90  'normal'
$actionBar.Controls.AddRange(@($btnApply, $btnBrowse, $btnOpen, $btnRestart, $btnMonitor, $btnClear))

$status = New-Object Windows.Forms.Label
$status.ForeColor = $muted
$status.Font      = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 8.5
[void](Place $status 14 590 852 20 ([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))

$form.Controls.AddRange(@($lblTitle, $lblSub, $drop, $list, $actionBar, $status))

function Set-Status {
    param([string]$Text, $Color)
    $status.Text = $Text
    if ($Color) { $status.ForeColor = $Color } else { $status.ForeColor = $muted }
}

function Find-ListItem {
    param([string]$Name)
    foreach ($it in $list.Items) { if ($it.Text -ieq $Name) { return $it } }
    return $null
}

function Add-Candidates {
    param([string[]]$Paths)
    $nNew = 0; $nExist = 0; $nBad = 0; $nDup = 0
    foreach ($p in $Paths) {
        $exe = Resolve-ExePath $p
        if (-not $exe) {
            $leaf = Split-Path -Leaf $p
            if (-not $leaf) { $leaf = "$p" }
            $it = New-Object Windows.Forms.ListViewItem -ArgumentList $leaf
            [void]$it.SubItems.Add($p)
            [void]$it.SubItems.Add('忽略：不是 exe / 快捷方式')
            $it.ForeColor = $badColor
            $it.Checked = $false
            [void]$list.Items.Add($it)
            $nBad++
            continue
        }
        $name = [IO.Path]::GetFileName($exe)
        if (Find-ListItem $name) { $nDup++; continue }
        $exists = Test-Path -LiteralPath (Get-ProfilePath $exe)
        $it = New-Object Windows.Forms.ListViewItem -ArgumentList $name
        [void]$it.SubItems.Add($exe)
        if ($exists) {
            [void]$it.SubItems.Add('已在列表中 · 勾选将重置为排除配置')
            $it.ForeColor = $warnCol
            $it.Checked = $false
            $nExist++
        } else {
            [void]$it.SubItems.Add('待添加')
            $it.ForeColor = [Drawing.Color]::FromArgb(52, 62, 78)
            $it.Checked = $true
            $nNew++
        }
        $it.Tag = $exe
        [void]$list.Items.Add($it)
    }
    $parts = New-Object System.Collections.Generic.List[string]
    if ($nNew)   { $parts.Add("新增 $nNew 个待添加") }
    if ($nExist) { $parts.Add("$nExist 个已存在") }
    if ($nDup)   { $parts.Add("$nDup 个重复忽略") }
    if ($nBad)   { $parts.Add("$nBad 个不是 exe") }
    if ($parts.Count -eq 0) { Set-Status '没有读到可处理的文件' $warnCol }
    else { Set-Status (($parts -join '，') + '  ·  确认无误后点「添加到 RTSS」') }
}

$onDragEnter = {
    param($sender, $ev)
    if ($ev.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)) {
        $ev.Effect = [Windows.Forms.DragDropEffects]::Copy
        $sender.BackColor = [Drawing.Color]::FromArgb(233, 242, 255)
    } else {
        $ev.Effect = [Windows.Forms.DragDropEffects]::None
    }
}
$onDragLeave = { param($sender, $ev) $sender.BackColor = [Drawing.Color]::White }
$onDragDrop = {
    param($sender, $ev)
    $sender.BackColor = [Drawing.Color]::White
    try {
        $paths = $ev.Data.GetData([Windows.Forms.DataFormats]::FileDrop)
        if ($paths) { Add-Candidates -Paths $paths }
    } catch {
        Write-Log ('拖放处理失败: ' + $_.Exception.Message)
        Set-Status ('读取拖入文件失败：' + $_.Exception.Message) $badColor
    }
}
$drop.Add_DragEnter($onDragEnter)
$drop.Add_DragOver($onDragEnter)
$drop.Add_DragLeave($onDragLeave)
$drop.Add_DragDrop($onDragDrop)

$btnBrowse.Add_Click({
    $dlg = New-Object Windows.Forms.OpenFileDialog
    $dlg.Title = '选择要加入 RTSS 排除列表的程序'
    $dlg.Filter = '程序或快捷方式 (*.exe;*.lnk)|*.exe;*.lnk|所有文件 (*.*)|*.*'
    $dlg.Multiselect = $true
    if ($dlg.ShowDialog() -eq 'OK') { Add-Candidates -Paths $dlg.FileNames }
})

$btnApply.Add_Click({
    $sel = @($list.Items | Where-Object { $_.Checked })
    if ($sel.Count -eq 0) {
        [void][Windows.Forms.MessageBox]::Show('没有勾选任何程序。勾选左边的小方框后再点这个按钮。', '提示', 'OK', 'Information')
        return
    }
    $ok = 0; $fail = 0; $lastErr = ''
    foreach ($it in $sel) {
        $exe = $it.Tag
        if (-not $exe) { continue }
        try {
            $p = Write-ProfileText $exe
            Write-Log ('写入成功 ' + $it.Text + ' -> ' + $p)
            $it.SubItems[2].Text = '已写入 · 检测级别=无'
            $it.ForeColor = $okColor
            $it.Checked = $false
            $ok++
        } catch {
            Write-Log ('写入失败 ' + $it.Text + ' : ' + $_.Exception.Message)
            $it.SubItems[2].Text = '失败：' + $_.Exception.Message
            $it.ForeColor = $badColor
            $lastErr = $_.Exception.Message
            $fail++
        }
    }
    $msg = "已写入 $ok 个"
    if ($fail) { $msg += "，失败 $fail 个（$lastErr）" }
    Set-Status $msg $(if ($fail) { $badColor } else { $okColor })

    if ($ok -gt 0 -and (Get-Process -Name RTSS -ErrorAction SilentlyContinue)) {
        $r = [Windows.Forms.MessageBox]::Show(
            "配置已写入 Profiles 目录。`r`n`r`nRTSS 正在运行，需要重启它才会加载新配置（对新启动的程序生效）。`r`n`r`n现在重启 RTSS 吗？",
            'RTSS 提示', 'YesNo', 'Question')
        if ($r -eq 'Yes') {
            Set-Status '正在重启 RTSS…'
            if (Restart-Rtss) {
                Write-Log 'RTSS 已重启'
                Set-Status "RTSS 已重启 · 已写入 $ok 个程序（检测级别=无）" $okColor
            } else {
                Set-Status 'RTSS 重启后未检测到进程，请手动打开' $warnCol
            }
        }
    }
})

$btnOpen.Add_Click({
    if (Test-Path -LiteralPath $ProfilesDir) {
        Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$ProfilesDir`""
    } else {
        Set-Status "目录不存在：$ProfilesDir" $badColor
    }
})

$btnRestart.Add_Click({
    Set-Status '正在重启 RTSS…'
    if (Restart-Rtss) {
        Write-Log '手动重启 RTSS 成功'
        Set-Status 'RTSS 已重启' $okColor
    } else {
        Set-Status '未检测到 RTSS 进程，请手动打开' $warnCol
    }
})

$btnClear.Add_Click({
    $list.Items.Clear()
    Set-Status '列表已清空'
})

# ============================================================
# 注入监控
#
# 判定依据（全部可外部观测，不做猜测）：
#   1. 进程是否加载了 RTSSHooks64.dll / RTSSHooks.dll  -> tasklist /m
#   2. 该进程是否加载了图形 API 模块                    -> tasklist /m
#      （dxgi / d3d11 / d3d12 / d3d9 / opengl32 / vulkan-1）
#      RTSS 只在目标初始化图形 API 时才真正挂钩，这是"加载了 DLL 却没被挂上"的区分点
#   3. 生效配置 = <exe名>.cfg 存在则用它，否则继承 Profiles\Global
# ============================================================
$GlobalCfgPath = Join-Path $ProfilesDir 'Global'

function Read-CfgFlags {
    param([string]$Path)
    $r = @{ Exists = $false; Hook = $null; Osd = $null }
    if (-not $Path) { return $r }
    if (-not (Test-Path -LiteralPath $Path)) { return $r }
    $r.Exists = $true
    try {
        $txt = [IO.File]::ReadAllText($Path)
        $mh = [regex]::Match($txt, '(?m)^\s*EnableHooking\s*=\s*(\d+)')
        if ($mh.Success) { $r.Hook = [int]$mh.Groups[1].Value }
        $mo = [regex]::Match($txt, '(?m)^\s*EnableOSD\s*=\s*(\d+)')
        if ($mo.Success) { $r.Osd = [int]$mo.Groups[1].Value }
    } catch {}
    return $r
}

function Get-RtssTrackedApps {
    # 读 RTSS 共享内存（RTSSSharedMemoryV2）的 APP 数组。
    # 只有 RTSS 真正钩住的进程才会在这里登记 —— 这是"真注入"的权威来源，
    # 比 tasklist 看到的 DLL 加载可靠得多（DLL 会被注入到所有新进程，但绝大多数不会挂钩）。
    # 返回 @{ PID = @{ Name; Path } }；读不到（RTSS 未运行）返回 $null。
    $map = @{}
    $mmf = $null
    $acc = $null
    try {
        $mmf = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('RTSSSharedMemoryV2', [IO.MemoryMappedFiles.MemoryMappedFileRights]::Read)
        $acc = $mmf.CreateViewAccessor(0, 0, [IO.MemoryMappedFiles.MemoryMappedFileAccess]::Read)

        $sig     = $acc.ReadInt32(0)
        $entSize = $acc.ReadInt32(8)
        $arrOff  = $acc.ReadInt32(12)
        $arrSize = $acc.ReadInt32(16)
        if ($sig -ne 0x52545353) { return $null }          # 'RTSS'（LE 读出为 0x52545353）
        if ($entSize -lt 264 -or $arrSize -le 0 -or $arrSize -gt 4096) { return $null }
        $total = $entSize * $arrSize
        if ($total -le 0 -or $total -gt 64MB) { return $null }

        $big = New-Object 'byte[]' $total
        [void]$acc.ReadArray($arrOff, $big, 0, $total)

        for ($s = 0; $s -lt $arrSize; $s++) {
            $base = $s * $entSize
            $procId = [BitConverter]::ToInt32($big, $base)
            if ($procId -le 0) { continue }
            $start = $base + 4
            $end   = $start
            $limit = $start + 259
            while ($end -lt $limit -and $big[$end] -ne 0) { $end++ }
            if ($end -le $start) { continue }
            $full = [Text.Encoding]::GetEncoding(936).GetString($big, $start, $end - $start)
            if (-not $full) { continue }
            $leaf = $full
            $cut = $leaf.LastIndexOf('\')
            if ($cut -ge 0) { $leaf = $leaf.Substring($cut + 1) }
            $map[$procId] = @{ Name = $leaf; Path = $full }
        }
    } catch {
        return $null
    } finally {
        if ($acc) { $acc.Dispose() }
        if ($mmf) { $mmf.Dispose() }
    }
    return $map
}

function Get-HookTargets {
    # 返回 @{ PID = @{ Name; Dll } }
    $map = @{}
    foreach ($dllName in @('RTSSHooks64.dll', 'RTSSHooks.dll')) {
        $lines = & tasklist /m $dllName /fo csv /nh 2>$null
        if (-not $lines) { continue }
        foreach ($ln in @($lines)) {
            if ($ln -match '^"([^"]+)","(\d+)"') {
                $procId = [int]$Matches[2]
                if (-not $map.ContainsKey($procId)) {
                    $map[$procId] = @{ Name = $Matches[1]; Dll = $dllName }
                }
            }
        }
    }
    return $map
}

function Get-GfxTargets {
    # 返回 @{ PID = 'dxgi,d3d11' }
    $map = @{}
    foreach ($dllName in @('dxgi.dll', 'd3d11.dll', 'd3d12.dll', 'd3d9.dll', 'opengl32.dll', 'vulkan-1.dll')) {
        $lines = & tasklist /m $dllName /fo csv /nh 2>$null
        if (-not $lines) { continue }
        $tag = $dllName -replace '\.dll$', ''
        foreach ($ln in @($lines)) {
            if ($ln -match '^"([^"]+)","(\d+)"') {
                $procId = [int]$Matches[2]
                if ($map.ContainsKey($procId)) {
                    if ($map[$procId] -notlike "*$tag*") { $map[$procId] = $map[$procId] + ',' + $tag }
                } else {
                    $map[$procId] = $tag
                }
            }
        }
    }
    return $map
}

function Get-InjectVerdict {
    param($Cfg, $GlobalHook, $GlobalOSD, [string]$Gfx, [bool]$Tracked)
    # $Tracked = 该进程出现在 RTSS 共享内存 APP 数组里 = RTSS 真的钩住了它
    # 返回 @{ Text; Color; Osd; Rank }  Rank 越大越值得排查
    $effHook = if ($null -ne $Cfg.Hook) { $Cfg.Hook } else { $GlobalHook }
    $effOsd  = if ($null -ne $Cfg.Osd)  { $Cfg.Osd }  else { $GlobalOSD }

    if (-not $Tracked) {
        if ($null -ne $Cfg.Hook -and $Cfg.Hook -eq 0) {
            return @{ Text = '已排除 · 未注入'; Color = [Drawing.Color]::FromArgb(130, 138, 150); Osd = '—'; Rank = 0 }
        }
        return @{ Text = '仅加载 DLL · 未挂钩'; Color = [Drawing.Color]::FromArgb(130, 138, 150); Osd = '—'; Rank = 1 }
    }

    if ($null -ne $Cfg.Hook -and $Cfg.Hook -eq 0) {
        return @{ Text = '异常 · 已排除却已挂钩'; Color = [Drawing.Color]::FromArgb(186, 42, 42); Osd = '—'; Rank = 4 }
    }
    if ($effOsd -eq 1) {
        return @{ Text = '已注入 · OSD 开'; Color = [Drawing.Color]::FromArgb(22, 122, 66); Osd = '会显示'; Rank = 3 }
    }
    return @{ Text = '已注入 · OSD 关'; Color = [Drawing.Color]::FromArgb(160, 108, 12); Osd = '不显示'; Rank = 2 }
}

$script:mForm      = $null
$script:mTimer     = $null
$script:mRows      = @{}
$script:mState     = @{}
$script:mGfxCache  = @{}
$script:mGfxTick   = 0
$script:mPaused    = $false
$script:mShowDllOnly = $false
$script:mCounters  = @{ Total = 0; Live = 0; Osd = 0; Excluded = 0 }

function Get-MonInsertIndex {
    # 在列表中按启动时间倒序找插入位置；拿不到启动时间的排到最后
    param($StartTime)
    if (-not $StartTime) { return $script:mList.Items.Count }
    for ($i = 0; $i -lt $script:mList.Items.Count; $i++) {
        $other = $script:mState[$script:mList.Items[$i].Tag]
        if (-not $other -or -not $other.StartTime) { continue }
        if ($other.StartTime -lt $StartTime) { return $i }
    }
    return $script:mList.Items.Count
}

function Update-InjectMonitor {
    if ($script:mPaused) { return }
    if (-not $script:mForm -or $script:mForm.IsDisposed) { return }

    $now     = Get-Date
    $tracked = Get-RtssTrackedApps
    $shmOk   = ($null -ne $tracked)
    if (-not $shmOk) { $tracked = @{} }

    $hooks = @{}
    if ($script:mShowDllOnly) { $hooks = Get-HookTargets }

    $all = @{}
    foreach ($procId in @($tracked.Keys)) { $all[$procId] = $tracked[$procId] }
    foreach ($procId in @($hooks.Keys)) {
        if (-not $all.ContainsKey($procId)) { $all[$procId] = $hooks[$procId] }
    }

    $gFlags   = Read-CfgFlags $GlobalCfgPath
    $gHook    = if ($null -ne $gFlags.Hook) { $gFlags.Hook } else { 1 }
    $gOsd     = if ($null -ne $gFlags.Osd)  { $gFlags.Osd }  else { 1 }

    $live = 0; $osdCount = 0; $excluded = 0; $trackedCount = 0

    foreach ($procId in @($all.Keys)) {
        $info = $all[$procId]
        $isTracked = $tracked.ContainsKey($procId)
        if ($isTracked) { $trackedCount++ }
        $st = $script:mState[$procId]

        $isNew = $false
        if (-not $st -or $st.Name -ne $info.Name) {
            $isNew = $true
            $startTime = $null
            $exePath = if ($info.Path) { $info.Path } else { '' }
            try {
                $p = Get-Process -Id $procId -ErrorAction Stop
                $startTime = $p.StartTime
                if (-not $exePath) { $exePath = $p.Path }
            } catch {}
            $st = @{
                Name = $info.Name; FirstSeen = $now
                StartTime = $startTime; Path = $exePath; ExitedAt = $null
                BackNormalAt = $now.AddSeconds(8)
            }
            $script:mState[$procId] = $st
            Write-Log ('监控 ' + $(if ($isTracked) { 'RTSS 已挂钩 ' } else { '仅加载 DLL ' }) + $info.Name + ' pid=' + $procId)
        }
        $st.ExitedAt = $null
        if ($info.Path) { $st.Path = $info.Path }

        $cfg     = Read-CfgFlags (Join-Path $ProfilesDir ($info.Name + '.cfg'))
        $verdict = Get-InjectVerdict $cfg $gHook $gOsd '' $isTracked

        if ($verdict.Rank -eq 2 -or $verdict.Rank -eq 3) { $live++ }
        if ($verdict.Rank -eq 3) { $osdCount++ }
        if ($verdict.Rank -eq 0) { $excluded++ }

        $cfgText   = if ($cfg.Exists) { '独立 cfg' } else { '继承 Global' }
        $startText = if ($st.StartTime) { $st.StartTime.ToString('MM-dd HH:mm') } else { '—' }

        $row = $script:mRows[$procId]
        if (-not $row) {
            $row = New-Object Windows.Forms.ListViewItem -ArgumentList $info.Name
            [void]$row.SubItems.Add([string]$procId)
            [void]$row.SubItems.Add('')
            [void]$row.SubItems.Add('')
            [void]$row.SubItems.Add('')
            [void]$row.SubItems.Add('')
            [void]$row.SubItems.Add('')
            [void]$row.SubItems.Add('')
            $row.Tag = $procId
            if ($isNew) {
                $row.BackColor = [Drawing.Color]::FromArgb(226, 246, 232)
            }
            $script:mRows[$procId] = $row
            # 按进程启动时间倒序插入：最近启动（= 最近被注入）的排最上面
            $at = Get-MonInsertIndex $st.StartTime
            $script:mList.Items.Insert($at, $row)
        }

        $row.SubItems[2].Text = $verdict.Text
        $row.SubItems[3].Text = $verdict.Osd
        $row.SubItems[4].Text = $startText
        $row.SubItems[5].Text = $st.FirstSeen.ToString('HH:mm:ss')
        $row.SubItems[6].Text = $cfgText
        $row.SubItems[7].Text = $st.Path
        $row.ForeColor = $verdict.Color

        if ($row.BackColor -ne [Drawing.Color]::White -and $now -gt $st.BackNormalAt) {
            $row.BackColor = [Drawing.Color]::White
        }
    }

    # 已退出的进程：变灰保留 3 分钟，便于对照时间线
    foreach ($procId in @($script:mState.Keys)) {
        if ($all.ContainsKey($procId)) { continue }
        $st = $script:mState[$procId]
        if (-not $st.ExitedAt) {
            $st.ExitedAt = $now
            $row = $script:mRows[$procId]
            if ($row) {
                $row.SubItems[2].Text = '已退出'
                $row.ForeColor = [Drawing.Color]::FromArgb(178, 184, 194)
                $row.BackColor = [Drawing.Color]::White
            }
            continue
        }
        if (($now - $st.ExitedAt).TotalSeconds -gt 180) {
            $row = $script:mRows[$procId]
            if ($row) { $script:mList.Items.Remove($row) }
            $script:mRows.Remove($procId)
            $script:mState.Remove($procId)
        }
    }

    $script:mCounters.Total = $trackedCount
    $script:mCounters.Live = $live
    $script:mCounters.Osd = $osdCount
    $script:mCounters.Excluded = $excluded

    $rtssAlive = [bool](Get-Process -Name RTSS -ErrorAction SilentlyContinue)
    $shmText = if ($shmOk) { '共享内存已读' } else { '共享内存读不到' }
    $script:mHead.Text = ("RTSS {0} · {1}   |   全局 Hook={2} OSD={3}   |   RTSS 已挂钩 {4} 个，其中 OSD 开 {5} 个，已排除 {6} 个   |   列表 {7} 行" -f `
        $(if ($rtssAlive) { '运行中' } else { '未运行' }), $shmText, $gHook, $gOsd, $trackedCount, $osdCount, $excluded, $script:mList.Items.Count)
}

function Get-MonSelectedProcId {
    if (-not $script:mList) { return $null }
    if ($script:mList.SelectedItems.Count -eq 0) { return $null }
    return $script:mList.SelectedItems[0].Tag
}

function Set-MonStatus {
    param([string]$Text, $Color)
    if (-not $script:mStatus) { return }
    $script:mStatus.Text = $Text
    if ($Color) { $script:mStatus.ForeColor = $Color } else { $script:mStatus.ForeColor = $muted }
}

function Show-InjectMonitor {
    if ($script:mForm -and -not $script:mForm.IsDisposed) {
        $script:mForm.Activate()
        return
    }

    $script:mRows  = @{}
    $script:mState = @{}
    $script:mGfxCache = @{}
    $script:mGfxTick = 0
    $script:mPaused = $false

    $mForm = New-Object Windows.Forms.Form
    $mForm.Text          = 'RTSS 注入监控 · 谁被注入了、谁在显示 OSD'
    $mForm.ClientSize    = New-Object Drawing.Size -ArgumentList 1000, 620
    $mForm.StartPosition = 'CenterParent'
    $mForm.MinimumSize   = New-Object Drawing.Size -ArgumentList 900, 500
    $mForm.BackColor     = $bg
    $mForm.Font          = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 9
    try { $mForm.Icon = [Drawing.Icon]::ExtractAssociatedIcon($RtssExe) } catch {}
    $script:mForm = $mForm

    $mHead = New-Object Windows.Forms.Label
    $mHead.Text      = '正在扫描…'
    $mHead.ForeColor = [Drawing.Color]::FromArgb(40, 56, 80)
    $mHead.Font      = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 9, ([Drawing.FontStyle]::Bold)
    [void](Place $mHead 14 10 972 20 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))
    $script:mHead = $mHead

    $mHint = New-Object Windows.Forms.Label
    $mHint.Text      = '数据来自 RTSS 共享内存的 APP 数组 —— 只有被 RTSS 真正钩住的进程才会登记。双击某行可加进排除列表。'
    $mHint.ForeColor = $muted
    $mHint.Font      = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 8.5
    [void](Place $mHint 14 32 690 18 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Left))

    $script:chkDll = New-Object Windows.Forms.CheckBox
    $script:chkDll.Text      = '同时显示「仅加载 DLL」的进程'
    $script:chkDll.ForeColor = [Drawing.Color]::FromArgb(52, 62, 78)
    $script:chkDll.Font      = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 8.5
    $script:chkDll.Checked   = [bool]$script:mShowDllOnly
    [void](Place $script:chkDll 706 28 280 22 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Right))

    $mList = New-Object Windows.Forms.ListView
    $mList.View          = 'Details'
    $mList.FullRowSelect = $true
    $mList.GridLines     = $true
    $mList.HideSelection = $false
    $mList.BorderStyle   = 'FixedSingle'
    $mList.BackColor     = [Drawing.Color]::White
    [void]$mList.Columns.Add('进程', 160)
    [void]$mList.Columns.Add('PID', 60)
    [void]$mList.Columns.Add('状态', 152)
    [void]$mList.Columns.Add('OSD', 64)
    [void]$mList.Columns.Add('启动于（注入时间）', 122)
    [void]$mList.Columns.Add('首次发现', 78)
    [void]$mList.Columns.Add('生效配置', 92)
    [void]$mList.Columns.Add('路径', 244)
    [void](Place $mList 14 54 972 476 ([Windows.Forms.AnchorStyles]::Top -bor [Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))
    $script:mList = $mList

    $mBar = New-Object Windows.Forms.Panel
    $mBar.BackColor = $bg
    [void](Place $mBar 14 540 972 38 ([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))

    $script:mBtnPause  = New-Btn '暂停扫描'   0   100 'normal'
    $mBtnNow    = New-Btn '立即刷新'   108 90  'info'
    $mBtnExp    = New-Btn '导出 CSV'   206 90  'normal'
    $mBtnExcl   = New-Btn '加入排除列表' 304 118 'primary'
    $mBtnLocate = New-Btn '打开所在目录' 430 110 'normal'
    $mBtnKill   = New-Btn '结束进程'   548 90  'normal'
    $mBtnReset  = New-Btn '清空记录'   646 90  'normal'
    $mBar.Controls.AddRange(@($script:mBtnPause, $mBtnNow, $mBtnExp, $mBtnExcl, $mBtnLocate, $mBtnKill, $mBtnReset))

    $script:mStatus = New-Object Windows.Forms.Label
    $script:mStatus.ForeColor = $muted
    $script:mStatus.Font      = New-Object Drawing.Font -ArgumentList 'Microsoft YaHei UI', 8.5
    [void](Place $script:mStatus 14 584 972 20 ([Windows.Forms.AnchorStyles]::Bottom -bor [Windows.Forms.AnchorStyles]::Left -bor [Windows.Forms.AnchorStyles]::Right))

    $mForm.Controls.AddRange(@($mHead, $mHint, $script:chkDll, $mList, $mBar, $script:mStatus))

    $mMenu = New-Object Windows.Forms.ContextMenuStrip
    $miExcl   = $mMenu.Items.Add('加入排除列表（不再注入）')
    $miLocate = $mMenu.Items.Add('打开所在目录')
    $miCopy   = $mMenu.Items.Add('复制完整路径')
    [void]$mMenu.Items.Add('-')
    $miKill   = $mMenu.Items.Add('结束该进程')

    $mList.ContextMenuStrip = $mMenu

    $doExclude = {
        $procId = Get-MonSelectedProcId
        if (-not $procId) { Set-MonStatus '先选中一行' $warnCol; return }
        $st = $script:mState[$procId]
        if (-not $st -or -not $st.Path) { Set-MonStatus '拿不到该进程的可执行文件路径，请用「打开所在目录」手动确认' $badColor; return }
        try {
            $p = Write-ProfileText $st.Path
            Write-Log ('监控窗口写入排除 ' + $st.Name + ' -> ' + $p)
            Set-MonStatus ("已写入 " + $p + " · 重启 RTSS 后对新建程序生效") $okColor
            Update-InjectMonitor
        } catch {
            Set-MonStatus ('写入失败：' + $_.Exception.Message) $badColor
        }
    }

    $script:mBtnPause.Add_Click({
        $script:mPaused = -not $script:mPaused
        if ($script:mPaused) {
            $script:mBtnPause.Text = '继续扫描'
            Set-MonStatus '已暂停，列表停在当前状态' $warnCol
        } else {
            $script:mBtnPause.Text = '暂停扫描'
            Set-MonStatus '已恢复' $okColor
            Update-InjectMonitor
        }
    })

    $mBtnNow.Add_Click({
        Update-InjectMonitor
        Set-MonStatus ('已手动刷新 · ' + (Get-Date -Format 'HH:mm:ss')) $okColor
    })

    $mBtnExp.Add_Click({
        $dlg = New-Object Windows.Forms.SaveFileDialog
        $dlg.Title = '导出注入监控结果'
        $dlg.Filter = 'CSV (*.csv)|*.csv'
        $dlg.FileName = ('rtss-inject-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.csv')
        if ($dlg.ShowDialog() -ne 'OK') { return }
        $sb = New-Object System.Text.StringBuilder
        $heads = @('进程', 'PID', '状态', 'OSD', '注入时间', '首次发现', '生效配置', '路径')
        [void]$sb.AppendLine(($heads -join ','))
        foreach ($row in $script:mList.Items) {
            $cells = @()
            for ($c = 0; $c -lt $row.SubItems.Count; $c++) {
                $v = $row.SubItems[$c].Text -replace '"', '""'
                $cells += ('"' + $v + '"')
            }
            [void]$sb.AppendLine(($cells -join ','))
        }
        try {
            [IO.File]::WriteAllText($dlg.FileName, $sb.ToString(), (New-Object System.Text.UTF8Encoding -ArgumentList $true))
            Set-MonStatus ('已导出 ' + $dlg.FileName) $okColor
        } catch {
            Set-MonStatus ('导出失败：' + $_.Exception.Message) $badColor
        }
    })

    $mBtnExcl.Add_Click($doExclude)
    $miExcl.Add_Click($doExclude)

    $mBtnLocate.Add_Click({
        $procId = Get-MonSelectedProcId
        if (-not $procId) { return }
        $st = $script:mState[$procId]
        if ($st -and $st.Path) { Start-Process explorer.exe -ArgumentList ('/select,"' + $st.Path + '"') }
        else { Set-MonStatus '拿不到路径（可能是受保护进程）' $warnCol }
    })
    $miLocate.Add_Click({
        $procId = Get-MonSelectedProcId
        if (-not $procId) { return }
        $st = $script:mState[$procId]
        if ($st -and $st.Path) { Start-Process explorer.exe -ArgumentList ('/select,"' + $st.Path + '"') }
    })

    $miCopy.Add_Click({
        $procId = Get-MonSelectedProcId
        if (-not $procId) { return }
        $st = $script:mState[$procId]
        if ($st -and $st.Path) { Set-Clipboard -Value $st.Path; Set-MonStatus '路径已复制' $okColor }
    })

    $mBtnKill.Add_Click({
        $procId = Get-MonSelectedProcId
        if (-not $procId) { return }
        $st = $script:mState[$procId]
        $nm = if ($st) { $st.Name } else { "PID $procId" }
        $r = [Windows.Forms.MessageBox]::Show("结束 $nm （PID $procId）？`r`n`r`n未保存的数据会丢失。", '确认', 'YesNo', 'Warning')
        if ($r -ne 'Yes') { return }
        try {
            Stop-Process -Id $procId -Force -ErrorAction Stop
            Set-MonStatus ("已结束 $nm") $warnCol
            Update-InjectMonitor
        } catch {
            Set-MonStatus ('结束失败：' + $_.Exception.Message) $badColor
        }
    })
    $miKill.Add_Click({
        $procId = Get-MonSelectedProcId
        if (-not $procId) { return }
        try { Stop-Process -Id $procId -Force -ErrorAction Stop; Update-InjectMonitor } catch {}
    })

    $mBtnReset.Add_Click({
        $script:mList.Items.Clear()
        $script:mRows = @{}
        $script:mState = @{}
        Set-MonStatus '记录已清空，正在重新扫描…'
        Update-InjectMonitor
    })

    $mList.Add_DoubleClick($doExclude)

    $script:chkDll.Add_CheckedChanged({
        $script:mShowDllOnly = $script:chkDll.Checked
        $script:mList.Items.Clear()
        $script:mRows = @{}
        Set-MonStatus $(if ($script:mShowDllOnly) { '已开启：额外列出加载了 hook DLL 但没挂钩的进程（噪音项）' } else { '已关闭：只显示 RTSS 真正挂钩的进程' })
        Update-InjectMonitor
    })

    $script:mTimer = New-Object Windows.Forms.Timer
    $script:mTimer.Interval = 2000
    $script:mTimer.Add_Tick({ Update-InjectMonitor })
    $script:mTimer.Start()

    $mForm.Add_FormClosed({
        if ($script:mTimer) { $script:mTimer.Stop(); $script:mTimer.Dispose(); $script:mTimer = $null }
        $script:mForm = $null
        $script:mRows = @{}
        $script:mState = @{}
        Write-Log '监控窗口关闭'
    })

    Update-InjectMonitor

    if ($script:mState.Count -eq 0) {
        Set-MonStatus '当前没有进程加载 RTSS hook DLL —— RTSS 可能没在运行，或者勾了「服务级」注入模式' $warnCol
    } else {
        Set-MonStatus ('扫描中，每 2 秒刷新 · 新增的会绿底高亮 8 秒 · 日志: ' + $LogFile)
    }

    [void]$mForm.ShowDialog($form)
}

$btnMonitor.Add_Click({ Show-InjectMonitor })

if (-not (Test-Path -LiteralPath $ProfilesDir)) {
    Set-Status "找不到 RTSS 配置目录：$ProfilesDir" $badColor
    Write-Log ('Profiles 目录不存在: ' + $ProfilesDir)
} else {
    $cnt = @(Get-ChildItem -LiteralPath $ProfilesDir -Filter '*.cfg' -File -ErrorAction SilentlyContinue).Count
    Set-Status "已以管理员身份运行 · Profiles 目录现有 $cnt 个程序配置 · 日志: $LogFile"
}

if ($fileList.Count -gt 0) { Add-Candidates -Paths $fileList }

[void]$form.ShowDialog()
Write-Log '窗口关闭，退出'
