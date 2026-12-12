"""Drive Mover: empty drives/folders by moving WHOLE folders elsewhere.

Run without arguments. Nothing changes until you select "Move the folders now".
"""
import ctypes
import os
import shutil
import stat
import subprocess
import sys
import time
import traceback
from datetime import datetime
from pathlib import Path

GB = 1024 ** 3
LOG = Path(__file__).with_name("moves.log")
SYSTEM_NAMES = {
    "$recycle.bin", "system volume information", "windows", "program files",
    "program files (x86)", "programdata", "users", "recovery", "perflogs",
    "$windows.~bt", "$windows.~ws", "$winreagent", "windowsapps",
    "wpsystem", "wudownloadcache", "config.msi", "msocache",
    "documents and settings", "boot", "efi",
}
SYSTEM_FILES = {"pagefile.sys", "hiberfil.sys", "swapfile.sys", "dumpstack.log.tmp"}


def long_path(path):
    path = os.path.abspath(path)
    if os.name != "nt" or path.startswith("\\\\"):
        return path
    return "\\\\?\\" + path


def is_link(info):
    return stat.S_ISLNK(info.st_mode) or bool(getattr(info, "st_file_attributes", 0) & 0x400)


def snapshot(root):
    """Return ({relative path: (size, mtime) or None for dirs}, [problems])."""
    root = long_path(root)
    entries, problems = {}, []
    stack = [root]
    while stack:
        current = stack.pop()
        try:
            with os.scandir(current) as found:
                for entry in found:
                    rel = os.path.relpath(entry.path, root)
                    info = entry.stat(follow_symlinks=False)
                    if is_link(info):
                        problems.append(f"link/junction/cloud file: {rel}")
                    elif stat.S_ISDIR(info.st_mode):
                        entries[rel] = None
                        stack.append(entry.path)
                    else:
                        entries[rel] = (info.st_size, info.st_mtime)
        except OSError as error:
            problems.append(f"cannot read: {error}")
    return entries, problems


def differences(source, copy):
    bad = []
    for rel in source.keys() | copy.keys():
        if rel not in source or rel not in copy:
            bad.append(rel)
        elif source[rel] is None or copy[rel] is None:
            if source[rel] != copy[rel]:
                bad.append(rel)
        # 2 s tolerance: exFAT/FAT timestamps are coarse
        elif source[rel][0] != copy[rel][0] or abs(source[rel][1] - copy[rel][1]) > 2:
            bad.append(rel)
    return bad


def volume(path):
    return os.stat(path).st_dev


def drives():
    mask = ctypes.windll.kernel32.GetLogicalDrives()
    result = []
    for index in range(26):
        if mask >> index & 1:
            root = f"{chr(65 + index)}:\\"
            try:
                result.append((root, shutil.disk_usage(root)))
            except OSError:
                pass
    return result


def list_units(source):
    """Immediate subfolders (movable units) and loose files of a source."""
    folders, loose = [], []
    with os.scandir(source) as found:
        for entry in found:
            name = entry.name.lower()
            at_root = Path(source).parent == Path(source)
            if at_root and (name in SYSTEM_NAMES or name in SYSTEM_FILES):
                continue
            info = entry.stat(follow_symlinks=False)
            if stat.S_ISDIR(info.st_mode) and not is_link(info):
                folders.append(Path(entry.path))
            else:
                loose.append(Path(entry.path))
    return sorted(folders), loose


def measure(folder):
    entries, problems = snapshot(folder)
    return sum(item[0] for item in entries.values() if item), problems


