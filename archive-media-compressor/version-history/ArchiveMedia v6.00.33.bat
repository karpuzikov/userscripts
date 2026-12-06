@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.33 - Under construction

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

rem ArchiveMedia v6.0.33 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.33 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.33 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.33 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.33 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.33 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.33: SKIP lines contain only status and path.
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
