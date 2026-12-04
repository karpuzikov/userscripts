// ==UserScript==
// @name         SimpCity - Original Media Link Parser
// @namespace    https://simpcity.cr/
// @version      1.6.1
// @description  Copy media host links in post order from one SimpCity page or an entire thread.
// @author       karpuzikov
// @match        https://simpcity.cr/threads/*
// @match        https://www.simpcity.cr/threads/*
// @match        https://turbo.cr/embed/*
// @grant        GM_xmlhttpRequest
// @grant        GM_info
// @grant        GM_setClipboard
// @connect      goonbox.cr
// @connect      turbo.cr
// @connect      pixeldrain.com
// @connect      cyberdrop.cr
// @connect      api.cyberdrop.cr
// @connect      bunkr.black
// @connect      bunkr.ac
// @connect      bunkr.cr
// @connect      bunkr.ws
// @connect      bunkr.site
// @connect      bunkr.pk
// @connect      bunkr.si
// @connect      apidl.bunkr.ru
// @connect      get.bunkrr.su
// @run-at       document-idle
// ==/UserScript==

(() => {
    'use strict';

    // A loaded Turbo player can already have a signed URL assigned by its own JavaScript.
    const turboMessage = 'sc-original-media-player-url';
    if (location.hostname === 'turbo.cr') {
        window.addEventListener('message', event => {
            if (event.source !== parent || !/^https:\/\/(?:www\.)?simpcity\.cr$/.test(event.origin)
                || event.data !== turboMessage) return;
            const video = document.querySelector('video');
            const url = video?.currentSrc || video?.src || video?.querySelector('source[src]')?.src;
            event.source.postMessage({ type: turboMessage, url }, event.origin);
        });
        return;
    }

    const SCRIPT_NAME = 'Original Media Links';
    const REQUEST_CONCURRENCY = 8;
    const REQUEST_TIMEOUT_MS = 20000;
    const BUNKR_HOST = /(^|\.)bunkr\.(?:ac|black|cr|pk|si|site|ws)$/i;
    const DIRECT_IMAGE_EXT = /\.(?:avif|bmp|gif|jpe?g|jxl|png|webp)(?:[?#].*)?$/i;
    const DIRECT_VIDEO_EXT = /\.(?:m4v|mkv|mov|mp4|mpeg|mpg|ogv|webm)(?:[?#].*)?$/i;

    const state = {
        running: false,
        controller: null,
        taskKeys: new Map(),
        images: [],
        files: new Set(),
        downloadInfo: new Map(),
        postedLinks: new Set(),
        missing: new Map(),
        unmappedFrames: new Map(),
        diagnosticOccurrences: 0,
        diagnosticIgnored: 0,
        resolutionStatus: 'Not run',
        wholeThread: false,
        scanStatus: 'Ready',
        resolved: false,
        videos: [],
        unresolved: [],
        seenImages: new Set(),
        seenVideos: new Set(),
        seenUnresolved: new Set(),
        pages: 0,
        posts: 0,
        hostTasks: [],
    };

    function normalizeUrl(value, base = location.href) {
        if (!value) return null;
        try {
            const url = new URL(String(value).trim(), base);
            if (!/^https?:$/i.test(url.protocol) || url.username || url.password) return null;
            return url.href;
        } catch {
            return null;
        }
    }

    function decodeHtml(text) {
        const el = document.createElement('textarea');
        el.innerHTML = text;
        return el.value;
    }

    function decodeBase64Url(value) {
        if (!value) return null;
        try {
            let s = value.replace(/-/g, '+').replace(/_/g, '/');
            while (s.length % 4) s += '=';
            const bytes = Uint8Array.from(atob(s), c => c.charCodeAt(0));
            return new TextDecoder().decode(bytes);
        } catch {
            return null;
        }
    }

    function unwrapSimpCityRedirect(rawUrl, anchor, base) {
        const absolute = normalizeUrl(rawUrl, base);
        if (!absolute) return null;

        try {
            const u = new URL(absolute);
            if (/^(?:www\.)?simpcity\.cr$/i.test(u.hostname) && /^\/redirect\/?$/i.test(u.pathname)) {
                const encoded = u.searchParams.get('to');
                const decoded = decodeBase64Url(encoded);
                const result = normalizeUrl(decoded, base);
                if (result) return result;
            }
        } catch {}

        if (new URL(absolute).hostname === new URL(base).hostname) {
            const visible = anchor?.textContent?.trim();
            if (/^https?:\/\/\S+$/i.test(visible)) return normalizeUrl(visible, base);
        }
        return absolute;
    }

    function stripCuckcapitalMedium(url) {
        if (!url) return null;
        return url.replace(/\.md(?=\.(?:avif|gif|jpe?g|png|webp)(?:[?#]|$))/i, '');
    }

    function largestSrcset(srcset, base) {
        if (!srcset) return null;
        const candidates = srcset.split(',').map(part => {
            const bits = part.trim().split(/\s+/);
            const url = normalizeUrl(bits[0], base);
            const score = bits[1] ? parseFloat(bits[1]) || 0 : 0;
            return { url, score };
        }).filter(x => x.url);
        candidates.sort((a, b) => b.score - a.score);
        return candidates[0]?.url || null;
    }

    function bestImageUrl(img, base) {
        if (!img) return null;
        const candidates = [
            img.getAttribute('data-url'),
            img.getAttribute('data-full-url'),
            img.getAttribute('data-src'),
            largestSrcset(img.getAttribute('srcset'), base),
            img.getAttribute('src'),
        ];
        for (const value of candidates) {
            const url = normalizeUrl(value, base);
            if (url) return url;
        }
        return null;
    }

    function isForumUiImage(img, url) {
        const cls = String(img?.className || '');
        const alt = String(img?.getAttribute('alt') || '');
        if (/avatar|smilie|emoji|reaction|icon/i.test(cls)) return true;
        if (img?.closest('.js-unfurl, [data-unfurl]') || /^:\w+:$/.test(alt)) return true;
        try {
            const h = new URL(url).hostname.toLowerCase();
            if (h === 'cdn.jsdelivr.net' && /twemoji/i.test(url)) return true;
        } catch {}
        return false;
    }

    function addImage(url) {
        if (state.controller?.signal.aborted) return;
        url = normalizeUrl(stripCuckcapitalMedium(url));
        if (!url || state.seenImages.has(url)) return;
        state.seenImages.add(url);
        state.images.push(url);
    }

    function addVideo(url) {
        if (state.controller?.signal.aborted) return;
        url = normalizeUrl(url);
        if (!url || state.seenVideos.has(url)) return;
        state.seenVideos.add(url);
        state.videos.push(url);
    }

    function addUnresolved(url, reason = '') {
        if (state.controller?.signal.aborted) return;
        url = normalizeUrl(url);
        if (!url || state.seenUnresolved.has(url)) return;
        state.seenUnresolved.add(url);
        state.unresolved.push({ url, reason });
    }

    function queueTask(task) {
        const key = `${task.type}|${task.id || (task.type === 'turbo' && turboIdFromUrl(task.url)) || task.url}`;
        const existing = state.taskKeys.get(key);
        if (existing) {
            if (task.frame) existing.frame = task.frame;
            return;
        }
        const queued = { ...task, key };
        state.hostTasks.push(queued);
        state.taskKeys.set(key, queued);
    }

    function threadBaseUrl(input = location.href) {
        const u = new URL(input);
        u.hash = '';
        u.search = '';
        u.pathname = u.pathname.replace(/\/page-\d+\/?$/i, '/');
        if (!u.pathname.endsWith('/')) u.pathname += '/';
        return u.href;
    }

    function lastVisiblePage(doc, base) {
        let last = 1;
        for (const link of doc.querySelectorAll('.pageNav-page a[href], a.pageNav-jump--next[href], link[rel="next"][href], a[rel="next"][href]')) {
            const href = normalizeUrl(link.getAttribute('href'), base);
            if (!href || threadBaseUrl(href) !== base) continue;
            const match = new URL(href).pathname.match(/\/page-(\d+)\/?$/);
            if (match) last = Math.max(last, Number(match[1]));
        }
        return last;
    }

    function checkActive(signal = state.controller?.signal) {
        if (signal?.aborted) throw new Error('Cancelled');
    }

    function wait(ms, signal = state.controller?.signal) {
        return new Promise((resolve, reject) => {
            if (signal?.aborted) return reject(new Error('Cancelled'));
            const finish = error => {
                clearTimeout(timer);
                signal?.removeEventListener('abort', abort);
                if (error) reject(error);
                else resolve();
            };
            const abort = () => finish(new Error('Cancelled'));
            const timer = setTimeout(() => finish(), ms);
            signal?.addEventListener('abort', abort, { once: true });
        });
    }

    async function fetchDocument(url) {
        const signal = state.controller?.signal;
        checkActive(signal);
        const here = new URL(location.href);
        const target = new URL(url);
        const samePage = here.origin === target.origin && here.pathname.replace(/\/$/, '') === target.pathname.replace(/\/$/, '') && here.search === target.search;
        if (samePage) return document;
        if (target.origin !== here.origin) throw new Error('Unexpected page origin');
        const controller = new AbortController();
        const abort = () => controller.abort();
        let timedOut = false;
        signal?.addEventListener('abort', abort, { once: true });
        const timer = setTimeout(() => { timedOut = true; controller.abort(); }, REQUEST_TIMEOUT_MS);
        try {
            checkActive(signal);
            const response = await fetch(url, {
                method: 'GET',
                credentials: 'include',
                cache: 'no-store',
                signal: controller.signal,
                headers: { 'Accept': 'text/html,application/xhtml+xml' },
            });
            if (!response.ok) throw new Error(`HTTP ${response.status}`);
            if (response.url && new URL(response.url).origin !== here.origin) throw new Error('Unexpected page origin');
            const text = await response.text();
            checkActive(signal);
            return new DOMParser().parseFromString(text, 'text/html');
        } catch (error) {
            if (timedOut) throw new Error('Page request timed out');
            checkActive(signal);
            throw error;
        } finally {
            clearTimeout(timer);
            signal?.removeEventListener('abort', abort);
        }
    }

    function isPostedShare(url) {
        if (/^(?:www\.)?(?:saint2|cyberdrop)\.cr$/i.test(url.hostname)) {
            return /^\/a\/[\w-]+\/?$/.test(url.pathname);
        }
        return /^(?:www\.)?gofile\.io$/i.test(url.hostname) && /^\/d\/[\w-]+\/?$/.test(url.pathname);
    }

    // Only allowlisted route words and file extensions enter shared diagnostics.
    // Never export actual path identifiers, query values, fragments, or post IDs.
    function diagnosticShape(u) {
        const route = /^(?:threads|attachments|album|albums|image|images|img|embed|file|files|folder|user|users|api|a|d|e|f|l|u|v)$/i;
        const path = u.pathname.split('/').map(part => {
            if (!part) return '';
            if (route.test(part)) return part.toLowerCase();
            const extension = part.match(/\.(?:avif|bmp|gif|jpe?g|jxl|png|webp|m4v|mkv|mov|mp4|mpeg|mpg|ogv|webm|m3u8|zip|rar|7z|pdf|txt)$/i)?.[0] || '';
            return '[redacted]' + extension.toLowerCase();
        }).join('/');
        return path + (u.search ? '?[redacted]' : '') + (u.hash ? '#[redacted]' : '');
    }

    function diagnosticCategory(u) {
        const host = u.hostname.toLowerCase().replace(/^www\./, '');
        if (/^(?:youtube(?:-nocookie)?\.com|youtu\.be|reddit\.com|x\.com|twitter\.com|kick\.com|twitch\.tv|patreon\.com|onlyfans\.com|loyalfans\.com|beacons\.ai)$/.test(host)
            && !/^\/embed\//.test(u.pathname)) return 'profile-or-social';
        if (/^(?:youtube(?:-nocookie)?\.com|youtu\.be)$/.test(host)) return 'external-player';
        if (BUNKR_HOST.test(host) || /^(?:goonbox\.cr|turbo\.cr|pixeldrain\.com|cyberdrop\.cr|saint2\.cr|gofile\.io)$/.test(host)) return 'known-host-unclassified';
        return 'unclassified';
    }

    function recordDiagnostic(u, kind) {
        state.diagnosticOccurrences++;
        const category = diagnosticCategory(u);
        if (category === 'profile-or-social') {
            state.diagnosticIgnored++;
            return;
        }
        let group = state.missing.get(u.hostname);
        if (!group) state.missing.set(u.hostname, group = new Map());
        let entry = group.get(u.href);
        if (!entry) group.set(u.href, entry = { shape: diagnosticShape(u), category, kinds: new Set(), occurrences: 0 });
        entry.kinds.add(kind);
        entry.occurrences++;
    }

    function summarizeDiagnostics(groups) {
        return [...groups].sort((a, b) => b[1].size - a[1].size || a[0].localeCompare(b[0])).map(([host, entries]) => {
            const patterns = new Map();
            let occurrences = 0;
            for (const entry of entries.values()) {
                const key = entry.category + '|' + entry.shape;
                let p = patterns.get(key);
                if (!p) patterns.set(key, p = { pattern: entry.shape, category: entry.category, unique_urls: 0, occurrences: 0, attributes: new Set() });
                p.unique_urls++;
                p.occurrences += entry.occurrences;
                occurrences += entry.occurrences;
                entry.kinds.forEach(k => p.attributes.add(k));
            }
            return {
                host, unique_urls: entries.size, occurrences,
                patterns: [...patterns.values()].map(p => ({ ...p, attributes: [...p.attributes].sort() }))
                    .sort((a, b) => b.unique_urls - a.unique_urls || a.pattern.localeCompare(b.pattern)),
            };
        });
    }

    function inspectPost(root, pageUrl, posted, handledImages) {
        const origin = new URL(pageUrl).origin;
        const source = new URL(pageUrl).pathname.match(/\/page-(\d+)\/?$/)?.[1] || '1';
        const recognized = new Set(posted.values());
        function record(url, kind) {
            if (!url || recognized.has(url)) return;
            const u = new URL(url);
            if (u.origin === origin && /^\/(?:threads|members|goto|posts|styles|data\/avatars)\//.test(u.pathname)) return;
            recordDiagnostic(u, kind);
        }
        for (const node of root.querySelectorAll('a[href], iframe, video, source, img, object[data], embed[src], [data-src], [data-url]')) {
            const tag = node.tagName.toLowerCase();
            if (tag === 'iframe' && !['src', 'data-src', 'data-url'].some(attr => normalizeUrl(node.getAttribute(attr), pageUrl))) {
                state.unmappedFrames.set(source, 1 + (state.unmappedFrames.get(source) || 0));
            }
            if (tag === 'img' && (handledImages.has(node) || node.closest('.js-unfurl, [data-unfurl]'))) continue;
            for (const attr of ['href', 'src', 'data-url', 'data-src', 'data']) {
                const raw = node.getAttribute(attr);
                if (!raw) continue;
                const url = attr === 'href' ? unwrapSimpCityRedirect(raw, node, pageUrl) : normalizeUrl(raw, pageUrl);
                if (!url || (tag === 'img' && isForumUiImage(node, url))) continue;
                // Some recognized embeds get a canonical URL. An unknown anchor may instead have contributed only its thumbnail.
                if (posted.has(node) && (posted.get(node) === url ||
                    ((tag === 'iframe' || tag === 'a') && /^(?:www\.)?(?:turbo|cyberdrop)\.cr$/.test(new URL(url).hostname)
                        && /\/(?:embed|e|v|d|f)\//.test(new URL(url).pathname)))) continue;
                record(url, tag + '[' + attr + ']');
            }
        }
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
        while (walker.nextNode()) {
            const node = walker.currentNode;
            if (node.parentElement?.closest('a, script, style, .js-unfurl')) continue;
            for (const match of node.nodeValue.matchAll(/https?:\/\/[^\s<>"']+/gi)) {
                record(normalizeUrl(match[0].replace(/[.,;!]+$/, ''), pageUrl), 'post text');
            }
        }
    }

    function diagnosticData() {
        const hosts = summarizeDiagnostics(state.missing);
        const failures = new Map();
        for (const item of state.unresolved) {
            // Aggregate only broad failure classes; never include raw remote error text.
            const reason = String(item.reason || '');
            const category = /timeout|timed out/i.test(reason) ? 'timeout' :
                /HTTP|network/i.test(reason) ? 'network-or-http' :
                /JSON/i.test(reason) ? 'response-format' :
                /YouTube player/i.test(reason) ? 'external-player' : 'other-unresolved';
            failures.set(category, (failures.get(category) || 0) + 1);
        }
        return {
            schema_version: 1,
            script_version: GM_info.script.version,
            scope: state.wholeThread ? 'whole-thread' : 'current-page',
            scan_status: state.scanStatus === 'Scan complete' ? 'complete' :
                state.scanStatus.startsWith('Cancelled') ? 'cancelled' :
                state.scanStatus.startsWith('Incomplete') ? 'incomplete' :
                state.running ? 'running' : 'not-run',
            pages: state.pages,
            posts: state.posts,
            recognized_source_links: state.postedLinks.size,
            unclassified_occurrences: state.diagnosticOccurrences,
            ignored_profile_or_social_occurrences: state.diagnosticIgnored,
            unique_unclassified_urls: hosts.reduce((sum, h) => sum + h.unique_urls, 0),
            hosts,
            frames_without_url: [...state.unmappedFrames.values()].reduce((sum, n) => sum + n, 0),
            resolution_status: state.resolutionStatus,
            unresolved_categories: Object.fromEntries(failures),
        };
    }

    function debugReport() {
        const d = diagnosticData();
        const lines = [
            'SimpCity media parser ' + d.script_version + ' | diagnostic schema ' + d.schema_version,
            'Scan: ' + d.scan_status + ' (' + d.scope + ')',
            d.pages + ' pages, ' + d.posts + ' posts, ' + d.recognized_source_links + ' recognized source links',
            d.hosts.length + ' hosts / ' + d.unique_unclassified_urls + ' unique unclassified URLs',
            d.unclassified_occurrences + ' unclassified observations (including ' + d.ignored_profile_or_social_occurrences + ' ignored profile/social observations)',
            'Frames without URL: ' + d.frames_without_url,
            'Resolution: ' + d.resolution_status,
        ];
        for (const h of d.hosts) {
            lines.push('', h.host + ' (' + h.unique_urls + ' unique; ' + h.occurrences + ' observations)');
            for (const p of h.patterns) {
                lines.push('  ' + p.pattern + ' | ' + p.category + ' | ' + p.unique_urls + ' unique / ' + p.occurrences + ' observations',
                    '    ' + p.attributes.join(', '));
            }
        }
        if (Object.keys(d.unresolved_categories).length) {
            lines.push('', 'Observed unresolved categories:');
            for (const [category, count] of Object.entries(d.unresolved_categories)) lines.push('  ' + category + ': ' + count);
        }
        return lines.join('\n');
    }

    function collectFromDocument(doc, pageUrl) {
        let roots = [...doc.querySelectorAll('article.message .message-userContent')];
        if (!roots.length) roots = [...doc.querySelectorAll('.message-userContent, .bbWrapper')];
        state.posts += roots.length;

        for (const root of roots) {
            const posted = new Map();
            const handledImages = new Set();
            function queuePosted(node, task) {
                let url = task.url;
                if (task.type === 'turbo') url = `https://turbo.cr/d/${turboIdFromUrl(url)}`;
                if (task.type === 'cyberdrop-file') url = `https://cyberdrop.cr/f/${task.id}`;
                posted.set(node, url);
                queueTask(task);
            }
            for (const wrapper of root.querySelectorAll('.js-lbImage[data-src]')) {
                const url = normalizeUrl(wrapper.getAttribute('data-src'), pageUrl);
                if (url && DIRECT_IMAGE_EXT.test(url)) {
                    posted.set(wrapper, url);
                    addImage(url);
                    wrapper.querySelectorAll('img').forEach(img => handledImages.add(img));
                }
            }

            for (const a of root.querySelectorAll('a[href]')) {
                const raw = a.getAttribute('href');
                const href = unwrapSimpCityRedirect(raw, a, pageUrl);
                if (!href) continue;

                let u;
                try { u = new URL(href); } catch { continue; }
                const host = u.hostname.toLowerCase();
                const path = u.pathname;
                const nestedImg = a.querySelector('img');
                const thumb = bestImageUrl(nestedImg, pageUrl);

                if (isPostedShare(u)) {
                    posted.set(a, href);
                    if (nestedImg) handledImages.add(nestedImg);
                    continue;
                }

                if (host === 'goonbox.cr' || host.endsWith('.goonbox.cr')) {
                    if (/\/(?:img|image)\//i.test(path)) {
                        posted.set(a, href);
                        if (thumb) {
                            const direct = stripCuckcapitalMedium(thumb);
                            if (direct !== thumb || DIRECT_IMAGE_EXT.test(direct)) {
                                addImage(direct);
                                handledImages.add(nestedImg);
                            } else {
                                queuePosted(a, { type: 'goonbox-image', url: href, fallback: thumb });
                            }
                        } else {
                            queuePosted(a, { type: 'goonbox-image', url: href });
                        }
                        continue;
                    }
                    if (/\/(?:a|album|albums)\//i.test(path)) {
                        queuePosted(a, { type: 'goonbox-album', url: href });
                        continue;
                    }
                }

                if (host === 'turbo.cr' || host.endsWith('.turbo.cr')) {
                    if (/\/(?:embed|v|d)\//i.test(path)) {
                        queuePosted(a, { type: 'turbo', url: href });
                        continue;
                    }
                }

                if (host === 'pixeldrain.com' || host.endsWith('.pixeldrain.com')) {
                    const single = path.match(/^\/u\/([^/?#]+)/i);
                    const list = path.match(/^\/l\/([^/?#]+)/i);
                    if (single) {
                        queuePosted(a, { type: 'pixeldrain-file', url: href, id: single[1] });
                        continue;
                    }
                    if (list) {
                        queuePosted(a, { type: 'pixeldrain-list', url: href });
                        continue;
                    }
                }

                if (host === 'cyberdrop.cr' || host.endsWith('.cyberdrop.cr')) {
                    const file = path.match(/^\/[ef]\/([^/?#]+)/i);
                    if (file) {
                        queuePosted(a, { type: 'cyberdrop-file', url: href, id: file[1] });
                        continue;
                    }
                }

                if (BUNKR_HOST.test(host)) {
                    const album = path.match(/^\/a\/([^/?#]+)/i);
                    const file = path.match(/^\/[fvid]\/([^/?#]+)/i);
                    if (album) {
                        queuePosted(a, { type: 'bunkr-album', url: href, id: album[1] });
                        continue;
                    }
                    if (file) {
                        queuePosted(a, { type: 'bunkr-media', url: href });
                        continue;
                    }
                }

                if (DIRECT_IMAGE_EXT.test(href)) {
                    posted.set(a, href);
                    addImage(href);
                    if (nestedImg) handledImages.add(nestedImg);
                    continue;
                }
                if (DIRECT_VIDEO_EXT.test(href)) {
                    posted.set(a, href);
                    addVideo(href);
                    continue;
                }

                if (nestedImg && thumb && !isForumUiImage(nestedImg, thumb)) {
                    if (/cuckcapital\.cr$/i.test(new URL(thumb).hostname) || DIRECT_IMAGE_EXT.test(thumb)) {
                        posted.set(a, thumb);
                        addImage(thumb);
                        handledImages.add(nestedImg);
                    }
                }
            }

            for (const iframe of root.querySelectorAll('iframe[src]')) {
                const src = normalizeUrl(iframe.getAttribute('src'), pageUrl);
                if (!src) continue;
                try {
                    const u = new URL(src);
                    if ((u.hostname === 'turbo.cr' || u.hostname.endsWith('.turbo.cr')) && /\/(?:embed|v|d)\//i.test(u.pathname)) {
                        queuePosted(iframe, { type: 'turbo', url: src, frame: iframe });
                        continue;
                    }
                    if (/^(?:www\.)?youtube(?:-nocookie)?\.com$/.test(u.hostname) && u.pathname.startsWith('/embed/')) {
                        addUnresolved(src, 'YouTube player');
                        continue;
                    }
                    if ((u.hostname === 'cyberdrop.cr' || u.hostname.endsWith('.cyberdrop.cr'))) {
                        const file = u.pathname.match(/^\/[ef]\/([^/?#]+)/i);
                        if (file) queuePosted(iframe, { type: 'cyberdrop-file', url: src, id: file[1] });
                    }
                } catch {}
            }

            for (const unfurl of root.querySelectorAll('[data-url]')) {
                const href = normalizeUrl(unfurl.getAttribute('data-url'), pageUrl);
                if (!href) continue;
                try {
                    const u = new URL(href);
                    const host = u.hostname.toLowerCase();
                    if (isPostedShare(u)) {
                        posted.set(unfurl, href);
                    } else if (BUNKR_HOST.test(host)) {
                        const album = u.pathname.match(/^\/a\/([^/?#]+)/i);
                        const file = u.pathname.match(/^\/[fvid]\/([^/?#]+)/i);
                        if (album) queuePosted(unfurl, { type: 'bunkr-album', url: href, id: album[1] });
                        else if (file) queuePosted(unfurl, { type: 'bunkr-media', url: href });
                    } else if (host === 'pixeldrain.com' && /^\/u\/([\w-]+)\/?$/.test(u.pathname)) {
                        queuePosted(unfurl, { type: 'pixeldrain-file', url: href, id: u.pathname.split('/')[2] });
                    } else if (host === 'cyberdrop.cr' || host.endsWith('.cyberdrop.cr')) {
                        const file = u.pathname.match(/^\/[ef]\/([^/?#]+)/i);
                        if (file) queuePosted(unfurl, { type: 'cyberdrop-file', url: href, id: file[1] });
                    }
                } catch {}
            }

            for (const video of root.querySelectorAll('video[src], video source[src]')) {
                const src = normalizeUrl(video.getAttribute('src'), pageUrl);
                if (src) {
                    posted.set(video, src);
                    addVideo(src);
                }
            }

            for (const img of root.querySelectorAll('img')) {
                if (handledImages.has(img) || img.closest('.js-unfurl, [data-unfurl]')) continue;
                const src = bestImageUrl(img, pageUrl);
                if (!src || isForumUiImage(img, src)) continue;
                try {
                    const host = new URL(src).hostname.toLowerCase();
                    if (host.endsWith('cuckcapital.cr')) {
                        posted.set(img, src);
                        addImage(src);
                    } else if (DIRECT_IMAGE_EXT.test(src)) {
                        posted.set(img, src);
                        addImage(src);
                    }
                } catch {}
            }
            for (const node of root.querySelectorAll('a, iframe, img, video, source, [data-url], .js-lbImage')) {
                if (posted.has(node)) state.postedLinks.add(posted.get(node));
            }
            inspectPost(root, pageUrl, posted, handledImages);
        }
    }

    function addMediaByMime(url, mime = '', name = '') {
        const lowerMime = String(mime || '').toLowerCase();
        const lowerName = String(name || '').toLowerCase();
        if (lowerMime.startsWith('image/') || DIRECT_IMAGE_EXT.test(lowerName) || DIRECT_IMAGE_EXT.test(url)) {
            addImage(url);
            return true;
        }
        if (lowerMime.startsWith('video/') || DIRECT_VIDEO_EXT.test(lowerName) || DIRECT_VIDEO_EXT.test(url)) {
            addVideo(url);
            return true;
        }
        return false;
    }

    let activeRequests = 0;
    const requestQueue = [];

    function drainRequestQueue() {
        while (activeRequests < REQUEST_CONCURRENCY && requestQueue.length) {
            const entry = requestQueue.shift();
            entry.signal?.removeEventListener('abort', entry.abort);
            if (entry.signal?.aborted) {
                entry.reject(new Error('Cancelled'));
                continue;
            }
            activeRequests++;
            let released = false;
            entry.resolve(() => {
                if (released) return;
                released = true;
                activeRequests--;
                drainRequestQueue();
            });
        }
    }

    function acquireRequestSlot(signal) {
        return new Promise((resolve, reject) => {
            if (signal?.aborted) return reject(new Error('Cancelled'));
            const entry = { signal, resolve, reject };
            entry.abort = () => {
                const index = requestQueue.indexOf(entry);
                if (index !== -1) requestQueue.splice(index, 1);
                reject(new Error('Cancelled'));
            };
            signal?.addEventListener('abort', entry.abort, { once: true });
            requestQueue.push(entry);
            drainRequestQueue();
        });
    }

    async function gmRequest(options) {
        const signal = state.controller?.signal;
        const release = await acquireRequestSlot(signal);
        try {
            checkActive(signal);
            return await new Promise((resolve, reject) => {
                let handle, settled = false;
                const finish = (error, response) => {
                    if (settled) return;
                    settled = true;
                    signal?.removeEventListener('abort', abort);
                    if (error) reject(error);
                    else resolve(response);
                };
                const abort = () => {
                    try { handle?.abort(); } catch {}
                    finish(new Error('Cancelled'));
                };
                signal?.addEventListener('abort', abort, { once: true });
                try {
                    handle = GM_xmlhttpRequest({
                        method: options.method || 'GET',
                        url: options.url,
                        headers: options.headers || {},
                        timeout: options.timeout || REQUEST_TIMEOUT_MS,
                        responseType: options.responseType || 'text',
                        data: options.data,
                        onload: response => finish(null, response),
                        onerror: () => finish(new Error('Network error')),
                        ontimeout: () => finish(new Error('Request timed out')),
                        onabort: () => finish(new Error('Cancelled')),
                    });
                } catch (error) { finish(error); }
                if (signal?.aborted) abort();
            });
        } finally {
            release();
        }
    }

    async function gmJson(url, headers = {}, options = {}) {
        const response = await gmRequest({ url, headers, ...options });
        if (response.status < 200 || response.status >= 300) throw new Error(`HTTP ${response.status}`);
        try { return JSON.parse(response.responseText); }
        catch { throw new Error('Invalid JSON response'); }
    }

    function goonboxIdFromUrl(url) {
        try {
            const m = new URL(url).pathname.match(/\/(?:img|image|images)\/([^/?#]+)/i);
            return m?.[1] || null;
        } catch { return null; }
    }

    function goonboxAlbumIdFromUrl(url) {
        try {
            const m = new URL(url).pathname.match(/\/(?:a|album|albums)\/([^/?#]+)/i);
            return m?.[1] || null;
        } catch { return null; }
    }

    function getGoonboxOriginal(data) {
        const candidates = [
            data?.image?.original_url,
            data?.data?.image?.original_url,
            data?.data?.original_url,
            data?.original_url,
            data?.image?.url,
            data?.data?.url,
            data?.url,
            data?.image?.medium_url,
            data?.medium_url,
        ];
        return candidates.find(x => typeof x === 'string' && /^https?:\/\//i.test(x)) || null;
    }

    async function resolveGoonboxImage(task) {
        const id = goonboxIdFromUrl(task.url);
        if (!id) {
            if (task.fallback) addImage(task.fallback);
            else addUnresolved(task.url, 'Could not read Goonbox image ID');
            return;
        }

        const endpoints = [
            `https://goonbox.cr/api/images/${encodeURIComponent(id)}`,
            `https://goonbox.cr/api/image/${encodeURIComponent(id)}`,
        ];

        for (const endpoint of endpoints) {
            try {
                const data = await gmJson(endpoint, { 'Accept': 'application/json' });
                const original = getGoonboxOriginal(data);
                if (original) {
                    addImage(original);
                    return;
                }
            } catch {}
        }

        if (task.fallback) addImage(task.fallback);
        else addUnresolved(task.url, 'Goonbox API did not return an original URL');
    }

    function normalizeGoonboxImageObject(img) {
        if (!img || typeof img !== 'object') return null;
        return img.original_url || img.url || img.src || img.medium_url || img.thumb_url || null;
    }

    async function resolveGoonboxAlbum(task) {
        const id = goonboxAlbumIdFromUrl(task.url);
        if (!id) {
            addUnresolved(task.url, 'Could not read Goonbox album ID');
            return;
        }

        let found = 0;
        for (let page = 1; page <= 500; page++) {
            let data;
            try {
                data = await gmJson(`https://goonbox.cr/api/albums/${encodeURIComponent(id)}/images?page=${page}`, { 'Accept': 'application/json' });
            } catch (error) {
                if (page === 1) addUnresolved(task.url, `Goonbox album API failed: ${error.message}`);
                break;
            }

            const images = data?.images || data?.data?.images || data?.data || [];
            const list = Array.isArray(images) ? images : [];
            if (!list.length) break;

            for (const img of list) {
                const direct = normalizeGoonboxImageObject(img);
                if (direct) {
                    addImage(direct);
                    found++;
                }
            }

            const lastPage = Number(data?.last_page || data?.meta?.last_page || data?.pagination?.last_page || 0);
            const hasMore = data?.has_more ?? data?.meta?.has_more;
            if ((lastPage && page >= lastPage) || hasMore === false) break;
        }

        if (!found && !state.seenUnresolved.has(task.url)) addUnresolved(task.url, 'Goonbox album contained no resolvable images');
    }

    function turboIdFromUrl(url) {
        try {
            const m = new URL(url).pathname.match(/\/(?:embed|v|d)\/([^/?#]+)/i);
            return m?.[1] || null;
        } catch { return null; }
    }

    function loadedTurboUrl(task) {
        const frame = task.frame;
        if (!frame || frame.ownerDocument !== document || !frame.contentWindow) return null;
        const origin = new URL(task.url).origin;
        return new Promise(resolve => {
            function finish(url) {
                clearTimeout(timer);
                window.removeEventListener('message', receive);
                resolve(url);
            }
            function receive(event) {
                if (event.source !== frame.contentWindow || event.origin !== origin
                    || event.data?.type !== turboMessage) return;
                const url = event.data.url;
                if (typeof url !== 'string' || !/^https?:\/\//i.test(url)) return finish(null);
                const expiry = Number(new URL(url).searchParams.get('exp'));
                finish(expiry && expiry < Date.now() / 1000 + 60 ? null : url);
            }
            const timer = setTimeout(() => finish(null), 500);
            window.addEventListener('message', receive);
            frame.contentWindow.postMessage(turboMessage, origin);
        });
    }

    async function resolveTurbo(task) {
        const id = turboIdFromUrl(task.url);
        if (!id) {
            addUnresolved(task.url, 'Could not read Turbo video ID');
            return;
        }
        function addDownload(url) {
            url = normalizeUrl(url);
            if (!url) throw new Error('Invalid player URL');
            const filename = new URL(url).searchParams.get('fn') || '';
            state.downloadInfo.set(url, { referer: `https://turbo.cr/embed/${id}`, filename });
            addVideo(url);
        }
        try {
            const loaded = await loadedTurboUrl(task);
            if (loaded) {
                addDownload(loaded);
                return;
            }
            const data = await gmJson(`https://turbo.cr/api/sign?v=${encodeURIComponent(id)}`, {
                'Accept': 'application/json',
                'Referer': `https://turbo.cr/embed/${id}`,
                'Origin': 'https://turbo.cr',
            });
            const direct = data?.url || data?.data?.url;
            if (data?.success !== false && typeof direct === 'string' && /^https?:\/\//i.test(direct)) {
                addDownload(direct);
                return;
            }
            throw new Error(data?.message || 'No signed URL returned');
        } catch (error) {
            try {
                const embed = `https://turbo.cr/embed/${encodeURIComponent(id)}`;
                const response = await gmRequest({ url: embed });
                if (response.status !== 200) throw new Error(`HTTP ${response.status}`);
                const doc = new DOMParser().parseFromString(response.responseText, 'text/html');
                const source = doc.querySelector('video[src], video source[src]');
                const url = normalizeUrl(source?.getAttribute('src'), embed);
                if (!url) throw new Error('Player contains no download URL');
                addDownload(url);
            } catch (fallbackError) {
                addUnresolved(task.url, `Turbo: ${error.message}. ${fallbackError.message}`);
            }
        }
    }

    async function resolvePixeldrainFile(task) {
        const id = task.id;
        if (!id) {
            addUnresolved(task.url, 'Could not read Pixeldrain file ID');
            return;
        }
        try {
            const data = await gmJson(`https://pixeldrain.com/api/file/${encodeURIComponent(id)}/info`, { 'Accept': 'application/json' });
            const direct = `https://pixeldrain.com/api/file/${encodeURIComponent(id)}`;
            state.downloadInfo.set(direct, { filename: data?.name || '' });
            if (!addMediaByMime(direct, data?.mime_type || '', data?.name || '')) state.files.add(direct);
        } catch (error) {
            state.files.add(`https://pixeldrain.com/api/file/${encodeURIComponent(id)}`);
        }
    }

    async function resolvePixeldrainList(task) {
        let id;
        try { id = new URL(task.url).pathname.match(/^\/l\/([^/?#]+)/i)?.[1]; }
        catch {}
        if (!id) {
            addUnresolved(task.url, 'Could not read Pixeldrain list ID');
            return;
        }

        try {
            const data = await gmJson(`https://pixeldrain.com/api/list/${encodeURIComponent(id)}`, { 'Accept': 'application/json' });
            const files = Array.isArray(data?.files) ? data.files : [];
            if (!files.length) throw new Error('List contains no files');
            for (const file of files) {
                const fileId = file?.id;
                if (!fileId) continue;
                addMediaByMime(
                    `https://pixeldrain.com/api/file/${encodeURIComponent(fileId)}`,
                    file?.mime_type || file?.mimetype || '',
                    file?.name || ''
                );
            }
        } catch (error) {
            addUnresolved(task.url, `Pixeldrain list API failed: ${error.message}`);
        }
    }

    function decodeBase64Bytes(value) {
        try {
            return Uint8Array.from(atob(String(value || '')), c => c.charCodeAt(0));
        } catch {
            return null;
        }
    }

    function decryptBunkrUrl(data) {
        const raw = data?.url;
        if (typeof raw !== 'string' || !raw) return null;
        if (!data?.encrypted) return raw;

        const timestamp = Number(data?.timestamp);
        if (!Number.isFinite(timestamp)) return null;
        const key = new TextEncoder().encode(`SECRET_KEY_${Math.floor(timestamp / 3600)}`);
        const encrypted = decodeBase64Bytes(raw);
        if (!encrypted || !key.length) return null;

        const decoded = new Uint8Array(encrypted.length);
        for (let i = 0; i < encrypted.length; i++) decoded[i] = encrypted[i] ^ key[i % key.length];
        try {
            return new TextDecoder().decode(decoded);
        } catch {
            return null;
        }
    }

    async function resolveCyberdrop(task) {
        const id = task.id || (() => {
            try { return new URL(task.url).pathname.match(/^\/[ef]\/([^/?#]+)/i)?.[1] || null; }
            catch { return null; }
        })();

        if (!id) {
            addUnresolved(task.url, 'Could not read CyberDrop file ID');
            return;
        }

        try {
            const info = await gmJson(`https://api.cyberdrop.cr/api/file/info/${encodeURIComponent(id)}`, { 'Accept': 'application/json' });
            const authUrl = normalizeUrl(info?.auth_url) || `https://api.cyberdrop.cr/api/file/auth/${encodeURIComponent(id)}`;
            const auth = await gmJson(authUrl, { 'Accept': 'application/json' });
            const direct = auth?.url || auth?.data?.url;
            if (typeof direct !== 'string' || !/^https?:\/\//i.test(direct)) throw new Error('No authorized URL returned');

            const mime = info?.mime_type || info?.mime || info?.type || '';
            const name = info?.name || info?.filename || info?.file_name || '';
            if (!addMediaByMime(direct, mime, name)) {
                addVideo(direct);
            }
        } catch (error) {
            addUnresolved(task.url, `CyberDrop direct URL failed: ${error.message}`);
        }
    }

    async function resolveBunkrFileId(dataId, sourceUrl, name = '') {
        const id = String(dataId || '').trim();
        if (!/^\d+$/.test(id)) {
            addUnresolved(sourceUrl, 'Could not read Bunkr file ID');
            return false;
        }

        try {
            const referer = `https://get.bunkrr.su/file/${id}`;
            const data = await gmJson('https://apidl.bunkr.ru/api/_001_v2', {
                'Accept': 'application/json',
                'Content-Type': 'application/json',
                'Referer': referer,
                'Origin': 'https://get.bunkrr.su',
            }, {
                method: 'POST',
                data: JSON.stringify({ id }),
            });

            const direct = decryptBunkrUrl(data);
            if (!direct || !/^https?:\/\//i.test(direct)) throw new Error('No direct URL returned');
            const filename = name || data?.name || data?.filename || '';
            state.downloadInfo.set(normalizeUrl(direct), { referer, filename });
            if (!addMediaByMime(direct, data?.mime_type || data?.mime || '', filename)) {
                state.files.add(direct);
            }
            return true;
        } catch (error) {
            addUnresolved(sourceUrl, `Bunkr direct URL failed: ${error.message}`);
            return false;
        }
    }

    async function resolveBunkrAlbum(task) {
        try {
            const albumUrl = task.url.includes('?') ? `${task.url}&advanced=1` : `${task.url}?advanced=1`;
            const response = await gmRequest({
                url: albumUrl,
                headers: { 'Accept': 'text/html,application/xhtml+xml' },
            });
            if (response.status < 200 || response.status >= 300) throw new Error(`HTTP ${response.status}`);

            const page = response.responseText || '';
            const block = page.match(/window\.albumFiles\s*=\s*\[([\s\S]*?)<\/script>/i)?.[1] || '';
            const entries = [...block.matchAll(/\bid\s*:\s*(\d+)[\s\S]*?\boriginal\s*:\s*(['"])(.*?)\2/gi)]
                .map(m => ({ id: m[1], name: decodeHtml(m[3].replace(/\\'/g, "'").replace(/\\\"/g, '"')) }));

            let ids = entries;
            if (!ids.length) {
                ids = [...block.matchAll(/\bid\s*:\s*(\d+)/gi)].map(m => ({ id: m[1], name: '' }));
            }
            if (!ids.length) {
                const doc = new DOMParser().parseFromString(page, 'text/html');
                const links = new Set();
                for (const anchor of doc.querySelectorAll('a[href]')) {
                    const href = normalizeUrl(anchor.getAttribute('href'), response.finalUrl || task.url);
                    if (!href) continue;
                    const u = new URL(href);
                    if (BUNKR_HOST.test(u.hostname) && /^\/[fvid]\/[\w-]+\/?$/.test(u.pathname)) {
                        links.add(u.origin + u.pathname);
                    }
                }
                if (!links.size) throw new Error('No files found in album data');
                await runPool([...links], url => resolveBunkrMedia({ url }), 6);
                return;
            }

            await runPool(ids, item => resolveBunkrFileId(item.id, task.url, item.name), Math.min(REQUEST_CONCURRENCY, 6));
        } catch (error) {
            addUnresolved(task.url, `Bunkr album failed: ${error.message}`);
        }
    }

    async function resolveBunkrMedia(task) {
        try {
            const response = await gmRequest({
                url: task.url,
                headers: { 'Accept': 'text/html,application/xhtml+xml' },
            });
            if (response.status < 200 || response.status >= 300) throw new Error(`HTTP ${response.status}`);
            const page = response.responseText || '';
            const dataId = page.match(/data-file-id=["'](\d+)["']/i)?.[1];
            const name = decodeHtml(page.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i)?.[1]?.replace(/<[^>]+>/g, '') || '');
            if (!dataId) throw new Error('No file ID found');
            await resolveBunkrFileId(dataId, task.url, name);
        } catch (error) {
            addUnresolved(task.url, `Bunkr media page failed: ${error.message}`);
        }
    }

    async function runPool(items, worker, concurrency = REQUEST_CONCURRENCY) {
        const signal = state.controller?.signal;
        let index = 0;
        let firstError;
        const runners = Array.from({ length: Math.min(concurrency, items.length) }, async () => {
            while (!signal?.aborted && !firstError) {
                const current = index++;
                if (current >= items.length) return;
                try { await worker(items[current], current, items.length); }
                catch (error) { firstError ||= error; }
            }
        });
        await Promise.allSettled(runners);
        checkActive(signal);
        if (firstError) throw firstError;
    }

    async function resolveTask(task) {
        if (task.type === 'goonbox-image') return resolveGoonboxImage(task);
        if (task.type === 'goonbox-album') return resolveGoonboxAlbum(task);
        if (task.type === 'turbo') return resolveTurbo(task);
        if (task.type === 'pixeldrain-file') return resolvePixeldrainFile(task);
        if (task.type === 'pixeldrain-list') return resolvePixeldrainList(task);
        if (task.type === 'cyberdrop-file') return resolveCyberdrop(task);
        if (task.type === 'bunkr-album') return resolveBunkrAlbum(task);
        if (task.type === 'bunkr-media') return resolveBunkrMedia(task);
    }

    function resetState() {
        state.images = [];
        state.files.clear();
        state.downloadInfo.clear();
        state.postedLinks.clear();
        state.missing.clear();
        state.unmappedFrames.clear();
        state.diagnosticOccurrences = 0;
        state.diagnosticIgnored = 0;
        state.resolutionStatus = 'Not run';
        state.resolved = false;
        state.videos = [];
        state.unresolved = [];
        state.seenImages = new Set();
        state.seenVideos = new Set();
        state.seenUnresolved = new Set();
        state.pages = 0;
        state.posts = 0;
        state.hostTasks = [];
        state.taskKeys.clear();
    }

    function setStatus(text) {
        const el = document.getElementById('sc-omlp-status');
        if (el) el.textContent = text;
    }

    async function parseThread(wholeThread = false, view = 'posted') {
        if (state.running) return;
        state.running = true;
        state.controller = new AbortController();
        const signal = state.controller.signal;
        resetState();
        state.wholeThread = wholeThread;
        state.scanStatus = 'Scanning';
        renderResults(view);
        setStatus('Starting...');
        setButtonBusy(true);

        try {
            const base = threadBaseUrl();
            let last = wholeThread ? lastVisiblePage(document, base) : 1;
            for (let page = 1; page <= last; page++) {
                if (page > 1) {
                    setStatus(`Waiting 1 second before page ${page} of ${last}...`);
                    await wait(1000, signal);
                }
                checkActive(signal);
                const url = wholeThread ? (page === 1 ? base : base + 'page-' + page) : location.href;
                setStatus(wholeThread ? `Reading page ${page} of ${last}...` : 'Reading current page...');
                const doc = await fetchDocument(url);
                checkActive(signal);
                const displayed = Number(doc.querySelector('.pageNav-page--current')?.textContent.trim());
                if (wholeThread && displayed > 0 && displayed !== page) {
                    throw new Error(`Forum returned page ${displayed}`);
                }
                const before = state.posts;
                collectFromDocument(doc, url);
                if (state.posts === before) throw new Error('No forum posts found');
                state.pages++;
                if (wholeThread) last = Math.max(last, lastVisiblePage(doc, base));
            }

            state.scanStatus = 'Scan complete';
            renderResults(document.getElementById('sc-omlp-panel').dataset.mode);
            setStatus(`${state.pages} page(s), ${state.posts} post(s)`);
        } catch (error) {
            state.scanStatus = signal.aborted ? `Cancelled after ${state.pages} page(s)` : `Incomplete on page ${state.pages + 1}: ${error.message}`;
            renderResults(document.getElementById('sc-omlp-panel').dataset.mode);
            setStatus(signal.aborted ? state.scanStatus : `Stopped on ${wholeThread ? 'page ' + (state.pages + 1) : 'current page'}: ${error.message}. ${state.pages} page(s) collected.`);
            if (!signal.aborted) console.error('[SimpCity Original Media Parser]', error);
        } finally {
            state.running = false;
            state.controller = null;
            setButtonBusy(false);
        }
    }

    async function selectView(mode) {
        if (state.running) return;
        renderResults(mode);
        if (mode === 'debug' || mode === 'posted' || state.resolved || !state.pages) return;
        state.running = true;
        state.controller = new AbortController();
        const signal = state.controller.signal;
        state.resolutionStatus = 'Running';
        setButtonBusy(true);
        try {
            let completed = 0;
            await runPool(state.hostTasks, async task => {
                await resolveTask(task);
                if (!signal.aborted) setStatus(`Resolving host links ${++completed}/${state.hostTasks.length}...`);
            });
            checkActive(signal);
            state.resolved = true;
            state.resolutionStatus = 'Finished (see unresolved count)';
            renderResults(document.getElementById('sc-omlp-panel').dataset.mode);
            setStatus(`${state.pages} page(s), ${state.posts} post(s)`);
        } catch (error) {
            state.resolutionStatus = signal.aborted ? 'Cancelled' : 'Failed';
            renderResults(mode);
            setStatus(signal.aborted ? 'Resolution cancelled; results may be incomplete' : `Error: ${error.message}`);
        } finally {
            state.running = false;
            state.controller = null;
            setButtonBusy(false);
        }
    }

    function getView(mode) {
        if (mode === 'posted') return [...state.postedLinks];
        if (mode === 'images') return state.images.slice();
        if (mode === 'videos') return state.videos.slice();
        if (mode === 'unresolved') return state.unresolved.map(x => x.url);
        return [...new Set([...state.images, ...state.videos, ...state.files])];
    }

    function renderResults(mode = 'posted') {
        const panel = document.getElementById('sc-omlp-panel');
        const textarea = document.getElementById('sc-omlp-output');
        const meta = document.getElementById('sc-omlp-meta');
        if (!panel || !textarea || !meta) return;

        panel.dataset.mode = mode;
        panel.querySelector('#sc-omlp-aria2').disabled = state.running || mode === 'unresolved' || mode === 'posted';
        panel.querySelector('#sc-omlp-aria2').textContent = mode === 'debug' ? 'Save JSON' : 'Save for aria2';
        const urls = mode === 'debug' ? [] : getView(mode);
        textarea.value = mode === 'debug' ? debugReport() : urls.join('\n');
        panel.querySelector('#sc-omlp-save').textContent = 'Save TXT';
        meta.textContent = mode === 'debug' ? `${state.missing.size} hosts | ${state.scanStatus === 'Scan complete' ? 'Complete' : 'Incomplete / not scanned'}` : mode === 'posted' ? `${urls.length} URL(s)` : `${urls.length} URL(s) | Images: ${state.images.length} | Videos: ${state.videos.length} | Other files: ${state.files.size} | Unresolved: ${state.unresolved.length}`;

        for (const b of panel.querySelectorAll('[data-view]')) {
            b.classList.toggle('sc-omlp-active', b.dataset.view === mode);
        }

        const unresolvedBox = document.getElementById('sc-omlp-unresolved-details');
        if (unresolvedBox) {
            unresolvedBox.textContent = mode === 'unresolved'
                ? state.unresolved.map(x => x.reason ? `${x.url}\n  ${x.reason}` : x.url).join('\n\n')
                : '';
            unresolvedBox.style.display = mode === 'unresolved' && state.unresolved.length ? 'block' : 'none';
        }
    }

    async function copyCurrent() {
        if (state.running) return;
        const textarea = document.getElementById('sc-omlp-output');
        if (!textarea) return;
        const text = textarea.value;
        try {
            if (navigator.clipboard?.writeText) await navigator.clipboard.writeText(text);
            else GM_setClipboard(text, 'text');
            setStatus(document.getElementById('sc-omlp-panel')?.dataset.mode === 'debug' ? 'Copied report' : `Copied ${text ? text.split('\n').length : 0} URL(s)`);
        } catch {
            GM_setClipboard(text, 'text');
            setStatus('Copied');
        }
    }

    function aria2Input(urls) {
        return urls.map(url => {
            const info = state.downloadInfo.get(url) || {};
            const lines = [url];
            if (info.referer) lines.push('  referer=' + info.referer);
            const filename = String(info.filename || '').replace(/[<>:"/\\|?*\x00-\x1f\x7f]/g, '_')
                .trim().replace(/[. ]+$/, '');
            if (filename && !/^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)/i.test(filename)) {
                lines.push('  out=' + filename);
            }
            return lines.join('\r\n');
        }).join('\r\n');
    }

    function saveCurrent(aria2 = false) {
        if (state.running) return;
        const textarea = document.getElementById('sc-omlp-output');
        if (!textarea) return;
        const mode = document.getElementById('sc-omlp-panel')?.dataset.mode || 'all';
        const title = document.querySelector('h1')?.textContent?.trim().replace(/[\\/:*?"<>|]+/g, '_') || 'SimpCity';
        if (aria2 && (mode === 'unresolved' || mode === 'posted')) return;
        const json = aria2 && mode === 'debug';
        const body = json ? JSON.stringify(diagnosticData(), null, 2) : aria2 ? aria2Input(getView(mode)) : textarea.value;
        const blob = new Blob([body + (body ? '\n' : '')], { type: json ? 'application/json;charset=utf-8' : 'text/plain;charset=utf-8' });
        const a = document.createElement('a');
        a.href = URL.createObjectURL(blob);
        a.download = mode === 'debug' ? (json ? 'SimpCity-host-report.json' : 'SimpCity-host-report.txt') : aria2 ? `SimpCity-${mode}.aria2.txt` : `${title} - ${mode} media URLs.txt`;
        document.body.appendChild(a);
        a.click();
        a.remove();
        setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    }

    function setButtonBusy(busy) {
        const panel = document.getElementById('sc-omlp-panel');
        if (!panel) return;
        for (const button of panel.querySelectorAll('button:not(#sc-omlp-close)')) {
            button.disabled = busy || (button.id === 'sc-omlp-aria2' && ['unresolved', 'posted'].includes(panel.dataset.mode));
        }
        panel.querySelector('#sc-omlp-close').textContent = busy ? 'Cancel & close' : 'Close';
        panel.setAttribute('aria-busy', String(busy));
    }

    function createUi() {
        if (document.getElementById('sc-omlp-run')) return;

        const style = document.createElement('style');
        style.textContent = `
#sc-omlp-run{position:fixed;right:18px;bottom:18px;z-index:2147483646;border:0;border-radius:8px;padding:11px 15px;font:600 14px/1.2 Arial,sans-serif;cursor:pointer;background:#2f6fed;color:#fff;box-shadow:0 4px 18px rgba(0,0,0,.35)}
#sc-omlp-run:disabled{opacity:.65;cursor:wait}
#sc-omlp-panel{display:none;position:fixed;inset:5vh 5vw;z-index:2147483647;background:#1d1d1d;color:#eee;border:1px solid #555;border-radius:10px;box-shadow:0 12px 50px rgba(0,0,0,.65);padding:14px;font:14px/1.35 Arial,sans-serif}
#sc-omlp-panel.sc-omlp-open{display:flex;flex-direction:column;gap:10px}
#sc-omlp-head{display:flex;gap:8px;align-items:center;flex-wrap:wrap}
#sc-omlp-head strong{font-size:16px;margin-right:auto}
#sc-omlp-panel button{border:1px solid #666;border-radius:6px;padding:7px 10px;background:#333;color:#eee;cursor:pointer}
#sc-omlp-panel button:disabled{opacity:.45;cursor:default}
#sc-omlp-panel button:not(:disabled):hover,#sc-omlp-panel button.sc-omlp-active{background:#2f6fed;border-color:#2f6fed;color:#fff}
#sc-omlp-output{width:100%;flex:1;min-height:45vh;box-sizing:border-box;resize:none;background:#111;color:#e8e8e8;border:1px solid #555;border-radius:6px;padding:10px;font:12px/1.45 Consolas,monospace;white-space:pre}
#sc-omlp-status,#sc-omlp-meta{color:#bbb}
#sc-omlp-unresolved-details{display:none;max-height:18vh;overflow:auto;white-space:pre-wrap;background:#151515;border:1px solid #444;border-radius:6px;padding:8px;color:#e7ad66;font:12px/1.4 Consolas,monospace}
#sc-omlp-note{color:#d7b46a;font-size:12px}
`;
        document.head.appendChild(style);

        const run = document.createElement('button');
        run.id = 'sc-omlp-run';
        run.type = 'button';
        run.textContent = 'Open Media Links';
        run.addEventListener('click', openPanel);
        document.body.appendChild(run);

        const panel = document.createElement('div');
        panel.id = 'sc-omlp-panel';
        panel.dataset.mode = 'posted';
        panel.setAttribute('role', 'dialog');
        panel.setAttribute('aria-label', SCRIPT_NAME);
        panel.innerHTML = `
<div id="sc-omlp-head">
  <strong>${SCRIPT_NAME}</strong>
  <button type="button" id="sc-omlp-thread">Scan Entire Thread</button>
  <button type="button" id="sc-omlp-page">Scan Current Page</button>
  <button type="button" data-view="debug">Debug Thread</button>
  <button type="button" data-view="posted" class="sc-omlp-active">Source links</button>
  <button type="button" data-view="all">Direct URLs</button>
  <button type="button" data-view="images">Images</button>
  <button type="button" data-view="videos">Videos</button>
  <button type="button" data-view="unresolved">Unresolved</button>
  <button type="button" id="sc-omlp-copy">Copy</button>
  <button type="button" id="sc-omlp-save">Save TXT</button>
  <button type="button" id="sc-omlp-aria2">Save for aria2</button>
  <button type="button" id="sc-omlp-close">Close</button>
</div>
<div id="sc-omlp-status" role="status" aria-live="polite">Ready</div>
<div id="sc-omlp-meta">0 URL(s)</div>
<textarea id="sc-omlp-output" spellcheck="false" readonly></textarea>
<div id="sc-omlp-unresolved-details"></div>
<div id="sc-omlp-note">Turbo direct video URLs are signed and may expire. Re-run the parser to refresh them.</div>`;
        document.body.appendChild(panel);
        setButtonBusy(false);

        for (const b of panel.querySelectorAll('[data-view]')) {
            b.addEventListener('click', () => {
                if (b.dataset.view === 'debug' && (!state.wholeThread || state.scanStatus !== 'Scan complete') && !state.running) parseThread(true, 'debug');
                else selectView(b.dataset.view);
            });
        }
        panel.querySelector('#sc-omlp-thread').addEventListener('click', () => parseThread(true));
        panel.querySelector('#sc-omlp-page').addEventListener('click', () => parseThread(false));
        panel.querySelector('#sc-omlp-copy').addEventListener('click', copyCurrent);
        panel.querySelector('#sc-omlp-save').addEventListener('click', () => saveCurrent());
        panel.querySelector('#sc-omlp-aria2').addEventListener('click', () => saveCurrent(true));
        function closePanel() {
            if (state.running) {
                setStatus('Cancelling...');
                state.controller?.abort();
            }
            panel.classList.remove('sc-omlp-open');
            run.focus();
        }
        panel.querySelector('#sc-omlp-close').addEventListener('click', closePanel);
        document.addEventListener('keydown', event => {
            if (event.key !== 'Escape' || !panel.classList.contains('sc-omlp-open')) return;
            event.preventDefault();
            event.stopPropagation();
            closePanel();
        }, true);
    }

    function openPanel() {
        const panel = document.getElementById('sc-omlp-panel');
        if (!panel) return;
        panel.classList.add('sc-omlp-open');
        panel.querySelector('#sc-omlp-close')?.focus();
    }

    createUi();
})();
