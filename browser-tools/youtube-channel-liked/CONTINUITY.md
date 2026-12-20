# YouTube - Channel Liked Videos

Version: 1.2.0 - Under construction ⚠️
Branch: main. Canonical source: `YouTube_Channel_Liked_Videos.user.js` in this directory.

## Purpose and behavior
Adds a Liked tab to the desktop YouTube channel tab group, before the channel search control. On click, replaces the channel content with matching liked videos from the current account's Liked Videos playlist (LL), following continuation pages. Channel matching prioritizes canonical UC IDs and falls back to canonical channel paths. Results retain playlist order and display thumbnails, titles, durations and available metadata. No separate login, external API key or third-party service. The browser's existing YouTube session is used only for same-origin requests; thumbnails use YouTube's image host. Navigating away cancels the scan and restores the native content. No likes are modified.

Channel search sorting (1.2.0): on `/@channel/search` a "Sort: …" chip after the native search box sorts results by relevance (default, original order), newest/oldest, title A–Z/Z–A, most/fewest views. Date and views come from the visible result text (relative age such as "3y ago" is coarse; ties keep YouTube order). Works with infinite scroll; choice is remembered in localStorage. Non-English UI age text is not parsed (those items keep order).

## Architecture and distribution
Standalone Tampermonkey userscript, `@grant none`, native YouTube DOM and internal browse endpoints, no build or runtime dependencies beyond desktop YouTube and Tampermonkey. Caches the parsed liked list in localStorage per account for 24 hours; the Refresh button rescans. Preserve name and namespace (`youtube-channel-liked`), use native Tampermonkey updates with clean main raw URLs and pin the README manual install link to the verified source commit. Follow root SOFTWARE_RULES.md, UI_UX_RULES.md and DESIGN.md. No GitHub Actions for publication.

## Validation and limitations
1.2.0 sort logic verified in the built-in browser on a real channel search (all modes, Relevance restore, menu look); continuation-page loading while sorted and the real Tampermonkey install NOT RUN. Previous local checkpoint reported syntax, filtering and saved HTML selector checks. Authenticated YouTube playlist requests, account switching, native visual/interaction acceptance, screenshots, geometry and keyboard/resizing checks: NOT RUN. No stable/completed claim. The playlist can expose only a limited history (YouTube's 5,000-item limit); removed/private or unidentifiable entries may not match, and internal endpoint changes can break loading. No passwords, account cookies or supplied personal HTML are published. No failed approaches recorded.

## Next action
Install in Tampermonkey on desktop YouTube, open a channel with known liked videos, click Liked, compare the results against the LL playlist including continuation pages, then test no matches, errors/retry, switching tabs/channels and accounts, dark/light theme, long titles, resize and keyboard. Capture and inspect real screenshots and record evidence in UI_UX_ACCEPTANCE.md. Fix any defects and increment version before publishing an update. Keep Under construction until user acceptance.