def make_room(size, targets, budget, movable, moved):
    """Pick folders to move between targets so one of them can hold `size` bytes.

    movable: [(folder, target)] already on the targets that may be relocated.
    Top folders are preferred; subfolders are used only if those do not work.
    Returns (target, [(folder, its target, size, new target)]) or None.
    """
    cache = {}
    candidates = [(f, t) for f, t in movable
                  if not any(f == m or m in f.parents or f in m.parents for m in moved)]
    # moved also holds planned destinations: never shuffle what is being merged into
    for _depth in range(4):
        options = []
        for target in targets:
            here = volume(target)
            need = size - budget[here]
            own = []
            for folder, home in candidates:
                if volume(home) == here:
                    if folder not in cache:
                        cache[folder] = measure(folder)
                    if not cache[folder][1] and cache[folder][0]:
                        own.append((folder, home, cache[folder][0]))
            # one folder that is just big enough, otherwise biggest first
            enough = sorted((u for u in own if u[2] >= need), key=lambda u: u[2])
            rest = sorted((u for u in own if u[2] < need), key=lambda u: u[2], reverse=True)
            for order in (enough + rest, rest):
                room, picked, gained = dict(budget), [], 0
                for folder, home, bytes_ in order:
                    if gained >= need:
                        break
                    new = next((t for t in targets
                                if volume(t) != here and bytes_ <= room[volume(t)]), None)
                    if new:
                        room[volume(new)] -= bytes_
                        picked.append((folder, home, bytes_, new))
                        gained += bytes_
                if gained >= need:
                    options.append((sum(u[2] for u in picked), len(options), target, picked))
        if options:
            _, _, target, picked = min(options)
            return target, picked
        deeper = []
        for folder, home in candidates:
            try:
                children = list_units(folder)[0]
            except OSError:
                children = []
            deeper += [(child, home) for child in children] or [(folder, home)]
        if deeper == candidates:
            break
        candidates = deeper


def make_plan(folders, targets, reserve, known=None, movable=()):
    """Move folders as close to the source root as possible.

    folders: [(folder, source)]. Every folder of one depth is tried whole (biggest
    first). Only those that do not fit, or contain something blocked, are split
    into their subfolders and tried one level deeper. Files are never moved alone.
    Before a folder is split, folders listed in `movable` are shuffled between the
    targets if that frees enough room on one of them.
    Paths below the source are recreated on the target. Moves must run in order.
    Returns (moves, stuck folders, loose files left behind).
    """
    known = known or {}
    budget = {volume(t): shutil.disk_usage(t).free - reserve for t in targets}
    ordered = sorted(targets, key=lambda t: budget[volume(t)], reverse=True)
    tops = {}  # folder name -> targets that get a folder of this name
    moves, stuck, loose = [], [], []
    moved = []

    def place(folder, root, target, size):
        # same name from several sources -> one folder, merged
        destination = Path(target).joinpath(*folder.relative_to(root).parts)
        tops.setdefault(folder.relative_to(root).parts[0].lower(), set()).add(target)
        budget[volume(target)] -= size
        moves.append((folder, destination, size))
        moved.append(destination)

    level = list(folders)
    while level:
        sized = [(f, src, *(known.get(f) or measure(f))) for f, src in level]
        level = []
        for folder, source, size, problems in sorted(sized, key=lambda u: u[2], reverse=True):
            parts = folder.relative_to(source).parts
            fits = [] if problems else [t for t in ordered if size <= budget[volume(t)]]
            if fits:
                # prefer a target that already has (or will get) a folder of this name
                place(folder, source, min(fits, key=lambda t: (
                    t not in tops.get(parts[0].lower(), ()),
                    not (Path(t) / parts[0]).is_dir())), size)
                continue
            if movable and not problems and size <= sum(max(0, b) for b in budget.values()):
                room = make_room(size, ordered, budget, movable, moved)
                if room:
                    target, picked = room
                    for other, home, bytes_, new in picked:
                        place(other, home, new, bytes_)
                        budget[volume(home)] += bytes_
                        moved.append(other)
                    place(folder, source, target, size)
                    continue
            try:
                children, files = list_units(folder)
            except OSError:
                children, files = [], []
            if children:
                level += [(child, source) for child in children]
                loose += files
            else:
                stuck.append((folder, size, problems[0] if problems else "does not fit"))
    return moves, stuck, loose


