# Auto Crop Bars v0.05.01 - Under construction
# Removes phone/app UI (status bars, app headers, nav bars, story backgrounds, frame margins) around a photo.
# Also straightens tilted scans and trims bright edge lines.
# Double-click on Windows. Missing packages install automatically on first start.
from __future__ import annotations

import base64
import concurrent.futures
import datetime as dt
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import traceback
import urllib.request
import uuid
from pathlib import Path

VERSION = "0.07.70"
PRODUCT = "Auto Crop Bars"
OUTPUT_SUFFIX = "_Cropped"       # C:\Scans -> C:\Scans_Cropped
LEVEL_SUFFIX = "_Leveled"        # when Crop is off
SPLIT_SUFFIX = "_Split"          # when only Split is on
RESULT_SUFFIXES = (OUTPUT_SUFFIX, LEVEL_SUFFIX, SPLIT_SUFFIX)
SUPPORTED_EXTENSIONS = {".jpg", ".jpeg", ".jpe", ".png", ".webp", ".bmp", ".tif", ".tiff"}
REQUIRED_PACKAGES = {"numpy": "numpy", "cv2": "opencv-python-headless", "PIL": "Pillow", "PySide6": "PySide6"}


def findAutoCropBarsDataFolder():
    return Path.home() / "Documents" / "Karpuzikov Tools" / PRODUCT


def createAutoCropBarsLogPath(operation):
    folder = findAutoCropBarsDataFolder() / "logs"
    folder.mkdir(parents=True, exist_ok=True)
    stamp = dt.datetime.now().strftime("%Y-%m-%d-%H-%M-%S")
    return folder / f"{operation}-{stamp}-{uuid.uuid4().hex[:8]}.log"


def installMissingAutoCropBarsPackages():
    missing = [package for module, package in REQUIRED_PACKAGES.items() if importlib.util.find_spec(module) is None]
    if not missing:
        return
    # shortcut: installs silently with no progress window; add a splash if first start feels frozen.
    logPath = createAutoCropBarsLogPath("dependencies")
    with logPath.open("w", encoding="utf-8") as logFile:
        result = subprocess.run([sys.executable, "-m", "pip", "install", "--disable-pip-version-check", *missing],
                                stdout=logFile, stderr=subprocess.STDOUT,
                                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    if result.returncode != 0:
        raise RuntimeError(f"Could not install {', '.join(missing)}. Details: {logPath}")
    importlib.invalidate_caches()


installMissingAutoCropBarsPackages()

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image, ImageDraw, ImageFont, ImageOps  # noqa: E402
from PIL import JpegImagePlugin

Image.MAX_IMAGE_PIXELS = None

# ---------------------------------------------------------------- GPU
# Same idea as ArchiveMedia: detect the GPU, benchmark it against the CPU once, keep the result until the
# hardware, driver, OpenCV or script version changes, and use whichever is faster. Only the rotation can
# run on the GPU (OpenCL, any vendor). AUTOCROPBARS_REBENCHMARK=1 forces a new benchmark.

BENCHMARK_SIDE = 3000
useGpu = False


def benchmarkWarp():
    """Milliseconds for one rotation on each device, plus what starting the GPU costs a new process."""
    image = np.random.default_rng(0).integers(0, 256, (BENCHMARK_SIDE, BENCHMARK_SIDE, 3), np.uint8)
    matrix = cv2.getRotationMatrix2D((BENCHMARK_SIDE / 2, BENCHMARK_SIDE / 2), 0.7, 1)

    def measure(onGpu):
        started = time.perf_counter()
        result = cv2.warpAffine(cv2.UMat(image) if onGpu else image, matrix, image.shape[1::-1], flags=cv2.INTER_CUBIC)
        if onGpu:
            result.get()
        return (time.perf_counter() - started) * 1000

    first = measure(True)
    gpu, cpu = min(measure(True) for _ in range(5)), min(measure(False) for _ in range(5))
    return {"cpu": round(cpu, 1), "gpu": round(gpu, 1), "start": round(max(0.0, first - gpu), 1)}


def chooseWarpDevice(imageCount):
    """Sets useGpu for a run of imageCount images and returns one line saying what was chosen and why."""
    global useGpu
    useGpu = False
    try:
        cv2.ocl.setUseOpenCL(True)
        device = cv2.ocl.Device_getDefault() if cv2.ocl.haveOpenCL() else None
        if device is None or not device.type() & cv2.ocl.Device_TYPE_GPU:
            return "No usable GPU found: using CPU"
        key = f"{device.name()}|{device.driverVersion()}|{cv2.__version__}|{VERSION}"
        path = findAutoCropBarsDataFolder() / "benchmark.json"
        try:
            saved = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            saved = {}
        if saved.get("key") != key or os.environ.get("AUTOCROPBARS_REBENCHMARK") == "1":
            saved = {"key": key, **benchmarkWarp()}
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(saved), encoding="utf-8")
        useGpu = (saved["cpu"] - saved["gpu"]) * imageCount > saved["start"]  # must repay the GPU start-up
        return (f"{device.name()}: rotation {saved['gpu']} ms, CPU {saved['cpu']} ms, GPU start {saved['start']} ms"
                f" -> using {'GPU' if useGpu else 'CPU'} for {imageCount} image(s)")
    except Exception as error:  # a broken driver must never stop the cropping
        return f"GPU unusable ({error}): using CPU"


def warpImage(image, matrix, size, border):
    checkStop()
    global useGpu
    if useGpu:
        try:
            return cv2.warpAffine(cv2.UMat(np.ascontiguousarray(image)), matrix, size, flags=cv2.INTER_CUBIC,
                                  borderValue=border).get()
        except cv2.error:
            useGpu = False
    return cv2.warpAffine(image, matrix, size, flags=cv2.INTER_CUBIC, borderValue=border)


# ---------------------------------------------------------------- detection
# Idea: walk inward from each edge. UI lines (bars) are flat; the photo is not.
# The crop goes on the last straight full-width seam before the photo starts.

UNIFORM_TOLERANCE = 4           # max channel distance from the line's median colour
UI_LINE_MIN_UNIFORM_FRACTION = 0.75
SEAM_MIN_COVERAGE = 0.45        # fraction of the line that must change across a seam
SEAM_MIN_STEP = 8
PHOTO_WINDOW_FRACTION = 0.03    # window used to decide "we've hit the photo"
PHOTO_WINDOW_NON_UI_SHARE = 0.8
GENERATED_BACKGROUND_MAX_NOISE = 0.4
REPEAT_TOLERANCE = 2
REPEAT_MIN_FRACTION = 0.9
BAR_MIN_UI_LINE_SHARE = 0.5      # status bars/headers hold text, so half the lines may be busy
TILT_MAX_DEGREES = 5
TILT_EDGE_CONTRAST = 40
TILT_MIN_GAIN = 1.02             # edges must line up this much better than unrotated
LINE_THRESHOLD = 6               # brightness above the surroundings that reads as a line
LINE_MAX_DEPTH = 40
LINE_GAP = 4
LINE_PARTS = 4                   # pieces per edge, to catch partial or slanted lines
THIN_LINE_MAX = 8                # a brighter band wider than this is part of the item (case edge, design)
LINE_EVEN = 40                   # how much a thin line's brightness may differ along its side
THIN_LINE_SHARE = 0.3            # share of a side that must show it
THIN_LINE_MIN_LEVEL = 100        # and a dim one does not read as a white line
TILT_MIN_APPLIED = 0.05          # 0.08 degrees still shows across a booklet spread
PAPER_MIN_BRIGHTNESS = 215       # scanner lid / paper: bright and nearly colourless
PAPER_MAX_COLOR_SPREAD = 25
PAPER_TOLERANCE = 18             # difference from the paper colour that counts as artwork


def measureLineUniformity(rgbLines):
    """rgbLines: (lines, pixels, 3). Fraction of each line close to its own median colour."""
    median = np.median(rgbLines, axis=1, keepdims=True)
    return (np.abs(rgbLines - median).max(2) < UNIFORM_TOLERANCE).mean(1)


def measureSimilarityToPreviousLine(rgbLines):
    """Fraction of each line equal to the line before it. Side margins of story cards are vertical
    gradients, so they are not uniform along a column but every column repeats its neighbour."""
    similarity = (np.abs(rgbLines[1:] - rgbLines[:-1]).max(2) < REPEAT_TOLERANCE).mean(1)
    similarity = np.r_[similarity[:1], similarity]
    # Rescale so the shared UI threshold means "at least REPEAT_MIN_FRACTION repeated".
    return similarity * UI_LINE_MIN_UNIFORM_FRACTION / REPEAT_MIN_FRACTION


def measureSeamCoverage(rgbLines, depth=3):
    """Per line: fraction of positions where the mean of `depth` lines before differs from the mean after.
    Averaging keeps weak but straight boundaries (gradient bar -> sky) while ignoring pixel noise."""
    cumulative = np.cumsum(np.concatenate([np.zeros((1,) + rgbLines.shape[1:]), rgbLines]), axis=0)
    count = len(rgbLines)
    boundary = cumulative[depth:count - depth + 1]
    before = (boundary - cumulative[:count - 2 * depth + 1]) / depth
    after = (cumulative[2 * depth:] - boundary) / depth
    coverage = np.zeros(count)
    coverage[depth:count - depth + 1] = (np.abs(after - before).max(2) > SEAM_MIN_STEP).mean(1)
    return coverage


def snapToSharpestBoundary(rgbLines, approximate):
    lo, hi = max(1, approximate - 2), min(len(rgbLines) - 1, approximate + 2)
    steps = [np.abs(rgbLines[k] - rgbLines[k - 1]).max(1).mean() for k in range(lo, hi + 1)]
    return lo + int(np.argmax(steps))


def findBarEnd(rgbLines, maxDepth, measureUiLikeness=measureLineUniformity):
    """Walk inward from line 0; return the last strong seam before the photo starts (0 = no bar)."""
    count = len(rgbLines)
    isUiLine = measureUiLikeness(rgbLines) >= UI_LINE_MIN_UNIFORM_FRACTION
    seamCoverage = measureSeamCoverage(rgbLines)
    window = max(8, int(count * PHOTO_WINDOW_FRACTION))
    nonUiInLastWindow = np.convolve(~isUiLine, np.ones(window))[:count] / window
    seams = []
    photoStart = None
    for line in range(1, min(maxDepth + window, count)):
        # A seam counts only next to a bar (outside it, or right inside a thin frame edge), not inside photo texture.
        if seamCoverage[line] >= SEAM_MIN_COVERAGE and (isUiLine[:line].mean() >= BAR_MIN_UI_LINE_SHARE or isUiLine[line + 1:line + 5].all()):
            seams.append(line)
        if line >= window and nonUiInLastWindow[line] >= PHOTO_WINDOW_NON_UI_SHARE:
            # The photo fills >= 80% of the window, so it began within the window's first 20%.
            latestPhotoStart = line - window + 1 + round(window * (1 - PHOTO_WINDOW_NON_UI_SHARE)) + 3
            seams = [seam for seam in seams if seam <= latestPhotoStart]
            recentNonUi = ~isUiLine[line - window + 1:line + 1]
            photoStart = line - window + 1 + next(
                k for k in range(window) if recentNonUi[k] and recentNonUi[k:].mean() >= PHOTO_WINDOW_NON_UI_SHARE)
            break
    barEnd = max([seam for seam in seams if seam <= maxDepth], default=0)
    if barEnd and photoStart and photoStart - barEnd >= 5 and photoStart <= maxDepth:
        # A computer-drawn background (story card) can touch a dark/tilted photo with no clean seam.
        # Natural sky/walls are never this noise-free, so only then cut where the photo begins.
        gap = rgbLines[barEnd + 2:photoStart]
        if measureUiLikeness is measureSimilarityToPreviousLine:
            gapNoise = np.abs(gap[1:] - gap[:-1]).max(2).mean()
        else:
            gapNoise = np.abs(gap - np.median(gap, axis=1, keepdims=True)).max(2).mean()
        if gapNoise < GENERATED_BACKGROUND_MAX_NOISE:
            return photoStart
    return snapToSharpestBoundary(rgbLines, barEnd) if barEnd else 0


EMBED_BUSY = 6                    # a pixel differing this much from its neighbours holds something
EMBED_GAP = 4                     # flat lines that end one block of a screen and start the next
EMBED_MIN_AREA = 0.12             # of the screen: a smaller picture is an icon or an avatar


def longestBlock(flags):
    """(start, end) of the longest run of set flags, gaps up to EMBED_GAP bridged."""
    best, start, last = (0, 0), None, 0
    for index in np.flatnonzero(flags):
        if start is None or index - last > EMBED_GAP:
            start = index
        last = index
        if last + 1 - start > best[1] - best[0]:
            best = (int(start), int(last) + 1)
    return best


def findEmbeddedPhoto(rgb):
    """(left, top, right, bottom) of the photo set into a screenshot's flat interface, or None. The screen is
    split at its empty rows and columns down to its largest block, which counts only when each of its sides is
    a straight edge against flat interface, with more interface above or below it."""
    checkStop()
    height, width = rgb.shape[:2]
    kernel = np.ones((3, 3), np.uint8)
    busy = (cv2.dilate(rgb, kernel).astype(np.int16) - cv2.erode(rgb, kernel)).max(2) > EMBED_BUSY
    left, top, right, bottom = 0, 0, width, height
    for _ in range(6):
        before = left, top, right, bottom
        rim = (right - left) // 20
        start, end = longestBlock(busy[top:bottom, left + rim:right - rim].mean(1) > 0.01)
        top, bottom = top + start, top + end
        rim = (bottom - top) // 20
        start, end = longestBlock(busy[top + rim:bottom - rim, left:right].mean(0) > 0.01)
        left, right = left + start, left + end
        if before == (left, top, right, bottom):
            break
    if (right - left) * (bottom - top) < EMBED_MIN_AREA * width * height or (left, top, right, bottom) == (0, 0, width, height):
        return None
    picture = rgb.astype(np.int16)
    views = (picture, picture[::-1], picture.transpose(1, 0, 2), picture.transpose(1, 0, 2)[::-1])
    depths = [top, height - bottom, left, width - right]
    spans = ((left, right), (left, right), (top, bottom), (top, bottom))
    for side, (view, (start, end)) in enumerate(zip(views, spans)):
        depth = depths[side]
        if depth <= 2:  # the picture runs off the screen here
            depths[side] = 0
            continue
        margin = (end - start) // 20  # rounded corners
        lines = view[:, start + margin:end - margin]
        if depth + 17 >= len(lines):
            return None
        steps = [(np.abs(lines[k] - lines[k - 1]).max(1) > EMBED_BUSY).mean() for k in range(depth - 2, depth + 15)]
        strong = [index for index, value in enumerate(steps) if value >= 0.75]
        if not strong:
            return None
        edge = strong[0]
        for later in strong[1:]:  # a frame line in front of the picture: go on past it, but not into the picture
            line = lines[depth - 2 + edge]
            if later - edge <= 2 and (np.abs(line[1:] - line[:-1]).max(1) <= EMBED_BUSY).mean() >= 0.97:
                edge = later
        k = depth - 2 + edge
        outside = lines[k - 1]
        if (np.abs(outside[1:] - outside[:-1]).max(1) <= EMBED_BUSY).mean() < 0.9:
            return None  # no flat interface against this side
        # half picture, half interface: the line where the two were blended goes with the interface
        here = np.abs(lines[k] - lines[k + 1]).mean()
        if here > 10 and here > 3 * np.abs(lines[k + 1] - lines[k + 2]).mean():
            k += 1
        depths[side] = k
    if not depths[0] and not depths[1]:  # a screenshot has its interface above or below the picture
        return None
    left, top, right, bottom = depths[2], depths[0], width - depths[3], height - depths[1]
    around = np.ones((height, width), bool)
    around[top:bottom, left:right] = False
    # something to be seen around it, yet mostly flat: an interface, not more of a photograph
    return (left, top, right, bottom) if 0.005 <= busy[around].mean() <= 0.4 else None


