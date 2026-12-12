# Beatport - MusicBrainz Importer - Continuity

## Product / version / status
- Product: `Beatport - MusicBrainz Importer` Tampermonkey userscript.
- Repository: `karpuzikov/userscripts`, default branch `main`.
- Current development target: `1.4.1 - Under construction ⚠️` (requires live Beatport UI verification).
- Canonical source and Tampermonkey update endpoint: `musicbrainz-tools/beatport-musicbrainz-importer/Beatport_MusicBrainz_Importer.user.js`.
- Global rules: repository-root `SOFTWARE_RULES.md`. No separate project `RULES.md` exists.

## Purpose / behavior contracts
- Import release/track/label/artist data from Beatport and BPTopTracker to the MusicBrainz Add Release editor.
- Keep all existing release-source enrichment, ISRC recording matching, precise track ordering/verification, source URLs, barcode handling, shared ISRC-choice cache, related-entity links, and HTTP 503 unlimited retry behavior.
- On Beatport, offer three actions: Import to MusicBrainz, Search MusicBrainz, Submit ISRCs. Manual import alone may trigger costly lookups; do not autostart on page load.
- Preserve MusicBrainz release link/broken-chain indicators, exact-barcode matching, and Harmony missing-link destination. Preserve BPTopTracker 500 redirect, link indicators, and independent import controls.
- Do not change Beatport cover images, alter/remove artwork, or change art download/selection.
- Preserve `@name`, `@namespace`, grants and other Tampermonkey identity/permissions; rely on native @updateURL/@downloadURL, not a custom updater.
- All browser controls must remain keyboard-accessible and responsive and use Beatport-compatible dark styling.

## UI regression / repair - 2026-10-09
- User screenshot on Beatport's Kaskade/Skrillex `Lick It` release showed Import/Search buttons in the far-left gutter and Submit ISRCs isolated at the bottom of the page, with missing supplemental barcode/artist information.
- Cause in v1.2.16: UI anchor relied on obsoleted `ReleaseDetailCard-style__Controls/Info/Meta` class names, then fell back to `main.prepend(box)`, placing it in Beatport's outer page layout. Action buttons also copied CSS-module class hashes which may change.
- Repair target v1.2.17: position the compact self-styled action group relative to the release heading/details; no `main.prepend` fallback, no borrowed Beatport CSS-module button classes. Display barcode, release artists and status in the same anchored group; repair unmounted UI after Beatport SPA rerenders without duplicate controls.
- Keep the three actions together, visible without substantial empty space, at narrow viewports and zoom levels. Status must identify current work, and errors must be recoverable.
- No verified browser DOM access for the user's exact Beatport session; validate on the live release page after Tampermonkey native update.

## Data regression / repair - 2026-11-18
- Beatport stopped embedding the `tracks` query in release `__NEXT_DATA__`; `release.tracks` is now a list of API URLs. Importer failed with "Could not find the Beatport track query".
- v1.2.18: when no `tracks` query exists, load each track's `_next/data/<build>/<locale>/track/track/<id>.json` (`track-details-<id>` query), map to the old shape (id, name, mix_name, artists, isrc, length_ms) and add a synthetic `tracks` query. Track order still comes from the rendered DOM.
- Known limit: `available_worldwide` is no longer exposed, so the XW release country is not set.

## Architecture / dependencies / data
- Single userscript, no build step. The `www.beatport.com`, `musicbrainz.org/release/add`, and `bptoptracker.com` branches use location checks.
- Native browser JS and Tampermonkey `GM_getValue`, `GM_setValue`, `GM_xmlhttpRequest`; uses MusicBrainz, Beatport, Apple Music, Harmony, GitHub shared cache endpoints and MagicISRC.
- Durable choices and pending import state are in Tampermonkey storage, e.g. `mb-recording-matcher:isrc-choice:v1` and `beatport-mb-importer:pending:v1`. Never reset these on UI repair.
- Use global `SOFTWARE_RULES.md` as product rules, including UXDT, version/status, 503 retries, README pinned-install-link publishing workflow.

## Tests / release verification
- Validate JavaScript syntax and unchanged non-UI import functionality via diff/static checks.
- Manual browser tests required: Beatport release hero position, status and metadata, all three actions, CSS scoping, release navigation and SPA rerender, narrow viewport/zoom/keyboard, MB Add Release editor and BPTopTracker.
- Version remains `Under construction ⚠️` until user reports testing complete.
- Publish: commit changed userscript with increased @version; verify immutable raw file; then update README pinned install URL in a separate commit; do not provide direct install URL when installed version is unknown.

## 1.2.21 - Harmony Release Actions (2026-11-30)

- Both release seeds set MusicBrainz redirect_uri to Harmony /release/actions. MusicBrainz supplies the actual release_mbid after submission. Harmony reads supported sources from the saved release.
- Existing matches on Beatport and BPTopTracker retain their original indicator. The adjacent Action link opens Harmony for that specific edition. A barcode-only match includes the Beatport URL explicitly. Follow-up edits are reviewed in Harmony and submitted on MusicBrainz.
- Action is a native, underlined 13 px text link, focusable with Tab and activated by click or Enter. Opens a new tab. Absent for unmatched releases. No additional userscript grants, storage or automatic edits.
- Passed Node syntax and functional fixture checks for both forms, multiple matches, linked/unlinked/missing states, and BPTopTracker heading/list actions. Live Tampermonkey UI and signed-in submission: NOT RUN. Next check: submit a real intended release and review a suggested recording URL in Harmony.

## 1.3.0 - Native release actions
- Replaces the 1.2.21 Harmony redirect/Action destination. The user wanted Harmony-like behaviour inside the script.
- New imports redirect to musicbrainz.org/release/bpmb-actions, then to the saved release with ?bpmb_source=. Action links open the same URL.
- Panel lists missing Beatport links (artist, label, recording) as seeded edit pages, a release-link form and MagicISRC. Nothing is submitted automatically. Beatport is the only source.
- Live Tampermonkey and signed-in tests: NOT RUN.

## 1.3.1 - Panel missing on large releases
- Release 1670880 (33 tracks, about 13 s to load) never showed the panel: the 8 s UI repair restarted and superseded the running load. Repair now waits for the load to finish.

## 1.4.0 - Link all
- User rejected clicking dozens of links. One button submits all missing links in batches of 25 via /ws/js/edit/create (edit_type 90). The list is collapsed for review. Only submits on click.
- Signed-in live submission: NOT RUN.

## 1.4.1 - Native look
- Release actions panel uses MusicBrainz headings and button styles, without a custom border, below the release tabs.

## 1.4.3

- Edit notes say what the script did.
- 1.5.13 (2026-12-08): every MusicBrainz request goes through one retry layer and is retried every 1 s, with no limit, until MusicBrainz answers (network error, timeout, 429, 5xx are not answers); never show "failed"/"error" for one. See `/SOFTWARE_RULES.md`.
- 1.5.15: Edit notes in the short style: basis, then "Added: …", then the script link; no "Why:".
