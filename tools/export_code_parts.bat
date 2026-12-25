@echo off
setlocal
cd /d "%~dp0.."
python tools\export_code_parts.py %*
if errorlevel 1 (
    echo [ERROR] Export failed with exit code %errorlevel%.
    exit /b %errorlevel%
)
echo [DONE] All 4 code parts exported to dist\
