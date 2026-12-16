# -*- coding: utf-8 -*-
"""
CUE Corrector - MusicBrainz DiscID

Fills CUE sheets with MusicBrainz data and cleans them up, automatically or by hand.
  - MusicBrainz DiscID / TOC from the rip log or the audio files
  - tags, disc counter and FILE names; REM COMMENT removed; saved as UTF-8 (BOM)
  - auto mode applies only a single exact DiscID match, the rest waits for review
The original CUE is kept once as <name>.cue.bak.

Needs PySide6 (pip install PySide6). APE/WV/TAK/TTA without a rip log also need ffprobe.
"""

from __future__ import annotations

import base64
import difflib
import hashlib
import http.client
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import threading
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterable, Optional

from PySide6.QtCore import QObject, QSettings, Qt, Signal
from PySide6.QtGui import QColor, QFont, QPalette, QTextCharFormat, QTextCursor
from PySide6.QtWidgets import (
    QAbstractItemView, QApplication, QCheckBox, QDialog, QFileDialog, QGridLayout, QHBoxLayout, QHeaderView,
    QLabel, QLineEdit, QMainWindow, QMenu, QMessageBox, QPlainTextEdit, QProgressBar, QPushButton, QSizePolicy, QSplitter, QTableWidget,
    QTableWidgetItem, QVBoxLayout, QWidget,
)


APP_NAME = "CUE Corrector - MusicBrainz DiscID"
APP_VERSION = "2.3.0"
CUECORRECTOR_EXE = Path(r"C:\My_Soft\music\CueCorrectorNET\CueCorrector.exe")
MB_BASE = "https://musicbrainz.org/ws/2"
MB_USER_AGENT = f"DiscographyCueCorrector/{APP_VERSION} (MusicBrainz desktop metadata client)"
MB_MIN_INTERVAL = 1.10

AUDIO_EXTENSIONS = {
    ".m4a", ".mp4", ".alac", ".flac", ".wav", ".wave", ".aiff", ".aif",
    ".ape", ".wv", ".tak", ".tta", ".mp3", ".ogg", ".opus"
}

FILE_RE = re.compile(r'^\s*FILE\s+(?:"(?P<quoted>[^"]+)"|(?P<bare>.+?))\s+(?P<type>WAVE|BINARY|MOTOROLA|AIFF|MP3)\s*$', re.I)
TRACK_RE = re.compile(r'^\s*TRACK\s+(?P<num>\d{1,3})\s+(?P<mode>\S+)\s*$', re.I)
INDEX_RE = re.compile(r'^\s*INDEX\s+(?P<num>\d{2})\s+(?P<time>\d{1,3}:\d{2}:\d{2})\s*$', re.I)
EAC_TOC_RE = re.compile(
    r'^\s*(?P<track>\d+)\s*\|\s*\d+:\d{2}\.\d{2}\s*\|\s*\d+:\d{2}\.\d{2}\s*\|\s*'
    r'(?P<start>-?\d+)\s*\|\s*(?P<end>-?\d+)\s*$', re.M
)


def natural_key(value: str) -> list[Any]:
    return [int(part) if part.isdigit() else part.casefold() for part in re.split(r"(\d+)", value)]


def cue_frames(value: str) -> int:
    mm, ss, ff = (int(x) for x in value.split(":"))
    return (mm * 60 + ss) * 75 + ff


def safe_text(value: Any) -> str:
    return "" if value is None else str(value).strip()


def cue_quoted(value: str) -> str:
    # CUE has no universally supported escape for a literal quote inside a quoted field.
    # CUE Corrector sanitizes metadata; using apostrophe keeps the generated CUE valid.
    return '"' + safe_text(value).replace('"', "'") + '"'


def detect_text_file(path: Path) -> tuple[str, str, str]:
    raw = path.read_bytes()
    newline = "\r\n" if b"\r\n" in raw else "\n"
    if raw.startswith(b"\xef\xbb\xbf"):
        return raw.decode("utf-8-sig"), "utf-8-sig", newline
    if raw.startswith(b"\xff\xfe"):
        return raw.decode("utf-16-le"), "utf-16-le", newline
    if raw.startswith(b"\xfe\xff"):
        return raw.decode("utf-16-be"), "utf-16-be", newline
    try:
        return raw.decode("utf-8"), "utf-8", newline
    except UnicodeDecodeError:
        # CUE Corrector's auto-detection commonly encounters Windows ANSI/Cyrillic CUEs.
        return raw.decode("cp1251", errors="replace"), "cp1251", newline


def render(lines: list[str]) -> bytes:
    """CUE bytes: UTF-8 with BOM, CRLF."""
    return ("\r\n".join(lines) + "\r\n").encode("utf-8-sig")


def copy_backup_once(path: Path) -> Path:
    backup = path.with_suffix(path.suffix + ".bak")
    if not backup.exists():
        shutil.copy2(path, backup)
        return backup
    # Keep the first backup immutable; this is the original pre-tool version.
    return backup


def artist_credit_text(credit: Any) -> str:
    if not credit:
        return ""
    if isinstance(credit, str):
        return credit
    parts: list[str] = []
    if isinstance(credit, list):
        for item in credit:
            if isinstance(item, str):
                parts.append(item)
                continue
            if not isinstance(item, dict):
                continue
            name = safe_text(item.get("name"))
            if not name:
                name = safe_text((item.get("artist") or {}).get("name"))
            parts.append(name)
            parts.append(safe_text(item.get("joinphrase")))
    return "".join(parts).strip()


def all_label_info(release: dict[str, Any]) -> tuple[str, str]:
    """Return all release labels and catalog numbers, preserving MusicBrainz order."""
    infos = release.get("label-info") or release.get("label-info-list") or []
    labels: list[str] = []
    catnos: list[str] = []
    for info in infos:
        if not isinstance(info, dict):
            continue
        label = safe_text((info.get("label") or {}).get("name"))
        catno = safe_text(info.get("catalog-number"))
        add_unique_name(labels, label)
        add_unique_name(catnos, catno)
    return "; ".join(labels), "; ".join(catnos)


def first_label_info(release: dict[str, Any]) -> tuple[str, str]:
    """Compatibility helper for CUE metadata mapping: CUE Corrector uses the first label-info entry."""
    infos = release.get("label-info") or release.get("label-info-list") or []
    if not infos:
        return "", ""
    info = infos[0] or {}
    return safe_text((info.get("label") or {}).get("name")), safe_text(info.get("catalog-number"))


def add_unique_name(target: list[str], value: str) -> None:
    value = safe_text(value)
    if value and value.casefold() not in {x.casefold() for x in target}:
        target.append(value)


def relation_artist_name(rel: dict[str, Any]) -> str:
    target_credit = safe_text(rel.get("target-credit"))
    if target_credit:
        return target_credit
    artist = rel.get("artist") or {}
    return safe_text(artist.get("name"))


def relation_role(rel: dict[str, Any]) -> str:
    typ = safe_text(rel.get("type"))
    attrs = [safe_text(x) for x in (rel.get("attributes") or []) if safe_text(x)]
    if not attrs:
        return typ
    attr_text = " ".join(attrs)
    # Matches CUE Corrector's GetRelationArtist: vocal/instrument become attributes only;
    # all other relation types are prefixed by their attributes.
    if typ in {"vocal", "instrument"}:
        return attr_text
    return (attr_text + " " + typ).strip()


def composer_songwriter_from_recording(recording: dict[str, Any]) -> tuple[str, str]:
    """Reproduce the role test used by CUE Corrector's MusicBrainz viewer.

    Songwriter: role contains 'lyricist' OR 'writer'.
    Composer:   role contains 'composer' OR 'writer'.
    The original also follows recording -> work -> artist relations.
    """
    songwriter: list[str] = []
    composer: list[str] = []

    def consume_artist_relation(rel: dict[str, Any]) -> None:
        if not rel.get("artist"):
            return
        role = relation_role(rel).casefold()
        artist = relation_artist_name(rel)
        if not artist:
            return
        if "lyricist" in role or "writer" in role:
            add_unique_name(songwriter, artist)
        if "composer" in role or "writer" in role:
            add_unique_name(composer, artist)

    for rel in recording.get("relations") or []:
        if not isinstance(rel, dict):
            continue
        consume_artist_relation(rel)
        work = rel.get("work")
        if isinstance(work, dict):
            for wrel in work.get("relations") or []:
                if isinstance(wrel, dict):
                    consume_artist_relation(wrel)

    return ", ".join(songwriter), ", ".join(composer)


@dataclass
class CueFileEntry:
    line_index: int
    name: str
    file_type: str


@dataclass
class CueTrack:
    number: int
    mode: str
    track_line: int
    file_name: str = ""
    index01: Optional[int] = None
    index01_line: int = -1


