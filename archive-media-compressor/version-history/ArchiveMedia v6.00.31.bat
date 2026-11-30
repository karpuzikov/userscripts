@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.31 - Under construction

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

rem ArchiveMedia v6.0.31 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.31 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.31 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.31 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.31 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.31 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.31: SKIP lines contain only status and path.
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
AwC0AAAAOF0AAAAA
