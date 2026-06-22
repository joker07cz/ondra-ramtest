@echo off
setlocal enabledelayedexpansion

set SJASMPLUS=tools\sjasmplus-1.23.1.win\sjasmplus.exe
set SRC=src/ramtest.asm
set OUTDIR=build

if not exist %OUTDIR% mkdir %OUTDIR%

set DEFINES=
for %%A in (%*) do (
    if "%%A"=="SERIAL"     set DEFINES=!DEFINES! --define SERIAL
    if "%%A"=="RETENTION"  set DEFINES=!DEFINES! --define RETENTION
)

%SJASMPLUS% %DEFINES% --lst=%OUTDIR%\ramtest.lst --raw=%OUTDIR%\ramtest.bin %SRC%

if %ERRORLEVEL%==0 (
    echo.
    echo Build OK: %OUTDIR%\ramtest.bin
) else (
    echo.
    echo Build FAILED
    exit /b 1
)