class CueDocument:
    def __init__(self, path: Path):
        self.path = path
        text = detect_text_file(path)[0]
        self.lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        while self.lines and self.lines[-1] == "":
            self.lines.pop()
        self.file_entries: list[CueFileEntry] = []
        self.tracks: list[CueTrack] = []
        self._parse_structure()

    def _parse_structure(self) -> None:
        self.file_entries = []
        self.tracks = []
        current_file = ""
        current_track: Optional[CueTrack] = None
        for i, line in enumerate(self.lines):
            fm = FILE_RE.match(line)
            if fm:
                current_file = safe_text(fm.group("quoted") or fm.group("bare"))
                self.file_entries.append(CueFileEntry(i, current_file, fm.group("type")))
                continue
            tm = TRACK_RE.match(line)
            if tm:
                current_track = CueTrack(int(tm.group("num")), tm.group("mode"), i, current_file, None, -1)
                self.tracks.append(current_track)
                continue
            im = INDEX_RE.match(line)
            if im and current_track is not None and im.group("num") == "01":
                # FILE may legally change between TRACK and INDEX 01 (for example,
                # a separate HTOA/pregap file). INDEX 01 belongs to the FILE that
                # is active on the INDEX line, not necessarily the FILE active on
                # the TRACK line.
                current_track.file_name = current_file
                current_track.index01 = cue_frames(im.group("time"))
                current_track.index01_line = i

    @property
    def audio_tracks(self) -> list[CueTrack]:
        return [t for t in self.tracks if t.mode.upper() == "AUDIO"]

    def _key_regex(self, key: str) -> re.Pattern[str]:
        bits = [re.escape(x) for x in key.split()]
        return re.compile(r"^\s*" + r"\s+".join(bits) + r"(?:\s+|$)", re.I)

    def _album_end(self) -> int:
        for i, line in enumerate(self.lines):
            if TRACK_RE.match(line):
                return i
        return len(self.lines)

    def _album_insert_index(self) -> int:
        for i, line in enumerate(self.lines[:self._album_end()]):
            if FILE_RE.match(line) or TRACK_RE.match(line):
                return i
        return self._album_end()

    def set_album_tag(self, key: str, value: str, quoted: bool = False) -> None:
        rx = self._key_regex(key)
        end = self._album_end()
        matches = [i for i in range(end) if rx.match(self.lines[i])]
        if not value:
            for i in reversed(matches):
                del self.lines[i]
            self._parse_structure()
            return
        rendered = f"{key} {cue_quoted(value) if quoted else value}"
        if matches:
            first = matches[0]
            indent = re.match(r"^\s*", self.lines[first]).group(0)
            self.lines[first] = indent + rendered
            for i in reversed(matches[1:]):
                del self.lines[i]
        else:
            self.lines.insert(self._album_insert_index(), rendered)
        self._parse_structure()

    def _track_span(self, track_number: int) -> tuple[int, int]:
        self._parse_structure()
        selected = next((t for t in self.tracks if t.number == track_number), None)
        if selected is None:
            raise ValueError(f"Track {track_number:02d} is not present in {self.path.name}")
        start = selected.track_line
        end = len(self.lines)
        for i in range(start + 1, len(self.lines)):
            if FILE_RE.match(self.lines[i]) or TRACK_RE.match(self.lines[i]):
                end = i
                break
        return start, end

    def set_track_tag(self, track_number: int, key: str, value: str, quoted: bool = True) -> None:
        start, end = self._track_span(track_number)
        rx = self._key_regex(key)
        matches = [i for i in range(start + 1, end) if rx.match(self.lines[i])]
        if not value:
            for i in reversed(matches):
                del self.lines[i]
            self._parse_structure()
            return
        rendered_value = cue_quoted(value) if quoted else value
        rendered = f"    {key} {rendered_value}"
        if matches:
            first = matches[0]
            indent = re.match(r"^\s*", self.lines[first]).group(0) or "    "
            self.lines[first] = indent + f"{key} {rendered_value}"
            for i in reversed(matches[1:]):
                del self.lines[i]
        else:
            # Place metadata before timing/flags information.
            insert_at = end
            timing_rx = re.compile(r"^\s*(INDEX|PREGAP|POSTGAP|FLAGS|ISRC|REM\s+ISRC)\b", re.I)
            for i in range(start + 1, end):
                if timing_rx.match(self.lines[i]):
                    insert_at = i
                    break
            self.lines.insert(insert_at, rendered)
        self._parse_structure()

    def correct_file_names(self) -> tuple[int, list[str]]:
        """Match CUE FILE entries to real audio files without renaming audio.

        Exact existing names are preserved. Remaining entries are matched first by normalized
        basename, then by leading track number, and finally by natural order when counts agree.
        If mapping is ambiguous, the CUE is left unchanged for those entries and a warning is returned.
        """
        self._parse_structure()
        folder = self.path.parent
        audio_files = sorted(
            [p for p in folder.iterdir() if p.is_file() and p.suffix.casefold() in AUDIO_EXTENSIONS],
            key=lambda p: natural_key(p.name)
        )
        if not self.file_entries or not audio_files:
            return 0, []

        def norm_stem(name: str) -> str:
            stem = Path(name).stem.casefold()
            stem = re.sub(r"^\s*\d{1,3}[\s._-]+", "", stem)
            return re.sub(r"[^\w]+", "", stem, flags=re.UNICODE)

        def lead_num(name: str) -> Optional[int]:
            m = re.match(r"^\s*(\d{1,3})(?:\D|$)", Path(name).stem)
            return int(m.group(1)) if m else None

        actual_by_lower = {p.name.casefold(): p for p in audio_files}
        unused = set(audio_files)
        mapping: dict[int, Path] = {}
        unresolved: list[CueFileEntry] = []

        # 1. Exact names.
        for entry in self.file_entries:
            p = actual_by_lower.get(entry.name.casefold())
            if p is not None:
                mapping[entry.line_index] = p
                unused.discard(p)
            else:
                unresolved.append(entry)

        # 2. Unique normalized-stem match.
        still: list[CueFileEntry] = []
        for entry in unresolved:
            key = norm_stem(entry.name)
            cand = [p for p in unused if norm_stem(p.name) == key and key]
            if len(cand) == 1:
                mapping[entry.line_index] = cand[0]
                unused.discard(cand[0])
            else:
                still.append(entry)
        unresolved = still

        # 3. Unique track-number match.
        still = []
        for entry in unresolved:
            n = lead_num(entry.name)
            cand = [p for p in unused if n is not None and lead_num(p.name) == n]
            if len(cand) == 1:
                mapping[entry.line_index] = cand[0]
                unused.discard(cand[0])
            else:
                still.append(entry)
        unresolved = still

        # 4. Natural-order fallback, only when the remaining counts are identical.
        if unresolved and len(unresolved) == len(unused):
            for entry, p in zip(unresolved, sorted(unused, key=lambda x: natural_key(x.name))):
                mapping[entry.line_index] = p
            unresolved = []

        warnings: list[str] = []
        if unresolved:
            warnings.append(
                "Could not safely map FILE entries: " + ", ".join(e.name for e in unresolved)
            )

        changed = 0
        for entry in self.file_entries:
            p = mapping.get(entry.line_index)
            if p is None or p.name == entry.name:
                continue
            old = self.lines[entry.line_index]
            indent = re.match(r"^\s*", old).group(0)
            self.lines[entry.line_index] = f'{indent}FILE "{p.name}" {entry.file_type.upper()}'
            changed += 1
        self._parse_structure()
        return changed, warnings

    def clean(self) -> None:
        """Remove REM COMMENT lines (ripper signatures and the like) and empty tags."""
        rx = self._key_regex("REM COMMENT")
        self.lines = [line for line in self.lines if not rx.match(line) and not line.rstrip().endswith(' ""')]
        self._parse_structure()

    def order_header(self) -> None:
        """Put the album lines in CUE Corrector's order, unknown lines first."""
        order = ["REM GENRE", "REM DATE", "REM DISCID", "CATALOG", "REM LABEL", "REM LABELNUMBER",
                 "REM DISCNUMBER", "REM TOTALDISCS", "PERFORMER", "TITLE"]
        end = self._album_insert_index()

        def rank(line: str) -> int:
            return next((n for n, key in enumerate(order) if self._key_regex(key).match(line)), -1)

        self.lines[:end] = sorted(self.lines[:end], key=rank)
        self._parse_structure()

    def save(self) -> bool:
        """Write only when the bytes change. Returns True when written."""
        data = render(self.lines)
        if data == self.path.read_bytes():
            return False
        copy_backup_once(self.path)
        self.path.write_bytes(data)
        return True


# ---------------------------- audio duration / TOC ----------------------------


def read_uint32be(data: bytes, pos: int) -> int:
    return struct.unpack_from(">I", data, pos)[0]


def mp4_atom_iter(data: bytes, start: int, end: int) -> Iterable[tuple[str, int, int, int]]:
    pos = start
    while pos + 8 <= end:
        size = read_uint32be(data, pos)
        typ = data[pos + 4:pos + 8].decode("latin1", errors="replace")
        header = 8
        if size == 1:
            if pos + 16 > end:
                break
            size = struct.unpack_from(">Q", data, pos + 8)[0]
            header = 16
        elif size == 0:
            size = end - pos
        if size < header or pos + size > end:
            break
        yield typ, pos, pos + size, header
        pos += size


def mp4_media_duration(path: Path) -> tuple[int, int]:
    """Return (duration units, timescale) for the first audio track in MP4/M4A."""
    data = path.read_bytes()
    moov = next((x for x in mp4_atom_iter(data, 0, len(data)) if x[0] == "moov"), None)
    if not moov:
        raise ValueError("MP4/M4A 'moov' atom not found")
    _, ms, me, mh = moov
    for typ, ts, te, th in mp4_atom_iter(data, ms + mh, me):
        if typ != "trak":
            continue
        mdia = next((x for x in mp4_atom_iter(data, ts + th, te) if x[0] == "mdia"), None)
        if not mdia:
            continue
        _, ds, de, dh = mdia
        handler = None
        mdhd = None
        for at, aps, ape, ah in mp4_atom_iter(data, ds + dh, de):
            if at == "hdlr":
                payload = aps + ah
                if payload + 12 <= ape:
                    handler = data[payload + 8:payload + 12]
            elif at == "mdhd":
                mdhd = (aps, ape, ah)
        if handler != b"soun" or not mdhd:
            continue
        aps, ape, ah = mdhd
        p = aps + ah
        if p + 4 > ape:
            continue
        version = data[p]
        if version == 1:
            if p + 32 > ape:
                continue
            timescale = read_uint32be(data, p + 20)
            duration = struct.unpack_from(">Q", data, p + 24)[0]
        else:
            if p + 20 > ape:
                continue
            timescale = read_uint32be(data, p + 12)
            duration = read_uint32be(data, p + 16)
        if timescale > 0 and duration > 0:
            return int(duration), int(timescale)
    raise ValueError("Audio mdhd duration not found")


