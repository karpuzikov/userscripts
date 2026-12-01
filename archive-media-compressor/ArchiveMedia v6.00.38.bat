@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.38 - Under construction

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

rem ArchiveMedia v6.0.38 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.38 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.38 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.38 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.38 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.38 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgUmVqZWN0IG5vbi1zYXZpbmcgcmUtZW5jb2RlcyBCRUZPUkUgY29tbWl0LiBGb3JtYXQgY29udmVyc2lvbnMgKFdlYlAvQVZJRi9QTkcvLi4uIC0+IEpQRyBvciBQTkcpCiAgICAgICAgICAgICMgYWx3YXlzIGNvbW1pdDogdGhlIGdvYWwgaXMgSlBHLCBvciBQTkcgb25seSBmb3IgcmVhbCB0cmFuc3BhcmVuY3ksIGV2ZW4gaWYgdGhlIGZpbGUgZ3Jvd3MuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIlJlbXV4VmlkZW8iLCAiRW5jb2RlVmlkZW8iKSAtb3IgKCR0LkFjdGlvbiAtZXEgIkNvbnZlcnRQaG90byIgLWFuZCBbSU8uUGF0aF06OkdldEV4dGVuc2lvbigkdC5Tb3VyY2UpIC1pbiBAKCIuanBnIiwgIi5qcGVnIikpKSB7CiAgICAgICAgICAgICAgICBbSW50NjRdJGNhbmRpZGF0ZUJ5dGVzID0gKFtJTy5GaWxlSW5mb106Om5ldygkdGVtcCkpLkxlbmd0aAogICAgICAgICAgICAgICAgaWYgKCRjYW5kaWRhdGVCeXRlcyAtZ2UgW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSB7CiAgICAgICAgICAgICAgICAgICAgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICR0ZW1wIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU3RvcAoKICAgICAgICAgICAgICAgICAgICBpZiAoJHVzaW5nOk9wZXJhdGlvbk1vZGUgLWVxICJSZXBsYWNlIikgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIGNhbmRpZGF0ZSB7MX0gd2FzIG5vdCBzbWFsbGVyIHRoYW4gezJ9IiAtZiAkdC5Tb3VyY2UsIChGb3JtYXQtQnl0ZXNMb2NhbCAkY2FuZGlkYXRlQnl0ZXMpLCAoRm9ybWF0LUJ5dGVzTG9jYWwgKFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcykpKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgICAgIH0KCiAgICAgICAgICAgICAgICAgICAgJHJlbGF0aXZlT3JpZ2luYWwgPSBbSU8uUGF0aF06OkdldFJlbGF0aXZlUGF0aCgkdXNpbmc6SW5wdXRSb290LCAkdC5Tb3VyY2UpCiAgICAgICAgICAgICAgICAgICAgaWYgKFtJTy5QYXRoXTo6SXNQYXRoUm9vdGVkKCRyZWxhdGl2ZU9yaWdpbmFsKSAtb3IgJHJlbGF0aXZlT3JpZ2luYWwgLWVxICIuLiIgLW9yICRyZWxhdGl2ZU9yaWdpbmFsLlN0YXJ0c1dpdGgoIi4uIiArIFtJTy5QYXRoXTo6RGlyZWN0b3J5U2VwYXJhdG9yQ2hhcikpIHsKICAgICAgICAgICAgICAgICAgICAgICAgdGhyb3cgIlVuc2FmZSBmYWxsYmFjayBwYXRoOiAkcmVsYXRpdmVPcmlnaW5hbCIKICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgJGZhbGxiYWNrID0gW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgoSm9pbi1QYXRoICR1c2luZzpPdXRwdXRSb290ICRyZWxhdGl2ZU9yaWdpbmFsKSkKICAgICAgICAgICAgICAgICAgICBpZiAoW3N0cmluZ106OkVxdWFscygkZmFsbGJhY2ssIFtJTy5QYXRoXTo6R2V0RnVsbFBhdGgoJHQuU291cmNlKSwgW1N0cmluZ0NvbXBhcmlzb25dOjpPcmRpbmFsSWdub3JlQ2FzZSkpIHsKICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdCA9IFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTb3VyY2UgPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIERlc3RpbmF0aW9uID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiU2tpcCIKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEJlZm9yZUJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBBZnRlckJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAgICAgJHJlc3VsdEJhZy5BZGQoJHJlc3VsdCkKICAgICAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMXSB7MH0gLSBubyBzbWFsbGVyIG91dHB1dCIgLWYgJHQuU291cmNlKSAtRm9yZWdyb3VuZENvbG9yIFllbGxvdwogICAgICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgICAgIH0KCiAgICAgICAgICAgICAgICAgICAgIyBGaWxlTW9kZS5DcmVhdGVOZXcgaXMgYXRvbWljIGFuZCBtdXN0IG5vdCByZXBsYWNlIGV4aXN0aW5nIGFyY2hpdmUgZmlsZXMuCiAgICAgICAgICAgICAgICAgICAgJGZhbGxiYWNrRGlyID0gW0lPLlBhdGhdOjpHZXREaXJlY3RvcnlOYW1lKCRmYWxsYmFjaykKICAgICAgICAgICAgICAgICAgICBbSU8uRGlyZWN0b3J5XTo6Q3JlYXRlRGlyZWN0b3J5KCRmYWxsYmFja0RpcikgfCBPdXQtTnVsbAogICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gJG51bGwKICAgICAgICAgICAgICAgICAgICAkd3JpdGVTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICRjcmVhdGVkRmFsbGJhY2sgPSAkZmFsc2UKICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgIHRyeSB7CiAgICAgICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9IFtJTy5GaWxlXTo6T3BlbigkZmFsbGJhY2ssIFtJTy5GaWxlTW9kZV06OkNyZWF0ZU5ldywgW0lPLkZpbGVBY2Nlc3NdOjpXcml0ZSwgW0lPLkZpbGVTaGFyZV06Ok5vbmUpCiAgICAgICAgICAgICAgICAgICAgICAgICRjcmVhdGVkRmFsbGJhY2sgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAkcmVhZFN0cmVhbSA9IFtJTy5GaWxlXTo6T3BlbigkdC5Tb3VyY2UsIFtJTy5GaWxlTW9kZV06Ok9wZW4sIFtJTy5GaWxlQWNjZXNzXTo6UmVhZCwgW0lPLkZpbGVTaGFyZV06OlJlYWQpCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtLkNvcHlUbygkd3JpdGVTdHJlYW0pCiAgICAgICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbS5GbHVzaCgpCiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkd3JpdGVTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMgLW9yICRyZWFkU3RyZWFtLkxlbmd0aCAtbmUgW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiU291cmNlIHNpemUgY2hhbmdlZCBkdXJpbmcgb3JpZ2luYWwtY29weSBmYWxsYmFjay4iCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAgICAgJGNvcHlTdWNjZWVkZWQgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICBmaW5hbGx5IHsKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCRudWxsIC1uZSAkcmVhZFN0cmVhbSkgeyAkcmVhZFN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICR3cml0ZVN0cmVhbSkgeyAkd3JpdGVTdHJlYW0uRGlzcG9zZSgpIH0KICAgICAgICAgICAgICAgICAgICAgICAgaWYgKC1ub3QgJGNvcHlTdWNjZWVkZWQgLWFuZCAkY3JlYXRlZEZhbGxiYWNrKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGZhbGxiYWNrIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIFNldC1PdXRwdXRUaW1lcyAkZmFsbGJhY2sgJHQuQ3JlYXRpb25UaW1lICR0Lkxhc3RXcml0ZVRpbWUKICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICBTb3VyY2UgPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkZmFsbGJhY2sKICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIkNvcHkiCiAgICAgICAgICAgICAgICAgICAgICAgIEJlZm9yZUJ5dGVzID0gW0ludDY0XSR0LlNvdXJjZUJ5dGVzCiAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTCBGT1JNQVRdIHswfSAtIGNhbmRpZGF0ZSB3YXMgbm90IHNtYWxsZXI7IHVuY2hhbmdlZCBmaWxlIHNhdmVkIHRvIHsxfSIgLWYgJHQuU291cmNlLCAkZmFsbGJhY2spIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgcmV0dXJuICRyZXN1bHQKICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgfQoK')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.38: SKIP lines contain only status and path.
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
