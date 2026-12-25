@echo off
chcp 65001 >nul
title PanVK kbase - one click deploy (Mali-G610)
cd /d "%~dp0"
echo.
echo Starting PowerShell deployer...
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0configure.ps1" %*
if errorlevel 1 (
  echo.
  echo Deployer exited with an error. Read the messages above.
  pause
)
