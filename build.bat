@echo off
setlocal enabledelayedexpansion

set SJASMPLUS=tools\sjasmplus-1.23.1.win\sjasmplus.exe
set SRC=src/ramtest.asm
set OUTDIR=build

if not exist %OUTDIR% mkdir %OUTDIR%

set FAIL=0

rem Vetev nomap: jen 4000-DFFF, bez P6 (RETENTION se na teto vetvi nepreklada)
call :build ""                                ramtest_nomap
call :build "--define SERIAL"                  ramtest_nomap_serial

echo.
if %FAIL%==1 (
    echo Build FAILED
    exit /b 1
)
echo Obe varianty nomap sestaveny do %OUTDIR%\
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
