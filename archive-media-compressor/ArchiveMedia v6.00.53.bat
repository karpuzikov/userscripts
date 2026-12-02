@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.53 - Under construction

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
