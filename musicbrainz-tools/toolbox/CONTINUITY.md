# MusicBrainz ToolBox - Continuity

Last reviewed: 2026-11-02
Current version: 1.0.70 - Under construction ⚠️ (pending browser verification)
Repository: `karpuzikov/userscripts`, branch `main`
Global rules: `/SOFTWARE_RULES.md`; no separate ToolBox `RULES.md` exists.

## Product, source, and distribution
- A single Tampermonkey userscript combining MusicBrainz editing helpers. Canonical executable source: `musicbrainz-tools/toolbox/MusicBrainz_ToolBox.user.js`. Native update manifest: adjacent `MusicBrainz_ToolBox.meta.js`. Root `README.md` contains the current pinned installer reference.
- Keep userscript `@name`, `@namespace`, `@downloadURL`, `@updateURL`, and grants stable. Bump `@version` for every code change; mirror version to `.meta.js`, and repin README to a verified script-containing commit. Use Tampermonkey's native update check; no custom update checker.
- Preserve all merged modules: Disc ID auto-selection, cover-art removal, external-link removal, fill dates/worldwide release events, barcode/catalog search, tracklist-versus-recording, recording data to tracks, duplicate edit checking, barcode-versus-linked-release checking, safe recording matcher, linked-provider indicators and associated editing helpers. Never merge Beatport/BPTopTracker importer features into ToolBox.
- **MusicBrainz requests never fail (user order, 2026-12-08):** a wrapper at the top of the script shadows `fetch` and `GM_xmlhttpRequest` for all code; any MusicBrainz request without an answer (network error, timeout, 429, 5xx) is retried every 1 s with no limit. Never show "failed"/"error"/"not found" for one. Do not bypass it; see `/SOFTWARE_RULES.md`.
- Browser dependencies: MusicBrainz release/editor UI and web service, Harmony, and Apple Music/Deezer/other public linked providers for applicable lookups. No separate build/install process besides Tampermonkey.
- Persistent state: Tampermonkey GM values (existing modules) and browser localStorage entries under `mb-barcode-link-checker:` for pending release edit tasks (temporary, 1-hour expiry). No local filesystem paths.

## Barcode vs linked releases checker
- Visible on MusicBrainz release-group pages by the Barcode column as "Check barcodes against links"; checks eligible Digital Media releases with barcodes and displays reviewable findings.
- Only treat provider GTIN/UPC as evidence when actually obtained from the linked provider or verified through Harmony; use `equalGtin` normalization. Reverse lookup results must confirm the barcode exactly.
- Do not silently remove unreadable/dead links; manual review is required. A lone provider mismatch may be ambiguous (possibly wrong MusicBrainz barcode) and must not force a change.
- Corrective actions: `replace-wrong-link`, `remove-duplicate-wrong-link`, `move-out`, and `move-in`. Reconcile linked URLs across releases in the same group and preserve the correct target before moving/removing a URL. Open prefilled MusicBrainz release edits for user review; do not submit edits automatically.
- Edit note contract (2026-10-08): the **cause** of removing a mismatched provider URL is the verified barcode difference, *not* the URL also existing on a different MusicBrainz release. For Deezer and any other supported provider, use `Barcode mismatch with <Provider> (MusicBrainz: <old>; <Provider>: <linked GTIN>).` with actual values from linked-page checks. Deduplicate repeated messages. Do not invent GTINs for unreadable providers. Keep other notes concise and include only the ToolBox script link as attribution; drop unrelated Harmony and Apple Music-method citations from the generated edit note. Do not add duplicate "added links" text when a replacement/move-in already accounts for them.
- User-reported regression before 1.0.56: v1.0.55 emitted "Removed a wrongly linked Deezer release URL. The same URL is already correctly linked to: ..." followed by three source URLs; this wrongly presented duplicate linkage as the justification. Fix specifically in `makeEditNote` within the checker module.

## UI, QA, and next steps
- Follow the entire UXDT guidelines tree relevant to clear content, accessible actions, errors, and feedback. Preserve existing group-page button, results panel, editable review flow and MusicBrainz-native status styling.
- Validate that both `.user.js` and `.meta.js` have identical version/identity/update URLs, that the README immutable installer points to that version, and that other ToolBox modules remain unchanged.
- Source-level regression tests: mismatched Deezer duplicate removal; matching provider replacement; move-out/move-in; no GTIN evidence fallback; barcode correction; no duplicate attribution/add lines; non-destructive behavior for ambiguous links.
- Browser validation is still needed on real MusicBrainz release-group and release-editor pages, including multi-release and barcode mismatch cases. User should run Tampermonkey **Check for userscript updates**, test notes, and report results. Keep `Under construction ⚠️` until confirmed.

## 2026-10-08 - v1.0.57 Recording data visibility fix
- User requests that the "Recording data" panel, including "Copy recording titles to tracks" and "Copy recording artist credits to tracks", **never appears** on `https://musicbrainz.org/release/*/edit-relationships` or the beta equivalent. This is a page-visibility issue, not a request to remove either function from release creation/editing.
- Root cause in v1.0.56: the Recording Data to Tracks module used the wide `/release/*/edit*` URL gate, which also matches `/edit-relationships`. The block inserted into an unrelated `#tracklist` element.
- v1.0.57 adds explicit exclusion URL patterns for standard and beta `/release/*/edit-relationships*` to **only the Recording Data to Tracks module gate**. Existing regular release `/edit` and `/add` page behavior remains unchanged. Avoid touching the adjacent Duplicate Edit Checker and all other ToolBox modules.
- The source version and `.meta.js` manifest are both 1.0.57. Native `@updateURL` and `@downloadURL` are unchanged. README needs an immutable pinned raw link containing this update.
- Automated validation: 10 mocked URL-routing cases passed (normal/beta relationship page, relationship query, normal/beta regular release edit, edit query, normal/beta add, unrelated release/release-group). JavaScript syntax passed; adjacent modules and userscript identity/update URLs remained unchanged. Browser runtime/UI still needs user verification.
- Next: Tampermonkey > Check for userscript updates. Refresh the relationship edit page and confirm no "Recording data" panel or copy buttons. Confirm both buttons still show on a normal `/release/<MBID>/edit` page. Retain "Under construction ⚠️" until tested.

