@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.40 - Under construction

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
dHh0UEsFBgAAAAADAAMAtAAAAOFdAAAAAA==