def flac_media_duration(path: Path) -> tuple[int, int]:
    with path.open("rb") as f:
        if f.read(4) != b"fLaC":
            raise ValueError("Not FLAC")
        header = f.read(4)
        if len(header) != 4:
            raise ValueError("Invalid FLAC metadata")
        block_type = header[0] & 0x7F
        length = int.from_bytes(header[1:4], "big")
        if block_type != 0 or length < 18:
            raise ValueError("FLAC STREAMINFO not first metadata block")
        streaminfo = f.read(length)
    packed = int.from_bytes(streaminfo[10:18], "big")
    sample_rate = packed >> 44
    total_samples = packed & ((1 << 36) - 1)
    if sample_rate <= 0 or total_samples <= 0:
        raise ValueError("Invalid FLAC STREAMINFO")
    return total_samples, sample_rate


def wav_media_duration(path: Path) -> tuple[int, int]:
    with path.open("rb") as f:
        head = f.read(12)
        if len(head) != 12 or head[:4] not in (b"RIFF", b"RF64") or head[8:12] != b"WAVE":
            raise ValueError("Not WAV")
        sample_rate = block_align = data_size = None
        while True:
            chunk = f.read(8)
            if len(chunk) < 8:
                break
            cid, size = chunk[:4], struct.unpack("<I", chunk[4:])[0]
            payload_pos = f.tell()
            if cid == b"fmt ":
                fmt = f.read(min(size, 40))
                if len(fmt) >= 16:
                    sample_rate = struct.unpack_from("<I", fmt, 4)[0]
                    block_align = struct.unpack_from("<H", fmt, 12)[0]
            elif cid == b"data":
                data_size = size
            f.seek(payload_pos + size + (size & 1))
            if sample_rate and block_align and data_size is not None:
                break
    if not sample_rate or not block_align or data_size is None:
        raise ValueError("WAV duration data not found")
    samples = data_size // block_align
    return samples, sample_rate


def ffprobe_media_duration(path: Path) -> tuple[int, int]:
    exe = shutil.which("ffprobe")
    if not exe:
        raise ValueError("Unsupported audio format and ffprobe is not installed")
    proc = subprocess.run(
        [exe, "-v", "error", "-show_entries", "format=duration", "-of", "default=nw=1:nk=1", str(path)],
        capture_output=True, text=True, timeout=30, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)
    )
    if proc.returncode != 0:
        raise ValueError(proc.stderr.strip() or "ffprobe failed")
    seconds = float(proc.stdout.strip())
    # Millisecond timescale is enough because the final result is rounded to 1/75 second.
    return int(round(seconds * 1000)), 1000


def audio_sectors(path: Path) -> int:
    ext = path.suffix.casefold()
    if ext in {".m4a", ".mp4", ".alac"}:
        duration, scale = mp4_media_duration(path)
    elif ext == ".flac":
        duration, scale = flac_media_duration(path)
    elif ext in {".wav", ".wave"}:
        duration, scale = wav_media_duration(path)
    else:
        duration, scale = ffprobe_media_duration(path)
    return int(round(duration * 75.0 / scale))


@dataclass
class TocInfo:
    starts: list[int]
    leadout: int
    source: str

    @property
    def track_count(self) -> int:
        return len(self.starts)

    @property
    def toc_string(self) -> str:
        # CUE Corrector's MusicBrainzTOC: first track=1, last audio=N,
        # leadout and offsets include the standard +150 frame lead-in.
        return " ".join(["1", str(self.track_count), str(self.leadout + 150)] + [str(x + 150) for x in self.starts])

    @property
    def disc_id(self) -> str:
        if not (1 <= self.track_count <= 99):
            raise ValueError("MusicBrainz Disc ID requires 1-99 audio tracks")
        payload = f"{1:02X}{self.track_count:02X}{self.leadout + 150:08X}"
        payload += "".join(f"{x + 150:08X}" for x in self.starts)
        payload += "0" * ((99 - self.track_count) * 8)
        digest = hashlib.sha1(payload.encode("ascii")).digest()
        return base64.b64encode(digest).decode("ascii").replace("+", ".").replace("/", "_").replace("=", "-")


def toc_from_rip_log(folder: Path, expected_tracks: int) -> Optional[TocInfo]:
    logs = sorted(folder.glob("*.log"), key=lambda p: natural_key(p.name))
    # AudioChecker is a verification log, not a rip TOC source.
    logs = [p for p in logs if p.name.casefold() != "audiochecker.log"]
    for log in logs:
        try:
            text, _, _ = detect_text_file(log)
        except Exception:
            continue
        rows = [(int(m.group("track")), int(m.group("start")), int(m.group("end"))) for m in EAC_TOC_RE.finditer(text)]
        if not rows:
            continue
        # Use a contiguous leading audio TOC; this matches EAC/CUE Corrector sector semantics.
        rows.sort(key=lambda x: x[0])
        if expected_tracks and len(rows) < expected_tracks:
            continue
        rows = rows[:expected_tracks] if expected_tracks else rows
        if [r[0] for r in rows] != list(range(1, len(rows) + 1)):
            continue
        starts = [r[1] for r in rows]
        leadout = rows[-1][2] + 1
        if starts and starts[0] == 0 and leadout > starts[-1]:
            return TocInfo(starts, leadout, f"LOG: {log.name}")
    return None


def toc_from_cue_audio(cue: CueDocument) -> TocInfo:
    tracks = cue.audio_tracks
    if not tracks:
        raise ValueError("No AUDIO tracks in CUE")
    folder = cue.path.parent

    missing_index = [t.number for t in tracks if t.index01 is None or t.index01_line < 0]
    if missing_index:
        nums = ", ".join(f"{n:02d}" for n in missing_index)
        raise ValueError(f"AUDIO track(s) without INDEX 01: {nums}")

    # Build the physical audio-file timeline from FILE entries, not merely from the
    # FILE attached to each TRACK. This matters for CUEs where a separate pregap/
    # HTOA FILE appears before TRACK 01 INDEX 01. Only FILE entries up to the last
    # AUDIO INDEX 01 can contribute to the audio-disc TOC.
    last_audio_line = max(t.index01_line for t in tracks)
    file_names: list[str] = []
    seen: set[str] = set()
    for entry in cue.file_entries:
        if entry.line_index > last_audio_line:
            break
        if entry.file_type.upper() == "BINARY":
            continue
        key = Path(entry.name).name.casefold()
        if key and key not in seen:
            seen.add(key)
            file_names.append(entry.name)
    if not file_names:
        raise ValueError("CUE has no usable audio FILE entries")

    actual = {p.name.casefold(): p for p in folder.iterdir() if p.is_file() and p.suffix.casefold() in AUDIO_EXTENSIONS}
    measured: dict[str, int] = {}
    canonical_key: dict[str, str] = {}
    for name in file_names:
        key = Path(name).name.casefold()
        p = actual.get(key)
        if p is None:
            raise ValueError(f"Audio file referenced by CUE not found after filename reconciliation: {name}")
        measured[key] = audio_sectors(p)
        canonical_key[name] = key

    base: dict[str, int] = {}
    cursor = 0
    for name in file_names:
        key = canonical_key[name]
        base[key] = cursor
        cursor += measured[key]

    starts: list[int] = []
    for t in tracks:
        if not t.file_name:
            raise ValueError(f"Track {t.number:02d} has no FILE active at INDEX 01")
        key = Path(t.file_name).name.casefold()
        if key not in base:
            raise ValueError(f"Track {t.number:02d} FILE is outside the usable audio timeline: {t.file_name}")
        starts.append(base[key] + int(t.index01))

    # Track 1 is *usually* logical sector 0 (MusicBrainz offset 150), but it can
    # legitimately be later when a disc has a longer pregap/HTOA. MusicBrainz's
    # TOC format accepts the actual track-1 offset, so do not force it to zero.
    if any(b <= a for a, b in zip(starts, starts[1:])):
        details = ", ".join(f"{t.number:02d}={off}" for t, off in zip(tracks, starts))
        raise ValueError(f"Derived track offsets are not strictly increasing ({details})")
    if cursor <= starts[-1]:
        raise ValueError(f"Derived leadout {cursor} is not after final track offset {starts[-1]}")
    return TocInfo(starts, cursor, "CUE + audio durations")


def calculate_toc(cue: CueDocument) -> TocInfo:
    info = toc_from_rip_log(cue.path.parent, len(cue.audio_tracks))
    if info:
        return info
    return toc_from_cue_audio(cue)


# ---------------------------- MusicBrainz client ----------------------------


class Stopped(Exception):
    pass


