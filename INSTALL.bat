@echo off
REM ============================================================
REM  ShadowTrace - installation du lab en un double-clic
REM  Telecharge et lance bootstrap.ps1 en administrateur.
REM ============================================================
net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Demande des droits administrateur...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
set "BOOT=%~dp0bootstrap.ps1"
if not exist "%BOOT%" (
  set "BOOT=%TEMP%\shadowtrace-bootstrap.ps1"
  powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol='Tls12'; Invoke-WebRequest 'https://raw.githubusercontent.com/aedilkha/shadowtrace/main/bootstrap.ps1' -OutFile '%TEMP%\shadowtrace-bootstrap.ps1' -UseBasicParsing"
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%BOOT%"
echo.
pause
