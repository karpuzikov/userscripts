@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.71 - Under construction

rem Dependency install/update check runs at most once a week; a missing tool triggers it immediately.
set "ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR=%LOCALAPPDATA%\Karpuzikov Tools\ArchiveMedia"
set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"
if exist "%ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR%\last-dependency-check.txt" (
    forfiles /p "%ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR%" /m "last-dependency-check.txt" /d -7 >nul 2>&1
    if errorlevel 1 set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=0"
)
where pwsh.exe >nul 2>&1 || if not exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"
rem FFmpeg counts as present on PATH, as WinGet Links shims, or in the WinGet package folder (shims can go missing).
set "ARCHIVEMEDIA_FFMPEG_FOUND="
where ffmpeg.exe >nul 2>&1 && where ffprobe.exe >nul 2>&1 && set "ARCHIVEMEDIA_FFMPEG_FOUND=1"
if exist "%LOCALAPPDATA%\Microsoft\WinGet\Links\ffmpeg.exe" if exist "%LOCALAPPDATA%\Microsoft\WinGet\Links\ffprobe.exe" set "ARCHIVEMEDIA_FFMPEG_FOUND=1"
for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg*") do for /d %%E in ("%%~fD\*") do if exist "%%~fE\bin\ffmpeg.exe" if exist "%%~fE\bin\ffprobe.exe" set "ARCHIVEMEDIA_FFMPEG_FOUND=1"
if not defined ARCHIVEMEDIA_FFMPEG_FOUND set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"
where magick.exe >nul 2>&1 || dir /b /ad "%ProgramFiles%\ImageMagick-*" >nul 2>&1 || set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"

set "WINGET="
where winget.exe >nul 2>&1
if not errorlevel 1 set "WINGET=winget.exe"
if not defined WINGET if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe" set "WINGET=%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe"

if not defined WINGET if "%ARCHIVEMEDIA_CHECK_DEPENDENCIES%"=="1" (
    echo [SETUP] WinGet is not installed. Installing the latest WinGet...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $ProgressPreference='SilentlyContinue'; try { if(-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue)){ Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force | Out-Null }; if(-not (Get-PSRepository -Name PSGallery -ErrorAction SilentlyContinue)){ Register-PSRepository -Default }; Set-PSRepository -Name PSGallery -InstallationPolicy Trusted; Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Scope CurrentUser -Force -AllowClobber; Import-Module Microsoft.WinGet.Client -Force; Repair-WinGetPackageManager -Latest -Force } catch { $tmp=Join-Path $env:TEMP 'Microsoft.DesktopAppInstaller.msixbundle'; Invoke-WebRequest -UseBasicParsing 'https://aka.ms/getwinget' -OutFile $tmp; Add-AppxPackage -Path $tmp; Remove-Item $tmp -Force -ErrorAction SilentlyContinue }"
    if errorlevel 1 (
        echo.
        echo ERROR: Automatic WinGet installation failed.
        pause
        exit /b 1
    )
    if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe" set "WINGET=%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe"
    if not defined WINGET for /f "delims=" %%W in ('where winget.exe 2^>nul') do if not defined WINGET set "WINGET=%%W"
)

if not defined WINGET if "%ARCHIVEMEDIA_CHECK_DEPENDENCIES%"=="1" (
    echo.
    echo ERROR: WinGet is still unavailable after installation.
    pause
    exit /b 1
)

if "%ARCHIVEMEDIA_CHECK_DEPENDENCIES%"=="1" "%WINGET%" source update >nul 2>&1