class MusicBrainzClient:
    def __init__(self):
        self._lock = threading.Lock()
        self._last = 0.0
        self.stop = threading.Event()

    def _get_json(self, url: str) -> dict[str, Any]:
        """One request per second. No answer (network, timeout, 429, 5xx) is retried until it comes or Stop."""
        wait = MB_MIN_INTERVAL
        while True:
            with self._lock:
                if self.stop.wait(max(0.0, wait - (time.monotonic() - self._last))):
                    raise Stopped()
                req = urllib.request.Request(url, headers={"User-Agent": MB_USER_AGENT, "Accept": "application/json"})
                try:
                    with urllib.request.urlopen(req, timeout=30) as resp:
                        return json.loads(resp.read().decode("utf-8"))
                except urllib.error.HTTPError as e:
                    if e.code == 404:
                        return {}
                    if e.code != 429 and e.code < 500:
                        raise RuntimeError(f"MusicBrainz HTTP {e.code}: {e.reason}") from e
                except (OSError, http.client.HTTPException, ValueError):
                    pass
                finally:
                    self._last = time.monotonic()
            wait = 1.0

    @staticmethod
    def _url(path: str, **params: str) -> str:
        return f"{MB_BASE}/{path}?{urllib.parse.urlencode(dict(params, fmt='json'))}"

    def discid_lookup(self, disc_id: str, toc: str) -> dict[str, Any]:
        path = f"discid/{urllib.parse.quote(disc_id)}"
        return self._get_json(self._url(path, inc="artist-credits labels release-groups", toc=toc, cdstubs="no"))

    def release_review_lookup(self, release_id: str) -> dict[str, Any]:
        return self._get_json(self._url(f"release/{release_id}", inc="artist-credits labels release-groups media discids"))

    def release_lookup(self, release_id: str) -> dict[str, Any]:
        return self._get_json(self._url(f"release/{release_id}", inc=(
            "artist-credits labels recordings release-groups media discids genres "
            "recording-level-rels work-rels work-level-rels artist-rels")))

    def search(self, artist: str, title: str, tracks: int) -> list[str]:
        """Release ids by artist and/or title that have a disc with this many tracks."""
        esc = lambda v: v.replace("\\", "\\\\").replace('"', '\\"')
        terms = [f'{key}:"{esc(value)}"' for key, value in (("artist", artist), ("release", title)) if value]
        if not terms:
            return []
        query = " AND ".join(terms + [f"tracksmedium:{tracks}"])
        data = self._get_json(self._url("release", query=query, limit="25"))
        return [r["id"] for r in data.get("releases") or [] if r.get("id")]


@dataclass
class Candidate:
    release_id: str
    release_title: str
    release_artist: str
    date: str
    country: str
    barcode: str
    label: str
    catalog_number: str
    status: str
    disambiguation: str
    packaging: str
    release_group_id: str
    medium_position: int
    medium_title: str
    medium_format: str
    track_count: int
    exact_disc: bool = False

    @property
    def display_title(self) -> str:
        edition = f" ({self.disambiguation})" if self.disambiguation else ""
        return f"{self.release_artist} - {self.release_title}{edition}"


def candidates_from_lookup(data: dict[str, Any], disc_id: str, expected_tracks: int) -> list[Candidate]:
    out: list[Candidate] = []
    for release in data.get("releases") or []:
        if not isinstance(release, dict):
            continue
        label, catno = all_label_info(release)
        media = release.get("media") or []
        selected_media: list[tuple[dict[str, Any], bool]] = []
        for medium in media:
            if not isinstance(medium, dict):
                continue
            exact = any(safe_text(d.get("id")) == disc_id for d in (medium.get("discs") or []) if isinstance(d, dict))
            count = int(medium.get("track-count") or len(medium.get("tracks") or []))
            if exact:
                selected_media.append((medium, True))
            elif count == expected_tracks:
                selected_media.append((medium, False))
        # Prefer exact DiscID media within a release. If no exact medium exists, keep
        # track-count matches returned by the fuzzy TOC lookup.
        if any(exact for _, exact in selected_media):
            selected_media = [(m, e) for m, e in selected_media if e]
        for medium, exact in selected_media:
            out.append(Candidate(
                release_id=safe_text(release.get("id")),
                release_title=safe_text(release.get("title")),
                release_artist=artist_credit_text(release.get("artist-credit")),
                date=safe_text(release.get("date")),
                country=safe_text(release.get("country")),
                barcode=safe_text(release.get("barcode")),
                label=label,
                catalog_number=catno,
                status=safe_text(release.get("status")),
                disambiguation=safe_text(release.get("disambiguation")),
                packaging=safe_text(release.get("packaging")),
                release_group_id=safe_text((release.get("release-group") or {}).get("id")),
                medium_position=int(medium.get("position") or 1),
                medium_title=safe_text(medium.get("title")),
                medium_format=safe_text(medium.get("format")),
                track_count=int(medium.get("track-count") or len(medium.get("tracks") or [])),
                exact_disc=exact,
            ))
    # Exact DiscID first; then date/artist/title to keep the dialog deterministic.
    out.sort(key=lambda c: (not c.exact_disc, natural_key(c.date), c.release_artist.casefold(), c.release_title.casefold(), c.medium_position))
    return out


def release_ids_from_discid_lookup(data: dict[str, Any]) -> list[str]:
    ids: list[str] = []
    seen: set[str] = set()
    for release in data.get("releases") or []:
        if not isinstance(release, dict):
            continue
        rid = safe_text(release.get("id"))
        if rid and rid not in seen:
            seen.add(rid)
            ids.append(rid)
    return ids


def lookup_candidates_with_hydration(
    mb: "MusicBrainzClient", data: dict[str, Any], disc_id: str, expected_tracks: int
) -> list[Candidate]:
    # Most DiscID replies already include the matching medium, even with a minimal
    # `inc`. Use that fast path first. If the current server returns only release
    # stubs, hydrate each release through the normal release endpoint and retry.
    candidates = candidates_from_lookup(data, disc_id, expected_tracks)
    if candidates:
        return candidates

    release_ids = release_ids_from_discid_lookup(data)
    if not release_ids:
        return []

    hydrated: list[dict[str, Any]] = []
    for rid in release_ids:
        release = mb.release_review_lookup(rid)
        if release:
            hydrated.append(release)
    return candidates_from_lookup({"releases": hydrated}, disc_id, expected_tracks)


def choose_medium(release: dict[str, Any], candidate: Candidate, disc_id: str) -> dict[str, Any]:
    media = release.get("media") or []
    # Prefer the medium carrying this exact DiscID.
    for medium in media:
        if any(safe_text(d.get("id")) == disc_id for d in (medium.get("discs") or []) if isinstance(d, dict)):
            if int(medium.get("position") or 1) == candidate.medium_position:
                return medium
    for medium in media:
        if int(medium.get("position") or 1) == candidate.medium_position:
            return medium
    raise ValueError(f"Medium {candidate.medium_position} is not present in MusicBrainz release")


def genre_name(release: dict[str, Any]) -> str:
    """Most voted MusicBrainz genre: release, then release group, then artist."""
    credits = release.get("artist-credit") or []
    artist = (credits[0].get("artist") or {}) if credits and isinstance(credits[0], dict) else {}
    for entity in (release, release.get("release-group") or {}, artist):
        genres = entity.get("genres") or []
        if genres:
            best = max(genres, key=lambda g: (g.get("count") or 0, g.get("name") or ""))
            return safe_text(best.get("name")).title()
    return ""


def apply_musicbrainz_to_cue(cue: CueDocument, release: dict[str, Any], candidate: Candidate, disc_id: str) -> tuple[int, list[str]]:
    medium = choose_medium(release, candidate, disc_id)
    mb_tracks = medium.get("tracks") or []
    cue_tracks = cue.audio_tracks
    if len(mb_tracks) != len(cue_tracks):
        raise ValueError(f"Track-count mismatch: CUE has {len(cue_tracks)}, MusicBrainz medium has {len(mb_tracks)}")

    album_artist = artist_credit_text(release.get("artist-credit"))
    album_title = safe_text(release.get("title"))
    label, catno = first_label_info(release)

    # Exact mapping observed in CUE Corrector's SearchMusicBrainz -> CreateCuesheet path
    # with the supplied config (UsePublisher=false, UseCatalogNumber=false).
    group = release.get("release-group") or {}
    barcode = safe_text(release.get("barcode"))
    cue.clean()
    genre = genre_name(release)
    cue.set_album_tag("REM GENRE", genre, quoted=" " in genre)
    cue.set_album_tag("REM DATE", (safe_text(release.get("date")) or safe_text(group.get("first-release-date")))[:4])
    # CATALOG is exactly 13 digits; a 12-digit UPC gets a leading zero.
    cue.set_album_tag("CATALOG", barcode.zfill(13) if barcode.isdigit() and len(barcode) in (12, 13) else "")
    cue.set_album_tag("REM LABEL", label, quoted=True)
    cue.set_album_tag("REM LABELNUMBER", catno, quoted=True)
    cue.set_album_tag("REM DISCNUMBER", str(medium.get("position") or 1))
    cue.set_album_tag("REM TOTALDISCS", str(len(release.get("media") or [medium])))
    cue.set_album_tag("PERFORMER", album_artist, quoted=True)
    cue.set_album_tag("TITLE", album_title, quoted=True)

    for cue_track, mb_track in zip(cue_tracks, mb_tracks):
        recording = mb_track.get("recording") or {}
        title = safe_text(mb_track.get("title")) or safe_text(recording.get("title"))
        credit = mb_track.get("artist-credit") or recording.get("artist-credit") or []
        performer = artist_credit_text(credit) or album_artist
        songwriter, composer = composer_songwriter_from_recording(recording)
        cue.set_track_tag(cue_track.number, "TITLE", title, quoted=True)
        cue.set_track_tag(cue_track.number, "PERFORMER", performer, quoted=True)
        cue.set_track_tag(cue_track.number, "SONGWRITER", songwriter, quoted=True)
        cue.set_track_tag(cue_track.number, "REM COMPOSER", composer, quoted=True)

    cue.order_header()
    changed_files, warnings = cue.correct_file_names()
    return changed_files, warnings


def album_value(cue: CueDocument, key: str) -> str:
    rx = cue._key_regex(key)
    for line in cue.lines[:cue._album_end()]:
        if rx.match(line):
            return rx.sub("", line, count=1).strip().strip('"').strip()
    return ""