def space_needed(folders, targets, reserve):
    """folders: sizes to move. Returns (needed, available, missing) in bytes."""
    room = {volume(t): max(0, shutil.disk_usage(t).free - reserve) for t in targets}
    needed, available = sum(folders), sum(room.values())
    return needed, available, max(0, needed - available)


def free_name(path, origin):
    """First unused name next to `path`, marked with where the item came from."""
    candidate, number = path, 1
    while os.path.lexists(long_path(candidate)):
        extra = "" if number == 1 else f" {number}"
        candidate = path.with_name(f"{path.stem} (from {origin}{extra}){path.suffix}")
        number += 1
    return candidate


def merge(staging, destination, origin):
    """Rename staging's content into destination. Nothing is ever overwritten."""
    with os.scandir(long_path(staging)) as found:
        names = [entry.name for entry in found]
    for name in names:
        new, old = staging / name, destination / name
        if os.path.isdir(long_path(new)) and os.path.isdir(long_path(old))                 and not is_link(os.lstat(long_path(old))):
            merge(new, old, origin)
        else:
            os.rename(long_path(new), long_path(free_name(old, origin)))
    os.rmdir(long_path(staging))


def force_remove(path):
    def clear_readonly(function, failed, _error):
        os.chmod(failed, stat.S_IWRITE)
        function(failed)

    shutil.rmtree(long_path(path), onexc=clear_readonly)


def is_ssd(path):
    """True only if Windows reports no seek penalty. Unknown counts as a hard disk."""
    if os.name != "nt":
        return False
    from ctypes import wintypes

    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateFileW.restype = wintypes.HANDLE
    kernel.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
                                   wintypes.LPVOID, wintypes.DWORD, wintypes.DWORD,
                                   wintypes.HANDLE]
    kernel.DeviceIoControl.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.LPVOID,
                                       wintypes.DWORD, wintypes.LPVOID, wintypes.DWORD,
                                       ctypes.POINTER(wintypes.DWORD), wintypes.LPVOID]
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    drive = os.path.splitdrive(os.path.abspath(path))[0]
    handle = kernel.CreateFileW("\\\\.\\" + drive, 0, 3, None, 3, 0, None)
    if handle == wintypes.HANDLE(-1).value:
        return False
    try:
        # IOCTL_STORAGE_QUERY_PROPERTY, StorageDeviceSeekPenaltyProperty
        query = (wintypes.DWORD * 3)(7, 0, 0)
        answer = (ctypes.c_ubyte * 12)()
        size = wintypes.DWORD()
        done = kernel.DeviceIoControl(handle, 0x2D1400, query, ctypes.sizeof(query),
                                      answer, ctypes.sizeof(answer), ctypes.byref(size), None)
        return bool(done) and size.value >= 9 and answer[8] == 0
    finally:
        kernel.CloseHandle(handle)


def speed_flags(both_ssd, average_size):
    """Many threads help SSDs but make hard disks seek; /J helps big files."""
    big = average_size >= 64 * 1024 ** 2
    if not both_ssd:
        threads = 1
    else:
        threads = 8 if big else 32
    return [f"/MT:{threads}"] + (["/J"] if big else [])


def copy_tree(source, destination, average_size=0):
    flags = speed_flags(is_ssd(source) and is_ssd(destination), average_size)
    print(f"robocopy {' '.join(flags)} ... (large folders take a while)")
    code = subprocess.run([
        "robocopy", str(source), str(destination), "/E", "/COPY:DAT", "/DCOPY:DAT",
        "/XJ", "/R:1", "/W:1", "/NP", "/NFL", "/NDL", "/NJH", *flags,
    ]).returncode
    if code >= 8:
        raise OSError(f"robocopy failed with code {code}")


def log(message):
    print(message)
    with open(LOG, "a", encoding="utf-8") as handle:
        handle.write(f"{datetime.now():%Y-%m-%d %H:%M:%S}  {message}\n")


