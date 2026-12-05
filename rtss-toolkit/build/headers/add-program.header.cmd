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