# label, CUE key, quoted (None: only when it has a space), grid row, column, column span (of 12)
ALBUM_FIELDS = [
    ("Album artist", "PERFORMER", True, 0, 0, 4), ("Title", "TITLE", True, 0, 4, 8),
    ("Date", "REM DATE", False, 1, 0, 2), ("Genre", "REM GENRE", None, 1, 2, 6),
    ("Disc", "REM DISCNUMBER", False, 1, 8, 2), ("Discs", "REM TOTALDISCS", False, 1, 10, 2),
    ("Label", "REM LABEL", True, 2, 0, 4), ("Catalog #", "REM LABELNUMBER", True, 2, 4, 4),
    ("Barcode", "CATALOG", False, 2, 8, 4),
]
TRACK_KEYS = ("PERFORMER", "TITLE", "SONGWRITER", "REM COMPOSER")


def track_rows(cue: CueDocument) -> list[tuple[str, ...]]:
    rows = []
    for track in cue.audio_tracks:
        start, end = cue._track_span(track.number)
        values = []
        for key in TRACK_KEYS:
            rx = cue._key_regex(key)
            line = next((x for x in cue.lines[start + 1:end] if rx.match(x)), "")
            values.append(rx.sub("", line, count=1).strip().strip('"'))
        rows.append((f"{track.number:02d}", *values))
    return rows


def find_by_name(mb: MusicBrainzClient, artist: str, title: str, disc_id: str, tracks: int,
                 known: set[str] = frozenset()) -> list[Candidate]:
    releases = [mb.release_review_lookup(r) for r in mb.search(artist, title, tracks) if r not in known]
    return candidates_from_lookup({"releases": releases}, disc_id, tracks)


def split_noise(old: list[str], new: list[str]) -> tuple[list[str], list[str]]:
    """Fold repetitive cleanup (file names, empty and comment tags) into summary lines."""
    kept = set(new)
    noise = [x for x in old if x not in kept and (x.lstrip().upper().startswith("REM COMMENT") or x.rstrip().endswith(' ""'))]
    out = [x for x in old if x not in noise]
    olds = [i for i, x in enumerate(out) if FILE_RE.match(x)]
    news = [x for x in new if FILE_RE.match(x)]
    renamed, types = 0, set()
    if len(olds) == len(news):
        for i, line in zip(olds, news):
            if out[i] != line:
                renamed += 1
                m = FILE_RE.match(line)
                types.add(Path(m.group("quoted") or m.group("bare")).suffix.lower())
                out[i] = line
    notes = []
    if renamed:
        notes.append(f"{renamed} file name{'s' if renamed > 1 else ''} fixed ({', '.join(sorted(types))})")
    if noise:
        notes.append(f"{len(noise)} empty or comment tag{'s' if len(noise) > 1 else ''} removed")
    return out, notes


def auto_choice(candidates: list[Candidate]) -> Optional[Candidate]:
    """Auto mode only takes a lone exact DiscID match."""
    exact = [c for c in candidates if c.exact_disc]
    return exact[0] if len(exact) == 1 else None


# ---------------------------- GUI ----------------------------


@dataclass(eq=False)
class CueJob:
    path: Path
    name: str = ""
    cue: Optional[CueDocument] = None
    toc: Optional[TocInfo] = None
    disc_id: str = ""
    candidates: list[Candidate] = field(default_factory=list)
    looked_up: bool = False
    chosen: Optional[Candidate] = None
    status: str = ""
    error: str = ""
    draft: Optional[CueDocument] = None  # unsaved edits


def button(text: str, slot, tip: str = "") -> QPushButton:
    b = QPushButton(text)
    b.setAutoDefault(False)
    b.setToolTip(tip)
    b.setCursor(Qt.PointingHandCursor)
    b.clicked.connect(lambda _=False: slot())
    return b


def make_table(headers: list[str], widths: list[int]) -> QTableWidget:
    t = QTableWidget(0, len(headers))
    t.setHorizontalHeaderLabels(headers)
    t.setEditTriggers(QAbstractItemView.NoEditTriggers)
    t.setSelectionBehavior(QAbstractItemView.SelectRows)
    t.setSelectionMode(QAbstractItemView.SingleSelection)
    t.setAlternatingRowColors(True)
    t.setShowGrid(False)
    t.setWordWrap(False)
    t.verticalHeader().hide()
    t.horizontalHeader().setDefaultAlignment(Qt.AlignLeft | Qt.AlignVCenter)
    t.horizontalHeader().setStretchLastSection(True)
    for i, width in enumerate(widths):
        t.setColumnWidth(i, width)
    return t


def cell(text: Any) -> QTableWidgetItem:
    item = QTableWidgetItem(str(text))
    item.setToolTip(str(text))
    return item


