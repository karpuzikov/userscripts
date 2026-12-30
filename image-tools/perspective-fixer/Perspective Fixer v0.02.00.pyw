# Perspective Fixer - turns an angled photo of a CD, booklet or print into a flat, straight picture.
# Double-click on Windows with Python 3.10+. Missing packages install on first start.
from __future__ import annotations

import ctypes
import datetime as dt
import hashlib
import importlib.util
import itertools
import json
import os
import subprocess
import sys
import tempfile
import threading
import traceback
import urllib.request
import uuid
from dataclasses import dataclass, field, replace
from pathlib import Path

VERSION = "0.2.0"
PRODUCT = "Perspective Fixer"
REQUIRED_PACKAGES = {"numpy": "numpy", "cv2": "opencv-python-headless", "PIL": "Pillow",
                     "pillow_heif": "pillow-heif", "PySide6": "PySide6"}


def installPackages(packages, *options):
    console = Path(sys.executable).with_name("python.exe")        # its own window, so the progress is visible
    result = subprocess.run([str(console), "-m", "pip", "install", "--disable-pip-version-check", *options, *packages],
                            creationflags=getattr(subprocess, "CREATE_NEW_CONSOLE", 0))
    importlib.invalidate_caches()
    return result.returncode == 0


def installMissingPackages():
    missing = [package for module, package in REQUIRED_PACKAGES.items() if importlib.util.find_spec(module) is None]
    if missing and not installPackages(missing):
        ctypes.windll.user32.MessageBoxW(None, "Could not install: " + ", ".join(missing)
                                         + "\n\nCheck the internet connection and start again.", PRODUCT, 0x10)
        sys.exit(1)


installMissingPackages()

import cv2  # noqa: E402
import numpy as np  # noqa: E402
import pillow_heif  # noqa: E402
from PIL import Image, ImageOps  # noqa: E402
from PySide6.QtCore import (QObject, QPointF, QRectF, QRunnable, QSize, QStandardPaths, Qt, QThreadPool,  # noqa: E402
                            Signal)
from PySide6.QtGui import (QActionGroup, QColor, QImage, QKeySequence, QPainter, QPalette, QPen, QPolygonF, QShortcut)  # noqa: E402
from PySide6.QtWidgets import (QApplication, QComboBox, QDoubleSpinBox, QFileDialog, QHBoxLayout, QLabel,  # noqa: E402
                               QMainWindow, QMenu, QMessageBox, QPushButton, QSizePolicy, QSplitter, QStyle,
                               QStyleOptionButton, QStyleOptionSpinBox, QStylePainter, QVBoxLayout, QWidget)

Image.MAX_IMAGE_PIXELS = None
pillow_heif.register_heif_opener()

IMAGE_TYPES = (".jpg", ".jpeg", ".png", ".webp", ".bmp", ".tif", ".tiff", ".heic", ".heif", ".avif")
SAVE_FILTERS = {".jpg": "JPEG (*.jpg)", ".png": "PNG (*.png)", ".tif": "TIFF (*.tif)"}


# ---------------------------------------------------------------- finding the corners
DETECT_SIDE = 1000               # photos are searched at this size, then refined at full size
MAX_TILT = 30                    # degrees a side may lean from upright
LINES_KEPT = 36                  # candidate lines per direction
EDGE_FULL = 30.0                 # colour step (Lab) that counts as a perfect edge
STEP_WIDTH = 6                   # pixels compared on each side of an edge; glare lines are thinner
NEST_MARGIN = 0.03               # glare lines of a case lie at most this far outside the artwork
NEST_SCORE_LOSS = 0.05           # an inner outline may score this much lower than the best one


def measureEdges(lab, segments):
    """Near-horizontal candidate lines y = a + b*x with the running sum of edge strength along each."""
    height, width = lab.shape[:2]
    smooth = cv2.GaussianBlur(lab, (0, 0), 1.2)
    fine = np.abs(cv2.Scharr(smooth, cv2.CV_32F, 0, 1)).max(2) / 16
    # The colour must really change across the edge: a thin glare line has the same colour on both sides.
    band = cv2.blur(lab, (1, STEP_WIDTH))
    step = np.zeros((height, width), np.float32)
    half = STEP_WIDTH // 2
    step[half:height - half] = np.sqrt(((band[2 * half:] - band[:height - 2 * half]) ** 2).sum(2))
    step = cv2.dilate(step, np.ones((3, 1)))
    peak = fine >= cv2.dilate(fine, np.ones((5, 1))) - 0.01
    strength = np.where(peak, np.minimum(np.minimum(fine * 1.5, step), EDGE_FULL) / EDGE_FULL, 0).astype(np.float32)
    strength[strength < 0.12] = 0

    delta = segments[:, 2:] - segments[:, :2]
    flat = np.abs(delta[:, 1]) < np.tan(np.radians(MAX_TILT)) * np.abs(delta[:, 0])
    segments, length = segments[flat], np.hypot(*delta[flat].T)
    segments = segments[np.argsort(-length)[:260]]
    if len(segments) < 2:
        return None
    # Every pair of segments lying on one line gives a long, accurate candidate.
    first, second = np.triu_indices(len(segments))
    xs = np.concatenate([segments[first][:, [0, 2]], segments[second][:, [0, 2]]], 1)
    ys = np.concatenate([segments[first][:, [1, 3]], segments[second][:, [1, 3]]], 1)
    meanX, meanY = xs.mean(1, keepdims=True), ys.mean(1, keepdims=True)
    b = ((xs - meanX) * (ys - meanY)).sum(1) / ((xs - meanX) ** 2).sum(1)
    a = meanY[:, 0] - b * meanX[:, 0]
    good = (np.abs(a[:, None] + b[:, None] * xs - ys).max(1) < 1.5) & (np.abs(b) < np.tan(np.radians(MAX_TILT)))
    a, b = a[good], b[good]
    unique = np.unique(np.rint(np.c_[a, a + b * width] / 1.5).astype(int), axis=0, return_index=True)[1]
    a, b = a[unique], b[unique]
    across = np.arange(width)
    ridge = strength.copy()
    strength = cv2.dilate(strength, np.ones((5, 1)))

    def follow(a, b):
        rows = np.rint(a[:, None] + b[:, None] * across).astype(int)
        return np.where((rows >= 0) & (rows < height), strength[np.clip(rows, 0, height - 1), across], 0)

    def rank(profile):
        # The best stretch counts, so a short object on a busy table still wins.
        gain = np.c_[np.zeros(len(profile)), np.cumsum(profile - strength.mean() - 0.12, 1)]
        low = np.minimum.accumulate(gain, 1)
        end = (gain - low).argmax(1)
        best = (gain - low).max(1)
        start = np.array([gain[k, :e + 1].argmin() for k, e in enumerate(end)], int)
        return best, start, end

    def distinct(a, b, best, apart, limit):
        kept = []
        for index in np.argsort(-best):
            if all(max(abs(a[index] - a[k]), abs(a[index] + b[index] * width - a[k] - b[k] * width)) > apart for k in kept):
                kept.append(index)
            if len(kept) == limit:
                break
        return kept

    best, start, end = rank(follow(a, b))
    kept = distinct(a, b, best, 2.5, 3 * LINES_KEPT)
    a, b, start, end = a[kept], b[kept], start[kept], end[kept]
    offsets = np.arange(-3, 4)
    for k in range(len(a)):                      # pull each line onto the edge it follows
        columns = np.arange(start[k], end[k])
        for _ in range(3):
            rows = np.rint(a[k] + b[k] * columns).astype(int)
            near = ridge[np.clip(rows[:, None] + offsets, 0, height - 1), columns[:, None]]
            weight = near.max(1)
            target = rows + offsets[near.argmax(1)]
            weight = weight / (1 + (target - a[k] - b[k] * columns) ** 2)
            if (weight > 0).sum() < 10:
                break
            b[k], a[k] = np.polyfit(columns, target, 1, w=np.sqrt(weight))
    profile = follow(a, b)
    kept = distinct(a, b, rank(profile)[0], 2.5, LINES_KEPT)
    return a[kept], b[kept], np.c_[np.zeros(len(kept)), np.cumsum(profile[kept], 1)]

def scoreSide(sums, line, start, end):
    """How well an outline side sits on a real edge that starts and stops at the corners."""
    last = sums.shape[1] - 1
    at = lambda position: sums[line, np.clip(np.rint(position), 0, last).astype(int)]
    length = end - start
    tip = 0.05 * length
    covered = (at(end) - at(start)) / length
    corners = np.minimum(at(start + tip) - at(start), at(end) - at(end - tip)) / tip
    beyond = (at(start) - at(start - tip) + at(end + tip) - at(end)) / (2 * tip)
    return 0.75 * covered + 0.25 * corners - 0.35 * beyond


def findOutlines(image):
    """All plausible outlines: (scores, side scores, corners in image pixels, TL TR BR BL), best first."""
    scale = min(1.0, DETECT_SIDE / max(image.shape[:2]))
    small = cv2.resize(image, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA) if scale < 1 else image
    height, width = small.shape[:2]
    lab8 = cv2.cvtColor(small, cv2.COLOR_BGR2LAB)
    detector = cv2.createLineSegmentDetector()
    found = [detector.detect(lab8[..., channel].copy())[0] for channel in range(3)]
    found = [item.reshape(-1, 4) for item in found if item is not None]   # OpenCV 4 and 5 differ in shape
    if not found:
        return None
    segments = np.concatenate(found)
    segments = segments[np.hypot(segments[:, 2] - segments[:, 0], segments[:, 3] - segments[:, 1]) > 0.025 * max(height, width)]
    lab = lab8.astype(np.float32)
    flat = measureEdges(lab, segments)
    upright = measureEdges(np.ascontiguousarray(lab.transpose(1, 0, 2)), segments[:, [1, 0, 3, 2]])
    if flat is None or upright is None:
        return None
    (ha, hb, hSums), (va, vb, vSums) = flat, upright
    x = (va[None] + vb[None] * ha[:, None]) / (1 - vb[None] * hb[:, None])
    y = ha[:, None] + hb[:, None] * x
    top, bottom, left, right = (grid.ravel() for grid in np.meshgrid(
        range(len(ha)), range(len(ha)), range(len(va)), range(len(va)), indexing="ij"))
    inside = (x >= -1) & (x <= width) & (y >= -1) & (y <= height)
    ok = (inside[top, left] & inside[top, right] & inside[bottom, left] & inside[bottom, right]
          & (y[bottom, left] - y[top, left] > 0.2 * height) & (y[bottom, right] - y[top, right] > 0.2 * height)
          & (x[top, right] - x[top, left] > 0.2 * width) & (x[bottom, right] - x[bottom, left] > 0.2 * width))
    top, bottom, left, right = top[ok], bottom[ok], left[ok], right[ok]
    if not len(top):
        return None
    sides = np.stack([scoreSide(hSums, top, x[top, left], x[top, right]),
                      scoreSide(vSums, right, y[top, right], y[bottom, right]),
                      scoreSide(hSums, bottom, x[bottom, left], x[bottom, right]),
                      scoreSide(vSums, left, y[top, left], y[bottom, left])], 1)
    lean = np.abs(hb[top] - hb[bottom]) + np.abs(vb[left] - vb[right])
    scores = 0.5 * sides.min(1) + 0.5 * sides.mean(1) - 0.5 * lean
    corners = np.stack([np.c_[x[r, c], y[r, c]] for r, c in ((top, left), (top, right), (bottom, right), (bottom, left))], 1)
    order = np.argsort(-scores)[:60000]
    return scores[order], sides[order], (corners[order] + 0.5) / scale - 0.5



