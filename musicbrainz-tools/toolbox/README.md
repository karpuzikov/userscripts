# MusicBrainz ToolBox

A Tampermonkey userscript that bundles editing tools for MusicBrainz. Under construction.

[![Install](https://img.shields.io/badge/Install-.user.js-2ea44f?style=for-the-badge)](https://raw.githubusercontent.com/karpuzikov/userscripts/main/musicbrainz-tools/toolbox/MusicBrainz_ToolBox.user.js)

Needs [Tampermonkey](https://www.tampermonkey.net/). Updates install through it.

## Features

**Release editor**
- Remembers release language and script per artist
- Fills release event dates, or switches events to Worldwide
- Propagates individual artist matches across tracks
- Recording matcher, tracklist vs recording checks, recording data to tracks
- Remixer artist-credit checker
- Auto-selects a single Disc ID artist; Disc ID automation

**Credits and relationships**
- Apple Music album and song credit import, with barcode and Work verification
- Multi-provider credit review (Credit Hoarder)
- Relationship shortcuts

**Search, links and checks**
- Barcode, catalog number and label code search
- Barcode vs linked releases checker
- Duplicate edit checker
- MusicBrainz links on Spotify and Apple Music pages
- Bulk removal of external links and cover art

**Repeat edit**
- Reapplies a failed or cancelled "Edit recording" or "Edit medium" edit
- Keeps recordings linked and follows merged artists
- Nothing is submitted until you review and submit it

## Feedback

[Open an issue](https://github.com/karpuzikov/userscripts/issues).