if "%ARCHIVEMEDIA_CHECK_DEPENDENCIES%"=="1" for %%K in (Microsoft.PowerShell Gyan.FFmpeg ImageMagick.ImageMagick) do (
    "%WINGET%" list --id "%%K" -e >nul 2>&1
    if errorlevel 1 (
        echo [SETUP] Installing %%K...
        "%WINGET%" install --id "%%K" -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
        if errorlevel 1 (
            echo.
            echo ERROR: Failed to install %%K.
            pause
            exit /b 1
        )
    ) else (
        echo [SETUP] Checking %%K for updates...
        "%WINGET%" upgrade --id "%%K" -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity >nul 2>&1
    )
)
if "%ARCHIVEMEDIA_CHECK_DEPENDENCIES%"=="1" if not exist "%ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR%" mkdir "%ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR%"
if "%ARCHIVEMEDIA_CHECK_DEPENDENCIES%"=="1" (echo Last ArchiveMedia dependency check)> "%ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR%\last-dependency-check.txt"

set "PATH=%PATH%;%LOCALAPPDATA%\Microsoft\WinGet\Links;%ProgramFiles%\PowerShell\7"
for /d %%D in ("%ProgramFiles%\ImageMagick-*") do if exist "%%~fD\magick.exe" set "PATH=%PATH%;%%~fD"

set "PWSH="
for /f "delims=" %%P in ('where pwsh.exe 2^>nul') do if not defined PWSH set "PWSH=%%P"
if not defined PWSH if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PWSH (
    echo.
    echo ERROR: PowerShell 7 is unavailable after dependency setup.
    pause
    exit /b 1
)

set "WORK=%TEMP%\ArchiveMedia_%RANDOM%_%RANDOM%"
set "PAYLOAD_SELF=%~f0"
set "PAYLOAD_ZIP=%WORK%\ArchiveMedia.zip"
set "PAYLOAD_DIR=%WORK%\app"
mkdir "%WORK%" >nul 2>&1
mkdir "%PAYLOAD_DIR%" >nul 2>&1

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $lines=Get-Content -LiteralPath $env:PAYLOAD_SELF; $m=[Array]::LastIndexOf($lines,'::ARCHIVE_PAYLOAD'); if($m -lt 0){throw 'Embedded ArchiveMedia payload not found.'}; $b64=($lines[($m+1)..($lines.Count-1)] -join ''); [IO.File]::WriteAllBytes($env:PAYLOAD_ZIP,[Convert]::FromBase64String($b64)); Expand-Archive -LiteralPath $env:PAYLOAD_ZIP -DestinationPath $env:PAYLOAD_DIR -Force"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload extraction failed.
    pause
    exit /b 1
)

if not exist "%PAYLOAD_DIR%\ArchiveMedia.ps1" (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: ArchiveMedia.ps1 was not found in the embedded payload.
    pause
    exit /b 1
)

