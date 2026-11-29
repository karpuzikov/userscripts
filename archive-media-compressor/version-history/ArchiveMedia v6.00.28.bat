@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.28 - Under construction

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

rem ArchiveMedia v6.0.28 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.28 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.28 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.28 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.28 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.28 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.28: SKIP lines contain only status and path.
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
hloAAAAA
