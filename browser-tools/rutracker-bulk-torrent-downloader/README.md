# RuTracker - Bulk Torrent Downloader

Version: 1.0.0 (initial release; live authenticated download not yet verified).

[Install userscript](https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rutracker-bulk-torrent-downloader/RuTracker_Bulk_Torrent_Downloader.user.js)

## Usage

1. Install Tampermonkey in Chrome or Edge and install the userscript.
2. Sign in to RuTracker and open your torrent listing (tracker.php?rid=...).
3. Click **Download all torrents** and select a writable destination folder.

The script follows pagination links, deduplicates topic IDs, requests the original torrent metadata using the current browser session, checks bencoding before writing, and saves files as `[rutracker.org].t<ID>.torrent`. Existing valid files are skipped. Stop cancels network requests; rerun with the same folder to resume. Invalid server responses stop the run to avoid saving HTML or repeatedly hitting access errors. Requests are sequential and paced. No credentials are collected and no torrent payloads are downloaded.

Requires Chromium directory picker support. No external dependencies. Tested against the supplied saved page structure (50 links on page one, nine pages, 411 reported results); authenticated network and browser filesystem behavior require a live test.
