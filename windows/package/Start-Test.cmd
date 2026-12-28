@echo off
setlocal
pushd "%~dp0"
if not exist "test\Test.ps1" (
  echo Unpack the whole ZIP into a folder first, then run Start-Test.cmd again.
  echo Help: README.html in the same ZIP.
  pause
  exit /b 3
)
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if /i "%~1"=="video" (
  "%PS%" -NoProfile -STA -ExecutionPolicy Bypass -File "test\Test.ps1" -Selection video
) else if /i "%~1"=="finish" (
  "%PS%" -NoProfile -STA -ExecutionPolicy Bypass -File "test\Test.ps1" -Selection finish
) else if /i "%~1"=="load" (
  "%PS%" -NoProfile -STA -ExecutionPolicy Bypass -File "test\Test.ps1" -Selection load
) else if /i "%~1"=="agent" (
  "%PS%" -NoProfile -STA -ExecutionPolicy Bypass -File "test\Test.ps1" -Agent
) else (
  "%PS%" -NoProfile -STA -ExecutionPolicy Bypass -File "test\Test.ps1"
)
set "CODE=%ERRORLEVEL%"
if /i not "%~1"=="agent" if not "%CODE%"=="0" pause
exit /b %CODE%
