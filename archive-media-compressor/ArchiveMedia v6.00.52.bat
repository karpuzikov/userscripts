@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.52 - Under construction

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