def detectPhotoBox(rgb):
    """rgb: HxWx3 uint8. Returns (left, top, right, bottom) of the photo inside screenshot UI."""
    checkStop()
    image = cv2.GaussianBlur(rgb, (3, 3), 0).astype(np.int16)
    height, width = image.shape[:2]
    top = findBarEnd(image, height // 2)
    bottom = height - findBarEnd(image[::-1], height // 2)
    columns = image[top:bottom].transpose(1, 0, 2)
    left = findBarEnd(columns, int(width * 0.15), measureSimilarityToPreviousLine)
    right = width - findBarEnd(columns[::-1], int(width * 0.15), measureSimilarityToPreviousLine)
    return left, top, right, bottom


def measureTilt(rgb):
    """Degrees of tilt (positive = clockwise): the angle at which straight edges line up best."""
    checkStop()
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    if gray.shape[1] > 1500:
        gray = cv2.resize(gray, (1500, round(gray.shape[0] * 1500 / gray.shape[1])), interpolation=cv2.INTER_AREA)
    gray = gray.astype(np.int16)
    gy = np.abs(gray[2:, 1:-1] - gray[:-2, 1:-1])
    gx = np.abs(gray[1:-1, 2:] - gray[1:-1, :-2])
    acrossY, acrossX = np.nonzero((gy > TILT_EDGE_CONTRAST) & (gy > gx * 2))
    downY, downX = np.nonzero((gx > TILT_EDGE_CONTRAST) & (gx > gy * 2))

    def sharpness(angle):
        checkStop()
        slope = np.tan(np.radians(angle))
        total = 0.0
        for lines in (acrossY - acrossX * slope, downX + downY * slope):
            if len(lines):
                bins = np.round(lines - lines.min()).astype(np.int64)
                total += float((np.bincount(bins).astype(np.float64) ** 2).sum())
        return total

    best = max(np.arange(-TILT_MAX_DEGREES, TILT_MAX_DEGREES + 0.1, 0.2), key=sharpness)
    best = max(np.arange(best - 0.2, best + 0.21, 0.02), key=sharpness)
    if abs(best) < 0.04 or sharpness(best) < sharpness(0) * TILT_MIN_GAIN:
        return 0.0
    return round(float(best), 2)


def measureFineTilt(rgb):
    """(turn, skew) for a tilt too slight for measureTilt's small copy, told by long level lines at full size;
    (0.0, 0.0) unless they line up far better turned. The uprights are read once the picture is level."""
    checkStop()
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)

    def best(gray, upright):
        g = gray.astype(np.int16)
        gy = np.abs(g[2:, 1:-1] - g[:-2, 1:-1])
        gx = np.abs(g[1:-1, 2:] - g[1:-1, :-2])
        across, along = (gx, gy) if upright else (gy, gx)
        y, x = np.nonzero((across > TILT_EDGE_CONTRAST) & (across > along * 2))
        if len(y) < 1000:
            return 0.0, 1.0

        def sharpness(angle):
            checkStop()
            slope = np.tan(np.radians(angle))
            lines = x + y * slope if upright else y - x * slope
            return float((np.bincount(np.round(lines - lines.min()).astype(np.int64)).astype(np.float64) ** 2).sum())

        angles = np.arange(-1.0, 1.001, 0.02)
        values = [sharpness(angle) for angle in angles]
        found = int(np.argmax(values))
        return float(angles[found]), values[found] / sharpness(0)

    level, gain = best(gray, False)
    if abs(level) < FINE_TILT_MIN - 0.001:  # the steps are floats: 0.1 must pass
        return 0.0, 0.0
    if gain < FINE_TILT_GAIN:
        # weaker lines still tell a plain turn when the uprights, measured by themselves, say the same
        upright, other = best(gray, True)
        if min(gain, other) < TILT_MIN_GAIN or abs(upright - level) > 0.1 or abs(level + upright) / 2 < FINE_TILT_MIN - 0.001:
            return 0.0, 0.0
        level = (level + upright) / 2
    matrix = cv2.getRotationMatrix2D((gray.shape[1] / 2, gray.shape[0] / 2), level, 1)
    turned = cv2.warpAffine(gray, matrix, gray.shape[::-1], flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
    skew, gain = best(turned, True)
    if gain < FINE_TILT_GAIN or not EDGE_MIN_SKEW <= abs(skew) < EDGE_MAX_SKEW:
        skew = 0.0
    return round(level, 2), round(skew, 2)


FINE_TILT_GAIN = 1.3
INK_CONTRAST = 60       # how far a printed shape differs from the colour around it
INK_GAIN = 1.5          # how much sharper the rows of print must get, turned, to trust them alone
INK_DISC_GAIN = 2.0


def printMask(rgb):
    """Where the printed shapes are. The dots of the print screen are blurred away first: on a fine scan they
    drown every edge measurement."""
    soft = cv2.GaussianBlur(rgb, (0, 0), 2.0)
    small = cv2.resize(soft, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA)
    back = cv2.resize(cv2.medianBlur(small, 31), (rgb.shape[1], rgb.shape[0]))
    return cv2.absdiff(soft, back).max(2) > INK_CONTRAST


def rowTilt(mask, reach):
    """(degrees, gain) of the turn, within reach, that packs the printed shapes into the sharpest rows."""
    y, x = np.nonzero(mask)
    if len(y) < 2000:
        return 0.0, 1.0

    def sharpness(angle):
        checkStop()
        lines = y - x * np.tan(np.radians(angle))
        counts = np.bincount(np.round(lines - lines.min()).astype(np.int64)).astype(np.float64)
        return float((np.diff(counts) ** 2).sum())

    rough = max(np.arange(-reach, reach + 0.001, 0.1), key=sharpness)
    found = max(np.arange(rough - 0.1, rough + 0.101, 0.02), key=sharpness)
    return round(float(found), 2), sharpness(found) / max(sharpness(0.0), 1.0)


class Balanced(float):
    """A turn read from the paper's edge: the picture is turned as it is, nothing taken off first."""


SLIVER_DEEPEST = 15     # px: the paper's edge lies no deeper than this on a scan that hardly shows the lid
SLIVER_SHARE = 0.75     # of the top side: that much of it must lie on one straight edge


def measurePaperSliver(rgb):
    """Degrees to turn so the top edge of the paper is level, where only a sliver of lid shows above it and no
    side shows more; None for any other picture."""
    checkStop()
    slope = None
    for index, side in enumerate(fourSides(rgb)):
        band = side[:40, :, :3].astype(np.int16)
        lid = ((band.min(2) > 225) & (band.max(2) - band.min(2) < 25)) | (band.max(2) < 90)
        depth = np.argmin(np.vstack([lid, np.zeros((1, lid.shape[1]), bool)]), axis=0).astype(np.float64)
        if np.median(depth) > SLIVER_DEEPEST:  # dark print at a border runs deep on a part of it only
            return None
        if index:
            continue
        x = np.arange(len(depth))
        keep = depth > 0
        for _ in range(8):
            if keep.sum() < 2:
                return None
            fit = np.polyfit(x[keep], depth[keep], 1)
            off = depth - np.polyval(fit, x)
            keep = np.abs(off) < max(1.0, 2 * off[keep].std())
        if keep.mean() < SLIVER_SHARE:
            return None
        slope = float(fit[0])
        STOP_LOCAL.paperEdge = 0, float(fit[1]), len(depth), float(fit[1]) + slope * len(depth)
    lid = findBackground(rgb)  # a grey lid passes the test above, however wide it is
    if lid and max(sideCut(side, lid) for side in fourSides(rgb)) > NARROW_LID:
        return None
    return float(np.degrees(np.arctan(slope)))


TIGHT_REACH = 48        # px searched from a border for the straight line where lid ends
TIGHT_DEEPEST = 16      # px: a scan with more lid than this on a side is not a tight one
TIGHT_PARTS = 60
TIGHT_SHOWN = 12        # of those places that must show the line: fewer are print
TIGHT_MIN_TURN = 0.1    # degrees
FRINGE_STEP = 25         # brightness or colour that sets the paper's soft edge apart from the print behind it


def fitLid(seen, where, along):
    """(depth at along, slant in degrees, mean error) of the straight line nearest to the depths seen at where;
    it may run out of the picture."""
    best = None
    for slant in np.arange(-1, 1.001, 0.02):
        slope = np.tan(np.radians(slant))
        offsets = seen - slope * where
        errors = np.minimum(np.abs(seen - np.maximum(0, offsets[:, None] + slope * where)), 4).mean(1)
        pick = int(errors.argmin())
        if best is None or errors[pick] + 0.002 * abs(slant) < best[0]:
            best = errors[pick] + 0.002 * abs(slant), slant, float(errors[pick]), slope, offsets[pick]
    _, slant, error, slope, offset = best
    return np.maximum(0, offset + slope * along), slant, error


FAINT_STEP = 25         # how much paler than the print behind it a dim lid must be
FAINT_COLOUR = 45       # the most colour a dim lid takes on from the print beside it


def faintLine(side):
    """lidLine for a lid too dim or tinted to pass for white: a pale, nearly colourless strip on coloured print,
    along one straight line. None without one."""
    band = side[:30, :, :3].astype(np.float32)
    if len(band) < 30:
        return None
    rows = np.stack([np.median(part, axis=1) for part in np.array_split(band, TIGHT_PARTS, axis=1)])
    paler = rows.min(2) - np.median(rows[:, 18:], axis=1).min(1)[:, None]
    lid = paler > FAINT_STEP
    deep = np.argmin(lid, axis=1)
    deep[lid.all(1)] = 30
    if deep.max() > TIGHT_DEEPEST:
        return None
    if (deep > 0).sum() < TIGHT_SHOWN:
        return None
    # a row half as pale as the lid is half a pixel of it: the edge to a fraction of a pixel, however soft it is
    whole = np.percentile(paler[deep > 0, 0], 90)
    depth = (np.clip(paler / whole, 0, 1) * (np.arange(30) < deep[:, None])).sum(1)
    along = (np.arange(TIGHT_PARTS) + 0.5) / TIGHT_PARTS * side.shape[1]
    fitted, slant, error = fitLid(depth, along, along)
    on = (depth > 0) & (np.abs(depth - fitted) <= 1.5)
    under = fitted > 1
    if (on.sum() < TIGHT_SHOWN or fitted.max() < EDGE_LINE_DEEP or error > 1 or abs(slant) >= 0.9
            or on[under].mean() < 0.85 or np.median(np.ptp(rows[fitted > 2, 0], axis=1)) > FAINT_COLOUR):
        return None
    seen = on & (depth > 0.5)  # where it has run out of the picture it says nothing about the slant
    return np.maximum(0, np.polyval(np.polyfit(along[seen], depth[seen], 1), along)) if seen.sum() >= TIGHT_SHOWN else fitted


HIDDEN_STEP = 50        # how much darker than the pale strip print must be for the strip to show against it


def hiddenLine(side):
    """lidLine for a pale strip, such as the page under a cover, that shows only against the darker print: pale print
    says nothing either way, but nearly all of the darker print must end on one straight line. None without one."""
    band = side[:30, :, :3].astype(np.float32)
    if len(band) < 30:
        return None
    rows = np.stack([np.median(part, axis=1) for part in np.array_split(band, TIGHT_PARTS, axis=1)]).min(2)
    ink, peak = np.median(rows[:, 18:], axis=1), rows[:, :6].max(1)
    told = ink < np.percentile(peak, 75) - HIDDEN_STEP
    if told.sum() < TIGHT_SHOWN:
        return None
    pale = np.clip((rows[told] - ink[told, None]) / np.maximum(peak - ink, HIDDEN_STEP)[told, None], 0, 1)
    last = np.array([seen[-1] if len(seen) else -1 for seen in map(np.flatnonzero, pale > 0.5)])
    # the rows at the edge itself count for as much of a pixel as they are pale
    depth = np.array([place + row[place] + row[place + 1] if place >= 0 else 0.0
                      for place, row in zip(last, np.pad(pale, ((0, 0), (0, 1))))])
    along = (np.arange(TIGHT_PARTS) + 0.5) / TIGHT_PARTS * side.shape[1]
    fitted, slant, _ = fitLid(depth, along[told], along)
    on = (depth > 0) & (np.abs(depth - fitted[told]) <= 1.5)
    if (on.sum() < TIGHT_SHOWN or on.mean() < 0.85 or fitted[told].min() < 1 or fitted.max() < EDGE_LINE_DEEP
            or fitted.max() > TIGHT_DEEPEST or abs(slant) >= 0.9):
        return None
    return np.maximum(0, np.polyval(np.polyfit(along[told][on], depth[on], 1), along))


def lidLine(side):
    """Where the thin lid along a border ends, as its depth in px at TIGHT_PARTS places: a straight line that may
    run out of the picture. None when there is no lid; False when something is there that is no straight line."""
    band = side[:TIGHT_REACH, :, :3].astype(np.int16)
    low, high = band.min(2), band.max(2)
    dark = high < 90
    lid = np.minimum.accumulate(dark, axis=0) | (low > 225) & (high - low < 25)
    along = (np.arange(TIGHT_PARTS) + 0.5) / TIGHT_PARTS * side.shape[1]
    ragged = False
    for mask in (lid, dark):  # the lid with the scanner's dark line on it, or that line alone
        depth = np.where(mask.all(0), TIGHT_REACH, np.argmin(mask, axis=0)).astype(np.float64)
        depth = np.array([np.median(part) for part in np.array_split(depth, TIGHT_PARTS)])
        told = depth < TIGHT_REACH - 2  # deeper is white print
        if told.sum() < TIGHT_PARTS * 0.35 or (depth[told] > 0).sum() < 8:
            continue
        fitted, slant, error = fitLid(depth[told], along[told], along)
        on = (depth[told] > 0) & (np.abs(depth[told] - fitted[told]) <= 1.5)
        # a lid that fades into the paper's shadow ends a pixel or so up and down all along
        straight = error <= max(0.05, 0.15 * fitted.max()) or error <= 1 and on.sum() >= 0.8 * TIGHT_PARTS
        if on.sum() >= TIGHT_SHOWN and fitted.max() >= 0.5 and straight and abs(slant) < 0.9:
            return fitted
        ragged = ragged or on.sum() >= TIGHT_PARTS * 0.5
    faint = faintLine(side)
    if faint is None:
        faint = hiddenLine(side)
    if faint is not None:
        return faint
    if ragged:
        return False
    # the scanner's own line can be brown or grey: a row or two far darker than what follows, all along
    rows = np.stack([np.median(part, axis=1) for part in np.array_split(high[:12].astype(np.float32), TIGHT_PARTS, axis=1)])
    dim = rows < np.median(rows[:, 5:], axis=1)[:, None] - RIM_DARKER
    deep = np.argmin(dim, axis=1)
    if (deep > 0).mean() >= 0.8 and deep.max() <= 4:
        return np.full(TIGHT_PARTS, min(float(np.median(deep)), EDGE_LINE_DEEP - 0.1))  # cut, never levelled by
    return None


RIM_DARKER = 60         # brightness


def tightLines(rgb):
    """lidLine of the top, bottom, left and right of a scan whose item fills it up to a sliver of lid; None for
    any other picture."""
    lines = []
    for side in fourSides(rgb):
        checkStop()
        line = lidLine(side)
        if line is False or line is not None and line.max() > TIGHT_DEEPEST:
            return None
        lines.append(line)
    if all(line is None for line in lines):
        return None
    lid = findBackground(rgb)  # a grey lid is not seen above, however wide it is
    if lid and max(sideCut(side, lid) for side in fourSides(rgb)) > NARROW_LID:
        return None
    return lines


SHADOW_DROP = 15        # brightness or colour


def tightBox(rgb, lines, angle):
    """(width, height, box) of the picture turned by angle: past the corners the turn leaves empty, and past
    the measured lid where that still shows. Nothing else is cut."""
    height, width = rgb.shape[:2]
    fullWidth, fullHeight = straightSize(width, height, angle)
    sin, cos = np.sin(np.radians(angle)), np.cos(np.radians(angle))
    cuts = []
    for index, (side, line) in enumerate(zip(fourSides(rgb), lines)):
        if line is None:
            cuts.append(0)
            continue
        along = (np.arange(TIGHT_PARTS) + 0.5) / TIGHT_PARTS * side.shape[1]
        on = line > 0.5
        columns = np.concatenate([part for part, seen in zip(np.array_split(np.arange(side.shape[1]), TIGHT_PARTS), on) if seen])
        edge = np.round(np.interp(columns, along, line)).astype(int)
        # behind the lid the paper's edge leaves a soft or coloured line a few pixels wide
        rows = np.stack([np.median(side[edge + step, columns, :3], axis=0) for step in range(20)])
        fringe = np.abs(rows - np.median(rows[10:], axis=0)).max(1) > FRINGE_STEP
        soft = 0
        while soft < 4 and fringe[soft]:
            soft += 1
        # the shadow beside the paper: darker than the print behind it nearly all along; print changes only here and there
        strip = np.stack([side[edge + step, columns, :3] for step in range(20)]).astype(np.float32)
        pieces = np.stack([np.median(part, axis=1) for part in np.array_split(strip, min(20, int(on.sum())), axis=1)], 1)
        dark = (pieces[:5] - np.median(pieces[10:], axis=0)).min(2) <= -SHADOW_DROP
        shadow = np.nonzero(dark.mean(1) >= 0.6)[0]
        soft = max(soft, int(shadow.max()) + 1) if len(shadow) else soft
        # the paper's pale cut edge, where darker print shows it
        parts = np.stack([np.median(part, axis=1) for part in np.array_split(strip, min(TIGHT_PARTS, int(on.sum())), axis=1)], 1).min(2)
        ink = np.median(parts[10:], axis=0)
        shown = parts[0] - ink > HIDDEN_STEP
        if shown.sum() >= TIGHT_PARTS * 0.1:
            half = (parts[:5, shown] - ink[shown] > (parts[0] - ink)[shown] / 2).mean(1) >= 0.8
            soft = max(soft, 5 if half.all() else int(half.argmin()))
        if line.max() <= 1.5:  # the scanner's own dark line, not the edge of paper
            soft = min(soft, 1)
        deep = line[on] + soft
        # the ends of the line, to the corners of the picture
        if on.sum() > 1:
            grow = (deep[-1] - deep[0]) / (along[on][-1] - along[on][0])
            ends = [(0.0, deep[0] - grow * along[0])] if on[0] else []
            ends += [(float(side.shape[1]), deep[-1] + grow * along[0])] if on[-1] else []
        else:
            ends = []
        x = np.concatenate((along[on], [end[0] for end in ends]))
        deep = np.concatenate((deep, [end[1] for end in ends]))
        if index < 2:
            pointX, pointY = x, deep if index == 0 else height - deep
        else:
            pointX, pointY = deep if index == 2 else width - deep, x
        turnedX = (pointX - width / 2) * cos + (pointY - height / 2) * sin + fullWidth / 2
        turnedY = -(pointX - width / 2) * sin + (pointY - height / 2) * cos + fullHeight / 2
        reach = (turnedY, fullHeight - turnedY, turnedX, fullWidth - turnedX)[index].max()
        cuts.append(max(0, int(np.ceil(reach - 0.05))))
        debugNote(f"{('top', 'bottom', 'left', 'right')[index]}: the paper's edge is {soft} px soft")
    debugNote(f"tight scan: lid up to {[0 if line is None else round(float(line.max()), 1) for line in lines]} px; "
              f"cut after the turn (top, bottom, left, right): {cuts} px")
    return fullWidth, fullHeight, (cuts[2], cuts[0], fullWidth - cuts[3], fullHeight - cuts[1])


def edgeTurn(rgb, lines):
    """The turn that lays the paper's own edge level, where it shows along a border: nothing else is asked then, the
    print least of all. The top and the bottom come first, between the two when both show; then the left and the
    right. None without such a line."""
    height, width = rgb.shape[:2]
    leans, shown = [], []
    for index in range(4):
        if index == 2 and leans:
            break
        line = lines[index]
        if line is None or line.max() < EDGE_LINE_DEEP:  # the scanner's own dark line is a pixel deep
            continue
        length, across = (width, height) if index < 2 else (height, width)
        first, last = np.flatnonzero(line > 0.5)[[0, -1]]
        if last - first + 1 < EDGE_LINE_LONG * TIGHT_PARTS:
            debugNote(f"the {SIDE_NAMES[index]} edge of the paper shows at a corner only: not levelled by")
            continue
        x0, x1 = ((place + 0.5) * length / TIGHT_PARTS for place in (first, last))
        y0, y1 = (across - line[place] if index % 2 else line[place] for place in (first, last))
        lean = float(np.degrees(np.arctan((y1 - y0) / (x1 - x0))))
        leans.append(lean if index < 2 else -lean)
        ends = (x0, y0, x1, y1) if index < 2 else (y0, x0, y1, x1)
        shown.append((f"the {SIDE_NAMES[index]} edge of the paper", tuple(float(value) for value in ends)))
    if not leans:
        return None
    turn = sum(leans) / len(leans)
    debugNote(f"the paper's edge shows ({', '.join(name for name, _ in shown)}): it leans "
              f"{' and '.join(f'{lean:.2f}' for lean in leans)}, the print is not asked")
    levelBy(lambda: shown)
    return Balanced(round(turn, 2)) if abs(np.tan(np.radians(turn))) * width >= EDGE_LINE_RISE else 0.0


EDGE_LINE_LONG = 0.25   # of a side: a shorter piece is a worn corner
EDGE_LINE_DEEP = 2      # px of lid outside the paper's edge before it is a line to level by
EDGE_LINE_RISE = 3      # px it must rise from one side of the picture to the other to be worth a turn


def paperMargins(rgb):
    """whiteMargins, on the sides where the lid runs along at least half of the border: a few white pixels of
    print there are no lid."""
    depths = []
    for depth, side in zip(whiteMargins(rgb), fourSides(rgb)):
        first = side[0, :, :3].astype(np.int16)
        lid = ((first.min(1) > 225) & (first.max(1) - first.min(1) < 25)) | (first.max(1) < 90)
        depths.append(depth if lid.mean() >= 0.5 else 0)
    return depths


def lidLeft(rgb):
    """Rows of white lid still showing at the top, bottom, left and right once the picture is turned: a thin
    strip along a good part of a side. Deeper white is print."""
    depths = []
    for side in fourSides(rgb):
        band = side[:40, :, :3].astype(np.int16)
        white = (band.min(2) > PAPER_MIN_BRIGHTNESS) & (band.max(2) - band.min(2) < 15)
        depth = np.argmin(np.vstack([white, np.zeros((1, white.shape[1]), bool)]), axis=0)
        thin = (depth >= 2).mean() >= 0.2 and np.percentile(depth, 98) <= SLIVER_DEEPEST
        depths.append(int(np.ceil(np.percentile(depth, 98))) + 1 if thin else 0)
    # above the top edge of the paper its shadow lies as a dark line: cut the rows that stand out
    rows = cv2.cvtColor(rgb[:24], cv2.COLOR_RGB2GRAY).astype(np.float64).mean(1)
    off = np.abs(rows[:SHADOW_DEEPEST] - np.median(rows[SHADOW_DEEPEST:])) > SHADOW_STEP
    if off[0] or off[1]:
        depths[0] = max(depths[0], int(np.nonzero(off)[0].max()) + 1)
    return depths


SHADOW_DEEPEST = 8      # px
SHADOW_STEP = 5         # how far a row's brightness stands from the rows below it to be the edge's shadow


def paperTurn(rgb, paper):
    """The turn that lays the top edge of the paper level."""
    paperEdge = STOP_LOCAL.paperEdge
    levelBy(lambda: [("the top edge of the paper", paperEdge)])
    debugNote(f"the top edge of the paper leans {paper:.2f}, the print is not asked")
    return Balanced(round(paper, 2)) if abs(np.tan(np.radians(paper))) * rgb.shape[1] >= EDGE_LINE_RISE else 0.0


def measureInkTilt(rgb):
    """The slight turn told by rows of print, or 0.0."""
    mask = printMask(rgb)
    angle, gain = rowTilt(mask, 1.5)
    if abs(angle) < FINE_TILT_MIN - 0.001 or abs(angle) >= 1.45:
        return 0.0
    if gain >= INK_GAIN:
        return angle
    top, sure = rowTilt(mask[:mask.shape[0] // 3], 1.5)  # weaker: the headline must say the same
    return angle if gain >= 1.05 and sure >= 1.2 and abs(top - angle) <= 0.04 else 0.0
FINE_TILT_MIN = 0.1


def paleStrip(side):
    """Depth of a thin white strip along one side (indexed [depth, along, colour]) that ends where strong colour
    begins: paper or lid showing beside a coloured item, too wide for the thin-line trim. 0 when there is none."""
    checkStop()
    if min(side.shape[:2]) < PALE_MAX * 3:
        return 0
    part = side[:PALE_MAX + 4].astype(np.int16)
    low, spread = part.min(2), np.ptp(part, axis=2)
    colour = spread > 100
    depth = np.where(colour.any(0), colour.argmax(0), len(part))
    white = ((low[:3] > 200) & (spread[:3] < 45)).all(0)
    typical = float(np.median(depth))
    if np.mean(white) < 0.9 or not 3 <= typical <= PALE_MAX or np.mean(depth <= PALE_MAX) < 0.95:
        return 0
    return int(np.ceil(np.percentile(depth, 95)))


PALE_MAX = 36


# ---------------------------------------------------------------- edges
# A flatbed scan is the item lying on the lid. From every side of the picture each column is followed
# inwards until the lid ends: the first sharp step (the item's edge and its contact shadow). Those depths
# give the tilt (the straight line most of them lie on) and, once level, where to cut.

WORK_SIDE = 3500             # edges are measured on a copy no longer than this
LID_MIN_BRIGHTNESS = 36
EDGE_EXACT = 7               # rows after the first change searched for the item's actual edge
EDGE_RIM = 0.004             # scanners leave noise and lid lines right at the border
EDGE_STEP = 10               # jump between neighbouring bands that ends the lid
EDGE_STEP_GREY = 30          # grey and dark lids shade and catch shadows of their own
EDGE_DRIFT = 60              # a soft edge: this far from the colour the column started with
EDGE_DRIFT_GREY = 120        # a grey lid shades this much by itself
EDGE_REACH = 0.75            # share of the picture searched from each side
EDGE_FRAME = 0.05            # deepest dark scanner frame along a border
EDGE_FRAME_RUN = 0.02        # lid that must follow it
EDGE_LID_ZONE = 0.08         # share of a side where the lid's own dark lines can lie
EDGE_LID_LINE = 0.012        # and how thin they are
EDGE_SUPPORT = 0.2           # share of a side that must end at one depth before it is cut
EDGE_LINE_SUPPORT = 0.25     # share of a side on one straight line before it sets the tilt
EDGE_TRUSTED_TOP = 0.35      # the top edge alone sets the tilt when this much of it is straight
EDGE_MAX_TILT = 20
EDGE_MIN_SKEW = 0.05
EDGE_MAX_SKEW = 0.8


def fourSides(image):
    """The image seen from top, bottom, left and right: row 0 is the border."""
    turned = image.transpose(1, 0, 2)
    return image, image[::-1], turned, turned[::-1]


def findBackground(rgb):
    """(lowest, highest) colour of the scanner lid around the item, or None when the item fills the picture."""
    starts = []
    for side in fourSides(rgb):
        rim = max(2, round(side.shape[0] * EDGE_RIM))
        starts.append(np.median(side[rim:rim + 4].astype(np.float32), axis=0))
    everywhere = np.concatenate(starts)
    white = (everywhere.min(1) > PAPER_MIN_BRIGHTNESS - 10) & (np.ptp(everywhere, axis=1) < PAPER_MAX_COLOR_SPREAD + 5)
    if white.mean() >= 0.08:
        colour = np.median(everywhere[white], axis=0)
        return colour - 35, colour + 35
    corners = np.concatenate([part for line in starts
                              for part in (line[:len(line) // 12 + 1], line[-len(line) // 12 - 1:])])
    if np.median(corners.max(1)) < LID_MIN_BRIGHTNESS:
        return None  # near black is printed art: even a dark lid reflects more than this
    grey = np.ptp(corners, axis=1) < PAPER_MAX_COLOR_SPREAD
    if grey.mean() >= 0.7:
        low, high = np.percentile(corners[grey], (2, 98), axis=0)
        return low - 30, high + 30
    return None  # a lid is white, grey or black; corners of any one colour are printed art


def lidColour(background):
    return tuple(int(value) for value in np.clip((background[0] + background[1]) / 2, 0, 255))


def removeFrame(band, rows, low, high):
    """Paints over the dark frame a scanner leaves along a border: a short dark stretch with a good run of
    white lid right behind it, seen along most of the side."""
    reach, run = int(rows * EDGE_FRAME), max(8, int(rows * EDGE_FRAME_RUN))
    part = band[:reach + run]
    if len(part) <= run:
        return
    lid = ((part >= low) & (part <= high)).all(2).astype(np.float32)
    share = cv2.boxFilter(lid, -1, (1, run), anchor=(0, 0), borderType=cv2.BORDER_CONSTANT)
    begins = share[:-run] > 0.999
    begins &= np.abs(part[run:] - part[:-run]).max(2) < EDGE_STEP
    first = begins.argmax(0)
    dark = np.maximum.accumulate(part.max(2) < 90, axis=0)
    columns = np.arange(part.shape[1])
    framed = begins.any(0) & dark[first, columns] & (first > 0) & (lid[0] == 0)  # lid at the border: that dark is print
    if framed.mean() < 0.6:
        return
    paint = (np.arange(len(part))[:, None] < first[None]) & framed[None]
    part[paint] = np.broadcast_to(part[first, columns], part.shape)[paint]


def cleanLid(rgb, background):
    """A copy for measuring, without a white lid's own dark frame and lines along the border. Done before
    any turning, while they still run parallel to it."""
    checkStop()
    low, high = background
    if low.min() <= PAPER_MIN_BRIGHTNESS - 50:
        return rgb
    clean = rgb.copy()
    for side in fourSides(clean):
        rows = side.shape[0]
        near = int(rows * EDGE_LID_ZONE)
        band = side[:near].astype(np.float32)
        removeFrame(band, rows, low, high)
        line = np.ones((max(3, int(rows * EDGE_LID_LINE)), 1), np.uint8)
        closed = cv2.morphologyEx(band, cv2.MORPH_CLOSE, line, borderType=cv2.BORDER_REPLICATE)
        dark = (closed - band).max(2) > 80
        band[dark] = closed[dark]
        side[:near] = band.astype(np.uint8)
    return clean


def edgeDepths(side, background, exact=EDGE_EXACT):
    """Rows of lid above the item in every column: 0 where the item reaches the border, nan where
    no edge was met."""
    checkStop()
    low, high = background
    white = low.min() > PAPER_MIN_BRIGHTNESS - 50
    # a white lid is already cleaned, so the search starts right at the border and sees even a thin sliver
    rim = 2 if white else max(2, round(side.shape[0] * EDGE_RIM))
    band = side[rim:rim + int(side.shape[0] * EDGE_REACH)].astype(np.float32)
    band = cv2.blur(band, (5, 1))
    start = np.median(band[:4], axis=0)
    onLid = ((start >= low) & (start <= high)).all(1)
    ahead = cv2.boxFilter(band, -1, (1, 4), anchor=(0, 0), borderType=cv2.BORDER_REPLICATE)
    step = np.zeros(band.shape[:2], np.float32)
    step[4:] = np.abs(ahead[4:] - ahead[:-4]).max(2)
    hit = (step > (EDGE_STEP if white else EDGE_STEP_GREY)) | (np.abs(band - start).max(2) > (EDGE_DRIFT if white else EDGE_DRIFT_GREY))
    found = hit.any(0)
    first = hit.argmax(0)
    near = np.clip(first[None] + np.arange(exact)[:, None], 0, len(band) - 1)
    jump = np.zeros(band.shape[:2], np.float32)
    jump[1:] = np.abs(np.diff(band, axis=0)).max(2)
    exact = near[jump[near, np.arange(band.shape[1])].argmax(0), np.arange(band.shape[1])]
    depth = np.where(found, exact + rim, np.nan)
    depth[~onLid] = 0.0
    return depth


def fitSideLine(depth, rows, floor=None):
    """(slope, columns on it) of the straight item edge among a side's depths. floor: the least depth that
    counts as an edge, rather than the scanner's own rim."""
    checkStop()
    x = np.nonzero(depth > (rows * EDGE_RIM + 1 if floor is None else floor))[0].astype(np.float64)
    if len(x) < EDGE_LINE_SUPPORT * len(depth):
        return None
    y = depth[x.astype(int)]
    pairs = np.random.default_rng(0).integers(0, len(x), (600, 2))
    run = x[pairs[:, 1]] - x[pairs[:, 0]]
    wide = np.abs(run) > len(depth) * 0.1
    pairs, run = pairs[wide], run[wide]
    slopes = (y[pairs[:, 1]] - y[pairs[:, 0]]) / run
    level = np.abs(slopes) < np.tan(np.radians(EDGE_MAX_TILT))
    pairs, slopes = pairs[level], slopes[level]
    if not len(slopes):
        return None
    offsets = y[pairs[:, 0]] - slopes * x[pairs[:, 0]]
    counts = (np.abs(y[None] - slopes[:, None] * x[None] - offsets[:, None]) <= 2.5).sum(1)
    best = int(counts.argmax())
    keep = np.abs(y - slopes[best] * x - offsets[best]) <= 2.5
    if keep.sum() < EDGE_LINE_SUPPORT * len(depth):
        return None
    for limit in (2.0, 1.5):
        slope, offset = np.polyfit(x[keep], y[keep], 1)
        keep = np.abs(y - slope * x - offset) <= limit
        if keep.sum() < 2:
            return None
    return float(slope), int(keep.sum())


PRINT_BEYOND = 0.1           # share of a side
EDGE_UNBROKEN = 0.6          # share of an edge's own length that must show it: a row of letters is full of gaps


def printBeyond(depth, rows, slope):
    """Whether the straight line at slope among a side's depths lies inside the artwork: print beyond it runs right
    to the border, where an item's own edge would have nothing but lid; or it is a row of letters, gaps between them."""
    x = np.arange(len(depth))
    deep = np.nan_to_num(depth)
    offsets = np.sort((deep - slope * x)[deep > rows * EDGE_RIM + 1])
    reach = max(2, len(offsets) // 4)
    tight = int((offsets[reach:] - offsets[:-reach]).argmin()) if len(offsets) > reach else 0
    line = float(np.median(offsets[tight:tight + reach])) + slope * x
    on = np.flatnonzero(np.abs(deep - line) <= 2.5)
    if len(on) > 20:
        first, last = np.percentile(on, (2, 98))
        if len(on) < EDGE_UNBROKEN * (last - first + 1):
            return True
    return bool(np.mean((np.nan_to_num(depth, nan=rows) <= rows * EDGE_RIM + 1) & (line > SCAN_MARGIN + rows * EDGE_RIM)) > PRINT_BEYOND)


def measureTiltFromEdges(rgb, background):
    """(rotation, skew) that makes the item's edges level and upright, or None without straight edges."""
    checkStop()
    lines, runsOff = [], False
    for side, sign in zip(fourSides(rgb), (1, -1, -1, 1)):
        depth = edgeDepths(side, background)
        runsOff = runsOff or np.mean(depth == 0) > 0.6
        fit = fitSideLine(depth, side.shape[0])
        if fit and printBeyond(depth, side.shape[0], fit[0]):
            debugNote(f"{SIDE_NAMES[len(lines)]}: a straight line inside the artwork, not the item's edge")
            fit = None
        lines.append((sign * float(np.degrees(np.arctan(fit[0]))), fit[1] / side.shape[1]) if fit else None)
    found = [line for line in lines if line]
    if runsOff and len(found) == 1 and found[0][1] < EDGE_TRUSTED_TOP:
        return None  # one short line in a picture that runs off the scan is a shape in the artwork

    def agreed(pair):
        found = sorted((line for line in pair if line), key=lambda line: -line[1])
        if not found:
            return None
        near = [line for line in found if abs(line[0] - found[0][0]) < 0.5]
        total = sum(weight for _, weight in near)
        return sum(angle * weight for angle, weight in near) / total, total

    def show(places, angle):
        def find():
            shown = []
            for index in places:
                if lines[index] and abs(lines[index][0] - angle(index)) < 0.5:
                    side = fourSides(rgb)[index]
                    slope = np.tan(np.radians(lines[index][0])) * (1, -1, -1, 1)[index]
                    shown.append((f"the item's {SIDE_NAMES[index]} edge",
                                  sideLine(side, index, np.nan_to_num(edgeDepths(side, background)), slope)))
            return shown
        levelBy(find)

    level, upright = agreed(lines[:2]), agreed(lines[2:])
    if lines[0] and lines[0][1] >= EDGE_TRUSTED_TOP:  # the top edge is the reference when it shows
        level = lines[0]
    if not level and not upright:
        return None
    if level and upright and level[1] < EDGE_TRUSTED_TOP and upright[1] > 2 * level[1]:
        show((2, 3), lambda index: upright[0])
        return upright[0], 0.0
    if not level or not upright:
        show((0, 1) if level else (2, 3), lambda index: (level or upright)[0])
        return (level or upright)[0], 0.0
    skew = upright[0] - level[0]
    skewed = EDGE_MIN_SKEW <= abs(skew) < EDGE_MAX_SKEW
    show(((0,) if level is lines[0] else (0, 1)) + ((2, 3) if skewed else ()),
         lambda index: (level if index < 2 else upright)[0])
    return level[0], skew if EDGE_MIN_SKEW <= abs(skew) < EDGE_MAX_SKEW else 0.0


CREASE_CONTRAST = 12         # a crease is this much darker than the blank paper around it
CREASE_SHARE = 0.6           # of the strip's depth: a line that crosses it
CREASE_MAX_AGREE = 0.6       # a lid ends at one straight edge: a line across a strip with a ragged end is the sheet's own


def crossedByCrease(side, cut):
    """Whether a faint line crosses the blank strip above cut and goes on into the item: a fold or a torn
    edge of the sheet. A scanner lid has no such line, so the strip is the sheet's own white margin."""
    top = max(2, round(side.shape[0] * EDGE_RIM))
    if cut < 20 or cut + 12 >= side.shape[0]:
        return False
    gray = cv2.cvtColor(side[:min(side.shape[0], cut + 60)], cv2.COLOR_RGB2GRAY).astype(np.int16)
    paper = np.median(gray[top:cut - 3])
    dark = (paper - gray) > CREASE_CONTRAST
    lines = dark[top:cut - 3].mean(0) >= CREASE_SHARE
    return bool(np.any(lines & (dark[cut + 3:].mean(0) >= 0.5)))


def sideCut(side, background):
    """Rows to cut from a levelled side: the outermost depth that a good share of the columns agree on.
    Flaps and lower panels stay; a ragged edge is trimmed to where most of it is."""
    checkStop()
    depth = edgeDepths(side, background)
    values = np.sort(depth[~np.isnan(depth)])
    # a narrow item (a spine) covers little of its short side: then most of the columns that meet an edge
    needed = int(max(0.05 * len(depth), min(EDGE_SUPPORT * len(depth), 0.6 * len(values))))
    if len(values) < max(needed, 2):
        return 0
    slack = max(6.0, 0.008 * side.shape[0])
    ends = np.searchsorted(values, values + slack, side="right")
    enough = np.nonzero(ends - np.arange(len(values)) >= needed)[0]
    if not len(enough):
        return 0
    group = values[enough[0]:ends[enough[0]]]
    cut = float(np.percentile(group, 92))
    touching = np.mean(depth == 0)
    if touching > 0.08:
        # the item reaches this border, so what looks like lid is its own white print -- unless only a corner
        # of it does and the rest ends at one even depth
        inside = depth[depth > 0]
        inside = inside[~np.isnan(inside)]
        if touching >= 0.2 or not len(inside) or np.mean(np.abs(inside - cut) <= max(3, 0.35 * cut)) < 0.8:
            return 0
    cut = int(np.ceil(cut)) + 1 if cut > side.shape[0] * EDGE_RIM + 1 else 0
    low, high = background
    inside = side[max(2, round(side.shape[0] * EDGE_RIM)):int(cut * 0.9) - 3]
    if low.min() > PAPER_MIN_BRIGHTNESS - 50 and len(inside) > 8:
        gray = cv2.cvtColor(inside, cv2.COLOR_RGB2GRAY).astype(np.int16)
        # A white lid is blank and ends at one straight edge. Print all over the strip, or some print in a
        # strip whose columns do not agree where it ends, means it is the item's own white page.
        printed = ((np.median(gray) - gray) > 40).any(0).mean()
        agree = np.mean(np.abs(values - cut) <= max(6.0, 0.008 * side.shape[0]))
        if printed > 0.2 or (printed > 0.02 and agree < 0.7):
            return 0
        debugNote(f"white strip {cut} px: {agree:.0%} of its columns end at the same depth")
        if agree < CREASE_MAX_AGREE and crossedByCrease(side, cut):
            debugNote(f"a line crosses the {cut} px white strip and goes on into the print: it is the sheet's margin")
            return 0
    return cut


NARROW_LID = 40      # px: when no side has a wider strip, a thin one must be as white as a lid; cream is the paper's margin
LID_WHITE = 252.5    # brightness of a scanner lid's white (paper margins are 240-250)


def paperShadow(side, background):
    """Whether the paper's edge casts a shadow line along the strip: darker than the item behind it. A margin
    printed on the item meets its print with no such line, so the white outside a shadow is the lid's."""
    depth = edgeDepths(side, background)
    along = np.flatnonzero(depth >= 4)  # False where there is no depth
    if len(along) < side.shape[1] * 0.2:
        return False
    rows = depth[along].astype(int) + np.arange(-3, 14)[:, None]
    gray = cv2.cvtColor(side, cv2.COLOR_RGB2GRAY).astype(np.int16)
    around = gray[np.clip(rows, 0, side.shape[0] - 1), along]
    return float(np.mean(np.median(around[10:], axis=0) - around[:8].min(0) > 20)) > 0.6


LID_SHADING = 20      # levels of brightness across a strip


def stripIsPaper(rows):
    """True when a thin strip is not white like a scanner lid but cream like the item's own margin."""
    if not len(rows):
        return False
    gray = cv2.cvtColor(rows, cv2.COLOR_RGB2GRAY) if rows.ndim == 3 else rows
    # a margin is one tone; a strip that shades off towards the item is lid in the shadow of its edge
    if len(gray) >= 8 and np.ptp(np.median(gray, axis=1)) >= LID_SHADING:
        return False
    return float(np.median(gray)) < LID_WHITE


LID_EDGE_SHARE = 0.8         # of a cut's length: where a dark or grey lid plainly meets the item


def lidEdgeShare(side, background, cut, first, last):
    """Share of the columns first:last along which the cut lies on the item's edge: blank lid just outside it
    and something else just inside. side is indexed [depth, along the side]. Black print has the same black
    on both sides of whatever line was taken for an edge."""
    if cut < 8 or cut + 14 >= side.shape[0] or last - first < 9:
        return 1.0  # too thin a strip to tell, and too thin to lose anything
    # the edge of an item is never quite level: each column is read where its own edge lies, near the cut
    depth = edgeDepths(side, background)[first:last]
    near = np.abs(depth - cut) <= max(16, round(side.shape[0] * 0.012))  # False where there is no depth
    rows = np.where(near, depth, cut).astype(int)
    columns = np.arange(first, last)
    outside, inside = (cv2.blur(side[np.clip(rows[None] + offsets[:, None], 0, side.shape[0] - 1), columns]
                                .astype(np.float32), (9, 1))
                       for offsets in (np.arange(-14, -3), np.arange(3, 14)))
    flat = (np.percentile(outside, 90, axis=0) - np.percentile(outside, 10, axis=0)).max(1) < 30
    differs = np.abs(np.median(inside, axis=0) - np.median(outside, axis=0)).max(1) > 18
    return float(np.mean(flat & differs))


def isRealLid(straight, background, cuts):
    """Whether a dark or grey "lid" is one: an item lying on it shows an edge along at least two sides. Black
    printed art that was taken for a lid has the same black on both sides of its "edges". A white lid is told
    from print by sideCut already."""
    checkStop()
    if background[0].min() > PAPER_MIN_BRIGHTNESS - 50 or not any(cuts):
        return True
    rows, columns = straight.shape[:2]
    extents = [(cuts[2], columns - cuts[3])] * 2 + [(cuts[0], rows - cuts[1])] * 2
    shares = [lidEdgeShare(side, background, cut, *extent) if cut else None
              for side, cut, extent in zip(fourSides(straight), cuts, extents)]
    debugNote("item edge along each cut (top, bottom, left, right): "
              + ", ".join("-" if share is None else f"{share:.0%}" for share in shares))
    plain = sum(share is not None and share >= LID_EDGE_SHARE for share in shares)
    return plain >= min(2, sum(map(bool, cuts)))


# ---------------------------------------------------------------- discs
# A CD can lie at any angle and has no straight edge; only its printed text says which way is up.
# Windows' own text recognition reads the disc at every 5 degrees; the readings that agree win.

DISC_EDGE_MIN = 20            # least difference from the background that counts as the disc's edge
DISC_STEP = 5
DISC_NEAR_UPRIGHT = 3.0       # a text reading this close to level is settled by the print's own lines
LOGO_MIN_READS = 5            # turns at which the same word must come out before a logo is believed
PAGE_TILT_KEPT = 1.0          # degrees: a picture with no lid around it is not turned by less than this
SPREAD_DISAGREE = 0.15        # degrees between the two pages of a spread before the one needing less turn wins
SPREAD_MAX_TILT = 2.0         # degrees: a page of a booklet may lie this crooked in a flattened spread
PAGE_ALONE_TILT = 1.0        # degrees: more than this on one page only needs a line along its border to agree
BOOKLET_SHAPE = (1.85, 2.15)  # width to height of two square CD booklet pages side by side
CROP_GAPS = True              # turning a page leaves corners with no picture: cut them off, or leave them white
TEXT_SIDE = 1600             # picture size for finding which way up the print is
TEXT_MIN_LETTERS = 45
TEXT_LEAD = 3                # times the letters read as scanned
DISC_MIN_LETTERS = 20      # letters recognised at one orientation before it is believed
DISC_LABEL_LETTERS = 200  # a printed label: it is never turned around on a weak lead
OCR_SCRIPT = r"""
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]
$null = [Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics,ContentType=WindowsRuntime]
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
function Wait-Op($op, $type) { $t = $asTask.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(); $t.Result }
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
foreach ($file in Get-ChildItem -LiteralPath $env:ACB_OCR_FOLDER -Filter *.png) {
    $f = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($file.FullName)) ([Windows.Storage.StorageFile])
    $stream = Wait-Op ($f.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $decoder = Wait-Op ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $bitmap = Wait-Op ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $r = Wait-Op ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
    $text = ($r.Lines | ForEach-Object { $_.Words } | ForEach-Object { "$($_.Text)@$([int]($_.BoundingRect.X + $_.BoundingRect.Width / 2))" }) -join ' '
    $places = ($r.Lines | ForEach-Object { ($_.Words | ForEach-Object { $b = $_.BoundingRect; "$([int]$b.X),$([int]$b.Y),$([int]$b.Width),$([int]$b.Height)" }) -join ' ' }) -join '|'
    [Console]::Out.WriteLine("$($file.BaseName)`t$($r.TextAngle)`t$([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text)))`t$places")
    $stream.Dispose()
}
"""


class DiscFill(tuple):
    """Background colour of a disc scan: turn it about the centre and keep the scan's own size."""


def findCompactDisc(gray):
    """(x, y, radius) of a CD: a large circle with its centre hole. None for anything else."""
    checkStop()
    height, width = gray.shape
    side = min(height, width)
    filling = max(height, width) <= side * 1.15
    scale = min(1.0, 1000 / side)
    small = cv2.GaussianBlur(cv2.resize(gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA), (5, 5), 0)
    found = cv2.HoughCircles(small, cv2.HOUGH_GRADIENT, 2, small.shape[1], param1=60, param2=30,
                             minRadius=int(min(small.shape) * (0.35 if filling else 0.15)), maxRadius=int(min(small.shape) * 0.52))
    if found is None:
        return None
    x, y, radius = (float(value) for value in found[0][0])
    magnitude = cv2.magnitude(cv2.Sobel(small, cv2.CV_32F, 1, 0), cv2.Sobel(small, cv2.CV_32F, 0, 1))
    magnitude = cv2.dilate(magnitude, np.ones((7, 7), np.uint8))
    turns = np.linspace(0, 2 * np.pi, 360, endpoint=False)

    def support(r):
        xs, ys = np.round(x + r * np.cos(turns)).astype(int), np.round(y + r * np.sin(turns)).astype(int)
        inside = (xs >= 0) & (ys >= 0) & (xs < small.shape[1]) & (ys < small.shape[0])
        return float((magnitude[ys[inside], xs[inside]] > 40).sum()) / len(turns)

    hole = max(support(radius * share) for share in np.arange(0.11, 0.145, 0.005))  # 15 mm of 120 mm
    if support(radius) < (0.5 if filling else 0.75) or hole < 0.6:
        return None
    return x / scale, y / scale, radius / scale


def fitDiscOutline(rgb, disc, background):
    """The disc's real outline: (x, y, radius). The circle finder's is only rough and can cut the rim."""
    checkStop()
    x, y, radius = disc
    height, width = rgb.shape[:2]
    difference = np.abs(cv2.GaussianBlur(rgb, (5, 5), 0).astype(np.int16) - np.array(background, np.int16)).max(2)
    rows, columns = np.ogrid[:height, :width]
    around = difference[np.hypot(columns - x, rows - y) > radius * 1.04]
    noise = np.percentile(around, 75) if len(around) else 0  # white paper is less even than a black lid
    different = difference > min(30, max(DISC_EDGE_MIN, 2 * noise))
    turns = np.linspace(0, 2 * np.pi, 720, endpoint=False)[:, None]
    reach = np.arange(radius * 1.12, radius * 0.93, -1.0)  # from outside inwards
    xs, ys = np.round(x + reach * np.cos(turns)).astype(int), np.round(y + reach * np.sin(turns)).astype(int)
    inside = (xs >= 6) & (ys >= 6) & (xs < width - 6) & (ys < height - 6)  # scanners leave noise at the border
    hits = different[ys.clip(0, height - 1), xs.clip(0, width - 1)] & inside
    solid = hits[:, :-3] & hits[:, 1:-2] & hits[:, 2:-1] & hits[:, 3:]  # not a speck of dust
    rays = np.nonzero(solid.any(1) & ~solid[:, 0])[0]
    if len(rays) < 180:
        return disc
    first = solid[rays].argmax(1)
    points = np.stack((xs[rays, first], ys[rays, first]), axis=1).astype(np.float64)
    def circle(chosen):
        system = np.column_stack((2 * chosen, np.ones(len(chosen))))
        a, b, c = np.linalg.lstsq(system, (chosen ** 2).sum(1), rcond=None)[0]
        return a, b, np.sqrt(max(c + a * a + b * b, 0))

    best = None  # the circle most rays agree on; a case edge or a shadow only disturbs some of them
    for trio in np.random.default_rng(0).integers(0, len(points), (800, 3)):
        a, b, fitted = circle(points[trio])
        if abs(fitted - radius) > radius * 0.08 or np.hypot(a - x, b - y) > radius * 0.08:
            continue
        keep = np.abs(np.hypot(points[:, 0] - a, points[:, 1] - b) - fitted) <= 3
        if best is None or keep.sum() > best.sum():
            best = keep
    if best is None or best.sum() < 180:
        return disc
    a, b, fitted = circle(points[best])
    # the clear rim shows only where the light catches it, so take the outer edge wherever it was seen
    distance = np.hypot(points[:, 0] - a, points[:, 1] - b)
    outer = np.percentile(distance[(distance > fitted - 4) & (distance < fitted * 1.025)], 97)
    return float(a), float(b), float(max(fitted, outer))


class StopRequested(Exception):
    """The user pressed Stop: whatever is in work is dropped, and nothing of it is written."""


STOP_LOCAL = threading.local()  # each picture in work carries its run's question "was Stop pressed?"


def stopPressed():
    check = getattr(STOP_LOCAL, "check", None)
    return bool(check and check())


def checkStop():
    if stopPressed():
        raise StopRequested()


OCR_AT_ONCE = 4              # readers for one picture that is read at many turns
OCR_SHARE = 8                # pictures worth starting one more reader for
ocrReaders = threading.BoundedSemaphore(max(1, (os.cpu_count() or 2) // 2))  # for all pictures in work together


def readFolder(folder, check):
    """The lines one Windows text reader answers for the pictures in a folder."""
    STOP_LOCAL.check = check  # this runs in a thread of its own
    while not ocrReaders.acquire(timeout=0.2):
        checkStop()
    try:
        process = subprocess.Popen(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-EncodedCommand",
             base64.b64encode(OCR_SCRIPT.encode("utf-16-le")).decode()],
            env={**os.environ, "ACB_OCR_FOLDER": folder}, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            stdin=subprocess.DEVNULL, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        waited = 0.0
        while True:
            try:
                return process.communicate(timeout=0.2)[0].decode("ascii", "replace").splitlines()
            except subprocess.TimeoutExpired:
                waited += 0.2
                if waited >= 120 or stopPressed():
                    process.kill()
                    process.communicate()
                    checkStop()
                    return []
    except (OSError, subprocess.SubprocessError):
        return []
    finally:
        ocrReaders.release()


def recogniseText(images, places=False, named=False):
    """{name: (text angle or None, [(word, centre x)])} from Windows' own text recognition; with places, {name: the
    lines of text, each a list of its words' (x, y, width, height)}; with named, {name: [(word, (x, y, width, height))]}."""
    images = list(images)
    count = max(1, min(OCR_AT_ONCE, len(images) // OCR_SHARE))
    with tempfile.TemporaryDirectory() as folder, concurrent.futures.ThreadPoolExecutor(count) as pool:
        parts = [os.path.join(folder, str(number)) for number in range(count)]
        for part in parts:
            os.mkdir(part)
        for number, (name, image) in enumerate(images):
            Image.fromarray(image).save(os.path.join(parts[number % count], f"{name}.png"), compress_level=1)
        checkStop()
        check = getattr(STOP_LOCAL, "check", None)
        answer = [line for lines in pool.map(lambda part: readFolder(part, check), parts) for line in lines]
    found = {}
    for line in answer:
        parts = line.split("\t")
        if len(parts) != 4:
            continue
        boxes = [[tuple(map(int, word.split(","))) for word in row.split(" ")] for row in parts[3].split("|") if row]
        if places:
            found[parts[0]] = boxes
            continue
        words = [word.rsplit("@", 1) for word in base64.b64decode(parts[2]).decode("utf-8", "replace").split(" ") if "@" in word]
        if named:
            boxes = [box for row in boxes for box in row]
            found[parts[0]] = [(word, box) for (word, _), box in zip(words, boxes)] if len(words) == len(boxes) else []
            continue
        found[parts[0]] = (float(parts[1].replace(",", ".")) if parts[1] else None,
                           [(word, float(centre)) for word, centre in words])
    return found


# ---------------------------------------------------------------- AI text finder (optional, off by default)
# PaddleOCR's PP-OCRv6 small text detector (Apache 2.0), run by OpenCV on this computer. It says where rows of text
# lie on pages where Windows reads none; textRows then measures them as it measures any other row.

AI_TEXT = False              # set for each run by the window's "with AI"
AI_MODEL_URL = ("https://huggingface.co/PaddlePaddle/PP-OCRv6_small_det_onnx/resolve/"
                "28fe5895c24fd108c19eb3e8479f4ab385fbfc62/inference.onnx")
AI_MODEL_SHA256 = "d73e0058b7a8086bbd57f3d10b8bcd4ff95363f67e06e2762b5e814fe9c9410e"
AI_PIXEL = 0.2               # how sure the model is of a pixel, and of a whole row: its own published settings
AI_ROW = 0.45
AI_WIDEN = 1.4
AI_MEAN, AI_SPREAD = (0.485, 0.456, 0.406), (0.229, 0.224, 0.225)
aiLock = threading.Lock()    # one network for all pictures in work: it answers one at a time
aiNetwork = None


def aiModelPath():
    return findAutoCropBarsDataFolder() / "models" / "PP-OCRv6-small-text.onnx"


def downloadAiModel(report, shouldStop):
    """Fetches the model once. report(percent). A file that is not the expected one is never kept."""
    path = aiModelPath()
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_suffix(".part")
    try:
        digest, done = hashlib.sha256(), 0
        with urllib.request.urlopen(AI_MODEL_URL, timeout=30) as answer, partial.open("wb") as file:
            size = int(answer.headers.get("Content-Length") or 0)
            while block := answer.read(1 << 17):
                if shouldStop():
                    raise StopRequested()
                file.write(block)
                digest.update(block)
                done += len(block)
                if size:
                    report(done * 100 // size)
        if digest.hexdigest() != AI_MODEL_SHA256:
            raise OSError("the downloaded file is not complete")
        partial.replace(path)
    finally:
        partial.unlink(missing_ok=True)


def aiTextPlaces(images):
    """The same answer as recogniseText(images, places=True), from the AI model."""
    global aiNetwork
    found = {}
    for name, image in images:
        checkStop()
        height, width = image.shape[:2]
        across, down = (max(32, round(side / 32) * 32) for side in (width, height))
        ready = (cv2.resize(image, (across, down))[..., ::-1].astype(np.float32) / 255 - np.float32(AI_MEAN)) / np.float32(AI_SPREAD)
        with aiLock:
            if aiNetwork is None:
                aiNetwork = cv2.dnn.readNetFromONNX(np.fromfile(aiModelPath(), np.uint8))
            aiNetwork.setInput(ready.transpose(2, 0, 1)[None])
            sure = aiNetwork.forward()[0, 0].copy()
        rows = []
        for outline in cv2.findContours((sure > AI_PIXEL).astype(np.uint8), cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)[0]:
            centre, (long, short), turn = cv2.minAreaRect(outline)
            if min(long, short) < 3:
                continue
            x, y, w, h = cv2.boundingRect(outline)
            inside = np.zeros((h, w), np.uint8)
            cv2.drawContours(inside, [outline - np.array((x, y))], -1, 1, -1)
            if sure[y:y + h, x:x + w][inside > 0].mean() < AI_ROW:
                continue
            widen = long * short * AI_WIDEN / (long + short)  # the model marks only the core of a row
            corners = cv2.boxPoints((centre, (long + widen, short + widen), turn)) * (width / across, height / down)
            tall = min(np.linalg.norm(corners[0] - corners[1]), np.linalg.norm(corners[1] - corners[2]))
            corners = corners[np.argsort(corners[:, 0])]
            start, end = corners[:2].mean(0), corners[2:].mean(0)
            if abs(end[1] - start[1]) > 0.2 * (end[0] - start[0]):  # runs up the page: read in another quarter turn
                continue
            count = max(1, int((end[0] - start[0]) / (4 * tall)))  # in pieces, as words: a leaning row is no tall box
            points = [start + (end - start) * number / count for number in range(count + 1)]
            rows.append([tuple(int(round(value)) for value in (max(0, a[0]), max(0, (a[1] + b[1] - tall) / 2), b[0] - a[0], tall))
                         for a, b in zip(points, points[1:])])
        found[name] = rows
    return found


def isReadable(word):
    if set(word) <= set("01689OoIlHNSXZsxz"):  # reads the same upside down, so it says nothing about which way is up
        return False
    if re.search("q(?!u)", word):  # no word of any language: Cyrillic seen upside down reads like that
        return False
    return bool(re.fullmatch(r"\d{4,}|[A-Z]{3,}|[A-Z]?[a-z]{2,}|[A-Z]{2,}\d{2,}[-–—]\d{2,}", word))


TEXT_LETTERS = 8         # letters standing on straight rows before text is believed
TEXT_AGREE = 0.2         # degrees: rows of print this alike lean together
TEXT_SHARE = 0.6         # of all that was read must lean together
TEXT_LONG = 0.06         # of the page's width: the longest row must be at least so long


def textRows(rgb, places):
    """[(line, lean, weight, letters)] of the rows of text: each line lies under the feet of the row's letters,
    found to a fraction of a pixel. places: the words of each row, from recogniseText."""
    rows = []
    for words in places:
        x, y, w, h = np.array(words).T
        rows.append([x.min(), y.min(), (x + w).max(), (y + h).max(), float(np.median(h))])
    rows.sort()
    joined = True
    while joined:  # wide gaps between words or letters part a row
        joined = False
        for first in range(len(rows)):
            for second in range(len(rows)):
                a, b = rows[first], rows[second]
                least = min(a[4], b[4])
                if (first != second and a[0] < b[0] and -least < b[0] - a[2] < 3 * least and max(a[4], b[4]) < 1.5 * least
                        and min(a[3], b[3]) - max(a[1], b[1]) > 0.7 * least):
                    rows[first] = [a[0], min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3]), (a[4] + b[4]) / 2]
                    del rows[second]
                    joined = True
                    break
            if joined:
                break
    read = []
    for x0, y0, x1, y1, tall in rows:
        checkStop()
        around = max(4, int(tall * 0.5))
        left, top = max(0, x0 - around), max(0, y0 - around)
        part = rgb[top:y1 + around, left:x1 + around]
        soft = cv2.GaussianBlur(part, (0, 0), max(0.8, tall / 25)).astype(np.float32)
        ink = np.abs(soft - np.median(soft.reshape(-1, 3), axis=0)).max(2)
        half, mask = cv2.threshold(np.clip(ink, 0, 255).astype(np.uint8), 0, 255, cv2.THRESH_OTSU)
        count, labels, shapes, _ = cv2.connectedComponentsWithStats(mask, connectivity=8)
        feet = []
        for number in range(1, count):
            x, y, w, h, _ = shapes[number]
            if not tall * 0.45 <= h <= tall * 1.6 or w > tall * 3 or y == 0 or y + h == len(part):
                continue
            low = (labels[y + h - max(1, h // 12):y + h, x:x + w] == number).any(0)
            start = max(0, y + h - 4)
            fade = np.sort(ink[start:y + h + 4][:, x + np.flatnonzero(low)], axis=1)
            fade = fade[:, -max(1, fade.shape[1] // 2):].mean(1)
            ends = np.flatnonzero((fade[:-1] >= half) & (fade[1:] < half))
            foot = start + ends[-1] + (fade[ends[-1]] - half) / (fade[ends[-1]] - fade[ends[-1] + 1]) if len(ends) else y + h - 1
            feet.append((left + x + w / 2, top + foot))
        if len(feet) < 4:
            continue
        x, y = np.array(feet).T
        first, second = np.nonzero(x[None] - x[:, None] >= tall * 3)
        slopes = (y[second] - y[first]) / np.maximum(x[second] - x[first], 1)
        near = np.abs(slopes) < np.tan(np.radians(TILT_MAX_DEGREES))
        first, slopes = first[near], slopes[near]
        if not len(slopes):
            continue
        # letters with tails, commas and strangers stand elsewhere: the line that most letters stand on
        on = np.abs(y[None] - y[first][:, None] - slopes[:, None] * (x[None] - x[first][:, None])) <= max(1.0, tall * 0.05)
        on = on[int((on.sum(1) - np.abs(slopes)).argmax())]
        if on.sum() < max(4, 0.5 * len(x)):
            continue
        slope, foot = np.polyfit(x[on], y[on], 1)
        length = float(np.ptp(x[on]))
        spread = max(0.3, float((y[on] - slope * x[on] - foot).std()))
        ends = x[on].min(), x[on].max()
        read.append((tuple(float(v) for v in (ends[0], foot + slope * ends[0], ends[1], foot + slope * ends[1])),
                     float(np.degrees(np.arctan(slope))), (length / spread) ** 2, int(on.sum())))
    return read


def textLean(rows, width):
    """(lean, lines) that the rows of text agree on, or None."""
    if not rows:
        return None
    leans, weights = np.array([row[1] for row in rows]), np.array([row[2] for row in rows])
    order = np.argsort(leans)
    total = np.cumsum(weights[order])
    middle = leans[order][np.searchsorted(total, total[-1] / 2)]
    alike = np.abs(leans - middle) <= TEXT_AGREE
    longest = max(row[0][2] - row[0][0] for row, same in zip(rows, alike) if same)
    if (weights[alike].sum() < TEXT_SHARE * weights.sum() or longest < TEXT_LONG * width
            or sum(row[3] for row, same in zip(rows, alike) if same) < TEXT_LETTERS):
        return None
    kept = sorted((row for row, same in zip(rows, alike) if same), key=lambda row: -row[2])
    return float(np.average(leans[alike], weights=weights[alike])), [row[0] for row in kept]


def textTurns(rgb):
    """What the rows of text say: [(name of the page, (lean, lines) or None)], one entry for a single page and two
    for a spread. Text that lies on its side is read as well. With AI on, the model is asked about the pages
    where Windows reads no text to level by, and only about those."""
    told = askText(rgb, lambda images: recogniseText(images, places=True), ((0,), (1, 2, 3)))
    if AI_TEXT and not all(lean for _, lean in told):
        debugNote("Windows reads no text to level by on every page: asking the AI model")
        found = askText(rgb, aiTextPlaces, ((0,), (1,)))  # it sees rows, not which way up they are
        told = [(name, lean or other) for (name, lean), (_, other) in zip(told, found)]
    return told


def askText(rgb, read, quarters):
    """textTurns by one reader. quarters: the quarter turns to read at, each group only if the ones before said nothing."""
    height, width = rgb.shape[:2]
    scale = min(1.0, WORK_SIDE / max(height, width))
    small = cv2.resize(rgb, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA) if scale < 1 else rgb
    halves = [("left page", 0, width / 2), ("right page", width / 2, width)] if width > height * 1.5 else [("", 0, width)]
    for turns in quarters:
        found = read([(str(quarter), np.ascontiguousarray(np.rot90(small, quarter))) for quarter in turns])
        best = None
        for quarter in turns:
            rows = textRows(np.ascontiguousarray(np.rot90(rgb, quarter)), [
                [tuple(round(value / scale) for value in word) for word in row] for row in found.get(str(quarter), [])])
            back = {0: lambda x, y: (x, y), 1: lambda x, y: (width - 1 - y, x),
                    2: lambda x, y: (width - 1 - x, height - 1 - y), 3: lambda x, y: (y, height - 1 - x)}[quarter]
            rows = [((*back(*line[:2]), *back(*line[2:])), *rest) for line, *rest in rows]
            told = []
            for name, first, last in halves:
                own = [row for row in rows if first <= (row[0][0] + row[0][2]) / 2 < last]
                if quarter % 2:  # rows that run up the page are measured along it
                    level = [((line[1], 0, line[3], 0) if line[1] < line[3] else (line[3], 0, line[1], 0), *rest) for line, *rest in own]
                    lean = textLean(level, height)
                    lean = lean and (lean[0], [row[0] for row in own if abs(row[1] - lean[0]) <= TEXT_AGREE])
                else:
                    level = [((min(line[0], line[2]), 0, max(line[0], line[2]), 0), *rest) for line, *rest in own]
                    lean = textLean(level, last - first)
                    lean = lean and (lean[0], [row[0] for row in sorted(own, key=lambda row: -row[2])
                                               if abs(row[1] - lean[0]) <= TEXT_AGREE])
                told.append((name, lean))
            size = sum(row[2] for row in rows) if any(lean for _, lean in told) else 0
            if size and (best is None or size > best[0]):
                best = size, told
        if best:
            for name, lean in best[1]:
                if lean:
                    debugNote(f"{len(lean[1])} rows of text{' on the ' + name if name else ''} lean {lean[0]:.3f}")
            return best[1]
    return [(name, None) for name, *_ in halves]


def textGuide(told):
    """levelBy's lines for textTurns: the longest rows of each page."""
    return [(f"a row of text on the {name}" if name else "a row of text", line)
            for name, lean in told if lean for line in lean[1][:3]]


def printEnds(strip, column, around):
    """((column, row) of the start, (column, row) of the end) of the whole line of print that has a letter at the
    column, or None. The strip is an unrolled ring, around columns to the full turn. Dim letters that recognition misses
    count too: they are followed from the word that was read to both ends of the line."""
    ring = strip[:, :around].astype(np.float32)
    ring = np.concatenate((ring, ring, ring), axis=1)  # the line may run over the seam
    seed = int(round(column)) % around + around
    soft = cv2.GaussianBlur(ring, (0, 0), 1.5)
    marks = np.zeros_like(soft)
    marks[:, 2:-2] = soft[:, 4:] - soft[:, :-4]  # what runs along the ring, such as its own edges, falls away
    rows = np.abs(marks[:, seed - 60:seed + 60]).mean(1)
    top = bottom = int(np.argmax(rows))
    while top > 0 and rows[top - 1] > rows.max() * 0.4:
        top -= 1
    while bottom < len(rows) - 1 and rows[bottom + 1] > rows.max() * 0.4:
        bottom += 1
    tall = bottom - top + 1
    if not 8 <= tall <= 70:
        return None
    strength = np.abs(marks[top:bottom + 1]).mean(0)
    on = cv2.blur(strength[None], (9, 1))[0] > max(1.2, 4 * np.percentile(strength, 25))
    edges = np.flatnonzero(np.diff(np.concatenate(([0], on.astype(np.int8), [0]))))
    runs = []
    for left, right in zip(edges[::2], edges[1::2]):
        if right - left < tall / 2:  # a speck
            continue
        if runs and left - runs[-1][1] <= tall * 1.5:  # a space between words is narrower than this
            runs[-1][1] = right
        else:
            runs.append([left, right])
    run = next((run for run in runs if run[0] - tall <= seed <= run[1] + tall), None)
    if run is None or run[1] - run[0] > around * 0.8:
        return None
    shift = column - seed

    def height(left, right):
        """The middle row of the letters between two columns: the ring may not lie quite round the disc's middle."""
        low, high = max(0, top - tall // 2), bottom + 1 + tall // 2
        ink = np.abs(marks[low:high, left:right]).mean(1)
        inked = np.flatnonzero(ink > ink.max() * 0.4)
        return low + (inked[0] + inked[-1]) / 2

    wide = 3 * tall
    return (run[0] + shift, height(run[0], run[0] + wide)), (run[1] - 1 + shift, height(run[1] - wide, run[1]))


def readHubAngle(gray, disc):
    """The data side of a disc only has the matrix number around the hub. The ring is unrolled into a
    straight strip and read; the disc is then turned so that the middle between the start and the end of the
    whole line of print stands on top."""
    checkStop()
    x, y, radius = disc
    perPixel = 1.0 / (radius * 0.39)  # radians per strip column, at the middle of the ring
    radii = np.arange(radius * 0.52, radius * 0.26, -1.0)
    turns = np.arange(0, 2 * np.pi * 1.2, perPixel) - np.pi  # a fifth repeated, so the seam cuts no text
    strip = cv2.remap(gray, (x + radii[:, None] * np.sin(turns[None])).astype(np.float32),
                      (y - radii[:, None] * np.cos(turns[None])).astype(np.float32), cv2.INTER_CUBIC)
    piece = len(turns) // 4
    pieces = {}
    for number in range(5):
        start = max(0, number * piece - 60)
        part = strip[:, start:(number + 1) * piece + 60]
        if part.shape[1] < 100:
            continue
        part = cv2.createCLAHE(2.0, (8, 8)).apply(part)
        for side, image in (("o", part), ("i", part[::-1, ::-1])):  # tops outwards, tops inwards
            pieces[f"{side}{number}"] = (start, part.shape[1], cv2.resize(image, None, fx=3, fy=3, interpolation=cv2.INTER_CUBIC))
    best = None
    for name, (_, words) in recogniseText([(name, item[2]) for name, item in pieces.items()]).items():
        readable = [(word, centre) for word, centre in words  # small stamped digits: a 2 may read as Z
                    if isReadable(word) or (len(word) >= 5 and sum(c.isdigit() for c in word) >= 4)]
        letters = sum(len(word) for word, _ in readable)
        if letters >= 5 and (best is None or (letters, name[0] == "o") > (best[0], best[1][0] == "o")):
            best = letters, name, sum(len(word) * centre for word, centre in readable) / letters
    if not best:
        return readDottedNumber(gray, disc)
    _, name, centre = best
    start, width, _ = pieces[name]
    column = centre / 3 if name[0] == "o" else width - centre / 3
    position = np.degrees((start + column) * perPixel - np.pi)  # clockwise from 12 o'clock
    ends = printEnds(strip, start + column, int(round(2 * np.pi / perPixel)))
    if ends:  # the line from the start to the end lies level
        line = []
        for along, row in ends:
            turn, reach = along * perPixel - np.pi, radius * 0.52 - row
            line += [float(x + reach * np.sin(turn)), float(y - reach * np.cos(turn))]
        firstX, firstY, lastX, lastY = line
        angle = float(np.degrees(np.arctan2(lastY - firstY, lastX - firstX)))
        levelBy(lambda: [("the start and the end of the print around the hole", tuple(line))])
    else:
        angle = position
        levelBy(lambda: [("the number around the hole", ringLine(x, y, radius * 0.39, position - 25, position + 25))])
    angle = angle if name[0] == "o" else angle - 180
    return round(float((angle + 180) % 360 - 180), 2)


def readDottedNumber(gray, disc):
    """Degrees that level a data side by its faint dot-matrix print beside the hub, or None. It is read in a
    narrow ring, several ways over; a number must be found at one place again and again. The print is a starting
    number, a mark and an ending number: the line from the start to the end lies level, the mark on top. With no
    second number or no mark, the one number goes to the top."""
    checkStop()
    x, y, radius = disc
    perPixel = 1.0 / (radius * 0.34)
    radii = np.arange(radius * 0.40, radius * 0.28, -1.0)
    turns = np.arange(0, 2 * np.pi * 1.2, perPixel) - np.pi
    strip = cv2.remap(gray, (x + radii[:, None] * np.sin(turns[None])).astype(np.float32),
                      (y - radii[:, None] * np.cos(turns[None])).astype(np.float32), cv2.INTER_CUBIC)
    piece = len(turns) // 4
    pieces = {}
    for number in range(5):
        start = max(0, number * piece - 80)
        part = strip[:, start:(number + 1) * piece + 80]
        if part.shape[1] < 100:
            continue
        soft = cv2.GaussianBlur(part, (0, 0), 2.0)
        clear = cv2.createCLAHE(2.0, (8, 8)).apply(part)
        inverted = 255 - cv2.createCLAHE(3.0, (8, 8)).apply(soft)
        inked = cv2.adaptiveThreshold(soft, 255, cv2.ADAPTIVE_THRESH_GAUSSIAN_C, cv2.THRESH_BINARY_INV, 41, -6)
        for kind, image in (("c", clear), ("v", inverted), ("t", inked)):
            for scale in (1, 2):
                pieces[f"{kind}{scale}_{number}"] = (start, part.shape[1], scale,
                                                     cv2.resize(image, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC))
    words = []  # (degrees clockwise from 12 o'clock, word)
    for name, (_, read) in recogniseText([(name, item[3]) for name, item in pieces.items()]).items():
        start, width, scale, _ = pieces[name]
        # the slashed zero of dot-matrix print is read as a letter
        words += [(float(np.degrees((start + centre / scale) * perPixel - np.pi)), word.replace("ø", "0").replace("Ø", "0"))
                  for word, centre in read if len(word) >= 2]
    words = [(at, word) for at, word in words if word.strip("'-.•").isascii() or "EDEN" in word]

    def apart(a, b):
        return (a - b + 180) % 360 - 180

    def gather(numbers):
        return max(([other for other in numbers if abs(apart(other, one)) <= 6] for one in numbers), key=len, default=[])

    def middle(cluster):
        """The middle of the whole line the cluster belongs to ("ABCD 1234-56"), about 3 degrees a letter."""
        at = cluster[0] + float(np.median([apart(other, cluster[0]) for other in cluster]))
        ends = [(apart(one, at) - 1.5 * len(word), apart(one, at) + 1.5 * len(word))
                for one, word in words if abs(apart(one, at)) <= 25]
        return at + (min(low for low, _ in ends) + max(high for _, high in ends)) / 2

    numbers = [at for at, word in words if len(word) >= 5 and sum(c.isdigit() for c in word) >= 4]
    best = gather(numbers)
    debugNote(f"dotted number beside the hub: {len(best)} readings in one place")
    if len(best) < 3:
        return None
    turn = first = middle(best)
    levelBy(lambda: [("the number beside the hub", ringLine(x, y, radius * 0.34, first - 25, first + 25))])
    second = gather([at for at in numbers if abs(apart(at, turn)) > 60])
    if len(second) >= 2:
        other = middle(second)
        half = apart(other, turn) / 2
        top = turn + half  # halfway between the two numbers, one way round or the other
        marks = [at for at, word in words if len(word) >= 3 and min(abs(apart(at, turn)), abs(apart(at, other))) > 25]
        if marks:
            near = sum(abs(apart(at, top)) < 90 for at in marks)
            turn = top if near * 2 >= len(marks) else top + 180
            levelBy(lambda: [("the number's start and end", ringLine(x, y, radius * 0.34, first, other))])
            debugNote(f"second number found, levelled from start to end with the mark on top")
    return round(float(apart(turn, 0)), 2)


def readDiscAngle(gray, disc):
    """Degrees to pass to straightenImage so that the disc's text reads level, or None when unsure."""
    checkStop()
    scale = min(1.0, 2000 / max(gray.shape))
    small = cv2.resize(gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
    x, y, radius = (value * scale for value in disc)
    rows, columns = np.mgrid[:small.shape[0], :small.shape[1]]
    distance = np.hypot(columns - x, rows - y) / radius
    ring = (distance > 0.4) & (distance < 0.8)
    small = small.copy()
    small[(distance > 0.86) | (distance < 0.36)] = int(np.median(small[ring]))  # rim text runs in a circle
    turned = ((f"{turn:03d}", cv2.warpAffine(small, cv2.getRotationMatrix2D((x, y), -turn, 1), small.shape[::-1],
                                             flags=cv2.INTER_CUBIC)) for turn in range(0, 360, DISC_STEP))
    readings = []  # (clockwise turn that levels the text, letters)
    for name, (textAngle, words) in recogniseText(turned).items():
        letters = sum(len(word) for word, _ in words if isReadable(word))
        if letters and textAngle is not None:
            readings.append(((int(name) - textAngle) % 360, letters))
    if not readings:
        return None

    def apart(a, b):
        return (a - b + 180) % 360 - 180

    def total(centre):
        return sum(letters for turn, letters in readings if abs(apart(turn, centre)) <= 4)

    best = max((turn for turn, _ in readings), key=total)
    other = max((turn for turn, _ in readings if abs(apart(turn, best)) > 12), key=total, default=best)
    rival = total(other) if abs(apart(other, best)) > 12 else 0
    # A printed label in another alphabet reads as noise upside down, so two opposite ways can score alike.
    # Then the one nearer to how the disc was scanned wins: never a half turn on a weak lead.
    unsure = total(best) >= DISC_LABEL_LETTERS and total(best) < rival * 2
    if unsure:
        best = min((best, other), key=lambda turn: abs(apart(turn, 0)))
    agreeing = sorted((apart(turn, best), letters) for turn, letters in readings if abs(apart(turn, best)) <= 4)
    if total(best) < DISC_MIN_LETTERS or len(agreeing) < 3 or (not unsure and total(best) < rival * 2):
        return None
    middle = np.cumsum([letters for _, letters in agreeing])
    turn = best + agreeing[int(np.searchsorted(middle, middle[-1] / 2))][0]
    angle = float(apart(0, turn))
    # recognition is only good to a few degrees; the lines of the print itself give the rest
    levelled = cv2.warpAffine(small, cv2.getRotationMatrix2D((x, y), angle, 1), small.shape[::-1], flags=cv2.INTER_CUBIC)
    return round(angle + measureTilt(cv2.cvtColor(levelled, cv2.COLOR_GRAY2RGB)), 2)


DISC_WORD_LETTERS = 5        # a word this long, read the same at DISC_WORD_READS turns in one place, is no chance reading
DISC_WORD_READS = 3
DISC_WORD_AGREE = 1.0        # degrees between measured words that lie level together
DISC_RIM = 0.88              # of the radius: print beyond it runs round the rim and is level nowhere


def readDiscWords(gray, disc):
    """Degrees that level a disc with only a few straight words on it, or None. Windows tells no angle for so little
    text: the turns at which a word can be read say roughly how it lies, and there the line under the letters of
    every word is measured."""
    checkStop()
    scale = min(2.0, 1000 / disc[2])
    small = cv2.resize(gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC if scale > 1 else cv2.INTER_AREA)
    x, y, radius = (value * scale for value in disc)
    rows, columns = np.ogrid[:small.shape[0], :small.shape[1]]
    distance = np.hypot(columns - x, rows - y) / radius
    small[(distance > DISC_RIM) | (distance < 0.36)] = int(np.median(small[(distance > 0.4) & (distance < 0.8)]))

    def read(turns):
        """[(turn, its picture, the way back from it, word, box)], turned counter-clockwise."""
        ways = {str(turn): cv2.getRotationMatrix2D((x, y), turn, 1) for turn in turns}
        pictures = {name: cv2.warpAffine(small, way, small.shape[::-1], flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
                    for name, way in ways.items()}
        return [(int(name), pictures[name], cv2.invertAffineTransform(ways[name]), word, box)
                for name, words in recogniseText(pictures.items(), named=True).items() for word, box in words]

    seen = [(turn, re.sub("[–—]", "-", word), back @ (left + across / 2, top + down / 2, 1))
            for turn, _, back, word, (left, top, across, down) in read(range(-180, 180, DISC_STEP))
            if sum(sign.isalnum() for sign in word) >= DISC_WORD_LETTERS and isReadable(word)]
    best, rough = [], 0
    for turn, word, place in seen:
        apart = [(other - turn + 180) % 360 - 180 for other, same, where in seen
                 if same == word and np.hypot(*(where - place)) < radius * 0.05]
        if len(apart) >= DISC_WORD_READS and max(apart) - min(apart) <= 45 and len(apart) * len(word) > len(best):
            best, rough = apart * len(word), round(turn + float(np.mean(apart)))
    if not best:
        return None
    lines = []  # (angle that levels it, word, line on the disc, letters)
    for turn, picture, back, word, box in read(range(rough - 6, rough + 7)):
        if sum(sign.isalnum() for sign in word) < 4:
            continue
        for (x0, y0, x1, y1), lean, _, letters in textRows(cv2.cvtColor(picture, cv2.COLOR_GRAY2RGB), [[box]]):
            if abs(lean) <= 3:  # further off, the box round a leaning word holds its neighbours too
                lines.append((turn + lean, word, [float(value) / scale for point in ((x0, y0, 1), (x1, y1, 1))
                                                  for value in back @ point], letters))
    lines.sort(key=lambda line: line[0])
    agreeing = max(([line for line in lines if abs(line[0] - one[0]) <= DISC_WORD_AGREE] for one in lines),
                   key=lambda group: sum(line[3] for line in group), default=[])
    if len(agreeing) < DISC_WORD_READS:
        return None
    share = np.cumsum([line[3] for line in agreeing])
    angle, word, line, _ = agreeing[int(np.searchsorted(share, share[-1] / 2))]
    debugNote(f"straight words on the disc lean alike in {len(agreeing)} readings, {agreeing[0][0]:.2f} to {agreeing[-1][0]:.2f} "
              f"degrees: {', '.join(sorted({line[1] for line in agreeing}))}")
    levelBy(lambda: [(f"the word {word}", tuple(line))])
    return round(float((angle + 180) % 360 - 180), 2)


def readLogoAngle(gray, disc):
    """For a disc whose only readable print is a slanted title logo: the angle that levels it, or None.
    Noise reads as a different word at every turn; a real word comes out the same at many, so each
    quarter of the disc is read at every 5 degrees and only words that keep coming back count."""
    checkStop()
    x, y, radius = disc
    edge = 0.1 * radius
    rows, columns = np.ogrid[:gray.shape[0], :gray.shape[1]]
    distance = np.hypot(columns - x, rows - y) / radius
    gray = gray.copy()  # a word of the rim text comes back at many turns too, and says nothing
    gray[distance > DISC_RIM] = int(np.median(gray[(distance > 0.4) & (distance < 0.8)]))

    def apart(a, b):
        return (a - b + 180) % 360 - 180

    def picture(quarter, side):
        dx, dy = quarter
        part = gray[max(0, int(y + min(0, dy) * radius - edge)):int(y + max(0, dy) * radius + edge),
                    max(0, int(x + min(0, dx) * radius - edge)):int(x + max(0, dx) * radius + edge)]
        scale = side / max(part.shape)
        return cv2.resize(part, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)

    def turnedBy(image, turn):
        height, width = image.shape
        big = int(np.hypot(height, width)) + 4
        matrix = cv2.getRotationMatrix2D((width / 2, height / 2), -turn, 1)
        matrix[0, 2] += (big - width) / 2
        matrix[1, 2] += (big - height) / 2
        return cv2.warpAffine(image, matrix, (big, big), flags=cv2.INTER_CUBIC, borderValue=255)

    quarters = ((-1, -1), (1, -1), (-1, 1), (1, 1))
    pictures = [picture(quarter, 1400) for quarter in quarters]
    turned = ((f"{number}_{turn:03d}", turnedBy(image, turn))
              for number, image in enumerate(pictures) for turn in range(0, 360, DISC_STEP))
    words = {}  # (quarter, word) -> [(turn that levels it, turn it was read at)]
    for name, (textAngle, found) in recogniseText(turned).items():
        if textAngle is None:
            continue
        number, turn = (int(value) for value in name.split("_"))
        for word, _ in found:
            if len(word) >= 4 and word.isalpha():
                words.setdefault((number, word.lower()), []).append(((turn - textAngle) % 360, turn))
    best = None  # (turns it was read at, quarter, word, rough levelling turn)
    for (number, word), readings in words.items():
        for centre, _ in readings:
            times = len({turn for level, turn in readings if abs(apart(level, centre)) <= 6})
            if times >= LOGO_MIN_READS and (best is None or times > best[0]):
                best = times, number, word, centre
    if not best:
        return None
    _, number, _, rough = best
    wanted = {word for quarter, word in words if quarter == number
              and len({turn for level, turn in words[quarter, word] if abs(apart(level, rough)) <= 6}) >= LOGO_MIN_READS}
    # slanted lettering gives only a few degrees' accuracy at coarse steps: read around it again, finely
    closer = [picture(quarters[number], side) for side in (1400, 1000)]
    turned = ((f"{size}_{step + 100}", turnedBy(image, round(rough) + step))
              for size, image in enumerate(closer) for step in range(-14, 15, 2))
    levels = []
    for name, (textAngle, found) in recogniseText(turned).items():
        if textAngle is not None and any(word.lower() in wanted for word, _ in found):
            levels.append(apart(round(rough) + int(name.split("_")[1]) - 100 - textAngle, rough))
    turn = rough + (float(np.median(levels)) if levels else 0.0)
    return round(float(apart(0, turn)), 2)


# ---------------------------------------------------------------- debug mode

DEBUG_LOG = "debug log.txt"      # also marks a folder as one of ours: a folder run never reads its pictures
debugging = threading.local()    # each worker thread records its own image


class DebugRecord:
    """A folder beside the picture, named after it: every step as a numbered picture, and the log."""

    def __init__(self, source):
        number = 1
        while True:  # an earlier record is kept, so "step 5" always means one run
            folder = source.with_name(source.stem if number == 1 else f"{source.stem} ({number})")
            try:
                folder.mkdir()
                break
            except FileExistsError:
                number += 1
        self.folder, self.number = folder, 0
        self.log = (folder / DEBUG_LOG).open("w", encoding="utf-8")

    def note(self, text):
        self.log.write(f"       {text}\n")
        self.log.flush()

    def add(self, title, suffix):
        """The next step's file, entered in the log."""
        self.number += 1
        name = f"{self.number:02d} {title}{suffix}"
        self.log.write(f"{name}\n")
        self.log.flush()
        return self.folder / name


def debugRecording():
    return getattr(debugging, "record", None)


def debugNote(text):
    if debugRecording():
        debugRecording().note(text)


def debugFile(title, path):
    """A step that is a file as it stands: copied byte for byte."""
    if debugRecording():
        shutil.copy2(path, debugRecording().add(title, path.suffix))


SHEET = 1840, 1000       # px: a debug picture fits a screen, so nothing on it has to be looked for
SHEET_CUT = 255, 176, 32
SHEET_STRIP = 150       # px: a magnified border is this thick
SHEET_BACK = 24, 26, 30


def sheetFont(size):
    try:
        return ImageFont.truetype("segoeui.ttf", size)
    except OSError:
        return ImageFont.load_default(size)


def magnified(band, length):
    """A thin level band of the picture as long as length, each of its rows drawn thick: a slant of a pixel shows."""
    tall = max(1, SHEET_STRIP // len(band)) * len(band)
    band = cv2.resize(band, (length, len(band)), interpolation=cv2.INTER_AREA)
    return cv2.resize(band, (length, tall), interpolation=cv2.INTER_NEAREST)


def debugSheet(title, heading, picture, cut=None, lines=(), turn=0.0):
    """One step on one screen: the whole picture, and around it each border that matters, or each line the turn was
    read from, magnified across until a single pixel can be seen. cut: a mask of what goes. lines: [(name, line)]."""
    record = debugRecording()
    if not record:
        return
    target = record.add(title, ".png")
    record.note(heading)
    picture = np.array(picture[..., :3])
    height, width = picture.shape[:2]
    if cut is not None and cut.any():
        picture[cut] = (picture[cut] * 0.35 + np.array(SHEET_CUT) * 0.65).astype(np.uint8)
    # what to magnify: (place around the picture, caption, first row, last row, line, its level twin)
    strips = {name: [] for name in SIDE_NAMES}
    if cut is not None:
        for index, name in enumerate(SIDE_NAMES):
            side = fourSides(cut[..., None])[index][..., 0]
            deep = np.argmin(side, axis=0)[~side.all(0)]
            corner = len(deep) // 100 + 1  # there the slant of the next side would be read
            deep = deep[corner:-corner]
            deepest = int(deep.max()) if len(deep) else 0
            if deepest <= 60:
                amount = f"{int(deep.min())} to {deepest} px" if deepest > deep.min() else f"{deepest} px"
                caption = f"{name.capitalize()}: {amount} cut" if deepest else f"{name.capitalize()}: nothing cut"
                rows = min(max(12, deepest + 8), side.shape[0])
                strips[name].append((caption, 0 if index % 2 == 0 else side.shape[0] - rows, rows, None))
    drawn = []
    for name, line in lines:
        x0, y0, x1, y1 = line
        lean = leanOf(line)
        flat = abs(x1 - x0) >= abs(y1 - y0)
        level = np.radians(round((np.degrees(np.arctan2(y1 - y0, x1 - x0)) - turn) / 90) * 90)
        length = float(np.hypot(x1 - x0, y1 - y0))
        drawn.append((line, (x0, y0, x0 + length * np.cos(level), y0 + length * np.sin(level))))
        if abs(lean) <= 1.5 and length >= (width if flat else height) * 0.1:
            low, high = sorted((y0, y1) if flat else (x0, x1))
            size = height if flat else width
            start = max(0, int(low) - 8)
            rows = min(size, int(high) + 9) - start
            middle = (low + high) / 2 < size / 2
            place = ("top" if middle else "bottom") if flat else ("left" if middle else "right")
            if len(strips[place]) < 1 and rows <= SHEET_STRIP:
                strips[place].append((f"{name[0].upper()}{name[1:]}, {abs(lean):.2f}\u00b0 off", start, rows, len(drawn) - 1))
    room = {name: (SHEET_STRIP + 40) * bool(strips[name]) for name in SIDE_NAMES}
    # lines too slanted for a strip are seen on the picture itself; a short one is shown close up beside it
    close = [pair for pair in drawn if np.hypot(pair[0][2] - pair[0][0], pair[0][3] - pair[0][1]) < width * 0.35
             and abs(leanOf(pair[0])) > 1.5][:1]
    wide = 620 if close else 0
    scale = min((SHEET[0] - 40 - room["left"] - room["right"] - wide) / width,
                (SHEET[1] - 90 - room["top"] - room["bottom"]) / height)
    small = max(1, round(width * scale)), max(1, round(height * scale))
    left, top = 20 + room["left"], 70 + room["top"]
    canvas = np.empty((max(top + small[1] + room["bottom"] + 20, 400), max(left + small[0] + room["right"] + wide + 20, 900), 3), np.uint8)
    canvas[:] = SHEET_BACK
    canvas[top:top + small[1], left:left + small[0]] = cv2.resize(
        picture, small, interpolation=cv2.INTER_AREA if scale < 1 else cv2.INTER_NEAREST)
    colours = (0, 255, 255), (255, 0, 255)

    def draw(line, colour, across, down, x, y, area):
        """A line of the picture, one pixel wide, on a part of the sheet that shows it at another scale."""
        ends = [(round((line[at] - x) * across), round((line[at + 1] - y) * down)) for at in (0, 2)]
        cv2.line(area, *ends, colour, 1, cv2.LINE_8)

    captions = []
    for actual, wanted in drawn:
        for line, colour in ((wanted, colours[0]), (actual, colours[1])):
            draw(line, colour, scale, scale, 0, 0, canvas[top:top + small[1], left:left + small[0]])
    for place, items in strips.items():
        flat = place in ("top", "bottom")
        for caption, start, rows, number in items:
            band = picture[start:start + rows] if flat else picture[:, start:start + rows].swapaxes(0, 1)
            strip = magnified(np.ascontiguousarray(band), small[0] if flat else small[1]).copy()
            thick = strip.shape[0] / rows
            caption = f"{caption} (magnified {thick / scale:.0f}\u00d7 across)"
            if number is not None:
                for line, colour in zip(drawn[number][::-1], colours):
                    line = line if flat else (line[1], line[0], line[3], line[2])
                    draw(line, colour, scale, thick, 0, start, strip)
            if flat:
                y = 70 + 28 if place == "top" else top + small[1] + 12
                canvas[y:y + len(strip), left:left + small[0]] = strip
                captions.append((caption, left, y - 28 if place == "top" else y + len(strip) + 2, False))
            else:
                x = 20 + 28 if place == "left" else left + small[0] + 12
                canvas[top:top + small[1], x:x + len(strip)] = strip.swapaxes(0, 1)
                captions.append((caption, x - 28 if place == "left" else x + len(strip) + 2, top, True))
    for actual, wanted in close:
        reach = np.hypot(actual[2] - actual[0], actual[3] - actual[1]) * 0.65
        x, y = max(0, int((actual[0] + actual[2]) / 2 - reach)), max(0, int((actual[1] + actual[3]) / 2 - reach))
        part = picture[y:y + int(2 * reach), x:x + int(2 * reach)]
        grow = 600 / max(part.shape[:2])
        part = cv2.resize(part, (round(part.shape[1] * grow), round(part.shape[0] * grow)), interpolation=cv2.INTER_CUBIC)
        for line, colour in ((wanted, colours[0]), (actual, colours[1])):
            draw(line, colour, grow, grow, x, y, part)
        corner = left + small[0] + room["right"] + 20
        part = part[:canvas.shape[0] - top]
        canvas[top:top + part.shape[0], corner:corner + part.shape[1]] = part[:, :canvas.shape[1] - corner]
        captions.append(("Close up", corner, top - 28, False))
    sheet = Image.fromarray(canvas)
    pen = ImageDraw.Draw(sheet)
    pen.text((20, 16), heading, font=sheetFont(26), fill=(234, 236, 239))
    if drawn:  # each line's name in its own colour
        x = 20
        for text, colour in (("as scanned", colours[1]), ("level", colours[0])):
            pen.text((x + 0, 48), text, font=sheetFont(15), fill=colour)
            x += int(pen.textlength(text, font=sheetFont(15))) + 20
    for caption, x, y, upright in captions:
        if not upright:
            pen.text((x, y), caption, font=sheetFont(16), fill=(200, 204, 210))
            continue
        label = Image.new("RGB", (int(pen.textlength(caption, font=sheetFont(16))) + 4, 26), SHEET_BACK)
        ImageDraw.Draw(label).text((0, 0), caption, font=sheetFont(16), fill=(200, 204, 210))
        sheet.paste(label.rotate(90, expand=True), (x, y))
    sheet.save(target)


def debugStep(title, pixels, keep=None):
    """One step's picture. keep lists the (left, top, right, bottom) areas that survive."""
    if not debugRecording():
        return
    picture = np.asarray(pixels)
    if picture.ndim == 2:
        picture = cv2.cvtColor(picture, cv2.COLOR_GRAY2RGB)
    cut = None
    if keep is not None:
        cut = np.ones(picture.shape[:2], bool)
        for left, top, right, bottom in keep:
            cut[max(0, top):max(0, bottom), max(0, left):max(0, right)] = False
        debugNote(f"kept (left, top, right, bottom): {[tuple(int(v) for v in box) for box in keep]} of "
                  f"{picture.shape[1]}x{picture.shape[0]}")
    debugSheet(title, f"{title[0].upper()}{title[1:]}", picture, cut)


def debugCrop(rgb, angle, paper, skew, size, box):
    """The step that shows, on the scan as it was, all that the turn and the crop take away together."""
    if not debugRecording():
        return
    height, width = rgb.shape[:2]
    above = below = before = after = 0
    if (angle or skew) and keepsWhole(angle, paper, skew):
        above, below, before, after = whiteMargins(rgb)
    centre = np.array((before + (width - before - after) / 2, above + (height - above - below) / 2))
    sin, cos = np.sin(np.radians(angle)), np.cos(np.radians(angle))
    lean = np.array(((1, np.tan(np.radians(skew))), (0, 1)))
    back = np.linalg.inv(lean @ np.array(((cos, sin), (-sin, cos))))
    left, top, right, bottom = box
    corners = np.array(((left, top), (right, top), (right, bottom), (left, bottom)), float) - np.array(size) / 2
    corners = corners @ back.T + centre - 0.5
    if not (angle or skew):  # whole pixels: the last kept one is inside
        corners[1:3, 0] -= 0.5
        corners[2:, 1] -= 0.5
    kept = np.zeros((height, width), np.uint8)
    cv2.fillPoly(kept, [np.round(corners * 256).astype(np.int32)], 1, cv2.LINE_8, 8)
    turned = f"Turned {abs(angle):.2f}\u00b0 {'counter-clockwise' if angle > 0 else 'clockwise'}" if angle or skew else "Not turned"
    now = right - left, bottom - top
    change = f"cropped from {width} \u00d7 {height} to {now[0]} \u00d7 {now[1]}" if now != (width, height) else "nothing cut"
    debugSheet("cut off", f"{turned}, {change}", rgb, kept == 0)


def levelBy(find):
    """Remember, for the debug pictures only, what the turn is being read from. find gives [(what it is, (x, y, x, y))]
    on the picture being measured; it runs only if the turn is really made."""
    if debugRecording():
        STOP_LOCAL.guide = find


def debugGuide(pixels, turn, title="levelled by this line"):
    """The step that shows the lines the turn was read from, as they lie and as they should."""
    find, STOP_LOCAL.guide = getattr(STOP_LOCAL, "guide", None), None
    if not debugRecording() or not find:
        return
    lines = [item for item in find() if item[1]]
    if not lines:
        return
    picture = np.asarray(pixels) if np.ndim(pixels) == 3 else cv2.cvtColor(np.asarray(pixels), cv2.COLOR_GRAY2RGB)
    gray = cv2.cvtColor(np.ascontiguousarray(picture[..., :3]), cv2.COLOR_RGB2GRAY).astype(np.float32)
    lines = [(name, onEdge(gray, line) if "item's" in name else line) for name, line in lines]
    names = list(dict.fromkeys(name for name, _ in lines))
    debugSheet(title, f"{title.split(' this')[0].split(' these')[0].capitalize()} {' and '.join(names[:2])}", picture, None, lines, turn)
    for name, line in lines:
        x0, y0, x1, y1 = line
        debugNote(f"{name}: from ({round(x0)}, {round(y0)}) to ({round(x1)}, {round(y1)}), {leanOf(line):.2f} degrees off")


def onEdge(gray, line, reach=8):
    """The line moved sideways, by reach px at most, onto the pixels of the edge it was read from."""
    x0, y0, x1, y1 = line
    flat = abs(x1 - x0) >= abs(y1 - y0)
    count = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    x, y = np.linspace(x0, x1, count), np.linspace(y0, y1, count)
    steps = np.arange(-reach - 1, reach + 2)
    columns, rows = (x[None] + (0 if flat else steps[:, None]), y[None] + (steps[:, None] if flat else 0))
    columns, rows = np.broadcast_arrays(columns, rows)
    seen = cv2.remap(gray, columns.astype(np.float32), rows.astype(np.float32), cv2.INTER_LINEAR,
                     borderMode=cv2.BORDER_REPLICATE) if count < 32000 else None
    if seen is None:
        return line
    step = int(steps[1:-1][np.abs(seen[2:] - seen[:-2]).mean(1).argmax()])
    return (x0, y0 + step, x1, y1 + step) if flat else (x0 + step, y0, x1 + step, y1)


def fitEdge(rgb, line):
    """(line, share): the line laid to a fraction of a pixel along the edge it runs on, and the share of its length
    where that edge really lies on it."""
    x0, y0, x1, y1 = line
    if abs(x1 - x0) < abs(y1 - y0):
        (y0, x0, y1, x1), share = fitEdge(rgb.transpose(1, 0, 2), (y0, x0, y1, x1))
        return (x0, y0, x1, y1), share
    if x1 < x0:
        x0, y0, x1, y1 = x1, y1, x0, y0
    x = np.arange(max(0, int(x0)), min(rgb.shape[1], int(x1) + 1), dtype=np.float32)
    if not 100 <= len(x) < 32000:
        return line, 0.0
    slope = (y1 - y0) / (x1 - x0)
    middle = y0 + slope * (x - x0)
    top = max(0, int(middle.min()) - 14)
    strip = cv2.GaussianBlur(rgb[top:int(middle.max()) + 15, int(x[0]):int(x[-1]) + 1], (0, 0), 1.0).astype(np.float32)
    steps = np.arange(-9, 10, dtype=np.float32)
    band = cv2.remap(strip, np.broadcast_to(x - x[0], (len(steps), len(x))).copy(),
                     (middle - top + steps[:, None]).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    rise = np.abs(np.diff(cv2.blur(band, (9, 1)), axis=0)).max(2)
    at, columns = np.clip(rise.argmax(0), 1, len(rise) - 2), np.arange(len(x))
    before, peak, after = rise[at - 1, columns], rise[at, columns], rise[at + 1, columns]
    off = steps[at] + 0.5 + 0.5 * (before - after) / np.minimum(before - 2 * peak + after, -1e-3)
    clear = peak > FIT_CLEAR
    on = clear
    lean, shift = 0.0, 0.0
    for limit in (4, 2, 1.2, 1.2):
        if on.sum() < 50:
            return line, 0.0
        lean, shift = np.polyfit(x[on] - x[0], off[on], 1)
        on = clear & (np.abs(off - lean * (x - x[0]) - shift) <= limit)
    begin = y0 + slope * (float(x[0]) - x0) + shift
    return (float(x[0]), float(begin), float(x[-1]), float(begin + (slope + lean) * (x[-1] - x[0]))), float(on.mean())


FIT_CLEAR = 12          # brightness step per pixel that shows an edge
FIT_SHARE = 0.7         # of a line's length that must lie on the edge for the line to be trusted by itself
FIT_LINES = 4           # the most lines taken from one page
FIT_AGREE = 0.1         # degrees: how close the lines of a spread's two pages must be to be used together


def leanOf(line):
    """Degrees between a line and the level, or the upright, that it is nearest to."""
    lean = float(np.degrees(np.arctan2(line[3] - line[1], line[2] - line[0])))
    return (lean + 45) % 90 - 45


def bothPages(rgb, find):
    """[(name, line, share)] of the clearest lines on each page of a spread, or of the whole of any other picture.
    find(first column, last column) gives a line, or a list to choose the best of."""
    height, width = rgb.shape[:2]
    parts = [("left page", 0, width // 2), ("right page", width // 2, width)] if width > height * 1.5 else [("", 0, width)]
    lines = []
    for name, first, last in parts:
        found = find(first, last)
        seen = []
        for line in found if isinstance(found, list) else [found] if found else []:
            line = moved(line, 1, first, 0)
            fitted, share = fitEdge(rgb, line)
            length = float(np.hypot(line[2] - line[0], line[3] - line[1]))
            straight = share >= FIT_SHARE and length >= width * 0.1
            if straight and abs(leanOf(fitted) - leanOf(line)) > FIT_AGREE:
                continue  # something else that runs near it
            seen.append((straight, share ** 2 * length, (name, fitted if straight else line, share if straight else 0.0)))
        seen.sort(key=lambda item: item[:2], reverse=True)  # long, and straight all along
        lines += [item for straight, _, item in seen[:FIT_LINES] if straight] or [item for *_, item in seen[:1]]
    return lines


def pagesTurn(rgb, angle):
    """angle, read from all the print at once, settled by the clearest line of each page of a spread when the two
    say the same."""
    if rgb.shape[1] <= rgb.shape[0] * 1.5:
        return angle
    lines = bothPages(rgb, lambda first, last: levelLines(rgb[:, first:last], angle))
    leans = []
    for side in ("left page", "right page"):
        own = [(leanOf(line), line[2] - line[0]) for name, line, share in lines if name == side and share]
        if not own:
            return angle
        leans.append(float(np.average([lean for lean, _ in own], weights=[length for _, length in own])))
        debugNote(f"straight lines on the {side}: {', '.join(f'{lean:.3f}' for lean, _ in own)}; together {leans[-1]:.3f}")
    if abs(leans[0] - leans[1]) > FIT_AGREE or max(abs(lean - angle) for lean in leans) > FIT_AGREE:
        debugNote("the two pages do not say the same: kept to the rows of print")
        return angle
    return round(sum(leans) / 2, 2)


def named(what, lines):
    return [(f"{what} on the {name}" if name else what, line) for name, line, _ in lines]


def strongestLine(y, x, angle, edges=False, count=0):
    """(x, y, x, y) of the line at angle that most of the points lie on; edges: that ends a row of shapes. With a
    count, a list of that many, the strongest first."""
    if len(y) < 2:
        return [] if count else None
    slope = np.tan(np.radians(angle))
    offsets = y - x * slope
    low = offsets.min()
    places = np.round(offsets - low).astype(np.int64)
    counts = np.bincount(places).astype(np.float64)
    strength = np.abs(np.diff(counts, append=0)) if edges else counts
    if count:  # an edge a hair off the angle spreads over a few rows
        strength = np.convolve(counts, np.ones(3), "same")
    lines = []
    while len(lines) < max(count, 1) and strength.max() > 0:
        best = int(strength.argmax())
        strength[max(0, best - 12):best + 13] = 0
        on = np.sort(x[np.abs(places - best) <= 1])
        # stray points far from the rest do not make the line longer
        parts = np.split(on, np.nonzero(np.diff(on) > max(8, 0.01 * np.ptp(x)))[0] + 1)
        parts = [part for part in parts if len(part) >= 0.1 * max(map(len, parts))]
        on = np.concatenate(parts)
        while len(on) > 20:  # nor does a thin scatter that only happens to lie on it
            near, far = on[0], on[-1]
            tenth, thin = (far - near) / 10, np.histogram(on, 10)[0].max() * 0.35
            kept = on[(on > near + tenth) | ((on <= near + tenth).sum() >= thin)]
            kept = kept[(kept < far - tenth) | ((on >= far - tenth).sum() >= thin)]
            if len(kept) == len(on):
                break
            on = kept
        if len(on):
            first, last = on[0], on[-1]
            lines.append(tuple(float(v) for v in (first, low + best + first * slope, last, low + best + last * slope)))
    return lines if count else lines[0] if lines else None


def moved(line, scale=1.0, across=0, down=0):
    return line and (line[0] * scale + across, line[1] * scale + down, line[2] * scale + across, line[3] * scale + down)


def levelLines(rgb, angle, count=12):
    """The longest level edges of a picture at angle, full size: rules, pictures' edges, rows of letters."""
    soft = cv2.GaussianBlur(rgb, (0, 0), 1.5).astype(np.int16)
    down = np.abs(soft[4:, 2:-2] - soft[:-4, 2:-2]).max(2)
    across = np.abs(soft[2:-2, 4:] - soft[2:-2, :-4]).max(2)
    y, x = np.nonzero((down > INK_CONTRAST / 2) & (down > across * 2))
    # only the ridge of each edge, not its slopes
    ridge = (down[y, x] >= down[np.maximum(y - 1, 0), x]) & (down[y, x] >= down[np.minimum(y + 1, len(down) - 1), x])
    return [moved(line, 1, 2, 2) for line in strongestLine(y[ridge], x[ridge], angle, count=count)]


def straightLine(rgb, angle, inside=None):
    """The longest straight edge in the picture at angle, level or upright, as measureTilt sees it."""
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY).astype(np.int16)
    gy, gx = np.zeros_like(gray), np.zeros_like(gray)
    gy[1:-1], gx[:, 1:-1] = np.abs(gray[2:] - gray[:-2]), np.abs(gray[:, 2:] - gray[:, :-2])
    level, upright = (gy > TILT_EDGE_CONTRAST) & (gy > gx * 2), (gx > TILT_EDGE_CONTRAST) & (gx > gy * 2)
    if inside is not None:
        level, upright = level & inside, upright & inside
    y, x = np.nonzero(level)
    across = strongestLine(y, x, angle)
    y, x = np.nonzero(upright)
    down = strongestLine(x, y, -angle)
    if down and (not across or down[2] - down[0] > 1.5 * (across[2] - across[0])):
        return down[1], down[0], down[3], down[2]
    return across


def discLine(rgb, disc, angle):
    """straightLine of the print inside a disc that lies at angle."""
    x, y, radius = disc
    reach = int(radius * 0.75)
    matrix = cv2.getRotationMatrix2D((x, y), angle, 1)
    matrix[:, 2] += (reach - x, reach - y)
    inner = cv2.warpAffine(rgb, matrix, (2 * reach, 2 * reach), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
    rows, columns = np.ogrid[:2 * reach, :2 * reach]
    distance = np.hypot(columns - reach, rows - reach)
    line = straightLine(inner, 0.0, (distance < reach * 0.98) & (distance > radius * 0.2))
    if not line:
        return None
    back = cv2.invertAffineTransform(matrix)
    return (*(back @ (line[0], line[1], 1)), *(back @ (line[2], line[3], 1)))


def ringLine(x, y, radius, first, last):
    """From one place on a ring to another, in degrees clockwise from 12 o'clock."""
    first, last = np.radians(first), np.radians(last)
    return (x + radius * np.sin(first), y - radius * np.cos(first), x + radius * np.sin(last), y - radius * np.cos(last))


def sideLine(side, index, depth, slope):
    """The straight edge at slope among a side's depths, on the picture itself; index as in fourSides."""
    x = np.nonzero(depth > 0)[0]
    line = strongestLine(depth[x], x, float(np.degrees(np.arctan(slope))))
    if not line:
        return None
    x0, y0, x1, y1 = line
    far = side.shape[0] - 1
    if index % 2:
        y0, y1 = far - y0, far - y1
    return (x0, y0, x1, y1) if index < 2 else (y0, x0, y1, x1)


SIDE_NAMES = "top", "bottom", "left", "right"


# The Compact Disc Digital Audio logo is stamped on nearly every disc, always the right way up: where it is found
# it is the surest sign of how the disc should lie. Its shape is matched at every angle, by the direction of
# the edges rather than their brightness, so a faint embossing counts as much as black ink.
LOGO_PNG = (
    "iVBORw0KGgoAAAANSUhEUgAAAHIAAABOCAAAAADZDh13AAAUpElEQVRo3j1aaXMc13V9a3fPisFGEgS3SExEx4lTifMpVan8n/zM"
    "5Fs+uFKOXY5kS5TEDQSxzd7LW3LOfaOAIGYw3f2Wu5x7zn3Qf8jJ5qyUVklnjReVFd4klQ2u6JwPH2q5LeuMF4P7+ZV5qzEJL5rX"
    "lLIq4kNc53AyHn5TMkbg77zglHyQZULNmXDVRI6FV5WTUuVB/EwYmd8qZaPKHVxNShgVL7wtZ8xkcCtXIfdgXIU1cGYMn41NuNnw"
    "biWDZT6rFWdUlh9iHQYryTIbd497EveIzyLH5Le2hoMZXsyypJTlYT4uhsq0R7mX83MtiablHGXGyA1gwdiX4WicTK5xWAxnLB+S"
    "+zNXgDtxPWaxVC725t607EWWUgxpLYZ0qlyWqRTv4T9zeAiGphUwUBQ70/J8XpyjZSjaMZXlY0oxnypGwa/msDFZMh42fO/UYZbD"
    "Nc7K6ICh4FJ+XkKL09Ca8Al8hwhCcDHIMKPYEUHEgMMNRsZgiOGFS04SgLwny2ROi4MkiPDGJIlRnSLeMUwjxoarNIw9wK7G2JAj"
    "duWt6mFJa40JOUXr7BC1DS5m78wGVxos2YTBDtpWps9BJRdKPLisi6sY0aZ4A17tcQsCHm6tK6Pr9n6tBjWaNs5u1t2Q/KTx/uY6"
    "N9NjZ/Rd1AututuTfF+pGSZ/98lPXo2t6a/aOOSnzqv7q3Q2zc7Cv9kphm9KVrJLMk8Zt7sZuQFzDst3R994re7+NDraXIfnX9v4"
    "7vOFTz/tvnqdPvwuHH/V1OrjHzcXfzPK3938tt5/v/zqq/mn/1qbs+OJVT+8e2XDjXauqX7Y/5tLju6HLyV4JR4YfPAfNn3/cNRE"
    "7eGx77pL3wzfb/9urm9vmmS+vL144avxfy77ur0d35wG3f7lz/rUuHgzNLM36ePt67TML9btkMzu3fnTadz2VX908erKjhhrJQlo"
    "WUuf5xJ5xrnNjskWlXuyUBNl7DraoJ+8eTp21w9zmOTZxUY5e3EZb/fq81XtA4KkC20cPx4d+eWPz/711/4qmm4NO5nJzOh+PDJV"
    "ZL4Uo0pmS0Thi8GqdUs7M2PVzLfAqt72OgbMrfZcXW8bn7vt8W9eXn/Y3Vy+QsJhhKDaXXf6dHR/O5u/0Df3CCqfcwiMsS7lXhIH"
    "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"
    "MVzE+QAAAABJRU5ErkJggg=="
)
# The same logo, drawn in outline (dark lines on the disc colour), as stamped on some discs.
LOGO_OUTLINE_PNG = (
    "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"
)
LOGO_WIDTH = 114 / 735.0          # of the disc's radius
LOGO_OUTLINE_WIDTH = 314 / 1394.0   # the same, for the outline drawing
LOGO_WORK = 500                   # the disc's radius in pixels while it is searched
LOGO_ANGLE_STEP = 6
LOGO_SCALES = (0.85, 1.0, 1.18)
LOGO_MIN_SCORE = 0.33             # false finds on discs without it stayed under 0.29, real ones were over 0.37
LOGO_MIN_LEAD = 1.08              # and the best must stand clear of the best somewhere else


def logoField(image):
    """Edge directions, doubled so that an edge and its mirror image agree, weighted by how strong each edge is
    compared with the ones around it: (cos, sin, weight)."""
    checkStop()
    blurred = cv2.GaussianBlur(image.astype(np.float32), (0, 0), 1.2)
    gx, gy = cv2.Sobel(blurred, cv2.CV_32F, 1, 0), cv2.Sobel(blurred, cv2.CV_32F, 0, 1)
    strength = np.hypot(gx, gy) + 1e-3
    weight = np.minimum(strength / (cv2.GaussianBlur(strength, (0, 0), 10.0) + 3.0), 3.0)
    doubled = (gx + 1j * gy) ** 2 / (strength * strength)
    return ((weight * doubled.real).astype(np.float32), (weight * doubled.imag).astype(np.float32),
            weight.astype(np.float32))


def logoMatches(gray, disc, work, angles, scales, centre=None, reach=None, drawings=(0, 1)):
    """[(score, angle, scale, x, y, drawing)] best first: the logo (drawing 0 solid, 1 outline) turned
    counter-clockwise by angle, found at (x, y)."""
    x, y, radius = disc
    ratio = work / radius
    small = cv2.resize(gray, None, fx=ratio, fy=ratio, interpolation=cv2.INTER_AREA)
    cos, sin, weight = logoField(small)
    templates = [(LOGO_PNG, LOGO_WIDTH), (LOGO_OUTLINE_PNG, LOGO_OUTLINE_WIDTH)]
    rows, columns = np.mgrid[:small.shape[0], :small.shape[1]]
    found = []
    for drawing, scale in [(d, scale) for d in drawings for scale in scales]:
        png, width = templates[drawing]
        template = cv2.imdecode(np.frombuffer(base64.b64decode(png), np.uint8), cv2.IMREAD_GRAYSCALE)
        unit = width * work / template.shape[1]
        sized = cv2.resize(template, None, fx=unit * scale, fy=unit * scale, interpolation=cv2.INTER_AREA)
        tc, ts, _ = logoField(sized)
        height, width = sized.shape
        side = int(np.hypot(height, width)) + 4
        crowd = cv2.matchTemplate(weight * weight, np.ones((side, side), np.float32), cv2.TM_CCORR)
        mapRows, mapColumns = rows[:crowd.shape[0], :crowd.shape[1]], columns[:crowd.shape[0], :crowd.shape[1]]
        far = np.hypot(mapColumns + side / 2 - x * ratio, mapRows + side / 2 - y * ratio) / work
        allowed = (far > 0.3) & (far < 0.93)
        if centre is not None:
            allowed = np.hypot(mapColumns + side / 2 - centre[0] * ratio,
                               mapRows + side / 2 - centre[1] * ratio) < reach * ratio

        def match(angle):
            matrix = cv2.getRotationMatrix2D((width / 2, height / 2), angle, 1)
            matrix[0, 2] += (side - width) / 2
            matrix[1, 2] += (side - height) / 2
            c = cv2.warpAffine(tc, matrix, (side, side), flags=cv2.INTER_LINEAR)
            s = cv2.warpAffine(ts, matrix, (side, side), flags=cv2.INTER_LINEAR)
            turn = np.radians(-2 * angle)  # the edge directions turn with the picture
            c, s = (c * np.cos(turn) - s * np.sin(turn)).astype(np.float32), (c * np.sin(turn) + s * np.cos(turn)).astype(np.float32)
            own = float(np.sqrt((c * c + s * s).sum()))
            score = (cv2.matchTemplate(cos, c, cv2.TM_CCORR) + cv2.matchTemplate(sin, s, cv2.TM_CCORR)) / (
                own * np.sqrt(np.maximum(crowd, 0)) + 1e-6)
            score = np.where(allowed & np.isfinite(score), score, -1)
            _, best, _, place = cv2.minMaxLoc(score)
            return (float(best), angle, scale, (place[0] + side / 2) / ratio, (place[1] + side / 2) / ratio, drawing)

        checkStop()
        with concurrent.futures.ThreadPoolExecutor(OCR_AT_ONCE) as pool:
            found += pool.map(match, angles)
    return sorted(found, reverse=True)


def readCdLogoAngle(gray, disc):
    """Degrees to pass to straightenImage so that the disc's Compact Disc logo stands level, or None when it
    is not found."""
    checkStop()
    found = logoMatches(gray, disc, LOGO_WORK, range(0, 360, LOGO_ANGLE_STEP), LOGO_SCALES)
    best = found[0]
    rival = next((other for other in found if abs((other[1] - best[1] + 180) % 360 - 180) > 20
                  or np.hypot(other[3] - best[3], other[4] - best[4]) > disc[2] * 0.12), None)
    debugNote(f"Compact Disc logo: best match {best[0]:.2f} at {-best[1] % 360} degrees, "
              f"next best {rival[0] if rival else 0:.2f}")
    if best[0] < LOGO_MIN_SCORE or (rival and best[0] < rival[0] * LOGO_MIN_LEAD):
        return None
    # found roughly: look again, finely, in the small patch around it
    near = logoMatches(gray, disc, 700, [best[1] + step for step in range(-6, 7)],
                       [best[2] * factor for factor in (0.94, 1.0, 1.06)], (best[3], best[4]), disc[2] * 0.1, (best[5],))
    angle = near[0][1] if near else best[1]
    logo, lean, half = near[0] if near else best, np.radians(-angle), disc[2] * 0.2
    levelBy(lambda: [("the Compact Disc logo", (logo[3] - half * np.cos(lean), logo[4] - half * np.sin(lean),
                                                logo[3] + half * np.cos(lean), logo[4] + half * np.sin(lean)))])
    return round(float((-angle + 180) % 360 - 180), 2)


def refineDiscAngle(rgb, disc, angle):
    """The logo and text readers are good to about a degree: the straight print inside the rim text settles
    the rest."""
    checkStop()
    x, y, radius = disc
    reach = int(radius * 0.75)
    rows, columns = np.ogrid[:2 * reach, :2 * reach]
    for _ in range(2):
        matrix = cv2.getRotationMatrix2D((x, y), angle, 1)
        matrix[:, 2] += (reach - x, reach - y)
        inner = cv2.warpAffine(rgb, matrix, (2 * reach, 2 * reach), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
        inner[np.hypot(columns - reach, rows - reach) > reach] = 128
        rest = measureTilt(inner)
        if not rest or abs(rest) > DISC_NEAR_UPRIGHT:
            break
        angle = round(angle + rest, 2)
    return angle


def discBox(rgb, centre, radius, fill):
    """(left, top, right, bottom) around the disc as it is seen, side by side: a scan is rarely quite round.
    A side never comes more than 2% inside the circle, so a clear rim that hardly shows is not shaved."""
    checkStop()
    height, width = rgb.shape[:2]
    x, y = centre
    rows, columns = np.ogrid[:height, :width]
    distance = np.hypot(columns - x, rows - y)
    difference = np.abs(cv2.GaussianBlur(rgb, (3, 3), 0).astype(np.int16) - np.array(fill, np.int16)).max(2)
    around = difference[distance > radius * 1.04]
    noise = np.percentile(around, 75) if len(around) else 0
    seen = ((difference > min(30, max(DISC_EDGE_MIN, 2 * noise))) & (distance <= radius * 1.02)).astype(np.uint8)
    seen = cv2.morphologyEx(seen, cv2.MORPH_OPEN, np.ones((2, 2), np.uint8))
    # a soft shadow beside the disc differs from the lid too: the rim itself is where a sharp edge is
    edges = cv2.Canny(cv2.GaussianBlur(cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY), (5, 5), 1.5), 15, 40)
    edges[(distance > radius * 1.02) | (distance < radius * 0.95)] = 0
    _, labels, stats, _ = cv2.connectedComponentsWithStats(edges)
    long = np.hypot(stats[:, 2], stats[:, 3]) >= radius * 0.05  # not dust or the grain of the lid
    long[0] = False
    rim = long[labels]
    if (rim.sum(0) >= 3).any() and (rim.sum(1) >= 3).any():
        seen &= (np.maximum.accumulate(rim, 1) & np.maximum.accumulate(rim[:, ::-1], 1)[:, ::-1]
                 & np.maximum.accumulate(rim, 0) & np.maximum.accumulate(rim[::-1], 0)[::-1]).astype(np.uint8)
    across, down = np.flatnonzero(seen.sum(0) >= 3), np.flatnonzero(seen.sum(1) >= 3)
    if not len(across) or not len(down):
        across, down = (0, width - 1), (0, height - 1)
    inset, margin = radius * (0.95 if rim.any() else 0.98), max(2, round(radius * 0.004))  # the rim's soft outer pixels stay inside
    left, top = int(min(across[0] - margin, x - inset)), int(min(down[0] - margin, y - inset))
    right, bottom = int(np.ceil(max(across[-1] + margin + 1, x + inset))), int(np.ceil(max(down[-1] + margin + 1, y + inset)))
    # each side where the rim is: a scan is not always round, and a forced square leaves bare lid
    return (max(0, left), max(0, top), min(width, right), min(height, bottom))


def analyzeDisc(rgb, level, crop):
    checkStop()
    """analyzeImage's answer for a CD, otherwise None. A disc is never cut: without readable text it keeps
    its angle and is cropped to its outline."""
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    disc = findCompactDisc(gray)
    if not disc:
        return None
    height, width = gray.shape
    rows, columns = np.ogrid[:height, :width]
    outside = rgb[np.hypot(columns - disc[0], rows - disc[1]) > disc[2] * 1.04]
    if len(outside) < 500:  # the disc fills the scan
        outside = np.concatenate((rgb[1], rgb[-2], rgb[:, 1], rgb[:, -2]))
    fill = DiscFill(int(value) for value in np.median(outside, axis=0))
    if (np.abs(outside.astype(np.int16) - np.array(fill, np.int16)).max(1) < 25).mean() < 0.6:
        return None  # and lies on a plain background
    if max(fill) - min(fill) > 40:  # a lid is never coloured: this is a round design on a printed page
        return None

    def bareHub(x, y, radius):
        """A CD shows bare background through its hole; a round design does not."""
        hub = gray[np.hypot(columns - x, rows - y) < radius * 0.11]
        return np.percentile(hub, 95) - np.percentile(hub, 5) <= 40

    if not bareHub(*disc):  # the circle finder may be off by more than the hole's rim is away
        disc = fitDiscOutline(rgb, disc, fill)
        if not bareHub(*disc):
            return None
    debugStep("disc found", rgb, [(int(disc[0] - disc[2]), int(disc[1] - disc[2]),
                                   int(disc[0] + disc[2]), int(disc[1] + disc[2]))])
    angle = 0.0
    if level:
        STOP_LOCAL.guide = None
        angle, reader = readCdLogoAngle(gray, disc), "the Compact Disc logo"
        if angle is None:
            angle, reader = readDiscAngle(gray, disc), "the printed text"
        if angle is not None:
            if reader == "the printed text" and abs(angle) <= DISC_NEAR_UPRIGHT:
                # recognition of small pixel print is noisy: a disc that reads as nearly upright is levelled
                # by the straight print alone, which is exact
                angle = refineDiscAngle(rgb, disc, 0.0) or angle
            else:
                rough, angle = angle, refineDiscAngle(rgb, disc, angle)
                if angle != rough:
                    STOP_LOCAL.guide = None  # the straight print settled it
        if angle is None:
            angle, reader = readHubAngle(gray, fitDiscOutline(rgb, disc, fill)), "the print around the hole"
        if angle is None:
            angle, reader = readDiscWords(gray, fitDiscOutline(rgb, disc, fill)), "the straight words"
        if angle is None:
            angle, reader = readLogoAngle(gray, fitDiscOutline(rgb, disc, fill)), "the title logo"
        if angle is None:
            rows, columns = np.ogrid[:height, :width]
            inside = np.hypot(columns - disc[0], rows - disc[1]) < disc[2] * 0.8
            found, gain = rowTilt(printMask(rgb) & inside, 12.0)
            if gain >= INK_DISC_GAIN:
                angle, reader = found, "the rows of print"
        debugNote(f"disc angle {angle} read from {reader}" if angle is not None else "disc: no readable text")
        angle = angle or 0.0
        if angle and not STOP_LOCAL.guide:
            printed = angle
            levelBy(lambda: [("a straight line in the disc's print", discLine(rgb, disc, printed))])
    angle = angle if abs(angle) >= TILT_MIN_APPLIED else 0.0
    box = (0, 0, width, height)
    if crop:
        matrix = cv2.getRotationMatrix2D((width / 2, height / 2), angle, 1)
        centreX, centreY, radius = fitDiscOutline(rgb, disc, fill)
        turned = cv2.warpAffine(rgb, matrix, (width, height), borderValue=fill)
        box = discBox(turned, matrix @ (centreX, centreY, 1), radius, fill)
    if debugRecording():
        matrix = cv2.getRotationMatrix2D((width / 2, height / 2), angle, 1)
        debugStep(f"disc turned {angle}, crop", cv2.warpAffine(rgb, matrix, (width, height), borderValue=fill), [box])
    return angle, width, height, box, fill, 0.0


def findHubHole(gray):
    """(x, y, radius) of the bare round hole in the middle of a close-up of a disc's hub, or None."""
    checkStop()
    height, width = gray.shape
    middle = gray[height * 9 // 20:height * 11 // 20, width * 9 // 20:width * 11 // 20]
    if np.median(middle) < 220:
        return None
    for drop in (20, 28, 35):  # the disc's own shadow can dim one side of the hole
        _, labels, stats, centres = cv2.connectedComponentsWithStats((gray > np.median(middle) - drop).astype(np.uint8))
        label = labels[height // 2, width // 2]
        if not label:
            continue
        left, top, across, down, area = stats[label]
        x, y = centres[label]
        if (abs(across - down) < 0.08 * across and abs(area / (np.pi * across * down / 4) - 1) < 0.08
                and left > 0 and top > 0 and left + across < width and top + down < height
                and 0.2 < across / min(width, height) < 0.6
                and np.hypot(x - width / 2, y - height / 2) <= 0.1 * min(width, height)):
            return float(x), float(y), (across + down) / 4
    return None


NUMBER_NEAR = 15        # degrees: letters read with the number shift its middle
MATRIX_HOLE = 130       # px: the hole's radius a close-up is brought down to


def readMatrixAngle(gray, hole):
    """Degrees that bring a hub close-up's stamped matrix number to the top, or None. Stamped digits are
    read badly, so the ring is read in narrow bands many ways over, and the place where words keep being
    found is where the number is. Its tops point outwards, as matrix numbers are stamped."""
    checkStop()
    if hole[2] > MATRIX_HOLE:  # a finer scan is brought to the size the letters are looked for at
        ratio = MATRIX_HOLE / hole[2]
        gray = cv2.resize(gray, None, fx=ratio, fy=ratio, interpolation=cv2.INTER_AREA)
        hole = tuple(value * ratio for value in hole)
    else:
        ratio = 1.0
    x, y, radius = hole
    perPixel = 1.0 / (radius * 2.7)  # radians per strip column
    radii = np.arange(radius * 3.6, radius * 2.2, -1.0)
    turns = np.arange(0, 2 * np.pi * 1.2, perPixel) - np.pi
    strip = cv2.remap(gray, (x + radii[:, None] * np.sin(turns[None])).astype(np.float32),
                      (y - radii[:, None] * np.cos(turns[None])).astype(np.float32), cv2.INTER_CUBIC)
    around = int(round(2 * np.pi / perPixel))

    def apart(a, b):
        return (a - b + 180) % 360 - 180

    def level(ends):
        """The angle of the line from the start of the print to its end."""
        line = []
        for along, row in ends:
            at, reach = along * perPixel - np.pi, radius * 3.6 - row
            line += [float(x + reach * np.sin(at)) / ratio, float(y - reach * np.cos(at)) / ratio]
        levelBy(lambda: [("the matrix number's start and end", tuple(line))])
        return float(np.degrees(np.arctan2(line[3] - line[1], line[2] - line[0])))

    piece = len(turns) // 4
    pieces = {}
    for number in range(5):  # plainly printed letters are read at once, in the full height of the ring
        start = max(0, number * piece - 60)
        part = strip[:, start:(number + 1) * piece + 60]
        if part.shape[1] < 100:
            continue
        part = cv2.createCLAHE(2.0, (8, 8)).apply(part)
        for scale in (1, 2, 3):
            big = cv2.resize(part, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC)
            pieces[f"o{scale}_{number}"] = (start, part.shape[1], scale, big)
            pieces[f"i{scale}_{number}"] = (start, part.shape[1], scale, big[::-1, ::-1])
    clear = []  # (way up, number, column)
    for name, (_, words) in recogniseText([(name, item[3]) for name, item in pieces.items()]).items():
        start, width, scale, _ = pieces[name]
        clear += [(name[0], word, start + (centre / scale if name[0] == "o" else width - centre / scale))
                  for text, centre in words for word in re.findall(r"\d{4,}", text) if isReadable(word)]
    for way, word, column in sorted(clear, key=lambda item: -len(item[1])):
        same = [other for other in clear if other[:2] == (way, word) and abs(apart(*(np.degrees(c * perPixel) for c in (other[2], column)))) <= NUMBER_NEAR]
        ends = printEnds(strip, column, around) if len(same) >= 2 else None
        if ends:
            debugNote(f"matrix close-up: the number is read clearly, {len(same)} times")
            return round(float(apart(level(ends) - (0 if way == "o" else 180), 0)), 2)
    pieces = {}
    for row in range(0, len(radii) - 40, 40):
        for number in range(5):
            start = max(0, number * piece - 60)
            part = strip[row:row + 80, start:(number + 1) * piece + 60]
            if part.shape[1] < 100:
                continue
            soft = cv2.GaussianBlur(part, (0, 0), 1.2)
            inked = cv2.adaptiveThreshold(soft, 255, cv2.ADAPTIVE_THRESH_GAUSSIAN_C, cv2.THRESH_BINARY_INV, 21, -4)
            for kind, image in (("c", cv2.createCLAHE(2.0, (8, 8)).apply(part)), ("t", inked)):
                for scale in (2, 3):
                    big = cv2.resize(image, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC)
                    pieces[f"o{kind}{scale}_{row}_{number}"] = (start, part.shape[1], scale, big)
                    pieces[f"i{kind}{scale}_{row}_{number}"] = (start, part.shape[1], scale, big[::-1, ::-1])
    found, rows = [], []  # degrees clockwise from 12 o'clock and band, one for each word read
    for name, (_, words) in recogniseText([(name, item[3]) for name, item in pieces.items()]).items():
        start, width, scale, _ = pieces[name]
        for word, centre in words:
            if len(word) >= 2 and word.isascii() and word.isalnum():
                column = centre / scale if name[0] == "o" else width - centre / scale
                found.append(np.degrees((start + column) * perPixel - np.pi))
                rows.append(int(name.split("_")[1]))

    groups = [[other for other in found if abs(apart(other, one)) <= 6] for one in found]
    best = max(groups, key=len, default=[])
    rival = max((len(group) for group in groups if group and abs(apart(group[0], best[0])) > 30), default=0)
    debugNote(f"matrix close-up: {len(best)} readings in one place, {rival} elsewhere")
    if len(best) < 5 or len(best) < rival * 3:
        return None
    turn = float(best[0] + np.median([apart(other, best[0]) for other in best]))
    # the words read may be only one end of the number: take the middle of the whole run of letters there
    row = int(np.median([row for row, at in zip(rows, found) if at in best]))
    soft = cv2.GaussianBlur(strip[row:row + 80], (0, 0), 1.2)
    inked = cv2.adaptiveThreshold(soft, 255, cv2.ADAPTIVE_THRESH_GAUSSIAN_C, cv2.THRESH_BINARY, 21, -4)
    letters = sorted((left, left + across) for left, _, across, down, area
                     in cv2.connectedComponentsWithStats(inked)[2][1:]
                     if 12 <= down <= 40 and across <= 40 and area >= 30)
    runs = []
    for left, right in letters:
        if runs and left - runs[-1][1] <= 45:  # a space in the number is narrower than this
            runs[-1][1] = max(runs[-1][1], right)
        else:
            runs.append([left, right])
    column = (np.radians(turn) + np.pi) / perPixel
    near = [run for run in runs if run[0] - 45 <= column <= run[1] + 45]
    ends = turn - 10, turn + 10
    if near:
        run = max(near, key=lambda run: run[1] - run[0])
        turn = float(np.degrees(sum(run) / 2 * perPixel - np.pi))
        ends = [float(np.degrees(end * perPixel - np.pi)) for end in run]
    else:  # dark letters, or none that stand alone
        whole = printEnds(strip, column, around)
        if whole:
            return round(level(whole), 2)
    x, y, radius = (value / ratio for value in hole)
    levelBy(lambda: [("the matrix number's start and end", ringLine(x, y, radius * 2.9, *ends))])
    return round(float(apart(turn, 0)), 2)


def findHubRing(gray):
    """(x, y, radius) of the round white middle of a hub close-up, hole and collar together, or None."""
    checkStop()
    height, width = gray.shape
    middle = gray[height * 9 // 20:height * 11 // 20, width * 9 // 20:width * 11 // 20]
    if np.median(middle) < 220:
        return None
    outlines, _ = cv2.findContours((gray > np.median(middle) - 35).astype(np.uint8), cv2.RETR_EXTERNAL,
                                   cv2.CHAIN_APPROX_SIMPLE)
    for outline in outlines:
        left, top, across, down = cv2.boundingRect(outline)
        if (cv2.pointPolygonTest(outline, (width / 2, height / 2), False) > 0
                and abs(across - down) < 0.08 * across and 0.3 < across / min(width, height) < 0.6
                and abs(cv2.contourArea(outline) / (np.pi * across * down / 4) - 1) < 0.08
                and left > 0 and top > 0 and left + across < width and top + down < height):
            return left + across / 2, top + down / 2, (across + down) / 4
    return None


def readLogoPairAngle(gray, ring):
    """Degrees that level the two Compact Disc logos facing each other across a hub, or None."""
    checkStop()
    x, y, radius = ring
    disc, scales = (x, y, radius * 2.9), (0.75, 0.82, 0.9, 1.0, 1.1)
    first = logoMatches(gray, disc, disc[2] * 2, range(0, 360, 6), scales, drawings=(0,))[0]
    if first[0] < 0.18:
        return None
    first = logoMatches(gray, disc, disc[2] * 2, range(first[1] - 6, first[1] + 7, 2), scales,
                        (first[3], first[4]), radius * 0.2, (0,))[0]
    other = logoMatches(gray, disc, disc[2] * 2, range(first[1] + 172, first[1] + 189, 2), scales,
                        (2 * x - first[3], 2 * y - first[4]), radius * 0.45, (0,))[0]
    debugNote(f"Compact Disc logos: matches {first[0]:.2f} and {other[0]:.2f}")
    if other[0] < 0.12 or abs((other[1] - first[1]) % 360 - 180) > 8:
        return None
    start, end = sorted(((first[3], first[4]), (other[3], other[4])))
    lean = float(np.degrees(np.arctan2(end[1] - start[1], end[0] - start[0])))
    levelBy(lambda: [("the two Compact Disc logos", (*start, *end))])
    return round((lean + 45) % 90 - 45, 2)


def analyzeCloseUp(rgb):
    """analyzeImage's answer for a close-up of a disc's hub: turned by its matrix number or logos, and cut
    only past the corners the turn leaves empty."""
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    hole = findHubHole(gray)
    angle, reader = hole and readMatrixAngle(gray, hole), "the matrix number"
    if angle is None:
        ring = findHubRing(gray)
        angle, reader = ring and readLogoPairAngle(gray, ring), "the two Compact Disc logos"
    if angle is None:
        return None
    height, width = gray.shape
    border = np.concatenate((rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]))
    fill = DiscFill(int(value) for value in np.median(border, axis=0))
    debugNote(f"disc angle {angle} read from {reader}")
    box = (0, 0, width, height)
    if CROP_GAPS:
        sin, cos = abs(np.sin(np.radians(angle))), abs(np.cos(np.radians(angle)))
        wide, high = (width * cos - height * sin) / (cos ** 2 - sin ** 2), (height * cos - width * sin) / (cos ** 2 - sin ** 2)
        if abs(angle) < 30 and min(wide, high) > 0:
            across, down = int(np.ceil((width - wide) / 2)), int(np.ceil((height - high) / 2))
            box = (max(across, 0), max(down, 0), width - max(across, 0), height - max(down, 0))
        if reader == "the matrix number":  # the corners are never cut at the cost of the ring with the print
            x, y, reach = *hole[:2], hole[2] * 3.6
            if x - reach < box[0] or y - reach < box[1] or x + reach > box[2] or y + reach > box[3]:
                box = (0, 0, width, height)
    return angle, width, height, box, fill, 0.0


def straightSize(width, height, angle, paper=None, skew=0.0):
    """(width, height) of straightenImage's result, before which any scanner white is taken off the size."""
    if isinstance(paper, DiscFill) or not (angle or skew):
        return width, height
    sin, cos = abs(np.sin(np.radians(angle))), np.cos(np.radians(angle))
    canvasWidth, canvasHeight = int(np.ceil(width * cos + height * sin)), int(np.ceil(height * cos + width * sin))
    if paper:
        return canvasWidth, canvasHeight
    lean = abs(np.tan(np.radians(skew))) * height / 2
    marginX = int(np.ceil((canvasWidth - (width * cos - height * sin)) / 2 + lean)) + 1
    marginY = int(np.ceil((canvasHeight - (height * cos - width * sin)) / 2)) + 1
    return canvasWidth - 2 * marginX, canvasHeight - 2 * marginY


SLIGHT_TURN = 1.0       # degrees: up to here the scanner white left around a scan is taken off before the turn
SCAN_MARGIN = 8         # px: the most scanner white that counts as such


def keepsWhole(angle, paper, skew):
    """A slight turn of a picture with no paper around it."""
    return (paper is None and not isinstance(angle, Balanced)
            and abs(angle) <= SLIGHT_TURN and abs(skew) <= SLIGHT_TURN)


def whiteMargins(image):
    """Depth of the thin scanner white, or shadow of the paper's edge, at the top, bottom, left and right."""
    colour = image if image.ndim == 3 else image[..., None]
    depths = []
    for side in (colour, colour[::-1], colour.swapaxes(0, 1), colour.swapaxes(0, 1)[::-1]):
        band = side[:SCAN_MARGIN + 1, :, :3].astype(np.int16)
        white = (band.min(2) > 190) & (band.max(2) - band.min(2) < 30)
        inner = side[SCAN_MARGIN + 4:SCAN_MARGIN + 9, :, :3]
        shadow = (band.max(2) < 110) & (band.max(2) < np.median(inner.max(2), axis=0) - 60)
        dark = np.cumprod(shadow, axis=0).sum(0)
        if np.mean(dark > 0) < 0.5:  # a paper edge shadows most of its side; less is print reaching the border
            dark[:] = 0
        run = np.maximum(np.cumprod(white, axis=0).sum(0), dark)  # turned, a shadow would draw a line inside
        thin = run[run <= SCAN_MARGIN]  # white that goes on is print, not a margin
        deep = int(np.percentile(thin, 99)) if len(thin) > len(run.ravel()) // 2 else 0
        # a tipped margin is deepest at one corner: take it there too, with the soft pixels behind the white
        depths.append(deep + 4 if deep else 0)
    return depths


def straightenImage(image, angle, paper=None, skew=0.0, replicate=False):
    checkStop()
    """Rotate upright. The blank wedges are filled with paper colour; with no paper they are cut off."""
    if (angle or skew) and keepsWhole(angle, paper, skew):
        top, bottom, left, right = whiteMargins(image)  # scanner white would end up inside the cut
        image = image[top:image.shape[0] - bottom, left:image.shape[1] - right]
    height, width = image.shape[:2]
    if isinstance(paper, DiscFill):
        matrix = cv2.getRotationMatrix2D((width / 2, height / 2), angle, 1)
        return warpImage(image, matrix, (width, height), paper)
    sin, cos = abs(np.sin(np.radians(angle))), np.cos(np.radians(angle))
    canvasWidth, canvasHeight = int(np.ceil(width * cos + height * sin)), int(np.ceil(height * cos + width * sin))
    matrix = cv2.getRotationMatrix2D((width / 2, height / 2), angle, 1)
    matrix[0, 2] += (canvasWidth - width) / 2
    matrix[1, 2] += (canvasHeight - height) / 2
    if skew:  # shear rows until the uprights are vertical; one resample together with the rotation
        slope = float(np.tan(np.radians(skew)))
        matrix[0] += slope * matrix[1]
        matrix[0, 2] -= slope * canvasHeight / 2
    if replicate and paper:
        return cv2.warpAffine(image, matrix, (canvasWidth, canvasHeight), flags=cv2.INTER_CUBIC,
                              borderMode=cv2.BORDER_REPLICATE)
    rotated = warpImage(image, matrix, (canvasWidth, canvasHeight), paper or 0)
    if paper:
        return rotated
    lean = abs(np.tan(np.radians(skew))) * height / 2
    marginX = int(np.ceil((canvasWidth - (width * cos - height * sin)) / 2 + lean)) + 1
    marginY = int(np.ceil((canvasHeight - (height * cos - width * sin)) / 2)) + 1
    return rotated[marginY:canvasHeight - marginY, marginX:canvasWidth - marginX]


def countBrightLines(gray, maxDepth=LINE_MAX_DEPTH, partCount=LINE_PARTS, minLevel=None, page=False):
    """Lines to cut from the top of gray: each is brighter than the pixels just inside it."""
    checkStop()
    depth = min(maxDepth, gray.shape[0] // 4)
    parts = np.array_split(gray[:depth + LINE_GAP], partCount, axis=1)
    medians = np.stack([np.median(part, axis=1) for part in parts], axis=1)
    brighter = medians[:depth] - medians[LINE_GAP:depth + LINE_GAP] > LINE_THRESHOLD
    bright = brighter.any(1)
    if minLevel is not None:
        bright = brighter.mean(1) >= THIN_LINE_SHARE  # a scanner's line runs along the side, not at a bright spot of print  # edge of a scan with no paper strip: cut a thin white line or nothing
        if page:  # on a page lying on a lid, noise in a dark print is no line
            bright &= medians[:depth].max(axis=1) >= minLevel
        count = depth if bright.all() else int(np.argmin(bright))
        if not (0 < count <= THIN_LINE_MAX and medians[:count].max() >= minLevel):
            return 0
        # a scanner's line looks alike all along the side; print that reaches the edge does not
        return count if not page or np.ptp(medians[min(1, count - 1)]) <= LINE_EVEN else 0
    return depth if bright.all() else int(np.argmin(bright))


def isScan(image):
    """Scanners record 150 dpi or more; screenshots say 72, 96, 144 or nothing. Editors often rewrite a scan's dpi
    to 96, but no screenshot is as large on its short side as a scanned booklet or cover."""
    return float(image.info.get("dpi", (0, 0))[0]) >= 150 or min(image.size) >= SCAN_SHORT_SIDE


SCAN_SHORT_SIDE = 2200       # px: phone and desktop screenshots stay below this on their short side


def isBlank(strip):
    """True when a strip along a border (rows from it, columns along it) holds next to nothing."""
    if len(strip) < 4:
        return True
    shades = strip.astype(np.int16)
    return float((np.abs(shades - np.median(shades)) > 40).any(0).mean()) <= 0.2


LEAN_FLOOR = 4          # px: the least a thin strip of white lid at a side must be to show its slant
LEAN_SEARCH = 12        # rows after the first change searched for the strip's edge
LEAN_AGREE = 0.35       # degrees: how alike the two sides' slants must be


def leaningSides(rgb, background):
    """(0, skew) for a picture whose print lies level but whose two sides lean the same way, shown by thin
    strips of white lid that widen along them (the print itself has no line to give the lean), else None."""
    checkStop()
    if not background[0].min() > PAPER_MIN_BRIGHTNESS - 50:
        return None
    slants = []
    for side, sign in zip(fourSides(rgb)[2:], (-1, 1)):  # left, right
        depth = edgeDepths(side, background, LEAN_SEARCH)
        fit = fitSideLine(depth, side.shape[0], LEAN_FLOOR)
        if not fit or fit[1] < EDGE_TRUSTED_TOP * 1.5 * side.shape[1]:
            return None
        slants.append(sign * float(np.degrees(np.arctan(fit[0]))))
    if abs(measureTilt(rgb)) > TILT_MIN_APPLIED or abs(slants[0] - slants[1]) > LEAN_AGREE:
        return None
    skew = (slants[0] + slants[1]) / 2
    levelBy(lambda: [(f"the item's {SIDE_NAMES[index]} edge", sideLine(
        fourSides(rgb)[index], index, np.nan_to_num(edgeDepths(fourSides(rgb)[index], background, LEAN_SEARCH)),
        np.tan(np.radians(slants[index - 2])) * (-1, 1)[index - 2])) for index in (2, 3)])
    debugNote(f"the print lies level, the left and right sides lean {slants[0]:.2f} and {slants[1]:.2f}")
    return (0.0, skew) if EDGE_MIN_SKEW <= abs(skew) < EDGE_MAX_SKEW else None


PALE_STEP = 1.5          # brightness levels paper stands above a white lid


def paleItem(rgb):
    """Mask of one rectangle of paper only a little lighter than the scanner lid, or None."""
    gray = cv2.GaussianBlur(cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY).astype(np.float32), (0, 0), 3)
    lid = np.median(gray)  # the lid takes up most of the picture
    mask = cv2.morphologyEx((gray > lid + PALE_STEP).astype(np.uint8), cv2.MORPH_OPEN, np.ones((9, 9), np.uint8))
    count, labels, stats, _ = cv2.connectedComponentsWithStats(mask)
    if count < 2:
        return None
    biggest = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
    left, top, across, down, area = stats[biggest]
    item = (labels == biggest).astype(np.uint8)
    contours, _ = cv2.findContours(item, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    hull = cv2.convexHull(np.vstack(contours))  # dark print inside and at the edges belongs to it
    solid = cv2.contourArea(hull) / np.prod(cv2.minAreaRect(hull)[1])
    if solid < 0.95 or not 0.1 < across * down / gray.size < 0.5:
        return None
    cv2.fillConvexPoly(item, hull, 1)
    return item * 255


VOID_MAX = 8             # brightness: the black a scanner's software fills the corners of a turned scan with
VOID_LID_SHARE = 0.9     # of what lies beside it must be white lid: black print has print beside it


def voidFill(rgb):
    """The picture with the black fill around a turned scan painted as the white lid beside it: its edge is neither
    the lid's nor the paper's. The same picture when there is none."""
    black = (rgb.max(2) <= VOID_MAX).astype(np.uint8)
    if not (black[0].any() or black[-1].any() or black[:, 0].any() or black[:, -1].any()):
        return rgb
    count, labels, stats, _ = cv2.connectedComponentsWithStats(black)
    height, width = black.shape
    painted = rgb
    for index in range(1, count):
        left, top, across, down, _ = stats[index]
        if not (left == 0 or top == 0 or left + across == width or top + down == height):
            continue
        window = np.s_[max(0, top - 6):top + down + 6, max(0, left - 6):left + across + 6]
        part = (labels[window] == index).astype(np.uint8)
        # past the soft pixels of the fill's own edge
        inner, outer = (cv2.dilate(part, np.ones((size, size), np.uint8)) for size in (5, 11))
        beside = rgb[window][(outer > 0) & (inner == 0)].astype(np.int16)
        lid = beside[(beside.min(1) > 225) & (beside.max(1) - beside.min(1) < 25)] if len(beside) else beside
        if len(lid) and len(lid) >= VOID_LID_SHARE * len(beside):
            painted = rgb.copy() if painted is rgb else painted
            painted[window][inner > 0] = np.median(lid, axis=0)
    return painted


def analyzeImage(rgb, scanned=False, level=True, crop=True, lidless=False):
    """Returns (angle, straightened width, height, (left, top, right, bottom) inside the straightened image,
    paper colour or None, skew). lidless: what looked like a lid turned out to be print."""
    checkStop()
    STOP_LOCAL.wideLid = False
    STOP_LOCAL.tight = False
    STOP_LOCAL.guide = None
    if scanned:
        rgb = voidFill(rgb)
    found = analyzeDisc(rgb, level, crop) or level and analyzeCloseUp(rgb)
    if found and not crop:
        found = (found[0], found[1], found[2], (0, 0, found[1], found[2]), *found[4:])
    if found:
        return found
    height, width = rgb.shape[:2]
    lines = tightLines(rgb) if scanned else None
    tight = lines if crop else None
    edge = edgeTurn(rgb, lines) if level and lines else None

    def cutTight(turn):
        STOP_LOCAL.tight = True
        turn = Balanced(turn) if edge is not None or abs(turn) >= TIGHT_MIN_TURN else 0.0
        debugNote(f"turn applied to the whole picture: {float(turn)}")
        return (turn, *tightBox(rgb, tight, turn), None, 0.0)

    if tight and edge is not None:
        return cutTight(edge)
    paper = measurePaperSliver(rgb) if scanned and level and crop and min(height, width) > 1500 and width < height * 1.5 else None
    if paper is not None:
        turn = paperTurn(rgb, paper)
    if paper is not None and (turn or measureInkTilt(rgb)):  # level as it stands: the usual reading does
        if tight:
            return cutTight(turn)
        if turn:
            turnedWidth, turnedHeight = straightSize(width, height, turn)
            top, bottom, left, right = lidLeft(straightenImage(rgb, turn))
            return turn, turnedWidth, turnedHeight, (left, top, turnedWidth - right, turnedHeight - bottom), None, 0.0
        top, bottom, left, right = paperMargins(rgb)
        return 0.0, width, height, (left, top, width - right, height - bottom), None, 0.0
    scale = min(1.0, WORK_SIDE / max(height, width))
    work = cv2.resize(rgb, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA) if scale < 1 else rgb
    background = None if lidless else findBackground(work)
    plain = work  # the real pixels: the thin-line trim must not see the lid cleaning
    if background:
        work = cleanLid(work, background)
        debugNote("scanner lid found")
    else:
        debugNote("no scanner lid found")
    angle, skew = 0.0, 0.0
    if level:
        tilt = measureTiltFromEdges(work, background) if background else None
        if background and not tilt:
            tilt = leaningSides(work, background)
        told = textTurns(rgb) if scanned and not tilt and edge is None else None
        angle, skew = tilt if tilt else (0.0 if scanned else measureTilt(work), 0.0)
        if tilt:
            edges = getattr(STOP_LOCAL, "guide", None)  # found on the small copy
            levelBy(lambda: [(name, moved(line, 1 / scale)) for name, line in edges()])
        elif told:
            leans = [lean[0] for _, lean in told if lean]
            if leans:  # pages that lean apart are turned one by one later on
                angle = sum(leans) / len(leans)
                levelBy(lambda: textGuide(told))
            else:
                debugNote("no edge of the paper and no text to level by: lines in the artwork are not asked")
        elif not scanned:
            tilted = angle
            levelBy(lambda: named("a straight line in the print", bothPages(rgb, lambda first, last: moved(
                straightLine(work[:, round(first * scale):round(last * scale)], tilted), 1 / scale))))
        debugNote(f"tilt {angle:.2f}, skew {skew:.2f}, measured from the {'item edges' if tilt else 'text' if scanned else 'printed lines'}")
        rows, columns = work.shape[:2]
        if columns > rows * 1.5 and not scanned:
            pages = measureTilt(work[:, :columns // 2]), measureTilt(work[:, columns // 2:])
            debugNote(f"wide picture: left page tilt {pages[0]:.2f}, right page tilt {pages[1]:.2f}")
            if abs(pages[0] - pages[1]) > SPREAD_DISAGREE:
                angle, skew = min(pages, key=abs), 0.0
                start = 0 if angle == pages[0] else columns // 2
                pageTilt = angle
                levelBy(lambda: [(f"a straight line on the {'right' if start else 'left'} page", moved(
                    straightLine(work[:, start:start + columns // 2], pageTilt), 1 / scale, start / scale))])
            elif not tilt and max(abs(pages[0]), abs(pages[1])) < TILT_MIN_APPLIED:
                # the lines across both pages lean, but neither page does by itself: nothing to turn
                angle, skew = 0.0, 0.0
                debugNote("neither page leans by itself: the whole picture is not turned")
        angle = round(angle, 2) if abs(angle) >= TILT_MIN_APPLIED or skew else 0.0
        skew = round(skew, 2)
    if edge is not None:  # level only
        angle, skew = float(edge), 0.0
        edgeTurn(rgb, lines)  # the debug picture shows the edge again, not what was read since
    # A picture already cut to its own page has no lid to cut as it stands. Turning it would only tip it and
    # open empty slivers, which would then pass for lid.
    if not scanned and abs(angle) < PAGE_TILT_KEPT and not (
            background and any(sideCut(side, background) for side in fourSides(work))):
        angle, skew = 0.0, 0.0
        debugNote("not a scan, small tilt and no lid to cut: not turned")
    if tight:
        return cutTight(angle)
    debugNote(f"turn applied to the whole picture: {angle}, skew {skew}")
    if background and scanned and crop and not skew and not any(sideCut(side, background) for side in fourSides(work)):
        pale = paleItem(rgb)
        if pale is not None:
            paper = lidColour(background)
            turned = straightenImage(np.dstack([pale] * 3), angle, (1, 1, 1)) if angle else pale[..., None]
            left, top, across, down = cv2.boundingRect((turned[..., 0] > 127).astype(np.uint8))
            debugNote("paper only a little lighter than the lid: cut to its edges")
            turnedWidth, turnedHeight = straightSize(width, height, angle, paper)
            return (angle, turnedWidth, turnedHeight, (left, top, left + across, top + down),
                    paper, 0.0)
    if (background and (angle or skew) and keepsWhole(angle, None, skew)
            and max(sideCut(side, background) for side in fourSides(work)) <= SCAN_MARGIN):
        debugNote("only a sliver of white around the picture: handled as having no lid")
        background, work = None, plain
    fill = lidColour(background) if background else None
    if not crop and fill is None:  # level only: never cut anything, fill the wedges with the colour around
        fill = tuple(int(value) for value in np.median(np.concatenate(
            (rgb[1], rgb[-2], rgb[:, 1], rgb[:, -2])), axis=0))
    # the same turn on the small copy, the wedges continuing the lid so they make no edge of their own
    straight = straightenImage(work, angle, fill, skew, replicate=True) if angle or skew else work
    if keepsWhole(angle, fill, skew) and (angle or skew):
        above, below, before, after = whiteMargins(rgb)
        width, height = width - before - after, height - above - below
    fullWidth, fullHeight = straightSize(width, height, angle, fill, skew)
    box = (0, 0, fullWidth, fullHeight)
    if not crop:
        return angle, fullWidth, fullHeight, box, fill, skew
    rows, columns = straight.shape[:2]
    cuts = [sideCut(side, background) for side in fourSides(straight)] if background else [0] * 4
    STOP_LOCAL.wideLid = max(cuts) > NARROW_LID  # trimSideBars reads it: a real lid was seen on this picture
    # how far the fill the turn added reaches in from the top, bottom, left and right
    wedges = [int(np.ceil(np.sin(np.radians(abs(angle)))
                          * (rows if index > 1 else columns))) + 1 if angle or skew else 0 for index in range(4)]
    if background and background[0].min() > PAPER_MIN_BRIGHTNESS - 50 and max(cuts) <= NARROW_LID:
        # no side shows a real lid: thin cream strips are the item's own margin, only lid-white ones are cut
        for index, side in enumerate(fourSides(straight)):
            if cuts[index] and stripIsPaper(side[max(3, wedges[index]):max(wedges[index] + 1, cuts[index] - 2)]) and not paperShadow(side, background):
                debugNote(f"strip of {cuts[index]} px is cream, not the lid's white: the item's own margin")
                cuts[index] = 0
    if background and not isRealLid(straight, background, cuts):
        debugNote("no item edges around it: that dark is print, not a lid")
        return analyzeImage(rgb, scanned, level, crop, lidless=True)
    if background and angle:  # where the item runs off the scan, turning leaves slanted wedges: cut them
        for index, side in enumerate(fourSides(work)):
            if np.mean(edgeDepths(side, background) == 0) > 0.6:
                cuts[index] = max(cuts[index], wedges[index])
    if background:
        debugStep("lid strips", straight, [(cuts[2], cuts[0], columns - cuts[3], rows - cuts[1])])
    inner = straight[cuts[0]:rows - cuts[1], cuts[2]:columns - cuts[3]]
    if inner.shape[0] < rows * 0.05 or inner.shape[1] < columns * 0.05:
        cuts, inner = [0] * 4, straight
    left, top, right, bottom = 0, 0, inner.shape[1], inner.shape[0]
    if not scanned and not any(cuts):  # a screenshot: cut the app's bars off the photo
        left, top, right, bottom = detectPhotoBox(inner)
        shades = cv2.cvtColor(inner, cv2.COLOR_RGB2GRAY)
        # a bar is blank; a strip with print all over it is part of the picture
        if not isBlank(shades[:top]): top = 0
        if not isBlank(shades[bottom:]): bottom = inner.shape[0]
        if not isBlank(shades[:, :left].T): left = 0
        if not isBlank(shades[:, right:].T): right = inner.shape[1]
        debugStep("app bars", inner, [(left, top, right, bottom)])
    if work is not plain:
        real = straightenImage(plain, angle, fill, skew, replicate=True) if angle or skew else plain
        inner = real[cuts[0]:rows - cuts[1], cuts[2]:columns - cuts[3]]
    gray = cv2.cvtColor(inner[top:bottom, left:right], cv2.COLOR_RGB2GRAY)
    lines = [0 if cut else countBrightLines(side, minLevel=THIN_LINE_MIN_LEVEL, page=bool(background))  # a thin white line
             for side, cut in zip((gray, gray[::-1], gray.T, gray.T[::-1]), cuts)]
    if scanned and not background:
        pale = [paleStrip(side) for side in fourSides(inner[top:bottom, left:right])]
        if 0 < sum(map(bool, pale)) < 4:  # white all round is a printed frame, not an overhang
            debugNote(f"white strips beside the colour (top, bottom, left, right): {pale} px")
            lines = [max(line, strip) for line, strip in zip(lines, pale)]
    if any(lines):
        debugStep("thin edge lines", inner[top:bottom, left:right],
                  [(lines[2], lines[0], right - left - lines[3], bottom - top - lines[1])])
    else:
        debugNote("no thin edge lines")
    cutTop, cutBottom, cutLeft, cutRight = (
        cut + edge + line for cut, edge, line in zip(cuts, (top, inner.shape[0] - bottom, left, inner.shape[1] - right), lines))
    across, down = fullWidth / columns, fullHeight / rows
    box = (int(np.ceil(cutLeft * across)), int(np.ceil(cutTop * down)),
           fullWidth - int(np.ceil(cutRight * across)), fullHeight - int(np.ceil(cutBottom * down)))
    return angle, fullWidth, fullHeight, box, fill, skew


def findTextTurn(rgb):
    """90, 180 or 270 when the print reads far better turned that far counter-clockwise, otherwise 0."""
    checkStop()
    scale = min(1.0, TEXT_SIDE / max(rgb.shape[:2]))
    gray = cv2.cvtColor(cv2.resize(rgb, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA), cv2.COLOR_RGB2GRAY)
    answers = recogniseText([(str(k), np.ascontiguousarray(np.rot90(gray, k))) for k in range(4)])
    scores = [0] * 4
    for name, (textAngle, words) in answers.items():
        if textAngle is None or abs(textAngle) < 20:
            scores[int(name)] = sum(len(word) for word, _ in words if isReadable(word))
    best = int(np.argmax(scores))
    return best * 90 if best and scores[best] >= TEXT_MIN_LETTERS and scores[best] >= TEXT_LEAD * scores[0] else 0


def findTurn(rgb):
    """Degrees (counter-clockwise) still to turn a straightened, cropped picture: a disc to where its text
    reads level, anything else by quarter turns."""
    checkStop()
    height, width = rgb.shape[:2]
    if max(height, width) <= min(height, width) * 1.1:
        disc = analyzeDisc(rgb, True, False)
        if disc:
            return disc[0]
    turn = findTextTurn(rgb)
    if turn % 180 and BOOKLET_SHAPE[0] <= width / height <= BOOKLET_SHAPE[1]:
        return 0  # two square pages side by side: print running up a page is how it was designed
    return turn


def turnImage(image, degrees):
    """Quarter turns move pixels unchanged; a disc's in-between angle turns about the centre, same size."""
    if degrees % 90 == 0:
        return np.ascontiguousarray(np.rot90(image, int(degrees // 90) % 4))
    height, width = image.shape[:2]
    edge = np.concatenate((image[1], image[-2], image[:, 1], image[:, -2]))
    fill = np.median(edge, axis=0)
    fill = float(fill) if image.ndim == 2 else tuple(float(value) for value in fill)
    return warpImage(image, cv2.getRotationMatrix2D((width / 2, height / 2), degrees, 1), (width, height), fill)


# ---------------------------------------------------------------- several items on one scan

SPLIT_MIN_SIDE = 0.12            # an item is at least this share of the scan's longer side, both ways
SPLIT_MARGIN = 0.05              # background kept around each item while it is measured


def findItems(rgb):
    """One (mask) per separate item lying on a plain background, in reading order. [] when fewer than two."""
    height, width = rgb.shape[:2]
    edges = np.concatenate((rgb[2], rgb[-3], rgb[:, 2], rgb[:, -3])).astype(np.int16)
    paper = np.median(edges, axis=0)
    if (np.abs(edges - paper).max(1) <= PAPER_TOLERANCE).mean() < 0.5:
        return [], None
    blurred = cv2.GaussianBlur(rgb, (5, 5), 0).astype(np.int16)
    mask = (np.abs(blurred - paper.astype(np.int16)).max(2) > PAPER_TOLERANCE).astype(np.uint8)
    size = max(3, max(height, width) // 400) | 1
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((size, size), np.uint8))
    contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    smallest = max(height, width) * SPLIT_MIN_SIDE
    items = [contour for contour in contours if min(cv2.boundingRect(contour)[2:]) >= smallest
             # a cover or a disc fills its own outline; a stray line or a patch of texture does not
             and cv2.contourArea(contour) >= 0.7 * np.prod(cv2.minAreaRect(contour)[1])]
    if len(items) < 2:
        return [], None
    areas = [cv2.contourArea(contour) for contour in items]
    boxes = [cv2.boundingRect(contour) for contour in items]
    touching = any(a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]
                   for index, a in enumerate(boxes) for b in boxes[index + 1:])
    if touching or min(areas) < 0.2 * max(areas):  # parts of one design on a white page, not separate items
        return [], None

    def order(contour):  # rows from the top, left to right within a row
        x, y, w, h = cv2.boundingRect(contour)
        return round((y + h / 2) / (height * 0.3)), x + w / 2

    return sorted(items, key=order), tuple(int(value) for value in paper)


def splitItems(pixels):
    """The scan cut into one picture per item, each on a margin of background with its neighbours painted out."""
    checkStop()
    rgb = pixels if pixels.ndim == 3 and pixels.shape[2] == 3 else cv2.cvtColor(
        pixels, cv2.COLOR_GRAY2RGB if pixels.ndim == 2 else cv2.COLOR_RGBA2RGB)
    items, paper = findItems(rgb)
    if not items:
        return []
    height, width = rgb.shape[:2]
    margin = int(max(height, width) * SPLIT_MARGIN)
    masks = [cv2.drawContours(np.zeros((height, width), np.uint8), [item], 0, 1, cv2.FILLED) for item in items]
    fill = paper[0] if pixels.ndim == 2 else paper + (255,) * (pixels.shape[2] - 3)
    pieces = []
    for index, item in enumerate(items):
        x, y, w, h = cv2.boundingRect(item)
        left, top, right, bottom = x - margin, y - margin, x + w + margin, y + h + margin
        inside = (max(0, left), max(0, top), min(width, right), min(height, bottom))
        piece = pixels[inside[1]:inside[3], inside[0]:inside[2]].copy()
        for other, mask in enumerate(masks):
            if other != index:
                near = cv2.dilate(mask[inside[1]:inside[3], inside[0]:inside[2]], np.ones((9, 9), np.uint8))
                piece[(near > 0) & (masks[index][inside[1]:inside[3], inside[0]:inside[2]] == 0)] = fill
        pads = inside[1] - top, bottom - inside[3], inside[0] - left, right - inside[2]
        if any(pads):  # the margin past the scan's border continues the lid there: a flat colour would end in an edge
            grown = cv2.copyMakeBorder(piece, *pads, cv2.BORDER_REPLICATE)
            beyond = np.ones(grown.shape[:2], bool)
            beyond[pads[0]:pads[0] + piece.shape[0], pads[2]:pads[2] + piece.shape[1]] = False
            apart = np.abs(grown.astype(np.int16) - np.array(fill, np.int16))
            beyond &= (apart if apart.ndim == 2 else apart.max(2)) > PAPER_TOLERANCE  # where the item meets the border
            grown[beyond] = fill
            piece = grown
        pieces.append(piece)
    return pieces


# ---------------------------------------------------------------- files

def findOutputFolder(sourceFolder, suffix=OUTPUT_SUFFIX):
    """Next to the source folder. A drive root has no name, so its results go inside it."""
    if not sourceFolder.name:
        return sourceFolder / suffix
    return sourceFolder.with_name(sourceFolder.name + suffix)


def findResultSuffix(level, crop):
    return OUTPUT_SUFFIX if crop else LEVEL_SUFFIX if level else SPLIT_SUFFIX


def collectAutoCropBarsImages(sourceFolder):
    return sorted((path for path in sourceFolder.rglob("*")
                   if path.is_file() and path.suffix.lower() in SUPPORTED_EXTENSIONS
                   and not path.stem.endswith(TEMP_SUFFIX)
                   and not re.search(f"({'|'.join(RESULT_SUFFIXES)})(_\\d+)?$", path.stem)
                   and not any((folder / DEBUG_LOG).is_file() for folder in path.parents
                               if sourceFolder in folder.parents)  # debug records
                   and not any(part.endswith(RESULT_SUFFIXES) or part == "CROPPED"  # earlier results
                               for part in path.relative_to(sourceFolder).parts[:-1])), key=lambda path: str(path).lower())


def planAutoCropBarsJobs(paths, replace, crop=True, level=True, format=""):
    """(source, destination, label) for every image in the dropped files and folders."""
    jobs = {}
    suffix = findResultSuffix(level, crop)
    for path in paths:
        if path.is_dir():
            for source in collectAutoCropBarsImages(path):
                relative = source.relative_to(path)
                jobs[source] = (source if replace else findOutputFolder(path, suffix) / relative, str(relative))
        elif path.is_file() and path.suffix.lower() in SUPPORTED_EXTENSIONS:
            beside = path.with_name(path.stem + suffix + path.suffix)
            jobs[path] = (path if replace else beside, path.name)
    if format:
        taken = set()
        for source, (destination, label) in jobs.items():
            target = destination.with_suffix(format)
            # two pictures of one name, or another file already there: keep the old type in the name
            if str(target).lower() in taken or replace and target != source and target.exists():
                target = destination.with_name(f"{destination.stem}_{source.suffix[1:].lower()}{format}")
            taken.add(str(target).lower())
            jobs[source] = (target, label)
    return [(source, destination, label) for source, (destination, label) in jobs.items()]


# ---------------------------------------------------------------- undo

TEMP_SUFFIX = "_acbtmp"
UNDO_LIMIT = 100                 # files; the oldest are forgotten first


class UndoBuffer:
    """What the last runs wrote, with a copy of every file they overwrote. Kept on disk across restarts."""

    def __init__(self):
        self.folder = findAutoCropBarsDataFolder() / "undo"
        self.journal = self.folder / "journal.json"

    def load(self):
        try:
            return json.loads(self.journal.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return []

    def save(self, runs):
        self.folder.mkdir(parents=True, exist_ok=True)
        partial = self.journal.with_suffix(".part")
        partial.write_text(json.dumps(runs), encoding="utf-8")
        partial.replace(self.journal)

    def count(self):
        return len(self.load()[-1]) if self.load() else 0

    LOCK = threading.RLock()

    def write(self, run, destination, produce):
        """Runs produce(temporaryPath), then moves the result onto destination, remembering how to undo it."""
        destination.parent.mkdir(parents=True, exist_ok=True)
        partial = destination.with_name(destination.stem + TEMP_SUFFIX + destination.suffix)
        try:
            produce(partial)
            backup = None
            if destination.exists():
                self.folder.mkdir(parents=True, exist_ok=True)
                backup = uuid.uuid4().hex + destination.suffix
                shutil.copy2(destination, self.folder / backup)
            partial.replace(destination)
        finally:
            partial.unlink(missing_ok=True)
        stat = destination.stat()
        self.record(run, {"run": run, "path": str(destination), "backup": backup,
                          "stamp": [stat.st_size, stat.st_mtime_ns]})

    def record(self, run, entry):
        with self.LOCK:
            runs = self.load()
            if not runs or runs[-1][0]["run"] != run:
                runs.append([])
            runs[-1].append(entry)
            while sum(map(len, runs)) > UNDO_LIMIT:
                forgotten = runs[0].pop(0)
                if forgotten["backup"]:
                    (self.folder / forgotten["backup"]).unlink(missing_ok=True)
                if not runs[0]:
                    runs.pop(0)
            self.save(runs)

    def remove(self, run, path):
        """Deletes a file that was replaced by several, keeping a copy to bring it back."""
        self.folder.mkdir(parents=True, exist_ok=True)
        backup = uuid.uuid4().hex + path.suffix
        shutil.copy2(path, self.folder / backup)
        path.unlink()
        self.record(run, {"run": run, "path": str(path), "backup": backup, "stamp": None})

    def undo(self):
        """Reverts the last run. Returns (label, error_or_None) lines. Files changed since are left alone."""
        runs = self.load()
        if not runs:
            return []
        results, kept = [], []
        for entry in reversed(runs.pop()):
            path = Path(entry["path"])
            backup = self.folder / entry["backup"] if entry["backup"] else None
            try:
                if path.exists():
                    stat = path.stat()
                    if [stat.st_size, stat.st_mtime_ns] != entry["stamp"]:
                        results.append((entry["path"], "changed since, left alone"))
                        continue  # its backup stays in the undo folder
                if backup:
                    shutil.copy2(backup, path)
                    backup.unlink()
                else:
                    path.unlink(missing_ok=True)
                    for parent in path.parents:  # drop output folders this leaves empty
                        if not any(s in str(parent) for s in RESULT_SUFFIXES) or any(parent.iterdir()):
                            break
                        parent.rmdir()
                results.append((entry["path"], None))
            except OSError as error:  # locked or unplugged: keep it for another try
                results.append((entry["path"], str(error)))
                kept.insert(0, entry)
        if kept:
            runs.append(kept)
        self.save(runs)
        return results


def saveCroppedImage(image, destination, original):
    options = {}
    if original.info.get("icc_profile"):
        options["icc_profile"] = original.info["icc_profile"]
    if original.info.get("dpi"):
        options["dpi"] = original.info["dpi"]
    exif = original.getexif() if destination.suffix.lower() not in {".tif", ".tiff"} else None  # a TIFF keeps its own tags
    if exif:
        exif[0x0112] = 1  # pixels are already rotated upright
        options["exif"] = exif.tobytes()
    suffix = destination.suffix.lower()
    if image.mode == "CMYK" and suffix in {".png", ".webp"}:  # neither holds CMYK, nor its colour profile
        image = image.convert("RGB")
        options.pop("icc_profile", None)
    if suffix in {".jpg", ".jpeg", ".jpe"}:
        image = image.convert("RGB") if image.mode not in {"RGB", "L"} else image
        # saving is a second compression: the original's own settings would lose detail again
        options.update(quality=100, subsampling=0)  # optimize=True overruns Pillow's buffer at this quality
    elif suffix == ".webp":
        options.update(lossless=True, method=6)
    elif suffix in {".tif", ".tiff"}:
        options.update(compression="tiff_lzw")
    image.save(destination, **options)


LINE_CLEAR = 2.3              # how far a slanted edge must stand out to align pages by it
LINE_STRENGTH = 22            # and how strong it must be
FOLD_NEAR = 6        # px from the fold where the two pages' print is compared
FOLD_BETTER = 0.9    # the move must cut the mismatch there to this share


def findFold(gray):
    """Column of a spread's fold: the thin line near the middle that runs through the whole height, or None."""
    height, width = gray.shape
    reach, middle = round(width * 0.025), width // 2
    near = gray[:, middle - reach - 20:middle + reach + 20].astype(np.float32)
    rows = np.stack([np.median(near[band], axis=0) for band in np.array_split(np.arange(height), 60)])
    line = cv2.GaussianBlur(np.clip(rows - cv2.blur(rows, (17, 1)), -15, 15), (0, 0), 1.0)[:, 20:-20]
    # even the bands that show it least must show it: a column of letters or a picture's edge has breaks
    weak = np.maximum(np.percentile(line, 15, axis=0), -np.percentile(line, 85, axis=0))
    best = int(weak.argmax())
    debugNote(f"fold looked for: column {middle - reach + best} of {width}, shows by {weak[best]:.1f}")
    return middle - reach + best if weak[best] >= FOLD_MIN_SHOW else None


FOLD_MIN_SHOW = 1.0


def lineShift(gray, fold):
    """Rows the left page must move down, from a slanted edge that runs from one page onto the other (a
    photo's edge, a band). Each side is sheared so that lines of one slant lie flat and end at the height
    where they meet the fold; there the two sides must agree. None without such an edge."""
    checkStop()
    height, width = gray.shape
    gap, span = max(12, width // 150), width // 8
    soft = cv2.GaussianBlur(gray, (0, 0), 3).astype(np.float32)
    rise = cv2.Sobel(soft, cv2.CV_32F, 0, 1)
    sides = [(rise[:, fold - gap - span:fold - gap], -gap - span), (rise[:, fold + gap:fold + gap + span], gap)]

    def profile(side, slope):
        part, offset = side
        matrix = np.float32([[1, 0, 0], [slope, 1, slope * offset]])
        flat = cv2.warpAffine(part, matrix, (part.shape[1], height), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP,
                              borderMode=cv2.BORDER_REPLICATE)
        return flat.mean(1)

    edge = round(height * 0.05)  # the picture's own borders are not print
    best = None
    for angle in np.arange(-40, 40.1, 0.5):
        if abs(angle) < 3:  # level lines meet at any height once carried on: they say nothing here
            continue
        left, right = (profile(side, np.tan(np.radians(angle)))[edge:-edge] for side in sides)
        # one long edge stands far out of everything else on both sides
        clear = min(np.abs(part).max() / (np.percentile(np.abs(part), 99) + 1e-6) for part in (left, right))
        if not best or clear > best[0]:
            best = clear, float(angle), left, right
    clear, angle, left, right = best
    if min(np.abs(left).max(), np.abs(right).max()) < LINE_STRENGTH:  # a faint streak is not a photo's edge
        return None
    reach = max(2, round(height * 0.012))
    at = int(np.abs(left).argmax())
    low, high = max(reach, at - 3 * reach), min(len(left) - reach, at + 3 * reach)
    if high - low < 2 * reach:
        return None
    part = left[low:high]
    scores = {}
    for step in range(-reach, reach + 1):
        other = right[low + step:high + step]
        scores[step] = float(part @ other / (np.linalg.norm(part) * np.linalg.norm(other) + 1e-6))
    step = max(scores, key=scores.get)
    debugNote(f"edge across the fold at {angle} degrees: stands out {clear:.2f}, match {scores[step]:.2f} "
              f"moved {step} px, {scores[0]:.2f} unmoved")
    if clear < LINE_CLEAR or scores[step] < 0.7 or scores[step] - scores[0] < 0.3:
        return None
    return step


def foldStep(gray, fold):
    checkStop()
    """Rows the left page of a spread must move down to meet the right one at the fold, from the rules and
    bands that run across both. The median across a page's inner part keeps those and drops text."""
    crossing = lineShift(gray, fold)
    if crossing is not None:
        return crossing
    height, width = gray.shape
    gap, span = max(12, width // 150), width // 4
    pages = []
    for part in (gray[:, fold - gap - span:fold - gap], gray[:, fold + gap:fold + gap + span]):
        rise = cv2.Sobel(part, cv2.CV_32F, 0, 1)
        pages.append(np.clip(np.median(rise, axis=1), -200, 200))
    left, right = pages
    reach = max(2, round(height * 0.02))
    scores = {}
    for step in range(-reach, reach + 1):
        a, b = left[reach:-reach], right[reach + step:len(right) - reach + step]
        scores[step] = float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-6))
    best = max(scores, key=scores.get)
    debugNote(f"match across the fold: {scores[best]:.2f} at {best} px, {scores[0]:.2f} unmoved")
    if not (scores[best] > 0.15 and scores[best] - scores[0] > 0.05):
        return 0
    # the print right beside the fold must really meet better after the move: text lines of both pages
    # repeat every few rows and can match at a wrong step
    near = [gray[:, fold - FOLD_NEAR * 2:fold - FOLD_NEAR].astype(np.float32).mean(1),
            gray[:, fold + FOLD_NEAR:fold + FOLD_NEAR * 2].astype(np.float32).mean(1)]
    mismatch = {step: float(np.abs(near[0][reach:-reach] - near[1][reach + step:height - reach + step]).mean())
                for step in (0, best)}
    debugNote(f"print beside the fold: {mismatch[0]:.1f} unmoved, {mismatch[best]:.1f} after moving {best} px")
    return best if mismatch[best] < mismatch[0] * FOLD_BETTER else 0


def stripDepth(side, slant):
    """Depth of the scanner strip along one side of a page. side is indexed [depth, along the side]; the
    page's edge is a straight line lying at slant degrees to the border, so a strip that widens is found
    as surely as an even one. Returns the depth at the middle of the side, 0 when there is no strip."""
    checkStop()
    depth, length = min(48, side.shape[0]), side.shape[1]
    parts = 120
    profile = np.stack([np.median(side[:depth, i * length // parts:(i + 1) * length // parts], 1)
                        for i in range(parts)], 1).astype(np.float32)
    steps = np.abs(cv2.Sobel(profile, cv2.CV_32F, 0, 1, ksize=1))
    along = (np.arange(parts) + 0.5) * length / parts - length / 2
    best = np.zeros(depth)
    for off in (-0.1, -0.05, 0.0, 0.05, 0.1):
        shift = along * np.tan(np.radians(slant + off))
        for middle in range(depth):
            rows = np.round(middle + shift).astype(int)
            inside = (rows >= 2) & (rows < depth - 1)
            if inside.sum() > parts * 0.3:
                best[middle] = max(best[middle], (steps[rows[inside], np.flatnonzero(inside)] >= 4).mean())
    found = -1
    for middle in range(depth):
        if best[middle] >= 0.65:
            if found >= 0 and np.median(profile[:max(1, found)]) < 200:  # not the lid outside it: print
                break
            found = middle
        elif middle - found > 3:
            break
    if found < 0:
        return 0
    # a strip of the scanner lid is a different tone from the picture it borders; a slow shading is not
    outside, inside = np.median(profile[:found + 1]), np.median(profile[found + 1:found + 9])
    if abs(outside - inside) < STRIP_CONTRAST:
        return 0
    return found + 3


STRIP_CONTRAST = 15  # brightness between a lid strip and the picture next to it
RIM_STEP = 12        # brightness jump that ends a line lying along a border
RIM_PARTS = 48       # places along a side where the line's width is read
RIM_SHARE = 0.5      # share of those places that must show the line


def edgeLine(side, reach):
    """The thin line a border of a page leaves, the lid or the paper's shadow. side is indexed [depth, along
    the side]. Its width is read all along the side: a line that widens means the page lies crooked.
    Returns (slant in degrees, None when it cannot be told; weight; places along; widths), or None."""
    checkStop()
    length = side.shape[1]
    profile = np.stack([np.median(side[:reach + 1, i * length // RIM_PARTS:(i + 1) * length // RIM_PARTS], 1)
                        for i in range(RIM_PARTS)], 1).astype(np.float32)
    jumps = np.abs(np.diff(profile, axis=0)) > RIM_STEP
    widths = np.zeros(RIM_PARTS)
    for i in range(RIM_PARTS):
        found = np.flatnonzero(jumps[:, i])
        if len(found):
            end = found[0]
            for depth in found[1:]:
                if depth - end > 3:
                    break
                end = depth
            if end + 1 <= reach - 2:  # anything deeper is the picture, not a line along the border
                widths[i] = end + 1
    if (widths > 0).sum() < max(8, RIM_SHARE * RIM_PARTS):  # a line along a border is along most of it
        return None
    along = (np.arange(RIM_PARTS) + 0.5) * length / RIM_PARTS
    best = None
    for slant in np.arange(-1.5, 1.501, 0.02):  # widths = max(0, offset + slope * along)
        slope = np.tan(np.radians(slant))
        offsets = widths - slope * along
        errors = np.minimum(np.abs(widths - np.maximum(0, offsets[:, None] + slope * along)), 4).mean(1)
        pick = int(errors.argmin())
        score = errors[pick] + 0.002 * abs(slant)  # a level line wins a tie
        if best is None or score < best[0]:
            best = score, float(slant), float(errors[pick]), np.maximum(0, offsets[pick] + slope * along)
    _, slant, error, fitted = best
    on = (widths > 0) & (np.abs(widths - fitted) <= 1.5)
    told = error <= 0.6 and on.sum() >= 8
    if told and abs(slant) >= TILT_MIN_APPLIED:
        # a slant must run a long way and show as a line that really gets wider, by about what the slant says:
        # print dots, or a short stretch of something else near one end, would otherwise pass for one
        order = np.argsort(fitted[on], kind="stable")
        third = len(order) // 3
        seen, meant = (values[order][-third:].mean() - values[order][:third].mean()
                       for values in (widths[on], fitted[on]))
        told = np.ptp(along[on]) >= 0.4 * length and seen >= max(0.5, 0.6 * meant)
    if told:
        weight = on.sum() / (error + 0.2)
    else:  # no single slant, but it may still be a line to cut
        slant, weight = None, 0.0
    return slant, weight, along[widths > 0], widths[widths > 0]


PAGE_TURNS = [0.0, 0.0]  # what the last levelPages turned its two pages by


FOLD_FADE = 0.08        # share of a spread's width over which the slide at the fold dies out


def levelPages(pixels, scanned=False):
    checkStop()
    """A spread whose two pages lie at different angles. Each page is turned by itself about the fold, cut
    at its own measured edges and set level with the other by the print that crosses the fold. None when
    one turn serves both pages."""
    height, width = pixels.shape[:2]
    if width <= height * 1.5:
        return None
    scale = min(1.0, WORK_SIDE / width)
    work = cv2.resize(pixels, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA) if scale < 1 else pixels
    fold = width // 2
    told = textTurns(np.ascontiguousarray(pixels[..., :3])) if scanned else [("", None)] * 2
    if scanned:
        printed = [round(lean[0], 2) if lean else 0.0 for _, lean in told]
    else:
        printed = [measureTilt(work[:, :work.shape[1] // 2, :3]), measureTilt(work[:, work.shape[1] // 2:, :3])]
    debugNote(f"two-page check: left page tilt {printed[0]:.2f}, right page tilt {printed[1]:.2f} by the {'text' if scanned else 'print'}")
    gray = cv2.cvtColor(pixels, cv2.COLOR_RGB2GRAY)
    booklet = BOOKLET_SHAPE[0] <= width / height <= BOOKLET_SHAPE[1]
    reach = max(8, round(height * 0.012))
    lines, angles = [], []  # per page: the lines along its top, bottom and outer side
    guides, middle = [], fold
    for number, page in enumerate((gray[:, :fold], gray[:, fold:])):
        outward = page.T if number == 0 else page.T[::-1]
        found = [edgeLine(side, reach) if booklet else None for side in (page, page[::-1], outward)]
        signs = (1, -1, -1 if number == 0 else 1)
        seen = [(sign * line[0], line[1]) for sign, line in zip(signs, found) if line and line[0] is not None]
        angle = printed[number]
        if abs(angle) < 0.2 and seen and not told[number][1]:  # no long print to go by: the lines along the border tell the slant
            angle = sum(slant * weight for slant, weight in seen) / sum(weight for _, weight in seen)
            guides.append((number, None, found))
        elif abs(angle) > PAGE_ALONE_TILT and not seen and abs(printed[1 - number]) < 0.2:
            debugNote("pages not levelled separately: one page's slant is inside its artwork")
            return None  # the other page is level and no border line slants with it
        for name, line in zip(("top", "bottom", "outer side"), found):
            if line:
                slant = "no single slant" if line[0] is None else f"slant {line[0]:.2f}"
                debugNote(f"{'left' if number == 0 else 'right'} page, {name}: line up to "
                          f"{line[3].max():.0f} px wide, {slant}")
        if angle == printed[number]:
            guides.append((number, angle, found))
        lines.append(found)
        angles.append(angle if abs(angle) >= TILT_MIN_APPLIED else 0.0)
    # where the search for edge lines is wider than a page would have them (its floor of 8 px), something
    # along a border with no slant of its own is artwork
    nothing = not any(line and (line[0] is not None or height * 0.012 >= 8) for found in lines for line in found)
    largest = max(map(abs, angles))
    if largest >= SPREAD_MAX_TILT or nothing and (abs(printed[0] - printed[1]) <= SPREAD_DISAGREE or largest < 0.2):
        debugNote("pages not levelled separately")
        return None
    apart = abs(angles[0] - angles[1]) > SPREAD_DISAGREE
    found = findFold(gray)
    if found is not None:
        fold = found
    if apart:
        if found is None:
            debugNote("no fold found: the picture is not split")
            return None
    else:  # both pages lean alike: one turn, and a page moves only if an edge crosses the fold and misses itself
        angles = [sum(angles) / 2] * 2
        if STOP_LOCAL.tight:
            debugNote("both pages lean alike: the picture is not split")
            return None
    debugNote(f"pages turned: left {angles[0]:.2f}, right {angles[1]:.2f}")
    PAGE_TURNS[:] = angles
    if any(angles):
        def pageGuides():
            shown = []
            for number, tilt, borders in guides:
                page, start = ("left", "right")[number], number * middle
                if told[number][1]:
                    shown += textGuide(told[number:number + 1])
                elif tilt:
                    half = work.shape[1] // 2
                    shown.append((f"a straight line on the {page} page", moved(
                        straightLine(work[:, number * half:(number + 1) * half, :3], tilt), 1 / scale, number * half / scale)))
                elif tilt is None:
                    index, line = max(((index, line) for index, line in enumerate(borders) if line and line[0] is not None),
                                      key=lambda item: item[1][1])
                    along, slope = line[2], np.tan(np.radians(line[0]))
                    ends = along.min(), along.max()
                    depth = [float(np.median(line[3] - slope * along) + slope * end) for end in ends]
                    if index == 1:
                        depth = [height - value for value in depth]
                    elif index == 2 and number:
                        depth = [width - value for value in depth]
                    points = [(start + end, value) if index < 2 else (value, end) for end, value in zip(ends, depth)]
                    shown.append((f"the {page} page's {('top', 'bottom', 'outer side')[index]}", (*points[0], *points[1])))
            return shown
        levelBy(pageGuides)
        debugGuide(pixels, 0.0, "pages levelled by these lines")
    debugStep("split into two pages", pixels, [(0, 0, fold - 2, height), (fold + 2, 0, width, height)])
    matrices = [cv2.getRotationMatrix2D((fold, height / 2), angle, 1) for angle in angles]
    edges = []  # per page: its outer side, top and bottom, as they lie after the turn
    for number, (angle, matrix) in enumerate(zip(angles, matrices)):
        page = gray[:, :fold] if number == 0 else gray[:, fold:]
        outer = stripDepth(page.T if number == 0 else page.T[::-1], -angle if number == 0 else angle)
        top, bottom = stripDepth(page, angle), stripDepth(page[::-1], -angle)
        middle = fold / 2 if number == 0 else fold + (width - fold) / 2
        top = int(np.ceil(matrix[1] @ (middle, top, 1)))
        under = int(np.floor(matrix[1] @ (middle, height - bottom, 1)))
        # the thin lines, followed through the turn: whatever is left of them is cut
        start = 0 if number == 0 else fold
        for side, line in enumerate(lines[number]):
            if not line:
                continue
            along, deep, ones = line[2], line[3], np.ones_like(line[2])
            if side == 0:
                depths = matrix[1] @ np.stack([start + along, deep, ones])
            elif side == 1:
                depths = height - matrix[1] @ np.stack([start + along, height - deep, ones])
            else:
                columns = matrix[0] @ np.stack([deep if number == 0 else width - deep, along, ones])
                depths = columns if number == 0 else width - columns
            # turned level, a real line lies at one depth; readings elsewhere are the picture
            depths = depths[np.abs(depths - np.median(depths)) <= 2]
            if len(depths) < 8:
                continue
            cut = int(np.ceil(np.median(depths)))  # turned level a line has one width; the rest is noise
            if cut <= 0:  # the turn alone takes it out of the picture
                continue
            debugNote(f"line cut {cut} px from the {'left' if number == 0 else 'right'} page's "
                      f"{('top', 'bottom', 'outer side')[side]}")
            if side == 0:
                top = max(top, cut)
            elif side == 1:
                under = min(under, height - cut)
            else:
                outer = max(outer, cut)
        edges.append((outer, top, under))

    def turned(number, lower, first, rows):
        """One page after its turn, moved down by lower rows, showing rows of the result from first, and where
        it holds picture: not beyond the scan, not past the page's own edges."""
        left, right = (edges[0][0], fold) if number == 0 else (fold, width - edges[1][0])
        matrix = matrices[number].copy()
        matrix[1, 2] += lower - first
        size = (right - left, rows)
        # a turned page's fold side leans: it would show the other page's pixels again, or lose its own. Near
        # the fold each row is slid back so both pages end exactly on it, fading out into the page
        across = np.arange(left, right, dtype=np.float32)
        down = np.arange(rows, dtype=np.float32)
        source = (down - matrix[1, 0] * fold - matrix[1, 2]) / matrix[1, 1]
        lean = matrix[0, 0] * fold + matrix[0, 1] * source + matrix[0, 2] - fold
        fade = np.clip(1 - np.abs(across - fold) / (width * FOLD_FADE), 0, 1)
        if not apart:
            lean = np.zeros_like(lean)  # one turn for both: nothing to join
        columns = across[None, :] + (lean[:, None] * fade[None, :]).astype(np.float32)
        back = cv2.invertAffineTransform(matrix).astype(np.float32)
        mapX = back[0, 0] * columns + back[0, 1] * down[:, None] + back[0, 2]
        mapY = back[1, 0] * columns + back[1, 1] * down[:, None] + back[1, 2]
        page = cv2.remap(pixels, mapX, mapY, cv2.INTER_LANCZOS4, borderMode=cv2.BORDER_REPLICATE)
        real = cv2.remap(np.ones((height, width), np.uint8), mapX, mapY, cv2.INTER_NEAREST,
                         borderMode=cv2.BORDER_CONSTANT, borderValue=0)
        real = cv2.erode(real, np.ones((3, 3), np.uint8), iterations=2).astype(bool)
        real[:max(0, edges[number][1] + lower - first)] = False
        real[max(0, edges[number][2] + lower - first):] = False
        return page, real

    debugNote(f"border strips (outer side, top, bottom after the turn): left {edges[0]}, right {edges[1]}")
    trial = np.hstack([turned(number, 0, 0, height)[0] for number in (0, 1)])
    across = fold - edges[0][0]
    debugStep("each page turned, border strips", trial, [(0, edges[0][1], across, edges[0][2]),
                                                         (across, edges[1][1], trial.shape[1], edges[1][2])])
    flat = cv2.cvtColor(trial, cv2.COLOR_RGB2GRAY)
    if apart:
        step = foldStep(flat, across)
    else:
        # the edge is read beside the fold, and once more beside the middle: the fold's glare can hide it
        step = (lineShift(flat, across) or lineShift(flat, flat.shape[1] // 2) or 0) if found is not None else 0
    first = min(edges[0][1] + step, edges[1][1])
    last = max(edges[0][2] + step, edges[1][2])
    built = [turned(0, step, first, last - first), turned(1, 0, first, last - first)]
    pages, real = [page for page, _ in built], np.hstack([mask for _, mask in built])
    debugNote(f"left page moved down {step} px to meet the right one")
    joined = np.hstack(pages)

    def tidy(result):
        inner = trimSliver(cv2.cvtColor(result[..., :3], cv2.COLOR_RGB2GRAY))
        if inner == (0, 0, result.shape[1], result.shape[0]):
            return result
        debugStep("thin bright edge lines", result, [inner])
        return result[inner[1]:inner[3], inner[0]:inner[2]].copy()

    if CROP_GAPS:
        # the largest square-cornered part with picture everywhere: the side with most gap goes first
        left, top, right, bottom = 0, 0, real.shape[1], real.shape[0]
        missing = ~real
        rowsOut, columnsOut = missing[:, left:right].sum(1), missing[top:bottom].sum(0)
        while right - left > width * 0.05 and bottom - top > height * 0.05:
            counts = (rowsOut[top], rowsOut[bottom - 1], columnsOut[left], columnsOut[right - 1])
            worst = int(np.argmax(counts))
            if counts[worst] == 0:
                break
            if worst == 0:
                columnsOut[left:right] -= missing[top, left:right]
                top += 1
            elif worst == 1:
                bottom -= 1
                columnsOut[left:right] -= missing[bottom, left:right]
            elif worst == 2:
                rowsOut[top:bottom] -= missing[top:bottom, left]
                left += 1
            else:
                right -= 1
                rowsOut[top:bottom] -= missing[top:bottom, right]
        debugNote(f"gaps cropped: {left} px left, {top} top, {real.shape[1] - right} right, {real.shape[0] - bottom} bottom")
        debugStep("pages aligned on the common print", joined, [(left, top, right, bottom)])
        return tidy(joined[top:bottom, left:right].copy())
    joined[~real] = 255  # no picture there: white paper
    debugStep("pages aligned on the common print, gaps left white", joined)
    pages = [joined[:, :pages[0].shape[1]], joined[:, pages[0].shape[1]:]]
    spans = [(edges[0][1] + step - first, edges[0][2] + step - first), (edges[1][1] - first, edges[1][2] - first)]

    def blank(row):
        """Whether no page that really reaches this row has print in it."""
        return all(page[row, ..., :3].min() > 200 for page, (upper, under) in zip(pages, spans)
                   if upper <= row < under)

    # where one page overhangs the other, blank paper is trimmed; print is kept
    upper, under = 0, last - first
    while upper < max(span[0] for span in spans) and blank(upper):
        upper += 1
    while under > min(span[1] for span in spans) and blank(under - 1):
        under -= 1
    debugStep("blank overhang trimmed", joined, [(0, upper, width, under)])
    return tidy(joined[upper:under].copy())


EDGE_BLEND_MAX = 8               # px at full size: how far the item's edge and the white lid can run together


def trimEdgeBlend(gray, box, lid):
    """box drawn in past the soft edge a scan leaves where the item's cut meets the white lid: a few pixels
    that are neither, seen as a thin pale line round a dark print, or as a thin dark shadow line round a pale
    one. A real edge falls away steeply: a slow fade just inside it is the print, and stays."""
    checkStop()
    left, top, right, bottom = box
    inside = gray[top:bottom, left:right]
    cuts = []
    for side in (inside, inside[::-1], inside.T, inside.T[::-1]):
        depth, length, parts = EDGE_BLEND_MAX * 3, side.shape[1], 200
        cut = 0
        if side.shape[0] > depth and length >= parts:
            profile = np.stack([np.median(side[:depth, i * length // parts:(i + 1) * length // parts], 1)
                                for i in range(parts)], 1).astype(np.float32)
            body = np.median(profile[EDGE_BLEND_MAX + 4:], 0)
            steep = np.zeros_like(profile, bool)
            steep[:-1] = profile[:-1] - profile[1:] >= np.maximum(3, 0.05 * (lid - body))
            pale = (profile - body > np.maximum(12, 0.12 * (lid - body))) & steep
            run = np.argmin(pale, axis=0)  # pale pixels in a row from the border
            judged = (lid - body > 60) & ~pale.all(0) & (run <= EDGE_BLEND_MAX)
            if judged.mean() >= 0.1:
                widest = int(np.percentile(run[judged], 95))
                cut = widest + 1 if widest else 0
            # the dark shadow of a pale item's cut: a thin line, with the item's own pale body just inside it
            dark = profile[:EDGE_BLEND_MAX + 1] < (body - 40)
            shadow = dark.any(0) & (body > lid - 70) & ~(profile[EDGE_BLEND_MAX + 1:EDGE_BLEND_MAX + 5] < body - 25).any(0)
            if shadow.mean() >= 0.5:
                deepest = np.where(dark[:, shadow], np.arange(EDGE_BLEND_MAX + 1)[:, None], -1).max(0)
                cut = max(cut, int(np.percentile(deepest, 95)) + 1)
        cuts.append(cut)
    debugNote(f"soft edge cut further (top, bottom, left, right): {cuts} px")
    return left + cuts[2], top + cuts[0], right - cuts[3], bottom - cuts[1]


BAR_AT_BORDER = 0.35              # most of a side may have no bar yet (a bar that widens starts at the border)
BAR_DEPTH = 0.015                 # of the picture: the widest blank bar looked for beside a straight print edge


def trimSideBars(gray, box, lid):
    """box drawn in past a narrow blank bar lying between a border and a straight edge of print or paper.
    The edge may be slanted, so the bar widens: the whole of it goes. Print inside the bar keeps it."""
    checkStop()
    left, top, right, bottom = box
    inside = gray[top:bottom, left:right]
    cuts, creamy = [], []
    for side in (inside, inside[::-1], inside.T, inside.T[::-1]):
        paper = False
        depth = min(90, round(side.shape[0] * BAR_DEPTH))
        length, parts = side.shape[1], 200
        cut = 0
        if lid > 215 and depth > 6 and side.shape[0] > depth + 12 and length >= parts:
            profile = np.stack([np.median(side[:depth + 12, i * length // parts:(i + 1) * length // parts], 1)
                                for i in range(parts)], 1)
            dark = profile < min(200, lid - 45)
            dark[:3] = False  # the scanner's own hairline right at the border
            first = np.where(dark.any(0), dark.argmax(0), depth + 12)
            x = np.flatnonzero((first > 3) & (first < depth))
            if len(x) >= parts // 4 and np.mean(first == 3) < BAR_AT_BORDER:
                y = first[x].astype(np.float64)
                pairs = np.random.default_rng(0).integers(0, len(x), (600, 2))
                pairs = pairs[np.abs(x[pairs[:, 1]] - x[pairs[:, 0]]) > parts // 10]
                slopes = (y[pairs[:, 1]] - y[pairs[:, 0]]) / (x[pairs[:, 1]] - x[pairs[:, 0]])
                offsets = y[pairs[:, 0]] - slopes * x[pairs[:, 0]]
                # steeper than 1 degree is no edge of a levelled item
                keep = np.abs(slopes) <= np.tan(np.radians(1.0)) * length / parts
                slopes, offsets = slopes[keep], offsets[keep]
                if len(slopes):
                    fits = np.abs(y[None] - slopes[:, None] * x[None] - offsets[:, None]) <= 2.5
                    best = int(fits.sum(1).argmax())
                    on = x[fits[best]]
                    line = slopes[best] * np.arange(parts) + offsets[best]
                    printed = np.mean(first < np.minimum(line - 4, depth))
                    if len(on) >= parts // 4 and printed < 0.04:
                        edge = first[on]
                        # a thin line with paper behind it: that is the edge of the sheet, it goes as well
                        behind = np.array([np.argmin(dark[f:f + 12, i]) for f, i in zip(edge, on)])
                        width = int(np.percentile(behind[behind > 0], 90)) + 1 if np.median(behind) > 0 else 0
                        cut = min(depth, int(np.ceil(max(line[0], line[-1])))) + width
                        paper = cut <= NARROW_LID and stripIsPaper(side[3:max(4, cut - 2)])
        cuts.append(cut)
        creamy.append(paper)
    if max(cuts) <= NARROW_LID and not getattr(STOP_LOCAL, "wideLid", False):  # no wide bar or lid anywhere: cream ones are the item's own margin
        cuts = [0 if cream else cut for cut, cream in zip(cuts, creamy)]
    debugNote(f"blank bar beside a straight edge cut (top, bottom, left, right): {cuts} px")
    return left + cuts[2], top + cuts[0], right - cuts[3], bottom - cuts[1]


def trimSliver(gray):
    """(left, top, right, bottom) inside a hairline of lid along a border: a few pixels brighter than what
    lies just inside them, along a good part of the side, even a slanted or broken one."""
    checkStop()
    cuts = []
    for side in (gray, gray[::-1], gray.T, gray.T[::-1]):
        length, parts, cut = side.shape[1], 40, 0
        if side.shape[0] > 48 and length >= 200:
            profile = np.stack([np.median(side[:20, i * length // parts:(i + 1) * length // parts], 1)
                                for i in range(parts)], 1).astype(np.float32)
            body = np.stack([np.median(profile[d + 3:d + 9], 0) for d in range(10)])
            line = profile[:10] - body > 18
            # a line only shows where the picture beside it is dark: there it must run along most of the side
            seen = body < 200
            share = [max(np.mean(line[d]), np.sum(line[d] & seen[d]) / max(1, np.sum(seen[d]))
                         if np.sum(seen[d]) >= 3 else 0) for d in range(10)]
            starts = [d for d in range(2) if share[d] >= (0.2 if np.mean(line[d]) >= 0.2 else 0.6)]
            if starts:
                end = starts[0]
                while end < 8 and share[end] >= 0.15:
                    end += 1
                cut = end if end < 8 else 0  # deeper than this it is no line but part of the picture
        cuts.append(cut)
    debugNote(f"thin bright edge lines cut (top, bottom, left, right): {cuts} px")
    return cuts[2], cuts[0], gray.shape[1] - cuts[3], gray.shape[0] - cuts[1]


WEDGE_REACH = 0.012              # of the shorter side: a flat border deeper than this is a margin, not a leftover


def flatWedge(side, reach):
    """Depth of a flat one-colour strip that widens in a straight line along a border (side is indexed [depth,
    along it]): the fill an earlier turn or skew left behind. No scanner lid and no print is that even.
    0 when there is none."""
    band = side[:reach].astype(np.int16)
    length = band.shape[1]
    colours, counts = np.unique(band[0], axis=0, return_counts=True)
    same = (np.abs(band - colours[counts.argmax()]) <= 5).all(2)  # a resaved JPEG blurs the fill a little
    depth = np.where(same.all(0), reach, same.argmin(0))
    along = np.flatnonzero((depth > 0) & (depth < reach))
    if len(along) < 0.2 * length or np.ptp(along) < 0.25 * length or depth[along].max() < 4:
        return 0
    slope, offset = np.polyfit(along, depth[along], 1)
    on = np.abs(depth[along] - slope * along - offset) <= 1.5
    if on.mean() < 0.9 or not np.tan(np.radians(0.15)) <= abs(slope) <= np.tan(np.radians(3)):
        return 0
    return int(depth[along][on].max())  # off the line is the picture, not the wedge


def stripToPrint(side, reach):
    """Rows from a border to where the print starts, in the places where a grey strip shows against it."""
    length, parts = side.shape[1], 100
    profile = np.stack([np.median(side[:reach + 8, i * length // parts:(i + 1) * length // parts], 1)
                        for i in range(parts)], 1)
    body = np.median(profile[reach:], 0)
    away = np.abs(profile - body).sum(2)
    edge = profile[0]
    judged = (np.ptp(edge, axis=1) <= 20) & (edge.mean(1) > 100) & (away[0] > 60)
    near = away[:reach] <= 0.4 * away[0]
    held = near[:-2] & near[1:-1] & near[2:]  # the print holds for three rows
    found = judged & held.any(0)
    if found.sum() < 0.1 * parts:
        return 0
    # the strip ends on a straight line, even a slanted one: depths off that line are the artwork
    along, depth = np.flatnonzero(found), held.argmax(0)[found]
    first, second = np.triu_indices(len(along), 1)
    slope = np.median((depth[second] - depth[first]) / (along[second] - along[first]))
    off = depth - slope * along
    return int(depth[np.abs(off - np.median(off)) <= 3].max(initial=-2)) + 2  # and the soft rim


def blankWedgeBox(rgb):
    """(left, top, right, bottom) inside what an earlier turn or skew of this picture left along its borders,
    or None when it carries no such wedge."""
    checkStop()
    height, width = rgb.shape[:2]
    reach = max(8, round(min(height, width) * WEDGE_REACH))
    if min(height, width) < 8 * reach:
        return None
    turned = rgb.transpose(1, 0, 2)
    sides = rgb, rgb[::-1], turned, turned[::-1]
    wedges = [flatWedge(side, reach) for side in sides]
    if not any(wedges):
        return None
    top, bottom, left, right = [max(wedge, stripToPrint(side, reach)) for wedge, side in zip(wedges, sides)]
    debugNote(f"blank wedges left by an earlier turn: {wedges} px; cut (top, bottom, left, right): "
              f"{[top, bottom, left, right]} px")
    return left, top, width - right, height - bottom


STRIP_DEEPEST = 0.01             # of the side across: a thin strip of lid along a border is no deeper than this
STRIP_UNEVEN = 3                 # px of change along a side before its strip is straightened, not just cut


def stripProfile(side, cap):
    """Depth, all along a border, of the thin strip of lid on it (side is indexed [depth, along it, channel]).
    Zeros when there is none, None when lid reaches deeper than a strip, as round an item not yet cut out."""
    length = side.shape[1]
    band = side[:cap + 12].astype(np.float32)
    lid, body = band[0], np.median(band[cap:], 0)
    bright = (lid.mean(1) >= 130) & (np.ptp(lid, axis=1) <= 30)
    judged = bright & (np.abs(lid - body).sum(1) > 60)
    inside = np.abs(band - body).sum(2) < np.abs(band - lid).sum(2)  # nearer to the print than to the lid
    depth = np.where(inside.any(0), inside.argmax(0), cap + 12)
    none = np.zeros(length)
    if judged.mean() < 0.4:
        return none
    if np.mean(depth[judged] > cap) > 0.2:
        return None
    # a strip changes gently: far deeper than usual is pale print running off the edge
    judged &= depth <= min(cap, 2 * np.median(depth[judged]) + 8)
    places, spots = [], []
    for part in np.array_split(np.arange(length), 200):
        here = part[judged[part]]
        if len(here) >= 5:
            places.append(here.mean())
            spots.append(np.median(depth[here]))
    if len(spots) < 20 or np.mean(np.array(spots) >= 1) < 0.9:
        return none
    padded = np.pad(spots, 12, mode="edge")  # wide enough to pass over a short stretch of something pale
    smooth = np.median([padded[i:i + len(spots)] for i in range(25)], 0)
    return np.interp(np.arange(length), places, smooth) + 2  # and the soft rim


def unevenStrips(rgb):
    """[top, bottom, left, right] strip depths of a picture already cut down to thin, uneven strips of lid,
    or None when it is not one."""
    height, width = rgb.shape[:2]
    if min(height, width) < 800:
        return None
    turned = rgb.transpose(1, 0, 2)
    profiles = []
    for side in (rgb, rgb[::-1], turned, turned[::-1]):
        profile = stripProfile(side, round(min(height, width) * STRIP_DEEPEST))
        if profile is None:
            return None
        profiles.append(profile)
    if max(np.ptp(profile) for profile in profiles) < STRIP_UNEVEN:
        return None
    return profiles


def straightenStrips(pixels, profiles):
    """(pixels, box): every strip cut along its own uneven edge, the few pixels' difference stretched out, so
    no print is cut away to make the edge straight."""
    checkStop()
    height, width = pixels.shape[:2]
    top, bottom, left, right = profiles
    box = (int(round(np.median(left))), int(round(np.median(top))),
           width - int(round(np.median(right))), height - int(round(np.median(bottom))))
    columns, rows = box[2] - box[0], box[3] - box[1]
    x, y = np.linspace(0, 1, columns, dtype=np.float32), np.linspace(0, 1, rows, dtype=np.float32)
    at = lambda profile, share: np.interp(share * (len(profile) - 1), np.arange(len(profile)), profile).astype(np.float32)
    start, end = at(left, y), width - 1 - at(right, y)
    mapX = start[:, None] + x[None] * (end - start)[:, None]
    start, end = at(top, x), height - 1 - at(bottom, x)
    mapY = start[None] + y[:, None] * (end - start)[None]
    result = cv2.remap(pixels, mapX, mapY, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
    debugNote("uneven strips straightened and cut; depth from-to (top, bottom, left, right): "
              + ", ".join(f"{profile.min():.0f}-{profile.max():.0f}" for profile in profiles) + " px")
    return result, box


def thinStrips(rgb, cuts):
    """unevenStrips held to what the straight cut would take: cuts is that cut's [top, bottom, left, right]. A
    side it leaves alone is not touched and no strip is followed deeper than it cuts. None when the straight
    cut is no thin trim, or following the strips would not keep more of the print."""
    checkStop()
    if not any(cuts) or max(cuts) > min(rgb.shape[:2]) * STRIP_DEEPEST:
        return None
    profiles = unevenStrips(rgb)
    if not profiles:
        return None
    profiles = [np.minimum(profile, cut) for profile, cut in zip(profiles, cuts)]
    saved = [cut - np.median(profile) for cut, profile in zip(cuts, profiles) if profile.any()]
    return profiles if sum(saved) >= 4 else None


CRISP_REACH = 20                 # px: the widest blank strip measured exactly


def crispStrips(rgb):
    """Per side (top, bottom, left, right), the exact width of a white strip that stops dead at the print, or
    None. No shadow, no grey rim: the cut of such a side need not go any deeper."""
    checkStop()
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    widths = []
    for side in (gray, gray[::-1], gray.T, gray.T[::-1]):
        band = side[:CRISP_REACH + 10].astype(np.int16)
        if len(band) < CRISP_REACH + 10:
            widths.append(None)
            continue
        run = (band >= 200).argmin(0)  # leading white pixels; 0 also when there is none or no end
        along = np.arange(band.shape[1])
        run = np.minimum(run, CRISP_REACH)
        sharp = (run > 0) & (run < CRISP_REACH) & (band[run + 1, along] < 225)
        sharp &= np.abs(band[run + 1, along] - band[run + 9, along]) <= 25  # print goes on: not a thin rim
        if sharp.mean() < 0.15:
            widths.append(None)
            continue
        middle = np.median(run[sharp])
        near = np.abs(run[sharp] - middle) <= 1
        widths.append(int(np.ceil(np.percentile(run[sharp][near], 90))) if near.mean() >= 0.85 else None)
    return widths


def keepToCrispStrips(rgb, box):
    """box, pulled back out on the sides where it was cut deeper than a crisp white strip is wide."""
    checkStop()
    height, width = rgb.shape[:2]
    top, bottom, left, right = crispStrips(rgb)
    return (box[0] if left is None else min(box[0], left), box[1] if top is None else min(box[1], top),
            box[2] if right is None else max(box[2], width - right),
            box[3] if bottom is None else max(box[3], height - bottom))


def processImage(upright, scanned, level, crop):
    checkStop()
    """(result, box) for one upright picture; (None, box) when there was nothing to change."""
    pixels = np.asarray(upright.convert("RGB"))
    # a sliver of lid is measured exactly later on; here it would pass for corners left by an earlier turn
    inner = blankWedgeBox(pixels) if crop and not (scanned and tightLines(pixels)) else None
    if inner:
        debugStep("leftovers of an earlier turn cut", upright.convert("RGB"), [inner])
        piece = upright.crop(inner)
        result, box = processPicture(piece, scanned, level, crop)
        left, top = inner[:2]
        return (piece if result is None else result), (box[0] + left, box[1] + top, box[2] + left, box[3] + top)
    result, box = processPicture(upright, scanned, level, crop)
    if scanned or not (crop and level) or result is None or result.mode not in {"RGB", "RGBA", "L"}:
        return result, box
    width, height = upright.size
    cuts = [box[1], height - box[3], box[0], width - box[2]]  # top, bottom, left, right
    if min(cuts) < 0 or result.tobytes() != upright.crop(box).tobytes():
        return result, box  # turned or joined: more was done than a straight cut
    profiles = thinStrips(np.asarray(upright.convert("RGB")), cuts)
    if not profiles:
        return result, box
    pixels, kept = straightenStrips(np.asarray(upright.convert(result.mode)), profiles)
    piece = Image.fromarray(pixels)
    # a side with no strip to follow keeps at most its faint hairline cut
    full = (0, 0, *piece.size)
    sliver = trimSliver(np.asarray(piece.convert("L")))
    sides = (profiles[2], cuts[2]), (profiles[0], cuts[0]), (profiles[3], cuts[3]), (profiles[1], cuts[1])
    finish = [whole if strip.any() else max(whole - cut, min(whole + cut, found))
              for found, whole, (strip, cut) in zip(sliver, full, sides)]
    piece = piece.crop(tuple(finish)) if tuple(finish) != full else piece
    debugStep("uneven strips straightened and cut", piece.convert("RGB"))
    return piece, kept


def processPicture(upright, scanned, level, crop):
    checkStop()
    """processImage for a picture without leftovers along its borders."""
    if not level and not crop:
        return None, (0, 0, *upright.size)
    rgb = np.asarray(upright.convert("RGB"))
    photo = findEmbeddedPhoto(rgb) if crop and not scanned else None
    if photo:  # a screenshot: the photo in it is all there is to keep, as it is
        debugStep("photo in a screenshot", upright.convert("RGB"), [photo])
        return upright.crop(photo), photo
    angle, _, _, box, paper, skew = analyzeImage(rgb, scanned, level, crop)
    unturned = upright
    changed = angle or skew or box != (0, 0, *upright.size)
    debugGuide(rgb, angle, "levelled by this line" if angle or skew else "already level by this line")
    if angle or skew:
        if paper and upright.mode != "L":  # greyscale scans stay greyscale
            upright = upright.convert("RGB")
        elif upright.mode not in {"RGB", "RGBA", "L"}:
            upright = upright.convert("RGBA" if "transparency" in upright.info else "RGB")
        cutGaps = CROP_GAPS and not crop and not isinstance(paper, DiscFill)  # turned only: the blank corners go
        upright = Image.fromarray(straightenImage(np.asarray(upright), angle, None if cutGaps else paper, skew))
        if cutGaps:
            box = (0, 0, *upright.size)  # the box was measured on the larger canvas
    if scanned and crop and paper is not None and not isinstance(paper, DiscFill):
        gray = np.asarray(upright.convert("L"))
        box = trimEdgeBlend(gray, trimSideBars(gray, box, float(np.mean(paper))), float(np.mean(paper)))
        if not (angle or skew):
            kept = keepToCrispStrips(rgb, box)
            if kept != box:
                debugNote(f"crisp white strip: cut no deeper than it, {box} becomes {kept}")
                box = kept
        changed = bool(angle or skew) or box != (0, 0, *upright.size)
    debugCrop(rgb, angle, paper, skew, upright.size, box)
    result = upright.crop(box) if box != (0, 0, *upright.size) else upright
    booklet = BOOKLET_SHAPE[0] <= result.width / result.height <= BOOKLET_SHAPE[1]
    if level and (booklet or not scanned and not angle and not skew) and result.mode in {"RGB", "RGBA"}:
        pages = levelPages(np.asarray(result), scanned)
        if pages is not None and angle and not skew and not crop and all(abs(angle + turn) < TILT_MIN_APPLIED
                                                                         for turn in PAGE_TURNS):
            # the pages' own turns only undo the turn of the whole picture: the print was level all along,
            # and turning both ways would leave blank corners to cut for nothing
            debugNote(f"the pages' turns undo the whole picture's {angle}: the picture stays as it is")
            box = (0, 0, *unturned.size)
            result, changed = unturned, False
            pages = levelPages(np.asarray(unturned), scanned) if unturned.mode in {"RGB", "RGBA"} else None
        if pages is not None:
            result, changed = Image.fromarray(pages), True
    if level and scanned and not isinstance(paper, DiscFill):
        STOP_LOCAL.guide = None
        turn = findTurn(np.asarray(result.convert("RGB")))
        if turn:
            debugGuide(np.asarray(result.convert("RGB")), turn)
            if result.mode not in {"RGB", "RGBA", "L"}:
                result = result.convert("RGB")
            result = Image.fromarray(turnImage(np.asarray(result), turn))
            changed = True
            debugStep(f"turned {turn} so the text reads level", result.convert("RGB"))
    if crop and not isinstance(paper, DiscFill) and not STOP_LOCAL.tight:
        inner = trimSliver(np.asarray(result.convert("L")))
        if inner != (0, 0, *result.size):
            debugStep("thin bright edge lines", result.convert("RGB"), [inner])
            result, changed = result.crop(inner), True
            box = (box[0] + inner[0], box[1] + inner[1], box[0] + inner[2], box[1] + inner[3])
    return (result, box) if changed else (None, box)


def cropOneImage(source, destination, run, level=True, crop=True, split=False):
    """Returns the crop box, a list of boxes for a split scan, or None when the image had nothing to change.
    An unchanged image is only copied when it belongs to a mirrored output folder, so that folder stays complete."""
    with Image.open(source) as original:
        upright = ImageOps.exif_transpose(original)
        original.load()
        scanned = isScan(original)
        pieces = []
        if split:
            whole = upright if upright.mode in {"RGB", "RGBA", "L"} else upright.convert("RGB")
            pieces = [Image.fromarray(piece) for piece in splitItems(np.asarray(whole))]
        if not pieces:
            result, box = processImage(upright, scanned, level, crop)
            # a replaced or converted picture has the chosen type even when nothing else about it changes
            converted = destination.suffix.lower() != source.suffix.lower()
            if result is None and converted:
                result, box = upright, (0, 0, *upright.size)
            if result is None:
                if destination != source and destination.parent != source.parent:
                    UndoBuffer().write(run, destination, lambda partial: shutil.copy2(source, partial))
                debugFile("result, unchanged", source)
                return None
            result.load()
    checkStop()
    if not pieces:
        UndoBuffer().write(run, destination, lambda partial: saveCroppedImage(result, partial, original))
        debugFile("result", destination)
        if destination != source and destination.parent == source.parent and destination.stem == source.stem:
            UndoBuffer().remove(run, source)  # Replace with another type
        return box
    # several items: name_1, name_2 ... (on top of the _Cropped / _Leveled / _Split the plain result would get)
    boxes = []
    for number, piece in enumerate(pieces, 1):
        debugStep(f"item {number} cut out", piece)
        result, box = processImage(piece, scanned, level, crop)
        result = piece if result is None else result
        target = destination.with_name(f"{destination.stem}_{number}{destination.suffix}")
        UndoBuffer().write(run, target, lambda partial: saveCroppedImage(result, partial, original))
        debugFile(f"result of item {number}", target)
        boxes.append(box)
    if destination.parent == source.parent and destination.with_suffix("") == source.with_suffix(""):  # Replace: the parts take the original's place
        UndoBuffer().remove(run, source)
    return boxes


WORKERS_MAX = 8
STOP_GRACE = 1.5                 # seconds Stop waits for pictures in work before it lets them go
MEGAPIXELS_AT_ONCE = 300         # decoded pictures held together; a larger one runs alone


def cropAutoCropBars(jobs, report, shouldStop, device=None, level=True, crop=True, split=False, active=None,
                     debug=False, cropGaps=True, aiText=False):
    """report(done, total, label, box_or_None_or_Exception); active([labels in work]). Returns the run log path."""
    global CROP_GAPS, AI_TEXT
    CROP_GAPS, AI_TEXT = cropGaps, aiText  # one run at a time
    logPath = createAutoCropBarsLogPath("run")
    run = uuid.uuid4().hex
    deviceLine = chooseWarpDevice(len(jobs))
    if device:
        device(deviceLine)
    workers = max(1, min(len(jobs), WORKERS_MAX, os.cpu_count() or 1))
    free, busy, done, abandoned = threading.Condition(), {}, [0], [False]
    started = time.perf_counter()
    with logPath.open("w", encoding="utf-8") as log:
        log.write(f"{PRODUCT} v{VERSION}\nAuto-level: {level}  Crop: {crop}  Split: {split}  With AI: {aiText}\nImages: {len(jobs)}"
                  f"  at once: {workers}\n{deviceLine}\n")

        def one(job):
            STOP_LOCAL.check = lambda: shouldStop() or abandoned[0]
            source, destination, label = job
            try:
                with Image.open(source) as image:
                    size = min(MEGAPIXELS_AT_ONCE, image.width * image.height / 1e6)
            except Exception:
                size = 0
            with free:
                free.wait_for(lambda: sum(busy.values()) + size <= MEGAPIXELS_AT_ONCE or shouldStop())
                if shouldStop():
                    return
                busy[label] = size
                if active:
                    active(list(busy))
            began, detail = time.perf_counter(), ""
            try:
                if debug:
                    record = debugging.record = DebugRecord(source)
                    with Image.open(source) as image:
                        record.note(f"{PRODUCT} v{VERSION}\n       {source}\n       {image.width}x{image.height}, "
                                    f"dpi {image.info.get('dpi')}, scan: {isScan(image)}\n       Auto-level: {level}"
                                    f"  Crop: {crop}  Split: {split}  Replace: {destination == source}  Crop gaps: {cropGaps}  With AI: {aiText}"
                                    f"\n       {deviceLine}")
                    debugFile("original", source)
                outcome = cropOneImage(source, destination, run, level, crop, split)
                line = f"{'CHANGED ' + str(outcome) if outcome else 'UNCHANGED'}\t{source} -> {destination}"
            except StopRequested:  # Stop: this picture is dropped, nothing of it was written
                outcome, line = None, f"STOPPED\t{source}"
                if abandoned[0]:
                    return
                with free:
                    busy.pop(label, None)
                    log.write(f"{line}\t{time.perf_counter() - began:.1f}s\n")
                    log.flush()
                    if active:
                        active(list(busy))
                    free.notify_all()
                record = debugRecording()
                if record:
                    record.note(line)
                    record.log.close()
                    debugging.record = None
                return
            except Exception as error:  # one broken file must not stop the batch
                outcome = error
                line, detail = f"ERROR {error}\t{source}", "\n" + traceback.format_exc()
            record = debugRecording()
            if record:
                record.note(f"{line}{detail}\n       {time.perf_counter() - began:.1f}s")
                record.log.close()
                line += f"\tdebug: {record.folder}"
                debugging.record = None
            if abandoned[0]:
                return
            with free:
                busy.pop(label)
                done[0] += 1
                log.write(f"{line}\t{time.perf_counter() - began:.1f}s{detail}\n")
                log.flush()
                if active:
                    active(list(busy))
                report(done[0], len(jobs), label, outcome)
                free.notify_all()

        pool = concurrent.futures.ThreadPoolExecutor(workers)
        try:
            futures = [pool.submit(one, job) for job in jobs]
            pending = set(futures)
            while pending and not shouldStop():
                pending = {future for future in pending if not future.done()}
                time.sleep(0.05)
            if pending:  # Stop: a picture inside one long library call cannot be interrupted; give them a moment
                concurrent.futures.wait(pending, timeout=STOP_GRACE)
                pool.shutdown(wait=False, cancel_futures=True)
            else:
                pool.shutdown()
            for future in futures:
                if future.done() and not future.cancelled() and future.exception():
                    raise future.exception()
        finally:
            abandoned[0] = True  # whatever still runs after this writes nothing and reports nothing
        log.write(f"{'Stopped by user' if shouldStop() else 'Done'} in {time.perf_counter() - started:.1f}s\n")
    return logPath


FOLDER_ICON_SVG = (b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#EAECEF" '
                   b'stroke-width="1.5" stroke-linejoin="round"><path d="M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2.5h8.5A1.5 '
                   b'1.5 0 0 1 21 9v8.5a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z"/></svg>')

STYLESHEET = """
* { font-family: "Atkinson Hyperlegible Next", Inter, "Segoe UI", sans-serif; font-size: 14px; color: #EAECEF; }
QWidget#canvas { background: #0B0E11; }
QFrame#card { background: #1E2329; border-radius: 12px; }
QLabel#title { font-size: 20px; font-weight: 600; color: #FFFFFF; }
QLabel#muted { color: #848E9C; font-size: 13px; }
QLabel#path, QLabel#numbers { font-family: "JetBrains Mono", Consolas, monospace; font-size: 13px; }
QPushButton { background: #1E2329; border: 1px solid #474D57; border-radius: 6px; padding: 0 16px; min-height: 40px; font-weight: 600; }
QPushButton:hover { border-color: #848E9C; }
QPushButton:focus { border-color: #3B82F6; }
QPushButton:disabled { color: #848E9C; border-color: #2B3139; }
QPushButton#primary { background: #C6F432; border-color: #C6F432; color: #181A20; padding: 0 24px; }
QPushButton#primary:hover, QPushButton#primary:pressed { background: #A9D61C; border-color: #A9D61C; }
QPushButton#primary:disabled { background: #2F3A14; border-color: #2F3A14; color: #848E9C; }
QComboBox { background: #1E2329; border: 1px solid #474D57; border-radius: 6px; padding: 0 10px; min-height: 30px; }
QComboBox:hover { border-color: #848E9C; }
QComboBox:focus { border-color: #3B82F6; }
QComboBox:disabled { color: #848E9C; border-color: #2B3139; }
QComboBox QAbstractItemView { background: #1E2329; border: 1px solid #474D57; selection-background-color: #2B3139; }
QToolButton { background: transparent; border: none; border-radius: 6px; padding: 6px; }
QToolButton:hover { background: #2B3139; }
QToolButton:focus { background: #2B3139; }
QProgressBar { background: #2B3139; border: none; border-radius: 4px; max-height: 8px; }
QProgressBar::chunk { background: #C6F432; border-radius: 4px; }
QPlainTextEdit { background: #1E2329; border: none; border-radius: 12px; padding: 12px;
                 font-family: "JetBrains Mono", Consolas, monospace; font-size: 12px; }
QScrollBar:vertical { background: transparent; width: 8px; }
QScrollBar::handle:vertical { background: #474D57; border-radius: 4px; min-height: 24px; }
QScrollBar::add-line, QScrollBar::sub-line, QScrollBar::add-page, QScrollBar::sub-page { background: none; height: 0; }
"""


def readSettings():
    try:
        return json.loads((findAutoCropBarsDataFolder() / "settings.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def writeSettings(settings):
    findAutoCropBarsDataFolder().mkdir(parents=True, exist_ok=True)
    (findAutoCropBarsDataFolder() / "settings.json").write_text(json.dumps(settings), encoding="utf-8")


def runAutoCropBarsWindow(paths=()):
    from PySide6.QtCore import QByteArray, Qt, QThread, QUrl, Signal
    from PySide6.QtGui import QColor, QDesktopServices, QIcon, QPainter, QPen, QPixmap, QPolygonF
    from PySide6.QtCore import QPointF, QRectF
    from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QFileDialog, QFrame, QHBoxLayout, QLabel, QMainWindow,
                                   QMessageBox, QPlainTextEdit, QProgressBar, QPushButton, QToolButton, QVBoxLayout,
                                   QWidget)

    def openLocation(path):
        if path.is_file() and os.name == "nt":
            subprocess.Popen(["explorer", "/select,", str(path)])
        else:
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(path if path.is_dir() else path.parent)))

    class PathRow(QWidget):
        """Folder button placed right before every displayed path (global rule)."""
        def __init__(self, caption):
            super().__init__()
            self.path = None
            layout = QHBoxLayout(self)
            layout.setContentsMargins(0, 0, 0, 0)
            layout.setSpacing(8)
            self.openButton = QToolButton()
            pixmap = QPixmap()
            pixmap.loadFromData(QByteArray(FOLDER_ICON_SVG), "SVG")
            self.openButton.setIcon(QIcon(pixmap))
            self.openButton.setToolTip(f"Open {caption.lower()} location")
            self.openButton.setAccessibleName(f"Open {caption.lower()} location")
            self.openButton.clicked.connect(lambda: self.path and openLocation(self.path))
            caption_label = QLabel(caption)
            caption_label.setObjectName("muted")
            caption_label.setFixedWidth(56)
            self.text = QLabel()
            self.text.setObjectName("path")
            self.text.setTextInteractionFlags(Qt.TextSelectableByMouse)
            for widget in (caption_label, self.openButton):
                layout.addWidget(widget)
            layout.addWidget(self.text, 1)
            self.setVisible(False)

        def show_path(self, path):
            self.path = path
            self.text.setText(str(path))
            self.setVisible(True)

    class CropWorker(QThread):
        progressed = Signal(int, int, str, object)
        chosen = Signal(str)
        working = Signal(list)

        def __init__(self, paths, level, crop, replace, split, debug, cropGaps, aiText):
            super().__init__()
            self.debug, self.cropGaps, self.aiText = debug, cropGaps, aiText
            self.paths, self.level, self.crop, self.replace, self.split = paths, level, crop, replace, split
            self.jobs = None
            self.stopRequested = False
            self.logPath = None

        def run(self):
            self.logPath = cropAutoCropBars(self.jobs, self.progressed.emit, lambda: self.stopRequested,
                                            self.chosen.emit, self.level, self.crop, self.split, self.working.emit,
                                            self.debug, self.cropGaps, self.aiText)

    class ModelDownload(QThread):
        progressed = Signal(int)

        def __init__(self):
            super().__init__()
            self.stopRequested = False
            self.error = None

        def run(self):
            try:
                downloadAiModel(self.progressed.emit, lambda: self.stopRequested)
            except (OSError, StopRequested) as error:
                self.error = error

    def appIcon():
        """The program's own icon, drawn here so the program stays one file: a photo lying a little crooked,
        and the straight crop corners that frame it."""
        icon = QIcon()
        for side in (16, 24, 32, 48, 64, 128, 256):
            pixmap = QPixmap(side, side)
            pixmap.fill(Qt.transparent)
            paint = QPainter(pixmap)
            paint.setRenderHint(QPainter.Antialiasing)
            unit = side / 256
            paint.setPen(Qt.NoPen)
            paint.setBrush(QColor("#1b2230"))
            paint.drawRoundedRect(QRectF(8 * unit, 8 * unit, 240 * unit, 240 * unit), 44 * unit, 44 * unit)
            paint.save()
            paint.translate(128 * unit, 128 * unit)
            paint.rotate(-9)
            paint.setBrush(QColor("#e8eef9"))
            paint.drawRoundedRect(QRectF(-66 * unit, -56 * unit, 132 * unit, 112 * unit), 8 * unit, 8 * unit)
            paint.setBrush(QColor("#4f8cff"))
            paint.drawRect(QRectF(-54 * unit, -44 * unit, 108 * unit, 56 * unit))
            paint.setBrush(QColor("#ffffff"))
            paint.drawPolygon(QPolygonF([QPointF(-54 * unit, 12 * unit), QPointF(-14 * unit, -22 * unit), QPointF(12 * unit, 4 * unit),
                                         QPointF(30 * unit, -10 * unit), QPointF(54 * unit, 12 * unit)]))
            paint.restore()
            pen = QPen(QColor("#ff9f43"), max(1.5, 17 * unit))
            pen.setCapStyle(Qt.FlatCap)
            pen.setJoinStyle(Qt.MiterJoin)
            paint.setPen(pen)
            paint.setBrush(Qt.NoBrush)
            low, high, arm = 46 * unit, 210 * unit, 46 * unit
            for x, y, dx, dy in ((low, low, 1, 1), (high, low, -1, 1), (low, high, 1, -1), (high, high, -1, -1)):
                paint.drawPolyline(QPolygonF([QPointF(x + dx * arm, y), QPointF(x, y), QPointF(x, y + dy * arm)]))
            paint.end()
            icon.addPixmap(pixmap)
        return icon

    class Window(QMainWindow):
        def __init__(self):
            super().__init__()
            self.setWindowTitle(f"{PRODUCT} v{VERSION} - Under construction ⚠️")
            self.setWindowIcon(appIcon())
            self.resize(1240, 560)
            self.setMinimumSize(1240, 420)  # the whole top row fits, Stop included
            self.setAcceptDrops(True)
            self.worker = None
            self.download, self.waiting = None, None
            self.counts = {}
            canvas = QWidget()
            canvas.setObjectName("canvas")
            self.setCentralWidget(canvas)
            layout = QVBoxLayout(canvas)
            layout.setContentsMargins(24, 24, 24, 24)
            layout.setSpacing(16)

            top = QHBoxLayout()
            title = QLabel(PRODUCT)
            title.setObjectName("title")
            top.addWidget(title)
            self.device = QLabel()  # beside the title, so it takes no row of its own
            self.device.setObjectName("muted")
            self.device.setMinimumWidth(0)
            top.addWidget(self.device)
            top.addStretch(1)
            self.stopButton = QPushButton("Stop")
            self.stopButton.clicked.connect(self.stop)
            self.stopButton.setVisible(False)
            self.chooseButton = QPushButton("Choose folder")
            self.chooseButton.setObjectName("primary")
            self.chooseButton.setToolTip("Processes every image in the folder and its subfolders. Without Replace, "
                                         f"results go to a sibling folder ending in {OUTPUT_SUFFIX}, or {LEVEL_SUFFIX} with Crop off")
            self.chooseButton.clicked.connect(self.chooseFolder)
            settings = readSettings()
            self.levelBox = QCheckBox("Auto-level")
            self.levelBox.setToolTip("Straighten tilted and skewed scans; turn CDs so their text reads level")
            self.levelBox.setChecked(settings.get("level", True))
            self.cropBox = QCheckBox("Crop")
            self.cropBox.setToolTip("Cut off white strips, bright edge lines and app bars")
            self.cropBox.setChecked(settings.get("crop", True))
            self.splitBox = QCheckBox("Split")
            self.splitBox.setToolTip("Save each separate item on a scan as its own file (name_1, name_2 ...), "
                                     "levelled and cropped on its own")
            self.splitBox.setChecked(settings.get("split", False))
            self.gapsBox = QCheckBox("Crop gaps")
            self.gapsBox.setToolTip("Turning a page of a booklet spread leaves small corners with no picture. "
                                    "Checked: crop them off. Unchecked: leave them as white space")
            self.gapsBox.setChecked(settings.get("gaps", True))
            self.replaceBox = QCheckBox("Replace")  # never remembered: overwriting is chosen each session
            self.replaceBox.setToolTip(f"Overwrite the originals. Undo covers the last {UNDO_LIMIT} files only")
            self.undoButton = QPushButton("Undo")
            self.undoButton.setToolTip(f"Revert the last run (buffer: {UNDO_LIMIT} files)")
            self.undoButton.clicked.connect(self.undo)
            self.debugBox = QCheckBox("Debug")
            self.debugBox.setToolTip("Save every step as a picture, with a log, in a folder named after the image, "
                                     "beside it")
            self.debugBox.setChecked(settings.get("debug", False))
            self.aiBox = QCheckBox("with AI")
            self.aiBox.setToolTip("Straightens more scans: AI helps when Auto-level finds nothing to go by. "
                                  "Downloads 10 MB the first time; your pictures never leave this computer")
            self.aiBox.setChecked(settings.get("aiText", False))
            levelling = QHBoxLayout()  # close together, so it reads as one: Auto-level, with AI
            levelling.setSpacing(8)
            levelling.addWidget(self.levelBox)
            levelling.addWidget(self.aiBox)
            top.addLayout(levelling)
            for box in (self.cropBox, self.gapsBox, self.splitBox, self.replaceBox, self.debugBox):
                top.addWidget(box)
            for box in (self.levelBox, self.aiBox, self.cropBox, self.gapsBox, self.splitBox, self.debugBox):
                box.toggled.connect(self.saveSettings)
            self.levelBox.toggled.connect(self.aiBox.setVisible)  # it is a part of levelling
            self.aiBox.setVisible(self.levelBox.isChecked())
            self.aiBox.toggled.connect(self.fetchModel)
            self.formatBox = QComboBox()
            for name, value in (("Same format", ""), ("JPG", ".jpg"), ("PNG", ".png"), ("TIFF", ".tif"),
                                ("WebP", ".webp")):
                self.formatBox.addItem(name, value)
            self.formatBox.setCurrentIndex(max(0, self.formatBox.findData(settings.get("format", ""))))
            self.formatBox.setToolTip("File type of the results")
            self.formatBox.setAccessibleName("Output format")
            self.formatBox.currentIndexChanged.connect(self.saveSettings)
            top.addWidget(self.formatBox)
            top.addWidget(self.undoButton)
            top.addWidget(self.stopButton)
            top.addWidget(self.chooseButton)
            layout.addLayout(top)

            card = QFrame()
            card.setObjectName("card")
            cardLayout = QVBoxLayout(card)
            cardLayout.setContentsMargins(16, 16, 16, 16)
            cardLayout.setSpacing(12)
            self.stage = QLabel("Drop images or folders here.")
            self.progress = QProgressBar()
            self.progress.setTextVisible(False)
            self.numbers = QLabel()
            self.numbers.setObjectName("numbers")
            self.numbers.setVisible(False)
            self.sourceRow = PathRow("Source")
            self.outputRow = PathRow("Output")
            self.logRow = PathRow("Log")
            for widget in (self.stage, self.progress, self.numbers, self.sourceRow, self.outputRow, self.logRow):
                cardLayout.addWidget(widget)
            layout.addWidget(card)

            self.activity = QPlainTextEdit()
            self.activity.setReadOnly(True)
            self.activity.setPlaceholderText("Cropped files appear here")
            layout.addWidget(self.activity, 1)
            self.setStyleSheet(STYLESHEET)
            self.showUndo(True)
            self.fetchModel()

        def showUndo(self, idle):
            self.undoButton.setVisible(idle and UndoBuffer().count() > 0)

        def fetchModel(self):
            """Downloads the AI model when it is wanted and not here yet."""
            if not self.aiBox.isChecked():
                if self.download:
                    self.download.stopRequested = True
                return
            if self.download or aiModelPath().is_file():
                return
            self.download = ModelDownload()
            self.download.progressed.connect(self.showDownload)
            self.download.finished.connect(self.onDownloaded)
            self.showDownload(0)
            self.download.start()

        def showDownload(self, percent):
            if not self.worker:
                self.stage.setText(f"Downloading AI… {percent}%")

        def onDownloaded(self):
            error, self.download = self.download.error, None
            waiting, self.waiting = self.waiting, None
            if isinstance(error, StopRequested):
                self.stage.setText("Drop images or folders here.")
                self.fetchModel()  # ticked again meanwhile
            elif error:
                self.aiBox.setChecked(False)
                self.stage.setText("AI could not be downloaded. Check the internet connection, then try again.")
                self.stage.setToolTip(str(error))
                return
            else:
                self.stage.setText("AI is ready. Drop images or folders here.")
            if waiting:
                self.start(waiting)

        def chooseFolder(self):
            folder = QFileDialog.getExistingDirectory(self, "Folder with screenshots")
            if folder:
                self.start([Path(folder)])

        def dragEnterEvent(self, event):
            if event.mimeData().hasUrls() and not self.worker:
                event.acceptProposedAction()

        def dropEvent(self, event):
            self.start([Path(url.toLocalFile()) for url in event.mimeData().urls() if url.isLocalFile()])

        def saveSettings(self):
            writeSettings({"level": self.levelBox.isChecked(), "crop": self.cropBox.isChecked(),
                           "split": self.splitBox.isChecked(), "debug": self.debugBox.isChecked(),
                           "gaps": self.gapsBox.isChecked(), "aiText": self.aiBox.isChecked(),
                           "format": self.formatBox.currentData()})

        def setBusy(self, busy):
            for widget in (self.chooseButton, self.levelBox, self.cropBox, self.gapsBox, self.splitBox,
                           self.replaceBox, self.debugBox, self.formatBox):
                widget.setEnabled(not busy)
            self.aiBox.setEnabled(not busy)
            self.showUndo(not busy)
            self.chooseButton.setVisible(not busy)  # Stop takes its place
            self.stopButton.setEnabled(busy)
            self.stopButton.setVisible(busy)

        def start(self, paths):
            if self.download and self.aiBox.isChecked() and self.levelBox.isChecked():
                self.waiting = paths  # begins by itself once the model is here
                return
            level, crop, replace = self.levelBox.isChecked(), self.cropBox.isChecked(), self.replaceBox.isChecked()
            split = self.splitBox.isChecked()
            if not level and not crop and not split:
                self.stage.setText("Check Auto-level, Crop or Split first.")
                return
            jobs = planAutoCropBarsJobs(paths, replace, crop, level, self.formatBox.currentData())
            if not jobs:
                self.stage.setText("No images found.")
                return
            if replace and len(jobs) > UNDO_LIMIT and QMessageBox.warning(
                    self, PRODUCT, f"Replace {len(jobs)} originals?\n\nUndo can only bring back the last {UNDO_LIMIT}.",
                    QMessageBox.Yes | QMessageBox.Cancel, QMessageBox.Cancel) != QMessageBox.Yes:
                return
            self.counts = {"changed": 0, "unchanged": 0, "errors": 0}
            self.activity.clear()
            self.progress.setRange(0, len(jobs))
            self.progress.setValue(0)
            self.stage.setText("Processing…")
            self.numbers.setText("")
            self.numbers.setVisible(True)
            first = paths[0]
            self.sourceRow.show_path(first)
            self.outputRow.show_path((jobs[0][1].parent if split else jobs[0][1]) if first.is_file() else first if replace else findOutputFolder(first, findResultSuffix(level, crop)))
            self.logRow.setVisible(False)
            self.startedAt = dt.datetime.now()
            self.worker = CropWorker(paths, level, crop, replace, split, self.debugBox.isChecked(),
                                     self.gapsBox.isChecked(), level and self.aiBox.isChecked())
            self.worker.jobs = jobs
            self.worker.progressed.connect(self.onProgress)
            self.worker.chosen.connect(self.showDevice)
            self.worker.working.connect(self.showWorking)
            self.worker.finished.connect(self.onFinished)
            self.setBusy(True)
            self.worker.start()

        def undo(self):
            results = UndoBuffer().undo()
            failed = sum(1 for _, error in results if error)
            self.activity.clear()
            for path, error in results:
                self.activity.appendPlainText(f"NOT UNDONE {path}  {error}" if error else f"UNDONE     {path}")
            self.stage.setText(f"Undid {len(results) - failed} file(s)" + (f", {failed} not undone." if failed else "."))
            self.numbers.setVisible(False)
            self.showUndo(True)

        def showDevice(self, line):
            self.device.setText("GPU" if line.split(" -> ")[-1].startswith("using GPU") else "CPU")
            self.device.setToolTip(line)

        def stop(self):
            self.worker.stopRequested = True
            self.stopButton.setEnabled(False)
            self.stage.setText("Stopping…")

        def onProgress(self, index, total, relative, outcome):
            self.progress.setRange(0, total)
            self.progress.setValue(index)
            if isinstance(outcome, Exception):
                self.counts["errors"] += 1
                self.activity.appendPlainText(f"ERROR      {relative}  {outcome}")
            elif isinstance(outcome, list):
                self.counts["changed"] += 1
                self.activity.appendPlainText(f"SPLIT      {relative}  into {len(outcome)}")
            elif outcome:
                self.counts["changed"] += 1
                self.activity.appendPlainText(f"CHANGED    {relative}")
            else:
                self.counts["unchanged"] += 1
                self.activity.appendPlainText(f"UNCHANGED  {relative}")
            self.showNumbers(index, total)

        def showWorking(self, names):
            if not self.worker or self.worker.stopRequested or not names:
                return
            more = f" and {len(names) - 2} more" if len(names) > 2 else ""
            self.stage.setText(f"Processing {', '.join(names[:2])}{more}")

        def showNumbers(self, index, total):
            elapsed = int((dt.datetime.now() - self.startedAt).total_seconds())
            self.numbers.setText(f"{index}/{total}   changed {self.counts['changed']}   unchanged "
                                 f"{self.counts['unchanged']}   errors {self.counts['errors']}   {elapsed}s")

        def onFinished(self):
            stopped = self.worker.stopRequested
            if self.worker.logPath:
                self.logRow.show_path(self.worker.logPath)
            self.stage.setText("Stopped." if stopped else "Done.")
            self.worker = None
            self.setBusy(False)

        def closeEvent(self, event):
            if self.download:
                self.download.stopRequested = True
                self.download.wait()
            if self.worker:
                self.worker.stopRequested = True
                self.worker.wait()
            event.accept()

    if os.name == "nt":  # its own taskbar button and icon, not the one of the Python it runs on
        try:
            import ctypes
            ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("karpuzikov.AutoCropBars")
        except (AttributeError, OSError):
            pass
    app = QApplication.instance() or QApplication(sys.argv)
    app.setWindowIcon(appIcon())
    window = Window()
    window.show()
    if paths:  # files or folders dropped onto the script's icon
        window.start(list(paths))
    return app.exec()


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--headless":
        logPath = cropAutoCropBars(planAutoCropBarsJobs([Path(sys.argv[2]).resolve()], False), print, lambda: False, print)
        print("log:", logPath)
        return 0
    try:
        return runAutoCropBarsWindow([Path(argument).resolve() for argument in sys.argv[1:]])
    except Exception:
        message = traceback.format_exc()
        createAutoCropBarsLogPath("startup").write_text(message, encoding="utf-8")
        if os.name == "nt":
            import ctypes
            ctypes.windll.user32.MessageBoxW(0, message[-2500:], f"{PRODUCT} - startup error", 0x10)
        else:
            print(message, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
