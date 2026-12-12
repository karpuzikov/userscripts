# Price Per Unit - Continuity

## Product
- Version: 0.15.2 - Under construction ⚠️ (needs user testing in Tampermonkey).
- Repository/branch: `karpuzikov/userscripts`, `main`.
- Script: `browser-tools/rozetka-price-per-unit/Rozetka_Price_per_Unit.user.js`. Tests: `node --test browser-tools/rozetka-price-per-unit/rozetka-price-per-unit.test.cjs`.
- Rules: root `SOFTWARE_RULES.md`, `UI_UX_RULES.md`, `DESIGN.md`. No project-specific rules file.
- Purpose: a `Price per [unit]` field above Rozetka's catalog filters. The user types the unit (GB, ТБ, л, мл, кг, г, м, mAh, шт, or any counted word such as `рулон`, `банка`); every product tile gets a badge under its price: `<price per 1 unit> ₴/<unit> · <parsed quantity> <unit>`.

## Design
- Single userscript, `@grant none`, `@run-at document-idle`, no dependencies. Tampermonkey-native updates via clean `main` raw `@updateURL`/`@downloadURL`.
- Persistent data: `localStorage['rozetka-price-per-unit:<category id>']` (typed unit, per Rozetka subdomain; non-category pages share key `other`). Empty field removes the key and all badges.
- Unit families (converted to the typed unit): storage MB/GB/TB (decimal, 1 TB = 1000 GB, as sellers label drives), volume мл/л, mass г/кг, length мм/см/м, battery mAh, pieces шт/pcs. Unknown word = counted word: `<number> <word>…` (`рулон` matches `8 рулонів`).
- Quantity = first `<number><unit>` in the tile title × multipack multiplier: adjacent (`6 шт х 1,5 л`, `1.5 л x 6 шт`, `2x16GB`), else a pack count anywhere (`12 банок`, `8 рулонів`, шт, пляшок, пачок). Counted units (шт, unknown words) never multiply.
- Price = tile `.price` (current price, not `.old-price` or the Rozetka-card `.red-price`).
- Badge is a `data-rozetka-price-per-unit` attribute on `.price`, rendered by CSS `::after`. No DOM nodes are inserted into product tiles (Angular hydration contract, see Rozetka - Only in stock).
- The field mounts before `rz-filter-stack` only after it loses `ngh` (same hydration rule as Only in stock). Coexists with Only in stock.
- Karpuzikov design system colors: dark field card, lime mono badge.

## Tests and acceptance (2026-11-26)
- Unit: 1/1 pass (13 title cases).
- 0.1.1 (pack count anywhere) verified on Rozetka beer titles by page-eval of the parser only (`Набір пива Ципа №2 12 банок 0,5 л` was 0,5 л in 0.1.0, now 6 л).
- Live, Claude built-in browser (Chromium), `hard.rozetka.com.ua/ua/ssd/c80109/`, script injected by page eval (not Tampermonkey): PASS typing `GB` badges all 60 tiles (e.g. Kingston NV3 1TB 7 259 ₴ → 7,26 ₴/GB · 1 000 GB); PASS beer category `л` and `шт` parse (Corona 24×0.355 л → 8,52 л). PASS field mounted after hydration, typed by real clicks/keys.
- NOT RUN: Tampermonkey on the user's Windows browser; categories other than SSD live; keyboard-only, zoom, mobile layout; Rozetka filters with the field present (hydration rule reused, not re-tested).

## Known limits
- Only titles are parsed; a quantity missing from the title gives no badge.
- Sort (0.3.0): an extra option `Дешевші за <unit>` in Rozetka's own `select#sort`; its change event is stopped in document capture so Angular never navigates to it. Remembered in `localStorage['rozetka-price-per-unit-sort']`. CSS `order` only; ranks every loaded cell. Never add own sort controls.
- Off-screen lazy tiles get badges once rendered.

## Live test 0.3.0 (2026-12-03)
- Built-in browser, exact file injected, SSD `seller=rozetka_only`: PASS option appears, 60/60 badged and ascending; PASS switching to the native cheapest sort navigates and clears the order. NOT RUN: Tampermonkey, together with Only in stock, multi-page listing.
- Multiplier must not start inside a word (`SN850X 4TB` was read as 850 x 4 TB).

## All pages (0.4.0, 2026-12-03)
- While sorting: restarts from page 1, clicks `Показати ще` until none (max 1200; not when Only in stock is on, which does it itself).
- Rozetka renders only about the first 60 tiles; others are ranked by `.g-id` through `common-api.rozetka.com.ua/v1/api/product/details` (60 ids per request).
- Live: SSD seller=rozetka_only loaded 451/451 and all got an order, alone and with Only in stock (visible top ascending, in stock). NOT RUN: Tampermonkey.

- 0.4.1: counted words match plural forms (банка/банки/банок). Checked against the 8 titles of a saved Red Bull page.

## EVA (0.5.0, 2026-12-03)
- eva.ua uses the same script: cards `.listing-items-grid > *`, price `product-final-price`, size from title or selected swatch, `[data-testid=load-more-button]`, page param `?p=`, extra row in the Ark UI sort listbox. Cap 2000. eva.ua answers script `fetch` of pages with 403 (Cloudflare): use only the native button.
- Live (built-in browser, dezodoranty, мл): 1365/1365 loaded and ordered, badged ascending; native cheapest sort clears it. Swatch size added before that run but after injection: NOT RUN live. NOT RUN: Tampermonkey.

