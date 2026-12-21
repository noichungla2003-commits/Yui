@echo off
setlocal
set "YUI_ADB=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
if not exist "%YUI_ADB%" set "YUI_ADB=adb.exe"
"%YUI_ADB%" -d reverse tcp:8765 tcp:8765
if errorlevel 1 (echo Connect one Android phone, enable USB debugging and accept the prompt on the phone.) else (echo Yui USB connected. Keep the Windows server running.)
pause
