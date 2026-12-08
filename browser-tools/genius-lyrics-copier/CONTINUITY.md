# Genius Lyrics Copier

Version: 1.9.1
Branch: main. Canonical source: `Genius_Lyrics_Copier.user.js` in this directory.

## Purpose and behavior
Adds a "Copy Lyrics" button on genius.com song pages (3 s after load) that copies the cleaned text of all `div[data-lyrics-container="true"]` blocks to the clipboard via `GM_setClipboard`, then briefly shows "Copied!".

## Architecture
Standalone Tampermonkey userscript, `@grant GM_setClipboard`, no dependencies. No `@namespace` (adding one now would change the script's identity for existing installs). No `@updateURL`; README install link is pinned to a commit.

## Validation
1.9.1 only added `@description` (required by Greasy Fork import). Functional and visual checks NOT RUN.

## Known issues
- Button is a fixed-position yellow box, not native Genius styling (violates the global UI rule: native look, inline placement). Not fixed yet.
- Button is added once on load + 3 s; Genius client-side navigation to another song is not handled.

## Next action
Restyle the button inline next to Genius's native lyrics controls and handle SPA navigation; then real visual test.
