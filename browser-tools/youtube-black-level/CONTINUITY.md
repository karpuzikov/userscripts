# YouTube - Black Level Control

Version: 1.4.1 - Under construction ⚠️
Branch: main. Canonical source: `YouTube_Black_Level.user.js` in this directory.

## Purpose and behavior
Fixes washed-out (raised) black levels in YouTube videos, aimed at OLED displays. Adds a native `Black level` item (half-filled circle icon, value on the right: `Off` or `N%`) to the bottom of the player's gear Settings menu. Inline − / + buttons around the value: ±1% (disabled at 0 / 20%; replaced the 1.1.0 click-to-cycle by user request). Left/Right arrows when focused: ±1%. No mouse wheel control (removed in 1.4.1 by user request). Range 0–20%. The menu stays open while adjusting.

Effect: maps input level b to black and keeps white at 1, i.e. y = (x − b) / (1 − b), implemented as a GPU CSS filter `brightness(k) contrast(c)` on `video.html5-main-video` with s = 1/(1−b), c = 1 + 2sb, k = s/c (brightness first, so no intermediate clipping at white). Applied through an injected `<style>` (YouTube rewrites the video's inline style).

Persistence (Tampermonkey GM storage, survives clearing browser cache/site data; falls back to localStorage if GM API is absent): `ybl:v:<videoId>` per video and `ybl:c:<channelId>` per channel. On load a video uses its own value, else its channel's last value, else Off. Setting a value writes both.

Deband (1.3.0): native YouTube toggle item `Deband` (role=menuitemcheckbox, `.ytp-menuitem-toggle-checkbox`) below Black level; on/off remembered per video (`ybl:dv:<videoId>`, 1/0) with the channel's last choice as default (`ybl:dc:<channelId>`), loaded together with the black level on every video change (1.4.0; the old global `ybl:deband` is ignored). When on, a WebGL canvas `#ybl-deband` is inserted right after `video.html5-main-video` and kept at the video's offset box each animation frame; frames are uploaded with texImage2D on `requestVideoFrameCallback` and rendered at the video's intrinsic resolution through an mpv-style deband shader: 3 iterations × 4 random samples within 16 px, a sample average replaces the pixel per channel only where |pixel − average| < 0.0045/i (≈1 code value, so detail is kept), then ±0.75 code value of per-frame random dither. The black-level CSS filter applies to the canvas too, so order is deband → black level. Context loss restarts after 1 s; an upload error (e.g. tainted video) stops deband and sets the item tooltip.

## Architecture
Standalone Tampermonkey userscript, `@grant GM_getValue/GM_setValue`, `@sandbox JavaScript` (page-world access to `movie_player` methods), no dependencies. Uses `movie_player.getVideoData()` and `getPlayerResponse()` for IDs; reloads on `loadeddata`, `yt-navigate-finish`, `yt-player-updated`. Item is inserted on Settings-button click (capture, before YouTube sizes the menu) and by a MutationObserver scoped to `.ytp-settings-menu`, because YouTube rebuilds the main panel after visiting a submenu. Built with DOM APIs only (YouTube enforces Trusted Types; no innerHTML). Renamed in 1.2.3 from "YouTube - Black Level" (namespace, folder and file path kept so installed copies auto-update instead of duplicating). Preserve namespace `youtube-black-level` and the @updateURL/@downloadURL raw main links (missing before 1.2.1, so Tampermonkey found no updates).

## Validation
1.4.0 per-video deband, 2026-12-09: `node --check` passes. NOT RUN: browser/Tampermonkey run of per-video switching.

1.3.0 deband, 2026-12-08, in-app Chromium: toggle renders natively; canvas aligned to the video box (0,60,830,467 = video), intrinsic 854×480, gl.getError 0, no dropped frames at 480p; synthetic test (1-code-value bands + a 43-code edge) shows band edges become smooth ramps while the real edge stays sharp. NOT RUN: 4K/60 GPU load, fullscreen, miniplayer, theater, ads, video change while on, Tampermonkey run.
2026-12-08, in-app Chromium, logged out, desktop watch page (delhi-modern player): item renders natively; IDs resolve; value persists across reload; survives submenu → back; click/wheel/arrow keys/wrap verified; menu stays open; filter applied. Screenshots inspected. 1.1.0 GM storage and 1.2.0 −/+ buttons: tested in browser pane by page injection (localStorage fallback); Tampermonkey run NOT RUN. NOT RUN: Tampermonkey install, fullscreen, theater, miniplayer, Shorts, embeds, HDR videos, light theme, signed-in account, real OLED visual tuning.

## Known limitations / failed approaches
- Do not set display:flex on `.ytp-menuitem-content`: the settings menu is a CSS table, and flex breaks the cell's vertical centring (controls rendered above the label in 1.2.0/1.2.1). Use an inner inline-flex wrapper.
- Inserting only on Settings-button click is insufficient (item lost after submenu) → observer added.
- Not applied to Shorts player or ambient-mode glow (glow is a canvas copy; unaffected, acceptable).

## Next action
Check Deband on real banded videos at 1080p–4K in fullscreen on the OLED (GPU load, dropped frames in Stats for nerds); tune threshold/grain if too soft or too grainy. Install in Tampermonkey, verify on real washed-out videos on the OLED, fullscreen and miniplayer; then user acceptance.
