@echo off
rem Double-click me to build the Fhemt app file for Google Play.
rem Only check, build nothing:  release.cmd -CheckOnly
title Fhemt release
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0release.ps1" %*
set CODE=%ERRORLEVEL%
echo.
pause
exit /b %CODE%
