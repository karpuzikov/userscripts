@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Corrupt Image Verifier v2.4.9 - Under construction

rem Drop image folders (scan) or image files (single check) onto this .bat, or double-click it.
rem No CALL/GOTO labels are used so GitHub Raw LF line endings cannot break execution.

rem Only PowerShell 7 is needed here. The app installs FFmpeg and ImageMagick with WinGet when it cannot find them.
set "PWSH="
for /f "delims=" %%P in ('where pwsh.exe 2^>nul') do if not defined PWSH set "PWSH=%%P"
if not defined PWSH if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"

set "WINGET="
where winget.exe >nul 2>&1
if not errorlevel 1 set "WINGET=winget.exe"
if not defined WINGET if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe" set "WINGET=%LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe"

if not defined PWSH if not defined WINGET (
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

if not defined PWSH if not defined WINGET (
    echo.
    echo ERROR: WinGet is still unavailable after installation.
    pause
    exit /b 1
)

if not defined PWSH (
    echo [SETUP] Installing Microsoft.PowerShell...
    "%WINGET%" install --id Microsoft.PowerShell -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
    if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
)
if not defined PWSH (
    echo.
    echo ERROR: PowerShell 7 is unavailable after installing Microsoft.PowerShell.
    pause
    exit /b 1
)

set "PATH=%PATH%;%LOCALAPPDATA%\Microsoft\WinGet\Links;%ProgramFiles%\PowerShell\7"
for /d %%D in ("%ProgramFiles%\ImageMagick-*") do if exist "%%~fD\magick.exe" set "PATH=%PATH%;%%~fD"

set "WORK=%TEMP%\CorruptImageVerifier_%RANDOM%_%RANDOM%"
set "CIV_SELF=%~f0"
set "CIV_PS1=%WORK%\CorruptImageVerifier.ps1"
mkdir "%WORK%" >nul 2>&1

rem The PowerShell app is stored as plain text after the payload marker at the end of this file.
"%PWSH%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $lines=[IO.File]::ReadAllLines($env:CIV_SELF); $marker=[Array]::LastIndexOf($lines,'::CORRUPT_IMAGE_VERIFIER_PAYLOAD'); if($marker -lt 0){throw 'Embedded Corrupt Image Verifier payload not found.'}; $script=$lines[($marker+1)..($lines.Count-1)] -join [Environment]::NewLine; $tokens=$null; $errors=$null; $null=[Management.Automation.Language.Parser]::ParseInput($script,[ref]$tokens,[ref]$errors); if($errors.Count){throw ('Payload syntax error: '+(($errors | ForEach-Object { '{0}: {1}' -f $_.Extent.StartLineNumber,$_.Message }) -join '; '))}; [IO.File]::WriteAllText($env:CIV_PS1,$script,[Text.UTF8Encoding]::new($true))"
if errorlevel 1 (
    if exist "%WORK%" rd /s /q "%WORK%" >nul 2>&1
    echo.
    echo ERROR: Corrupt Image Verifier payload extraction failed.
    pause
    exit /b 1
)

"%PWSH%" -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%CIV_PS1%" %*
set "RC=%ERRORLEVEL%"
rd /s /q "%WORK%" >nul 2>&1
exit /b %RC%

::CORRUPT_IMAGE_VERIFIER_PAYLOAD
#requires -Version 7.0
# Corrupt Image Verifier - console app embedded in "Corrupt Image Verifier vX.XX.XX.bat".
# Dropped files are checked one by one; dropped folders are scanned.
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$CorruptImageVerifierDroppedPaths = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$CorruptImageVerifierVersion = "2.4.9"

$ImageExtensions = @(
    ".jpg", ".jpeg", ".jpe", ".jfif", ".png", ".apng", ".gif", ".webp",
    ".bmp", ".dib", ".tif", ".tiff", ".ico", ".jp2", ".j2k", ".jpf",
    ".jpx", ".jpm", ".heic", ".heif", ".avif", ".pcx", ".tga", ".ppm",
    ".pgm", ".pbm", ".pnm", ".dds"
)

# Classification rules (never weaken):
# - CORRUPT only for a zero-byte file, or a decoder failure on a file whose magic bytes
#   match no known image format. Decoder failure alone never proves corruption, and a
#   valid image with the wrong extension (e.g. HEIC named .JPG) is never CORRUPT.
# - HEIC/HEIF content is decoded with FFmpeg (ImageMagick's Windows build has no HEVC decoder).
# - Truncated/missing-EOI JPEGs and decoder warnings are WARNING.
# - No visual "looks damaged" guessing: it flagged bold, colorful art and made the user review files.
# - Scanning is read-only. Files move only after an explicit [M] and a fresh re-check.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

public sealed class CorruptImageVerifierResult
{
    public string Status;
    public string Reason;
    public string RealExtension;  // set when the bytes are another format than the extension says
    public CorruptImageVerifierResult(string status, string reason) { Status = status; Reason = reason; }
}

public sealed class CorruptImageVerifierFolderScan
{
    public List<string> Files = new List<string>();
    public List<string> UnreadableFolders = new List<string>();
}

public static class CorruptImageVerifierEngine
{
    public static int DecoderTimeoutMilliseconds = 10 * 60 * 1000;

    // Format each extension promises; used to spot files whose bytes are another format.
    static readonly Dictionary<string, string> ExtensionFormats = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
    {
        { ".jpg", "JPEG" }, { ".jpeg", "JPEG" }, { ".jpe", "JPEG" }, { ".jfif", "JPEG" },
        { ".png", "PNG" }, { ".apng", "PNG" }, { ".gif", "GIF" }, { ".bmp", "BMP" },
        { ".tif", "TIFF" }, { ".tiff", "TIFF" }, { ".webp", "WebP" }, { ".heic", "HEIC" }, { ".avif", "AVIF" },
        { ".jp2", "JPEG 2000" }, { ".j2k", "JPEG 2000" }, { ".jpf", "JPEG 2000" }, { ".jpx", "JPEG 2000" }, { ".jpm", "JPEG 2000" }
    };

    static readonly Dictionary<string, string> ContentExtensions = new Dictionary<string, string>
    {
        { "JPEG", ".jpg" }, { "PNG", ".png" }, { "GIF", ".gif" }, { "BMP", ".bmp" }, { "TIFF", ".tif" },
        { "WebP", ".webp" }, { "HEIC", ".heic" }, { "AVIF", ".avif" }, { "JPEG 2000", ".jp2" },
        { "Video (QuickTime MOV)", ".mov" }
    };

    // ImageMagick coder forced from the real content, so a wrong extension cannot pick the wrong decoder.
    static readonly Dictionary<string, string> MagickCoders = new Dictionary<string, string>
    {
        { "JPEG", "jpeg" }, { "PNG", "png" }, { "GIF", "gif" }, { "BMP", "bmp" }, { "TIFF", "tiff" },
        { "WebP", "webp" }, { "AVIF", "avif" }, { "JPEG 2000", "jp2" }
    };

    // Words in decoder warnings that point at damaged data (benign TIFF tag warnings stay GOOD).
    // Decoder messages seen on healthy files. No "missing FF D9" check either: Samsung, Viber
    // and others append data after the JPEG end marker; a really cut file gives "Premature end".
    static readonly string[] BenignDecoderMessages = {
        "Invalid SOS parameters for sequential JPEG",   // Samsung phone JPEGs, decode perfectly
        "non monotonically increasing dts"              // FFmpeg null muxer on HEIC tiles
    };

    static readonly string[] DamageWords = {
        "premature end", "corrupt", "truncat", "crc", "insufficient image data", "unexpected end",
        "huffman", "invalid", "broken", "not enough", "end of file", "checksum", "damaged"
    };

    sealed class ProcessRun { public int ExitCode; public byte[] Output; public string Error; public bool TimedOut; }


    static CorruptImageVerifierResult Result(string status, string reason)
    {
        return new CorruptImageVerifierResult(status, reason);
    }

    public static CorruptImageVerifierFolderScan CollectImages(string root, string[] extensions, string[] excludedFolders)
    {
        var wanted = new HashSet<string>(extensions, StringComparer.OrdinalIgnoreCase);
        var excluded = new HashSet<string>((excludedFolders ?? new string[0]).Select(f => f.TrimEnd('\\', '/')), StringComparer.OrdinalIgnoreCase);
        var scan = new CorruptImageVerifierFolderScan();
        var pending = new Stack<string>();
        pending.Push(root);
        while (pending.Count > 0)
        {
            string folder = pending.Pop();
            try
            {
                foreach (string file in Directory.EnumerateFiles(folder))
                    if (wanted.Contains(Path.GetExtension(file))) scan.Files.Add(file);
                foreach (string child in Directory.EnumerateDirectories(folder))
                {
                    var info = new DirectoryInfo(child);
                    if ((info.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                    // Windows system folders such as "System Volume Information" and "$RECYCLE.BIN".
                    if ((info.Attributes & (FileAttributes.Hidden | FileAttributes.System)) == (FileAttributes.Hidden | FileAttributes.System)) continue;
                    if (info.Name.EndsWith("_CORRUPTED", StringComparison.OrdinalIgnoreCase)) continue;
                    if (excluded.Contains(info.FullName.TrimEnd('\\', '/'))) continue;  // unticked in the folder list
                    pending.Push(child);
                }
            }
            catch (Exception) when (folder != root)
            {
                scan.UnreadableFolders.Add(folder);
            }
        }
        return scan;
    }

    public static CorruptImageVerifierResult Classify(string path, string magick, string ffmpeg)
    {
        FileInfo info;
        try
        {
            info = new FileInfo(path);
            if (!info.Exists) return Result("error", "File no longer exists");
            if (info.LinkTarget != null) return Result("error", "Symbolic links are never modified");
            if (info.Length == 0) return Result("corrupt", "Empty image file (0 bytes)");
        }
        catch (Exception e) { return Result("error", "File access failed: " + e.Message); }

        string extension = info.Extension.ToLowerInvariant();
        byte[] head;
        try
        {
            using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                head = new byte[Math.Min(64L, stream.Length)];
                int read = 0;
                while (read < head.Length)
                {
                    int n = stream.Read(head, read, head.Length - read);
                    if (n <= 0) break;
                    read += n;
                }
            }
        }
        catch (UnauthorizedAccessException e) { return Result("error", "Permission denied: " + e.Message); }
        catch (IOException e) { return Result("error", "File read failed: " + e.Message); }

        string content = DetectContentFormat(head);
        string expected;
        string wrongExtension = content != null && ExtensionFormats.TryGetValue(extension, out expected) && expected != content
            ? "Wrong extension: content is " + content + ", named " + info.Extension : null;
        string realExtension = null;
        if (content != null && !ContentExtensions.TryGetValue(content, out realExtension))
            realExtension = content.StartsWith("Video") ? ".mp4" : null;
        if (content != null && content.StartsWith("Video"))
            return new CorruptImageVerifierResult("warning", "Not an image: " + content + ", named " + info.Extension) { RealExtension = realExtension };
        CorruptImageVerifierResult classified = ClassifyImage(path, magick, ffmpeg, info, extension, head, content, wrongExtension);
        if (wrongExtension != null) classified.RealExtension = realExtension;
        return classified;
    }

    static CorruptImageVerifierResult ClassifyImage(string path, string magick, string ffmpeg, FileInfo info, string extension,
        byte[] head, string content, string wrongExtension)
    {
        bool isHeif = content == "HEIC" || ((extension == ".heic" || extension == ".heif") && content == null);
        string coder;
        string magickInput = content != null && MagickCoders.TryGetValue(content, out coder) ? coder + ":" + path : path;

        ProcessRun decode = isHeif
            ? Run(ffmpeg, new[] { "-v", "error", "-nostdin", "-i", path, "-map", "0:v", "-f", "null", "-" })
            : Run(magick, new[] { magickInput, "-format", "%w %h\\n", "info:" });
        if (decode.TimedOut) return Result("warning", "Decoder timed out after 10 minutes");
        decode.Error = string.Join("\n", (decode.Error ?? "").Split('\n')
            .Where(l => l.Trim().Length > 0 && !BenignDecoderMessages.Any(benign => l.Contains(benign))));
        string message = CleanMessage(decode.Error, path);
        if (isHeif)
        {
            // FFmpeg reports damage only on stderr at -v error; exit code alone misses some.
            if (decode.ExitCode == 0 && message.Length == 0)
                return Result(wrongExtension != null ? "warning" : "good", wrongExtension ?? "");
            string failure = message.Length > 0 ? message : "exit code " + decode.ExitCode;
            return Result("warning", (wrongExtension != null ? wrongExtension + " - " : "") + "HEIC decoder failed: " + failure);
        }

        if (decode.ExitCode == 0)
        {
            if (wrongExtension != null) return Result("warning", wrongExtension);
            if (LooksDamaged(message)) return Result("warning", message);
            return Result("good", "");
        }

        string signatureIssue = SignatureIssue(extension, head);
        if (signatureIssue != null && content == null)
            return Result("corrupt", signatureIssue + ", no other known format; first bytes: "
                + BitConverter.ToString(head, 0, Math.Min(12, head.Length)).Replace("-", " "));
        if (wrongExtension != null) return Result("warning", wrongExtension + " - decoder failed: " + message);
        string lower = message.ToLowerInvariant();
        if (lower.Contains("no decode delegate") || lower.Contains("delegate library support not built-in")
            || lower.Contains("not supported") || lower.Contains("unsupported"))
            return Result("unsupported", message);
        return Result("warning", message.Length > 0 ? message : "Decoder failed with exit code " + decode.ExitCode);
    }

    static bool LooksDamaged(string message)
    {
        string lower = message.ToLowerInvariant();
        return DamageWords.Any(word => lower.Contains(word));
    }

    static string CleanMessage(string error, string path)
    {
        string line = (error ?? "").Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)
            .Select(l => l.Trim()).FirstOrDefault(l => l.Length > 0) ?? "";
        int quote = line.IndexOf(" `", StringComparison.Ordinal);  // ImageMagick: "message `file' @ ..."
        if (quote > 0) line = line.Substring(0, quote);
        line = line.Replace(path, "[this image]");
        line = System.Text.RegularExpressions.Regex.Replace(line, @"^(magick|convert)[\w.-]*:\s*", "", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
        line = System.Text.RegularExpressions.Regex.Replace(line, @"^(\[[^\]]*\]\s*)+", "");
        int at = line.IndexOf(" @ ", StringComparison.Ordinal);
        if (at > 0) line = line.Substring(0, at);
        return line.Trim().TrimEnd('.', ' ');
    }

    // What the bytes really are, whatever the extension says. null = no known image format.
    public static string DetectContentFormat(byte[] head)
    {
        string ascii = Encoding.ASCII.GetString(head);
        if (head.Length >= 3 && head[0] == 0xFF && head[1] == 0xD8 && head[2] == 0xFF) return "JPEG";
        if (head.Length >= 4 && head[0] == 0x89 && ascii.Substring(1, 3) == "PNG") return "PNG";
        if (ascii.StartsWith("GIF87a") || ascii.StartsWith("GIF89a")) return "GIF";
        if (ascii.StartsWith("BM")) return "BMP";
        if (ascii.StartsWith("II*\0") || ascii.StartsWith("MM\0*")) return "TIFF";
        if (ascii.Length >= 12 && ascii.StartsWith("RIFF") && ascii.Substring(8, 4) == "WEBP") return "WebP";
        if (ascii.Length >= 12 && ascii.Substring(4, 4) == "ftyp")
        {
            string brands = ascii.Substring(8);
            foreach (string brand in new[] { "heic", "heix", "hevc", "hevx", "heim", "heis", "mif1", "msf1" })
                if (brands.Contains(brand)) return brands.Contains("avif") ? "AVIF" : "HEIC";
            if (brands.Contains("avif") || brands.Contains("avis")) return "AVIF";
            string majorBrand = ascii.Substring(8, 4).Trim('\0', ' ');
            return majorBrand == "qt" ? "Video (QuickTime MOV)" : "Video (MP4, brand " + majorBrand + ")";
        }
        // Classic QuickTime files start with an atom other than ftyp.
        if (ascii.Length >= 8 && new[] { "wide", "mdat", "moov", "free", "skip", "pnot" }.Contains(ascii.Substring(4, 4)))
            return "Video (QuickTime MOV)";
        if (head.Length >= 12 && head[4] == 0x6A && head[5] == 0x50) return "JPEG 2000";
        return null;
    }

    public static string SignatureIssue(string extension, byte[] head)
    {
        Func<byte[], bool> startsWith = bytes => head.Length >= bytes.Length && bytes.Select((b, i) => head[i] == b).All(x => x);
        byte[] jpeg = { 0xFF, 0xD8 };
        byte[] png = { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
        byte[] tiffLittle = { 0x49, 0x49, 0x2A, 0x00 };
        byte[] tiffBig = { 0x4D, 0x4D, 0x00, 0x2A };
        string ascii = Encoding.ASCII.GetString(head);
        switch (extension)
        {
            case ".jpg": case ".jpeg": case ".jpe": case ".jfif":
                return startsWith(jpeg) ? null : "Invalid JPEG signature (missing FF D8 start marker)";
            case ".png": case ".apng":
                return startsWith(png) ? null : "Invalid PNG signature";
            case ".gif":
                return ascii.StartsWith("GIF87a") || ascii.StartsWith("GIF89a") ? null : "Invalid GIF signature";
            case ".bmp":
                return ascii.StartsWith("BM") ? null : "Invalid BMP signature";
            case ".tif": case ".tiff":
                return startsWith(tiffLittle) || startsWith(tiffBig) ? null : "Invalid TIFF signature";
            case ".webp":
                return ascii.Length >= 12 && ascii.StartsWith("RIFF") && ascii.Substring(8, 4) == "WEBP" ? null : "Invalid WebP signature";
            case ".ico":
                return startsWith(new byte[] { 0, 0, 1, 0 }) ? null : "Invalid ICO signature";
            case ".dds":
                return ascii.StartsWith("DDS ") ? null : "Invalid DDS signature";
            case ".pcx":
                return startsWith(new byte[] { 0x0A }) ? null : "Invalid PCX signature";
            case ".ppm":
                return ascii.StartsWith("P3") || ascii.StartsWith("P6") ? null : "Invalid PPM signature";
            case ".pgm":
                return ascii.StartsWith("P2") || ascii.StartsWith("P5") ? null : "Invalid PGM signature";
            case ".pbm":
                return ascii.StartsWith("P1") || ascii.StartsWith("P4") ? null : "Invalid PBM signature";
            case ".pnm":
                return ascii.Length >= 2 && ascii[0] == 'P' && ascii[1] >= '1' && ascii[1] <= '6' ? null : "Invalid PNM signature";
            case ".jp2": case ".j2k": case ".jpf": case ".jpx": case ".jpm":
                bool box = startsWith(new byte[] { 0, 0, 0, 0x0C, 0x6A, 0x50, 0x20, 0x20, 0x0D, 0x0A, 0x87, 0x0A });
                bool codestream = startsWith(new byte[] { 0xFF, 0x4F, 0xFF, 0x51 });
                return box || codestream ? null : "Invalid JPEG 2000 signature";
            default:
                return null;  // HEIC/HEIF/AVIF/TGA/DIB: no reliable magic bytes, never CORRUPT by signature
        }
    }

    public static bool FilesEqual(string first, string second)
    {
        using (var a = new FileStream(first, FileMode.Open, FileAccess.Read, FileShare.Read))
        using (var b = new FileStream(second, FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            if (a.Length != b.Length) return false;
            var bufferA = new byte[1 << 20];
            var bufferB = new byte[1 << 20];
            while (true)
            {
                int readA = a.Read(bufferA, 0, bufferA.Length);
                int readB = 0;
                while (readB < readA)
                {
                    int n = b.Read(bufferB, readB, readA - readB);
                    if (n <= 0) return false;
                    readB += n;
                }
                if (readA == 0) return true;
                if (!bufferA.AsSpan(0, readA).SequenceEqual(bufferB.AsSpan(0, readA))) return false;
            }
        }
    }

    static ProcessRun Run(string exe, string[] arguments)
    {
        var start = new ProcessStartInfo(exe)
        {
            UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true,
            StandardErrorEncoding = Encoding.UTF8  // Cyrillic paths came back as mojibake in the OEM code page
        };
        foreach (string argument in arguments) start.ArgumentList.Add(argument);
        // Files already run in parallel; one decoder thread each avoids oversubscription.
        start.Environment["MAGICK_THREAD_LIMIT"] = "1";
        using (var process = Process.Start(start))
        {
            var errorTask = process.StandardError.ReadToEndAsync();
            var output = new MemoryStream();
            var outputTask = process.StandardOutput.BaseStream.CopyToAsync(output);
            if (!process.WaitForExit(DecoderTimeoutMilliseconds))
            {
                try { process.Kill(true); } catch (Exception) { }
                return new ProcessRun { ExitCode = -1, Output = new byte[0], Error = "", TimedOut = true };
            }
            outputTask.Wait();
            return new ProcessRun { ExitCode = process.ExitCode, Output = output.ToArray(), Error = errorTask.Result };
        }
    }
}
'@

$StatusLabels = @{ good = "GOOD"; corrupt = "CORRUPT"; warning = "WARNING"; unsupported = "UNSUPPORTED"; error = "ERROR" }
$StatusColors = @{ good = "Green"; corrupt = "Red"; warning = "Yellow"; unsupported = "DarkGray"; error = "Magenta" }

function Write-Section([string]$Text) {
    Write-Host ""
    Write-Host "=== $Text ===" -ForegroundColor Cyan
}

# Ctrl+click opens the file in Windows Terminal (OSC 8 link); plain text elsewhere.
function Format-PathLink([string]$Path) {
    try { $uri = [Uri]::new($Path).AbsoluteUri }
    catch { return $Path }  # display only: an odd path is printed as plain text
    return "`e]8;;$uri`e\$Path`e]8;;`e\"
}

function Write-RunLog([string]$Line) {
    if ($script:RunLog) { $script:RunLog.WriteLine(("{0:HH:mm:ss} {1}" -f (Get-Date), $Line)) }
}

function Write-Finding([string]$Status, [string]$Path, [string]$Reason) {
    $label = $StatusLabels[$Status]
    Write-Host ("[{0}] " -f $label) -ForegroundColor $StatusColors[$Status] -NoNewline
    Write-Host (Format-PathLink $Path)
    if ($Reason) { Write-Host "    $Reason" -ForegroundColor DarkGray }
    Write-RunLog "[$label] $Path$(if ($Reason) { " | $Reason" })"
}

# Full path without a trailing slash, except a drive root keeps it; a bare drive letter means
# "current folder on that drive" in Windows and breaks every path built from it.
function ConvertTo-FolderPath([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    if ($full -eq [IO.Path]::GetPathRoot($full)) { return $full }
    return $full.TrimEnd("\", "/")
}

function Select-Folder([string]$Title) {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = [System.Windows.Forms.FolderBrowserDialog]::new()
        $dialog.Description = $Title
        $dialog.ShowNewFolderButton = $false
        if ($script:RecentFolder -and (Test-Path -LiteralPath $script:RecentFolder -PathType Container)) {
            $dialog.SelectedPath = [string]$script:RecentFolder
        }
        # The terminal window owns the dialog: it stays above the terminal, and clicking the terminal brings it back.
        if (-not ("CorruptImageVerifierWindow" -as [type])) {
            Add-Type -ReferencedAssemblies @([System.Windows.Forms.IWin32Window].Assembly.Location, [System.Windows.Forms.Form].Assembly.Location, "System.Runtime") -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public sealed class CorruptImageVerifierWindow : System.Windows.Forms.IWin32Window
{
    [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr window, uint flags);
    public IntPtr Handle { get { return GetAncestor(GetConsoleWindow(), 3); } } // 3 = GA_ROOTOWNER
}
"@
        }
        $owner = [CorruptImageVerifierWindow]::new()
        if ($owner.Handle -eq [IntPtr]::Zero) { $owner = $null }
        Write-Host "Choose the folder in the dialog window..." -ForegroundColor DarkGray
        $answer = $dialog.ShowDialog($owner)
        if ($answer -eq [System.Windows.Forms.DialogResult]::OK) {
            return ConvertTo-FolderPath $dialog.SelectedPath
        }
        return $null
    }
    catch {
        # No folder dialog available (e.g. non-Windows test host): fall back to console input.
    }
    $typed = (Read-Host $Title).Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($typed)) { return $null }
    return ConvertTo-FolderPath $typed
}

function Resolve-Executable([string]$Name, [string[]]$FallbackPatterns = @()) {
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    foreach ($pattern in $FallbackPatterns) {
        $found = Get-ChildItem -Path $pattern -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
        if ($found) { return $found[0].FullName }
    }
    return $null
}

function Install-MissingTool([string]$Name, [string]$WingetId, [string[]]$FallbackPatterns) {
    $path = Resolve-Executable $Name $FallbackPatterns
    if ($path) { return $path }
    $winget = $env:WINGET
    if (-not $winget) {
        $wingetCommand = Get-Command winget -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($wingetCommand) { $winget = $wingetCommand.Source }
    }
    if (-not $winget) { throw "$Name was not found and WinGet is not available. Install $WingetId manually, then run this again." }
    Write-Host "[SETUP] $Name was not found. Installing $WingetId..." -ForegroundColor Yellow
    & $winget install --id $WingetId -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Host
    $wingetExitCode = $LASTEXITCODE
    $path = Resolve-Executable $Name $FallbackPatterns
    if (-not $path) { throw "$WingetId was installed (winget exit code $wingetExitCode) but $Name was still not found. Run: winget install --id $WingetId -e" }
    return $path
}

function Get-StorageType([string]$Folder) {
    try {
        $root = [IO.Path]::GetPathRoot($Folder).TrimEnd("\")
        if ($root -match "^([A-Za-z]):$") {
            $disk = Get-Partition -DriveLetter $Matches[1] -ErrorAction Stop | Get-Disk -ErrorAction Stop
            $physical = Get-PhysicalDisk -ErrorAction Stop |
                Where-Object { [string]$_.DeviceId -eq [string]$disk.Number } | Select-Object -First 1
            if ($physical -and $physical.MediaType) { return [string]$physical.MediaType }
        }
    }
    catch {
        # Storage type only tunes the worker count.
    }
    return "Unknown"
}

# Console checklist of the immediate subfolders (all ticked, Claude Code style). Returns the full paths left unticked.
function Select-ExcludedSubfolders([string]$Root) {
    $hidden = [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System
    $folders = @(Get-ChildItem -LiteralPath $Root -Directory -ErrorAction SilentlyContinue |
        Where-Object { -not $_.LinkTarget -and -not $_.Name.EndsWith("_CORRUPTED", [StringComparison]::OrdinalIgnoreCase) -and
            ($_.Attributes -band $hidden) -ne $hidden } |
        Sort-Object Name)
    if ($folders.Count -eq 0 -or [Console]::IsInputRedirected) { return @() }
    $checked = [bool[]]::new($folders.Count)
    for ($i = 0; $i -lt $folders.Count; $i++) { $checked[$i] = $true }
    $count = $folders.Count + 1  # the last row is "Continue"
    $cursor = 0
    $top = 0
    Write-Host ""
    Write-Host "Folders to scan in $Root" -ForegroundColor Cyan
    Write-Host "Up/Down move, Space or Enter toggles, A all/none. Choose Continue to start." -ForegroundColor DarkGray
    $view = [Math]::Max(3, [Math]::Min($count, [Console]::WindowHeight - 8))
    for ($i = 0; $i -lt $view; $i++) { Write-Host "" }
    $startRow = [Console]::CursorTop - $view
    $done = $false
    try {
        [Console]::CursorVisible = $false
        while (-not $done) {
            if ($cursor -lt $top) { $top = $cursor } elseif ($cursor -ge $top + $view) { $top = $cursor - $view + 1 }
            $width = [Math]::Max(10, [Console]::WindowWidth - 1)
            for ($row = 0; $row -lt $view; $row++) {
                $index = $top + $row
                [Console]::SetCursorPosition(0, $startRow + $row)
                if ($index -ge $count) { Write-Host (" " * $width) -NoNewline; continue }
                $label = if ($index -eq $folders.Count) { "  Continue" } else { "  [{0}] {1}" -f $(if ($checked[$index]) { "x" } else { " " }), $folders[$index].Name }
                $label = $label.PadRight($width).Substring(0, $width)
                if ($index -eq $cursor) { Write-Host $label -NoNewline -ForegroundColor Black -BackgroundColor Cyan }
                else { Write-Host $label -NoNewline }
            }
            switch ([Console]::ReadKey($true).Key) {
                "UpArrow"   { $cursor = ($cursor - 1 + $count) % $count }
                "DownArrow" { $cursor = ($cursor + 1) % $count }
                "Home"      { $cursor = 0 }
                "End"       { $cursor = $count - 1 }
                "PageUp"    { $cursor = [Math]::Max(0, $cursor - $view) }
                "PageDown"  { $cursor = [Math]::Min($count - 1, $cursor + $view) }
                "A" {
                    $set = $checked -contains $false
                    for ($i = 0; $i -lt $folders.Count; $i++) { $checked[$i] = $set }
                }
                { $_ -in "Spacebar", "Enter" } {
                    if ($cursor -eq $folders.Count) { $done = $true } else { $checked[$cursor] = -not $checked[$cursor] }
                }
                "Escape"    { $done = $true }
            }
        }
    }
    finally {
        [Console]::CursorVisible = $true
        [Console]::SetCursorPosition(0, $startRow + $view)
    }
    $excluded = @()
    for ($i = 0; $i -lt $folders.Count; $i++) { if (-not $checked[$i]) { $excluded += $folders[$i].FullName } }
    return $excluded
}

function Get-QuarantineRoot([string]$SourceRoot) {
    $root = ConvertTo-FolderPath $SourceRoot
    $parent = [IO.Path]::GetDirectoryName($root)
    if (-not $parent) { return Join-Path $root "_CORRUPTED" }  # drive root: _CORRUPTED inside it
    return Join-Path $parent ([IO.Path]::GetFileName($root) + "_CORRUPTED")
}

function Test-PathInside([string]$Path, [string]$Folder) {
    $prefix = [IO.Path]::GetFullPath($Folder).TrimEnd("\", "/") + [IO.Path]::DirectorySeparatorChar
    return [IO.Path]::GetFullPath($Path).StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)
}

# Byte-verified private stage, then a no-overwrite rename. Never replaces an existing file.
function Copy-FileVerifiedNoOverwrite([string]$From, [string]$To) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($To))
    if ([IO.File]::Exists($To) -or [IO.Directory]::Exists($To)) { throw "Destination already exists: $To" }
    $stage = "$To.stage-" + [guid]::NewGuid().ToString("N")
    try {
        [IO.File]::Copy($From, $stage, $false)
        if (-not [CorruptImageVerifierEngine]::FilesEqual($From, $stage)) { throw "Byte-for-byte copy verification failed" }
        [IO.File]::Move($stage, $To, $false)
    }
    finally {
        if ([IO.File]::Exists($stage)) { [IO.File]::Delete($stage) }
    }
}

# ---- Undo manifest (same format as the earlier Python versions) ----
function Read-UndoManifest {
    if (-not (Test-Path -LiteralPath $UndoManifestPath -PathType Leaf)) { return $null }
    $data = Get-Content -LiteralPath $UndoManifestPath -Raw | ConvertFrom-Json
    if (-not $data.moves) { return $null }
    $data.moves = [Collections.Generic.List[object]]@($data.moves)
    return $data
}

function Save-UndoManifest($Data) {
    if ($Data.moves.Count -eq 0) {
        if (Test-Path -LiteralPath $UndoManifestPath) { Remove-Item -LiteralPath $UndoManifestPath -Force }
        return
    }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($UndoManifestPath))
    $temp = "$UndoManifestPath.tmp"
    $Data | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $temp -Encoding utf8
    [IO.File]::Move($temp, $UndoManifestPath, $true)
}

function Add-UndoMove([string]$RunId, [string[]]$Sources, [string]$Original, [string]$MovedTo) {
    $data = Read-UndoManifest
    if (-not $data -or $data.run_id -ne $RunId) {
        if ($data) {
            $history = Join-Path (Split-Path $UndoManifestPath) "history"
            [void][IO.Directory]::CreateDirectory($history)
            $safeId = ([string]$data.run_id) -replace '[^\w.-]', '_'
            Copy-Item -LiteralPath $UndoManifestPath -Destination (Join-Path $history "$safeId.json") -Force
        }
        $data = [pscustomobject]@{
            version    = 2
            run_id     = $RunId
            created_at = (Get-Date).ToString("o")
            sources    = @($Sources)
            moves      = [Collections.Generic.List[object]]::new()
        }
    }
    $data.moves.Add([pscustomobject]@{ original = $Original; moved_to = $MovedTo })
    Save-UndoManifest $data
}

function Remove-UndoMove([string]$Original, [string]$MovedTo) {
    $data = Read-UndoManifest
    if (-not $data) { return }
    $data.moves = [Collections.Generic.List[object]]@($data.moves | Where-Object { -not ($_.original -eq $Original -and $_.moved_to -eq $MovedTo) })
    Save-UndoManifest $data
}

function Move-FindingToQuarantine($Finding, [string]$RunId, [string[]]$Sources) {
    $file = [IO.FileInfo]::new($Finding.Path)
    if (-not $file.Exists) { throw "File no longer exists" }
    if ($file.LinkTarget) { throw "Symbolic link - left in place" }
    if ($file.Length -ne $Finding.Size -or $file.LastWriteTimeUtc.Ticks -ne $Finding.WriteTicks) {
        throw "Changed since the scan - left in place; scan again"
    }
    $recheck = [CorruptImageVerifierEngine]::Classify($file.FullName, $Magick, $FFmpeg)
    if ($recheck.Status -ne "corrupt") {
        throw "Re-check is $($StatusLabels[$recheck.Status]): $($recheck.Reason)"
    }
    $relative = [IO.Path]::GetRelativePath($Finding.Source, $file.FullName)
    if ([IO.Path]::IsPathRooted($relative) -or $relative.StartsWith("..")) { throw "File is outside its scanned folder" }
    $destination = Join-Path (Get-QuarantineRoot $Finding.Source) $relative

    Copy-FileVerifiedNoOverwrite $file.FullName $destination
    try {
        $file.Refresh()
        if ($file.Length -ne $Finding.Size -or $file.LastWriteTimeUtc.Ticks -ne $Finding.WriteTicks) {
            throw "Changed during the copy - left in place"
        }
        Add-UndoMove $RunId $Sources $file.FullName $destination  # recorded BEFORE the original is removed
        [IO.File]::Delete($file.FullName)
    }
    catch {
        if ([IO.File]::Exists($file.FullName)) {
            [IO.File]::Delete($destination)
            Remove-UndoMove $file.FullName $destination
        }
        throw
    }
    return $destination
}

# Same folder, same name, real extension (keeps upper/lower case). Never overwrites: "name (1).MOV".
function Rename-FindingToRealExtension($Finding, [string]$RunId, [string[]]$Sources) {
    $file = [IO.FileInfo]::new($Finding.Path)
    if (-not $file.Exists) { throw "File no longer exists" }
    if ($file.Length -ne $Finding.Size -or $file.LastWriteTimeUtc.Ticks -ne $Finding.WriteTicks) {
        throw "Changed since the scan - left as is; scan again"
    }
    $extension = $Finding.RealExtension
    if ($file.Extension -ceq $file.Extension.ToUpperInvariant()) { $extension = $extension.ToUpperInvariant() }
    $baseName = Join-Path $file.DirectoryName ([IO.Path]::GetFileNameWithoutExtension($file.Name))
    $target = "$baseName$extension"
    for ($n = 1; [IO.File]::Exists($target) -or [IO.Directory]::Exists($target); $n++) { $target = "$baseName ($n)$extension" }
    Add-UndoMove $RunId $Sources $file.FullName $target
    try { [IO.File]::Move($file.FullName, $target, $false) }
    catch {
        Remove-UndoMove $file.FullName $target
        throw
    }
    return $target
}

function Remove-EmptyQuarantineFolders([string]$MovedTo, [string[]]$Sources, [string]$Original) {
    $source = $Sources | Where-Object { Test-PathInside $Original $_ } | Select-Object -First 1
    if (-not $source) { return }
    $quarantine = [IO.Path]::GetFullPath((Get-QuarantineRoot $source)).TrimEnd("\", "/")
    $folder = [IO.Path]::GetDirectoryName($MovedTo)
    while ($folder -and ((Test-PathInside $folder $quarantine) -or $folder -eq $quarantine)) {
        if (-not [IO.Directory]::Exists($folder) -or [IO.Directory]::EnumerateFileSystemEntries($folder).GetEnumerator().MoveNext()) { break }
        [IO.Directory]::Delete($folder)
        if ($folder -eq $quarantine) { break }
        $folder = [IO.Path]::GetDirectoryName($folder)
    }
}

function Invoke-UndoLastMove($Manifest) {
    Write-Section "Undo last move"
    $moves = @($Manifest.moves)
    $remaining = [Collections.Generic.List[object]]::new()
    $restored = 0
    for ($i = $moves.Count - 1; $i -ge 0; $i--) {
        $move = $moves[$i]
        try {
            if (-not [IO.File]::Exists($move.moved_to)) { throw "Moved file is no longer at $($move.moved_to)" }
            if ([IO.File]::Exists($move.original) -or [IO.Directory]::Exists($move.original)) {
                throw "Something already exists at the original path; nothing was overwritten"
            }
            Copy-FileVerifiedNoOverwrite $move.moved_to $move.original
            [IO.File]::Delete($move.moved_to)
            Remove-EmptyQuarantineFolders $move.moved_to @($Manifest.sources) $move.original
            $restored++
            Write-Host "[RESTORED] " -ForegroundColor Green -NoNewline
            Write-Host (Format-PathLink $move.original)
            Write-RunLog "[RESTORED] $($move.original)"
        }
        catch {
            $remaining.Insert(0, $move)
            Write-Host "[NOT RESTORED] " -ForegroundColor Red -NoNewline
            Write-Host (Format-PathLink $move.original)
            Write-Host "    $($_.Exception.Message)" -ForegroundColor DarkGray
            Write-RunLog "[NOT RESTORED] $($move.original) | $($_.Exception.Message)"
        }
    }
    $Manifest.moves = $remaining
    Save-UndoManifest $Manifest
    Write-Host ""
    Write-Host "Restored $restored of $($moves.Count)." -ForegroundColor $(if ($remaining.Count) { "Yellow" } else { "Green" })
    if ($remaining.Count) { Write-Host "$($remaining.Count) file(s) stay in the undo list; fix the reason above and run Undo again." -ForegroundColor Yellow }
}

# Permanent delete: same safety checks as the move (unchanged since the scan, fresh re-check still corrupt).
function Remove-FindingPermanently($Finding) {
    $file = [IO.FileInfo]::new($Finding.Path)
    if (-not $file.Exists) { throw "File no longer exists" }
    if ($file.LinkTarget) { throw "Symbolic link - left in place" }
    if ($file.Length -ne $Finding.Size -or $file.LastWriteTimeUtc.Ticks -ne $Finding.WriteTicks) {
        throw "Changed since the scan - left in place; scan again"
    }
    $recheck = [CorruptImageVerifierEngine]::Classify($file.FullName, $Magick, $FFmpeg)
    if ($recheck.Status -ne "corrupt") {
        throw "Re-check is $($StatusLabels[$recheck.Status]): $($recheck.Reason)"
    }
    [IO.File]::Delete($file.FullName)
}

function Start-RunLog([string]$Kind) {
    [void][IO.Directory]::CreateDirectory($LogsFolder)
    $name = "{0}-{1:yyyy-MM-dd-HH-mm-ss}-{2}.log" -f $Kind, (Get-Date), [guid]::NewGuid().ToString("N").Substring(0, 6)
    $script:RunLogPath = Join-Path $LogsFolder $name
    $script:RunLog = [IO.StreamWriter]::new($script:RunLogPath, $false, [Text.UTF8Encoding]::new($false))
    $script:RunLog.AutoFlush = $true
    Write-RunLog "Corrupt Image Verifier $CorruptImageVerifierVersion - $Kind"
}

# ---------------- main ----------------
$documentsFolder = [Environment]::GetFolderPath("MyDocuments")
if (-not $documentsFolder) { $documentsFolder = $HOME }  # non-Windows test hosts
$AppDataFolder = Join-Path $documentsFolder "Karpuzikov Tools\Corrupt Image Verifier"
$UndoManifestPath = Join-Path $AppDataFolder "undo\last_run.json"
$SettingsPath = Join-Path $AppDataFolder "settings.json"
$LogsFolder = Join-Path $AppDataFolder "logs"
$script:RunLog = $null
$script:RunLogPath = $null
$exitCode = 0

try {
    Write-Host "Corrupt Image Verifier v$CorruptImageVerifierVersion" -ForegroundColor Cyan

    $Magick = Install-MissingTool "magick" "ImageMagick.ImageMagick" @(
        "$env:ProgramFiles\ImageMagick-*\magick.exe",
        "${env:ProgramFiles(x86)}\ImageMagick-*\magick.exe"
    )
    $FFmpeg = Install-MissingTool "ffmpeg" "Gyan.FFmpeg" @(
        "$env:LOCALAPPDATA\Microsoft\WinGet\Links\ffmpeg.exe",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Gyan.FFmpeg*\*\bin\ffmpeg.exe",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Gyan.FFmpeg*\ffmpeg.exe",
        "$env:ProgramFiles\WinGet\Links\ffmpeg.exe",
        "$env:ProgramFiles\WinGet\Packages\Gyan.FFmpeg*\*\bin\ffmpeg.exe"
    )

    $droppedFiles = @($CorruptImageVerifierDroppedPaths | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) })
    $droppedFolders = @($CorruptImageVerifierDroppedPaths | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) })

    # ---- Check single dropped files: always show the result, never move ----
    if ($droppedFiles.Count -and -not $droppedFolders.Count) {
        Start-RunLog "check"
        Write-Section "Check file"
        foreach ($path in $droppedFiles) {
            $full = [IO.Path]::GetFullPath($path)
            $result = [CorruptImageVerifierEngine]::Classify($full, $Magick, $FFmpeg)
            Write-Finding $result.Status $full $(if ($result.Reason) { $result.Reason } else { "Full decode passed" })
        }
        Write-Host ""
        Write-Host "Single-file checks never move files. Drop the folder on the .bat to scan and quarantine." -ForegroundColor DarkGray
        return
    }

    # ---- Undo offer ----
    $manifest = Read-UndoManifest
    if ($manifest -and -not $droppedFolders.Count) {
        $answer = (Read-Host "Last run moved or renamed $($manifest.moves.Count) file(s). Undo it [U] / New scan [Enter]").Trim().ToUpperInvariant()
        if ($answer -eq "U") {
            Start-RunLog "undo"
            Invoke-UndoLastMove $manifest
            return
        }
    }

    # ---- Folders ----
    $settings = $null
    if (Test-Path -LiteralPath $SettingsPath -PathType Leaf) {
        try { $settings = Get-Content -LiteralPath $SettingsPath -Raw | ConvertFrom-Json } catch { $settings = $null }
    }
    $sources = [Collections.Generic.List[string]]::new()
    $excludedBySource = @{}
    $candidates = @($droppedFolders)
    $script:RecentFolder = if ($settings -and $settings.Source) { [string]$settings.Source } else { $null }
    $pickMore = -not $droppedFolders.Count
    $index = 0
    $viaDialog = $false
    do {
        $viaDialog = $false
        if ($index -lt $candidates.Count) { $picked = ConvertTo-FolderPath $candidates[$index]; $index++ }
        elseif ($pickMore) { $picked = Select-Folder "Folder to scan"; $viaDialog = $true }
        else { break }
        if (-not $picked) { break }
        $overlap = $sources | Where-Object { (Test-PathInside $picked $_) -or (Test-PathInside $_ $picked) -or $_ -eq $picked } | Select-Object -First 1
        if (-not (Test-Path -LiteralPath $picked -PathType Container)) { Write-Host "Folder does not exist: $picked" -ForegroundColor Red }
        elseif ($picked.EndsWith("_CORRUPTED", [StringComparison]::OrdinalIgnoreCase)) { Write-Host "Quarantine folders (*_CORRUPTED) cannot be scanned: $picked" -ForegroundColor Red }
        elseif ($overlap) { Write-Host "Not added: overlaps $overlap" -ForegroundColor Red }
        else {
            $sources.Add($picked)
            if ($viaDialog) { $excludedBySource[$picked] = @(Select-ExcludedSubfolders $picked) }
            Write-Host ("Folder {0}: {1}" -f $sources.Count, $picked)
        }
        if ($index -ge $candidates.Count -and $pickMore) {
            $more = (Read-Host "Add another folder [A] / Start scan [Enter]").Trim().ToUpperInvariant()
            if ($more -ne "A") { break }
            $script:RecentFolder = $null
        }
    } while ($true)
    if ($sources.Count -eq 0) { throw "No folder selected." }
    try {
        [void][IO.Directory]::CreateDirectory($AppDataFolder)
        [pscustomobject]@{ Source = $sources[0] } | ConvertTo-Json -Compress | Set-Content -LiteralPath $SettingsPath -Encoding utf8
    }
    catch {
        Write-Host "[NOTE] Could not remember the folder: $($_.Exception.Message)" -ForegroundColor DarkGray
    }

    # ---- Scan (read-only) ----
    Start-RunLog "scan"
    Write-Section "Scan (read-only)"
    $items = [Collections.Generic.List[object]]::new()
    foreach ($source in $sources) {
        $found = [CorruptImageVerifierEngine]::CollectImages($source, [string[]]$ImageExtensions, [string[]]@($excludedBySource[$source] | Where-Object { $_ }))
        foreach ($folder in $found.UnreadableFolders) { Write-Finding "error" $folder "Folder could not be read - its images were not checked" }
        foreach ($path in $found.Files) { $items.Add([pscustomobject]@{ Source = $source; Path = $path }) }
        if (@($excludedBySource[$source] | Where-Object { $_ }).Count) { Write-Host ("Skipped folders: {0}" -f @($excludedBySource[$source] | Where-Object { $_ }).Count) -ForegroundColor DarkGray }
        Write-RunLog "Folder $source : $($found.Files.Count) images | skipped: $(@($excludedBySource[$source] | Where-Object { $_ }) -join '; ')"
    }
    $logicalCpu = [Math]::Max(1, [Environment]::ProcessorCount)
    $storageTypes = @($sources | ForEach-Object { Get-StorageType $_ } | Select-Object -Unique)
    $hddOrUnknown = @($storageTypes | Where-Object { $_ -in @("HDD", "Unknown", "Unspecified") }).Count -gt 0
    $workers = if ($hddOrUnknown) { [Math]::Min(8, [Math]::Max(4, $logicalCpu)) } else { [Math]::Max(4, $logicalCpu) }
    Write-Host ("Images found: {0:N0}   Storage: {1}   Workers: {2}" -f $items.Count, ($storageTypes -join ", "), $workers)
    Write-RunLog "Images: $($items.Count) | Storage: $($storageTypes -join ', ') | Workers: $workers"

    $counts = @{ good = 0; corrupt = 0; warning = 0; unsupported = 0; error = 0 }
    $findings = [Collections.Generic.List[object]]::new()
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $lastProgress = -1000
    $done = 0
    $magickForWorkers = $Magick
    $ffmpegForWorkers = $FFmpeg
    $items | ForEach-Object -ThrottleLimit $workers -Parallel {
        $result = [CorruptImageVerifierEngine]::Classify($_.Path, $using:magickForWorkers, $using:ffmpegForWorkers)
        [pscustomobject]@{ Source = $_.Source; Path = $_.Path; Status = $result.Status; Reason = $result.Reason; RealExtension = $result.RealExtension }
    } | ForEach-Object {
        $done++
        $counts[$_.Status]++
        if ($_.Status -ne "good") {
            $file = [IO.FileInfo]::new($_.Path)
            $findings.Add([pscustomobject]@{
                Source = $_.Source; Path = $_.Path; Status = $_.Status; Reason = $_.Reason
                Size = $(if ($file.Exists) { $file.Length } else { -1 })
                WriteTicks = $(if ($file.Exists) { $file.LastWriteTimeUtc.Ticks } else { -1 })
                RealExtension = $_.RealExtension
            })
            Write-Finding $_.Status $_.Path $_.Reason
        }
        if ($clock.ElapsedMilliseconds - $lastProgress -ge 250) {
            $lastProgress = $clock.ElapsedMilliseconds
            $rate = $done / [Math]::Max(0.001, $clock.Elapsed.TotalSeconds)
            Write-Progress -Activity "Scanning (read-only)" -Status ("{0:N0} / {1:N0}  |  {2:N1} files/s  |  {3} corrupt, {4} warnings" -f $done, $items.Count, $rate, $counts.corrupt, $counts.warning) -PercentComplete ([int](100 * $done / [Math]::Max(1, $items.Count)))
        }
    }
    Write-Progress -Activity "Scanning (read-only)" -Completed
    $clock.Stop()

    Write-Section "Result"
    foreach ($status in @("good", "corrupt", "warning", "unsupported", "error")) {
        Write-Host ("{0,-12} {1,8:N0}" -f $StatusLabels[$status], $counts[$status]) -ForegroundColor $(if ($counts[$status]) { $StatusColors[$status] } else { "DarkGray" })
    }
    $summary = "{0:N0} images in {1:hh\:mm\:ss} ({2:N1} files/s)" -f $done, $clock.Elapsed, ($done / [Math]::Max(0.001, $clock.Elapsed.TotalSeconds))
    Write-Host $summary
    Write-RunLog ("Result: " + (($counts.GetEnumerator() | ForEach-Object { "$($StatusLabels[$_.Key]) $($_.Value)" }) -join ", ") + " | $summary")

    # One undo record per run: renames and moves are undone together.
    $runId = (Get-Date).ToString("yyyy-MM-ddTHH-mm-ss.fffffffzzz").Replace(":", "")

    # ---- Fix extensions: rename files whose bytes are another format ----
    $toRename = @($findings | Where-Object { $_.RealExtension })
    if ($toRename.Count) {
        Write-Section "Fix extensions"
        $toRename | Group-Object { "{0} -> {1}" -f [IO.Path]::GetExtension($_.Path).ToLowerInvariant(), $_.RealExtension } |
            Sort-Object Count -Descending | ForEach-Object { Write-Host ("  {0,5} x {1}" -f $_.Count, $_.Name) }
        $answer = (Read-Host "Rename $($toRename.Count) file(s) to their real type [F] / Leave them [Enter]").Trim().ToUpperInvariant()
        if ($answer -eq "F") {
            $renamed = 0
            foreach ($finding in $toRename) {
                try {
                    $newPath = Rename-FindingToRealExtension $finding $runId ([string[]]$sources)
                    $renamed++
                    $finding.Status = "renamed"
                    Write-Host "[RENAMED] " -ForegroundColor Green -NoNewline
                    Write-Host (Format-PathLink $newPath)
                    Write-RunLog "[RENAMED] $($finding.Path) -> $newPath"
                }
                catch {
                    Write-Host "[NOT RENAMED] " -ForegroundColor Yellow -NoNewline
                    Write-Host (Format-PathLink $finding.Path)
                    Write-Host "    $($_.Exception.Message)" -ForegroundColor DarkGray
                    Write-RunLog "[NOT RENAMED] $($finding.Path) | $($_.Exception.Message)"
                }
            }
            Write-Host ""
            Write-Host "Renamed $renamed of $($toRename.Count). To undo: run the .bat again and press U." -ForegroundColor $(if ($renamed -eq $toRename.Count) { "Green" } else { "Yellow" })
        }
    }

    # ---- Move confirmed corrupt files (explicit, re-checked, undoable) ----
    $toMove = @($findings | Where-Object { $_.Status -eq "corrupt" })
    if ($toMove.Count) {
        Write-Section "Move"
        foreach ($source in $sources) {
            if (@($toMove | Where-Object Source -eq $source).Count) { Write-Host "  -> $(Get-QuarantineRoot $source)" -ForegroundColor DarkGray }
        }
        $answer = (Read-Host "Move $($toMove.Count) corrupt file(s) to the _CORRUPTED folder(s) above [M] / Delete permanently [type delete] / Leave them [Enter]").Trim().ToUpperInvariant()
        if ($answer -eq "M") {
            $moved = 0
            foreach ($finding in $toMove) {
                try {
                    $destination = Move-FindingToQuarantine $finding $runId ([string[]]$sources)
                    $moved++
                    Write-Host "[MOVED] " -ForegroundColor Green -NoNewline
                    Write-Host (Format-PathLink $destination)
                    Write-RunLog "[MOVED] $($finding.Path) -> $destination"
                }
                catch {
                    Write-Host "[LEFT IN PLACE] " -ForegroundColor Yellow -NoNewline
                    Write-Host (Format-PathLink $finding.Path)
                    Write-Host "    $($_.Exception.Message)" -ForegroundColor DarkGray
                    Write-RunLog "[LEFT IN PLACE] $($finding.Path) | $($_.Exception.Message)"
                }
            }
            Write-Host ""
            Write-Host "Moved $moved of $($toMove.Count). To undo: run the .bat again and press U." -ForegroundColor $(if ($moved -eq $toMove.Count) { "Green" } else { "Yellow" })
        }

        # ---- Permanent delete (typed word, re-checked, NOT undoable) ----
        $toDelete = @($toMove | Where-Object { [IO.File]::Exists($_.Path) })
        if ($toDelete.Count) {
            Write-Host ""
            if ($answer -ne "DELETE") { $answer = (Read-Host "Type delete to permanently delete $($toDelete.Count) corrupt file(s) (no undo) / Leave them [Enter]").Trim().ToUpperInvariant() }
            if ($answer -eq "DELETE") {
                $deleted = 0
                foreach ($finding in $toDelete) {
                    try {
                        Remove-FindingPermanently $finding
                        $deleted++
                        Write-Host "[DELETED] " -ForegroundColor Green -NoNewline
                        Write-Host $finding.Path
                        Write-RunLog "[DELETED] $($finding.Path)"
                    }
                    catch {
                        Write-Host "[LEFT IN PLACE] " -ForegroundColor Yellow -NoNewline
                        Write-Host (Format-PathLink $finding.Path)
                        Write-Host "    $($_.Exception.Message)" -ForegroundColor DarkGray
                        Write-RunLog "[LEFT IN PLACE] $($finding.Path) | $($_.Exception.Message)"
                    }
                }
                Write-Host ""
                Write-Host "Deleted $deleted of $($toDelete.Count)." -ForegroundColor $(if ($deleted -eq $toDelete.Count) { "Green" } else { "Yellow" })
            }
        }
    }
    elseif ($counts.warning -or $counts.unsupported -or $counts.error) {
        Write-Host ""
        Write-Host "Nothing is confirmed corrupt; warnings, unsupported and error files stay in place." -ForegroundColor DarkGray
    }
}
catch {
    $exitCode = 1
    Write-Host ""
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-RunLog "ERROR: $($_.Exception.Message)`n$($_.ScriptStackTrace)"
}
finally {
    if ($script:RunLog) {
        $script:RunLog.Dispose()
        Write-Host ""
        Write-Host "Log: " -ForegroundColor DarkGray -NoNewline
        Write-Host (Format-PathLink $script:RunLogPath) -ForegroundColor DarkGray
    }
    Write-Host ""
    Write-Host "Press Enter to close Corrupt Image Verifier..." -ForegroundColor Cyan
    [void](Read-Host)
}
exit $exitCode
