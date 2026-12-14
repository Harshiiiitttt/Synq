@echo off
setlocal
title Synq - Local file sharing
cd /d "%~dp0"
if not exist ".venv\Scripts\python.exe" goto setup
if not exist "apps\web\dist\index.html" goto setup
echo Synq uses unencrypted HTTP. Only share on a trusted private network.
echo Keep this window open while sharing.
cd apps\desktop-host
"..\..\.venv\Scripts\python.exe" -m synq --http --open %*
if errorlevel 1 pause
exit /b

:setup
echo Set up the Python environment and build the web app first. See README.md.
pause
exit /b 1
