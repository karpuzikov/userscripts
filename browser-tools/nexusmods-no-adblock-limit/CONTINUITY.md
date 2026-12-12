# Nexus Mods - No AdBlock Speed Limit - Continuity

- Version: 1.1.0 - Under construction ⚠️
- Source: `Nexus_Mods_No_AdBlock_Limit.user.js`, branch `main`. Updates via `@updateURL`/`@downloadURL`.
- Purpose: stop nexusmods.com from marking the visitor as blocking ads (free download speed 1.5 MB/s instead of 3 MB/s). The free-user cap is untouched.
- How the site detects it (read 2026-12-12): `/Contents/Scripts/rectangle_ad.js` appends `#eSTdHLCPsMFO`; an inline script checks for it and writes cookie `ab=<0|1|2>|<expiry>` (5 minutes, only with preference cookies consented). That the download server reads this cookie is inferred, not confirmed.
- Behaviour: `document-start`, `@grant none`, no UI; adds that element, writes `ab=0` on load, every 30 s and on click.
- Auto-click (1.1.0): on `nmm=1` pages, clicks the `Slow download` `<button>` inside the `mod-file-download` shadow root once; the logged-out sign-in link is left alone. Nexus terms restrict automated downloading (account risk).
- Tests: `node --check` passed. Click logic checked on the live page logged out with a stand-in button. Logged-in click and real download speed NOT RUN.
- Next: user checks the speed with an ad blocker on; then drop `Under construction ⚠️`. If the site renames the element or cookie, re-read its inline scripts.
