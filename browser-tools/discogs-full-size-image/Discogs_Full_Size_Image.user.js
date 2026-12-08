// ==UserScript==
// @name         Discogs - Full Size Image
// @namespace    https://github.com/karpuzikov/userscripts
// @version      0.1.0
// @description  Adds a small "Full size" link on Discogs images, pointing to the largest signed image URL found in the page data.
// @match        https://www.discogs.com/*
// @run-at       document-start
// @grant        none
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/discogs-full-size-image/Discogs_Full_Size_Image.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/discogs-full-size-image/Discogs_Full_Size_Image.user.js
// ==/UserScript==

(() => {
    'use strict';

    // Discogs image URLs are signed imgproxy URLs: /{signature}/{opt:val}/.../{base64 source path}.{ext}
    // Changing the size options breaks the signature (403), so we collect every signed URL the site
    // itself publishes (page HTML, embedded JSON, GraphQL responses) and keep the largest per source.
    const URL_RE = /https:(?:\\?\/|\\u002F){2}i\.discogs\.com(?:\\?\/|\\u002F)[A-Za-z0-9_\-:.,%=+\\\/]+?\.(?:jpe?g|png|gif|webp)/gi;
    const best = new Map(); // source key -> { url, score }

    const clean = (u) => u.replace(/\\u002F/gi, '/').replace(/\\\//g, '/');

    function parse(url) {
        let path;
        try { path = new URL(url).pathname; } catch { return null; }
        const segs = path.split('/').filter(Boolean).slice(1); // drop signature
        const opts = segs.filter((s) => s.includes(':'));
        const src = segs.filter((s) => !s.includes(':')).join('').replace(/\.\w+$/, '');
        if (!src) return null;
        let w = 0, h = 0;
        for (const o of opts) {
            const [k, v] = o.split(':');
            if (k === 'w' || k === 'width') w = +v || 0;
            if (k === 'h' || k === 'height') h = +v || 0;
            if (k === 'rs' || k === 'resize' || k === 's' || k === 'size') {
                const p = o.split(':');
                if (p.length >= 4) { w = w || +p[2] || 0; h = h || +p[3] || 0; }
            }
        }
        // No size limit at all means the original.
        const score = (w || h) ? (w || h) * (h || w) : Number.MAX_SAFE_INTEGER;
        return { src, score };
    }

    function harvest(text) {
        if (!text || text.indexOf('i.discogs.com') < 0) return;
        let changed = false;
        for (const m of text.matchAll(URL_RE)) {
            const url = clean(m[0]);
            const p = parse(url);
            if (!p) continue;
            const cur = best.get(p.src);
            if (!cur || p.score > cur.score) { best.set(p.src, { url, score: p.score }); changed = true; }
        }
        if (changed) schedule();
    }

    // Catch images loaded later (gallery, client-side navigation).
    const origFetch = window.fetch;
    window.fetch = function (...args) {
        const res = origFetch.apply(this, args);
        res.then((r) => {
            const ct = r.headers.get('content-type') || '';
            if (/json|text/.test(ct)) r.clone().text().then(harvest, () => {});
        }, () => {});
        return res;
    };
    const origSend = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.send = function (...args) {
        this.addEventListener('load', () => {
            try { if (!this.responseType || this.responseType === 'text') harvest(this.responseText); } catch { /* ignore */ }
        });
        return origSend.apply(this, args);
    };

    const LINK_CLASS = 'kfsi-link';
    function addStyle() {
        const st = document.createElement('style');
        st.textContent = `
.kfsi-wrap{position:relative}
.${LINK_CLASS}{position:absolute;right:6px;bottom:6px;z-index:5;padding:2px 7px;border-radius:3px;
 font:inherit;font-size:12px;line-height:18px;color:#fff!important;background:rgba(0,0,0,.65);
 text-decoration:none!important;opacity:0;transition:opacity .15s;white-space:nowrap;pointer-events:auto}
:hover>.${LINK_CLASS},.${LINK_CLASS}:focus{opacity:1}
.${LINK_CLASS}:hover{background:rgba(0,0,0,.85)}`;
        document.head.appendChild(st);
    }

    function currentScore(img) {
        let top = 0;
        const urls = [img.currentSrc, img.src, ...(img.srcset || '').split(',').map((s) => s.trim().split(/\s+/)[0])];
        for (const u of urls) { const p = u && parse(u); if (p && p.score > top) top = p.score; }
        return top;
    }

    function decorate() {
        for (const img of document.querySelectorAll('img[src*="i.discogs.com"]')) {
            const p = parse(img.currentSrc || img.src);
            if (!p) continue;
            const b = best.get(p.src);
            const host = img.parentElement;
            if (!host) continue;
            let link = host.querySelector(`:scope > a.${LINK_CLASS}`);
            if (!b || b.score <= currentScore(img)) { if (link) link.remove(); continue; }
            if (img.naturalWidth && img.naturalWidth < 60) continue; // skip tiny avatars/thumbs
            if (!link) {
                if (getComputedStyle(host).position === 'static') host.classList.add('kfsi-wrap');
                link = document.createElement('a');
                link.className = LINK_CLASS;
                link.target = '_blank';
                link.rel = 'noopener noreferrer';
                link.textContent = 'Full size';
                link.addEventListener('click', (e) => e.stopPropagation(), true);
                host.appendChild(link);
            }
            if (link.href !== b.url) { link.href = b.url; link.title = 'Open full size image'; }
        }
    }

    let queued = false;
    function schedule() {
        if (queued || !document.body) return;
        queued = true;
        requestAnimationFrame(() => { queued = false; decorate(); });
    }

    function scanDocument() {
        harvest(document.documentElement.innerHTML);
        for (const s of document.scripts) harvest(s.textContent);
    }

    function start() {
        addStyle();
        scanDocument();
        schedule();
        new MutationObserver((muts) => {
            for (const m of muts) {
                if (m.target.classList && m.target.classList.contains(LINK_CLASS)) continue;
                for (const n of m.addedNodes) if (n.nodeType === 1 && n.tagName === 'SCRIPT') harvest(n.textContent);
            }
            schedule();
        }).observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['src', 'srcset'] });
        // Last resort: the server-rendered page usually carries the full-size URL in its embedded data.
        if (best.size === 0 || ![...best.values()].some((v) => v.score > 600 * 600)) {
            fetch(location.href, { credentials: 'include' }).then((r) => r.text()).then(harvest, () => {});
        }
    }

    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start, { once: true });
    else start();
})();
