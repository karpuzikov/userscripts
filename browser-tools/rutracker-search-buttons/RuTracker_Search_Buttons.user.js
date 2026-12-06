// ==UserScript==
// @name         RuTracker Search Buttons
// @namespace    https://github.com/karpuzikov/userscripts
// @version      1.0.0
// @description  Quick buttons under the search bar that append a format tag to the query and search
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

    const TAGS = ['lossless cue', 'lossless', 'bdrip', 'dvd', 'dvd5', 'dvd9', 'web aac', 'mp3'];
    // Longest first, so "lossless cue" is stripped before "lossless".
    const OLD_TAG = new RegExp(
        '(^|\\s+)(' + [...TAGS].sort((a, b) => b.length - a.length).join('|') + ')\\s*$', 'i');

    const header = document.getElementById('search-text');
    const page = document.getElementById('title-search');

    function addButtons(anchor, input, submit, fallback) {
        if (!anchor || !input || !submit) return;
        const list = document.createElement('ul');
        list.className = 'inlined middot-separated med';
        list.style.marginTop = '3px';
        for (const tag of TAGS) {
            const item = document.createElement('li');
            item.className = 'a-like';
            item.textContent = tag;
            item.addEventListener('click', () => {
                // A tag left over from the previous search is replaced, not stacked.
                const query = (input.value.trim() || fallback?.value.trim() || '')
                    .replace(OLD_TAG, '').trim();
                input.value = (query + ' ' + tag).trim();
                submit.click();
            });
            list.append(item);
        }
        anchor.after(list);
    }

    // Header search, on every page. After a search it is empty, so reuse the tracker field.
    addButtons(header?.form, header, document.getElementById('search-submit'), page);
    // "Title" field on the tracker page.
    addButtons(page?.closest('p'), page, document.getElementById('tr-submit-btn'));
})();
