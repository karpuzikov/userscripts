# Drive Mover - continuity

- Version/status: 0.1.0 - Under construction ⚠️
- Source: `windows-tools/drive-mover/DriveMover v0.01.00.pyw` (single file, standard library only, Windows, Python 3.12+ for `shutil.rmtree(onexc=)`). Owner's local copy: `DriveMover.pyw`.
- Purpose: empty drives/folders by moving whole folders to other drives. Console wizard with arrow-key menus; nothing changes until "Move the folders now".

## Behavior contract
- Folders move whole; split into subfolders only when they do not fit. Loose files, links/junctions/cloud files and system folders stay.
- Same-named folders merge into one folder on a target, including an existing one; a target that already has the name is preferred when it has room. Separate targets are still used if one cannot hold everything.
- Never overwrite: a clashing file gets a ` (from X)` suffix.
- Each folder: robocopy into `<destination>.moving`, verify (size, mtime), rename/merge into place, then delete the source. Failure leaves the source untouched; a failed merge keeps the staging folder.
- Planned destinations are never shuffled between targets to make room.
- Log: `moves.log` next to the script.

## Rejected
- Suffixing whole folders (`Downloads (from S)`) on name collisions: rejected by the owner.

## Tests
- 2026-11-29: temporary-folder test of planning and moving two same-named sources into one folder with a file clash: passed.
- NOT RUN: wizard UI acceptance with the merge change, merge failure/interruption.

## Known rule gaps (SOFTWARE_RULES.md)
- Log is not per-run under `Documents/Karpuzikov Tools/Drive Mover/logs/`.
- Displayed paths have no open-folder control (console UI).

## Next
- Close the rule gaps; have the owner confirm a real run.
