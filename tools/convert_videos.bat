@echo off
setlocal enabledelayedexpansion
:: Convierte las 26 cinematicas .avi de Leap of Fate (PC/Steam) a .mp4 (H.264) para Android.
:: Uso: arrastra la carpeta "LoF_Data" sobre este script, o ejecutalo dentro de la carpeta del juego.

set "TARGET=%~1"
if "%TARGET%"=="" set "TARGET=%~dp0"

if exist "%TARGET%\LoF_Data\StreamingAssets\Windows" (
    set "WINDIR=%TARGET%\LoF_Data\StreamingAssets\Windows"
) else if exist "%TARGET%\StreamingAssets\Windows" (
    set "WINDIR=%TARGET%\StreamingAssets\Windows"
) else if exist "%TARGET%\Intro_LoF.avi" (
    set "WINDIR=%TARGET%"
) else (
    echo [ERROR] No se encontro LoF_Data\StreamingAssets\Windows en: "%TARGET%"
    echo Arrastra la carpeta del juego ^(o LoF_Data^) sobre este archivo .bat.
    pause
    exit /b 1
)

where ffmpeg >nul 2>&1
if errorlevel 1 (
    echo [ERROR] No se encontro ffmpeg en PATH.
    echo Instalalo con: winget install Gyan.FFmpeg
    pause
    exit /b 1
)

echo Convirtiendo videos .avi a .mp4 en: "%WINDIR%"
set /a COUNT=0
for %%F in ("%WINDIR%\*.avi") do (
    set /a COUNT+=1
    set "OUT=%%~dpnF.mp4"
    echo [!COUNT!] %%~nxF -^> %%~nF.mp4
    ffmpeg -y -v error -stats -i "%%F" -an -c:v libx264 -profile:v main -pix_fmt yuv420p -crf 22 -preset fast -movflags +faststart "!OUT!"
)

echo.
echo Listo! Se convirtieron !COUNT! videos a .mp4.
echo Ahora copia la carpeta LoF_Data a tu dispositivo Android ^(puedes omitir los .avi para ahorrar ~666 MB^).
pause