def outlineArea(corners):
    diagonalA, diagonalB = corners[..., 2, :] - corners[..., 0, :], corners[..., 3, :] - corners[..., 1, :]
    return 0.5 * np.abs(diagonalA[..., 0] * diagonalB[..., 1] - diagonalA[..., 1] * diagonalB[..., 0])


def measureInset(outer, inner):
    """How far each corner coordinate of inner lies inside outer; negative = outside."""
    delta = inner - outer
    return np.stack([delta[..., 0, 0], delta[..., 0, 1], -delta[..., 1, 0], delta[..., 1, 1],
                     -delta[..., 2, 0], -delta[..., 2, 1], delta[..., 3, 0], -delta[..., 3, 1]], -1)


def chooseOutlines(outlines):
    scores, sides, corners = outlines
    size = np.sqrt(outlineArea(corners[0]))
    inset = measureInset(corners[0], corners)
    close = scores > scores[0] - NEST_SCORE_LOSS
    nested = close & (inset.min(1) > -0.008 * size) & (inset.max(1) < NEST_MARGIN * size)
    smaller = 1 - outlineArea(corners) / size ** 2
    artwork = int(np.argmax(np.where(nested, scores + 1.2 * smaller, -9)))
    return corners[artwork]


REFINE_REACH = 6                 # search this far (at DETECT_SIDE scale) for the exact edge


def refineCorners(image, corners):
    """Shift both ends of every side to the strongest colour step, then intersect the sides again."""
    scale = min(1.0, 2 * DETECT_SIDE / max(image.shape[:2]))
    small = cv2.resize(image, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA) if scale < 1 else image
    lab = cv2.cvtColor(small, cv2.COLOR_BGR2LAB).astype(np.float32)
    points = (corners + 0.5) * scale - 0.5
    unit = max(small.shape[:2]) / DETECT_SIDE
    offsets = np.arange(-REFINE_REACH - 6, REFINE_REACH + 6.01, 0.5)
    lines = []
    for index in range(4):
        start, end = points[index], points[(index + 1) % 4]
        direction = (end - start) / np.linalg.norm(end - start)
        normal = np.array([direction[1], -direction[0]])          # points out of the outline
        along = np.linspace(0.03, 0.97, 300)
        base = start + along[:, None] * (end - start)
        grid = base[:, None] + normal * offsets[None, :, None] * unit
        strip = cv2.remap(lab, grid[..., 0].astype(np.float32), grid[..., 1].astype(np.float32), cv2.INTER_LINEAR,
                          borderMode=cv2.BORDER_REPLICATE)
        sums = np.cumsum(np.pad(strip, ((0, 0), (1, 0), (0, 0))), 1)
        reach = 6                                                  # samples = 3 px on each side
        step = np.zeros(strip.shape[:2])
        for k in range(reach, strip.shape[1] - reach):
            inner, outer = (sums[:, k] - sums[:, k - reach]) / reach, (sums[:, k + reach] - sums[:, k]) / reach
            step[:, k] = np.minimum(np.linalg.norm(inner - outer, axis=1), EDGE_FULL)
        shifts = np.arange(-REFINE_REACH, REFINE_REACH + 0.01, 0.5)
        ends = np.stack(np.meshgrid(shifts, shifts, indexing="ij"), -1).reshape(-1, 2)
        wanted = ends[:, :1] * (1 - along) + ends[:, 1:] * along
        column = np.clip(np.rint((wanted - offsets[0]) / 0.5).astype(int), 0, len(offsets) - 1)
        total = step[np.arange(len(along)), column].mean(1) - 0.15 * np.abs(ends).max(1)
        first, last = (ends[total.argmax()] - 0.25) * unit
        lines.append((start + normal * first, end + normal * last))
    refined = []
    for index in range(4):
        (p, q), (r, s) = lines[index - 1], lines[index]
        a, b = q - p, s - r
        t = ((r[0] - p[0]) * b[1] - (r[1] - p[1]) * b[0]) / (a[0] * b[1] - a[1] * b[0])
        refined.append(p + a * t)
    limit = np.array(image.shape[1::-1]) - 1
    return np.clip((np.array(refined) + 0.5) / scale - 0.5, 0, limit)


def findCorners(image):
    """Corners of the artwork (TL, TR, BR, BL) or None."""
    outlines = findOutlines(image)
    return None if outlines is None else refineCorners(image, chooseOutlines(outlines))

# ---------------------------------------------------------------- flattening

SHAPES = {"Auto": None, "Square": (1, 1), "CD back": (137.5, 117.5), "Custom": None}


def loadImage(path):
    """(BGR pixels turned upright, colour profile)"""
    with Image.open(path) as original:
        profile = original.info.get("icc_profile")
        upright = ImageOps.exif_transpose(original)
        if upright.mode in ("CMYK", "LAB"):
            profile = None                                         # it described the old colour mode
        return cv2.cvtColor(np.asarray(upright.convert("RGB")), cv2.COLOR_RGB2BGR), profile


def isValidOutline(corners):
    """Convex, clockwise and not tiny."""
    edge = np.roll(corners, -1, 0) - corners
    following = np.roll(edge, -1, 0)
    turn = edge[:, 0] * following[:, 1] - edge[:, 1] * following[:, 0]
    return bool((turn > 0).all() and outlineArea(corners) > 100)


def measureRatio(corners, imageSize):
    """Real width / height of the photographed rectangle (Zhang & He, whiteboard rectification)."""
    centre = np.array(imageSize) / 2
    topLeft, topRight, bottomRight, bottomLeft = (np.append(point - centre, 1.0) for point in corners)
    diagonal = np.cross(topLeft, bottomRight)
    across = diagonal @ bottomLeft / (np.cross(topRight, bottomRight) @ bottomLeft) * topRight - topLeft
    down = diagonal @ topRight / (np.cross(bottomLeft, bottomRight) @ topRight) * bottomLeft - topLeft
    side = max(imageSize)
    focal = 0.8 * side                                             # a phone's main camera
    if abs(across[2] * down[2]) > 1e-9:
        squared = -(across[0] * down[0] + across[1] * down[1]) / (across[2] * down[2])
        if (0.5 * side) ** 2 < squared < (3 * side) ** 2:
            focal = squared ** 0.5
    lens = np.array([1 / focal, 1 / focal, 1])
    return float(np.linalg.norm(across * lens) / np.linalg.norm(down * lens))


@dataclass(frozen=True)
class Edit:
    """Everything the user can change for one photo."""
    corners: np.ndarray
    shape: str = "Auto"
    custom: tuple = (1.0, 1.0)
    margin: float = 0.0
    turns: int = 0


def measureFlatSize(edit, imageSize):
    """Width and height of the outlined area in the flat picture, before margin and rotation."""
    top, right, bottom, left = (np.linalg.norm(edit.corners[(k + 1) % 4] - edit.corners[k]) for k in range(4))
    width, height = max(top, bottom), max(left, right)
    ratio = measureRatio(edit.corners, imageSize)
    if edit.shape == "Custom":
        ratio = edit.custom[0] / edit.custom[1]
        if edit.turns % 2:                                         # width and height as seen in the result
            ratio = 1 / ratio
    elif SHAPES[edit.shape]:
        long, short = SHAPES[edit.shape]
        ratio = long / short if ratio >= 1 else short / long
    width = max(width, height * ratio)                             # never throw resolution away
    return width, width / ratio


def flattenImage(image, edit, longestSide=None):
    size = image.shape[1::-1]
    width, height = measureFlatSize(edit, size)
    margin = edit.margin / 100 * max(width, height)
    scale = 1.0 if longestSide is None else min(1.0, longestSide / (max(width, height) + 2 * margin))
    width, height, margin = width * scale, height * scale, margin * scale
    outWidth, outHeight = max(1, round(width + 2 * margin)), max(1, round(height + 2 * margin))
    left, top = (outWidth - width) / 2 - 0.5, (outHeight - height) / 2 - 0.5
    target = np.float32([[left, top], [left + width, top], [left + width, top + height], [left, top + height]])
    matrix = cv2.getPerspectiveTransform(edit.corners.astype(np.float32), target)
    flat = cv2.warpPerspective(image, matrix, (outWidth, outHeight),
                               flags=cv2.INTER_LINEAR if longestSide else cv2.INTER_LANCZOS4)
    return np.ascontiguousarray(np.rot90(flat, -edit.turns)) if edit.turns % 4 else flat


def saveImage(image, profile, path):
    """Written next to its final place first, so a failed save never damages an existing file.
    Camera data (location, date, phone) is left out on purpose."""
    picture = Image.fromarray(cv2.cvtColor(image, cv2.COLOR_BGR2RGB))
    options = {"icc_profile": profile} if profile else {}
    if path.suffix.lower() in (".jpg", ".jpeg"):
        options.update(format="JPEG", quality=95, subsampling=0)
    elif path.suffix.lower() == ".png":
        options.update(format="PNG")
    else:
        options.update(format="TIFF", compression="tiff_lzw")
    handle, temporary = tempfile.mkstemp(dir=path.parent, suffix=".tmp")
    os.close(handle)
    try:
        picture.save(temporary, **options)
        os.replace(temporary, path)
    except BaseException:
        os.unlink(temporary)
        raise


