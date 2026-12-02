@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.39 - Under construction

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
