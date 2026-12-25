@echo off
setlocal
set "PATH=%USERPROFILE%\.rokit\bin;%PATH%"
echo [build_dev_place] Building Rojo place -> dist\build.rbxl ...
rojo build default.project.json -o dist/build.rbxl
if errorlevel 1 exit /b %errorlevel%
echo [build_dev_place] Baking Studio Edit-Mode visual previews ...
lune run tools/bake_studio_preview
if errorlevel 1 exit /b %errorlevel%
echo [build_dev_place] Done! Open dist\build.rbxl in Roblox Studio.
endlocal
