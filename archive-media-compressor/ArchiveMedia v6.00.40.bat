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

rem ArchiveMedia v6.0.40 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.40 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.40 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.40 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.40 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.40 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgUmVqZWN0IG5vbi1zYXZpbmcgcmUtZW5jb2RlcyBCRUZPUkUgY29tbWl0LiBGb3JtYXQgY29udmVyc2lvbnMgKFdlYlAvQVZJRi9QTkcvLi4uIC0+IEpQRyBvciBQTkcpCiAgICAgICAgICAgICMgYWx3YXlzIGNvbW1pdDogdGhlIGdvYWwgaXMgSlBHLCBvciBQTkcgb25seSBmb3IgcmVhbCB0cmFuc3BhcmVuY3ksIGV2ZW4gaWYgdGhlIGZpbGUgZ3Jvd3MuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIlJlbXV4VmlkZW8iLCAiRW5jb2RlVmlkZW8iKSAtb3IgKCR0LkFjdGlvbiAtZXEgIkNvbnZlcnRQaG90byIgLWFuZCBbSU8uUGF0aF06OkdldEV4dGVuc2lvbigkdC5Tb3VyY2UpIC1pbiBAKCIuanBnIiwgIi5qcGVnIikpKSB7CiAgICAgICAgICAgICAgICBbSW50NjRdJGNhbmRpZGF0ZUJ5dGVzID0gKFtJTy5GaWxlSW5mb106Om5ldygkdGVtcCkpLkxlbmd0aAogICAgICAgICAgICAgICAgaWYgKCRjYW5kaWRhdGVCeXRlcyAtZ2UgW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSB7CiAgICAgICAgICAgICAgICAgICAgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICR0ZW1wIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU3RvcAoKICAgICAgICAgICAgICAgICAgICBpZiAoJHVzaW5nOk9wZXJhdGlvbk1vZGUgLWVxICJSZXBsYWNlIikgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIGNhbmRpZGF0ZSB7MX0gd2FzIG5vdCBzbWFsbGVyIHRoYW4gezJ9IiAtZiAkdC5Tb3VyY2UsIChGb3JtYXQtQnl0ZXNMb2NhbCAkY2FuZGlkYXRlQnl0ZXMpLCAoRm9ybWF0LUJ5dGVzTG9jYWwgKFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcykpKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgICAgIH0KCiAgICAgICAgICAgICAgICAgICAgJHJlbGF0aXZlT3JpZ2luYWwgPSBbSU8uUGF0aF06OkdldFJlbGF0aXZlUGF0aCgkdXNpbmc6SW5wdXRSb290LCAkdC5Tb3VyY2UpCiAgICAgICAgICAgICAgICAgICAgaWYgKFtJTy5QYXRoXTo6SXNQYXRoUm9vdGVkKCRyZWxhdGl2ZU9yaWdpbmFsKSAtb3IgJHJlbGF0aXZlT3JpZ2luYWwgLWVxICIuLiIgLW9yICRyZWxhdGl2ZU9yaWdpbmFsLlN0YXJ0c1dpdGgoIi4uIiArIFtJTy5QYXRoXTo6RGlyZWN0b3J5U2VwYXJhdG9yQ2hhcikpIHsKICAgICAgICAgICAgICAgICAgICAgICAgdGhyb3cgIlVuc2FmZSBmYWxsYmFjayBwYXRoOiAkcmVsYXRpdmVPcmlnaW5hbCIKICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgJGZhbGxiYWNrID0gW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgoSm9pbi1QYXRoICR1c2luZzpPdXRwdXRSb290ICRyZWxhdGl2ZU9yaWdpbmFsKSkKICAgICAgICAgICAgICAgICAgICBpZiAoW3N0cmluZ106OkVxdWFscygkZmFsbGJhY2ssIFtJTy5QYXRoXTo6R2V0RnVsbFBhdGgoJHQuU291cmNlKSwgW1N0cmluZ0NvbXBhcmlzb25dOjpPcmRpbmFsSWdub3JlQ2FzZSkpIHsKICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdCA9IFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTb3VyY2UgPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIERlc3RpbmF0aW9uID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiU2tpcCIKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEJlZm9yZUJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBZnRlckJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdEJhZy5BZGQoJHJlc3VsdCkKICAgICAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMXSB7MH0gLSBubyBzbWFsbGVyIG91dHB1dCIgLWYgJHQuU291cmNlKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgICAgIH0KCiAgICAgICAgICAgICAgICAgICAgIyBGaWxlTW9kZS5DcmVhdGVOZXcgaXMgYXRvbWljIGFuZCBtdXN0IG5vdCByZXBsYWNlIGV4aXN0aW5nIGFyY2hpdmUgZmlsZXMuCiAgICAgICAgICAgICAgICAgICAgJGZhbGxiYWNrRGlyID0gW0lPLlBhdGhdOjpHZXREaXJlY3RvcnlOYW1lKCRmYWxsYmFjaykKICAgICAgICAgICAgICAgICAgICBbSU8uRGlyZWN0b3J5XTo6Q3JlYXRlRGlyZWN0b3J5KCRmYWxsYmFja0RpcikgfCBPdXQtTnVsbAogICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gJG51bGwKICAgICAgICAgICAgICAgICAgICAkd3JpdGVTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICRjcmVhdGVkRmFsbGJhY2sgPSAkZmFsc2UKICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgIHRyeSB7CiAgICAgICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9IFtJTy5GaWxlXTo6T3BlbigkZmFsbGJhY2ssIFtJTy5GaWxlTW9kZV06OkNyZWF0ZU5ldywgW0lPLkZpbGVBY2Nlc3NdOjpXcml0ZSwgW0lPLkZpbGVTaGFyZV06Ok5vbmUpCiAgICAgICAgICAgICAgICAgICAgICAgICRjcmVhdGVkRmFsbGJhY2sgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAkcmVhZFN0cmVhbSA9IFtJTy5GaWxlXTo6T3BlbigkdC5Tb3VyY2UsIFtJTy5GaWxlTW9kZV06Ok9wZW4sIFtJTy5GaWxlQWNjZXNzXTo6UmVhZCwgW0lPLkZpbGVTaGFyZV06OlJlYWQpCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtLkNvcHlUbygkd3JpdGVTdHJlYW0pCiAgICAgICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbS5GbHVzaCgpCiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkd3JpdGVTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMgLW9yICRyZWFkU3RyZWFtLkxlbmd0aCAtbmUgW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiU291cmNlIHNpemUgY2hhbmdlZCBkdXJpbmcgb3JpZ2luYWwtY29weSBmYWxsYmFjay4iCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAgICAgJGNvcHlTdWNjZWVkZWQgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICBmaW5hbGx5IHsKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCRudWxsIC1uZSAkcmVhZFN0cmVhbSkgeyAkcmVhZFN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICR3cml0ZVN0cmVhbSkgeyAkd3JpdGVTdHJlYW0uRGlzcG9zZSgpIH0KICAgICAgICAgICAgICAgICAgICAgICAgaWYgKC1ub3QgJGNvcHlTdWNjZWVkZWQgLWFuZCAkY3JlYXRlZEZhbGxiYWNrKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGZhbGxiYWNrIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIFNldC1PdXRwdXRUaW1lcyAkZmFsbGJhY2sgJHQuQ3JlYXRpb25UaW1lICR0Lkxhc3RXcml0ZVRpbWUKICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICBTb3VyY2UgPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkZmFsbGJhY2sKICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIkNvcHkiCiAgICAgICAgICAgICAgICAgICAgICAgIEJlZm9yZUJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTCBGT1JNQVRdIHswfSAtIGNhbmRpZGF0ZSB3YXMgbm90IHNtYWxsZXI7IHVuY2hhbmdlZCBmaWxlIHNhdmVkIHRvIHsxfSIgLWYgJHQuU291cmNlLCAkZmFsbGJhY2spIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgcmV0dXJuICRyZXN1bHQKICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgfQoK')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.40: SKIP lines contain only status and path.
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
AwC0AAAAq18AAAAA