## Unit detection (0.6.0, 2026-12-03)
- Buttons under the field offer units named by at least a fifth of listed titles (min 2); clicking fills the field. Nothing is applied automatically.
- Live (Rozetka SSD): `GB` offered, real click gave 60 badges. NOT RUN: EVA, Tampermonkey.

## Scales and languages (0.7.0, 2026-12-03)
- A detected kind offers every scale (MB GB TB; мл л; г кг; мм см м), one line each.
- UI text is Ukrainian under `/ua/`, Russian otherwise.
- Live (Rozetka SSD, uk): MB/GB/TB shown, GB and TB switch the badges. NOT RUN: Russian pages (the browser was redirected to `/ua/`), EVA, Tampermonkey.

## Brain (0.8.0, 2026-12-03)
- brain.com.ua: cards `.br-pcg-product-wrapper`, title `.br-pp-desc a`, visible `.br-pp-price`, `.more-articles-link` (appends without URL change; stop at data-page = data-pagescount), extra row in `.sort-buttons-list`.
- Live (deodorants, uk, мл): all 430 unique products the 19 pages list were loaded and ordered, badged ascending; the site's own sort turns ours off. NOT RUN: Tampermonkey, Russian pages.

## LC Waikiki (0.9.0, 2026-12-03)
- One page per category (no show more). Price = `.price-in-cart` else `.current-price` (`1.099,00` = 1099). Pack size from the description, else the product link, else 1. Field above the products; extra radio in the filter drawer.
- Live (uk): socks 69/69 badged, ascending, site sort clears ours. Boxers 96/96 badged before the thousands-separator fix; that fix is unit tested only. NOT RUN: Russian pages, Tampermonkey.

## Sinsay (0.10.0, 2026-12-03)
- Cells `#categoryProducts > article` (banners have no price); one page, no show more. Sort is one extra row in the site dropdown.
- Live, boxers (uk): 54 badges, ascending after choosing our sort. Sort label line-height fixed afterwards, not re-checked visually.
- Not tested: socks page (Akamai "Access Denied", not bypassed), native sort turning ours off, /ua/ru/, Tampermonkey.

## Reserved, Cropp, New Yorker (0.11.0, 2026-12-03)
- Reserved and Cropp share the Sinsay grid (LPP); sort row goes into `#categoryFilters ul.sortBy` (Reserved renders it only when opened).
- New Yorker: pack size is `sales_unit` from its product query API; no native sort, so ours is a quick-filter entry in the filter panel.
- Live: Cropp socks (75 badges, ascending, native sort turns ours off); Reserved multipack (41 badges, ascending).
- New Yorker switched on in 0.12.0 at the user's request, never run: awaiting their Tampermonkey test. Do not test it by putting the script in the URL hash (the site turns it into a path, HTTP 414).
- Not verified: Reserved search-results URL (`/ua/uk/?query=...`) hung in the test browser; Tampermonkey.

## Reserved search (0.13.0, 2026-12-03)
- Overlay grid `[data-testid="products-results"] [class*="algolia-products-container"]` scrolls itself and loads in batches; sort only after loading (the loader watches the last tile in page order).
- Live: search "Шкарпетки" ascending; 67 tiles load although it says 87 (same with the script absent).
- Category pages render tile prices only after scrolling to them; until then they have no badge and sort last.
- Test loader: carry the script in the hash of the shop's `/robots.txt`, never a shop page.

## House (0.14.0, 2026-12-03)
- housebrand.com is the same LPP grid as Cropp/Reserved; no code beyond the host.
- Live, desktop width: boxers 37 and socks 58 badges, ascending; native sort turns ours off. Narrow layout has no `ul.sortBy`, so no sort row there.

## Next
- User installs, tests a few categories (SSD, water, toilet paper); then drop `Under construction ⚠️`.

## Rename (0.14.1, 2026-12-08)
- Shown name is now "Price Per Unit" (0.14.2). Folder, file name, update URLs and storage keys keep "rozetka" so installed copies keep updating and keep saved units.

## Native look (0.15.0, 2026-12-08)
- The field is one inline control right beside each shop's own sort (findPlacement); it never takes a full line.
- applyNativeLook copies font, colour, border colour, radius and height from the shop control next to it (Sinsay: its quick-filter pills, radius 999px).
- Badges are small grey text under the price, in the page font.
- Live-checked at 1400px: Rozetka, Brain, LC Waikiki, Sinsay, Cropp, Reserved category and search, New Yorker. EVA (Cloudflare) and House (same code as Reserved) not seen.

## EVA sort rename (0.15.1, 2026-12-12)
- EVA renamed data-testid sort-select-desktop to sort-select, so the field, badges and sort option never appeared. EVA_SORT matches both.
- The field goes before the sort's fixed-width box, in the toolbar row.
- Live-checked on /ua/15753/sol-posudomoechnyh-mashin/: field, badges, cheapest-per-kg sort.

## EVA hydration race (0.15.2, 2026-12-12)
- In the user's Chrome the script ran while Nuxt was still hydrating; Vue took over our row and rendered its sort box inside it, so no field.
- __vue_app__ is not "hydration done". Wait for __vue_app__.$nuxt.isHydrating === false (polled, in case no DOM change follows).
- Lesson: injecting the script seconds after load hides timing bugs; check in the real browser with the installed script.
