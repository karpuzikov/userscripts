@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.48 - Under construction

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
