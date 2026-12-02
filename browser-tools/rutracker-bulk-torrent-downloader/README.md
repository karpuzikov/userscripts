# RuTracker - Bulk Torrent Downloader

Version: 1.0.1 (v1.0.0 confirmed working by user; speed update pending live verification).

[Install userscript](https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rutracker-bulk-torrent-downloader/RuTracker_Bulk_Torrent_Downloader.user.js)

## Usage

1. Install Tampermonkey in Chrome or Edge and install the userscript.
2. Sign in to RuTracker and open your torrent listing (tracker.php?rid=...).
3. Click **Download all torrents** and select a writable destination folder.

The script follows pagination links, deduplicates topic IDs, requests the original torrent metadata using the current browser session, checks bencoding before writing, and saves files as `[rutracker.org].t<ID>.torrent`. Existing valid files are skipped. Stop cancels network requests; rerun with the same folder to resume. Invalid server responses stop the run to avoid saving HTML or repeatedly hitting access errors. Requests remain sequential to avoid shared download-cookie races. The pause between files is 200 ms (previously 1,500 ms), pagination pause is 100 ms, and the successful HTTP method is reused. HTTP 429 stops the run; resume in the same folder later. No credentials are collected and no torrent payloads are downloaded.

Requires Chromium directory picker support. No external dependencies. The user confirmed v1.0.0 works in their browser. Version 1.0.1 requires a live speed test.
