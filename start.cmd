@echo off
setlocal
cd /d "%~dp0"
chcp 65001 >nul
set "JZY_DEMO=0"
echo 接着用 - 仅限可信局域网，HTTP 明文，请勿发送敏感资料。
echo.
ipconfig | findstr /i "IPv4"
echo.
set "JZY_BIND=127.0.0.1"
set /p "JZY_BIND=输入这台电脑的局域网 IPv4 地址，直接回车仅在本机使用："
echo 电脑收件箱 http://127.0.0.1:17860/   按 Ctrl+C 退出
start "" "http://127.0.0.1:17860/"
jiezheyong.exe
if errorlevel 1 pause
