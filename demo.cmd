@echo off
setlocal
cd /d "%~dp0"
set "JZY_DEMO=1"
set "JZY_BIND=127.0.0.1"
echo Local demo only. Press Ctrl+C to exit.
echo Inbox: http://127.0.0.1:17860/
start "" "http://127.0.0.1:17860/"
jiezheyong.exe
if errorlevel 1 pause
