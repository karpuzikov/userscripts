# OLX - Compact Dark - Continuity

## Product
- Version: 1.8.2 - Under construction ⚠️ (user testing in Stylus on their own browser ongoing).
- Repository/branch: `karpuzikov/userscripts`, `main`.
- Style: `browser-tools/olx-compact-dark/OLX_Compact_Dark.user.css` (Stylus UserCSS). Stylus updates via `@updateURL` (raw `main`); bump `@version` on every change.
- Rules: root `SOFTWARE_RULES.md`, `UI_UX_RULES.md`, `DESIGN.md`. No project-specific rules file.
- Purpose: OLX search and ad pages without wasted space, dark, in OLX's own colors. Sites: olx.ua, olx.pl, olx.ro, olx.bg, olx.pt, olx.kz, olx.uz (same OLX Europe frontend, same `data-testid`s).

## Design contract
- Colors: only OLX's own palette. OLX design tokens (`--colors*`) and legacy `--primitivesColorsLightGray*` remapped to OLX's own dark primitives (`#12151B` page, `#1E2026` surface, `#191C22` elevated, `#35373C` borders, `#888A8D`/`#C3C4C5`/`#FFFFFF` text). User rejected lime/Karpuzikov colors for this style: "use original colors, do not introduce new bright ones". Header stays OLX charcoal `#02282C`.
- Guideline (header comment in the file): 4px grid; control height 36 header / 30 elsewhere / checkbox 16; text 15 title+price, 13-14 controls, 12 labels/meta; gaps 4 label→control, 8 between controls/cards, 16 between groups; radius 4; 1px `#35373C` border on fields and text buttons, none on icon buttons; icons 16 inside controls; equal inner padding on all sides.
- Selectors: `data-testid`/`data-cy`/ids and structure only. Avoid hashed `css-xxxx` classes (change on OLX deploys).
- Header: kept fixed (`top: 0`; OLX slides it away on scroll). Search bar moved into the header (`position: fixed; left 100px; right 782px`). Lang switch visible, header text 14px.
- Listing page: `#listing-filters` and wrappers use `display: contents`, so the form is one grid. Row 1 toolbar: checkboxes | "Зберегти пошук" (outlined text button, heart icon hidden; Ukrainian label replaced only for `html[lang=uk]`, other sites keep OLX wording) | centered count | tabs Всі/Бізнес/Приватні | sort (label kept, box fits text) + list/grid + currency. Row 2: "Скинути фільтри" (small, sidebar top). Row 3: sticky filters (420px, 2 columns, price range full width, `grid-auto-flow: dense`). Results span rows 2-3.
- Cards: grid `minmax(400px, 1fr)`; photo 150px wide, fills card height; title full width, clamp 3 lines; price left under title with "Договірна" inline; seller badge hidden; meta 12px with 32px right padding for the heart.
- Ad page: one main column (gallery on top, box takes the photo's own shape, max viewport height; then params + description) | 360px aside. Side-by-side gallery|description was rejected: tiny photo on narrow windows and an empty description column. Hidden: "Купуй безпечно з OLX Доставка" banner (`a:has(> img[src*=dostavka])`). Hidden: duplicate contact block, "Рекламувати/Підняти", second auto-translate notice. Related-ads carousels: surface background on card only (painting the inner `a > div` covered photos).
- Hidden noise: ad slots (`qa-advert-slot`, `baxter-slot*`), bottom anchor ad (`ins[id*=anchor]`), footer, SEO "similar searches" section, empty ad box after the grid, everything after the pagination section (category/region accordions, SEO text), category count links (v1.8.1).

- Below 1600px: header chat/profile text labels hidden (icons stay), search `right: 630px`; listing toolbar in two rows (checkboxes | save search | count, then tabs | sort), sidebar 360px.

## Rejected approaches (do not repeat)
- Root `html { zoom }` for 4K: OLX positions "ТОП" badges with JS; CSS zoom misplaced them and stretched the page (doubled page height). Use the browser's own per-site zoom instead.
- Hiding the "Сортувати за:" label to save width: the box loses meaning. The real cause was a fixed-width box.
- Icon-only heart for save search: same icon as "favourite" in header and cards.
- Lime accent colors.

## Tests and acceptance (2026-11-28, 1.8.0 on 2026-11-29)
- 1.8.0 live at 1280px (built-in browser, CSS loaded from the repo file): ad page photo fills main column, banner hidden, search 100→635 px clear of header icons; listing toolbar two rows, no horizontal overflow.
- Live, Claude built-in browser (Chromium), CSS injected by page eval (not Stylus): olx.ua search at 1600/1833/1848/1920/2560/3840 px, olx.ua ad page at 1600/1920/2560 px, olx.pl search at 1920 px. Checked by element geometry (no overlaps, toolbar fits, card heights uniform, gallery photo fills box, breadcrumb gap 8px) and screenshots.
- User reviewed in their Chrome on 1833px and 4K (42" monitor) screenshots; their feedback drove v1.1-1.6.
- NOT RUN: Stylus install/update flow from `@updateURL`; logged-in header widths; olx.ro/.bg/.pt/.kz/.uz pages; olx.pl ad page; categories other than phones; narrow windows (<1400px); OLX grid view; opened dropdowns/menus; keyboard focus.

- Home page v1.7.0: full width; search lives in the header (z-index of the home column reset so the fixed header search is not hidden); categories 56px icons, section gaps 16px, VIP grid `minmax(320px,1fr)`; business banner and site-info footer hidden. Page 3483px -> 2468px tall at 1833px wide. Checked live at 1833px by screenshot, not at other widths.
- Home page (olx.ua/uk/) at wide widths (about 1400px and up): the centered column has inline `background: #F2F4F5 !important` set by OLX scripts; fixed with a `::before` page-colored layer (v1.6.2). Checked live at 2560px by screenshot; narrow widths were already dark.

- My ads page (/myaccount/) v1.7.1: header block (title, balance, tabs) had a white background (white text on white); made transparent. Checked live at 1833px, logged in. Other account pages not checked.

- v1.8.1 (2026-12-14): hiding below the page switcher. Selectors checked against the user's saved olx.ua search page; not seen live with the full style in Stylus.

- v1.8.2: the sticky filter column must keep a fixed `height`, not `max-height`: it scrolls, so it clips the category dropdown when only a few filters make it short. Checked live with only the sidebar rules injected.

## Known limits
- Search bar `right: 782px` is fixed; a wider header (long account name, more items on other sites) can overlap.
- Below ~1240px the two-row toolbar overflows again (not tested).
- "ОК, більше жодних сповіщень про це" popup is Chrome's own UI, not page DOM; can't be styled.

## Next
- User installs from `@updateURL`, tests; then drop `Under construction ⚠️`.