def move_folder(source, destination, reserve):
    """Copy, verify, and only then delete the source. True on success."""
    before, problems = snapshot(source)
    if problems:
        log(f"SKIPPED {source}: {problems[0]}")
        return False
    size = sum(item[0] for item in before.values() if item)
    existing = next(parent for parent in destination.parents if parent.exists())
    if size > shutil.disk_usage(existing).free - reserve:
        log(f"SKIPPED {source}: not enough space on target")
        return False
    if os.path.lexists(destination) and (
            not destination.is_dir() or is_link(os.lstat(destination))):
        log(f"SKIPPED {source}: {destination} exists and is not a normal folder")
        return False
    # copy next to the destination first, so cleanup only ever removes our own copy
    staging = destination.with_name(destination.name + ".moving")
    try:
        staging.parent.mkdir(parents=True, exist_ok=True)
        staging.mkdir()  # fails if it exists
    except OSError as error:
        log(f"SKIPPED {source}: {error}")
        return False
    log(f"COPY {source} -> {destination}")
    try:
        files = sum(1 for item in before.values() if item)
        copy_tree(source, staging, size / max(1, files))
        after, problems = snapshot(source)
        copied, copy_problems = snapshot(staging)
        if problems or copy_problems or after != before:
            raise OSError("source changed or became unreadable during copy")
        bad = differences(after, copied)
        if bad:
            raise OSError(f"verification failed for {len(bad)} items, e.g. {bad[0]}")
    except BaseException as error:
        log(f"FAILED {source}: {error!r}. Source untouched, removing partial copy.")
        force_remove(staging)
        if not isinstance(error, Exception):
            raise
        return False
    try:
        if destination.exists():
            merge(staging, destination, source.drive.rstrip(":") or source.parent.name)
        else:
            os.rename(long_path(staging), long_path(destination))
    except OSError as error:
        log(f"NOT MERGED {source}: {error}. Source untouched, rest of copy is in {staging}")
        return False
    try:
        force_remove(source)
    except OSError as error:
        log(f"COPIED BUT NOT FULLY DELETED {source}: {error}. Full copy: {destination}")
        return False
    log(f"MOVED {source} -> {destination}")
    return True


# ---- arrow-key menus --------------------------------------------------

CYAN, GREEN, DIM, BOLD, RESET = "\x1b[36m", "\x1b[32m", "\x1b[2m", "\x1b[1m", "\x1b[0m"
BACK = None


def read_key():
    import msvcrt

    key = msvcrt.getwch()
    if key in ("\x00", "\xe0"):
        return {"H": "up", "P": "down", "I": "pageup", "Q": "pagedown",
                "G": "home", "O": "end"}.get(msvcrt.getwch(), "")
    if key == "\x03":
        raise KeyboardInterrupt
    return {"\r": "enter", " ": "enter", "\x1b": "back", "a": "all"}.get(key, "")


def key_ready(seconds):
    """Wait up to `seconds` for a key press."""
    import msvcrt

    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if msvcrt.kbhit():
            return True
        time.sleep(0.05)
    return False


def fit(text, width):
    """Shorten in the middle so both the drive and the folder name stay visible."""
    if len(text) <= width:
        return text
    head = (width - 1) // 3
    return text[:head] + "…" + text[-(width - 1 - head):]


def clear():
    os.system("cls")


