# Archive Media Compressor

Download and double-click `ArchiveMedia v6.00.53.bat`.

## Single-file design

`ArchiveMedia v6.00.53.bat` is self-contained. It embeds the compressor PowerShell payload and extracts it only to a temporary folder while running. Temporary payload files are removed when the run finishes.

On startup it:

- checks whether WinGet is installed and bootstraps it if needed;
- installs or updates PowerShell 7;
- installs or updates FFmpeg/FFprobe;
- installs or updates ImageMagick;
- extracts the embedded compressor payload to `%TEMP%`;
- runs the compressor and cleans up the temporary payload.

The WinGet install/update check runs at most once every 7 days (stamp: `%LOCALAPPDATA%\Karpuzikov Tools\ArchiveMedia\last-dependency-check.txt`). It runs immediately if PowerShell 7, FFmpeg/FFprobe or ImageMagick is missing; delete the stamp to force it.

## What it does

- Uses a compact Copy (Enter) / Replace (R) choice, defaulting safely to Copy.
- Opens source and destination folder pickers at previously selected locations when available; Copy asks for both folders, Replace only for the source.
- After picking a source folder that has subfolders, they are listed in the terminal, all checked by default: **Up/Down** move, **Enter** (or Space) checks/unchecks, **Enter** on the last row **Continue ->** starts, **A** all, **N** none, **Esc** cancels. Files lying directly in the picked folder are always processed; unchecked subfolders are left out. In Copy mode the output goes to `<destination>\<picked folder name>`.
- Accepts several source folders: after each source, press **A** to add another or **Enter** to start. Sources run one after another; in Copy mode each goes into its own subfolder of the destination.
- Remembers folder locations under `Documents\Karpuzikov Tools\ArchiveMedia\settings.json` without requiring a settings window.
- Resume restores the last session's mode, folders, exclusions, and worker setting. Successful files are checkpointed under LocalAppData and skipped if file size and modification time still match. Resume is available for sessions started with this release.
- Recursively preserves the source folder structure.
- Detects NVIDIA, Intel, and AMD hardware encoding support.
- Analysis workers default to Auto. Enter a manual count from 1 to 1024 at startup or when resuming. Enter keeps the displayed value, and 0 restores Auto. This setting is independent of processing workers. Auto processing starts at four workers and tries up to eight by comparing encoding throughput. Choose Fixed 4 to disable trials.
- Discovers files one directory at a time. When a hardware encoder passes the startup test, CPU analysis and processing overlap through a bounded queue. Each analysis invocation handles up to 16 files and streams results as they finish. Replace-mode skips are recorded without starting conversion workers. With software encoding, it analyzes up to 10,000 files and finishes processing that group before analyzing the next. The alpha-channel scan uses the same checks as v6.0.39.
- Standardizes videos to MP4 and most photos to JPG.
- Keeps animated GIFs byte-for-byte and converts single-frame GIFs to PNG, preserving dimensions and transparency. Keeps the original GIF if it cannot be inspected or its PNG name is already occupied.
- Uses bitrate/resolution rules to avoid unnecessary video re-encoding.
- Reduces video above 1080p to a 1920x1080-equivalent size.
- Copies already-suitable MP4/JPEG files unchanged when possible. JPEGs saved above quality 95 are re-encoded at quality 95 (4:2:0).
- Limits converted photos to a 4096x2160-equivalent size.
- Scans only supported picture and video extensions. Copies camera RAW unchanged in Copy mode and leaves it in place in Replace mode. Other files are excluded before analysis.
- Requires supported still images such as JPEG and PNG to be at least 100 KiB (102,400 bytes) and at least 500 pixels on each side. GIFs, RAW files, and videos are exempt.
- Reports file count and total size before/after.
- Prints `[SKIP] <source path>` without an unchanged size comparison or `0 B saved`; meaningful size deltas remain visible for actions that actually produce output.
- Photos typically become JPG, or PNG when they have transparency (including transparent WebP, AVIF, HEIC, and TIFF). Format conversions are always kept even if the new file is bigger; the "not smaller" guard only applies to JPEG re-encodes and video.
- Never creates `x [png].jpg`-style copies: when two sources map to the same output name (e.g. `x.jpg` + `x.png`), the first keeps the name; interactive **Replace** sessions keep colliding originals (`[SAME NAME KEPT]`). **Copy** skips the other source.
- Writes failed-file details to `ArchiveMedia_errors.txt`. Brief sharing locks on the resume journal are retried. Multipage TIFFs are preserved byte-for-byte.
- When files fail because they are locked or access is denied, offers `Retry them [R] / Continue [Enter]` and reprocesses only those files. Short locks on the final move are retried automatically (5 attempts, 2 s apart); read-only destinations are overwritten as before.
- Rejects any photo/video conversion or remux whose output is equal to or larger than its source. In **Copy** mode, writes an unchanged copy with the original extension and relative path, without overwriting an existing fallback file. In **Replace** mode, discards the candidate and leaves the original untouched.

## Download

[Download ArchiveMedia v6.00.53.bat](https://raw.githubusercontent.com/karpuzikov/userscripts/main/archive-media-compressor/ArchiveMedia%20v6.00.53.bat)

## Important

JPEG conversion/resizing is not mathematically lossless. Existing JPEG files already within the configured size limit are copied unchanged unless saved above quality 95.

**v6.0.53 - Under construction ⚠️:** reduces analysis scheduling overhead and preserves continuous processing. Oversized MP4s left by older runs remain in place. Manually inspect prior outputs before cleanup.

**Safety:** v6.0.13 could delete differently named source files in Replace mode after accepting a larger remux. If that occurred, recover originals from an independent backup where available.

Verify the output before deleting the original archive.

## License

MIT
