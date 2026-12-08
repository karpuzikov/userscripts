// ==UserScript==
// @name         YouTube - Black Level Control
// @namespace    youtube-black-level
// @version      1.2.3
// @description  Adds a Black level item to the YouTube player settings menu to fix washed-out blacks; remembered per video, with the channel's last value as default.
// @match        https://www.youtube.com/*
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/youtube-black-level/YouTube_Black_Level.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/youtube-black-level/YouTube_Black_Level.user.js
// @run-at       document-idle
// @grant        GM_getValue
// @grant        GM_setValue
// @sandbox      JavaScript
// ==/UserScript==

(() => {
    'use strict';
    const ITEM = 'ybl-item', KEY = 'ybl:', MAX = 20;
    const SVG = 'http://www.w3.org/2000/svg';
    const style = document.createElement('style');
    document.head.append(style);
    const ui = document.createElement('style');
    ui.textContent = `#ybl-item .ybl-ctl{display:inline-flex;align-items:center;gap:2px;vertical-align:middle}
#ybl-item .ybl-btn{width:24px;height:24px;padding:0;border:0;border-radius:50%;background:none;color:inherit;font:inherit;font-size:18px;line-height:24px;cursor:pointer}
#ybl-item .ybl-btn:hover{background:rgba(255,255,255,.1)}
#ybl-item .ybl-btn:disabled{opacity:.3;cursor:default;background:none}
#ybl-item .ybl-val{min-width:3.2em;text-align:center}`;
    document.head.append(ui);
    // Tampermonkey storage survives clearing the browser cache and site data; localStorage is the fallback.
    const store = typeof GM_getValue === 'function'
        ? { get: k => GM_getValue(k, null), set: (k, v) => GM_setValue(k, v) }
        : { get: k => localStorage.getItem(k), set: (k, v) => localStorage.setItem(k, v) };
    let level = 0, current = { v: '', c: '' };

    const player = () => document.getElementById('movie_player');
    const text = () => level ? `${level}%` : 'Off';
    const clamp = n => Math.min(MAX, Math.max(0, n | 0));

    // Maps input black level b to 0 while keeping white at 1: y = (x - b) / (1 - b).
    // brightness(k) then contrast(c) reproduces that line with no intermediate clipping.
    function apply() {
        if (level) {
            const b = level / 100, s = 1 / (1 - b), c = 1 + 2 * s * b, k = s / c;
            style.textContent = `.html5-video-player video.html5-main-video{filter:brightness(${k.toFixed(4)}) contrast(${c.toFixed(4)})!important}`;
        } else style.textContent = '';
        const item = document.getElementById(ITEM);
        if (item) {
            item.querySelector('.ybl-val').textContent = text();
            item.querySelector('.ybl-dec').disabled = level <= 0;
            item.querySelector('.ybl-inc').disabled = level >= MAX;
            item.setAttribute('aria-label', `Black level ${text()}`);
        }
    }

    function ids() {
        const p = player();
        return {
            v: p?.getVideoData?.()?.video_id || '',
            c: p?.getPlayerResponse?.()?.videoDetails?.channelId || '',
        };
    }

    function load() {
        const next = ids();
        if (!next.v || (next.v === current.v && next.c === current.c)) return;
        current = next;
        const get = k => store.get(KEY + k);
        const saved = get(`v:${next.v}`) ?? (next.c ? get(`c:${next.c}`) : null);
        level = clamp(parseInt(saved, 10) || 0);
        apply();
    }

    function set(n) {
        load();
        level = clamp(n);
        if (current.v) store.set(`${KEY}v:${current.v}`, level);
        if (current.c) store.set(`${KEY}c:${current.c}`, level);
        apply();
    }

    function el(tag, cls, txt) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (txt) e.textContent = txt;
        return e;
    }

    function ensureItem() {
        const menu = document.querySelector('#movie_player .ytp-settings-menu .ytp-panel-menu');
        if (!menu || menu.querySelector(`#${ITEM}`)) return;
        const item = el('div', 'ytp-menuitem');
        item.id = ITEM;
        item.setAttribute('role', 'menuitem');
        item.tabIndex = 0;
        const icon = el('div', 'ytp-menuitem-icon');
        const svg = document.createElementNS(SVG, 'svg');
        svg.setAttribute('height', '24');
        svg.setAttribute('width', '24');
        svg.setAttribute('viewBox', '0 0 24 24');
        const path = document.createElementNS(SVG, 'path');
        path.setAttribute('d', 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18Zm0 2v14a7 7 0 0 1 0-14Z');
        path.setAttribute('fill', 'white');
        svg.append(path);
        icon.append(svg);
        const content = el('div', 'ytp-menuitem-content');
        const button = (cls, label, d) => {
            const b = el('button', `ybl-btn ${cls}`, label === 'Decrease' ? '−' : '+');
            b.type = 'button';
            b.tabIndex = -1;
            b.setAttribute('aria-label', `${label} black level`);
            b.addEventListener('click', () => set(level + d));
            return b;
        };
        // Keep the content a native table cell (YouTube's menu is a table) so it stays vertically centred.
        const ctl = el('span', 'ybl-ctl');
        ctl.append(button('ybl-dec', 'Decrease', -1), el('span', 'ybl-val', text()), button('ybl-inc', 'Increase', 1));
        content.append(ctl);
        item.append(icon, el('div', 'ytp-menuitem-label', 'Black level'), content);
        item.title = 'Scroll / ←→: ±1%';
        item.addEventListener('click', e => e.stopPropagation());
        item.addEventListener('wheel', e => {
            e.preventDefault();
            e.stopPropagation();
            set(level + (e.deltaY < 0 ? 1 : -1));
        }, { passive: false });
        item.addEventListener('keydown', e => {
            const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
            if (!d) return;
            e.preventDefault();
            e.stopPropagation();
            set(level + d);
        });
        menu.append(item);
        apply();
    }

    // Insert before YouTube measures and opens the settings menu, and again whenever
    // YouTube rebuilds the main panel (e.g. after returning from a submenu).
    const watched = new WeakSet();
    document.addEventListener('click', e => {
        if (!e.target.closest?.('.ytp-settings-button')) return;
        load();
        ensureItem();
        const popup = document.querySelector('#movie_player .ytp-settings-menu');
        if (popup && !watched.has(popup)) {
            watched.add(popup);
            new MutationObserver(ensureItem).observe(popup, { childList: true, subtree: true });
        }
    }, true);
    document.addEventListener('loadeddata', e => {
        if (e.target.matches?.('video.html5-main-video')) load();
    }, true);
    for (const ev of ['yt-navigate-finish', 'yt-player-updated']) document.addEventListener(ev, () => setTimeout(load, 0));
    load();
})();
