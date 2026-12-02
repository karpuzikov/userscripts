@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.50 - Under construction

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