def _run(title, labels, checked, extra, help_text, live=None):
    """checked=None means single choice. extra: action rows below the items.

    live: called about every 2 s; returns status lines, or None to finish.
    Returns (row index, checked) on confirm of an action row, or BACK.
    A finished live screen returns (-1, checked).
    """
    rows = len(labels) + len(extra)
    cursor, first, drawn = 0, 0, 0
    sys.stdout.write("\x1b[?25l")
    try:
        while True:
            width, height = shutil.get_terminal_size()
            visible = min(rows, max(3, height - 7))
            first = min(max(first, cursor - visible + 1), cursor)
            status = []
            if live:
                status = live()
                if status is None:
                    return -1, checked
                status = [fit(line, width - 1) for line in status] + [""]
                visible = rows
            lines = status + [f"{BOLD}{fit(title, width - 1)}{RESET}", ""]
            for row in range(first, first + visible):
                active = row == cursor
                pointer = f"{CYAN}❯{RESET}" if active else " "
                if row < len(labels):
                    box = ""
                    if checked is not None:
                        box = f"{GREEN}[✔]{RESET} " if row in checked else "[ ] "
                    text = fit(labels[row], width - 8)
                else:
                    box, text = "", fit(extra[row - len(labels)], width - 8)
                    text = f"→ {text}"
                if active:
                    text = f"{CYAN}{text}{RESET}"
                lines.append(f"{pointer} {box}{text}")
            position = f"  ({cursor + 1}/{rows})" if rows > visible else ""
            lines += ["", f"{DIM}{fit(help_text + position, width - 1)}{RESET}"]
            if drawn:
                sys.stdout.write(f"\x1b[{drawn}F")
            sys.stdout.write("\x1b[J" + "\n".join(lines) + "\n")
            sys.stdout.flush()
            drawn = len(lines)

            if live and not key_ready(2):
                continue
            key = read_key()
            if key == "up":
                cursor = (cursor - 1) % rows
            elif key == "down":
                cursor = (cursor + 1) % rows
            elif key == "pageup":
                cursor = max(0, cursor - visible)
            elif key == "pagedown":
                cursor = min(rows - 1, cursor + visible)
            elif key == "home":
                cursor = 0
            elif key == "end":
                cursor = rows - 1
            elif key == "all" and checked is not None:
                checked = set() if len(checked) == len(labels) else set(range(len(labels)))
            elif key == "back":
                return BACK
            elif key == "enter":
                if checked is not None and cursor < len(labels):
                    checked ^= {cursor}
                else:
                    return cursor, checked
    finally:
        sys.stdout.write("\x1b[?25h")
        sys.stdout.flush()


def checklist(title, labels, checked, actions=("Continue",)):
    """Returns (action number, set of checked indexes), or BACK."""
    result = _run(title, labels, set(checked), list(actions),
                  "↑↓ move · Enter check/uncheck · a all/none · Esc back")
    if result is BACK:
        return BACK
    return result[0] - len(labels), result[1]


def wait_screen(status, labels):
    """Menu under live status. Returns an index, -1 when status() finishes, or BACK."""
    result = _run("What next?", [], None, labels,
                  "Rechecking every 2 s · ↑↓ move · Enter select · Esc back", status)
    return BACK if result is BACK else result[0]


def choose(title, labels, back_hint="Esc back"):
    """Returns the chosen index, or BACK."""
    result = _run(title, labels, None, [], f"↑↓ move · Enter select · {back_hint}")
    return BACK if result is BACK else result[0]


# ---- wizard -----------------------------------------------------------

def source_error(path, system, usable, others):
    top = path.parts[1].lower() if len(path.parts) > 1 else ""
    if not path.is_dir():
        return "Not a folder."
    # On the system drive: no root, no OS folders, no whole user profile.
    unsafe = not top or (len(path.parts) < 4 if top == "users" else top in SYSTEM_NAMES)
    if path.anchor.upper() == system and unsafe:
        return "Refusing to empty a system location."
    if path.anchor.upper() not in usable:
        return "That drive is excluded or unknown."
    if any(path == o or path in o.parents or o in path.parents for o in others):
        return "Overlaps another source."


def target_error(path, usable, sources):
    if not path.is_dir() or path.anchor.upper() not in usable:
        return "Missing folder, or its drive is excluded."
    if volume(path) in {volume(s) for s in sources}:
        return "Same drive as a source."


