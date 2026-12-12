# Genius Lyrics Copier

Version: 1.10.0
Branch: main. Canonical source: `Genius_Lyrics_Copier.user.js` in this directory.

## Purpose and behavior
Adds an inline "Copy lyrics" link with a copy icon to the lyrics header, next to Genius's own "Translations" control and styled with its classes (copied at runtime because Genius class hashes change; plain underlined fallback if Translations is absent). Click copies the cleaned text of all `div[data-lyrics-container="true"]` blocks to the clipboard via `GM_setClipboard`, then shows "✓ Copied" for 2 s. A debounced document MutationObserver re-inserts it after client-side navigation.

## Architecture
Standalone Tampermonkey userscript, `@grant GM_setClipboard`, no dependencies. No `@namespace` (adding one now would change the script's identity for existing installs). No `@updateURL`; README install link is pinned to a commit.

## Validation
2026-12-08 (1.10.0), in-app Chromium on a Genius song page: link renders inline on the Translations row with matching 12px font/underline; click shows Copied and does not open the Translations dropdown (screenshots inspected). Copied-text cleanup logic unchanged and NOT re-tested; Tampermonkey install, songs without Translations, SPA navigation NOT RUN.

## Known issues
- Text cleanup relies on old hashed class names (`ReferentFragmentdesktop__ClickTarget-sc-110r0d9-0`, etc.) and a hard-coded filter list; may leave artefacts.
- 1.9.x used a fixed yellow floating button (rejected: not native, violated UI rule).

## Next action
Install 1.10.0, copy lyrics from several songs (with/without Translations, annotations) and check text; test navigation between songs.
