@echo off
cd /d "%~dp0"
if exist "%ProgramFiles%\Tesseract-OCR\tesseract.exe" set "TESSERACT=%ProgramFiles%\Tesseract-OCR\tesseract.exe"
where py >nul 2>&1
if errorlevel 1 (python server\app.py %*) else (py -3 server\app.py %*)
pause
