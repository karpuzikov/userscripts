# Perspective Fixer - continuity

**Purpose:** turn an angled photo of a CD, booklet or print into a flat, straight picture.
**Version/status:** 0.2.0 - Under construction ⚠️ (waiting for the user's own test).
**Source:** `Perspective Fixer v0.02.00.pyw` (single file, Python 3.10+, PySide6; missing packages install in a console window on first start).
**Data:** `Documents/Karpuzikov Tools/Perspective Fixer/` - `settings.json` (last folders, window size), `logs/` (one file per error), `models/` (downloaded AI models), `runtime/` (the app's own onnxruntime-directml).

## How it works
1. `findOutlines`: line segments (LSD on the Lab channels) are joined into long lines; every top/bottom/left/right combination is scored by how much of each side lies on a real colour step that starts and stops at the corners.
2. `chooseOutlines`: best score, with a slight preference for an outline just inside it (glare lines of a jewel case lie at most 3 % outside the print).
3. `refineCorners`: each side is shifted to the strongest colour step, then the sides are intersected.
4. `measureRatio`: true proportions from the perspective (Zhang & He); `flattenImage` warps at full resolution (Lanczos).

### AI detection (optional)
Meta SAM 2.1 (Apache-2.0) as ONNX from Hugging Face `onnx-community`, fixed revision, every file checked by SHA-256: small (184 MB) and base-plus (328 MB). Runs locally through DirectML, or on the processor if there is no usable graphics card.
1. `ObjectFinder.findObjects` asks a 12 x 12 grid of points plus 8 almost full-size boxes (an object that fills the picture is only seen in parts from inside it).
2. `fitFourSides` fits four lines to the straight stretches of each mask, so fingers and touching things do not bend a side.
3. Answers for the same object are grouped. The largest whole wins, unless it is a poor answer around a better supported one (table, wall). Parts lying side by side that fill a whole (CD and obi) are offered as well.
4. `placeCorners` straightens the surroundings of the object, runs the edge finder there and refines. Whole case: a side that cuts off more than 0.8 % is put back to the AI's side. Print only: the best outline inside.

## Controls
| control | does |
| --- | --- |
| Open / drop / files on the icon | loads one or more photos (JPG, PNG, WebP, BMP, TIFF, HEIC, AVIF) |
| Previous, Next (PgUp, PgDown) | only with several photos; each keeps its own edits |
| Corners | drag; or click/Tab to select, then click the target once or use the arrow keys (Shift = 10 px); magnifier while adjusting |
| Detection menu | Standard, AI small, AI large (asks before the one-time download, progress, Stop); Whole case or Print only (AI) |
| Other object (Ctrl+E), click on an object | AI: goes to another object; a click elsewhere asks the AI what is there |
| Find corners (Ctrl+F), Undo (Ctrl+Z) | detect again; step back |
| Shape | Auto, Square, CD back (137.5 x 117.5), Custom width x height as seen in the result |
| Margin | -5 to 40 % around the corners, e.g. to include the case |
| Rotate (Ctrl+R) | 90 degrees |
| Save (Ctrl+S), Save all (Ctrl+Shift+S) | JPG 95, PNG or TIFF; Save all never overwrites and skips photos whose corners were not found |
| Show file | opens the folder of the saved picture |

Camera data (EXIF, incl. location) is deliberately not copied; the colour profile is.

## Rejected approaches - do not repeat
- Finding the clear plastic case with edges alone: no reliable edge on wood or wallpaper. Use the AI (Whole case) or Margin.
- A strong preference for inner outlines: it jumped to lines of text (18 of 48 test pictures).
- `QPushButton.setShortcut`: acts 100 ms late even if the button was disabled meanwhile, so two jobs overlapped.
- `QTest.qWait` in tests: blocks Python threads, so background jobs never finish. Use a `QEventLoop`.
- `approxPolyN` on the mask's hull: one bump (finger, cup) tilted a whole side; 29 of 48 cards found, 47 with `fitFourSides`.
- The onnxruntime already in the user's Python: a GPU build without CUDA silently ran on the processor, so the app keeps its own copy.
- Letting Qt's focus hand-over select a corner: the next click moved it. Focus moves while controls change are ignored.

## Tests of 0.2.0 (Windows 11, PySide6 6.12.1, OpenCV 5.1, onnxruntime-directml 1.24.4)
| test | result |
| --- | --- |
| Generated cluttered scenes not used for tuning (1-3 cards, papers, cables, fingers), final version: the first choice is a real card | PASS 14/14 small, 14/14 large |
| Same scenes: every card listed within 12 px | 24/27 small, 26/27 large; median error 1.5 / 1.2 px |
| For comparison, tuning scenes: Standard finds a card first in 11/24 | - |
| Four real photos with both models (case on wood, on wallpaper, case with obi, CD beside its obi): corners checked by eye | PASS, with the limits below |
| Real window: every control, both models, clicks on objects, blank photo, broken AI, processor only (7 s a photo), layout at default and minimum size | PASS |
| Standard mode regression at 100 % and 125 % scaling | PASS |
| Real download, Stop, no connection, damaged file, runtime installed into its own folder | PASS |
| Native Open/Save dialogs, Explorer window of Show file | NOT RUN |

Limits: where an obi covers the edge of its case, the CD outline starts beside the obi; AI small includes the case spine in that obi. Curved prints are not supported.

## Next
User test; then remove "Under construction".
