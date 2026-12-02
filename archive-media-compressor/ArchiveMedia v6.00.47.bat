@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.47 - Under construction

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

rem ArchiveMedia v6.0.39 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.39 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.39 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.39 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.39 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.39 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgUmVqZWN0IG5vbi1zYXZpbmcgcmUtZW5jb2RlcyBCRUZPUkUgY29tbWl0LiBGb3JtYXQgY29udmVyc2lvbnMgKFdlYlAvQVZJRi9QTkcvLi4uIC0+IEpQRyBvciBQTkcpCiAgICAgICAgICAgICMgYWx3YXlzIGNvbW1pdDogdGhlIGdvYWwgaXMgSlBHLCBvciBQTkcgb25seSBmb3IgcmVhbCB0cmFuc3BhcmVuY3ksIGV2ZW4gaWYgdGhlIGZpbGUgZ3Jvd3MuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIlJlbXV4VmlkZW8iLCAiRW5jb2RlVmlkZW8iKSAtb3IgKCR0LkFjdGlvbiAtZXEgIkNvbnZlcnRQaG90byIgLWFuZCBbSU8uUGF0aF06OkdldEV4dGVuc2lvbigkdC5Tb3VyY2UpIC1pbiBAKCIuanBnIiwgIi5qcGVnIikpKSB7CiAgICAgICAgICAgICAgICBbSW50NjRdJGNhbmRpZGF0ZUJ5dGVzID0gKFtJTy5GaWxlSW5mb106Om5ldygkdGVtcCkpLkxlbmd0aAogICAgICAgICAgICAgICAgaWYgKCRjYW5kaWRhdGVCeXRlcyAtZ2UgW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSB7CiAgICAgICAgICAgICAgICAgICAgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICR0ZW1wIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU3RvcAoKICAgICAgICAgICAgICAgICAgICBpZiAoJHVzaW5nOk9wZXJhdGlvbk1vZGUgLWVxICJSZXBsYWNlIikgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIGNhbmRpZGF0ZSB7MX0gd2FzIG5vdCBzbWFsbGVyIHRoYW4gezJ9IiAtZiAkdC5Tb3VyY2UsIChGb3JtYXQtQnl0ZXNMb2NhbCAkY2FuZGlkYXRlQnl0ZXMpLCAoRm9ybWF0LUJ5dGVzTG9jYWwgKFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcykpKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgICAgIH0KCiAgICAgICAgICAgICAgICAgICAgJHJlbGF0aXZlT3JpZ2luYWwgPSBbSU8uUGF0aF06OkdldFJlbGF0aXZlUGF0aCgkdXNpbmc6SW5wdXRSb290LCAkdC5Tb3VyY2UpCiAgICAgICAgICAgICAgICAgICAgaWYgKFtJTy5QYXRoXTo6SXNQYXRoUm9vdGVkKCRyZWxhdGl2ZU9yaWdpbmFsKSAtb3IgJHJlbGF0aXZlT3JpZ2luYWwgLWVxICIuLiIgLW9yICRyZWxhdGl2ZU9yaWdpbmFsLlN0YXJ0c1dpdGgoIi4uIiArIFtJTy5QYXRoXTo6RGlyZWN0b3J5U2VwYXJhdG9yQ2hhcikpIHsKICAgICAgICAgICAgICAgICAgICAgICAgdGhyb3cgIlVuc2FmZSBmYWxsYmFjayBwYXRoOiAkcmVsYXRpdmVPcmlnaW5hbCIKICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgJGZhbGxiYWNrID0gW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgoSm9pbi1QYXRoICR1c2luZzpPdXRwdXRSb290ICRyZWxhdGl2ZU9yaWdpbmFsKSkKICAgICAgICAgICAgICAgICAgICBpZiAoW3N0cmluZ106OkVxdWFscygkZmFsbGJhY2ssIFtJTy5QYXRoXTo6R2V0RnVsbFBhdGgoJHQuU291cmNlKSwgW1N0cmluZ0NvbXBhcmlzb25dOjpPcmRpbmFsSWdub3JlQ2FzZSkpIHsKICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdCA9IFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTb3VyY2UgPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIERlc3RpbmF0aW9uID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiU2tpcCIKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEJlZm9yZUJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBZnRlckJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdEJhZy5BZGQoJHJlc3VsdCkKICAgICAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMXSB7MH0gLSBubyBzbWFsbGVyIG91dHB1dCIgLWYgJHQuU291cmNlKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgICAgIH0KCiAgICAgICAgICAgICAgICAgICAgIyBGaWxlTW9kZS5DcmVhdGVOZXcgaXMgYXRvbWljIGFuZCBtdXN0IG5vdCByZXBsYWNlIGV4aXN0aW5nIGFyY2hpdmUgZmlsZXMuCiAgICAgICAgICAgICAgICAgICAgJGZhbGxiYWNrRGlyID0gW0lPLlBhdGhdOjpHZXREaXJlY3RvcnlOYW1lKCRmYWxsYmFjaykKICAgICAgICAgICAgICAgICAgICBbSU8uRGlyZWN0b3J5XTo6Q3JlYXRlRGlyZWN0b3J5KCRmYWxsYmFja0RpcikgfCBPdXQtTnVsbAogICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gJG51bGwKICAgICAgICAgICAgICAgICAgICAkd3JpdGVTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICRjcmVhdGVkRmFsbGJhY2sgPSAkZmFsc2UKICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgIHRyeSB7CiAgICAgICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9IFtJTy5GaWxlXTo6T3BlbigkZmFsbGJhY2ssIFtJTy5GaWxlTW9kZV06OkNyZWF0ZU5ldywgW0lPLkZpbGVBY2Nlc3NdOjpXcml0ZSwgW0lPLkZpbGVTaGFyZV06Ok5vbmUpCiAgICAgICAgICAgICAgICAgICAgICAgICRjcmVhdGVkRmFsbGJhY2sgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAkcmVhZFN0cmVhbSA9IFtJTy5GaWxlXTo6T3BlbigkdC5Tb3VyY2UsIFtJTy5GaWxlTW9kZV06Ok9wZW4sIFtJTy5GaWxlQWNjZXNzXTo6UmVhZCwgW0lPLkZpbGVTaGFyZV06OlJlYWQpCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtLkNvcHlUbygkd3JpdGVTdHJlYW0pCiAgICAgICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbS5GbHVzaCgpCiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkd3JpdGVTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMgLW9yICRyZWFkU3RyZWFtLkxlbmd0aCAtbmUgW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiU291cmNlIHNpemUgY2hhbmdlZCBkdXJpbmcgb3JpZ2luYWwtY29weSBmYWxsYmFjay4iCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAgICAgJGNvcHlTdWNjZWVkZWQgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICBmaW5hbGx5IHsKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCRudWxsIC1uZSAkcmVhZFN0cmVhbSkgeyAkcmVhZFN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICR3cml0ZVN0cmVhbSkgeyAkd3JpdGVTdHJlYW0uRGlzcG9zZSgpIH0KICAgICAgICAgICAgICAgICAgICAgICAgaWYgKC1ub3QgJGNvcHlTdWNjZWVkZWQgLWFuZCAkY3JlYXRlZEZhbGxiYWNrKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGZhbGxiYWNrIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIFNldC1PdXRwdXRUaW1lcyAkZmFsbGJhY2sgJHQuQ3JlYXRpb25UaW1lICR0Lkxhc3RXcml0ZVRpbWUKICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICBTb3VyY2UgPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkZmFsbGJhY2sKICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIkNvcHkiCiAgICAgICAgICAgICAgICAgICAgICAgIEJlZm9yZUJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTCBGT1JNQVRdIHswfSAtIGNhbmRpZGF0ZSB3YXMgbm90IHNtYWxsZXI7IHVuY2hhbmdlZCBmaWxlIHNhdmVkIHRvIHsxfSIgLWYgJHQuU291cmNlLCAkZmFsbGJhY2spIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgcmV0dXJuICRyZXN1bHQKICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgfQoK')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.39: SKIP lines contain only status and path.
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
ALQAAABfaAAAAAA=
