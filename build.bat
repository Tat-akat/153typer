@echo off
chcp 65001 >nul
setlocal

set "AHK=C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe"
set "BASE=C:\Program Files\AutoHotkey\Compiler\Unicode 64-bit.bin"

if not exist "%AHK%" (
    echo 找不到 Ahk2Exe.exe，请确认 AutoHotkey v1.1 已安装。
    pause
    exit /b 1
)

"%AHK%" /in "%~dp0153Typer.ahk" /out "%~dp0153代打.exe" /icon "%~dp0app.ico" /base "%BASE%" /silent

if exist "%~dp0153代打.exe" (
    echo 编译完成：153代打.exe
) else (
    echo 编译失败，检查 153Typer.ahk 是否有语法错误。
)
pause