rem ArchiveMedia v6.0.71 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgUmVqZWN0IG5vbi1zYXZpbmcgcmUtZW5jb2RlcyBCRUZPUkUgY29tbWl0LiBGb3JtYXQgY29udmVyc2lvbnMgKFdlYlAvQVZJRi9QTkcvLi4uIC0+IEpQRyBvciBQTkcpCiAgICAgICAgICAgICMgYWx3YXlzIGNvbW1pdDogdGhlIGdvYWwgaXMgSlBHLCBvciBQTkcgb25seSBmb3IgcmVhbCB0cmFuc3BhcmVuY3ksIGV2ZW4gaWYgdGhlIGZpbGUgZ3Jvd3MuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIlJlbXV4VmlkZW8iLCAiRW5jb2RlVmlkZW8iKSAtb3IgKCR0LkFjdGlvbiAtZXEgIkNvbnZlcnRQaG90byIgLWFuZCBbSU8uUGF0aF06OkdldEV4dGVuc2lvbigkdC5Tb3VyY2UpIC1pbiBAKCIuanBnIiwgIi5qcGVnIikpKSB7CiAgICAgICAgICAgICAgICBbSW50NjRdJGNhbmRpZGF0ZUJ5dGVzID0gKFtJTy5GaWxlSW5mb106Om5ldygkdGVtcCkpLkxlbmd0aAogICAgICAgICAgICAgICAgaWYgKChbSW50NjRdJHQuU291cmNlQnl0ZXMgLSAkY2FuZGlkYXRlQnl0ZXMpIC1sdCAxMDI0MDApIHsgICMgc2F2aW5nIHVuZGVyIDEwMCBLaUIgaXMgbm90IHdvcnRoIGEgcmUtZW5jb2RlCiAgICAgICAgICAgICAgICAgICAgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICR0ZW1wIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU3RvcAoKICAgICAgICAgICAgICAgICAgICBpZiAoJHVzaW5nOk9wZXJhdGlvbk1vZGUgLWVxICJSZXBsYWNlIikgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW1NLSVBdIHswfSIgLWYgJHQuU291cmNlKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgICAgIH0KCiAgICAgICAgICAgICAgICAgICAgJHJlbGF0aXZlT3JpZ2luYWwgPSBbSU8uUGF0aF06OkdldFJlbGF0aXZlUGF0aCgkdXNpbmc6SW5wdXRSb290LCAkdC5Tb3VyY2UpCiAgICAgICAgICAgICAgICAgICAgaWYgKFtJTy5QYXRoXTo6SXNQYXRoUm9vdGVkKCRyZWxhdGl2ZU9yaWdpbmFsKSAtb3IgJHJlbGF0aXZlT3JpZ2luYWwgLWVxICIuLiIgLW9yICRyZWxhdGl2ZU9yaWdpbmFsLlN0YXJ0c1dpdGgoIi4uIiArIFtJTy5QYXRoXTo6RGlyZWN0b3J5U2VwYXJhdG9yQ2hhcikpIHsKICAgICAgICAgICAgICAgICAgICAgICAgdGhyb3cgIlVuc2FmZSBmYWxsYmFjayBwYXRoOiAkcmVsYXRpdmVPcmlnaW5hbCIKICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgJGZhbGxiYWNrID0gW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgoSm9pbi1QYXRoICR1c2luZzpPdXRwdXRSb290ICRyZWxhdGl2ZU9yaWdpbmFsKSkKICAgICAgICAgICAgICAgICAgICBpZiAoW3N0cmluZ106OkVxdWFscygkZmFsbGJhY2ssIFtJTy5QYXRoXTo6R2V0RnVsbFBhdGgoJHQuU291cmNlKSwgW1N0cmluZ0NvbXBhcmlzb25dOjpPcmRpbmFsSWdub3JlQ2FzZSkpIHsKICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdCA9IFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTb3VyY2UgPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIERlc3RpbmF0aW9uID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiU2tpcCIKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEJlZm9yZUJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBZnRlckJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdEJhZy5BZGQoJHJlc3VsdCkKICAgICAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltTS0lQXSB7MH0iIC1mICR0LlNvdXJjZSkgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICAgICAgcmV0dXJuICRyZXN1bHQKICAgICAgICAgICAgICAgICAgICB9CgogICAgICAgICAgICAgICAgICAgICMgRmlsZU1vZGUuQ3JlYXRlTmV3IGlzIGF0b21pYyBhbmQgbXVzdCBub3QgcmVwbGFjZSBleGlzdGluZyBhcmNoaXZlIGZpbGVzLgogICAgICAgICAgICAgICAgICAgICRmYWxsYmFja0RpciA9IFtJTy5QYXRoXTo6R2V0RGlyZWN0b3J5TmFtZSgkZmFsbGJhY2spCiAgICAgICAgICAgICAgICAgICAgW0lPLkRpcmVjdG9yeV06OkNyZWF0ZURpcmVjdG9yeSgkZmFsbGJhY2tEaXIpIHwgT3V0LU51bGwKICAgICAgICAgICAgICAgICAgICAkcmVhZFN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gJG51bGwKICAgICAgICAgICAgICAgICAgICAkY3JlYXRlZEZhbGxiYWNrID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgJGNvcHlTdWNjZWVkZWQgPSAkZmFsc2UKICAgICAgICAgICAgICAgICAgICB0cnkgewogICAgICAgICAgICAgICAgICAgICAgICAkd3JpdGVTdHJlYW0gPSBbSU8uRmlsZV06Ok9wZW4oJGZhbGxiYWNrLCBbSU8uRmlsZU1vZGVdOjpDcmVhdGVOZXcsIFtJTy5GaWxlQWNjZXNzXTo6V3JpdGUsIFtJTy5GaWxlU2hhcmVdOjpOb25lKQogICAgICAgICAgICAgICAgICAgICAgICAkY3JlYXRlZEZhbGxiYWNrID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSBbSU8uRmlsZV06Ok9wZW4oJHQuU291cmNlLCBbSU8uRmlsZU1vZGVdOjpPcGVuLCBbSU8uRmlsZUFjY2Vzc106OlJlYWQsIFtJTy5GaWxlU2hhcmVdOjpSZWFkKQogICAgICAgICAgICAgICAgICAgICAgICAkcmVhZFN0cmVhbS5Db3B5VG8oJHdyaXRlU3RyZWFtKQogICAgICAgICAgICAgICAgICAgICAgICAkd3JpdGVTdHJlYW0uRmx1c2goKQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJHdyaXRlU3RyZWFtLkxlbmd0aCAtbmUgW0ludDY0XSR0LlNvdXJjZUJ5dGVzIC1vciAkcmVhZFN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcykgewogICAgICAgICAgICAgICAgICAgICAgICAgICAgdGhyb3cgIlNvdXJjZSBzaXplIGNoYW5nZWQgZHVyaW5nIG9yaWdpbmFsLWNvcHkgZmFsbGJhY2suIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJHRydWUKICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgZmluYWxseSB7CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHJlYWRTdHJlYW0pIHsgJHJlYWRTdHJlYW0uRGlzcG9zZSgpIH0KICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCRudWxsIC1uZSAkd3JpdGVTdHJlYW0pIHsgJHdyaXRlU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgtbm90ICRjb3B5U3VjY2VlZGVkIC1hbmQgJGNyZWF0ZWRGYWxsYmFjaykgewogICAgICAgICAgICAgICAgICAgICAgICAgICAgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRmYWxsYmFjayAtRm9yY2UgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICBTZXQtT3V0cHV0VGltZXMgJGZhbGxiYWNrICR0LkNyZWF0aW9uVGltZSAkdC5MYXN0V3JpdGVUaW1lCiAgICAgICAgICAgICAgICAgICAgJHJlc3VsdCA9IFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgIERlc3RpbmF0aW9uID0gJGZhbGxiYWNrCiAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJDb3B5IgogICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBBZnRlckJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgJHJlc3VsdEJhZy5BZGQoJHJlc3VsdCkKICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0NPUFldIHswfSIgLWYgJHQuU291cmNlKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgIH0KCg==')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.71: SKIP lines contain only status and path.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $label = Get-ActionLabel $Action'; $start=$s.IndexOf($needle,[StringComparison]::Ordinal); if($start -lt 0 -or $s.IndexOf($needle,$start+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia SKIP log patch marker must occur exactly once.'}; $append=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('ICAgICAgICAgICAgaWYgKCRBY3Rpb24gLWVxICdTa2lwJykgewogICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoJ1t7MH1dIHsxfScgLWYgJGxhYmVsLCAkUGF0aCkKICAgICAgICAgICAgICAgIHJldHVybgogICAgICAgICAgICB9Cg==')); $s=$s.Replace($needle,$needle+[char]10+$append); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count){throw ('SKIP log patch failed syntax check: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia SKIP log patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

"%PWSH%" -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%PAYLOAD_DIR%\ArchiveMedia.ps1"
set "RC=%ERRORLEVEL%"
rem Exit code 1 = unhandled PowerShell error: keep the window open so the error can be read.
if "%RC%"=="1" echo.
if "%RC%"=="1" echo ArchiveMedia stopped because of the error above. Send a screenshot of this window.
if "%RC%"=="1" pause
rd /s /q "%WORK%" >nul 2>&1
exit /b %RC%

::ARCHIVE_PAYLOAD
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
AwADALQAAAD4gwAAAAA=
