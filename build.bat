@echo off
setlocal enabledelayedexpansion

set SJASMPLUS=tools\sjasmplus-1.23.1.win\sjasmplus.exe
set SRC=src/ramtest.asm
set OUTDIR=build

if not exist %OUTDIR% mkdir %OUTDIR%

set FAIL=0

call :build ""                                ramtest
call :build "--define SERIAL"                  ramtest_serial
call :build "--define RETENTION"               ramtest_retention
call :build "--define SERIAL --define RETENTION" ramtest_serial_retention

echo.
if %FAIL%==1 (
    echo Build FAILED
    exit /b 1
)
echo Vsechny 4 varianty sestaveny do %OUTDIR%\
exit /b 0

:build
set DEFINES=%~1
set NAME=%~2
%SJASMPLUS% %DEFINES% --lst=%OUTDIR%\%NAME%.lst --raw=%OUTDIR%\%NAME%.bin %SRC% >nul 2>&1
if not "%ERRORLEVEL%"=="0" (
    echo FAILED: %NAME%.bin
    set FAIL=1
    exit /b 0
)
for %%F in (%OUTDIR%\%NAME%.bin) do echo OK: %NAME%.bin ^(%%~zF bytes^)
exit /b 0
