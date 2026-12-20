// ==UserScript==
// @name         YouTube - Channel Liked Videos
// @namespace    youtube-channel-liked
// @version      1.2.0
// @description  Adds a Liked tab to YouTube channels and sorting (date, title, views) to channel search results.
// @match        https://www.youtube.com/*
// @run-at       document-idle
// @grant        none
// ==/UserScript==

(() => {
    'use strict';
    const TAB = 'ycl-liked-tab', PANEL = 'ycl-liked-panel', ACTIVE = 'ycl-active';
    const UC = /^UC[A-Za-z0-9_-]{22}$/;
    const VID = /^[A-Za-z0-9_-]{11}$/;
    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    let active = null, scheduled = false;

    function* nodes(root, key) {
        if (!root || typeof root !== 'object') return;
        if (Object.hasOwn(root, key)) yield root[key];
        for (const value of Object.values(root)) {
            if (value && typeof value === 'object') yield* nodes(value, key);
        }
    }
    const first = (root, key) => nodes(root, key).next().value;
    const text = v => typeof v === 'string' ? v : v?.simpleText ?? v?.content ?? v?.runs?.map(r => r.text || '').join('') ?? '';
    function channelPath(value) {
        if (!value) return '';
        try {
            const u = new URL(value, location.origin);
            if (u.hostname !== 'www.youtube.com' && u.hostname !== 'youtube.com') return '';
            const p = decodeURIComponent(u.pathname).match(/^\/(?:@[^/]+|(?:channel|c|user)\/[^/]+)/i)?.[0];
            if (!p) return '';
            return p.startsWith('/channel/') ? p : p.toLowerCase();
        } catch { return ''; }
    }
    function identity(root) {
        const ids = new Set(), paths = new Set();
        for (const endpoint of nodes(root, 'browseEndpoint')) {
            if (UC.test(endpoint?.browseId || '')) ids.add(endpoint.browseId);
            const p = channelPath(endpoint?.canonicalBaseUrl);
            if (p) paths.add(p);
        }
        for (const metadata of nodes(root, 'webCommandMetadata')) {
            const p = channelPath(metadata?.url);
            if (p) paths.add(p);
        }
        for (const p of paths) if (UC.test(p.slice(9)) && p.startsWith('/channel/')) ids.add(p.slice(9));
        return {ids, paths};
    }
    function initialData(html) {
        const match = /(?:\bvar\s+ytInitialData\s*=|\bwindow\s*\[\s*["']ytInitialData["']\s*\]\s*=|\bytInitialData\s*=)\s*(\{)/.exec(html);
        if (!match) throw new Error('YouTube page data was not found.');
        const start = match.index + match[0].length - 1;
        let depth = 0, quote = false, escape = false;
        for (let i = start; i < html.length; i++) {
            const ch = html[i];
            if (quote) {
                if (escape) escape = false;
                else if (ch === '\\') escape = true;
                else if (ch === '"') quote = false;
            } else if (ch === '"') quote = true;
            else if (ch === '{') depth++;
            else if (ch === '}' && --depth === 0) return JSON.parse(html.slice(start, i + 1));
        }
        throw new Error('Incomplete YouTube page data.');
    }
    function config(key) { return window.ytcfg?.get?.(key); }
    function account() { return [config('SESSION_INDEX'), config('DATASYNC_ID'), config('DELEGATED_SESSION_ID')].join('|'); }
    function check(run) {
        if (active !== run || run.controller.signal.aborted || account() !== run.account) throw new DOMException('Cancelled', 'AbortError');
    }
    async function getPage(path, run) {
        check(run);
        const response = await fetch(path, {credentials: 'same-origin', cache: 'no-store', signal: run.controller.signal});
        if (!response.ok) throw new Error(`YouTube returned HTTP ${response.status}.`);
        if (new URL(response.url).origin !== location.origin) throw new Error('Sign in to YouTube first.');
        return initialData(await response.text());
    }
    async function authorization() {
        // Same-origin authentication, as used by YouTube's web client. Never transmitted elsewhere.
        const cookies = Object.fromEntries(document.cookie.split(/;\s*/).map(c => {
            const i = c.indexOf('='); return i < 0 ? [c, ''] : [c.slice(0, i), c.slice(i + 1)];
        }));
        const timestamp = Math.floor(Date.now() / 1000);
        const hash = async (scheme, value) => {
            if (!value) return '';
            const digest = await crypto.subtle.digest('SHA-1', new TextEncoder().encode(`${timestamp} ${value} ${location.origin}`));
            return `${scheme} ${timestamp}_${Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('')}`;
        };
        return (await Promise.all([
            hash('SAPISIDHASH', cookies.SAPISID || cookies['__Secure-3PAPISID']),
            hash('SAPISID1PHASH', cookies['__Secure-1PAPISID']),
            hash('SAPISID3PHASH', cookies['__Secure-3PAPISID'])
        ])).filter(Boolean).join(' ');
    }
    async function browse(continuation, run) {
        check(run);
        const context = config('INNERTUBE_CONTEXT');
        if (!context?.client) throw new Error('YouTube client is not ready. Reload the page.');
        const headers = {'Content-Type': 'application/json', 'X-Origin': location.origin};
        const optional = {
            'X-Youtube-Client-Name': config('INNERTUBE_CONTEXT_CLIENT_NAME'),
            'X-Youtube-Client-Version': context.client.clientVersion,
            'X-Goog-Visitor-Id': context.client.visitorData || config('VISITOR_DATA'),
            'X-Goog-AuthUser': config('SESSION_INDEX') ?? 0,
            'X-Goog-PageId': config('DELEGATED_SESSION_ID'),
            'Authorization': await authorization()
        };
        for (const [k, v] of Object.entries(optional)) if (v !== undefined && v !== null && v !== '') headers[k] = String(v);
        const url = new URL('/youtubei/v1/browse', location.origin);
        const key = config('INNERTUBE_API_KEY');
        if (key) url.searchParams.set('key', key);
        url.searchParams.set('prettyPrint', 'false');
        for (let attempt = 0; attempt < 3; attempt++) {
            check(run);
            const response = await fetch(url, {method:'POST', credentials:'same-origin', headers, signal:run.controller.signal, body:JSON.stringify({context, continuation})});
            if (response.ok) return response.json();
            if (response.status !== 429 && response.status < 500 || attempt === 2) throw new Error(`YouTube returned HTTP ${response.status}.`);
            await sleep(1000 * (attempt + 1));
        }
    }
    function pageItems(data, initial) {
        if (initial) {
            const list = first(data.contents, 'playlistVideoListRenderer');
            if (Array.isArray(list?.contents)) return list.contents;
            // Alternate playlist list wrapper; do not scan unrelated recommendations.
            const selected = [...nodes(data.contents, 'tabRenderer')].find(t => t.selected);
            const content = selected?.content || data.contents;
            const candidates = [...nodes(content, 'itemSectionRenderer')].map(x => x.contents).filter(Array.isArray);
            const items = candidates.find(a => a.some(x => x.playlistVideoRenderer || x.lockupViewModel || x.continuationItemRenderer));
            if (items) return items;
            const alert = first(data.alerts, 'alertRenderer');
            throw new Error(text(alert?.text) || 'Liked videos playlist unavailable or its format has changed.');
        }
        const old = first(data.continuationContents, 'playlistVideoListContinuation');
        if (Array.isArray(old?.contents)) return old.contents;
        const actions = [...(data.onResponseReceivedActions || []), ...(data.onResponseReceivedEndpoints || []), ...(data.onResponseReceivedCommands || [])];
        const groups = actions.flatMap(a => [a.appendContinuationItemsAction?.continuationItems, a.reloadContinuationItemsCommand?.continuationItems]).filter(Array.isArray);
        if (!groups.length) throw new Error('YouTube did not return the next playlist page.');
        return groups.flat();
    }
    function parseItem(item) {
        const p = item.playlistVideoRenderer || item.playlistPanelVideoRenderer || item.videoRenderer;
        const l = item.lockupViewModel || item.shortsLockupViewModel;
        let id, title, author, duration, thumb, shorts = false, info = '';
        if (p) {
            id = p.videoId;
            title = text(p.title);
            author = identity([p.shortBylineText, p.longBylineText, p.ownerText]);
            duration = text(p.lengthText) || text(first(p.thumbnailOverlays, 'thumbnailOverlayTimeStatusRenderer')?.text);
            thumb = p.thumbnail?.thumbnails?.at(-1)?.url;
            shorts = !!first(p.navigationEndpoint, 'reelWatchEndpoint');
            info = text(p.videoInfo);
        } else if (l) {
            const watch = first(l.rendererContext, 'watchEndpoint') || first(l.onTap, 'watchEndpoint');
            const reel = first(l, 'reelWatchEndpoint');
            shorts = !!reel || /SHORTS/.test(l.contentType || '');
            if (!shorts && !watch && l.contentType !== 'LOCKUP_CONTENT_TYPE_VIDEO') return null;
            id = watch?.videoId || reel?.videoId || l.contentId;
            const metadata = l.metadata?.lockupMetadataViewModel;
            title = text(metadata?.title) || text(l.overlayMetadata?.primaryText);
            info = (metadata?.metadata?.contentMetadataViewModel?.metadataRows || []).slice(1).flatMap(row => row.metadataParts || []).map(part => text(part.text)).filter(Boolean).join(' · ');
            author = identity(metadata?.metadata || l.overlayMetadata);
            const image = l.contentImage?.thumbnailViewModel || l.contentImage;
            thumb = image?.image?.sources?.at(-1)?.url || first(image, 'sources')?.at(-1)?.url;
            duration = [...nodes(image, 'thumbnailBadgeViewModel')].map(x => text(x.text)).find(x => /^\d+(?::\d+)+$/.test(x)) || '';
        } else return null;
        if (!VID.test(id || '')) return null;
        return {id, title: title || 'Unavailable video', author, duration, thumb, shorts, info};
    }
    function continuationToken(items) {
        for (const item of items) {
            const renderer = item.continuationItemRenderer || item.continuationItemViewModel;
            const token = [...nodes(renderer, 'continuationCommand')].find(c => c.token)?.token;
            if (token) return token;
        }
        return '';
    }
    function channelMeta(data) {
        const m = data?.metadata?.channelMetadataRenderer;
        if (!m || !UC.test(m.externalId || '')) return null;
        const paths = new Set([m.channelUrl, m.vanityChannelUrl, ...(m.ownerUrls || [])].map(channelPath).filter(Boolean));
        return {ids:new Set([m.externalId]), paths};
    }
    async function resolveChannel(run) {
        const live = run.page.data;
        // Fetch the current route to avoid stale SPA data from a previously visited channel.
        const data = await getPage(location.pathname + location.search, run);
        const target = channelMeta(data) || channelMeta(live?.response) || channelMeta(live);
        if (!target) throw new Error('Could not identify this channel.');
        target.paths.add(run.path);
        return target;
    }
    function matches(author, target) {
        if (author.ids.size) return [...author.ids].some(id => target.ids.has(id));
        return [...author.paths].some(p => target.paths.has(p));
    }
    function element(tag, className, label) {
        const e = document.createElement(tag);
        if (className) e.className = className;
        if (label !== undefined) e.textContent = label;
        return e;
    }
    function addCard(run, v) {
        const card = element('a','ycl-card');
        card.href = v.shorts ? `/shorts/${v.id}` : `/watch?v=${v.id}`;
        const image = element('div','ycl-thumb');
        const img = element('img'); img.loading = 'lazy'; img.alt = '';
        // Only use YouTube's own thumbnail host, or a deterministic fallback.
        try { const u = new URL(v.thumb, location.origin); if (u.protocol === 'https:' && /(^|\.)ytimg\.com$/.test(u.hostname)) img.src = u.href; } catch {}
        if (!img.getAttribute('src')) img.src = `https://i.ytimg.com/vi/${v.id}/hqdefault.jpg`;
        image.append(img);
        if (v.duration) image.append(element('span','ycl-duration',v.duration));
        card.append(image, element('div','ycl-title',v.title));
        if (v.info) card.append(element('div','ycl-info',v.info));
        run.grid.append(card);
    }
    const CACHE_KEY = 'ycl-liked-cache', CACHE_MAX_AGE_MS = 24 * 60 * 60 * 1000;
    function readCache() {
        try {
            const cache = JSON.parse(localStorage.getItem(`${CACHE_KEY}:${account()}`));
            if (!cache || !Array.isArray(cache.videos) || Date.now() - cache.time > CACHE_MAX_AGE_MS) return null;
            return {time: cache.time, videos: cache.videos.map(v => ({...v, author: {ids: new Set(v.author.ids), paths: new Set(v.author.paths)}}))};
        } catch { return null; }
    }
    function writeCache(videos) {
        const plain = videos.map(v => ({...v, author: {ids: [...v.author.ids], paths: [...v.author.paths]}}));
        localStorage.setItem(`${CACHE_KEY}:${account()}`, JSON.stringify({time: Date.now(), videos: plain}));
    }
    async function load(run) {
        let scanned = 0, found = 0, unknown = 0, cachedAt = 0, cacheError = '';
        const consider = (v, target) => {
            scanned++;
            if (matches(v.author, target)) { found++; addCard(run, v); }
            else if (!v.author.ids.size && !v.author.paths.size) unknown++;
        };
        try {
            if (config('LOGGED_IN') === false) throw new Error('Sign in to YouTube first.');
            const target = await resolveChannel(run);
            const cache = run.refresh ? null : readCache();
            if (cache) {
                cachedAt = cache.time;
                for (const v of cache.videos) consider(v, target);
            } else {
                let data = await getPage('/playlist?list=LL', run), initial = true;
                const seen = new Set(), tokens = new Set(), all = [];
                for (;;) {
                    check(run);
                    const items = pageItems(data, initial);
                    for (const item of items) {
                        const v = parseItem(item);
                        if (!v || seen.has(v.id)) continue;
                        seen.add(v.id); all.push(v); consider(v, target);
                    }
                    const token = continuationToken(items);
                    run.status.textContent = `${found} liked · Checking ${scanned.toLocaleString()} videos…`;
                    if (!token) break;
                    if (tokens.has(token)) throw new Error('YouTube repeated a playlist page.');
                    tokens.add(token);
                    await sleep(120);
                    data = await browse(token, run); initial = false;
                }
                check(run);
                try { writeCache(all); } catch (error) { cacheError = ` · Could not save the cache (${error.message}).`; }
            }
            run.status.textContent = found ? `${found} liked video${found === 1 ? '' : 's'}` : 'No liked videos found on this channel.';
            if (unknown) run.status.textContent += ` · ${unknown} playlist entries had no channel ID or link`;
            run.status.textContent += cachedAt ? ` · Saved ${new Date(cachedAt).toLocaleString()}` : cacheError;
            const refresh = element('button','ycl-retry','Refresh');
            refresh.onclick = () => { const {page, group, tab} = run; close(); open(page, group, tab, true); };
            run.status.append(' ', refresh);
        } catch (error) {
            if (error.name === 'AbortError' || active !== run) return;
            run.status.textContent = `${found ? `${found} found · ` : ''}${error.message} Results may be incomplete.`;
            const retry = element('button','ycl-retry','Retry');
            retry.onclick = () => { const {page, group, tab} = run; close(); open(page, group, tab, true); };
            run.status.append(' ', retry);
        }
    }
    function close() {
        if (!active) return;
        const run = active; active = null;
        run.controller.abort();
        run.content.classList.remove('ycl-hidden');
        run.group.classList.remove(ACTIVE);
        run.tab.setAttribute('aria-selected','false');
        run.panel.remove();
    }
    function open(page, group, tab, refresh = false) {
        if (active) return;
        const path = channelPath(location.pathname);
        const content = page.querySelector('ytd-two-column-browse-results-renderer > #primary');
        if (!path || !content) return;
        const panel = element('section'); panel.id = PANEL; panel.setAttribute('role','tabpanel'); panel.setAttribute('aria-labelledby',TAB);
        const status = element('div','ycl-status','Loading liked videos…'); status.setAttribute('role','status');
        const grid = element('div','ycl-grid'); panel.append(status,grid);
        content.before(panel); content.classList.add('ycl-hidden'); group.classList.add(ACTIVE);
        tab.setAttribute('aria-selected','true');
        active = {page, group, tab, panel, content, status, grid, path, account:account(), controller:new AbortController(), refresh};
        void load(active);
    }
    function sync() {
        const path = channelPath(location.pathname);
        const page = path && document.querySelector('ytd-browse[page-subtype="channels"]:not([hidden])');
        const group = page && page.querySelector('yt-tab-group-shape .tabGroupShapeTabs[role="tablist"]');
        if (active && (!page || page !== active.page || group !== active.group || path !== active.path || account() !== active.account || !active.panel.isConnected || !active.content.isConnected || !active.tab.isConnected)) close();
        if (!group) return;
        const old = group.querySelector(`#${TAB}`);
        const search = group.querySelector('yt-tab-shape:not([tab-title])');
        // YouTube re-renders the tab list on navigation and can move the Liked tab to the front.
        if (old) { if (old.nextElementSibling !== search) group.insertBefore(old, search || null); return; }
        const sample = group.querySelector('yt-tab-shape[tab-title]');
        if (!sample) return;
        const tab = element('button','ycl-tab'); tab.id = TAB; tab.type = 'button';
        tab.setAttribute('role','tab'); tab.setAttribute('aria-selected','false'); tab.setAttribute('aria-controls',PANEL);
        tab.append(element('span','ycl-label','Liked'));
        tab.addEventListener('click', event => { event.stopPropagation(); open(page,group,tab); });
        group.insertBefore(tab, search || null);
    }

    // ---- Channel search sorting -------------------------------------------------
    const SORT_BTN = 'ycl-sort-btn', SORT_MENU = 'ycl-sort-menu', SORT_KEY = 'ycl-sort-mode';
    const SORTS = [
        ['relevance', 'Relevance'], ['newest', 'Newest first'], ['oldest', 'Oldest first'],
        ['title-asc', 'Title A–Z'], ['title-desc', 'Title Z–A'], ['views-desc', 'Most views'], ['views-asc', 'Fewest views']
    ];
    const SEARCH_PATH = /^\/(?:@[^/]+|(?:channel|c|user)\/[^/]+)\/search\/?$/i;
    const UNIT_SECONDS = {s:1, sec:1, second:1, m:60, min:60, minute:60, h:3600, hr:3600, hour:3600, d:86400, day:86400, w:604800, week:604800, mo:2592000, month:2592000, y:31557600, yr:31557600, year:31557600};
    let sortMode = 'relevance', sortSeq = 0;
    try { const saved = localStorage.getItem(SORT_KEY); if (SORTS.some(x => x[0] === saved)) sortMode = saved; } catch {}
    function parseViews(t) {
        if (/^\s*no views/i.test(t)) return 0;
        const m = /^\s*([\d.,\s]+)\s*([KMB])?/i.exec(t);
        if (!m) return -1;
        const n = parseFloat(m[1].replace(/\s/g, '').replace(/,(?=\d{3}\b)/g, '').replace(',', '.'));
        return Number.isFinite(n) ? n * ({K:1e3, M:1e6, B:1e9}[(m[2] || '').toUpperCase()] || 1) : -1;
    }
    function parseAge(t) {
        const m = /(\d+)\s*(second|sec|minute|min|hour|hr|day|week|month|mo|year|yr|s|m|h|d|w|y)s?\b[^\d]*\bago\b/i.exec(t);
        return m ? +m[1] * UNIT_SECONDS[m[2].toLowerCase()] : Infinity;
    }
    function videoKey(el) {
        if (!el.dataset.yclSeq) el.dataset.yclSeq = String(++sortSeq);
        const video = el.matches('ytd-video-renderer') ? el : el.querySelector('ytd-video-renderer') || el;
        const spans = [...video.querySelectorAll('#metadata-line span, yt-content-metadata-view-model span')].map(x => x.textContent.trim()).filter(Boolean);
        const age = spans.find(t => /\bago\b/i.test(t)) || '';
        const views = spans.find(t => /^\s*(?:no\s+)?[\d.,]*\s*[KMB]?\s*(?:views?)?\s*$/i.test(t) && !/\bago\b/i.test(t) && /view|\d/i.test(t)) || '';
        return {el, seq: +el.dataset.yclSeq, title: (video.querySelector('#video-title')?.textContent || '').trim(), age: parseAge(age), views: parseViews(views)};
    }
    const COLLATOR = new Intl.Collator(undefined, {numeric: true, sensitivity: 'base'});
    function compare(mode) {
        switch (mode) {
            case 'newest': return (a, b) => a.age - b.age;
            case 'oldest': return (a, b) => b.age - a.age;
            case 'title-asc': return (a, b) => COLLATOR.compare(a.title, b.title);
            case 'title-desc': return (a, b) => COLLATOR.compare(b.title, a.title);
            case 'views-desc': return (a, b) => b.views - a.views;
            case 'views-asc': return (a, b) => (a.views < 0 ? Infinity : a.views) - (b.views < 0 ? Infinity : b.views);
            default: return () => 0;
        }
    }
    function applySort(page) {
        const groups = new Map();
        for (const video of page.querySelectorAll('ytd-video-renderer')) {
            // YouTube wraps each result in its own item section; move the wrapper.
            const el = video.closest('ytd-item-section-renderer') || video;
            const list = groups.get(el.parentElement) || [];
            if (!list.includes(el)) list.push(el);
            groups.set(el.parentElement, list);
        }
        const cmp = compare(sortMode);
        for (const [parent, videos] of groups) {
            const keys = videos.map(videoKey).sort((a, b) => cmp(a, b) || a.seq - b.seq);
            const anchors = [...parent.children];
            const positions = anchors.map((c, idx) => videos.includes(c) ? idx : -1).filter(idx => idx >= 0);
            const target = anchors.slice();
            positions.forEach((idx, i) => { target[idx] = keys[i].el; });
            if (target.every((c, idx) => c === anchors[idx])) continue;
            const marker = document.createComment('');
            parent.append(marker);
            for (const c of target) parent.insertBefore(c, marker);
            marker.remove();
        }
    }
    function closeSortMenu() {
        document.getElementById(SORT_MENU)?.remove();
        document.getElementById(SORT_BTN)?.setAttribute('aria-expanded', 'false');
    }
    function openSortMenu(button, page) {
        closeSortMenu();
        button.setAttribute('aria-expanded', 'true');
        const menu = element('div'); menu.id = SORT_MENU; menu.setAttribute('role', 'menu');
        for (const [mode, label] of SORTS) {
            const item = element('button', 'ycl-sort-item', label);
            item.type = 'button'; item.setAttribute('role', 'menuitemradio'); item.setAttribute('aria-checked', String(mode === sortMode));
            item.onclick = () => {
                sortMode = mode;
                try { localStorage.setItem(SORT_KEY, mode); } catch {}
                closeSortMenu(); button.firstChild.textContent = `Sort: ${label}`; applySort(page); button.focus();
            };
            menu.append(item);
        }
        menu.addEventListener('keydown', e => {
            const items = [...menu.children], i = items.indexOf(document.activeElement);
            if (e.key === 'Escape') { e.preventDefault(); closeSortMenu(); button.focus(); }
            else if (e.key === 'ArrowDown') { e.preventDefault(); items[(i + 1) % items.length].focus(); }
            else if (e.key === 'ArrowUp') { e.preventDefault(); items[(i + items.length - 1) % items.length].focus(); }
        });
        // Tab strip clips overflow, so the menu lives on <body> and is placed under the button.
        const r = button.getBoundingClientRect();
        menu.style.top = `${r.bottom + 4}px`; menu.style.left = `${Math.max(8, Math.min(r.left, innerWidth - 200))}px`;
        document.body.append(menu);
        (menu.querySelector('[aria-checked=true]') || menu.firstChild).focus();
    }
    function syncSort() {
        const page = document.querySelector('ytd-browse[page-subtype="channels"]:not([hidden])');
        const group = page && SEARCH_PATH.test(location.pathname) && page.querySelector('yt-tab-group-shape .tabGroupShapeTabs[role="tablist"]');
        const old = document.getElementById(SORT_BTN);
        if (!group || active) { if (old) { closeSortMenu(); old.remove(); } return; }
        if (!page.querySelector('ytd-video-renderer')) { if (old) { closeSortMenu(); old.remove(); } return; }
        if (!old || old.parentElement !== group) {
            old?.remove();
            const button = element('button', 'ycl-sort-btn'); button.id = SORT_BTN; button.type = 'button';
            button.setAttribute('aria-haspopup', 'menu'); button.setAttribute('aria-expanded', 'false');
            button.append(element('span', '', `Sort: ${SORTS.find(x => x[0] === sortMode)[1]}`));
            button.onclick = () => document.getElementById(SORT_MENU) ? closeSortMenu() : openSortMenu(button, page);
            group.append(button);
        }
        applySort(page);
    }
    const style = element('style');
    style.textContent = `
        :root {--ycl-text:var(--yt-sys-color-baseline--text-primary,var(--yt-spec-text-primary,#f1f1f1)); --ycl-text-secondary:var(--yt-sys-color-baseline--text-secondary,var(--yt-spec-text-secondary,#aaa)); --ycl-chip:var(--yt-spec-badge-chip-background,#ffffff1a)}
        .ycl-tab { appearance:none; border:0; background:none; cursor:pointer; position:relative; display:flex; align-items:center; flex:none; padding:0 16px; color:var(--ycl-text-secondary); font:500 1.6rem Roboto,Arial,sans-serif; white-space:nowrap; }
        .ycl-tab:hover,.ycl-tab[aria-selected=true] {color:var(--ycl-text)}
        .ycl-tab::after {content:''; position:absolute; bottom:0; left:16px; right:16px; height:2px; border-radius:2px; background:transparent}
        .ycl-tab[aria-selected=true]::after {background:var(--ycl-text)}
        .ycl-tab:focus-visible {outline:2px solid var(--ycl-text);outline-offset:-2px}
        .ycl-active .ytTabShapeTabSelected {color:var(--ycl-text-secondary)!important}
        .ycl-active .ytTabShapeTabBarSelected {visibility:hidden!important}
        yt-tab-group-shape:has(.ycl-active) .tabGroupShapeSlider {visibility:hidden!important}
        .ycl-hidden {display:none!important}
        #ycl-liked-panel {box-sizing:border-box;width:100%;padding:16px 0 36px;color:var(--ycl-text);font-family:Roboto,Arial,sans-serif}
        .ycl-status {font-size:1.4rem;color:var(--ycl-text-secondary);margin-bottom:18px}
        .ycl-grid {display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,320px),1fr));gap:32px 16px}
        .ycl-card {display:block;min-width:0;color:inherit;text-decoration:none!important}
        .ycl-thumb {position:relative;aspect-ratio:16/9;background:var(--ycl-chip);border-radius:12px;overflow:hidden}
        .ycl-thumb img {width:100%;height:100%;object-fit:cover;display:block}
        .ycl-duration {position:absolute;bottom:5px;right:5px;padding:3px 4px;border-radius:4px;background:#000c;color:#fff;font-size:1.2rem;font-weight:500}
        .ycl-title {font-size:1.6rem;font-weight:500;line-height:2.2rem;margin-top:10px;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
        .ycl-info {font-size:1.4rem;line-height:2rem;color:var(--ycl-text-secondary);margin-top:3px}
        .ycl-sort-btn {appearance:none;border:0;border-radius:18px;margin:auto 0 auto 12px;padding:6px 14px;cursor:pointer;flex:none;background:var(--ycl-chip);color:var(--ycl-text);font:500 1.4rem Roboto,Arial,sans-serif;white-space:nowrap}
        .ycl-sort-btn:hover {background:var(--yt-spec-button-chip-background-hover,#ffffff33)}
        .ycl-sort-btn:focus-visible,.ycl-sort-item:focus-visible {outline:2px solid var(--ycl-text);outline-offset:-2px}
        #ycl-sort-menu {position:fixed;z-index:2300;min-width:180px;padding:8px 0;border-radius:12px;background:var(--yt-spec-menu-background,#282828);box-shadow:0 4px 32px #0006}
        .ycl-sort-item {appearance:none;display:block;width:100%;border:0;background:none;text-align:left;cursor:pointer;padding:0 16px 0 40px;height:36px;position:relative;color:var(--ycl-text);font:400 1.4rem Roboto,Arial,sans-serif}
        .ycl-sort-item:hover {background:var(--ycl-chip)}
        .ycl-sort-item[aria-checked=true]::before {content:'✓';position:absolute;left:14px}
        .ycl-retry {border:0;border-radius:18px;padding:6px 14px;cursor:pointer;background:var(--ycl-chip);color:var(--ycl-text)}
    `;
    document.head.append(style);
    document.addEventListener('click', e => {
        if (active && e.target instanceof Element && active.group.contains(e.target) && !active.tab.contains(e.target)) close();
    }, true);
    document.addEventListener('yt-navigate-start',close);
    document.addEventListener('yt-navigate-finish',() => { sync(); syncSort(); });
    window.addEventListener('scroll', () => document.getElementById(SORT_MENU) && closeSortMenu(), {passive: true});
    document.addEventListener('click', e => { if (!(e.target instanceof Element) || !e.target.closest(`#${SORT_BTN},#${SORT_MENU}`)) closeSortMenu(); });
    window.addEventListener('popstate',close);
    new MutationObserver(() => {
        if (scheduled) return;
        scheduled = true;
        requestAnimationFrame(() => { scheduled = false; sync(); syncSort(); });
    }).observe(document.documentElement,{childList:true,subtree:true,attributes:true,attributeFilter:['hidden','page-subtype']});
    sync(); syncSort();
})();
