@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.26 - Under construction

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
