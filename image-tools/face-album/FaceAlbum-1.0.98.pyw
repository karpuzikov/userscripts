"""Face Album. Prepare dependencies before importing the application."""

from __future__ import annotations

import os
import sys
import traceback


def startup_error(message):
    if sys.platform == "win32":
        import ctypes

        ctypes.windll.user32.MessageBoxW(None, str(message), "Face Album", 0x10)
    else:
        print(message, file=sys.stderr)


def prepare_launcher():
    if sys.stdout is None:
        sys.stdout = open(os.devnull, "w", encoding="utf-8")
    if sys.stderr is None:
        sys.stderr = open(os.devnull, "w", encoding="utf-8")
    try:


        prepare_runtime()
    except Exception as exc:
        startup_error(f"Face Album setup failed.\n\n{exc}")
        raise SystemExit(1) from exc




import hashlib
import struct
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from contextlib import contextmanager
from pathlib import Path
from urllib.request import Request, urlopen

_SETUP_HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)
_SETUP_WIN = sys.platform == "win32"
_PYTHON_ID = "Python.Python.3.12"
_PACK_URL = "https://github.com/deepinsight/insightface/releases/download/model-zoo/antelopev2.zip"
_PACK_SHA = "8e182f14fc6e80b3bfa375b33eb6cff7ee05d8ef7633e738d1c89021dcf0c5c5"
_PACK_FILES = {
    "glintr100.onnx": "4ab1d6435d639628a6f3e5008dd4f929edf4c4124b1a7169e1048f9fef534cdf",
    "scrfd_10g_bnkps.onnx": "5838f7fe053675b1c7a08b633df49e7af5495cee0493c7dcf6697200b85b5b91",
}

# InsightFace 2.1 declares the CPU-only 'onnxruntime' even on NVIDIA systems.
# Install its declared runtime and GUI dependencies separately and choose one ORT wheel.
_APP_WHEELS = (
    "numpy",
    "onnx>=1.13",
    "opencv-python",
    "tqdm",
    "requests",
    "scipy",
    "scikit-image",
    "PySide6-Essentials>=6.5",
    "Pillow>=11.3",
    "reportlab",
    "scikit-learn",
    "cryptography>=42",
    "rfc8785>=0.1.4",
    "av>=12",
    "PyYAML>=6",
    "pyexiv2==2.16.1",
    "Send2Trash==2.2.0",
    "pillow-heif",
    "pillow-jxl-plugin",
)

# Probe in a child so even a partially imported, broken Windows DLL is unlocked for repair.
_CUDA_PATHS = """
import os, sys
from pathlib import Path
_cuda_dirs = []
def _configure_cuda():
    if sys.platform != "win32" or _cuda_dirs:
        return
    root = Path(sys.prefix) / "Lib" / "site-packages" / "nvidia"
    bins = [str(p) for p in root.glob("*/bin") if p.is_dir()]
    if bins:
        os.environ["PATH"] = os.pathsep.join(bins + [os.environ.get("PATH", "")])
        _cuda_dirs.extend(os.add_dll_directory(p) for p in bins)
"""
exec(_CUDA_PATHS)
_PROBE = _CUDA_PATHS + """
if sys.argv[1] == "cuda":
    _configure_cuda()
import sys
import onnxruntime as ort
import numpy as np
import onnx
if not hasattr(ort, "InferenceSession") or "CPUExecutionProvider" not in ort.get_available_providers():
    raise ImportError("ONNX Runtime is incomplete")
if sys.argv[1] == "cuda":
    if "CUDAExecutionProvider" not in ort.get_available_providers():
        raise ImportError("ONNX Runtime CUDA support is missing")
    if hasattr(ort, "preload_dlls"):
        ort.preload_dlls()
target = "CUDAExecutionProvider" if sys.argv[1] == "cuda" else "CPUExecutionProvider"
h = onnx.helper
x = h.make_tensor_value_info("x", onnx.TensorProto.FLOAT, [1, 3, 8, 8])
y = h.make_tensor_value_info("y", onnx.TensorProto.FLOAT, [1, 3, 8, 8])
weights = onnx.numpy_helper.from_array(np.ones((3,3,3,3), dtype=np.float32), "w")
graph = h.make_graph([h.make_node("Conv", ["x","w"], ["y"], pads=[1,1,1,1])], "check", [x], [y], [weights])
model = h.make_model(graph, opset_imports=[h.make_opsetid("", 13)], ir_version=8)
opts = ort.SessionOptions()
opts.intra_op_num_threads = 1
session = ort.InferenceSession(model.SerializeToString(), opts, providers=[target])
if target not in session.get_providers():
    raise ImportError("ONNX Runtime could not initialize " + target)
session.disable_fallback()
if session.run(None, {"x": np.ones((1,3,8,8), dtype=np.float32)})[0][0,0,3,3] != 27:
    raise RuntimeError("ONNX Runtime self-test failed")
from PySide6 import QtCore, QtGui, QtWidgets
from PIL import Image, ImageOps
import cv2, scipy, skimage, sklearn, requests, tqdm, av, yaml, cryptography, rfc8785, reportlab
from insightface.app import FaceAnalysis
from insightface.gui.core.storage import Storage
from pyexiv2 import Image as MetadataImage
from pillow_heif import register_heif_opener
import pillow_jxl, send2trash
if sys.platform == "win32":
    import pythoncom
    from win32com.shell import shell
    from send2trash.win.IFileOperationProgressSink import FileOperationProgressSink
"""


def _setup_dir():
    return Path(os.getenv("LOCALAPPDATA") or Path.home() / ".local" / "share") / "FaceAlbum"


@contextmanager
def _setup_progress(title):
    """Only show a setup console when a download or repair is necessary."""
    screen = sys.stdout
    own_console = False
    if _SETUP_WIN:
        import ctypes

        kernel = ctypes.windll.kernel32
        own_console = bool(kernel.AllocConsole())
        if own_console:
            kernel.SetConsoleTitleW("Face Album - Setup")
            screen = open("CONOUT$", "w", encoding="utf-8", errors="replace")  # noqa: SIM115
    try:
        folder = _setup_dir()
        folder.mkdir(parents=True, exist_ok=True)
        with (folder / "setup.log").open("a", encoding="utf-8") as log:

            def say(text):
                print(text, file=log, flush=True)
                if (
                    screen is not None
                    and not text.startswith(
                        (
                            "Requirement already satisfied:",
                            "Using cached ",
                            "Collecting ",
                            "ModuleNotFoundError:",
                            "Successfully installed ",
                            "Installing collected packages:",
                        )
                    )
                    and ".whl.metadata" not in text
                ):
                    print(text, file=screen, flush=True)

            say(title)
            yield say
    finally:
        if own_console:
            screen.close()
            kernel.FreeConsole()


def _setup_run(cmd, say):
    with subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        stdin=subprocess.DEVNULL,
        creationflags=_SETUP_HIDDEN,
        encoding="utf-8",
        errors="replace",
    ) as process:
        last = ""
        for line in process.stdout:
            if line.strip():
                last = line.strip()
                say(last)
        if process.wait():
            raise RuntimeError(f"Setup could not finish. {last[:480]}\n\nLog: {_setup_dir() / 'setup.log'}")


def _winget(package, say, user=False):
    if not shutil.which("winget"):
        raise RuntimeError(f"WinGet is unavailable. Install Microsoft App Installer to set up {package}.")
    cmd = [
        "winget",
        "install",
        "--id",
        package,
        "--exact",
        "--source",
        "winget",
        "--silent",
        "--accept-source-agreements",
        "--accept-package-agreements",
    ]
    if user:
        cmd += ["--scope", "user", "--architecture", "x64"]
    _setup_run(cmd, say)


def _check_windows():
    """Choose a supported 64-bit CPython before requesting any compiled wheels."""
    import ctypes

    if (
        sys.version_info[:2] not in {(3, 11), (3, 12), (3, 13), (3, 14)}
        or sys.maxsize <= 2**32
        or sys.implementation.name != "cpython"
        or getattr(sys, "abiflags", "").endswith("t")
        or "freethreading" in sys.version.lower()
    ):
        python = _find_python312()
        if not python:
            with _setup_progress("Installing Python 3.12 for Face Album...") as say:
                _winget(_PYTHON_ID, say, user=True)
            python = _find_python312()
        if not python or os.environ.get("_FACEALBUM_PY_RETRY") == "1":
            raise RuntimeError("A 64-bit Python 3.12 installation could not be started.")
        env = dict(os.environ, _FACEALBUM_PY_RETRY="1")
        raise SystemExit(subprocess.call([python, *sys.argv], env=env, creationflags=_SETUP_HIDDEN))

    try:
        for name in ("msvcp140.dll", "vcruntime140_1.dll"):
            ctypes.WinDLL(name)
    except OSError:
        with _setup_progress("Installing the Microsoft Visual C++ runtime...") as say:
            _winget("Microsoft.VCRedist.2015+.x64", say)


def _find_python312():
    for key in ("LOCALAPPDATA", "ProgramFiles"):
        if os.getenv(key):
            path = Path(os.environ[key]) / (
                "Programs/Python/Python312" if key == "LOCALAPPDATA" else "Python312"
            )
            if (path / "pythonw.exe").is_file():
                return path / "pythonw.exe"
    if shutil.which("py"):
        proc = subprocess.run(
            ["py", "-3.12", "-c", "import sys; print(sys.executable)"],
            capture_output=True,
            text=True,
            check=False,
            creationflags=_SETUP_HIDDEN,
        )
        if proc.returncode == 0 and Path(proc.stdout.strip()).is_file():
            return Path(proc.stdout.strip())
    return None


def _use_cuda():
    if not _SETUP_WIN:
        return False
    import ctypes

    try:
        driver = ctypes.WinDLL("nvcuda.dll")
        return driver.cuInit(0) == 0
    except (OSError, AttributeError):
        return False


def _runtime_probe(exe, gpu):
    try:
        result = subprocess.run(
            [str(exe), "-E", "-s", "-c", _PROBE, "cuda" if gpu else "cpu"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            encoding="utf-8",
            errors="replace",
            stdin=subprocess.DEVNULL,
            creationflags=_SETUP_HIDDEN,
            timeout=120,
            check=False,
        )
        return (
            ""
            if result.returncode == 0
            else result.stdout[-1800:] or f"Python exited with {result.returncode}"
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return str(error)


def _runtime_wheels(gpu):
    wheels = list(_APP_WHEELS)
    if _SETUP_WIN:
        wheels.append("pywin32")
    wheels.append("onnxruntime-gpu[cuda,cudnn]==1.26.0" if gpu else "onnxruntime==1.32.0")
    return wheels


def _install_runtime(base, folder, gpu, say):
    python = folder / ("Scripts/python.exe" if _SETUP_WIN else "bin/python")
    _setup_run([base, "-I", "-m", "venv", folder], say)
    pip = [
        python,
        "-I",
        "-m",
        "pip",
        "--isolated",
        "--disable-pip-version-check",
        "install",
        "--only-binary=:all:",
        "--no-input",
        "--timeout",
        "120",
        "--index-url",
        "https://pypi.org/simple",
        "--progress-bar",
        "off",
    ]
    say("Installing Face Album packages" + (" including CUDA and cuDNN..." if gpu else "..."))
    _setup_run([*pip, *_runtime_wheels(gpu)], say)
    _setup_run([*pip, "--no-deps", "insightface==2.1"], say)
    say("Checking installed packages...")
    failure = _runtime_probe(python, gpu)
    if failure:
        say(failure)
        # A DLL or module can be missing while pip still sees valid package metadata.
        say("Repairing incomplete packages...")
        _setup_run([*pip, "--force-reinstall", *_runtime_wheels(gpu)], say)
        _setup_run([*pip, "--force-reinstall", "--no-deps", "insightface==2.1"], say)
        failure = _runtime_probe(python, gpu)
        if failure:
            say(failure)
            raise RuntimeError(
                f"Dependency check failed.\n{failure[-600:]}\nLog: {_setup_dir() / 'setup.log'}"
            )
    return python


def prepare_runtime():
    """Run before any third-party import in the modular and single-file launchers."""
    approved = os.environ.pop("_FACEALBUM_VERIFIED", "")
    if approved:
        if Path(approved) != Path(sys.executable):
            raise RuntimeError("The installed Python runtime did not start correctly.")
        return
    if _SETUP_WIN:
        _check_windows()
    gpu = _use_cuda()
    base = Path(sys.executable)
    if base.name.lower() == "pythonw.exe":
        base = base.with_name("python.exe")
    flavor = "cuda12" if gpu else "cpu"
    folder = _setup_dir() / f"runtime-{sys.version_info.major}{sys.version_info.minor}-{flavor}"
    python = folder / ("Scripts/python.exe" if _SETUP_WIN else "bin/python")
    if python.is_file():
        failure = _runtime_probe(python, gpu)
    else:
        failure = _runtime_probe(base, gpu)
        if not failure:
            return
    if failure:
        with _setup_progress("Preparing Face Album. The app will open automatically...") as say:
            say((failure.strip() or "Checking dependencies...").splitlines()[-1])
            python = _install_runtime(base, folder, gpu, say)
    if _SETUP_WIN and Path(sys.executable).name.lower() == "pythonw.exe":
        python = python.with_name("pythonw.exe")
    env = dict(os.environ, _FACEALBUM_VERIFIED=str(python))
    raise SystemExit(
        subprocess.call([str(python), "-E", "-s", *sys.argv], env=env, creationflags=_SETUP_HIDDEN)
    )


def _model_ready(folder):
    try:
        for name, expected in _PACK_FILES.items():
            with (folder / name).open("rb") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
                    return False
        return True
    except OSError:
        return False


def _install_models(folder, say):
    folder.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder.parent) as tmp:
        archive = Path(tmp) / "antelopev2.zip"
        checksum = hashlib.sha256()
        received = 0
        request = Request(_PACK_URL, headers={"User-Agent": "FaceAlbum"})
        with urlopen(request, timeout=120) as response, archive.open("wb") as target:
            while chunk := response.read(1024 * 1024):
                target.write(chunk)
                checksum.update(chunk)
                received += len(chunk)
                if received % (16 * 1024**2) == 0:
                    say(f"Downloaded {received // 1024**2} MiB")
        if checksum.hexdigest() != _PACK_SHA:
            raise RuntimeError("The antelopev2 download failed its checksum. No models were installed.")
        with zipfile.ZipFile(archive) as pack:
            for name, expected in _PACK_FILES.items():
                checksum = hashlib.sha256()
                with pack.open("antelopev2/" + name) as src, (Path(tmp) / name).open("wb") as dest:
                    while chunk := src.read(1024 * 1024):
                        dest.write(chunk)
                        checksum.update(chunk)
                if checksum.hexdigest() != expected:
                    raise RuntimeError(f"Unexpected model data in {name}")
        folder.mkdir(exist_ok=True)
        for name in _PACK_FILES:
            os.replace(Path(tmp) / name, folder / name)


def ensure_models(selected):
    """Prefer existing models. Downloads stay in an application-only directory."""
    default = Path.home() / ".insightface" / "models" / "antelopev2"
    private = _setup_dir() / "models" / "antelopev2"
    choices = [default, private]
    if selected:
        choices = [Path(selected), Path(selected) / "antelopev2", *choices]
    for folder in choices:
        if _model_ready(folder):
            return folder
    with _setup_progress("Downloading antelopev2 from InsightFace...") as say:
        _install_models(private, say)
    return private


if __name__ == "__main__":
    prepare_launcher()

try:
    import json
    import os
    import sqlite3
    from collections import defaultdict
    from contextlib import closing, contextmanager
    from dataclasses import dataclass, field
    from datetime import datetime, timezone
    from pathlib import Path
    from tempfile import NamedTemporaryFile
    from threading import Lock
    from uuid import uuid4
    import hashlib
    import math
    import re
    import shutil
    from contextlib import contextmanager
    from PIL import Image
    import sys
    from io import BytesIO
    import numpy as np
    from PIL import Image, ImageOps
    import subprocess
    from contextlib import closing
    from PySide6.QtCore import QEvent, QMimeData, QObject, QSettings, Qt, QUrl
    from PySide6.QtGui import QDesktopServices, QIcon, QImage, QPixmap
    from PySide6.QtWidgets import QApplication, QCheckBox, QFileDialog, QHBoxLayout, QInputDialog, QLabel, QMenu, QMessageBox, QPushButton, QWidget
    from collections import OrderedDict
    from PySide6.QtCore import QAbstractListModel, QModelIndex, QLineF, QPoint, QPointF, QRect, QRectF, QSize, Qt, QTimer
    from PySide6.QtGui import QColor, QFont, QFontMetrics, QIcon, QPainter, QPainterPath, QPen, QPixmap
    from PySide6.QtWidgets import QAbstractItemView, QListView, QStyle, QStyledItemDelegate
    import time
    import traceback
    from PySide6.QtCore import QModelIndex, Qt, QThread, Signal
    from PySide6.QtGui import QFontMetrics, QKeySequence, QShortcut
    from PySide6.QtWidgets import QAbstractItemView, QDialog, QFileDialog, QHBoxLayout, QLabel, QLineEdit, QListView, QMenu, QMessageBox, QProgressBar, QSizePolicy, QStackedWidget, QTreeView, QVBoxLayout, QWidget
    from PySide6.QtCore import Qt
    from PySide6.QtWidgets import QAbstractItemView
    from PySide6.QtWidgets import QApplication, QMessageBox
except ImportError as exc:
    startup_error(str(exc))
    raise SystemExit(1)

# SQLite interoperability with InsightFace Evaluation Studio.















VERSION = "1.0.98"
MODEL = "antelopev2"
KEY = "album.results." + MODEL
TYPES = {
    ".jpg",
    ".jpeg",
    ".jpe",
    ".jfif",
    ".png",
    ".webp",
    ".bmp",
    ".tif",
    ".tiff",
    ".avif",
    ".heic",
    ".heif",
    ".gif",
    ".jxl",
}
EMBED = {".jpg", ".jpeg", ".jpe", ".jfif", ".png", ".webp", ".tif", ".tiff"}
HOME = Path.home() / ".insightface"
STAMP = "facealbum.pending"
LABELS = "facealbum_names"


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class SessionAlbum:
    """One private recoverable album, with a separate connection for each worker."""

    def __init__(self, location=None):
        self.location = location
        self.uri = (location.resolve().as_uri() if location else
                    f"file:facealbum_{uuid4().hex}?mode=memory&cache=shared")
        self.writer = Lock()
        self.anchor = self.connect(False)
        if location:
            if self.anchor.execute("PRAGMA journal_mode=WAL").fetchone()[0] != "wal":
                raise OSError("Cannot enable album recovery")
        self.anchor.executescript("""
            CREATE TABLE IF NOT EXISTS display_files(mid INTEGER PRIMARY KEY,path,size,modified);
            CREATE TABLE IF NOT EXISTS display_names(fid INTEGER PRIMARY KEY,mid,name);
            CREATE INDEX IF NOT EXISTS display_mid ON display_names(mid);
            CREATE TABLE IF NOT EXISTS scan_done(path TEXT PRIMARY KEY, size INTEGER, modified INTEGER);
            CREATE TABLE IF NOT EXISTS media_items(
                id INTEGER PRIMARY KEY, path TEXT UNIQUE, media_type, width, height, file_size,
                mtime, sha256, thumbnail, thumbnail_mime, processed_at, created_at);
            CREATE TABLE IF NOT EXISTS media_faces(
                id INTEGER PRIMARY KEY, media_id INTEGER, crop_path, thumbnail, thumbnail_mime,
                embedding, embedding_dim, model_name, bbox_json, kps_json, det_score, quality_score,
                assigned_person_id, cluster_id, status, created_at, updated_at);
            CREATE TRIGGER IF NOT EXISTS forget_display AFTER DELETE ON media_items BEGIN
                DELETE FROM display_files WHERE mid=OLD.id;
                DELETE FROM display_names WHERE mid=OLD.id;
            END;
            CREATE INDEX IF NOT EXISTS by_photo ON media_faces(media_id);
            CREATE INDEX IF NOT EXISTS by_group ON media_faces(cluster_id);
            CREATE INDEX IF NOT EXISTS by_quality ON media_faces(quality_score DESC,id);
            CREATE TABLE IF NOT EXISTS media_analysis(media_id,model_name,processed_at,PRIMARY KEY(media_id,model_name));
            CREATE TABLE IF NOT EXISTS app_settings(key TEXT PRIMARY KEY,value,updated_at);
            CREATE TABLE IF NOT EXISTS facealbum_names(face_id INTEGER PRIMARY KEY,name TEXT NOT NULL);
        """)

    def connect(self, readonly):
        db = sqlite3.connect(self.uri, uri=True)
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA temp_store=MEMORY")
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA synchronous=FULL")
        if readonly:
            # Gallery previews may read completed images during a background scan.
            db.execute("PRAGMA read_uncommitted=ON")
            db.execute("PRAGMA query_only=ON")
        return db

    def close(self):
        self.anchor.close()


def database_open(path, readonly=True):
    if isinstance(path, SessionAlbum):
        return path.connect(readonly)
    path = Path(path).absolute()
    if not path.exists():
        raise FileNotFoundError(str(path))
    mode = "ro" if readonly else "rw"
    db = sqlite3.connect(path.as_uri() + "?mode=" + mode, uri=True, timeout=5)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA trusted_schema=OFF")
    try:
        db.execute("SELECT path,file_size,mtime,width,height,thumbnail FROM media_items LIMIT 0")
        db.execute(
            "SELECT media_id,model_name,cluster_id,embedding,bbox_json,thumbnail FROM media_faces LIMIT 0"
        )
        db.execute("SELECT media_id,model_name FROM media_analysis LIMIT 0")
        db.execute("SELECT key,value FROM app_settings LIMIT 0")
        if db.execute("SELECT 1 FROM sqlite_master WHERE type='trigger'").fetchone():
            raise ValueError("Unexpected database triggers. Choose a Studio album database.")
    except Exception:
        db.close()
        raise
    return db


def get_setting(db, key, default):
    found = db.execute("SELECT value FROM app_settings WHERE key=?", (key,)).fetchone()
    return json.loads(found[0]) if found else default


def put(db, key, value):
    db.execute(
        "INSERT OR REPLACE INTO app_settings(key,value,updated_at) VALUES(?,?,?)",
        (key, json.dumps(value, ensure_ascii=False, separators=(",", ":")), now()),
    )


def keypath(p):
    return os.path.normcase(os.path.normpath(str(p)))


def check_icons():
    """Tick, empty and half boxes for lists of folders, drawn once into the album's own folder."""
    from PySide6.QtGui import QPixmap
    folder = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "FaceAlbum" / "ui"
    folder.mkdir(parents=True, exist_ok=True)
    found = {}
    for kind in ("off", "on", "part"):
        path = folder / f"box-{kind}.png"
        pm = QPixmap(16, 16)
        pm.fill(Qt.transparent)
        a = QPainter(pm)
        a.setRenderHint(QPainter.Antialiasing)
        a.setPen(QPen(QColor("#8d97a5" if kind == "off" else "#5b9bd5"), 1.4))
        a.setBrush(QColor("#101317" if kind == "off" else "#2f6eac"))
        a.drawRoundedRect(QRectF(1.5, 1.5, 13, 13), 2.5, 2.5)
        a.setPen(QPen(QColor("#ffffff"), 2.2, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
        if kind == "on":
            a.drawPolyline([QPointF(4.2, 8.4), QPointF(7, 11), QPointF(11.8, 5)])
        elif kind == "part":
            a.drawLine(QPointF(4.5, 8), QPointF(11.5, 8))
        a.end()
        pm.save(str(path))
        found[kind] = str(path).replace("\\", "/")
    return f"""QTreeWidget::indicator {{ width:16px; height:16px; }}
        QTreeWidget::indicator:unchecked {{ image:url({found['off']}); }}
        QTreeWidget::indicator:checked {{ image:url({found['on']}); }}
        QTreeWidget::indicator:indeterminate {{ image:url({found['part']}); }}
        QTreeWidget {{ background:#101317; alternate-background-color:#14181d; }}
        QTreeWidget::item {{ min-height:22px; }}"""


def skip_roots(db):
    """Folders the user unchecked in the folder manager: hidden in the program and skipped by scans."""
    return tuple(keypath(p) + os.sep for p in get_setting(db, "folders.excluded", []))


def is_hidden(path, skip, folder=False):
    """True for a photo in an unchecked folder, or loose in a folder whose own files are unchecked
    (that entry is the folder plus an unwritable "*" name, so it never matches a real folder)."""
    if not skip:
        return False
    key = keypath(path)
    return (key + os.sep).startswith(skip) or (not folder and (os.path.dirname(key) + os.sep + "*" + os.sep) in skip)


def name_map(db):
    if not db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (LABELS,)).fetchone():
        return {}
    return dict(db.execute("SELECT face_id,name FROM facealbum_names"))


def backup(db, path):
    folder = Path(path).parent / "FaceAlbum Backups"
    folder.mkdir(exist_ok=True)
    first = folder / (Path(path).name + ".initial.bak")
    dest = first if not first.exists() else folder / (Path(path).name + ".previous.bak")
    with NamedTemporaryFile(dir=folder, delete=False) as file:
        tmp = Path(file.name)
    try:
        with closing(sqlite3.connect(str(tmp))) as bak:
            db.backup(bak)
            if bak.execute("PRAGMA quick_check").fetchone()[0] != "ok":
                raise OSError("Backup verification failed")
        os.replace(tmp, dest)
    finally:
        tmp.unlink(missing_ok=True)


def sync_album(db):
    """Rebuild Studio's cached summary from the live membership, without reclustering."""
    labels = name_map(db)
    keys = {
        row[0]
        for row in db.execute(
            "SELECT key FROM app_settings WHERE key='album.results' OR key LIKE 'album.results.%'"
        )
    }
    keys.add(KEY)
    for key in keys:
        data = get_setting(db, key, {})
        model = key.removeprefix("album.results.") if key != "album.results" else None
        old = {int(item["id"]): item for item in data.get("clusters", [])}
        groups = defaultdict(list)
        query = """SELECT f.id, f.cluster_id, f.quality_score,m.path
            FROM media_faces f JOIN media_items m ON m.id=f.media_id
            WHERE f.cluster_id IS NOT NULL"""
        params = ()
        if model is not None:
            query += " AND f.model_name=?"
            params = (model,)
        else:
            oldids = {fid for c in old.values() for fid in c.get("face_ids", [])}
        for row in db.execute(query + " ORDER BY f.id", params):
            if model is None and row["id"] not in oldids:
                continue
            groups[int(row["cluster_id"])].append(row)
        clusters = []
        for gid, rows in groups.items():
            item = old.get(gid, {})
            paths = sorted({r["path"] for r in rows})
            ids = [r["id"] for r in rows]
            names = {labels[i] for i in ids if i in labels}
            if len(names) == 1:
                item["name"] = next(iter(names))
            elif len(names) > 1:
                item["name"] = f"Album Person {gid}"
            thumb = next((r for r in rows if r["id"] == item.get("thumbnail_face_id")), None)
            if thumb is None:
                thumb = max(rows, key=lambda r: r["quality_score"] or 0)
            item.update(
                id=gid,
                label=item.get("label", gid - 1),
                name=item.get("name", f"Album Person {gid}"),
                source="album",
                face_count=len(ids),
                photo_count=len(paths),
                avg_quality=sum(r["quality_score"] or 0 for r in rows) / len(ids),
                thumbnail_path=thumb["path"],
                thumbnail_face_id=thumb["id"],
                photos=paths,
                face_ids=ids,
            )
            clusters.append(item)
        clusters.sort(key=lambda c: (-c["face_count"], c["id"]))
        if not data:
            data = dict(
                version=1,
                model_name=model,
                algorithm="centroid fallback",
                cluster_threshold=0.48,
                min_samples=2,
                min_face_size=1,
            )
        data.update(clusters=clusters, updated_at=now())
        put(db, key, data)
    db.execute("DELETE FROM app_settings WHERE key=?", (STAMP,))


@contextmanager
def writing(path):
    """One writer at a time. Commit completed images, including when a batch is stopped."""
    if isinstance(path, SessionAlbum):
        with path.writer, closing(path.connect(False)) as db:
            yield db
        return
    from PySide6.QtCore import QLockFile

    lock = QLockFile(str(Path(path).resolve()) + ".facealbum.lock")
    lock.setStaleLockTime(0)
    if not lock.tryLock(0):
        raise OSError("Another Face Album job is running.")
    try:
        with closing(database_open(path, False)) as db:
            backup(db, path)
            with db:
                db.execute(
                    "CREATE TABLE IF NOT EXISTS facealbum_names(face_id INTEGER PRIMARY KEY,name TEXT NOT NULL)"
                )
                db.execute(
                    "DELETE FROM facealbum_names WHERE NOT EXISTS(SELECT 1 FROM media_faces f WHERE f.id=face_id)"
                )
                put(db, STAMP, True)
            try:
                yield db
            finally:
                db.rollback()
                with db:
                    db.execute("BEGIN IMMEDIATE")
                    sync_album(db)
    finally:
        lock.unlock()


@dataclass
class Picture:
    id: int
    path: str
    w: int
    h: int
    faces: list = field(default_factory=list)
    face_id: int = 0


@dataclass
class Group:
    id: int
    cover: int
    name: str
    count: int = 0
    named: int = 0
    members: tuple = ()
    number: int = 0

    @property
    def title(self):
        return self.name or f"Person {self.number or self.id}"


MIN_PERSON = 3   # an unnamed group of at least this many photos is listed as a person


def number_people(groups):
    """Person 1, 2, 3 … in the order the groups were found, so a number keeps its person."""
    shown = (g for g in groups if not g.name and g.id > 0 and g.count >= MIN_PERSON)
    for n, g in enumerate(sorted(shown, key=lambda g: g.id), 1):
        g.number = n


def unreliable_crops(db):
    # Bad alignments can share a strong generic embedding even across unrelated
    # objects. Estimate it only from a broad sample of unverified, weak detections.
    rows = db.execute("""SELECT id,media_id,embedding,det_score,status FROM media_faces
                         WHERE model_name=? AND length(embedding)=2048 ORDER BY id""",(MODEL,))
    sample = []
    seen = set()
    for fid,mid,blob,score,status in rows:
        if status in ("checked","clustered","scrfd") and score is not None and score < .65 and mid not in seen:
            sample.append(np.frombuffer(blob,dtype="<f4"))
            seen.add(mid)
            if len(sample)>=4096:
                break
    rows.close()
    if len(sample)<64:
        return set()
    center = np.mean(sample,axis=0)
    norm = np.linalg.norm(center)
    if not .22 <= norm <= .70:
        return set()
    center /= norm
    suspect = set()
    rows = db.execute("""SELECT id,embedding FROM media_faces WHERE model_name=?
                         AND status NOT IN ('confirmed','rejected') AND length(embedding)=2048""",(MODEL,))
    while batch := rows.fetchmany(1024):
        matrix = np.frombuffer(b"".join(row[1] for row in batch),dtype="<f4").reshape(-1,512)
        scores = np.einsum("ij,j->i",matrix,center)
        suspect.update(batch[i][0] for i in np.flatnonzero(scores>=.45))
    return suspect


def face_views(db, unreliable=None):
    rows = db.execute("""SELECT f.id, f.cluster_id, f.det_score, f.status, n.name
        FROM media_faces f LEFT JOIN facealbum_names n ON n.face_id=f.id
        WHERE f.model_name=?""", (MODEL,)).fetchall()
    if unreliable is None:
        unreliable = unreliable_crops(db)
    result = {}
    for fid,g,score,state,name in rows:
        if state == 'rejected':
            result[fid] = 'rejected'
        elif name or state == 'confirmed':
            result[fid] = 'faces'
        elif fid in unreliable or state == 'retina-only':
            result[fid] = 'uncertain'
        elif state == 'corroborated' or (score or 0) >= .78:
            result[fid] = 'faces'
        else:
            result[fid] = 'uncertain'
    return result


def display_regions(path):
    try:
        return exiv_regions(path)
    except (RuntimeError, OSError, ValueError, TypeError, AttributeError):
        # Some cameras have broken EXIF maker notes. Read XMP separately.
        import xml.etree.ElementTree as ET
        with Image.open(path) as im:
            packet = im.info.get("xmp")
            if not packet:
                return [],1
            ori = im.getexif().get(274,1)
        if len(packet)>8*1024*1024 or b"<!DOCTYPE" in packet:
            raise ValueError("Unsupported XMP packet")
        try:
            root = ET.fromstring(packet)
        except ET.ParseError as exc:
            raise ValueError("Invalid XMP packet") from exc
        def prop(node, key):
            return node.get(key) or node.findtext(key) or ""
        regions = []
        mwg = "{http://www.metadataworkinggroup.com/schemas/regions/}"
        area = "{http://ns.adobe.com/xmp/sType/Area#}"
        mp = "{http://ns.microsoft.com/photo/1.2/t/Region#}"
        for node in root.iter():
            name = prop(node,mwg+"Name").strip()
            rect = node.find(mwg+"Area")
            if name and rect is not None and prop(node,mwg+"Type") in ("","Face"):
                regions.append((name,tuple(float(prop(rect,area+k)) for k in "xywh")))
            name = prop(node,mp+"PersonDisplayName").strip()
            if name and prop(node,mp+"Rectangle"):
                x,y,w,h = map(float,prop(node,mp+"Rectangle").split(","))
                regions.append((name,(x+w/2,y+h/2,w,h)))
        return regions,ori


EXIV_LOCK = Lock()   # the metadata library keeps shared state (XMP namespaces): one photo at a time


def exiv_log(level):
    """4 keeps quiet about damaged parts the library skips (a broken GPS pointer, an unreadable maker
    note); 2 makes it refuse such a photo, which is what a rewrite of the whole file needs."""
    import pyexiv2
    pyexiv2.set_log_level(level)


def own_prefixes(data):
    """Another photo may have taught the library a different prefix for the same address (Google's
    container, for one). Put this photo's own back before writing its XMP."""
    import pyexiv2
    for prefix, uri in re.findall(rb'xmlns:([A-Za-z0-9_.-]+)="([^"]+)"', data[:262144]):
        if prefix not in (b"x", b"rdf", b"xml"):
            try:
                pyexiv2.registerNs(uri.decode("utf-8", "replace"), prefix.decode("ascii", "replace"))
            except Exception:
                pass


def prefix_clash(error):
    return "namespace prefix" in str(error).lower() or "encode xmp" in str(error).lower()


@contextmanager
def exiv(path, save=False):
    """pyexiv2 cannot open non-ANSI paths on Windows, so work on the file's bytes."""
    import pyexiv2
    data = Path(path).read_bytes()
    with EXIV_LOCK:
        exiv_log(2 if save else 4)
        if save:
            own_prefixes(data)
        with pyexiv2.ImageData(data) as image:
            yield image
            out = image.get_bytes() if save else None
    if save:
        Path(path).write_bytes(out)


def exiv_regions(path):
    import pyexiv2
    with exiv(path) as reader:
        tags = reader.read_xmp()
        regions = [(n.strip(), box) for _,n,box in existing_regions(tags)
                   if isinstance(n,str) and n.strip()]
        if not regions:
            return [],1
        with Image.open(path) as image:
            ori = int(image.getexif().get(274,1))
        return regions,ori if 1 <= ori <= 8 else 1


def read_display_names(album, stop=lambda:False):
    # Display-only index. Recognition, grouping and write-conflict checks never use it.
    from contextlib import nullcontext
    lock = getattr(album, "writer", None) or nullcontext()
    with closing(database_open(album, False)) as db:
        todo = db.execute("""SELECT m.id,m.path,m.width,m.height,m.file_size,m.mtime
            FROM media_items m LEFT JOIN display_files d ON d.mid=m.id
            WHERE (d.mid IS NULL OR m.path!=d.path OR m.file_size!=d.size OR m.mtime!=d.modified)
              AND EXISTS(SELECT 1 FROM media_faces WHERE media_id=m.id)""").fetchall()
        skip = skip_roots(db)
        todo = [row for row in todo if not is_hidden(row[1], skip)]
        failures = 0
        if True:
            for i,row in enumerate(todo):
                if stop():
                    break
                mid,path,w,h,size,mtime = row
                labelled, seen = [], False
                try:
                    p = Path(path)
                    if not same_file(row,p.stat()):
                        continue
                    regions,ori = display_regions(p)
                    if regions:
                        faces = [(fid,raw_box(json.loads(box),w,h,ori)) for fid,box in
                                 db.execute("SELECT id,bbox_json FROM media_faces WHERE media_id=?",(mid,))]
                        labels = defaultdict(set)
                        for name,area in regions:
                            matches = [fid for fid,b in faces if overlap(b,area)>=.45]
                            if len(matches)==1:
                                labels[matches[0]].add(name)
                        labelled = [(fid,mid,next(iter(values))) for fid,values in labels.items() if len(values)==1]
                    seen = True
                except (ValueError,TypeError,OSError,RuntimeError,AttributeError,OverflowError):
                    failures += 1
                with lock, db:
                    db.execute("DELETE FROM display_names WHERE mid=?",(mid,))
                    db.executemany("INSERT OR REPLACE INTO display_names VALUES(?,?,?)",labelled)
                    if seen:
                        db.execute("INSERT OR REPLACE INTO display_files VALUES(?,?,?,?)",(mid,path,size,mtime))
        return failures


def display_map(db):
    labels = dict(db.execute("""SELECT d.fid,d.name FROM display_names d
        JOIN media_faces f ON f.id=d.fid AND f.media_id=d.mid"""))
    labels.update(name_map(db))
    for fid in get_setting(db, "names.removed", []):
        labels.pop(fid, None)   # taken out of that person by the user
    return labels


def combine_people(photos, groups, separated=()):
    # A presentation layer only. Keep every original cluster and face id in SQLite.
    import unicodedata
    by_name, aliases, members = {}, {}, defaultdict(list)
    people = []
    # Real groups first, so a name's owner is never a lone ungrouped face (negative id).
    for g in sorted(groups,key=lambda g:g.id<=0):
        key = unicodedata.normalize("NFC"," ".join(g.name.split())).casefold()
        if g.id in separated:
            g.name = ""
            key = ""
        owner = by_name.setdefault(key,g) if key and " / " not in key else g
        if owner is g:
            people.append(g)
        else:
            owner.named += g.named
        aliases[g.id] = owner.id
        members[owner.id].append(g.id)
    counts = defaultdict(int)
    for p in photos:
        p.faces = [(fid,aliases.get(gid,gid),box,name) for fid,gid,box,name in p.faces]
        for gid in {f[1] for f in p.faces}:
            counts[gid] += 1
    for g in people:
        g.count = counts[g.id]
        g.members = tuple(members[g.id])
    return sorted(people,key=lambda g:(-g.count,g.id)),aliases


def album_rows(db, views=None, mode="faces"):
    saved = get_setting(db, KEY, {}).get("clusters", [])
    covers = {item["id"]: item.get("thumbnail_face_id") for item in saved}
    labels = display_map(db)
    photos = {}
    groups = {}
    names = defaultdict(set)
    quality = {}
    skip, hide = skip_roots(db), set()
    for mid, path, w, h, fid, gid, box, score in db.execute(
        """
        SELECT m.id,m.path,m.width,m.height,f.id,f.cluster_id,f.bbox_json,f.quality_score
        FROM media_items m JOIN media_faces f ON m.id=f.media_id
        WHERE f.model_name=? AND m.media_type='image' ORDER BY m.id,f.id""",
        (MODEL,),
    ):
        if views is not None and views.get(fid) != mode:
            continue
        if mid in hide:
            continue
        photo = photos.get(mid)
        if photo is None:
            if is_hidden(path, skip):
                hide.add(mid)
                continue
            photo = photos[mid] = Picture(mid, path, w, h)
        gid = gid if gid is not None else -fid
        group = groups.get(gid)
        if group is None:
            if views is not None and views.get(covers.get(gid)) != mode:
                covers.pop(gid, None)
            group = groups[gid] = Group(gid, covers.get(gid) or fid, "")
        if not covers.get(gid) and (score or 0) > quality.get(gid, -1):
            quality[gid] = score or 0
            group.cover = fid
        if not any(x[1] == gid for x in photo.faces):
            group.count += 1
        if fid in labels:
            names[gid].add(labels[fid])
            group.named += 1
        photo.faces.append((fid, gid, box, labels.get(fid, "")))
    for gid, values in names.items():
        groups[gid].name = " / ".join(sorted(values))
    return list(photos.values()), sorted(groups.values(), key=lambda g: (-g.count, g.id))


@dataclass
class Report:
    done: int = 0
    skipped: int = 0
    errors: list = field(default_factory=list)
    stopped: bool = False
    provider: str = ""
    matched: int = 0
    renamed: dict = field(default_factory=dict)   # old face key -> new face key, after a move

    def error(self, path, exc):
        self.errors.append(f"{path} - {exc}")


def same_file(row, st):
    return (
        row["file_size"] is not None
        and row["mtime"] is not None
        and st.st_size == row["file_size"]
        and abs(st.st_mtime - row["mtime"]) < 0.00001
    )


def check_source(row):
    p = Path(row["path"])
    if not p.is_absolute() or p.suffix.lower() not in TYPES or p.is_symlink() or not p.is_file():
        raise OSError("Missing or unsupported original")
    st = p.stat()
    if not same_file(row, st):
        raise OSError("Original changed. Refresh the folder first.")
    return p, st


def review_paths(db, gid, members=()):
    """Find ambiguous, low-confidence and outlying faces before writing a group name."""
    import numpy as np

    if gid is None or gid < 0:
        return set()
    members = members or (gid,)
    rows = list(
        db.execute(
            f"""SELECT m.path,f.embedding,f.det_score,f.bbox_json
                           FROM media_faces f JOIN media_items m ON f.media_id=m.id
                           WHERE f.cluster_id IN ({",".join("?" for _ in members)}) AND f.model_name=?""",
            (*members, MODEL),
        )
    )
    if len(rows) < 2:
        return set()
    seen = set()
    flagged = set()
    paths = []
    vectors = []
    for path, blob, score, box in rows:
        if path in seen or not blob or len(blob) != 2048:
            flagged.add(path)
            continue
        seen.add(path)
        v = np.frombuffer(blob, dtype="<f4")
        norm = np.linalg.norm(v)
        if not np.isfinite(norm) or norm < 1e-6:
            flagged.add(path)
            continue
        try:
            x, y, u, b = json.loads(box)
            if min(u - x, b - y) < 32 or (score or 0) < 0.56:
                flagged.add(path)
        except Exception:
            flagged.add(path)
        vectors.append(v / norm)
        paths.append(path)
    if len(vectors) > 1:
        mat = np.stack(vectors)
        # Compare each member to the rest of the group, excluding its own contribution.
        others = mat.sum(axis=0) - mat
        scores = np.einsum("ij,ij->i", others, mat) / np.maximum(1e-7, np.linalg.norm(others, axis=1))
        flagged.update(path for path, s in zip(paths, scores) if s < 0.48)
    return flagged

# Write MWG XMP regions in the image's unrotated coordinate system.

















ROOT = "Xmp.mwg-rs.Regions"
DIMS = ROOT + "/mwg-rs:AppliedToDimensions"
LIST = ROOT + "/mwg-rs:RegionList"
MP = "Xmp.MP.RegionInfo/MPRI:Regions"
STRUCT = 'type="Struct"'
BAG = 'type="Bag"'


def raw_box(box, width, height, orientation):
    """Upright bounding box in pixels -> raw normalized center x, y, width, height."""
    x1, y1, x2, y2 = map(float, box)
    if not all(math.isfinite(x) for x in (x1, y1, x2, y2)) or min(width, height) <= 0:
        raise ValueError("Invalid face coordinates")

    def point(x, y):
        x, y = min(1, max(0, x / width)), min(1, max(0, y / height))
        return {
            1: (x, y),
            2: (1 - x, y),
            3: (1 - x, 1 - y),
            4: (x, 1 - y),
            5: (y, x),
            6: (y, 1 - x),
            7: (1 - y, 1 - x),
            8: (1 - y, x),
        }[orientation]

    a, b = point(x1, y1)
    c, d = point(x2, y2)
    w, h = abs(a - c), abs(b - d)
    if not w or not h or (w == 1 and h == 1):
        raise ValueError("Invalid or full-frame face rectangle")
    return (a + c) / 2, (b + d) / 2, w, h


def overlap(a, b):
    x, y, w, h = a
    X, Y, W, H = b
    width = max(0, min(x + w / 2, X + W / 2) - max(x - w / 2, X - W / 2))
    height = max(0, min(y + h / 2, Y + H / 2) - max(y - h / 2, Y - H / 2))
    inter = width * height
    return inter / max(1e-9, w * h + W * H - inter)


def indexes(tags, base):
    pattern = re.compile(re.escape(base) + r"\[(\d+)\]")
    return sorted({int(m.group(1)) for key in tags if (m := pattern.match(key))})


def existing_regions(tags):
    for i in indexes(tags, LIST):
        key = f"{LIST}[{i}]"
        if tags.get(key + "/mwg-rs:Type", "Face") != "Face":
            continue
        try:
            area = tuple(float(tags[key + "/mwg-rs:Area/stArea:" + c]) for c in "xywh")
        except (ValueError, TypeError, KeyError):
            continue
        yield key + "/mwg-rs:Name", tags.get(key + "/mwg-rs:Name", ""), area
    for i in indexes(tags, MP):
        key = f"{MP}[{i}]"
        try:
            x, y, w, h = map(float, tags[key + "/MPReg:Rectangle"].split(","))
        except (ValueError, KeyError, AttributeError):
            continue
        yield (
            key + "/MPReg:PersonDisplayName",
            tags.get(key + "/MPReg:PersonDisplayName", ""),
            (x + w / 2, y + h / 2, w, h),
        )


def existing_name(tags, area):
    found = {n for _, n, b in existing_regions(tags) if n and overlap(area, b) >= 0.50}
    return next(iter(found)) if len(found) == 1 else ""


def region_updates(tags, name, previous, area, size, replace_conflicts=False):
    """Change a matching label or append a new face, leaving other regions intact."""
    changes = {}
    matches = [(k, n) for k, n, b in existing_regions(tags) if overlap(area, b) >= 0.45]
    if not replace_conflicts and any(n and n not in {name, previous} for k, n in matches):
        raise ValueError("Conflicting existing face name")
    if any(sum(k.startswith(prefix) for k, n in matches) > 1 for prefix in (LIST, MP)):
        raise ValueError("Multiple overlapping XMP regions")
    for k, n in matches:
        if n != name:
            changes[k] = name
    ids = indexes(tags, LIST)
    if ids and ids != list(range(1, max(ids) + 1)):
        raise ValueError("Incomplete XMP region list")
    if not any(k.startswith(LIST) for k, n in matches):
        since = f"{LIST}[{max(ids, default=0) + 1}]"
        for key, val in (
            (ROOT, STRUCT),
            (DIMS, STRUCT),
            (DIMS + "/stDim:w", str(size[0])),
            (DIMS + "/stDim:h", str(size[1])),
            (DIMS + "/stDim:unit", "pixel"),
            (LIST, BAG),
        ):
            if key not in tags:
                changes[key] = val
        changes.update(
            {
                since: STRUCT,
                since + "/mwg-rs:Name": name,
                since + "/mwg-rs:Type": "Face",
                since + "/mwg-rs:Area": STRUCT,
                since + "/mwg-rs:Area/stArea:unit": "normalized",
            }
        )
        for c, val in zip("xywh", area):
            changes[since + "/mwg-rs:Area/stArea:" + c] = f"{val:.9f}"
    return changes


def image_fingerprint(path):
    with Image.open(path) as image:
        if getattr(image, "n_frames", 1) != 1:
            raise ValueError("Multi-frame image. Metadata write skipped")
        orientation = int(image.getexif().get(274, 1)) or 1  # 0 means "not set"
        if orientation not in range(1, 9):
            raise ValueError("Unsupported EXIF orientation")
        pixels = hashlib.sha256()
        for y in range(0, image.height, 512):
            pixels.update(image.crop((0, y, image.width, min(image.height, y + 512))).tobytes())
        return (
            image.size,
            orientation,
            image.mode,
            pixels.digest(),
            image.info.get("icc_profile"),
            image.getpalette(),
        )


def every_frame(path):
    """Fingerprint of all pictures in a file; phone cameras often store a second one inside a JPEG."""
    seen = []
    with Image.open(path) as image:
        for n in range(getattr(image, "n_frames", 1)):
            image.seek(n)
            seen.append((image.size, image.mode, int(image.getexif().get(274, 1)),
                         hashlib.sha256(image.tobytes()).digest(), image.info.get("icc_profile")))
    return seen


JPEG_SUFFIXES = {".jpg", ".jpeg", ".jpe", ".jfif"}


def jpeg_head(path):
    """A JPEG's bytes up to its picture data, closed with an end marker. Metadata lives there, so the
    rest of a multi-megabyte photo need not be read. None when the file is not a plain JPEG."""
    with open(path, "rb") as f:
        buf = f.read(65540)
        if buf[:2] != b"\xff\xd8":
            return None
        pos = 2
        while True:
            while pos + 4 > len(buf):
                more = f.read(65536)
                if not more:
                    return None
                buf += more
            if buf[pos] != 0xFF:
                return None
            kind = buf[pos + 1]
            if kind == 0xFF:
                pos += 1
            elif kind == 0xDA:
                return buf[:pos] + b"\xff\xd9"
            elif kind in (0xD8, 0x01) or 0xD0 <= kind <= 0xD7:
                pos += 2
            else:
                end = pos + 2 + struct.unpack(">H", buf[pos + 2:pos + 4])[0]
                while end > len(buf):
                    more = f.read(max(65536, end - len(buf)))
                    if not more:
                        return None
                    buf += more
                pos = end


XMP_HEAD = b"http://ns.adobe.com/xap/1.0/\0"


def jpeg_segments(data):
    """[(marker, start, end)] of a JPEG's header segments, up to the picture data."""
    found, pos = [], 2
    while pos + 4 <= len(data) and data[pos] == 0xFF:
        kind = data[pos + 1]
        if kind == 0xDA:
            break
        if kind == 0xFF:
            pos += 1
        elif kind in (0xD8, 0x01) or 0xD0 <= kind <= 0xD7:
            pos += 2
        else:
            end = pos + 2 + struct.unpack(">H", data[pos + 2:pos + 4])[0]
            found.append((kind, pos, end))
            pos = end
    return found


def splice_xmp(original, rewritten):
    """The original JPEG with only its XMP block replaced by the one in `rewritten`, so every other
    byte and the order of the segments stay exactly as they were. None when that is not possible."""
    def xmp_blocks(data):
        return [(a, b) for kind, a, b in jpeg_segments(data) if kind == 0xE1 and data[a + 4:a + 4 + len(XMP_HEAD)] == XMP_HEAD]
    old, new = xmp_blocks(original), xmp_blocks(rewritten)
    if len(old) != 1 or len(new) > 1:
        return None
    block = rewritten[new[0][0]:new[0][1]] if new else b""
    return original[:old[0][0]] + block + original[old[0][1]:]


def read_tags(path):
    """(xmp, iptc, exif) of a photo, reading only the top of a JPEG."""
    import pyexiv2
    data = jpeg_head(path) if Path(path).suffix.lower() in JPEG_SUFFIXES else None
    if data is None:
        data = Path(path).read_bytes()
    with EXIV_LOCK:
        exiv_log(4)
        with pyexiv2.ImageData(data) as image:
            return image.read_xmp(), image.read_iptc(), image.read_exif()


def jpeg_picture(path):
    """Fingerprint of a JPEG's picture: its size, orientation and every byte except the editable
    metadata (Exif/XMP, IPTC, comments). None for other formats."""
    if Path(path).suffix.lower() not in JPEG_SUFFIXES:
        return None
    data = Path(path).read_bytes()
    if data[:2] != b"\xff\xd8":
        return None
    digest, pos, mpf, late = hashlib.sha256(), 2, False, False
    while pos + 4 <= len(data):
        if data[pos] != 0xFF:
            return None
        kind = data[pos + 1]
        if kind == 0xFF:
            pos += 1
        elif kind == 0xDA:
            digest.update(data[pos:])
            break
        elif kind in (0xD8, 0x01) or 0xD0 <= kind <= 0xD7:
            digest.update(data[pos:pos + 2])
            pos += 2
        else:
            end = pos + 2 + struct.unpack(">H", data[pos + 2:pos + 4])[0]
            if kind == 0xE2 and data[pos + 4:pos + 8] == b"MPF\0":
                mpf = True    # a second picture is stored inside; its offsets count from here
            if kind in (0xE1, 0xED, 0xFE):
                late = late or mpf   # metadata after the offsets would move them
            else:
                digest.update(data[pos:end])
            pos = end
    else:
        return None
    if late:
        return None
    with Image.open(path) as image:
        return image.size, image.mode, int(image.getexif().get(274, 1)), digest.digest()


def ensure_unchanged(p, st):
    cur = p.stat()
    if (cur.st_size, cur.st_mtime_ns, cur.st_ino) != (st.st_size, st.st_mtime_ns, st.st_ino):
        raise OSError("File changed while processing")


def empty_xmp(packet):
    # Permit only an empty XMP/RDF envelope. Unknown properties must survive.
    import xml.etree.ElementTree as ET
    if len(packet)>1024*1024 or "<!" in packet:
        return False
    try:
        root = ET.fromstring(packet)
    except (ET.ParseError, ValueError):
        return False
    x = "{adobe:ns:meta/}"
    rdf = "{http://www.w3.org/1999/02/22-rdf-syntax-ns#}"
    if any((e.text or "").strip() or (e.tail or "").strip() for e in root.iter()):
        return False
    if root.tag == x+"xmpmeta":
        if set(root.attrib)-{x+"xmptk"} or len(root)!=1:
            return False
        root = root[0]
    if root.tag != rdf+"RDF" or root.attrib:
        return False
    return all(e.tag==rdf+"Description" and len(e)==0 and
               (not e.attrib or e.attrib=={rdf+"about":""}) for e in root)


@contextmanager
def embed_name(p, st, media, face, name, previous, replace_conflicts=False):
    import pyexiv2

    if p.suffix.lower() not in EMBED:
        raise ValueError("Embedded XMP requires JPEG, PNG, WebP or TIFF")
    if st.st_nlink > 1:
        raise ValueError("Hard-linked photo. Metadata write skipped")
    if not name.strip() or len(name) > 160 or any(ord(c) < 32 or c in "/\\" for c in name):
        raise ValueError("Use a name without slashes or control characters")
    before = image_fingerprint(p)
    (w, h), ori = before[:2]
    upright = (h, w) if ori >= 5 else (w, h)
    if upright != (media["width"], media["height"]):
        raise ValueError("Image dimensions changed. Refresh this photo first.")
    area = raw_box(json.loads(face["bbox_json"]), *upright, ori)
    with exiv(p) as reader:
        tags = reader.read_xmp()
        packet = reader.read_raw_xmp()
        if packet.strip() and not tags and not empty_xmp(packet):
            raise ValueError("Skipped to preserve unreadable XMP metadata. Original unchanged.")
        iptc = reader.read_iptc()
        exif = reader.read_exif()
    changes = region_updates(tags, name, previous, area, (w, h), replace_conflicts)
    if not changes:
        ensure_unchanged(p, st)
        yield
        return
    with NamedTemporaryFile(prefix=".facealbum-", suffix=p.suffix, dir=p.parent, delete=False) as f:
        tmp = Path(f.name)
    undo = tmp.with_suffix(".undo")
    installed = False
    undo_created = False
    try:
        shutil.copy2(p, tmp)
        with exiv(tmp, save=True) as writer:
            writer.modify_xmp(changes)
        with exiv(tmp) as check:
            data = check.read_xmp()
            if (
                any(data.get(k) != v for k, v in {**tags, **changes}.items())
                or existing_name(data, area) != name
            ):
                raise OSError("XMP verification failed")
            if check.read_iptc() != iptc:
                raise OSError("IPTC verification failed")
            after_exif = check.read_exif()
            offsets = {
                "ExifTag",
                "GPSTag",
                "InteroperabilityTag",
                "JPEGInterchangeFormat",
                "StripOffsets",
                "TileOffsets",
                "XMLPacket",
                "SubIFDs",
            }
            if any(after_exif.get(k) != v for k, v in exif.items() if k.split(".")[-1] not in offsets):
                raise OSError("EXIF verification failed")
        if image_fingerprint(tmp) != before:
            raise OSError("Pixel, color or orientation verification failed")
        with tmp.open("rb+") as handle:
            os.fsync(handle.fileno())
        ensure_unchanged(p, st)
        try:
            os.link(p, undo)
            undo_created = True
        except OSError:
            with p.open("rb") as src, undo.open("xb") as dst:
                undo_created = True
                shutil.copyfileobj(src, dst)
            shutil.copystat(p, undo)
        ensure_unchanged(p, st)
        os.replace(tmp, p)
        installed = True
        try:
            yield
        except BaseException:
            os.replace(undo, p)
            raise
        else:
            undo.unlink(missing_ok=True)
    finally:
        tmp.unlink(missing_ok=True)
        if not installed and undo_created:
            undo.unlink(missing_ok=True)

# Batch actions shared by the standalone app and the Studio album table.














# Everything a photo file says about who is in it.
FACE_TREES = ("Xmp.mwg-rs.Regions", "Xmp.MP.RegionInfo", "Xmp.Iptc4xmpExt.PersonInImage", "Xmp.apple-fi.")
KEYWORD_LISTS = ("Xmp.dc.subject", "Xmp.digiKam.TagsList", "Xmp.lr.hierarchicalSubject",
                 "Xmp.MicrosoftPhoto.LastKeywordXMP", "Xmp.MicrosoftPhoto.LastKeywordIPTC",
                 "Xmp.mediapro.CatalogSets", "Iptc.Application2.Keywords")


def face_data_changes(xmp, iptc, exif, names):
    """What to change to take the people out of one photo: ({xmp}, {iptc}, {exif}, {old values})."""
    changes, old = ({}, {}, {}), {}
    people = {n.casefold() for n in names}
    for key, value in xmp.items():
        if key.startswith(FACE_TREES):
            changes[0][key] = None
            old[key] = value
            if key.endswith(("/mwg-rs:Name", "/MPReg:PersonDisplayName", "PersonInImage")):
                found = value if isinstance(value, list) else [value]
                people.update(str(n).strip().casefold() for n in found if str(n).strip())

    # A "People/Anna" tag also marks a plain "Anna" keyword in the same photo.
    for key in KEYWORD_LISTS:
        for tags in (xmp, iptc):
            values = tags.get(key, [])
            for word in values if isinstance(values, list) else [values]:
                parts = [x.strip().casefold() for x in re.split(r"[/|]", str(word)) if x.strip()]
                if len(parts) > 1 and parts[0] == "people":
                    people.add(parts[-1])

    def about_a_person(word):
        parts = [x.strip().casefold() for x in re.split(r"[/|]", str(word)) if x.strip()]
        return bool(parts) and (parts[-1] in people or (len(parts) > 1 and parts[0] == "people"))

    for tags, into in ((xmp, changes[0]), (iptc, changes[1])):
        for key in KEYWORD_LISTS:
            if key not in tags:
                continue
            words = tags[key] if isinstance(tags[key], list) else [tags[key]]
            keep = [w for w in words if not about_a_person(w)]
            if len(keep) != len(words):
                into[key] = keep or None
                old[key] = tags[key]
    packed = exif.get("Exif.Image.XPKeywords")
    if packed:
        try:
            text = bytes(int(x) for x in packed.split()).decode("utf-16-le").rstrip("\0")
        except (ValueError, UnicodeError):
            text = ""
        words = [w for w in text.split(";") if w]
        keep = [w for w in words if not about_a_person(w)]
        if len(keep) != len(words):
            joined = (";".join(keep) + "\0").encode("utf-16-le")
            changes[2]["Exif.Image.XPKeywords"] = " ".join(map(str, joined)) if keep else None
            old["Exif.Image.XPKeywords"] = packed
    return changes + (old,)


def erase_file_faces(p, names, log):
    """Rewrite one photo without its people. The picture itself must come out identical."""
    st = p.stat()
    xmp, iptc, exif = read_tags(p)
    xmp_new, iptc_new, exif_new, old = face_data_changes(xmp, iptc, exif, names)
    if not old:
        return False
    if st.st_nlink > 1:
        raise ValueError("Hard-linked photo. Left unchanged")
    before = jpeg_picture(p)
    with NamedTemporaryFile(prefix=".facealbum-", suffix=p.suffix, dir=p.parent, delete=False) as f:
        tmp = Path(f.name)
    try:
        spliced = None
        if xmp_new and not iptc_new and not exif_new and p.suffix.lower() in JPEG_SUFFIXES:
            # Only the XMP block is replaced: the library would also reorder other segments, which
            # breaks the second picture some phones store inside a JPEG.
            import pyexiv2
            original = p.read_bytes()
            with EXIV_LOCK:
                exiv_log(4)
                for attempt in (0, 1):
                    try:
                        with pyexiv2.ImageData(original) as image:
                            image.modify_xmp(xmp_new)
                            rewritten = image.get_bytes()
                        with pyexiv2.ImageData(rewritten) as image:
                            kept = [k for k in image.read_xmp() if k in xmp_new and xmp_new[k] is None]
                        if kept:
                            raise OSError("namespace prefix: the library kept the face data")
                        break
                    except Exception as error:
                        if attempt or not prefix_clash(error):
                            raise
                        own_prefixes(original)
            spliced = splice_xmp(original, rewritten)
        if spliced is not None:
            tmp.write_bytes(spliced)
            shutil.copystat(p, tmp)
        else:
            shutil.copy2(p, tmp)
            with exiv(tmp, save=True) as writer:
                if xmp_new:
                    writer.modify_xmp(xmp_new)
                if iptc_new:
                    writer.modify_iptc(iptc_new)
                if exif_new:
                    writer.modify_exif(exif_new)
        with exiv(tmp) as check:
            left = face_data_changes(check.read_xmp(), check.read_iptc(), check.read_exif(), names)[3]
        if left:
            raise OSError("Some face data would stay. Left unchanged")
        if before is None or jpeg_picture(tmp) != before:
            # Not a JPEG, or the quick check differs: compare the decoded pictures, as before.
            if every_frame(tmp) != every_frame(p):
                raise OSError("Picture would change. Left unchanged")
        ensure_unchanged(p, st)
        # Written first, so the old values survive whatever happens next.
        log.write(json.dumps({"path": str(p), "removed": old}, ensure_ascii=False) + "\n")
        log.flush()
        os.replace(tmp, p)
        os.utime(p, ns=(st.st_atime_ns, st.st_mtime_ns))
    finally:
        tmp.unlink(missing_ok=True)
    return True


def reset_people(album):
    """Forget every face, name and decision. Photos, folders, albums and stars stay. Returns the names."""
    with writing(album) as db:
        names = set(get_setting(db, "erase.names", []))
        names.update(display_map(db).values())
        names.update(str(n) for n in get_setting(db, "local.contacts", {}).values())
        names = sorted(n.strip() for n in names if n and n.strip())
        if db.execute("SELECT 1 FROM media_faces LIMIT 1").fetchone():
            copy = Path(album.location).with_name(f"album-before-erase-{datetime.now():%Y%m%d-%H%M%S}.sqlite3")
            with closing(sqlite3.connect(copy)) as other:
                db.backup(other)
        with db:
            for table in ("scan_done", "facealbum_names", "media_faces", "media_analysis",
                          "display_names", "display_files"):
                db.execute("DELETE FROM " + table)
            db.execute("DELETE FROM app_settings WHERE key LIKE 'ignore.%' OR key IN ('face.undo',"
                       "'review.accepted','people.covers','local.contacts','separated','similar.undo',"
                       "'similar.dismissed','ignored.tiles','ignored.not','names.removed','scan.pending')")
            put(db, "erase.names", names)   # kept, so a stopped run can be run again
    return names


def erase_face_data(album, progress=lambda *args: None, stop=lambda: False):
    """Start from scratch: empty the album's people, then take them out of every photo in its folders,
    scanned or not."""
    report = Report()
    progress(0, 0, "Clearing people")
    names = reset_people(album)
    with closing(database_open(album)) as db:
        roots = get_setting(db, "album.directories", [])
        skip_erase = skip_roots(db)
        # Photos already in the album are erased only if their folder is checked in the folder manager.
        known = {keypath(path): (mid, path) for mid, path in
                 db.execute("SELECT id,path FROM media_items WHERE media_type='image'")
                 if not is_hidden(path, skip_erase)}
    photos = dict(known)
    progress(0, 0, "Finding photos")
    for n, p in enumerate(photo_paths(roots, report, stop, skip_erase), 1):
        photos.setdefault(keypath(p), (None, str(p)))
        if not n % 1000:
            progress(0, 0, f"Finding photos {n:,}")
    photos = list(photos.values())
    saved = Path(album.location).with_name(f"erased-face-data-{datetime.now():%Y%m%d-%H%M%S}.jsonl")
    lock = Lock()

    class Journal:
        def write(self, text):
            with lock:
                log.write(text)

        def flush(self):
            with lock:
                log.flush()

    def work(item):
        mid, path = item
        if stop():
            return None
        p = Path(path)
        if p.suffix.lower() not in EMBED or p.is_symlink() or not p.is_file():
            return None
        try:
            if erase_file_faces(p, names, journal):
                return mid, p, p.stat(), None
        except Exception as error:
            return None, p, None, f"{path}: {error}"
        return None

    with saved.open("a", encoding="utf-8") as log:
        journal = Journal()
        workers = max(4, min(12, (os.cpu_count() or 8)))
        batch = 600
        with ThreadPoolExecutor(workers) as pool:
            for start in range(0, len(photos), batch):
                if stop():
                    report.stopped = True
                    break
                progress(start, len(photos), f"Erasing face data {start:,}/{len(photos):,}")
                changed = []
                for found in pool.map(work, photos[start:start + batch]):
                    if found is None:
                        continue
                    mid, p, new, error = found
                    if error:
                        report.errors.append(error)
                        continue
                    report.done += 1
                    if mid is not None:
                        changed.append((new.st_mtime, new.st_size, mid))
                if changed:
                    with writing(album) as db, db:
                        db.executemany("UPDATE media_items SET mtime=?,file_size=?,sha256=NULL WHERE id=?", changed)
        if stop():
            report.stopped = True
    return report


def recycle(p):
    if sys.platform != "win32":
        from send2trash import send2trash

        send2trash(str(p))
    else:
        # Require the modern Shell API. Veto the operation if Shell won't recycle.
        import ctypes

        import pythoncom
        from send2trash.win.IFileOperationProgressSink import FileOperationProgressSink
        from win32com.server.exception import COMException
        from win32com.shell import shell

        if ctypes.windll.kernel32.GetDriveTypeW(str(p.anchor)) != 3:
            raise OSError("Recycle Bin is limited to local fixed drives")

        class RecycleSink(FileOperationProgressSink):
            def PreDeleteItem(self, flags, item):
                if not (flags & 0x80):  # TSF_DELETE_RECYCLE_IF_POSSIBLE
                    raise COMException(desc="Recycling unavailable", scode=-2147467260)
                return 0

            def PostDeleteItem(self, flags, item, hr_delete, newly_created):
                return 0

        pythoncom.CoInitialize()
        try:
            op = pythoncom.CoCreateInstance(
                shell.CLSID_FileOperation, None, pythoncom.CLSCTX_ALL, shell.IID_IFileOperation
            )
            sink = pythoncom.WrapObject(RecycleSink(), shell.IID_IFileOperationProgressSink)
            item = shell.SHCreateItemFromParsingName(str(p), None, shell.IID_IShellItem)
            # FOFX_RECYCLEONDELETE, ADDUNDORECORD, EARLYFAILURE, SILENT, NOCONFIRMATION, NOERRORUI.
            op.SetOperationFlags(0x00080000 | 0x20000000 | 0x00100000 | 0x0004 | 0x0010 | 0x0400)
            op.DeleteItem(item, sink)
            result = op.PerformOperations()
            if result or op.GetAnyOperationsAborted():
                raise OSError("Windows declined to recycle the file")
            del op, sink, item
        finally:
            pythoncom.CoUninitialize()
    if p.exists():
        raise OSError("File was not recycled")


def digest(p):
    sha = hashlib.sha256()
    with p.open("rb") as f:
        for block in iter(lambda: f.read(2**20), b""):
            sha.update(block)
    return sha.digest()


def exclusive_copy(p, dest, st):
    with dest.open("xb") as out:
        try:
            with p.open("rb") as src:
                shutil.copyfileobj(src, out, 2**20)
            out.flush()
            os.fsync(out.fileno())
        except BaseException:
            out.close()
            dest.unlink(missing_ok=True)
            raise
    try:
        shutil.copystat(p, dest)
        if digest(p) != digest(dest):
            raise OSError("Copy verification failed")
        ensure_unchanged(p, st)
    except BaseException:
        dest.unlink(missing_ok=True)
        raise


def select_target(p, folder, reserved, move):
    if not folder or not Path(folder).is_dir():
        raise ValueError("Destination folder unavailable")
    folder = Path(folder).resolve()
    if move and folder.samefile(p.parent):
        raise ValueError("Already in this folder")
    dest = folder / p.name
    i = 2
    while keypath(dest) in reserved or os.path.lexists(dest):
        dest = folder / f"{p.stem} ({i}){p.suffix}"
        i += 1
    return dest


@contextmanager
def transferred(p, dest, st, move):
    # Windows rename is exclusive. Otherwise copy with O_EXCL and verify before retiring the source.
    if move and os.name == "nt" and st.st_dev == dest.parent.stat().st_dev:
        ensure_unchanged(p, st)
        os.rename(p, dest)
        try:
            yield
        except BaseException:
            os.rename(dest, p)
            raise
        return
    exclusive_copy(p, dest, st)
    dst_stat = dest.stat()
    try:
        yield
    except BaseException:
        ensure_unchanged(dest, dst_stat)
        dest.unlink()
        raise
    if move:
        # The verified target and its database record are durable before source removal.
        ensure_unchanged(p, st)
        ensure_unchanged(dest, dst_stat)
        p.unlink()


def remove_rows(db, mid, studio=True):
    db.execute(
        "DELETE FROM facealbum_names WHERE face_id IN (SELECT id FROM media_faces WHERE media_id=?)", (mid,)
    )
    if studio:
        db.execute(
            "UPDATE clusters SET cover_media_face_id=NULL WHERE cover_media_face_id IN (SELECT id FROM media_faces WHERE media_id=?)",
            (mid,),
        )
    db.execute("DELETE FROM media_faces WHERE media_id=?", (mid,))
    db.execute("DELETE FROM media_analysis WHERE media_id=?", (mid,))
    db.execute("DELETE FROM media_items WHERE id=?", (mid,))


def insert_clone(db, table, row, **changes):
    cols = [k for k in row.keys() if k != "id"]
    cols_sql = ",".join('"' + k.replace('"', '""') + '"' for k in cols)
    vals = [changes.get(k, row[k]) for k in cols]
    return db.execute(
        f"INSERT INTO {table}({cols_sql}) VALUES({','.join('?' for _ in cols)})", vals
    ).lastrowid


def clone_rows(db, row, dest):
    st = dest.stat()
    new = insert_clone(
        db, "media_items", row, path=str(dest), mtime=st.st_mtime, file_size=st.st_size, created_at=now()
    )
    db.execute(
        "INSERT INTO media_analysis SELECT ?, model_name, processed_at FROM media_analysis WHERE media_id=?",
        (new, row["id"]),
    )
    for face in db.execute("SELECT * FROM media_faces WHERE media_id=?", (row["id"],)).fetchall():
        fid = insert_clone(db, "media_faces", face, media_id=new)
        db.execute(
            "INSERT INTO facealbum_names SELECT ?,name FROM facealbum_names WHERE face_id=?",
            (fid, face["id"]),
        )


def one_face(db, mid, gid, fid):
    if fid is not None or (gid is not None and gid < 0):
        rows = db.execute(
            "SELECT * FROM media_faces WHERE media_id=? AND model_name=? AND id=?",
            (mid, MODEL, fid if fid is not None else -gid),
        ).fetchall()
    else:
        rows = db.execute(
            "SELECT * FROM media_faces WHERE media_id=? AND model_name=? AND cluster_id=?",
            (mid, MODEL, gid),
        ).fetchall()
    if len(rows) > 1:
        raise ValueError("Multiple candidate faces. Right-click the photo and choose a face")
    if not rows:
        raise ValueError("This face is no longer in the group")
    return rows[0]


def move_face_keys(db, mid, old, new):
    """Ignored faces are remembered by photo path and face box: carry them to the new path."""
    swap = {str((old, box)): str((new, box))
            for box, in db.execute("SELECT bbox_json FROM media_faces WHERE media_id=?", (mid,))}
    for name in ("ignored.tiles", "ignored.not"):
        put(db, name, sorted(swap.get(key, key) for key in get_setting(db, name, [])))
    return swap


def photos_job(
    path,
    action,
    paths,
    *,
    folder=None,
    gid=None,
    fid=None,
    targets=None,
    name="",
    replace_conflicts=False,
    progress=lambda *args: None,
    stop=lambda: False,
    trash=recycle,
):
    if action not in {"copy", "move", "recycle", "tag", "split"}:
        raise ValueError("Unknown operation")
    report = Report()
    paths = list(dict.fromkeys(map(str, paths)))
    if not paths:
        return report
    with writing(path) as db:
        reserved = (
            {keypath(r[0]) for r in db.execute("SELECT path FROM media_items")}
            if action in {"move", "copy"}
            else set()
        )
        split_id = db.execute(
            "SELECT coalesce(max(cluster_id),0)+1 FROM media_faces WHERE model_name=?", (MODEL,)
        ).fetchone()[0]
        for pos, orig in enumerate(paths, 1):
            if stop():
                report.stopped = True
                break
            try:
                swap = {}
                db.execute("BEGIN IMMEDIATE")
                row = db.execute(
                    "SELECT * FROM media_items WHERE path=? AND media_type='image'", (orig,)
                ).fetchone()
                if row is None:
                    raise ValueError("No longer in the album")
                mid = row["id"]
                if targets is not None:
                    choices = targets.get(orig,[])
                    if len(choices)!=1:
                        raise ValueError("Select a single face from this photo")
                    fid = choices[0]
                if action == "split":
                    face = one_face(db, mid, gid, fid)
                    db.execute(
                        "UPDATE media_faces SET cluster_id=?,updated_at=? WHERE id=?",
                        (split_id, now(), face["id"]),
                    )
                    if isinstance(path,SessionAlbum):
                        separate = get_setting(db,"separated",[])
                        if split_id not in separate:
                            put(db,"separated",separate+[split_id])
                    db.commit()
                elif not Path(row["path"]).is_file():
                    # Already deleted: nothing to warn about. Delete drops it from the album.
                    if action != "recycle":
                        db.rollback()
                        continue
                    remove_rows(db, mid, studio=not isinstance(path, SessionAlbum))
                    albums=get_setting(db,"collections",{})
                    put(db,"collections",{k:[v for v in values if v!=orig] for k,values in albums.items()})
                    db.commit()
                else:
                    p, st = check_source(row)
                    if action == "tag":
                        face = one_face(db, mid, gid, fid)
                        prev = db.execute(
                            "SELECT name FROM facealbum_names WHERE face_id=?", (face["id"],)
                        ).fetchone()
                        with embed_name(
                            p, st, row, face, name.strip(), prev[0] if prev else "", replace_conflicts
                        ):
                            new = p.stat()
                            db.execute(
                                "UPDATE media_items SET mtime=?,file_size=?,sha256=NULL WHERE id=?",
                                (new.st_mtime, new.st_size, mid),
                            )
                            db.execute(
                                "INSERT OR REPLACE INTO facealbum_names VALUES(?,?)",
                                (face["id"], name.strip()),
                            )
                            db.commit()
                    elif action == "recycle":
                        remove_rows(db, mid, studio=not isinstance(path, SessionAlbum))
                        ensure_unchanged(p, st)
                        albums=get_setting(db,"collections",{})
                        put(db,"collections",{k:[v for v in values if v!=orig] for k,values in albums.items()})
                        trash(p)
                        if p.exists():
                            raise OSError("Original is still present")
                        db.commit()
                    else:
                        dest = select_target(p, folder, reserved, action == "move")
                        with transferred(p, dest, st, action == "move"):
                            if action == "move":
                                swap = move_face_keys(db, mid, orig, str(dest))
                                albums=get_setting(db,"collections",{})
                                put(db,"collections",{k:[str(dest) if v==orig else v for v in values] for k,values in albums.items()})
                                db.execute(
                                    "UPDATE media_items SET path=?,mtime=? WHERE id=?",
                                    (str(dest), dest.stat().st_mtime, mid),
                                )
                                if not isinstance(path, SessionAlbum):
                                    db.execute(
                                        "UPDATE face_samples SET source_image_path=? WHERE source_image_path=?",
                                        (str(dest), str(p)),
                                    )
                            else:
                                clone_rows(db, row, dest)
                            db.commit()
                            reserved.add(keypath(dest))
                        report.renamed.update(swap)
                report.done += 1
            except Exception as exc:
                db.rollback()
                report.error(orig, exc)
            progress(pos, len(paths), f"{pos:,} / {len(paths):,}    {Path(orig).name}")
    return report

# Pixel-only face detection followed by grouping of the current scan.
















def read_rgb(p):
    if p.suffix.lower() == ".jxl":
        import pillow_jxl  # noqa: F401 - registers JPEG XL with Pillow
    if p.suffix.lower() in {".heic", ".heif"}:
        try:
            from pillow_heif import register_heif_opener

            register_heif_opener()
        except ImportError:
            raise ValueError("HEIC support needs pillow-heif") from None
    with Image.open(p) as im:
        ori = im.getexif().get(274, 1)
        if im.mode == "RGB" and ori in (None, 1):
            im.load()
            return im, ori
        return ImageOps.exif_transpose(im).convert("RGB"), ori


def thumbnail(image, side):
    # Both callers pass an independent crop or a finished full-size image.
    small = image
    small.thumbnail((side, side), Image.Resampling.LANCZOS)
    out = BytesIO()
    small.save(out, "WEBP", quality=82, method=4)
    return out.getvalue()


def face_crop(image, box, side=100):
    x, y, u, v = box
    w, h = u - x, v - y
    rect = (
        max(0, int(x - 0.20 * w)),
        max(0, int(y - 0.14 * h)),
        min(image.width, math.ceil(u + 0.20 * w)),
        min(image.height, math.ceil(v + 0.14 * h)),
    )
    if rect[0] >= rect[2] or rect[1] >= rect[3]:
        return None
    return thumbnail(image.crop(rect), side)


def retina_file():
    url='https://huggingface.co/nakamura196/retinaface-r50-onnx/resolve/b4181a5aca26d7ccf0e236c7c6d9acf5d9c78f2b/retinaface_r50.onnx'
    digest='ea3f7d12894980d52d3fd7f3f5cab463d48e9cfbcc06f40616bdeeab3e3f31d1'
    target = _setup_dir() / "models" / "retinaface_r50.onnx"
    if target.is_file():
        with target.open("rb") as stream:
            if hashlib.file_digest(stream,"sha256").hexdigest() == digest:
                return target
    target.parent.mkdir(parents=True,exist_ok=True)
    with _setup_progress("Installing RetinaFace R50...") as say, tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        tmpfile = Path(tmp)/target.name
        with urlopen(url,timeout=120) as response, tmpfile.open("wb") as dest:
            shutil.copyfileobj(response,dest)
        with tmpfile.open("rb") as stream:
            if hashlib.file_digest(stream,"sha256").hexdigest() != digest:
                raise OSError("RetinaFace R50 checksum failed")
        os.replace(tmpfile,target)
    return target


class Retina:
    def __init__(self, path):
        import onnxruntime as ort
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 4
        providers = ["CPUExecutionProvider"]
        if "CUDAExecutionProvider" in ort.get_available_providers():
            providers.insert(0, ("CUDAExecutionProvider", {"arena_extend_strategy":"kSameAsRequested", "cudnn_conv_use_max_workspace":"0"}))
        self.net = ort.InferenceSession(str(path), opts, providers=providers)
        self.lock = Lock()
        self.anchors = {}

    def detect(self, image, side=960, threshold=.75):
        import cv2
        h,w = image.shape[:2]
        scale = side/max(h,w)
        rw,rh = max(1,round(w*scale)),max(1,round(h*scale))
        x,y = (side-rw)//2,(side-rh)//2
        canvas = np.full((side,side,3),(104,117,123),np.uint8)
        canvas[y:y+rh,x:x+rw] = cv2.resize(image,(rw,rh))
        blob = cv2.dnn.blobFromImage(canvas,1.0,(side,side),(104,117,123))
        with self.lock:
            loc, conf, landmarks = self.net.run(["loc","conf","landms"],{"input":blob})
        score = conf[0,:,1]
        ids = np.flatnonzero(score >= threshold)
        if not len(ids):
            return []
        if side not in self.anchors:
            self.anchors[side] = np.array([((j+.5)*step,(i+.5)*step,a)
                for step in (8,16,32) for i in range(side//step) for j in range(side//step)
                for a in (step*step//4,step*step//2)],np.float32)
        priors = self.anchors[side][ids]
        offset = np.array([x,y],np.float32)
        factor = np.array([w/rw,h/rh],np.float32)
        center = (priors[:,:2]+.1*loc[0,ids,:2]*priors[:,2:]-offset)*factor
        size = priors[:,2:]*np.exp(.2*loc[0,ids,2:])*factor
        pts = (priors[:,None,:2]+.1*landmarks[0,ids].reshape(-1,5,2)*priors[:,None,2:]-offset)*factor
        rects = np.column_stack([center-size/2,size])
        keep = cv2.dnn.NMSBoxes(rects.tolist(),score[ids].tolist(),float(threshold),.4)
        return [(np.r_[center[i]-size[i]/2,center[i]+size[i]/2,score[ids[i]]],pts[i]) for i in np.asarray(keep).flatten()]

    def verify(self, crop):
        import cv2
        im=cv2.imdecode(np.frombuffer(crop,np.uint8),cv2.IMREAD_COLOR)
        h,w=im.shape[:2]
        im=cv2.copyMakeBorder(im,h//2,h//2,w//2,w//2,cv2.BORDER_REPLICATE)
        return max((float(b[4]) for b,_ in self.detect(im,256,.4)
                    if abs((b[0]+b[2])/2-w)<w*.25 and abs((b[1]+b[3])/2-h)<h*.25
                    and .35*w < b[2]-b[0] < 1.35*w),default=0.)


def verify_saved(album, progress, stop):
    report = Report()
    _configure_cuda()
    import onnxruntime as ort
    if "CUDAExecutionProvider" in ort.get_available_providers():
        ort.preload_dlls()
    verifier = Retina(retina_file())
    with writing(album) as db:
        views = face_views(db)
        ids = [fid for fid, in db.execute("SELECT id FROM media_faces WHERE status='clustered'")
               if views.get(fid) == "uncertain"]
        for i,fid in enumerate(ids,1):
            if stop():
                report.stopped = True
                break
            crop = db.execute("SELECT thumbnail FROM media_faces WHERE id=?", (fid,)).fetchone()[0]
            score = verifier.verify(crop) if crop else 0
            with db:
                db.execute("UPDATE media_faces SET status=? WHERE id=? AND status='clustered'",
                           ("corroborated" if score >= .95 else "checked",fid))
            report.done += 1
            report.matched += int(score >= .95)
            progress(i,len(ids),f"RetinaFace R50   {i:,} / {len(ids):,}    {report.matched:,} supported")
        if not report.stopped:
            with db:
                put(db,"album.retina",1)
    return report


def merge_detections(boxes, points, second):
    def region(b):
        x,y,u,v = map(float,b[:4])
        return ((x+u)/2,(y+v)/2,u-x,v-y)
    boxes = list(boxes)
    points = list(points) if points is not None else []
    states = ["checked"]*len(boxes)
    for candidate,kps in second:
        region2 = region(candidate)
        match = max(((overlap(region(b),region2),i) for i,b in enumerate(boxes)),default=(0,-1))
        if match[0] >= .30:
            if candidate[4] >= .95 and match[0] >= .45:
                states[match[1]] = "corroborated"
        elif candidate[4] >= .90:
            boxes.append(candidate)
            points.append(kps)
            states.append("retina-only")
    return np.asarray(boxes),np.asarray(points),states


DETECTORS = {"both": "SCRFD-10GF + RetinaFace-R50", "retina": "RetinaFace-R50", "scrfd": "SCRFD-10GF"}


class Detector:
    """Use the local model files only. Never download weights or activate unrelated tasks."""

    def __init__(self, folder, mode="both"):
        self.mode = mode
        _configure_cuda()
        import onnxruntime as ort

        directory = Path(folder)
        if (directory / MODEL).is_dir() and not (directory / "glintr100.onnx").exists():
            directory = directory / MODEL
        if (
            not (directory / "glintr100.onnx").is_file()
            or not (directory / "scrfd_10g_bnkps.onnx").is_file()
        ):
            raise FileNotFoundError(
                f"Choose the antelopev2 folder containing glintr100.onnx and scrfd_10g_bnkps.onnx.\n{directory}"
            )
        gpu = "CUDAExecutionProvider" in ort.get_available_providers()
        if gpu and hasattr(ort, "preload_dlls"):
            try:
                ort.preload_dlls()
            except (RuntimeError, OSError):
                pass
        from insightface.app import FaceAnalysis

        opts = ort.SessionOptions()
        opts.intra_op_num_threads = min(os.cpu_count() or 2, 6)
        opts.inter_op_num_threads = 1

        def load(use_gpu):
            providers = ["CPUExecutionProvider"]
            if use_gpu:
                providers.insert(0, ("CUDAExecutionProvider", {"arena_extend_strategy": "kSameAsRequested", "cudnn_conv_use_max_workspace": "0"}))
            app = FaceAnalysis(
                name=str(directory.resolve()),
                allowed_modules=["detection", "recognition"],
                providers=providers,
                sess_options=opts,
            )
            if "recognition" not in app.models:
                raise RuntimeError("antelopev2 recognition model is missing")
            app.prepare(
                ctx_id=0 if use_gpu else -1,
                det_size=[(320, 320), (640, 640), (1024, 1024), (1536, 1536)],
                det_thresh=0.50,
            )
            return app

        self.retina = Retina(retina_file()) if mode != "scrfd" else None
        self.recognition_lock = Lock()
        try:
            self.app = load(gpu)
        except Exception:
            if not gpu:
                raise
            self.app = load(False)

    @property
    def provider(self):
        active = [
            session.get_providers()[0]
            for key, model in self.app.models.items() if key != "detection" or self.mode != "retina"
            for session in (getattr(model, "resolution_sessions", {}).values() or [model.session])
        ]
        if self.retina is not None:
            active.append(self.retina.net.get_providers()[0])
        return (
            "CUDA"
            if all(p == "CUDAExecutionProvider" for p in active)
            else ("CUDA + CPU" if "CUDAExecutionProvider" in active else "CPU")
        )

    def __call__(self, rgb):
        import cv2
        from insightface.utils.face_align import norm_crop

        arr = cv2.cvtColor(np.asarray(rgb), cv2.COLOR_RGB2BGR)
        if self.mode == "retina":
            detections = self.retina.detect(arr, threshold=.80)
            if not detections:
                return []
            boxes, points = map(np.asarray, zip(*detections))
            states = ["corroborated" if b[4] >= .95 else "retina-only" for b in boxes]
        else:
            boxes, points = self.app.det_model.detect(arr, max_num=0, metric="default")
            if self.mode == "both":
                boxes, points, states = merge_detections(boxes, points, self.retina.detect(arr))
            else:
                states = ["scrfd"] * len(boxes)
        model = self.app.models["recognition"]
        result = []
        # Keep the same alignment, model and precision. Limit temporary GPU allocations.
        limit = getattr(self, "_batch", 8)
        start = 0
        while start < len(boxes):
            count = min(limit, len(boxes) - start)
            crops = [norm_crop(arr, landmark=k, image_size=model.input_size[0])
                     for k in points[start:start + count]]
            try:
                with self.recognition_lock:
                    vectors = model.get_feat(crops)
                if len(vectors) != count:
                    raise ValueError("Unexpected embedding batch size")
            except Exception:
                if count == 1:
                    raise
                limit = self._batch = max(1, count // 2)
                continue
            for offset, vector in enumerate(vectors):
                idx = start + offset
                box = [float(v) for v in boxes[idx, :4]]
                if not all(math.isfinite(v) for v in box):
                    raise ValueError("Invalid detection")
                result.append((box, float(boxes[idx, 4]), unit(vector), points[idx].tolist(), states[idx]))
            start += count
        return result


def unit(vector):
    v = np.asarray(vector, dtype=np.float32).reshape(-1)
    if len(v) != 512 or not np.isfinite(v).all() or np.linalg.norm(v) < 1e-8:
        raise ValueError("Invalid antelopev2 embedding")
    return v / np.linalg.norm(v)


class People:
    """Match pixel-derived embeddings to group means, starting with an empty gallery."""

    def __init__(self):
        self.ids = []
        self.rows = {}
        self.sums = np.zeros((256, 512), np.float32)
        self.centers = np.zeros_like(self.sums)
        self.next_id = 1

    def add(self, gid, v):
        if gid not in self.rows:
            if len(self.ids) == len(self.sums):
                self.sums = np.vstack([self.sums, np.zeros_like(self.sums)])
                self.centers = np.vstack([self.centers, np.zeros_like(self.centers)])
            self.rows[gid] = len(self.ids)
            self.ids.append(gid)
        i = self.rows[gid]
        self.sums[i] += v
        self.centers[i] = self.sums[i] / max(1e-8, np.linalg.norm(self.sums[i]))

    def choose(self, v, occupied, small):
        if self.ids:
            threshold, margin = (0.62, 0.06) if small else (0.48, 0.035)
            scores = np.einsum("ij,j->i", self.centers[: len(self.ids)], v)
            best = int(np.argmax(scores))
            # Ambiguous matches become separate suggestions, never label other people by association.
            if scores[best] >= threshold and self.ids[best] not in occupied:
                if len(scores) == 1 or scores[best] - np.partition(scores, -2)[-2] >= margin:
                    return self.ids[best]
        gid = self.next_id
        self.next_id += 1
        return gid


def photo_paths(roots, report, stop, skip=()):
    # Windows supplies file attributes with each directory entry. Avoid a second
    # filesystem lookup for every image, including on network drives.
    seen = set()
    for root in roots:
        if is_hidden(root, skip, Path(root).is_dir()):
            continue
        photo=Path(root)
        if photo.is_file():
            if photo.suffix.lower() in TYPES and keypath(photo) not in seen and not photo.name.startswith(".facealbum-"):
                seen.add(keypath(photo))
                yield photo
            continue
        stack = [str(root)]
        while stack:
            if stop():
                return
            base = stack.pop()
            try:
                with os.scandir(base) as entries:
                    items = sorted(entries, key=lambda e: e.name)
            except OSError as exc:
                report.error(base, exc)
                continue
            children = []
            for entry in items:
                if stop():
                    return
                try:
                    if entry.is_symlink():
                        continue
                    if entry.is_dir(follow_symlinks=False):
                        if entry.name.lower() in {"$recycle.bin", "system volume information", "facealbum backups"}:
                            continue
                        if getattr(os.path, "isjunction", lambda _: False)(entry.path):
                            continue
                        if is_hidden(entry.path, skip, True):
                            continue
                        children.append(entry.path)
                        continue
                    if entry.name.startswith(".facealbum-") or os.path.splitext(entry.name)[1].lower() not in TYPES:
                        continue
                    if skip and is_hidden(entry.path, skip):
                        continue   # a photo lying directly in a folder whose own photos are unchecked
                    key = keypath(entry.path)
                    if key not in seen:
                        seen.add(key)
                        yield Path(entry.path)
                except OSError as exc:
                    report.error(entry.path, exc)
            stack.extend(reversed(children))


def regroup(db, progress, stop, incremental=False, lock=None):
    # Never seed identity matching from face tags, names, or previous group assignments.
    from contextlib import nullcontext
    lock = lock or nullcontext()
    if not incremental:
        with lock, db: db.execute("UPDATE media_faces SET cluster_id=NULL WHERE model_name=? AND status!='confirmed'", (MODEL,))
        incremental = True
    people = People()
    unreliable = unreliable_crops(db)
    occupied = {}
    total = db.execute("SELECT count(*) FROM media_faces WHERE model_name=?", (MODEL,)).fetchone()[0]
    if not total:
        return
    progress(0, total, "Grouping faces")
    # Start with the clearest faces. Folder boundaries have no role in matching.
    updates = []
    if incremental:
        people.next_id=db.execute("SELECT coalesce(max(cluster_id),0)+1 FROM media_faces").fetchone()[0]
        for fid,mid,blob,gid,state in db.execute("SELECT id,media_id,embedding,cluster_id,status FROM media_faces WHERE cluster_id IS NOT NULL AND model_name=?",(MODEL,)):
            if state=="rejected" or fid in unreliable or not blob or len(blob)!=2048: continue
            occupied.setdefault(mid,set()).add(gid)
            try: people.add(gid,unit(np.frombuffer(blob,dtype="<f4")))
            except ValueError: continue
    first_new=people.next_id
    rows = db.execute(
        """SELECT id,media_id,embedding,det_score,bbox_json FROM media_faces
                         WHERE model_name=? AND (?=0 OR cluster_id IS NULL) ORDER BY quality_score DESC,id""",
        (MODEL,int(incremental)),
    )
    for pos, (fid, mid, blob, conf, box) in enumerate(rows, 1):
        if pos % 64 == 0:
            progress(pos, total, f"Grouping faces   {pos:,} / {total:,}")
        if stop():
            rows.close()
            return
        if fid in unreliable or not blob or len(blob)!=2048:
            # A private id keeps the crop reviewable without seeding a person.
            updates.append((people.next_id, fid))
            people.next_id += 1
            continue
        v = unit(np.frombuffer(blob, dtype="<f4"))
        x, y, u, b = json.loads(box)
        taken = occupied.setdefault(mid, set())
        gid = people.choose(v, taken, min(u - x, b - y) < 32 or conf < 0.56)
        taken.add(gid)
        people.add(gid, v)
        updates.append((gid, fid))
    rows.close()
    with lock, db:
        # People may have been created by hand while grouping: keep the new group numbers clear of theirs.
        shift=max(0,db.execute("SELECT coalesce(max(cluster_id),0) FROM media_faces").fetchone()[0]+1-first_new)
        db.executemany("UPDATE media_faces SET cluster_id=? WHERE id=? AND cluster_id IS NULL",
                       [(gid+shift if gid>=first_new else gid, fid) for gid, fid in updates])


def remove_folder(db, folder, studio=False):
    """Take one folder out of the album. No file on disk is touched."""
    root = Path(folder)
    under = lambda p: Path(p) == root or Path(p).is_relative_to(root)
    gone = [(mid, path) for mid, path in db.execute("SELECT id,path FROM media_items") if under(path)]
    for mid, _ in gone:
        remove_rows(db, mid, studio=studio)
    # Forget they were scanned, so adding the folder again scans it again.
    db.executemany("DELETE FROM scan_done WHERE path=?",
                   [(key,) for key, in db.execute("SELECT path FROM scan_done").fetchall() if under(key) or under_key(key, root)])
    for name in ("album.directories", "watched", "scan.pending"):
        put(db, name, [d for d in get_setting(db, name, []) if not under(d)])
    removed = {path for _, path in gone}
    put(db, "collections", {k: [v for v in values if v not in removed]
                            for k, values in get_setting(db, "collections", {}).items()})
    return len(gone)


def under_key(key, root):
    return (keypath(key) + os.sep).startswith(keypath(root).rstrip(os.sep) + os.sep)


def clear_results(db):
    for table in ("scan_done", "facealbum_names", "media_faces", "media_analysis", "media_items", "app_settings"):
        db.execute("DELETE FROM " + table)



from concurrent.futures import ThreadPoolExecutor
from collections import deque


def _prepare_photo(path, engine, inference, stop):
    if stop():
        return None
    stat = path.stat()
    image, _ = read_rgb(path)
    # Share one model set. Other workers decode photos and encode previews in parallel.
    with inference:
        if stop():
            return None
        found = engine(image)
    if stop():
        return None
    width, height = image.size
    faces = []
    for box, score, vec, kps, *state in found:
        size = min(box[2] - box[0], box[3] - box[1])
        if size <= 0:
            continue
        crop = face_crop(image, box)
        verdict = state[0] if state else "clustered"
        if verdict == "checked" and score < .78 and crop and engine.retina.verify(crop) >= .95:
            verdict = "corroborated"
        faces.append(
            (
                crop,
                unit(vec).astype("<f4").tobytes(),
                json.dumps(box),
                json.dumps(kps),
                score,
                score * min(1.0, size / 120),
                verdict,
            )
        )
    thumb = thumbnail(image, 240)
    return stat, width, height, faces, thumb


def _photos(files, engine, stop):
    if not files:
        return
    workers = min(len(files), 4, max(1, (os.cpu_count() or 2) // 2))
    from threading import BoundedSemaphore
    lock = BoundedSemaphore(3 if isinstance(engine, Detector) and engine.provider == "CUDA" else 1)
    with ThreadPoolExecutor(max_workers=workers) as pool:
        pending = deque()
        for path in files:
            if stop():
                break
            pending.append((path, pool.submit(_prepare_photo, path, engine, lock, stop)))
            if len(pending) >= workers:
                yield pending.popleft()
        yield from pending


def time_left(photos, rate, done):
    """A rough finish estimate, once enough photos give a steady rate."""
    if done < 30 or rate <= 0 or photos <= 0:
        return ""
    seconds = photos / rate
    for size, unit in ((86400, "day"), (3600, "hour"), (60, "minute")):
        if seconds >= size:
            count = round(seconds / size)
            return f"    about {count} {unit}{'s' if count > 1 else ''} left"
    return "    under a minute left"


def scan(
    path,
    roots,
    model_dir,
    *,
    refresh=False,
    progress=lambda *args: None,
    stop=lambda: False,
    factory=Detector,
    resume=False,
    mode="both",
):
    """Analyze every selected file, once per pass, without reading identity metadata."""
    import time
    if not isinstance(path, SessionAlbum):
        raise TypeError("Face Album scans require a private session")
    report = Report()
    roots = list(dict.fromkeys(str(Path(root).absolute()) for root in roots))
    with writing(path) as db, db:
        pending = get_setting(db, "scan.pending", [])
        if resume or (pending and not refresh):
            mode = get_setting(db, "scan.detector", "both")
        if resume:
            roots = pending
            refresh = get_setting(db, "scan.refresh", False)
            if not roots:
                return report
        elif refresh or not pending:
            db.execute("DELETE FROM scan_done")
        else:
            roots = list(dict.fromkeys(pending + roots))
            refresh = get_setting(db, "scan.refresh", False)
        if refresh and not resume:
            db.execute("DELETE FROM app_settings WHERE key LIKE 'ignore.%' OR key IN ('face.undo','review.accepted','people.covers','local.contacts','separated','similar.undo','similar.dismissed','ignored.tiles','ignored.not','names.removed')")
        put(db, "scan.detector", mode)
        put(db, "scan.pending", roots)
        put(db, "scan.refresh", refresh)
        old = get_setting(db, "album.directories", [])
        existing_dirs=[Path(r) for r in old if Path(r).suffix.lower() not in TYPES]
        additions=[p for p in roots if not any(Path(p).is_relative_to(folder) for folder in existing_dirs)]
        put(db, "album.directories", list(dict.fromkeys(old + additions)))
        done = {key: (size, mod) for key, size, mod in db.execute("SELECT * FROM scan_done")}
        skip = skip_roots(db)
    progress(0, 0, "Finding photos")
    files = list(photo_paths(roots, report, stop, skip))
    unavailable = bool(report.errors)
    present = {keypath(p) for p in files} if refresh else set()
    if not refresh:
        with closing(database_open(path)) as existing:
            indexed={keypath(p):(size,mtime) for p,size,mtime in existing.execute("SELECT path,file_size,mtime FROM media_items")}
        fresh=[]
        for p in files:
            try:
                st=p.stat()
                if indexed.get(keypath(p))==(st.st_size,st.st_mtime):continue
            except OSError: pass
            fresh.append(p)
        files=fresh
    if done:
        remaining = []
        for p in files:
            if stop():
                break
            try:
                st = p.stat()
                if done.get(keypath(p)) == (st.st_size, st.st_mtime_ns):
                    continue
            except OSError:
                pass
            remaining.append(p)
        files = remaining
    if stop():
        report.stopped = True
        return report
    if files:
        progress(0, 0, "Loading " + DETECTORS[mode])
        engine = Detector(model_dir, mode) if factory is Detector else factory(model_dir)
        report.provider = engine.provider
    if stop():
        report.stopped = True
        return report
    # Its own connection; path.writer is held only around each save, so faces can be assigned meanwhile.
    with closing(path.connect(False)) as db:
        index = {keypath(p): mid for mid, p in db.execute("SELECT id,path FROM media_items")}
        started = time.monotonic()
        grouped = [0, time.monotonic(), 0.0]   # photos done, clock and seconds spent at the last live grouping
        with closing(_photos(files, engine if files else None, stop)) as stream:
            for pos, (p, job) in enumerate(stream, 1):
                if stop():
                    report.stopped = True
                    break
                try:
                    prepared = job.result()
                    report.provider = engine.provider
                    if prepared is None or stop():
                        report.stopped = True
                        break
                    stat, width, height, faces, thumb = prepared
                    ensure_unchanged(p, stat)
                    stamp = now()
                    with path.writer, db:
                        mid = index.get(keypath(p))
                        if mid is not None and not db.execute("SELECT 1 FROM media_items WHERE id=? AND lower(path)=lower(?)",(mid,str(p))).fetchone():
                            mid = None
                        if mid is not None:
                            # Do not let replaced detections inherit face-specific decisions.
                            replaced={r[0] for r in db.execute("SELECT id FROM media_faces WHERE media_id=?",(mid,))}
                            if replaced:
                                for k, in list(db.execute("SELECT key FROM app_settings WHERE key LIKE 'ignore.%'")):
                                    put(db,k,[i for i in get_setting(db,k,[]) if i not in replaced])
                                history=get_setting(db,"face.undo",[])
                                put(db,"face.undo",[h for h in history if not replaced.intersection([r[0] for r in h[1]]+h[2])])
                            db.execute(
                                "DELETE FROM facealbum_names WHERE face_id IN (SELECT id FROM media_faces WHERE media_id=?)",
                                (mid,),
                            )
                            db.execute("DELETE FROM media_faces WHERE media_id=?", (mid,))
                            db.execute("DELETE FROM media_analysis WHERE media_id=?", (mid,))
                            db.execute("DELETE FROM media_items WHERE id=?", (mid,))
                        mid = db.execute(
                            """INSERT INTO media_items(width,height,file_size,mtime,thumbnail,processed_at,
                                  path,created_at,media_type,thumbnail_mime) VALUES(?,?,?,?,?,?,?,?,'image','image/webp')""",
                            (width, height, stat.st_size, stat.st_mtime, thumb, stamp, str(p), stamp),
                        ).lastrowid
                        for crop, embedding, box, kps, score, quality, state in faces:
                            db.execute(
                                """INSERT INTO media_faces(media_id,crop_path,thumbnail,thumbnail_mime,embedding,embedding_dim,
                                model_name,bbox_json,kps_json,det_score,quality_score,cluster_id,status,created_at,updated_at)
                                VALUES(?,'',?,'image/webp',?,512,?,?,?,?,?,NULL,?,?,?)""",
                                (mid, crop, embedding, MODEL, box, kps, score, quality, state, stamp, stamp),
                            )
                        db.execute("INSERT INTO media_analysis VALUES(?,?,?)", (mid, MODEL, stamp))
                        db.execute("INSERT OR REPLACE INTO scan_done VALUES(?,?,?)",
                                   (keypath(p), stat.st_size, stat.st_mtime_ns))
                    report.done += 1
                    report.matched += int(bool(faces))
                except Exception as exc:
                    if p.is_file():
                        report.error(p, exc)
                progress(
                    pos,
                    len(files),
                    f"{report.provider}    {pos + len(done):,} / {len(files) + len(done):,}    {report.matched:,} with faces this run"
                    f"    {report.done / max(.001, time.monotonic() - started):.1f} photos/s"
                    f"{time_left(len(files) - pos, report.done / max(.001, time.monotonic() - started), report.done)}",
                )
                # Faces are grouped while the scan runs, so Unnamed shows groups at once, not only at the end.
                # First after 30 photos and 10 s, then whenever 30 more are done and the pause is at least
                # five times the last grouping's own time, so grouping never slows the scan much.
                if (report.done - grouped[0] >= 30 and time.monotonic() - grouped[1] >= max(10.0, 5 * grouped[2])
                        and report.matched and not stop()):
                    began = time.monotonic()
                    regroup(db, lambda n, total, text, pos=pos: progress(pos, len(files), text), stop,
                            incremental=True, lock=path.writer)
                    grouped[:] = [report.done, time.monotonic(), time.monotonic() - began]
        if not report.stopped and not stop():
            if refresh and not unavailable:
                with path.writer, db:
                    for mid, old in db.execute("SELECT id,path FROM media_items").fetchall():
                        if keypath(old) not in present and not Path(old).is_file():
                            remove_rows(db, mid, studio=False)
            regroup(db, progress, stop,incremental=not refresh,lock=path.writer)
        report.stopped = report.stopped or stop()
        if not report.stopped and not report.errors:
            with path.writer, db:
                put(db, "scan.pending", [])
                db.execute("DELETE FROM scan_done")
    if not report.stopped:
        progress(0,0,"Reading embedded face names")
        read_display_names(path,stop)
    return report

# Selection, file actions and XMP naming for either Qt photo view.































CONFIRMATIONS = {
    "faces": "Confirm faces",
    "write": "Write face name",
    "recycle": "Recycle originals",
    "clear": "New scan",
    "rescan": "Rescan folders",
    "removefolder": "Remove folder",
}


def skip_confirmation(key):
    return options().value("skipConfirm/" + key, False, type=bool)


def set_confirmation(key, show):
    settings = options()
    settings.setValue("skipConfirm/" + key, not show)
    settings.sync()


def ask_action(parent, key, message, detail=""):
    # A one-time overwrite choice must never become a blanket permission.
    if skip_confirmation(key):
        return True, False
    from PySide6.QtWidgets import QDialogButtonBox
    dialog = QDialog(parent)
    dialog.setWindowTitle(CONFIRMATIONS[key])
    dialog.setMinimumWidth(390)
    layout = QVBoxLayout(dialog)
    layout.setContentsMargins(20,18,20,16)
    layout.setSpacing(14)
    for text in (message,detail):
        if text:
            label = QLabel(text)
            label.setTextFormat(Qt.PlainText)
            label.setWordWrap(True)
            label.setMinimumWidth(360)
            layout.addWidget(label)
    replace = None
    if key == "write":
        replace = QCheckBox("Replace conflicting names on these faces")
        replace.setToolTip("Applies to this write only. Future writes skip conflicting names.")
        layout.addWidget(replace)
    remember = QCheckBox("Don’t show again")
    remember.setObjectName("skipConfirmation")
    remember.setToolTip("Restore this prompt under … > Confirmations")
    layout.addWidget(remember)
    buttons = QDialogButtonBox(QDialogButtonBox.Cancel)
    verbs = {"faces": "Confirm", "write": "Write", "clear": "Clear", "rescan": "Rescan", "removefolder": "Remove"}
    accept = buttons.addButton("Write name" if replace is not None else verbs.get(key, "Delete"),
                               QDialogButtonBox.AcceptRole)
    accept.setAutoDefault(False)
    if key == "recycle":
        colour(accept,"danger")
    buttons.button(QDialogButtonBox.Cancel).setDefault(True)
    buttons.accepted.connect(dialog.accept)
    buttons.rejected.connect(dialog.reject)
    layout.addWidget(buttons)
    accepted = dialog.exec() == QDialog.Accepted
    if accepted and remember.isChecked():
        set_confirmation(key,False)
    overwrite = bool(accepted and replace is not None and replace.isChecked())
    dialog.deleteLater()
    return accepted,overwrite


def options():
    return QSettings("FaceAlbum", "Desktop")


def pix(data):
    result = QPixmap()
    if data and not result.loadFromData(bytes(data)):
        try:
            with Image.open(BytesIO(bytes(data))) as im:
                rgba = im.convert("RGBA")
                image = QImage(rgba.tobytes(), im.width, im.height, im.width * 4, QImage.Format_RGBA8888)
                result = QPixmap.fromImage(image.copy())
        except Exception:
            pass
    return result


def check_mark_style():
    """A tick inside checked boxes; a filled square alone does not read as ticked."""
    mark = QPixmap(14, 14)
    mark.fill(Qt.transparent)
    painter = QPainter(mark)
    painter.setRenderHint(QPainter.Antialiasing)
    painter.setPen(QPen(QColor("#ffffff"), 2.2, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
    painter.drawPolyline([QPointF(3, 7.5), QPointF(6, 10.5), QPointF(11, 4)])
    painter.end()
    path = Path(tempfile.gettempdir()) / "facealbum-tick.png"
    if not mark.save(str(path)):
        return ""
    return ('QListView::indicator:checked, QCheckBox::indicator:checked { image:url("%s"); }' % path.as_posix())


def match_anywhere(completer):
    """Typing any part of a name finds it: "sova" finds "Polina Sova"."""
    from PySide6.QtWidgets import QCompleter
    completer.setFilterMode(Qt.MatchContains)
    completer.setCaseSensitivity(Qt.CaseInsensitive)
    completer.setCompletionMode(QCompleter.PopupCompletion)


def pick_name(owner, names):
    from PySide6.QtWidgets import QComboBox
    box = QInputDialog(owner)
    box.setWindowTitle("Assign to person")
    box.setLabelText("Type a new name or pick a person")
    box.setComboBoxItems(names)
    box.setComboBoxEditable(True)
    match_anywhere(box.findChild(QComboBox).completer())
    box.setOkButtonText("Assign")
    box.resize(320, 100)
    ok = box.exec() == QDialog.Accepted
    name = box.textValue()
    box.deleteLater()
    return name, ok


def colour(btn, name):
    """Restyle a button a dialog already built."""
    btn.setObjectName(name)
    btn.style().unpolish(btn)
    btn.style().polish(btn)


def button(text, action, objname=""):
    btn = QPushButton(text)
    if objname:
        btn.setObjectName(objname)
    btn.clicked.connect(lambda checked=False: action())
    btn.setCursor(Qt.PointingHandCursor)
    return btn


def plural(n, word):
    return f"{n:,} {word}{'' if n == 1 else 's'}"


def wrap_paths(text, width=44):
    """Break long paths after a backslash: a message box cuts off a line it cannot wrap."""
    lines = []
    for path in text.split("\n"):
        line = ""
        for part in re.split(r"(?<=\\)", path):
            if line and len(line) + len(part) > width:
                lines.append(line)
                line = ""
            line += part
        lines.append(line)
    return "\n".join(lines)


def report_errors(owner, report):
    if not report.errors:
        return
    dlg = QMessageBox(owner)
    dlg.setIcon(QMessageBox.Warning)
    dlg.setWindowTitle("Face Album")
    dlg.setTextFormat(Qt.PlainText)
    dlg.setText(f"{plural(len(report.errors), 'file')} skipped")
    dlg.setInformativeText(report.errors[0][:400])
    dlg.setDetailedText("\n".join(report.errors))
    dlg.exec()


def open_original(path):
    p = Path(path)
    if p.suffix.lower() in TYPES and p.is_file():
        return QDesktopServices.openUrl(QUrl.fromLocalFile(str(p)))
    return False


def reveal(path):
    p = Path(path)
    if not p.is_file():
        raise OSError(f"File unavailable\n{p}")
    if sys.platform == "win32":
        subprocess.Popen(
            [str(Path(os.environ.get("SystemRoot", r"C:\Windows")) / "explorer.exe"), "/select,", str(p)]
        )
    else:
        QDesktopServices.openUrl(QUrl.fromLocalFile(str(p.parent)))


class Actions(QObject):
    """Adapter provides dbpath, selection, visible, group_id, busy, status and run."""

    def __init__(self, adapter, view):
        super().__init__(view)
        self.host = adapter
        self.view = view
        self.cut = []
        self.copy = []
        view.installEventFilter(self)
        view.setContextMenuPolicy(Qt.CustomContextMenu)
        view.customContextMenuRequested.connect(self.menu)
        self.bar = QWidget()
        layout = QHBoxLayout(self.bar)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(6)
        self.counter = QLabel()
        layout.addWidget(self.counter)
        layout.addStretch()
        for title, cb, style in [
            ("Copy to...", lambda: self.transfer("copy"), ""),
            ("Move to...", lambda: self.transfer("move"), ""),
            ("Recycle", self.trash, "danger"),
        ]:
            layout.addWidget(button(title, cb, style))
        self.bar.hide()
        view.selectionModel().selectionChanged.connect(self.selection_changed)

    def selection_changed(self, *args):
        n = len(self.host.selection())
        self.counter.setText(f"{n:,} selected")
        self.bar.setVisible(n > 0)
        self.host.selection_changed(n)

    def eventFilter(self, obj, event):
        if event.type() != QEvent.KeyPress or self.host.busy():
            return False
        mods = event.modifiers()
        key = event.key()
        if mods == Qt.ControlModifier:
            cmd = {
                Qt.Key_A: self.view.selectAll,
                Qt.Key_C: self.clipboard,
                Qt.Key_X: self.begin_cut,
                Qt.Key_V: self.paste,
            }.get(key)
        elif mods == (Qt.ControlModifier | Qt.ShiftModifier) and key == Qt.Key_C:
            cmd = lambda: self.clipboard(True)
        elif mods == Qt.NoModifier:
            cmd = {
                **({} if hasattr(self.host, "delete_selection") else {Qt.Key_Delete: self.trash}),
                Qt.Key_Escape: self.escape,
                Qt.Key_Enter: self.open,
                Qt.Key_Return: self.open,
                Qt.Key_F2: self.ask_name,
                Qt.Key_S: lambda:self.host.collection("★") if hasattr(self.host,"collection") else None,
                Qt.Key_F11: lambda:self.host.slideshow() if hasattr(self.host,"slideshow") else None,
            }.get(key)
        else:
            return False
        if cmd:
            if not event.isAutoRepeat():
                cmd()
            event.accept()
            return True
        return False

    def escape(self):
        self.cut = []
        self.copy = []
        self.view.clearSelection()
        self.host.status("")

    def open(self):
        paths = self.host.selection()
        if paths and not open_original(paths[0]):
            self.host.status("Original file unavailable")

    def show(self):
        paths = self.host.selection()
        if paths:
            try:
                reveal(paths[0])
            except OSError as e:
                self.host.status(str(e))

    def clipboard(self, paths_only=False):
        paths = self.host.selection()
        if not paths:
            return
        self.cut = []
        self.copy = [] if paths_only else paths
        mime = QMimeData()
        if paths_only:
            mime.setText(os.linesep.join(paths))
        else:
            mime.setUrls([QUrl.fromLocalFile(p) for p in paths])
        QApplication.clipboard().setMimeData(mime)
        self.host.status(f"Copied {len(paths):,} " + ("paths" if paths_only else "files to clipboard"))

    def begin_cut(self):
        photos = self.host.selection()
        if photos:
            self.cut = photos
            self.copy = []
            self.host.status(f"Cut {len(photos):,}   |   Ctrl+V to choose folder   |   Esc to cancel")

    def paste(self):
        if self.cut:
            self.transfer("move", self.cut)
        elif self.copy:
            self.transfer("copy", self.copy)

    def transfer(self, action, paths=None):
        photos = paths or self.host.selection()
        if not photos:
            return
        cfg = options()
        out = QFileDialog.getExistingDirectory(
            self.view, f"{action.title()} {len(photos):,} photo(s) to", cfg.value("out", str(Path.home()))
        )
        if out:
            cfg.setValue("out", out)
            if action == "move":
                self.cut = []
            self.run(action, photos, folder=out)

    def trash(self):
        if hasattr(self.host, "delete_selection"):
            self.host.delete_selection()   # one way to delete, with its safeguards
            return
        photos = self.host.selection()
        if not photos:
            return
        if ask_action(self.view, "recycle",
                f"Move {len(photos):,} original photo(s) to the Recycle Bin?",
                "This removes each whole photo from all people in the album.")[0]:
            self.run("recycle", photos)

    def run(self, action, paths, **kwargs):
        if self.host.busy() or not paths:
            return
        dbpath = self.host.dbpath
        if action in ("tag","split") and getattr(self.host,"suggesting",False):
            return
        if action in ("tag","split") and kwargs.get("targets") is None and kwargs.get("fid") is None and isinstance(dbpath,SessionAlbum):
            targets = defaultdict(list)
            selected = self.host.grid.selectionModel().selectedRows()
            rows = self.host.grid.data_model.rows
            for p in ([rows[i.row()] for i in selected] if selected else rows):
                for fid,gid,_,_ in p.faces:
                    if gid==self.host.group_id():
                        targets[p.path].append(fid)
            kwargs["targets"] = targets
        title = {
            "move": "Move",
            "copy": "Copy",
            "recycle": "Recycle",
            "tag": "Write names",
            "split": "Separate",
        }[action]

        self.host.deleting = list(paths) if action == "recycle" else []

        def job(progress, stop):
            return photos_job(dbpath, action, paths, progress=progress, stop=stop, **kwargs)

        self.host.run(title, job)

    def selected_face(self, path, fid, old):
        text, ok = QInputDialog.getText(self.view, "Write to photo", "Person's name", text=old)
        if ok and text.strip():
            self.tag(text, [path], fid=fid)

    def ask_name(self):
        if self.host.group_id() is None:
            return
        text, ok = QInputDialog.getText(self.view, "Write to photos", "Person's name")
        if ok and text.strip():
            self.tag(text)

    def tag(self, name, paths=None, fid=None):
        name = name.strip()
        gid = self.host.group_id()
        if not name or (gid is None and fid is None):
            return
        photos = paths or self.host.selection() or self.host.visible()
        if fid is None and hasattr(self.host,"pending_names"):
            eligible=set(self.host.pending_names(name))
            photos=[p for p in photos if p in eligible]
        if not photos:
            return
        if any(ord(c) < 32 or c in "/\\" for c in name):
            QMessageBox.warning(self.view, "Name", "Use a name without slashes or control characters.")
            return
        flagged = 0
        if fid is None and len(photos) > 1:
            with closing(database_open(self.host.dbpath)) as db:
                review = self.host.review_set if hasattr(self.host,"review_set") else review_paths(db,gid)
            selected = [p for p in photos if p not in review]
            flagged = len(photos) - len(selected)
            photos = selected
            if not photos:
                QMessageBox.information(
                    self.view,
                    "Review faces",
                    "Choose one photo or right-click a face to confirm it individually.",
                )
                return
        accepted, overwrite = ask_action(self.view, "write",
            f'Write "{name}" to {len(photos):,} original photo(s)?',
            "This embeds the face name and rectangle in the photo. Anyone you share the file with can read them."
            + (f"\n{flagged:,} photo(s) excluded for review." if flagged else ""))
        if accepted:
            self.run("tag", photos, gid=gid, fid=fid, name=name, replace_conflicts=overwrite)

    def split(self):
        paths = self.host.selection()
        if paths and self.host.group_id() is not None:
            self.run("split", paths, gid=self.host.group_id())

    def make_menu(self, paths):
        menu = QMenu(self.view)

        def add(label, func, shortcut=""):
            a = menu.addAction(label + ("\t" + shortcut if shortcut else ""))
            a.triggered.connect(lambda checked=False: func())

        main = hasattr(self.host, "queue")
        if main:
            add("Assign to person…", self.host.assign_selection)
            add("Restore face" if self.host.queue == "Ignored" else "Ignore face", self.host.ignore_selection)
        if main and self.host.face_mode:
            host = self.host
            if host.queue:
                pass
            elif host.current:
                add("Remove from " + host.current.title, self.split)
                if len(paths) == 1:
                    add("Set as album cover", host.set_cover)
            menu.addSeparator()
        if not main and getattr(self.host, "face_mode", False):
            if self.host.mode != "faces":
                add("Confirm face", lambda: self.host.mark_faces("confirmed"))
            if self.host.mode != "rejected":
                add("Not a face", lambda: self.host.mark_faces("rejected"))
        if not main and hasattr(self.host,"collection"):
            add("Toggle star",lambda:self.host.collection("★"),"S")
            add("Add to album…",lambda:self.host.collection(None))
            if self.host.library and str(self.host.folder_filter.currentData()).startswith("@"):
                add("Remove from album",lambda:self.host.collection(self.host.folder_filter.currentData()[1:],True))
        if not main and len(paths)==1 and hasattr(self.host,"inspect_photo"):
            add("People in photo",lambda:self.host.inspect_photo(paths[0]))
            if self.host.current and self.host.face_mode:
                add("Set album cover", self.host.set_cover)
        if len(paths) == 1:
            add("Open", self.open, "Enter")
            add("Show in Explorer", self.show)
            with closing(database_open(self.host.dbpath)) as conn:
                faces = conn.execute(
                    """SELECT f.id,f.thumbnail FROM media_faces f JOIN media_items m ON m.id=f.media_id
                       WHERE m.path=? AND f.model_name=? ORDER BY f.id""",
                    (paths[0], MODEL),
                ).fetchall()
                names = display_map(conn) if isinstance(self.host.dbpath,SessionAlbum) else name_map(conn)
            if not main and faces and (
                not hasattr(self.host, "_current_model_name") or self.host._current_model_name() == MODEL
            ):
                sub = menu.addMenu("Name a face")
                sub.setStyleSheet("QMenu { icon-size: 46px; } QMenu::item { min-height: 48px; }")
                for i, (fid, data) in enumerate(faces, 1):
                    name = names.get(fid, "")
                    a = sub.addAction(QIcon(pix(data)), name or f"Face {i}")
                    a.triggered.connect(
                        lambda checked=False, f=fid, n=name: self.selected_face(paths[0], f, n)
                    )
        if not main and self.host.group_id() is not None:
            add("Write face name...", self.ask_name, "F2")
            add("Separate into new group", self.split)
        if menu.actions():
            menu.addSeparator()
        add("Select all", self.view.selectAll, "Ctrl+A")
        add("Copy", self.clipboard, "Ctrl+C")
        add("Cut", self.begin_cut, "Ctrl+X")
        if self.cut or self.copy:
            add("Paste to folder…", self.paste, "Ctrl+V")
        add("Copy paths", lambda: self.clipboard(True), "Ctrl+Shift+C")
        menu.addSeparator()
        add("Copy to…", lambda: self.transfer("copy"))
        add("Move to…", lambda: self.transfer("move"))
        add("Delete", self.trash, "Del")
        return menu

    def menu(self, pos):
        if self.host.busy():
            return
        index = self.view.indexAt(pos)
        if index.isValid() and not self.view.selectionModel().isSelected(index):
            self.view.setCurrentIndex(index)
            if hasattr(self.view, "selectRow"):
                self.view.selectRow(index.row())
        paths = self.host.selection()
        if paths:
            menu = self.make_menu(paths)
            menu.exec(self.view.viewport().mapToGlobal(pos))
            menu.deleteLater()

# A virtual thumbnail grid and a people list. Only visible images are decoded.













STYLE = """
QWidget { color:#d6dbe3; background:#15181d; font-family:"Segoe UI Variable Text","Segoe UI"; font-size:14px; }
QListView#photos { background:#101317; }
QWidget#rail, QListView#people { background:#1a1e24; }
QWidget#rail { border-right:1px solid #2a3039; }
QWidget#rail QLabel { background:transparent; }
QLabel#section { font-weight:600; color:#e6eaf0; padding:2px 6px; }
QMessageBox QLabel#qt_msgbox_label, QMessageBox QLabel#qt_msgbox_informativelabel { min-width:340px; }
QLabel#heading { font-size:20px; color:#e6eaf0; font-weight:600; background:transparent; }
QLabel#muted { color:#8d97a5; font-size:12px; background:transparent; }
QLabel#empty { color:#8d97a5; font-size:14px; }
QPushButton { color:#dde2ea; font-size:14px; padding:3px 11px; min-height:18px; border:1px solid #3a424e; border-radius:3px; background:qlineargradient(x1:0,y1:0,x2:0,y2:1,stop:0 #2f3640,stop:1 #232930); }
QPushButton:hover { border-color:#5b9bd5; background:qlineargradient(x1:0,y1:0,x2:0,y2:1,stop:0 #38414d,stop:1 #2a313a); }
QPushButton:pressed { background:#1c2128; }
QPushButton#primary { color:#fff; border-color:#2a6399; background:qlineargradient(x1:0,y1:0,x2:0,y2:1,stop:0 #3676b4,stop:1 #2a6399); }
QPushButton#primary:hover { background:#2f6eac; }
QPushButton#danger { color:#ffb3ae; border-color:#9a3a3a; background:#3a1d20; }
QPushButton#danger:hover { border-color:#ff7b72; background:#4d2327; }
QPushButton#ignore { color:#ffc97f; border-color:#8a5a22; background:#2e2418; }
QPushButton#ignore:hover { border-color:#ffb454; background:#3d2f1b; }
QPushButton:checked { color:#fff; border-color:#2a6399; background:#2f6eac; }
QPushButton:disabled { color:#5d6672; border-color:#2a3039; background:#1b1f25; }
QPushButton#row { text-align:left; border:0; border-radius:0; background:transparent; padding:3px 6px; min-height:30px; font-size:14px; font-weight:normal; color:#c4cbd5; }
QPushButton#row:hover { background:#242b34; }
QPushButton#row:checked { color:#fff; background:#245a85; font-weight:bold; }
QPushButton#all { text-align:left; }
QLineEdit { background:#101317; color:#e6eaf0; padding:3px 6px; border:1px solid #6b7686; border-radius:2px; }
QLineEdit:focus { border-color:#5b9bd5; }
QMenu { padding:3px; border:1px solid #3d4552; background:#1d2229; }
QMenu::item { padding:5px 24px 5px 14px; color:#dde2ea; }
QMenu::item:selected { background:#2f6eac; color:#fff; }
QMenu::item:disabled { color:#69727e; }
QMenu::separator { background:#303742; height:1px; margin:3px 6px; }
QWidget#foot { background:#1a1e24; border-top:1px solid #2a3039; }
QWidget#foot QLabel { color:#9aa5b3; background:transparent; font-size:12px; }
QWidget#foot QPushButton { min-height:14px; padding:1px 9px; }
QProgressBar { height:5px; border:0; background:#262c35; border-radius:2px; }
QProgressBar::chunk { border-radius:2px; background:#5b9bd5; }
QSlider::groove:horizontal { height:3px; background:#6b7686; border-radius:1px; }
QSlider { min-height:24px; }
QSlider::handle:horizontal { width:16px; margin:-11px 0; background:#aab4c2; border:1px solid #1a1e24; border-radius:2px; }
QScrollBar:vertical { width:12px; background:#15181d; margin:0px; }
QScrollBar::handle:vertical { min-height:30px; background:#3d4653; border-radius:0px; margin:1px; }
QScrollBar::handle:vertical:hover { background:#566274; }
QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical { height:0; }
QToolTip { color:#e5eef9; background:#1d252f; padding:3px; border:1px solid #455367; }
QPushButton:focus, QPushButton#row:focus { border:2px solid #8cc8ff; padding-left:10px; padding-right:10px; }
QSlider::handle:horizontal:focus { border:2px solid #8cc8ff; }
QPushButton#person { text-align:left; padding:2px 8px; }
QListView::indicator, QCheckBox::indicator { width:14px; height:14px; border:1px solid #9aa5b3; border-radius:3px; background:#101317; }
QListView::indicator:checked, QCheckBox::indicator:checked { border-color:#4f9de0; background:#2f6eac; }
"""


def app_icon():
    pm = QPixmap(64, 64)
    pm.fill(Qt.transparent)
    a = QPainter(pm)
    a.setRenderHint(QPainter.Antialiasing)
    a.setPen(Qt.NoPen)
    a.setBrush(QColor("#78c5fc"))
    a.drawRoundedRect(1, 1, 62, 62, 15, 15)
    a.setPen(QPen(QColor("#112438"), 4, Qt.SolidLine, Qt.RoundCap))
    for x, i in [(14, 1), (50, -1)]:
        for y, j in [(14, 1), (50, -1)]:
            a.drawLine(x, y, x + i * 8, y)
            a.drawLine(x, y, x, y + j * 8)
    a.drawPoint(25, 28)
    a.drawPoint(39, 28)
    a.drawArc(QRect(22, 25, 20, 17), 208 * 16, 124 * 16)
    a.end()
    return QIcon(pm)


from PySide6.QtWidgets import QSlider
from PySide6.QtCore import QRunnable, QThreadPool


class FaceDetail(QRunnable):
    def __init__(self, model, row, stat, generation):
        super().__init__()
        self.model, self.row, self.stat, self.generation = model, row, stat, generation

    def run(self):
        data = None
        try:
            path = Path(self.row.path)
            if same_file(self.stat, path.stat()):
                image, _ = read_rgb(path)
                data = face_crop(image, json.loads(self.row.faces[0][2]), 400) if self.row.face_id else thumbnail(image,320)
        except Exception:
            pass
        try:
            self.model.detail.emit(self.generation, self.row.face_id or self.row.id, data)
        except RuntimeError:
            pass


class ListModel(QAbstractListModel):
    detail = Signal(int, int, object)

    def accept_detail(self, generation, ident, data):
        if generation != self.generation:
            return
        self.pending.discard(ident)
        if ident in self.cache and data:
            self.cache[ident] = pix(data)
        self.parent().viewport().update()

    def clear_detail(self):
        self.generation += 1
        self.pool.clear()
        self.pending.clear()
        self.requested.clear()

    def photo_icon(self,row):
        pm=self.icon(row.id)
        if pm.isNull() and row.id not in self.requested and len(self.pending)<6:
            stat=self.conn.execute("SELECT file_size,mtime FROM media_items WHERE id=?",(row.id,)).fetchone()
            if stat:
                self.requested.add(row.id)
                self.pending.add(row.id)
                self.pool.start(FaceDetail(self,row,dict(stat),self.generation))
        return pm

    def face_icon(self, row):
        ident = row.face_id
        pm = self.icon(ident, True)
        if ident not in self.requested and len(self.pending) < 6:
            self.requested.add(ident)
            try:
                x,y,u,v = json.loads(row.faces[0][2])
                if max(u-x, v-y) > 80:
                    stat = self.conn.execute("SELECT file_size,mtime FROM media_items WHERE id=?", (row.id,)).fetchone()
                    self.pending.add(ident)
                    self.pool.start(FaceDetail(self, row, dict(stat), self.generation))
            except Exception:
                self.pending.discard(ident)
        return pm

    def __init__(self, kind, parent):
        super().__init__(parent)
        self.kind = kind
        self.rows = []
        self.suggested = {}
        self.conn = None
        self.cache = OrderedDict()
        self.caches = {}
        self.cached_kind = None
        self.pool = QThreadPool(self)
        self.pool.setMaxThreadCount(2)
        self.generation = 0
        self.pending, self.requested = set(), set()
        self.detail.connect(self.accept_detail, Qt.QueuedConnection)

    def use_cache(self, kind):
        if self.cached_kind != kind:
            if self.cached_kind is None:
                self.caches[kind] = self.cache
            self.cache = self.caches.setdefault(kind, OrderedDict())
            self.cached_kind = kind

    def forget(self, changed):
        """Drop only the thumbnails whose picture changed."""
        for kind, ident in changed:
            cache = self.caches.get(kind)
            if cache is not None:
                cache.pop(ident, None)

    def remove_at(self, indexes):
        if len(indexes) > 50:
            drop = set(indexes)
            self.reset([row for i, row in enumerate(self.rows) if i not in drop])
            return
        for i in sorted(indexes, reverse=True):
            self.beginRemoveRows(QModelIndex(), i, i)
            del self.rows[i]
            self.endRemoveRows()

    def reset(self, rows):
        self.clear_detail()
        self.beginResetModel()
        self.rows = rows
        self.endResetModel()

    def flags(self,index):
        flags=super().flags(index)
        if self.kind=="photos" and index.isValid():
            flags|=Qt.ItemIsDragEnabled
        if self.kind=="people" and index.isValid():
            flags|=Qt.ItemIsDropEnabled
        return flags

    def rowCount(self, parent=QModelIndex()):
        return 0 if parent.isValid() else len(self.rows)

    def data(self, index, role=Qt.DisplayRole):
        if not index.isValid() or index.row() >= len(self.rows):
            return None
        item = self.rows[index.row()]
        if role in (Qt.DisplayRole, Qt.AccessibleTextRole):
            return item.title if self.kind == "people" else os.path.basename(item.path)
        if role == Qt.ToolTipRole:
            if self.kind == "people":
                more = self.suggested.get(item.id, 0) if item.name else 0
                return (f"{item.title}   |   {item.count:,} photos   |   {item.named:,} named faces"
                        + (f"   |   {more:,} suggestions" if more else ""))
            names = ", ".join(f[3] for f in item.faces if f[3])
            reason=getattr(self,"reasons",{}).get(item.face_id)
            return "\n".join(x for x in (reason,names,item.path) if x)
        return None

    def icon(self, ident, face=False):
        if ident in self.cache:
            self.cache.move_to_end(ident)
            return self.cache[ident]
        table = "media_faces" if face or self.kind == "people" else "media_items"
        try:
            row = self.conn.execute(f"SELECT thumbnail FROM {table} WHERE id=?", (ident,)).fetchone()
            pm = pix(row[0] if row else None)
        except Exception:
            return QPixmap()
        self.cache[ident] = pm
        if len(self.cache) > 320:
            removed, _ = self.cache.popitem(last=False)
            self.requested.discard(removed)
        return pm


def rounded(painter, r, pm, radius=6, crop=False):
    if not pm or pm.isNull():
        return r
    mode = Qt.KeepAspectRatioByExpanding if crop else Qt.KeepAspectRatio
    target = QRect(r.topLeft(), pm.size().scaled(r.size(), mode))
    target.moveCenter(r.center())
    painter.save()
    clip = QPainterPath()
    clip.addRoundedRect(QRectF(r), radius, radius)
    painter.setClipPath(clip)
    painter.drawPixmap(target, pm)
    painter.restore()
    return target


BLUE = "#4f9de0"


def _canvas(w, h=None):
    pm = QPixmap(w, h or w)
    pm.fill(Qt.transparent)
    return pm


def icon_person(badge=False, size=22):
    pm = _canvas(size)
    a = QPainter(pm)
    a.setRenderHint(QPainter.Antialiasing)
    a.setPen(Qt.NoPen)
    a.setBrush(QColor("#6fb0e8"))
    a.drawEllipse(QRectF(size * .26, size * .1, size * .4, size * .38))
    a.drawRoundedRect(QRectF(size * .1, size * .54, size * .72, size * .38), size * .14, size * .14)
    if badge:
        a.setBrush(QColor("#f08a1c"))
        a.drawEllipse(QRectF(size * .58, 0, size * .42, size * .42))
        a.setPen(QColor("white"))
        f = QFont()
        f.setPixelSize(int(size * .34))
        f.setBold(True)
        a.setFont(f)
        a.drawText(QRectF(size * .58, 0, size * .42, size * .42), Qt.AlignCenter, "?")
    a.end()
    return QIcon(pm)


def icon_photo(size=22):
    pm = _canvas(size)
    a = QPainter(pm)
    a.setRenderHint(QPainter.Antialiasing)
    a.setPen(QPen(QColor("#6fb0e8"), 1.6))
    a.setBrush(QColor("#243445"))
    a.drawRect(QRectF(size * .1, size * .18, size * .8, size * .64))
    a.setPen(Qt.NoPen)
    a.setBrush(QColor("#6fb0e8"))
    a.drawPolygon([QPoint(int(size * .16), int(size * .76)), QPoint(int(size * .4), int(size * .44)), QPoint(int(size * .56), int(size * .64)), QPoint(int(size * .68), int(size * .52)), QPoint(int(size * .86), int(size * .76))])
    a.end()
    return QIcon(pm)


def icon_import(size=18):
    pm = _canvas(size)
    a = QPainter(pm)
    a.setRenderHint(QPainter.Antialiasing)
    a.setPen(QPen(QColor("#6fb0e8"), 2, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
    a.drawLine(size // 2, 2, size // 2, int(size * .62))
    a.drawLine(int(size * .3), int(size * .44), size // 2, int(size * .64))
    a.drawLine(int(size * .7), int(size * .44), size // 2, int(size * .64))
    a.drawLine(2, int(size * .86), size - 2, int(size * .86))
    a.end()
    return QIcon(pm)


def icon_section(size=16):
    pm = _canvas(size)
    a = QPainter(pm)
    a.setRenderHint(QPainter.Antialiasing)
    a.setPen(QPen(QColor("#4a525e"), 1.5))
    a.setBrush(QColor("#6fbf3b"))
    a.drawEllipse(QRectF(1, 1, size - 2, size - 2))
    a.setPen(Qt.NoPen)
    a.setBrush(QColor("#1d5a10"))
    a.drawPolygon([QPoint(int(size * .3), int(size * .38)), QPoint(int(size * .7), int(size * .38)), QPoint(size // 2, int(size * .7))])
    a.end()
    return QIcon(pm)


def silhouette(size=30):
    pm = QPixmap(size, size)
    pm.fill(QColor("#2a3340"))
    a = QPainter(pm)
    a.setRenderHint(QPainter.Antialiasing)
    a.setPen(Qt.NoPen)
    a.setBrush(QColor("#6f7f95"))
    a.drawEllipse(QRectF(size * .33, size * .16, size * .34, size * .36))
    a.drawRoundedRect(QRectF(size * .16, size * .56, size * .68, size * .5), size * .2, size * .2)
    a.end()
    return QIcon(pm)


def draw_shadow(p, rect):
    p.save()
    p.setPen(Qt.NoPen)
    for k, alpha in enumerate((46, 30, 16)):
        p.setBrush(QColor(0, 0, 0, alpha))
        p.drawRect(rect.translated(2, 2).adjusted(-k, -k, k, k))
    p.restore()


def shadowed(pm, side):
    out = _canvas(side + 6)
    a = QPainter(out)
    box = QRect(1, 1, side, side)
    draw_shadow(a, box)
    big = pm.scaled(side, side, Qt.KeepAspectRatioByExpanding, Qt.SmoothTransformation)
    a.drawPixmap(box, big, QRect((big.width() - side) // 2, (big.height() - side) // 2, side, side))
    a.end()
    return out


def decision_rects(img, count=2):
    y = img.bottom() - 30
    if count == 3:
        return (QRect(img.left() + 6, y, 24, 24), QRect(img.center().x() - 12, y, 24, 24), QRect(img.right() - 29, y, 24, 24))
    return (QRect(img.left() + 6, y, 24, 24), QRect(img.right() - 29, y, 24, 24))


def draw_badge(p, rc, kind):
    fill = {"yes": "#3f9b3f", "no": "#c0392b", "ignore": "#6b7480", "name": "#2f6eac", "restore": "#3f9b3f"}[kind]
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    box = QRectF(rc).adjusted(1, 1, -1, -1)
    p.setPen(QPen(QColor("#ffffff"), 2))
    p.setBrush(QColor(fill))
    p.drawEllipse(box)
    cx, cy = box.center().x(), box.center().y()
    p.setPen(QPen(QColor("#ffffff"), 2.2, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
    p.setBrush(Qt.NoBrush)
    L = lambda x1, y1, x2, y2: p.drawLine(QLineF(cx + x1, cy + y1, cx + x2, cy + y2))
    if kind == "yes":
        L(-4.5, 0.5, -1, 4); L(-1, 4, 5, -3.5)
    elif kind == "no":
        L(-4, -4, 4, 4); L(-4, 4, 4, -4)
    elif kind == "ignore":
        p.drawEllipse(QPointF(cx, cy), 5.2, 5.2)
        L(-3.7, 3.7, 3.7, -3.7)
    elif kind == "name":
        L(-5, 0, 5, 0); L(0, -5, 0, 5)
    else:
        L(5, 0, -5, 0); L(-5, 0, -1, -4); L(-5, 0, -1, 4)
    p.restore()


def icon_ignore(size=18):
    pm = _canvas(size)
    a = QPainter(pm)
    draw_badge(a, QRect(0, 0, size, size), "ignore")
    a.end()
    return QIcon(pm)


def icon_noface(size=30):
    pm = _canvas(size)
    a = QPainter(pm)
    a.setRenderHint(QPainter.Antialiasing)
    a.setPen(QPen(QColor("#6fb0e8"), 1.6, Qt.DashLine))
    a.drawEllipse(QRectF(size * .2, size * .12, size * .6, size * .76))
    a.end()
    return QIcon(pm)


class IconButton(QPushButton):
    def __init__(self, icon_for):
        super().__init__()
        self.icon_for = icon_for
        self.setIconSize(QSize(16, 16))
        self.setCursor(Qt.PointingHandCursor)

    def setText(self, text):
        super().setText(text)
        self.setIcon(self.icon_for(text))


class Delegate(QStyledItemDelegate):
    def __init__(self, view):
        super().__init__(view)
        self.gid = None

    def sizeHint(self, option, index):
        return self.parent().gridSize() if index.model().kind == "photos" else QSize(160, 40)

    def paint(self, p, option, index):
        model = index.model()
        row = model.rows[index.row()]
        chosen = bool(option.state & QStyle.State_Selected) or getattr(model,"drop_row",-1)==index.row()
        hover = bool(option.state & QStyle.State_MouseOver)
        p.save()
        p.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
        try:
            p.setPen(Qt.NoPen)
            r = option.rect.adjusted(4, 4, -4, -4)
            if model.kind == "people":
                r = option.rect.adjusted(0, 1, 0, -1)
                if chosen:
                    p.setBrush(QColor("#245a85"))
                    p.drawRect(r)
                elif hover:
                    p.setBrush(QColor("#242b34"))
                    p.drawRect(r)
                thumb = QRect(r.x() + 6, r.y() + 3, 30, 30)
                draw_shadow(p, thumb)
                rounded(p, thumb, model.icon(row.cover), 0, True)
                if option.state & QStyle.State_HasFocus:
                    p.setBrush(Qt.NoBrush)
                    p.setPen(QPen(QColor("#8cc8ff"), 2))
                    p.drawRect(r.adjusted(1, 1, -1, -1))
                ft = QFont(option.font)
                ft.setPixelSize(14)
                ft.setWeight(QFont.Bold if chosen else QFont.Normal)
                p.setFont(ft)
                p.setPen(QColor("#ffffff" if chosen else "#c4cbd5"))
                text = r.adjusted(46, 0, -6, 0)
                number = f"{row.count:,}"
                fm = QFontMetrics(ft)
                wide = fm.horizontalAdvance(number)
                more = getattr(model, "suggested", {}).get(row.id, 0)
                pill = QRect()
                if more:
                    label = f"{more:,}" if more < 10000 else f"{more / 1000:.0f}k"
                    pill = QRect(0, 0, fm.horizontalAdvance(label) + 14, 18)
                    pill.moveCenter(QPoint(text.right() - wide - 8 - pill.width() // 2, r.center().y()))
                    p.setBrush(QColor("#ffffff" if chosen else "#2f6eac"))
                    p.drawRoundedRect(pill, 9, 9)
                    p.setPen(QColor("#245a85" if chosen else "#ffffff"))
                    ft.setWeight(QFont.Bold)
                    p.setFont(ft)
                    p.drawText(pill, Qt.AlignCenter, label)
                    ft.setWeight(QFont.Bold if chosen else QFont.Normal)
                    p.setFont(ft)
                room = text.width() - wide - 8 - (pill.width() + 8 if more else 0)
                p.setPen(QColor("#ffffff" if chosen else ("#c4cbd5" if row.name else "#93a0b0")))
                p.drawText(text, Qt.AlignLeft | Qt.AlignVCenter, fm.elidedText(row.title, Qt.ElideRight, room))
                p.setPen(QColor("#ffffff" if chosen else "#8d97a5"))
                p.drawText(text, Qt.AlignRight | Qt.AlignVCenter, number)
                return
            suggesting = getattr(model,"suggesting",False)
            bare = bool(row.face_id) and not suggesting
            img = r.adjusted(7, 7, -7, -7 if (bare or suggesting) else -29)
            grow = 0
            if hover and hasattr(self.parent(), "hover_alpha"):
                grow = round(5 * self.parent().hover_alpha(index))
            pic = img.adjusted(-grow, -grow, grow, grow)
            draw_shadow(p, pic)
            p.setBrush(QColor("#0c0e11"))
            p.drawRect(pic)
            if row.face_id:
                rounded(p, pic, model.face_icon(row), 0, True)
            else:
                dest = rounded(p, pic, model.photo_icon(row), 0)
            alpha = 1.0 if chosen or not hasattr(self.parent(), "hover_alpha") else self.parent().hover_alpha(index)
            focused = bool(option.state & QStyle.State_HasFocus)
            if focused and not chosen:
                p.setBrush(Qt.NoBrush)
                p.setPen(QPen(QColor("#8cc8ff"), 2, Qt.DashLine))
                p.drawRect(pic.adjusted(-3, -3, 2, 2))
            if chosen or hover:
                p.setOpacity(alpha)
                p.setBrush(Qt.NoBrush)
                p.setPen(QPen(QColor(BLUE if chosen else "#7fb0d6"), 3 if chosen else 2))
                p.drawRect(pic.adjusted(-1, -1, 0, 0))
                p.setOpacity(1.0)
            if not row.face_id and dest is not None and self.gid is not None and row.w and row.h:
                p.save()
                p.setClipRect(img)
                for _, gid, box, _name in row.faces:
                    if gid != self.gid or not box:
                        continue
                    try:
                        x, y, u, v = map(float, json.loads(box))
                        area = QRectF(
                            dest.left() + x * dest.width() / row.w,
                            dest.top() + y * dest.height() / row.h,
                            (u - x) * dest.width() / row.w,
                            (v - y) * dest.height() / row.h,
                        )
                        p.setBrush(Qt.NoBrush)
                        p.setPen(QPen(QColor(0, 0, 0, 170), 3))
                        p.drawRect(area)
                        p.setPen(QPen(QColor("#6bffdc"), 1.5))
                        p.drawRect(area)
                    except (TypeError, ValueError):
                        continue
                p.restore()
            p.setPen(QColor("#aab4c2"))
            ft = QFont(option.font)
            ft.setPixelSize(12)
            p.setFont(ft)
            caption = r.adjusted(8, r.height() - 28, -8, -1)
            names = list(dict.fromkeys(f[3] for f in row.faces if f[3]))
            if names:
                p.setPen(QColor("#6fb3e8"))
                ft.setWeight(QFont.DemiBold)
                p.setFont(ft)
            label = QFontMetrics(ft).elidedText(", ".join(names) or index.data(), Qt.ElideMiddle, caption.width())
            p.setOpacity(alpha)
            if suggesting:
                if hover or chosen:
                    for kind, rc in zip(("yes", "ignore", "no"), decision_rects(img, 3)):
                        draw_badge(p, rc, kind)
            elif bare and (hover or chosen):
                stacks = getattr(model, "stack_counts", {})
                queue = getattr(model, "queue", "")
                name_rc, ignore_rc = decision_rects(img)
                if row.face_id in stacks:
                    draw_badge(p, ignore_rc, "ignore")
                elif queue == "Ignored":
                    draw_badge(p, ignore_rc, "restore")
                elif queue:
                    draw_badge(p, name_rc, "name")
                    draw_badge(p, ignore_rc, "ignore")
            elif not bare:
                p.setOpacity(1.0)
                queue=getattr(model,"queue","")
                if queue:
                    p.setPen(QColor("#8fb8e3"))
                    p.drawText(caption.adjusted(0,0,-32,0),Qt.AlignCenter,"Add a name")
                    p.setPen(QColor("#8d97a5"))
                    p.drawText(caption,Qt.AlignRight|Qt.AlignVCenter,"Undo" if queue=="Ignored" else "×")
                else:
                    if getattr(model,"active_name","") and row.face_id:
                        if names==[model.active_name]:
                            label=os.path.basename(row.path)
                            label=QFontMetrics(ft).elidedText(label,Qt.ElideMiddle,caption.width())
                        elif not names:
                            label="Untagged"
                            p.setPen(QColor("#d98a1c"))
                    p.drawText(caption, Qt.AlignCenter, label)
            uncertain = row.face_id in getattr(model, "doubtful", ())
            stack=getattr(model,"stack_counts",{}).get(row.face_id)
            if stack or len(row.faces) > 1 or uncertain:
                t = f"{stack} · Open group" if stack else ("?" if uncertain else f"{len(row.faces)} faces")
                chip = QRect(img.x() + 4, img.y() + 4, QFontMetrics(ft).horizontalAdvance(t) + 12, 21)
                p.setBrush(QColor(20, 24, 30, 215))
                p.setPen(Qt.NoPen)
                p.drawRoundedRect(chip, 5, 5)
                p.setPen(QColor("#e6eaf0"))
                p.drawText(chip, Qt.AlignCenter, t)
            if row.path in getattr(model,"stars",()):
                p.setPen(QColor("#e8a400"))
                ft.setPixelSize(21)
                p.setFont(ft)
                p.drawText(img.adjusted(6,0,0,-3),Qt.AlignLeft|Qt.AlignBottom,"★")
            if chosen:
                x, y = img.right() - 14, img.top() + 14
                p.setBrush(QColor("#2f6eac"))
                p.setPen(Qt.NoPen)
                p.drawEllipse(x - 10, y - 10, 21, 21)
                p.setPen(QPen(QColor("#ffffff"), 2, Qt.SolidLine, Qt.RoundCap))
                p.drawLine(x - 5, y, x - 1, y + 4)
                p.drawLine(x - 1, y + 4, x + 6, y - 4)
        finally:
            p.restore()


# Motion tokens (UI UX Pro Max §7): exits are about two thirds of an entrance.
MOTION_ENTER = 220
MOTION_EXIT = 150
MOTION_TRAVEL = 300  # long path: a face flying to the sidebar


def motion_on():
    """False when Windows "Animation effects" is switched off."""
    try:
        import ctypes
        on = ctypes.c_int(1)
        ctypes.windll.user32.SystemParametersInfoW(0x1042, 0, ctypes.byref(on), 0)
        return bool(on.value)
    except (AttributeError, OSError):
        return True


def animate_away(label, duration, end=None, curve="InCubic", fade_from=0.0):
    """Move and fade an overlay picture, then delete it. The fade starts after fade_from of the run."""
    from PySide6.QtCore import QEasingCurve, QParallelAnimationGroup, QPropertyAnimation
    from PySide6.QtWidgets import QGraphicsOpacityEffect
    if not motion_on():
        label.deleteLater()
        return
    label.setAttribute(Qt.WA_TransparentForMouseEvents)
    effect = QGraphicsOpacityEffect(label)
    label.setGraphicsEffect(effect)
    group = QParallelAnimationGroup(label)
    fade = QPropertyAnimation(effect, b"opacity", group)
    fade.setStartValue(1.0)
    fade.setKeyValueAt(fade_from, 1.0)
    fade.setEndValue(0.0)
    fade.setDuration(duration)
    group.addAnimation(fade)
    if end is not None:
        move = QPropertyAnimation(label, b"geometry", group)
        move.setStartValue(label.geometry())
        move.setEndValue(end)
        move.setDuration(duration)
        move.setEasingCurve(getattr(QEasingCurve, curve))
        group.addAnimation(move)
    group.finished.connect(label.deleteLater)
    label.show()
    label.raise_()
    group.start()


def snapshot(widget, rect, parent, at):
    label = QLabel(parent)
    label.setPixmap(widget.grab(rect))
    label.setScaledContents(True)
    label.setStyleSheet("background:transparent;")
    label.setGeometry(QRect(at, rect.size()))
    return label


class Gallery(QListView):
    hover_row = -1
    hover_step = 1.0

    def hover_alpha(self, index):
        return self.hover_step if index.row() == self.hover_row else 1.0

    def hover_to(self, row):
        if row == self.hover_row:
            return
        if not hasattr(self, "hover_anim"):
            from PySide6.QtCore import QVariantAnimation
            self.hover_anim = QVariantAnimation(self)
            self.hover_anim.setStartValue(0.0)
            self.hover_anim.setEndValue(1.0)
            self.hover_anim.setDuration(MOTION_EXIT)
            self.hover_anim.valueChanged.connect(self.hover_tick)
        self.hover_row = row
        self.hover_anim.stop()
        if not motion_on():
            self.hover_tick(1.0)
            return
        self.hover_step = 0.0
        self.hover_anim.start()

    def hover_tick(self, value):
        self.hover_step = float(value)
        self.viewport().update()

    def mouseMoveEvent(self, event):
        index = self.indexAt(event.position().toPoint())
        self.hover_to(index.row() if index.isValid() else -1)
        super().mouseMoveEvent(event)

    def leaveEvent(self, event):
        self.hover_to(-1)
        super().leaveEvent(event)

    def ghost(self, rows, kind="ignore", target=None):
        """Animate the tiles that are about to leave: yes flies to the person, no slides off, ignore drops."""
        if not self.isVisible():
            return
        view = self.viewport()
        window = self.window()
        rects = [self.visualRect(self.data_model.index(i)) for i in rows]
        rects = [rc for rc in rects if rc.isValid() and rc.intersects(view.rect())][:60]
        labels = [snapshot(view, rc, window, view.mapTo(window, rc.topLeft())) for rc in rects]
        for label in labels:
            start = label.geometry()
            if kind == "yes" and target is not None:
                animate_away(label, MOTION_TRAVEL, QRect(target.x() - 10, target.y() - 10, 20, 20), "InOutCubic", 0.8)
            elif kind == "no":
                animate_away(label, MOTION_EXIT, start.translated(start.width() // 2, 0))
            else:
                small = start.adjusted(start.width() // 4, start.height() // 4, -(start.width() // 4), -(start.height() // 4))
                animate_away(label, MOTION_EXIT, small.translated(0, start.height() // 2))

    def smooth_scroll(self, delta):
        from PySide6.QtCore import QEasingCurve, QPropertyAnimation
        bar = self.verticalScrollBar()
        if not hasattr(self, "scroll_anim"):
            self.scroll_anim = QPropertyAnimation(bar, b"value", self)
            self.scroll_anim.setDuration(MOTION_ENTER)
            self.scroll_anim.setEasingCurve(QEasingCurve.OutCubic)
        running = self.scroll_anim.state() == QPropertyAnimation.Running
        base = self.scroll_anim.endValue() if running else bar.value()
        target = max(bar.minimum(), min(bar.maximum(), int(base - delta * 1.5)))
        self.scroll_anim.stop()
        self.scroll_anim.setStartValue(bar.value())
        self.scroll_anim.setEndValue(target)
        self.scroll_anim.start()

    def startDrag(self,actions):
        if not (hasattr(self,"inline") or self.data_model.suggesting) or self.window().busy():
            return
        from PySide6.QtGui import QDrag
        from PySide6.QtCore import QMimeData,QUrl
        drag=QDrag(self)
        mime=QMimeData()
        paths=dict.fromkeys(self.data_model.rows[i.row()].path for i in self.selectedIndexes())
        if not paths: return
        mime.setUrls([QUrl.fromLocalFile(p) for p in paths])
        drag.setMimeData(mime)
        drag.exec(Qt.CopyAction)

    def drop_group(self,event):
        w=getattr(self,"destination",None)
        if not w or event.source() not in (w.grid,w.suggest) or w.locked() or w.mode!="faces":
            return
        idx=self.indexAt(event.position().toPoint())
        if not idx.isValid(): return
        person=self.data_model.rows[idx.row()]
        source=event.source()
        faces=[source.data_model.rows[i.row()] for i in source.selectedIndexes()]
        if source is w.suggest:
            return (w,person,faces) if person.id>0 and person.name and faces else None
        if not w.face_mode:
            # Whole photos: each one is judged in dropEvent.
            return (w,person,faces) if person.id>0 and faces else None
        if person.id<=0 or not faces or any(p.faces[0][3] or p.faces[0][1]==person.id for p in faces):
            return
        return w,person,faces

    def dragEnterEvent(self,event):
        if hasattr(self,"destination") and event.source() in (self.destination.grid,self.destination.suggest):
            event.acceptProposedAction()
        else: event.ignore()

    def dragMoveEvent(self,event):
        idx=self.indexAt(event.position().toPoint())
        if self.drop_group(event):
            self.data_model.drop_row=idx.row()
            event.acceptProposedAction()
        else:
            self.data_model.drop_row=-1
            event.ignore()
        self.viewport().update()

    def dragLeaveEvent(self,event):
        self.data_model.drop_row=-1
        self.viewport().update()
        super().dragLeaveEvent(event)

    def dropEvent(self,event):
        self.data_model.drop_row=-1
        self.viewport().update()
        result=self.drop_group(event)
        if not result:
            event.ignore()
            return
        w,person,faces=result
        if not w.scan_ready():
            event.ignore()
            return
        if event.source() is w.suggest:
            event.acceptProposedAction()
            # After the drag has ended: the tiles it came from are about to go.
            QTimer.singleShot(0, lambda: w.assign_to(person.name,faces))
            return
        if not w.face_mode:
            event.acceptProposedAction()
            w.assign_photos(person,faces)
            return
        fids=[p.face_id for p in faces]
        counts=w.grid.data_model.stack_counts
        if counts and w.queue:
            gids={p.faces[0][1] for p in faces if p.face_id in counts}
            fids=list(dict.fromkeys(fids+[f[0] for _,f in w.buckets[w.queue] if f[1] in gids]))
        decide_faces(w.dbpath,person.id,fids,True)
        w.undo_order.append("face")
        event.acceptProposedAction()
        w.current=None if w.queue else person
        w.reload()
        w.status(f"Added {len(fids):,} to {person.title}. Ctrl+Z to undo.")

    def mouseReleaseEvent(self,event):
        super().mouseReleaseEvent(event)
        stacks = getattr(self.data_model, "stack_counts", {})
        queue = getattr(self.data_model, "queue", "")
        if (stacks or queue) and event.button() == Qt.LeftButton and not event.modifiers():
            pos = event.position().toPoint()
            idx = self.indexAt(pos)
            if not idx.isValid():
                return
            row = self.data_model.rows[idx.row()]
            img = self.visualRect(idx).adjusted(4, 4, -4, -4).adjusted(7, 7, -7, -7)
            name_rc, ignore_rc = decision_rects(img)
            if ignore_rc.contains(pos):
                self.inline(idx, True)
            elif row.face_id in stacks:
                self.inline(idx, False)
            elif name_rc.contains(pos) and queue != "Ignored":
                self.inline(idx, False)

    def __init__(self, kind):
        super().__init__()
        self.setObjectName(kind)
        self.zoom = None
        self.data_model = ListModel(kind, self)
        self.setModel(self.data_model)
        self.delegate = Delegate(self)
        self.setItemDelegate(self.delegate)
        self.setEditTriggers(QAbstractItemView.NoEditTriggers)
        self.setUniformItemSizes(True)
        self.setMouseTracking(True)
        self.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        self.setVerticalScrollMode(QAbstractItemView.ScrollPerPixel)
        self.setSpacing(0)
        if kind == "people":
            self.setSelectionMode(QAbstractItemView.ExtendedSelection)
        if kind == "photos":
            self.setViewMode(QListView.IconMode)
            self.setMovement(QListView.Static)
            self.setResizeMode(QListView.Adjust)
            self.setSelectionMode(QAbstractItemView.ExtendedSelection)
            self.setSelectionRectVisible(True)
            self.setVerticalScrollBarPolicy(Qt.ScrollBarAlwaysOn)
            self.setDragEnabled(False)
            self.setAcceptDrops(False)
            self.setWordWrap(False)
        self.setAccessibleName("People" if kind == "people" else "Photos")

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self.fit_tiles()

    def wheelEvent(self, event):
        if self.zoom is not None and event.modifiers() & Qt.ControlModifier:
            self.zoom.setValue(self.zoom.value() + (20 if event.angleDelta().y() > 0 else -20))
            event.accept()
            return
        delta = event.angleDelta().y()
        # Wheel notches are animated; touchpads already scroll smoothly.
        if delta and motion_on() and event.pixelDelta().isNull() and self.verticalScrollMode() == QAbstractItemView.ScrollPerPixel:
            self.smooth_scroll(delta)
            event.accept()
            return
        super().wheelEvent(event)

    def fit_tiles(self):
        if self.objectName() == "photos":
            width = max(130, self.viewport().width())
            columns = max(1, int(width / (self.zoom.value() if self.zoom else 200) + 0.25))
            tile = width // columns
            wanted = QSize(tile, tile + 25)
            self.setViewportMargins(0, 0, 0, 0)
            self.setSpacing(0)
            if self.gridSize() != wanted:
                self.setGridSize(wanted)

# Native Windows folder selection without an additional Python package.




def windows_photo_folders(owner: int) -> list[str]:
    """Run IFileOpenDialog on the owning GUI thread. Cancel returns an empty list."""
    import ctypes as ct
    from contextlib import contextmanager
    from uuid import UUID

    ptr, uint, hr = ct.c_void_p, ct.c_uint32, ct.c_int32
    out_ptr = ct.POINTER(ptr)
    ole = ct.WinDLL("ole32.dll")
    ole.CoInitializeEx.argtypes = (ptr, uint)
    ole.CoInitializeEx.restype = hr
    ole.CoCreateInstance.argtypes = (ptr, ptr, uint, ptr, out_ptr)
    ole.CoCreateInstance.restype = hr
    ole.CoTaskMemFree.argtypes = (ptr,)
    ole.CoTaskMemFree.restype = None
    ole.CoUninitialize.argtypes = ()
    ole.CoUninitialize.restype = None

    def guid(value):
        return (ct.c_ubyte * 16).from_buffer_copy(UUID(value).bytes_le)

    def check(result):
        if result < 0:
            raise OSError(f"Windows folder dialog failed (0x{result & 0xFFFFFFFF:08X})")

    def method(obj, slot, *types):
        # Slot order follows the Windows SDK ShObjIdl_core.h COM interfaces.
        vtable = ct.cast(obj, ct.POINTER(out_ptr))[0]
        return ct.WINFUNCTYPE(hr, ptr, *types)(vtable[slot])

    @contextmanager
    def interface():
        obj = ptr()
        try:
            yield obj
        finally:
            if obj:
                method(obj, 2)(obj)  # IUnknown::Release

    clsid = guid("DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7")  # FileOpenDialog
    iid = guid("D57C7288-D4AD-4768-BE02-9D969532D960")  # IFileOpenDialog
    client = guid("0709992A-0E65-4E5D-AAC4-BEDF56C67E0D")  # Separate history from other Python apps
    check(ole.CoInitializeEx(None, 2))  # COINIT_APARTMENTTHREADED
    try:
        with interface() as dialog, interface() as results:
            check(ole.CoCreateInstance(clsid, None, 1, iid, ct.byref(dialog)))
            check(method(dialog, 24, ptr)(dialog, client))  # SetClientGuid
            options = uint()
            check(method(dialog, 10, ct.POINTER(uint))(dialog, ct.byref(options)))  # GetOptions
            # FOS_NOCHANGEDIR, PICKFOLDERS, FORCEFILESYSTEM, ALLOWMULTISELECT, PATHMUSTEXIST.
            flags = options.value | 0x8 | 0x20 | 0x40 | 0x200 | 0x800
            check(method(dialog, 9, uint)(dialog, flags))  # SetOptions
            check(method(dialog, 17, ct.c_wchar_p)(dialog, "Select photo folders"))  # SetTitle
            shown = method(dialog, 3, ptr)(dialog, owner)  # IModalWindow::Show
            if shown & 0xFFFFFFFF == 0x800704C7:  # HRESULT_FROM_WIN32(ERROR_CANCELLED)
                return []
            check(shown)
            check(method(dialog, 27, out_ptr)(dialog, ct.byref(results)))  # GetResults
            count = uint()
            check(method(results, 7, ct.POINTER(uint))(results, ct.byref(count)))  # GetCount
            folders = []
            for index in range(count.value):
                with interface() as item:
                    check(method(results, 8, uint, out_ptr)(results, index, ct.byref(item)))  # GetItemAt
                    path = ptr()
                    try:
                        # IShellItem::GetDisplayName(SIGDN_FILESYSPATH)
                        check(method(item, 5, uint, out_ptr)(item, 0x80058000, ct.byref(path)))
                        folders.append(ct.wstring_at(path))
                    finally:
                        if path:
                            ole.CoTaskMemFree(path)
            return folders
    finally:
        ole.CoUninitialize()

# The standalone, face-first album browser.












































class Job(QThread):
    progress = Signal(int, int, str)

    def __init__(self, work, parent):
        super().__init__(parent)
        self.work = work
        self.result = None
        self.error = ""
        self.last = 0

    def advance(self, n, total, text):
        t = time.monotonic()
        if t - self.last > 0.10 or n == total or text.startswith("Loading"):
            self.progress.emit(n, total, text)
            self.last = t

    def run(self):
        try:
            self.result = self.work(self.advance, self.isInterruptionRequested)
        except Exception:
            self.error = traceback.format_exc()


class FolderPicker(QFileDialog):
    """Multiple folder selection for non-Windows desktops only."""

    def __init__(self, parent, start):
        super().__init__(parent, "Select photo folders", str(start))
        self.setOption(QFileDialog.DontUseNativeDialog, True)
        self.setFileMode(QFileDialog.Directory)
        self.setOption(QFileDialog.ShowDirsOnly, True)
        self.setLabelText(QFileDialog.Accept, "Scan")
        self.views = []
        for cls, name in [(QListView, "listView"), (QTreeView, "treeView")]:
            view = self.findChild(cls, name)
            if view:
                view.setSelectionMode(QAbstractItemView.ExtendedSelection)
                self.views.append(view)
        self.roots = []

    def accept(self):
        for view in self.views:
            if view.isVisible():
                self.roots = [view.model().filePath(idx) for idx in view.selectionModel().selectedRows(0)]
                if self.roots:
                    break
        if not self.roots:
            self.roots = self.selectedFiles()
        self.roots = [p for p in self.roots if Path(p).is_dir()]
        if self.roots:
            QDialog.accept(self)


_top_session = None


def top_matches(a, b, k):
    """For every row of a, its k highest similarities to the rows of b. On the graphics card when it pays."""
    import numpy as np
    global _top_session
    k = min(k, len(b))
    if len(a) * len(b) > 2e7 and _top_session is not False:
        try:
            if _top_session is None:
                _configure_cuda()
                import onnxruntime as ort
                from onnx import TensorProto as T, helper
                value = helper.make_tensor_value_info
                graph = helper.make_graph(
                    [helper.make_node("MatMul", ["a", "b"], ["s"]),
                     helper.make_node("TopK", ["s", "k"], ["v", "i"], axis=1)], "top",
                    [value("a", T.FLOAT, ["n", 512]), value("b", T.FLOAT, [512, "m"]), value("k", T.INT64, [1])],
                    [value("v", T.FLOAT, ["n", "k"])])
                model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
                model.ir_version = 9
                session = ort.InferenceSession(model.SerializeToString(),
                                               providers=["CUDAExecutionProvider", "CPUExecutionProvider"])
                _top_session = session if "CUDAExecutionProvider" in session.get_providers() else False
            if _top_session:
                turned, count = np.ascontiguousarray(b.T), np.array([k], dtype=np.int64)
                return np.concatenate([_top_session.run(["v"], {"a": np.ascontiguousarray(a[i:i + 8192]),
                                       "b": turned, "k": count})[0] for i in range(0, len(a), 8192)])
        except Exception:
            pass   # busy or missing card: the processor gives the same answer, slower
    best = np.full((len(a), k), -1., dtype=np.float32)
    for i in range(0, len(a), 2048):
        for j in range(0, len(b), 4096):
            pool = np.concatenate((best[i:i + 2048], a[i:i + 2048] @ b[j:j + 4096].T), axis=1)
            pool.partition(-k, axis=1)
            best[i:i + 2048] = pool[:, -k:]
    return best


SUGGEST_LIKENESS = .35   # the weakest match worth asking about
ODD_REFERENCE = .30      # a reference this unlike its own person is left out of the matching


def match_scores(samples,vectors):
    samples=np.asarray(samples,dtype=np.float32)
    vectors=np.asarray(vectors,dtype=np.float32)
    samples=samples/np.maximum(np.linalg.norm(samples,axis=1,keepdims=True),1e-8)
    vectors=vectors/np.maximum(np.linalg.norm(vectors,axis=1,keepdims=True),1e-8)
    centre=unit(samples.mean(axis=0))
    scores=vectors@centre
    # A confirmed face unlike the rest of the person (mostly hidden, blurred) matches strangers:
    # it stays in the album but does not vouch for anyone.
    typical=samples[samples@centre >= ODD_REFERENCE]
    if len(typical)>=3:
        np.maximum(scores, top_matches(vectors, typical, 3).mean(axis=1) - .11, out=scores)
    return scores

IGNORE_LIKENESS = .55   # a face this close to an ignored one is the same, ignored person


class Likeness:
    """Face embeddings kept in memory, to find everyone who looks like an ignored face."""

    def __init__(self):
        self.clear()

    def clear(self):
        self.ids, self.keys, self.index, self.by_key, self.paths = [], [], {}, {}, {}
        self.vectors = np.zeros((0, 512), dtype=np.float32)
        self.best, self.seen, self.last = np.zeros(0, dtype=np.float32), set(), 0
        self.named = None   # ids that are never hidden; read again after each album reload

    def load(self, db):
        # Only new faces are read: counting the whole table costs 0.2 s on every Ignore.
        top = db.execute("SELECT max(id) FROM media_faces").fetchone()[0] or 0
        if top < self.last:
            self.clear()
        rows = db.execute("""SELECT f.id,m.path,f.bbox_json,f.embedding FROM media_faces f
            JOIN media_items m ON m.id=f.media_id
            WHERE f.id>? AND f.model_name=? AND length(f.embedding)=2048 ORDER BY f.id""",
            (self.last, MODEL)).fetchall() if top > self.last else []
        if not rows:
            return
        new = np.frombuffer(b"".join(row[3] for row in rows), dtype="<f4").reshape(len(rows), 512)
        new = np.nan_to_num(new)
        new = new / np.maximum(np.linalg.norm(new, axis=1, keepdims=True), 1e-8)
        for fid, path, box, _ in rows:
            key = str((path, box))
            self.index[fid] = len(self.ids)
            self.by_key.setdefault(key, []).append(len(self.ids))
            self.paths[key] = path
            self.ids.append(fid)
            self.keys.append(key)
        self.vectors = np.concatenate((self.vectors, new))
        self.best, self.seen, self.last = np.full(len(self.ids), -1., dtype=np.float32), set(), self.ids[-1]

    def at(self, fids):
        return [self.index[f] for f in fids if f in self.index]

    def closest(self, rows, others):
        """For each row, its similarity to the most alike of the other faces."""
        if not len(rows) or not len(others):
            return np.full(len(rows), -1., dtype=np.float32)
        return top_matches(self.vectors[rows], self.vectors[others], 1)[:, 0]

    def pulled(self, db, explicit, kept, fresh=True):
        """Faces hidden because they look like an ignored one. Named and confirmed faces never are."""
        self.load(db)
        refs = {i for key in explicit for i in self.by_key.get(key, ())}
        if not refs:
            self.best[:], self.seen = -1., set()
            return set()
        if not self.seen <= refs:
            self.best[:], self.seen = -1., set()
        new = sorted(refs - self.seen)
        if new:
            np.maximum(self.best, self.closest(np.arange(len(self.ids)), new), out=self.best)
            self.seen = refs
        if fresh or self.named is None:
            contacts = sorted(int(k) for k in get_setting(db, "local.contacts", {}))
            self.named = set(display_map(db))
            self.named.update(r[0] for r in db.execute(
                "SELECT id FROM media_faces WHERE status='confirmed' OR cluster_id IN (%s)" % ",".join(map(str, contacts))))
        named = self.named
        named = set(self.at(named)) - refs
        found = np.array([i for i in np.flatnonzero(self.best >= IGNORE_LIKENESS) if i not in named], dtype=int)
        if len(found) and named:
            found = found[self.best[found] > self.closest(found, sorted(named))]
        return {self.keys[i] for i in found} - kept


def unlike_rejected(vectors, samples, rejected):
    """How much to lower each match for looking like a face the user turned down (2 drops it)."""
    unit_rows = lambda a: a / np.maximum(np.linalg.norm(a, axis=1, keepdims=True), 1e-8)
    v, n, p = (unit_rows(np.asarray(a, dtype=np.float32)) for a in (vectors, rejected, samples))
    no = np.concatenate([(v[i:i + 4096] @ n.T).max(axis=1) for i in range(0, len(v), 4096)])
    cost = np.zeros(len(v), dtype=np.float32)
    close = np.flatnonzero(no >= .30)
    if len(close):
        yes = np.concatenate([(v[close[i:i + 2048]] @ p.T).max(axis=1) for i in range(0, len(close), 2048)])
        cost[close] = np.maximum(0, no[close] - yes + .1)
        cost[close[(no[close] >= .45) & (no[close] > yes)]] = 2
    return cost


def remove_from_person(album, gids, fids):
    """Take faces out of a person: each gets its own group and is never suggested for them again."""
    with writing(album) as db, db:
        next_id = db.execute("SELECT coalesce(max(cluster_id),0) FROM media_faces").fetchone()[0] + 1
        separated = get_setting(db, "separated", [])
        for number, fid in enumerate(fids):
            db.execute("""UPDATE media_faces SET cluster_id=?,
                status=CASE status WHEN 'confirmed' THEN 'corroborated' ELSE status END WHERE id=?""",
                       (next_id + number, fid))
            separated.append(next_id + number)
        put(db, "separated", separated)
        for gid in gids:
            put(db, f"ignore.{gid}", sorted(set(get_setting(db, f"ignore.{gid}", [])) | set(fids)))
        put(db, "names.removed", sorted(set(get_setting(db, "names.removed", [])) | set(fids)))


def suggestions(db, group, photos, doubtful, unreliable=(), ignored=(), look=None, others=()):
    """others: the face groups of every other named person; a face goes only to whom it resembles most."""
    if group is None or group.id <= 0:
        return []
    dismissed = set(get_setting(db, f"ignore.{group.id}", []))
    used = {p.id for p in photos if any(f[1]==group.id and f[0] not in doubtful for f in p.faces)}
    reference, possible = [], {}
    person_of = {gid: n for n, members in enumerate(others) for gid in members}
    theirs = defaultdict(list)
    for p in photos:
        for face in p.faces:
            fid,gid,_,name = face
            if gid in person_of:
                if fid not in doubtful:
                    theirs[person_of[gid]].append(fid)
            elif gid == group.id and fid not in doubtful:
                reference.append(fid)
            elif not name and p.id not in used and fid not in dismissed and fid not in unreliable:
                possible[fid] = (p,face)
    refs = set(reference)
    turned_down = (set(dismissed) | set(ignored)) - refs
    if look is None:
        look = Likeness()
    look.load(db)
    ids = [fid for fid in possible if fid in look.index and fid not in refs]
    vectors, samples = look.vectors[look.at(ids)], look.vectors[look.at(refs)]
    rejected = look.vectors[look.at(turned_down)]
    if not len(samples) or not len(vectors):
        return []
    scores = match_scores(samples,vectors)
    # Faces that pass, checked against everyone else: the best match wins the face.
    near = np.flatnonzero(scores >= SUGGEST_LIKENESS)
    closer_elsewhere = np.zeros(len(ids), dtype=bool)
    if len(near):
        for known in theirs.values():
            known = [fid for fid in known if fid in look.index]
            if known:
                closer_elsewhere[near] |= match_scores(look.vectors[look.at(known)], vectors[near]) > scores[near]
    if len(rejected):
        scores = scores - unlike_rejected(vectors, samples, rejected)
    scores[closer_elsewhere] = -1
    result = []
    for i in np.argsort(-scores):
        fid = ids[i]
        if scores[i] < (.45 if fid in doubtful else SUGGEST_LIKENESS):
            continue
        p,face = possible[fid]
        if p.id in used:
            continue
        used.add(p.id)
        result.append(Picture(p.id,p.path,p.w,p.h,[face],fid))
    return result


def decide_faces(album,gid,fids,accept):
    if not fids:
        return
    with writing(album) as db,db:
        key = f"ignore.{gid}"
        history = get_setting(db,"face.undo",[])
        before = []
        if accept:
            for fid in fids:
                row = db.execute("SELECT cluster_id,status FROM media_faces WHERE id=?", (fid,)).fetchone()
                if not row or row[1]=="rejected":
                    continue
                before.append([fid,row[0],row[1]])
                db.execute("UPDATE media_faces SET cluster_id=?,status='confirmed' WHERE id=?", (gid,fid))
        else:
            put(db,key,get_setting(db,key,[])+fids)
        history.append([gid,before,[] if accept else fids])
        put(db,"face.undo",history[-100:])


def reverse_faces(album):
    with writing(album) as db,db:
        history = get_setting(db,"face.undo",[])
        if not history:
            return
        gid,previous,rejected = history.pop()
        if rejected:
            key = f"ignore.{gid}"
            put(db,key,sorted(set(get_setting(db,key,[]))-set(rejected)))
        for fid,old,state in previous:
            db.execute("UPDATE media_faces SET cluster_id=?,status=? WHERE id=? AND cluster_id=? AND status='confirmed'",(old,state,fid,gid))
        put(db,"face.undo",history)
        return gid


class SuggestionGallery(Gallery):
    decision = Signal(int,bool)
    ignore_rows = Signal(list)

    def __init__(self):
        super().__init__("photos")
        self.data_model.suggesting = True
        self.setAccessibleName("Suggested faces")

    def mouseReleaseEvent(self,event):
        pos = event.position().toPoint()
        idx = self.indexAt(pos)
        if idx.isValid() and event.button()==Qt.LeftButton:
            img = self.visualRect(idx).adjusted(4, 4, -4, -4).adjusted(7, 7, -7, -7)
            yes, ignore, no = decision_rects(img, 3)
            if yes.contains(pos) or no.contains(pos) or ignore.contains(pos):
                super().mouseReleaseEvent(event)
                if ignore.contains(pos):
                    self.ignore_rows.emit([idx.row()])
                else:
                    self.decision.emit(idx.row(), yes.contains(pos))
                return
        super().mouseReleaseEvent(event)

    def keyPressEvent(self,event):
        if event.key() in (Qt.Key_Y, Qt.Key_N, Qt.Key_X) and self.currentIndex().isValid():
            self.decision.emit(self.currentIndex().row(),event.key()==Qt.Key_Y)
            return
        if event.key() == Qt.Key_I:
            rows = [i.row() for i in self.selectionModel().selectedRows()] or ([self.currentIndex().row()] if self.currentIndex().isValid() else [])
            if rows:
                self.ignore_rows.emit(rows)
            return
        super().keyPressEvent(event)




class NameWriter(QThread):
    """Embed the name of every face that sits in a person, one photo at a time."""

    report = Signal(int, object)  # photos left, {path: reason}

    def __init__(self, album, owner):
        super().__init__(owner)
        import threading
        self.album = album
        self.owner = owner
        self.lock = threading.Lock()
        self.wake = threading.Event()
        self.writing = threading.Lock()   # held while one photo is being written
        self.todo = {}       # face id -> (path, name)
        self.written = set()  # (face id, name)
        self.failed = {}     # (face id, name) -> (path, reason)

    def wanted(self, items):
        with self.lock:
            self.todo = {fid: (path, name) for fid, path, name in items
                         if (fid, name) not in self.written and (fid, name) not in self.failed}
        self.wake.set()

    def stop(self):
        self.requestInterruption()
        self.wake.set()
        self.wait()

    def run(self):
        while not self.isInterruptionRequested():
            if not self.write_next():
                self.wake.wait(1)
                self.wake.clear()

    def write_next(self):
        with self.writing:
            with self.lock:
                # A scan or a file operation owns the photos while it runs.
                if not self.todo or self.owner.worker is not None or self.owner.scanner is not None:
                    return False
                fid = next(iter(self.todo))
                path, name = self.todo.pop(fid)
            try:
                self.write(fid, path, name)
                self.written.add((fid, name))
            except Exception as exc:
                if Path(path).is_file():
                    self.failed[(fid, name)] = (path, str(exc))
                else:
                    self.written.add((fid, name))  # deleted: nothing to write or report
        with self.lock:
            left = len(self.todo)
        self.report.emit(left, dict(self.failed.values()))
        return True

    def write(self, fid, path, name):
        with closing(database_open(self.album, False)) as db:
            row = db.execute("SELECT * FROM media_items WHERE path=? AND media_type='image'", (path,)).fetchone()
            face = db.execute("SELECT * FROM media_faces WHERE id=?", (fid,)).fetchone()
            if row is None or face is None or face["media_id"] != row["id"]:
                raise ValueError("No longer in the album")
            prev = db.execute("SELECT name FROM facealbum_names WHERE face_id=?", (fid,)).fetchone()
            photo, st = check_source(row)
            with embed_name(photo, st, row, face, name, prev[0] if prev else ""):
                # Keep the photo's own date: sorting by date must not change.
                os.utime(photo, ns=(st.st_atime_ns, st.st_mtime_ns))
                new = photo.stat()
                from contextlib import nullcontext
                with getattr(self.album, "writer", None) or nullcontext(), db:
                    db.execute("UPDATE media_items SET mtime=?,file_size=?,sha256=NULL WHERE id=?",
                               (new.st_mtime, new.st_size, row["id"]))
                    db.execute("INSERT OR REPLACE INTO facealbum_names VALUES(?,?)", (fid, name))
                    removed = get_setting(db, "names.removed", [])
                    if fid in removed:
                        put(db, "names.removed", [f for f in removed if f != fid])


class LiveGroups(QThread):
    """Counts the photos in every group while a scan runs; the window never waits for it."""
    found = Signal(object)

    def __init__(self, album, covered, skip=frozenset(), unreliable=frozenset(), parent=None):
        super().__init__(parent)
        self.album, self.covered, self.skip, self.unreliable = album, covered, skip, unreliable   # skip: ignored faces

    def run(self):
        try:
            db = database_open(self.album)
            try:
                photos = {}
                # The same test as face_views(): a face a person's page would put under "Uncertain" is not counted.
                folders = skip_roots(db)   # photos in unchecked folders are not listed anywhere
                for fid, gid, mid, score, state, name, path in db.execute("""SELECT f.id,f.cluster_id,f.media_id,f.det_score,f.status,n.name,m.path
                        FROM media_faces f JOIN media_items m ON m.id=f.media_id LEFT JOIN facealbum_names n ON n.face_id=f.id
                        WHERE f.model_name=? AND f.cluster_id>0 AND f.status!='rejected'""", (MODEL,)):
                    if fid in self.skip or (folders and is_hidden(path, folders)):
                        continue
                    if not (name or state == "confirmed"):
                        if fid in self.unreliable or state == "retina-only":
                            continue
                        if not (state == "corroborated" or (score or 0) >= .78):
                            continue
                    photos.setdefault(gid, set()).add(mid)
                counts = {gid: len(mids) for gid, mids in photos.items()}
                covers = {}
                for gid, n in counts.items():
                    if n >= MIN_PERSON and gid not in self.covered and not self.isInterruptionRequested():
                        row = db.execute("""SELECT id FROM media_faces WHERE cluster_id=? AND status!='rejected'
                                            ORDER BY quality_score DESC LIMIT 1""", (gid,)).fetchone()
                        if row:
                            covers[gid] = row[0]
            finally:
                db.close()
            self.found.emit((counts, covers))
        except sqlite3.Error:
            pass


class NameReader(QThread):
    """Read the names already stored in photo files, without holding up the window."""

    changed = Signal()

    def __init__(self, album, owner):
        super().__init__(owner)
        self.album = album

    def names(self):
        with closing(database_open(self.album, False)) as db:
            return display_map(db)

    def run(self):
        before = self.names()
        read_display_names(self.album, self.isInterruptionRequested)
        if not self.isInterruptionRequested() and self.names() != before:
            self.changed.emit()


class Title(QLabel):
    renaming = Signal()

    def mouseDoubleClickEvent(self, event):
        self.renaming.emit()


class RenameEdit(QLineEdit):
    done = Signal(bool)

    def keyPressEvent(self, event):
        if event.key() == Qt.Key_Escape:
            self.done.emit(False)
        else:
            super().keyPressEvent(event)

    def focusOutEvent(self, event):
        super().focusOutEvent(event)
        if self.isVisible():
            self.done.emit(False)


class Window(QWidget):
    def __init__(self, model_dir=None, location=None):
        super().__init__()
        self.setWindowTitle(f"Face Album   {VERSION}")
        self.setWindowIcon(app_icon())
        self.setStyleSheet(STYLE + check_mark_style())
        self.setMinimumSize(1100, 530)
        self.resize(1190, 775)
        self.setAcceptDrops(True)
        self.cfg = options()
        if self.cfg.contains("geometry"):
            self.restoreGeometry(self.cfg.value("geometry"))
        # Never inherit the v1.0.0 database preference or Studio's photo locations.
        self.dbpath = SessionAlbum(location)
        self.browse = Path.home()
        self.model_dir = Path(model_dir or self.cfg.value("model", str(HOME / "models" / MODEL)))
        self.conn = database_open(self.dbpath)
        self.worker = None
        self.scanner = None
        self.live_job, self.live_covers, self.live_seen, self.live_shown = None, {}, 0, None
        self.loaded_groups = set()
        self.queued_roots = []
        self.queued_refresh = False
        self.after_scan = None
        self.quit_when_stopped = False
        self.current = None
        self.review_set = set()
        self.open_gid = None
        self.group_scroll = 0
        self.ignore_undo = []
        self.assign_undo = []
        self.undo_order = []
        self.photos = []
        self.groups = []
        self.make_layout()
        for view in (self.grid, self.people):
            view.data_model.conn = self.conn
        self.reload()
        if self.buckets["Unnamed"] and not self.current:
            self.show_queue("Unnamed")
        from PySide6.QtCore import QTimer
        self.observer=None
        self.watch_timer=QTimer(self)
        self.watch_timer.timeout.connect(self.poll_folders)
        self.watch_timer.start(60000)
        self.live_timer = QTimer(self)
        self.live_timer.timeout.connect(self.live_people)
        self.live_timer.start(400)   # only looks whether the album changed; counting runs when it did
        for key, callback in [("Ctrl+O", self.add_folder), ("F5", self.refresh), ("Ctrl+R", self.refresh),
                              ("Ctrl+Z", self.undo_last)]:
            short = QShortcut(QKeySequence(key), self)
            short.activated.connect(callback)

    def make_layout(self):
        root = QHBoxLayout(self)
        self.stash = QWidget(self)
        self.stash.hide()
        stash_layout = QVBoxLayout(self.stash)
        stash = stash_layout.addWidget
        root.setSpacing(0)
        root.setContentsMargins(0, 0, 0, 0)
        rail = QWidget()
        rail.setObjectName("rail")
        rail.setFixedWidth(272)
        root.addWidget(rail)
        left = QVBoxLayout(rail)
        left.setAlignment(Qt.AlignTop)
        left.setContentsMargins(13, 18, 12, 9)
        left.setSpacing(11)
        self.library=False
        self.library_btn=button("Library",self.open_library)
        self.library_btn.setCheckable(True)
        stash(self.library_btn)
        self.mode = "faces"
        self.all = button("All faces", self.all_faces, "all")
        self.all.setCheckable(True)
        stash(self.all)
        self.uncertain = button("Uncertain", lambda: self.open_view("uncertain"))
        self.uncertain.setCheckable(True)
        self.uncertain.setToolTip("Also shown in All faces with a ?. Excluded from People and bulk naming.")
        self.queue = ""
        self.unnamed = button("Unnamed",lambda:self.show_queue("Unnamed"))
        self.ignored = button("Ignored",lambda:self.show_queue("Ignored"))
        self.expand_people = button("Show unnamed groups",self.fill_people)
        for b in (self.unnamed,self.ignored,self.expand_people):
            b.setCheckable(True)
        self.expand_people.setChecked(True)
        self.ignored.clicked.disconnect()
        self.ignored.clicked.connect(lambda: self.show_queue("Unnamed" if self.queue=="Ignored" else "Ignored"))
        stash(self.expand_people)
        stash(self.uncertain)
        self.rejected = button("Not faces", lambda: self.open_view("rejected"))
        self.rejected.setCheckable(True)
        stash(self.rejected)
        self.people_label = QLabel("People")
        self.people_label.setObjectName("section")
        left.addWidget(self.people_label)
        self.unnamed.setObjectName("row")
        self.unnamed.setIcon(silhouette())
        self.unnamed.setIconSize(QSize(30, 30))
        left.addWidget(self.unnamed)
        self.no_names = button("No names", lambda: self.show_nameless("names"))
        self.no_names.setObjectName("row")
        self.no_names.setIcon(icon_photo(30))
        self.no_names.setIconSize(QSize(30, 30))
        self.no_names.setCheckable(True)
        self.no_names.setToolTip("Photos without a single named face")
        left.addWidget(self.no_names)
        self.no_faces = button("No face", lambda: self.show_nameless("noface"))
        self.no_faces.setObjectName("row")
        self.no_faces.setIcon(icon_noface())
        self.no_faces.setIconSize(QSize(30, 30))
        self.no_faces.setCheckable(True)
        self.no_faces.setToolTip("Photos in which no face was detected")
        left.addWidget(self.no_faces)
        self.find = QLineEdit()
        self.find.setPlaceholderText("Find a person")
        self.find.setClearButtonEnabled(True)
        self.find.setAccessibleName("Find a person")
        self.find.textChanged.connect(self.fill_people)
        stash(self.find)
        self.people = Gallery("people")
        self.people.selectionModel().currentChanged.connect(self.pick_person)
        self.people.clicked.connect(self.pick_person)
        self.people.selectionModel().selectionChanged.connect(self.people_selected)
        self.people.setContextMenuPolicy(Qt.CustomContextMenu)
        self.people.customContextMenuRequested.connect(self.person_menu)
        left.addWidget(self.people, 1)
        main = QVBoxLayout()
        main.setContentsMargins(16, 17, 13, 12)
        main.setSpacing(11)
        root.addLayout(main, 1)
        top = QHBoxLayout()
        self.heading = Title("Photos with faces")
        self.heading.renaming.connect(self.begin_rename)
        self.heading.setTextFormat(Qt.PlainText)
        self.heading.setObjectName("heading")
        self.heading.setMinimumWidth(120)
        self.heading.setSizePolicy(QSizePolicy.Preferred, QSizePolicy.Preferred)
        self.source = QLabel()
        self.source.setObjectName("muted")
        self.source.setTextFormat(Qt.PlainText)
        self.source.setTextInteractionFlags(Qt.TextSelectableByMouse)
        self.source.setSizePolicy(QSizePolicy.Preferred, QSizePolicy.Preferred)
        self.cover_label = QLabel()
        self.cover_label.setFixedSize(64, 64)
        self.cover_label.hide()
        top.addWidget(self.cover_label)
        info = QVBoxLayout()
        info.setSpacing(2)
        info.addWidget(self.heading)
        self.rename_edit = RenameEdit()
        self.rename_edit.setAccessibleName("Person name")
        self.rename_edit.returnPressed.connect(lambda: self.end_rename(True))
        self.rename_edit.done.connect(self.end_rename)
        self.rename_edit.hide()
        info.addWidget(self.rename_edit)
        info.addWidget(self.source)
        top.addLayout(info)
        self.group_name = QLineEdit()
        self.group_name.setPlaceholderText("Add a name")
        self.group_name.setAccessibleName("Name for this group")
        self.group_name.setFixedWidth(220)
        self.group_name.returnPressed.connect(self.name_group)
        self.group_name.hide()
        top.addWidget(self.group_name)
        self.group_ignore = button("Ignore group", self.ignore_group, "ignore")
        self.group_ignore.setToolTip("Ignore this whole group, or only the selected faces  (I)")
        self.group_ignore.hide()
        top.addWidget(self.group_ignore)
        self.addbtn = button("Import", self.add_folder)
        self.resume_btn = button("Resume", self.resume_scan, "primary")
        from PySide6.QtWidgets import QComboBox
        self.detector_choice = QComboBox()
        self.detector_choice.setAccessibleName("Face detector")
        self.detector_choice.setStyleSheet("QComboBox { background: #222c38; color: #edf5ff; border: 1px solid #384859; border-radius: 5px; padding: 6px; } QComboBox QAbstractItemView {background:#222c38;color:white;selection-background-color:#315775;}")
        for key, label in DETECTORS.items():
            self.detector_choice.addItem(label,key)
        saved = get_setting(self.conn, "scan.detector", "both")
        self.detector_choice.setCurrentIndex(max(0,self.detector_choice.findData(saved)))
        self.refbtn = button("Scan with both models", self.refresh)
        self.detector_choice.currentIndexChanged.connect(self.update_detector)
        self.refbtn.setToolTip("Analyze every photo in the selected folders again (F5)")
        self.more = button("More", self.more_menu)
        self.more.setToolTip("More options")
        self.more.setAccessibleName("Album options")
        self.more.setToolTip("Album options")
        main.addLayout(top)
        self.folder_filter=QComboBox()
        self.folder_filter.setSizeAdjustPolicy(QComboBox.AdjustToMinimumContentsLengthWithIcon)
        self.folder_filter.setMinimumContentsLength(16)
        self.folder_filter.currentIndexChanged.connect(self.filter_folder)
        library_line=QHBoxLayout()
        self.search_photos=QLineEdit()
        self.search_photos.setClearButtonEnabled(True)
        self.search_photos.setPlaceholderText("Search files, folders or names")
        self.search_photos.textChanged.connect(self.filter_folder)

        self.sort_photos=QComboBox()
        self.sort_photos.addItems(["Folder","File name","Newest modified","Oldest modified"])
        self.sort_photos.currentIndexChanged.connect(self.filter_folder)
        for w in (self.folder_filter, self.search_photos, self.sort_photos, self.detector_choice, self.refbtn):
            stash(w)
        self.suggesting = False
        self.candidates = []
        self.similar = IconButton(lambda t: QIcon())
        self.similar.clicked.connect(lambda checked=False: (self.slide(dx=-120), self.show_similar()))
        self.similar.setToolTip("Compare the selected face or person with other groups")
        self.stack_groups=button("Expand groups",self.stack_clicked)
        self.stack_groups.setCheckable(True)
        self.batch_name=button("Assign to person",self.name_selected)
        self.together=button("Appears with",self.shared_menu)
        stash(self.together)
        self.namebox = QWidget()
        form = QHBoxLayout(self.namebox)
        form.setContentsMargins(0, 0, 0, 0)
        self.name = QLineEdit()
        self.name.setPlaceholderText("Person's name")
        self.name.setAccessibleName("Person's name")
        self.name.setMaxLength(160)
        self.name.setClearButtonEnabled(True)
        self.name.setMaximumWidth(330)
        self.save = button("Write name", self.assign)
        self.save.setToolTip("Embed the face name and rectangle in the original photos")
        self.name.returnPressed.connect(self.assign)
        self.name.textChanged.connect(lambda s: self.selection_changed(len(self.selection())))
        self.save.setEnabled(False)
        form.addWidget(self.name)
        form.addWidget(self.save)
        self.review = button("Review", self.toggle_review)
        self.review.setCheckable(True)
        self.review.setToolTip(
            "Show possible mismatches and ambiguous faces. These are excluded from bulk naming."
        )
        form.addWidget(self.review)
        form.addStretch(1)
        stash(self.namebox)
        self.suggestbar = QWidget()
        actions = QHBoxLayout(self.suggestbar)
        actions.setContentsMargins(0,0,0,0)
        self.reference = QLabel()
        self.reference.setFixedSize(76,76)
        actions.addWidget(self.reference)
        self.question = QLabel()
        self.question.setTextFormat(Qt.PlainText)
        self.question.setStyleSheet("font-size:18px;font-weight:600")
        self.question.setSizePolicy(QSizePolicy.Ignored,QSizePolicy.Preferred)
        actions.addWidget(self.question,1)
        self.confirm_many = button("Confirm selected",lambda:self.decide(None,True))
        self.undo_face = button("Undo",self.undo_suggestion)
        self.dismiss_many=button("Dismiss selected",lambda:self.decide(None,False))
        actions.addWidget(self.dismiss_many)
        actions.addWidget(self.confirm_many)
        actions.addWidget(self.undo_face)
        self.suggestbar.hide()
        stash(self.suggestbar)
        self.stack = QStackedWidget()
        self.grid = Gallery("photos")
        self.grid.inline = self.tile_action
        self.grid.setDragEnabled(True)
        self.grid.setDragDropMode(QAbstractItemView.DragOnly)
        self.people.setAcceptDrops(True)
        self.people.setDragDropMode(QAbstractItemView.DropOnly)
        self.people.destination=self
        self.grid.doubleClicked.connect(self.open_photo)
        for key in ("I", "X"):
            short = QShortcut(QKeySequence(key), self.grid)
            short.setContext(Qt.WidgetShortcut)
            short.activated.connect(self.ignore_selected)
        self.stack.addWidget(self.grid)
        self.empty = QLabel("Drop photos or folders here")
        self.empty.setObjectName("empty")
        self.empty.setAlignment(Qt.AlignCenter)
        self.stack.addWidget(self.empty)
        self.suggest = SuggestionGallery()
        self.suggest.data_model.conn = self.conn
        self.suggest.setDragEnabled(True)
        self.suggest.setDragDropMode(QAbstractItemView.DragOnly)
        self.suggest.decision.connect(self.decide)
        self.suggest.ignore_rows.connect(self.ignore_candidates)
        QShortcut(QKeySequence(Qt.Key_Delete), self).activated.connect(lambda: self.delete_selection())
        self.suggest.setContextMenuPolicy(Qt.CustomContextMenu)
        self.suggest.customContextMenuRequested.connect(self.suggest_menu)
        self.suggest.selectionModel().selectionChanged.connect(self.suggest_selection)
        self.suggest.doubleClicked.connect(lambda i: open_original(self.candidates[i.row()].path) if i.isValid() else None)
        self.stack.addWidget(self.suggest)
        main.addWidget(self.stack, 1)
        self.actions = Actions(self, self.grid)
        bar = self.actions.bar.layout()
        old = {bar.itemAt(i).widget().text(): bar.itemAt(i).widget() for i in range(bar.count())
               if isinstance(bar.itemAt(i).widget(), QPushButton)}
        while bar.count():
            bar.takeAt(0)
        for title in ("Copy to...", "Move to..."):
            old[title].hide()
            old[title].deleteLater()
        delete_button = old["Recycle"]
        delete_button.setText("Delete")
        delete_button.setToolTip("Move the photo to the Recycle Bin  (Del)")
        delete_button.clicked.disconnect()
        delete_button.clicked.connect(lambda checked=False: self.delete_selection())
        self.clear_button = button("Clear", lambda: (self.grid.clearSelection(), self.suggest.clearSelection()))
        self.assign_button = button("Assign", self.assign_selection)
        self.assign_button.setToolTip("Assign to a person")
        self.yes_button = button("Yes", lambda: self.decide(None, True))
        self.no_button = button("No", lambda: self.decide(None, False))
        self.why_button = button("Why?", lambda: self.why_suggested(
            self.suggest.selectionModel().selectedRows()[0].row()))
        self.why_button.setToolTip("Show the faces that made this one a suggestion")
        self.unassign_button = button("Unassign", self.actions.split)
        self.unassign_button.setToolTip("Take the selected faces away from this person")
        self.file_button = button("File", self.file_menu)
        self.file_button.setToolTip("Star, album, copy, move")
        self.ignore_button = button("Ignore faces", self.ignore_selection, "ignore")
        self.ignore_button.setToolTip("Hide the selected faces and faces that look like them  (I)")
        for w in (self.actions.counter, self.clear_button, self.assign_button, self.yes_button, self.no_button,
                  self.why_button, self.unassign_button, self.file_button):
            bar.addWidget(w)
        bar.addSpacing(22)
        bar.addWidget(self.ignore_button)
        bar.addWidget(delete_button)
        self.bar_buttons = [bar.itemAt(i).widget() for i in range(bar.count())
                            if isinstance(bar.itemAt(i).widget(), QPushButton)]
        self.progress = QProgressBar()
        self.progress.setTextVisible(False)
        self.progress.setFixedHeight(5)
        self.progress.setFixedWidth(160)
        self.progress.hide()
        line = QHBoxLayout()
        self.summary = QLabel()
        self.summary.setTextFormat(Qt.PlainText)
        self.summary.setObjectName("muted")
        self.summary.setMinimumWidth(110)
        self.summary.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        self.stop = button("Stop", self.cancel)
        self.stop.hide()
        line.addWidget(self.summary, 1)
        self.face_mode = True
        self.ignore_many=button("Ignore selected", self.ignore_selected)
        self.remove_match = self.unassign_button
        self.confirm_face = button("Confirm face", lambda: self.mark_faces("confirmed"))
        self.reject_face = button("Not a face", lambda: self.mark_faces("rejected"))
        self.reject_face.setToolTip("Hide selected face detections only. Originals stay untouched.")
        stash(self.confirm_face)
        stash(self.reject_face)
        self.switch = IconButton(lambda t: QIcon())
        self.switch.clicked.connect(lambda checked=False: self.switch_view())
        self.switch.setText("Show photos")
        self.zoom = QSlider(Qt.Horizontal)
        self.zoom.setRange(110, 400)
        self.zoom.setValue(int(self.cfg.value("tilePixels", 164)))
        self.zoom.setFixedWidth(130)
        self.zoom.setToolTip("Thumbnail size  •  Ctrl + mouse wheel")
        self.zoom.setAccessibleName("Thumbnail size")
        self.grid.zoom = self.zoom
        self.suggest.zoom = self.zoom
        self.zoom.valueChanged.connect(self.zoom_tiles)
        self.writing_label = QLabel()
        self.writing_label.setObjectName("muted")
        self.writing_label.hide()
        line.addWidget(self.progress)
        self.writing_label.linkActivated.connect(lambda *_: self.show_unwritten())
        line.addWidget(self.writing_label)
        line.addWidget(self.zoom)
        foot = QWidget()
        foot.setObjectName("foot")
        line.setContentsMargins(8, 2, 8, 2)
        foot.setLayout(line)
        main.addWidget(foot)
        top.addStretch(1)
        self.view_tools = QWidget()
        tools = QHBoxLayout(self.view_tools)
        tools.setContentsMargins(0, 0, 0, 0)
        tools.setSpacing(6)
        for w in (self.stack_groups, self.ignored, self.resume_btn, self.confirm_many, self.switch,
                  self.addbtn):
            tools.addWidget(w)
        top.addWidget(self.similar)
        top.addWidget(self.stop)
        top.addWidget(self.view_tools)
        top.addWidget(self.actions.bar)
        top.addWidget(self.more)   # outside view_tools, so the album options stay reachable with faces selected
        for w in [self.similar, self.stop, self.group_ignore, self.more, *self.bar_buttons,
                  *(tools.itemAt(i).widget() for i in range(tools.count()))]:
            w.setStyleSheet("min-height:22px; max-height:22px; padding-top:2px; padding-bottom:2px;")
        for i in range(top.count()):
            w = top.itemAt(i).widget()
            if isinstance(w, (QPushButton, QLineEdit)):
                w.setStyleSheet("min-height:22px; max-height:22px; padding-top:2px; padding-bottom:2px;")
                top.setAlignment(w, Qt.AlignVCenter)
        self.confirm_many.hide()
        self.dismiss_many.hide()
        stash(self.dismiss_many)
        stash(self.undo_face)
        self.interactive = [self.similar,self.detector_choice, self.resume_btn, self.addbtn, self.more, self.refbtn, self.namebox, self.actions.bar]
        self.all.setFocusPolicy(Qt.NoFocus)

    name_reader = None
    name_writer = None

    def start_name_reader(self):
        self.name_reader = NameReader(self.dbpath, self)
        self.name_reader.changed.connect(self.reload)
        self.name_reader.start()

    def start_name_writer(self):
        if self.name_writer:
            return
        self.name_writer = NameWriter(self.dbpath, self)
        self.name_writer.report.connect(self.names_progress)
        self.name_writer.start()
        self.queue_names()

    def unwritten_names(self):
        """Every face shown in a named person whose photo does not carry that name yet."""
        names = {i: g.name for g in self.groups if g.name for i in (g.members or [g.id])}
        return [(f[0], p.path, names[f[1]]) for p in self.all_photos for f in p.faces
                if f[1] in names and f[3] != names[f[1]]
                and f[0] not in self.grid.data_model.doubtful   # "?" faces wait until confirmed
                and self.tile_key(p, f) not in self.hidden_keys]

    def queue_names(self):
        if self.name_writer and self.groups:
            items = self.unwritten_names()
            self.name_writer.wanted(items)

    def names_progress(self, left, failed):
        parts = []
        if left:
            parts.append(f"Writing names: {left:,} left")
        self.unwritten = dict(failed)
        if failed:
            parts.append(f'<a href="x" style="color:#8cc8ff">{len(failed):,} photos not written</a>')
        self.writing_label.setText("   ·   ".join(parts))
        self.writing_label.setToolTip("\n".join(f"{Path(k).name}: {v}" for k, v in list(failed.items())[:25]))
        self.writing_label.setVisible(bool(parts))

    unwritten = {}

    def show_unwritten(self):
        box = QMessageBox(QMessageBox.Information, "Names not written",
                          f"{len(self.unwritten):,} photos keep their names only in the album.", parent=self)
        box.setInformativeText("Show Details lists each file and why.")
        box.setDetailedText("\n".join(f"{k}\n    {v}" for k, v in self.unwritten.items()))
        box.addButton("Close", QMessageBox.RejectRole)
        box.exec()
        box.deleteLater()

    def count_nameless(self):
        if self.conn:
            self.no_names.setText(f"No names ({len(self.nameless_photos()):,})")
            self.no_faces.setText(f"No face ({len(self.noface_photos()):,})")

    stamps = {}

    def forget_changed(self):
        media = {i: (path, mtime) for i, path, mtime in self.conn.execute("SELECT id,path,mtime FROM media_items")}
        stamps = {("photo", i): value for i, value in media.items()}
        for p in self.all_photos:
            for f in p.faces:
                stamps[("face", f[0])] = (media.get(p.id), str(f[2]))
        changed = [key for key, value in self.stamps.items() if stamps.get(key) != value]
        self.stamps = stamps
        self.grid.data_model.forget(changed)
        self.suggest.data_model.use_cache("face")
        self.suggest.data_model.forget(changed)

    likeness = None

    def refresh_hidden(self, fresh=True):
        """What the user ignored, plus every face that looks like it."""
        if self.likeness is None:
            self.likeness = Likeness()
        explicit = set(get_setting(self.conn, "ignored.tiles", []))
        self.explicit_keys = explicit
        self.hidden_keys = explicit | self.likeness.pulled(
            self.conn, explicit, set(get_setting(self.conn, "ignored.not", [])), fresh)

    def ignored_faces(self):
        return [self.likeness.ids[i] for key in self.explicit_keys for i in self.likeness.by_key.get(key, ())]

    def drop_ignored(self, photos, groups):
        hidden = self.hidden_keys
        if not hidden:
            return
        alone = {}
        for p in photos:
            for i, f in enumerate(p.faces):
                if str((p.path, f[2])) in hidden:
                    p.faces[i] = (f[0], -f[0], f[2], "")
                    alone[-f[0]] = f[0]
        left = {f[1] for p in photos for f in p.faces}
        known = {g.id for g in groups}
        groups[:] = [g for g in groups if g.id in left]
        groups.extend(Group(gid, fid, "", 1) for gid, fid in alone.items() if gid not in known)

    reloads = 0

    def reload(self):
        self.reloads += 1
        QTimer.singleShot(0, self.queue_names)
        QTimer.singleShot(0, self.count_nameless)
        gid = self.group_id()
        self.unreliable = unreliable_crops(self.conn)
        self.skip = skip_roots(self.conn)
        views = face_views(self.conn,self.unreliable)
        counts = defaultdict(int)
        for value in views.values():
            counts[value] += 1
        if self.mode != "faces" and not counts[self.mode]:
            self.mode = "faces"
        self.photos, self.groups = album_rows(self.conn, views, self.mode)
        self.refresh_hidden()
        self.drop_ignored(self.photos, self.groups)
        local=get_setting(self.conn,"local.contacts",{})
        for g in self.groups:
            if str(g.id) in local:g.name=local[str(g.id)]
        self.groups, aliases = combine_people(self.photos, self.groups,get_setting(self.conn,"separated",[]))
        gid = aliases.get(gid,gid)
        self.all_photos = self.photos
        if self.mode == "faces" and counts["uncertain"]:
            union = {fid: "faces" for fid,state in views.items() if state != "rejected"}
            self.all_photos, all_groups = album_rows(self.conn, union)
            self.drop_ignored(self.all_photos, all_groups)
            for p in self.all_photos:
                p.faces = [(fid,aliases.get(k,k),box,name) for fid,k,box,name in p.faces]
        self.grid.data_model.doubtful = {fid for fid, state in views.items() if state=="uncertain"}
        self.uncertain.setText(f"Uncertain    {counts['uncertain']:,}")
        self.rejected.setText(f"Not faces    {counts['rejected']:,}")
        self.rejected.setVisible(bool(counts["rejected"]))
        self.uncertain.setVisible(bool(counts["uncertain"]))
        for widget in (self.people, self.people_label, self.find):
            widget.setVisible(self.mode == "faces")
        if self.mode != "faces":
            self.groups = []
        number_people(self.groups)
        self.loaded_groups = {g.id for g in self.groups}
        self.live_seen = self.conn.execute("SELECT coalesce(max(cluster_id),0) FROM media_faces").fetchone()[0]
        self.live_shown = None
        self.folders = get_setting(self.conn, "album.directories", [])
        self.update_detector()
        self.similar.setEnabled(not self.busy() and bool(self.groups))
        self.update_source()
        self.current = next((g for g in self.groups if g.id == gid), None)
        covers=get_setting(self.conn,"people.covers",{})
        owners={f[0]:f[1] for p in self.photos for f in p.faces}
        for g in self.groups:
            cover=covers.get(str(g.id))
            if owners.get(cover)==g.id: g.cover=cover
        named_ids = {i for g in self.groups if g.name for i in (g.members or [g.id])}
        self.pool = [(p,f) for p in self.photos for f in p.faces if not f[3] and f[1] not in named_ids]
        self.update_queue()
        self.people_label.setText(f"People ({sum(bool(g.name) for g in self.groups):,})")
        self.people.setToolTip("Right-click to rename. Shift-click selects several. Use Album options → Manage people to restore hidden entries.")
        self.all.setText(f"All faces     {counts['faces'] + counts['uncertain']:,}")
        self.all.setToolTip("Includes uncertain detections marked ?. File actions apply to whole photos.")
        self.people.data_model.cache.clear()
        self.forget_changed()
        QTimer.singleShot(200, self.count_suggestions)
        self.suggest.data_model.clear_detail()
        self.fill_people()
        self.set_filter()
        self.status("")

    def update_source(self):
        paths = [str(folder) for folder in self.folders]
        label = paths[0] if paths else ""
        if len(paths) > 1:
            label += f"  (+{len(paths) - 1} more)"
        self.source.setText(label)
        self.source.setToolTip("\n".join(paths))
        self.source.hide()

    @staticmethod
    def tile_key(p,f):
        return str((p.path, f[2]))

    def update_queue(self):
        self.buckets = {"Unnamed":[], "Ignored":[]}
        for p,f in self.pool:
            self.buckets["Ignored" if self.tile_key(p,f) in self.hidden_keys else "Unnamed"].append((p,f))
        self.unnamed.setText(f"Unnamed ({len(self.buckets['Unnamed']):,})")
        self.unnamed.setVisible(self.mode=="faces")
        if self.queue=="Ignored" and not self.buckets["Ignored"]:
            self.queue="Unnamed"

    def collection(self,title,remove=False,paths=None):
        if paths is None and self.suggesting:return
        paths=set(self.selection() if paths is None else paths)
        if not paths or self.busy():return
        if title is None:
            title,ok=QInputDialog.getItem(self,"Add to album","Album",sorted(k for k in self.collections if k!="★"),0,True)
            title=title.strip()
            if not ok or not title or title=="★":return
        values=set(self.collections.get(title,[]))
        removing=remove or (title=="★" and paths<=values)
        values=values-paths if removing else values|paths
        with writing(self.dbpath) as db,db:
            self.collections[title]=sorted(values)
            put(db,"collections",self.collections)
        self.grid.data_model.stars=set(self.collections.get("★",[]))
        if self.library:
            if self.folder_filter.findData("@"+title)<0:
                self.folder_filter.addItem("Album · "+title,"@"+title)
            if self.folder_filter.currentData()=="@"+title:self.toggle_review()
        self.grid.viewport().update()
        self.status(("Removed from " if removing else "Added to ")+title+" · Album only")

    def slideshow(self):
        if self.busy() or self.suggesting:return
        from PySide6.QtCore import QTimer
        from PySide6.QtGui import QShortcut
        paths=list(self.selection())
        start=0
        if len(paths)<2:
            visible=list(self.visible())
            if paths and paths[0] in visible:start=visible.index(paths[0])
            paths=visible
        if not paths:return
        d=QDialog(self)
        d.setWindowTitle("Slideshow")
        layout=QVBoxLayout(d)
        picture=QLabel()
        picture.setAlignment(Qt.AlignCenter)
        picture.setSizePolicy(QSizePolicy.Ignored,QSizePolicy.Ignored)
        layout.addWidget(picture,1)
        bar=QHBoxLayout()
        layout.addLayout(bar)
        caption=QLabel()
        caption.setTextFormat(Qt.PlainText)
        caption.setSizePolicy(QSizePolicy.Ignored,QSizePolicy.Preferred)
        bar.addWidget(caption,1)
        timer=QTimer(d)
        timer.setInterval(4000)
        def step(delta):
            nonlocal start
            start=(start+delta)%len(paths)
            path=Path(paths[start])
            try:
                im,_=read_rgb(path)
                pm=pix(thumbnail(im,max(picture.width(),picture.height())))
                picture.setPixmap(pm.scaled(picture.size(),Qt.KeepAspectRatio,Qt.SmoothTransformation))
            except Exception:picture.setText("Photo unavailable")
            caption.setText(f"{start+1} / {len(paths)}    {path.name}")
        def toggle():
            if timer.isActive():timer.stop()
            else:timer.start()
            pause.setText("Pause" if timer.isActive() else "Play")
        pause=button("Pause",toggle)
        bar.addWidget(button("Previous",lambda:step(-1)))
        bar.addWidget(pause)
        bar.addWidget(button("Next",lambda:step(1)))
        bar.addWidget(button("Done",d.accept))
        def delete_shown():
            nonlocal start
            was_playing=timer.isActive()
            timer.stop()
            if ask_action(d,"recycle","Move this photo to the Recycle Bin?",
                          "The whole photo goes, including everyone in it.")[0]:
                report=photos_job(self.dbpath,"recycle",[paths[start]])
                if report.errors:
                    caption.setText(str(report.errors[0]))
                    return
                paths.pop(start)
                self.reload()
                self.set_filter()
                if not paths:
                    d.accept()
                    return
                step(0)
            if was_playing:timer.start()
        def edit_shown():
            was_playing=timer.isActive()
            timer.stop()
            self.inspect_photo(paths[start])
            if not Path(paths[start]).is_file():
                paths.pop(start)
                if not paths:
                    d.accept()
                    return
                step(0)
            if was_playing:timer.start()
        bar.addWidget(button("Faces",edit_shown))
        bar.addSpacing(40)
        bar.addWidget(button("Delete",delete_shown,"danger"))
        QShortcut("Delete",d).activated.connect(delete_shown)
        for k,cb in (("Left",lambda:step(-1)),("Right",lambda:step(1)),("Space",toggle)):
            shortcut=QShortcut(k,d)
            shortcut.activated.connect(cb)
        timer.timeout.connect(lambda:step(1))
        d.showFullScreen()
        step(0)
        timer.start()
        d.exec()
        timer.stop()
        d.deleteLater()

    def open_library(self):
        self.prior_view=None
        self.library=True
        self.nameless=""
        self.current=None
        self.queue=""
        self.mode="faces"
        self.face_mode=False
        self.people.clearSelection()
        self.people.setCurrentIndex(QModelIndex())
        self.reload()

    def filter_folder(self,*args):
        if self.library:
            self.toggle_review()

    def stack_clicked(self):
        if self.open_gid is not None:
            self.show_queue(self.queue)
        else:
            self.group_tiles()

    def group_tiles(self):
        self.stack_groups.setText("Collapse groups" if self.stack_groups.isChecked() else "Expand groups")
        self.toggle_review()

    def name_selected(self):
        if not self.face_mode or self.current: return
        if self.locked(): return
        rows=self.grid.data_model.rows
        selected=[rows[i.row()] for i in self.grid.selectedIndexes()]
        if not selected: return
        paths={p.path:[p.face_id] for p in selected}
        if len(paths)!=len(selected):
            self.status("Choose only one face from each photo.")
            return
        name,ok=pick_name(self,sorted({g.name for g in self.groups if g.name}))
        name=name.strip()
        if not ok or not name: return
        if self.scanning():
            self.assign_while_scanning(selected,name)
            return
        accepted,overwrite=ask_action(self,"write",f'Write "{name}" to {len(paths):,} original photos?', "Embeds only the selected face rectangles. Anyone who receives the files can read these names.")
        if accepted:
            self.actions.run("tag",list(paths),targets=paths,name=name,replace_conflicts=overwrite)

    def shared_menu(self):
        if not self.current: return
        if self.shared is not None:
            self.shared=None
            self.together.setText("Appears with")
            self.toggle_review()
            return
        counts=defaultdict(int)
        for p in self.all_photos:
            ids={f[1] for f in p.faces}
            if self.current.id in ids:
                for gid in ids-{self.current.id}: counts[gid]+=1
        menu=QMenu(self)
        for person in sorted((g for g in self.groups if g.name and counts[g.id]),key=lambda g:-counts[g.id]):
            menu.addAction(f"{person.title}   ·   {counts[person.id]} photos").triggered.connect(lambda checked=False,gid=person.id:self.shared_photos(gid))
        if not menu.actions():menu.addAction("No other named people").setEnabled(False)
        menu.exec(self.together.mapToGlobal(self.together.rect().bottomLeft()))
        menu.deleteLater()

    def shared_photos(self,gid):
        self.shared=gid
        self.together.setText("Show everyone")
        self.face_mode=False
        self.switch.setText("Show faces")
        self.toggle_review()

    def slide(self, dx=0, dy=0):
        # A plain fade-in of the new photos: the old ones never slide over them.
        view = self.suggest if self.suggest.isVisible() else self.grid
        if view.isVisible():
            cover = QLabel(self)
            blank = QPixmap(1, 1)
            blank.fill(view.viewport().grab(QRect(1, 1, 1, 1)).toImage().pixelColor(0, 0))
            cover.setPixmap(blank)
            cover.setScaledContents(True)
            cover.setGeometry(QRect(view.viewport().mapTo(self, QPoint(0, 0)), view.viewport().size()))
            animate_away(cover, MOTION_EXIT)

    def person_point(self):
        for row, g in enumerate(self.people.data_model.rows):
            if self.current and g.id == self.current.id:
                rc = self.people.visualRect(self.people.data_model.index(row))
                return self.people.viewport().mapTo(self, QPoint(rc.x() + 21, rc.center().y()))
        return None

    def restore_group_scroll(self):
        self.grid.doItemsLayout()
        self.grid.verticalScrollBar().setValue(self.group_scroll)

    nameless = ""  # "names": nobody is named; "noface": nothing was detected
    skip = ()

    def analysed_photos(self):
        """(ids the scan has looked at, ids with a face), read once: a join per photo is far too slow on a big album."""
        looked = {i for i, in self.conn.execute("SELECT media_id FROM media_analysis WHERE model_name=?", (MODEL,))}
        faced = {i for i, in self.conn.execute(
            "SELECT DISTINCT media_id FROM media_faces WHERE model_name=? AND status!='rejected'", (MODEL,))}
        everyone = {i for i, in self.conn.execute("SELECT DISTINCT media_id FROM media_faces WHERE model_name=?", (MODEL,))}
        return looked, faced, everyone

    def noface_photos(self):
        # Only photos the scan has looked at: one still waiting for the scan is not "no face" yet.
        looked, faced, _ = self.analysed_photos()
        return [Picture(mid, path, w, h, []) for mid, path, w, h in self.conn.execute(
            "SELECT id,path,width,height FROM media_items WHERE media_type='image' ORDER BY path COLLATE NOCASE")
            if mid in looked and mid not in faced and not is_hidden(path, self.skip)]

    def nameless_photos(self):
        """Every scanned photo in which no face belongs to a named person (including photos without faces)."""
        named = {i for g in self.groups if g.name for i in (g.members or [g.id])}
        have = {p.path for p in self.all_photos if any(f[1] in named or f[3] for f in p.faces)}
        faces = {p.path: p.faces for p in self.all_photos}
        looked, _, everyone = self.analysed_photos()
        return [Picture(mid, path, w, h, faces.get(path, [])) for mid, path, w, h in self.conn.execute(
            "SELECT id,path,width,height FROM media_items WHERE media_type='image' ORDER BY path COLLATE NOCASE")
            if (mid in looked or mid in everyone) and path not in have and not is_hidden(path, self.skip)]

    def assign_photos(self,person,photos):
        """Every dropped photo goes to the person: the best matching free face, or the whole photo."""
        named = {i for g in self.groups if g.name for i in (g.members or [g.id])}
        members = list(person.members or [person.id])
        marks = ",".join("?" * len(members))
        known = [np.frombuffer(r[0], dtype="<f4") for r in self.conn.execute(
            f"SELECT embedding FROM media_faces WHERE model_name=? AND cluster_id IN ({marks}) AND length(embedding)=2048",
            [MODEL, *members])]
        center = np.mean(known, axis=0) if known else None

        def likeness(face):
            row = self.conn.execute("SELECT embedding FROM media_faces WHERE id=?", (face[0],)).fetchone()
            if center is None or not row or not row[0] or len(row[0]) != 2048:
                return -2.0
            v = np.frombuffer(row[0], dtype="<f4")
            return float(v @ center / max(np.linalg.norm(v) * np.linalg.norm(center), 1e-8))

        fids, whole, failed = [], [], 0
        for p in photos:
            free = [f for f in p.faces if f[1] not in named and not f[3] and self.tile_key(p, f) not in self.hidden_keys]
            if free:
                fids.append(max(free, key=likeness)[0])
                continue
            try:
                image, _ = read_rgb(Path(p.path))
                box = [0, 0, image.width, image.height]
                whole.append((p.id, face_crop(image, box), json.dumps(box)))
            except Exception:
                failed += 1
        if fids:
            decide_faces(self.dbpath, person.id, fids, True)
        added = []
        if whole:
            with writing(self.dbpath) as db, db:
                for mid, thumb, box in whole:
                    added.append(db.execute(
                        "INSERT INTO media_faces(media_id,thumbnail,thumbnail_mime,model_name,bbox_json,det_score,quality_score,cluster_id,status) "
                        "VALUES(?,?,'image/webp',?,?,1,0,?,'confirmed')", (mid, thumb, MODEL, box, person.id)).lastrowid)
        if fids or added:
            self.assign_undo.append((bool(fids), added))
            self.undo_order.append("assign")
            if not self.show_assigned(person.id, fids, added, [p.path for p in photos]):
                self.reload()
        message = f"Added {len(fids) + len(added):,} to {person.title}. Ctrl+Z to undo."
        if failed:
            message += f"   ·   {failed:,} could not be opened"
        self.status(message)

    def show_assigned(self, gid, fids, added, paths=()):
        """Update the screen after an assignment. False when the person is new and needs a full reread."""
        person = next((g for g in self.groups if g.id == gid), None)
        if person is None or not person.name:
            return False
        if added:
            marks = ",".join("?" * len(added))
            rows = self.conn.execute(f"""SELECT f.id,f.bbox_json,m.id,m.path,m.width,m.height FROM media_faces f
                JOIN media_items m ON m.id=f.media_id WHERE f.id IN ({marks})""", added).fetchall()
            for fid, box, mid, path, width, height in rows:
                for album in [self.photos] + ([self.all_photos] if self.all_photos is not self.photos else []):
                    photo = next((p for p in album if p.id == mid), None)
                    if photo is None:
                        photo = Picture(mid, path, width, height)
                        album.append(photo)
                    photo.faces.append((fid, gid, box, ""))
        was_suggesting = self.suggesting
        self.move_faces(gid, set(fids) | set(added))
        paths, fids = set(paths), set(fids)
        if was_suggesting:
            self.remove_suggestions([i for i, c in enumerate(self.candidates)
                                     if c.face_id in fids or c.path in paths])
            if not self.candidates:
                self.look_again()
            return True
        view = self.grid
        leaving = []
        for i, row in enumerate(view.data_model.rows):
            moved = row.face_id in fids or any(f[0] in fids for f in row.faces) or row.path in paths
            if moved and (self.queue or self.nameless or (self.current and self.current.id != gid)):
                leaving.append(i)
        bar = view.verticalScrollBar()
        pos = bar.value()
        view.selectionModel().clearSelection()
        view.data_model.remove_at(leaving)
        view.doItemsLayout()
        bar.setValue(pos)
        self.show_selection_bar()
        QTimer.singleShot(0, self.count_nameless)
        return True

    def undo_assign(self):
        decided, added = self.assign_undo.pop()
        if decided:
            reverse_faces(self.dbpath)
        if added:
            with writing(self.dbpath) as db, db:
                db.executemany("DELETE FROM media_faces WHERE id=?", [(i,) for i in added])
                db.executemany("DELETE FROM facealbum_names WHERE face_id=?", [(i,) for i in added])
        self.reload()
        self.status("Undone")

    def show_nameless(self, kind="names"):
        self.slide(dy=-80)
        self.open_gid = None
        self.prior_view = None
        self.library = False
        self.queue = ""
        self.current = None
        self.people.clearSelection()
        self.people.setCurrentIndex(QModelIndex())
        self.face_mode = False
        self.nameless = kind
        self.set_filter()

    def show_queue(self,key):
        self.nameless = ""
        self.slide(dx=120)
        if self.open_gid is not None:
            QTimer.singleShot(0, self.restore_group_scroll)
        if self.open_gid is not None:
            self.open_gid = None
            self.stack_groups.setChecked(False)
            self.stack_groups.setText("Expand groups")
        self.prior_view=None
        self.library=False
        self.queue=key
        self.current=None
        self.people.clearSelection()
        self.people.setCurrentIndex(QModelIndex())
        self.face_mode=True
        self.switch.setText("Show photos")
        self.set_filter()

    def group_picks(self, rows):
        if self.stack_groups.isChecked():
            return rows
        gids = {r.faces[0][1] for r in rows}
        return [Picture(p.id, p.path, p.w, p.h, [f], f[0]) for p, f in self.buckets[self.queue] if f[1] in gids] or rows

    def ignore_selected(self):
        if not self.queue or self.locked() or not self.face_mode: return
        picks=self.grid.selectionModel().selectedRows()
        if not picks: return
        first=min(i.row() for i in picks)
        self.change_hidden(self.group_picks([self.grid.data_model.rows[i.row()] for i in picks]))
        count=len(self.grid.data_model.rows)
        if count:
            from PySide6.QtCore import QItemSelectionModel
            index=self.grid.data_model.index(min(first,count-1))
            self.grid.selectionModel().select(index,QItemSelectionModel.ClearAndSelect)
            self.grid.setCurrentIndex(index)

    def hide_keys(self, keys, restoring=False):
        """Ignore or restore. Returns the faces that newly disappeared, look-alikes included."""
        before = set(self.hidden_keys)
        tiles = set(get_setting(self.conn, "ignored.tiles", []))
        kept = set(get_setting(self.conn, "ignored.not", []))
        self.ignore_undo.append((sorted(tiles), sorted(kept)))
        self.undo_order.append("ignore")
        tiles, kept = (tiles - keys, kept | keys) if restoring else (tiles | keys, kept - keys)
        with writing(self.dbpath) as db,db:
            put(db,"ignored.tiles",sorted(tiles))
            put(db,"ignored.not",sorted(kept))
        self.refresh_hidden(fresh=False)
        return self.hidden_keys - before

    def paths_of(self, keys, picks=()):
        return {p.path for p in picks} | {self.likeness.paths[k] for k in keys if k in self.likeness.paths}

    def drop_tiles(self, keys, paths):
        """Take just-ignored faces off the screen. Rereading the album froze the window for 10 seconds."""
        hit = lambda p, f: p.path in paths and self.tile_key(p, f) in keys
        left, moved, seen = set(), [], set()
        for album in (self.photos, self.all_photos):
            for p in album:
                if p.path not in paths:
                    continue
                for i, f in enumerate(p.faces):
                    if hit(p, f):
                        if f[1] != -f[0]:
                            left.add(f[1])
                            p.faces[i] = (f[0], -f[0], f[2], "")
                        if f[0] not in seen:
                            seen.add(f[0])
                            moved.append((p, p.faces[i]))
        self.recount(left)   # ignored faces belong to nobody
        self.pool = [x for x in self.pool if not hit(*x)] + moved
        self.buckets["Unnamed"] = [x for x in self.buckets["Unnamed"] if not hit(*x)]
        self.buckets["Ignored"] = [x for x in self.buckets["Ignored"] if not hit(*x)] + moved
        self.unnamed.setText(f"Unnamed ({len(self.buckets['Unnamed']):,})")
        self.people.viewport().update()
        if self.suggesting:
            view = self.suggest
            gone = [i for i, c in enumerate(self.candidates) if hit(c, c.faces[0])]
        else:
            view, gone = self.grid, []
            if self.queue or self.current:
                for i, row in enumerate(view.data_model.rows):
                    if not any(hit(row, f) or (row.path in paths and f[1] == -f[0]) for f in row.faces):
                        continue
                    if not self.face_mode:
                        row.faces = [f for f in row.faces
                                     if (f[1] == self.current.id if self.current else not hit(row, f))]
                    if self.face_mode or not row.faces:
                        gone.append(i)
            self.ignored.setVisible(bool(self.queue) and bool(self.buckets["Ignored"]))
        bar = view.verticalScrollBar()
        pos = bar.value()
        view.selectionModel().clearSelection()
        view.data_model.remove_at(gone)
        view.doItemsLayout()
        bar.setValue(pos)
        if self.suggesting:
            self.candidates = view.data_model.rows
            self.suggest_selection()
            if not self.candidates:
                self.stack.setCurrentWidget(self.empty)
        else:
            self.show_selection_bar()
            if self.open_gid is not None and not view.data_model.rows:
                self.set_filter()

    deleting = []

    def drop_photos(self, paths):
        """Take deleted photos out of memory and off the screen."""
        if not paths:
            return
        left = {f[1] for p in self.all_photos for f in p.faces if p.path in paths}
        same = self.all_photos is self.photos
        self.photos = [p for p in self.photos if p.path not in paths]
        self.all_photos = self.photos if same else [p for p in self.all_photos if p.path not in paths]
        self.pool = [x for x in self.pool if x[0].path not in paths]
        for key in self.buckets:
            self.buckets[key] = [x for x in self.buckets[key] if x[0].path not in paths]
        self.unnamed.setText(f"Unnamed ({len(self.buckets['Unnamed']):,})")
        self.recount(left)
        self.people.viewport().update()
        view = self.suggest if self.suggesting else self.grid
        bar = view.verticalScrollBar()
        pos = bar.value()
        view.selectionModel().clearSelection()
        view.data_model.remove_at([i for i, row in enumerate(view.data_model.rows) if row.path in paths])
        view.doItemsLayout()
        bar.setValue(pos)
        if self.suggesting:
            self.candidates = view.data_model.rows
            self.suggest_selection()
        else:
            self.show_selection_bar()
        QTimer.singleShot(0, self.count_nameless)

    def recount(self, gids):
        if not gids:
            return
        photos, named = defaultdict(int), defaultdict(int)
        for p in self.all_photos:
            for gid in {f[1] for f in p.faces} & gids:
                photos[gid] += 1
            for f in p.faces:
                if f[1] in gids and f[3]:
                    named[f[1]] += 1
        for g in self.groups:
            if g.id in gids:
                g.count, g.named = photos[g.id], named[g.id]

    def forget_lookalikes(self, rejected):
        """Right after No or Ignore, drop suggestions closer to that face than to the person."""
        if not (self.suggesting and self.current and self.candidates):
            return
        look = self.likeness
        no = look.at(rejected)
        yes = look.at(f[0] for p in self.all_photos for f in p.faces if f[1] == self.current.id)
        rows = [i for i, c in enumerate(self.candidates) if c.face_id in look.index]
        if not (no and yes and rows):
            return
        at = [look.index[self.candidates[i].face_id] for i in rows]
        neg = look.closest(np.array(at), no)
        close = np.flatnonzero(neg >= .45)
        if not len(close):
            return
        pos = look.closest(np.array(at)[close], yes)
        self.remove_suggestions([rows[i] for i, p in zip(close, pos) if neg[i] > p])

    def remove_suggestions(self, rows):
        bar = self.suggest.verticalScrollBar()
        pos = bar.value()
        self.suggest.selectionModel().clearSelection()
        self.suggest.data_model.remove_at(rows)
        self.suggest.doItemsLayout()
        bar.setValue(pos)
        self.candidates = self.suggest.data_model.rows
        self.suggest_selection()

    def confirm_on_screen(self, fids):
        """Move just-confirmed faces to the current person without rereading the album."""
        self.move_faces(self.current.id, set(fids))

    def move_faces(self, gid, fids):
        left = {gid}
        for album in (self.photos, self.all_photos):
            for p in album:
                for i, f in enumerate(p.faces):
                    if f[0] in fids:
                        left.add(f[1])
                        p.faces[i] = (f[0], gid, f[2], f[3])
        if self.likeness.named is not None:
            self.likeness.named |= fids
        self.pool = [x for x in self.pool if x[1][0] not in fids]
        for key in self.buckets:
            self.buckets[key] = [x for x in self.buckets[key] if x[1][0] not in fids]
        self.unnamed.setText(f"Unnamed ({len(self.buckets['Unnamed']):,})")
        self.grid.data_model.doubtful -= fids
        self.recount(left)
        self.people.viewport().update()
        QTimer.singleShot(0, self.queue_names)   # names still go into the photo files

    def undo_ignore(self):
        tiles,kept=self.ignore_undo.pop()
        with writing(self.dbpath) as db,db:
            put(db,"ignored.tiles",tiles)
            put(db,"ignored.not",kept)
        self.refresh_after_change()
        self.status("Undone")

    def change_hidden(self,picks):
        if not self.scan_ready(): return
        keys={self.tile_key(p,p.faces[0]) for p in picks}
        self.grid.ghost([i for i,p in enumerate(self.grid.data_model.rows) if self.tile_key(p,p.faces[0]) in keys])
        hidden=self.hide_keys(keys, restoring=self.queue=="Ignored")
        if self.queue!="Ignored":
            self.drop_tiles(hidden, self.paths_of(hidden, picks))
            return
        scroll=self.grid.verticalScrollBar().value()
        self.update_queue()
        self.set_filter()
        self.grid.doItemsLayout()
        self.grid.verticalScrollBar().setValue(scroll)

    def tile_action(self,idx,ignore):
        if self.locked() or not self.queue:
            return
        row=self.grid.data_model.rows[idx.row()]
        if ignore:
            self.change_hidden(self.group_picks([row]))
            return
        if not self.stack_groups.isChecked():
            self.open_group(row.faces[0][1])
            return
        if ignore:
            self.change_hidden([row])
            return
        from PySide6.QtWidgets import QCompleter
        edit=QLineEdit(self.grid.viewport())
        edit.setPlaceholderText("Add a name")
        from PySide6.QtGui import QShortcut
        esc=QShortcut(Qt.Key_Escape,edit)
        esc.activated.connect(edit.deleteLater)
        choices=QCompleter(sorted({g.name for g in self.groups if g.name}),edit)
        choices.setCaseSensitivity(Qt.CaseInsensitive)
        match_anywhere(choices)
        edit.setCompleter(choices)
        r=self.grid.visualRect(idx)
        edit.setGeometry(r.left()+3,r.bottom()-37,r.width()-6,35)
        def save():
            name=edit.text().strip()
            edit.hide()
            if name and not self.busy() and idx.isValid() and idx.row()<len(self.grid.data_model.rows) and self.grid.data_model.rows[idx.row()] is row:
                self.actions.tag(name,[row.path],row.face_id)
        edit.returnPressed.connect(save)
        edit.editingFinished.connect(edit.deleteLater)
        self.grid.verticalScrollBar().valueChanged.connect(edit.deleteLater)
        self.grid.data_model.modelReset.connect(edit.deleteLater)
        edit.show()
        edit.setFocus()

    def person_menu(self,pos):
        if self.busy(): return
        idx=self.people.indexAt(pos)
        if not idx.isValid():return
        g=self.people.model().rows[idx.row()]
        chosen=self.chosen_people()
        if g not in chosen: chosen=[g]
        many=len(chosen)>1
        paths=self.people_paths(chosen)
        menu=QMenu(self)
        if not many:
            menu.addAction("Edit album name…").triggered.connect(lambda:self.edit_person(g))
        menu.addAction("Use embedded names").triggered.connect(lambda:self.contact_name(chosen,None))
        menu.addAction("Remove from People").triggered.connect(lambda:self.contact_name(chosen,""))
        if paths:
            menu.addSeparator()
            menu.addAction("Star").triggered.connect(lambda:self.collection("★",paths=paths))
            menu.addAction("Add to album…").triggered.connect(lambda:self.collection(None,paths=paths))
            menu.addAction(f"Copy {len(paths):,} photos to…").triggered.connect(lambda:self.actions.transfer("copy",paths))
            menu.addAction(f"Move {len(paths):,} photos to…").triggered.connect(lambda:self.actions.transfer("move",paths))
        menu.addSeparator()
        menu.addAction(f"Ignore {len(chosen):,} people" if many else "Ignore person").triggered.connect(lambda:self.ignore_people(chosen))
        if paths:
            menu.addAction(f"Delete {len(paths):,} photos\tDel").triggered.connect(lambda:self.delete_people(chosen))
        menu.exec(self.people.viewport().mapToGlobal(pos))
        menu.deleteLater()

    def people_paths(self, people):
        """Every photo shown on these people's pages, each once."""
        ids = {g.id for g in people}
        return [p.path for p in self.photos if any(f[1] in ids for f in p.faces)]

    def delete_people(self, people):
        paths = self.people_paths(people)
        if self.busy() or not paths:
            return
        who = people[0].title if len(people) == 1 else f"{len(people):,} people"
        if self.confirm_many_deletes(len(paths), f" of {who}", " Anyone else in them goes too."):
            self.actions.run("recycle", paths)

    def confirm_ignore_person(self,name,count):
        many=name.endswith(" people")
        box=QMessageBox(QMessageBox.Warning,"Ignore people" if many else "Ignore person",f"Ignore {name}?",parent=self)
        box.setInformativeText(f"This hides ALL {count:,} faces of {'these people' if many else 'this person'}, and faces that look like them.")
        yes=box.addButton("Ignore",QMessageBox.DestructiveRole)
        colour(yes,"ignore")
        box.setDefaultButton(box.addButton("Cancel",QMessageBox.RejectRole))
        box.exec()
        return box.clickedButton() is yes

    def ignore_person(self,group=None):
        group=group or self.current
        if group: self.ignore_people([group])

    def ignore_people(self,people):
        if not people or self.locked() or not self.scan_ready():return
        ids={g.id for g in people}
        keys={self.tile_key(p,f) for p in self.all_photos for f in p.faces if f[1] in ids}-self.hidden_keys
        if not keys:return
        name=people[0].title if len(people)==1 else f"{len(people):,} people"
        if not self.confirm_ignore_person(name,len(keys)):return
        hidden=self.hide_keys(keys)
        self.current=None
        self.prior_view=None
        self.people.clearSelection()
        self.people.setCurrentIndex(QModelIndex())
        self.drop_tiles(hidden, self.paths_of(hidden))
        self.groups = [g for g in self.groups if g.count]
        self.fill_people()
        self.set_filter()
        self.status(f"Ignored {name}: {len(hidden):,} faces. Ctrl+Z to undo.")

    def refresh_open_person(self):
        """A person's page opened during a scan lists the photos loaded so far: when the live count says
        there are more, load the page again (not more often than every 15 s, never under the user's hands)."""
        g = self.current
        if (not g or self.suggesting or self.open_gid is not None or not self.scanning() or self.selection()
                or time.monotonic() - self.last_preview < 15 or QApplication.activeModalWidget()
                or QApplication.activePopupWidget() or isinstance(QApplication.focusWidget(), QLineEdit)):
            return
        live = next((x.count for x in self.groups if x.id == g.id), None)
        shown = len({p.path for p in self.grid.data_model.rows})
        if live is not None and live != shown and not self.library and not self.nameless:
            self.last_preview = time.monotonic()
            QTimer.singleShot(0, self.reload)

    def hidden_face_ids(self):
        """Faces the person pages do not list because they were ignored: they must not be counted either."""
        by_key, ids = self.likeness.by_key, self.likeness.ids
        return frozenset(ids[i] for key in self.hidden_keys for i in by_key.get(key, ()))

    def live_people(self):
        """During a scan, after every change to the album: count the groups in the background and re-sort."""
        if (self.live_job or not self.conn or self.worker or self.busy()
                or QApplication.mouseButtons() or QApplication.activeModalWidget()):
            return
        try:
            version = self.conn.execute("PRAGMA data_version").fetchone()[0]
        except sqlite3.Error:
            return
        if version == getattr(self, "live_version", None):
            return   # nothing was saved since the last count
        self.live_version = version
        job = self.live_job = LiveGroups(self.dbpath, set(self.live_covers), self.hidden_face_ids(), frozenset(self.unreliable), self)
        job.found.connect(self.show_live_people)
        job.finished.connect(self.live_done)
        job.start()

    def live_done(self):
        job, self.live_job = self.live_job, None
        if job:
            job.deleteLater()

    def show_live_people(self, data):
        counts, covers = data
        if not self.conn:
            return
        self.live_covers.update(covers)
        known = set()
        for g in self.groups:
            if g.id <= 0:
                continue
            members = g.members or (g.id,)
            known.update(members)
            if g.name:
                g.count = sum(counts.get(i, 0) for i in members)
            else:
                g.count = counts.get(g.id, 0)   # exact: a group that lost faces must shrink, or drop out
            if not g.cover and g.id in self.live_covers:
                g.cover = self.live_covers[g.id]
        fresh = [Group(gid, self.live_covers[gid], "", n) for gid, n in counts.items()
                 if gid not in known and gid > self.live_seen and n >= MIN_PERSON and gid in self.live_covers]
        self.groups = sorted((g for g in self.groups + fresh if g.name or g.count or g is self.current or g.id <= 0),
                             key=lambda g: (-g.count, g.id))
        number_people(self.groups)
        wanted = [(g.id, g.count, g.number) for g in self.groups if g.name or g.count >= MIN_PERSON]
        if wanted != self.live_shown:
            self.live_shown = wanted
            self.fill_people()
        self.refresh_open_person()

    def by_likeness(self, rows, limit=6000):
        """Faces that look alike sit next to each other (shots taken together stay together): start from the
        first face and always step to the most similar one not shown yet."""
        rows = list(rows)
        if not self.conn or not 3 <= len(rows) <= limit:
            return rows
        ids = [r.face_id or (r.faces[0][0] if r.faces else 0) for r in rows]
        vectors = {}
        for i in range(0, len(ids), 900):
            chunk = [x for x in ids[i:i + 900] if x]
            marks = ",".join("?" * len(chunk))
            for fid, blob in self.conn.execute(f"SELECT id,embedding FROM media_faces WHERE id IN ({marks})", chunk):
                if blob and len(blob) == 2048:
                    vectors[fid] = unit(np.frombuffer(blob, dtype="<f4"))
        have = [k for k, fid in enumerate(ids) if fid in vectors]
        if len(have) < 3:
            return rows
        matrix = np.stack([vectors[ids[k]] for k in have]).astype(np.float32)
        score = matrix @ matrix.T
        left = np.ones(len(have), bool)
        order, now = [], 0
        for _ in range(len(have)):
            order.append(now)
            left[now] = False
            if len(order) == len(have):
                break
            row = np.where(left, score[now], -2.0)
            now = int(row.argmax())
        placed = {have[k] for k in order}
        # Faces without a stored vector keep their place at the end.
        return [rows[have[k]] for k in order] + [rows[k] for k in range(len(rows)) if k not in placed]

    def suggestions_for(self, group):
        found = suggestions(self.conn, group, self.all_photos, self.grid.data_model.doubtful, self.unreliable,
                            self.ignored_faces(), self.likeness,
                            [set(g.members or [g.id]) for g in self.groups if g.name and g.id != group.id])
        return [c for c in found if self.tile_key(c, c.faces[0]) not in self.hidden_keys]

    def count_suggestions(self, token=None, waiting=None):
        """One person per turn, so the window stays responsive; every named person gets a count."""
        if token is None:
            self.count_token = token = object()
            named = [g for g in self.groups if g.name and g.id > 0]
            shown = [g for g in self.groups if not g.name and g.id > 0 and g.count >= MIN_PERSON]
            known = self.people.data_model.suggested
            # Named people first (always recounted), then every listed "Person N" that has no count yet.
            waiting = named + [g for g in shown if g.id not in known]
            keep = {g.id for g in named + shown}
            self.people.data_model.suggested = {k: v for k, v in known.items() if k in keep}
        if token is not self.count_token or not self.conn:
            return
        if self.busy():
            QTimer.singleShot(2000, lambda: self.count_suggestions(token, waiting))
            return
        if waiting:
            g = waiting.pop(0)
            self.people.data_model.suggested[g.id] = len(self.suggestions_for(g))
            self.people.viewport().update()
            QTimer.singleShot(30, lambda: self.count_suggestions(token, waiting))

    def begin_rename(self):
        g = self.current
        if not g or g.id <= 0 or self.busy():
            return
        from PySide6.QtWidgets import QCompleter
        choices = QCompleter(sorted({x.name for x in self.groups if x.name and x is not g}), self.rename_edit)
        choices.setCaseSensitivity(Qt.CaseInsensitive)
        match_anywhere(choices)
        self.rename_edit.setCompleter(choices)   # the same name hints as the box on an unnamed group
        self.rename_edit.setText(g.name or g.title)   # an unnamed "Person 7" is named the same way
        self.heading.hide()
        self.rename_edit.show()
        self.rename_edit.setFocus()
        self.rename_edit.selectAll()

    def end_rename(self, save):
        if not self.rename_edit.isVisible():
            return
        name = self.rename_edit.text().strip()
        g = self.current
        self.rename_edit.hide()
        self.heading.show()
        if save and g and name and name != g.name and name != g.title and not any(c in name for c in "/\\"):
            if g.name:
                self.contact_name(g, name)
            else:
                # An unnamed "Person N" gets its name like any other assignment, so the files get it too.
                rows = list(self.grid.data_model.rows)
                if self.scanning():
                    self.assign_while_scanning(rows, name)
                else:
                    self.assign_to(name, rows)

    def edit_person(self,g):
        name,ok=QInputDialog.getText(self,"Album name","Photos stay unchanged. An existing name combines the groups.",text=g.name)
        if ok and name.strip() and not any(c in name for c in "/\\"):
            self.contact_name(g,name.strip())

    def contact_name(self,g,name):
        if self.busy():return
        people = g if isinstance(g, list) else [g]
        g = people[0]
        with writing(self.dbpath) as db,db:
            contacts=get_setting(db,"local.contacts",{})
            separated=set(get_setting(db,"separated",[]))
            for i in [i for person in people for i in (person.members or [person.id])]:
                if name is None:contacts.pop(str(i),None)
                else:contacts[str(i)]=name
                separated.discard(i)
            put(db,"local.contacts",contacts)
            put(db,"separated",sorted(separated))
        self.current=g if len(people)==1 else None
        self.people.clearSelection()
        self.library=False
        self.reload()
        self.status("Album updated. Embedded names are unchanged.")

    def fill_people(self, *args):
        needle = self.find.text().strip().casefold()
        expanded=self.expand_people.isChecked()
        self.expand_people.setText("Hide unnamed groups" if expanded else "Show unnamed groups")
        found = [g for g in self.groups
                 if (g.name or needle or (expanded and g.id > 0 and g.count >= MIN_PERSON)) and needle in g.title.casefold()]
        found.sort(key=lambda g: -g.count)   # one list, biggest first: named and unnamed together
        sm = self.people.selectionModel()
        bar = self.people.verticalScrollBar()
        place = bar.value()
        picked = {g.id for g in self.chosen_people()}
        sm.blockSignals(True)
        try:
            self.people.data_model.reset(found)
            if len(picked) > 1:
                from PySide6.QtCore import QItemSelectionModel
                for row, g in enumerate(found):
                    if g.id in picked:
                        sm.select(self.people.data_model.index(row), QItemSelectionModel.Select)
            elif self.current and self.current in found:
                self.people.setCurrentIndex(self.people.data_model.index(found.index(self.current)))
        finally:
            sm.blockSignals(False)
        bar.setValue(place)

    def group_id(self):
        return self.current.id if self.current else None

    def mark_faces(self, state):
        if self.busy() or not self.face_mode:
            return
        rows = self.grid.data_model.rows
        ids = [(state, rows[i.row()].face_id) for i in self.grid.selectionModel().selectedRows()]
        if not ids:
            return
        with writing(self.dbpath) as db, db:
            db.executemany("UPDATE media_faces SET status=? WHERE id=?", ids)
            if self.current and self.review.isChecked() and state=="confirmed":
                accepted=set(get_setting(db,"review.accepted",[]))
                for idx in self.grid.selectionModel().selectedRows():
                    p=rows[idx.row()]
                    accepted.add(str((p.face_id,self.current.id,p.path,p.faces[0][2])))
                put(db,"review.accepted",sorted(accepted))
        checking=self.review.isChecked()
        self.reload()
        if checking and self.review_set:
            self.review.setChecked(True)
            self.toggle_review()
        self.status(f"{len(ids):,} updated in this album. Original files unchanged.")

    def open_view(self, mode):
        self.prior_view=None
        self.library=False
        self.queue=""
        self.current = None
        self.mode = mode
        self.face_mode = True
        self.switch.setText("Show photos")
        self.find.clear()
        self.reload()

    def all_faces(self):
        self.prior_view=None
        self.library=False
        self.face_mode=True
        self.switch.setText("Show photos")
        self.queue=""
        if self.mode != "faces":
            self.open_view("faces")
            return
        self.current = None
        self.people.clearSelection()
        self.people.setCurrentIndex(QModelIndex())
        self.find.clear()
        self.set_filter()
        self.grid.setFocus()

    def show_similar(self):
        if self.busy() or not self.groups:
            return
        if self.suggesting:
            prior=getattr(self,"prior_view",None)
            self.prior_view=None
            if prior:
                q,mode,scroll,faces=prior
                self.current=None
                self.people.clearSelection()
                self.people.setCurrentIndex(QModelIndex())
                self.queue=q
                self.mode=mode
                self.face_mode=faces
                self.set_filter()
                self.grid.doItemsLayout()
                self.grid.verticalScrollBar().setValue(scroll)
                return
            self.set_filter()
            return
        gid = self.group_id()
        selected = self.grid.selectionModel().selectedRows()
        if not gid and self.face_mode and len(selected)==1:
            row = self.grid.data_model.rows[selected[0].row()]
            gid = row.faces[0][1]
            if row.face_id in self.grid.data_model.doubtful:
                self.status("Confirm this uncertain face before comparing groups.")
                return
        if not gid:
            self.status("Select one face or person to see suggestions.")
            return
        if not self.current:
            self.prior_view=(self.queue,self.mode,self.grid.verticalScrollBar().value(),self.face_mode)
            self.current = next((g for g in self.groups if g.id==gid),None)
            if not self.current:
                return
            self.fill_people()
            self.set_filter()
        self.suggesting = True
        self.grid.clearSelection()
        self.similar.setEnabled(True)
        self.actions.bar.hide()
        self.namebox.hide()
        self.switch.hide()
        self.confirm_many.show()
        self.ignored.hide()
        self.stack_groups.hide()
        self.similar.setText("Back")
        self.heading.setText(self.current.title)
        self.source.setText('Y yes · N no · I ignore')
        self.source.setToolTip("")
        self.source.show()
        self.suggest.data_model.reset(self.candidates)
        self.stack.setCurrentWidget(self.suggest if self.candidates else self.empty)
        self.empty.setText("No more suggestions for this person")
        self.suggest.setFocus()
        self.suggest_selection()
        self.status(f"{len(self.candidates):,} suggestions")

    def suggest_selection(self,*args):
        n=len(self.suggest.selectionModel().selectedRows())
        self.dismiss_many.setVisible(bool(n))
        self.confirm_many.setText("Confirm selected" if n else "Confirm all")
        self.confirm_many.setEnabled(bool(self.candidates))
        self.show_selection_bar()
        self.undo_face.setEnabled(bool(get_setting(self.conn,"face.undo",[])))

    def causes(self, row, limit=40):
        """The person's faces most like this suggestion: (likeness, face id, how it got there)."""
        look, gid = self.likeness, self.current.id
        candidate = look.index.get(self.candidates[row].face_id)
        mine = [f[0] for p in self.all_photos for f in p.faces
                if f[1] == gid and f[0] in look.index and f[0] not in self.grid.data_model.doubtful]
        if candidate is None or not mine:
            return []
        sims = look.vectors[look.at(mine)] @ look.vectors[candidate]
        found = []
        for i in np.argsort(-sims)[:limit]:
            status = self.conn.execute("SELECT status FROM media_faces WHERE id=?", (mine[i],)).fetchone()[0]
            found.append((float(sims[i]), mine[i], "You confirmed" if status == "confirmed" else "Automatic"))
        return found

    def why_dialog(self, row):
        from PySide6.QtWidgets import QAbstractItemView, QListView, QListWidget, QListWidgetItem
        person, face = self.current, self.candidates[row]
        d = QDialog(self)
        d.setWindowTitle(f"Why suggested for {person.title}")
        d.resize(760, 560)
        layout = QVBoxLayout(d)
        head = QHBoxLayout()
        shown = QLabel()
        shown.setPixmap(self.people.data_model.icon(face.face_id).scaled(
            72, 72, Qt.KeepAspectRatio, Qt.SmoothTransformation))
        head.addWidget(shown)
        text = QLabel(f"Closest faces in {person.title}, most alike first.\nTick the wrong ones.")
        head.addWidget(text, 1)
        remove = button("Unassign", d.accept)
        remove.setToolTip(f"Take the ticked faces out of {person.title}")
        remove.hide()
        head.addWidget(remove)
        head.addWidget(button("Close", d.reject))
        layout.addLayout(head)
        listing = QListWidget()
        listing.setViewMode(QListView.IconMode)
        listing.setIconSize(QSize(104, 104))
        listing.setGridSize(QSize(140, 168))
        listing.setWordWrap(True)
        listing.setResizeMode(QListView.Adjust)
        listing.setMovement(QListView.Static)
        listing.setSelectionMode(QAbstractItemView.NoSelection)
        for sim, fid, how in self.causes(row):
            item = QListWidgetItem(QIcon(self.people.data_model.icon(fid)), f"{sim:.0%}\n{how}", listing)
            item.setData(Qt.UserRole, fid)
            item.setSizeHint(QSize(136, 164))
            item.setFlags(Qt.ItemIsEnabled | Qt.ItemIsUserCheckable)
            item.setCheckState(Qt.Unchecked)
        ticked = lambda: [listing.item(i).data(Qt.UserRole) for i in range(listing.count())
                          if listing.item(i).checkState() == Qt.Checked]
        listing.itemChanged.connect(lambda *_: remove.setVisible(bool(ticked())))
        layout.addWidget(listing)
        d.listing, d.remove, d.ticked = listing, remove, ticked
        return d

    def why_suggested(self, row):
        if self.busy() or not self.suggesting or row >= len(self.candidates):
            return
        d = self.why_dialog(row)
        fids = d.ticked() if d.exec() else []
        d.deleteLater()
        if fids:
            self.take_out(fids)

    def take_out(self, fids):
        gid = self.current.id
        remove_from_person(self.dbpath, list(self.current.members or [gid]), fids)
        self.restore_suggestions(gid)   # the suggestions they caused go with them
        self.status(f"Removed {len(fids):,} from this person. Names already in the files stay.")

    def look_again(self):
        """Fresh suggestions from what is already in memory; no rereading of the album."""
        self.set_filter()
        self.show_similar()

    def decide(self,index,accept):
        if not self.suggesting or self.busy():
            return
        if index is None:
            targets = [i.row() for i in self.suggest.selectionModel().selectedRows()] or list(range(len(self.candidates)))
            if accept and len(targets)>1 and not ask_action(self, "faces",
                    f"Add {len(targets)} faces to {self.current.title}? This changes the album only.")[0]:
                return
        else:
            targets = [index]
        ids = [self.candidates[i].face_id for i in targets]
        self.suggest.ghost(list(targets), "yes" if accept else "no", self.person_point())
        decide_faces(self.dbpath,self.current.id,ids,accept)
        self.undo_order.append("face")
        if accept:
            self.confirm_on_screen(ids)
        self.remove_suggestions(list(targets))
        if not accept:
            self.forget_lookalikes(ids)
        if not self.candidates:
            # Everything answered: now look again, the new answers can turn up more.
            self.look_again()
            return
        from PySide6.QtCore import QItemSelectionModel
        index = self.suggest.data_model.index(min(min(targets), len(self.candidates) - 1))
        self.suggest.selectionModel().setCurrentIndex(index, QItemSelectionModel.NoUpdate)
        self.status(f"{len(self.candidates):,} suggestions")

    def suggest_menu(self, pos):
        if self.busy() or not self.suggesting or not self.current:
            return
        from PySide6.QtCore import QItemSelectionModel
        sm = self.suggest.selectionModel()
        idx = self.suggest.indexAt(pos)
        if idx.isValid() and not sm.isSelected(idx):
            sm.select(idx, QItemSelectionModel.ClearAndSelect)
            sm.setCurrentIndex(idx, QItemSelectionModel.NoUpdate)
        rows = [i.row() for i in sm.selectedRows() if i.row() < len(self.candidates)]
        if not rows:
            return
        title = self.current.title
        menu = QMenu(self)
        menu.addAction("Yes, this is " + title).triggered.connect(lambda: self.decide(None, True))
        menu.addAction("No, not " + title).triggered.connect(lambda: self.decide(None, False))
        menu.addAction("Ignore face\tI").triggered.connect(lambda: self.ignore_candidates(rows))
        menu.addAction("Assign to another person…").triggered.connect(lambda: self.assign_selection())
        if len(rows) == 1:
            menu.addAction("Why suggested?").triggered.connect(lambda: self.why_suggested(rows[0]))
            path = self.candidates[rows[0]].path
            menu.addSeparator()
            menu.addAction("Open").triggered.connect(lambda: open_original(path))
            menu.addAction("Show in Explorer").triggered.connect(lambda: reveal(path))
        menu.addSeparator()
        paths = list(dict.fromkeys(self.candidates[i].path for i in rows))
        menu.addAction("Delete\tDel").triggered.connect(lambda: self.recycle_suggested(paths))
        menu.exec(self.suggest.viewport().mapToGlobal(pos))
        menu.deleteLater()

    def refresh_after_change(self):
        if self.suggesting and self.current:
            self.restore_suggestions(self.current.id)
        else:
            self.reload()

    def action_picks(self, stacks_too=True):
        view = self.suggest if self.suggesting else self.grid
        rows = view.data_model.rows
        picks = [rows[i.row()] for i in view.selectionModel().selectedRows() if i.row() < len(rows)]
        stacks = {p.face_id for p in picks} & set(getattr(view.data_model, "stack_counts", {}))
        if stacks_too and stacks and self.queue:
            gids = {p.faces[0][1] for p in picks if p.face_id in stacks}
            seen = {p.face_id for p in picks}
            picks += [Picture(p.id, p.path, p.w, p.h, [f], f[0]) for p, f in self.buckets[self.queue]
                      if f[1] in gids and f[0] not in seen]
        return picks

    def ask_person(self):
        names = sorted({g.name for g in self.groups if g.name}, key=str.casefold)
        name, ok = pick_name(self, [""] + names)
        name = " ".join(name.split())
        if not ok or not name:
            return ""
        if any(ord(c) < 32 or c in "/\\" for c in name):
            self.status("Use a name without slashes.")
            return ""
        return name

    def assign_to(self, name, picks):
        """Assign in the album; the name writer puts it into the files by itself."""
        if self.locked() or not picks or not name or not self.scan_ready():
            return
        person = next((g for g in self.groups if g.name.casefold() == name.casefold() and g.id > 0), None)
        with writing(self.dbpath) as db, db:
            gid = person.id if person else db.execute("SELECT coalesce(max(cluster_id),0)+1 FROM media_faces").fetchone()[0]
            contacts = get_setting(db, "local.contacts", {})
            contacts[str(gid)] = name
            put(db, "local.contacts", contacts)
        faces = [p for p in picks if p.face_id]
        photos = [p for p in picks if not p.face_id]
        if self.current and not self.suggesting:
            # A photo opened from one person: it is that person's face that moves.
            mine = [p for p in photos if any(f[1] == self.current.id for f in p.faces)]
            faces += [Picture(p.id, p.path, p.w, p.h, [f], f[0])
                      for p in mine for f in p.faces if f[1] == self.current.id]
            photos = [p for p in photos if p not in mine]
        if faces:
            keys = {self.tile_key(p, p.faces[0]) for p in faces} & self.hidden_keys
            if keys:
                self.hide_keys(keys, restoring=True)
            decide_faces(self.dbpath, gid, [p.face_id for p in faces], True)
            self.undo_order.append("face")
            shown = self.show_assigned(gid, [p.face_id for p in faces], [])
        if photos:
            self.assign_photos(Group(gid, 0, name, members=tuple(person.members) if person else (gid,)), photos)
        if faces:
            if not shown:
                self.refresh_after_change()
            self.status(f"Added {len(faces):,} to {name}. Ctrl+Z to undo.")

    def assign_selection(self):
        picks = self.action_picks()
        if picks:
            self.assign_to(self.ask_person(), picks)

    def ignore_selection(self):
        picks = self.action_picks()
        if self.locked() or not picks or not self.scan_ready():
            return
        keys = set()
        for p in picks:
            faces = p.faces[:1] if p.face_id else p.faces
            if not p.face_id and self.current:
                faces = [f for f in faces if f[1] == self.current.id]
            elif not p.face_id:
                faces = [f for f in faces if not f[3]]
            keys |= {self.tile_key(p, f) for f in faces}
        restoring = self.queue == "Ignored" and not self.suggesting
        keys = keys & self.hidden_keys if restoring else keys - self.hidden_keys
        if not keys:
            self.status("No face here to ignore.")
            return
        hidden = self.hide_keys(keys, restoring)
        if restoring:
            self.refresh_after_change()
        else:
            self.drop_tiles(hidden, self.paths_of(hidden, picks))
        self.status(f"{'Restored' if restoring else 'Ignored'} {len(keys if restoring else hidden):,}. Ctrl+Z to undo.")

    def delete_selection(self):
        if self.people.hasFocus() and len(self.chosen_people()) > 1:
            self.delete_people(self.chosen_people())
            return
        # Only the photos on screen: a group tile must never delete the whole group.
        paths = list(dict.fromkeys(p.path for p in self.action_picks(stacks_too=False)))
        if paths:
            self.recycle_suggested(paths)

    def show_selection_bar(self):
        """With faces selected, their actions take the place of the view buttons."""
        view = self.suggest if self.suggesting else self.grid
        n = len(view.selectionModel().selectedRows())
        self.actions.counter.setText(f"{n:,} selected")
        self.actions.bar.setVisible(bool(n))
        self.view_tools.setVisible(not n)
        self.similar.setVisible(bool(self.current) and (self.suggesting or bool(not n and self.candidates)))
        self.group_ignore.setVisible(self.open_gid is not None and not self.suggesting and not n)
        self.yes_button.setVisible(self.suggesting)
        self.no_button.setVisible(self.suggesting)
        self.why_button.setVisible(self.suggesting and n == 1)
        self.unassign_button.setVisible(bool(self.current) and not self.suggesting and self.face_mode)
        self.file_button.setVisible(not self.suggesting)
        self.ignore_button.setText("Restore" if self.queue == "Ignored" and not self.suggesting else "Ignore faces")

    def file_menu(self):
        menu = QMenu(self)
        menu.addAction("Star").triggered.connect(lambda: self.collection("★"))
        menu.addAction("Add to album…").triggered.connect(lambda: self.collection(None))
        menu.addSeparator()
        menu.addAction("Copy to…").triggered.connect(lambda: self.actions.transfer("copy"))
        menu.addAction("Move to…").triggered.connect(lambda: self.actions.transfer("move"))
        menu.exec(self.file_button.mapToGlobal(self.file_button.rect().bottomLeft()))
        menu.deleteLater()

    def recycle_suggested(self, paths):
        if self.busy() or not paths:
            return
        if (self.confirm_many_deletes(len(paths)) if len(paths) > 10 else
                ask_action(self, "recycle", f"Move {len(paths):,} original photo(s) to the Recycle Bin?",
                           "The whole photo goes, including everyone else in it.")[0]):
            if self.suggesting and self.current:
                self.return_to_suggestions = (self.current.id, self.suggest.verticalScrollBar().value())
            self.actions.run("recycle", paths)

    def confirm_many_deletes(self, count, whose="", more=""):
        """Many photos at once always asks, whatever "Don't show again" says."""
        box = QMessageBox(QMessageBox.Warning, "Delete", f"Delete {count:,} photos{whose}?", parent=self)
        box.setInformativeText("The original files go to the Recycle Bin." + more)
        yes = box.addButton(f"Delete {count:,}", QMessageBox.DestructiveRole)
        colour(yes,"danger")
        box.setDefaultButton(box.addButton("Cancel", QMessageBox.RejectRole))
        box.exec()
        return box.clickedButton() is yes

    return_to_suggestions = None

    def reopen_suggestions(self):
        if not self.return_to_suggestions:
            return
        (gid, scroll), self.return_to_suggestions = self.return_to_suggestions, None
        self.current = next((g for g in self.groups if g.id == gid), None)
        if self.current:
            self.fill_people()
            self.set_filter()
            self.show_similar()
            self.suggest.verticalScrollBar().setValue(scroll)

    def ignore_candidates(self, rows):
        if self.busy() or not self.current:
            return
        keys = {self.tile_key(self.candidates[i], self.candidates[i].faces[0]) for i in rows if i < len(self.candidates)}
        if not keys:
            return
        rows = [i for i in rows if i < len(self.candidates)]
        from PySide6.QtCore import QItemSelectionModel
        paths = {self.candidates[i].path for i in rows}
        self.suggest.ghost(rows)
        turned_down = [self.candidates[i].face_id for i in rows]
        hidden = self.hide_keys(keys)
        self.drop_tiles(hidden, self.paths_of(hidden) | paths)
        self.forget_lookalikes(turned_down)
        if self.candidates:
            index = self.suggest.data_model.index(min(min(rows), len(self.candidates) - 1))
            self.suggest.selectionModel().setCurrentIndex(index, QItemSelectionModel.NoUpdate)
        self.status(f"{len(self.candidates):,} suggestions")

    def undo_last(self):
        if self.locked() or not self.scan_ready():
            return
        last = self.undo_order.pop() if self.undo_order else ""
        if last == "ignore" and self.ignore_undo:
            self.undo_ignore()
            return
        if last == "assign" and self.assign_undo:
            self.undo_assign()
            return
        if self.suggesting:
            self.undo_suggestion()
            return
        gid = reverse_faces(self.dbpath)
        if gid:
            self.current = None if self.queue else next((g for g in self.groups if g.id == gid), None)
            self.reload()
            self.status("Undone")

    def undo_suggestion(self):
        gid = reverse_faces(self.dbpath)
        if gid:
            self.restore_suggestions(gid)

    def restore_suggestions(self,gid,row=None):
        pos = self.suggest.verticalScrollBar().value()
        if row is None:
            row = self.suggest.currentIndex().row()
        self.reload()
        self.current = next((g for g in self.groups if g.id==gid),None)
        if self.current:
            self.fill_people()
            self.show_similar()
            self.suggest.verticalScrollBar().setValue(pos)
            if self.candidates and row >= 0:
                from PySide6.QtCore import QItemSelectionModel
                # Keyboard position only: a selection would turn "Confirm all" into "Confirm selected".
                index = self.suggest.data_model.index(min(row, len(self.candidates) - 1))
                self.suggest.selectionModel().setCurrentIndex(index, QItemSelectionModel.NoUpdate)

    def chosen_people(self):
        rows = self.people.data_model.rows
        return [rows[i] for i in sorted(x.row() for x in self.people.selectionModel().selectedRows()) if i < len(rows)]

    def people_selected(self, *args):
        n = len(self.chosen_people())
        if n > 1:
            self.status(f"{n:,} people selected   ·   Right-click for actions")
        elif not self.busy():
            self.status("")

    def pick_person(self, idx, *args):
        if QApplication.keyboardModifiers() & (Qt.ShiftModifier | Qt.ControlModifier):
            return
        if (QApplication.mouseButtons() & Qt.RightButton and len(self.chosen_people()) > 1
                and self.people.selectionModel().isSelected(idx)):
            return
        self.prior_view=None
        if idx.isValid():
            group = self.people.data_model.rows[idx.row()]
            if group.id not in self.loaded_groups:   # found by the live count: read its photos first
                gid = group.id
                self.reload()
                group = next((g for g in self.groups if g.id == gid), None)
                if group is None:
                    return
            if self.current is not group or self.suggesting or self.shared is not None:
                self.slide(dy=-80)
                self.nameless = ""
                self.current = group
                self.library=False
                self.face_mode=True
                self.switch.setText("Show photos")
                self.set_filter()
            self.grid.setFocus()

    def name_group(self):
        name = self.group_name.text().strip()
        if not name or self.locked():
            return
        rows = self.grid.data_model.rows
        picked = [rows[i.row()] for i in self.grid.selectionModel().selectedIndexes()] or rows
        paths = {}
        for p in picked:
            paths.setdefault(p.path, [p.face_id])
        if self.scanning():
            self.assign_while_scanning(list(picked), name)
            return
        accepted, overwrite = ask_action(self, "write", f'Write "{name}" to {len(paths):,} original photos?', "Embeds only the face rectangles. Anyone who receives the files can read these names.")
        if accepted:
            self.actions.run("tag", list(paths), targets=paths, name=name, replace_conflicts=overwrite)

    def ignore_group(self):
        if self.locked() or not self.queue:
            return
        rows = self.grid.data_model.rows
        picked = [rows[i.row()] for i in self.grid.selectionModel().selectedIndexes()] or list(rows)
        if picked:
            self.change_hidden(picked)

    def open_group(self, gid):
        self.slide(dx=-120)
        if self.open_gid is None:
            self.group_scroll = self.grid.verticalScrollBar().value()
        from PySide6.QtWidgets import QCompleter
        choices = QCompleter(sorted({g.name for g in self.groups if g.name}), self.group_name)
        choices.setCaseSensitivity(Qt.CaseInsensitive)
        match_anywhere(choices)
        self.group_name.setCompleter(choices)
        self.group_name.clear()
        self.open_gid = gid
        self.set_filter()
        self.group_name.setFocus()

    def set_filter(self):
        gid = self.open_gid
        if gid is not None:
            self.stack_groups.setChecked(True)
        self.refresh_view()
        if gid is None:
            return
        rows = [p for p in self.grid.data_model.rows if p.faces[0][1] == gid] if self.queue == "Unnamed" else []
        if not rows:
            self.open_gid = None
            self.stack_groups.setChecked(False)
            self.stack_groups.setText("Expand groups")
            self.refresh_view()
            QTimer.singleShot(0, self.restore_group_scroll)
            return
        rows = self.by_likeness(rows)
        self.grid.data_model.reset(rows)
        self.heading.setText(f"Group of {len(rows):,}")
        self.stack_groups.setText("Back")
        self.group_name.show()
        self.group_ignore.show()
        self.status("Type a name or press Ignore for the whole group, or select faces first.")

    def refresh_view(self):
        self.group_name.hide()
        self.group_ignore.hide()
        self.suggesting = False
        self.suggestbar.hide()
        self.confirm_many.hide()
        self.source.hide()
        self.suggest.data_model.clear_detail()
        self.switch.show()
        group = self.current
        self.candidates = self.by_likeness(self.suggestions_for(group)) if group and not self.busy() else []
        self.people.data_model.suggested[group.id if group else 0] = len(self.candidates)
        self.people.viewport().update()
        self.similar.setText(f"{len(self.candidates):,} suggestions" if group else "Suggestions")
        self.similar.setVisible(bool(group and self.candidates))
        self.addbtn.setVisible(not self.folders)   # later folders are added from the … menu
        self.ignored.setVisible(bool(self.queue) and bool(self.buckets["Ignored"]))
        self.ignored.setText("Hide ignored" if self.queue=="Ignored" else "Show ignored")
        self.ignored.setChecked(False)
        self.stack_groups.setVisible(bool(self.queue and self.queue!="Ignored" and self.face_mode))
        if group and group.cover:
            self.cover_label.setPixmap(shadowed(self.people.data_model.icon(group.cover), 58))
        self.cover_label.setVisible(bool(group and group.cover))
        self.similar.setToolTip("Review suggested matches for the selected person or face")
        if group or self.mode!="faces":
            self.queue=""
        self.switch.setVisible(True)
        self.unnamed.setChecked(self.queue in ("Unnamed","Ignored"))
        self.all.setChecked(not group and self.mode == "faces" and not self.queue and not self.library)
        self.shared=None
        self.together.setText("Appears with")
        self.together.setVisible(bool(group))
        self.library_btn.setChecked(self.library)
        self.folder_filter.setVisible(self.library)
        self.sort_photos.setVisible(self.library)
        self.search_photos.setVisible(self.library)
        self.collections=get_setting(self.conn,"collections",{})
        self.grid.data_model.stars=set(self.collections.get("★",[]))
        self.switch.setVisible(not self.library and not self.nameless)
        self.no_names.setChecked(self.nameless=="names")
        self.no_faces.setChecked(self.nameless=="noface")
        if self.library:
            previous=self.folder_filter.currentData()
            faces={p.id:p.faces for p in self.all_photos}
            self.library_rows=[Picture(mid,path,w,h,faces.get(mid,[])) for mid,path,w,h in self.conn.execute("SELECT id,path,width,height FROM media_items WHERE media_type='image' ORDER BY path COLLATE NOCASE") if not is_hidden(path,self.skip)]
            self.folder_filter.blockSignals(True)
            self.folder_filter.clear()
            self.folder_filter.addItem(f"All folders   ·   {len(self.library_rows):,} photos","")
            self.folder_filter.addItem("No visible faces","*")
            self.folder_filter.addItem("★ Starred","@★")
            for title in sorted(self.collections,key=str.casefold):
                if title!="★":self.folder_filter.addItem("Album · "+title,"@"+title)
            self.modified=dict(self.conn.execute("SELECT id,mtime FROM media_items"))
            for folder in sorted({os.path.dirname(p.path) for p in self.library_rows},key=str.casefold):
                self.folder_filter.addItem(folder,folder)
            self.folder_filter.setCurrentIndex(max(0,self.folder_filter.findData(previous)))
            self.folder_filter.blockSignals(False)
        self.uncertain.setChecked(self.mode == "uncertain")
        self.rejected.setChecked(self.mode == "rejected")
        self.namebox.setVisible(False)
        label = group.title if group else ("All faces" if self.face_mode else "Photos with faces")
        if self.mode != "faces":
            label = "Uncertain detections" if self.mode == "uncertain" else "Not faces"
        label=("No face detected" if self.nameless=="noface" else "No named faces") if self.nameless else "Library" if self.library else self.queue or label
        self.heading.setText(
            QFontMetrics(self.heading.font()).elidedText(label, Qt.ElideRight, max(200, self.width() - 580))
        )
        self.heading.setToolTip(label)
        self.name.setText(group.name if group and " / " not in group.name else "")
        self.review_set = review_paths(self.conn, self.group_id(),group.members if group else ()) & {
            p.path for p in self.photos if group and any(f[1]==group.id for f in p.faces)}
        if self.review_set:
            confirmed=set(get_setting(self.conn,"review.accepted",[]))
            self.review_set={p.path for p in self.photos if p.path in self.review_set and any(f[1]==group.id and str((f[0],group.id,p.path,f[2])) not in confirmed for f in p.faces)}
        self.review.setVisible(False)
        self.review.setChecked(False)
        self.review.setText(f"Check {len(self.review_set):,} photos")
        self.grid.data_model.active_name=group.name if group else ""
        self.grid.data_model.reasons={}
        if self.review_set:
            for p in self.photos:
                if p.path not in self.review_set: continue
                matches=[f for f in p.faces if f[1]==group.id]
                for fid,_,box,_ in matches:
                    reason="Multiple faces assigned to this person" if len(matches)>1 else "Weak match to the rest of the group"
                    x,y,u,v=json.loads(box)
                    if min(u-x,v-y)<32: reason="Face smaller than 32 pixels"
                    self.grid.data_model.reasons[fid]=reason
        self.toggle_review()

    def zoom_tiles(self, value):
        anchor = self.grid.indexAt(self.grid.viewport().rect().center())
        self.grid.fit_tiles()
        self.suggest.fit_tiles()
        self.suggest.doItemsLayout()
        self.grid.doItemsLayout()
        if anchor.isValid():
            self.grid.scrollTo(anchor, QAbstractItemView.PositionAtCenter)

    def switch_view(self):
        selected = set(self.selection())
        if self.face_mode:
            self.saved_faces={self.grid.data_model.rows[i.row()].face_id for i in self.grid.selectionModel().selectedRows()}
            self.saved_paths=selected
        self.face_mode = not self.face_mode
        self.switch.setText("Show photos" if self.face_mode else "Show faces")
        self.toggle_review()
        if not self.current and self.mode == "faces" and not self.queue:
            self.heading.setText("All faces" if self.face_mode else "Photos with faces")
        if selected:
            from PySide6.QtCore import QItemSelection, QItemSelectionModel
            picks = QItemSelection()
            model = self.grid.data_model
            for i, row in enumerate(model.rows):
                if row.path in selected and (not self.face_mode or selected!=getattr(self,"saved_paths",None) or row.face_id in self.saved_faces):
                    picks.select(model.index(i), model.index(i))
            self.grid.selectionModel().select(picks, QItemSelectionModel.ClearAndSelect)
            if not picks.isEmpty():
                self.grid.scrollTo(picks.first().topLeft())

    def toggle_review(self):
        group = self.current
        rows = (
            self.all_photos
            if not group
            else [photo for photo in self.photos if any(f[1] == group.id for f in photo.faces)]
        )
        if self.shared is not None:
            rows=[p for p in rows if any(f[1]==self.shared for f in p.faces)]
        if self.review.isChecked():
            rows = [p for p in rows if p.path in self.review_set]
        if self.face_mode:
            rows = [Picture(p.id, p.path, p.w, p.h, [face], face[0])
                    for p in rows for face in p.faces if not group or face[1] == group.id]
        kind="face" if self.face_mode else "photo"
        self.grid.data_model.use_cache(kind)
        self.grid.data_model.queue=self.queue
        self.stack_groups.setVisible(bool(self.queue and self.queue!="Ignored" and self.face_mode))
        self.grid.data_model.stack_counts={}
        if self.queue:
            rows=[Picture(p.id,p.path,p.w,p.h,[f],f[0]) for p,f in self.buckets[self.queue]]
            if self.face_mode and not self.stack_groups.isChecked():
                buckets=defaultdict(list)
                for p in rows: buckets[p.faces[0][1]].append(p)
                rows=[]
                for group_rows in sorted(buckets.values(),key=len,reverse=True):
                    p=group_rows[0]
                    rows.append(p)
                    if len(group_rows)>1:
                        self.grid.data_model.stack_counts[p.face_id]=len(group_rows)
            if not self.face_mode:
                merged={}
                for p in rows:
                    merged.setdefault(p.id,Picture(p.id,p.path,p.w,p.h,[])).faces.extend(p.faces)
                rows=list(merged.values())
                self.grid.data_model.queue=""
        if self.nameless:
            rows=self.noface_photos() if self.nameless=="noface" else self.nameless_photos()
        if self.library:
            folder=self.folder_filter.currentData()
            query=self.search_photos.text().strip().casefold()
            album=set(self.collections.get(folder[1:],[])) if folder and folder.startswith("@") else None
            rows=[p for p in self.library_rows if not folder or (folder=="*" and not p.faces) or (album is not None and p.path in album) or os.path.dirname(p.path)==folder]
            if query:
                rows=[p for p in rows if query in p.path.casefold() or any(query in f[3].casefold() for f in p.faces)]
            sort=self.sort_photos.currentIndex()
            if sort==1:rows.sort(key=lambda p:os.path.basename(p.path).casefold())
            elif sort:rows.sort(key=lambda p:self.modified.get(p.id) or 0,reverse=sort==2)
        view=(self.library,self.nameless,self.queue,self.group_id(),self.face_mode,self.shared,self.review.isChecked(),
              self.stack_groups.isChecked(),self.folder_filter.currentData() if self.library else None,
              (self.search_photos.text(),self.sort_photos.currentIndex()) if self.library else None)
        bar=self.grid.verticalScrollBar()
        keep=bar.value() if view==getattr(self,"shown_view",None) else 0
        self.shown_view=view
        self.grid.delegate.gid = self.group_id()
        if self.face_mode and self.current and not self.library and not self.nameless:
            rows = self.by_likeness(rows)   # a person's page: look-alikes side by side
        self.grid.data_model.reset(rows)
        self.reject_face.hide()
        self.confirm_face.hide()
        self.grid.doItemsLayout()
        bar.setValue(keep)
        self.grid.setFocus()
        self.stack.setCurrentIndex(0 if rows else 1)
        self.switch.setVisible(bool(rows) and not self.library and not self.nameless)
        self.empty.setText("No matching photos" if self.library and self.library_rows else "No faces found" if not rows and self.folders else "Drop photos or folders here")
        self.actions.selection_changed()
        if not self.busy():
            self.status("")

    def selection_changed(self, n):
        if hasattr(self, "assign_button"):
            self.show_selection_bar()
        if hasattr(self, "reject_face"):
            checking=bool(self.current and self.review.isChecked())
            self.remove_match.setVisible(bool(self.current) and not self.suggesting)
            self.remove_match.setEnabled(bool(self.current and n and self.face_mode and not self.busy()))
            self.confirm_face.setText("Keep match" if checking else "Confirm face")
            self.reject_face.setVisible(bool(n) and self.face_mode and self.mode != "rejected" and not self.busy())
            self.confirm_face.setVisible(bool(n) and self.face_mode and not self.busy() and
                (checking or self.mode != "faces" or all(self.grid.data_model.rows[i.row()].face_id in self.grid.data_model.doubtful
                    for i in self.grid.selectionModel().selectedRows())))
        if not self.suggesting:
            self.similar.setEnabled(not self.busy() and
                ((bool(self.candidates) or bool(get_setting(self.conn,"face.undo",[]))) if self.current else bool(self.groups and self.face_mode and n==1 and len(self.grid.selectionModel().selectedRows())==1)))
        if self.current:
            paths=self.pending_names(self.name.text())
            c=len(paths)
            self.save.setEnabled(bool(c and self.name.text().strip()))
            self.save.setText(f"Write to {c:,} photo" + ("s" if c!=1 else "") if c else ("Select one face" if self.review.isChecked() and not n else "No pending names"))

    def selection(self):
        rows = self.grid.data_model.rows
        return list(dict.fromkeys(
            rows[i.row()].path
            for i in sorted(self.grid.selectionModel().selectedRows(), key=lambda idx: idx.row())
            if i.row() < len(rows)
        ))

    def visible(self):
        return list(dict.fromkeys(p.path for p in self.grid.data_model.rows))

    def pending_names(self,name):
        selected=self.grid.selectionModel().selectedRows()
        rows=self.grid.data_model.rows
        by_path=defaultdict(list)
        for p in ([rows[i.row()] for i in selected if i.row()<len(rows)] if selected else rows):
            for f in p.faces:
                if f[1]==self.group_id():
                    by_path[p.path].append(f[3])
        return [path for path,names in by_path.items() if len(names)==1 and names[0].strip()!=name.strip() and
                (path not in self.review_set or (len(selected)==1 and self.face_mode))]

    def assign(self):
        if self.name.text().strip():
            self.actions.tag(self.name.text())

    def set_cover(self):
        picks=self.grid.selectionModel().selectedRows()
        if self.busy() or len(picks)!=1 or not self.current: return
        fid=self.grid.data_model.rows[picks[0].row()].face_id
        with writing(self.dbpath) as db,db:
            covers=get_setting(db,"people.covers",{})
            covers[str(self.current.id)]=fid
            put(db,"people.covers",covers)
        self.current.cover=fid
        self.fill_people()

    def open_photo(self,index):
        if index.isValid():
            self.inspect_photo(self.grid.data_model.rows[index.row()].path)

    def inspect_photo(self,path):
        paths=list(self.visible())
        if path not in paths:paths=[path]
        i=paths.index(path)
        while True:
            step=self.photo_dialog(paths[i],len(paths)>1)
            if not step:return
            if step=="deleted":
                paths.pop(i)
                if not paths:return
                i%=len(paths)
                continue
            i=(i+step)%len(paths)

    def photo_dialog(self,path,multiple):
        if self.busy(): return
        try:
            row=self.conn.execute("SELECT * FROM media_items WHERE path=?",(path,)).fetchone()
            p,st=check_source(row)
            image,_=read_rgb(p)
        except Exception as error:
            self.status(str(error))
            return
        from PySide6.QtGui import QPixmap
        from PySide6.QtCore import QPoint
        d=QDialog(self)
        d.setWindowTitle(p.name)
        layout=QHBoxLayout(d)
        names=display_map(self.conn)
        def key_of(box):
            return str((path,json.loads(box) if isinstance(box,str) else box))
        faces=[(i,json.loads(box),names.get(i,"")) for i,box in self.conn.execute("SELECT id,bbox_json FROM media_faces WHERE media_id=? AND model_name=? AND status!='rejected'",(row["id"],MODEL))]
        preview=pix(thumbnail(image.copy(),1440))
        screen=self.screen().availableGeometry()
        preview=preview.scaled(max(280,int(screen.width()*.8)-250),max(220,int(screen.height()*.78)),Qt.KeepAspectRatio,Qt.SmoothTransformation)
        sx,sy=preview.width()/image.width,preview.height()/image.height
        class Canvas(QWidget):
            start=None
            box=None
            def paintEvent(canvas,event):
                painter=QPainter(canvas)
                painter.drawPixmap(0,0,preview)
                for i,(x,y,u,b),name in faces:
                    ignored=str((path,[x,y,u,b])) in self.hidden_keys
                    painter.setPen(QPen(QColor("#8d97a5" if ignored else "#70dbff"),2,Qt.DashLine if ignored else Qt.SolidLine))
                    painter.drawRect(QRectF(x*sx,y*sy,(u-x)*sx,(b-y)*sy))
                    if ignored or name:
                        painter.drawText(int(x*sx),max(16,int(y*sy)-4),"Ignored" if ignored else name)
                if canvas.box:
                    painter.setPen(QPen(QColor("#ffd472"),2))
                    painter.drawRect(canvas.box)
                painter.end()
            def mousePressEvent(canvas,e):
                if e.button()==Qt.LeftButton:
                    canvas.start=e.position().toPoint()
                    canvas.box=None
                    add.hide()
                    canvas.update()
            def mouseMoveEvent(canvas,e):
                if canvas.start is not None:
                    canvas.box=QRect(canvas.start,e.position().toPoint()).normalized().intersected(canvas.rect())
                    canvas.update()
            def mouseReleaseEvent(canvas,e):
                canvas.mouseMoveEvent(e)
                canvas.start=None
                add.setVisible(bool(canvas.box and min(canvas.box.width(),canvas.box.height())>=10))
        canvas=Canvas()
        canvas.setFixedSize(preview.size())
        canvas.setCursor(Qt.CrossCursor)
        layout.addWidget(canvas)
        from PySide6.QtWidgets import QScrollArea
        rail=QScrollArea()
        rail.setFixedWidth(300)
        rail.setWidgetResizable(True)
        content=QWidget()
        rail.setWidget(content)
        side=QVBoxLayout(content)
        layout.addWidget(rail)
        heading=QHBoxLayout()
        heading.addWidget(QLabel("People in photo"),1)
        side.addLayout(heading)
        def picture(found):
            return Picture(row["id"],path,row["width"],row["height"],found,found[0][0] if len(found)==1 else 0)
        def name_face(i,name):
            who=self.ask_person()
            if who:
                box=next(b for b in self.conn.execute("SELECT bbox_json FROM media_faces WHERE id=?",(i,)))[0]
                d.accept()
                self.assign_to(who,[picture([(i,-i,box,name)])])
        toggles={}
        def stored(box):
            return str((path,box))
        def refresh_toggles():
            for i,(toggle,box) in toggles.items():
                hidden=stored(box) in self.hidden_keys
                toggle.setText("Restore" if hidden else "Ignore")
                toggle.setObjectName("ignore")
            canvas.update()
        def set_ignored(boxes,restoring):
            keys={stored(box) for box in boxes}
            if keys:
                self.hide_keys(keys,restoring)
                refresh_toggles()
        def ignore_all():
            set_ignored([box for i,box,name in faces if stored(box) not in self.hidden_keys],False)
        for i,box,name in faces:
            b=button(name or "Add a name",lambda checked=False,i=i,name=name:name_face(i,name),"person")
            b.setIcon(QIcon(pix(face_crop(image,box))))
            b.setIconSize(QSize(44,44))
            row_line=QHBoxLayout()
            row_line.addWidget(b,1)
            if True:
                toggle=button("Ignore",lambda checked=False,box=box:set_ignored([box],stored(box) in self.hidden_keys))
                toggle.setIconSize(QSize(16,16))
                toggle.setToolTip("Ignore or restore this face")
                toggle.setAutoDefault(False)
                toggles[i]=(toggle,box)
                row_line.addWidget(toggle)
            side.addLayout(row_line)
        if len(toggles)>1:
            everyone=button("Ignore all",ignore_all,"ignore")
            everyone.setToolTip("Ignore every face in this photo  (I)")
            everyone.setAutoDefault(False)
            heading.addWidget(everyone)
        if toggles:
            from PySide6.QtGui import QShortcut
            QShortcut("I",d).activated.connect(ignore_all)
            refresh_toggles()
        if not faces:
            def assign_whole():
                who=self.ask_person()
                if who:
                    d.accept()
                    self.assign_to(who,[Picture(row["id"],path,row["width"],row["height"],[])])
            assign=button("Assign",assign_whole)
            heading.addWidget(assign)
        side.addStretch()
        hint=QLabel("Drag a rectangle around a missed face.")
        hint.setWordWrap(True)
        side.addWidget(hint)
        def manual():
            r=canvas.box
            box=[r.x()/sx,r.y()/sy,(r.x()+r.width())/sx,(r.y()+r.height())/sy]
            try:
                ensure_unchanged(p,st)
                with writing(self.dbpath) as db,db:
                    gid=db.execute("SELECT coalesce(max(cluster_id),0)+1 FROM media_faces").fetchone()[0]
                    fid=db.execute("INSERT INTO media_faces(media_id,thumbnail,thumbnail_mime,model_name,bbox_json,det_score,quality_score,cluster_id,status) VALUES(?,?,'image/webp',?,?,1,1,?,'confirmed')",(row["id"],face_crop(image,box),MODEL,json.dumps(box),gid)).lastrowid
                who=self.ask_person()
                d.accept()
                self.reload()
                if who:
                    self.assign_to(who,[picture([(fid,gid,json.dumps(box),"")])])
            except Exception as error:
                self.status(str(error))
        add=button("Add face",manual)
        add.hide()      # shown once a rectangle is drawn
        tools=QHBoxLayout()
        tools.addWidget(button("Open",lambda:open_original(path)))
        tools.addWidget(add)
        tools.addStretch()
        if multiple:
            from PySide6.QtGui import QShortcut
            for title,key,result in (("Previous","Left",11),("Next","Right",12)):
                move=lambda code=result:d.done(code)
                tools.insertWidget(tools.count()-1,button(title,move))
                QShortcut(key,d).activated.connect(move)
        side.addLayout(tools)
        def delete_photo():
            if not ask_action(d,"recycle","Move this photo to the Recycle Bin?",
                              "The whole photo goes, including everyone in it.")[0]:
                return
            report=photos_job(self.dbpath,"recycle",[path])
            if report.errors:
                self.status(str(report.errors[0]))
                return
            d.done(13)
        side.addSpacing(16)
        ending=QHBoxLayout()
        ending.addWidget(button("Done",d.accept))
        ending.addStretch()
        ending.addWidget(button("Delete",delete_photo,"danger"))
        side.addLayout(ending)
        from PySide6.QtGui import QShortcut
        QShortcut("Delete",d).activated.connect(delete_photo)
        changes,rereads=len(self.undo_order),self.reloads
        result=d.exec()
        d.deleteLater()
        if result==13 or (len(self.undo_order)!=changes and self.reloads==rereads):
            self.reload()
            if not self.suggesting:
                self.set_filter()
        if result==13:
            return "deleted"
        return {11:-1,12:1}.get(result,0)

    def status(self, text):
        if not text and len(self.chosen_people()) > 1:
            text = f"{len(self.chosen_people()):,} people selected   ·   Right-click for actions"
        if not text and self.library:
            text=f"{len(self.grid.data_model.rows):,} photos   ·   Double-click to inspect faces"
        if not text and self.nameless:
            text=plural(len(self.grid.data_model.rows), "photo")
        if not text and self.queue:
            text=plural(len(self.buckets[self.queue]), "face")
        if not text and self.review.isChecked() and not self.suggesting:
            text="Check identity before naming. Keep match confirms in the album only."
        if not text:
            if self.current:
                text = f"{plural(self.current.count, 'photo')}    /    {self.current.named:,} with the name in the file"
            else:
                text = f"{len(self.all_photos):,} photos    /    {sum(len(p.faces) for p in self.all_photos):,} faces    /    {len(self.groups):,} groups"
        self.summary.setText(text)
        self.summary.setToolTip(text)

    def folder_manager(self):
        """Picasa-style folder tree: a check mark shows a folder in Face Album, no check mark hides it and skips it in scans."""
        from PySide6.QtWidgets import QTreeWidget, QTreeWidgetItem, QHeaderView
        if self.busy(): return
        roots = [f for f in self.folders if not (Path(f).suffix.lower() in TYPES and not Path(f).is_dir())]
        shown = {}
        for (path,) in self.conn.execute("SELECT path FROM media_items"):
            folder = os.path.dirname(keypath(path))
            while True:
                shown[folder] = shown.get(folder, 0) + 1
                parent = os.path.dirname(folder)
                if parent == folder: break
                folder = parent
        direct = {}   # photos lying directly in a folder, not in a subfolder
        for (path,) in self.conn.execute("SELECT path FROM media_items"):
            folder = os.path.dirname(keypath(path))
            direct[folder] = direct.get(folder, 0) + 1
        watched = set(get_setting(self.conn, "watched", []))
        off = {keypath(p): p for p in get_setting(self.conn, "folders.excluded", [])}
        was_off = set(off)
        d = QDialog(self)
        d.setWindowTitle("Folder manager")
        d.resize(760, 560)
        layout = QVBoxLayout(d)
        about = QLabel("Folders with a check mark are shown in Face Album. Remove the check mark from a folder "
                       "to hide its photos and skip it when scanning. No file on disk is changed.")
        about.setWordWrap(True)
        layout.addWidget(about)
        tree = QTreeWidget()
        tree.setHeaderLabels(["Folder", "Photos", "Watch"])
        tree.setRootIsDecorated(True)
        tree.setUniformRowHeights(True)
        tree.setAccessibleName("Folders")
        tree.setStyleSheet(check_icons())
        head = tree.header()
        head.setStretchLastSection(False)
        head.setSectionResizeMode(0, QHeaderView.Stretch)
        head.setSectionResizeMode(1, QHeaderView.ResizeToContents)
        head.setSectionResizeMode(2, QHeaderView.ResizeToContents)
        layout.addWidget(tree, 1)
        if not roots:
            layout.addWidget(QLabel("Add a folder first. Individual files cannot be listed here."))
        busy = [False]

        def where(item): return item.data(0, Qt.UserRole)
        def state(path):
            k = keypath(path)
            if any(k == o or k.startswith(o + os.sep) for o in off): return Qt.Unchecked
            if any(o.startswith(k + os.sep) for o in off): return Qt.PartiallyChecked
            return Qt.Checked
        def paint(item):
            item.setCheckState(0, state(where(item)))
            for i in range(item.childCount()):
                if item.child(i).data(0, Qt.UserRole): paint(item.child(i))
        def repaint():
            busy[0] = True
            try:
                for i in range(tree.topLevelItemCount()): paint(tree.topLevelItem(i))
            finally:
                busy[0] = False
        def make(path, parent=None):
            item = QTreeWidgetItem(parent if parent is not None else tree)
            item.setText(0, os.path.basename(path.rstrip("\\/")) or path)
            if parent is None: item.setText(0, path)
            item.setToolTip(0, path)
            item.setData(0, Qt.UserRole, path)
            n = shown.get(keypath(path), 0)
            item.setText(1, f"{n:,}" if n else "")
            item.setTextAlignment(1, Qt.AlignRight | Qt.AlignVCenter)
            item.setFlags(item.flags() | Qt.ItemIsUserCheckable)
            if parent is None:
                item.setCheckState(2, Qt.Checked if path in watched else Qt.Unchecked)
            if subfolders(path, True) or direct.get(keypath(path)): QTreeWidgetItem(item).setData(0, Qt.UserRole, None)   # placeholder: shows the arrow
            return item
        def make_loose(parent):
            """The photos lying directly in a folder get their own check mark, like a subfolder."""
            folder = where(parent)
            item = QTreeWidgetItem(parent)
            item.setText(0, "Photos in this folder itself")
            item.setToolTip(0, folder)
            item.setData(0, Qt.UserRole, os.path.join(folder, "*"))
            item.setText(1, f"{direct.get(keypath(folder), 0):,}")
            item.setTextAlignment(1, Qt.AlignRight | Qt.AlignVCenter)
            item.setFlags(item.flags() | Qt.ItemIsUserCheckable)
            return item
        def subfolders(path, first=False):
            try:
                with os.scandir(path) as entries:
                    names = sorted((e.path for e in entries if e.is_dir(follow_symlinks=False)
                                    and e.name.lower() not in {"$recycle.bin", "system volume information", "facealbum backups"}),
                                   key=lambda x: os.path.basename(x).casefold())
            except OSError:
                return []
            return names[:1] if first else names
        def fill(item):
            if item.childCount() == 1 and where(item.child(0)) is None:
                item.takeChild(0)
                busy[0] = True
                try:
                    if direct.get(keypath(where(item))): paint(make_loose(item))
                    for sub in subfolders(where(item)): paint(make(sub, item))
                finally:
                    busy[0] = False
        def include(path):
            k = keypath(path)
            for o in [o for o in off if o == k or o.startswith(k + os.sep)]: off.pop(o)
            above = next((o for o in off if k.startswith(o + os.sep)), None)
            if above is None: return
            top = off.pop(above)
            chain = [top] + [c for c in os.path.relpath(path, top).split(os.sep)]   # folders from the hidden one down to this one
            here = top
            for name in chain[1:]:
                if name != "*":
                    off[keypath(os.path.join(here, "*"))] = os.path.join(here, "*")   # this folder's own photos stay hidden
                for sub in subfolders(here):
                    if keypath(sub) != keypath(os.path.join(here, name)): off[keypath(sub)] = sub
                here = os.path.join(here, name)
        def toggled(item, column):
            if busy[0] or column != 0 or where(item) is None: return
            path = where(item)
            if item.checkState(0) == Qt.Checked:
                include(path)
            else:
                k = keypath(path)
                for o in [o for o in off if o.startswith(k + os.sep)]: off.pop(o)
                off[k] = path
            repaint()
        for folder in roots: paint(make(folder))
        tree.itemExpanded.connect(fill)
        tree.itemChanged.connect(toggled)
        controls = QHBoxLayout()
        layout.addLayout(controls)
        def save():
            folders = []
            for i in range(tree.topLevelItemCount()):
                top = tree.topLevelItem(i)
                if top.checkState(2) == Qt.Checked: folders.append(where(top))
            with writing(self.dbpath) as db, db:
                put(db, "watched", folders)
                put(db, "folders.excluded", sorted(off.values(), key=keypath))
            newly = bool(was_off - set(off))
            d.accept()
            self.reload()
            self.status(f"{len(off):,} folders hidden" if off else "All folders shown")
            if newly: self.scan_dirs(self.folders)
        def remove():
            item = tree.currentItem()
            if item is None or item.parent() is not None: return
            folder = where(item)
            if not ask_action(d, "removefolder", f"Remove this folder from the album?\n{folder}",
                              "Its photos leave the album, with their face tags. No file on disk is deleted or changed.")[0]:
                return
            def apply():
                with writing(self.dbpath) as db, db:
                    count = remove_folder(db, folder, studio=not isinstance(self.dbpath, SessionAlbum))
                self.current = None
                self.undo_order.clear()
                self.reload()
                self.status(f"Removed {count:,} photos from the album")
            tree.takeTopLevelItem(tree.indexOfTopLevelItem(item))
            if self.scanning():
                def after():
                    apply()
                    if get_setting(self.conn, "scan.pending", []): self.resume_scan()
                self.after_scan = after
                self.scanner.requestInterruption()
            else:
                apply()
        removing = button("Remove folder", remove, "danger")
        removing.hide()
        tree.currentItemChanged.connect(lambda item, _: removing.setVisible(item is not None and item.parent() is None))
        controls.addWidget(removing)
        controls.addStretch()
        controls.addWidget(button("Cancel", d.reject))
        controls.addWidget(button("Save", save, "primary"))
        d.exec()
        d.deleteLater()

    def poll_folders(self):
        if self.observer or self.busy() or not self.conn or QApplication.activeModalWidget():return
        roots=get_setting(self.conn,"watched",[])
        if not roots or get_setting(self.conn,"scan.pending",[]):return
        known={keypath(p) for p, in self.conn.execute("SELECT path FROM media_items")}
        skip=skip_roots(self.conn)
        def check(progress,stop):
            new=[]
            report=Report()
            for p in photo_paths(roots,report,stop,skip):
                if keypath(p) in known:continue
                try:
                    st=p.stat()
                    if st.st_size and st.st_mtime<time.time()-5:new.append(str(p))
                except OSError: continue
            return new
        self.observer=Job(check,self)
        self.observer.finished.connect(self.folder_check_done)
        self.observer.start()

    def folder_check_done(self):
        task=self.observer
        self.observer=None
        task.deleteLater()
        if self.quit_when_stopped:
            self.close()
            return
        if self.busy() or not self.conn or not task.result or self.suggesting or self.selection() or QApplication.activeModalWidget() or (isinstance(QApplication.focusWidget(),QLineEdit) and QApplication.focusWidget().isModified()):return
        if get_setting(self.conn,"scan.pending",[]):return
        roots=get_setting(self.conn,"watched",[])
        fresh=[p for p in task.result if any(Path(p).is_relative_to(r) for r in roots)]
        if not fresh:return
        model=self.model_dir
        album=self.dbpath
        mode=get_setting(self.conn,"scan.detector","both")
        self.run("Import new photos",lambda progress,stop:scan(album,fresh,model,progress=progress,stop=stop,mode=mode))

    def manage_people(self):
        from PySide6.QtWidgets import QListWidget,QListWidgetItem
        d=QDialog(self)
        d.setWindowTitle("Manage people")
        d.resize(480,530)
        layout=QVBoxLayout(d)
        search=QLineEdit()
        search.setPlaceholderText("Search people")
        layout.addWidget(search)
        people=QListWidget()
        people.setIconSize(QSize(48,48))
        layout.addWidget(people)
        contacts=get_setting(self.conn,"local.contacts",{})
        groups=[g for g in self.groups if g.name or str(g.id) in contacts]
        for g in groups:
            item=QListWidgetItem(QIcon(self.people.model().icon(g.cover)),f"{g.title}   ·   {g.count} photos",people)
            item.setSizeHint(QSize(280,54))
        def filter_names(text):
            for i,g in enumerate(groups):people.item(i).setHidden(text.casefold() not in g.title.casefold())
        search.textChanged.connect(filter_names)
        controls=QHBoxLayout()
        layout.addLayout(controls)
        def act(what):
            i=people.currentRow()
            if i<0 or people.item(i).isHidden():return
            d.accept()
            if what=="edit":self.edit_person(groups[i])
            elif what=="restore":self.contact_name(groups[i],None)
            elif what=="hide":self.contact_name(groups[i],"")
            else:
                self.library=False
                self.queue=""
                self.current=groups[i]
                self.face_mode=True
                self.switch.setText("Show photos")
                self.fill_people()
                self.set_filter()
        people.itemDoubleClicked.connect(lambda *_:act("open"))
        actions=[]
        for title,action in (("Open","open"),("Rename","edit"),("Hide","hide"),("Use tags","restore")):
            actions.append(button(title,lambda a=action:act(a)))
            actions[-1].setVisible(False)
            actions[-1].setAutoDefault(False)
            controls.addWidget(actions[-1])
        controls.addStretch()
        def show_actions():
            picked=people.currentItem() is not None and not people.currentItem().isHidden()
            for one in actions: one.setVisible(picked)
        people.itemSelectionChanged.connect(show_actions)
        search.textChanged.connect(lambda *_:show_actions())
        d.exec()
        d.deleteLater()

    def more_menu(self):
        menu = QMenu(self)
        if self.current and self.name.text().strip() and self.pending_names(self.name.text()):
            menu.addAction(f"Write name to {len(self.pending_names(self.name.text())):,} photos").triggered.connect(self.assign)
        menu.addAction("Import…\tCtrl+O").triggered.connect(lambda: self.add_folder())
        menu.addAction("Rescan all folders\tF5").triggered.connect(self.refresh)
        detectors = menu.addMenu("Face detector")
        for key, label in DETECTORS.items():
            act = detectors.addAction(label)
            act.setCheckable(True)
            act.setChecked(self.detector_choice.currentData() == key)
            act.triggered.connect(lambda checked=False, k=key: self.detector_choice.setCurrentIndex(self.detector_choice.findData(k)))
        for label, call in [
            ("Folder manager…",self.folder_manager),
            ("Manage people…",self.manage_people),
            ("Slideshow\tF11",self.slideshow),
            ("New scan", self.new_scan),
            ("Erase face data…", self.erase_faces),
            ("Choose antelopev2 folder…", self.choose_model),
        ]:
            menu.addAction(label).triggered.connect(lambda checked=False, cb=call: cb())
        if self.current and not self.suggesting:
            menu.addSeparator()
            menu.addAction("Ignore person").triggered.connect(lambda checked=False: self.ignore_person())
            menu.addSeparator()
        prompts = menu.addMenu("Confirmations")
        for key,title in CONFIRMATIONS.items():
            item = prompts.addAction(title)
            item.setCheckable(True)
            item.setChecked(not skip_confirmation(key))
            item.toggled.connect(lambda show,k=key:set_confirmation(k,show))
        prompts.addSeparator()
        prompts.addAction("Show all again").triggered.connect(lambda: options().remove("skipConfirm"))
        menu.exec(self.more.mapToGlobal(self.more.rect().bottomLeft()))
        menu.deleteLater()

    erasing = None

    def checked_folders(self):
        """The folders that have a check mark in the folder manager, as short as possible."""
        skip = skip_roots(self.conn)
        found = []

        def walk(path):
            k = keypath(path) + os.sep
            if is_hidden(path, skip):
                return
            if not any(o.startswith(k) for o in skip):
                found.append(str(path))
                return
            try:
                with os.scandir(path) as entries:
                    subs = sorted((e.path for e in entries if e.is_dir(follow_symlinks=False)), key=str.casefold)
            except OSError:
                return
            for sub in subs:
                walk(sub)

        for root in self.folders:
            walk(root)
        return found

    def confirm_erase(self):
        """Returns None for Cancel, otherwise whether to rescan afterwards."""
        from PySide6.QtWidgets import QCheckBox
        where = "\n".join(self.checked_folders()) or "the album"
        box = QMessageBox(QMessageBox.Warning, "Erase face data",
                          "Erase all face data from every photo in:\n" + wrap_paths(where), parent=self)
        box.setInformativeText(
            "Face boxes, names and people keywords are removed from the photo files, including ones other "
            "programs wrote. All people, confirmations and ignored faces are forgotten. Pictures, folders, "
            "albums and stars stay.\n\nThe removed values are saved next to the album database.")
        rescan = QCheckBox("Rescan after")
        rescan.setChecked(True)
        box.setCheckBox(rescan)
        yes = box.addButton("Erase", QMessageBox.DestructiveRole)
        colour(yes, "danger")
        box.setDefaultButton(box.addButton("Cancel", QMessageBox.RejectRole))
        box.exec()
        return rescan.isChecked() if box.clickedButton() is yes else None

    def erase_faces(self):
        if self.busy() or not isinstance(self.dbpath, SessionAlbum):
            return
        if self.scanning():
            self.status("Stop the scan first.")
            return
        rescan = self.confirm_erase()
        if rescan is None:
            return
        # Nothing may write names back while they are being removed.
        reader, writer = self.name_reader, self.name_writer
        if reader:
            reader.requestInterruption()
            reader.wait()
            self.name_reader = None
        if writer:
            writer.stop()
            self.name_writer = None
        self.current = None
        self.open_gid = None
        self.erasing = (rescan, writer is not None)
        dbpath = self.dbpath
        self.run("Erase face data", lambda progress, stop: erase_face_data(dbpath, progress, stop))

    def erased(self, task):
        rescan, writing_names = self.erasing
        self.erasing = None
        if writing_names:
            self.start_name_writer()
        report = getattr(task, "result", None)
        if task.error or report is None:
            return
        if report.stopped:
            self.status(f"Stopped. {report.done:,} photos cleaned; run Erase again for the rest.")
        elif rescan and self.folders:
            QTimer.singleShot(0, lambda: self.scan_dirs(self.folders, refresh=True))

    def new_scan(self):
        if self.busy() or not self.folders:
            return
        if not ask_action(self, "clear",
                "Clear the current scan? Your photos and embedded names will stay on disk.")[0]:
            return
        if self.scanning():
            def clear_after():
                with writing(self.dbpath) as db, db:
                    clear_results(db)
                self.current = None
                self.reload()
            self.after_scan = clear_after
            self.scanner.requestInterruption()
            return
        with writing(self.dbpath) as db, db:
            clear_results(db)
        self.actions.cut = []
        self.actions.copy = []
        self.find.clear()
        self.current = None
        self.mode = "faces"
        self.reload()

    def choose_model(self):
        f = QFileDialog.getExistingDirectory(self, "antelopev2 folder", str(self.model_dir.parent))
        if f:
            self.model_dir = Path(f)
            self.cfg.setValue("model", f)

    def add_folder(self):
        if self.busy():
            return
        if sys.platform == "win32":
            try:
                roots = windows_photo_folders(int(self.winId()))
            except OSError as exc:
                QMessageBox.warning(self, "Select photo folders", str(exc))
                return
        else:
            picker = FolderPicker(self, self.browse)
            try:
                roots = picker.roots if picker.exec() == QDialog.Accepted else []
            finally:
                picker.deleteLater()
        if roots:
            self.browse = Path(roots[0]).parent
            self.scan_dirs(roots)

    def update_detector(self, *args):
        mode = self.detector_choice.currentData()
        pending = bool(get_setting(self.conn, "scan.pending", []))
        same = mode == get_setting(self.conn, "scan.detector", "both")
        self.refbtn.setText("Scan with both models" if mode == "both" else "Scan with " + DETECTORS[mode])
        self.refbtn.setEnabled(not self.busy())
        self.resume_btn.setVisible(pending and same and not self.busy() and not self.scanning())
        self.addbtn.setEnabled(not self.busy() and (same or not pending or self.scanning()))
        self.refbtn.setToolTip("Choose folders" if not self.folders else "Rescan all folders from pixels (F5)")

    def refresh(self):
        if self.busy():
            return
        if self.scanning():
            self.queued_refresh = True
            self.status("The rescan starts when this scan finishes.")
            return
        if not self.folders:
            self.add_folder()
            return
        pending = get_setting(self.conn, "scan.pending", [])
        if pending and self.detector_choice.currentData() == get_setting(self.conn, "scan.detector", "both"):
            self.resume_scan()
            return
        if self.conn.execute("SELECT 1 FROM media_items LIMIT 1").fetchone():
            if not ask_action(self, "rescan",
                    "Rebuild groups from the original photos? This replaces current progress, album labels and review decisions. Original files and embedded names stay unchanged.")[0]:
                return
        self.scan_dirs(self.folders, refresh=True)

    def resume_scan(self):
        self.scan_dirs(self.folders, resume=True)

    def scan_dirs(self, roots, refresh=False, resume=False):
        if self.busy():
            return
        if self.scanning():
            self.queued_roots = list(dict.fromkeys(self.queued_roots + list(roots)))
            self.status("Added. These folders are scanned when this scan finishes.")
            return
        self.all_faces()
        self.actions.cut = []
        self.actions.copy = []
        path = self.dbpath
        model = self.model_dir
        mode = self.detector_choice.currentData()
        if resume or (not refresh and get_setting(self.conn, "scan.pending", [])):
            mode = get_setting(self.conn, "scan.detector", "both")
            self.detector_choice.setCurrentIndex(self.detector_choice.findData(mode))
        self.resume_btn.hide()
        self.run(
            "Scan",
            lambda progress, stop: scan(path, roots, model, refresh=refresh, progress=progress, stop=stop, resume=resume, mode=mode),
        )

    @staticmethod
    def drop_ok(url):
        if not url.isLocalFile():
            return False
        p=Path(url.toLocalFile())
        return p.is_dir() or (p.suffix.lower() in TYPES and p.is_file())

    def dragEnterEvent(self, event):
        if event.source() in (self.grid,self.suggest): event.ignore(); return
        if not self.busy() and any(
            self.drop_ok(u) for u in event.mimeData().urls()
        ):
            event.acceptProposedAction()

    def dropEvent(self, event):
        if event.source() in (self.grid,self.suggest): return
        roots = [
            u.toLocalFile()
            for u in event.mimeData().urls()
            if self.drop_ok(u)
        ]
        if roots and not self.busy():
            event.acceptProposedAction()
            self.scan_dirs(roots)

    def busy(self):
        return self.worker is not None

    def locked(self):
        """A file job is running. A scan never locks anything."""
        return self.busy()

    def scanning(self):
        return self.scanner is not None

    def scan_ready(self):
        if not self.scanning():
            return True
        if self.dbpath.writer.acquire(timeout=3):
            self.dbpath.writer.release()
            return True
        self.status("The scan is grouping faces. Try again in a moment.")
        return False

    def assign_while_scanning(self, faces, name):
        """Assign in the album only; the names go into the files after the scan."""
        if not self.scan_ready():
            return
        person = next((g for g in self.groups if g.name.casefold() == name.casefold() and g.id > 0), None)
        if person:
            gid = person.id
        else:
            with writing(self.dbpath) as db, db:
                gid = db.execute("SELECT coalesce(max(cluster_id),0)+1 FROM media_faces").fetchone()[0]
                contacts = get_setting(db, "local.contacts", {})
                contacts[str(gid)] = name
                put(db, "local.contacts", contacts)
        decide_faces(self.dbpath, gid, [p.face_id for p in faces], True)
        self.undo_order.append("face")
        self.reload()
        self.status(f"Added {len(faces):,} to {name}. Names are written into the files after the scan.")

    def run(self, title, work):
        scan_job = title == "Scan"
        if self.scanning() if scan_job else self.busy():
            return
        if self.suggesting:
            self.set_filter()
        self.status(title)
        if self.name_writer:
            # The job is registered below, so no new write starts; let the current one finish first.
            def work(progress, stop, job_work=work, writing_lock=self.name_writer.writing):
                with writing_lock:
                    pass
                return job_work(progress, stop)
        job = Job(work, self)
        if scan_job:
            self.scanner = job
            job.progress.connect(self.advance_scan)
            job.finished.connect(self.finished_scan)
        else:
            self.task = title
            self.worker = job
            job.progress.connect(self.advance)
            job.finished.connect(self.finished_job)
            for w in self.interactive:
                w.setEnabled(False)
        self.progress.setRange(0, 0)
        self.progress.show()
        self.stop.setEnabled(True)
        self.stop.show()
        self.last_preview = time.monotonic()
        job.start()

    def advance(self, n, total, message):
        if not self.worker:
            return
        self.progress.setRange(0, total)
        self.progress.setValue(n)
        self.status("Stopping..." if self.worker.isInterruptionRequested() else message)

    def advance_scan(self, n, total, message):
        if not self.scanner:
            return
        if (
            time.monotonic() - self.last_preview > 45
            and not self.selection()
            and self.current is None
            and self.open_gid is None
            and not self.suggesting
            and not QApplication.activeModalWidget()
            and not QApplication.activePopupWidget()
            and not isinstance(QApplication.focusWidget(), QLineEdit)
        ):
            self.last_preview = time.monotonic()
            self.reload()
        if self.worker:
            return  # the file job owns the progress bar until it ends
        self.progress.setRange(0, total)
        self.progress.setValue(n)
        self.status("Stopping..." if self.scanner.isInterruptionRequested()
                    else self.detector_choice.currentText() + "   /   " + message)

    def cancel(self):
        job = self.worker or self.scanner
        if job:
            job.requestInterruption()
            self.stop.setEnabled(False)
            self.status("Stopping...")

    def finished_scan(self):
        task, self.scanner = self.scanner, None
        task.deleteLater()
        if not self.worker:
            self.progress.hide()
            self.stop.hide()
        self.reload()
        roots, self.queued_roots = self.queued_roots, []
        again, self.queued_refresh = self.queued_refresh, False
        after, self.after_scan = self.after_scan, None
        if self.quit_when_stopped:
            if not self.worker:
                self.close()
            return
        if task.error:
            self.status("Scan failed")
            box = QMessageBox(
                QMessageBox.Warning, "Face Album", task.error.strip().splitlines()[-1], parent=self
            )
            box.setDetailedText(task.error)
            box.exec()
            return
        r = task.result
        label = "Stopped" if r.stopped else "Scan"
        message = f"{label}   /   {r.done:,} scanned    {len(self.photos):,} with faces    {len(self.groups):,} groups"
        if r.provider:
            message += "    " + r.provider + "  •  " + self.detector_choice.currentText()
        if r.errors:
            message += f"    {len(r.errors):,} skipped"
        self.status(message)
        report_errors(self, r)
        if after:
            after()
        elif roots and r.stopped:
            self.remember_folders(roots)
        elif roots:
            self.scan_dirs(roots)
        elif again and not r.stopped:
            self.scan_dirs(self.folders, refresh=True)

    def remember_folders(self, roots):
        """Folders added during a scan that was then stopped: Resume includes them."""
        with writing(self.dbpath) as db, db:
            for name in ("album.directories", "scan.pending"):
                put(db, name, list(dict.fromkeys(get_setting(db, name, []) + [str(Path(x).absolute()) for x in roots])))
        self.reload()

    def finished_job(self):
        task = self.worker
        self.worker = None
        task.deleteLater()
        if not self.scanner:
            self.progress.hide()
            self.stop.hide()
        else:
            self.stop.setEnabled(True)
        for w in self.interactive:
            w.setEnabled(True)
        if self.erasing:
            self.erased(task)
        renamed = task.result.renamed if task.result else {}
        if renamed:
            # Ctrl+Z snapshots and the look-alike cache still hold the old paths.
            self.ignore_undo = [tuple([renamed.get(k, k) for k in keys] for keys in step) for step in self.ignore_undo]
            if self.likeness:
                self.likeness.clear()
        deleted, self.deleting = self.deleting, []
        if deleted and not task.error:
            self.drop_photos({path for path in deleted if not os.path.exists(path)})
        else:
            self.reload()
        if task.error:
            if self.quit_when_stopped:
                self.close()
                return
            self.status(f"{self.task} failed")
            box = QMessageBox(
                QMessageBox.Warning, "Face Album", task.error.strip().splitlines()[-1], parent=self
            )
            box.setDetailedText(task.error)
            box.exec()
            return
        r = task.result
        label = "Stopped" if r.stopped else self.task
        message = f"{label}   /   {r.done:,} completed"
        if r.errors:
            message += f"    {len(r.errors):,} skipped"
        self.status(message)
        if self.quit_when_stopped:
            self.close()
        else:
            self.reopen_suggestions()
            report_errors(self, r)

    def closeEvent(self, event):
        if self.busy() or self.scanning():
            self.quit_when_stopped = True
            for job in (self.worker, self.scanner):
                if job: job.requestInterruption()
            event.ignore()
            return
        if self.name_reader:
            self.name_reader.requestInterruption()
            self.name_reader.wait()
            self.name_reader = None
        if self.name_writer:
            self.name_writer.stop()
            self.name_writer = None
        self.watch_timer.stop()
        if self.observer:
            self.quit_when_stopped=True
            self.observer.requestInterruption()
            event.ignore()
            return
        self.cfg.setValue("tilePixels", self.zoom.value())
        self.grid.data_model.clear_detail()
        self.suggest.data_model.clear_detail()
        self.cfg.setValue("geometry", self.saveGeometry())
        if self.conn:
            self.conn.close()
            self.conn = None
            self.dbpath.close()
        super().closeEvent(event)

# Install an AlbumPage subclass in this Studio process only.












def integrate_studio():
    from insightface.gui import page_registry
    from insightface.gui.pages.album_page import AlbumPage

    class ManagedAlbum(AlbumPage):
        def __init__(self, context, parent=None):
            super().__init__(context, parent)
            self.dbpath = Path(context.storage.database_path)
            self.photo_table.setSelectionMode(QAbstractItemView.ExtendedSelection)
            self.files = Actions(self, self.photo_table)
            self.name_files = button("Write name...", self.files.ask_name)
            self.files.bar.layout().insertWidget(2, self.name_files)
            self.content.addWidget(self.files.bar)

        def _populate_photos(self, cluster_id):
            self.photo_table.clearSelection()
            super()._populate_photos(cluster_id)

        def selection_changed(self, n):
            self.name_files.setVisible(self._current_model_name() == MODEL)

        def selection(self):
            result = []
            for i in sorted(self.photo_table.selectionModel().selectedRows(), key=lambda i: i.row()):
                cell = self.photo_table.item(i.row(), 0)
                if cell and cell.data(Qt.UserRole):
                    result.append(str(cell.data(Qt.UserRole)))
            return result

        def visible(self):
            return [
                str(self.photo_table.item(i, 0).data(Qt.UserRole))
                for i in range(self.photo_table.rowCount())
            ]

        def group_id(self):
            i = self.cluster_table.currentRow()
            if self._current_model_name() == MODEL and 0 <= i < len(self.clusters):
                return self.clusters[i]["id"]
            return None

        def busy(self):
            return bool(getattr(self.window(), "active_workers", ()))

        def status(self, message):
            self.set_status(message)

        def run(self, title, job):
            gid = self.group_id()

            def task(progress=None, is_cancelled=None):
                return job(progress or (lambda *args: None), is_cancelled or (lambda: False))

            def done(report):
                self.refresh()
                for row, g in enumerate(self.clusters):
                    if g["id"] == gid:
                        self.cluster_table.selectRow(row)
                        break
                self.set_status(
                    f"{title}   |   {report.done:,} completed   |   {len(report.errors):,} skipped"
                )
                report_errors(self, report)

            self.run_task(title, task, done)

    page_registry.AlbumPage = ManagedAlbum
    return ManagedAlbum

def save_program(source, directory):
    """Back up only the versioned runnable file, without replacing an existing copy."""
    data = source.read_bytes()
    directory.mkdir(parents=True, exist_ok=True)
    suffix = 1
    while True:
        extra = f" ({suffix})" if suffix > 1 else ""
        target = directory / f"FaceAlbum-{VERSION}{extra}.pyw"
        try:
            stream = target.open("xb")
        except FileExistsError:
            if target.is_file() and target.read_bytes() == data:
                return target, False
            suffix += 1
            continue
        try:
            with stream:
                stream.write(data)
                stream.flush()
                import os

                os.fsync(stream.fileno())
            if target.read_bytes() != data:
                raise OSError("Program backup verification failed")
        except Exception:
            target.unlink(missing_ok=True)
            raise
        return target, True


def backup_on_launch():
    if sys.platform != "win32":
        return ""
    directory = Path(r"C:\Projects\Face Album")
    program = Path(__file__).resolve()
    if program.suffix.lower() != ".pyw":
        program = program.parent.parent / "standalone" / f"FaceAlbum-{VERSION}.pyw"
    try:
        target, created = save_program(program, directory)
    except OSError as exc:
        return f"Program backup failed  /  {directory}  /  {exc}"
    return f"Program backed up to {target}" if created else ""


def main(args=None):
    args = list(sys.argv[1:] if args is None else args)
    if "--studio" in args:
        args.remove("--studio")
        integrate_studio()
        from insightface.gui.__main__ import main as studio_main

        return studio_main(args)
    app = QApplication.instance() or QApplication(sys.argv[:1])
    app.setApplicationName("Face Album")
    app.setStyle("Fusion")
    try:
        folder = ensure_models(options().value("model", ""))
        retina_file()
        from PySide6.QtCore import QLockFile
        location = _setup_dir() / "album.sqlite3"
        location.parent.mkdir(parents=True, exist_ok=True)
        guard = QLockFile(str(location) + ".lock")
        guard.setStaleLockTime(0)
        if not guard.tryLock(0):
            raise OSError("Cannot open the saved album. Check whether Face Album is already running.")
        win = Window(model_dir=folder, location=location)
        win.start_name_writer()
        win.start_name_reader()
    except Exception as exc:
        QMessageBox.warning(None, "Album unavailable", str(exc))
        return 1
    backup_status = backup_on_launch()
    if backup_status:
        win.status(backup_status)
    win.show()
    win.grid.setFocus()
    folders = [p for p in args if Path(p).is_dir() or (Path(p).is_file() and Path(p).suffix.lower() in TYPES)]
    if folders:
        win.scan_dirs(folders)
    elif "--resume" in args and get_setting(win.conn, "scan.pending", []):
        win.resume_scan()
    elif "--person" in args:
        pos = args.index("--person") + 1
        if pos < len(args):
            for i, group in enumerate(win.people.data_model.rows):
                if str(group.id) == args[pos]:
                    win.people.setCurrentIndex(win.people.data_model.index(i))
                    break
    elif not get_setting(win.conn,"album.retina",0):
        if win.conn.execute("SELECT 1 FROM media_faces WHERE status='clustered' LIMIT 1").fetchone():
            win.run("Check detections", lambda progress,stop: verify_saved(win.dbpath,progress,stop))
    if "--suggestions" in args and win.similar.isEnabled():
        win.show_similar()
    return int(app.exec())

if __name__ == "__main__":

    try:


        raise SystemExit(main())
    except Exception:
        startup_error(traceback.format_exc()[-1900:])
        raise SystemExit(1)
