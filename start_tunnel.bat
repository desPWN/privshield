@echo off
setlocal EnableExtensions
title PrivShield Cloudflare Tunnel

set "PROJECT_DIR=%~dp0"
if "%PROJECT_DIR:~-1%"=="\" set "PROJECT_DIR=%PROJECT_DIR:~0,-1%"
set "LOG_FILE=%TEMP%\privshield_tunnel.log"

:: Locate cloudflared.exe
set "CF_EXE=C:\Program Files (x86)\cloudflared\cloudflared.exe"
if not exist "%CF_EXE%" set "CF_EXE=C:\Program Files\cloudflared\cloudflared.exe"
if not exist "%CF_EXE%" (
    for /f "delims=" %%P in ('where cloudflared 2^>nul') do set "CF_EXE=%%P"
)
if not exist "%CF_EXE%" (
    echo [ERROR] cloudflared.exe not found. Install it with:
    echo         winget install Cloudflare.cloudflared
    pause
    exit /b 1
)

:: Check if PrivShield tunnel is already running -> Toggle OFF
powershell -NoProfile -Command "$p = Get-CimInstance Win32_Process -Filter \"Name='cloudflared.exe'\" | Where-Object { $_.CommandLine -like '*127.0.0.1:8000*' }; if ($p) { exit 0 } else { exit 1 }"
if %ERRORLEVEL%==0 (
    echo Stopping active PrivShield Cloudflare Tunnel...
    powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='cloudflared.exe'\" | Where-Object { $_.CommandLine -like '*127.0.0.1:8000*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
    taskkill /F /T /FI "WINDOWTITLE eq PrivShield Backend (Tunnel)*" >nul 2>&1
    powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | Where-Object { $_.CommandLine -like '*run_backend.py*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
    echo.
    echo [OFF] PrivShield Cloudflare Tunnel has been stopped.
    echo.
    pause
    exit /b 0
)

:: Ensure frontend production bundle exists
if not exist "%PROJECT_DIR%\frontend\dist\index.html" (
    echo Building PrivShield frontend for single-port serving...
    if not exist "%PROJECT_DIR%\frontend\node_modules" (
        call npm --prefix "%PROJECT_DIR%\frontend" install
        if errorlevel 1 (
            echo [ERROR] Frontend npm install failed.
            pause
            exit /b 1
        )
    )
    call npm --prefix "%PROJECT_DIR%\frontend" run build
    if errorlevel 1 (
        echo [ERROR] Frontend build failed.
        pause
        exit /b 1
    )
)

:: Start PrivShield backend on 127.0.0.1:8000 if not already reachable
powershell -NoProfile -Command "try { $r = Invoke-WebRequest -Uri 'http://127.0.0.1:8000/health' -UseBasicParsing -TimeoutSec 2; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }"
if not %ERRORLEVEL%==0 (
    echo Starting PrivShield server on http://127.0.0.1:8000 ...
    start "PrivShield Backend (Tunnel)" /min cmd /c "cd /d "%PROJECT_DIR%" && set PRIVSHIELD_NO_RELOAD=1 && python run_backend.py"
    set "WEB_READY="
    for /L %%W in (1,1,25) do (
        powershell -NoProfile -Command "try { $r = Invoke-WebRequest -Uri 'http://127.0.0.1:8000/health' -UseBasicParsing -TimeoutSec 2; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }"
        if not errorlevel 1 (
            set "WEB_READY=1"
            goto :WEB_OK
        )
        powershell -NoProfile -Command "Start-Sleep -Seconds 1"
    )
    if not defined WEB_READY (
        echo [ERROR] PrivShield server did not respond on http://127.0.0.1:8000 within 25s.
        echo         Run setup.bat first if dependencies are not installed.
        pause
        exit /b 1
    )
)
:WEB_OK

:: Clear old log and launch cloudflared in a minimized window
if exist "%LOG_FILE%" del /f /q "%LOG_FILE%" >nul 2>&1
echo Starting Cloudflare Tunnel to http://127.0.0.1:8000 ...
start "PrivShield Tunnel (Running)" /min cmd /c ""%CF_EXE%" tunnel --url http://127.0.0.1:8000 --no-autoupdate > "%LOG_FILE%" 2>&1"

:: Wait up to 30 seconds for BOTH the URL and edge registration
set "TUNNEL_URL="
for /L %%I in (1,1,30) do (
    powershell -NoProfile -Command "Start-Sleep -Seconds 1"
    for /f "delims=" %%U in ('powershell -NoProfile -Command "if (Test-Path '%LOG_FILE%') { $txt = Get-Content -Raw '%LOG_FILE%'; if ($txt -match 'Registered tunnel connection' -and $txt -match 'https://[a-z0-9-]+\.trycloudflare\.com') { $matches[0] } }"') do (
        set "TUNNEL_URL=%%U"
    )
    if defined TUNNEL_URL goto :FOUND_URL
)

echo.
echo [ERROR] Timed out waiting for tunnel URL. Log output:
if exist "%LOG_FILE%" type "%LOG_FILE%"
echo.
pause
exit /b 1

:FOUND_URL
echo Waiting for public DNS propagation...
for /L %%D in (1,1,20) do (
    powershell -NoProfile -Command "Start-Sleep -Seconds 1"
    ipconfig /flushdns >nul 2>&1
    powershell -NoProfile -Command "try { $r = Invoke-WebRequest -Uri '%TUNNEL_URL%/health' -UseBasicParsing -TimeoutSec 3; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }"
    if not errorlevel 1 goto :READY_URL
)

:READY_URL
<nul set /p="%TUNNEL_URL%" | clip
echo.
echo ========================================================================
echo   [ON] PrivShield Presentation Tunnel is LIVE!
echo   URL (copied to clipboard): %TUNNEL_URL%
echo.
echo   Double-click start_tunnel.bat again to STOP the tunnel and server.
echo ========================================================================
echo.
pause
exit /b 0
