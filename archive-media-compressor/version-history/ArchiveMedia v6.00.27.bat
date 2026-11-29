@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.27 - Under construction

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
AAMAtAAAAP5YAAAAAA==