def pick_paths(title, offered, checked, added, error_for):
    """Checklist of drives plus 'add folder'. Returns chosen paths, or BACK.

    offered: [(path, label)]. added: typed folders, kept between visits.
    checked: set of paths, updated in place so choices survive going back.
    """
    message = ""
    while True:
        known_paths = [path for path, _ in offered]
        rows = offered + [(path, str(path)) for path in added if path not in known_paths]
        clear()
        if message:
            print(message + "\n")
        result = checklist(title, [label for _, label in rows],
                              {i for i, (path, _) in enumerate(rows) if path in checked},
                              ("Continue", "Add a folder path..."))
        if result is BACK:
            return BACK
        action, ticked = result
        checked.clear()
        checked.update(rows[i][0] for i in ticked)
        chosen = [path for path, _ in rows if path in checked]
        if action == 1:
            message = ""
            text = input("\nFolder path (Enter = cancel): ").strip().strip('"')
            if text:
                if len(text) <= 2:
                    text = text.rstrip(":") + ":\\"
                path = Path(os.path.abspath(text))
                message = error_for(path, [c for c in chosen if c != path]) or ""
                if not message:
                    if path not in added:
                        added.append(path)
                    checked.add(path)
            continue
        errors = [f"{path}: {error}" for i, path in enumerate(chosen)
                  if (error := error_for(path, chosen[:i]))]
        if chosen and not errors:
            return chosen
        message = "\n".join(errors) or "Check at least one item."


def human(size):
    if not size:
        return "empty"
    for unit in ("B", "KB", "MB"):
        if size < 1024:
            return f"{size:.0f} {unit}"
        size /= 1024
    return f"{size:.2f} GB"


def drive_label(root, usage):
    return f"{root}   {usage.free / GB:8.1f} GB free of {usage.total / GB:8.1f} GB"


def scan(sources):
    folders, loose = [], []
    for source in sources:
        try:
            sub, files = list_units(source)
        except OSError as error:
            print(f"Cannot read {source}: {error}")
            continue
        folders += [(folder, source) for folder in sub]
        loose += files
    known = {}
    for number, (folder, _) in enumerate(folders, 1):
        width = shutil.get_terminal_size().columns - 1
        print("\r\x1b[K" + fit(f"Scanning {number}/{len(folders)}: {folder}", width),
              end="", flush=True)
        known[folder] = measure(folder)
    print()
    return folders, loose, known


def show_plan(moves, stuck, excluded, loose):
    print("=== PLAN (runs top to bottom) ===\n")
    for source, destination, size in moves:
        print(f"{human(size):>11}  {source}\n              -> {destination}")
    print(f"\nTotal: {sum(m[2] for m in moves) / GB:.2f} GB in {len(moves)} folders")
    staying = [f"{path} ({human(size)}): {reason}" for path, size, reason in stuck]
    staying += [f"{path}: unchecked by you" for path in excluded]
    staying += [f"{path}: loose file or link, move by hand" for path in loose]
    if staying:
        print("\nStays where it is:")
        for line in staying[:20]:
            print(f"  {line}")
        if len(staying) > 20:
            print(f"  ... and {len(staying) - 20} more")
    if moves:
        print("\nShortcuts, torrent clients, game launchers and app settings that point to "
              "old paths will need updating.\nClose programs using these folders.")
    print()


