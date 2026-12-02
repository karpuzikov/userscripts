@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.42 - Under construction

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
dHh0UEsFBgAAAAADAAMAtAAAAKNfAAAAAA==
