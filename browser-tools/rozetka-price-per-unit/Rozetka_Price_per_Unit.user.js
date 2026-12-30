// ==UserScript==
// @name         Price Per Unit
// @namespace    https://rozetka.com.ua/
// @version      0.15.4
// @description  Shows the price per unit you choose (GB, л, кг, шт, рулон...) under every Rozetka, EVA, Brain, LC Waikiki, Sinsay, Reserved, Cropp, House and New Yorker catalog price and sorts by it.
// @match        https://*.rozetka.com.ua/*
// @match        https://rozetka.com.ua/*
// @match        https://eva.ua/*
// @match        https://brain.com.ua/*
// @match        https://www.lcwaikiki.ua/*
// @match        https://lcwaikiki.ua/*
// @match        https://www.sinsay.com/*
// @match        https://www.reserved.com/*
// @match        https://www.cropp.com/*
// @match        https://www.housebrand.com/*
// @match        https://www.newyorker.de/*
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rozetka-price-per-unit/Rozetka_Price_per_Unit.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rozetka-price-per-unit/Rozetka_Price_per_Unit.user.js
// @run-at       document-idle
// @grant        none
// ==/UserScript==

(() => {
    'use strict';

    // Each family converts to its base unit; the typed unit picks the family and the result scale.
    const PRICE_PER_UNIT_FAMILIES = {
        storage: { mb: 0.001, мб: 0.001, gb: 1, гб: 1, tb: 1000, тб: 1000 },
        volume: { ml: 0.001, мл: 0.001, l: 1, л: 1 },
        mass: { g: 0.001, г: 0.001, гр: 0.001, kg: 1, кг: 1 },
        length: { mm: 0.001, мм: 0.001, cm: 0.01, см: 0.01, m: 1, м: 1 },
        battery: { mah: 1, мач: 1, маг: 1 },
        pieces: { шт: 1, pcs: 1, pc: 1, штук: 1 },
    };
    const NUMBER_PATTERN = '(\\d+(?:[.,]\\d+)?)';
    const NOT_PART_OF_WORD_BEFORE = '(?<![\\p{L}\\d.,])';
    const NOT_PART_OF_WORD_AFTER = '(?![\\p{L}])';
    // "2x16", "2 х 16", "6 шт х 1,5", "6 шт по". A 3+ digit number glued to an X and then a space is a model name (850X 4TB).
    const MULTIPLIER_BEFORE_PATTERN = /(?<![\p{L}\d.,])(\d+)(?:\s*(?:шт\.?|pcs)\s*[xх×*]\s*|\s+[xх×*]\s*|(?<=(?<!\d)\d{1,2})[xх×*]\s*|[xх×*]|\s*шт\.?\s*по\s*)$/iu;
    const MULTIPLIER_AFTER_PATTERN = /^\s*(?:[xх×*]\s*(\d+)|(\d+)\s*(?:шт|pcs))/iu;
    // "Набір пива 12 банок ... 0,5 л": a pack count elsewhere in the title.
    const PACK_COUNT_ANYWHERE_PATTERN = /(?<![\p{L}\d.,])(\d+)\s*(?:шт|pcs|бан\p{L}*|пляш\p{L}*|пач\p{L}*|рул\p{L}*)/iu;

    function escapeForRegExp(text) {
        return text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    }

    function normalizeTypedUnit(typedUnit) {
        return typedUnit.trim().toLowerCase().replace(/[.\s·]/g, '');
    }

    function findUnitFamily(normalizedUnit) {
        for (const aliases of Object.values(PRICE_PER_UNIT_FAMILIES)) {
            if (normalizedUnit in aliases) return { aliases, typedFactor: aliases[normalizedUnit] };
        }
        return null;
    }

    function parseLocalizedNumber(text) {
        return Number.parseFloat(text.replace(',', '.'));
    }

    function readMultiplierAround(title, matchStart, matchEnd) {
        const before = title.slice(0, matchStart).match(MULTIPLIER_BEFORE_PATTERN);
        if (before) return Number(before[1]);
        const after = title.slice(matchEnd).match(MULTIPLIER_AFTER_PATTERN);
        if (after) return Number(after[1] || after[2]);
        const packCount = title.match(PACK_COUNT_ANYWHERE_PATTERN);
        return packCount ? Number(packCount[1]) : 1;
    }

    // Ukrainian and Russian plurals change the ending: банка, банки, банок.
    function countedWordStemPattern(word) {
        const withK = word.match(/^(.{2,})(?:ка|ки|ок)$/u);
        if (withK) return `${escapeForRegExp(withK[1])}о?к`;
        return escapeForRegExp(word.length > 3 ? word.replace(/[аяиіыь]$/u, '') : word);
    }

    // Returns how many typed units the title describes, or null when it names none.
    function findQuantityInTitleForTypedUnit(title, typedUnit) {
        const normalizedUnit = normalizeTypedUnit(typedUnit);
        if (!normalizedUnit) return null;
        const family = findUnitFamily(normalizedUnit);
        // Unknown units (рулон, банка, пакет...) are counted words: "8 рулонів" matches "рулон".
        const aliasPattern = family
            ? Object.keys(family.aliases).sort((a, b) => b.length - a.length).map(escapeForRegExp).join('|')
            : `${countedWordStemPattern(normalizedUnit)}\\p{L}*`;
        const unitAfterPattern = family ? NOT_PART_OF_WORD_AFTER : '';
        const quantityPattern = new RegExp(
            `${NOT_PART_OF_WORD_BEFORE}${NUMBER_PATTERN}\\s*(${aliasPattern})${unitAfterPattern}`, 'iu');
        const match = title.match(quantityPattern);
        if (!match) return null;
        const aliasFactor = family ? family.aliases[match[2].toLowerCase()] : 1;
        const typedFactor = family ? family.typedFactor : 1;
        const unitIsCounted = !family || family.aliases === PRICE_PER_UNIT_FAMILIES.pieces;
        const multiplier = unitIsCounted ? 1 : readMultiplierAround(title, match.index, match.index + match[0].length);
        const quantity = parseLocalizedNumber(match[1]) * multiplier * aliasFactor / typedFactor;
        return quantity > 0 ? quantity : null;
    }

    // Every kind of quantity with all the scales it is offered in.
    const DETECTABLE_UNITS = [
        ['MB', 'GB', 'TB'], ['мл', 'л'], ['г', 'кг'], ['мм', 'см', 'м'],
        ['mAh'], ['шт'], ['банка'], ['пляшка'], ['бутылка'], ['пачка'], ['рулон'],
    ];

    // Kinds named by at least a fifth of the titles, most frequent first.
    function detectUnits(titles) {
        const minimumCount = Math.max(2, Math.ceil(titles.length / 5));
        return DETECTABLE_UNITS
            .map((scales) => ({ scales, count: titles.filter((title) => findQuantityInTitleForTypedUnit(title, scales[0])).length }))
            .filter(({ count }) => count >= minimumCount)
            .sort((a, b) => b.count - a.count);
    }

    // Clothing names its pack size in many ways, sometimes only in the product link; no number means one item.
    const PACK_SIZE_PATTERNS = [
        /(\d+)\s*-?\s*(?:пар|шт|упаков|пак|pack|пач|уп\.)/iu,
        /(?:набір|набор|комплект|упаковка)\s+(?:з|із|из)\s+(\d+)/iu,
        /(?:nabir|komplekt|upakovka)-(?:z|iz)-(\d+)/i,
        /(?:^|[-/])(\d+)-(?:shtuk|sht|par|pak|upakov)/i,
    ];

    function findPackSize(name, link) {
        for (const text of [name, link]) {
            for (const pattern of PACK_SIZE_PATTERNS) {
                const match = text.match(pattern);
                if (match && Number(match[1]) > 0) return Number(match[1]);
            }
        }
        return 1;
    }

    // "1.099,00 UAH" -> 1099: the comma is the decimal mark, dots and spaces only group thousands.
    function parseDecimalPrice(text) {
        return parseLocalizedNumber(text.replace(/[^\d,]/g, ''));
    }

    function formatNumberForBadge(value) {
        if (value >= 100) return Math.round(value).toLocaleString('uk-UA');
        if (value >= 1) return value.toLocaleString('uk-UA', { maximumFractionDigits: 2 });
        return value.toLocaleString('uk-UA', { maximumSignificantDigits: 3 });
    }

    if (typeof module !== 'undefined') {
        module.exports = { findQuantityInTitleForTypedUnit, formatNumberForBadge, detectUnits, findPackSize, parseDecimalPrice };
        return;
    }

    const IS_EVA = location.hostname === 'eva.ua';
    const IS_BRAIN = location.hostname === 'brain.com.ua';
    const IS_LCW = location.hostname.endsWith('lcwaikiki.ua');
    // Sinsay, Reserved, Cropp and House are one company (LPP) with the same product grid.
    const IS_LPP = /(sinsay|reserved|cropp|housebrand)\.com$/.test(location.hostname);
    const IS_NEWYORKER = location.hostname.endsWith('newyorker.de');
    const NEWYORKER_CELL = '[class*="_product-list_"] > a[class*="_product-item-container_"]';
    // Reserved's search results are an overlay with its own scrolling grid.
    const LPP_SEARCH_GRID = '[class*="algolia-content-container-opened"] [data-testid="products-results"] [class*="algolia-products-container"]';
    // LC Waikiki, LPP and New Yorker list these categories on one page, so there is no "show more".
    const SITE = IS_NEWYORKER ? { cell: NEWYORKER_CELL, showMore: null } : IS_LPP ? { cell: `#categoryProducts > article, ${LPP_SEARCH_GRID} > div`, showMore: null } : IS_LCW ? { cell: '.product-grid > *', showMore: null } : IS_BRAIN ? { cell: '.br-pcg-product-wrapper', showMore: '.more-articles-link' }
        : IS_EVA ? { cell: '.listing-items-grid > *', showMore: '[data-testid="load-more-button"]' }
            : { cell: 'rz-catalog-goods > *', showMore: 'rz-paginator [data-testid="show_more_btn"]' };
    const CELL_SELECTOR = SITE.cell;
    const SHOW_MORE_SELECTOR = SITE.showMore;
    // EVA has renamed this from sort-select-desktop to sort-select; match both.
    const EVA_SORT = '[data-testid^="sort-select"]';
    const EVA_OPTION_ATTRIBUTE = 'data-price-per-unit-option';
    const EVA_SORT_LABEL_ATTRIBUTE = 'data-price-per-unit-sorted';
    const TEXTS = {
        uk: { pricePer: 'Ціна за', cheapestPer: 'Дешевші за', placeholder: 'л, кг, шт…' },
        ru: { pricePer: 'Цена за', cheapestPer: 'Дешевле за', placeholder: 'л, кг, шт…' },
    };
    // Ukrainian pages live under /ua/ (Rozetka, EVA) or /ukr/ (Brain). Read live: the language switch does not reload.
    const pageLanguage = () => {
        // LPP paths are /ua/uk/ or /ua/ru/; New Yorker has /ua/ only.
        if (IS_NEWYORKER) return 'uk';
        if (IS_LPP) return location.pathname.startsWith('/ua/ru/') ? 'ru' : 'uk';
        // LC Waikiki is Ukrainian unless the path says /ru/.
        if (IS_LCW) return location.pathname.startsWith('/ru/') ? 'ru' : 'uk';
        return /^\/(ua|ukr)\//.test(location.pathname) ? 'uk' : 'ru';
    };
    const texts = () => TEXTS[pageLanguage()];
    const PRICE_PER_UNIT_INPUT_ID = 'rozetka-price-per-unit-input';
    const PRICE_PER_UNIT_BADGE_ATTRIBUTE = 'data-rozetka-price-per-unit';
    const PRICE_PER_UNIT_STORAGE_PREFIX = 'rozetka-price-per-unit:';
    const SORT_STORAGE_KEY = 'rozetka-price-per-unit-sort';
    const SORT_OPTION_VALUE = 'price-per-unit';
    let typedUnit = '';
    let sortIsOn = false;
    let storageKeyForCurrentCategory = '';

    // shortcut: unit is remembered per category id (/c80109/); search pages share one key. Upgrade if search needs its own.
    function readStorageKeyForCurrentCategory() {
        if (IS_NEWYORKER) return PRICE_PER_UNIT_STORAGE_PREFIX + (new URLSearchParams(location.search).get('web_category') || 'other');
        if (IS_EVA || IS_LCW || IS_LPP) return PRICE_PER_UNIT_STORAGE_PREFIX + location.pathname;
        if (IS_BRAIN) return PRICE_PER_UNIT_STORAGE_PREFIX + (location.pathname.match(/\/category\/([^/]+)/)?.[1] || 'other');
        return PRICE_PER_UNIT_STORAGE_PREFIX + (location.pathname.match(/\/c(\d+)\//)?.[1] || 'other');
    }

    function loadTypedUnitForCurrentCategory() {
        storageKeyForCurrentCategory = readStorageKeyForCurrentCategory();
        try {
            typedUnit = localStorage.getItem(storageKeyForCurrentCategory) || '';
        } catch { typedUnit = ''; }
        const input = document.getElementById(PRICE_PER_UNIT_INPUT_ID);
        if (input && input.value !== typedUnit) input.value = typedUnit;
    }

    function saveTypedUnit(value) {
        typedUnit = value;
        try {
            if (value.trim()) localStorage.setItem(storageKeyForCurrentCategory, value);
            else localStorage.removeItem(storageKeyForCurrentCategory);
        } catch { /* Storage may be disabled; the unit still applies until reload. */ }
        updatePricePerUnitBadges();
    }

    try {
        sortIsOn = localStorage.getItem(SORT_STORAGE_KEY) === '1';
    } catch { /* Storage may be disabled; sorting starts off. */ }

    function saveSortIsOn(value) {
        sortIsOn = value;
        try {
            localStorage.setItem(SORT_STORAGE_KEY, value ? '1' : '0');
        } catch { /* Storage may be disabled; the choice still applies until reload. */ }
        updatePricePerUnitBadges();
    }

    const style = document.createElement('style');
    style.textContent = `
        /* One inline control beside the shop's own sort; its look comes from the shop (see applyNativeLook). */
        #${PRICE_PER_UNIT_INPUT_ID}-row {
            display: inline-flex;
            flex: none;
            align-items: center;
            gap: 8px;
            margin: 0 12px;
            font-family: var(--ppu-font, inherit);
            font-size: var(--ppu-size, 14px);
            font-weight: 400;
            line-height: 1.2;
            color: var(--ppu-color, inherit);
            white-space: nowrap;
            vertical-align: middle;
        }
        #${PRICE_PER_UNIT_INPUT_ID}-row label { display: inline-flex; align-items: center; gap: 6px; margin: 0; font: inherit; color: inherit; text-transform: none; }
        #${PRICE_PER_UNIT_INPUT_ID},
        #${PRICE_PER_UNIT_INPUT_ID}-units button {
            box-sizing: border-box;
            height: var(--ppu-height, 32px);
            margin: 0;
            background: transparent;
            border: 1px solid var(--ppu-line, #ccc);
            border-radius: var(--ppu-radius, 4px);
            color: inherit;
            font: inherit;
        }
        #${PRICE_PER_UNIT_INPUT_ID} { width: 9ch; padding: 0 8px; }
        #${PRICE_PER_UNIT_INPUT_ID}::placeholder { color: inherit; opacity: .45; }
        #${PRICE_PER_UNIT_INPUT_ID}:focus { outline: none; border-color: currentColor; }
        #${PRICE_PER_UNIT_INPUT_ID}-units,
        #${PRICE_PER_UNIT_INPUT_ID}-units > div { display: inline-flex; align-items: center; gap: 4px; }
        #${PRICE_PER_UNIT_INPUT_ID}-units { gap: 8px; }
        #${PRICE_PER_UNIT_INPUT_ID}-units:empty { display: none; }
        #${PRICE_PER_UNIT_INPUT_ID}-units button { min-width: var(--ppu-height, 32px); padding: 0 8px; cursor: pointer; text-box: trim-both cap alphabetic; }
        #${PRICE_PER_UNIT_INPUT_ID}-units button[aria-pressed="true"] { border-color: currentColor; font-weight: 600; }
        #${PRICE_PER_UNIT_INPUT_ID}-units button:focus-visible { outline: 1px solid currentColor; outline-offset: 1px; }
        /* The badge reads as the shop's own small print under the price. */
        [${PRICE_PER_UNIT_BADGE_ATTRIBUTE}]::after {
            content: attr(${PRICE_PER_UNIT_BADGE_ATTRIBUTE});
            display: table;
            margin-top: 2px;
            color: #6f6f6f;
            font-family: inherit;
            font-size: 12px;
            font-weight: 400;
            line-height: 1.3;
            letter-spacing: normal;
            text-decoration: none;
            text-transform: none;
            font-variant-numeric: tabular-nums;
            white-space: nowrap;
        }
        /* Reserved's search tiles have fixed text heights; the badge needs room. */
        [class*="algolia-products-container"] figcaption,
        [class*="algolia-products-container"] figcaption [class*="Wrapper"],
        [class*="algolia-products-container"] figcaption [class*="StyledPriceContainer"] { height: auto !important; }
        /* New Yorker's invisible spacers must stay after the sorted products. */
        [class*="_product-list_"] > [class*="_hidden_"] { order: 100000; }
        #categoryFilters li[${EVA_OPTION_ATTRIBUTE}] label { cursor: pointer; }
        [${EVA_OPTION_ATTRIBUTE}] .radio__button[aria-checked="true"] { background: radial-gradient(circle, currentColor 40%, transparent 45%); }
        /* While our sort is on, the site's own radio must not look selected. */
        [${EVA_SORT_LABEL_ATTRIBUTE}-group] label:not([${EVA_OPTION_ATTRIBUTE}]) .radio__indicator { visibility: hidden; }
        [${EVA_SORT_LABEL_ATTRIBUTE}] { font-size: 0 !important; }
        [${EVA_SORT_LABEL_ATTRIBUTE}]::after { content: attr(${EVA_SORT_LABEL_ATTRIBUTE}); font-size: 14px; line-height: 18px; }
    `;
    document.head.append(style);

    // EVA is a Nuxt app. __vue_app__ appears when hydration starts, and anything inserted then gets
    // taken over by Vue as its own element, so wait for Nuxt to say hydration has finished.
    function isEvaHydrated() {
        const root = [...document.body.children].find((element) => element.__vue_app__);
        return root?.__vue_app__.$nuxt?.isHydrating === false;
    }

    function findEvaFilters() {
        return isEvaHydrated() ? document.querySelector(`[data-testid="m-filter-sidebar"] > :not(#${PRICE_PER_UNIT_INPUT_ID}-row)`) : null;
    }

    // React shops without a filter sidebar: the field goes above the products, after hydration.
    function findHydrated(selector) {
        const area = document.querySelector(selector);
        return area && Object.keys(area).some((key) => key.startsWith('__react')) ? area : null;
    }

    // Where the field goes on each shop: right beside its own sort control, and which control it imitates.
    function findPlacement() {
        const find = (selector) => document.querySelector(selector);
        if (IS_NEWYORKER) {
            const settings = find('[class*="_header-inner-container-desktop_"] > [class*="_settings_"]');
            return settings && { anchor: settings, before: true, look: find('[class*="_desktop_"] [class*="_filter_"]') || settings };
        }
        if (IS_LPP) {
            const searchSort = find(LPP_SEARCH_GRID) && find('[data-testid="sorting"]');
            if (searchSort) return { anchor: searchSort, before: true, look: searchSort.querySelector('.ds-dropdown-text') || searchSort };
            if (!findHydrated('#categoryProducts')) return null;
            const toggle = find('[data-testid="sort-toggle"]');
            if (toggle) {
                // Sinsay: after the sort, styled like the filter pills next to it.
                const group = toggle.closest('[class*="StyledGroupWrapper"] > *');
                return group && { anchor: group, before: false, look: find('[data-testid^="quick-filter-"]') || toggle };
            }
            const filters = find('#categoryFilters');
            return filters && { anchor: filters, before: false, look: filters.querySelector('label') || filters };
        }
        if (IS_LCW) {
            const toggle = findHydrated('.product-list__content-area') && find('.product-list__top-bar .filter-area__toggle-button');
            return toggle && { anchor: toggle, before: true, look: toggle };
        }
        if (IS_BRAIN) {
            const menu = [...document.querySelectorAll('.sort-menu')].find((element) => element.offsetWidth);
            return menu && { anchor: menu, before: true, look: menu.querySelector('.sort-button-prev') || menu };
        }
        if (IS_EVA) {
            const sort = findEvaFilters() && find(EVA_SORT);
            // The sort sits in a fixed-width box; the field goes beside that box, in the toolbar's row.
            const box = sort && (sort.closest('[data-testid="m-filter-controls"] > *') || sort);
            return box && { anchor: box, before: true, look: sort.querySelector('[data-part="control"]') || sort };
        }
        // Same rule as Rozetka - Only in stock: never insert DOM before Angular hydrates the page.
        const select = find('select#sort');
        if (!select || select.closest('[ngh]')) return null;
        return { anchor: select.closest('.settings-item') || select.parentElement, before: true, look: select };
    }

    // Copies the shop's font, colour, border and height from the control the field sits next to.
    function applyNativeLook(row, look) {
        const style = getComputedStyle(look);
        const hasBorder = parseFloat(style.borderTopWidth) > 0;
        const height = Math.min(40, Math.max(28, look.offsetHeight || 0));
        const text = [
            `--ppu-font: ${style.fontFamily}`,
            `--ppu-size: ${style.fontSize}`,
            `--ppu-color: ${style.color}`,
            `--ppu-line: ${hasBorder ? style.borderTopColor : 'color-mix(in srgb, currentColor 30%, transparent)'}`,
            `--ppu-radius: ${parseFloat(style.borderTopLeftRadius) > 0 ? style.borderTopLeftRadius : '4px'}`,
            `--ppu-height: ${height}px`,
        ].join('; ');
        if (row.getAttribute('style') !== text) row.setAttribute('style', text);
    }

    function createPricePerUnitRow() {
        const row = document.createElement('div');
        row.id = `${PRICE_PER_UNIT_INPUT_ID}-row`;
        // New Yorker's header is one big button; clicks in the field must not reach it.
        row.addEventListener('click', (event) => event.stopPropagation());
        const unitLabel = document.createElement('label');
        unitLabel.textContent = texts().pricePer;
        const input = document.createElement('input');
        input.id = PRICE_PER_UNIT_INPUT_ID;
        input.type = 'search';
        input.placeholder = texts().placeholder;
        input.autocomplete = 'off';
        input.spellcheck = false;
        input.value = typedUnit;
        input.addEventListener('input', () => saveTypedUnit(input.value));
        unitLabel.append(input);
        const suggestions = document.createElement('div');
        suggestions.id = `${PRICE_PER_UNIT_INPUT_ID}-units`;
        suggestions.addEventListener('click', (event) => {
            const unit = event.target.closest('button')?.value;
            if (!unit) return;
            input.value = unit;
            saveTypedUnit(unit);
        });
        row.append(unitLabel, suggestions);
        return row;
    }

    function mountPricePerUnitInput() {
        const placement = findPlacement();
        if (!placement) return;
        const row = document.getElementById(`${PRICE_PER_UNIT_INPUT_ID}-row`) || createPricePerUnitRow();
        const { anchor, before, look } = placement;
        // Move only when out of place (Reserved's search opens over the page); every move wakes the observer.
        const neighbour = before ? anchor.previousElementSibling : anchor.nextElementSibling;
        if (neighbour !== row) {
            if (before) anchor.before(row);
            else anchor.after(row);
        }
        applyNativeLook(row, look);
    }

    const detailsById = new Map();
    let detailsRequestIsPending = false;

    async function fetchDetails(ids) {
        if (detailsRequestIsPending || !ids.length) return;
        detailsRequestIsPending = true;
        const batch = ids.slice(0, 60); // the API rejects large batches
        try {
            const response = await fetch('https://common-api.rozetka.com.ua/v1/api/product/details'
                + `?country=UA&lang=${location.pathname.startsWith('/ua/') ? 'ua' : 'ru'}&platform=desktop&ids=${batch}`);
            if (!response.ok) throw new Error(`HTTP ${response.status}`);
            const { data } = await response.json();
            // null marks ids the API does not return, so they are not asked for again.
            for (const id of batch) detailsById.set(id, null);
            for (const product of data) detailsById.set(String(product.id), product);
            detailsRequestIsPending = false;
            refreshPricePerUnit();
        } catch (error) {
            console.warn('Price Per Unit: product details failed', error);
            setTimeout(() => { detailsRequestIsPending = false; refreshPricePerUnit(); }, 15000);
        }
    }

    const MAX_LOADED_CELLS = IS_EVA || IS_BRAIN ? 2000 : 1200;
    let lastUserActionTime = 0;
    let urlAtLastUserAction = '';
    let pageRequest = null;

    // Same rule as Only in stock: "show more" is a router navigation and would cancel the user's own.
    for (const eventType of ['pointerdown', 'keydown', 'change']) {
        document.addEventListener(eventType, (event) => {
            if (!event.isTrusted || event.target.id === 'sort' || event.target.id === PRICE_PER_UNIT_INPUT_ID
                || event.target.closest?.(`[${EVA_OPTION_ATTRIBUTE}]`)) return;
            lastUserActionTime = Date.now();
            urlAtLastUserAction = location.href;
        }, true);
    }

    // Sorting must see every page, so it presses Rozetka's own "show more" until none is left.
    function loadNextPage() {
        // Only in stock already loads all pages when it is on; two clickers would append a page twice.
        if (document.querySelector('#rz-only-in-stock[aria-pressed="true"]')) return;
        const total = document.querySelectorAll(CELL_SELECTOR).length;
        if (pageRequest) {
            // Brain appends products without changing the URL.
            const isDone = total > pageRequest.total && (IS_BRAIN || location.href !== pageRequest.url);
            if (!isDone && Date.now() - pageRequest.time < 15000) return;
            pageRequest = null;
        }
        const more = SHOW_MORE_SELECTOR && document.querySelector(SHOW_MORE_SELECTOR);
        const isLastBrainPage = IS_BRAIN && Number(more?.dataset.page) >= Number(more?.dataset.pagescount);
        if (!more || more.disabled || isLastBrainPage || total >= MAX_LOADED_CELLS) return;
        const quietMs = location.href === urlAtLastUserAction ? 10000 : 2000;
        const waitMs = lastUserActionTime + quietMs - Date.now();
        if (waitMs > 0) {
            setTimeout(refreshPricePerUnit, waitMs);
            return;
        }
        pageRequest = { total, url: location.href, time: Date.now() };
        more.click();
    }

    // Loading only goes forward, so a listing opened on page N has to restart from page 1.
    function goToFirstPage() {
        const url = new URL(location.href);
        url.searchParams.delete('p');
        const firstPageUrl = IS_EVA ? url.href : location.href.replace(/([/;])page=\d+[;/]/, '$1');
        if (firstPageUrl !== location.href) location.replace(firstPageUrl);
    }

    // Sorting lives in Rozetka's own sort menu as one extra option.
    function mountSortOption() {
        if (IS_NEWYORKER) {
            mountNewYorkerSortOption();
            return;
        }
        if (IS_LPP) {
            mountLppSortList();
            mountLppSearchSortOption();
            mountSinsaySortOption();
            return;
        }
        if (IS_LCW) {
            mountLcwSortOption();
            return;
        }
        if (IS_BRAIN) {
            mountBrainSortOption();
            return;
        }
        if (IS_EVA) {
            mountEvaSortOption();
            return;
        }
        const select = document.querySelector('select#sort');
        // Same hydration rule as the unit field.
        if (!select || select.closest('[ngh]') || !document.getElementById(PRICE_PER_UNIT_INPUT_ID)) return;
        let option = select.querySelector(`option[value="${SORT_OPTION_VALUE}"]`);
        if (!typedUnit.trim()) {
            if (option) {
                if (option.selected) select.value = select.querySelector('option[selected]')?.value || 'rank';
                option.remove();
            }
            return;
        }
        if (!option) {
            option = new Option('', SORT_OPTION_VALUE);
            select.append(option);
        }
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        if (option.textContent !== label) option.textContent = label;
        if (sortIsOn && select.value !== SORT_OPTION_VALUE) select.value = SORT_OPTION_VALUE;
    }

    // Sinsay's sort dropdown is a list of rows that exists only while open; ours is one more row.
    function mountSinsaySortOption() {
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        const current = document.querySelector('[data-testid="sort-toggle"] label');
        if (current) {
            if (sortIsOn && typedUnit.trim()) {
                if (current.getAttribute(EVA_SORT_LABEL_ATTRIBUTE) !== label) current.setAttribute(EVA_SORT_LABEL_ATTRIBUTE, label);
            } else if (current.hasAttribute(EVA_SORT_LABEL_ATTRIBUTE)) {
                current.removeAttribute(EVA_SORT_LABEL_ATTRIBUTE);
            }
        }
        const nativeRow = document.querySelector('[data-testid^="sort-option-"][data-checked="false"]');
        const list = nativeRow?.parentElement;
        if (!list || !typedUnit.trim()) return;
        let option = list.querySelector(`[${EVA_OPTION_ATTRIBUTE}]`);
        if (!option) {
            option = document.createElement('div');
            option.className = nativeRow.className;
            option.setAttribute(EVA_OPTION_ATTRIBUTE, '');
            const text = document.createElement('span');
            text.className = nativeRow.querySelector('span')?.className || '';
            option.append(text);
            list.append(option);
        }
        const text = sortIsOn ? `✓ ${label}` : label;
        if (option.firstChild.textContent !== text) option.firstChild.textContent = text;
    }

    // Reserved and Cropp sort with a list of radios; ours is one more row.
    function mountLppSortList() {
        const list = document.querySelector('#categoryFilters ul.sortBy');
        const nativeRow = list?.querySelector('li');
        if (!nativeRow || !typedUnit.trim()) return;
        let option = list.querySelector(`[${EVA_OPTION_ATTRIBUTE}]`);
        if (!option) {
            option = document.createElement('li');
            option.className = nativeRow.className;
            option.setAttribute(EVA_OPTION_ATTRIBUTE, '');
            const text = document.createElement('label');
            text.className = nativeRow.querySelector('label')?.className || '';
            option.append(text);
            list.prepend(option);
        }
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        const text = sortIsOn ? `✓ ${label}` : label;
        if (option.firstChild.textContent !== text) option.firstChild.textContent = text;
    }

    function mountLppSearchSortOption() {
        const list = document.querySelector('[data-testid="sorting"] ul');
        const nativeRow = list?.querySelector('li');
        if (!nativeRow || !typedUnit.trim()) return;
        let option = list.querySelector(`[${EVA_OPTION_ATTRIBUTE}]`);
        if (!option) {
            option = document.createElement('li');
            option.className = nativeRow.classList[0];
            option.setAttribute(EVA_OPTION_ATTRIBUTE, '');
            const text = document.createElement('span');
            text.className = nativeRow.querySelector('span')?.className || '';
            option.append(text);
            list.append(option);
        }
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        const text = sortIsOn ? `✓ ${label}` : label;
        if (option.firstChild.textContent !== text) option.firstChild.textContent = text;
    }

    // Search results load more only when their grid is scrolled to the end; sorting needs all of them.
    let searchLoadedFor = '';
    let searchLoadTimer = 0;

    function loadAllSearchResults() {
        const grid = document.querySelector(LPP_SEARCH_GRID);
        if (!grid || searchLoadTimer || searchLoadedFor === location.search) return;
        let lastCount = 0;
        let idleTicks = 0;
        let atEnd = false;
        searchLoadTimer = setInterval(() => {
            const count = grid.querySelectorAll(':scope > div').length;
            idleTicks = count === lastCount ? idleTicks + 1 : 0;
            lastCount = count;
            // About ten quiet seconds mean there is nothing more to load.
            const isDone = idleTicks >= 8;
            if (isDone || !sortIsOn || !grid.isConnected) {
                clearInterval(searchLoadTimer);
                searchLoadTimer = 0;
                if (isDone) searchLoadedFor = location.search;
                grid.scrollTop = 0;
                updatePricePerUnitBadges();
                return;
            }
            // Step back and forth: only a real movement raises the scroll event that loads more.
            atEnd = !atEnd;
            grid.scrollTop = atEnd ? grid.scrollHeight : grid.scrollHeight - grid.clientHeight - 300;
        }, 700);
    }

    // New Yorker has no sorting at all; ours is one more entry among its quick filters.
    function mountNewYorkerSortOption() {
        const list = document.querySelector('[class*="_custom-filters_"]');
        if (!list || !list.firstElementChild) return;
        let option = list.querySelector(`[${EVA_OPTION_ATTRIBUTE}]`);
        if (!typedUnit.trim()) {
            option?.remove();
            return;
        }
        if (!option) {
            option = document.createElement('div');
            option.className = list.firstElementChild.className;
            option.setAttribute(EVA_OPTION_ATTRIBUTE, '');
            option.append(document.createElement('a'));
            list.append(option);
        }
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        const text = sortIsOn ? `✓ ${label}` : label;
        if (option.firstChild.textContent !== text) option.firstChild.textContent = text;
    }

    if (IS_NEWYORKER) {
        document.addEventListener('click', (event) => {
            if (!event.target.closest?.(`[${EVA_OPTION_ATTRIBUTE}]`)) return;
            event.stopImmediatePropagation();
            saveSortIsOn(!sortIsOn);
        }, true);
    }

    if (IS_LPP) {
        document.addEventListener('click', (event) => {
            if (event.target.closest?.(`[${EVA_OPTION_ATTRIBUTE}]`)) {
                event.stopImmediatePropagation();
                saveSortIsOn(true);
                document.querySelector('[data-testid="sort-toggle"]')?.click();
            } else if (event.target.closest?.('[data-testid^="sort-option-"], #categoryFilters ul.sortBy li, [data-testid="sorting"] li')) {
                saveSortIsOn(false);
            }
        }, true);
    }

    // LC Waikiki sorts with radio buttons inside its filter drawer; ours is one more of them.
    function mountLcwSortOption() {
        const group = document.querySelector('[role="dialog"] button[value="PriceASC"]')?.closest('[role="radiogroup"]');
        if (!group) return;
        let option = group.querySelector(`[${EVA_OPTION_ATTRIBUTE}]`);
        if (!typedUnit.trim()) {
            option?.remove();
            group.removeAttribute(EVA_SORT_LABEL_ATTRIBUTE + '-group');
            return;
        }
        if (!option) {
            option = document.createElement('label');
            option.setAttribute(EVA_OPTION_ATTRIBUTE, '');
            const circle = document.createElement('button');
            circle.type = 'button';
            circle.className = 'radio__button';
            circle.setAttribute('role', 'radio');
            const text = document.createElement('span');
            text.className = 'radio__label';
            option.append(circle, text);
            group.append(option);
        }
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        if (option.lastChild.textContent !== label) option.lastChild.textContent = label;
        const className = sortIsOn ? 'radio is-checked' : 'radio';
        if (option.className !== className) option.className = className;
        option.firstChild.setAttribute('aria-checked', String(sortIsOn));
        group.toggleAttribute(EVA_SORT_LABEL_ATTRIBUTE + '-group', sortIsOn);
    }

    if (IS_LCW) {
        document.addEventListener('click', (event) => {
            const row = event.target.closest?.('[role="dialog"] label');
            if (!row?.closest('[role="radiogroup"]')?.querySelector('button[value="PriceASC"]')) return;
            const isOurs = row.hasAttribute(EVA_OPTION_ATTRIBUTE);
            if (isOurs) {
                event.preventDefault();
                event.stopImmediatePropagation();
            }
            saveSortIsOn(isOurs);
        }, true);
    }

    // Brain's sort menu is a list of rows; ours is one more row.
    function mountBrainSortOption() {
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        for (const menu of document.querySelectorAll('.sort-menu')) {
            const list = menu.querySelector('.sort-buttons-list');
            const current = menu.querySelector('.sort-button-prev-text');
            if (!list || !current) continue;
            let option = list.querySelector(`[${EVA_OPTION_ATTRIBUTE}]`);
            if (!typedUnit.trim()) option?.remove();
            else {
                if (!option) {
                    option = document.createElement('li');
                    option.className = 'sort-btn';
                    option.setAttribute(EVA_OPTION_ATTRIBUTE, '');
                    option.append(document.createElement('span'));
                    list.append(option);
                }
                if (option.firstChild.textContent !== label) option.firstChild.textContent = label;
            }
            if (sortIsOn && typedUnit.trim()) {
                if (current.getAttribute(EVA_SORT_LABEL_ATTRIBUTE) !== label) current.setAttribute(EVA_SORT_LABEL_ATTRIBUTE, label);
            } else if (current.hasAttribute(EVA_SORT_LABEL_ATTRIBUTE)) {
                current.removeAttribute(EVA_SORT_LABEL_ATTRIBUTE);
            }
        }
    }

    if (IS_BRAIN) {
        // Capture runs before the site's handler, which would navigate to our missing link.
        document.addEventListener('click', (event) => {
            const row = event.target.closest?.('.sort-btn');
            if (!row) return;
            const isOurs = row.hasAttribute(EVA_OPTION_ATTRIBUTE);
            if (isOurs) event.stopImmediatePropagation();
            saveSortIsOn(isOurs);
            if (isOurs) goToFirstPage();
        }, true);
    }

    // EVA's sort menu is its own listbox, so the extra option is one more row in it.
    function mountEvaSortOption() {
        const trigger = document.querySelector(`${EVA_SORT} [data-part="trigger"]`);
        const valueText = trigger?.querySelector('[data-part="value-text"]');
        if (!valueText || !findEvaFilters()) return;
        const label = `${texts().cheapestPer} ${typedUnit.trim()}`;
        // A CSS label, because Vue owns the text node.
        if (sortIsOn && typedUnit.trim()) {
            if (valueText.getAttribute(EVA_SORT_LABEL_ATTRIBUTE) !== label) valueText.setAttribute(EVA_SORT_LABEL_ATTRIBUTE, label);
        } else if (valueText.hasAttribute(EVA_SORT_LABEL_ATTRIBUTE)) {
            valueText.removeAttribute(EVA_SORT_LABEL_ATTRIBUTE);
        }
        const list = document.getElementById(trigger.getAttribute('aria-controls'));
        if (!list || !typedUnit.trim()) return;
        const existing = list.querySelector(`[${EVA_OPTION_ATTRIBUTE}]`);
        if (existing) {
            const text = existing.querySelector('[data-part="item-text"]') || existing;
            if (text.textContent !== label) text.textContent = label;
            return;
        }
        const option = document.createElement('div');
        option.className = 'eva-list-item _interactive';
        option.setAttribute('role', 'option');
        option.setAttribute(EVA_OPTION_ATTRIBUTE, '');
        option.tabIndex = 0;
        // Borrow the padding and font of EVA's own rows.
        const body = list.querySelector('.eva-list-item-body')?.cloneNode(true);
        if (body) option.append(body);
        (body?.querySelector('[data-part="item-text"]') || option).textContent = label;
        const choose = () => {
            saveSortIsOn(true);
            trigger.click();
            goToFirstPage();
        };
        option.addEventListener('click', choose);
        option.addEventListener('keydown', (event) => { if (event.key === 'Enter') choose(); });
        list.append(option);
    }

    if (IS_EVA) {
        // Picking any of EVA's own sorts, including the current one, turns ours off.
        document.addEventListener('click', (event) => {
            if (event.target.closest?.('[data-part="item"][data-value*=":"]')) saveSortIsOn(false);
        }, true);
    }

    // Capture on document runs before Angular's listener, which must not navigate to our unknown sort value.
    document.addEventListener('change', (event) => {
        if (event.target.id !== 'sort') return;
        const isOurs = event.target.value === SORT_OPTION_VALUE;
        if (isOurs) event.stopImmediatePropagation();
        saveSortIsOn(isOurs);
        if (isOurs) goToFirstPage();
    }, true);

    function readPrice(element) {
        return Number(element.textContent.replace(/\D/g, ''));
    }

    function readEvaProducts() {
        return [...document.querySelectorAll(CELL_SELECTOR)].flatMap((cell) => {
            const priceElement = cell.querySelector('[data-testid="product-final-price"]')
                || cell.querySelector('[data-testid="product-price"]');
            if (!priceElement) return [];
            // Variant cards keep the size in the selected swatch; the title wins when it names one.
            const name = cell.querySelector('[data-testid="product-name"]')?.textContent || '';
            const title = `${name} ${cell.querySelector('.eva-swatch-item._selected')?.textContent.trim() || ''}`;
            return [{ cell, priceElement, title, price: readPrice(priceElement) }];
        });
    }

    function readBrainProducts() {
        return [...document.querySelectorAll(CELL_SELECTOR)].flatMap((cell) => {
            // The card holds two price blocks and shows one of them, depending on the layout.
            const prices = [...cell.querySelectorAll('.br-pp-price')];
            const priceElement = prices.find((element) => element.offsetWidth) || prices[0];
            if (!priceElement) return [];
            for (const other of prices) {
                if (other !== priceElement) other.removeAttribute(PRICE_PER_UNIT_BADGE_ATTRIBUTE);
            }
            const title = cell.querySelector('.br-pp-desc a')?.textContent.trim() || '';
            return [{ cell, priceElement, title, price: readPrice(priceElement.querySelector('span') || priceElement) }];
        });
    }

    function readLcwProducts() {
        return [...document.querySelectorAll(CELL_SELECTOR)].flatMap((cell) => {
            // The price in the cart is what is paid; without a discount there is only the current price.
            const priceElement = cell.querySelector('.price-in-cart') || cell.querySelector('.current-price');
            if (!priceElement) return [];
            const name = cell.querySelector('.product-description')?.textContent || '';
            const size = findPackSize(name, cell.querySelector('a[href]')?.getAttribute('href') || '');
            return [{ cell, priceElement, title: `${size} шт ${size} пар`, price: parseDecimalPrice(priceElement.textContent) }];
        });
    }

    function readSinsayProducts() {
        return [...document.querySelectorAll(CELL_SELECTOR)].flatMap((cell) => {
            // Banners are articles too; they have no price.
            const priceElement = cell.querySelector('[data-testid="product-price"], [class*="StyledFinalPriceText"]');
            const link = cell.querySelector('[data-testid="product-name"], h3 a');
            if (!priceElement || !link) return [];
            const size = findPackSize(link.textContent, link.getAttribute('href') || '');
            return [{ cell, priceElement, title: `${size} шт ${size} пар`, price: parseDecimalPrice(priceElement.textContent) }];
        });
    }

    // New Yorker tiles don't name the pack size; its product API does (sales_unit).
    const newYorkerPackSizes = new Map();
    const newYorkerQueries = new Set();

    async function loadNewYorkerPackSizes(queryUrl) {
        const url = new URL(queryUrl);
        url.searchParams.set('limit', '100');
        let total = 1;
        try {
            for (let offset = 0; offset < Math.min(total, 2000); offset += 100) {
                url.searchParams.set('offset', String(offset));
                const response = await fetch(url.href);
                if (!response.ok) throw new Error(`HTTP ${response.status}`);
                const data = await response.json();
                total = data.totalCount;
                for (const item of data.items) {
                    for (const id of [item.id, ...(item.variants || []).map((variant) => variant.product_id)]) {
                        newYorkerPackSizes.set(id, item.sales_unit || 1);
                    }
                }
            }
        } catch (error) {
            console.warn('[Price per unit] New Yorker pack sizes failed', error);
        }
        updatePricePerUnitBadges();
    }

    if (IS_NEWYORKER) {
        // The page's own listing request carries the current filters; repeat it.
        new PerformanceObserver((list) => {
            for (const { name } of list.getEntries()) {
                if (!name.includes('/csp/products/public/query?') || !name.includes('limit=30')) continue;
                const key = new URL(name);
                key.searchParams.delete('offset');
                if (newYorkerQueries.has(key.href)) continue;
                newYorkerQueries.add(key.href);
                loadNewYorkerPackSizes(name);
            }
        }).observe({ type: 'resource', buffered: true });
    }

    function readNewYorkerProducts() {
        return [...document.querySelectorAll(CELL_SELECTOR)].flatMap((cell) => {
            // The last price is the one paid: a sale shows the old one first.
            const priceElement = [...cell.querySelectorAll('[class*="_price-container_"] span')].pop();
            const size = newYorkerPackSizes.get(cell.getAttribute('href')?.match(/\/detail\/([^/?]+)/)?.[1]);
            if (!priceElement || !size) return [];
            const price = Number(priceElement.textContent.replace(/[^\d.]/g, ''));
            return [{ cell, priceElement, title: `${size} шт ${size} пар`, price }];
        });
    }

    function readProducts(idsWithoutDetails) {
        if (IS_NEWYORKER) return readNewYorkerProducts();
        if (IS_LPP) return readSinsayProducts();
        if (IS_LCW) return readLcwProducts();
        if (IS_BRAIN) return readBrainProducts();
        return IS_EVA ? readEvaProducts() : readRozetkaProducts(idsWithoutDetails);
    }

    function readRozetkaProducts(idsWithoutDetails) {
        const products = [];
        for (const tile of document.querySelectorAll(`rz-product-tile, ${CELL_SELECTOR}`)) {
            const cell = tile.closest(CELL_SELECTOR);
            // Rendered cells are handled once, through their product tile.
            if (tile === cell && cell.querySelector('rz-product-tile .price')) continue;
            const priceElement = tile.querySelector('.price');
            const id = cell?.querySelector('.g-id')?.textContent.trim();
            // Rozetka renders only tiles near the screen; the rest are ranked from its product API.
            const details = priceElement ? null : detailsById.get(id);
            if (priceElement) {
                const title = tile.querySelector('a.tile-title')?.textContent || '';
                products.push({ cell, priceElement, title, price: readPrice(priceElement) });
            } else if (details) {
                products.push({ cell, title: details.title, price: details.price });
            } else if (id && !detailsById.has(id)) {
                idsWithoutDetails.push(id);
            }
        }
        return products;
    }

    // Writes only an attribute on the price (shown via CSS ::after): extra child nodes would break Angular hydration.
    function updatePricePerUnitBadges() {
        const pricedCells = [];
        const idsWithoutDetails = [];
        const titles = [];
        for (const { cell, priceElement, title, price } of readProducts(idsWithoutDetails)) {
            titles.push(title);
            const quantity = typedUnit.trim() ? findQuantityInTitleForTypedUnit(title, typedUnit) : null;
            if (cell && quantity && price) pricedCells.push({ cell, unitPrice: price / quantity });
            if (!priceElement) continue;
            const badge = quantity && price
                ? `${formatNumberForBadge(price / quantity)} ₴/${typedUnit.trim()} · ${formatNumberForBadge(quantity)} ${typedUnit.trim()}`
                : '';
            if (badge) {
                if (priceElement.getAttribute(PRICE_PER_UNIT_BADGE_ATTRIBUTE) !== badge) {
                    priceElement.setAttribute(PRICE_PER_UNIT_BADGE_ATTRIBUTE, badge);
                }
            } else if (priceElement.hasAttribute(PRICE_PER_UNIT_BADGE_ATTRIBUTE)) {
                priceElement.removeAttribute(PRICE_PER_UNIT_BADGE_ATTRIBUTE);
            }
        }
        if (!sortIsOn) searchLoadedFor = '';
        sortCellsByUnitPrice(pricedCells);
        showDetectedUnits(titles);
        mountSortOption();
        if (sortIsOn && typedUnit.trim()) {
            if (IS_LPP) loadAllSearchResults();
            fetchDetails(idsWithoutDetails);
            loadNextPage();
        }
    }

    let detectedTitlesKey = '';
    let detectedUnits = [];

    function showDetectedUnits(titles) {
        const container = document.getElementById(`${PRICE_PER_UNIT_INPUT_ID}-units`);
        if (!container) return;
        const titlesKey = `${location.pathname} ${titles.length} ${titles[0]}`;
        if (titlesKey !== detectedTitlesKey) {
            detectedTitlesKey = titlesKey;
            detectedUnits = detectUnits(titles);
        }
        // Rebuild only on change: every rewrite would wake the MutationObserver again.
        const signature = `${detectedUnits.map(({ scales }) => scales.join()).join(';')}|${typedUnit.trim()}`;
        if (container.dataset.signature === signature) return;
        container.dataset.signature = signature;
        // One line of buttons per kind of quantity.
        container.replaceChildren(...detectedUnits.map(({ scales }) => {
            const group = document.createElement('div');
            group.append(...scales.map((unit) => {
                const button = document.createElement('button');
                button.type = 'button';
                button.value = unit;
                button.textContent = unit;
                button.setAttribute('aria-pressed', String(unit === typedUnit.trim()));
                return button;
            }));
            return group;
        }));
    }

    // Reorders with CSS `order` only, so Angular keeps owning the DOM. Cells without a unit price go last.
    // shortcut: ranks at most MAX_LOADED_CELLS products.
    function sortCellsByUnitPrice(pricedCells) {
        // Search loads the next batch when its last tile in page order comes into view, so sort only afterwards.
        const isSorting = sortIsOn && pricedCells.length > 0 && !searchLoadTimer;
        const ranks = new Map(pricedCells
            .sort((a, b) => a.unitPrice - b.unitPrice)
            .map(({ cell }, index) => [cell, index + 1]));
        for (const cell of document.querySelectorAll(CELL_SELECTOR)) {
            const order = isSorting ? String(ranks.get(cell) ?? ranks.size + 1) : '';
            if (cell.style.order !== order) cell.style.order = order;
        }
    }

    function relabelPricePerUnitInput() {
        const label = document.querySelector(`#${PRICE_PER_UNIT_INPUT_ID}-row label`);
        // The first child is the text node before the input; write only on change.
        if (label && label.firstChild.nodeValue !== texts().pricePer) label.firstChild.nodeValue = texts().pricePer;
    }

    function refreshPricePerUnit() {
        if (readStorageKeyForCurrentCategory() !== storageKeyForCurrentCategory) loadTypedUnitForCurrentCategory();
        mountPricePerUnitInput();
        relabelPricePerUnitInput();
        updatePricePerUnitBadges();
    }

    loadTypedUnitForCurrentCategory();
    if (sortIsOn && typedUnit.trim()) goToFirstPage();
    refreshPricePerUnit();
    // Hydration can finish without touching the DOM, which the observer below would never see.
    if (IS_EVA && !isEvaHydrated()) {
        const hydrationTimer = setInterval(() => {
            if (!isEvaHydrated()) return;
            clearInterval(hydrationTimer);
            refreshPricePerUnit();
        }, 300);
    }
    let refreshIsPending = false;
    new MutationObserver((changes) => {
        if (!changes.some((change) => change.type === 'childList' || change.attributeName === 'ngh')) return;
        if (refreshIsPending) return;
        refreshIsPending = true;
        requestAnimationFrame(() => {
            refreshIsPending = false;
            refreshPricePerUnit();
        });
    }).observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['ngh'] });
})();
