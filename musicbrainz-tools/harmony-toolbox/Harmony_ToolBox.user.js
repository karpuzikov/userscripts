// ==UserScript==
// @name         Harmony ToolBox
// @namespace    https://github.com/karpuzikov/userscripts
// @version      1.0.17
// @description  Combines Harmony ISRC copying and one-click MusicBrainz external-ID linking.
// @author       karpuzikov
// @license      MIT
// @match        https://harmony.pulsewidth.org.uk/release*
// @match        https://musicbrainz.org/release-group/*
// @match        https://magicisrc.kepstin.ca/*
// @connect      musicbrainz.org
// @connect      api.github.com
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/musicbrainz-tools/harmony-toolbox/Harmony_ToolBox.user.js
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/musicbrainz-tools/harmony-toolbox/Harmony_ToolBox.meta.js
// @supportURL   https://github.com/karpuzikov/userscripts
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_openInTab
// @grant        GM_xmlhttpRequest
// @grant        GM_setClipboard
// @run-at       document-idle
// ==/UserScript==

// RULE (never change): every request to MusicBrainz is retried every second,
// with no limit, until MusicBrainz answers. Network errors, timeouts, 429 and
// 5xx are not answers; nothing may show "failed"/"error" for them. All code
// below runs inside this block, so its fetch and GM_xmlhttpRequest are these.
const __mbtbPageFetch = (typeof unsafeWindow !== 'undefined' && typeof unsafeWindow.fetch === 'function')
    ? unsafeWindow.fetch.bind(unsafeWindow) : window.fetch.bind(window);
