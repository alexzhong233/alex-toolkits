<#
.SYNOPSIS
    用 ps2exe 把 src 下的脚本编译成单个 exe。

.DESCRIPTION
    需要 PowerShell 5.1（Windows PowerShell），ps2exe 模块会自动检查。
    没装模块时加 -InstallModule 让脚本自己装（当前用户范围，不需要管理员）。

    产物：
      bin\RTSS-AddProgram.exe    窗口程序，无控制台，清单带 requireAdministrator
      bin\RTSS-SilentMode.exe    控制台程序，清单带 requireAdministrator

    说明：ps2exe 生成的是「宿主 exe + 内嵌脚本」，不是原生编译。
    exe 仍然依赖系统里存在的 PowerShell 运行时，也能被 `-extract` 取出脚本。

.PARAMETER Target
    编译哪个目标：AddProgram / Silent / All（默认）。

.PARAMETER Icon
    图标文件路径（.ico）。不填就用默认图标。
    想用 RTSS 的图标可以先用工具把 RTSS.exe 的图标导出成 ico。

.PARAMETER Version
    写入 exe 版本信息的版本号，默认 1.0.0.0。

.PARAMETER Console
    让 AddProgram 编译成带控制台的版本（便于调试或使用 -Cli 模式）。

.PARAMETER DpiAware
    开启 WinForms 的 PerMonitorV2 DPI 感知。代价是 ps2exe 会强制生成一个
    同名的 .exe.config，产物就不是单文件了，所以默认关闭。

.PARAMETER InstallModule
    未检测到 ps2exe 时自动安装。

.EXAMPLE
    .\build-exe.ps1

.EXAMPLE
    .\build-exe.ps1 -Target AddProgram -Console -Icon .\rtss.ico
#>
[CmdletBinding()]
param(
    [ValidateSet('AddProgram', 'Silent', 'All')]
    [string]$Target = 'All',
    [string]$Icon = '',
    [string]$Version = '1.0.0.0',
    [switch]$Console,
    [switch]$DpiAware,
    [switch]$InstallModule
)

$ErrorActionPreference = 'Stop'

$Root   = Split-Path -Parent $PSScriptRoot
$SrcDir = Join-Path $Root 'src'
$OutDir = Join-Path $Root 'bin'

if ($PSVersionTable.PSEdition -eq 'Core') {
    Write-Warning 'ps2exe 需要在 Windows PowerShell 5.1 下运行；当前是 PowerShell 7，可能失败。'
    Write-Warning '建议改用：powershell.exe -File .\build-exe.ps1'
}

# ---- 准备 ps2exe ----
if (-not (Get-Command Invoke-PS2EXE -ErrorAction SilentlyContinue)) {
    if (-not $InstallModule) {
        throw '未安装 ps2exe。请先执行：Install-Module ps2exe -Scope CurrentUser -Force，或加 -InstallModule 让本脚本自动安装。'
    }
    Write-Host '[安装] ps2exe 模块（当前用户范围）…' -ForegroundColor Yellow
    Install-Module ps2exe -Scope CurrentUser -Force -AllowClobber
}

$Ps2ExeCmd = Get-Command Invoke-PS2EXE

if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# 只传当前 ps2exe 版本真正支持的参数，避免升级/降级后报错
function Set-Opt {
    param([hashtable]$Splat, [string]$Name, $Value)
    if ($Ps2ExeCmd.Parameters.ContainsKey($Name)) { $Splat[$Name] = $Value }
    else { Write-Host ("       (跳过不支持的参数 -{0})" -f $Name) -ForegroundColor DarkGray }
}

$jobs = @()
if ($Target -in @('AddProgram', 'All')) {
    $jobs += [pscustomobject]@{
        Script  = 'Add-RTSSProgram.ps1'
        Exe     = 'RTSS-AddProgram.exe'
        Title   = 'RTSS 添加程序'
        Desc    = '把程序拖进来，加入 RTSS 排除列表（应用程序检测级别 = 无）'
        Gui     = (-not $Console)
        Admin   = $true
    }
}
if ($Target -in @('Silent', 'All')) {
    $jobs += [pscustomobject]@{
        Script  = 'Set-RTSSSilentMode.ps1'
        Exe     = 'RTSS-SilentMode.exe'
        Title   = 'RTSS 静默模式'
        Desc    = '把 RTSS 配置里的 Silent 置为 1，隐藏「components cannot be hooked」提示'
        Gui     = $false
        Admin   = $true
    }
}

foreach ($j in $jobs) {
    $in  = Join-Path $SrcDir $j.Script
    $out = Join-Path $OutDir $j.Exe
    if (-not (Test-Path -LiteralPath $in)) { throw "源文件不存在: $in" }

    $splat = @{
        inputFile   = $in
        outputFile  = $out
        title       = $j.Title
        description = $j.Desc
        product     = 'RTSS Toolkit'
        version     = $Version
    }
    Set-Opt $splat 'company'   'rtss-toolkit'
    Set-Opt $splat 'copyright' 'MIT License'
    Set-Opt $splat 'STA'       $true        # WinForms / 拖放必须 STA
    Set-Opt $splat 'x64'       $true
    Set-Opt $splat 'requireAdmin' $j.Admin  # 清单里写 requireAdministrator，双击直接弹 UAC
    if ($j.Gui) {
        Set-Opt $splat 'noConsole' $true
        # 注意：-winFormsDPIAware 会强制生成 .exe.config，产物就不再是单文件，
        # 所以只有显式加 -DpiAware 时才开启。
        if ($DpiAware) {
            Set-Opt $splat 'DPIAware'         $true
            Set-Opt $splat 'winFormsDPIAware' $true
        }
    }
    if ($Icon) {
        if (-not (Test-Path -LiteralPath $Icon)) { throw "图标文件不存在: $Icon" }
        Set-Opt $splat 'iconFile' (Resolve-Path -LiteralPath $Icon).Path
    }

    Write-Host ("[编译] {0}  ->  {1}" -f $j.Script, $j.Exe) -ForegroundColor Cyan
    & $Ps2ExeCmd @splat

    if (Test-Path -LiteralPath $out) {
        $size = [Math]::Round((Get-Item -LiteralPath $out).Length / 1KB, 1)
        Write-Host ("       成功，{0} KB" -f $size) -ForegroundColor Green
    } else {
        Write-Host '       失败：没有产出文件' -ForegroundColor Red
    }
}

Write-Host "`n产物目录: $OutDir" -ForegroundColor Cyan
Get-ChildItem -LiteralPath $OutDir -Filter '*.exe' -ErrorAction SilentlyContinue |
    Select-Object Name, @{n = 'KB'; e = { [Math]::Round($_.Length / 1KB, 1) } } |
    Format-Table -AutoSize
