<#
.SYNOPSIS
    由 src 下的 PowerShell 源码重新生成 dist 下的单文件 .cmd。

.DESCRIPTION
    单文件 .cmd 的结构是：cmd 头（负责提权 + 读取自身并执行后半段）
    + 一行 #PS-BEGIN# 标记 + 完整的 PowerShell 源码。
    这样同一个 .ps1 既能单独运行，也能塞进 cmd 里分发，源码只有一份。

    头部文件位于 build\headers\*.header.cmd，必须保持纯 ASCII，
    否则 cmd.exe 在非中文代码页下会解析出错。

.EXAMPLE
    .\make-cmd.ps1
    .\make-cmd.ps1 -Verify      # 生成后顺便校验标记唯一性与语法
#>
[CmdletBinding()]
param(
    [switch]$Verify
)

$ErrorActionPreference = 'Stop'

$Root      = Split-Path -Parent $PSScriptRoot
$HeaderDir = Join-Path $PSScriptRoot 'headers'
$Marker    = '#PS-' + 'BEGIN#'

$targets = @(
    [pscustomobject]@{
        Name   = 'AddProgram'
        Header = Join-Path $HeaderDir 'add-program.header.cmd'
        Source = Join-Path $Root 'src\Add-RTSSProgram.ps1'
        Output = Join-Path $Root 'dist\RTSS-AddProgram.cmd'
    },
    [pscustomobject]@{
        Name   = 'Silent'
        Header = Join-Path $HeaderDir 'silent.header.cmd'
        Source = Join-Path $Root 'src\Set-RTSSSilentMode.ps1'
        Output = Join-Path $Root 'dist\RTSS-SilentMode.cmd'
    }
)

$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false

foreach ($t in $targets) {
    if (-not (Test-Path -LiteralPath $t.Source)) { throw "源文件不存在: $($t.Source)" }
    if (-not (Test-Path -LiteralPath $t.Header)) { throw "头部文件不存在: $($t.Header)" }

    $header = [IO.File]::ReadAllText($t.Header)
    $source = [IO.File]::ReadAllText($t.Source)

    # 统一为 CRLF，去掉源码自身的 BOM 与首尾空行
    $header = $header.Replace("`r`n", "`n").Replace("`n", "`r`n")
    $source = $source.TrimStart([char]0xFEFF).TrimStart("`r", "`n").TrimEnd()
    $source = $source.Replace("`r`n", "`n").Replace("`n", "`r`n")

    if ($header -match 'PS-BEGIN') {
        throw "头部文件里出现了 PS-BEGIN 字样，会导致标记定位错位: $($t.Header)"
    }

    $content = $header + $Marker + "`r`n" + $source + "`r`n"

    $dir = Split-Path -Parent $t.Output
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllText($t.Output, $content, $utf8NoBom)

    $size = (Get-Item -LiteralPath $t.Output).Length
    Write-Host ("[生成] {0,-12} -> {1}  ({2} 字节)" -f $t.Name, (Split-Path $t.Output -Leaf), $size) -ForegroundColor Green

    if ($Verify) {
        # 1) 标记必须只出现一次（否则 LastIndexOf 之外的一切定位方式都会错）
        $hits = ([regex]::Matches($content, [regex]::Escape($Marker))).Count
        if ($hits -ne 1) { throw "标记出现 $hits 次，应为 1 次: $($t.Output)" }

        # 2) 内嵌脚本语法检查
        $idx = $content.LastIndexOf($Marker)
        $ps  = $content.Substring($idx + $Marker.Length).TrimStart("`r", "`n")
        $tmp = Join-Path $env:TEMP ("rtss_check_" + $t.Name + ".ps1")
        [IO.File]::WriteAllText($tmp, $ps, (New-Object System.Text.UTF8Encoding -ArgumentList $true))
        $errs = $null; $tokens = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($tmp, [ref]$tokens, [ref]$errs)
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        if ($errs -and $errs.Count -gt 0) {
            $errs | Select-Object -First 5 | ForEach-Object { Write-Host ("    行 {0}: {1}" -f $_.Extent.StartLineNumber, $_.Message) -ForegroundColor Red }
            throw "内嵌脚本语法错误: $($t.Output)"
        }
        Write-Host "         标记唯一 + 语法通过" -ForegroundColor DarkGray
    }
}

Write-Host "`n完成。" -ForegroundColor Cyan