## 2026-10-08 - v1.0.58 integrated Credit Hoarder
- **Goal:** Merge *Credit Hoarder* into the *existing one-file MusicBrainz ToolBox* without deleting existing tools, requiring installation of a second script, or adding Beatport/BPTopTracker functionality.
- **Upstream project:** `majkinetor/musicbrainz-userscripts/userscripts/credit_hoarder`; upstream bundled JS blob `3609da1f25cc3ce5c6d4c054c087eafda4dc2134` (distributed source header version `2026.10.7.145215`). It declares `@license MIT`; retain attribution to majkinetor and contributors and link to upstream. The upstream root repository also contains a GPL-3.0 LICENSE; evaluate component licenses again before future redistribution beyond this integration if ambiguity arises.
- **Architecture:** Toolbox's own outer IIFE now runs the complete compiled Credit Hoarder body as a nested IIFE in the **same .user.js**; `MusicBrainz_ToolBox.meta.js` contains only the matching Tampermonkey metadata. The hosted Credit Hoarder module supplies its original import bar, name/alias/source-URL/release-context/co-credit identity review table, manual matching, source links, consolidated multi-provider import, role mappings, deduplication, Instant Fill, diagnostics, title-based remixer extraction, music-publisher/label and place relationships, and its native MB-editor dispatch. Its internal functions and UI remain upstream-style; this is a single-install integration, not a ground-up UI rewrite. Do not install the upstream standalone simultaneously; both attempt to claim `credit_hoarder` and only one may run, depending on version and userscript-manager injection order.
- **Providers:** Apple Music, Discogs, Deezer, Tidal, Qobuz, YouTube Music, Metal Archives, plus title-derived remixers. Upstream feature mode includes context/alias/URL/co-credit matching; users confirm an artist match before it is staged. Qobuz authenticated features still require that provider's existing account setup. MusicBrainz URLs already covered by Toolbox's standard/beta `@match`; extend `@match` for `tidal.com/album/*`, `listen.tidal.com/album/*` and `www.metal-archives.com/albums/*`. Add the upstream GM grants (`GM_info`, `GM_openInTab`, `GM_deleteValue`, `GM_addValueChangeListener`, `GM_removeValueChangeListener`) and provider `@connect` entries. Background provider-page runners work through GM storage and the same userscript identity.
- **Work creation guard:** Credit Hoarder upstream only tests whether the **recording** has a linked Work before staging a new one. To preserve the user's no-duplicate policy, Toolbox adds `toolboxVerifyMissingWork` to the bundled `dispatchWorks` creation branch; it checks the full global MusicBrainz Work title query for both original and featuring-stripped forms before allowing creation, refuses to create when exact-title Works exist, when search is incomplete, or when the MusicBrainz API errors. Use Toolbox's native indefinite 503 retry logic and at least 1700ms between Work-guard requests. This intentionally restricts upstream's `Use works -> create needed` behavior when evidence is ambiguous; do not remove or bypass this check. It does not override the independent, more precise Work resolution in `Apple Music works credits -> MusicBrainz` (a separate product outside Toolbox).
- **Review and dispatch:** Source review remains a separate Credit Hoarder import bar on the MusicBrainz relationship editor, but is packaged in the ToolBox userscript. Existing toolbox features (barcodes, recording matching, relationship helpers, artist-credit controls on regular release edit, etc.) stay present. Credit Hoarder stages release/recording/work relationships for user review; it does not automatically submit the current release editor. Explicit right-click/background artist creation is an upstream feature and can submit the separate newly created artist entity after direct user invocation. Do not confuse this with the final release-editor submit.
- **Important performance/UX:** The combined script is approximately 905 KB, may increase startup/parse cost, and has multiple provider-specific modules. Restrict Credit Hoarder execution to MusicBrainz, Tidal album and Metal Archives album hosts while existing Toolbox modules keep their previous route gates. Existing CH UX comes from its upstream review table; rework theme/consistency carefully after browser observation. Full UXDT web checks (keyboard/focus/reflow/contrast) cannot be declared passed without live browser testing.
- **Source checks:** Single userscript metadata block; compiled JavaScript parsed successfully; full upstream import bar and Toolbox modules coexist; source and `.meta.js` metadata match; all cross-origin match/connect/grant fields present; safe-Work path reached; 24 static/mock checks passed covering existing work, empty work, failed network, incomplete results, featuring variant, identity and distribution. These checks do *not* demonstrate live importing or browser accessibility/performance. Preserve `Under construction ⚠️` until a real browser test.
- **Distribution:** Version `1.0.58 - Under construction ⚠️`, native Tampermonkey update URLs remain pointing at `main`, README must have an immutable commit-pinned installer. No custom update checker, no separate user-facing script or repo and no Beatport code.
- **Next:** Update **MusicBrainz ToolBox** via Tampermonkey, disable any standalone Credit Hoarder userscript, then open an existing MusicBrainz release `/edit-relationships` page with linked source provider(s). Confirm the Credit Hoarder import bar appears, import one source and inspect the entity-review table and relationships, then test consolidated import with multiple linked services. The user can export Browser Debug Bridge JSON to reproduce failures. Check that the two `Recording data` copy buttons are absent on `/edit-relationships` but still present on ordinary `/release/<MBID>/edit` pages. Do not submit pending release edits merely to test this integration.

## 2026-10-08 - v1.0.59 - One unified Apple Music importer

