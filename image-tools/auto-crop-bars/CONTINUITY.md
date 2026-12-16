# Auto Crop Bars - continuity

Status: 0.07.25, Under construction.

## What it is
Crops and levels scans of CD, booklet and disc artwork, and crops phone screenshots, without cutting into the item.
- `Auto Crop Bars vX.pyw`: the engine and the PySide6 window.
- `Auto Crop Bars vX.jsx`: Photoshop front end; it runs the engine with `--analyze`. Line 6 holds the engine's full path.

## Command line
- `--headless <folder>`: crop a folder into `<folder>_Cropped`.
- `--analyze <image> <answer file>`: writes `angle width height left top right bottom skew turn`.

## Rules
- Only cut what is not part of the item; never lose print.
- Keep every existing option.

## 0.07.25
- A shape in the artwork is no longer taken for a tilted edge.
- Two-page spreads are never turned on end.
- A white strip that stops dead at the print is cut at exactly its width (150+ dpi scans).
- Discs: finer levelling, crop follows the rim that is really there.

## Test status
- Engine regression on the author's private scan set: 27 of 28 unchanged; one disc crops tighter with its whole rim (awaiting the author's approval).
- `--headless` run on three real scans: passed.
- Application window and Photoshop script for 0.07.25: NOT RUN.
