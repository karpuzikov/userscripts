@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.43 - Under construction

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
UEsDBBQAAAAIAGQ6gl19t1YxKwIAABcGAAAQAAAAQXJjaGl2ZU1lZGlhLmJhdM1UXW/TMBR996+4ilTWSiSjvEyatIkODTGJQdVO4qUvrnOTXOHEwXaa7oXf
jp2PpS0NAp7wi534fp5zfN+hyBSoJGEGrVSCS2bJSoSFFhntEB4xJg7vVV5qNEZpxuoMNUJNRYo2wj3CbVFJeHv7as4oAdRaaYk7lDCHKQO3mhT3q9WX1XXn
BmSgUBb4jpPkW4nRYPhQGMulhGBRlv0H6gASrXJ4JKGVUYl9DTbDAnRVuIOLdrd4Ap5yKoZI7anklcH2354sXG5hzmbMdwvB8uv6403QNVTWJvu1HV/lmZYS
peEygSBGSbm5CWAyeQAqYHpxHOxiBrHqfPzqIsaYUIEx+AJgKMUFCRrTmS/xnK0HeE/GOUyWWqWa5x9IoplslqpGvc5Qys3Vps8eHMb+E/vzSQ9YHNzgypOo
8XtFGuOoZ8rRCw7mmmzWSyRqieiZ7+gNQ4oHOqODwGGIey6s242rtfAHLgSWNiy5+MZTDHmqEXN3ZYY7oyotDq9Yh/cZ9o4VcirR4x7bcrklVUDi1Op6ffEa
tHWsr/+VwlGhH0hzBK5/FfxfiL5F7bfYTU8e9yhtNTc9dc53W9mha6EqGTehtwh+4tme0pFR0QPTkfYjLt90w7GZjVFp5sGZSXdqA3llmpzkRxaC4Tk6WGWM
Gly1L1MsoX4cjtTjdOOwmAQQflafVKr87pTh/SBcPy0gvN+jqLxil0qSeIa755Ib91a8cMY6YKyFtU36E1BLAwQUAAAACABkOoJdOLFiVBhTAABNYgEAEAAA
AEFyY2hpdmVNZWRpYS5wczHtfWt32ziS6Pc+p/8DjqKdSB1JfuQxGedmJo7tpD2JHa/tdO9ex9dNSZTMNkWqScqPSef+9lsPAARIkKKcdO/ec1anO5ZIoFAA
CkBVoR4PEv+3RZD4qej/5CdpEEfir4P17797IE78TMRReCduLv1IbCejy+DaP/DHgScSvx96i2h0CdWCLPXDCZQc+WLuJwJ++aPMH4s0XiQjf/D9d3Mv8Wad
778T8DlLsySIpudtE95BPPbFS9Fq9WoKnRC4pcV2/TQLIi/DjhhlH4jW761+6iMuiNwkDsfQXbGI4I/ILn2JrshiEfretS/iRSY61MfRFfZmMZR1uoOa5vdu
R+Fi7L+R4BGD77/rfv/d99/BcPZPoMYoo+7q0X4P+KTZ99+195IkTrZHiPlR4k/8xI+4vydZPG8hiAeiX/iIjyd7x/3Tj4fbr9/viZO909P9w7cnpWIA/cC7
PYK+h6EfAswnDO7Y70MjiE52CSRwCViLNez5HDqfecnUzwbidZDhmKXCS3wxhOmW0zyKozEMRftUVd1Yf74OsJ+t0wffEAR6DJ+X4ql6Y9b66+Y6vnv81K5F
j6nWY1etk116t1loix7Tm42nutYD8fcnT8VkngookYpZzP3ATiH+PwbTyzfz9GARZsE8DKBvUHvwVFbduw2QoKbin0dv1/55tPdWTIIQBuMmyC6DiCkn+Jcv
wmAWZDREo3geAMEM7zK/P4mTPn7pIahFBBVTkQJ1jYU3jIHI2v+c+9N/X3hhkN29AGBx6hOMRE0MjvADcXRoNiu8UQZVBPQgSoGgoeSd6Hjh/NIT/0tsPl1f
23z6tEtw5jBcfkLtpQiFoH0ApGECsyAMRTDzpnJqYT6v/QQXB6yBSxiU/m+MmHiytbm1LrDzOF4GyjBSf3vqosumH5rUY+9m7zbzI1wOuGReyb2iNXg8SVo9
+OslN/R3lGzKv4/p73jE78fRlP76yYT+TiYTtfBbgyD4jR5ebT7lv+MR/Z35XHgWp/xXNhLJ5xH+VkBiCXkuXyae+suVkptN+Tekv6nENE0MTFLZwu3jidoV
2keXcRZXdP/XOXfrVxhxbl3289IPRuoL43HjD+f0ZTib5w1m8i385S/etXzy622oUHgg3kXxTSSug7EfrwEVZF4QAYH4GqmBeI/UjavgzZt5Eg9pmwQqQmq9
joNxKvg4wBJBhiCB8MU4Hi1mfpSlPaAv2iLx22IcxH06V4iiewAqSWSpaCxiIs65l6awJcWL6aUYe5mHdPcT4ldFKFMe7sdTHoXNZ0/kX55zb3bNf9UIeqke
kHy4hsEVj2FwxeDGwfUtf7mWf5L+jKll8oQfTcLrHMClavdSNXzpX/NMBdeS2ja43mwzk2S3KR88MQDN9JTPFBHMrmS5eCz/yt/zJ/Kvr/5ODUCq9lyWVq3e
SiJP+Xm0yOhvPJ3JvwY2v/G75DG3nMzkn+shf4l5gaUzHr5MYohNKRDXMZe9TmJFrwzlRs7MTcZ/757MFGFOgKToHP85CWAvPfHpV0efu6dAoV3xmZvgMj/G
aUZHbvHRy5cvBVUQ8K0l+m/gEJgCfUXjnTgEWt2586Lvv/tiNQtlZl7Wfw37d9o524+yZ0/O2/RLtxpMRIcfif7UFxunr+EV7N7ZIolE6/P61uHmF3EavIYW
85JrXO6LG8RbF4i3ZRBvq0EcuEAclEEcVIN45wLxrgziXQ5CFZYvX7eK43lCnGGfeSNjGoMs9PWIZsmd+oqf7fG4f3o3B35pO0392TC8O/Rmvji5SzN/Nvg5
iMbxTTrAmUrzSm1gxMJ4CjvEmavggDF4ncATP9mlsudbW5F/0+mWgAyAoRwlwVwylIxtudTJZXxz6N9IyIss49JZsjAK0yAztK1jfwSbHpcXfdz5OqfAB/aP
PDjg+++BcoFZox/uGviKBmZHbdjdrjlwJnL7EWzeXrgLbP4Idls8tvXoO4DnQL7kXx+I/eg6SINhCHt+eOPdpbCJ94EzFXB2AEJXvg8MFrJD8wAY5kQyOLyd
3/Dw8wbPTFPmpVdDLxkYQ8mAqictmZ2/KvSQV7RoWdJJX85S64U4jecHuP7lVLwQH+beiBmXdRsSgn8dJ9D9k+wuJL77MI4QxgkwwtlRnAZKptiBkYJio8T3
o5ZzsLgrRBQWSfFj5PGvgfk0Xz0QsrfATYYAH47HYBrFKJfZoz1J4pnwxNAbXfH+BTxePAK+cguGdC62w4zOZu/Kp2Ge6H0OjtskzQY2NfajGKQca/jksMNC
B5bxLAMSOy9TVr4scTkCEwqSij0HtEwZlOgfwMqFleZPgohH8eHZbhjuz+ZxknVaC1iFjzcH4zBsdc/FfDEMgxGwpyDDjYgJgU0FNt+jLBFv/YxBduSDy55Y
BFEmRrNx94VYEegwjkOUchkkzLABVX7zJlCyJ7CJW/5zx39G8ufoTmIwCb1pen8c8vOo0MHVQSI2eqDex9HU6Ba+g+f+7epgkc+DVX43HF/410ChHZRr8EGP
RB2RjrzIHIue+CjbBQCJ133x0L1UEi9I/cpVfxrM/ASWPU4ICDIeCq8b6+tlCAMgyYtT2Ho6xU1wHs8Xc2zAQeWw7ec0JZfnj7BLhX5PPOvagGj3ZmD9yBdn
3DuA8L/9JOYt3HhtASutH/yc4YieV2BlkSWD7ekm+xs9sW7+d/vkcbfcACK8rNNEHwp+f3O9K/pD7MlzPP7lyKL+odM1h7wwh1+MxisaNAln/XZjU6F+9tEa
RhPQkuEprRh7xO+H0WYdRno44Dww925iWUQbhPEbOr9MnoC5C4kbjCHswpEXhnf56O4G6RzE/g6sSNkD/cQcY6I+2UTf/61iuXBzx366CDPowId3JcqTXNrZ
/ocBshBMC28WIfEaHY26VOLhw+7gNAlme9G40/rU6pYWsfwz8rLRpdnYA/EGOkoHFZ5IIFemMZyrQTRfqFOI2ENeozBsnWPfGzO7LnlCargj/zxsPezmvKri
X7a29tNDwP5D8vMl8EwneBIBPXcN7rUdwfsCk1rV/XmxszYHCwMbh9d+f+/WHy0yD3ihnI3FA6+n+Kqz8/M2dh97D5BxA2WBNT9K23BmwSNovr8Tz2a0fdCh
2TcUgeJEcgPI5QWRYiaJGPDMM3oJPwdSR5qPKzBeUz97H0RX0NQ/4yBi/rLtR9db7z/sbL/fPjra3T7dFq2DYJTEaTzJPgFFAVKfsFL6iVBq5a1W8ah5QxbF
SeQ62Mt9INfqWgOcBGysQBrIwHhAWTA3PI5AQaI0tlaj7RnSop+q0b0MwjE3zq0qQP03MLj1wy1+t1fPCZyW/Q/DX2FxiPdempGIiWeU6KOc4Edj6FFh0Ups
zLmSj87Wz3W3C8vJpN0iFe5HcDKHYf9nGr0jGAZvahDi/riXs/dvkgCQYqnJKStLYKi5sQoPBgOHmPyffhjGNwzlL4KnDyaEQIh+HzgEaB6++LcejFC/z8ws
fPFGI3+e9eeMbN+bAvNMuqH8HSvgjVdKc9/f+Ntfnz9+/HTj+d8EbNXPt1G3u/m6uwWsMRDH+E5h4EPPo1gs5tPEG6NqygtCXKQgESCf60XCx7l+QZxxGMdX
cFYPfeiQGPujYOynA2N5vd8+Od37j/3TnQ+7e3Sir8szvvTCwM+iQ1Rg3YiWHKUJIMO6VTVe1nhDi/vj7gD1zcBVxmN/y26ppcnDJgZakHukKzZk6jdvUA1k
0IEsofH7i5BlRP8Sen4Bhz4KX33Y/EM4E0MeKRT2Q+96Eoh+IFojJIGXo5fDEGZxK335eBPOzefrW8nLx+st8Uve8f4kQalg61o8Fv0R/FHNIzzajQ8/vheb
f+ed+XfxYZH1D4nQzT2jMNBw5q2XNmRc36QXPIqBY71Tl0zAhJ63fw7G2WXPfPKjH0wvM/VoHAOb68NYzVP1SOl4+HKgeM20A10Yff9dvoOHwDydQOt433B2
wMfJgXfbkU0L2aA8ttrpJeweVN4oHkRVxefBrR/iJqbQomLiB/2bi6uN8oHYju4yUsGy6O2Jjb/hDK0/X+/jHR8wz7gWh/GtCFIY5fFixPSIJeaS9NuR749T
OOfwTgPO5LyP/WlGAEUf6MLoCz0HCF2FCPPJjDzpkp7QTQzXM8DBm2fr6/bOnV9DvcwnSKoorHsmsw7d/Lgq6Osno/RwMbqi0i3qdsvadQFlv4j+s0rsN+6F
/V83V0DeLpzjDs8dqK+OzMluc1yssjkqJ7s5IgYBwKoi0njytGqMfnipVVulK7gyVstLf8lXwo94ASCIlGEZhEEG3KR17wd7M5wGP+79tLO2/dMG3VakwQxO
i0TIS6+BggVHoLoRpSs5WGA9qcEixGAteeNfFylenIUAOsH+07Wgugj35eYHJQkxtdTw6eh9LIUG2l0GpzE92I+uvSTwIi1nMMeXV+gDF/Sq0/KuN1Brrm4Z
6NrB1tY8EO98fw49SFBRJ/7vU3EwXEsF9HoNuy+7lrJeaejj9oHjhjeVIKXIS0jhTb0gGlRN48Zg/WlhDs7m6QjGJJ7FxCxZirtDa4sxd5y8jKZQIfIdUG2a
x8iQdHIcDKGESZW/V9ajMkal10zMspKkbeO1pBn5Wv6sOI/xRALizI/iYyhr3RfUiy5cnHYb/ErnXmt9bb1l8I/rg3VLb88FiakUrf/T+TR+1PnH1qcB/O3+
o7tW+N1u2QsyMhf8gWRMN85NFberxKZRgpAYM5NkCV5iDWvbnG37GpWvg3VjQCTsra3T5O7IS1I5DMC+JP7kvH1tSXPXBRaZQJXn4NiHxQhSP7L8J97E4I+P
4zgzOCMScdWIOMVDE1RHVudqroY/0IKisgX+YR9FX6peeMFVzDfQPgon+9EkBgYFvhWrvAOx32RFEomjlHmKvRd544LgFcQtXX83IA281X99b4DlO7qo4lOG
HuvvbJEa2sDiPwfZJWwx+trWqs4A0psgIwEP+2TRZotYuxZ+/QzUhFwyHDjUIF17mvqRFl2ku8viFapd9vDtNppLtIyybvwNfJ0QdthoolVuFG+arSonaHDx
dv9Ng7Jjf+LB6cY/7oGidRSX95u92Ty765hz3nVJ7Ya+IKdQRsYlq+bFOxU1zQYVnC+5YZPY9ecgD8GZE+A1JJmHWFe/oqVL3AkyzCKzqPwiw1SmSLGrVrzP
uy1lNXUJI4VqceBF8CcRHYbWxTN8FqQp/BooOVxo1YnYns/VU7w2yNBwLlnghRdyCXSGqltRJX69dCiVRGsywZcD/9Zv5VYOJa3Np5LSRuKdfnp750UDbuKH
Tz98GgbRJwMmXbC3lS1HFQr09lvjkAOVt/x69rRAinKnfECl9SQ5FR+iZbTTEi35RW5OK4/yNx9pBNjV2Kw84t9+1CVCX1Yaerk+uNya6gdwon6ufBHDBaou
FsC0IYwh6lhGaG2ZE/2BNw1GVxX9n9FLF8EdJfE08Wa446Wf9tFkjQH1f/hkVFLGJu3PxTqd2+fPul+qaxIp5qPBRZaRnQFtYHxvWW8UHa7c8Xt2/t4D4KKK
wjhIGjCAiBsvLcx/DrSeFEwdJFPVljBWbKtYgghuy1xFhSIGWlttPfj6bPkw9xO2Cp6hveuasvddg8M2txjmQ0dWITtdPEqk4e+WSJGVkodzD869Gd1ra3Ni
7iQZp0mrW4dp8BiNe4Nbn+8D6oyH+ylIt9CzT7+3xO/i50toSemegSe4EF/gKUine97oMn9edbNxYd9siEcAt0U3d8S9ly2t9bQ/EKRBp4MsxbsvMm4lEXeG
IrhU3KJCVapTt0QcKYNq0sjCfAHLodSrbT0X0vC7ZAwuy+U8a6EMY6ig5RzGSxZFbPgkQe3E8zsSoSqNxb9IFYrZrClkVQFlrXDOZO2hAgHtxdzzoIHb89Gr
nLi8e6UaJ9QmMDxzLwnSOMIbv2SMF4z7ZDuyA7xl16WSlvdEiLhJ/TOQ2MU4mEz8ZMsYBlvRJO9lAVstF0C7O4kPy1s/sdAuXTp0Wp/Xv2yJzxtfyJzMHtqe
0XK3fAPR7lTNxrE/D0GEpllu8UVFK5/V1tvEu2vpq+qldGJuLVC+/3eT0DSznt9O+dbqpkuqusXvaCK9CuZzuocpQtPz/vDTw27XcS2z6yVX2D+pjlC6wHbq
Z2i1m7JUZzDoZ3vRdZDEEd6zSIKjTYdIrnVwt6tMd1Gb1HrnJfPFv4Kr+FqcxnGYfjJ71jLaIeDWRaOJQUv9GPwKxIr1ErI6IyUQqf/rbhitNnLzt/e+N7GN
B0UOluWBKKM7qBpox95NQVBAU6vfhZTu3sD21f9niudDqZB9/S0KXdL6oXGsRXU8f3Yu44CcO4xL79YB3fogBQqYH0D2HE4nSdXi7Pi8lV+Ixx/n84KW8Iu4
ucT7zI7ZAJ7jrClE9eAxzCaMenH75VtKoxKtJl5HalEZC4l3PSm3nfrJDDccFsfCAPoRT4THRoDqXHyYGu4zL6S8yMaCyr1mgoM1h8lIewJXOQ0eOR6NvGjk
I3tBvgvb8Fj57tBhpCAMxMf52m58E60dTeHb0XQ3WvsxnvlrsG7gyL+GfYXGFKGTqk1k8XSKLhWeBEg+GrIM2yiGHnQHN8yOFhjRjmESJDNAcxuGDvienjiE
LxGceNBCOoLvjPHAtHy9jG/61gGmhmNHDVvHUEgl2hTTMijQlZBo8yvvtp+OvDnpB0aXXnK++Vd1PRVIHQMXOHv8/MXmi41nj19sPl5/8fTxTPGmswUe6aWC
T59A4Y0XG3/NS44WSRonxzAiRuknWBogPn7y4kleFB1PMrPY+qylzRKCdEfOOyCNJnDQPTbALXRysAObnDpBUEvfaQeoPnwBMEQ/zAxQXBRfPHpEB71+c9YO
zpUFqNZCjuSMcmeczaqexDf0s6oYsFIb6vIMrz2Zr7NLNuDUtDbnoqtPqba0uD1GnYR9x/i4Z98hKizh8Q6b2sAbVmfwPaHoi2fdriaNyE8/pjQBViOPxGZ+
jXJKBqTE2UqjXnKNS+HhaJHShnCDXOkLYPtgpfgTmCEyPx0iybLWQ9n9kB1QGqPBIF4+4qEZKDuggs13lWGq7Nc3sUyVsJaZpkKfIz9sbJwqoUqDtP8W1qB/
kNnmmWtmvpmdXw7PNRhVZcsTUGkFuAThSjPAKmM3k5XbCVEyJuJnu3epCITJolOFVgDJScssbLQad4lzC5zb6DiYn7F4BlvniOiw++CYGHQ0Lo+EdFdk83J4
wByni71k5xjeE47ZoZB6Mk68G7I3gPXM5uW4wtNRErNBkZdRsWGcZfEMccJfPCZ4SOISTy+DSZbvBM4tXm9W+eZuDYje05Efs3fJdWs73KHj6xRK9Q2o3dwK
MTfyl9dTberVT9LvIX88T/zrIF6kDDF/bzh8SF60qmQJLfXqi6IuJW9VFYTWJiBp+s49VPGCiE9pj5SWzLKzNMZmP+n0LHQ8L/6lFtbUL1R9ZJ0v9aD7xbNo
o9ha+4ZsYOxJ3lx3HHpsLNMXG3p69U5g7S48psq9AwkGyahgTc1kmRCrgISJ32jYDHT5MZGnXZnwJqN7mrLC4CRqsVvFkTil83jxHQ04g0NG3WRknE3zypB+
MvRLGzf2/94CDmR8jOxBh4fWYUZOAAx/k5clFNQE0uzmPGIuMrSK81jqqNEA8a2EMTORjjFwQNOmOxIvnB0nL1k5RmgYpfpmsI4I7pxkobPbc1MOOhPn1f3S
A05gQaIn1lCDc/QJP9Q4Vh2896Mp0u80kzRPYyuhchHoHcsGRLQ3kt4fk2qPrDeX4MZQGs4/2f7VDg+LG03m/M+kJcL7XsRUSSd6bTYYOwds4+giUHaJ4n4n
pVslgLwyBt+tE+6asosGQ7ZPcrC1PEPEVdicYYfooF8kkmxhq9ro9tsdS+ao2eh7udwEPDqyI/pnq24yTS1hpyVFU3sUEFiFnKhtrqjDcsa7xXlCVAmwWmWP
pLgqf3e7DXCS2gZSLQipNiA012TMEBBFUD0gxCEpB0SuWtD7L0hKrMMgxQGrDb4G6cKkA6NpMxqoa3rn30muwC6trTCg1gAKOffJ1sf5dpKgXhXNEopHf8bW
P/pRvw8z7VgBLRw4CacEBfftnEKB6EyIjx5VQDzypv7HubL+MPi4AjNYxWuUvJs0VMS1VQnVlLwRW7OFIufjagE1VHwoF1pYdxbfi8aydKG4pc5w1SSV19BL
Wo6JwyG3uQhLeaIKog6F7wWdL90Ts93S3z9/IwWOs53Db9kOsdUVDe2RNktSmsvDqDBhsOYZtYrj5I+ZC3dbcteVWPdedVYbqNLZz+e+vRPTGMLQOem9xoXQ
kq+1k5whv9eIQU4ZSwNky4Py9WFqOJ2CnBuyjVE6eOtHfhKMBu+DNFNK2Tw8gAXoDR6AR6TqlnK2vsqwynGRk1w+z2U31y1R+vpOR7t6hXKgMwSAOs75woF9
U/jHQN/g5gaD1hvjslORrnFBwbp7jYEVtkHfHXJPlLbXjZ8cCkXmTLAmdMRwmPjeVa6WhW4EYy/z8zl6ZdpAs16w6o7IwnxpiARTiWD1SoxjaBlb8jH605YN
2KEgOfbHFv0W+ce897XUU7qfdtKX1UkrQsOPwXjsR2sp0bS+Jum0j/d2/nPn/d7g9f5hT4bOED/F4QL4dbQwxSgnxHGjOgixjPEGmC5cFOx2aquzcVasK2Cy
VJUqfGuGB4YBaeCnnW7Rpa7Aw/IEty8G2xlQ7nBBEUnIJbmjrGLzN9Ai9xmKwDQ4C3B/u+h7W+PMR0rhkpJeGcl27aksjIa8BmAPpVIMDidF22Pk1LC6ZBDF
CFs7SYPLpQLRFPB3KHRoV2D1QrHFovpNEiZz3niG6Qu75euGlZ3FY0GL8qW2CyNt4XEYa4pXl4p4CX9vDFwH9gNxxME28kAn2vZHxkHsYIA8FAxY4arVqmRs
kUcWdAUWHJQbXI16dK26M+XMqn3OANPibVVRsiwTHi5UGSwsZclzCSKuQ9COj1NYAQWeQJtaFMaEprk4TraPA/dYmmaU7Ki1qU0BiMtiygAKgl8SemSyoc9K
J5tRHM3CmvZlhMGl6DlNuArAzJ5ypIIUTfA7hVaaGg+hRWgtulYbZuNNWzCmGwZK8hpypPp0/qnbVfzQtlAa+NKma+8LmfDgjMDtqEg5ElLqmMy6U75Ap86d
2kEIGKKkTGTVugbFlNjGUi7A8uZ3Cew2WRgVlqDbBNHYLQowzyvUTo5DpNTcINc7lQ/KUu9FbhK1hWPAocccYFe+XBf9X2PYNNAkpuswMVPWVA03pjZQ13ZE
ga70PmCa9cCsw+bPgbCkqeTZNpr20NJRpj5NjXtKjZG1znar2pCzdGpKI0A4MFOL61XKM1YdL7O+xOgFyn6/zpKuVkKolGBMy8za6GidooRj1OwulwFqastJ
Li3vOueoFa0+7Vtl25K1IHaZA3Jv2cswyrToYFwCXiCG4hGc5ievgzK6RdmnZB1buJGrGLXUcQz3mlWttJotVG9yRuVVyuYmjQ1qB0Le0iuDvixWkds0qyjo
zaAcU07+OfRvZBQV/JfIOo/pV/a3wo1t5JfiKzTYJjZ4zZVF1iIPVylP4+p32BAXi4mSZa2ptjFXnr04csB/SJ8sHOWEWb2pEyS+qNja7B3AMdTTxQinerII
c0kpfSEiH/gO7UigacNjAUO5AaJtJggHxhX/UvNrw+62W6KAdu65YIdLX249b8zCl1xQ483TpW9yWtjn1z51buJuprqkEskr2H1xd1Jt6tq29zSWlr24ByS4
GpELbWY2vCfjAYhFNnletg0mUrBMhSioPgHgrYGnfxjGoysVIlltCuhhKGlpGXFjAA72GG+0VBGJa+ySPP7TrdxHkc8SI5i/9OHACyyKhag4GR0egcyVyaWG
wgjQ+ZCfDkoY1vKlsgIydknlFcK1jhcUKeteR40siybhNd6yMi+BdQ7nv7bMEGd15GmQKH1equbtIisusArPWaNjueo2LakAC4zpeDEPA3S7KqwMY6R/F29h
E5srxtksWODzTWKrF9Q4HICjbZcryumNYkNTcelJw7IUtXGSYMj3mRx6yZ0svUQtZdvdwICUdQPYR6kWUi0sC6ZuODZV+ofwbpCfM3KsODzTiUmDq18O8Oa6
iA4XtJ1re7GcmhEXJOV8CmwK1pUfPSqemMoJ2pQLQYrQgqGu2jPBWxbU1MQIvbm2kyk7eJAI2Oofxu/jKYXmhq9HSYwsCf1iP0XMSUERlvDZ6zsMz05v33Cx
9tGJdLtG0i3wWC1LOYk0jzUKPj92ISmC96hT8s6iWMaYdlXQJDWjw8qZBo5sGJEmMm/e6nJxl6jdbqIg55aG/BGPebXrH3SoCFPJrL+jyGos+b+UnHmkipLj
Wryymy6gXY5xxgZ6hbXAiot8UMpxBgpu+uiloRY1Glanl/64teJSIARLmEgxLrXQKXJsZyenH46O9nbPcZ8wyrl1OmVVjg1s98PhXgNIbzEcdGEHXmK3e0T8
BtuFYIjMEOUDy07ZGYQvN8dl2+lc2SDJ0scYctJRzjGCFm1u5gfKOtH1Fzsmw49eMr7BLXfsZ3J6nZEZyuXQwWtnvjjUPhHkjRXMyJ0aGYyfg+jx5oUkV+hX
SY0jr17ab5dDoUghSBxoe+xXw7J8hjutnaOPWyCFPIKB0qjKhQYgSEC3yr/Ny7+tKA/4TucLGZjcUQwVPY4gT20ZJWpHqdvudwJJblFhoIICwQaBrnp6gXHo
qAvggKORCiBl/Np89kT+6rqUa2VceYe46Er5x4lDAHQellD4jRNQEALqOzaP312Nuy5Vy+jk28QF7Q71GMsVW4W4Nxv/jgElgaSL2HuzicZefUfs8fufjz0u
2v2JgIkbY/oVvWADuocC+Sb0MaoSZ/5BaRLt0+D5DMpcqvWLxpMAAG+jdBAGi1aMWdNDIMsVyMicUz1CqmhOY+aUmwOI8Y2qhvDbDR+bh6iAxypQpVagGR6+
0YjOqxI0Z1zVU5/TRmFx3sYP40P/Jrf41L6uqkkVhANr2EyhAzkoU6FR+fCu6nDKK5DNReVJJRaRDp1a42xsSKc8EwU0raBnzp62wmB4SyHrlnRXF6y1ssj1
mYuUAmtomlYR+FCMiGIhoYmJjCLMcUwm2MVBy15QUgqj4Hw7IbC94qUh5BQx1THYcGGwA+32TxstE+H6erRMWizMlwqhoGiMGJy5ez/ttOzRgIeYg0iUYmyc
FKIRbpUb6JQ6W8nn2LB1Yrlf42HKMTqMdHNmFI6Tkaf4B2SnKLo/nnO7gTeNAFYwSinc/A2OBxpv4BXJoTraCiwHAotgjVEDbQ5kuPQStUoxrG5TEdXB4d4p
jBOwzDJkyKVHHszIcWAilfBOUCa3IzzFTy592EVZQbA2D+Y+2YfjfeIlsGUUaBJhJj4as6OCx45JDdChKADEoISwKfuwO4ncgOU0PrkK5mQQyhlWLtnexcPw
bw+ENPWBYZmlQlqb9gRRE3tgUgo4Mo5T6uChD2J2EKMGp419/DDPZDotHLK9vNfyhWH6ZhQfHFN//JPFcJxb95h2bWZh1qXvRx4pQW1fqQJUNE08mfsjI19N
DWDHQDmMgDh34IzlLCN/WB179aOXXp74RQ5Lst3aJ7tTSF73SJQSusGjYuYydNCYBhN9G2HdQviJ+w4CJ8Ae6jr0YeGMrhzWiwaEwdEita6mjNd3FDVIGd/l
j/elG5NMjrgNON6lyF5gWsUUHQvZ7dQL++pygyzcF3PoNMUMFjM/8zClGzoBj9MeegwGGCEogoWLAuoDDkVKHgujOAIq4wSHFLEVCVpmP5T7GKyWH3d3kcFB
dS2MAS1P9LX0RIjrEyGO/IAcEkHIonx1IvV9dNFMYJLh+QtxcrK7dvjTgY/GS6oyLshEzOMYXfnbYTwNRl4IUkLBqnyjJ9wCeJwo1Us7hbHzpj7d2MBp9jG6
wox7LUul3074asPeuPAbTk7lFaJxGhGAPAzo2Xb/f3v9f513t4ohP4ENzJiNcMb7BCLMlGE5blZH+nd/N4Ed7D1XV2Acem8NahykV2SzqEH8TiB38Xldxfkl
0NWI0r0QCvKnu94Sk0J9J3Ex2IW9cORjiHpMoaGeI5YDqbMrWwk2MUnR6Mo0MPLngKR4nPayXaBNExqXclWXetdxscDgBLrF26w/3T8BWcewZ86Cf8kTDdaL
db9goiODC8O6Qn5cUSt9TXFrngT+2Agz3FbbgJFg1vSQeN6zFsyTnjBWU7dbvupbAm/ziQ3wuQVQ/CA2u11HlDFzhLZc01AIKKY3t5s4uaLwXy7cJMsggyxT
mGjK4gIbyxy2qiSGLRDZp3nak8aAuBHxE8EBvmQqWRWHBHcb43pk2U6/G9ADL7mTNNRzHllNjxjo1KmXXjXSPshbEeN4gdqcfOae9S2VKK7y9/G0HFTIuBmx
IkRcUNKCdJDd4j3ysY++Wa60I5WtSBZpSQaWdsZBbzhqiuZL8ou7vVtMaCEvW6Q7AM34CYe83uCUxR6S0r/8sTpr6VB1Om5zbVVu6bia0YOVUbZuX54Yqp0c
stIMog9IXrqkki3wAuTxbbMNFY62Vu2gbJZkOQIYJ0ietNDmXjAplV3YMBGliHVBVLooV/ytb9qk543AHvcD3iYYPGbZ5oPwoha0tME/l5pn6mGoDyZnArcM
LE0ZZ4X4b0J5FLl8ckq3y6U4hS5rYDd+F43tSr8sQ8vBqVKrhSl3RSNYMrg5RVGeNiPYnGueVwmsrSGX4TSLmrcscHLRM/VL0ecT+IDImwOjndHlZ97VoY+L
Ay/qg8kdp2nG5aEMTqSFiXMCDFnA0a+q9cVhR+tXVpHVwk+1xrQ0zwWBLtf72Sy0EXv8outezWZv9M4pN86LCpd4l3ubq0O5z4DMVtRHNcLYgzXxL/IeQPeb
NA+fAiLOHcn6HB8t9JF1Y8Yij7xtN0Bx0gompniBS3oLfZ9OmgJy+fNvPdQFCwyMDtsUhh/vOpwPTP+YX9yD8Oqz2Lslsxk+7aoMb8th4C/4rl58eSG2VeKs
3Mez17jB6snUHs0XA92u4+qlliDww3nYBV+QLStKYembFaUU31C0FOSk+FFmYHRZV1204tXXDrBYMn4VDdjQi5boLoWCWcDmNCz2RLELrsPD+GoyNqTtt6Gd
FVA4tzM/m6+UJUZuK0KgdUy4IgdlSORGQTebIxktMgR/KWyO0CyxR7EyzNKPTDRcl/AdFmD+hbPCBqaf17/0lbVIx4a10e3lLel8VSMvotNNGmSVXYVzDLSX
sDGME3t00DO4uWkVEwZ9AEpgv9RJ8+jlpJDMQn001cpSdVRs15QhFrhxlW5rIiMtuORxJYXzkPuUY5czFWSGda8UGQdih+/cAgxZrU8AVDtJzn6XA2spqDj2
42Cm1Id0VPRYk0VhtrRhkzBjc2vrYqiNyjkxR81kqi33XsssiawRA56pT2dG4QDuayE8WUQUTm/t13iY67c7wRgq7Rx9RE02CDZXj7jD3YFJRaSfZk8zTVSK
zJRETfhICYnytRW1bIYK4JmhAthh5V4nb0luFWvI2BZVCT+I58AEqLY9s22/ks4LkOnFo5cO1K0F0Htl4ATUPxjY4VMCXMQlEL1Sc12Kg6F2KL6WUoj/E+bi
ZbkfpWvTfBo/F+1wArpBiATeh5rLV0YJwtf50jGXt1qEqlB5FUrbntd30pxBriQqrRaTUTqxdOkAdoHS9JalYrd0hLamXVcoqOCNKtcFTbyuUlDRG1VmKnK/
LMmryxyHiUrqIEvI+PRGkbh0iajKFm/crPHIzIx3xvhx1fp8eO4qrox4mZGZrroRV9o6ZwVH3rosTzdX3YAjFZ2reDkV3WUxHZww0lVxLUfGOAPAVUCna+sI
xh/vkBfTS9PP0xtJVQ5LkSaf4IO8QSkazUBtEnmVNQw2kvfGSzu/ohnBLydQIociVHpTAXQyJ/3RwBx0FSnPfHbJkWDth7AtbC/GQby9vZPfyhWUPvbK7Od+
v7BJlFXbakCPt38u+qdWDmZxQKEusHjzAEQk9JX2oqk2IcRPwWZPGmEymyUv14poPRD7eB6D/Cv8GRmmR+rwFXRnS6IR7omUvnTAOl0Sn6QJ+qQIEF9SYcx1
EXEuwNkwmC7wvhWg4Xs+5GW4yyGlS5mzZ1Wh85w0lU7Jv+htJ1Ao9yk0fD/xpyA59m+8JCI3gr7sQOvfZr9ELWNTltlVXX6Z5byqUjPCGJR9ZuSLs/VzHl9M
YuXWlqiZ17muHGVMEiAXjLfB5DQ+OnzrKmxQxAl0OPQ5t6wA2C9QBMD6eK1Xrl4VVKBh79HO3d1HA6XtCGYX1cCEDgntGFQXJ6WPX5ajtKwFAGxRmGGa8yLX
EsRJMEUNW3V7rvVSPD+bLmvOtFZ4OY2z3ZxFLe9sVGgeTX/00tPEQ06Sr3WrS3J+NYw7sCNN18ZkUUnLHJZri9KmFSVLyn3Lp8S/cyZPo4ni+v3n0d5bk7NG
WyHU0eRxcukuGocYmV304julVF7IMqeYNTq2E34zWJ8sOhj4gkJhp9JUhSyQ0CKD7MDDYIhKAKFXM7UWgnxIGrooi10bjoqojdsVnJtrsGFHlFunP1xk/evA
vyHjJ9p3ijEl8n2Sr/hItdFTygi3LqQQWdYa7YmyG0EJDzW9IPQ4tIR5ebk99arLKGiovJUQG5TeJssSGeOuQfkTdCORxUludlep0P3VDAl+2PAarVm8MfK+
nS5vNLdv3qi9xvFy9/lSVRTw05MDj24jK/Sxxc/67Q4G4L7d2aB/N+nfxzUDZFR8SoWf0b9/bVblb1R4m/593azKLhXeo3/f1NcohTgsftSl1gSvh6zwxqkK
k7hsiPGDAcXkvY41Uctr8r7KtbHh6outpbXRGwMIpqjqWg4lj+S1tJ8zoqV79NNINsIgFH0vnSLdT1WxNErL66O1A6rQQ+TgZnI9kPMY5pry7sLYw1g7ON8O
tbYLm9XGS63XcnSUhjX/dt+a6xvNa+ZDPEVS2lV8jh54evrXBrPdaNHgZ6TvyJeVbDTPbZjDH4N7kCdWfB/fd/1yq0SYMu07QbsPpbZTf4pWYVKh+DKHnl6G
AjZ8ilvGDTTEzoaISG2uiJS1/JggXzee4jbnLMS8LTCmed6WAlqAVDN45lnZYeCUgoG/6l2brmrtRytsrIR4XL5mqPqozY0nvdhuMxjUZpr5c+X2S1DO2vE5
Tn4inhS8r5ZeA5kfjoMkHolnT8QPshmyxPiqIVKQLVwp9h7sPG+6FRHulg/CYtZ86NWH9bBXUg97RRPx7Al+rQixvxQNj9SZMaUVeIQg5cDdAxT26JGcVh57
GBlahptPnyFcOX5edo5N6V/Y9rnhwW0UW2GK8LNicbdY1KGO4Mg+frLecL2u2DiO90sa8JxSm9Vu2Mg3PnJ4SnMu25CJecdsvlECIzcK5C3qqucQAbi819nH
Ve91+lHVm/u3enPvVnHYX3XyIetR73vUkR7h1CPwXWNC+hsrnnuEo1aB0hUTbHWXpdMY2mzcY1KyGtBuStBumkMr6lBU6Hdy1pXcm8Sf/XebwTW8veo+DRka
9rIon/dN1xbWr44A5/qw7RSS1YnvXzEIzpeKvz+Q7ovDQmPCoybSS32Re9hYuB87wlgXP9ir3SCdx2nlWlkeRxs/pZRUVitNtHMOwIWf0szZvqTGYEWemGCq
RMzfSAc36STJGkl6lybwGn7Jq+5BEewbqHN0+LYnAKtYWq8rP4/M1BbSdU5u0pQsQhUsqQgyXczxpmeMcJWiGL3e0LRFJ7DCd0CVXkQeI2MxD279kKymPFQ+
iv8F5/l6AVv7ukGq0VATiWq04WxOf7Ngov5OVler5TnsttPUnw1DCi5XHPca9wlr7oPZ1DAalrU5YzmsGsxtigqxjtbN3U/nlWdmwp0QGx1QCqaaGvZWTFU4
VWFNnXtskUv0dPmtEamTl6rgiDL0rSWgACSypAqR1Ru+qHlJEzI4yh8tqQzUKDXhXhSRL0QDbUWnYzXKTLyLBPCvgQsQBDXWVdFAGmkbvqK1I6u5r1T/PWCr
IbnorY0DY1tlccJBockt0iP3pYHYRtucZXBpx1E7CgfJgs3KaCJTAAV8h5VCTjcz34vSZaBvfIF3wniJJa8GeRtKX4hFRLuS2QpCR++/cYyR2pfB5jTts9QP
MWvnzLvyjStJA+wSLVnu4l0kRg7Nef/pl/Ol5r8RS2B65ONQo+kKLSk5o3s8RI3ZC94FENRgm/UpT5+uJuWXl6gjsHXdpyGHhp8GYtFy9mYZ3WzTArpho130
HePjcCT7h05lc++3BaweNOwVlPsYCcs0P+MkSJTncllzY+D6xxiHjviGkI3R+Cw2XKzDOJ7DKomvxP/dECmFp5v5U4/LdQBTzHsZiWEwVYHgXUbN5qf6ltFJ
7X8mW4gE/d+IL8SP+7SsGUSVR6cJm1m+puQpsBB038fTNTZa7EOTueFEbgmRm0jc/P5vly0MRDOJt1rKQqIMsd5MQDdXnUkQvV2JOekYyFXFzMNwQOwz01Eh
oGE7ZM/A1qff6zIFUjvaYMEnDVRjDo0qUwznygoFBo1rbNTV+EYS7D1I5oHYuwWJIY/pgXKIR/tYgW8eURxBpC553g7MfasI1UxWPwuiYLaYQV0gqJDcN3hj
vPbChf+C4y64eIWHaQksSi4+YhzeGUIJsQ3szlEjkazBCVV5sa8XpxnvtmKN8oQ0WGPUeKM1dja53aJx8gbe+VcvNt1u9WJjflyG2+oYmK6y4CpgQ0do2NBn
c1DB5VN8a2luuLV1mtwdeQls2jWLRGNcZ6fwNoyHSGMyriU5p59kdyHltHkTxt4KtXcWIRCx8mrSVu/ycR2cxJ+c61Fwl6tn2viuSQ0jclcdFKnXxRqyWYMG
LF+F0VA9g1XDAtWcV9Uw77UhnRp8+8/+8Ght+6f9N2s/7u3vrJ3uv3mzNhgMgD8axTOpiIhgm/LGGCF36JPXRugBPxsBbnEE0sHNZZCVnPRIy8LsdDPLqnyj
gI3BZQTU02f7H707oMHi0v1h6RpsuIHw78YL9d47ScVquv96/hZredk6VnN9r4W6hAbdi+qbcoD1Bty6WK3tMZUwDC8tUSbnGJQ5LonQL+oslB29dFgq5we1
Y59b0tvDtzRZ9V09kqzFcvtaqSjlyxWH8vWFZlPGq1q58nV1JZk066e0Fm5kUlw3NkaXlcdwoZ+r2hU70Q/jaHoC9CLscEHMEPcUG+xKmkVxkopV0WFoeVUS
N07j+D1FEyNzE4UG8ttP1v/2jE1a8jbw+ebGM7emlK0BcnIlT1gCYD7z9WkhuU0LC+NF+Ra6hq+zVqvL5tg1o2R0Kx2tVWCVJ+9EGMyC7IVNtrh4XbuA46yv
zQdeJr5muOY22GqoankhBR2p8p9Hb8UjEE3IiwR+47ze4iTCjCwCkEZgl6pAwMjasMJsEALHfp+Dbgl0uen/Ju0IcMhrG1uhV1VwVrmpcpm6F/2+lpm6kwMX
5YUgjka5ePWvBYWYwSve+OYizYDOZqn8JZmcPvBvv1JGiX7ZHcPBi1UrGhQOK1tlK3+0jtEPGX74l4ji0spRx8sfSn9RAYiGjf02CdJA9bgQEgSJYnRBoado
T6B61FBV9KwarQZVrtdkqKOBvPYqaIYK2ioPgjy4We1aiitdLruYshy3dDQvrszDw9EbakBIz65CZe96ekEeIBf4vl7Sol02T7a0n2LOlw/Jzyg5UAbwDjWi
2D1qkFwp1tfWl199SU8wrKODzH0aP+r8Y+vTAP52/9FdK/xuLwdKPY9Mlz1XTLrKmmNXzc0GNTnCgBn0nnzoAJU1hHp/EwH8LNv1NPrZbP6m7LtXh7NDgqE5
6UkmnyF2zS7JRr7K6mGJhM+kOgyyC6avZTJ9wZlR+XjaYO4l3ufeTbRh8ab89Zg5oX1DBMeLxEh2pym6okwj85mKrnQ6llf2D+I5CHdA9PVt1lzN1lJH20PX
0hN5bKx+klD1opOX+WFOxmhkaZJJGz3L+RVt0CyEndhRbhnaNj1v1OpagUnuO0z3lhY0hPtLDRoE3zsbVM/H5w/699JT0PZuLkgfG3/bXHdJH+iPvtxOQyKH
9xwbT9bxI43z8ybgzbP1BpOeGdYbmuwztzu9GwAxzVZth2d98dNoU8h7+ayykxtf30nLQX+lPtbWXNLFr0TadPtfCee6issPNzxGSXpebhZgdOCHl47QBM3w
X7Fq/c5CexaFu0FeIGdTlwbBKY2DAUnavXnXGyq5g8zc8LTC2q16kDYG60/v27dipAW5T6nt7xij1ndkqWW9K8XooPOHouk36NEKiKhSP0DXa83um+wXFVhj
YoA/DuuN+59zeur3o6y6RVWo7rAK0oP5k9whnFRRGH1t+UliHFINGASt3eE0CctETqpkhghAJQsdcXNMdSp1No9k+PIaQE1m3+LwzDt2+0Xo2wPfTNKjAW4m
v9m6uiZDRNXMYZIqO7IXEkOJeb5RwNA1Ut6Zn28lpOW9O/Zni9s/qHsJwkY12MHRk/t37GsP4PuQewUpNiMdY5BU7XansB9YsNcofDJ8Bus9jPQtDoZrqfi7
MZil+tam46z/J1GS0VkZVV3TAlCAVK5ifAc/uaaAr+FX0Hhzo7RVzcYeiI8R0jN6r60FwD+EwViwrnCk0qxviXl+G0er1WGMV6vEzX+sECsQP9qgHK1+6J1d
/B1qD83ipE+0y0izeqMMrwy71K6cz7yUnGG72M/sJWQUc+gg2fTdLOSStlCRY+MO3KldhJWQZpGc6bNL/mSuq7ykfGKXPbW4AFIrmU/swoeGGMiAjTO3MNCG
AM5FDZG8pNTH1AeifwpUlWWh/x5vdRzpAvrbGBcPKcjQkiufXiNyHsauJg2osoTQ1iDIzb6hzIn4DZ0r5lbKA/xwPOrElxlFTbiU3ge+pAYDwyy0rFKrpGiP
Ma4BAdVNFBQREvGGWJtxSXUjcz/BDN0FbQHsjZh7lDBYEwV8u8j9rReZPw47epTEU0pn2celc40XQ0YAUgrVbMbAbIk+9mGRipZurDg8XTFkhS4UPmJsVVc1
+s5rH4pq2j8J0VmpfxCEYZD6sDGNU7GhfDXyYK5q3vK8Ba86x/7Ih923j9EV6R8r3mL/Zy9Q4gSrn8okheyonApX1mNNqjwwCoDgbJ12ErKCufB9h1tTCYOR
2REqetgoD4IeQ2sQ5DgqCke//TxMrGssDuwhYINLH49xN8wuMtE0VWjiacbYpcCjxuDl82tkWdBhbjUFZPfOd0HV0RMN7/g4lONXJI7miLwybe59slM1SPJh
tbXbPMvI1zZYFZhfBqC3F0nu4UERadHBIw8jjDcb0iPUHDAO8ozldRzScpriHLAmNwBeojO8tzRinxMLUdj7CTE7vDEzHQoUMx5mWiV5aamv93TJdxb3QeS4
rdjwcuntAh9C5Xc1Y1musKtYEqMO5pcRnNGAyZZzDhi5DMz0A9TZApNEIN75d6I61R6WKB6ANAg08zpEoHQisg8VI6bY3i0sGSuo/w4ZWxnB5K1p1waMDu+1
MljVjy4rWs3EOzqhALzOy5X1W9Itdhij9yvtMmTBrRxM6bog0OH/RTwaLdBqrGjKudyKzSYNZwRNmxhauv1i40bwwHKYxuVz21mZckwba4u5X7YzEHnY+LEx
0fKpqqxqbRx5ulirXh2tOLJ52YcA7Uats5Ptgz1xiP+82zs6pSTi9g71C4gYMrkDUoiONBpRAjp0mSZUt/SUFK/CyuEvrMEFQSOKSPP78GFhyK3hO03uYEZ/
QjcG3Ut1o8wgXGS/LUahF8w4bKEXCd9LKP4u4SzGMawEHO55EpO/tZeJPEcSfh0vRujeiE5fNAYun4ZllOE4yhwz6tRFVCeIsibJzQ05/a0ryODDT3vHPx/v
n57uHVbQQMJdQsNKNWfFma4yq2x6qH5DUlWbCc3+qkjfC6eTd/tHR3u7zdDKvCvYfhsj5VxCGjNzmZwpejonwdvEw1BWGLyJRZWchUISpLlI0W3ZysTTk8cI
LRnVq5nvZ7RW0HUoxWSaaJSc+DOgdKGSe4d3JljgieMFCFDjgdgBMUCGToAp2Plw9J8iVoTD6TuDNIR2VIxSCsQw8hapn9oQIx8XsAdyNeV23F/7QCk8gYAx
uSeHN+W8A+h5jMEZcO6Uc8NgxX3fOvK0uAvHXs80C+2ZeueebfPs2KvtUxTTxrbKG0+9FZVxzFbkByscxEoBTBOFt22o8MNAJvMmRuNLW3gETRgQi6mdauMC
F1hJJtRlKjc+PPXP6uWAH2MZyMJyGXwLvVw+m8t0c8aAuTrD9jDCSvkR6GBqBR0bJu6CJjGBtdF987Fd4b2XZiS5cw1VwXq8RGlYkC8c0TVKKsRCFVd0jZJC
UV+d62pvlmoYy0JHE22jGmVd6afm2sdS3dMVtJFnwzgOjbqHjZWTxZrbTl2lmakDv+Rip33OkWRbOPqs3cRIR1qsWsrLvuslV28T767Qtgw9iOt6SQKlNueI
KyTr6MjaIBMf+F66MHSQxqrpnyxm3QH+YyqpOI8qK16yWIDUNg79LTzDDYS6rXIVkiYEzodM1NrusONIn5szUe228vQ7lGNe69YMZpNTzufN5EmSjvJCzLaO
MLXNvZImyWFUZ/G4PhPqjsptnRlfX3vTspZJ9Q52dN/LUsNJGNkBOKITQTOU4TGMGm+De7jxE1+E8egKvQihHIXJ7o/9KBdAeTJOY5WmTu6UsOY5knCbgJrJ
27UqTfoXmlms0cpdg8iBLk9Iw6hg1QtTzzKZYYR0I7cK/jYKLE3PIvOE5yXYJN0f8wWnoSBgA5elCVp0cXR8MWLMc/l/5g+NoqyxhNnNCxbJxDyIJ4uI6dOk
+vfxyAs7auNj2nfmWJVLEi3FTjGwq1Spitbn9a3DzS/iNHgtyZlLrnE5VypNA9RbF6i3ZVBvl4M6cIE6KIM6WA7qnQvUuzKod2VQqpIs9NrOLuKYDNR5MKfx
3hv6oWYR2/ywNBk6AWHFe/zIzKT6k/cFefSW62rWYHwLVY5+/HD6QVRXNPliu+LhW7H9/ujH7aoGDb+mUoP1dZQjnt1abR2dD6RZHcX4Fwbjp/3dvbrBMGw5
7IrHewcf/8Ndx7SJsOrsHaL7jrsSCRj577wSCkbOKirhY6mKpKTBafwR2Hw7C2MzFl8TM5+DuJPz/vM+iPycolEN0hMFAu9prus1Hb/57+1J5oiMqt6O/TBD
921ZTfQFVyiIZSEuKqmUNpaZ6rRjH2DA1cYmBkvRaZ3BSX4u4CgXZ5834RtIS2efH+OjJ19E6l2DHIZ7BqMBBzsPQae0A6tudN0veSjc7whfVEsXebe3ie9H
lROIH63ukX0Ov67Pj6DTf3R3O33VYUeP/9MPS4GhGgq+zXq4Ll5/81mt1iN9sfU5puy9pfP+5rI/M2iYbWbqRwvMPRXF/XhO4rsZHfOB2KU4b2JEiaIx4pw/
m8eJJ5k8ZOkS/wYHxMoDVFSzZAOlQqGbF9yQymoR5lGQW10i++PnZEHcIH2vdPI3lQRYaMAPygVNBUFtQVP8d+tu8PPaJchoqPTcARqnWOoAGlcilbDQ+NRr
cnIukHWB/NNpTWHvy/mIqNOk48SvW/XcyfjI9qt0Qaii2Q2S0h2QzvaNwiiSljF5RkPNEp6rVix9qMw8WZnFu6rJNmW4Lt1ZVaagroSDiwzgGMnY1WB0uI1H
ojW4uLiJE0zU1MIQ7+hFbPah+m6BgDczsHAc2yf63g01RmnpxB7D8Gbw5rzNQz22nh1g+vcA4y0WlnSFN7FxBQYNm9qtjmxQNeOw1LYrW5ouXVsjVFg4yv5w
KRuDzIIU5LaTqTEe8mHOo7CCqLztzbzb4zrz91Ppk+Gy1m8PFxOVsba+8tOBI8JC27u3sUgOgu9K+qOt61b3hfqtul9q8oE4BMZ4f1ts/7Sxhm4ClHZYB1S2
HPspnDNrEbxUoFYEp6oIT+UeDjHoqTg+/Q/xdL0PYgZGKb30kvENHHOuiz2JoXTzu964AN4/GlXcWaleUgSSzOhoa/5Xl3egrpAtIt8svrj8rbZ8MjJLXw9L
l0dW6Rl553hpalZCn39As7ZiCmMbeGHf+82suVFbx/utj06TqIw2Kz2vrTQPbi8mM3vE1jfWQ7/p9aI1Tejo8z/z9P/BPG0+e/LnzNP/TNPd4vrJ5vp85XmS
IRQufkuvK8Ik1MxSCsLTqohG1xub98bSm02WYSmPDbNJ/ehPwBTpPgyGt+SDuOJwor3sYnbPmW+4SutRWoWuKjiAocUBaEbo1OX9mC857xYPb1dFyRhV1QTW
By9oXDUlV1QhdniD03g7Sbw7k5dxc3f70XV8BdIQXQJ0zvDKYOYDL905wPR/KEG8JNGzey7bPjs/bwMfuKDUJMA8OWzrgxRk8ztkFoH5MgxCkyldx9XWxg8b
O0NpuTYenn1KW+cPK72dHrYegoAgq0g7H3zYEw8/taDaI/xRrrpyFKpkuhRIUR6VY7ETz2Ye2R4yrurSBTETjLw5ahxJ6KF46GAupbrCQ+UOc5UU/7Z/g77r
aDOFMeQmPsZZo8BVl/ic73QepiK+iYoAx4E3jWKQ0kbKyidG27gojvr/8hNojdyk+srmxL8NilZk7TgcH+WNvhRtQ+jKXxQqOcvIGF8knRVE/QoBqj1LpyqE
FI3pK5O+xObf/7LhqERuYICoGRqqdiYrvbUUqFKkKYoPY4Weqk9EJzvyqtO+GOzdjvw56aEP0BRoWlzoheo14c4rh9metCU7oNxYmqit9oA+duTo4tCUS8gu
oTqn06Fel4JYoSgrnmNyjDymVhmQWlVk7mIttGZaRAdF6Qslpc+ru1Kq2CgMqRzLdbSmqMeqiR4r8xwdcjp2m5dRf1KL1i3Wn9ZL8wbsc5WL+QOxvcjifgzC
L2l5kzQbiPcw5enIm/vwIEvzWH0vBJrMJV6Q8Qt8dotvK7IWtBms0pKq07aTR9zV0UmBn0CjhzzsrlGVwu7mCkUZmK46xm0FMkmMjk4UNtnESx2K/6fz3p9k
p/H892O0OdJfXscZrNDf8SV/7TrOPmpgGN/KjQtn72cZRp50oWzHJJOCSkRwQ2vpsf17K9/PWnpg/96qjk7wQBxi2nbYTPp4bSAoOCIfYTxQFFlSMrRbpCiB
0kpVMvNgTxnD+QUTHWLYdiSUFHNRTP2kaj6pkGFA8KvLdMD8SF2+nDk11J8wAuc/pu1qFoRa427kzdVEcbHLytjqq9Dbv38TGlNdJis2M95ZCT0ZfFlZrFvv
VbA7u/8Nw0MVpsiKq2RMV68AfvWgHpV02Q5mB4qHUIG19cD+Ut1O3zN2orpykyBEPwPYpUb/ApKtKyqDV9DSrCuH+Rf4so+DltfjSQGnE9KXNygYTya1pVIP
L9miaX/i4RUD7Albm1vrrdo6ahXnEow57926uqzOZz6uZtHaQT5lzMFqqA8kT2xns5DZ88QiwvQScHaw6X12GaRW5p3hIgiL3kXm55vcTVQOCA3dGyYq4Jdp
Q3z5MJh0ppnfCW56wWW3N4P1A19xT9Y/KAZx9+GWq+glv1U/qB4UnSCiF+rS88KjbB4XZFD+cuzjnWnqy0Lj4Dog27WL4d3LzbqQoYi1JXeKvsWzv1qSfq3V
J+v0Poo2F0OPHBDwdxhPQzhhQvxBQWRbNYkXGFDQ6uWLfWlpChKabl1jAxvLgV9jhkJztpbW+I1hby6DTWRUXWRZIKZkoLn05SsFP8qnGrsiY3dT2l3pTP1L
ZCwOsj7lLdXg3n+JeL3R20SLNatH53EH16hhKHPzqCq25ATvZQwWa+3JO4EbsJcKkyvtwbLPcqc+O2EXHoBsJQAN/g97Kf5I9tLZWt0hbp3UxePYOnPNw8bV
zH2OGrl4zFwlnB7QWEgcB3+F9bRSGO/q1WEYAjYeVxiwqZeM+zdeEgGVYnyJnGfunq1jTiIAuUVj2fpjBvMEGg593pDRvfa/eCy1geSfJCyblpWVovJXnbPf
5Ixt9aMYlx6v8PqSTU9iVKhTBuD1rWvgOpuV9P6xtODFzM+8sZd5VGN5cdj457CNpA2KU+RGiqZWDzW+noTelCA+wmzPKXpB1NWpYQMqY/StzgBI53uOPhXG
aRrC4f2CfSR0njYRRGh8B2fIEBNGo8fOfxl//N+Iv2xK/1x6NW606ToolK5fC7pw8/WQV2m8JrjKiLndZStDFSZMMB700rJDLrux+fyqAeIrLzv83I8Dr9RB
3GdVkpJcia9bAm/xOcsO3UgARORSVcw4dCcMstQPJ2IEFB1nYugLOETIk5VDIv6XrVc/GsnLwoKtWe5aBKuixv3QgjaZSGBfZ/Zlfl51VtgSVlr1xTVfWtar
rFznunUuza74vZ68C65kn9WwsunbRckZwpoBNZ8lj7TVwBhFQfSepxfkZ42X4eYbIwZiXRB7GxpuJkVAFGm+KYChAwBtN40h6G2nCMbYgxoCo0VYG5R36ZHY
UfC04cAfv4NJVp542bV849J8+86Hg4Ptw92tXyJSGcirve4vEeoSDvCu4MPH06OPp6rAEp1CY3beckGq5q6/2a71NTuWG+L/MPZGwa9j7Cu464Z7W+0l02HD
INkcMrSZvhcTQOQ/MOtDpb6X3uofWO+P0vda+971pLjjmf1bdddZ8aypXYArnjS1c2tELaif26XHEnHHzZN442dZsOT/4rOw4Tx8xQHZ/HD8dgfjvc8/OmhU
ZOr/6sNP+cVWoC1RVpG1MQKB4KjNHHNCGc0sz/lYal0nV+uc+mnGTkEuUQO/n2Lyove+N3FHBpJY7t3OKQqBMmsjdz70s8jd/XQc2Eq05K3zG465UBWHUWs/
C5WN0FZLIbg9pRgHb+bTGLw0Us/t4Z1q6jjpDZQdh10RJ0cRK+ZokMaRK+qoXc1hqLgT+h4ae3jjPqmKwuDKFwe5GMky4zgYv4BJCTKcJUFZiyiYRio6XoRh
d5NFuhZgoE84/FIUXWWMLQEcEE1p1+H64ggsaA+w23zZGJrtDMZguFD+jRocTFr+qn7aFDIVYPtDMwRi/gJdm2DQPsCYVW4ftuNXJUK9JY33h5TNsBYFt066
5ifeo3faqC8AgLBk0bJl44WATdx49uhRdcpNs3dILx2tIrf7xirzF2IINHZVHWFfMdUAdP+DNqw8rxpamjETe7yywrREclupOHOtgNgnMhb25qpjV/A9LHQZ
f1phseB3IbxVaREC9yB9oZGnEUP/0ruGH7QYTX9msZ2MLoNrn0NFo9/lJIxvtorwckdoaQ/sj2WsaLx2wecGvdGlqL4vlUZeecS8ImzTpVtaq2DAznEwISPV
LLzrY6DVcY4z7SseehXrHYH3+iLoS9j1h75PUfxmQYaHQsru1ag1uxuI/YnCD3G2+pAYznvor9crAse3ZFrDBm3YloooqINOVriOa4KTkXCWxerj2Kr6OOCw
vpXnpb7+bHBm1mj4NBjasZedlzABbzhyM4rFTngmSbuA/rfykzcelEvbzvKa/ykX/Ib+8nKAnUHz8POnO8znsQ+W+szbuBfZHIe3vPrqNL//5lrpryI8Gamr
VOr/f8pbf7+MylwuC9+K7lQYkjfb++8xPu3ndYxEsvHlnMOO5KpzV4AUN0G6wqUcF/2urdb1U2hdBr5ilAc8ENrtqPUp/eFT8o9PEfxFDZL4XbSaRmdRnMrp
ZcJxYgcHcRRkMUb934vQKSsftsJQLY8usD2f+9F4OwzRmlcdOOahTx15H09l/JbWyYePxzt7W9jjX5Jfot29k1MMFQgjjz+3d073PxzC2036uXd8/OF4C799
fkwP8P/iBJUZuIEKe2SNZk0UGPzIvaBigng+wngqeRWWqLf0xDm9a5zkUOllUz9Rt0FmzlMF5Zd2uXLSnQPvVkXwo0wgNjt74EWAOeopBugRMaMxHRwFcz+E
7Vlmpimzu7A1JjOcAbb84tOyBFwzIjteNPLD1QHVFaIXeeRIDbpyHylnaGknRiqZUjhIS1dDHIpWLhgIaTaoHZiBF4FcFokvISc6W4WVG+gzIqq2f7Jhw57J
mPbKwPlCbQ3SoG7oo+S6SNmk2ANs0L1BjsPv2wxMMtEUF2LwAweRfKjDnXLSQAe2lcmOzJCfLefjTgs3VBQROnBSO4NZktJEBrQEsT5OifufJpi+mYJXzLw7
QXnhKCB1J72LRmIUorVdT6BXFgYJ2budw7qiHvvXgX/THfByrO5Og12TA2fuXMYB+bR1UGqVvT2mOJ2E0NnxuVgT6sgXZ7SXnre60qfBEestb4HVekYrzJU7
gztBoT8nt4zekfIsLjxy5F/rGlEjpYuJp+1ULIEoXVZp5/rmYVfdfUmoF3LpIeL56rVw1zkIdAcShTr5Xpa2BeY0oF+lnpXis77KY/IWV/4SHC7y4Svzt1VR
XstCSzGILpEzbiC4Ws0ZVktXHrZWR+Q6Kp81tC1+0Qnb3IhpnV4+NaTwxdmhdmiUYVs+1THN6bkmHGNKma8uzCvWteeGuUBVn+9S8hOE0sckdvKrMBNWqGM7
1m3F6YMf0hqZw8GnRCGZlQrlzAXN3fQwFrmPyDwYZXRqAIZ0m4WZs9A5B/7HRI158ha5CbNDrWxXp8fSg0khgdUaM4YJntshpJE1r50es/gjg/+HAiZLzIK8
DO98spjNMP4dh3S2KbHdKcwKmW2/CaIgvcQpEqd7xwf7h9une7umBbcq0KJVgd1bkAoLVixwKnyTbR1KPPxqMgz2zZqfrpw0x6luztUpucl7ER9U6HsI8xKk
FIcakJZJzaqPG54lqTFaiTcA8mHeALutNth7MRdy3PSm9sefNDU7sjxKisjYx0liHiRtlD7g8akk9eoNlnf6EuhlO62ibNmOSdvkiWmsEuqNiQ+tFEfFRxUC
M68W9SrXJBpiM7VZLmFL40YRFlNKWJdnQVNhzr86ETBwTwb581KV1+4NIhkYL5gFLyAyyVkLBvpAcDpGI/bmGISRoS9jl4X+JBMeZVgJklyJK/WuyPKqwJyO
0ahFrbB38GvaM4ToYORSwoiPyJow9z37KClAPVIKbwa8JlTMevtIKgGhDcqkNiezbjX1MZrbjVEv5BFfBtUrdqpMynUqiC8Kx7JI5kbPCOifspxp7M9OKPU7
a+MkSw/EKXpiBik7YMGZC/QzgVN1DjtCZtwEwOmypTP2jJUaHoXlFASSRarAKSK0QvkjmepbCjH0KUePpFoj4YG8qmdQijb9yQS34Gvf2goqVqiTzl2z55gD
grMlGtG4A6kyrdv9oLi+Gn2Tieg74cnaKrEJVT8aZSouigWgJKR2zObWcijm2uS8uAOVW7Zk45K/stJyGIDxHq9SOO60TrCkMaBbhxtf/s05nDlMHEXV1fqY
05KjLWJtYcA5F7fEIwsFEaIFYeLCpNM3ccG4yv0cnSXSM/O8Jj4WLjIFil5CzTZTF5nTGKkzq0BtNEWTgg4DOW4ZUMC1a1oMeWOSdWFmgLgf3d6Pdt30a9Gw
RcfNaNlNz+I6lefr1h9E2AZxuwi8gshNvP4UcjfQNJYiD6tNnI55LrNxJxatuZmpFajOhmvQXwXkKkp04bfmauf1N6VOm+50I4qz4yRD+uKkasswcSoq4Jw9
a7wIQGzNAfD2xcuhfjU42jQ2M2O2/pAV4kT6kYn1kqXiQl8umnIP7rV8qhTNVSSwbmWAsWpUzxNmGegA7dEk1Z+wLKb7oTdPWeOjlQx7/Cx/KyPuEHHJR4PT
OPPCHwFhmfhGkxZqyLdg0Nfxzyb+oSHn1G/l2kAj6uFBEKE9lfFEmgah9s0cQqOJKth1sAqiiuyuwZUb3e6ypoc3O7KgMQbdk/oDJcp5bATF0lx6iUafRjTq
oY9BCNMY4RHbzSkqpYMZZ67lDJuRNHBdS9Dbg1v0x/6Yk2wFGdoBol3mgFQciygzN1YftQRvMQuY0hLI2287iThnRSzceORSKwefZOBuuebzeq+/8eQLCHa9
Zzod2YAS1D4Sra0WJSPTLIwSm4r8S7VYV4bf4mHeQheJybLLD7qhzgWm2nbbvrzNtYPsG4mjW+bd7wUVTwfZrVJQtkOqa9wwuIV+/LyCOuq2GLPH5saw6tKY
ntqWkuoCmV5Js+Hvv+N7ZCACfMqXwdjh1itr80EzOdQHUTgHy/BDd7tPmZa5G+ycgzLbx9M3z9XJ5bgas3LqkbkB41eYmVzjXmlEYELSN9JbOX41ysYK3BrN
hK1CpR6IN/DvlqAUCnpmlpg/mEkRJ+oac9n54MD5i2NY88R5LPwaQvcS3VC9glbzc8ULg1VULw5C6LSOF5HIgQ6Ic4gnQotCgiYGN0s2EZAGkS/QNsK+WJWp
ulmzM1iqPOq5kF9yUpudMdRIGlPKZZxrN/SQrzjSzcautR2GuICK8p/EJlfQmMaYRN22NggtQl1IyeNf3l28U5am5iwI6aTEB41l5BqkwEEtItby3Anmkvuj
MBhdDUrnSH4HacJQy8kxGhhDMxV01Yy3+iO6NjfrDgauLu3ceZKhYR17fqXNR87/A1BLAwQUAAAACABkOoJduKJywioKAAA4FwAACgAAAFJFQURNRS50eHSN
WNtS5MgRfSeCf8gg/DCzi7obhssC9kZgbsvaMBgY1m+OaqkaaZFU2qpSX/bX/OBP8i/4ZFapW91zWc9EzIBUldeTJzP133//59ymeTHVdzor1PbWX3p/tre2
ty5NOy51kpZF+nZK/bODsfJ84pdceSo8ZUa77a2k9we/0UWu0zdHE2NpVtSv2g/46W3tvCpLRw9mpu1TrsuSjqmYUFU4h2Prh66vq0a/Dq+vG2vGmt7dLFQ9
CA/ff/XSbaVe9Z16hd2bZ568st7BHp+TospkmtLcFKk+3d4i+o4uTLOgSVFqJy9P+a1xmp4+fnq8uCJVZ3R59fR8e3/+fPvxHr6VmbbujGBeqp3TGZnWNy2i
AiW28F7X5M3aHZYBM8mZ1qY6KlNW05tuPLV1misEKxsEgx51UyocW7PG1DqqPuvdX9lQ1BRusS5ji9eiVmU4ZIM8PK7LBamJ15Zcm/LFSVt21qdWK1+YWmL2
qNPWOuQeFxqrnbZTaPR5ZwN5q7WcvNRepwjvxcOn4c3DJ1HvtcMTNVVFqQAnun+5vbw9H97WXpfD87tLypXNZmyarlPD0RRRD1ZP8PPq7fnL3i4rremnq5eL
7sfB/tHBGZXFeL5/dMhBZ7OgniYI8VilbyLsk4PBbcOZOKBGWbzTJf1qxo7GC8r0RLVlQOdLkWkTsfAxxELPkUSHYLD4QdUcxMzIUXg2NlNNe6MfRk0MsCt+
R3yhS9Heyf5ozu8S/VtbTFWpa09jM48iwi2f406OUJ7SEd2Nh46SHwk4RcXQoTyIx4/3109/GBxunv/QP/902T+9v3l2b7Am/ceDQ5o0jvDK8bs5jQtvldfx
/dW8cB51RHcPBzTWpZmtpHNoUtMU8Hu88DpBzSf8Q7z6EVmxhBtJFInDtVdFzRkOQavaeQgaS59xbhuDsgVioozz8wtSbVaYla4zAD01VQOoMrKWbwOQRBrf
2tv/gd5Wfr4oWwgSJ1ZVUM3mMFCbnMvKGi/Ip0p7lSmvYmkF2GcBm7nxxn0LJb82r7t4lHJFw+HaAXSc+of7m1iws7xIcwJhLWjQCDmxsN57YajUt6rsSUgX
9E7VC2q5yptiDhSrsskV/Zn2D0fD/cPD9+v2rqdD/Kz1FMlAAvCfD1H6+eHqZjPLPz/cDPk5FIAMsoVYBGLhAjsYnRzN9/eO1mBdFlXh/wAIf2fk2WFt6kRk
NxJJEQ3mWXeU/VCtNwkIDPJ1trusLZB6rZmylF3silNdypUTZ+g3xK3wCzo53KWDU/ztAmwslMDOqBmBRJmyK3N26jN/JN8XwIlV9Hj+S49to5d9vk4C0Idt
bXVqXmux9Q9uPGpnSuZTQKHOQHZyKdIw360ZpKkpy4LR5SQkFSCagsQWaCK9TAZVIb8gJcsNiHNupPxiv2lrPW/A0jorF9GCxnBP9EB+KTIgskUAhL3lIUcd
JY9k6qG0DLl4DUpfcxAm+tB9+sPCv7S1Bqzu5xzN7a3bivWp2vcmhu0tyVpwhf0cSqoZhwAUHCC4nOuV3yXIAWrdYAXYok4CBEXUN8O+0eVjyEBCRjLRa8yD
tQYMWRU0MMSrptR+lakQnCCCjVGUFRM0MACpXCScw1UjHqxHDnfAhIRJCh4WdnmsswP0ljuJ3PbW9AMuzbvASRKKuUiSC0xdCEYKA61yeeDR37U1UZU0ep1F
6F3LJSvpR4xnICxwbmztqPmSGm0TAUQcw/qD1QQ+tHC5wNQFfiAzobzIJBEcDlAFqhEaqwpFSoKBzomDTSfCTMAtXuxo2YjmmL6nTz/9A/9iMCkTy4XSBmpG
ty4a5RzeNaO9EQx8tzfi3vJ+l4EC7MEM9gI8OC1M64AYZLiYMBAen/9Jh6PjET0Xkk/hfsR40LOER4zQCFmK4xIMCsQiPn0WZo+YPUc/8NsQVolV8NiFIoIM
PQeZQyRanmLcdJoZoexzYwvmOMAG3AHMUKRalAT81kxsMx6V1dpc+fU6gysAw7RLXZcuIEPVUIgCQi1YJIqzlkEaBqHeRH7Fss5TDneYxECwusvf4ZdB2Lu+
JKlk2nXbJYWdEntqGXvRNjSFtgqUy7Piyjpm5wDG2M3+hKOOOpni5nMOhoA92p2CC7jjMkSYJRgEO+dZthOa6c7ezlLTO/f+lHYuYJIWH2mGuALBSiRlQniD
HXZWVob/j5jD8Mdsnq2z9NmX5/3+UCFxPaJAUWu7FJsAJ9go3l0wxYaFBanzM43EbZIZo6pPWqGFbRx607pZZ7oVQYoE6R2ut1MIjXKXkIxkmkk3TEphC+h6
yYosu7uOeUCX0nO6lWFtQ3FqwrtFXE0wvymMRksa/PKiEoV3e91G+1j2f84rhkSwGfswsaaik2N2Ym80YiOmR2eE7UaGs+4O8HRyuMzJYDQ4+FJeutzc8KrE
FsK0Mha3kAYKrYZ5QwUnFtLKkMBXzYW2elRx5a5mTQ5LXE9Wi4vzxuJiomQPkrtOxqw6WJ4uTnm25qaPjejyUpKkpqZAZLV+4ykdzQDadlHrr3k49/R0Obx/
udMrNRPlOMaD+6vnyEKGibtuefiRRPeo3nY7Id1on1zkRZndel1FAgzLunTuGZWKkdVtnPw14A2PEXren4bLRWA1Qbu+Iu7MC+KBUSY2wWpEdFXBJh5TMTUP
/3r3MHy+vb6G6VUnJlSk4nxY077m9LRwbOSlVfxBArKs87shVNK067VPBxFiYnJlHGZbfumidmsDoEMDCANIoLUhaMsm00K2l88qD7TRgXatWjhUNo5iceRO
ZMwoMCp1rOHo6W+3D1I0pVZxDa9Qut60HOPBErPH38Js4GsFfa+Wi4gJELhYNguummXauuGc5541pt4Fy7ZcgTFJYQYfyi6HHdO9MQ6576wqtCuK6K3KXD9f
y94ndSoXcpxBSe9KJ4divptp+U4AKy3LcuH4pDSGswhEWds2vhsBYgPtBzyRgMeZiUdbtgYsUbaZ1IEMZ6vPJp6/cs04PJGoSj3xazEHQ4c2IoOz68vrc5aS
Q04K4azTo9DLq8Yvv84YGeWdZh7wOs7ooQHoUjVMYx4h64h4Eoc4F75gLPN/8q38B3G8bMr2mPDRGrtkJt9v2JGx8KUJM4hrG8Aw3ujWDd7nUSZhIb6/+drG
6sOa6rC3fntRBeTEoOWGOik5NPXahrpRM1wMnB/+JraxZruzzyqv62BcMZvLaeRAJSxIH/Zl1hPLk3HLg7xAt09M4L0HWcAxJMdVHHZ2/oTjeAUdmPNWsxPn
Zm/0teQk3+plXXuGGulPCV1J3a2WEZnVl9Pksr8zxne70SX8IkNvN90jbHxKcRregeykJrqu+T5+juvabcRah1dUWyY7H04zM3RbqaILb8vvL7DrIwCIUtFo
TGQ6sKQUqIxpNdpbUUo/z9pU9zDd22YchOvwMfJZ24oHD2betnbd+rKcU7B892cWKUd2tivHZdnC/ToLXYARgs77OTskEgnMcGlbSgtk8v8fUEsBAhQAFAAA
AAgAZDqCXX23VjErAgAAFwYAABAAAAAAAAAAAAAAAIABAAAAAEFyY2hpdmVNZWRpYS5iYXRQSwECFAAUAAAACABkOoJdOLFiVBhTAABNYgEAEAAAAAAAAAAA
AAAAgAFZAgAAQXJjaGl2ZU1lZGlhLnBzMVBLAQIUABQAAAAIAGQ6gl24onLCKgoAADgXAAAKAAAAAAAAAAAAAACAAZ9VAABSRUFETUUudHh0UEsFBgAAAAAD
AAMAtAAAAPFfAAAAAA==
