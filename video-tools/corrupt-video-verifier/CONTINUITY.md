# Corrupt Video Verifier - continuity

**Status:** v1.0.5 - Under construction ⚠️. Derived from Corrupt Image Verifier v2.4.5 (same console flow, quarantine, undo, rename, logs); only the engine is new.

## Behavior
- Console `.bat` (PowerShell 7 + FFmpeg; FFmpeg installed with WinGet when missing). Drop folders to scan, files to check.
- CORRUPT (provable only): 0 bytes; MP4/MOV with a box running past EOF or no `moov` atom; unknown bytes FFmpeg cannot open.
- WARNING: FFmpeg decode errors in a complete file (e.g. cut-off MKV), wrong extension, image data named as video (rename offered).
- Full scan decodes every frame (default); `Q` = structure + first frame only.
- Confirmed-corrupt files move on `[M]` to sibling `<folder>_CORRUPTED`, undo via `[U]` on next run.
- Data: `Documents\Karpuzikov Tools\Corrupt Video Verifier` (settings, undo, logs).

- Rule (user, 2026-12-06): folders named `!temp` are always excluded from scans (any depth, case-insensitive).

- After the move prompt: typing `delete` (any case, also accepted directly at the Move prompt) permanently deletes the still-present confirmed-corrupt files after the same unchanged-since-scan check and fresh re-check. No undo.

- After picking a folder with the folder dialog: console checklist of its immediate subfolders (Up/Down, Space/Enter toggles, A all/none, `Continue` last row, all ticked). Unticked folders are skipped (quarantine paths unchanged). Dropped folders skip the checklist. Same feature as the image verifier user remembers (user, 2026-12-06).

## Tests
- 2026-12-06 Windows run on a fixture folder (empty, truncated MP4, no-moov MP4, JPEG named .mp4, cut MKV, 2 good files): all classified as expected. Run with FFmpeg from digiKam.
- 2026-12-06 `DELETE` tested on a fixture copy: removed only the 2 corrupt files.
- 2026-12-06 v1.0.3 first build failed to compile (bad C# char literal); fixed, dropped-folder scan re-run OK.
- NOT RUN: interactive checklist (arrow keys) in a real console - syntax only checked.
- NOT RUN: drag/drop, `[M]` move and `[U]` undo on real files, Windows Terminal links, HEIC-brand edge cases.

## Next
- Test move/undo on real files, then drop "Under construction".

## Version history
- 1.0.5: fixed first-run FFmpeg install - WinGet output leaked into the FFmpeg path and the scan crashed (output now goes to the console only). Not re-tested with a real fresh install.
