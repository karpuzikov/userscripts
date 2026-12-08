# YouTube - Black Level Control

Version: 1.2.3 - Under construction ⚠️
Branch: main. Canonical source: `YouTube_Black_Level.user.js` in this directory.

## Purpose and behavior
Fixes washed-out (raised) black levels in YouTube videos, aimed at OLED displays. Adds a native `Black level` item (half-filled circle icon, value on the right: `Off` or `N%`) to the bottom of the player's gear Settings menu. Inline − / + buttons around the value: ±1% (disabled at 0 / 20%; replaced the 1.1.0 click-to-cycle by user request). Mouse wheel over the item or Left/Right arrows when focused: ±1%. Range 0–20%. The menu stays open while adjusting.

Effect: maps input level b to black and keeps white at 1, i.e. y = (x − b) / (1 − b), implemented as a GPU CSS filter `brightness(k) contrast(c)` on `video.html5-main-video` with s = 1/(1−b), c = 1 + 2sb, k = s/c (brightness first, so no intermediate clipping at white). Applied through an injected `<style>` (YouTube rewrites the video's inline style).

Persistence (Tampermonkey GM storage, survives clearing browser cache/site data; falls back to localStorage if GM API is absent): `ybl:v:<videoId>` per video and `ybl:c:<channelId>` per channel. On load a video uses its own value, else its channel's last value, else Off. Setting a value writes both.

## Architecture
Standalone Tampermonkey userscript, `@grant GM_getValue/GM_setValue`, `@sandbox JavaScript` (page-world access to `movie_player` methods), no dependencies. Uses `movie_player.getVideoData()` and `getPlayerResponse()` for IDs; reloads on `loadeddata`, `yt-navigate-finish`, `yt-player-updated`. Item is inserted on Settings-button click (capture, before YouTube sizes the menu) and by a MutationObserver scoped to `.ytp-settings-menu`, because YouTube rebuilds the main panel after visiting a submenu. Built with DOM APIs only (YouTube enforces Trusted Types; no innerHTML). Renamed in 1.2.3 from "YouTube - Black Level" (namespace, folder and file path kept so installed copies auto-update instead of duplicating). Preserve namespace `youtube-black-level` and the @updateURL/@downloadURL raw main links (missing before 1.2.1, so Tampermonkey found no updates).

## Validation
2026-12-08, in-app Chromium, logged out, desktop watch page (delhi-modern player): item renders natively; IDs resolve; value persists across reload; survives submenu → back; click/wheel/arrow keys/wrap verified; menu stays open; filter applied. Screenshots inspected. 1.1.0 GM storage and 1.2.0 −/+ buttons: tested in browser pane by page injection (localStorage fallback); Tampermonkey run NOT RUN. NOT RUN: Tampermonkey install, fullscreen, theater, miniplayer, Shorts, embeds, HDR videos, light theme, signed-in account, real OLED visual tuning.

## Known limitations / failed approaches
- Do not set display:flex on `.ytp-menuitem-content`: the settings menu is a CSS table, and flex breaks the cell's vertical centring (controls rendered above the label in 1.2.0/1.2.1). Use an inner inline-flex wrapper.
- Inserting only on Settings-button click is insufficient (item lost after submenu) → observer added.
- Not applied to Shorts player or ambient-mode glow (glow is a canvas copy; unaffected, acceptable).

## Next action
Install in Tampermonkey, verify on real washed-out videos on the OLED, fullscreen and miniplayer; then user acceptance.
