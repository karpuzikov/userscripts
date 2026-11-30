@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.35 - Under construction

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

rem ArchiveMedia v6.0.35 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.35 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.35 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.35 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.35 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.35 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.35: SKIP lines contain only status and path.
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
dHh0UEsFBgAAAAADAAMAtAAAAChcAAAAAA==