def flatName(source):
    suffix = source.suffix.lower()
    return source.stem + " flat" + (suffix if suffix in (".png", ".tif", ".tiff") else ".jpg")


def freePath(path):
    number, candidate = 2, path
    while candidate.exists():
        candidate = path.with_name(f"{path.stem} ({number}){path.suffix}")
        number += 1
    return candidate


def startEdit(image, finder=None, keepCase=True):
    """(edit, whether the corners were found, objects the AI saw)"""
    objects = finder.findObjects(image) if finder else []
    corners = placeCorners(image, objects[0], keepCase) if objects else None
    if corners is None:
        corners, objects = findCorners(image), []
    if corners is not None and isValidOutline(corners):
        return Edit(corners), True, objects
    height, width = image.shape[:2]
    box = np.array([[0.1, 0.1], [0.9, 0.1], [0.9, 0.9], [0.1, 0.9]]) * [width, height]
    return Edit(box), False, objects


# ---------------------------------------------------------------- local AI (Segment Anything 2.1)
# The AI says where whole objects are, roughly; the edge finder above then places the corners exactly.

AI_SIDE = 1024                   # the network always sees a square of this size
AI_BATCH = 16
AI_GRID = 12                     # points asked per direction when looking for all objects
AI_MIN_SURE = 0.6                # the network's own confidence in an outline...
AI_SURE_FILL = 0.95              # ...not needed when the shape is this close to four-sided
AI_MIN_FILL = 0.88               # how well the object must agree with a four-sided outline


def overlapShare(first, second):
    """Shared area divided by each one's own area."""
    shared = cv2.intersectConvexConvex(np.float32(first), np.float32(second))[0]
    return shared / max(outlineArea(first), 1), shared / max(outlineArea(second), 1)


def orderCorners(corners):
    """Clockwise, starting with the corner nearest the top left."""
    away = corners - corners.mean(0)
    corners = corners[np.argsort(np.arctan2(away[:, 1], away[:, 0]))]
    return np.roll(corners, -int(np.argmin(corners.sum(1))), 0)


