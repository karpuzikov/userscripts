# Perspective Fixer - continuity

**Purpose:** turn an angled photo of a CD, booklet or print into a flat, straight picture.
**Version/status:** 0.1.0 - Under construction ⚠️ (waiting for the user's own test).
**Source:** `Perspective Fixer v0.01.00.pyw` (single file, Python 3.10+, PySide6; missing packages install in a console window on first start).
**Data:** `Documents/Karpuzikov Tools/Perspective Fixer/` - `settings.json` (last folders, window size), `logs/` (one file per error).

## How it works
1. `findOutlines`: line segments (LSD on the Lab channels) are joined into long lines; every top/bottom/left/right combination is scored by how much of each side lies on a real colour step that starts and stops at the corners.
2. `chooseOutlines`: best score, with a slight preference for an outline just inside it (glare lines of a jewel case lie at most 3 % outside the print).
3. `refineCorners`: each side is shifted to the strongest colour step, then the sides are intersected.
4. `measureRatio`: true proportions from the perspective (Zhang & He); `flattenImage` warps at full resolution (Lanczos).

## Controls
| control | does |
| --- | --- |
| Open / drop / files on the icon | loads one or more photos (JPG, PNG, WebP, BMP, TIFF, HEIC, AVIF) |
| Previous, Next (PgUp, PgDown) | only with several photos; each keeps its own edits |
| Corners | drag; or click/Tab to select, then click the target or use the arrow keys (Shift = 10 px); magnifier while adjusting |
| Find corners (Ctrl+F), Undo (Ctrl+Z) | detect again; step back |
| Shape | Auto, Square, CD back (137.5 x 117.5), Custom width x height as seen in the result |
| Margin | -5 to 40 % around the corners, e.g. to include the case |
| Rotate (Ctrl+R) | 90 degrees |
| Save (Ctrl+S), Save all (Ctrl+Shift+S) | JPG 95, PNG or TIFF; Save all never overwrites and skips photos whose corners were not found |
| Show file | opens the folder of the saved picture |

Camera data (EXIF, incl. location) is deliberately not copied; the colour profile is.

## Rejected approaches - do not repeat
- Finding the clear plastic case automatically: no reliable edge on wood or wallpaper. Margin does this job.
- A strong preference for inner outlines: it jumped to lines of text (18 of 48 test pictures).
- `QPushButton.setShortcut`: acts 100 ms late even if the button was disabled meanwhile, so two jobs overlapped.
- `QTest.qWait` in tests: blocks Python threads, so background jobs never finish. Use a `QEventLoop`.

## Tests (Windows 11, PySide6 6.12.1, OpenCV 5.1, 100 % and 125 % scaling)
| test | result |
| --- | --- |
| Two real CD photos: all 8 corners checked by eye; proportions 0.855, a real CD back is 0.8545 | PASS |
| 96 generated photos, tilts up to 30 degrees on real wood and wallpaper: 0 misses, median error 1.8 px | PASS |
| Real window driven by mouse and keyboard: every control, layout overlap at default and minimum size, loading, broken/blank/wrong files, HEIC, 27 MP photo, save errors, undo, drop | PASS |
| Screenshots of every state inspected | PASS |
| Native Open/Save dialogs, and the Explorer window of Show file (command checked only) | NOT RUN |
| Curved prints (sides that bend) | not supported; sides are treated as straight |

## Next
User test; then remove "Under construction".
