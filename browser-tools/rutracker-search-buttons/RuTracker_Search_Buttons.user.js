// ==UserScript==
// @name         RuTracker Search Buttons
// @namespace    https://github.com/karpuzikov/userscripts
// @version      1.2.0
// @description  Quick buttons under the search bar: format tags append and search, "+" resolution tags only append
// @match        https://rutracker.org/forum/*
// @match        https://rutracker.net/forum/*
// @match        https://rutracker.nl/forum/*
// @homepageURL  https://github.com/karpuzikov/userscripts/tree/main/browser-tools/rutracker-search-buttons
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rutracker-search-buttons/RuTracker_Search_Buttons.user.js
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rutracker-search-buttons/RuTracker_Search_Buttons.user.js
// @grant        none
// ==/UserScript==

(function () {
    'use strict';

    const ROWS = [
        ['Audio', ['lossless cue', 'lossless', 'web aac', 'mp3']],
        ['Video', ['+720p', '+1080p', '+2160p', 'Blu-ray disc', 'BDRemux', 'BDRip', 'DVD', 'WEB-DL']],
    ];
    const SEARCH_TAGS = ROWS.flatMap(([, tags]) => tags).filter(t => !t.startsWith('+'));
    // Longest first, so "lossless cue" is stripped before "lossless".
    const OLD_TAG = new RegExp('(^|\\s+)(' + [...SEARCH_TAGS].sort((a, b) => b.length - a.length)
        .map(t => t.replace(/[-]/g, '\\-')).join('|') + ')\\s*$', 'i');
    const RESOLUTION = /(^|\s)(720p|1080p|2160p)(?=\s|$)/i;

    const header = document.getElementById('search-text');
    const page = document.getElementById('title-search');

    function addButtons(anchor, input, submit, fallback) {
        if (!anchor || !input || !submit) return;
        const box = document.createElement('div');
        box.className = 'med';
        box.style.marginTop = '3px';
        for (const [label, tags] of ROWS) {
            const row = document.createElement('div');
            row.append(label + ': ');
            const list = document.createElement('ul');
            list.className = 'inlined middot-separated med';
            list.style.display = 'inline';
            for (const tag of tags) {
                const item = document.createElement('li');
                item.className = 'a-like';
                item.textContent = tag;
                item.addEventListener('click', () => {
                    const query = (input.value.trim() || fallback?.value.trim() || '');
                    if (tag.startsWith('+')) {
                        // Only add text; one resolution at a time.
                        const res = tag.slice(1);
                        input.value = RESOLUTION.test(query)
                            ? query.replace(RESOLUTION, '$1' + res)
                            : (query + ' ' + res).trim();
                        input.focus();
                        return;
                    }
                    // A tag left over from the previous search is replaced, not stacked.
                    input.value = (query.replace(OLD_TAG, '').trim() + ' ' + tag).trim();
                    submit.click();
                });
                list.append(item);
            }
            row.append(list);
            box.append(row);
        }
        anchor.after(box);
    }

    // Header search, on every page. After a search it is empty, so reuse the tracker field.
    addButtons(header?.form, header, document.getElementById('search-submit'), page);
    // "Title" field on the tracker page.
    addButtons(page?.closest('p'), page, document.getElementById('tr-submit-btn'));
})();
