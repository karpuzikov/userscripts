@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.45 - Under construction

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
