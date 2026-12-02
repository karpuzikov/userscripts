@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.49 - Under construction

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
