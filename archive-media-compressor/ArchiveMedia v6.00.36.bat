@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.36 - Under construction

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

rem ArchiveMedia v6.0.36 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.36 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.36 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.36 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.36 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.36 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.36: SKIP lines contain only status and path.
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
AAAAAwADALQAAAAgXAAAAAA=
