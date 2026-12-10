# Full Size Images - Continuity

## Product
- Version: 1.0.0 - Under construction ⚠️ (needs user testing in Tampermonkey).
- Repository/branch: `karpuzikov/userscripts`, `main`.
- Script: `browser-tools/full-size-images/Full_Size_Images.user.js`. No automated tests. No UI beyond the userscript manager menu.
- Rules: root `SOFTWARE_RULES.md`.
- Purpose (user's contract): show the full-quality image instead of the resized one, on any site the user switches on by hand. Uses qsniyg/maxurl.

## Design
- `@match *://*/*`, off everywhere by default; menu command toggles per hostname (`GM_setValue(hostname)`), then reloads.
- maxurl `userscript.user.js` is a `@resource` pinned to commit bee908f (7 MB), evaluated only on switched-on sites in library mode (`imu_variable` passed, `GM`/`GM_xmlhttpRequest` hidden). Update the SHA to get newer rules.
- Images within 500px of the screen are looked up, preloaded, and swapped only if larger. Layout size is kept.
- OLX: maxurl returns `;s=0x0;f=png`; `;f=png` is stripped to give the user's `;s=0x0`.

## Tests (2026-12-10)
- PASS script run by page eval with stubbed GM functions, Claude built-in browser, local page with real OLX image URLs: both swapped to `;s=0x0`, `<source>` removed, layout width kept.
- NOT RUN: installed in Tampermonkey; menu toggle; olx.ua itself (its CSP blocked the test loader); sites needing maxurl API requests.

## Known gaps
- Only `<img>`: not CSS backgrounds, videos or iframes.
- A site whose CSP forbids eval in the userscript sandbox would not work.
