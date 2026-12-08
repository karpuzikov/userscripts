// ==UserScript==
// @name         Discogs - Full Size Image
// @namespace    https://github.com/karpuzikov/userscripts
// @version      0.3.0
// @description  Adds a "Full size" link next to "More images" and a "Full size" button in the Discogs image gallery, using the Discogs API (personal token) to get the largest image.
// @match        https://www.discogs.com/*
// @run-at       document-idle
// @grant        GM_xmlhttpRequest
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_registerMenuCommand
// @connect      api.discogs.com
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/discogs-full-size-image/Discogs_Full_Size_Image.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/discogs-full-size-image/Discogs_Full_Size_Image.user.js
// ==/UserScript==

(() => {
    'use strict';

    // Discogs images are signed imgproxy URLs; the page itself only publishes up to 600px.
    // The API (personal token) returns its own signed URLs, so we take the largest per source image.
    const LINK = 'kfsi-link';
    const best = new Map(); // base64 source key -> { url, score }
    let needToken = false;

    function parse(url) {
        let path;
        try { path = new URL(url).pathname; } catch { return null; }
        if (!/i\.discogs\.com$/.test(new URL(url).hostname)) return null;
        const segs = path.split('/').filter(Boolean).slice(1);
        const src = segs.filter((s) => !s.includes(':')).join('').replace(/\.\w+$/, '');
        if (!src) return null;
        let w = 0, h = 0;
        for (const o of segs.filter((s) => s.includes(':'))) {
            const [k, v] = o.split(':');
            if (k === 'w' || k === 'width') w = +v || 0;
            if (k === 'h' || k === 'height') h = +v || 0;
        }
        return { src, score: (w || h) ? (w || h) * (h || w) : Number.MAX_SAFE_INTEGER };
    }

    function add(url, score) {
        const p = parse(url);
        if (!p) return;
        if (score) p.score = Math.max(p.score, score);
        const cur = best.get(p.src);
        if (!cur || p.score > cur.score) best.set(p.src, { url, score: p.score });
    }

    function apiPath() {
        const m = location.pathname.match(/^\/(?:[a-z]{2}\/)?(release|master)\/(\d+)/);
        return m && `${m[1]}s/${m[2]}`;
    }

    function load() {
        const path = apiPath();
        if (!path) return;
        const token = GM_getValue('token', '');
        if (!token) { needToken = true; schedule(); return; }
        const cacheKey = 'kfsi:' + path;
        const cached = sessionStorage.getItem(cacheKey);
        if (cached) { use(JSON.parse(cached)); return; }
        GM_xmlhttpRequest({
            method: 'GET',
            url: `https://api.discogs.com/${path}`,
            headers: { Authorization: `Discogs token=${token}`, Accept: 'application/json' },
            onload: (r) => {
                if (r.status === 401 || r.status === 403) { needToken = true; schedule(); return; }
                if (r.status !== 200) return;
                const imgs = (JSON.parse(r.responseText).images || []).map((i) => ({ uri: i.uri, w: i.width, h: i.height }));
                sessionStorage.setItem(cacheKey, JSON.stringify(imgs));
                use(imgs);
            },
        });
    }

    function use(imgs) {
        needToken = false;
        for (const i of imgs) if (i.uri) add(i.uri);
        schedule();
    }

    function askToken() {
        const t = prompt('Discogs personal access token (discogs.com/settings/developers):', GM_getValue('token', ''));
        if (t === null) return;
        GM_setValue('token', t.trim());
        for (const k of Object.keys(sessionStorage)) if (k.startsWith('kfsi:')) sessionStorage.removeItem(k);
        load();
    }
    GM_registerMenuCommand('Set Discogs API token', askToken);

    // Icon in Discogs' own style (1024 viewBox, currentColor), "open in new window".
    const ICON = '<svg aria-hidden="true" viewBox="0 0 1024 1024" class="ICONCLASS" role="img"><path fill="currentColor" d="M576 128h320v320h-96V292L489 603l-68-68 311-311H576v-96zM128 224h320v96H224v480h480V576h96v320H128V224z"/></svg>';

    function biggestShown() {
        let top = null, area = 0;
        for (const img of document.querySelectorAll('img[src*="i.discogs.com"]')) {
            const r = img.getBoundingClientRect();
            if (r.width * r.height > area) { area = r.width * r.height; top = img; }
        }
        return top;
    }

    function target(img) {
        const p = img && parse(img.currentSrc || img.src);
        return p && best.get(p.src);
    }

    function open(e, img) {
        e.preventDefault();
        e.stopPropagation();
        const b = target(img);
        if (b) window.open(b.url, '_blank', 'noopener');
        else if (needToken) askToken();
    }

    function decorate() {
        const ready = best.size > 0 || needToken;

        // Release/master page: inline "· Full size" after the cover's native "More images" caption.
        const caption = document.querySelector('[class*="more_"] [class^="moreImages_"], [class*="more_"] [class*=" moreImages_"]');
        if (caption) {
            const img = caption.closest('a')?.querySelector('img');
            let s = caption.querySelector(`.${LINK}`);
            if (ready && img && (target(img) || needToken)) {
                if (!s) {
                    caption.insertAdjacentText('beforeend', ' · ');
                    s = document.createElement('span');
                    s.className = LINK;
                    s.textContent = 'Full size';
                    s.setAttribute('role', 'link');
                    s.tabIndex = 0;
                    s.addEventListener('click', (e) => open(e, img));
                    s.addEventListener('keydown', (e) => { if (e.key === 'Enter') open(e, img); });
                    caption.appendChild(s);
                }
                s.title = needToken ? 'Set your Discogs API token' : 'Open full size image';
            }
        }

        // Image gallery: "Full size" button styled as the native "Edit Images" button.
        const edit = [...document.querySelectorAll('[class*="nav_"] > a[class*="button_"]')].find((a) => /\/images?\b/.test(a.getAttribute('href') || '') || /Edit Images/.test(a.textContent));
        if (edit && ready && !edit.parentElement.querySelector(`.${LINK}`)) {
            const btn = document.createElement('button');
            btn.type = 'button';
            btn.className = edit.className.split(' ').filter((c) => !/^(link_|edit_)/.test(c)).join(' ') + ' ' + LINK;
            const iconClass = edit.querySelector('svg')?.getAttribute('class') || '';
            btn.innerHTML = ICON.replace('ICONCLASS', iconClass) + ' Full size';
            btn.addEventListener('click', (e) => open(e, biggestShown()));
            edit.before(btn);
        }
        const btn = edit && edit.parentElement.querySelector(`.${LINK}`);
        if (btn) btn.title = needToken ? 'Set your Discogs API token' : 'Open full size image';
    }

    const st = document.createElement('style');
    st.textContent = `span.${LINK}{cursor:pointer}span.${LINK}:hover{text-decoration:underline}`;
    document.head.appendChild(st);

    let queued = false;
    function schedule() {
        if (queued) return;
        queued = true;
        requestAnimationFrame(() => { queued = false; decorate(); });
    }

    let lastPath = '';
    function route() {
        const path = apiPath();
        if (path && path !== lastPath) { lastPath = path; load(); }
    }

    new MutationObserver(() => { route(); schedule(); })
        .observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['src'] });
    route();
    schedule();
})();