- User reported **two Apple import buttons** after v1.0.58: Credit Hoarder's Apple source icon inside Toolbox **and** the separate `Apple Music works credits -> MusicBrainz` v2.3.22 panel. User explicitly rejected treating side-by-side features as a merger and required **one Apple entry point, no functionality loss, no duplicate UI, no duplicate Works or edits**.
- **Owner and frontend:** v1.0.59 uses the **Credit Hoarder Apple icon** as the single Apple import action within Toolbox. Its existing artist/entity review table, matching by URL/alias/context/co-credit, deduplication, consolidated multi-source import, role mappings and Instant Fill remain the shared workflow. The Toolbox's outer IIFE sets `document.documentElement[data-karpuzikov-apple-import-owner="toolbox"]` on release relationship editors, suppressing an inactive older `#am2mb-panel` from a simultaneously installed standalone script. An active import with results should not be removed. The standalone updater v2.3.23 detects the marker, defers UI injection and remains a full fallback when Toolbox is absent. **Users should update both installed scripts and refresh a clean tab** to avoid old-version duplicate buttons.
- **Album workflow parity:** The Apple icon can import credits from a linked Apple/iTunes album only after verifying its UPC against the current MusicBrainz release barcode when present. A dead or mismatched Apple link falls back to Apple catalog `filter[upc]` with strict normalized UPC equality across US, GB, DE, FR, UA, JP storefronts. If neither barcode nor verified Apple link exists, the user gets a clear error, not a guessed album. Album credits remain in Credit Hoarder's single provider pipeline and merged `All` workflow.
- **Direct song workflow parity:** The same import bar provides a collapsed, labeled **Apple Music: single song** option with a URL input (no second button). This reads Apple catalog song metadata and credits by ID, validates the Apple domain, normalizes featuring/punctuation while preserving Remix/Original/Live/etc., and requires one unique MusicBrainz release-track title match (or one unique disc+track slot in a repeated-title case). It maps the result to the exact medium/track position and runs the **same Credit Hoarder review/Instant Fill pipeline** as album imports. In `All` mode the single-song input does not reduce other providers' full-album scope.
- **Work safety parity:** v1.0.58's safety shim was insufficient; it merely refused to create any Work if the title already existed elsewhere. v1.0.59 adds a complete paginated Work title search, author name index narrowing for >8 same-title Works, and verification of `writer`, `composer`, `lyricist` or `librettist` relationships on the candidate. Only one verified existing Work may be reused; when there are no exact same-title Works, stage a new Work of type Song (17), lyrics language unspecified, on the MB recording's canonical title. Inconclusive, failed, partial or ambiguous lookups are manual, **never guess or stage a duplicate**. A persistent-on-page Set prevents a second staged Work of the same normalized title across provider imports. Original Work-import user settings remain visible: **Use works -> create needed** must be selected to stage missing Works; `create none` continues to skip creation.
- **No Beatport addition** or unrelated module changes. All original Toolbox tools remain, including the rule to suppress the Recording data copy buttons on `/edit-relationships`.
- **Tested statically/mocked**, not live in Chrome: 11 Work-lookup tests (zero/one/many candidates, author verification, wrong relation type, incomplete queries, server failures, cross-run staged-title guard); 15 Apple/packaging checks (single song ID, credits, title normalization including Safari Riot remix, strict URL, UPC confirmation and mismatched-link fallback, no guessed album, single icon, keyboard-usable expandable input, other Toolbox modules and syntax); native and standalone script syntax checks. Combined Toolbox ~916 KB; performance/accessibility/zoom/keyboard testing in real Chrome has NOT been performed. Preserve **Under construction ⚠️**.
- **Known limitations/risk to verify:** Original v2.3.22 and Credit Hoarder may represent some Apple metadata and roles differently; every role should be compared on a real release before claiming absolute parity. Distinct releases with no linked Apple album require valid barcode or a direct song URL. Source-page UI reflow and multiple provider import interactions still require browser testing. A standalone importer updated to v2.3.23 can run alone, but deliberately yields to Toolbox when both are loaded; an old standalone still needs to update. Never assume eight staged FAST X Works were already submitted. Do not reload that previously unsaved editor without preserving the user's edits.
- **Next:** Tampermonkey **Check for userscript updates** for BOTH ToolBox v1.0.59 and standalone Apple Music importer v2.3.23. On a fresh `/release/.../edit-relationships` tab, confirm one Apple icon, one collapsible song input and no standalone `am2mb-panel`. Test normal album import, exact UPC fallback, one Apple song URL, ambiguous Work title reuse and `Use works -> create needed`. Test `All` with multiple providers. Export Browser Debug Bridge JSON/screenshots. Review pending edits; never auto-submit. Check keyboard/focus and 200% zoom. Only after parity verified consider retiring the standalone installer.

## 2026-10-15 - v1.0.60 - Label-code header search

- Added a third, MusicBrainz-native styled **Label code** search form beside Barcode and Catalog number; same 180 x 25 px form, same header button/icon, numeric keyboard hint, Enter/click submit, accessible name. The group/header permit wrapping rather than clipping at narrow widths. Three independent forms, no additional confirmation or settings.
- Accepted label-code inputs include `LC-0193`, `LC0193`, `LC 0193`, `0193`, `00193`, `193` (case-insensitive LC). Strip prefix/leading zeros for equivalence; query numeric `code:` values with padding up through 5 digits (e.g. `code:193 OR code:0193 OR code:00193`). Do not treat label codes as release catalog numbers.
- Search MusicBrainz `type=label`, `method=advanced`. Query `/ws/2/label/` using the existing global 503 retry helper; navigate directly to `/label/<MBID>` only if the entire result set contains exactly one label with matching normalized `label-code`; otherwise open the regular label search results. On invalid input, use native HTML form validation and keep focus on the field. No data is edited.
- Existing Barcode and Catalog Number release searches remain unchanged; only the generic URL builder gained optional `type` defaulting to `release`.
- Validation: entire userscript parsed via JS Function compilation, seven valid-code equivalence cases and four invalid formats checked, and static routing/preservation checks passed. **NOT RUN:** real Chrome/Tampermonkey rendering/hover/focus/keyboard testing, responsiveness at narrow widths/zoom, live MusicBrainz Web Service availability and real label-search behavior. Remains **1.0.60 - Under construction ⚠️**.
- Next: Update via Tampermonkey > Check for userscript updates; test all four supplied inputs and a code shared by multiple labels. Verify one unique label opens directly, duplicates open results, and both original fields behave unchanged; inspect at 200% zoom. Preserve version/status until actual browser tests pass.

## 2026-10-15 - v1.0.61 Apple Music artist grid icon fix
- Report: screenshot of `https://music.apple.com/us/artist/gims/458659054` shows MusicBrainz logo only on BONNIE; other release cards lack MusicBrainz or Harmony indicators.
- Root cause in source: `scan(false)` every 5s and `MutationObserver` retrigger `decorateTarget` even while its request is queued. Every scan increments the DOM target generation, invalidating pending results. Queries are serialized with 1100ms spacing, making this highly likely on a large artist grid.
- Fix: a per-target-and-album in-flight promise (WeakMap) prevents redundant repeated scanning and keeps outstanding requests valid; a reused DOM node with a changed album still invalidates its old request; completion cleans up pending state safely.
- Card discovery also includes `[data-testid="product-lockup"]` and `[data-testid="lockup-control"]` containers with separate artwork album link and visible title; existing direct title, featured-release and product-lockup-link anchors stay supported. Deduplication uses visible title element identity.
- UI/control contract: existing 18px icon; hover and keyboard focus expose a destination label. Click/Enter opens a MusicBrainz release or Harmony lookup in new tab, with broken-chain badge for barcode-matched but unlinked release. No data changes and no extra user-facing controls. Cache, global unlimited HTTP 503 retry and MB throttling unchanged.
- Automated: full userscript syntax PASS; simulated repeated scans, single request/render, completion cleanup, recycled title DOM target and stale-lookup suppression PASS. **NOT RUN**: actual Chrome/Tampermonkey Apple Music page, screenshot validation, scroll/lazy-load, zoom and keyboard/pointer tests, live MusicBrainz responses and errors. Remains **1.0.61 - Under construction ⚠️**.
- Next: Tampermonkey > Check for userscript updates. Reload GIMS artist page and verify logo placement on multiple tiles, Harmony fallback for unmatched albums, no duplicate icons and continued progress under rate-limited requests. Confirm ordinary Apple album title icon unchanged.

