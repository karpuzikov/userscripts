@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.34 - Under construction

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

rem ArchiveMedia v6.0.34 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.34 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.34 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.34 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.34 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.34 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.34: SKIP lines contain only status and path.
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
