@echo off
rem php-dev launcher for cmd.exe. Runs php-dev in PowerShell 7.
where pwsh >nul 2>nul || (echo php-dev needs PowerShell 7. Install it with: scoop install pwsh 1>&2 & exit /b 1)
pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\windows\php-dev.ps1" %*