## 2026-11-02 - v1.0.65 - Release-page track attributions behind "..."
- Request: reuse the existing label-disambiguation "..." collapse on `/release/<MBID>` pages, where relationship rows ("purchase for download:", "stream for free:", "streaming page:" and credits) carry hundreds of "(track N)" comments.
- Change (relationship-shortcuts module only): the toggle code from `collapseLabelDisambiguations` moved into `hideCommentBehindEllipsisToggle(comment, commentDescription)`; the label path calls it unchanged in behavior. New `collapseTrackAttributions` hides every `table.details td > span.comment` that has no `<bdi>` (artist disambiguations wrap text in `<bdi>` and stay visible; language-independent). `init` runs it on release pages before the early return that previously skipped them. Click toggles; hover title and aria-label carry the full text.
- Automated: Chromium on a saved release page (2362 comments): 2348 collapsed, 14 artist disambiguations visible, second run adds nothing, toggle open/close PASS, 15 ms; synthetic label table (element and plain-text comment) PASS; syntax PASS. **NOT RUN**: real Tampermonkey on live musicbrainz.org, beta site, keyboard/zoom checks. Remains **1.0.65 - Under construction ⚠️**.
- Known limit: also hides "(track N)" in credit rows, not only URL rows; per-item buttons (no delegation) are fine at ~2.3k.
- Next: Tampermonkey > Check for userscript updates, reload a large release page (e.g. `/release/1b807741-7dca-4282-8b17-e64baabfe4ee`), confirm "..." appears after each link and expands to the track text.

## 2026-11-12 - v1.0.66 - Collapse per-track link rows, [show]/[hide] toggles
- User correction to v1.0.65: hide only the per-track song links ("purchase for download:", "stream for free:", "streaming page:"), not "(track N)" comments; v1.0.65 also collapsed comments in release / release-group rows (e.g. Discogs). "..." had low visibility.
- Change (relationship-shortcuts module only): `collapseTrackAttributions` replaced by `collapseTrackLinkRows`. It collapses whole `td` cells inside `#bottom-credits .bottom-credits table.details` that contain `/url/` info links (language-independent), and adds a `[show]`/`[hide]` button to the row's `th`. `#release-relationships` and `#release-group-relationships` are outside `.bottom-credits`, so they are never touched. Credit rows (writer, publisher...) keep their "(track N)" comments.
- Shared helper renamed `hideBehindShowHideToggle(hiddenElement, hiddenDescription, insertToggle)`; label disambiguations use it too, so they also show `[show]`/`[hide]` (link colour, `LinkText`). Classes renamed to `mbtb-collapsed-content` / `mbtb-show-hide-toggle`.
- Automated: live musicbrainz.org release 1b807741-… with credits at bottom (code injected in the built-in browser): 3 rows collapsed (purchase for download / stream for free / streaming page), 0 hidden in Release and Release group sections, Discogs visible, 90 credit comments visible, [show]->[hide]->[show] toggles the cell, second run adds nothing. Syntax PASS. **NOT RUN**: real Tampermonkey install, inline-credits layout (not targeted), beta site.
- Known limit: only runs on page load; switching "Display credits at bottom" after load needs a reload.

## 2026-11-12 - v1.0.67 - Real fix: Release / Release group links visible
- User report on v1.0.66 (Yello "Baby", 551b4851-d59f-3e8f-a394-99e80c325846, credits at bottom): Release "Discogs:" and Release group "Discogs / lyrics page / other databases / Allmusic" still showed "...". v1.0.66 changed the wrong module.
- Root cause: the separate module **"Compact release-level external relationship lists"** (end of file, `enhanceReleaseRelationshipLinks`, MutationObserver) collapses every `table tr` whose header matches `linkCategoryPattern`, including `#release-relationships` and `#release-group-relationships`.
- Fix in that module only: skip rows inside `#release-relationships, #release-group-relationships`; toggle text `[show]`/`[hide]` (was `...`/`less`), colour `LinkText`, underline on hover. Deleted the duplicate `collapseTrackLinkRows` added in v1.0.66 (this module already covers per-track rows and re-runs on layout switches). Label disambiguations keep `[show]`/`[hide]` via `hideBehindShowHideToggle`.
- Automated: module code injected on the live Yello "Baby" page (credits at bottom): stream for free / streaming page => [show]; Release Discogs, Release group Discogs, lyrics page, other databases, Allmusic, Wikidata visible; credit rows visible. Syntax PASS. **NOT RUN**: real Tampermonkey install.
- Lesson: before changing a UI behaviour, grep the whole file for every module producing it (here two "..." toggles existed).

## 2026-11-12 - v1.0.68 - Song-link collapse on every MusicBrainz page
- User confirmed v1.0.67 works on release pages, then asked that the "purchase for download:", "stream for free:", "streaming page:" rule applies everywhere, recording pages included.
- Change ("Compact external relationship lists" module only): gate changed from `/release/` paths to any `musicbrainz.org` host (incl. beta). Non-release pages collapse only rows whose header is exactly one of those three phrases (`songLinkPattern`); release pages keep the wider `linkCategoryPattern` for per-track rows. `#release-relationships` / `#release-group-relationships` stay excluded.
- Automated: module injected on live recording c23582c5-8528-4821-9de7-e13e30799d1d (GIMS "Thomas Shelby"): purchase for download / stream for free / streaming page => [show]; recording of visible. Syntax PASS. **NOT RUN**: real Tampermonkey install; artist / release-group / work pages.
- Known limit: matches English relationship phrases; other MusicBrainz UI languages are not collapsed.

