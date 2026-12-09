# Archive Media Compressor - Continuity

## Purpose and current baseline
- Product: Archive Media Compressor, under `karpuzikov/userscripts/archive-media-compressor/`.
- Current working build: `ArchiveMedia v6.00.56.bat` (semantic version 6.0.56), **Under construction ⚠️**, published on default `main`. Previous build: `version-history/ArchiveMedia v6.00.55.bat`.
- Default branch: `main`. No alternate active branch is established.
- A single versioned Windows .bat embeds a Base64 ZIP containing `ArchiveMedia.ps1`; the BAT bootstraps WinGet, PowerShell 7, FFmpeg/FFprobe, and ImageMagick; extracts payload into a temporary folder; then runs PowerShell. The BAT contains temporary source-repair/worker-tuning transformations in 6.0.13.
- Project README: `archive-media-compressor/README.md`; repository-wide download/version table: root `README.md`.

## Change: v6.0.24 identical duplicates instead of "[jpeg]" copies (2026-11-28)
- User report (Replace run on `T:\!Ира ноут\фотки все сайты\...`): `1623781882015.jpg` + `1623781882015.JPEG` both mapped to `1623781882015.jpg`; the collision rename produced `1623781882015 [jpeg].jpg`, leaving two copies of the same picture.
- Fix (edited inside the embedded ZIP's ArchiveMedia.ps1, not as a runtime patch): before the collision rename, `Test-ArchiveMediaFilesIdentical` (size, then SHA-256) compares the file with the source that already owns the output name. Identical -> no second task. Replace mode deletes the duplicate source (`[DUPLICATE REMOVED] path / identical to path`); Copy mode just skips it (`[DUPLICATE SKIPPED]`). Different bytes still get the `[ext]` rename as before.
- Existing `* [jpeg].jpg` files from earlier runs are not cleaned automatically.
- Static checks PASS: PowerShell 7.4 parse of the new payload (0 errors), helper unit test (identical True, different False), ZIP/Base64 round-trip, runtime-patch needles untouched. Windows run NOT RUN.

## Operational behavior and invariants
- Recursive source scanning, relative folder preservation, image/video processing, photo size cap (4096x2160 equivalent), video size cap (1080p equivalent), FFprobe analysis, conditional stream remux/re-encoding, source metadata/timestamps, RAW/unknown-file copying and failed-file reporting.
- Source folder, output folder and mode are selected at runtime. Copy mode must preserve originals. Replace mode may replace files only after a valid output is available. Original non-compliant media in either mode must never be destroyed merely because a conversion is unnecessary or produced a larger result.
- Target file names must retain their actual extension: never place unchanged AVI/MOV bytes under an .mp4 filename.
- No compression result that is equal to or larger than the source is worth committing: discard temporary candidate. In Replace mode leave original untouched and report a skip; in Copy mode copy original byte-for-byte with original relative path and extension, without overwriting an unrelated pre-existing destination.
- Maintain collision protection, no inadvertent output recursion, bounded storage-aware concurrency, safe cleanup and meaningful summary counts. Avoid reprocessing existing output archives.
- Versioned downloadable filename follows `ArchiveMedia v<MAJOR>.<MINOR:02>.<PATCH:02>.bat`; semantic version in README/status has no zero padding. Any change increments patch. Status stays **Under construction ⚠️** until real Windows testing and user confirmation.
- Existing compressed output may be larger and may have replaced the source when users selected Replace in v6.0.13. A new build cannot automatically restore overwritten originals. Advise backup recovery where necessary.

## UI simplification preflight - 2026-10-14
- GitHub `SOFTWARE_RULES.md` and `UI_UX_RULES.md` now require radical simplicity, minimal clicks, smart defaults, remembered choices, short labels, direct actions, no repetitive instructional text, and preservation of safety/accessibility. The user's current personalization instructions impose the same constraints. The ChatGPT appearance setting is not used to override native Windows UI preferences.
- UI walkthrough for v6.0.15: mode selection requires a menu plus a numeric answer, then FolderBrowserDialog for source and (in Copy mode) another FolderBrowserDialog for destination; all pickers reopen without remembering the previous selection. Two explanatory mode paragraphs and repeated mode/path labels add clutter. Console is currently used for progress/output.
- Control contract: **Mode** is a single keyboard choice; default must be Copy on Enter, Replace must require explicit R, Cancel/invalid input must not cause replacement. **Source** is the existing Windows FolderBrowserDialog or keyboard fallback; preselect last used existing source, validate selected folder, cancellation aborts. **Destination** appears only in Copy, preselect last valid destination or source parent, validate distinct from source, cancellation aborts. **Status** remains compact and actionable; preserve stage/progress/errors and file-level results. Settings are stored only in `Documents\\Karpuzikov Tools\\ArchiveMedia\\settings.json` and must never be essential for startup. No new dialogs, settings windows or nested menus.
- Acceptance: compared with v6.0.15, Copy requires one fewer keyboard character and no menu-reading step; folder pickers start at familiar locations; Replace is never the default. Verify remembered paths, malformed JSON handling, unchanged file handling, and no accidental writes to source under Copy.
- Applicable UXDT principles: reduce redundant steps and text; preserve accessible/native folder picker and clear error recovery. **Open-location control before each console-printed path remains a known platform limitation** (ordinary console lines have no cross-host clickable controls). The existing console-based UI cannot claim full compliance with the repository's mandatory clickable-path rule without an intentional native GUI redesign.
- Target implementation v6.0.16 - Under construction; Windows native interaction/run tests must be recorded as NOT RUN until performed.

## Implementation checkpoint - ArchiveMedia v6.0.16
- Source: `archive-media-compressor/ArchiveMedia v6.00.16.bat`, single-file Windows BAT with original Base64 ZIP embedded media engine. Existing runtime source-repair/worker adjustment, no-growth guard, and concise SKIP logging retained.
- New prelaunch PowerShell patch surgically adds remembered-folder preselection to existing native FolderBrowserDialog and replaces the old verbose 1/2 mode menu/folder block. The new keyboard choice is `Mode: Copy [Enter] / Replace [R]`. Enter is nondestructive Copy; Replace requires `R`. The source and destination pickers preselect existing paths remembered from prior successful selections; when no destination is remembered, the source's parent is used to reduce navigation.
- Preferences: `[Environment]::GetFolderPath("MyDocuments")\\Karpuzikov Tools\\ArchiveMedia\\settings.json` (only source/destination values; never store Replace mode). Corrupt, absent, inaccessible preferences must not prevent launching. The application still explicitly asks for input folder, and for destination only in Copy mode.
- Console output: one compact Copy/Replace line and one output location line for Copy, no prior two explanatory menu paragraphs or redundant Mode/Source/Destination echo block. Other progress/error/size summaries retained.
- Static checks: GitHub source/payload marker/version check; program-launch and PS1 patch marker uniqueness; all wrapper command lengths below 8,191 characters; malformed quoting corrected before delivery; syntax validation is included in startup. No Windows PowerShell 7 runtime or real picker interaction executed in this environment: **NOT RUN**.
- Actual Windows tests required: Copy via Enter, Replace via R on expendable files, invalid mode retry, cancel in either folder picker, last-location remembered after restart, broken settings JSON ignored, absent previous folders ignored, same source/destination rejected, no source deletion in Copy, v6.0.14 size guard and v6.0.15 concise SKIP output. User to confirm successful tests before stable designation.
- Compliance limits: Console cannot provide a portable folder-opening control immediately preceding every printed filesystem path across cmd.exe/Windows Terminal. This strict global UI invariant and Windows visual/interaction acceptance are **NOT VERIFIED / release blockers** until a native UI approach is implemented and tested.

## Relevant standards and rules
- `SOFTWARE_RULES.md`, `UI_UX_RULES.md`, `UI_UX_ACCEPTANCE.md` at repository root; UXDT complete guideline tree. This product has an interactive Windows console UI, with prompt, progress and action status surfaces.
- Windows native runtime and interactive acceptance tests cannot be inferred from source inspection or static validation.

## Defect and correction (2026-10-14)
- Reported v6.0.13 `[REMUX]` AVI and MOV files increased in size; e.g. `CD1E.MOV` 93.71 MiB to 160.39 MiB, and multiple `Gogo` AVI files became roughly 8-14 MiB larger.
- Verified from embedded PowerShell: below-bitrate non-MP4 material is planned as `RemuxVideo`; remux tries stream copy, then AAC 128k fallback, then full transcode, but all retain `RemuxVideo` label. After writing the temp result, code unconditionally moves it to the output and in Replace mode deletes the original on a differently named path. There is no output-byte-size gate.
- Implemented v6.0.14 temporary-payload PowerShell patch with a pre-commit guard on `ConvertPhoto`, `RemuxVideo` and `EncodeVideo` results. If candidate length >= source length, immediately delete the candidate. In Replace mode return a successful `Skip` and preserve the original. In Copy mode copy source bytes into output using original relative path/extension with atomic `FileMode.CreateNew` so an existing file cannot be overwritten. Each outcome records accurate action/size in the success results and log. An output collision is treated as failure without destroying the source. This patch runs after v6.0.13's existing embedded-source integrity/worker corrections and runs a second PowerShell parser check before starting the main program.
- The v6.0.14 BAT retains the exact existing embedded ZIP/Base64 payload; new source behavior is inserted into its temporary extracted `ArchiveMedia.ps1` on launch. This is a safety hotfix pending a future cleanup/repackaging of the fragile runtime-patch architecture.

## Change: v6.0.15 concise SKIP log (2026-10-14)
- User confirmed skip-log output should be limited to `[SKIP] <source path>`. The previous redundant `[7.38 MiB] -> [7.38 MiB] 0 B saved` suffix is removed only for actual `Skip` actions. Other actions keep meaningful before/after sizes and saved-byte deltas.
- Retained the 6.0.14 embedded ZIP and existing size-growth safety gate unchanged. A new startup PowerShell patch injects an early `if ($Action -eq 'Skip')` branch into `Write-FileResultLine` immediately after the action label is calculated; it prints label and path and returns. The patch validates unique marker presence and PowerShell parse syntax before execution.
- Filename: `archive-media-compressor/version-history/ArchiveMedia v6.00.15.bat`. Repo README and project README updated.
- Source-level static checks: **PASS**, startup command max length 7,272 characters; original ZIP payload unchanged; new early SKIP branch retained; older no-growth guard retained. Actual Windows execution / log verification: **NOT RUN**.

## Validation
- Source, embedded PS1 analysis, README and applicable repository rules inspected through authenticated GitHub connector (2026-10-14).
- Static tests **PASS**: downloaded new 39,740-character BAT exists; the safety patch Base64 decodes to the intended source; the new command line is 7,272 characters before expansion (within the 8,191-character CMD line limit); guards verify size before source replacement, distinguish Copy/Replace modes, copy under original extension, and use `CreateNew` to prevent overwrites; original payload marker/base64 retained; Windows PowerShell syntax validation is built into startup (execution NOT RUN).
- WARNING: nonempty real-world files can be remuxed with unchanged streams but larger container/audio; the guard prevents retention, not the underlying FFmpeg muxing size increase. Some v6.0.13 outputs may already need manual review/cleanup.
- Windows .bat execution, PowerShell 7 parsing, FFmpeg end-to-end on the user's MOV/AVI, Replace-mode regression, disk-collision tests and interactive console acceptance: **NOT RUN**.
- Never describe an untested code checkpoint as stable.

## Next actions
1. On Windows run v6.0.16 with a separate empty output folder in **Copy** mode, using examples from the user's MOV/AVI list. Verify that files with unsuccessful remuxes are copied unchanged with `.MOV`/`.avi` extensions, without any larger `.mp4` candidate retained. Hash originals before/after. Verify output folder size does not exceed source folder size for successfully processed items (unless duplicate output and error-log metadata are included).
2. Test Replace mode only on expendable duplicate fixtures: oversized candidate => source hash unchanged; genuinely smaller candidate => new output retained and original removed only after success. Test collisions, reruns, interrupted FFmpeg/cancel, snapshots and errors.
3. Check actual PowerShell syntax validation and startup, user prompt/progress status, copy/replace summaries, source timestamps, Unicode names, and Windows UI interaction. Validate that `[SKIP]` omits all size text while actual conversion results still show saved bytes. Record genuine Windows PASS/FAIL for these tests. Do not mark stable without those results.
4. Consider replacing the accumulated runtime source string patches with a clean, separately testable embedded PowerShell source in a later version after parity validation. Do not revive broken parser or label-based BAT control flow.

## Payload integrity fix - ArchiveMedia v6.0.17 (2026-11-27)
- Embedded ZIP in v6.0.10-v6.0.16 had a CRC32 mismatch on `ArchiveMedia.ps1`: two `in ` sequences were corrupted to `h (` (palette `foreach` at ~line 601, a comment at ~line 643). Windows PowerShell 5.1 Expand-Archive ignored the CRC; the BAT's runtime string repair fixed only the code occurrence.
- v6.0.17 re-embeds a clean ZIP (CRC verified for all entries) and removes the runtime `foreach ($entry h (` repair.
- Worker tuning: `Unknown`/`Unspecified` storage again uses the HDD limit (4-8 analysis workers) instead of 8-24; SSD keeps 24-48.
- Analysis speed: per-file `ForEach-Object -Parallel -AsJob` stalled on 114,549 files (SSD, 48 workers, idle CPU/disk) from per-item runspace/job overhead. Files are now sent in batches (size = clamp(ceil(files / (workers*8)), 1, 64)); progress shows batches.
- Static checks: ZIP CRC OK; all prelaunch patch markers match exactly once; longest BAT line 7,273 chars (< 8,191). Windows runtime: **NOT RUN**.

## Bracket paths and live error log - ArchiveMedia v6.0.18 (2026-11-27)
- User run (v6.0.17): 425 FAILED; 321 were under `[met-art] ...` folders (every non-skipped file there failed), 104 elsewhere with unknown cause. Console was closed, so ArchiveMedia_errors.txt (written only at the end) was never created.
- Per-file Copy-Item/Move-Item/New-Item replaced with literal .NET IO (`[IO.File]::Copy/Move`, `[IO.Directory]::CreateDirectory`) so `[`/`]` in paths cannot be treated as wildcards. ImageMagick/FFmpeg verified to accept bracket paths (Linux check).
- Each FAILED line now prints its error inline and appends to `ArchiveMedia_errors.txt` immediately (stale log removed at start; final full log still written).
- Windows runtime: **NOT RUN**. Next: rerun on a `[met-art]` folder plus a folder from the 104 others (e.g. `МакSим`) and read the error log.

## Photo re-encode size - ArchiveMedia v6.0.19 (2026-11-27)
- User run (v6.0.18, Replace on T:): `[met-art]` bracket folders now process (no FAILED); many downscaled JPEGs were KEPT ORIGINAL because the candidate grew (e.g. 1.06 -> 1.42 MiB). Same run: 80 FAILED were all T: out of disk space (drive already full at start; no file succeeded before failures).
- ConvertPhoto now uses `-sampling-factor 4:2:0` (was 4:4:4) and quality = min($JpegQuality, source JPEG quality from `magick identify -ping -format %Q`); non-JPEG sources keep $JpegQuality. Local IM6 check: 2000x3000 q72 JPEG halved -> old settings 529 KB (> 491 KB source), new 127 KB.
- Offered, not implemented: Replace mode on a completely full drive (temp files on another drive).
- Windows runtime: **NOT RUN**.

## Multiple sources - ArchiveMedia v6.0.20 (2026-11-27)
- After each source picker: `Add another source [A] / Start [Enter]`. Missing or overlapping (same/nested) sources are rejected with a message and not added.
- One source: unchanged behavior. Several: the script re-launches itself once per source (`-ArchiveMediaMode/-ArchiveMediaSource/-ArchiveMediaDestination`, no prompts, no final pause), sequentially, then prints [DONE]/[STOPPED] per source. Copy mode output = `<destination>\<source folder name>`; duplicate folder names are rejected before anything runs.
- The v6.0.16 UI bat patch (remembered-folder picker + mode block) is now baked into the payload; that bat patch block was removed.
- Windows runtime: **NOT RUN**.

## Fix - ArchiveMedia v6.0.21 (2026-11-27)
- v6.0.20 multi-source Replace runs stopped every source: the child-run "source and destination must differ" check also fired in Replace mode (where they are equal by design). Check now applies to Copy only. Windows runtime of v6.0.20 confirmed picker/A-Enter flow and child launches work.

## Weekly dependency check - ArchiveMedia v6.0.22 (2026-11-27)
- WinGet bootstrap/source update/install/upgrade now runs only when `%LOCALAPPDATA%\Karpuzikov Tools\ArchiveMedia\last-dependency-check.txt` is missing or 7+ days old (`forfiles /d -7`), or when pwsh/ffmpeg/ffprobe/magick cannot be found. Stamp is written only after the install/upgrade loop completes without an install failure. Payload unchanged.
- Windows runtime: **NOT RUN**.

## Retry inaccessible files - ArchiveMedia v6.0.23 (2026-11-27)
- User run: many `[IO.File]::Move` failures "being used by another process" (mp4 in `T:\!Ира ноут\Тел 2022`) and two "Access to the path is denied" (JPG).
- Access denied is likely a v6.0.18 regression: `Move-Item -Force` overwrote read-only destinations, `[IO.File]::Move` does not. Read-only is now cleared on the destination before the move.
- Final move retries IOException 5 times, 2 s apart (antivirus/indexer holding the fresh temp file).
- After processing, failures matching locked/access-denied prompt `Retry them [R] / Continue [Enter]`; R reruns only those tasks (their earlier results dropped), loop repeats until Enter.
- Windows runtime: **NOT RUN**.

## Same-name outputs overwrite - ArchiveMedia v6.0.25 (2026-11-29)
- User explicitly forbade duplicates ("JUST OVERWRITE IT"): bracket renames like `by Axel [png].jpg` / `x [jpeg].jpg` are removed entirely, including v6.0.24's identical-hash check.
- Rule: first source (scan index order) owning an output path keeps it. Replace: every later source mapping to that path is deleted at planning time (`[OVERWRITTEN] ... replaced by ...`), even if its content differs. Copy: later sources are skipped (`[SAME NAME SKIPPED]`).
- Windows runtime: **NOT RUN**.

## Subfolder checklist - ArchiveMedia v6.0.26 (2026-11-29)
- After each source pick, non-hidden/non-system subfolders are shown in a dark WinForms CheckedListBox (`Show-ArchiveMediaSubfolderChecklist`, Karpuzikov colors: #0F1115 bg, lime #A3E635 primary, Inter or Segoe UI; text buttons bordered). Checked ones become sources; a folder without subfolders is added directly; Cancel/none checked adds nothing.
- Whenever the checklist was used, the per-source child-run loop is used even for one checked folder, so Copy output is always `<destination>\<subfolder>`.
- Remembered Source = first picked (parent) folder.
- shortcut: files directly in the picked parent are not processed when subfolders are chosen.
- Windows runtime: **NOT RUN** (dialog not visually checked).
- Deliveries: each new build is also saved to `D:\Backup\ChatGPT software\ArchiveMedia\` (one folder per project; older versions kept).

## Folder picker redesign - ArchiveMedia v6.0.27 (2026-11-29)
- User screenshot of v6.0.26: plain CheckedListBox with light system checkboxes, a ~2100 px tall mostly empty window, cramped buttons — "hideous".
- Now a grid of toggle chips (CheckBox Appearance=Button, flat; checked = lime border/text on #232F14 tint), 1-4 columns by folder count, window sized to content (max 90% x 85% of screen), header title + path, live "N of M selected", primary button disabled at 0. Manual DPI scaling (AutoScaleMode None, DeviceDpi/96). Font: Atkinson Hyperlegible Next -> Atkinson Hyperlegible -> Segoe UI (user's legibility font rule).
- Windows runtime: **NOT RUN** (not visually checked).

## High-quality JPEG re-encode - ArchiveMedia v6.0.28 (2026-11-30)
- User report: a 2160x3240 JPEG (5.9 MB, quality 100, 4:4:4) was skipped because only dimensions were checked.
- The JPEG header reader now sums the luminance quantization table (DQT id 0); sum < 340 (above about quality 95) turns an in-limit JPEG into `ConvertPhoto` (quality 95, 4:2:0). The no-growth guard still keeps the original if the result is not smaller.
- ConvertPhoto resize box now follows EXIF orientation, so rotated photos are not shrunk.
- Tested on Windows: the BAT's extraction/patch commands plus Copy and Replace child runs on 4 fixtures. q100 5.63 -> 1.64 MiB, EXIF-rotated q100 5.81 -> 1.65 MiB at full size; q95 and q90 copied (Copy) / skipped (Replace).
- NOT RUN: BAT dependency setup, folder pickers, interactive prompts, visual image-quality comparison.

## Pickers on top - ArchiveMedia v6.0.29 (2026-11-30)
- User report: the folder picker did not come to the front (first only fixed for the first opening in testing).
- Cause: Windows silently ignores HWND_TOPMOST (SetWindowPos still returns success) when the process is not foreground. A TopMost owner form alone is not enough.
- Fix: invisible TopMost owner with a taskbar entry, simulated Alt tap + SetForegroundWindow before ShowDialog, and a timer that applies SetWindowPos to the dialog until WS_EX_TOPMOST is set. The subfolder checklist does the same on Shown.
- Windows test of the extracted Select-Folder function: 6/6 consecutive pickers topmost with the Alt tap, 2/6 with it removed. Keyboard focus is not always obtained. One earlier run showed two delays of up to about 18 s that did not recur.
- NOT RUN: subfolder checklist, full BAT launch, visual acceptance.

## Orientation fallback fix, visible crashes - ArchiveMedia v6.0.30 (2026-11-30)
- v6.0.29 swaps the ConvertPhoto resize box by EXIF orientation, assuming stored (un-rotated) analysis dimensions; the ImageMagick fallback measured with `-auto-orient`, so rotated files on that path got a double swap. Fallback now measures stored dimensions.
- User reported "it crashes" with no details. Linux pwsh 7.7 harness (BAT patches applied, analysis + ConvertPhoto Copy/Replace on q85/q95/q96/q98/large JPEG and PNG) ran without errors, so the crash is likely in Windows-only UI code (folder picker/chip window) or a path not covered. BAT now pauses when PowerShell exits with code 1 (unhandled error) so the message stays readable; multi-source parent uses exit 2 for "some sources stopped".
- Windows runtime: **NOT RUN**. Waiting for the user's error screenshot.

## FFmpeg lookup crash - ArchiveMedia v6.0.31 (2026-11-30)
- The "crash": ps1 dependency check could not find ffmpeg (WinGet\Links shim missing), called `winget install Gyan.FFmpeg`, which answered "already installed, no upgrade" with exit -1978335189 (0x8A15002B) -> throw.
- Root cause: fallback pattern `Packages\Gyan.FFmpeg*\**\ffmpeg.exe` - `**` is not recursive in -Path wildcards, so the real `Gyan.FFmpeg_*\ffmpeg-<ver>\bin\ffmpeg.exe` was never matched. Now `Gyan.FFmpeg*\*\bin\ffmpeg.exe` (verified with pwsh 7.7 on a mock tree). Exit -1978335189 no longer throws; the lookup after it decides.
- Windows runtime: **NOT RUN**.

## Terminal subfolder checklist - ArchiveMedia v6.0.32 (2026-11-30)
- User asked to drop the WinForms chip window: subfolder selection is now an in-console checklist (`Show-ArchiveMediaSubfolderChecklist`, same contract: checked paths / empty / $null on Esc). Up/Down/PgUp/PgDn/Home/End, Space, A, N, Enter, Esc; scrolls when longer than the window; lime checked rows, ANSI colors, ASCII-only text (console code page safe). Best-effort SetForegroundWindow on the console after the folder picker.
- Tested on Linux pwsh 7.7 through a pty with scripted keys (toggle/move, all, cancel, End, empty Enter).
- Windows runtime: **NOT RUN**.

## Weekly check really weekly - ArchiveMedia v6.0.33 (2026-11-30)
- User saw the WinGet update check on every start. Cause: the BAT's "missing tool" gate only looked for ffmpeg/ffprobe on PATH or as WinGet Links shims; the user's Links shims are gone (same root cause as v6.0.31), so every run forced the check. Gate now also accepts `WinGet\Packages\Gyan.FFmpeg*\<ver>\bin\ffmpeg.exe` + `ffprobe.exe`. Interval stays 7 days (user said "once a week or even once a month").
- Windows runtime: **NOT RUN**.

## Checklist works like Claude Code's - ArchiveMedia v6.0.34 (2026-11-30)
- User (angry) on v6.0.32: folders must be checked by default; Enter must toggle checkboxes; a "Continue" row at the bottom confirms (like Claude Code's multi-select).
- Now: all checked initially; Enter/Space toggle the row under the cursor; last row `Continue ->`, Enter there returns the checked folders; End jumps to Continue; A/N/Esc unchanged. pty-tested with scripted keys on Linux pwsh 7.7.
- Windows runtime: **NOT RUN**.

## Picked folder's own files are processed - ArchiveMedia v6.0.35 (2026-11-30)
- User run on `D:\Pictures\Liber` (Replace): only subfolder `AI` (1187 small JPEGs, all SKIP) ran; ~1190 phone photos (3-8 MB) lying directly in Liber were silently ignored (the v6.0.26 `shortcut`).
- Now the picked folder itself is the source; unchecked subfolders become exclusions, passed to the child run as `-ArchiveMediaExcludeFolders "a|b"` and filtered out of the scan (files) and of Copy-mode directory re-creation. Checklist header says files directly in the folder are always included. The shortcut comment is removed.
- Copy mode output for a checklist pick: `<destination>\<picked folder name>` (was per-subfolder).
- Linux pwsh 7.7: exclusion filter, empty-param and return-shape checks; checklist pty tests still pass. Windows runtime: **NOT RUN**.

## Cyrillic folder names in checklist - ArchiveMedia v6.0.36 (2026-11-30)
- Checklist drew Cyrillic names as `????`: `[Console]::WriteLine` encodes with the console code page; Write-Host (used everywhere else, Cyrillic fine) writes Unicode. Checklist now uses Write-Host. Windows runtime: **NOT RUN**.

## Folder picker opens inside the remembered folder - ArchiveMedia v6.0.37 (2026-11-30)
- User annoyed: picker always showed the last folder name ("Liber") pre-filled in the Folder box, so Select Folder re-picked it. `FolderBrowserDialog.SelectedPath` -> `InitialDirectory`: opens inside the remembered folder with an empty name box. Windows runtime: **NOT RUN**.

## Photo goal: JPG, or PNG only with alpha - ArchiveMedia v6.0.38 (2026-12-01)
- User goal (stated): output photos must be JPG, or PNG only with an alpha channel; WebP/AVIF/any other format must be converted even if the result is bigger.
- BAT precommit guard (base64 insert): now only for RemuxVideo/EncodeVideo and ConvertPhoto whose source is .jpg/.jpeg. Other ConvertPhoto (PNG w/o alpha, WebP, AVIF, HEIC, BMP, TIFF, GIF...) always commits.
- Analysis: non-JPG/PNG photos get an ImageMagick `%[fx:minima.a]` check (< 250/255 = transparent, same rule as PNG) -> Kind `PNGAlphaConvert`, action `ConvertPNGAlpha` (auto-orient + same 4K box, keeps alpha, output `<name>.png`). Previously they were flattened onto white JPG.
- Linux harness (IM6 + pwsh 7.7, Replace): alpha.webp -> PNG with alpha; opaque/big WebP -> JPG even when larger; opaque PNG -> JPG; q85 JPG re-encode still KEPT ORIGINAL. Video guard unchanged (user did not ask). Windows runtime: **NOT RUN**.

## Slow scan on big folders - ArchiveMedia v6.0.39 (2026-12-01)
- User: 700 GB picture folder on HDD, scan >20 h. Cause: PNGs with an alpha channel were checked by a per-pixel PowerShell loop (measured ~1.1 s per megapixel on pwsh 7.7; ~9 s per 4K PNG, ~35 s per 8K upscale) - opaque ones scan every pixel.
- Removed the System.Drawing pixel scan. PNG without an alpha channel = opaque; with one, the existing ImageMagick `%[fx:minima.a]` check (< 250/255) decides (~0.7 s for a 49 MB 4K PNG, mostly decode). Same rule, verified on Linux harness: opaque-alpha PNG -> JPG, transparent PNG -> preserved, no-alpha PNG -> JPG.
- Not changed: HDD analysis parallelism (4-8). Windows runtime: **NOT RUN**.

## Continuous scan + processing pipeline - ArchiveMedia v6.0.40 (2026-12-02)
- User request: no batches/chunks; CPU scans continuously while the GPU processes ready files. Replaces enumerate-all -> sort-all -> analyze-all -> process-all.
- `Invoke-ArchiveMediaScanPipeline` (generator piped into the existing processing `ForEach-Object -Parallel`): (1) producer thread walks folders (DirectoryInfo enumeration, no per-file stat; reparse points skipped; Copy mode re-creates folders as it goes) and queues each folder's files sorted .jpg/.mp4 first; (2) `$AnalysisParallel` analysis threads consume a BlockingCollection (cap 2000); (3) the main thread releases results in scan order (keeps the "first file owns the output name" collision rule), applies the Replace/Copy collision handling, and yields each task to processing immediately. Processing blocks the generator while all workers are busy.
- Retry-locked-files pass reuses `$tasks` (scriptblock closure). "No files found" is now raised after the run when zero files were scanned. Progress line: found / analyzed / queued / done.
- Photos still convert on the CPU (ImageMagick); only video uses the GPU encoder. Linux harness (pwsh 7.7, stub magick): Copy + Replace, collisions, 2400 files (processing started ~2 s before the last analysis), empty folder. Windows runtime: **NOT RUN**.

## Scan stall diagnostics - ArchiveMedia v6.0.41 (2026-12-03)
- User sees stalls during scanning in v6.0.40. Cause NOT diagnosed; this build only adds counters, no behavior fix.
- A monitor thread prints `[DIAG]` every 5 s, also to `%LOCALAPPDATA%\Karpuzikov Tools\ArchiveMedia\diag.txt`: rates, queue depths, held results, busy analyzers, slowest file, main-thread time blocked on processing, queue-full time, folder listing/sort time.
- Next: read the user's log from a stall. Windows test of the extracted, patched ps1 (Copy child run, 62 images, SSD, av1_nvenc): completed, DIAG lines printed. BAT launch, pickers, Replace, video and HDD: **NOT RUN**.

## Media-only log - ArchiveMedia v6.0.42 (2026-12-03)
- User does not want non-picture/non-video files listed. Result lines print only for RAW/photo/video extensions; other files are still skipped/copied as before and counted in totals; failures still print.
- Diagnostics from v6.0.41 stay; stall still undiagnosed.

## No repeated video encodes - ArchiveMedia v6.0.43 (2026-12-03)
- User: some videos were processed on every run. Measured on their file: 450x450, 0.44 s, own av1_nvenc output at 2.22 Mb/s > SD threshold 2.1 Mb/s, so each run re-encoded it for a few hundred bytes.
- Within 1080p, a video whose stream encoder tag names NVENC/QSV/AMF/libx265 is now treated as compliant. This also covers other FFmpeg hardware encodes, whatever their bitrate.

## GIF is never video - ArchiveMedia v6.0.44 (2026-12-03)
- User: never asked for GIF to video. .gif moved from video to photo extensions; animated GIFs (frame count not 1) are left unchanged; .apng removed from video extensions (copied/skipped as an unknown file).

## Program images left alone - ArchiveMedia v6.0.45 (2026-12-03)
- User asked not to process images that are part of a program and accepted the folder rule: folders with .exe/.dll files or named *_files, plus subfolders. Videos are unaffected. The picked root is exempt so one stray .exe there cannot disable the whole run.

## Scan stalls on HEIC folders - ArchiveMedia v6.0.46 (2026-12-03)
- Diagnosed from the user's live diag.txt (147k files, SSD, 48 workers): scan fell from ~1500 files/s to ~5/s on iPhone HEIC folders, 10-20 s per file, all workers busy. Each HEIC was fully decoded twice (dimensions, alpha minimum).
- Now `magick identify -ping` gives size and alpha state; pixels are decoded only if an alpha channel is reported (TIFF always, ping misses its alpha). Measured on one real file under load: 5.3 s + 7.1 s -> 0.8 s.
- Seen, not changed: ForEach-Object -Parallel buffers the whole backlog (137k queued), so processing never throttles the scan; shorter dips from slow folder listing remain possible.

## Output froze behind conversions - ArchiveMedia v6.0.47 (2026-12-03)
- User: v6.0.46 still stalls, in random folders. The HEIC fix was only one cause.
- Log of the v6.0.46 run: 136k files queued behind 4 processing workers, SKIPs included, done rate down to 0.8/s, main thread blocked up to 67 s in the hand-over.
- Now Replace-mode skips are recorded and printed by the scan thread itself; other tasks wait in our own queue and are handed over only when a worker is free.
- Still possible: analysis itself slows on folders of slow-to-read files (results are released in scan order).
- The first v6.0.47 upload carried two payloads (build script variable clash); rebuilt. Verify every build by running the BAT's own extraction line and comparing the ps1.

## No flickering progress line - ArchiveMedia v6.0.48 (2026-12-03)
- User: the "Scanning and processing" line flickers. Write-Progress removed; the same counters now go to the console window title.

## .jpeg becomes .jpg - ArchiveMedia v6.0.49 (2026-12-03)
- User: compliant .jpeg files were SKIPped in Replace mode but should become .jpg. They are now renamed without re-encoding (Copy mode already wrote .jpg). Program-folder images stay untouched.

## Say when the scan is finished - ArchiveMedia v6.0.50 (2026-12-03)
- User thought scanning had stopped: it had finished (13501 files), while [DIAG] lines kept showing +0/s during processing. [DIAG] now goes only to diag.txt, and one SCAN COMPLETE line reports files scanned and still to process.

## Thin transparent PNG edges - ArchiveMedia v6.0.51 (2026-12-03)
- User: an opaque-looking PNG was kept as PNG; only its 2 leftmost columns were transparent. A transparent edge strip of up to 4 px per side with an opaque interior is now cropped and the PNG converted to JPG.
- Not fixed: multi-page TIFF output, damaged JPEG error message.

## Encoder cascade + first-run benchmark - ArchiveMedia v6.0.55 (2026-12-06)
- Trigger: laptop (i7-12850HX + RTX A2000 + Intel UHD) fell back to Intel QSV because FFmpeg 9.1 NVENC needs NVIDIA driver 610+ and the laptop had an older one. The old `Test-Encoder` hid the reason.
- Cascade: dedicated GPU (NVENC / AMF, best codec first AV1>HEVC>H.264) -> CPU libx265 -> Intel iGPU QSV only if nothing else works or the CPU is too slow (<2 fps on the 1080p test).
- Time-boxed benchmark (45 s total, 12 s per encoder, 120 synthetic 1080p frames) compares GPU vs CPU; CPU wins only if >=1.5x faster than the GPU (it also runs analysis). Result cached in `Documents\Karpuzikov Tools\ArchiveMedia\benchmark.json`, keyed by CPU, GPU+driver and FFmpeg version; `ARCHIVEMEDIA_REBENCHMARK=1` or deleting the file repeats it.
- Failure reasons are shown (verbose rerun). Driver problems (NVENC API/driver too old, NVENC unusable, AMF) print a `NOTICE:` telling the user to update the driver or install an older FFmpeg.
- Tested on this PC only (RTX 5070 Ti + i5-13600KF: av1_nvenc 95 fps vs libx265 50 fps, cache reused on 2nd run). NOT RUN: a slow-CPU / no-GPU machine, the AMD path, and the real laptop. Images are still processed by ImageMagick on the CPU only; no image GPU/benchmark yet.

## Benchmark-built cascade - ArchiveMedia v6.0.56 (2026-12-06)
- User correction: do not use a fixed tier order. First run benchmarks every available encoder (NVENC, AMF, libx265, QSV; best codec per family, time-boxed 45 s), then the cascade is the measured ranking, fastest first. CPU and Intel iGPU speeds count 1/1.5 (they share the machine with analysis); too-slow encoders (timeout, CPU <2 fps) go last.
- Cascade saved in `benchmark.json` (same cache key as v6.0.55). A cached encoder that no longer opens is skipped to the next one.
- Runtime: if the first encoder fails on a file during `EncodeVideo`, the file is retried with the next encoder in the cascade. NOT RUN (code parses; only the benchmark/ranking was run, on the RTX 5070 Ti PC).

## Fix - v6.0.57
- Benchmark crashed ("$settingsDir not set") when the script was started with a preset source: `$settingsDir` only existed in the interactive branch. Benchmark now computes its own `$benchDir`.

## Fix - v6.0.58
- Cascade ranking crashed (strict mode: missing TooSlow property on a measured family). Now checked with ContainsKey.

## Change - v6.0.59
- Removed the 1.5x handicap on CPU and Intel iGPU. The cascade is now ranked purely by measured fps (timeouts and CPU under 2 fps still go last).

## Change - v6.0.60
- Stop key: Esc, Q or Ctrl+C during processing kills ffmpeg/ffprobe/magick and exits (watcher runs on its own thread). NOT run in a real console.
- Saved benchmark carries a ranking-version stamp, so an old saved cascade is re-benchmarked automatically.

## Change - v6.0.61
- Re-encodes (JPG photos, video) that save less than 100 KiB are rejected and the original is kept (format conversions to JPG/PNG still always commit). Threshold lives in the base64 precommit patch in the .bat head.
- Unchanged copies (0 B saved) are no longer listed in the log. NOT run.

## Change - v6.0.62
- Live status: two bottom rows reserved with an ANSI scroll region (spinner, done/found, bar, saved, elapsed, files in progress), redrawn by its own thread. Rendering of the status text was tested with a mock; NOT seen in a real console. Region is reset on finish, stop and before prompts.

## Change - v6.0.63
- Stop key now shows a red STOP PRESSED banner in the status rows immediately, then kills ffmpeg/magick and closes; "[Esc / Q = stop]" hint always shown; key-watch errors are displayed instead of swallowed. NOT run in a real console; why the key got no reaction in v6.0.62 is unknown.

## Change - v6.0.64
- The saved benchmark is keyed on the script version: any new version re-runs the benchmark. When bumping the version, also change $ArchiveMediaScriptVersion in the payload ps1.

## Change - v6.0.65
- Removed the ANSI scroll-region status rows (they corrupted the log in a real console). Progress (spinner, done/found, saved, elapsed, files in progress, "[Esc / Q = stop]") now lives in the window title only.
- Stop key: Esc or Q is read with GetAsyncKeyState while the console window is in front (ReadKey from a side thread gave no reaction). Prints "*** STOP pressed ***" at once, kills ffmpeg/ffprobe/magick, exits. NOT tested with a real key press.
- Log lines: unchanged files print just "[COPY] path" (Replace mode: "[SKIP] path"). The 100 KiB rule is kept, silently.

## Change - v6.0.66
- Per-file percent in the title bar ("file.mp4 37
## Change - v6.0.66
- Per-file percent in the title bar ("file.mp4 37%") and an overall [###-------] bar. ffmpeg runs with -progress pipe:2 -nostats; progress lines are filtered out of the error text; duration comes from ffprobe. Parsing tested on a real ffmpeg encode (32,80,99); full script NOT run in a console.

## Change - v6.0.67
- Visible progress: every ~5 s a normal log line "[PROGRESS] [####----------------] 12%  197/8983  00:01:47  now: file.mp4 19% | ..." (cyan). In-place bars (cursor/scroll-region tricks) garbled the log in the user's console, so the bar is a plain line. NOT run in a console.

## Change - v6.0.68
- [PROGRESS] percent shows one decimal and a "+" after the found count while the folder scan is still adding files (total is not final). NOT run.

## Change - v6.0.69
- Removed the [PROGRESS] log line (user did not want it). Progress is in the window title only. NOT run.

## Change - v6.0.70
- Benchmark under real load: each encoder is tested with $MaxParallel (4) simultaneous encodes of 60 frames; speed = total frames / wall time. Reason: on the laptop QSV won a single-stream test (70 fps) but 4 parallel encodes pinned the Intel iGPU at 100% while the RTX idled. Budget 60 s total, 15 s per encoder.
- Removed the old "found | analyzed | queued | done" title writers that overwrote the new title.
- Measure-Encoder tested on this PC (libx265 70.4, av1_nvenc 138.6, hevc_nvenc 131.2 fps total); NOT run on the laptop.

## Change - v6.0.71
- iPhone .MOV with spatial audio (extra apple_apac stream, no ffmpeg decoder) failed with "Decoding requested, but no decoder found for: apple_apac". Invoke-Ffmpeg now ffprobes the audio streams and replaces "-map 0:a?" with explicit maps of every stream except apple_apac (all 4 ffmpeg call sites). NOT run on a real iPhone file.
