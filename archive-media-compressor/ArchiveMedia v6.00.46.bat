@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.46 - Under construction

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
