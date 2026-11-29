@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.25 - Under construction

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

rem ArchiveMedia v6.0.23 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.23 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.23 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.23 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.23 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.23 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.23: SKIP lines contain only status and path.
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
rd /s /q "%WORK%" >nul 2>&1
exit /b %RC%

::ARCHIVE_PAYLOAD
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
