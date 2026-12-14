@echo off
chcp 65001 >nul
title Cai dat MrT Tube
echo.
echo  ==========================================
echo    Cai dat MrT Tube - nghe nhac YouTube
echo    khong quang cao
echo  ==========================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
echo.
pause
