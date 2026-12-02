// ==UserScript==
// @name         RuTracker - Bulk Torrent Downloader
// @namespace    https://github.com/karpuzikov/userscripts
// @version      1.0.1
// @description  Download all .torrent metadata files from your RuTracker torrent listing, across every page, into a selected folder.
// @match        https://rutracker.org/forum/tracker.php*
// @homepageURL  https://github.com/karpuzikov/userscripts/tree/main/browser-tools/rutracker-bulk-torrent-downloader
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rutracker-bulk-torrent-downloader/RuTracker_Bulk_Torrent_Downloader.user.js
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/rutracker-bulk-torrent-downloader/RuTracker_Bulk_Torrent_Downloader.user.js
// @grant        none
// @run-at       document-idle
// ==/UserScript==

(() => {
    'use strict';
    const params = new URLSearchParams(location.search);
    if (!params.has('rid') && !(params.has('pid') && params.has('search_id'))) return;
    const table = document.querySelector('#tor-tbl');
    if (!table || !table.querySelector('a.tr-dl')) return;

    const bar = document.createElement('div');
    bar.style.cssText = 'display:flex;align-items:center;gap:10px;flex-wrap:wrap;padding:6px 0';
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = 'Download all torrents';
    button.className = 'bold';
    const status = document.createElement('span');
    status.setAttribute('role', 'status');
    status.style.cssText = 'white-space:pre-wrap;overflow-wrap:anywhere';
    bar.append(button, status);
    table.before(bar);
    let controller = null;

    function readPage(doc, base, torrents, pages) {
        const links = doc.querySelectorAll('#tor-tbl a.tr-dl[href]');
        if (!links.length) throw new Error('No torrent links. Check login or search session.');
        for (const a of links) {
            const url = new URL(a.getAttribute('href'), base);
            const id = url.searchParams.get('t');
            if (url.origin === location.origin && url.pathname === '/forum/dl.php' && /^\d+$/.test(id || '')) {
                torrents.set(id, url.href);
            }
        }
        for (const a of doc.querySelectorAll('a.pg[href]')) {
            const url = new URL(a.getAttribute('href'), base);
            const start = url.searchParams.get('start');
            if (url.origin === location.origin && url.pathname === location.pathname &&
                url.searchParams.has('search_id') && /^\d+$/.test(start || '')) {
                pages.set(Number(start), url.href);
            }
        }
    }

    // Check complete bencoding and a top-level info dictionary, not just MIME.
    function isTorrent(bytes) {
        let p = 0, found = false;
        function str() {
            const start = p;
            while (bytes[p] >= 48 && bytes[p] <= 57) p++;
            if (p === start || bytes[p++] !== 58) throw Error();
            let n = 0;
            for (let i = start; i < p - 1; i++) n = n * 10 + bytes[i] - 48;
            if (!Number.isSafeInteger(n) || n > bytes.length - p) throw Error();
            const result = bytes.subarray(p, p + n);
            p += n;
            return result;
        }
        function value(depth) {
            if (depth > 100 || p >= bytes.length) throw Error();
            const c = bytes[p];
            if (c >= 48 && c <= 57) { str(); return; }
            if (c === 105) {
                const start = ++p;
                if (bytes[p] === 45) p++;
                const digits = p;
                while (bytes[p] >= 48 && bytes[p] <= 57) p++;
                if (p === digits || p === start || bytes[p++] !== 101) throw Error();
                return;
            }
            if (c !== 100 && c !== 108) throw Error();
            p++;
            while (bytes[p] !== 101) {
                if (p >= bytes.length) throw Error();
                if (c === 100) {
                    const key = str();
                    if (depth === 0 && key.length === 4 &&
                        key[0] === 105 && key[1] === 110 && key[2] === 102 && key[3] === 111 &&
                        bytes[p] === 100) found = true;
                }
                value(depth + 1);
            }
            p++;
        }
        try {
            if (bytes[0] !== 100) return false;
            value(0);
            return found && p === bytes.length;
        } catch { return false; }
    }

    async function request(url, signal, options = {}) {
        const r = await fetch(url, { credentials: 'same-origin', cache: 'no-store', signal, ...options });
        if (r.status === 429) {
            const retry = r.headers.get('Retry-After');
            throw new Error('Rate limited. Resume later in the same folder' + (retry ? ' (Retry-After: ' + retry + ')' : '') + '.');
        }
        if (!r.ok) throw new Error('HTTP ' + r.status);
        return r;
    }

    const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    let preferredMethod = 'GET';

    async function download(id, url, signal) {
        // RuTracker's normal download flow uses a per-topic bb_dl cookie.
        document.cookie = 'bb_dl=' + id + '; Path=/forum/; Secure; SameSite=Lax';
        const referrer = location.origin + '/forum/viewtopic.php?t=' + id;
        const methods = [preferredMethod, preferredMethod === 'GET' ? 'POST' : 'GET'];
        for (const method of methods) {
            const options = method === 'POST'
                ? { method, body: new URLSearchParams({ t: id }), referrer }
                : { method, referrer };
            const r = await request(url, signal, options);
            const bytes = new Uint8Array(await r.arrayBuffer());
            if (isTorrent(bytes)) {
                preferredMethod = method;
                return bytes;
            }
        }
        throw new Error('Server did not return a valid .torrent for topic ' + id);
    }

    button.addEventListener('click', async () => {
        if (controller) { controller.abort(); button.disabled = true; return; }
        if (typeof window.showDirectoryPicker !== 'function') {
            status.textContent = 'Use Chrome or Edge with directory access.';
            return;
        }
        let folder;
        try { folder = await window.showDirectoryPicker({ mode: 'readwrite', id: 'rutracker-torrents' }); }
        catch (e) {
            status.textContent = e.name === 'AbortError' ? '' : e.message;
            return;
        }
        if (controller) return;
        controller = new AbortController();
        const signal = controller.signal;
        button.textContent = 'Stop';
        let saved = 0, skipped = 0, total = 0;
        try {
            const torrents = new Map(), pages = new Map();
            const visited = new Set([Number(params.get('start') || 0)]);
            readPage(document, location.href, torrents, pages);
            while (true) {
                signal.throwIfAborted();
                const next = [...pages].sort((a, b) => a[0] - b[0]).find(([n]) => !visited.has(n));
                if (!next) break;
                const [offset, url] = next;
                status.textContent = 'Scanning pages: ' + visited.size + ' | ' + torrents.size + ' torrents';
                await wait(100);
                const r = await request(url, signal);
                const data = await r.arrayBuffer();
                const type = r.headers.get('content-type') || '';
                const encoding = /charset\s*=\s*["']?([a-z0-9_-]+)/i.exec(type)?.[1] || 'windows-1251';
                const doc = new DOMParser().parseFromString(new TextDecoder(encoding).decode(data), 'text/html');
                readPage(doc, url, torrents, pages);
                visited.add(offset);
            }
            total = torrents.size;
            if (!total) throw new Error('No torrents found.');
            for (const [id, url] of torrents) {
                signal.throwIfAborted();
                const name = '[rutracker.org].t' + id + '.torrent';
                status.textContent = (saved + skipped) + '/' + total + ' | Saved: ' + saved + ' | Existing: ' + skipped;
                let existing;
                try { existing = await folder.getFileHandle(name); }
                catch (e) { if (e.name !== 'NotFoundError') throw e; }
                if (existing) {
                    const data = new Uint8Array(await (await existing.getFile()).arrayBuffer());
                    if (!isTorrent(data)) throw new Error('Invalid existing file: ' + name + '. Move or remove it and retry.');
                    skipped++;
                    continue;
                }
                const bytes = await download(id, url, signal);
                signal.throwIfAborted();
                const handle = await folder.getFileHandle(name, { create: true });
                const writable = await handle.createWritable();
                try { await writable.write(bytes); await writable.close(); }
                catch (e) { try { await writable.abort(); } catch {} throw e; }
                saved++;
                await wait(200);
            }
            status.textContent = 'Done: ' + saved + ' saved, ' + skipped + ' existing (' + total + ' total).';
        } catch (e) {
            status.textContent = (signal.aborted ? 'Stopped' : 'Error: ' + e.message) +
                ' | Saved: ' + saved + ' | Existing: ' + skipped + (total ? ' / ' + total : '');
        } finally {
            controller = null;
            button.disabled = false;
            button.textContent = 'Download all torrents';
        }
    });
})();
