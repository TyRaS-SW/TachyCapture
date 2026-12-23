@echo off
setlocal EnableExtensions

:: TachyCapture launcher
:: Audio Boost managed by ffplayboost.ps1
:: Watchdog delegated to data\modules\ffplay_watchdog.ps1 (independent process).
:: Watchdog only runs in ffplay mode; plugin mode has nothing to clean up.
:: Single-instance checks are done before this file runs, by scripts\tachycapture.lua
:: (lock file + IPC pipe). Running this .bat by hand skips them.

set "SCRIPT_DIR=%~dp0"
:: This file lives in <root>\data\modules
for %%I in ("%SCRIPT_DIR%..\..") do set "ROOT_DIR=%%~fI"
set "USER_DIR=%ROOT_DIR%\user"

:: --- TEMP / CACHE INSIDE THE MSC FOLDER (portable_config\) ---
:: portable_config\temp\mpv : session temp. Emptied on every launch that comes from
:: tachycapture.lua (it passes --clean after its single-instance
:: checks). Running this .bat by hand never deletes anything,
:: because a capture could already be running.
:: portable_config\cache : reusable files (mpv shader cache, generated scale shaders).
:: mpv never prunes it, so files older than 30 days go here.
set "MSC_STORE=%ROOT_DIR%\portable_config"
set "MSC_TEMP=%MSC_STORE%\temp\mpv"
set "MSC_CACHE=%MSC_STORE%\cache"
if /I "%~1"=="--clean" (
 if exist "%MSC_TEMP%" rd /s /q "%MSC_TEMP%" >nul 2>&1
 if exist "%MSC_CACHE%" forfiles /p "%MSC_CACHE%" /s /d -30 /c "cmd /c if @isdir==FALSE del /q @path" >nul 2>&1
)
if not exist "%MSC_TEMP%" md "%MSC_TEMP%" >nul 2>&1
if not exist "%MSC_CACHE%\shaders" md "%MSC_CACHE%\shaders" >nul 2>&1
:: Everything started from here on (mpv, ffmpeg, ffplay, powershell) inherits
:: TEMP/TMP, so any temp file they create lands in portable_config\temp\mpv instead
:: of the system Temp. If the folder could not be created, the system Temp is kept.
if exist "%MSC_TEMP%" (
 set "TEMP=%MSC_TEMP%"
 set "TMP=%MSC_TEMP%"
)

set "prog1_path=%ROOT_DIR%\mpv.exe"
set "prog2_path=%ROOT_DIR%\ffplay.exe"
set "prog1_name=mpv.exe"
set "prog2_name=ffplay.exe"


:: --- SETTINGS ---
:: This file is program code: nothing writes to it.
::   data\modules\launch_defaults.dat  default launch settings
::   user\launch.dat              the user's changes (Setup, Video Manager, CardCheck)
::   user\capturecard.dat         capture card (Setup, CardCheck)
:: Delayed expansion is off on purpose, so an exclamation mark in a name stays literal.

:: First run after an update from an older layout: import the user's settings.
if exist "%USER_DIR%\.migrated3" goto :migrated
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%msc_migrate.ps1" -Root "%ROOT_DIR%" >nul 2>&1
:migrated
if not exist "%USER_DIR%\menu" md "%USER_DIR%\menu" >nul 2>&1
if not exist "%USER_DIR%\mpv-user.conf" type nul > "%USER_DIR%\mpv-user.conf"

set "video_device="
set "audio_device="
:: MSC_AUDIO_PERIOD: minimum | fundamental | default | maximum
::   minimum is the lowest latency; default is the most stable if you hear crackles.
:: MSC_AUDIO_BUFFER_MS: audio buffer size in milliseconds.
:: MSC_AUDIO_ZERO_FILL: underrun behavior, 1=Silence, 0=Pop.
set "MSC_AUDIO_PERIOD=minimum"
set "MSC_AUDIO_BUFFER_MS=25"
set "MSC_AUDIO_ZERO_FILL=0"

:: The files are UTF-8: switch the codepage while reading, then restore it.
set "OLD_CP="
for /f "tokens=2 delims=:" %%C in ('chcp') do set "OLD_CP=%%C"
if defined OLD_CP set "OLD_CP=%OLD_CP: =%"
if defined OLD_CP set "OLD_CP=%OLD_CP:.=%"
chcp 65001 >nul

for %%F in ("%SCRIPT_DIR%launch_defaults.dat" "%USER_DIR%\launch.dat") do (
 if exist %%F for /f "usebackq eol=# tokens=1,* delims==" %%A in (%%F) do set "L_%%A=%%B"
)

if exist "%USER_DIR%\capturecard.dat" for /f "usebackq eol=# tokens=1,* delims==" %%A in ("%USER_DIR%\capturecard.dat") do (
 if /I "%%A"=="video_device" set "video_device=%%B"
 if /I "%%A"=="audio_device" set "audio_device=%%B"
 if /I "%%A"=="audio_period" if not "%%B"=="" set "MSC_AUDIO_PERIOD=%%B"
 if /I "%%A"=="audio_buffer_ms" if not "%%B"=="" set "MSC_AUDIO_BUFFER_MS=%%B"
 if /I "%%A"=="audio_zero_fill" if not "%%B"=="" set "MSC_AUDIO_ZERO_FILL=%%B"
)
if defined OLD_CP chcp %OLD_CP% >nul

