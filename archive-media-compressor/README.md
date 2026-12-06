# Archive Media Compressor

Download and double-click `ArchiveMedia v6.00.57.bat`.

## Single-file design

`ArchiveMedia v6.00.57.bat` is self-contained. It embeds the compressor PowerShell payload and extracts it only to a temporary folder while running. Temporary payload files are removed when the run finishes.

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
- Recursively preserves the source folder structure.
- Detects NVIDIA, Intel, and AMD hardware encoding support.
- Automatically chooses analysis and encode concurrency for the current PC and source storage.
- Leaves images unchanged in folders that hold `.exe`/`.dll` files and in saved web page `*_files` folders, including their subfolders (not applied to the picked folder itself).
- Standardizes videos to MP4 and photos to JPG. GIFs are never turned into video: still ones are photos (JPG, or PNG with transparency), animated ones are left unchanged, as are .apng files.
- Uses bitrate/resolution rules to avoid unnecessary video re-encoding. A video within 1080p that was already encoded by NVENC/QSV/AMF/libx265 through FFmpeg (stream encoder tag) is never encoded again.
- Reduces video above 1080p to a 1920x1080-equivalent size.
- Copies already-suitable MP4/JPEG files unchanged when possible. JPEGs saved above quality 95 are re-encoded at quality 95 (4:2:0).
- Limits converted photos to a 4096x2160-equivalent size.
- Copies camera RAW and unrecognized files unchanged.
- Reports file count and total size before/after.
- Prints `[SKIP] <source path>` without an unchanged size comparison or `0 B saved`; meaningful size deltas remain visible for actions that actually produce output.
- Photo goal: every photo ends up as JPG, or as PNG only when it has real transparency (transparent WebP/AVIF/HEIC/TIFF/GIF are converted to PNG). Format conversions are always kept even if the new file is bigger; the "not smaller" guard only applies to JPEG re-encodes and video.
- Never creates `x [png].jpg`-style copies: when two sources map to the same output name (e.g. `x.jpg` + `x.png`), the first keeps the name; in **Replace** mode the other source is deleted (`[OVERWRITTEN]`), in **Copy** mode it is skipped.
- Writes failed-file details to `ArchiveMedia_errors.txt`.
- When files fail because they are locked or access is denied, offers `Retry them [R] / Continue [Enter]` and reprocesses only those files. Short locks on the final move are retried automatically (5 attempts, 2 s apart); read-only destinations are overwritten as before.
- Rejects any photo/video conversion or remux whose output is equal to or larger than its source. In **Copy** mode, writes an unchanged copy with the original extension and relative path, without overwriting an existing fallback file. In **Replace** mode, discards the candidate and leaves the original untouched.

## Download

[Download ArchiveMedia v6.00.57.bat](https://raw.githubusercontent.com/karpuzikov/userscripts/main/archive-media-compressor/ArchiveMedia%20v6.00.57.bat)

## Important

JPEG conversion/resizing is not mathematically lossless. Existing JPEG files already within the configured size limit are copied unchanged unless saved above quality 95.

**v6.0.51 - Under construction ⚠️:** the no-growth guard is implemented but has not yet passed real Windows runtime testing. The new version does not remove oversized MP4s left by older runs. Manually inspect prior outputs before cleanup.

**Safety:** v6.0.13 could delete differently named source files in Replace mode after accepting a larger remux. If that occurred, recover originals from an independent backup where available.

Verify the output before deleting the original archive.

## License

MIT