const __mbtbNativeGm = typeof GM_xmlhttpRequest === 'function' ? GM_xmlhttpRequest : null;
function __mbtbIsMusicBrainz(input) {
    try {
        const host = new URL(typeof input === 'string' ? input : (input?.url || String(input || '')), location.href)
            .hostname.toLowerCase();
        return host === 'musicbrainz.org' || host.endsWith('.musicbrainz.org');
    } catch { return false; }
}
const __mbtbNoAnswer = status => !status || status === 429 || status >= 500;
async function __mbtbRetryFetch(input, init) {
    if (!__mbtbIsMusicBrainz(input)) return __mbtbPageFetch(input, init);
    let requestInit = init;
    for (let attempt = 1; ; attempt++) {
        try {
            const response = await __mbtbPageFetch(input instanceof Request ? input.clone() : input, requestInit);
            if (!__mbtbNoAnswer(response.status)) return response;
            console.warn(`[Harmony ToolBox] MusicBrainz ${response.status}; retry ${attempt} in 1 s.`);
        } catch (error) {
            console.warn(`[Harmony ToolBox] MusicBrainz request failed (${error?.message || error}); retry ${attempt} in 1 s.`);
        }
        // A one-shot timeout signal must not end the retries.
        if (requestInit?.signal) { requestInit = { ...requestInit }; delete requestInit.signal; }
        await new Promise(resolve => setTimeout(resolve, 1000));
    }
}
function __mbtbRetryGm(details) {
    if (!__mbtbNativeGm) throw new Error('GM_xmlhttpRequest unavailable');
    if (!__mbtbIsMusicBrainz(details?.url)) return __mbtbNativeGm(details);
    let current = null, timer = null, aborted = false, attempt = 0;
    const again = why => {
        attempt++;
        console.warn(`[Harmony ToolBox] MusicBrainz ${why}; retry ${attempt} in 1 s.`);
        details.onretry?.(attempt);
        timer = setTimeout(issue, 1000);
    };
    const issue = () => {
        if (aborted) return;
        current = __mbtbNativeGm({
            ...details,
            onload(response) {
                if (aborted) return;
                if (__mbtbNoAnswer(response.status)) return again(response.status);
                details.onload?.(response);
            },
            onerror() { if (!aborted) again('request failed'); },
            ontimeout() { if (!aborted) again('timed out'); },
        });
    };
    issue();
    return { abort() { aborted = true; clearTimeout(timer); current?.abort?.(); } };
}
{
const fetch = __mbtbRetryFetch;
const GM_xmlhttpRequest = __mbtbNativeGm ? __mbtbRetryGm : undefined;

// Reliable update fallback
(() => {
    'use strict';

    const CURRENT_VERSION = '1.0.17';
    const CHECK_KEY = 'harmony-toolbox-self-update-check-v1';
    const CHECK_INTERVAL = 10 * 60 * 1000;
    const META_API =
        'https://api.github.com/repos/karpuzikov/userscripts/contents/' +
        'musicbrainz-tools/harmony-toolbox/Harmony_ToolBox.meta.js?ref=main';
    const COMMITS_API =
        'https://api.github.com/repos/karpuzikov/userscripts/commits' +
        '?path=musicbrainz-tools/harmony-toolbox/Harmony_ToolBox.user.js' +
        '&sha=main&per_page=1';

    function compareVersions(left, right) {
        const a = String(left || '').split('.').map(part => Number.parseInt(part, 10) || 0);
        const b = String(right || '').split('.').map(part => Number.parseInt(part, 10) || 0);
        const length = Math.max(a.length, b.length);

        for (let index = 0; index < length; index += 1) {
            const av = a[index] || 0;
            const bv = b[index] || 0;
            if (av !== bv) return av > bv ? 1 : -1;
        }
        return 0;
    }

    function requestJson(url) {
        return new Promise((resolve, reject) => {
            GM_xmlhttpRequest({
                method: 'GET',
                url,
                headers: {Accept: 'application/vnd.github+json'},
                timeout: 15000,
                onload(response) {
                    if (response.status < 200 || response.status >= 300) {
                        reject(new Error('GitHub API HTTP ' + response.status));
                        return;
                    }
                    try {
                        resolve(JSON.parse(response.responseText));
                    } catch (error) {
                        reject(error);
                    }
                },
                onerror() {
                    reject(new Error('GitHub API request failed'));
                },
                ontimeout() {
                    reject(new Error('GitHub API request timed out'));
                },
            });
        });
    }

    function decodeBase64Utf8(value) {
        const binary = atob(String(value || '').replace(/\s+/g, ''));
        const bytes = Uint8Array.from(binary, char => char.charCodeAt(0));
        return new TextDecoder().decode(bytes);
    }

    function parseRemoteVersion(metadataText) {
        const match = String(metadataText || '').match(
            /^\/\/\s*@version\s+([^\s]+)\s*$/m
        );
        return match ? match[1].trim() : '';
    }

    function showUpdate(remoteVersion, commitSha) {
        if (compareVersions(remoteVersion, CURRENT_VERSION) <= 0) return;
        if (!/^[0-9a-f]{40}$/i.test(String(commitSha || ''))) return;
        if (document.getElementById('harmony-toolbox-update-available')) return;

        const updateUrl =
            'https://raw.githubusercontent.com/karpuzikov/userscripts/' +
            commitSha +
            '/musicbrainz-tools/harmony-toolbox/Harmony_ToolBox.user.js';

        const box = document.createElement('div');
        box.id = 'harmony-toolbox-update-available';
        box.style.cssText = [
            'position:fixed',
            'right:16px',
            'bottom:16px',
            'z-index:2147483647',
            'padding:10px 12px',
            'background:#222',
            'color:#fff',
            'border:1px solid #666',
            'border-radius:6px',
            'box-shadow:0 3px 14px rgba(0,0,0,.35)',
            'font:13px/1.35 sans-serif',
        ].join(';');

        const text = document.createElement('span');
        text.textContent =
            'Harmony ToolBox v' + remoteVersion + ' update available.';

        const update = document.createElement('button');
        update.type = 'button';
        update.textContent = 'Update';
        update.style.marginLeft = '10px';
        update.addEventListener('click', () => {
            window.open(updateUrl, '_blank', 'noopener');
        });

        const later = document.createElement('button');
        later.type = 'button';
        later.textContent = 'Later';
        later.style.marginLeft = '6px';
        later.addEventListener('click', () => box.remove());

        box.append(text, update, later);
        document.body.appendChild(box);
    }

    async function checkNow() {
        try {
            const metadata = await requestJson(META_API);
            const metadataText = decodeBase64Utf8(metadata?.content);
            const remoteVersion = parseRemoteVersion(metadataText);
            if (!remoteVersion) return;

            let commitSha = '';
            if (compareVersions(remoteVersion, CURRENT_VERSION) > 0) {
                const commits = await requestJson(COMMITS_API);
                commitSha = String(commits?.[0]?.sha || '');
            }

            GM_setValue(CHECK_KEY, {
                checkedAt: Date.now(),
                remoteVersion,
                commitSha,
            });

            showUpdate(remoteVersion, commitSha);
        } catch (error) {
            console.warn('[Harmony ToolBox] Self-update check failed:', error);
        }
    }

    const cached = GM_getValue(CHECK_KEY, null);
    if (
        cached &&
        Number(cached.checkedAt) > 0 &&
        Date.now() - Number(cached.checkedAt) < CHECK_INTERVAL
    ) {
        showUpdate(cached.remoteVersion, cached.commitSha);
        return;
    }

    checkNow();
})();

// Reload Harmony pages immediately while MusicBrainz is busy
(() => {
    'use strict';

    const isMusicBrainzBusy = [...document.querySelectorAll('.message.error')]
        .some(message => message.textContent.includes('The MusicBrainz web server is currently busy') ||
            message.textContent.includes('Failed to fetch resource at https://musicbrainz.org/'));
    if (isMusicBrainzBusy) location.reload();
})();

// MagicISRC: retry immediately when MusicBrainz requests fail or MusicBrainz is busy
(() => {
    'use strict';

    if (location.hostname !== 'magicisrc.kepstin.ca') return;

    // Runs in the page context so it can call MagicISRC's own functions.
    const pageScript = document.createElement('script');
    pageScript.textContent = `(() => {
        const container = document.getElementById('container');
        if (!container) return;
        const retryFailedMusicBrainzRequest = () => {
            const errorText = container.textContent;
            const isTemporaryMusicBrainzFailure = errorText.includes('Failed to fetch') ||
                errorText.includes('The MusicBrainz web server is currently busy');
            if (!isTemporaryMusicBrainzFailure) return;
            if (errorText.includes('When fetching MusicBrainz release')) {
                location.reload();
                return;
            }
            if (!errorText.includes('When submitting ISRCs')) return;
            // Same as MagicISRC's doSubmitISRCs(), minus the button that no longer exists.
            renderSubmitProgress();
            postISRCs()
                .then(() => {
                    const params = new URLSearchParams(location.search);
                    params.set('submit', 1);
                    pushState(params);
                })
                .catch(error => renderError('When submitting ISRCs: ' + error, error));
        };
        retryFailedMusicBrainzRequest();
        new MutationObserver(retryFailedMusicBrainzRequest).observe(container, {childList: true});
    })();`;
    document.documentElement.appendChild(pageScript);
    pageScript.remove();
})();

// Copy ISRCs
(() => {
    'use strict';

    if (!/^\/release\/?$/.test(location.pathname)) return;

    const BUTTON_CLASS = 'harmony-copy-isrcs';

    function getISRCs(tracklist) {
        return [...tracklist.querySelectorAll('code.isrc')]
            .map((element) => element.textContent.replace(/\s+/g, '').trim())
            .filter(Boolean);
    }

    function copyText(text) {
        if (typeof GM_setClipboard === 'function') {
            GM_setClipboard(text, 'text');
            return Promise.resolve();
        }

        return navigator.clipboard.writeText(text);
    }

    function setButtonText(button, text) {
        const original = button.dataset.originalText || 'Copy ISRCs';

        button.textContent = text;

        clearTimeout(button._restoreTimer);
        button._restoreTimer = setTimeout(() => {
            button.textContent = original;
        }, 1400);
    }

    function addButton(tracklist) {
        const caption = tracklist.querySelector(':scope > caption');

        if (!caption || caption.querySelector(`.${BUTTON_CLASS}`)) {
            return;
        }

        const button = document.createElement('button');

        button.type = 'button';
        button.className = BUTTON_CLASS;
        button.dataset.originalText = 'Copy ISRCs';
        button.textContent = 'Copy ISRCs';
        button.title = 'Copy all ISRCs from this tracklist';

        Object.assign(button.style, {
            marginLeft: '0.5rem',
            padding: '0.2rem 0.55rem',
            cursor: 'pointer',
            verticalAlign: 'middle'
        });

        button.addEventListener('click', async () => {
            const isrcs = getISRCs(tracklist);

            if (!isrcs.length) {
                setButtonText(button, 'No ISRCs');
                return;
            }

            try {
                await copyText(isrcs.join('\n'));
                setButtonText(button, `Copied ${isrcs.length}`);
            } catch (error) {
                console.error('Harmony - Copy ISRCs:', error);
                setButtonText(button, 'Copy failed');
            }
        });

        caption.appendChild(button);
    }

    function init() {
        document.querySelectorAll('table.tracklist').forEach(addButton);
    }

    init();

    new MutationObserver(init).observe(document.body, {
        childList: true,
        subtree: true
    });
})();

// Link External IDs in One Click
(() => {
    'use strict';

    const QUEUE_KEY = 'harmony-link-external-ids-one-click.queue.v2';
    const BRIDGE_PARAM = 'harmony_external_id_bridge';
    const MAX_CONCURRENT_SUBMISSIONS = 4;
    const RUNNER_STALE_AFTER_MS = 8000;
    const RUNNER_HEARTBEAT_MS = 2000;
    const ALLOWED_ENTITY_TYPES = new Set(['artist', 'label', 'recording']);
    const SCRIPT_GITHUB_URL = 'https://github.com/karpuzikov/userscripts/blob/main/musicbrainz-tools/harmony-toolbox/Harmony_ToolBox.user.js';

    function sleep(ms) {
        return new Promise(resolve => setTimeout(resolve, ms));
    }

    function retryAfterMsFromFetch(response) {
        const value = response?.headers?.get?.('Retry-After') || '';
        const seconds = Number(value);
        if (Number.isFinite(seconds) && seconds >= 0) return seconds * 1000;
        const date = Date.parse(value);
        return Number.isFinite(date) ? Math.max(0, date - Date.now()) : 0;
    }

    function retryAfterMsFromRawHeaders(rawHeaders) {
        const match = String(rawHeaders || '').match(/^retry-after:\s*(.+)$/im);
        if (!match) return 0;
        const value = match[1].trim();
        const seconds = Number(value);
        if (Number.isFinite(seconds) && seconds >= 0) return seconds * 1000;
        const date = Date.parse(value);
        return Number.isFinite(date) ? Math.max(0, date - Date.now()) : 0;
    }

    async function fetchMusicBrainzUntilAvailable(input, init) {
        for (;;) {
            const response = await fetch(input, init);
            if (response.status !== 503) return response;
            await sleep(Math.max(5000, retryAfterMsFromFetch(response)));
        }
    }

    function readQueue() {
        return GM_getValue(QUEUE_KEY, null);
    }

    function writeQueue(queue) {
        queue.updatedAt = Date.now();
        GM_setValue(QUEUE_KEY, queue);
    }

    function currentSourcePage() {
        return `${location.origin}${location.pathname}${location.search}`;
    }

    function queueBelongsToCurrentPage(queue) {
        return Boolean(queue && queue.sourcePage === currentSourcePage());
    }

    function recountQueue(queue) {
        queue.succeeded = queue.items.filter((item) => item.state === 'submitted').length;
        queue.failed = queue.items.filter((item) => item.state === 'failed').length;
        queue.completed = queue.succeeded + queue.failed;
    }

    function runnerIsActive(queue) {
        return Boolean(
            queue?.status === 'running' &&
            queue.runnerId &&
            Number.isFinite(queue.runnerHeartbeatAt) &&
            Date.now() - queue.runnerHeartbeatAt < RUNNER_STALE_AFTER_MS
        );
    }

    function prepareQueueForResume(queue, retryFailed = false) {
        for (const item of queue.items || []) {
            if (item.state === 'submitting') {
                item.state = 'pending';
                item.error = '';
            } else if (retryFailed && item.state === 'failed') {
                item.state = 'pending';
                item.error = '';
            } else if (!['pending', 'submitted', 'failed'].includes(item.state)) {
                item.state = 'pending';
                item.error = '';
            }
        }

        recountQueue(queue);
        queue.status = 'running';
        queue.fatalError = '';
        queue.runnerId = '';
        queue.runnerHeartbeatAt = 0;
    }

    function classifyMusicBrainzEditUrl(rawUrl) {
        try {
            const url = new URL(rawUrl, location.href);
            if (url.origin !== 'https://musicbrainz.org') return null;

            const match = url.pathname.match(/^\/(artist|label|recording)\/([0-9a-f-]{36})\/edit$/i);
            if (!match) return null;

            const type = match[1].toLowerCase();
            if (!ALLOWED_ENTITY_TYPES.has(type)) return null;

            const editNoteKey = [...url.searchParams.keys()]
                .find((key) => key.endsWith('.edit_note'));

            if (editNoteKey) {
                const currentNote = url.searchParams.get(editNoteKey) || '';
                if (!currentNote.includes(SCRIPT_GITHUB_URL)) {
                    const suffix = `Added the data Harmony suggested for this ${type} (mainly external links).\n` +
                        `Harmony one-click script: ${SCRIPT_GITHUB_URL}`;
                    url.searchParams.set(
                        editNoteKey,
                        currentNote ? `${currentNote}\n\n${suffix}` : suffix
                    );
                }
            }

            return {
                url: url.href,
                type,
                mbid: match[2],
                state: 'pending',
                error: ''
            };
        } catch {
            return null;
        }
    }

    function getHarmonyLinks() {
        const seen = new Set();
        const items = [];

        for (const anchor of document.querySelectorAll('a[href]')) {
            if (anchor.textContent.trim() !== 'Link external IDs') continue;

            const parsed = classifyMusicBrainzEditUrl(anchor.href);
            if (!parsed) continue;

            const dedupeKey = `${parsed.type}:${parsed.mbid}:${parsed.url}`;
            if (seen.has(dedupeKey)) continue;

            seen.add(dedupeKey);
            items.push(parsed);
        }

        return items;
    }

    function summarizeItems(items) {
        const counts = { artist: 0, label: 0, recording: 0 };
        for (const item of items) counts[item.type] += 1;

        const parts = [];
        if (counts.artist) parts.push(`${counts.artist} artist${counts.artist === 1 ? '' : 's'}`);
        if (counts.label) parts.push(`${counts.label} label${counts.label === 1 ? '' : 's'}`);
        if (counts.recording) parts.push(`${counts.recording} song${counts.recording === 1 ? '' : 's'}`);
        return parts.join(', ');
    }

    function bridgeUrl(jobId, releaseGroupMbid) {
        const url = new URL(
            `https://musicbrainz.org/release-group/${encodeURIComponent(releaseGroupMbid)}`
        );
        url.searchParams.set(BRIDGE_PARAM, jobId);
        return url.href;
    }

    function extractMbid(value) {
        return String(value || '').match(
            /[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}/i
        )?.[0]?.toLowerCase() || '';
    }

    function gmJson(url) {
        return new Promise((resolve, reject) => {
            const issue = () => {
                GM_xmlhttpRequest({
                    method: 'GET',
                    url,
                    headers: { Accept: 'application/json' },
                    timeout: 30000,
                    onload(response) {
                        if (response.status === 503) {
                            setTimeout(
                                issue,
                                Math.max(
                                    5000,
                                    retryAfterMsFromRawHeaders(
                                        response.responseHeaders
                                    )
                                )
                            );
                            return;
                        }
                        if (response.status < 200 || response.status >= 300) {
                            reject(new Error(`MusicBrainz lookup failed with HTTP ${response.status}.`));
                            return;
                        }
                        try {
                            resolve(JSON.parse(response.responseText));
                        } catch {
                            reject(new Error('MusicBrainz lookup returned invalid JSON.'));
                        }
                    },
                    ontimeout() {
                        reject(new Error('MusicBrainz release-group lookup timed out.'));
                    },
                    onerror() {
                        reject(new Error('MusicBrainz release-group lookup failed.'));
                    }
                });
            };
            issue();
        });
    }

    async function resolveReleaseGroupMbid() {
        const releaseMbid = extractMbid(
            new URL(location.href).searchParams.get('release_mbid')
        );
        if (!releaseMbid) {
            throw new Error('Harmony page does not contain a MusicBrainz release MBID.');
        }

        const data = await gmJson(
            `https://musicbrainz.org/ws/2/release/${encodeURIComponent(releaseMbid)}?inc=release-groups&fmt=json`
        );
        const releaseGroupMbid = extractMbid(data?.['release-group']?.id);
        if (!releaseGroupMbid) {
            throw new Error('Could not determine the MusicBrainz release group.');
        }
        return releaseGroupMbid;
    }

    function findHarmonyLinkAnchor(type) {
        for (const anchor of document.querySelectorAll('a[href]')) {
            if (anchor.textContent.trim() !== 'Link external IDs') continue;
            const parsed = classifyMusicBrainzEditUrl(anchor.href);
            if (parsed?.type === type) return anchor;
        }
        return null;
    }

    function makeActionControl(id, button, status, referenceAction, alignment = 'left') {
        const wrapper = document.createElement('div');
        wrapper.id = id;
        wrapper.className = 'action';

        const sourceIcon = referenceAction?.querySelector(':scope > svg.icon');
        if (sourceIcon) {
            wrapper.appendChild(sourceIcon.cloneNode(true));
        }

        const body = document.createElement('div');
        const paragraph = document.createElement('p');
        body.style.flex = '1 1 auto';
        paragraph.style.display = 'flex';
        paragraph.style.justifyContent = alignment === 'center'
            ? 'center'
            : alignment === 'right'
                ? 'flex-end'
                : 'flex-start';
        paragraph.appendChild(button);
        body.appendChild(paragraph);

        if (status) {
            status.style.fontSize = '0.9em';
            status.style.opacity = '0.85';
            status.style.marginTop = '0.35rem';
            body.appendChild(status);
        }

        wrapper.appendChild(body);
        return wrapper;
    }

    function renderHarmonyControls() {
        if (document.getElementById('harmony-link-external-ids-one-click')) return;

        const allItems = getHarmonyLinks();
        if (!allItems.length) return;

        const heading = [...document.querySelectorAll('h2')]
            .find((element) => element.textContent.trim() === 'Release Actions');
        if (!heading) return;

        const buttonConfigs = [
            {
                label: 'Link external IDs in one click',
                scope: 'all',
                filter: () => true
            },
            {
                label: 'Link artist external IDs in one click',
                scope: 'artist',
                filter: (item) => item.type === 'artist'
            },
            {
                label: 'Link label external IDs in one click',
                scope: 'label',
                filter: (item) => item.type === 'label'
            },
            {
                label: 'Link song external IDs in one click',
                scope: 'recording',
                filter: (item) => item.type === 'recording'
            }
        ];

        const buttons = [];
        const status = document.createElement('div');
        status.textContent = summarizeItems(allItems);

        function currentItemsFor(config) {
            return getHarmonyLinks().filter(config.filter);
        }

        function setButtonsDisabled(disabled) {
            for (const button of buttons) {
                if (disabled) {
                    button.disabled = true;
                    continue;
                }

                const config = buttonConfigs.find((entry) => entry.scope === button.dataset.scope);
                button.disabled = !config || currentItemsFor(config).length === 0;
            }
        }

        async function startQueue(config) {
            const items = currentItemsFor(config);
            if (!items.length) {
                const typeName = config.scope === 'recording'
                    ? 'song'
                    : config.scope === 'all'
                        ? 'supported'
                        : config.scope;
                status.textContent = `No ${typeName} external-ID edits found.`;
                return;
            }

            setButtonsDisabled(true);
            status.textContent = 'Resolving MusicBrainz release group...';

            let releaseGroupMbid;
            try {
                releaseGroupMbid = await resolveReleaseGroupMbid();
            } catch (error) {
                setButtonsDisabled(false);
                status.textContent = error?.message || String(error);
                return;
            }

            const jobId = `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
            const queue = {
                id: jobId,
                status: 'running',
                scope: config.scope,
                items,
                completed: 0,
                succeeded: 0,
                failed: 0,
                sourcePage: currentSourcePage(),
                releaseGroupMbid,
                startedAt: Date.now(),
                updatedAt: Date.now(),
                fatalError: '',
                runnerId: '',
                runnerHeartbeatAt: 0
            };

            writeQueue(queue);
            status.textContent = `0/${items.length} submitted - using fast MusicBrainz background submission...`;

            GM_openInTab(bridgeUrl(jobId, releaseGroupMbid), {
                active: false,
                insert: true,
                setParent: true
            });
        }

        function resumeQueue(queue) {
            if (!queue?.releaseGroupMbid || !queue?.id) {
                status.textContent = 'Saved Harmony job is incomplete and cannot be resumed.';
                return;
            }

            if (runnerIsActive(queue)) {
                status.textContent = `${queue.completed}/${queue.items.length} processed - job is already running...`;
                return;
            }

            const retryFailed = queue.status === 'failed';
            prepareQueueForResume(queue, retryFailed);
            writeQueue(queue);

            status.textContent = `Resuming: ${queue.completed}/${queue.items.length} already processed...`;

            GM_openInTab(bridgeUrl(queue.id, queue.releaseGroupMbid), {
                active: false,
                insert: true,
                setParent: true
            });
        }

        function makeButton(config, items) {
            const button = document.createElement('button');
            button.type = 'button';
            button.className = 'open-all-links';
            button.dataset.scope = config.scope;
            button.textContent = config.label;
            button.title = summarizeItems(items);
            button.addEventListener('click', () => {
                const queue = readQueue();
                if (
                    config.scope === 'all' &&
                    queueBelongsToCurrentPage(queue) &&
                    (queue.status === 'running' || queue.status === 'failed')
                ) {
                    resumeQueue(queue);
                    return;
                }

                void startQueue(config);
            });
            buttons.push(button);
            return button;
        }

        const allConfig = buttonConfigs[0];
        const firstLinkAnchor = [...document.querySelectorAll('a[href]')]
            .find((anchor) => {
                if (anchor.textContent.trim() !== 'Link external IDs') return false;
                return Boolean(classifyMusicBrainzEditUrl(anchor.href));
            });
        const firstLinkAction = firstLinkAnchor?.closest('.action') || null;
        if (!firstLinkAction) return;

        const allButton = makeButton(allConfig, allItems);
        const allControl = makeActionControl(
            'harmony-link-external-ids-one-click',
            allButton,
            status,
            firstLinkAction,
            'center'
        );

        // The global button belongs with the external-ID actions themselves,
        // not directly after the Release Actions heading. This keeps it
        // visible in Harmony's action layout and places it immediately before
        // the first available external-ID section.
        const firstActionGroup = firstLinkAction.closest('.action-group');
        if (firstActionGroup) {
            firstActionGroup.insertBefore(allControl, firstLinkAction);
        } else {
            firstLinkAction.insertAdjacentElement('beforebegin', allControl);
        }

        for (const config of buttonConfigs.slice(1)) {
            const items = allItems.filter(config.filter);

            // Do not show a type-specific button unless Harmony actually has
            // at least one "Link external IDs" edit of that type on this page.
            if (!items.length) continue;

            const anchor = findHarmonyLinkAnchor(config.scope);
            const referenceAction = anchor?.closest('.action');
            if (!referenceAction) continue;

            const button = makeButton(config, items);
            const control = makeActionControl(
                `harmony-link-external-ids-${config.scope}`,
                button,
                null,
                referenceAction,
                'right'
            );

            // Keep the aggregate button under "Release Actions", while each
            // type-specific button lives inside its own Harmony section,
            // directly before that section's first existing link action.
            const actionGroup = referenceAction.closest('.action-group');
            if (actionGroup) {
                actionGroup.insertBefore(control, referenceAction);
            } else {
                referenceAction.insertAdjacentElement('beforebegin', control);
            }
        }

        setInterval(() => {
            const queue = readQueue();
            if (!queueBelongsToCurrentPage(queue)) {
                allButton.textContent = allConfig.label;
                return;
            }

            const total = queue.items?.length || 0;

            if (queue.status === 'running') {
                setButtonsDisabled(true);

                if (runnerIsActive(queue)) {
                    allButton.textContent = allConfig.label;
                    status.textContent = `${queue.completed}/${total} processed - ${queue.succeeded} submitted, ${queue.failed} failed...`;
                } else {
                    allButton.disabled = false;
                    allButton.textContent = 'Resume external IDs in one click';
                    status.textContent = `Interrupted at ${queue.completed}/${total} processed - click Resume to continue.`;
                }
            } else if (queue.status === 'complete') {
                allButton.textContent = allConfig.label;
                setButtonsDisabled(false);
                status.textContent = queue.failed
                    ? `Done: ${queue.succeeded}/${total} submitted, ${queue.failed} failed.`
                    : `Done: ${queue.succeeded}/${total} submitted.`;
            } else if (queue.status === 'failed') {
                setButtonsDisabled(true);
                allButton.disabled = false;
                allButton.textContent = 'Resume external IDs in one click';
                status.textContent = `Stopped: ${queue.fatalError || 'MusicBrainz submission failed.'} Click Resume to retry unfinished work.`;
            }
        }, 350);
    }

    function getBridgeJobId() {
        return new URL(location.href).searchParams.get(BRIDGE_PARAM) || '';
    }

    function setBridgeStatus(text, isError = false) {
        document.title = `Harmony External IDs - ${text}`;

        let box = document.getElementById('harmony-external-id-bridge-status');
        if (!box) {
            box = document.createElement('div');
            box.id = 'harmony-external-id-bridge-status';
            box.style.cssText = [
                'position:fixed',
                'top:12px',
                'right:12px',
                'z-index:2147483647',
                'max-width:620px',
                'padding:12px 14px',
                'border-radius:6px',
                'font:14px/1.45 sans-serif',
                'box-shadow:0 2px 12px rgba(0,0,0,.25)',
                'white-space:pre-wrap'
            ].join(';');
            document.documentElement.appendChild(box);
        }

        box.style.background = isError ? '#f8d7da' : '#d1e7dd';
        box.style.color = isError ? '#58151c' : '#0a3622';
        box.style.border = `1px solid ${isError ? '#f1aeb5' : '#a3cfbb'}`;
        box.textContent = text;
    }

    function findEditForm(doc, item) {
        const prefix = `edit-${item.type}.`;
        const forms = [...doc.querySelectorAll('form')];

        return forms.find((form) => {
            const method = (form.getAttribute('method') || 'get').toLowerCase();
            return method === 'post' && [...form.elements].some((element) =>
                typeof element.name === 'string' && element.name.startsWith(prefix)
            );
        }) || null;
    }

    function formToUrlEncoded(form, item) {
        const formData = new FormData(form);
        const params = new URLSearchParams();

        for (const [key, value] of formData.entries()) {
            if (typeof value === 'string') {
                params.append(key, value);
            }
        }

        // MusicBrainz's external-links editor is React-based. On a normal
        // browser submit it dynamically creates hidden edit-<type>.url.*
        // fields. A background fetch does not run that submit handler, so
        // copy Harmony's already-seeded URL relationship fields directly
        // from the edit URL into the POST body.
        const seededUrl = new URL(item.url);
        const prefix = `edit-${item.type}.url.`;
        for (const [key, value] of seededUrl.searchParams.entries()) {
            if (
                key.startsWith(prefix) &&
                (key.endsWith('.text') || key.endsWith('.link_type_id'))
            ) {
                params.set(key, value);
            }
        }

        return params;
    }

    function canonicalizeLinkText(value) {
        const text = String(value || '').trim();
        try {
            const url = new URL(text);
            url.hash = '';
            url.hostname = url.hostname.toLowerCase();
            if (url.pathname !== '/') {
                url.pathname = url.pathname.replace(/\/+$/, '');
            }
            return url.href.replace(/\/$/, '');
        } catch {
            return text;
        }
    }

    function linkPairsFromParams(params, item) {
        const prefix = `edit-${item.type}.url.`;
        const buckets = new Map();

        for (const [key, value] of params.entries()) {
            if (!key.startsWith(prefix)) continue;

            const rest = key.slice(prefix.length);
            const dot = rest.lastIndexOf('.');
            if (dot <= 0) continue;

            const index = rest.slice(0, dot);
            const field = rest.slice(dot + 1);
            if (field !== 'text' && field !== 'link_type_id') continue;

            const entry = buckets.get(index) || { text: '', linkTypeId: '' };
            if (field === 'text') entry.text = canonicalizeLinkText(value);
            if (field === 'link_type_id') entry.linkTypeId = String(value).trim();
            buckets.set(index, entry);
        }

        return [...buckets.values()].filter((entry) => entry.text && entry.linkTypeId);
    }

    function formAlreadyContainsSeededLinks(form, item) {
        const intended = linkPairsFromParams(new URL(item.url).searchParams, item);
        if (!intended.length) return false;

        const existingParams = new URLSearchParams();
        for (const [key, value] of new FormData(form).entries()) {
            if (typeof value === 'string') existingParams.append(key, value);
        }

        const existing = linkPairsFromParams(existingParams, item);
        return intended.every((wanted) =>
            existing.some((current) =>
                current.linkTypeId === wanted.linkTypeId &&
                current.text === wanted.text
            )
        );
    }

    function extractErrors(doc) {
        const selectors = [
            '.error',
            '.errors',
            '.error-message',
            '.field-error',
            '.field-error-message',
            '.message.error'
        ];

        const found = [];
        const seen = new Set();

        for (const selector of selectors) {
            for (const element of doc.querySelectorAll(selector)) {
                const text = element.textContent.replace(/\s+/g, ' ').trim();
                if (!text || seen.has(text)) continue;
                seen.add(text);
                found.push(text);
                if (found.length >= 4) return found.join(' | ');
            }
        }

        return found.join(' | ');
    }

    function loginRequired(response) {
        try {
            const url = new URL(response.url);
            return url.pathname.startsWith('/login');
        } catch {
            return false;
        }
    }

    async function submitItem(item) {
        const getResponse = await fetchMusicBrainzUntilAvailable(item.url, {
            method: 'GET',
            credentials: 'include',
            cache: 'no-store',
            redirect: 'follow',
            headers: {
                'Accept': 'text/html,application/xhtml+xml'
            }
        });

        if (getResponse.status === 401 || getResponse.status === 403 || loginRequired(getResponse)) {
            const error = new Error('MusicBrainz login is required.');
            error.fatal = true;
            throw error;
        }

        if (!getResponse.ok) {
            throw new Error(`MusicBrainz GET failed with HTTP ${getResponse.status}.`);
        }

        const getHtml = await getResponse.text();
        const getDoc = new DOMParser().parseFromString(getHtml, 'text/html');
        const form = findEditForm(getDoc, item);

        if (!form) {
            const pageError = extractErrors(getDoc);
            throw new Error(pageError || `Could not find the MusicBrainz ${item.type} edit form.`);
        }

        // A browser can be closed after MusicBrainz accepted a POST but before
        // the userscript persisted "submitted". On resume, first inspect the
        // current form and skip the POST if Harmony's exact relationship is
        // already present. This makes interrupted retries idempotent whenever
        // MusicBrainz has already applied the submitted relationship.
        if (formAlreadyContainsSeededLinks(form, item)) {
            return { alreadyPresent: true };
        }

        const body = formToUrlEncoded(form, item);
        const urlPrefix = `edit-${item.type}.url.`;
        const seededTextFields = [...body.keys()].filter(
            (key) => key.startsWith(urlPrefix) && key.endsWith('.text')
        );
        const seededTypeFields = [...body.keys()].filter(
            (key) => key.startsWith(urlPrefix) && key.endsWith('.link_type_id')
        );

        if (!seededTextFields.length || seededTextFields.length !== seededTypeFields.length) {
            throw new Error(
                `Harmony did not provide a complete MusicBrainz ${item.type} external-link payload.`
            );
        }

        const action = new URL(form.getAttribute('action') || getResponse.url, getResponse.url);
        action.hash = '';

        const postResponse = await fetchMusicBrainzUntilAvailable(action.href, {
            method: 'POST',
            credentials: 'include',
            cache: 'no-store',
            redirect: 'follow',
            headers: {
                'Accept': 'text/html,application/xhtml+xml',
                'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8'
            },
            body: body.toString()
        });

        if (postResponse.status === 401 || postResponse.status === 403 || loginRequired(postResponse)) {
            const error = new Error('MusicBrainz login is required.');
            error.fatal = true;
            throw error;
        }

        const postHtml = await postResponse.text();
        const postDoc = new DOMParser().parseFromString(postHtml, 'text/html');
        const finalUrl = new URL(postResponse.url);
        const stillOnEditPage = /^\/(artist|label|recording)\/[0-9a-f-]{36}\/edit$/i.test(finalUrl.pathname);

        if (!postResponse.ok || stillOnEditPage || !postResponse.redirected) {
            const pageError = extractErrors(postDoc);
            throw new Error(
                pageError ||
                `MusicBrainz did not confirm the ${item.type} edit submission (HTTP ${postResponse.status}).`
            );
        }

        return { alreadyPresent: false };
    }

    async function runBridge() {
        const jobId = getBridgeJobId();
        if (!jobId) return;

        const queue = readQueue();
        if (!queue || queue.id !== jobId || queue.status !== 'running') {
            setBridgeStatus('No active Harmony submission job was found.', true);
            return;
        }

        if (runnerIsActive(queue)) {
            setBridgeStatus('This Harmony submission job is already running in another tab.', true);
            return;
        }

        const runnerId = `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
        prepareQueueForResume(queue, false);
        queue.runnerId = runnerId;
        queue.runnerHeartbeatAt = Date.now();
        writeQueue(queue);

        const claimedQueue = readQueue();
        if (claimedQueue?.runnerId !== runnerId) {
            setBridgeStatus('Another tab claimed this Harmony submission job.', true);
            return;
        }

        const heartbeatTimer = setInterval(() => {
            const latest = readQueue();
            if (
                !latest ||
                latest.id !== jobId ||
                latest.status !== 'running' ||
                latest.runnerId !== runnerId
            ) {
                return;
            }

            latest.runnerHeartbeatAt = Date.now();
            writeQueue(latest);
        }, RUNNER_HEARTBEAT_MS);

        const workIndexes = queue.items
            .map((item, index) => ({ item, index }))
            .filter(({ item }) => item.state === 'pending')
            .map(({ index }) => index);

        setBridgeStatus(`Starting: ${queue.completed}/${queue.items.length} processed`);

        let cursor = 0;
        let fatalError = null;

        const saveProgress = () => {
            recountQueue(queue);
            queue.runnerHeartbeatAt = Date.now();
            writeQueue(queue);
            setBridgeStatus(
                `${queue.completed}/${queue.items.length} processed - ${queue.succeeded} submitted, ${queue.failed} failed`
            );
        };

        async function worker() {
            while (!fatalError) {
                const workIndex = cursor++;
                if (workIndex >= workIndexes.length) return;

                const index = workIndexes[workIndex];
                const item = queue.items[index];
                item.state = 'submitting';
                queue.runnerHeartbeatAt = Date.now();
                writeQueue(queue);

                try {
                    await submitItem(item);
                    item.state = 'submitted';
                    item.error = '';
                } catch (error) {
                    item.state = 'failed';
                    item.error = error?.message || String(error);

                    if (error?.fatal) {
                        fatalError = item.error;
                    }
                }

                saveProgress();
            }
        }

        try {
            const workerCount = Math.min(MAX_CONCURRENT_SUBMISSIONS, workIndexes.length);
            await Promise.all(Array.from({ length: workerCount }, () => worker()));

            if (fatalError) {
                queue.status = 'failed';
                queue.fatalError = fatalError;
                queue.runnerId = '';
                queue.runnerHeartbeatAt = 0;
                recountQueue(queue);
                writeQueue(queue);

                const failures = queue.items
                    .filter((item) => item.state === 'failed')
                    .map((item) => `${item.type} ${item.mbid}: ${item.error}`)
                    .join('\n');

                setBridgeStatus(
                    `Stopped: ${fatalError}${failures ? `\n\n${failures}` : ''}`,
                    true
                );
                return;
            }

            queue.status = 'complete';
            queue.runnerId = '';
            queue.runnerHeartbeatAt = 0;
            recountQueue(queue);
            writeQueue(queue);

            if (queue.failed) {
                const failures = queue.items
                    .filter((item) => item.state === 'failed')
                    .map((item) => `${item.type} ${item.mbid}: ${item.error}`)
                    .join('\n');

                setBridgeStatus(
                    `Finished: ${queue.succeeded}/${queue.items.length} submitted, ${queue.failed} failed.\n\n${failures}`,
                    true
                );
                return;
            }

            setBridgeStatus(`Finished: ${queue.succeeded}/${queue.items.length} submitted.`);
            setTimeout(() => window.close(), 750);
        } finally {
            clearInterval(heartbeatTimer);
        }
    }

    if (
        location.hostname === 'harmony.pulsewidth.org.uk' &&
        /^\/release\/actions\/?$/.test(location.pathname)
    ) {
        renderHarmonyControls();

        const observer = new MutationObserver(renderHarmonyControls);
        observer.observe(document.documentElement, {
            childList: true,
            subtree: true
        });
    } else if (
        location.hostname === 'musicbrainz.org' &&
        /^\/release-group\/[0-9a-f-]{36}\/?$/i.test(location.pathname) &&
        getBridgeJobId()
    ) {
        runBridge().catch((error) => {
            const queue = readQueue();
            if (queue) {
                queue.status = 'failed';
                queue.fatalError = error?.message || String(error);
                writeQueue(queue);
            }
            setBridgeStatus(error?.message || String(error), true);
        });
    }
})();

// Harmony's own code redraws the import form shortly after the page loads and
// drops everything added before that. Its inputs carry data-fresh-key until the
// redraw is done, so wait for that before changing the form.
const harmonyImportForm = new Promise(resolve => {
    const SELECTOR = 'form[action*="musicbrainz.org/release/add"]';
    if (!document.querySelector(SELECTOR)) return;
    const check = () => {
        const form = document.querySelector(SELECTOR);
        if (!form || form.querySelector('[data-fresh-key]')) return;
        observer.disconnect();
        resolve(form);
    };
    const observer = new MutationObserver(check);
    observer.observe(document.body, {
        childList: true, subtree: true, attributes: true, attributeFilter: ['data-fresh-key'],
    });
    check();
});

// Import YYYY-01-01 release dates as just the year: 1 January is almost always
// a placeholder from the store, not the real release day.
(async () => {
    'use strict';
    const SCRIPT = 'https://github.com/karpuzikov/userscripts/tree/main/musicbrainz-tools/harmony-toolbox';

    function yearOnly(form) {
        const changed = [];
        for (const month of form.querySelectorAll('input[name$=".date.month"]')) {
            const prefix = month.name.slice(0, -'month'.length);
            const day = form.elements[prefix + 'day'];
            const year = form.elements[prefix + 'year']?.value;
            if (!year || Number(month.value) !== 1 || Number(day?.value) !== 1) continue;
            month.remove();
            day.remove();
            changed.push(year);
        }
        const note = form.elements.edit_note;
        if (changed.length && note) {
            const what = `Release date ${changed.map(year => `${year}-01-01`).join(', ')} imported as the year only ` +
                '(1 January is usually a placeholder).';
            if (!note.value.includes(what)) note.value = `${note.value.trimEnd()}\n\n${what}\nScript: ${SCRIPT}`;
        }
        return changed;
    }

    const form = await harmonyImportForm;
    const changed = yearOnly(form);
    if (!changed.length) return;
    // Say so next to the import button, inline.
    const button = form.querySelector('button[type="submit"], input[type="submit"]');
    const hint = document.createElement('small');
    hint.textContent = ` Date will be imported as ${changed.join(', ')} only.`;
    hint.title = '1 January is usually a placeholder, so month and day are left out.';
    (button || form).after(hint);
})();

// Prefill existing recordings by ISRC. Harmony already shows each track's ISRC
// as a musicbrainz.org/isrc/ link; look the recordings up and add
// mediums.M.track.T.recording to the import form when the match is safe.
(async () => {
    'use strict';
    const SCRIPT = 'https://github.com/karpuzikov/userscripts/tree/main/musicbrainz-tools/harmony-toolbox';
    const MAX_DIFFERENCE_MS = 7000;
    const form = await harmonyImportForm;

    const normalizeTitle = value => String(value ?? '').normalize('NFKC')
        .replace(/[\u2018\u2019\u02bc]/g, "'").replace(/[\u2010-\u2015\u2212]/g, '-')
        .replace(/\s+/g, ' ').trim().toLowerCase();
    // The same mix is written many ways: "My Life - Original Mix" is "My Life",
    // "X - A vs B Mix" is "X (A vs. B radio edit) (Explicit)". Each step below
    // ignores a little more; the first step that finds a recording wins.
    const titleWords = value => normalizeTitle(value).replace(/'/g, '').replace(/&/g, ' and ')
        .replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ').replace(/ original (?:mix|version)(?= |$)/g, ' ')
        .replace(/ +/g, ' ').trim();
    const withoutRating = value => titleWords(String(value ?? '').replace(/[([](?:explicit|clean)[)\]]/gi, ' '));
    const withoutMixWords = value => withoutRating(value)
        .replace(/ (?:radio|mix|remix|edit|version)(?= |$)/g, '').trim();
    const TITLE_STEPS = [normalizeTitle, titleWords, withoutRating, withoutMixWords];

    // Tracks: medium/track index from the form, ISRC from the matching tracklist row.
    const tracks = [];
    document.querySelectorAll('table.tracklist').forEach((table, medium) => {
        for (const row of table.tBodies[0]?.rows || table.rows) {
            const codes = [...new Set([...row.querySelectorAll('a[href*="musicbrainz.org/isrc/"]')]
                .map(a => a.href.split('/isrc/')[1].toUpperCase()))];
            const number = row.cells[0]?.textContent.trim();
            if (codes.length !== 1 || !number) continue;
            const track = [...form.elements].find(e =>
                new RegExp(`^mediums\\.${medium}\\.track\\.\\d+\\.number$`).test(e.name) && e.value === number);
            if (!track) continue;
            const prefix = track.name.slice(0, -'number'.length);
            if (form.elements[prefix + 'recording']) continue;
            tracks.push({
                prefix, isrc: codes[0], row,
                title: form.elements[prefix + 'name']?.value || '',
                length: Number(form.elements[prefix + 'length']?.value) || 0,
                artistIds: [...form.elements].filter(e => e.name.startsWith(prefix + 'artist_credit.names.') &&
                    e.name.endsWith('.mbid')).map(e => e.value.toLowerCase()),
            });
        }
    });
    if (!tracks.length) {
        console.log('[Harmony ToolBox] ISRC recordings: no tracks with a MusicBrainz ISRC link found');
        return;
    }

    // GM_xmlhttpRequest here repeats a request until MusicBrainz answers; the
    // timeout turns a request that hangs into one more repeat.
    const getJson = (url, onretry) => new Promise((resolve, reject) => GM_xmlhttpRequest({
        method: 'GET', url, headers: { Accept: 'application/json' }, timeout: 15000, onretry,
        onload: r => r.status === 200 ? resolve(JSON.parse(r.responseText)) : reject(new Error(`MusicBrainz ${r.status}`)),
    }));
    const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

    // All candidates already have the track's ISRC: one recording, or one by title,
    // then by artists, then the clearly closest length.
    function choose(track, candidates) {
        const all = candidates.filter(c => !c.video);
        if (!all.length) return { reason: 'no recording has this ISRC' };
        if (all.length === 1) return { candidate: all[0] };
        let titled = [];
        for (const step of TITLE_STEPS) {
            const wanted = step(track.title);
            titled = wanted ? all.filter(c => step(c.title) === wanted) : [];
            if (titled.length) break;
        }
        if (!titled.length) return { reason: `${all.length} recordings have this ISRC, none with this title` };
        if (titled.length === 1) return { candidate: titled[0] };
        const credited = titled.filter(c => {
            const ids = (c['artist-credit'] || []).map(part => part.artist?.id?.toLowerCase());
            return track.artistIds.length && ids.length === track.artistIds.length &&
                track.artistIds.every((id, i) => id === ids[i]);
        });
        const pool = credited.length ? credited : titled;
        if (pool.length === 1) return { candidate: pool[0] };
        const ranked = pool.filter(c => c.length > 0 && track.length > 0)
            .map(c => ({ c, d: Math.abs(c.length - track.length) })).sort((a, b) => a.d - b.d);
        if (ranked.length && ranked[0].d <= MAX_DIFFERENCE_MS && (ranked.length === 1 || ranked[0].d < ranked[1].d)) {
            return { candidate: ranked[0].c };
        }
        return { reason: `${pool.length} recordings with this ISRC and title; pick by hand` };
    }

    // Inline status after the import button, like the date hint.
    const button = form.querySelector('button[type="submit"], input[type="submit"]');
    const status = document.createElement('small');
    const waitText = document.createElement('small');
    waitText.setAttribute('role', 'status');
    (button || form).after(status, waitText);
    const say = (text, title = '') => {
        status.textContent = ` ${text}`;
        status.title = title;
        showInImportTab();
    };

    const log = (...args) => console.log('[Harmony ToolBox] ISRC recordings:', ...args);
    log(`${tracks.length} tracks with an ISRC`);

    // Clicking Import before matching is done: open the MusicBrainz tab right
    // away (a later submit would be blocked as a popup) and send the form into
    // it once the recordings are in.
    let done = false;
    let importTab = null;
    let importTarget = '';
    // The waiting tab shows the same progress instead of an empty page.
    function showInImportTab() {
        if (done || !importTab || importTab.closed) return;
        let page;
        try {
            page = importTab.document;
        } catch {
            return; // The tab was used to open another site.
        }
        page.title = 'Waiting for MusicBrainz';
        page.documentElement.lang = 'en';
        page.documentElement.style.colorScheme = 'dark';
        Object.assign(page.body.style, {
            margin: '2rem', background: '#222', color: '#fff', font: '16px/1.5 Arial, sans-serif',
        });
        let line = page.querySelector('p');
        if (!line) {
            line = page.createElement('p');
            line.setAttribute('role', 'status');
            const hint = page.createElement('p');
            hint.textContent = 'The import opens here by itself when the recordings are matched. Keep the Harmony tab open.';
            page.body.append(line, hint);
        }
        line.textContent = status.textContent.trim();
    }
    form.addEventListener('submit', event => {
        if (done) return;
        event.preventDefault();
        // Pressing Import again reopens the tab if it was closed or blocked.
        if (!importTab || importTab.closed) {
            importTarget = `harmony-toolbox-import-${Date.now()}`;
            importTab = window.open('about:blank', importTarget);
            showInImportTab();
        }
        waitText.textContent = importTab
            ? ' Import starts when matched.'
            : ' New tab blocked: press Import again when matched.';
    });
    function sendWaitingImport() {
        const wasPressed = Boolean(importTarget);
        waitText.textContent = '';
        if (!wasPressed) return;
        if (!importTab || importTab.closed) {
            waitText.textContent = ' Ready: press Import again.';
            return;
        }
        const original = form.target;
        form.target = importTarget;
        HTMLFormElement.prototype.submit.call(form);
        form.target = original;
    }

    (async () => {
        // One search finds up to 50 ISRCs instead of one request per ISRC;
        // more than 100 recordings come in pages.
        const codes = [...new Set(tracks.map(t => t.isrc))];
        const byIsrc = new Map(codes.map(code => [code, []]));
        for (let i = 0; i < codes.length; i += 50) {
            const batch = codes.slice(i, i + 50);
            const text = `Looking up recordings for ISRCs ${i + 1}–${i + batch.length} of ${codes.length}`;
            const query = encodeURIComponent(batch.map(code => `isrc:${code}`).join(' OR '));
            for (let offset = 0, count = 1; offset < count; offset += 100) {
                if (i || offset) await wait(1100);
                say(`${text}...`);
                const data = await getJson(
                    `https://musicbrainz.org/ws/2/recording?fmt=json&limit=100&offset=${offset}&query=${query}`,
                    attempt => say(`${text}: MusicBrainz is busy, try ${attempt + 1}...`));
                count = data.count;
                for (const rec of data.recordings || []) {
                    for (const code of rec.isrcs || []) {
                        const found = byIsrc.get(code.toUpperCase());
                        if (found && !found.some(other => other.id === rec.id)) found.push(rec);
                    }
                }
            }
        }

        const matched = [];
        const problems = [];
        for (const track of tracks) {
            const { candidate, reason } = choose(track, byIsrc.get(track.isrc));
            if (!candidate) {
                problems.push(`${track.title} (${track.isrc}): ${reason}`);
                continue;
            }
            const input = document.createElement('input');
            Object.assign(input, { type: 'hidden', name: track.prefix + 'recording', value: candidate.id });
            form.append(input);
            matched.push(track);
            log(`${track.prefix}recording = ${candidate.id} (${track.title})`);
            // Show the recording next to the ISRC link, inline.
            const link = track.row.querySelector('a[href*="musicbrainz.org/isrc/"]');
            const rec = document.createElement('a');
            rec.href = `https://musicbrainz.org/recording/${candidate.id}`;
            rec.textContent = ' ↳ recording';
            rec.title = `${candidate.title} — will be used for this track`;
            link.after(rec);
        }

        if (matched.length) {
            const note = form.elements.edit_note;
            const what = `${matched.length} of ${tracks.length} tracks linked to existing recordings by their ISRC ` +
                '(only where one recording, or one with the same title, artists and length, has that ISRC).';
            if (note) note.value = `${note.value.trimEnd()}\n\n${what}\nScript: ${SCRIPT}`;
        }
        say(`Recordings: ${matched.length} of ${tracks.length} tracks matched by ISRC` +
            (problems.length ? ` (${problems.length} left as new, hover for why).` : '.'), problems.join('\n'));
    })().catch(error => {
        log('failed', error);
        say(`Recording lookup by ISRC failed: ${error.message}. Tracks will be imported as new recordings.`);
    }).finally(() => { done = true; log('done'); sendWaitingImport(); });
})();

// Tidal covers for Enhanced Cover Art Uploads (ECAU): its "+ Add Cover Art"
// link seeds the Tidal album page, which ECAU reads through Tidal's API (blocked
// in some countries). Seed the cover image itself (resources.tidal.com) instead.
(() => {
    'use strict';
    if (location.hostname !== 'harmony.pulsewidth.org.uk' && location.hostname !== 'harmony.mybrainz.dev') return;
    const TIDAL_ALBUM = /^https?:\/\/(?:www\.|listen\.|store\.)?tidal\.com\/(?:browse\/)?album\/\d+/i;

    function fix() {
        for (const link of document.querySelectorAll('figure.cover-image a.label[href*="/add-cover-art"]')) {
            const url = new URL(link.href);
            const figure = link.closest('figure');
            const image = [figure.querySelector('a[href*="resources.tidal.com/images/"]')?.href,
                figure.querySelector('img[src*="resources.tidal.com/images/"]')?.src].find(Boolean);
            if (!image) continue;
            let changed = false;
            for (const [key, value] of [...url.searchParams]) {
                if (/^x_seed\.image\.\d+\.url$/.test(key) && TIDAL_ALBUM.test(value)) {
                    url.searchParams.set(key, image.replace(/\/\d+x\d+\.(?:jpg|png)$/, '/origin.jpg'));
                    if (!url.searchParams.has(key.replace(/url$/, 'types'))) {
                        url.searchParams.set(key.replace(/url$/, 'types'), '[1]');
                    }
                    changed = true;
                }
            }
            if (changed) {
                link.href = url.href;
                link.title = 'Seeds the Tidal image file directly (Harmony ToolBox), ' +
                    'so Enhanced Cover Art Uploads does not need tidal.com.';
            }
        }
    }

    fix();
    new MutationObserver(fix).observe(document.body, { childList: true, subtree: true });
})();
} // end of the MusicBrainz retry block