def release_id_from(text: str) -> str:
    m = re.search(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", text.lower())
    return m.group(0) if m else ""


class Bridge(QObject):
    call = Signal(object)


class CandidateDialog(QDialog):
    LINK = 2

    def __init__(self, parent: "App", job: CueJob):
        super().__init__(parent)
        self.job = job
        self.mb = parent.mb
        self.candidates = list(job.candidates)
        self.result_candidate: Optional[Candidate] = None
        self.searching = False
        self.bridge = Bridge(self)
        self.bridge.call.connect(lambda fn: fn())
        self.setWindowTitle(f"Releases - {job.name}")
        self.resize(1300, 520)
        box = QVBoxLayout(self)

        find = QHBoxLayout()
        self.artist = QLineEdit(album_value(job.draft or job.cue, "PERFORMER"))
        self.artist.setPlaceholderText("Artist")
        self.title_edit = QLineEdit(album_value(job.draft or job.cue, "TITLE"))
        self.title_edit.setPlaceholderText("Release title (empty = any)")
        for edit in (self.artist, self.title_edit):
            edit.returnPressed.connect(self.search)
        find.addWidget(self.artist, 1)
        find.addWidget(self.title_edit, 2)
        find.addWidget(button("Search", self.search, "Search MusicBrainz for releases with this track count"))
        self.note = QLabel()
        self.note.setMinimumWidth(150)
        find.addWidget(self.note)
        box.addLayout(find)

        heads = ["Match", "Artist", "Release", "Date", "Country", "Label", "Catalog #", "Barcode",
                 "Disc", "Format", "Tracks", "Packaging", "Status", "MBID"]
        self.table = make_table(heads, [60, 140, 240, 85, 60, 170, 130, 115, 45, 75, 50, 90, 75, 260])
        self.table.cellDoubleClicked.connect(lambda *_: self.open_release())
        box.addWidget(self.table)

        row = QHBoxLayout()
        self.url = QLineEdit()
        self.url.setPlaceholderText("Or paste a MusicBrainz release link")
        self.url.returnPressed.connect(self.use_url)
        row.addWidget(self.url, 1)
        link_btn = button("Use link", self.use_url)
        link_btn.hide()
        self.url.textChanged.connect(lambda t: link_btn.setVisible(bool(release_id_from(t))))
        row.addWidget(link_btn)
        if job.disc_id:
            row.addWidget(button("DiscID", lambda: webbrowser.open(f"https://musicbrainz.org/cdtoc/{job.disc_id}"),
                                 "Open the DiscID page"))
        self.open_btn = button("Open", self.open_release, "Open the release page")
        self.use_btn = button("Use", self.use, "Fill the fields with this release")
        row.addWidget(self.open_btn)
        row.addWidget(self.use_btn)
        row.addWidget(button("Skip", self.reject))
        box.addLayout(row)
        self.fill()

    def fill(self) -> None:
        self.table.setRowCount(0)
        for c in self.candidates:
            row = self.table.rowCount()
            self.table.insertRow(row)
            release = c.release_title + (f" ({c.disambiguation})" if c.disambiguation else "")
            for col, value in enumerate(["DiscID" if c.exact_disc else "Name", c.release_artist, release,
                                         c.date, c.country, c.label, c.catalog_number, c.barcode,
                                         c.medium_position, c.medium_format, c.track_count, c.packaging,
                                         c.status, c.release_id]):
                self.table.setItem(row, col, cell(value))
        self.table.selectRow(0)
        self.open_btn.setVisible(bool(self.candidates))
        self.use_btn.setVisible(bool(self.candidates))
        tracks = len(self.job.cue.audio_tracks)
        self.note.setText(f"{len(self.candidates)} found" if self.candidates
                          else f"Nothing with {tracks} tracks")

    def search(self) -> None:
        if self.searching:
            return
        self.searching = True
        self.note.setText("Searching...")
        self.mb.stop.clear()
        artist, title = self.artist.text().strip(), self.title_edit.text().strip()

        def worker():
            try:
                found = find_by_name(self.mb, artist, title, self.job.disc_id, len(self.job.cue.audio_tracks))
                self.bridge.call.emit(lambda: self.show_found(found))
            except Stopped:
                pass
            except Exception as e:
                self.bridge.call.emit(lambda text=str(e): self.show_found([], text))

        threading.Thread(target=worker, daemon=True).start()

    def show_found(self, found: list[Candidate], error: str = "") -> None:
        self.searching = False
        self.candidates = found
        self.fill()
        if error:
            self.note.setText(error)

    def done(self, code: int) -> None:
        if self.searching:
            self.mb.stop.set()
        super().done(code)

    def current(self) -> Optional[Candidate]:
        row = self.table.currentRow()
        return self.candidates[row] if 0 <= row < len(self.candidates) else None

    def open_release(self) -> None:
        if c := self.current():
            webbrowser.open(f"https://musicbrainz.org/release/{c.release_id}")

    def use(self) -> None:
        if c := self.current():
            self.result_candidate = c
            self.accept()

    def use_url(self) -> None:
        if release_id_from(self.url.text()):
            self.done(self.LINK)


class Bridge(QObject):
    call = Signal(object)


class App(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle(f"{APP_NAME} {APP_VERSION}")
        self.resize(1320, 720)
        self.setAcceptDrops(True)
        self.settings = QSettings("karpuzikov", "CueCorrectorDiscID")
        self.mb = MusicBrainzClient()
        self.jobs: list[CueJob] = []
        self.loaded = ""
        self.shown = self.base = None
        self.busy = False
        self.bridge = Bridge()
        self.bridge.call.connect(lambda fn: fn())
        self._build_ui()
        self.refresh_buttons()

    def _build_ui(self) -> None:
        root = QWidget()
        self.setCentralWidget(root)
        box = QVBoxLayout(root)

        top = QHBoxLayout()
        self.folder = QLineEdit(self.settings.value("folder", ""))
        self.folder.setPlaceholderText("Drop a folder or .cue here")
        self.folder.returnPressed.connect(lambda: self.load(self.folder.text()))
        self.folder.textChanged.connect(lambda _: self.refresh_buttons())
        top.addWidget(self.folder, 1)
        self.browse_btn = button("Browse", self.browse)
        self.scan_btn = button("Scan", lambda: self.load(self.folder.text()))
        self.auto = QCheckBox("Auto-fill")
        self.auto.setToolTip("After a scan: look up every CUE and fill and save those with one exact disc match.\n"
                             "The others are only cleaned (comments, FILE names, UTF-8).")
        self.auto.setChecked(self.settings.value("auto", "true") == "true")
        self.auto.toggled.connect(lambda on: self.settings.setValue("auto", "true" if on else "false"))
        self.all_box = QCheckBox("All")
        self.all_box.clicked.connect(self.tick_all)
        self.lookup_btn = button("Lookup", self.lookup_all, "Search MusicBrainz for every CUE")
        self.apply_btn = button("Apply", self.process_ticked, "Fill and save the ticked CUEs from MusicBrainz")
        self.names_btn = button("Fix names", self.fix_names, "Ticked CUEs: fix FILE lines, drop comments, save as UTF-8")
        self.stop_btn = button("Stop", self.mb.stop.set)
        self.progress = QProgressBar()
        self.progress.setFixedWidth(110)
        self.status = QLabel("")
        for w in (self.browse_btn, self.scan_btn, self.auto, self.all_box, self.lookup_btn, self.apply_btn,
                  self.names_btn, self.stop_btn, self.progress, self.status):
            top.addWidget(w)
        box.addLayout(top)

        self.table = make_table(["CUE", "Status", "Release"], [420, 380, 200])
        self.table.itemChanged.connect(lambda *_: self.refresh_buttons())
        self.table.cellDoubleClicked.connect(lambda *_: self.review_current())

        editor = QWidget()
        col = QVBoxLayout(editor)
        col.setContentsMargins(0, 0, 0, 0)
        grid = QGridLayout()
        grid.setHorizontalSpacing(8)
        self.fields: dict[str, QLineEdit] = {}
        self.captions: dict[str, QLabel] = {}
        for label, key, _quoted, row, column, span in ALBUM_FIELDS:
            pair = QVBoxLayout()
            pair.setSpacing(2)
            caption = QLabel(label)
            caption.setObjectName("caption")
            caption.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
            edit = QLineEdit()
            edit.setAccessibleName(label)
            edit.textEdited.connect(lambda text, k=key: self.edit_album(k, text))
            caption.setBuddy(edit)
            pair.addWidget(caption)
            pair.addWidget(edit)
            grid.addLayout(pair, row, column, 1, span)
            self.fields[key] = edit
            self.captions[key] = caption
        for column in range(12):
            grid.setColumnStretch(column, 1)

        self.get_btn = button("From MusicBrainz", self.review_current, "Pick a MusicBrainz release and fill these fields")
        self.save_btn = button("Save", self.save_current, "Write the CUE (UTF-8). The original stays in .cue.bak")
        self.revert_btn = button("Revert", self.revert_current, "Drop unsaved edits")
        self.more_btn = QPushButton("More")
        menu = QMenu(self.more_btn)
        self.act_names = menu.addAction("Fix names and clean", self.fix_current)
        self.act_discid = menu.addAction("Open DiscID page", self.open_discid)
        self.act_edit = menu.addAction("Open in CueCorrector", self.open_in_cuecorrector)
        self.act_rescan = menu.addAction("Rescan folder", lambda: self.load(self.folder.text()))
        self.more_btn.setMenu(menu)
        self.release_link = QLabel()
        self.release_link.setOpenExternalLinks(True)
        self.state = QLabel()
        self.state.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        actions = QHBoxLayout()
        actions.addWidget(self.release_link)
        actions.addWidget(self.state, 1)
        for w in (self.get_btn, self.save_btn, self.revert_btn, self.more_btn):
            actions.addWidget(w)
        col.addLayout(grid)
        col.addLayout(actions)

        self.tracks = make_table(["#", "Artist", "Title", "Songwriter", "Composer"], [40, 160, 260, 130, 130])
        self.tracks.setEditTriggers(QAbstractItemView.AllEditTriggers)
        self.tracks.setSelectionBehavior(QAbstractItemView.SelectItems)
        self.tracks.setShowGrid(True)
        self.tracks.setStyleSheet("QTableView{gridline-color:#2f343b}")
        self.tracks.horizontalHeader().setStretchLastSection(False)
        self.tracks.horizontalHeader().setSectionResizeMode(2, QHeaderView.Stretch)
        self.tracks.itemChanged.connect(self.edit_track)
        self.text = QPlainTextEdit()
        self.text.setReadOnly(True)
        self.text.setLineWrapMode(QPlainTextEdit.NoWrap)
        self.text.setFont(QFont("Consolas", 10))
        views = QSplitter(Qt.Horizontal)
        views.addWidget(self.tracks)
        panel = QWidget()
        side = QVBoxLayout(panel)
        side.setContentsMargins(0, 0, 0, 0)
        head = QHBoxLayout()
        title = QLabel("CUE text")
        title.setObjectName("caption")
        self.changes_box = QCheckBox("Changes")
        self.changes_box.setToolTip("Mark lines that differ from the original CUE")
        self.changes_box.setChecked(True)
        self.changes_box.toggled.connect(lambda _: self.show_preview())
        head.addWidget(title)
        head.addStretch(1)
        head.addWidget(self.changes_box)
        side.addLayout(head)
        self.notes = QLabel()
        self.notes.setObjectName("caption")
        self.notes.setWordWrap(True)
        side.addWidget(self.notes)
        side.addWidget(self.text, 1)
        views.addWidget(panel)
        views.setSizes([760, 520])
        col.addWidget(views, 1)

        self.split = QSplitter(Qt.Vertical)
        self.split.addWidget(self.table)
        self.split.addWidget(editor)
        self.split.setStretchFactor(1, 1)
        self.editor = editor
        box.addWidget(self.split, 1)
        self.table.itemSelectionChanged.connect(self.show_cue)

    # ---- editor

    def show_cue(self) -> None:
        """Load the highlighted CUE (or its unsaved draft) into the fields."""
        job = self.current()
        cue = base = None
        if job:
            try:
                cue = job.draft or CueDocument(job.path)
                bak = job.path.with_name(job.path.name + ".bak")
                base = CueDocument(bak if bak.exists() else job.path)
            except OSError:
                pass
        self.shown, self.base = cue, base
        for key, edit in self.fields.items():
            value = album_value(cue, key) if cue else ""
            if edit.text() != value:
                edit.setText(value)
                edit.setCursorPosition(0)
        rows = track_rows(cue) if cue else []
        self.tracks.blockSignals(True)
        self.tracks.setRowCount(len(rows))
        for r, values in enumerate(rows):
            for c, value in enumerate(values):
                item = cell(value)
                if c == 0:
                    item.setFlags(item.flags() & ~Qt.ItemIsEditable)
                self.tracks.setItem(r, c, item)
        for c, long, short in ((3, "Songwriter", "SW"), (4, "Composer", "Co")):
            used = any(values[c] for values in rows)
            header = QTableWidgetItem(long if used else short)
            header.setToolTip(long)
            self.tracks.setHorizontalHeaderItem(c, header)
            self.tracks.setColumnWidth(c, 160 if used else 48)
        self.tracks.setColumnWidth(1, 160)
        self.tracks.blockSignals(False)
        self.mark_changes()
        self.show_preview()
        self.refresh_buttons()

    def mark_changes(self) -> None:
        """Amber on every value that differs from the original; the tooltip shows the old one."""
        cue, base = self.shown, self.base
        for key, edit in self.fields.items():
            old = album_value(base, key) if base else ""
            changed = bool(cue) and old != album_value(cue, key)
            edit.setProperty("changed", changed)
            edit.setToolTip(f"Was: {old or '(empty)'}" if changed else "")
            label = next(x[0] for x in ALBUM_FIELDS if x[1] == key)
            note = (f" \u00b7 was \u201c{old}\u201d" if old else " \u00b7 new") if changed else ""
            self.captions[key].setText(label + note)
            self.captions[key].setToolTip(edit.toolTip())
            edit.style().unpolish(edit)
            edit.style().polish(edit)
        before = {row[0]: row for row in track_rows(base)} if base else {}
        self.tracks.blockSignals(True)
        for r in range(self.tracks.rowCount()):
            old_row = before.get(self.tracks.item(r, 0).text())
            for c in range(1, self.tracks.columnCount()):
                item = self.tracks.item(r, c)
                old = old_row[c] if old_row else ""
                changed = old != item.text()
                item.setForeground(QColor("#f0b35a" if changed else "#e6e8eb"))
                item.setToolTip(f"Was: {old or '(empty)'}" if changed else item.text())
        self.tracks.blockSignals(False)

    def show_preview(self) -> None:
        """The CUE as it will be saved; with Changes on, removed lines in red and new ones in green."""
        self.text.clear()
        self.notes.hide()
        cue, base = self.shown, self.base
        if not cue:
            return
        old, new = (base.lines if base else cue.lines), cue.lines
        if self.changes_box.isChecked():
            old, notes = split_noise(old, new)
            self.notes.setText("\n".join(notes))
            self.notes.setVisible(bool(notes))
        else:
            old = new
        cursor = self.text.textCursor()
        plain, gone, added = QTextCharFormat(), QTextCharFormat(), QTextCharFormat()
        plain.setForeground(QColor("#e6e8eb"))
        gone.setForeground(QColor("#ff8a80"))
        gone.setFontStrikeOut(True)
        added.setForeground(QColor("#8fd694"))
        for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, old, new, autojunk=False).get_opcodes():
            if tag in ("delete", "replace"):
                for line in old[i1:i2]:
                    cursor.insertText(line + "\n", gone)
            for line in new[j1:j2]:
                cursor.insertText(line + "\n", plain if tag == "equal" else added)
        self.text.moveCursor(QTextCursor.Start)

    def draft_of(self, job: CueJob) -> CueDocument:
        if job.draft is None:
            job.draft = CueDocument(job.path)
        self.shown = job.draft
        return job.draft

    def edited(self) -> None:
        self.mark_changes()
        self.show_preview()
        self.refresh_buttons()

    def edit_album(self, key: str, value: str) -> None:
        job = self.current()
        if not job or self.busy:
            return
        draft = self.draft_of(job)
        quoted = next(q for _, k, q, *_ in ALBUM_FIELDS if k == key)
        value = value.strip()
        draft.set_album_tag(key, value, quoted=" " in value if quoted is None else quoted)
        draft.order_header()
        self.edited()

    def edit_track(self, item: QTableWidgetItem) -> None:
        job = self.current()
        if not job or self.busy or item.column() == 0:
            return
        number = int(self.tracks.item(item.row(), 0).text())
        self.draft_of(job).set_track_tag(number, TRACK_KEYS[item.column() - 1], item.text().strip())
        self.edited()

    def unsaved(self, job: CueJob) -> bool:
        try:
            return bool(job.draft) and render(job.draft.lines) != job.path.read_bytes()
        except OSError:
            return False

    def save_current(self) -> None:
        job = self.current()
        if not job or self.busy:
            return
        draft = job.draft or CueDocument(job.path)
        try:
            written = draft.save()
        except OSError as e:
            QMessageBox.warning(self, APP_NAME, f"Could not save {job.name}:\n{e}")
            return
        job.draft, job.cue = None, draft
        job.status = "Saved" if written else "Already up to date"
        self.update_row(job)
        self.summary()
        self.refresh_buttons()

    def revert_current(self) -> None:
        if job := self.current():
            job.draft = None
            if job.status.startswith("Not saved"):
                job.status = "Edits dropped"
            self.update_row(job)
            self.refresh_buttons()

    def fix_current(self) -> None:
        if (job := self.current()) and job.cue:
            self.run_worker([job], self.clean_job)

    def keep_edits(self) -> bool:
        """True when the user does not want to throw away unsaved edits."""
        count = sum(self.unsaved(j) for j in self.jobs)
        return bool(count) and QMessageBox.question(
            self, APP_NAME, f"Discard unsaved edits in {count} CUE?",
            QMessageBox.Discard | QMessageBox.Cancel, QMessageBox.Cancel) != QMessageBox.Discard

    # ---- rows

    def ticked(self) -> list[CueJob]:
        return [j for i, j in enumerate(self.jobs)
                if (item := self.table.item(i, 0)) and item.checkState() == Qt.Checked]

    def current(self) -> Optional[CueJob]:
        row = self.table.currentRow()
        return self.jobs[row] if 0 <= row < len(self.jobs) else None

    def tick_all(self, on: bool) -> None:
        if len(self.jobs) < 2:
            return
        for i in range(self.table.rowCount()):
            self.table.item(i, 0).setCheckState(Qt.Checked if on else Qt.Unchecked)

    def update_row(self, job: CueJob) -> None:
        if job not in self.jobs:
            return
        row = self.jobs.index(job)
        values = [job.status + (f": {job.error}" if job.error else ""),
                  job.chosen.display_title if job.chosen else ""]
        self.table.blockSignals(True)
        for col, value in enumerate(values, 1):
            self.table.setItem(row, col, cell(value))
        if job.chosen:
            self.table.setColumnHidden(2, False)
        if job.disc_id:
            self.table.item(row, 1).setToolTip(f"{values[0]}\nDiscID {job.disc_id}\nTOC from {job.toc.source}")
        self.table.blockSignals(False)
        if row == self.table.currentRow():
            self.show_cue()

    def refresh_buttons(self) -> None:
        if not hasattr(self, "editor"):
            return
        idle = not self.busy
        many = len(self.jobs) > 1
        ticked = many and any(j.cue for j in self.ticked())
        cur = self.current()
        dirty = bool(cur) and self.unsaved(cur)
        path = self.folder.text().strip().strip('"')
        self.folder.setEnabled(idle)
        self.editor.setEnabled(idle and bool(cur))
        for widget, show in (
            (self.browse_btn, idle), (self.scan_btn, idle and bool(path) and path != self.loaded),
            (self.auto, idle), (self.all_box, idle and many),
            (self.lookup_btn, idle and many and any(j.cue and not j.looked_up for j in self.jobs)),
            (self.apply_btn, idle and ticked),
            (self.names_btn, idle and ticked),
            (self.get_btn, bool(cur and cur.cue)),
            (self.save_btn, dirty), (self.revert_btn, bool(cur and cur.draft)),
            (self.stop_btn, self.busy), (self.progress, self.busy),
        ):
            widget.setVisible(show)
        self.act_names.setVisible(bool(cur and cur.cue))
        self.act_discid.setVisible(bool(cur and cur.disc_id))
        self.act_edit.setVisible(bool(cur) and CUECORRECTOR_EXE.exists())
        self.act_rescan.setVisible(bool(self.loaded))
        self.show_state(cur, dirty)
        # the one next step is the blue button
        primary = self.save_btn if dirty else self.get_btn if cur and not cur.chosen else None
        for b in (self.get_btn, self.save_btn):
            if b.property("primary") != (b is primary):
                b.setProperty("primary", b is primary)
                b.style().unpolish(b)
                b.style().polish(b)

    def show_state(self, job: Optional[CueJob], dirty: bool) -> None:
        text = color = link = ""
        if job:
            text = job.status + (f": {job.error}" if job.error else "")
            color = "#a3abb6"
            if dirty:
                text, color = "\u25cf Not saved", "#f0b35a"
            picked = job.chosen or (job.candidates[0] if len(job.candidates) == 1 else None)
            if picked:
                name = "Release" if job.chosen else "Possible release"
                link = (f'<a style="color:#7db7ea" href="https://musicbrainz.org/release/{picked.release_id}">'
                        f'{name} \u2197</a>')
        self.state.setText(text)
        self.state.setToolTip(text)
        self.state.setStyleSheet(f"color:{color}" if color else "")
        self.release_link.setText(link)
        self.release_link.setVisible(bool(link))

    # ---- worker

    def run_worker(self, items: list[CueJob], step, done=None) -> None:
        """Run step(job) for each job off the UI thread."""
        if self.busy:
            return
        self.busy = True
        self.mb.stop.clear()
        self.progress.setRange(0, max(1, len(items)))
        self.progress.setValue(0)
        self.refresh_buttons()
        post = self.bridge.call.emit

        def worker():
            stopped = False
            for n, job in enumerate(items, 1):
                post(lambda n=n: self.status.setText(f"{n}/{len(items)}"))
                try:
                    step(job)
                except Stopped:
                    stopped = True
                    break
                except Exception as e:
                    job.error = str(e)
                    job.status = "Error"
                post(lambda j=job, n=n: (self.update_row(j), self.progress.setValue(n)))

            def finish():
                self.busy = False
                self.summary("Stopped. " if stopped else "")
                self.refresh_buttons()
                if done and not stopped:
                    done()
            post(finish)

        threading.Thread(target=worker, daemon=True).start()

    def summary(self, prefix: str = "") -> None:
        filled = sum(bool(j.chosen) and j.status.startswith(("Filled", "Saved", "Already")) for j in self.jobs)
        self.status.setText(f"{prefix}{len(self.jobs)} CUE, {filled} filled" if len(self.jobs) > 1 else prefix.strip())

    # ---- loading

    def browse(self) -> None:
        folder = QFileDialog.getExistingDirectory(self, "Select folder", self.folder.text())
        if folder:
            self.load(folder)

    def dragEnterEvent(self, event) -> None:
        if event.mimeData().hasUrls():
            event.acceptProposedAction()

    def dropEvent(self, event) -> None:
        paths = [u.toLocalFile() for u in event.mimeData().urls() if u.isLocalFile()]
        if paths:
            self.load(paths[0])

    def load(self, text: str) -> None:
        if self.busy:
            return
        text = text.strip().strip('"')
        root = Path(text)
        if root.is_file() and root.suffix.casefold() == ".cue":
            cues, base = [root], root.parent
        elif text and root.is_dir():
            cues = sorted(root.rglob("*.cue"), key=lambda p: natural_key(str(p.relative_to(root))))
            base = root
        else:
            self.status.setText("Pick a folder or .cue")
            return
        if self.keep_edits():
            return
        self.loaded = str(root)
        self.folder.setText(str(root))
        self.settings.setValue("folder", str(root))
        self.table.setRowCount(0)
        self.jobs = [CueJob(p, name=str(p.relative_to(base))) for p in cues]
        self.table.blockSignals(True)
        for i, job in enumerate(self.jobs):
            self.table.insertRow(i)
            item = cell(job.name)
            if len(cues) > 1:
                item.setFlags(item.flags() | Qt.ItemIsUserCheckable)
                item.setCheckState(Qt.Unchecked)
            self.table.setItem(i, 0, item)
        self.table.blockSignals(False)
        self.table.setColumnHidden(2, True)
        self.table.setVisible(len(cues) > 1)
        self.table.selectRow(0)
        self.show_cue()
        # the list only takes the height its rows need
        height = 34 + 30 * max(1, min(len(cues), 8))
        self.split.setSizes([height, max(200, self.split.height() - height)])
        self.all_box.setChecked(False)
        self.run_worker(list(self.jobs), self.scan_job, self.after_scan)

    def scan_job(self, job: CueJob) -> None:
        job.cue = CueDocument(job.path)
        # Reconcile FILE names in memory so the TOC can be measured. Nothing is written here.
        fixes, warnings = job.cue.correct_file_names()
        job.status = f"Not filled ({fixes} FILE fix pending)" if fixes else "Not filled"
        job.error = "; ".join(warnings)
        try:
            job.toc = calculate_toc(job.cue)
            job.disc_id = job.toc.disc_id
        except Exception as e:
            job.status, job.error = "Review (no TOC)", str(e)

    def after_scan(self) -> None:
        if self.auto.isChecked() and self.jobs:
            self.run_worker([j for j in self.jobs if j.cue], self.auto_job)

    # ---- MusicBrainz

    def lookup_job(self, job: CueJob) -> None:
        tracks = len(job.cue.audio_tracks)
        found: list[Candidate] = []
        if job.toc:
            data = self.mb.discid_lookup(job.disc_id, job.toc.toc_string)
            found = lookup_candidates_with_hydration(self.mb, data, job.disc_id, tracks)
        artist, title = album_value(job.cue, "PERFORMER"), album_value(job.cue, "TITLE")
        if artist and not any(c.exact_disc for c in found):
            # A fuzzy TOC match is any disc of similar length: keep only this artist's.
            found = [c for c in found if c.release_artist.casefold() == artist.casefold()]
            if title:
                found += find_by_name(self.mb, artist, title, job.disc_id, tracks, {c.release_id for c in found})
        job.candidates, job.looked_up, job.chosen = found, True, None
        job.error = ""
        job.status = (f"Not filled: {len(found)} possible release{'s' if len(found) > 1 else ''}" if found
                      else "Not filled: not found on MusicBrainz")

    def fill_job(self, job: CueJob) -> CueDocument:
        """The chosen release applied to the CUE (with any edits), not yet written."""
        release = self.mb.release_lookup(job.chosen.release_id)
        if not release:
            raise RuntimeError("Release is no longer on MusicBrainz")
        # Re-read right before changing, so edits made after the scan are kept.
        cue = CueDocument(job.path)
        if job.draft:
            cue.lines = list(job.draft.lines)
            cue._parse_structure()
        _renamed, warnings = apply_musicbrainz_to_cue(cue, release, job.chosen, job.disc_id)
        job.error = "; ".join(warnings)
        return cue

    def preview_job(self, job: CueJob) -> None:
        job.draft = self.fill_job(job)
        job.status = "Not saved: filled from MusicBrainz, check and Save"

    def apply_job(self, job: CueJob) -> None:
        cue = self.fill_job(job)
        written = cue.save()
        job.cue, job.draft = cue, None
        job.status = "Filled from MusicBrainz and saved" if written else "Already up to date"

    def clean_job(self, job: CueJob) -> None:
        cue = CueDocument(job.path)
        if job.draft:
            cue.lines = list(job.draft.lines)
            cue._parse_structure()
        _renamed, warnings = cue.correct_file_names()
        cue.clean()
        written = cue.save()
        job.cue, job.draft = cue, None
        job.error = "; ".join(warnings)
        job.status = "Saved: cleaned" if written else "Already up to date"

    def auto_job(self, job: CueJob) -> None:
        self.lookup_job(job)
        job.chosen = auto_choice(job.candidates)
        if job.chosen:
            self.apply_job(job)
            return
        # No certain release: still clean, fix FILE names and save as UTF-8; wait for review.
        status = job.status
        self.clean_job(job)
        job.status = status + " (cleaned, saved)"

    def lookup_all(self) -> None:
        self.run_worker([j for j in self.jobs if j.cue and not j.looked_up], self.lookup_job)

    def process_ticked(self) -> None:
        picked = [j for j in self.ticked() if j.cue]

        def choose_and_apply():
            queue = [j for j in picked if j.chosen or self.pick(j)]
            if queue:
                self.run_worker(queue, self.apply_job)

        missing = [j for j in picked if not j.looked_up and not j.chosen]
        if missing:
            self.run_worker(missing, self.lookup_job, choose_and_apply)
        else:
            choose_and_apply()

    def pick(self, job: CueJob, then=None) -> bool:
        then = then or self.apply_job
        """Release dialog. True when a listed release was chosen; a pasted link applies by itself."""
        dialog = CandidateDialog(self, job)
        code = dialog.exec()
        if dialog.result_candidate:
            job.chosen = dialog.result_candidate
            job.status = "Selected"
            self.update_row(job)
            return True
        if code == CandidateDialog.LINK:
            self.apply_link(job, release_id_from(dialog.url.text()), then)
        return False

    def apply_link(self, job: CueJob, release_id: str, then) -> None:
        def add(job: CueJob) -> None:
            release = self.mb.release_review_lookup(release_id)
            found = candidates_from_lookup({"releases": [release]}, job.disc_id, len(job.cue.audio_tracks))
            if not found:
                job.status, job.error = "Not filled: that link has no disc with this track count", ""
                return
            job.candidates, job.looked_up = found, True
            if len(found) == 1:
                job.chosen = found[0]
                then(job)
            else:
                job.status, job.error = "Not filled: press Get data and pick the disc", ""
        self.run_worker([job], add)

    def review_current(self) -> None:
        job = self.current()
        if self.busy or not job or not job.cue:
            return

        def show():
            if self.pick(job, self.preview_job):
                self.run_worker([job], self.preview_job)

        if job.looked_up:
            show()
        else:
            self.run_worker([job], self.lookup_job, show)

    def fix_names(self) -> None:
        self.run_worker([j for j in self.ticked() if j.cue], self.clean_job)

    def open_discid(self) -> None:
        if job := self.current():
            webbrowser.open(f"https://musicbrainz.org/cdtoc/{urllib.parse.quote(job.disc_id)}")

    def open_in_cuecorrector(self) -> None:
        if job := self.current():
            try:
                subprocess.Popen([str(CUECORRECTOR_EXE), str(job.path), "-cue"], cwd=str(CUECORRECTOR_EXE.parent))
            except OSError as e:
                QMessageBox.warning(self, APP_NAME, str(e))

    def closeEvent(self, event) -> None:
        if self.keep_edits():
            event.ignore()
            return
        self.mb.stop.set()
        super().closeEvent(event)


def apply_dark(app: QApplication) -> None:
    app.setStyle("Fusion")
    p = QPalette()
    for role, color in (
        (QPalette.Window, "#1b1d21"), (QPalette.WindowText, "#e6e8eb"), (QPalette.Base, "#141619"),
        (QPalette.AlternateBase, "#1a1d21"), (QPalette.Text, "#e6e8eb"), (QPalette.Button, "#2a2e34"),
        (QPalette.ButtonText, "#e6e8eb"), (QPalette.Highlight, "#2f5f8f"), (QPalette.HighlightedText, "#ffffff"),
        (QPalette.ToolTipBase, "#2a2e34"), (QPalette.ToolTipText, "#e6e8eb"),
        (QPalette.PlaceholderText, "#8b929c"),
    ):
        p.setColor(role, QColor(color))
    app.setPalette(p)
    app.setStyleSheet(
        "QPushButton{padding:3px 10px;border:1px solid #3a4048;border-radius:4px;background:#2a2e34}"
        "QPushButton:hover{background:#343a42}QPushButton:focus{border-color:#5b9bd5}"
        "QLineEdit{padding:3px 6px;border:1px solid #3a4048;border-radius:4px}"
        "QLineEdit:focus{border-color:#5b9bd5}"
        "QHeaderView::section{background:#23262b;border:0;padding:5px 6px}"
        "QTableView::indicator,QCheckBox::indicator{width:13px;height:13px;border:1px solid #6b727c;border-radius:3px}"
        "QTableView::indicator:checked,QCheckBox::indicator:checked{background:#5b9bd5;border-color:#5b9bd5}"
        "QLabel#caption{color:#a3abb6}"
        "QLineEdit[changed=\"true\"]{border-color:#f0b35a;color:#f0b35a}"
        "QPushButton[primary=\"true\"]{background:#2f6fb0;border-color:#5b9bd5}"
    )


def self_test_discid() -> None:
    # Official MusicBrainz Disc ID algorithm example.
    info = TocInfo([x - 150 for x in (150, 15363, 32314, 46592, 63414, 80489)], 95462 - 150, "self-test")
    if info.disc_id != "49HHV7Eb8UKF3aQiNmu1GR8vKTY-":
        raise RuntimeError(f"DiscID self-test failed: {info.disc_id}")


def main() -> None:
    app = QApplication(sys.argv)
    apply_dark(app)
    try:
        self_test_discid()
        window = App()
        window.show()
        if len(sys.argv) > 1:
            window.load(sys.argv[1])
        sys.exit(app.exec())
    except Exception:
        QMessageBox.critical(None, APP_NAME, traceback.format_exc())


if __name__ == "__main__":
    main()
