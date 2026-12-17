@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
start "" powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%SCRIPT_DIR%Invoke-ClaudeRTL.ps1" -Gui
endlocal
