# Auto Crop Bars - continuity

Status: 0.07.51, Under construction.

## What it is
Crops and levels scans of CD, booklet and disc artwork, and crops phone screenshots, without cutting into the item.
- `Auto Crop Bars vX.pyw`: the engine and the PySide6 window.

## Command line
- `--headless <folder>`: crop a folder into `<folder>_Cropped`.

## Rules
- Only cut what is not part of the item; never lose print.
- Keep every existing option.

## 0.07.25
- A shape in the artwork is no longer taken for a tilted edge.
- Two-page spreads are never turned on end.
- A white strip that stops dead at the print is cut at exactly its width (150+ dpi scans).
- Discs: finer levelling, crop follows the rim that is really there.

## 0.07.26
- Dark printed artwork is no longer taken for a dark scanner lid: a dark or grey lid counts only when an item edge shows along two sides.
- A slant inside one page's artwork no longer turns that page of a spread.

## 0.07.27
- Pictures under 1000 px are left as they are, whatever dpi they claim (author's decision). Items split out of a larger scan are still cropped.

## 0.07.28
- Booklet spread: a white strip crossed by the fold or a torn edge is the sheet's own margin, not lid.
- Discs: faint shadow no longer counts as the disc's edge.

## 0.07.51

- JPEGs are saved at quality 100 with full colour resolution, so saving loses next to nothing.
- The shadow line of the paper edge is cut from the top after a slight turn.

## 0.07.50

- The thin white strip left at a side after such a turn is cut.

## 0.07.49

- A turned picture no longer gets mirrored print in its corners: they are cut off.
- A scan with only a sliver of lid is turned halfway between the paper edge and the rows of print.
- A turned hub close-up is cut past its empty corners when Crop gaps is on.

## 0.07.48
- Fine scans are levelled by their printed shapes when the print dots hide the tilt; discs also by their rows of print; hub close-ups by their two Compact Disc logos.
- Disc crop follows the rim on each side instead of a forced square.
- A white lid strip beside the paper's shadow is cut; a turned scan no longer mirrors that shadow inwards.

## 0.07.47
- No white line left in a corner after a slight turn: the scanner margin is dropped at its deepest, with its soft edge.

## 0.07.46
- Disc crop no longer counts the soft shadow beside the rim: it ends at the sharp rim edge.

## 0.07.45
- A tilt of 0.10-0.15 degrees is now turned when level lines and uprights agree (it was rejected, so only the crop happened).

## 0.07.44
- Page-by-page turning no longer repeats the fold crease (a double white line in the middle): both pages end exactly on the fold.

## 0.07.43
- Photoshop script and `--analyze` dropped: standalone app only.
- A slight turn (up to 1 degree) of a picture with no lid around it keeps its size: the empty corner slivers are mirrored from the print instead of cutting whole strips. Thin scanner white (8 px or less) counts as no lid.

## 0.07.42
- Scans re-saved by an editor at 96 dpi were handled as screenshots and not turned: a picture 2200 px or more on its short side now counts as a scan too.
- A slight tilt measured from the print is now settled at full size (measureFineTilt): level lines and uprights that agree count even when weak.

## 0.07.41
- A slight tilt on a full-bleed scan (Star Hit inlay, 0.16 deg turn and 0.22 deg skew) was measured as level: measureFineTilt reads long level lines at full size, then the uprights once level, and shears out what is left.
- White strips beside strong colour on 1-3 sides of a lidless scan (back cover, 10 and 13 px) are wider than the thin-line trim allows: paleStrip cuts them, up to 36 px.

## 0.07.40
- A disc's matrix print is start, mark, end ("8070506", logo, "SZCD 0979-98"): the line from start to end now lies level with the mark on top (0.07.39 put only the end number on top). The dot-matrix slashed zero, read as ø, counts as 0.

## 0.07.39
- A disc's data side whose number is faint dot-matrix print beside the hub ("SZCD 0979-98") was left unchanged: readHubAngle now falls back to readDottedNumber (narrow ring, several treatments, the number must be read at one place 3+ times).

## 0.07.38
- Stop now stops: pictures not yet started are dropped, pictures in work end at the next checkpoint (or are let go after 1.5 s inside a long library call) and write nothing; the window says "Stopping…".
- A thin strip (up to 40 px) along a border is cut as lid only when it is lid-white (brightness 252.5 or more). On a picture where no side shows a wide lid, cream strips and bars are the item's own margin and stay (Горячая 20 covers were cut by 15-30 px on every side).
- A wide picture whose halves each lie level is not turned by lines that cross both halves.

## 0.07.37

- The program has its own icon (drawn in code by `appIcon()`, so it stays one file: a crooked photo inside straight orange crop corners on a dark rounded square, 16-256 px) and its own taskbar button (`SetCurrentProcessExplicitAppUserModelID("karpuzikov.AutoCropBars")`), not pythonw's.
- `VERSION` was stuck at 0.07.32 in 0.07.33-0.07.36 (the release `sed` only matched `v0.07.xx`); window title and debug log now show the real number. Release procedure: also `sed 's/^VERSION = "OLD"/VERSION = "NEW"/'`.
- Engine unchanged from 0.07.36; started headless without errors, the window itself and the taskbar icon NOT looked at on screen.

## 0.07.36

- Cut only real border lines (Звездная серия `New folder\01.jpg`: 1440x724 booklet came out 1429x715, expected 1439x722): `stripDepth` returns 0 unless the strip differs in tone from the picture beside it by `STRIP_CONTRAST` (15; a slow dark shading is no lid strip); `edgeLine` needs the line at `RIM_SHARE` (half) of the places along the side; a line is cut by its median width, not the widest noisy reading; `countBrightLines` (thin-line mode) needs the brighter rows along `THIN_LINE_SHARE` (0.3) of the side, not at one bright spot of print. Result 1439x721.
- Corpus (133 pictures): 44 changed, nearly all by keeping a few more pixels (checked the outermost pixels of the 6 regression pictures: no lid line left, at most a 3-level hairline). Regression 21/28: every difference is 1-6 px (plus the known 2019-04-11-0010 one); baseline NOT updated. App window and Photoshop script NOT run.

## 0.07.35

- The 1000 px limit is gone (it was my own suggestion, not a requirement): small pictures are processed like any other. `MIN_PICTURE_SIDE` and processImage's `item` parameter removed.
- Pages are levelled separately only when their skews differ. In `levelPages`, a border mark with no slant of its own counts as artwork where the edge-line search floor (8 px) is wider than a page would have it (picture height under 667 px); this stops 800x400 booklet covers from being turned and trimmed page by page (Голод `буклеты с подарочного издания`, expected result: one 0.44 degree turn of the whole picture plus a trim of the blank corners).
- `lineShift` (in `foldStep`): a slanted edge that runs from one page onto the other (a photo's edge) is sheared flat on each side and the two sides matched; the left page moves by the difference. Needs a clear (`LINE_CLEAR` 2.3) and strong (`LINE_STRENGTH` 22) edge with match >= 0.7. Ранетки img12: left page moved 18 px (measured 20). Tuned on that one booklet; on the 131 test pictures it fires only there (a 7.5 degree false edge in Звери img202 is rejected by the strength floor).
- Hub close-ups: `findHubHole` + `readMatrixAngle` + `analyzeCloseUp` turn a close-up of a disc's hub so the matrix number stands at the top (tops outwards), never cutting. The number is found by reading narrow ring bands many ways and voting where words come out; 8 readings in one place on `Звездная серия 06`; also right when the scan is turned 90/200 degrees first.
- Corpus (131 pictures): only the 10 small booklet covers changed. Regression 27/28 (known 2019-04-11-0010 difference). App window and Photoshop script NOT run.

## 0.07.33

- Disc whose small pixel print is read as noise by the text recognition (Дискотека Авария - Небо, no logo): when the text reading says the disc is within `DISC_NEAR_UPRIGHT` (3 degrees) of level, the angle now comes from the straight print itself (`refineDiscAngle` from 0) instead of the recognised angle. That disc was turned the wrong way (-0.9 instead of +1.0); now 0.1 degree off. Corpus: no crop box changed; regression 27/28 (same known 2019-04-11-0010 difference). App window and Photoshop script NOT run.

## 0.07.32
- Skew: a picture whose print lies level but whose left and right sides both lean (thin white-lid strips that widen) is now sheared upright (only when the old edge logic found nothing).
- Discs: the Compact Disc logo drawn in outline is recognised as well as the solid one (a wrong -92 degree turn from the print around the hole is gone).

## 0.07.31
- Same as 0.07.30 (a spread whose print is level is not turned twice; only its thin border lines are cut). 0.07.30 as first installed left such a picture completely unchanged.

## 0.07.30
- Spread levelled only (Crop off): when the two page turns only undo the whole picture's turn, the picture is not turned at all (no blank corners cut from real artwork); only the pages' thin border lines are cut.

## 0.07.29
- A white strip crossed by the sheet's fold or torn edge, with a ragged end, is the sheet's own margin and is not cut (the top margin of a flattened booklet spread).
- Discs: a faint soft shadow no longer counts as the disc's edge, so the crop hugs the rim (small safety margin kept); a disc's picture is now square, centred on the disc.
- Spreads: the fold alignment moves a page only if the print right beside the fold meets better afterwards (text-line rhythm alone no longer moves a page and breaks the common part).
- With only Auto-level and Crop gaps on, a turned picture loses its blank corners.
- Known: the thin bottom lid strip of a curved spread is still cut at its widest, a few pixels more than its typical width.

## Test status
- Engine regression on the author's private scan set: 27 of 28 unchanged; one disc crops tighter with its whole rim (awaiting the author's approval).
- `--analyze` run on the three scans that showed the dark-artwork crop: nothing cut from them.
- Application window and Photoshop script for 0.07.32: NOT RUN.
