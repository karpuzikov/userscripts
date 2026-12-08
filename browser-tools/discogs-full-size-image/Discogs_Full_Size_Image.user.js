// ==UserScript==
// @name         Discogs - Full Size Image
// @namespace    https://github.com/karpuzikov/userscripts
// @version      0.2.0
// @description  Adds a small "Full size" link on Discogs release/master images, using the Discogs API (personal token) to get the largest image.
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

    const st = document.createElement('style');
    st.textContent = `
.kfsi-wrap{position:relative}
.${LINK}{position:absolute;right:6px;bottom:6px;z-index:5;padding:2px 7px;border-radius:3px;font:inherit;font-size:12px;
 line-height:18px;color:#fff!important;background:rgba(0,0,0,.65);text-decoration:none!important;opacity:0;
 transition:opacity .15s;white-space:nowrap;cursor:pointer}
:hover>.${LINK},.${LINK}:focus{opacity:1}
.${LINK}:hover{background:rgba(0,0,0,.85)}`;
    document.head.appendChild(st);

    function shownScore(img) {
        let top = 0;
        for (const u of [img.currentSrc, img.src]) { const p = u && parse(u); if (p && p.score > top) top = p.score; }
        return top;
    }

    function decorate() {
        for (const img of document.querySelectorAll('img[src*="i.discogs.com"]')) {
            const host = img.parentElement;
            const p = parse(img.currentSrc || img.src);
            if (!host || !p) continue;
            if ((img.naturalWidth && img.naturalWidth < 60) || img.width < 60) continue; // tiny thumbs/avatars
            const b = best.get(p.src);
            const want = b ? b.score > shownScore(img) : needToken;
            let a = host.querySelector(`:scope > a.${LINK}`);
            if (!want) { if (a) a.remove(); continue; }
            if (!a) {
                if (getComputedStyle(host).position === 'static') host.classList.add('kfsi-wrap');
                a = document.createElement('a');
                a.className = LINK;
                a.textContent = 'Full size';
                a.addEventListener('click', (e) => {
                    e.stopPropagation();
                    if (!a.href) { e.preventDefault(); askToken(); }
                }, true);
                host.appendChild(a);
            }
            if (b) {
                if (a.href !== b.url) { a.href = b.url; a.target = '_blank'; a.rel = 'noopener noreferrer'; a.title = 'Open full size image'; }
            } else {
                a.removeAttribute('href'); a.tabIndex = 0; a.title = 'Set your Discogs API token';
            }
        }
    }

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
