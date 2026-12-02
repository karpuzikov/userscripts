@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.41 - Under construction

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
BgAAAAADAAMAtAAAADVeAAAAAA==
