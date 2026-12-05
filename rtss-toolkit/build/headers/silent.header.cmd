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
