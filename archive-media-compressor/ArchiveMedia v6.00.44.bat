@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.44 - Under construction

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