## 2026-11-12 - v1.0.69 - Collapse only lists with more than 3 links
- User request: hide links only when a row has more than 3 links.
- Change ("Compact external relationship lists" module only): a row is collapsed only when its cell has more than 3 `a[href^="/url/"]` ("[info]") links, i.e. more than 3 URL relationships; 1-3 links stay visible. Replaces the old "has any link" check.
- Automated: live counts via the [info] selector — recording c23582c5-…: purchase for download 10, stream for free 16, streaming page 20 (collapsed); Yello "Baby" release rows 0-3 (visible). Syntax PASS. **NOT RUN**: real Tampermonkey install.

## 2026-11-24 - v1.0.70 Header search layout fix
- User report: in a narrow window the Barcode / Catalog number / Label code header fields wrapped and pushed the native search over the menu bar.
- Fix: header search container no longer wraps; the three quick-search forms shrink (flex, min 80px each) instead of using fixed 180px absolute-positioned inputs.
- Browser visual test on real MusicBrainz at narrow/wide widths: NOT RUN.

## 2026-11-29 - v1.0.71 setlist.fm live disambiguation
- New module (end of file): on `www.setlist.fm/setlist/*` shows a button under the headline with `live, YYYY-MM-DD: Venue, City, Country` (MB Style/Recording#Live_recordings); click copies it. Date from `meta[name=description]`, venue from the `/venue/` link; England/Scotland/Wales/Northern Ireland -> UK. Fails fast (throws) if date/venue missing.
- Automated: syntax PASS; Skepta Alexandra Palace -> `live, 2016-12-02: Alexandra Palace, London, UK`. **NOT RUN**: real Tampermonkey on live setlist.fm.

## 2026-11-29 - v1.0.72 Busy MusicBrainz retry
- User report: ISRC match gave zero matches for 37 ISRCs while MusicBrainz returned "busy" (503). User rule: when busy, retry at once until the request goes through.
- Global 503 layer delay is now max(Retry-After, 1 s) (was 5 s floor). Recording matcher `searchByIsrc` and `verifyRecordingHasIsrc` now retry 12 s timeouts forever instead of marking the track Review.
- Root cause of the user's zero matches NOT confirmed (no results text/release link yet). **NOT RUN**: live Tampermonkey test.

## 1.0.73 - Repeat edit (MBS-14363)
- Button on failed/cancelled single `Edit recording` pages. Opens a seeded recording edit (artist credit, name, length, disambiguation); never submits. Other edit types are not supported yet.
- The .meta.js manifest was empty since 1.0.72 (blocked updates); regenerated from the userscript header.
- Signed-in browser test: NOT RUN.

## 1.0.76 - Already-applied edits
- Clicking Repeat edit compares with the current recording. If nothing would change, it says so, and the button is not shown for that edit again (GM key repeat-edit-applied:<id>).
- Open: user saw an unchanged form on edit 158694843 although its credit order differs from the current one; seeded form not verified signed in.

## 1.0.77 - Repeat edit for Edit medium
- Restores track titles, numbers, lengths and artist credits in the release editor where they still match the edit's old values. Skips added/removed/moved tracks, recording changes and removed or merged artists. Never submits. Other edit types show 'not supported yet'.
- Signed-in test on edit 147045594 (script injected, not Tampermonkey): 32 changes restored, tracks 8 and 18 skipped. Nothing submitted.
- Next: artist, label, release and other entity edits, then relationships and links.

## 1.0.79

- Repeat edit (medium): recordings stay linked when titles, lengths or artists are restored (the editor unlinks them unless `name.saved`/`length.saved` are moved along).
- Merged artists are followed through their "Merge artists" edit (`/search/edits` + `/edit/<id>/data`).

## 1.0.80

- Dedicated page: `README.md` in this folder. Edit notes and `@homepageURL` point to it; keep its feature list current.

## 1.0.81

- Moved to its own repo, `karpuzikov/musicbrainz-toolbox`. Develop here. On each release also copy the `.user.js` and `.meta.js` to `karpuzikov/userscripts/musicbrainz-tools/toolbox/` while old installs still update from there.
- The recording matcher ISRC cache stays in `karpuzikov/userscripts`.

## 1.0.82

- "Repeatable edits" finder: marked edit search (`&repeatable=1`) filtered client-side from `/edit/<id>/data`; about 1 request/s, misses cached in `repeat-finder-done`. Recording artist changes whose artists are already present (any order or join phrase) are not offered.

## 1.0.83

- Rule: every edit note says what the script did, not only the script link. Use `mbtbNote(current, what, SCRIPT_URL)`.

## 1.0.84

- Fixed: Repeat edit called `medium.loadTracks()` while the editor was already loading. A second load detaches the visible rows from the tracks (medium Guess case and "Copy all ..." change nothing on screen). Never load a medium that is loaded or loading.

## 1.0.85

- Copying track titles from recordings adds nothing to the edit note (user request): titles are often changed by hand afterwards.

## 1.0.86

- Repeat edit and the finder compare "video" changes.
- The finder never lists edits with a "no" vote, and no longer searches the "Failed vote" status.

## 1.0.87

- Finder rule (user requirement): an edit applied or replaced by ANY other edit is never listed. A field counts only while it still holds the pre-edit value (credits compared by text, so merges alone do not count).

## 1.0.88

- Repeat edit on a medium edit checks the medium first and says "Already applied or replaced" (or that only recording links remain, unsupported) without opening the editor.

- 1.0.89: "Scan wrong recordings" on artist recordings and release pages (title differs or length off by 8 s+), suggests a same-artist recording and prefills relinking in the release editor.

- 1.0.90: wrong recordings scanner also on recording pages.

- 1.0.91: recording pages highlight mismatching track titles/lengths without scanning.

- 1.0.92: recording pages have a sidebar "Fix wrong recordings" button instead of the scan button.

- 1.0.93: title (red) and length (orange) mismatches coloured differently; label disambiguations hidden on recording pages.

- 1.0.94: recording page queues fixes from highlighted rows (one search per title), manual-review rows can queue a new recording, "Open edits" submits; release pages highlight wrong links.

- 1.0.95: all wrong-recording buttons use the ListenBrainz button style; scan button moved to the sidebar.

- 1.0.96: generated edit notes are added once; deleting them no longer brings them back.

- 1.0.97: clearer search progress text.

- 1.0.98: one-letter spelling variants and "(original)" are no longer flagged as wrong links.

- 1.0.99: swapped letters ignored; parenthesis-only title differences are yellow.

- 1.0.100: rmx/remix, radio edit and "(Pilule bleue)" ignored; "Set recording" lets you pick the fix recording by link or MBID.

- 1.0.101: "(Pilule Violette)" ignored too.

- 1.0.102: titles on the Corazón (remix) recording are not flagged (TITLE_OK list).

- 1.0.103: "One recording for all" sidebar button applies one hand-picked recording to every highlighted track.

- 1.0.104: one hand-pick button per song (title and length range) instead of one for all.

- 1.0.105: artist scan lists songs with wrong links in the sidebar as it finds them.

- 1.0.106: "mix" and "remix" (and "rmx") are treated as the same word.

- 1.0.107: header search boxes stay on the account menu row and shrink instead of wrapping.

- 1.0.108: release pages with a Deezer link get a sidebar "Import Deezer ISRCs" button (replaces MagicISRC, which broke on a MusicBrainz CORS error at /oauth2/userinfo). First click previews, second click submits one recording edit per track using the editor's session and the recording edit form. Deezer data via GM_xmlhttpRequest to api.deezer.com. Verified: Deezer API returns isrc/disk_number/track_position; form body rebuild checked against a real edit page (not POSTed). NOT RUN: real submit and in-Tampermonkey UI check.

- 1.0.109: ISRC import is now a full MagicISRC replacement. Release pages get a sidebar "Submit ISRCs" button opening a one-line-per-track box (paste ISRCs; loose lists are read in order), live preview with "already there" and repeated-ISRC warnings, then one recording edit per track via the recording edit form with the user's own session. Seed links work: magicisrc.kepstin.ca URLs (isrcM-T, isrcN, mbid/musicbrainzid, edit-note) redirect to the MusicBrainz release page and open the panel prefilled, so Harmony/Apple Music/other tools keep working. Deezer-linked releases prefill from Deezer. NOT RUN: real submit and in-Tampermonkey UI check.

- 1.0.110: censored titles (F**k = Fuck) are not flagged as wrong links.
- 1.0.111: release editor adds a short Beatport release link (https://www.beatport.com/release/-/<id>) next to a full one, with an edit note.
- 1.0.112: Add release copies the artist credit of a chosen release group to the release (MusicBrainz only did this for an empty artist), with an edit note.
- 1.0.113: pasting a release link into the release editor's "Release group:" field selects that release's release group.
- 1.0.114: a release link pasted into any release group field (relationship dialogs, series, etc.) is swapped for its release group.
- 1.0.115: release group pages propose "single from" connections (singles/EPs <-> albums sharing a recording) with a prefilled edit link and edit note.
- 1.0.116: Add cover art gets Tidal covers through Harmony (seeded links, ECAU "Import from Tidal", pasted links) when tidal.com is blocked.
- 1.0.117: Tidal covers fetched through Harmony are marked Front, like ECAU does for seeded images.
- 1.0.118: Releases (and release groups) without a Front image get MusicBrainz's artwork icon with a plus, linking to Add cover art.
- 1.0.119: The add cover art "+" is a small badge inside the icon's frame (no longer over the title), green in dark mode too.
- 1.0.120: On release pages without a Front image, the "Cover art (N)" tab becomes "Add cover art" and opens the Add cover art page.
- 1.0.121: The add cover art icon takes the native icon's place (blank spacer or artwork icon), so titles no longer shift.
- 1.0.122: Proposed connections shows its progress in its row (loading, checking recordings N of M) and ends with the proposals, "done: nothing to propose" or "failed".
- 1.0.123: Proposed connections status shortened: "Proposed connections: loading…" then "none" / "failed" (or the proposals).
- 1.0.124: Proposed connections row is labelled with the relationship phrase ("associated singles/EPs:" or "single/EP which was taken from:") from the start.
- 1.0.125: Proposed connections go into the page's own "associated singles/EPs" / "single/EP which was taken from" row when it exists (no second label); there the loading note just disappears when nothing is found.
- 1.0.126: One retry layer for every MusicBrainz request (fetch and GM_xmlhttpRequest): retried every 1 s, no limit, until answered; proposed connections never shows "failed".
- 1.0.127: Page layout settings in the userscript menu (☑/☐, reload on click). Right-sidebar sections can each be hidden (default: all); Buttons, Editing and Subscriptions move inline under the title; an empty sidebar is hidden so the main table is full width. MusicBrainz pencil icon (.edit-item) after every entity link opens its edit page. Relationships column: duplicate links (same album id across slug/storefront/link type) shown once, at most 4 logos per line.
- 1.0.128: No edit pencil after artist links.
- 1.0.129: Relationships column audit fixes: one MusicBrainz icon per relationship type (title lists all targets), site icons from MusicBrainz own favicon classes by host (Genius, Musik-Sammler, Offizielle Charts...), MusicBrainz generic no-favicon instead of the arrow box, fixed 20px grid columns.
- 1.0.130/1.0.131: No edit pencil after label or area (country) links (1.0.130 missed the pattern change).
- 1.0.132: No edit pencils in Relationships sections (table.details, #...-relationships).
- 1.0.133: mb. MASS MERGE RECORDINGS (jesus2099, div#MMR2099userjs120382, inserted before h2.collections) was swept into the moved Editing section and took a full row: now hidden except on release pages, shown there as one inline link under the title and opened as a dropdown. Panels in the title line (ISRC, MMR) open as dropdowns; other scripts' boxes there stay inline-block.
- 1.0.134: Proposed connections: an EP is proposed only if it shares all but at most 2 of its tracks with the album (best-matching EP release; track counts from recording search, now used for all lookups). Singles unchanged.
- 1.0.135: RULE no added element takes a whole row (SOFTWARE_RULES.md). Check barcodes button inline in the list heading; ToolBox status lines inline. Wikipedia extract hidden (setting). Relationships-section external links shown as one row of site icons (MusicBrainz favicon classes). Editing/Subscriptions/buttons moved to the right end of the tabs line, styled as plain links; other scripts' boxes become a link that opens a dropdown; "Add" links grouped in an Add menu. Relationships column fixed width, 8 per line on artist pages. Release-page credits with more than 3 lines behind [show]. Release pages keep cover art, release information, additional details, labels and release events in the sidebar by default (own settings).
- 1.0.136: New UI (mbtbUi). Line 1 = site's own tabs; its Editing/Subscriptions/ListenBrainz links become real tabs (same markup/style) at the right, duplicates of existing tabs dropped, "Add …" links in an "Add ▾" menu tab. Line 2 = "ToolBox:" tab line (div.tabs.mbtb-tools) with every script function as a tab; panels open as dropdowns under their tab (sticky ones stay open while ticking the tracklist), statuses inline. Other scripts' sidebar boxes/buttons become ToolBox-line tabs; the original MMR box is hidden (replaced). Existing tools moved there: Scan/Fix wrong recordings, Submit ISRCs, Check barcodes (+ Check results), Repeat edit. Shared helpers: mbtbEl, mbtbCreateEdits (/ws/js/edit/create, one request for many edits), mbtbRowId (/ws/js/entity), mbtbWs, mbtbEachTrackRow. Ported as own implementations: sortable table columns (loujine), Mark as video (loujine), Recording comments (murdos), Merge recordings + RG "All recordings" (jesus2099 MMR), merge helper: row IDs/oldest target/facts/"Replace merge queue"/instant remove-cancel (jesus2099 MERGE HELPOR 2), disc ID track lengths: Disc IDs tab tooltip + "Set track lengths (n)" only on click, unique fitting disc ID only (Anakunda), cover art dimensions via 64 kB range reads (ROpdebee). Users should disable those 7 original scripts.
  Tested logged out in a browser (fake login marker): both lines, panels, MMR pairing (order/title), comments/video inline inputs, RG All recordings (61), barcode tabs, disc ID tooltip, CAA dims. NOT RUN: real edit submissions (video, comments, merges, track lengths, ISRCs), logged-in Editing tabs/Add menu, merge pages, Repeat edit, Content-Range file size under Tampermonkey.
- 1.0.137: Setting "hide-tabs" (on): Tags, Change data quality, View annotation history and Play on ListenBrainz tabs hidden. Shared tracklist ticks (mbtbTicks) for Mark as video and Recording comments: click, Shift+click range, drag over boxes; ticked rows highlighted; ticks kept between the two tools. Recording comments: "Apply to ticked" sets one comment on the ticked recordings, plus per-track boxes. Panels laid out with mbtbUi.formRow (controls side by side, action at the right). Tested logged out in a browser (fake login marker); NOT RUN: real edit submissions.
- 1.0.138: Setting "compact-header" (on): header logo cropped to the icon, site menus (About us … Documentation) moved onto the account menu line, language menu only on the main page, table.tbl cells vertical-align middle. Setting "compact-release" (on): release tracklist Rating column hidden; Credits section (medium credits + release/release-group relationships) collapsed behind one "show all (n)" button in the Credits heading, except associated singles/EPs, included in and manufacturing relationships; the old per-row [show]/[hide] toggles are off on release pages. Edit pencils no longer added in h1/p.subheader or for links to the page's own entity (Edit tab duplicates). Tested logged out in a browser; NOT RUN: logged-in header, main page language menu.
- 1.0.139: compact-header: header height auto (was fixed 62px for the second menu line) and #page top margin removed, except on the main page. Tested logged out.
- 1.0.140: Setting "isrc-acoustid" (on): release tracklist ISRCs and AcoustIDs columns (after murdos UI enhancements ISRC column). Data cached in GM "recording-cache" per recording for 7 days (max 30000); ISRCs from one ws/2 release request, AcoustIDs from api.acoustid.org list_by_mbid in batches of 50; ISRC submit drops the recording from the cache. mbtbWs now retries every 1 s on network error/timeout/429/5xx. Footer hidden except on the main page. Tested logged out; NOT RUN: Tampermonkey storage, cache hit on second visit.
- 1.0.141: compact-header: About us, Products and Documentation header menus hidden except on the main page (Search and Editing stay).
- 1.0.142: ISRCs/AcoustIDs columns shrink to their content (width 1%, nowrap); were 150/240 px with empty cells.
- 1.0.143: Setting "acoustid-check" (on): recording Fingerprints page compares the AcoustIDs. Per AcoustID track: acoustid.org/track page -> most-submitted fingerprint id, length, submissions; acoustid.org/fingerprint page data-fp (first 2 min) -> similarity = acoustid.org Compare score (1 - 2*BER at best offset within ±80 frames, ≥half overlap). Single-linkage groups at ≥50 %; group A = linked group with most log2(submissions), lengths within 15 s of the MB recording length weighted fully. Columns Group/Match(bar, median to group A)/Length/Submissions; rows red <25 %, amber 25-50 % or other file length, green tint for unlinked ones that match (relink?). Status inline in the h2. Cache GM "acoustid-fingerprints" 7 days, 300 tracks. Also fixed a stray backspace char in the Repeat edit "no votes" regex (was \x08, now \b). Tested logged out via local proxy on recording 37cbe987 (46 AcoustIDs, ~7 s).
- 1.0.144: Panels that work with the page (Recording comments, Mark as video, Merge recordings, Submit ISRCs) are now small draggable windows in the bottom-right corner with a title bar and close button, so they no longer cover the tracklist.
- 1.0.145: Recording disambiguation shown after the title in the release tracklist (MusicBrainz itself does not show it there); cached with the ISRCs.
- 1.0.146: Edit notes use one short style: the basis ("Same barcode…", "Matched by…"), then "Added:/Removed:/Changed: …", then the script link. Merge notes list what the merged entities share; no numbering, no "Why:", no "Checked for duplicate pending edits".
- 1.0.147: A BPTopTracker release, artist or label link pasted into the external links editor is replaced by the Beatport link, and its short /-/ form is added.
- 1.0.148: Pasted BPTopTracker track links are converted too; recording add and edit pages included.
- 1.0.149: The "Add ▾" menu items are no longer cut off, and the menu sits between Overview and the next tab.
- 1.0.150 - Under construction ⚠️: release pages keep the Relationships "external links:" icon row visible when Credits is collapsed (compact-release KEEP list). Do not fold it behind "show all" again.
- 1.0.151: A pasted Apple Music album link gets both "purchase for download" and "streaming page". Release group pages show the sidebar's cover art and information again, like release pages.
- 1.0.152: Beatport - MusicBrainz Importer 1.5.21 merged (own block at the end of the file; the rest of ToolBox does not run on Beatport/BPTopTracker; its edit notes link to ToolBox). Make further importer changes here, and disable the standalone script (duplicate buttons otherwise). Tested: MusicBrainz release page in a browser, node smoke run on all three sites. NOT RUN: Beatport and BPTopTracker pages in a real browser, any import.
- 1.0.153: Broken-link logo seeding also changes the MusicBrainz barcode to Beatport's fuller form when they differ only by leading zeros (0602557741261 -> 00602557741261). Checked in node with the real release's data; not run in the real editor.
- 1.0.154: Barcode edit-note line says "Added: the leading zero to the barcode"; "Changed:" is only for a different number.
- 1.0.155: Every Beatport link goes in as is and as /<kind>/-/<id>: importer (new releases, artist/label/recording links, broken-link logo) and any link in release, recording, artist and label editors. Checked in node; no real submission.
- 1.0.156: Import edit notes: one "Added: the release from <url>" line, plus "Matched by ISRC: N of M tracks to existing recordings" when recordings were matched.
- 1.0.157: Tracks the Beatport import could not match by ISRC are named (with the reason) next to the Add release heading, stay highlighted on the Recordings tab, and are listed in the edit note. Checked in node; not run with a real import.
- 1.0.158: A track whose ISRC is on several recordings is flagged too (warning, highlight, edit note). ISRC submission link's edit note follows the short style. Post-import ISRC proposal for recordings lacking it already existed (release actions). Checked in node only.

- 1.0.159: Apple Music MusicBrainz status is faster (Apple barcode fetched in parallel, URL search and barcode search queued together, strict 1 request/s queue with no first-request delay). Unlinked / not-found results are cached 30 min (was 15 s); tab focus re-checks them at most every 60 s. Found results stay cached 30 days.
- 1.0.160: Visible loading state (global rule, 2026-12-12): every album on Apple Music artist grids shows a spinner until its lookup finishes (tooltip: done count; "still waiting, retrying" if no answer), the heading shows "MusicBrainz 12/30..." then "30/30 ✓"; the album page shows a spinner beside the title while checking. NOT RUN: real Chrome/Tampermonkey screenshots during and after loading (required by the new rule); remains Under construction.
- 1.0.159: Sidebar sections are shown by default on every page except release pages (recording ISRCs, ratings, tags, external links... were hidden since 1.0.127; nobody asked for that). Release pages keep their own defaults. Per-section menu switches still override.
- 1.0.160: Sidebar Collections, Tags and Rating hidden by default on every page (menu switches still show them).
- 1.0.161: Release pages: a copy icon before the artist's name in the heading works as MusicBrainz's "Copy credits" (stores the release artist credit in localStorage copiedArtistCredit; "Paste credits" in any artist credit editor uses it). Tested logged out: icon placed, stored JSON written. NOT RUN: pasting in the real editor.
- 1.0.162: Release add/edit pages: "Parse lengths" tool. Paste durations (3:45, 3m 18s, 198, 3.45, 1:02:03, or a pasted tracklist line, last time wins), Apply sets the tracks' lengths in order via formattedLength. Tested against a stubbed editor in Node only. NOT RUN: real add/edit page (needs login).
- 1.0.163: "Parse lengths" is a button in the tracklist button row (after Swap track titles with artist credits), opening the small window; its tab is gone. NOT RUN on the real editor (needs login).
- 1.0.164: Renamed to "Time parser" and placed right after "Track parser".
- 1.0.165: Time parser no longer adds a tab to the ToolBox line (detached tool: window only, opened by the tracklist button).
- 1.0.166: Time parser shows its status inside its window (N read, M changed; 'tracks already had these lengths'). Before, the status was hidden, so applying lengths equal to the existing ones looked like nothing happened.
- 1.0.167: Time parser = jesus2099's track length parser (mb_SUPER-MIND-CONTROL-II-X-TURBO, GPL-3.0-or-later / CC-BY-NC-SA-4.0), button after Track parser in each medium; prompt for the text, Ctrl erases, Shift = all media. My own parser window removed. Tested on the real release add page (signed in, built-in browser): erase and apply both work, nothing submitted.
- 1.0.168: Copy credits icon also before every track's artist in the release tracklist (credits read from the page: credited names + join phrases). Tested in the built-in browser on a real release: 23 icons, stored credits correct incl. 3-artist credit.
- 1.0.169: Before each artist (heading and tracklist): copy icon + an edit pencil per artist, both in the exact style of ToolBox's own pencils (12px, 55% opacity, 'icon' classes). Tested in the built-in browser on a real release: 23 copy icons, 28 pencils, stored credit correct.
- 1.0.170: "Replace merge queue" is a native button in the same row as the site's merge buttons (was a ToolBox tab). Tested in the built-in browser on a real ISRC page: computed style identical to the native button.
- 1.0.171: (1) Add menu was a full-width broken row on pages without a ToolBox line (artist pages): the tab styles were only injected with the first tool; now injected whenever the Add menu or native tabs are built (addStyle idempotent). (2) No pencils on artists (never were meant to be). (3) Copy-credits icon redrawn in the pencil's own palette (yellow/grey/pink-free), same 12px/.55 opacity. Tested in the built-in browser on the real artist page and on The Other Side release.
- 1.0.172: Artists in the release heading and tracklist get the page's own pencil AFTER each name (like titles), the copy icon stays BEFORE the credit. Pencil identical to the title pencil (same image/size/opacity/margin). Tested in the built-in browser on The Other Side release.
- 1.0.173: Copy-credits icon is now MusicBrainz's own copy icon (static/images/icons/copy.png, famfamfam Silk, embedded) instead of my drawn one. Tested in the built-in browser: icon loads, copy still stores the credit.
- 1.0.174: RULE: only MusicBrainz's own icons (musicbrainz-server/root/static/images/icons, embedded as MBTB_ICONS). Swapped: window close mark -> delete.png, importer search magnifier -> search.svg, Apple/Beatport lookup spinners -> loading.gif, generic relationship link glyph -> external.png. Tested: close mark on a real release page. NOT RUN: Discogs search button, Apple Music spinner, relationship glyph (need those pages). Left: MB logo and the broken-chain emoji badge (the user's requested 'broken link' logo).
- 1.0.176: Release heading and tracklist: ONE copy icon and ONE pencil (edit the credit's first artist), both BEFORE the artist credit, not per artist. Pencil identical to the title pencil. Tested in the built-in browser on The Other Side release.
- 1.0.177: EVERY ToolBox pencil is now BEFORE its name (titles, works, releases, release groups... everywhere the pencils module runs), not after. Tested in the built-in browser: release page 40/40 before, artist discography 24/24 before.
- 1.0.178: removed the pencils from the artist column and the heading (never requested; they came in 1.0.172/176). Artist credits keep only the copy icon, before the credit. Tested in the built-in browser: 0 artist-column pencils, 15 copy icons, 40/40 title pencils before.
- 1.0.179: Copy credits icon also in the Artist column of artist pages (/artist/<mbid>[/releases etc.]) lists, before each credit. Tested on Eva Cassidy: 24 icons, 3-artist credit copied correctly, size/opacity equal to the pencils.
