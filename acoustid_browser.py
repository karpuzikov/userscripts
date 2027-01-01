# SPDX-License-Identifier: MIT
"""AcoustIDs through MusicBrainz ToolBox: fingerprints an album's matched files and hands
them to the userscript on the release page, which does the AcoustID work.

Only track IDs, durations and fingerprints are handed over, never file names, and
only to a page that has the one-time address this plugin opens.
"""

import json
import secrets
import subprocess
import threading
import webbrowser
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from picard.acoustid import get_fpcalc
from picard.album import Album
from picard.plugin3.api import BaseAction
from picard.util import thread

_albums = {}  # one-time token -> what the page fetches
_server = None


class _Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = _albums.get(self.path[1:])
        self.send_response(200 if body else 404)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(body or b'')

    def log_message(self, *args):
        pass


def _address(data):
    global _server
    if _server is None:
        _server = ThreadingHTTPServer(('127.0.0.1', 0), _Handler)
        threading.Thread(target=_server.serve_forever, daemon=True).start()
    token = secrets.token_urlsafe(24)
    _albums[token] = json.dumps(data).encode()
    return f'{_server.server_address[1]}-{token}'


def _fingerprint(fpcalc, path):
    # The same first 120 seconds AcoustID compares.
    done = subprocess.run([fpcalc, '-json', '-raw', '-length', '120', path], capture_output=True,
                          creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    try:
        result = json.loads(done.stdout)
        if result['fingerprint']:
            return {'duration': result['duration'], 'prints': result['fingerprint']}
    except (ValueError, KeyError):
        pass
    raise ValueError(f'unreadable file: {path}')


class CheckAcoustIDs(BaseAction):
    TITLE = 'Check AcoustIDs in browser'

    def callback(self, objs):
        albums = [obj for obj in objs if isinstance(obj, Album)]
        for album in albums:
            files = {}
            for track in album.tracks:
                mbid = track.orig_metadata.get('musicbrainz_trackid') or track.metadata.get('musicbrainz_trackid')
                if mbid and track.files:
                    files[mbid] = track.files[0].filename
            if not files:
                self._say('AcoustID: no files are matched to this release’s tracks.')
                continue
            thread.run_task(partial(self._read, files), partial(self._open, album.id))

    def _say(self, text):
        self.api.tagger.window.set_statusbar_message('%(text)s', {'text': text}, timeout=0)

    def _read(self, files):
        fpcalc = get_fpcalc()
        tracks = {}
        with ThreadPoolExecutor(max_workers=4) as pool:
            prints = pool.map(partial(_fingerprint, fpcalc), files.values())
            for number, (mbid, result) in enumerate(zip(files, prints), 1):
                tracks[mbid] = result
                thread.to_main(self._say, f'AcoustID: fingerprinting {number}/{len(files)}')
        return tracks

    def _open(self, release, result=None, error=None):
        if error:
            self.api.logger.error('Fingerprinting failed: %s', error)
            self._say(f'AcoustID: {error}')
            return
        host = 'https://musicbrainz.org'
        webbrowser.open(f'{host}/release/{release}#mbtb-picard={_address({"tracks": result})}')
        self._say(f'AcoustID: {len(result)} files handed to the browser.')


def stop():
    global _server
    if _server:
        _server.shutdown()
        _server.server_close()
        _server = None
    _albums.clear()
