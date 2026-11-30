@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.30 - Under construction

rem Dependency install/update check runs at most once a week; a missing tool triggers it immediately.
set "ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR=%LOCALAPPDATA%\Karpuzikov Tools\ArchiveMedia"
set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"
if exist "%ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR%\last-dependency-check.txt" (
    forfiles /p "%ARCHIVEMEDIA_DEPENDENCY_STAMP_DIR%" /m "last-dependency-check.txt" /d -7 >nul 2>&1
    if errorlevel 1 set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=0"
)
where pwsh.exe >nul 2>&1 || if not exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"
where ffmpeg.exe >nul 2>&1 || if not exist "%LOCALAPPDATA%\Microsoft\WinGet\Links\ffmpeg.exe" set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"
where ffprobe.exe >nul 2>&1 || if not exist "%LOCALAPPDATA%\Microsoft\WinGet\Links\ffprobe.exe" set "ARCHIVEMEDIA_CHECK_DEPENDENCIES=1"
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

rem ArchiveMedia v6.0.30 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.30 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.30 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.30 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.30 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.30 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.30: SKIP lines contain only status and path.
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