:: Capture mode (dshow). Empty capture_fps = the driver chooses.
set "fps_opt="
if defined L_capture_fps set "fps_opt=,framerate=%L_capture_fps%"
set "fmt_opt="
if not defined L_input_format goto :format_done
if /I "%L_input_format%"=="auto" goto :format_done
set "fmt_opt=,pixel_format=%L_input_format%"
if /I "%L_input_format%"=="mjpeg" set "fmt_opt=,vcodec=mjpeg"
if /I "%L_input_format%"=="h264" set "fmt_opt=,vcodec=h264"
:format_done

set "border_args=--no-border"
if /I "%L_border%"=="frame" set "border_args=--border --title-bar=no"
if /I "%L_border%"=="titlebar" set "border_args=--border"

set "ffplay_volume=100"

set "audio_mode_file=%USER_DIR%\menu\audio_mode.txt"
set "audio_mode=plugin"

:: Audio architecture: WASAPI plugin is the default for new installs.
if exist "%audio_mode_file%" set /p "audio_mode=" < "%audio_mode_file%"
if /I "%audio_mode%"=="plugin" goto :audio_mode_valid
set "audio_mode=ffplay"
:audio_mode_valid

if not exist "%prog1_path%" (
 echo ERROR: mpv.exe not found at "%prog1_path%"
 exit /b 1
)

:: --- START TachyCapture ---
:: The device name sits inside its own quotes, so & | < > ^ ( ) in it stay literal.
set capture_source=av://dshow:video="%video_device%"
set "timing_args=--untimed"

if /I "%audio_mode%"=="plugin" goto :plugin_audio

:: --- ffplay mode: the volume/boost/watchdog helpers are only needed here ---
set "ffplayvol_ps1=%ROOT_DIR%\data\modules\ffplayvol.ps1"
set "ffplayvol_dll=%ROOT_DIR%\data\modules\FfplayVolWrapper.dll"
set "ffplayboost_ps1=%ROOT_DIR%\data\modules\ffplayboost.ps1"
set "watchdog_ps1=%ROOT_DIR%\data\modules\ffplay_watchdog.ps1"
if not exist "%ffplayvol_ps1%" (
 echo ERROR: ffplayvol.ps1 not found
 exit /b 1
)
if not exist "%ffplayvol_dll%" (
 echo ERROR: FfplayVolWrapper.dll not found
 exit /b 1
)
if not exist "%ffplayboost_ps1%" (
 echo ERROR: ffplayboost.ps1 not found
 exit /b 1
)
if not exist "%watchdog_ps1%" (
 echo ERROR: ffplay_watchdog.ps1 not found
 exit /b 1
)
set "native_audio_args="
goto :start_mpv

:plugin_audio
if not exist "%ROOT_DIR%\scripts\msc_audio.dll" (
 echo ERROR: scripts\msc_audio.dll not found. Reinstall TachyCapture or select FFplay audio mode.
 exit /b 1
)
set "native_audio_args=--aid=no --audio-file-auto=no"

:start_mpv
start "" /b "%prog1_path%" %border_args% --config-dir="%ROOT_DIR%" %capture_source% --profile=low-latency --demuxer-lavf-o="video_size=%L_video_size%%fps_opt%,rtbufsize=%L_rtbufsize%%fmt_opt%" --vd-lavc-threads=%L_vd_lavc_threads% %timing_args% --demuxer-thread=%L_demuxer_thread% --vo=%L_vo% --gpu-api=%L_gpu_api% --swapchain-depth=%L_swapchain_depth% --hwdec=%L_hwdec% --target-colorspace-hint=no --cursor-autohide=100 --window-scale=%L_window_scale% --osc=no --script-opts=msc_check_version_auto=%L_check_updates% %native_audio_args% --input-ipc-server=\\.\pipe\tachycapture-socket %L_extra_args%

if /I not "%audio_mode%"=="ffplay" goto :skip_ffplay_start
:: SDL settings are for ffplay only (set after mpv has started, so mpv does not inherit them).
set "SDL_AUDIODRIVER=wasapi"
set "SDL_AUDIO_SAMPLES=128"
:: Start volume monitor
start "" /b powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ffplayvol_ps1%" watch-tag ffplay 5000 >nul 2>&1

:: Small pause so monitor is ready before ffplay
ping 127.0.0.1 -n 2 >nul

:: --- START FFPLAY via ffplayboost.ps1 start ---
start "" /b powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ffplayboost_ps1%" start >nul 2>&1

:: --- START EXTERNAL WATCHDOG ---
:: Independent process. Kills ffplay when mpv exits, even on crash.
:: Only needed in ffplay mode: plugin mode has nothing to clean up.
start "" /b powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%watchdog_ps1%" >nul 2>&1

:skip_ffplay_start

:: The .bat's job is done. Exit immediately; the watchdog handles cleanup in ffplay mode.
exit /b
