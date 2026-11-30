@echo off
setlocal EnableExtensions DisableDelayedExpansion
title ArchiveMedia v6.0.29 - Under construction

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

rem ArchiveMedia v6.0.29 analysis-performance and payload-integrity patch.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $workerPattern='if \(\$storageType -in @\([^)]+\)\) \{\s*\$AnalysisParallel = \[Math\]::Min\(8, \[Math\]::Max\(4, \$logicalCpu\)\)\s*\}\s*else \{\s*\$AnalysisParallel = \[Math\]::Min\(24, \[Math\]::Max\(8, \$logicalCpu \* 2\)\)\s*\}'; $workerReplacement='if ($storageType -in @(''HDD'', ''Unknown'', ''Unspecified'')) { $AnalysisParallel = [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } elseif ($storageType -eq ''SSD'') { $AnalysisParallel = [Math]::Min(48, [Math]::Max(24, $logicalCpu * 3)) } else { $AnalysisParallel = [Math]::Min(24, [Math]::Max(8, $logicalCpu * 2)) }'; $s2=[regex]::Replace($s,$workerPattern,$workerReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.29 worker patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('$children = @($analysisJob.ChildJobs)','$children = $analysisJob.ChildJobs'); if($s -eq $before){throw 'ArchiveMedia v6.0.29 child-job patch did not match embedded payload.'}; $donePattern='\$done = @\(\$children \| Where-Object State -in @\([^)]+\)\)\.Count'; $doneReplacement='$done = 0; foreach ($child in $children) { if ($child.State -in @(''Completed'', ''Failed'', ''Stopped'')) { $done++ } }'; $s2=[regex]::Replace($s,$donePattern,$doneReplacement,1); if($s2 -eq $s){throw 'ArchiveMedia v6.0.29 progress-count patch did not match embedded payload.'}; $s=$s2; $before=$s; $s=$s.Replace('Start-Sleep -Milliseconds 150','Start-Sleep -Milliseconds 1000'); if($s -eq $before){throw 'ArchiveMedia v6.0.29 progress-poll patch did not match embedded payload.'}; $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){$msg=($parseErrors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '; throw ('ArchiveMedia payload syntax check failed: ' + $msg)}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Archive Media Compressor payload validation failed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.29 no-growth precommit protection (integrity-checked before launch).
set "ARCHIVEMEDIA_PS1=%PAYLOAD_DIR%\ArchiveMedia.ps1"
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $p=$env:ARCHIVEMEDIA_PS1; $s=[IO.File]::ReadAllText($p); $needle='            $sourceFull = [IO.Path]::GetFullPath($t.Source)'; $first=$s.IndexOf($needle,[StringComparison]::Ordinal); if($first -lt 0 -or $s.IndexOf($needle,$first+1,[StringComparison]::Ordinal) -ge 0){throw 'ArchiveMedia precommit patch marker must occur exactly once.'}; $insert=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('CiAgICAgICAgICAgICMgQXJjaGl2ZU1lZGlhIHY2LjAuMTQ6IHJlamVjdCBub24tc2F2aW5nIGNvbnZlcnNpb25zIEJFRk9SRSBjb21taXQuCiAgICAgICAgICAgIGlmICgkdC5BY3Rpb24gLWluIEAoIkNvbnZlcnRQaG90byIsICJSZW11eFZpZGVvIiwgIkVuY29kZVZpZGVvIikpIHsKICAgICAgICAgICAgICAgIFtJbnQ2NF0kY2FuZGlkYXRlQnl0ZXMgPSAoW0lPLkZpbGVJbmZvXTo6bmV3KCR0ZW1wKSkuTGVuZ3RoCiAgICAgICAgICAgICAgICBpZiAoJGNhbmRpZGF0ZUJ5dGVzIC1nZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHRlbXAgLUZvcmNlIC1FcnJvckFjdGlvbiBTdG9wCgogICAgICAgICAgICAgICAgICAgIGlmICgkdXNpbmc6T3BlcmF0aW9uTW9kZSAtZXEgIlJlcGxhY2UiKSB7CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFN1Y2Nlc3MgPSAkdHJ1ZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgU291cmNlID0gJHQuU291cmNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWN0aW9uID0gIlNraXAiCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBCZWZvcmVCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICAgICAgRXJyb3IgPSAiIgogICAgICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgICAgIFdyaXRlLUhvc3QgKCJbS0VQVCBPUklHSU5BTF0gezB9IC0gY2FuZGlkYXRlIHsxfSB3YXMgbm90IHNtYWxsZXIgdGhhbiB7Mn0iIC1mICR0LlNvdXJjZSwgKEZvcm1hdC1CeXRlc0xvY2FsICRjYW5kaWRhdGVCeXRlcyksIChGb3JtYXQtQnl0ZXNMb2NhbCAoW0ludDY0XSR0LlNvdXJjZUJ5dGVzKSkpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAkcmVsYXRpdmVPcmlnaW5hbCA9IFtJTy5QYXRoXTo6R2V0UmVsYXRpdmVQYXRoKCR1c2luZzpJbnB1dFJvb3QsICR0LlNvdXJjZSkKICAgICAgICAgICAgICAgICAgICBpZiAoW0lPLlBhdGhdOjpJc1BhdGhSb290ZWQoJHJlbGF0aXZlT3JpZ2luYWwpIC1vciAkcmVsYXRpdmVPcmlnaW5hbCAtZXEgIi4uIiAtb3IgJHJlbGF0aXZlT3JpZ2luYWwuU3RhcnRzV2l0aCgiLi4iICsgW0lPLlBhdGhdOjpEaXJlY3RvcnlTZXBhcmF0b3JDaGFyKSkgewogICAgICAgICAgICAgICAgICAgICAgICB0aHJvdyAiVW5zYWZlIGZhbGxiYWNrIHBhdGg6ICRyZWxhdGl2ZU9yaWdpbmFsIgogICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2sgPSBbSU8uUGF0aF06OkdldEZ1bGxQYXRoKChKb2luLVBhdGggJHVzaW5nOk91dHB1dFJvb3QgJHJlbGF0aXZlT3JpZ2luYWwpKQogICAgICAgICAgICAgICAgICAgIGlmIChbc3RyaW5nXTo6RXF1YWxzKCRmYWxsYmFjaywgW0lPLlBhdGhdOjpHZXRGdWxsUGF0aCgkdC5Tb3VyY2UpLCBbU3RyaW5nQ29tcGFyaXNvbl06Ok9yZGluYWxJZ25vcmVDYXNlKSkgewogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0ID0gW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBTdWNjZXNzID0gJHRydWUKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgRGVzdGluYXRpb24gPSAkdC5Tb3VyY2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFjdGlvbiA9ICJTa2lwIgogICAgICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEFmdGVyQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgICAgIEVycm9yID0gIiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkcmVzdWx0QmFnLkFkZCgkcmVzdWx0KQogICAgICAgICAgICAgICAgICAgICAgICBXcml0ZS1Ib3N0ICgiW0tFUFQgT1JJR0lOQUxdIHswfSAtIG5vIHNtYWxsZXIgb3V0cHV0IiAtZiAkdC5Tb3VyY2UpIC1Gb3JlZ3JvdW5kQ29sb3IgWWVsbG93CiAgICAgICAgICAgICAgICAgICAgICAgIHJldHVybiAkcmVzdWx0CiAgICAgICAgICAgICAgICAgICAgfQoKICAgICAgICAgICAgICAgICAgICAjIEZpbGVNb2RlLkNyZWF0ZU5ldyBpcyBhdG9taWMgYW5kIG11c3Qgbm90IHJlcGxhY2UgZXhpc3RpbmcgYXJjaGl2ZSBmaWxlcy4KICAgICAgICAgICAgICAgICAgICAkZmFsbGJhY2tEaXIgPSBbSU8uUGF0aF06OkdldERpcmVjdG9yeU5hbWUoJGZhbGxiYWNrKQogICAgICAgICAgICAgICAgICAgIFtJTy5EaXJlY3RvcnldOjpDcmVhdGVEaXJlY3RvcnkoJGZhbGxiYWNrRGlyKSB8IE91dC1OdWxsCiAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0gPSAkbnVsbAogICAgICAgICAgICAgICAgICAgICR3cml0ZVN0cmVhbSA9ICRudWxsCiAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICRjb3B5U3VjY2VlZGVkID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCRmYWxsYmFjaywgW0lPLkZpbGVNb2RlXTo6Q3JlYXRlTmV3LCBbSU8uRmlsZUFjY2Vzc106OldyaXRlLCBbSU8uRmlsZVNoYXJlXTo6Tm9uZSkKICAgICAgICAgICAgICAgICAgICAgICAgJGNyZWF0ZWRGYWxsYmFjayA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgICRyZWFkU3RyZWFtID0gW0lPLkZpbGVdOjpPcGVuKCR0LlNvdXJjZSwgW0lPLkZpbGVNb2RlXTo6T3BlbiwgW0lPLkZpbGVBY2Nlc3NdOjpSZWFkLCBbSU8uRmlsZVNoYXJlXTo6UmVhZCkKICAgICAgICAgICAgICAgICAgICAgICAgJHJlYWRTdHJlYW0uQ29weVRvKCR3cml0ZVN0cmVhbSkKICAgICAgICAgICAgICAgICAgICAgICAgJHdyaXRlU3RyZWFtLkZsdXNoKCkKICAgICAgICAgICAgICAgICAgICAgICAgaWYgKCR3cml0ZVN0cmVhbS5MZW5ndGggLW5lIFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcyAtb3IgJHJlYWRTdHJlYW0uTGVuZ3RoIC1uZSBbSW50NjRdJHQuU291cmNlQnl0ZXMpIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIHRocm93ICJTb3VyY2Ugc2l6ZSBjaGFuZ2VkIGR1cmluZyBvcmlnaW5hbC1jb3B5IGZhbGxiYWNrLiIKICAgICAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICAgICAkY29weVN1Y2NlZWRlZCA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgIGZpbmFsbHkgewogICAgICAgICAgICAgICAgICAgICAgICBpZiAoJG51bGwgLW5lICRyZWFkU3RyZWFtKSB7ICRyZWFkU3RyZWFtLkRpc3Bvc2UoKSB9CiAgICAgICAgICAgICAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHdyaXRlU3RyZWFtKSB7ICR3cml0ZVN0cmVhbS5EaXNwb3NlKCkgfQogICAgICAgICAgICAgICAgICAgICAgICBpZiAoLW5vdCAkY29weVN1Y2NlZWRlZCAtYW5kICRjcmVhdGVkRmFsbGJhY2spIHsKICAgICAgICAgICAgICAgICAgICAgICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZmFsbGJhY2sgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgICAgICAgICAgICAgICAgIH0KICAgICAgICAgICAgICAgICAgICB9CiAgICAgICAgICAgICAgICAgICAgU2V0LU91dHB1dFRpbWVzICRmYWxsYmFjayAkdC5DcmVhdGlvblRpbWUgJHQuTGFzdFdyaXRlVGltZQogICAgICAgICAgICAgICAgICAgICRyZXN1bHQgPSBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICAgICAgICAgICAgICAgICAgU3VjY2VzcyA9ICR0cnVlCiAgICAgICAgICAgICAgICAgICAgICAgIFNvdXJjZSA9ICR0LlNvdXJjZQogICAgICAgICAgICAgICAgICAgICAgICBEZXN0aW5hdGlvbiA9ICRmYWxsYmFjawogICAgICAgICAgICAgICAgICAgICAgICBBY3Rpb24gPSAiQ29weSIKICAgICAgICAgICAgICAgICAgICAgICAgQmVmb3JlQnl0ZXMgPSBbSW50NjRdJHQuU291cmNlQnl0ZXMKICAgICAgICAgICAgICAgICAgICAgICAgQWZ0ZXJCeXRlcyA9IFtJbnQ2NF0kdC5Tb3VyY2VCeXRlcwogICAgICAgICAgICAgICAgICAgICAgICBFcnJvciA9ICIiCiAgICAgICAgICAgICAgICAgICAgfQogICAgICAgICAgICAgICAgICAgICRyZXN1bHRCYWcuQWRkKCRyZXN1bHQpCiAgICAgICAgICAgICAgICAgICAgV3JpdGUtSG9zdCAoIltLRVBUIE9SSUdJTkFMIEZPUk1BVF0gezB9IC0gY2FuZGlkYXRlIHdhcyBub3Qgc21hbGxlcjsgdW5jaGFuZ2VkIGZpbGUgc2F2ZWQgdG8gezF9IiAtZiAkdC5Tb3VyY2UsICRmYWxsYmFjaykgLUZvcmVncm91bmRDb2xvciBZZWxsb3cKICAgICAgICAgICAgICAgICAgICByZXR1cm4gJHJlc3VsdAogICAgICAgICAgICAgICAgfQogICAgICAgICAgICB9Cgo=')); $s=$s.Replace($needle,$insert+$needle); $tokens=$null; $parseErrors=$null; $null=[System.Management.Automation.Language.Parser]::ParseInput($s,[ref]$tokens,[ref]$parseErrors); if($parseErrors.Count -gt 0){throw ('ArchiveMedia safety patch syntax error: '+(($parseErrors | ForEach-Object Message) -join '; '))}; [IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo ERROR: ArchiveMedia safety patch failed. Nothing was processed.
    pause
    exit /b 1
)
set "ARCHIVEMEDIA_PS1="

rem ArchiveMedia v6.0.29: SKIP lines contain only status and path.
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
