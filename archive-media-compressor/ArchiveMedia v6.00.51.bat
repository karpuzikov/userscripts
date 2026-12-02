@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.51 - Under construction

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