def main():
    os.system("")  # enables ANSI colors in the old console
    system = os.environ.get("SystemDrive", "C:").upper() + "\\"
    found = drives()
    use = set(range(len(found)))
    source_checks, target_checks = set(), None
    source_added, target_added = [], []
    reserve = GB  # left free on every target so none is filled to the last byte
    step = 0
    ticked_names = None  # folder choice to restore after changing targets
    while True:
        if step < 0:
            return print("Nothing changed.")
        if step == 0:
            clear()
            result = checklist("1/4  Drives to use (uncheck to exclude)",
                                  [drive_label(*drive) for drive in found], use)
            if result is BACK:
                step -= 1
                continue
            use = result[1]
            usable = [root.upper() for i, (root, _) in enumerate(found) if i in use]
            offered = [(Path(r), drive_label(r, u)) for r, u in found if r.upper() in usable]
            step += bool(usable)
        elif step == 1:
            sources = pick_paths(
                "2/4  What to empty",
                [o for o in offered if o[0].anchor.upper() != system],
                source_checks, source_added,
                lambda path, others: source_error(path, system, usable, others))
            step += -1 if sources is BACK else 1
        elif step == 2:
            free = [o for o in offered if not target_error(o[0], usable, sources)]
            if target_checks is None:
                target_checks = {path for path, _ in free if path.anchor.upper() != system}
            targets = pick_paths(
                "3/4  Where to move to", free, target_checks, target_added,
                lambda path, others: target_error(path, usable, sources))
            step += -1 if targets is BACK else 1
        elif step == 3:
            clear()
            folders, loose, known = scan(sources)
            if not folders:
                return print("\nNo movable folders found.")
            ticked = {i for i, (f, _) in enumerate(folders)
                      if ticked_names is None or f in ticked_names}
            ticked_names = None
            step += 1
        else:
            clear()
            labels = [f"{human(known[f][0]):>11}  {f}"
                      + ("  (has blocked items)" if known[f][1] else "") for f, _ in folders]
            result = checklist("4/4  Folders to move (uncheck to keep in place)",
                                  labels, ticked)
            if result is BACK:
                step -= 1
                continue
            ticked = result[1]
            wanted = [unit for i, unit in enumerate(folders) if i in ticked]
            wanted_sizes = [known[f][0] for f, _ in wanted]

            def shortage():
                needed, available, missing = space_needed(wanted_sizes, targets, reserve)
                if missing:
                    return ["NOT ENOUGH SPACE", "",
                            f"  To move:               {human(needed):>12}",
                            f"  Room on targets:       {human(available):>12}",
                            f"  Still to free up:      {human(missing):>12}", "",
                            "Free up space on the target drives. This continues by itself",
                            "once there is enough. Or change targets / uncheck folders."]

            if shortage():
                clear()
                choice = wait_screen(shortage, ["Change targets", "Change folders",
                                                "Quit without changes"])
                if choice == 2:
                    return print("Nothing changed.")
                if choice != -1:
                    ticked_names = {f for f, _ in wanted}
                    step = 3 if choice == 1 else 2
                    continue
                print("\a")  # beep: enough space now
            moves, stuck, deeper = make_plan(wanted, targets, reserve, known)
            planned = {move[0] for move in moves}
            if any(f not in planned and not known[f][1] for f, _ in wanted):
                # never shuffle things off the root of the system drive
                roots = [t for t in targets
                         if not (t.anchor.upper() == system and t.parent == t)]
                clear()
                print("Some folders do not fit whole on any single target.\n")
                there, _, sizes = scan(roots)
                if there:
                    clear()
                    result = checklist(
                        "Folders ON THE TARGETS that may be moved between targets to make room",
                        [f"{human(sizes[f][0]):>11}  {f}" for f, _ in there],
                        set(range(len(there))))
                    if result is BACK:
                        continue
                    allowed = [unit for i, unit in enumerate(there) if i in result[1]]
                    print("\nPlanning...")
                    moves, stuck, deeper = make_plan(wanted, targets, reserve, known, allowed)
            clear()
            show_plan(moves, stuck,
                      [f for i, (f, _) in enumerate(folders) if i not in ticked], loose + deeper)
            options = ["Back", "Quit without changes"] + (["Move the folders now"] if moves else [])
            choice = choose("What next?", options)
            if choice == 1:
                return print("Nothing changed.")
            if choice == 2:
                break
    done = 0
    for source, destination, _ in moves:
        if not move_folder(source, destination, reserve):
            print("Stopping here, because later moves may depend on this one.")
            break
        done += 1
    print(f"\nMoved {done}/{len(moves)} folders. Log: {LOG}")


def run():
    # Double-clicked .pyw files start without a console; reopen in one.
    program = Path(sys.executable)
    if program.stem.lower().startswith("pythonw"):
        subprocess.Popen([str(program.with_name("python.exe")), os.path.abspath(__file__)],
                         creationflags=subprocess.CREATE_NEW_CONSOLE)
        return
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        print("\nStopped.")
    except Exception:
        traceback.print_exc()
    try:
        input("\nPress Enter to close.")
    except (KeyboardInterrupt, EOFError):
        pass


if __name__ == "__main__":
    run()
