# Decline All Cookies - Continuity

## Product
- Version: 1.2.5 - Under construction ⚠️ (needs user testing in Tampermonkey).
- Repository/branch: `karpuzikov/userscripts`, `main`.
- Script: `browser-tools/decline-cookies/Decline_All_Cookies.user.js`. No automated tests.
- Rules: root `SOFTWARE_RULES.md`. No project-specific rules file. No UI.
- Purpose (user's contract): reject EVERY optional choice a cookie banner offers (consent, legitimate interest, vendors), not just close the banner. Only strictly necessary items may stay on.

## Design
- Single userscript, `@match *://*/*`, `@run-at document-idle`, `@grant none` (needs the page's CMP globals), no dependencies, no persistent data of its own.
- Order: consentmanager, then Didomi/Cookiebot/Usercentrics APIs, OneTrust, Google Funding Choices, known reject-button selectors, multilingual button-text match inside banner-like containers.
- Triggers: throttled MutationObserver (300 ms) plus a 1 s poll for the first 30 s (the observer cannot see shadow roots).

## Contracts (do not regress)
- Never patch page prototypes or run at document-start: 1.2.4 hooked `attachShadow` and Cloudflare checks looped (user report). Gamurs banners are refused through their localStorage instead.
- Throttle, never debounce: constantly mutating pages postponed the run forever.
- The text regex is built from a string: the trailing dot needs `\\.?`.
- Google Funding Choices: use Manage options first; "Do not consent" can leave legitimate interest on.

## Tests (2026-12-10)
Claude built-in browser; the matching code was run by page eval, not the installed script.
- PASS consentmanager (universal-music.de): only the locked necessary purpose stays.
- PASS Didomi (didomi.io): no consent or legitimate interest left on beyond essentials.
- PASS Cookiebot (cookiebot.com): preferences, statistics, marketing off.
- PASS Usercentrics (usercentrics.com): only 3 of 26 services on (essential).
- PASS OneTrust (onetrust.com): only the necessary group on.
- PASS whole script file in headless Edge on a saved consentmanager page: clicks only the save-selection button (no CMP API there).
- NOT RUN: Google Funding Choices, OneTrust legitimate interest (test site had none), full script in Tampermonkey.

- PASS (2026-12-12) mod.io "Essential Only": banner has only utility classes, matched by its text mentioning cookies; matching logic run by page eval.

- PASS (2026-12-14) electrodomesticosjata.com (PrestaShop cookiesplus): icon-font text broke the text match; button selector and icon stripping, checked by page eval.

- PASS (2026-12-21) space4games.com (Sourcepoint, Agree/Settings only): whole script in headless Edge, all frames: Settings, then Reject All; banner closed.

- PASS (2026-12-23) Gamurs privacy.js (gta6bible.com, closed shadow root): whole script in headless Edge with the real privacy.js and a mocked Centre answer; Reject All pressed, analytics and ads denied. The live page shows no banner to the test browser. space4games, jata, mod.io re-passed.

## Known gaps / next steps
- Quantcast, Sourcepoint, TrustArc and other banners only get a button press; legitimate-interest options there may stay on. Quantcast's "secondary" selector may open options instead of rejecting.
- Usercentrics TCF legitimate interest not verified.
