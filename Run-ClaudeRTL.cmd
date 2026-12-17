@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
if "%~1"=="" (
    powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Invoke-ClaudeRTL.ps1" -Status
) else (
    powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Invoke-ClaudeRTL.ps1" %*
)
endlocal