def fitFourSides(mask, shape):
    """(share of agreement, corners) of the four-sided outline that follows a contour's straight stretches.
    A finger over an edge or a cup touching it makes a bump, and bumps have no straight stretch."""
    points = shape.reshape(-1, 2).astype(float)
    around = len(points)
    simple = cv2.approxPolyDP(shape, 0.004 * cv2.arcLength(shape, True), True).reshape(-1, 2).astype(float)
    if len(simple) < 4:
        return None
    vector = np.roll(simple, -1, 0) - simple
    length = np.hypot(*vector.T)
    lines = []                                                     # normal x, normal y, distance, length
    for k in np.argsort(-length)[:9]:
        if length[k] < 0.03 * around:
            break
        normal = np.array([vector[k][1], -vector[k][0]]) / length[k]
        distance = normal @ (simple[k] + vector[k] / 2)
        if all(normal @ other[:2] < 0.985 or abs(distance - other[2]) > 8 for other in lines):
            lines.append((*normal, distance))
    if len(lines) < 4:
        return None
    lines = np.array(lines)
    if cv2.contourArea(shape, True) < 0:                           # normals must point outwards
        lines = -lines
    sample = points[::max(1, around // 240)]
    gaps = np.abs(sample @ lines[:, :2].T - lines[:, 2])           # sample x line
    area, best = cv2.contourArea(shape), None
    for four in itertools.combinations(range(len(lines)), 4):
        sides = lines[list(four)]
        sides = sides[np.argsort(np.arctan2(sides[:, 1], sides[:, 0]))]
        following = sides[[1, 2, 3, 0]]
        cross = sides[:, 0] * following[:, 1] - sides[:, 1] * following[:, 0]
        if np.abs(cross).min() < 0.3:
            continue
        corners = np.c_[(sides[:, 2] * following[:, 1] - following[:, 2] * sides[:, 1]) / cross,
                        (sides[:, 0] * following[:, 2] - following[:, 0] * sides[:, 2]) / cross]
        if not isValidOutline(corners):
            corners = corners[::-1]
            if not isValidOutline(corners):
                continue
        support = (gaps[:, list(four)].min(1) < 5).mean()
        size = outlineArea(corners)
        score = support * min(size, area) / max(size, area)
        if best is None or score > best[0]:
            best = score, corners
    if best is None:
        return None
    # Each side again through all contour points on it, then the agreement in area.
    corners, final = best[1], []
    for k in range(4):
        start, along = corners[k], corners[(k + 1) % 4] - corners[k]
        reach = np.linalg.norm(along)
        along = along / reach
        offset = (points - start) @ [along[1], -along[0]]
        place = (points - start) @ along
        near = points[(np.abs(offset) < 5) & (place > 0.03 * reach) & (place < 0.97 * reach)]
        if len(near) < 10:
            return None
        dx, dy, x, y = cv2.fitLine(np.float32(near[::3]), cv2.DIST_L1, 0, 0.01, 0.01).ravel()
        final.append(np.cross([x, y, 1.0], [x + dx, y + dy, 1.0]))
    crossings = np.cross(np.roll(final, 1, 0), final)
    if np.abs(crossings[:, 2]).min() < 0.1:                        # two sides in a row are parallel
        return None
    corners = crossings[:, :2] / crossings[:, 2:]
    if not isValidOutline(corners):
        return None
    outline = np.zeros_like(mask)
    cv2.fillConvexPoly(outline, corners.round().astype(np.int32), 1)
    # The mask itself, not its contour: a table around an object has a hole and must not count as full.
    shared = cv2.countNonZero(mask & outline)
    return shared / max(cv2.countNonZero(mask) + outlineArea(corners) - shared, 1), corners


class ObjectFinder:
    def __init__(self, folder):
        if str(runtimeFolder()) not in sys.path:
            sys.path.insert(0, str(runtimeFolder()))
        import onnxruntime
        onnxruntime.set_default_logger_severity(3)
        options = onnxruntime.SessionOptions()
        options.enable_mem_pattern = False                         # required by DirectML
        wanted = [name for name in ("DmlExecutionProvider", "CPUExecutionProvider")
                  if name in onnxruntime.get_available_providers()]

        def load(providers):
            return [onnxruntime.InferenceSession(str(folder / name), options, providers=providers)
                    for name in ("vision_encoder.onnx", "prompt_encoder_mask_decoder.onnx")]
        try:
            self.encoder, self.decoder = load(wanted)
        except Exception:                                          # no usable graphics card: the processor does it
            writeErrorLog(traceback.format_exc())
            self.encoder, self.decoder = load(["CPUExecutionProvider"])
        self.image = self.features = None

    def look(self, image):
        if image is self.image:
            return
        square = cv2.resize(image, (AI_SIDE, AI_SIDE), interpolation=cv2.INTER_AREA)
        pixels = cv2.cvtColor(square, cv2.COLOR_BGR2RGB).astype(np.float32) / 255
        pixels = (pixels - np.float32([0.485, 0.456, 0.406])) / np.float32([0.229, 0.224, 0.225])
        found = self.encoder.run(None, {"pixel_values": pixels.transpose(2, 0, 1)[None]})
        self.image, self.features = image, {f"image_embeddings.{k}": value for k, value in enumerate(found)}

    def ask(self, points=None, boxes=None):
        """Outlines [(sureness, corners)] for points or boxes given as shares (0-1) of the picture."""
        prompts, answers, seen = points if points is not None else boxes, [], set()
        for start in range(0, len(prompts), AI_BATCH):
            part = np.float32(prompts[start:start + AI_BATCH]) * AI_SIDE
            count = len(part)
            isPoint = points is not None
            features = {name: np.repeat(value, count, 0) for name, value in self.features.items()}
            sure, masks, _ = self.decoder.run(None, {
                "input_points": part.reshape(count, 1, 1, 2) if isPoint else np.zeros((count, 1, 0, 2), np.float32),
                "input_labels": np.ones((count, 1, int(isPoint)), np.int64),
                "input_boxes": np.zeros((count, 0, 4), np.float32) if isPoint else part.reshape(count, 1, 4), **features})
            for confidence, mask in zip(sure.reshape(-1), masks.reshape(-1, *masks.shape[-2:])):
                inside = mask > 0                                  # neighbouring points give the same shape
                key = tuple((np.r_[inside[::8].sum(1), inside[:, ::8].sum(0)] // 6).tolist())
                if key in seen:
                    continue
                seen.add(key)
                outline = self.outlineOf(mask)
                if outline and (confidence >= AI_MIN_SURE or outline[0] >= AI_SURE_FILL):
                    answers.append((outline[0] * (0.6 + 0.4 * float(confidence)), outline[1]))
        return answers

    def outlineOf(self, mask):
        if not 0.01 < (mask > 0).mean() < 0.98:
            return None
        big = (cv2.resize(mask, (AI_SIDE, AI_SIDE), interpolation=cv2.INTER_LINEAR) > 0).astype(np.uint8)
        # Along most of two borders of the picture: this is the table or wall, not an object.
        if sum(line.mean() > 0.5 for line in (big[8], big[-9], big[:, 8], big[:, -9])) >= 2:
            return None
        shape = max(cv2.findContours(big, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)[0], key=cv2.contourArea)
        fitted = fitFourSides(big, shape)
        if fitted is None or fitted[0] < AI_MIN_FILL:
            return None
        fill, corners = fitted
        height, width = self.image.shape[:2]
        corners = orderCorners((corners + 0.5) * [width / AI_SIDE, height / AI_SIDE] - 0.5)
        return (min(fill, 1.0), corners) if isValidOutline(corners) else None

    def findObjects(self, image):
        """Every separate four-sided object, the most likely one first: a list of the AI's answers for it,
        each four corners, the most typical answer first."""
        self.look(image)
        steps = (np.arange(AI_GRID) + 0.5) / AI_GRID
        answers = self.ask(points=np.stack(np.meshgrid(steps, steps), -1).reshape(-1, 2))
        # An object that fills the picture is only seen in parts from points inside it: ask for the whole.
        answers += self.ask(boxes=[[k, k, 1 - k, 1 - k] for k in (0.01, 0.015, 0.02, 0.025, 0.03, 0.035, 0.04, 0.05)])
        answers.sort(key=lambda answer: -answer[0])
        groups = []                                                # the same object seen from different points
        for answer in answers:
            group = next((group for group in groups if min(overlapShare(answer[1], group[0][1])) > 0.85), None)
            if group is None:
                groups.append([answer])
            else:
                group.append(answer)
        distinct = []
        for group in groups:                                       # the answer closest to all the others wins
            every = np.array([corners for _, corners in group])
            apart = np.abs(every[:, None] - every[None]).max((2, 3)).sum(1)
            distinct.append((group[0][0], every[np.argsort(apart)]))

        def hides(outer, inner):
            """Whether inner is only a part of outer; not when outer is a poor answer few others support."""
            return (outer is not inner and overlapShare(inner[1][0], outer[1][0])[0] > 0.85
                    and outlineArea(outer[1][0]) > outlineArea(inner[1][0])
                    and not (outer[0] < 0.92 * inner[0] and len(outer[1]) < len(inner[1])))
        whole = [entry for entry in distinct if not any(hides(other, entry) for other in distinct)]
        # A poor outline around a better one is the table or wall behind it.
        whole = [entry for entry in whole if not any(
            other is not entry and overlapShare(other[1][0], entry[1][0])[0] > 0.85
            and outlineArea(other[1][0]) < outlineArea(entry[1][0]) and not hides(entry, other) for other in distinct)]
        size = np.array(image.shape[1::-1])

        def likely(entry):
            offCentre = np.linalg.norm(entry[1][0].mean(0) / size - 0.5)
            return entry[0] * outlineArea(entry[1][0]) ** 0.5 * (1 - 0.6 * offCentre)
        def partsOf(entry):
            """Things that touch, such as a CD and its obi, are also seen as one. If parts side by side
            fill the outline, they can be chosen on their own too."""
            parts = []
            for part in sorted(distinct, key=lambda other: -outlineArea(other[1][0])):
                if (part is not entry and overlapShare(part[1][0], entry[1][0])[0] > 0.85
                        and outlineArea(part[1][0]) < 0.85 * outlineArea(entry[1][0])
                        and all(max(overlapShare(part[1][0], other[1][0])) < 0.1 for other in parts)):
                    parts.append(part)
            parts = [part for part in parts if outlineArea(part[1][0]) > 0.1 * outlineArea(entry[1][0])]
            filled = sum(outlineArea(part[1][0]) for part in parts)
            return parts if len(parts) > 1 and filled > 0.8 * outlineArea(entry[1][0]) else []
        found = [part[1] for entry in sorted(whole, key=likely, reverse=True) for part in (entry, *partsOf(entry))]

        def isCutOff(corners):
            """A whole side lies on the picture's border."""
            onBorder = np.concatenate([corners < 0.005 * size, corners > 0.995 * size], 1)
            return onBorder.sum(0).max() >= 2
        return found[:1] + [answers for answers in found[1:] if not isCutOff(answers[0])]

    def findAt(self, image, point):
        """Outlines around a clicked point, the largest convincing one first."""
        self.look(image)
        share = np.array(point) / image.shape[1::-1]
        answers = [(score, corners) for score, corners in self.ask(points=[share])
                   if cv2.pointPolygonTest(np.float32(corners), [float(v) for v in point], False) >= 0]
        return [corners[None] for score, corners in sorted(answers, key=lambda answer: -answer[0] * outlineArea(answer[1]) ** 0.25)]


SNAP_ROOM = 0.10                 # surroundings kept around an object while its corners are placed
CASE_REACH = 0.012              # the AI's corners are at most this far off (share of the object)
CASE_LOSS = 0.008                # a side that cuts off more than this of the case is put back
PRINT_REACH = 0.13               # a print sits at most this far inside its case


def widenOutline(inner, outer, allowed):
    """inner, but with the sides of outer where inner cuts off more than allowed: an edge next to
    the border of a clear case is often the easier one to see."""
    inset = measureInset(outer, inner)
    lines = []
    for k, places in enumerate(((1, 3), (2, 4), (5, 7), (0, 6))):  # top, right, bottom, left
        source = outer if inset[list(places)].mean() > allowed else inner
        lines.append(np.cross([*source[k], 1.0], [*source[(k + 1) % 4], 1.0]))
    crossings = np.cross(np.roll(lines, 1, 0), lines)
    return crossings[:, :2] / crossings[:, 2:]


def placeCorners(image, answers, keepCase):
    """Exact corners from the AI's rough answers: of the whole object, or of the print inside its case.
    None if there is nothing to see."""
    rough = answers[0]
    lengths = [np.linalg.norm(rough[(k + 1) % 4] - rough[k]) for k in range(4)]
    width, height = max(lengths[0], lengths[2]), max(lengths[1], lengths[3])
    scale = min(1.0, 800 / max(width, height))
    width, height = width * scale, height * scale
    room = SNAP_ROOM * max(width, height)
    box = np.float32([[room, room], [room + width, room], [room + width, room + height], [room, room + height]])
    straight = cv2.getPerspectiveTransform(np.float32(rough), box)
    # Seen straight and alone, the object is much easier than in the whole photo.
    view = cv2.warpPerspective(image, straight, (round(width + 2 * room), round(height + 2 * room)),
                               flags=cv2.INTER_AREA if scale < 1 else cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    if view.std((0, 1)).max() < 3:                                 # one even colour: the AI saw something in nothing
        return None
    chosen, outlines, side = box.astype(float), findOutlines(view), max(width, height)
    scores, _, corners = outlines or (np.zeros(1), None, chosen[None])
    inset = measureInset(chosen, corners) / side
    if keepCase:
        # Clear plastic has several edges side by side and each answer follows others of them, so a
        # side may agree with any answer; of the outlines left, the one holding more of the case wins.
        seen = cv2.perspectiveTransform(np.float32(answers), straight).astype(float)
        off = np.min([np.abs(measureInset(answer, corners)) for answer in seen], 0) / side
        fits = off.max(1) < CASE_REACH
        value = scores - 12 * off.mean(1) - 8 * inset.mean(1)
    else:
        fits = (inset.min(1) > -0.03) & (inset.max(1) < PRINT_REACH)
        value = scores
    best = int(np.argmax(np.where(fits, value, -9)))
    if fits[best] and scores[best] > 0.3:
        chosen = corners[best]
        if keepCase:
            chosen = widenOutline(chosen, box.astype(float), CASE_LOSS * side)
        else:
            chosen = chooseOutlines((scores[fits], outlines[1][fits], corners[fits]))
    corners = cv2.perspectiveTransform(np.float32(chosen)[None], np.linalg.inv(straight))[0].astype(float)
    limit = np.array(image.shape[1::-1]) - 1
    refined = refineCorners(image, np.clip(corners, 0, limit))
    return refined if isValidOutline(refined) else np.clip(corners, 0, limit)


# ---------------------------------------------------------------- app data

def dataFolder():
    documents = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DocumentsLocation)
    return Path(documents) / "Karpuzikov Tools" / PRODUCT


def readSettings():
    try:
        return json.loads((dataFolder() / "settings.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def writeSettings(settings):
    dataFolder().mkdir(parents=True, exist_ok=True)
    (dataFolder() / "settings.json").write_text(json.dumps(settings), encoding="utf-8")


def writeErrorLog(text):
    folder = dataFolder() / "logs"
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f"error-{dt.datetime.now():%Y-%m-%d-%H-%M-%S}-{uuid.uuid4().hex[:8]}.log"
    path.write_text(f"{PRODUCT} {VERSION}\n{text}", encoding="utf-8")


# Name in the menu: (folder, revision on Hugging Face, {file: (bytes, SHA-256)})
AI_MODELS = {
    "AI small": ("small", "e0218acf80c8609ba2c7e53ef9666927653193fa", {
        "vision_encoder.onnx": (467440, "aacf1f7137bb6fffcf6bf166abcfabe28f57a76059254f3fb611c4a64a208119"),
        "vision_encoder.onnx_data": (162476288, "260fd1f0a34e72a3dc79a739e563b4facc0ba75504818b433a1f808e66637456"),
        "prompt_encoder_mask_decoder.onnx": (213114, "079c59b261f723ff5c6a125e69b0170a957b21c58738c28d2b0394ecd0587d7f"),
        "prompt_encoder_mask_decoder.onnx_data": (20958208, "f9e59a584ab8ced21fa812c211bc01084204db1c9e92a5ef4fb3a49972b4e864")}),
    "AI large": ("base-plus", "d5b7de42af8e81934c516f391925cc7aad95f507", {
        "vision_encoder.onnx": (702836, "6fd992cf796e6ad5a29f3b92a127f2ce33f7f320d63c8b3f02bf3775f5f692f4"),
        "vision_encoder.onnx_data": (305746496, "f8a5f1b14d02eb7ed3b3576ad6774b8ebcfef6cc20674d5f316d6144c60a08a5"),
        "prompt_encoder_mask_decoder.onnx": (213114, "f39eeec20243ed1c8f2cd013812e77813d937ddbc800fa4bc703761adc7e63cd"),
        "prompt_encoder_mask_decoder.onnx_data": (20958208, "445cd3f72a218815db10e336f4f1c46a6eb2713a0160a85af5365134607f32a7")})}
AI_RUNTIME = "onnxruntime-directml==1.24.4"                     # works with every graphics card


class Stopped(Exception):
    pass


def runtimeFolder():
    """The app's own copy: another onnxruntime in the same Python may not reach the graphics card,
    and replacing it could break other programs."""
    return dataFolder() / "runtime"


def modelFolder(name):
    return dataFolder() / "models" / f"sam2.1-{AI_MODELS[name][0]}"


def modelSize(name):
    return sum(size for size, _ in AI_MODELS[name][2].values())


def isModelReady(name):
    """Files get their final name only after their checksum was right, so name and size are enough here."""
    paths = [(modelFolder(name) / file, size) for file, (size, _) in AI_MODELS[name][2].items()]
    return (runtimeFolder() / "onnxruntime" / "__init__.py").is_file() and all(
        path.is_file() and path.stat().st_size == size for path, size in paths)


def downloadModel(name, progress, stop):
    folder, (kind, revision, files) = modelFolder(name), AI_MODELS[name]
    folder.mkdir(parents=True, exist_ok=True)
    received, total = 0, modelSize(name)
    for file, (size, checksum) in files.items():
        target = folder / file
        if target.is_file() and target.stat().st_size == size:
            received += size
            continue
        partial, digest = folder / (file + ".part"), hashlib.sha256()
        address = f"https://huggingface.co/onnx-community/sam2.1-hiera-{kind}-ONNX/resolve/{revision}/onnx/{file}"
        try:
            with urllib.request.urlopen(address, timeout=30) as answer, open(partial, "wb") as output:
                while block := answer.read(1 << 20):
                    if stop.is_set():
                        raise Stopped
                    output.write(block)
                    digest.update(block)
                    received += len(block)
                    progress(int(100 * received / total))
            if digest.hexdigest() != checksum:
                raise OSError("The downloaded file is damaged")
            os.replace(partial, target)
        finally:
            partial.unlink(missing_ok=True)
    if not (runtimeFolder() / "onnxruntime" / "__init__.py").is_file():
        if not installPackages([AI_RUNTIME], "--no-deps", "--upgrade", "--target", str(runtimeFolder())):
            raise OSError("The AI runtime could not be installed")


class JobSignals(QObject):
    done = Signal(object, object)                                  # result, error
    progress = Signal(int)


class Job(QRunnable):
    """Runs work(reportProgress) off the window's thread."""

    def __init__(self, work):
        super().__init__()
        self.work, self.signals = work, JobSignals()

    def run(self):
        try:
            result, error = self.work(self.signals.progress.emit), None
        except Stopped as problem:
            result, error = None, problem
        except Exception as problem:
            result, error = None, problem
            writeErrorLog(traceback.format_exc())
        self.signals.done.emit(result, error)


# ---------------------------------------------------------------- window

CANVAS, CARD, ELEVATED, BORDER = "#0B0E11", "#1E2329", "#2B3139", "#474D57"
TEXT, BODY, MUTED = "#FFFFFF", "#EAECEF", "#929AA5"
PRIMARY, PRIMARY_ACTIVE, ON_PRIMARY, INFO, NEGATIVE = "#C6F432", "#A9D61C", "#181A20", "#3B82F6", "#F6465D"

STYLE = f"""
QWidget {{ background: {CANVAS}; color: {BODY}; font-family: Inter, "Segoe UI"; font-size: 14px; }}
QPushButton {{ background: {CARD}; color: {TEXT}; border: 2px solid {CARD}; border-radius: 6px; padding: 0 12px;
               min-height: 28px; font-weight: 600; }}
QPushButton:hover {{ background: {ELEVATED}; border-color: {ELEVATED}; }}
QPushButton:pressed {{ background: {BORDER}; border-color: {BORDER}; }}
QPushButton:focus {{ border-color: {INFO}; }}
QPushButton:disabled {{ color: #6B7480; }}
QPushButton#primary {{ background: {PRIMARY}; color: {ON_PRIMARY}; border-color: {PRIMARY}; }}
QPushButton#primary:hover, QPushButton#primary:pressed {{ background: {PRIMARY_ACTIVE}; border-color: {PRIMARY_ACTIVE}; }}
QPushButton#primary:focus {{ border-color: {INFO}; }}
QPushButton#primary:disabled {{ background: #2F3A14; border-color: #2F3A14; color: {MUTED}; }}
QComboBox, QDoubleSpinBox {{ background: {ELEVATED}; color: {TEXT}; border: 2px solid {BORDER}; border-radius: 6px;
               padding: 0 6px; min-height: 28px; selection-background-color: {INFO}; }}
QComboBox:focus, QDoubleSpinBox:focus {{ border-color: {INFO}; }}
QComboBox:disabled, QDoubleSpinBox:disabled {{ color: #6B7480; }}
QComboBox QAbstractItemView {{ background: {ELEVATED}; color: {TEXT}; border: 1px solid {BORDER};
               selection-background-color: {BORDER}; outline: 0; }}
QPushButton::menu-indicator {{ image: none; width: 0; }}
QPushButton#menu {{ padding: 0 28px 0 12px; text-align: left; }}
QMenu {{ background: {ELEVATED}; color: {TEXT}; border: 1px solid {BORDER}; padding: 4px; }}
QMenu::item {{ background: transparent; padding: 6px 16px 6px 8px; border-radius: 4px; }}
QMenu::item:selected {{ background: {BORDER}; }}
QMenu::item:disabled {{ color: {MUTED}; }}
QMenu::separator {{ height: 1px; background: {BORDER}; margin: 4px 8px; }}
QMenu::indicator {{ width: 14px; height: 14px; margin-left: 6px; border: 2px solid {MUTED}; border-radius: 9px; }}
QMenu::indicator:checked {{ background: {PRIMARY}; border-color: {PRIMARY}; }}
QLabel#status {{ color: {MUTED}; }}
QLabel#status[bad="true"] {{ color: {NEGATIVE}; }}
QLabel#numbers {{ font-family: "JetBrains Mono", Consolas; color: {MUTED}; }}
QDoubleSpinBox::up-button, QDoubleSpinBox::down-button {{ background: transparent; border: 0; width: 20px; }}
QDoubleSpinBox::up-arrow, QDoubleSpinBox::down-arrow {{ image: none; }}
QSplitter::handle {{ background: {CANVAS}; }}
QToolTip {{ background: {ELEVATED}; color: {TEXT}; border: 1px solid {BORDER}; }}
"""
CORNER_NAMES = ("top left", "top right", "bottom right", "bottom left")


def toQImage(image):
    height, width = image.shape[:2]
    return QImage(image.data, width, height, image.strides[0], QImage.Format.Format_BGR888).copy()


def shrinkImage(image, side):
    scale = side / max(image.shape[:2])
    return image if scale >= 1 else cv2.resize(image, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)


class NumberBox(QDoubleSpinBox):
    """The style sheet removes the arrows of the platform, so they are drawn here."""

    def paintEvent(self, event):
        super().paintEvent(event)
        if self.buttonSymbols() == self.ButtonSymbols.NoButtons:
            return
        option = QStyleOptionSpinBox()
        self.initStyleOption(option)
        painter = QPainter(self)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        painter.setPen(QPen(QColor(BODY if self.isEnabled() else "#6B7480"), 1.5))
        for part, rise in ((QStyle.SubControl.SC_SpinBoxUp, 1), (QStyle.SubControl.SC_SpinBoxDown, -1)):
            middle = QRectF(self.style().subControlRect(QStyle.ComplexControl.CC_SpinBox, option, part, self)).center()
            painter.drawPolyline([middle + QPointF(-4, 2 * rise), middle + QPointF(0, -2 * rise), middle + QPointF(4, 2 * rise)])


class MenuButton(QPushButton):
    """Shows the current choice. Drawn as a plain button plus arrow: Qt ignores the padding of buttons with a menu."""

    def paintEvent(self, event):
        option = QStyleOptionButton()
        self.initStyleOption(option)
        option.features &= ~QStyleOptionButton.ButtonFeature.HasMenu
        painter = QStylePainter(self)
        painter.drawControl(QStyle.ControlElement.CE_PushButton, option)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        painter.setPen(QPen(QColor(BODY if self.isEnabled() else "#6B7480"), 1.5))
        middle = QPointF(self.width() - 15, self.height() / 2)
        painter.drawPolyline([middle + QPointF(-4, -2), middle + QPointF(0, 2), middle + QPointF(4, -2)])


class ImageView(QWidget):
    """A picture fitted into the available room."""

    def __init__(self, hint, name):
        super().__init__()
        self.picture, self.hint, self.pixels = None, hint, None    # pixels: size the coordinates refer to
        self.setMinimumSize(300, 260)
        self.setAccessibleName(name)
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Expanding)

    def show_(self, picture, pixels=None):
        self.picture = picture
        self.pixels = pixels or (picture and picture.size())
        self.update()

    def pictureArea(self):
        room = QRectF(self.rect()).adjusted(14, 14, -14, -14)
        size = self.pixels.toSizeF().scaled(room.size(), Qt.AspectRatioMode.KeepAspectRatio)
        area = QRectF(QPointF(0, 0), size)
        area.moveCenter(room.center())
        return area

    def paintEvent(self, event):
        painter = QPainter(self)
        painter.setRenderHints(QPainter.RenderHint.Antialiasing | QPainter.RenderHint.SmoothPixmapTransform)
        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(QColor(CARD))
        painter.drawRoundedRect(self.rect(), 12, 12)
        if self.picture is None:
            painter.setPen(QColor(MUTED))
            painter.drawText(self.rect(), Qt.AlignmentFlag.AlignCenter, self.hint)
            return
        area = self.pictureArea()
        # Shrink with averaging first: plain painting of a big photo in a small area looks jagged.
        wanted = (area.size() * self.devicePixelRatioF()).toSize()
        picture = self.picture
        if picture.width() > wanted.width():
            picture = picture.scaled(wanted, Qt.AspectRatioMode.IgnoreAspectRatio, Qt.TransformationMode.SmoothTransformation)
        painter.drawImage(area, picture)
        self.paintOver(painter, area)

    def paintOver(self, painter, area):
        pass


class CornerView(ImageView):
    """The photo with four corners. Drag one, or select it (click, Tab) and click or use the arrow keys.
    With the AI on, a click on another object chooses that one."""
    editStarted = Signal()
    objectPicked = Signal(object)
    cornersMoved = Signal(object)
    GRAB, LOUPE, LOUPE_ZOOM = 22, 168, 4

    def __init__(self, hint, name):
        super().__init__(hint, name)
        self.corners, self.selected, self.dragOffset, self.full, self.adjusting = None, None, None, None, False
        self.changing = False                                      # controls change, so focus moves are not the Tab key
        self.others, self.picking, self.placing = [], False, False  # placing: the next click puts the selected corner
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        self.setMouseTracking(True)

    def setCorners(self, corners):
        self.corners = corners
        self.update()

    def toScreen(self, point):
        area = self.pictureArea()
        return QPointF(area.x() + (point[0] + 0.5) * area.width() / self.pixels.width(),
                       area.y() + (point[1] + 0.5) * area.height() / self.pixels.height())

    def toImage(self, position):
        area = self.pictureArea()
        return np.array([(position.x() - area.x()) * self.pixels.width() / area.width() - 0.5,
                         (position.y() - area.y()) * self.pixels.height() / area.height() - 0.5])

    def cornerAt(self, position):
        gaps = [(self.toScreen(corner) - position).manhattanLength() for corner in self.corners]
        return int(np.argmin(gaps)) if min(gaps) < self.GRAB else None

    def select(self, index, adjusting=False):
        self.selected, self.adjusting, self.placing = index, adjusting, index is not None
        self.setAccessibleDescription("" if index is None else f"{CORNER_NAMES[index]} corner selected")
        self.update()

    def moveCorner(self, point):
        corners = self.corners.copy()
        corners[self.selected] = np.clip(point, 0, [self.pixels.width() - 1, self.pixels.height() - 1])
        if isValidOutline(corners):
            self.corners = corners
            self.cornersMoved.emit(corners)
            self.update()

    def mousePressEvent(self, event):
        if self.corners is None or event.button() != Qt.MouseButton.LeftButton:
            return
        hit = self.cornerAt(event.position())
        if hit is None and not self.placing:
            self.select(None)
            position = event.position()
            if self.picking and self.pictureArea().contains(position):
                self.objectPicked.emit(self.toImage(position))
            return
        self.editStarted.emit()
        self.adjusting = True
        if hit is None:                                            # click = put the selected corner here
            self.dragOffset = np.zeros(2)
            self.moveCorner(self.toImage(event.position()))
            self.placing = False
        else:
            self.select(hit, True)
            self.dragOffset = self.corners[hit] - self.toImage(event.position())
        self.update()

    def mouseMoveEvent(self, event):
        if self.corners is None:
            return
        if self.dragOffset is not None:
            self.moveCorner(self.toImage(event.position()) + self.dragOffset)
            self.placing = False                                   # it was dragged, so it is where it should be
        elif self.cornerAt(event.position()) is not None:
            self.setCursor(Qt.CursorShape.SizeAllCursor)
        elif self.picking and not self.placing and self.pictureArea().contains(event.position()):
            self.setCursor(Qt.CursorShape.PointingHandCursor)
        else:
            self.unsetCursor()

    def mouseReleaseEvent(self, event):
        self.dragOffset, self.adjusting = None, False
        self.update()

    def focusInEvent(self, event):
        if self.corners is not None and not self.changing and event.reason() in (Qt.FocusReason.TabFocusReason, Qt.FocusReason.BacktabFocusReason):
            self.select(0 if event.reason() == Qt.FocusReason.TabFocusReason else 3, True)
        super().focusInEvent(event)

    def focusOutEvent(self, event):
        self.select(None)
        super().focusOutEvent(event)

    def focusNextPrevChild(self, forward):
        if self.corners is not None and self.selected is not None and not self.changing:
            following = self.selected + (1 if forward else -1)
            if 0 <= following < 4:
                self.select(following, True)
                return True
        return super().focusNextPrevChild(forward)

    def keyPressEvent(self, event):
        steps = {Qt.Key.Key_Left: (-1, 0), Qt.Key.Key_Right: (1, 0), Qt.Key.Key_Up: (0, -1), Qt.Key.Key_Down: (0, 1)}
        if self.selected is not None and event.key() in steps:
            if not event.isAutoRepeat():
                self.editStarted.emit()
            self.adjusting = True
            far = 10 if event.modifiers() & Qt.KeyboardModifier.ShiftModifier else 1
            self.moveCorner(self.corners[self.selected] + np.array(steps[event.key()]) * far)
        elif self.selected is not None and event.key() == Qt.Key.Key_Escape:
            self.select(None)
        else:
            super().keyPressEvent(event)

    def paintOver(self, painter, area):
        if self.corners is None:
            return
        for outline in self.others:
            shape = QPolygonF([self.toScreen(corner) for corner in outline])
            for pen in (QPen(QColor(0, 0, 0, 170), 4), QPen(QColor(TEXT), 2, Qt.PenStyle.DashLine)):
                painter.setPen(pen)
                painter.setBrush(Qt.BrushStyle.NoBrush)
                painter.drawPolygon(shape)
        points = [self.toScreen(corner) for corner in self.corners]
        for colour, width in ((QColor(0, 0, 0, 170), 4), (QColor(INFO), 2)):
            painter.setPen(QPen(colour, width))
            painter.setBrush(Qt.BrushStyle.NoBrush)
            painter.drawPolygon(QPolygonF(points))
        for index, point in enumerate(points):
            chosen = index == self.selected
            painter.setPen(QPen(QColor("#000000"), 5))
            painter.setBrush(QColor(INFO) if chosen else Qt.BrushStyle.NoBrush)
            painter.drawEllipse(point, 9, 9)
            painter.setPen(QPen(QColor(TEXT), 2.5))
            painter.drawEllipse(point, 9, 9)
        if self.adjusting and self.selected is not None and self.full is not None:
            self.paintLoupe(painter, points[self.selected])

    def paintLoupe(self, painter, point):
        """Magnified surroundings of the selected corner, drawn towards the middle so it never hides it."""
        side, gap = self.LOUPE, 28
        left = point.x() + gap if point.x() < self.width() / 2 else point.x() - gap - side
        top = point.y() + gap if point.y() < self.height() / 2 else point.y() - gap - side
        box = QRectF(left, top, side, side)
        perPixel = max(self.LOUPE_ZOOM * self.pictureArea().width() / self.pixels.width(), 2.0)
        reach = side / perPixel / 2
        centre = self.corners[self.selected] + 0.5
        painter.save()
        painter.setClipRect(box)
        painter.fillRect(box, QColor("#000000"))
        x, y = int(centre[0] - reach) - 1, int(centre[1] - reach) - 1
        count = int(2 * reach) + 4
        crop = self.full[max(0, y):max(0, y + count), max(0, x):max(0, x + count)]
        if crop.size:
            origin = QPointF(left + (max(0, x) - centre[0] + reach) * perPixel, top + (max(0, y) - centre[1] + reach) * perPixel)
            painter.drawImage(QRectF(origin.x(), origin.y(), crop.shape[1] * perPixel, crop.shape[0] * perPixel),
                              toQImage(np.ascontiguousarray(crop)))
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        middle = box.center()
        for other in (self.selected - 1, (self.selected + 1) % 4):
            away = (self.corners[other] - self.corners[self.selected]) * perPixel
            for colour, width in ((QColor(0, 0, 0, 150), 3), (QColor(INFO), 1.5)):
                painter.setPen(QPen(colour, width))
                painter.drawLine(middle, middle + QPointF(*away))
        painter.restore()
        painter.setPen(QPen(QColor(TEXT), 2))
        painter.setBrush(Qt.BrushStyle.NoBrush)
        painter.drawRect(box)


@dataclass
class Photo:
    path: Path
    edit: Edit | None = None
    found: bool = True
    undo: list = field(default_factory=list)
    objects: list = field(default_factory=list)                    # everything the AI saw in the photo

    def currentObject(self):
        """Index of the object the corners are on, or None."""
        shares = [min(overlapShare(answers[0], self.edit.corners)) for answers in self.objects]
        return int(np.argmax(shares)) if shares and max(shares) > 0.7 else None


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.settings = readSettings()
        self.photos, self.index, self.image, self.profile, self.small = [], -1, None, None, None
        self.job, self.savedPath, self.busy = None, None, False
        self.finder, self.finderName, self.stop, self.downloading = None, None, threading.Event(), False
        self.detection = self.settings.get("detection", "Standard")
        if self.detection not in AI_MODELS or not isModelReady(self.detection):
            self.detection = "Standard"
        self.keepCase = self.settings.get("keepCase", True)
        self.setWindowTitle(f"{PRODUCT} {VERSION}")
        self.setAcceptDrops(True)
        self.setMinimumHeight(480)                                 # the width limit follows the visible controls
        self.resize(*self.settings.get("size", (1280, 780)))

        self.openButton = self.makeButton("Open", self.askPhotos, "Ctrl+O", "Open photos")
        self.previousButton = self.makeButton("Previous", lambda: self.goTo(self.index - 1), "PgUp", "Previous photo")
        self.counter = QLabel(objectName="numbers")
        self.nextButton = self.makeButton("Next", lambda: self.goTo(self.index + 1), "PgDown", "Next photo")
        self.detectButton = self.makeButton("Find corners", self.detectAgain, "Ctrl+F", "Find the corners again")
        self.detectionButton = self.makeDetectionMenu()
        self.otherButton = self.makeButton("Other object", self.pickNext, "Ctrl+E", "Go to the next object in the photo")
        self.stopButton = self.makeButton("Stop", self.stop.set, None, "Stop the download")
        self.undoButton = self.makeButton("Undo", self.undo, "Ctrl+Z", "Undo the last change")
        self.status = QLabel(objectName="status")
        self.showButton = self.makeButton("Show file", self.showSaved, None, "Show the saved picture in its folder")

        self.shapeBox = QComboBox()
        self.shapeBox.addItems(SHAPES)
        self.shapeBox.setAccessibleName("Shape")
        self.shapeBox.setToolTip("Proportions of the flat picture. Auto works them out from the photo.")
        self.widthBox, self.heightBox = self.makeNumber(1, 1000, "Width"), self.makeNumber(1, 1000, "Height")
        self.timesLabel = QLabel("×")
        self.marginBox = self.makeNumber(-5, 40, "Margin")
        self.marginBox.setSuffix(" %")
        self.marginBox.setSingleStep(0.5)
        self.marginBox.setToolTip("Room kept around the corners, for example to include the case. Below 0 trims.")
        self.rotateButton = self.makeButton("Rotate", self.rotate, "Ctrl+R", "Rotate the flat picture by 90°")
        self.sizeLabel = QLabel(objectName="numbers")
        self.saveAllButton = self.makeButton("Save all", self.saveAll, "Ctrl+Shift+S", "Flatten and save every open photo")
        self.saveButton = self.makeButton("Save", self.save, "Ctrl+S", "Save the flat picture")
        self.saveButton.setObjectName("primary")
        self.shapeBox.currentTextChanged.connect(lambda shape: self.change(shape=shape, custom=self.customShape()))
        for box in (self.widthBox, self.heightBox):
            box.valueChanged.connect(lambda _: self.change(custom=(self.widthBox.value(), self.heightBox.value())))
        self.marginBox.valueChanged.connect(lambda value: self.change(margin=value))

        self.photoView = CornerView("Drop photos here", "Photo with corners")
        self.photoView.editStarted.connect(self.remember)
        self.photoView.cornersMoved.connect(lambda corners: self.apply(replace(self.photo.edit, corners=corners)))
        self.photoView.objectPicked.connect(self.pickAt)
        self.flatView = ImageView("", "Flat picture")

        splitter = QSplitter()
        splitter.setHandleWidth(12)
        splitter.setChildrenCollapsible(False)
        splitter.addWidget(self.makePane([self.openButton, self.previousButton, self.counter, self.nextButton,
                                          self.detectButton, self.detectionButton, self.otherButton, self.undoButton,
                                          self.status, self.stopButton, self.showButton, None], self.photoView))
        shapeLabel, marginLabel = QLabel("Shape"), QLabel("Margin")
        self.flatControls = [shapeLabel, self.shapeBox, marginLabel, self.marginBox, self.rotateButton, self.sizeLabel, self.saveButton]
        splitter.addWidget(self.makePane([shapeLabel, self.shapeBox, self.widthBox, self.timesLabel, self.heightBox, marginLabel,
                                          self.marginBox, self.rotateButton, None, self.sizeLabel, self.saveAllButton,
                                          self.saveButton], self.flatView))
        splitter.setSizes([1000, 1000])
        holder = QWidget()
        layout = QVBoxLayout(holder)
        layout.setContentsMargins(12, 12, 12, 12)
        layout.addWidget(splitter)
        self.setCentralWidget(holder)
        self.refresh()

    # ---- building blocks

    def makeButton(self, text, action, shortcut, hint):
        button = QPushButton(text)
        button.clicked.connect(lambda: action())
        button.setToolTip(hint + (f" ({shortcut})" if shortcut else ""))
        if shortcut:
            # A button's own shortcut acts 100 ms late, even if the button was disabled meanwhile.
            QShortcut(QKeySequence(shortcut), self, lambda: button.isVisible() and button.click())
        return button

    def makeDetectionMenu(self):
        button, menu = MenuButton(self.detection, objectName="menu"), QMenu(self)
        button.setAccessibleName("Detection")
        button.setToolTip("How objects are found. AI copes with several objects and busy backgrounds; it runs on this PC.")
        self.detectionActions, self.keepActions = {}, {}
        for actions, choose, names in ((self.detectionActions, self.setDetection, ("Standard", *AI_MODELS)),
                                       (self.keepActions, self.setKeep, ("Whole case", "Print only"))):
            group = QActionGroup(self)
            for name in names:
                action = menu.addAction(name)
                action.setCheckable(True)
                action.triggered.connect(lambda _, name=name, choose=choose: choose(name))
                group.addAction(action)
                actions[name] = action
            if actions is self.detectionActions:
                menu.addSeparator()
        button.setMenu(menu)
        return button

    def makeNumber(self, low, high, name):
        box = NumberBox()
        box.setRange(low, high)
        box.setDecimals(1)
        box.setButtonSymbols(QDoubleSpinBox.ButtonSymbols.NoButtons if name != "Margin" else QDoubleSpinBox.ButtonSymbols.UpDownArrows)
        box.setAccessibleName(name)
        box.setToolTip(name)
        box.setKeyboardTracking(False)
        box.setFixedWidth(86 if name == "Margin" else 62)
        return box

    def makePane(self, controls, view):
        pane = QWidget()
        column = QVBoxLayout(pane)
        column.setContentsMargins(0, 0, 0, 0)
        column.setSpacing(8)
        bar = QWidget()
        bar.setFixedHeight(32)                                     # keeps both panes level when a row is empty
        row = QHBoxLayout(bar)
        row.setContentsMargins(0, 0, 0, 0)
        row.setSpacing(8)
        for control in controls:
            if control is None:
                row.addStretch()
            else:
                row.addWidget(control)
        column.addWidget(bar)
        column.addWidget(view, 1)
        return pane

    # ---- state

    @property
    def photo(self):
        return self.photos[self.index] if self.photos else None

    def say(self, text, bad=False):
        self.status.setText(text)
        self.status.setToolTip(text)
        self.status.setProperty("bad", bad)
        self.status.style().polish(self.status)

    def refresh(self):
        """Buttons and fields follow the current photo; the ones that can do nothing are not shown."""
        onPhoto = self.photoView.hasFocus()
        self.photoView.changing = True
        self.updateControls()
        self.photoView.changing = False
        if self.photoView.hasFocus() and not onPhoto:              # a button that hides hands its focus to the photo
            self.detectButton.setFocus(Qt.FocusReason.OtherFocusReason)

    def updateControls(self):
        ready = self.image is not None and self.photo.edit is not None
        many = len(self.photos) > 1
        for control in (self.previousButton, self.counter, self.nextButton, self.saveAllButton):
            control.setVisible(many)
        self.counter.setText(f"{self.index + 1}/{len(self.photos)}")
        self.openButton.setEnabled(not self.busy)
        self.previousButton.setEnabled(self.index > 0 and not self.busy)
        self.nextButton.setEnabled(self.index < len(self.photos) - 1 and not self.busy)
        self.saveAllButton.setEnabled(not self.busy)
        self.detectButton.setVisible(ready)
        useAi = self.detection in AI_MODELS
        self.detectionButton.setText(self.detection)
        self.detectionButton.setEnabled(not self.busy)
        self.detectionActions[self.detection].setChecked(True)
        self.keepActions["Whole case" if self.keepCase else "Print only"].setChecked(True)
        for action in self.keepActions.values():
            action.setEnabled(useAi)
        current = self.photo.currentObject() if ready else None
        others = [k for k in range(len(self.photo.objects)) if k != current] if ready else []
        self.otherButton.setVisible(useAi and bool(others))
        self.otherButton.setEnabled(not self.busy)
        self.photoView.picking = useAi and ready
        self.photoView.others = [self.photo.objects[k][0] for k in others] if useAi else []
        self.stopButton.setVisible(self.downloading)
        self.undoButton.setVisible(ready and bool(self.photo.undo))
        self.showButton.setVisible(self.savedPath is not None)
        for control in self.flatControls:
            control.setVisible(ready)
        custom = ready and self.photo.edit.shape == "Custom"
        for control in (self.widthBox, self.timesLabel, self.heightBox):
            control.setVisible(custom)
        for control in (self.detectButton, self.undoButton, self.saveButton, self.rotateButton, self.shapeBox,
                        self.marginBox, self.widthBox, self.heightBox, self.photoView):
            control.setEnabled(not self.busy)
        if not ready:
            self.photoView.setCorners(None)
            self.flatView.show_(None)
            return
        edit = self.photo.edit
        for box, value in ((self.widthBox, edit.custom[0]), (self.heightBox, edit.custom[1]), (self.marginBox, edit.margin)):
            box.blockSignals(True)
            box.setValue(value)
            box.blockSignals(False)
        self.shapeBox.blockSignals(True)
        self.shapeBox.setCurrentText(edit.shape)
        self.shapeBox.blockSignals(False)
        self.photoView.setCorners(edit.corners)
        self.drawFlat()

    def drawFlat(self):
        edit = self.photo.edit
        width, height = measureFlatSize(edit, self.image.shape[1::-1])
        margin = edit.margin / 100 * max(width, height)
        width, height = round(width + 2 * margin), round(height + 2 * margin)
        if edit.turns % 2:
            width, height = height, width
        self.sizeLabel.setText(f"{width}×{height}")
        self.sizeLabel.setToolTip("Size of the flat picture in pixels")
        scale = self.small.shape[1] / self.image.shape[1]
        preview = replace(edit, corners=(edit.corners + 0.5) * scale - 0.5)
        self.flatView.show_(toQImage(flattenImage(self.small, preview, 1400)), QSize(width, height))

    def apply(self, edit):
        self.photo.edit = edit
        if self.savedPath or self.status.text():
            self.savedPath = None
            self.say("")
        self.refresh()

    def remember(self):
        self.photo.undo.append(self.photo.edit)

    def change(self, **values):
        if self.photo and self.photo.edit:
            self.remember()
            self.apply(replace(self.photo.edit, **values))

    def customShape(self):
        """Custom starts from the shape shown now."""
        if self.shapeBox.currentText() != "Custom":
            return self.photo.edit.custom if self.photo and self.photo.edit else (1.0, 1.0)
        width, height = measureFlatSize(self.photo.edit, self.image.shape[1::-1])
        if self.photo.edit.turns % 2:
            width, height = height, width
        return (100.0, round(100 * height / width, 1)) if width <= height * 10 else (1000.0, round(1000 * height / width, 1))

    def rotate(self):
        self.change(turns=(self.photo.edit.turns + 1) % 4)

    def undo(self):
        if self.photo and self.photo.undo:
            self.apply(self.photo.undo.pop())

    # ---- work off the window's thread

    def start(self, message, work, finished, progressText=""):
        if self.busy:
            return
        self.focusBefore = self.focusWidget()
        self.busy = True
        self.savedPath = None
        self.say(message)
        self.refresh()
        self.finished, self.progressText = finished, progressText
        self.job = Job(work)
        self.job.setAutoDelete(False)
        self.job.signals.progress.connect(self.jobProgress)
        self.job.signals.done.connect(self.jobDone)
        QThreadPool.globalInstance().start(self.job)

    def jobProgress(self, number):
        self.say(self.progressText.format(number))

    def jobDone(self, result, error):
        self.busy = False
        self.finished(result, error)
        if self.focusBefore is not None and self.focusBefore.isVisible():
            self.focusBefore.setFocus(Qt.FocusReason.OtherFocusReason)
    def askPhotos(self):
        pattern = " ".join("*" + suffix for suffix in IMAGE_TYPES)
        names, _ = QFileDialog.getOpenFileNames(self, "Open photos", self.settings.get("openFolder", ""), f"Photos ({pattern})")
        if names and not self.busy:
            self.openPhotos([Path(name) for name in names])

    def openPhotos(self, paths):
        paths = [path for path in paths if path.suffix.lower() in IMAGE_TYPES and path.is_file()]
        if not paths:
            self.say("Not a photo", True)
            return
        self.settings["openFolder"] = str(paths[0].parent)
        self.photos = [Photo(path) for path in paths]
        self.goTo(0)

    def goTo(self, index):
        if self.busy or not 0 <= index < len(self.photos):
            return
        self.index, self.image = index, None
        photo = self.photo
        self.photoView.select(None)
        self.photoView.show_(None)
        self.photoView.hint = "Loading…"
        self.setWindowTitle(f"{photo.path.name} - {PRODUCT} {VERSION}")

        def work(_):
            image, profile = loadImage(photo.path)
            failed = False
            if photo.edit:
                found = photo.edit, photo.found, photo.objects
            else:
                try:
                    found = self.detect(image)
                except Exception:                                  # the photo itself is fine, so show it
                    writeErrorLog(traceback.format_exc())
                    found, failed = startEdit(image), True
            return image, profile, shrinkImage(image, 1600), failed, *found

        def finished(result, error):
            if error is not None:
                self.photoView.hint = "Could not read this file as a photo"
                self.photoView.update()
                self.say("")
                self.refresh()
                return
            self.image, self.profile, self.small, failed, photo.edit, photo.found, photo.objects = result
            self.photoView.full = self.image
            self.photoView.show_(toQImage(self.small), QSize(self.image.shape[1], self.image.shape[0]))
            self.sayFound()
            if failed:
                self.say("AI did not work, used Standard", True)
            self.refresh()

        self.start("Finding corners…", work, finished)

    # ---- detection

    def detect(self, image):
        """Runs off the window's thread."""
        if self.detection not in AI_MODELS:
            return startEdit(image)
        if self.finderName != self.detection:
            self.finder = None                                     # frees the other model first
            self.finder, self.finderName = ObjectFinder(modelFolder(self.detection)), self.detection
        return startEdit(image, self.finder, self.keepCase)

    def sayFound(self):
        count = len(self.photo.objects) if self.detection in AI_MODELS else 0
        self.say("No corners found, drag them" if not self.photo.found else f"{count} objects, click one" if count > 1 else "")

    def setDetection(self, name):
        if name == self.detection:
            return
        if name not in AI_MODELS or isModelReady(name):
            self.useDetection(name)
            return
        self.refresh()                                             # the menu shows the old choice until it is ready
        question = QMessageBox(QMessageBox.Icon.Question, name, f"Download {name} ({modelSize(name) / 1e6:.0f} MB)?", parent=self)
        question.setInformativeText("SAM 2.1 by Meta, from Hugging Face. It is downloaded once and runs on this PC: "
                                    "your photos stay here.")
        download = question.addButton("Download", QMessageBox.ButtonRole.AcceptRole)
        question.addButton(QMessageBox.StandardButton.Cancel)
        question.setDefaultButton(download)
        question.exec()
        if question.clickedButton() is not download:
            return

        def finished(_, error):
            self.downloading = False
            if error is None:
                self.say("")
                self.useDetection(name)
                return
            stopped = isinstance(error, Stopped)
            self.say("" if stopped else "Not downloaded", not stopped)
            self.refresh()
            if not stopped:
                QMessageBox.warning(self, "Not downloaded", f"{error}.\nCheck the internet connection and choose {name} again.")

        self.stop.clear()
        self.downloading = True
        self.start("Downloading 0 %", lambda progress: downloadModel(name, progress, self.stop), finished, "Downloading {} %")

    def useDetection(self, name):
        self.detection = self.settings["detection"] = name
        self.refresh()
        if self.photo and self.photo.edit:
            self.detectAgain()

    def setKeep(self, name):
        if (name == "Whole case") == self.keepCase:
            return
        self.keepCase = self.settings["keepCase"] = name == "Whole case"
        if self.photo and self.photo.edit:
            current = self.photo.currentObject()
            if current is None:
                self.detectAgain()
            else:
                self.pick(current)

    def pick(self, index):
        self.placeOn(lambda: self.photo.objects[index])

    def pickNext(self):
        current = self.photo.currentObject()
        self.pick(0 if current is None else (current + 1) % len(self.photo.objects))

    def pickAt(self, point):
        """A click on a listed object chooses it; elsewhere the AI is asked what is there."""
        photo, current = self.photo, self.photo.currentObject()
        hits = [k for k, answers in enumerate(photo.objects) if k != current
                and cv2.pointPolygonTest(np.float32(answers[0]), [float(value) for value in point], False) >= 0]
        if hits:
            self.pick(min(hits, key=lambda k: outlineArea(photo.objects[k][0])))
            return
        image, corners = self.image, photo.edit.corners

        def ask():
            if self.finderName != self.detection:
                self.detect(image)
            return next((answers for answers in self.finder.findAt(image, point)
                         if min(overlapShare(answers[0], corners)) < 0.8
                         and outlineArea(answers[0]) > 0.04 * outlineArea(corners)), None)
        self.placeOn(ask)

    def placeOn(self, choose):
        """Moves the corners to the object that choose() gives."""
        image, photo = self.image, self.photo

        def work(_):
            answers = choose()
            return answers, None if answers is None else placeCorners(image, answers, self.keepCase)

        def finished(result, error):
            answers, corners = result if error is None else (None, None)
            if corners is None or not isValidOutline(corners):
                self.say("Nothing found there" if error is None else "AI did not work", error is not None)
            else:
                if not any(known is answers for known in photo.objects):
                    photo.objects.append(answers)
                self.remember()
                photo.edit, photo.found = replace(photo.edit, corners=corners), True
                self.say("")
            self.refresh()

        self.start("Finding corners…", work, finished)

    def detectAgain(self):
        image, photo = self.image, self.photo

        def finished(result, error):
            if error is not None:
                self.say("Could not find corners", True)
                self.refresh()
                return
            edit, found, photo.objects = result
            if found:
                photo.found = True
                self.remember()
                photo.edit = replace(photo.edit, corners=edit.corners)
            self.say("No corners found, drag them")
            if found:
                self.sayFound()
            self.refresh()

        self.start("Finding corners…", lambda _: self.detect(image), finished)

    def save(self):
        source = self.photo.path
        name = flatName(source)
        folder = self.settings.get("saveFolder", str(source.parent))
        if not Path(folder).is_dir():
            folder = str(source.parent)
        first = SAVE_FILTERS.get(Path(name).suffix, SAVE_FILTERS[".tif"])
        chosen, kind = QFileDialog.getSaveFileName(self, "Save flat picture", str(Path(folder) / name),
                                                   ";;".join(SAVE_FILTERS.values()), first)
        if not chosen:
            return
        target = Path(chosen)
        if target.suffix.lower() not in (".jpg", ".jpeg", ".png", ".tif", ".tiff"):
            target = Path(chosen + next(suffix for suffix, label in SAVE_FILTERS.items() if label == kind))
        self.settings["saveFolder"] = str(target.parent)
        image, profile, edit = self.image, self.profile, self.photo.edit

        def finished(_, error):
            self.reportSaved(target if error is None else None, "Saved", error)

        self.start("Saving…", lambda _: saveImage(flattenImage(image, edit), profile, target), finished)

    def saveAll(self):
        folder = QFileDialog.getExistingDirectory(self, "Save all flat pictures in", self.settings.get("saveFolder", ""))
        if not folder:
            return
        self.settings["saveFolder"] = folder
        photos, total = list(self.photos), len(self.photos)

        def work(progress):
            saved, unsure = [], []
            for number, photo in enumerate(photos, 1):
                progress(number)
                try:
                    image, profile = loadImage(photo.path)
                    if photo.edit is None:
                        photo.edit, photo.found, photo.objects = self.detect(image)
                    if not photo.found and not photo.undo:         # nobody has set these corners
                        unsure.append(photo)
                        continue
                    target = freePath(Path(folder) / flatName(photo.path))
                    saveImage(flattenImage(image, photo.edit), profile, target)
                    saved.append(target)
                except Exception:
                    writeErrorLog(traceback.format_exc())
                    unsure.append(photo)
            return saved, unsure

        def finished(result, error):
            saved, unsure = result if error is None else ([], photos)
            text = f"Saved {len(saved)}/{total}" + (f", check {photos.index(unsure[0]) + 1}" if unsure else "")
            self.reportSaved(saved[-1] if saved else None, text, error, bool(unsure))

        self.start(f"Saving 1/{total}…", work, finished, "Saving {}/" + f"{total}…")

    def reportSaved(self, path, text, error, bad=False):
        self.savedPath = path
        self.say(text if error is None else "Not saved", bad or error is not None)
        self.refresh()
        if error is not None:
            QMessageBox.warning(self, "Not saved", f"{getattr(error, 'strerror', None) or error}.\nPick another folder or name.")

    def showSaved(self):
        subprocess.Popen(f'explorer /select,"{self.savedPath}"')

    # ---- window events

    def dragEnterEvent(self, event):
        if event.mimeData().hasUrls() and not self.busy:
            event.acceptProposedAction()

    def dropEvent(self, event):
        if not self.busy:
            self.openPhotos([Path(url.toLocalFile()) for url in event.mimeData().urls()])

    def closeEvent(self, event):
        self.stop.set()
        QThreadPool.globalInstance().waitForDone()
        self.settings["size"] = [self.width(), self.height()]
        writeSettings(self.settings)


def main():
    app = QApplication(sys.argv)
    app.setStyle("Fusion")
    app.styleHints().setColorScheme(Qt.ColorScheme.Dark)           # dark title bar and dialogs
    palette = QPalette()
    for role, colour in ((QPalette.ColorRole.Window, CANVAS), (QPalette.ColorRole.Base, ELEVATED), (QPalette.ColorRole.Text, TEXT),
                         (QPalette.ColorRole.WindowText, BODY), (QPalette.ColorRole.Button, CARD),
                         (QPalette.ColorRole.ButtonText, TEXT), (QPalette.ColorRole.Highlight, INFO)):
        palette.setColor(role, QColor(colour))
    app.setPalette(palette)
    app.setStyleSheet(STYLE)
    window = MainWindow()
    window.show()
    if len(sys.argv) > 1:                                          # photos dropped on the file itself
        window.openPhotos([Path(name) for name in sys.argv[1:]])
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
