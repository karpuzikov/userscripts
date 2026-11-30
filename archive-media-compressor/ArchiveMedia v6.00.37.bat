@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.37 - Under construction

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

rem ArchiveMedia v6.0.37 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.37 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.37 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.37 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.37 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.37 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.37: SKIP lines contain only status and path.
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
LnR4dFBLBQYAAAAAAwADALQAAAApXAAAAAA=
