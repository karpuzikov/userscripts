// ==UserScript==
// @name         Beatport - MusicBrainz Importer
// @namespace    https://github.com/karpuzikov/userscripts
// @version      1.5.21
// @description  Import Beatport and BPTopTracker releases into MusicBrainz, with ISRC matching and built-in relationship linking for new and existing releases.
// @author       karpuzikov
// @match        https://www.beatport.com/*
// @match        https://musicbrainz.org/release/*
// @match        https://beta.musicbrainz.org/release/add*
// @match        *://www.bptoptracker.com/*
// @match        *://bptoptracker.com/*
// @connect      musicbrainz.org
// @connect      harmony.pulsewidth.org.uk
// @connect      www.beatport.com
// @connect      api.github.com
// @connect      music.apple.com
// @connect      amp-api.music.apple.com
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_xmlhttpRequest
// @grant        unsafeWindow
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/musicbrainz-tools/beatport-musicbrainz-importer/Beatport_MusicBrainz_Importer.user.js
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/musicbrainz-tools/beatport-musicbrainz-importer/Beatport_MusicBrainz_Importer.user.js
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
            console.warn(`[Beatport - MusicBrainz Importer] MusicBrainz ${response.status}; retry ${attempt} in 1 s.`);
        } catch (error) {
            console.warn(`[Beatport - MusicBrainz Importer] MusicBrainz request failed (${error?.message || error}); retry ${attempt} in 1 s.`);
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
        console.warn(`[Beatport - MusicBrainz Importer] MusicBrainz ${why}; retry ${attempt} in 1 s.`);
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

const __bpMbNativeFetch = fetch;
const __bpMbNativeGmXmlhttpRequest = GM_xmlhttpRequest;

// Release actions run on musicbrainz.org itself (see the last section).
function __bpMbActionsUrl(beatportUrl, releaseId) {
    // For new imports MusicBrainz appends release_mbid to this redirect target.
    const url = new URL('https://musicbrainz.org/release/' + (releaseId || 'bpmb-actions'));
    url.searchParams.set('bpmb_source', beatportUrl);
    return url.href;
}

function __bpMbActionLink(candidate, source) {
    const link = document.createElement('a');
    link.href = __bpMbActionsUrl(source, candidate.id);
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    link.textContent = 'Action';
    const label = [candidate.title || candidate.id, candidate.disambiguation].filter(Boolean).join(' - ');
    link.title = 'Link Beatport relationships: ' + label;
    link.setAttribute('aria-label', link.title);
    link.style.cssText = 'display:inline-flex;align-items:center;font-weight:600;font-size:12px;line-height:1;font-family:inherit;color:#fff;text-decoration:none;padding:5px 11px;margin-left:6px;border:1px solid rgba(255,255,255,.28);border-radius:6px;background:rgba(255,255,255,.06);cursor:pointer;transition:background .12s ease,border-color .12s ease;';
    link.addEventListener('mouseenter', () => { link.style.background = 'rgba(255,255,255,.14)'; link.style.borderColor = 'rgba(255,255,255,.5)'; });
    link.addEventListener('mouseleave', () => { link.style.background = 'rgba(255,255,255,.06)'; link.style.borderColor = 'rgba(255,255,255,.28)'; });
    return link;
}

// Broken-chain logo: open the release's MusicBrainz edit page seeded with the Beatport link
// (and the catalog number, when the release has none yet).
function __bpMbExistingCatalogInfo(mbid) {
    return new Promise(resolve => {
        __bpMbGmXmlhttpRequest({
            method: 'GET',
            url: 'https://musicbrainz.org/ws/2/release/' + mbid + '?inc=labels&fmt=json',
            timeout: 30000,
            onload: response => {
                try {
                    resolve(JSON.parse(response.responseText)['label-info'] || []);
                } catch {
                    resolve(null);
                }
            },
            onerror: () => resolve(null),
            ontimeout: () => resolve(null),
        });
    });
}

function __bpMbAttachEditSeed(link, mbid, beatportUrl, getCatalogNumber, barcode) {
    // The seed is POSTed from musicbrainz.org itself (see the end of the file), so the
    // editor opens directly, without MusicBrainz's cross-site "Confirm form submission" page.
    const seedUrl = catalogNumber => {
        const url = new URL('https://musicbrainz.org/release/' + mbid);
        url.searchParams.set('bpmb_seed', beatportUrl);
        if (barcode) url.searchParams.set('bpmb_bc', String(barcode));
        if (catalogNumber) url.searchParams.set('bpmb_cat', catalogNumber);
        return url.href;
    };
    link.href = seedUrl('');
    Promise.resolve()
        .then(() => getCatalogNumber())
        .then(value => {
            const catalogNumber = String(value || '').trim();
            if (catalogNumber) link.href = seedUrl(catalogNumber);
        })
        .catch(() => { /* catalog number is optional */ });
}

const __bpMbBeatportMeta = new Map();

function __bpMbTokens(value) {
    return new Set(String(value || '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
        .split(/[^\p{L}\p{N}]+/u).filter(token => token.length > 1));
}

function __bpMbNamesOverlap(first, second) {
    const a = __bpMbTokens(first);
    const b = __bpMbTokens(second);
    if (!a.size || !b.size) return false;
    const common = [...a].filter(token => b.has(token)).length;
    return common / Math.min(a.size, b.size) >= 0.6;
}

function __bpMbArtistNames(mbRelease) {
    const names = [];
    for (const credit of mbRelease?.['artist-credit'] || []) {
        if (credit?.name) names.push(credit.name);
        if (credit?.artist?.name) names.push(credit.artist.name);
    }
    return names;
}

function __bpMbLooksWronglyAssigned(candidate, beatportTitle, beatportArtists) {
    // A barcode match whose title AND artists both differ from the Beatport release: the barcode was probably entered on the wrong release.
    const mbArtists = candidate?.artists || [];
    if (!candidate?.title || !beatportTitle || !mbArtists.length || !beatportArtists?.length) return false;
    if (mbArtists.some(name => /^various artists$/i.test(name))) return false;
    if (__bpMbNamesOverlap(candidate.title, beatportTitle)) return false;
    return !beatportArtists.some(mine => mbArtists.some(theirs => __bpMbNamesOverlap(mine, theirs)));
}

// Import rule for every source: an artist who only remixes is not an artist of the track or the release.
function __bpMbPlainName(value) {
    return ' ' + String(value || '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
        .replace(/[^\p{L}\p{N}]+/gu, ' ').trim() + ' ';
}

function __bpMbIsRemixer(name, title, remixers = []) {
    const wanted = __bpMbPlainName(name);
    if (wanted.trim() === '') return false;
    if (remixers.some(item => __bpMbPlainName(item?.name || item) === wanted)) return true;
    return (String(title || '').match(/[([][^()\[\]]*[)\]]/g) || []).some(group =>
        /\b(remix|mix|edit|rework|dub|bootleg|flip|refix|vip)\b/i.test(group) &&
        __bpMbPlainName(group).includes(wanted));
}

function __bpMbTrackArtists(artists, title, remixers) {
    const kept = (artists || []).filter(artist => !__bpMbIsRemixer(artist?.name || artist, title, remixers));
    return kept.length ? kept : (artists || []);
}

// tracks: [{artists, title, remixers}]
function __bpMbReleaseArtists(artists, tracks) {
    const kept = (artists || []).filter(artist => {
        const name = artist?.name || artist;
        if (!tracks.some(track => __bpMbIsRemixer(name, track.title, track.remixers))) return true;
        return tracks.some(track => __bpMbTrackArtists(track.artists, track.title, track.remixers)
            .some(other => __bpMbPlainName(other?.name || other) === __bpMbPlainName(name)));
    });
    return kept.length ? kept : (artists || []);
}

// Digital labels often use the barcode as the catalog number.
function __bpMbIsBarcode(value) {
    if (!/^[0-9]{12,14}$/.test(value)) return false;
    const digits = [...value].reverse().map(Number);
    return digits.reduce((sum, digit, index) => sum + digit * (index % 2 ? 3 : 1), 0) % 10 === 0;
}

function __bpMbIsPhysicalOnly(release) {
    // Beatport sells digital releases only: a barcode match on a CD/vinyl-only release is not a candidate.
    const formats = (release?.media || []).map(medium => String(medium?.format || '')).filter(Boolean);
    return formats.length > 0 && !formats.some(format => /digital/i.test(format));
}

function __bpMbSleep(ms) {
    return new Promise(resolve => setTimeout(resolve, ms));
}

function __bpMbIsMusicBrainzUrl(value) {
    const raw = typeof value === 'string'
        ? value
        : (value?.url || String(value || ''));
    try {
        const url = new URL(raw, location.href);
        const host = url.hostname.toLowerCase();
        return host === 'musicbrainz.org' ||
            host.endsWith('.musicbrainz.org');
    } catch {
        return false;
    }
}

async function __bpMbFetch(input, init) {
    if (!__bpMbIsMusicBrainzUrl(input)) {
        return __bpMbNativeFetch(input, init);
    }
    for (;;) {
        const response = await __bpMbNativeFetch(input, init);
        if (response.status !== 503) return response;
        await __bpMbSleep(1000);
    }
}

function __bpMbGmXmlhttpRequest(details) {
    if (!__bpMbIsMusicBrainzUrl(details?.url)) {
        return __bpMbNativeGmXmlhttpRequest(details);
    }

    let currentRequest = null;
    let retryTimer = null;
    let aborted = false;

    const issue = () => {
        if (aborted) return;
        const originalOnload = details.onload;
        currentRequest = __bpMbNativeGmXmlhttpRequest({
            ...details,
            onload(response) {
                if (aborted) return;
                if (response.status === 503) {
                    retryTimer = setTimeout(issue, 1000);
                    return;
                }
                originalOnload?.(response);
            },
        });
    };

    issue();
    return {
        abort() {
            aborted = true;
            if (retryTimer !== null) clearTimeout(retryTimer);
            currentRequest?.abort?.();
        },
    };
}

// BPTopTracker HTTP 500 fallback
(() => {
    'use strict';

    if (!/^(?:www\.)?bptoptracker\.com$/i.test(location.hostname)) return;

    let redirected = false;

    function redirectToBeatport() {
        if (redirected) return;
        redirected = true;
        window.__beatportMbRedirecting = true;

        const target =
            'https://www.beatport.com' +
            window.location.pathname +
            window.location.search +
            window.location.hash;

        window.location.replace(target);
    }

    function getNavigationStatus() {
        try {
            const navigation = performance.getEntriesByType('navigation')[0];
            const status = Number(navigation?.responseStatus);
            return Number.isFinite(status) ? status : 0;
        } catch {
            return 0;
        }
    }

    function looksLike500Page() {
        const status = getNavigationStatus();
        if (status === 500) return true;

        const title = (document.title || '').replace(/\s+/g, ' ').trim();
        const body = (document.body?.innerText || '')
            .replace(/\s+/g, ' ')
            .trim()
            .slice(0, 10000);

        const combined = (title + ' ' + body).toLowerCase();

        if (
            /\b500\b/.test(combined) &&
            /(internal server error|server error|http error)/i.test(combined)
        ) {
            return true;
        }

        return /\binternal server error\b/i.test(title);
    }

    function check() {
        if (!redirected && looksLike500Page()) {
            redirectToBeatport();
        }
    }

    check();

    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', check, {once: true});
    } else {
        check();
    }

    window.addEventListener('load', check, {once: true});

    const observer = new MutationObserver(check);
    observer.observe(document.documentElement, {
        childList: true,
        subtree: true,
        characterData: true,
    });

    setTimeout(() => observer.disconnect(), 10000);
})();

(() => {
    'use strict';

    if (location.hostname !== 'www.beatport.com') return;

    const MB_ADD_RELEASE = 'https://musicbrainz.org/release/add';
    const MB_WS = 'https://musicbrainz.org/ws/2';
    const MAGIC_ISRC = 'https://magicisrc.kepstin.ca/';
    const APPLE_API_BASE = 'https://amp-api.music.apple.com/v1';
    const HARMONY_URL = 'https://harmony.pulsewidth.org.uk/';
    const PURCHASE_FOR_DOWNLOAD = 74;
    const PAID_STREAMING = 980;
    const VARIOUS_ARTISTS_MBID = '89ad4ac3-39f7-470e-963a-56509c546377';
    const UI_ID = 'beatport-musicbrainz-importer';
    const MB_RELEASE_INDICATOR_ID = 'beatport-mb-release-indicator';
    const MB_RELEASE_INDICATOR_STYLE_ID = 'beatport-mb-release-indicator-style';
    const MB_RELEASE_LINK_CACHE_KEY = 'beatport-mb-release-links:v4';
    const MB_RELEASE_FOUND_TTL = 30 * 24 * 60 * 60 * 1000;
    const MB_RELEASE_MISSING_TTL = 15 * 1000;
    const MAX_DIFFERENCE_MS = 7000;
    const MB_REQUEST_GAP_MS = 1100;
    const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    const ISRC_CHOICE_CACHE_KEY = 'mb-recording-matcher:isrc-choice:v1';
    const LEGACY_ISRC_CHOICE_CACHE_KEY = 'mb-recording-data-to-tracks:isrc-choice-cache:v1';
    const GITHUB_CACHE_REPO = 'karpuzikov/userscripts';
    const GITHUB_CACHE_PATH = 'musicbrainz-tools/safe-recording-matcher/isrc-choice-cache.json';
    const GITHUB_API_BASE = 'https://api.github.com';
    const PENDING_IMPORT_KEY = 'beatport-mb-importer:pending:v1';
    const BEATPORT_REL_UUID = {
        artist: 'f8319a2f-f824-4617-81c8-be6560b3b203',
        label: 'dc1a65f4-6458-4f3d-bbb1-57e58668d6e7',
    };
    const GITHUB_SCRIPT_URL = 'https://github.com/karpuzikov/userscripts/blob/main/musicbrainz-tools/beatport-musicbrainz-importer/Beatport_MusicBrainz_Importer.user.js';

    const RELEASE_LINK_TYPE_IDS = new Map([
        ['free streaming', 85],
        ['streaming', 980],
        ['paid streaming', 980],
        ['purchase for download', 74],
        ['paid download', 74],
        ['download for free', 75],
        ['free download', 75],
        ['purchase for mail-order', 79],
        ['mail order', 79],
        ['discography entry', 288],
        ['license', 301],
        ['get the music', 73],
        ['production', 72],
        ['crowdfunding page', 906],
        ['show notes', 729],
        ['other databases', 82],
        ['discogs', 76],
        ['vgmdb', 86],
        ['secondhandsongs', 308],
        ['allmusic', 755],
        ['bookbrainz', 850],
    ]);

    let nextMbRequestAt = 0;
    let appleTokenPromise = null;
    let processSerial = 0;
    const mbReleaseLinkPending = new Map();
    let currentReleaseForIndicator = null;

    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

    function normalizeSpace(value) {
        return String(value ?? '').replace(/\s+/g, ' ').trim();
    }

    function normalizeIsrc(value) {
        const code = String(value ?? '').replace(/-/g, '').trim().toUpperCase();
        return /^[A-Z]{2}[A-Z0-9]{3}\d{7}$/.test(code) ? code : '';
    }

    function normalizeTitle(value) {
        return String(value ?? '')
            .normalize('NFKC')
            .replace(/[\u2018\u2019\u02bc]/g, "'")
            .replace(/[\u2010-\u2015\u2212]/g, '-')
            .replace(/\s+/g, ' ')
            .trim()
            .toLowerCase()
            .replace(/\bremixed\s+by\b/gi, 'remix')
            .replace(/\b(?:remix|rmx|mix)\b/gi, 'remix')
            .replace(/ремикс/giu, 'remix')
            .replace(/\b(?:featuring|feat|ft)\.?\b/gi, 'feat')
            .replace(/\b(?:instrumental|inst)\.?\b/gi, 'instrumental')
            .replace(/\b(?:a\s+cappella|acappella|acapella)\b/gi, 'acapella')
            .replace(/\b(?:radio\s+version|radio\s+edit)\b/gi, 'radio')
            .replace(/\b(?:acoustic\s+version|acoustic)\b/gi, 'acoustic')
            .replace(/\b(?:live\s+version|live)\b/gi, 'live')
            .replace(/[.'`´]/g, '')
            .replace(/[^\p{L}\p{N}]+/gu, ' ')
            .replace(/\s+/g, ' ')
            .trim();
    }

    function cleanBeatportUrl() {
        const match = location.href.match(/^https:\/\/www\.beatport\.com\/(?:[a-z]{2}(?:-[a-z]{2})?\/)?release\/[^?#]+\/\d+/i);
        return match ? match[0] : location.href.split(/[?#]/)[0];
    }

    function releasePathParts() {
        const match = location.pathname.match(/^\/(?:([a-z]{2}(?:-[a-z]{2})?)\/)?release\/([^/]+)\/(\d+)\/?$/i);
        if (!match) return null;
        return {
            locale: match[1] || 'en',
            slug: match[2],
            id: match[3],
        };
    }

    function parseNextData() {
        const node = document.getElementById('__NEXT_DATA__');
        if (!node?.textContent) return null;
        try {
            return JSON.parse(node.textContent);
        } catch (error) {
            console.error('[Beatport MB Importer] Failed to parse __NEXT_DATA__', error);
            return null;
        }
    }

    function findTracksQuery(pageProps, releaseId = pageProps?.release?.id, page = null) {
        const queries = pageProps?.dehydratedState?.queries || [];
        const wantedReleaseId = String(releaseId ?? '');

        const exact = queries.filter(query => {
            const key = query?.queryKey;
            if (!Array.isArray(key) || key[0] !== 'tracks') return false;

            const options = key[1] || {};
            const queryReleaseId = options.release_id ?? options.releaseId;
            if (wantedReleaseId && String(queryReleaseId ?? '') !== wantedReleaseId) return false;
            if (page != null && Number(options.page || 1) !== Number(page)) return false;
            return true;
        });

        if (exact.length) return exact[0];

        const trackQueries = queries.filter(query => {
            const key = query?.queryKey;
            return Array.isArray(key) && key[0] === 'tracks';
        });

        return trackQueries.length === 1 ? trackQueries[0] : null;
    }

    async function fetchPageProps(buildId, parts, page = 1) {
        let url = `https://www.beatport.com/_next/data/${encodeURIComponent(buildId)}/${encodeURIComponent(parts.locale)}/release/${encodeURIComponent(parts.slug)}/${encodeURIComponent(parts.id)}.json?id=${encodeURIComponent(parts.id)}`;
        if (page > 1) {
            url += `&per_page=100&page=${page}&description=${encodeURIComponent(parts.slug)}`;
        }
        const response = await __bpMbFetch(url, { credentials: 'same-origin' });
        if (!response.ok) throw new Error(`Beatport metadata request failed: HTTP ${response.status}`);
        const json = await response.json();
        return json.pageProps || json.props?.pageProps || null;
    }

    /*
     * Since Nov 2026 Beatport no longer embeds a "tracks" query in the release
     * page data; release.tracks holds only API URLs. Load each track page's data
     * and add an equivalent "tracks" query so the rest of the importer is unchanged.
     * shortcut: tracks load one by one and Beatport no longer exposes available_worldwide
     * (so no XW country); batch requests if large releases get slow.
     */
    async function buildTracksQueryFromBeatportTrackPages(buildId, parts, pageProps) {
        const trackIds = (pageProps?.release?.tracks || [])
            .map(trackUrl => String(trackUrl).match(/\/tracks\/(\d+)\/?$/)?.[1])
            .filter(Boolean);
        if (!trackIds.length) return null;

        const results = [];
        for (const trackId of trackIds) {
            const url = `https://www.beatport.com/_next/data/${encodeURIComponent(buildId)}/${encodeURIComponent(parts.locale)}/track/track/${trackId}.json?id=${trackId}`;
            const response = await __bpMbFetch(url, { credentials: 'same-origin' });
            if (!response.ok) throw new Error(`Beatport track ${trackId} request failed: HTTP ${response.status}`);
            const json = await response.json();
            const details = (json.pageProps?.dehydratedState?.queries || [])
                .find(query => query?.queryKey?.[0] === `track-details-${trackId}`)?.state?.data;
            if (!details) throw new Error(`Beatport track ${trackId} details were not found`);
            results.push({
                id: details.track_id,
                name: details.track_name,
                mix_name: details.mix_name,
                artists: details.artists || [],
                isrc: details.isrc,
                length_ms: details.track_length_ms,
                number: details.track_number,
                bpm: details.bpm,
                key: details.key,
                genre: details.genre,
                label: details.label,
                release: details.release,
            });
        }

        const query = {
            queryKey: ['tracks', { release_id: parts.id, page: 1 }],
            state: { data: { results, count: results.length } },
        };
        pageProps.dehydratedState = pageProps.dehydratedState || {};
        pageProps.dehydratedState.queries = pageProps.dehydratedState.queries || [];
        pageProps.dehydratedState.queries.push(query);
        return query;
    }

    async function getCurrentPageProps() {
        const parts = releasePathParts();
        if (!parts) return null;

        const next = parseNextData();
        if (!next?.buildId) return null;

        let pageProps = next?.props?.pageProps || null;
        if (String(pageProps?.release?.id || '') !== parts.id) {
            pageProps = await fetchPageProps(next.buildId, parts, 1);
        }
        if (!pageProps?.release) return null;

        let query = findTracksQuery(pageProps, parts.id, 1);
        let currentResults = query?.state?.data?.results || [];
        let expected = Number(
            pageProps.release.track_count ||
            query?.state?.data?.count ||
            0
        );

        /*
         * Beatport's hydrated page state can contain stale/partial track data,
         * or more than one generic "tracks" query. Re-fetch the release payload
         * when the selected query is incomplete before doing anything else.
         */
        if (!query || (expected && currentResults.length < Math.min(expected, 100))) {
            const freshProps = await fetchPageProps(next.buildId, parts, 1);
            if (String(freshProps?.release?.id || '') === parts.id) {
                pageProps = freshProps;
                query = findTracksQuery(pageProps, parts.id, 1);
                currentResults = query?.state?.data?.results || [];
                expected = Number(
                    pageProps.release.track_count ||
                    query?.state?.data?.count ||
                    expected ||
                    0
                );
            }
        }

        if (!query) {
            query = await buildTracksQueryFromBeatportTrackPages(next.buildId, parts, pageProps);
            currentResults = query?.state?.data?.results || [];
        }

        if (!query) {
            throw new Error('Could not find the Beatport track query for this release');
        }

        if (expected > 100) {
            const pages = Math.ceil(expected / 100);
            const all = [];
            const seen = new Set();

            for (let page = 1; page <= pages; page++) {
                const props = page === 1 ? pageProps : await fetchPageProps(next.buildId, parts, page);
                const results = findTracksQuery(props, parts.id, page)?.state?.data?.results || [];
                for (const track of results) {
                    const key = track?.id ?? track?.url;
                    if (key == null || seen.has(String(key))) continue;
                    seen.add(String(key));
                    all.push(track);
                }
            }

            if (all.length) {
                query.state.data.results = all;
                currentResults = all;
            }
        }

        const releaseTracks = currentResults.filter(track =>
            String(track?.release?.id || parts.id) === parts.id
        );

        if (expected && releaseTracks.length !== expected) {
            throw new Error(
                `Beatport returned an incomplete tracklist (${releaseTracks.length}/${expected}). Reload the page and try again.`
            );
        }

        return pageProps;
    }

    function trackIdFromHref(value) {
        if (!value) return '';
        try {
            const url = new URL(value, location.href);
            return url.pathname.match(/\/track\/[^/]+\/(\d+)\/?$/i)?.[1] || '';
        } catch {
            return String(value).match(/\/tracks?\/(\d+)\/?$/i)?.[1] || '';
        }
    }

    function orderTracksFromDom(trackResults) {
        const byId = new Map(
            (trackResults || [])
                .filter(track => track?.id != null)
                .map(track => [String(track.id), track])
        );
        if (!byId.size) return null;

        const ids = [];
        const seen = new Set();
        for (const anchor of document.querySelectorAll('a[href*="/track/"]')) {
            const id = trackIdFromHref(anchor.href);
            if (!id || !byId.has(id) || seen.has(id)) continue;
            seen.add(id);
            ids.push(id);
        }

        return ids.length === byId.size
            ? ids.map(id => byId.get(id))
            : null;
    }

    function orderTracks(release, trackResults) {
        const releaseId = String(release?.id || '');
        const results = (trackResults || []).filter(track =>
            String(track?.release?.id || releaseId) === releaseId
        );

        /*
         * Beatport's embedded/API track arrays are NOT guaranteed to be in the
         * same order as the numbered tracklist shown on the release page.
         * Use the rendered DOM order when it is complete. The fallback below is
         * only for non-destructive page metadata/UI; importing requires the DOM
         * order to be verified separately.
         */
        return orderTracksFromDom(results) || [...results];
    }

    async function requireRenderedTrackOrder(trackResults, timeoutMs = 15000) {
        const deadline = Date.now() + timeoutMs;

        while (Date.now() <= deadline) {
            const ordered = orderTracksFromDom(trackResults);
            if (ordered) return ordered;
            await sleep(250);
        }

        throw new Error(
            'Could not verify the complete numbered Beatport tracklist. ' +
            'Wait for the full tracklist to finish loading, then try again.'
        );
    }

    function gmTextRequest(url, { headers = {}, timeout = 60000, allow404 = false } = {}) {
        return new Promise((resolve, reject) => {
            __bpMbGmXmlhttpRequest({
                method: 'GET',
                url,
                headers,
                timeout,
                onload(response) {
                    if (response.status >= 200 && response.status < 400) {
                        resolve({
                            text: response.responseText,
                            finalUrl: response.finalUrl || url,
                            status: response.status,
                        });
                    } else if (allow404 && response.status === 404) {
                        resolve(null);
                    } else {
                        reject(new Error(`HTTP ${response.status}: ${url}`));
                    }
                },
                ontimeout() {
                    reject(new Error(`Request timed out: ${url}`));
                },
                onerror() {
                    reject(new Error(`Request failed: ${url}`));
                },
            });
        });
    }

    function mbHttpGet(url) {
        return new Promise((resolve, reject) => {
            __bpMbGmXmlhttpRequest({
                method: 'GET',
                url,
                headers: { Accept: 'application/json' },
                timeout: 20000,
                onload(response) {
                    resolve(response);
                },
                ontimeout() {
                    reject(new Error('MusicBrainz request timed out'));
                },
                onerror() {
                    reject(new Error('MusicBrainz request failed'));
                },
            });
        });
    }

    async function mbJson(path, { allow404 = false } = {}) {
        const url = path.startsWith('http') ? path : MB_WS + path;

        // Keep trying every second until MusicBrainz answers: network failures,
        // rate limits (429/503) and other 5xx errors are transient.
        for (;;) {
            const wait = Math.max(0, nextMbRequestAt - Date.now());
            if (wait) await sleep(wait);
            nextMbRequestAt = Date.now() + MB_REQUEST_GAP_MS;

            let response;
            try {
                response = await mbHttpGet(url);
            } catch (error) {
                console.warn('[Beatport MB Importer] MusicBrainz request failed, retrying:', url, error);
                await sleep(1000);
                continue;
            }

            if (response.status === 429 || response.status >= 500) {
                await sleep(1000);
                continue;
            }

            if (allow404 && response.status === 404) return null;
            if (response.status < 200 || response.status >= 400) {
                throw new Error(`MusicBrainz API HTTP ${response.status}: ${url}`);
            }

            return JSON.parse(response.responseText);
        }
    }

    function artistKey(artist) {
        return artist?.id != null
            ? `id:${artist.id}`
            : `name:${normalizeSpace(artist?.name).toLocaleLowerCase()}`;
    }

    function makeCredits(artists) {
        return (artists || []).filter(a => a?.name).map((artist, index, list) => ({
            artist_name: artist.name,
            credited_name: artist.name,
            mbid: artist.mbid || null,
            join_phrase: index < list.length - 1 ? ', ' : '',
        }));
    }

    function determineReleaseArtists(release, tracks) {
        const credited = tracks.map(track => ({artists: track?.artists || [], title: trackTitle(track), remixers: track?.remixers || []}));
        const releaseArtists = __bpMbReleaseArtists((release?.artists || []).filter(a => a?.name), credited);
        const trackSets = tracks
            .filter(track => Array.isArray(track?.artists) && track.artists.length)
            .map(track => new Set(track.artists.map(artistKey)));

        if (trackSets.length) {
            const common = releaseArtists.filter(artist => trackSets.every(set => set.has(artistKey(artist))));
            if (common.length) return makeCredits(common);
        }

        if (releaseArtists.length === 1) return makeCredits(releaseArtists);
        if (releaseArtists.length > 1 && releaseArtists.length <= 4) return makeCredits(releaseArtists);

        return [{
            artist_name: 'Various Artists',
            credited_name: 'Various Artists',
            mbid: VARIOUS_ARTISTS_MBID,
            join_phrase: '',
        }];
    }

    function trackTitle(track) {
        const title = normalizeSpace(track?.name);
        const mix = normalizeSpace(track?.mix_name);
        if (!mix || /^original mix$/i.test(mix)) return title;
        const suffix = `(${mix})`;
        if (title.toLocaleLowerCase().endsWith(suffix.toLocaleLowerCase())) return title;
        return `${title} ${suffix}`;
    }

    function mapReleaseType(typeName) {
        const type = normalizeSpace(typeName).toLocaleLowerCase();
        if (type === 'album') return 'Album';
        if (type === 'single') return 'Single';
        if (type === 'ep') return 'EP';
        if (type === 'broadcast') return 'Broadcast';
        if (type === 'other') return 'Other';
        return '';
    }

    function addArtistCreditParams(params, prefix, credits) {
        credits.forEach((credit, index) => {
            params.push([`${prefix}artist_credit.names.${index}.name`, credit.credited_name || credit.artist_name]);
            params.push([`${prefix}artist_credit.names.${index}.artist.name`, credit.artist_name]);
            if (credit.mbid) params.push([`${prefix}artist_credit.names.${index}.mbid`, credit.mbid]);
            if (credit.join_phrase) params.push([`${prefix}artist_credit.names.${index}.join_phrase`, credit.join_phrase]);
        });
    }

    function beatportEntityUrl(entity, type) {
        if (!entity) return '';

        const candidates = [
            entity.url,
            entity.href,
            entity.web_url,
        ].filter(Boolean);

        for (const candidate of candidates) {
            try {
                const url = new URL(candidate, 'https://www.beatport.com');
                if (url.hostname.endsWith('beatport.com')) {
                    url.protocol = 'https:';
                    url.hostname = 'www.beatport.com';
                    url.search = '';
                    url.hash = '';
                    return url.href.replace(/\/$/, '');
                }
            } catch {}
        }

        if (entity.id != null) {
            const links = [...document.querySelectorAll(`a[href*="/${type}/"]`)];
            const found = links.find(link => {
                try {
                    return new URL(link.href, location.href).pathname.match(new RegExp(`/${type}/[^/]+/${entity.id}/?$`, 'i'));
                } catch {
                    return false;
                }
            });
            if (found) {
                const url = new URL(found.href, location.href);
                url.hostname = 'www.beatport.com';
                url.search = '';
                url.hash = '';
                return url.href.replace(/\/$/, '');
            }
        }

        if (entity.slug && entity.id != null) {
            return `https://www.beatport.com/${type}/${entity.slug}/${entity.id}`;
        }

        return '';
    }

    function canonicalUrlKey(value) {
        let url;
        try {
            url = new URL(value);
        } catch {
            return String(value || '').trim().toLowerCase();
        }

        url.hash = '';
        url.search = '';
        url.protocol = 'https:';
        url.hostname = url.hostname.toLowerCase().replace(/^www\./, '');
        url.pathname = url.pathname.replace(/\/+$/, '');
        return url.href.toLowerCase();
    }

    function providerFamily(value) {
        let url;
        try {
            url = new URL(value);
        } catch {
            return '';
        }

        const host = url.hostname.toLowerCase().replace(/^www\./, '');
        if (host === 'open.spotify.com') return 'spotify';
        if (host === 'deezer.com') return 'deezer';
        if (host === 'tidal.com' || host === 'listen.tidal.com') return 'tidal';
        if (host === 'music.apple.com' || host === 'itunes.apple.com' || host === 'geo.music.apple.com' || host === 'geo.itunes.apple.com') return 'apple';
        if (host === 'qobuz.com' || host.endsWith('.qobuz.com')) return 'qobuz';
        if (host === 'beatport.com') return 'beatport';
        if (host === 'bandcamp.com' || host.endsWith('.bandcamp.com')) return 'bandcamp';
        if (host === 'discogs.com') return 'discogs';
        return '';
    }

    function providerEntityKey(value) {
        let url;
        try {
            url = new URL(value);
        } catch {
            return canonicalUrlKey(value);
        }

        const family = providerFamily(url);
        const path = url.pathname.replace(/\/+$/, '');
        let match;

        switch (family) {
            case 'spotify':
                match = path.match(/\/(?:intl-[a-z-]+\/)?album\/([A-Za-z0-9]+)/i);
                break;
            case 'deezer':
                match = path.match(/\/(?:[a-z]{2}\/)?album\/(\d+)/i);
                break;
            case 'tidal':
                match = path.match(/\/album\/(\d+)/i);
                break;
            case 'apple':
                match = path.match(/\/album(?:\/[^/]+)?\/(\d+)/i);
                break;
            case 'qobuz':
                match = path.match(/\/album\/[^/]+\/([^/]+)$/i) || path.match(/\/album\/([^/]+)$/i);
                break;
            case 'beatport':
                match = path.match(/\/release\/[^/]+\/(\d+)/i) || path.match(/\/release\/(\d+)/i);
                break;
            case 'discogs':
                match = path.match(/\/release\/(\d+)/i);
                break;
            default:
                break;
        }

        if (match) return `${family}:${match[1].toLowerCase()}`;
        return canonicalUrlKey(url.href);
    }

    function dedupeSources(sources, sourceBeatportUrl) {
        const sourceKey = providerEntityKey(sourceBeatportUrl);
        const map = new Map();

        for (const source of sources || []) {
            if (!source?.url) continue;
            const key = providerEntityKey(source.url);
            if (!key || key === sourceKey) continue;

            const current = map.get(key);
            const linkType = Number(source.linkType) || 0;
            if (!current || (!current.linkType && linkType)) {
                map.set(key, {
                    url: source.url,
                    linkType,
                    provider: providerFamily(source.url),
                });
            }
        }
        return [...map.values()];
    }

    function uniqueEntityObjects(release, tracks) {
        const artists = [];
        const seenArtists = new Set();

        for (const artist of [
            ...(release?.artists || []),
            ...tracks.flatMap(track => track?.artists || []),
        ]) {
            if (!artist?.name) continue;
            const key = artistKey(artist);
            if (seenArtists.has(key)) continue;
            seenArtists.add(key);
            artists.push(artist);
        }

        return { artists, label: release?.label || null };
    }

    async function reverseResolveBeatportLinks(release, tracks, setStatus) {
        const { artists, label } = uniqueEntityObjects(release, tracks);
        const sourceUrl = cleanBeatportUrl();
        const resourceEntries = [];

        for (const artist of artists) {
            const url = beatportEntityUrl(artist, 'artist');
            if (url) resourceEntries.push({ url, kind: 'artist', entity: artist });
        }

        const labelUrl = beatportEntityUrl(label, 'label');
        if (labelUrl) resourceEntries.push({ url: labelUrl, kind: 'label', entity: label });
        resourceEntries.push({ url: sourceUrl, kind: 'release', entity: release });

        const byResource = new Map();
        for (const entry of resourceEntries) {
            const key = canonicalUrlKey(entry.url);
            if (!byResource.has(key)) byResource.set(key, []);
            byResource.get(key).push(entry);
        }

        const resources = [...new Set(resourceEntries.map(entry => entry.url))];
        const linkedReleaseIds = new Set();
        let linkedArtists = 0;
        let linkedLabel = false;

        for (let offset = 0; offset < resources.length; offset += 25) {
            const chunk = resources.slice(offset, offset + 25);
            setStatus(`Resolving Beatport links in MusicBrainz (${Math.min(offset + chunk.length, resources.length)}/${resources.length})...`);

            const query = new URLSearchParams();
            for (const resource of chunk) query.append('resource', resource);
            query.set('inc', 'artist-rels+label-rels+release-rels');
            query.set('fmt', 'json');

            const data = await mbJson(`/url?${query.toString()}`, { allow404: true });
            if (!data) continue;

            const rows = Array.isArray(data.urls)
                ? data.urls
                : data.resource
                    ? [data]
                    : [];

            for (const row of rows) {
                const entries = byResource.get(canonicalUrlKey(row.resource)) || [];
                const relations = row.relations || [];

                for (const entry of entries) {
                    if (entry.kind === 'artist') {
                        const targets = new Map();
                        for (const rel of relations) {
                            if (rel?.['target-type'] !== 'artist' || !rel?.artist?.id) continue;
                            targets.set(rel.artist.id.toLowerCase(), rel.artist);
                        }
                        if (targets.size === 1) {
                            const target = [...targets.values()][0];
                            entry.entity.mbid = target.id;
                            entry.entity.mbName = target.name || entry.entity.name;
                            linkedArtists++;
                        }
                    } else if (entry.kind === 'label') {
                        const targets = new Map();
                        for (const rel of relations) {
                            if (rel?.['target-type'] !== 'label' || !rel?.label?.id) continue;
                            targets.set(rel.label.id.toLowerCase(), rel.label);
                        }
                        if (targets.size === 1) {
                            const target = [...targets.values()][0];
                            entry.entity.mbid = target.id;
                            entry.entity.mbName = target.name || entry.entity.name;
                            linkedLabel = true;
                        }
                    } else if (entry.kind === 'release') {
                        for (const rel of relations) {
                            if (rel?.['target-type'] === 'release' && rel?.release?.id) {
                                linkedReleaseIds.add(rel.release.id);
                            }
                        }
                    }
                }
            }
        }

        const resolvedArtists = new Map(
            artists
                .filter(artist => artist.mbid)
                .map(artist => [artistKey(artist), { mbid: artist.mbid, mbName: artist.mbName }])
        );
        for (const artist of [
            ...(release?.artists || []),
            ...tracks.flatMap(track => track?.artists || []),
        ]) {
            const resolved = resolvedArtists.get(artistKey(artist));
            if (!resolved) continue;
            artist.mbid = resolved.mbid;
            artist.mbName = resolved.mbName || artist.name;
        }

        return {
            artistCount: artists.length,
            linkedArtists,
            linkedLabel,
            linkedReleaseIds: [...linkedReleaseIds],
        };
    }

    function cacheRecordingId(value) {
        const id = String(
            typeof value === 'string'
                ? value
                : value?.recordingMbid || value?.recordingId || value?.id || ''
        ).trim().toLowerCase();
        return UUID.test(id) ? id : '';
    }

    function normalizeChoiceMap(value) {
        const result = {};
        if (!value || typeof value !== 'object' || Array.isArray(value)) return result;

        for (const [rawIsrc, rawRecording] of Object.entries(value)) {
            const isrc = normalizeIsrc(rawIsrc);
            const recordingId = cacheRecordingId(rawRecording);
            if (isrc && recordingId) result[isrc] = recordingId;
        }
        return result;
    }

    function readIsrcChoiceCache() {
        const read = key => {
            try {
                return normalizeChoiceMap(JSON.parse(localStorage.getItem(key) || '{}'));
            } catch {
                return {};
            }
        };
        return {
            ...read(LEGACY_ISRC_CHOICE_CACHE_KEY),
            ...read(ISRC_CHOICE_CACHE_KEY),
        };
    }

    function writeIsrcChoiceCache(cache) {
        try {
            localStorage.setItem(
                ISRC_CHOICE_CACHE_KEY,
                JSON.stringify(normalizeChoiceMap(cache))
            );
        } catch {
            // Matching still works if local storage is unavailable.
        }
    }

    function cachedIsrcRecording(isrc, candidates) {
        const code = normalizeIsrc(isrc);
        if (!code) return null;

        const cache = readIsrcChoiceCache();
        const cachedId = cacheRecordingId(cache[code]);
        if (!cachedId) return null;

        const candidate = (candidates || []).find(item =>
            cacheRecordingId(item?.id) === cachedId
        );

        if (candidate) return candidate;

        delete cache[code];
        writeIsrcChoiceCache(cache);
        return null;
    }

    function rememberIsrcChoice(isrc, recordingId) {
        const code = normalizeIsrc(isrc);
        const id = cacheRecordingId(recordingId);
        if (!code || !id) return false;

        const cache = readIsrcChoiceCache();
        if (cacheRecordingId(cache[code]) === id) return false;
        cache[code] = id;
        writeIsrcChoiceCache(cache);
        return true;
    }

    function decodeBase64Utf8(text) {
        const binary = atob(String(text || '').replace(/\s+/g, ''));
        const bytes = Uint8Array.from(binary, char => char.charCodeAt(0));
        return new TextDecoder().decode(bytes);
    }

    function githubCacheGet(url) {
        return new Promise((resolve, reject) => {
            __bpMbGmXmlhttpRequest({
                method: 'GET',
                url,
                headers: {
                    Accept: 'application/vnd.github+json',
                    'X-GitHub-Api-Version': '2022-11-28',
                    'Cache-Control': 'no-cache',
                },
                timeout: 15000,
                onload: response => {
                    let data = null;
                    try {
                        data = response.responseText ? JSON.parse(response.responseText) : null;
                    } catch {
                        data = null;
                    }

                    if (response.status >= 200 && response.status < 300) {
                        resolve({status: response.status, data});
                    } else {
                        reject(new Error(
                            'GitHub API HTTP ' + response.status +
                            (data?.message ? ': ' + data.message : '')
                        ));
                    }
                },
                ontimeout: () => reject(new Error('GitHub cache request timed out')),
                onerror: () => reject(new Error('GitHub cache request failed')),
            });
        });
    }

    async function fetchGithubChoiceFile() {
        const url = GITHUB_API_BASE + '/repos/' + GITHUB_CACHE_REPO +
            '/contents/' + GITHUB_CACHE_PATH +
            '?ref=main&cb=' + Date.now();
        const response = await githubCacheGet(url);
        const data = response.data || {};
        let parsed = {version: 1, choices: {}};

        if (data.content) {
            try {
                const decoded = JSON.parse(decodeBase64Utf8(data.content));
                if (decoded && typeof decoded === 'object') {
                    parsed = {
                        version: 1,
                        choices: normalizeChoiceMap(decoded.choices),
                    };
                }
            } catch {
                throw new Error('GitHub cache JSON is invalid');
            }
        }

        return {
            choices: parsed.choices,
        };
    }

    async function pullGithubChoices() {
        const remote = await fetchGithubChoiceFile();
        const local = readIsrcChoiceCache();
        const merged = {...local, ...remote.choices};
        writeIsrcChoiceCache(merged);
        return {count: Object.keys(remote.choices).length};
    }

    function candidateCredit(candidate) {
        const parts = candidate?.['artist-credit'];
        if (!Array.isArray(parts)) return { ids: [], text: '' };
        return {
            ids: parts.map(part => part?.artist?.id).filter(Boolean),
            text: parts.map(part => (part?.name ?? part?.artist?.name ?? '') + (part?.joinphrase ?? '')).join(''),
        };
    }

    function chooseByIsrc(track, candidates, isrc = '') {
        const unique = new Map();
        for (const candidate of candidates || []) {
            if (!candidate?.id || candidate.video) continue;
            unique.set(candidate.id.toLowerCase(), candidate);
        }

        const all = [...unique.values()];
        if (!all.length) return { reason: 'No recording is linked to this ISRC' };

        if (all.length === 1) {
            return { id: all[0].id, candidate: all[0] };
        }

        const cached = cachedIsrcRecording(isrc, all);
        if (cached) {
            return { id: cached.id, candidate: cached, cached: true };
        }

        const wantedTitle = normalizeTitle(track.title);
        const titleMatches = all.filter(candidate =>
            wantedTitle && normalizeTitle(candidate.title ?? candidate.name) === wantedTitle
        );

        if (!titleMatches.length) {
            return { reason: `ISRC is linked to ${all.length} recordings, but none matches the track title` };
        }
        if (titleMatches.length === 1) {
            return { id: titleMatches[0].id, candidate: titleMatches[0] };
        }

        const artistMatches = titleMatches.filter(candidate => {
            const credit = candidateCredit(candidate);
            return track.artistIds?.length &&
                credit.ids.length === track.artistIds.length &&
                track.artistIds.every((id, index) =>
                    id && id.toLowerCase() === credit.ids[index]?.toLowerCase()
                );
        });

        const pool = artistMatches.length ? artistMatches : titleMatches;
        if (pool.length === 1) {
            return { id: pool[0].id, candidate: pool[0] };
        }

        if (Number.isInteger(track.length) && track.length > 0) {
            const ranked = pool
                .filter(candidate => Number.isInteger(candidate.length) && candidate.length > 0)
                .map(candidate => ({
                    candidate,
                    difference: Math.abs(track.length - candidate.length),
                }))
                .sort((a, b) => a.difference - b.difference);

            if (
                ranked.length &&
                ranked[0].difference <= MAX_DIFFERENCE_MS &&
                (ranked.length === 1 || ranked[0].difference < ranked[1].difference)
            ) {
                return { id: ranked[0].candidate.id, candidate: ranked[0].candidate };
            }
        }

        return { reason: 'ISRC is linked to multiple recordings with the same matching title; review manually' };
    }

    async function resolveRecordingsByIsrc(tracks, setStatus) {
        const wantedCodes = [...new Set(tracks.map(track => normalizeIsrc(track?.isrc)).filter(Boolean))];
        const candidatesByIsrc = new Map();

        for (let index = 0; index < wantedCodes.length; index++) {
            const code = wantedCodes[index];
            setStatus(`Matching recordings by ISRC (${index + 1}/${wantedCodes.length})...`);

            const data = await mbJson(
                `/isrc/${encodeURIComponent(code)}?fmt=json&inc=artist-credits`,
                { allow404: true }
            );
            candidatesByIsrc.set(code, Array.isArray(data?.recordings) ? data.recordings : []);
        }

        let matched = 0;
        for (const track of tracks) {
            const isrc = normalizeIsrc(track?.isrc);
            track._mbRecordingId = '';
            track._mbRecordingReason = '';

            if (!isrc) {
                track._mbRecordingReason = 'No ISRC';
                continue;
            }

            const decision = chooseByIsrc({
                title: trackTitle(track),
                length: Number.isInteger(Number(track?.length_ms)) ? Math.round(Number(track.length_ms)) : null,
                artistIds: (track?.artists || []).map(artist => artist.mbid).filter(Boolean),
            }, candidatesByIsrc.get(isrc) || [], isrc);

            if (decision.id) {
                track._mbRecordingId = decision.id;
                track._mbRecordingCandidate = decision.candidate || null;
                track._mbRecordingCached = Boolean(decision.cached);
                rememberIsrcChoice(isrc, decision.id);
                matched++;
            } else {
                track._mbRecordingReason = decision.reason || 'No safe recording match';
            }
        }

        return {
            isrcCount: wantedCodes.length,
            matched,
            unmatched: tracks.filter(track => normalizeIsrc(track?.isrc) && !track._mbRecordingId).length,
        };
    }

    function escapeLucene(value) {
        return String(value ?? '').replace(/[+\-!(){}\[\]^"~*?:\\/|&]/g, char => '\\' + char);
    }

    function normalizedEntityName(value) {
        return normalizeSpace(value).normalize('NFKC').toLocaleLowerCase();
    }

    async function resolveExactEntityMbid(kind, entity) {
        if (!entity?.name || entity.mbid) return entity?.mbid || '';

        const field = kind === 'artist' ? 'artist' : 'label';
        const query = field + ':"' + escapeLucene(entity.name) + '"';
        const data = await mbJson(
            '/' + kind + '?query=' + encodeURIComponent(query) + '&fmt=json&limit=25'
        );
        const rows = Array.isArray(data?.[kind + 's']) ? data[kind + 's'] : [];
        const wanted = normalizedEntityName(entity.name);

        const exact = rows.filter(row => {
            if (!row?.id) return false;
            if (normalizedEntityName(row.name) === wanted) return true;
            return (row.aliases || []).some(alias =>
                normalizedEntityName(alias?.name) === wanted
            );
        });

        const unique = new Map(exact.map(row => [String(row.id).toLowerCase(), row]));
        if (unique.size !== 1) return '';

        const target = [...unique.values()][0];
        entity.mbid = target.id;
        entity.mbName = target.name || entity.name;
        return target.id;
    }

    function learnArtistMbidsFromRecordingCandidates(release, tracks) {
        const mappings = new Map();

        for (const track of tracks) {
            const parts = track?._mbRecordingCandidate?.['artist-credit'];
            if (!Array.isArray(parts)) continue;

            for (const part of parts) {
                const id = String(part?.artist?.id || '').toLowerCase();
                const names = [
                    part?.name,
                    part?.artist?.name,
                    ...(part?.artist?.aliases || []).map(alias => alias?.name),
                ].map(normalizedEntityName).filter(Boolean);

                if (!UUID.test(id)) continue;
                for (const name of names) {
                    if (!mappings.has(name)) mappings.set(name, new Set());
                    mappings.get(name).add(id);
                }
            }
        }

        for (const artist of [
            ...(release?.artists || []),
            ...tracks.flatMap(track => track?.artists || []),
        ]) {
            if (!artist?.name || artist.mbid) continue;
            const ids = mappings.get(normalizedEntityName(artist.name));
            if (ids?.size === 1) artist.mbid = [...ids][0];
        }
    }

    async function resolveMissingEntityMbids(release, tracks, setStatus) {
        learnArtistMbidsFromRecordingCandidates(release, tracks);
        const {artists, label} = uniqueEntityObjects(release, tracks);

        for (let i = 0; i < artists.length; i++) {
            if (artists[i].mbid) continue;
            setStatus('Resolving MusicBrainz artist ' + (i + 1) + '/' + artists.length + '...');
            await resolveExactEntityMbid('artist', artists[i]);
        }

        if (label && !label.mbid) {
            setStatus('Resolving MusicBrainz label...');
            await resolveExactEntityMbid('label', label);
        }

        const resolvedArtists = new Map(
            artists.filter(artist => artist.mbid)
                .map(artist => [artistKey(artist), {mbid: artist.mbid, mbName: artist.mbName}])
        );
        for (const artist of [
            ...(release?.artists || []),
            ...tracks.flatMap(track => track?.artists || []),
        ]) {
            const resolved = resolvedArtists.get(artistKey(artist));
            if (!resolved) continue;
            artist.mbid = resolved.mbid;
            artist.mbName = resolved.mbName || artist.name;
        }
    }

    function beatportEntityIdentity(value, kind) {
        try {
            const path = new URL(value).pathname;
            return path.match(new RegExp('/' + kind + '/[^/]+/(\\d+)/?$', 'i'))?.[1] || '';
        } catch {
            return '';
        }
    }

    async function mbEntityHasBeatportLink(kind, mbid, beatportUrl) {
        const data = await mbJson('/' + kind + '/' + encodeURIComponent(mbid) + '?fmt=json&inc=url-rels');
        const wantedId = beatportEntityIdentity(beatportUrl, kind);
        return (data?.relations || []).some(rel => {
            const resource = rel?.url?.resource || rel?.target || '';
            if (providerFamily(resource) !== 'beatport') return false;
            if (!wantedId) return canonicalUrlKey(resource) === canonicalUrlKey(beatportUrl);
            return beatportEntityIdentity(resource, kind) === wantedId;
        });
    }

    const beatportLinkTypeIdCache = new Map();
    async function beatportLinkTypeId(kind) {
        if (beatportLinkTypeIdCache.has(kind)) return beatportLinkTypeIdCache.get(kind);
        const uuid = BEATPORT_REL_UUID[kind];
        if (!uuid) throw new Error('Unsupported MusicBrainz entity type: ' + kind);

        const response = await gmTextRequest('https://musicbrainz.org/relationship/' + uuid);
        const doc = new DOMParser().parseFromString(response.text, 'text/html');
        const match = normalizeSpace(doc.body?.textContent).match(/\bID:\s*(\d+)\b/);
        if (!match) throw new Error('Could not resolve MusicBrainz Beatport relationship type');
        beatportLinkTypeIdCache.set(kind, match[1]);
        return match[1];
    }

    function findEntityEditForm(doc, kind) {
        const prefix = 'edit-' + kind + '.';
        return [...doc.querySelectorAll('form')].find(form => {
            const method = (form.getAttribute('method') || 'get').toLowerCase();
            return method === 'post' && [...form.elements].some(element =>
                typeof element.name === 'string' && element.name.startsWith(prefix)
            );
        }) || null;
    }

    function gmFormRequest(method, url, body = null) {
        return new Promise((resolve, reject) => {
            __bpMbGmXmlhttpRequest({
                method,
                url,
                headers: body ? {
                    Accept: 'text/html,application/xhtml+xml',
                    'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
                } : {
                    Accept: 'text/html,application/xhtml+xml',
                },
                data: body || undefined,
                timeout: 30000,
                onload: response => resolve({
                    status: response.status,
                    text: response.responseText || '',
                    finalUrl: response.finalUrl || url,
                }),
                ontimeout: () => reject(new Error('MusicBrainz edit request timed out')),
                onerror: () => reject(new Error('MusicBrainz edit request failed')),
            });
        });
    }

    async function submitMissingBeatportEntityLink(kind, mbid, beatportUrl) {
        if (!UUID.test(String(mbid || '')) || !beatportUrl) return {added: false};

        if (await mbEntityHasBeatportLink(kind, mbid, beatportUrl)) {
            return {added: false, alreadyPresent: true};
        }

        const linkTypeId = await beatportLinkTypeId(kind);
        const editUrl = new URL('https://musicbrainz.org/' + kind + '/' + mbid + '/edit');
        const prefix = 'edit-' + kind + '.';
        editUrl.searchParams.set(prefix + 'url.0.text', beatportUrl);
        editUrl.searchParams.set(prefix + 'url.0.link_type_id', String(linkTypeId));
        editUrl.searchParams.set(
            prefix + 'edit_note',
            'Credited on a release linked to ' + beatportUrl + '\nAdded: the Beatport ' + kind + ' link\nScript: ' + GITHUB_SCRIPT_URL
        );

        const getResponse = await gmFormRequest('GET', editUrl.href);
        const getUrl = new URL(getResponse.finalUrl);
        if (getUrl.pathname.startsWith('/login')) {
            throw new Error('MusicBrainz login is required to add Beatport links');
        }
        if (getResponse.status < 200 || getResponse.status >= 400) {
            throw new Error('MusicBrainz edit page HTTP ' + getResponse.status);
        }

        const doc = new DOMParser().parseFromString(getResponse.text, 'text/html');
        const form = findEntityEditForm(doc, kind);
        if (!form) throw new Error('Could not find MusicBrainz ' + kind + ' edit form');

        const params = new URLSearchParams();
        for (const [key, value] of new FormData(form).entries()) {
            if (typeof value === 'string') params.append(key, value);
        }

        for (const [key, value] of editUrl.searchParams.entries()) {
            if (
                key.startsWith(prefix + 'url.') &&
                (key.endsWith('.text') || key.endsWith('.link_type_id'))
            ) {
                params.set(key, value);
            }
        }

        if (!params.has(prefix + 'edit_note')) {
            params.set(
                prefix + 'edit_note',
                'Credited on a release linked to ' + beatportUrl + '\nAdded: the Beatport ' + kind + ' link\nScript: ' + GITHUB_SCRIPT_URL
            );
        } else {
            const currentNote = params.get(prefix + 'edit_note') || '';
            if (!currentNote.includes(GITHUB_SCRIPT_URL)) {
                params.set(
                    prefix + 'edit_note',
                    (currentNote.trim() ? currentNote.trim() + '\n\n' : '') +
                    'Credited on a release linked to ' + beatportUrl + '\nAdded: the Beatport ' + kind + ' link\nScript: ' + GITHUB_SCRIPT_URL
                );
            }
        }

        const action = new URL(form.getAttribute('action') || getResponse.finalUrl, getResponse.finalUrl);
        const postResponse = await gmFormRequest('POST', action.href, params.toString());
        const finalUrl = new URL(postResponse.finalUrl);
        const stillEditing = new RegExp('^/' + kind + '/[0-9a-f-]{36}/edit/?$', 'i')
            .test(finalUrl.pathname);

        if (postResponse.status < 200 || postResponse.status >= 400 || stillEditing) {
            const postDoc = new DOMParser().parseFromString(postResponse.text, 'text/html');
            const error = [...postDoc.querySelectorAll('.error, .errors, .error-message, .field-error')]
                .map(node => normalizeSpace(node.textContent))
                .filter(Boolean)
                .slice(0, 3)
                .join(' | ');
            throw new Error(error || 'MusicBrainz did not confirm the Beatport link edit');
        }

        return {added: true};
    }

    async function addMissingBeatportEntityLinks(release, tracks, setStatus) {
        const {artists, label} = uniqueEntityObjects(release, tracks);
        const entries = [
            ...artists.map(entity => ({kind: 'artist', entity, url: beatportEntityUrl(entity, 'artist')})),
            ...(label ? [{kind: 'label', entity: label, url: beatportEntityUrl(label, 'label')}] : []),
        ].filter(entry => entry.url && entry.entity?.mbid);

        let added = 0;
        let failed = 0;
        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            setStatus(
                'Checking Beatport ' + entry.kind + ' links (' + (i + 1) + '/' + entries.length + ')...'
            );
            try {
                const result = await submitMissingBeatportEntityLink(
                    entry.kind,
                    entry.entity.mbid,
                    entry.url
                );
                if (result.added) added++;
            } catch (error) {
                failed++;
                console.warn('[Beatport MB Importer] Could not add Beatport link', entry, error);
            }
        }

        return {checked: entries.length, added, failed};
    }

    function gtinNumber(value) {
        const cleaned = String(value || '').replace(/^0+/, '') || '0';
        try {
            return BigInt(cleaned);
        } catch {
            return null;
        }
    }

    function equalGtin(a, b) {
        const left = gtinNumber(a);
        const right = gtinNumber(b);
        return left !== null && right !== null && left === right;
    }

    function releaseRelationSources(release) {
        const sources = [];
        for (const rel of release?.relations || []) {
            if (rel?.['target-type'] !== 'url' || rel?.ended || !rel?.url?.resource) continue;
            const relName = normalizeSpace(rel.type).toLocaleLowerCase();
            sources.push({
                url: rel.url.resource,
                linkType: RELEASE_LINK_TYPE_IDS.get(relName) || 0,
            });
        }
        return sources;
    }

    async function fetchReleaseSourcesByMbid(mbid, expectedBarcode = '') {
        const release = await mbJson(
            `/release/${encodeURIComponent(mbid)}?inc=url-rels+media&fmt=json`,
            {allow404: true}
        );
        if (!release) return [];

        if (
            expectedBarcode &&
            (!release.barcode || !equalGtin(release.barcode, expectedBarcode))
        ) {
            console.warn(
                '[Beatport MB Importer] Ignoring MusicBrainz release sources because its barcode does not exactly match Beatport:',
                {
                    beatportBarcode: expectedBarcode,
                    musicBrainzBarcode: release.barcode || '',
                    musicBrainzRelease: mbid,
                }
            );
            return [];
        }

        return releaseRelationSources(release);
    }

    async function findMusicBrainzSourcesByBarcode(barcode, linkedReleaseIds, setStatus) {
        if (!barcode) return [];

        setStatus('Finding MusicBrainz releases with the same barcode...');
        const search = await mbJson(`/release?query=${encodeURIComponent(`barcode:${barcode}`)}&fmt=json&limit=20`);
        const ids = new Set(linkedReleaseIds || []);

        for (const release of search?.releases || []) {
            if (
                release?.id &&
                release?.barcode &&
                equalGtin(release.barcode, barcode)
            ) {
                ids.add(release.id);
            }
        }

        const selected = [...ids].slice(0, 8);
        const sources = [];
        for (let index = 0; index < selected.length; index++) {
            setStatus(`Reading linked release sources (${index + 1}/${selected.length})...`);
            sources.push(
                ...await fetchReleaseSourcesByMbid(
                    selected[index],
                    barcode
                )
            );
        }
        return sources;
    }

    function parseAppleAlbumUrl(value) {
        let url;
        try {
            url = new URL(value);
        } catch {
            return null;
        }

        if (providerFamily(url) !== 'apple') return null;
        url.hostname = 'music.apple.com';

        const parts = url.pathname.split('/').filter(Boolean);
        const albumIndex = parts.findIndex(part => part === 'album');
        if (albumIndex < 0) return null;

        const id = parts.slice(albumIndex + 1).reverse().find(part => /^\d+$/.test(part));
        if (!id) return null;

        return {
            id,
            storefront: (parts[0] || 'us').toLowerCase(),
            pageUrl: url.href,
        };
    }

    async function getAppleMusicToken(seedUrl) {
        if (appleTokenPromise) return appleTokenPromise;

        appleTokenPromise = (async () => {
            const pages = [
                parseAppleAlbumUrl(seedUrl)?.pageUrl,
                'https://music.apple.com/us/browse',
            ].filter(Boolean);

            let lastError = null;
            for (const pageUrl of [...new Set(pages)]) {
                try {
                    const page = await gmTextRequest(pageUrl);
                    const doc = new DOMParser().parseFromString(page.text, 'text/html');
                    const scripts = [...doc.querySelectorAll('script[crossorigin][src]')];

                    for (const script of scripts) {
                        const scriptUrl = new URL(script.getAttribute('src'), pageUrl).href;
                        const source = await gmTextRequest(scriptUrl);
                        const token = source.text.match(/["'](eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)["']/)?.[1];
                        if (token) return token;
                    }
                } catch (error) {
                    lastError = error;
                }
            }

            throw lastError || new Error('Could not extract the Apple Music bearer token.');
        })();

        try {
            return await appleTokenPromise;
        } catch (error) {
            appleTokenPromise = null;
            throw error;
        }
    }

    async function appleApiRequest(apiUrl, seedUrl) {
        const token = await getAppleMusicToken(seedUrl);
        const response = await gmTextRequest(apiUrl, {
            headers: {
                Accept: 'application/json',
                Authorization: `Bearer ${token}`,
                Origin: new URL(APPLE_API_BASE).origin,
            },
        });
        return JSON.parse(response.text);
    }

    async function lookupAppleByBarcode(barcode) {
        const storefronts = ['us', 'gb', 'de', 'fr', 'jp'];
        for (const storefront of storefronts) {
            const url = new URL(`${APPLE_API_BASE}/catalog/${storefront}/albums`);
            url.searchParams.set('filter[upc]', barcode);

            try {
                const json = await appleApiRequest(url.href, 'https://music.apple.com/us/browse');
                const albums = (json.data || []).filter(item => item.type === 'albums');
                // Apple may return non-matching albums for filter[upc]; never fall back to an unchecked result.
                const album = albums.find(item => {
                    const candidateUpc = item?.attributes?.upc;
                    return candidateUpc && equalGtin(candidateUpc, barcode);
                });
                if (album?.attributes?.url) {
                    return {
                        url: album.attributes.url,
                        linkType: PAID_STREAMING,
                        provider: 'apple',
                    };
                }
            } catch (error) {
                console.debug('[Beatport MB Importer] Apple Music barcode lookup failed', storefront, error);
            }
        }
        return null;
    }

    async function lookupAppleBarcodeByUrl(value) {
        const parsed = parseAppleAlbumUrl(value);
        if (!parsed) return '';

        try {
            const json = await appleApiRequest(
                `${APPLE_API_BASE}/catalog/${parsed.storefront}/albums/${parsed.id}`,
                parsed.pageUrl
            );
            const album = (json.data || []).find(
                item => item?.type === 'albums'
            ) || json.data?.[0];
            return String(album?.attributes?.upc || '').trim();
        } catch (error) {
            console.debug(
                '[Beatport MB Importer] Apple Music URL barcode lookup failed',
                value,
                error
            );
            return '';
        }
    }

    function harmonyBarcodeFromHtml(html) {
        const doc = new DOMParser().parseFromString(html, 'text/html');
        const row = [...doc.querySelectorAll('table.release-info tr')]
            .find(item =>
                normalizeSpace(item.querySelector('th')?.textContent)
                    .toLowerCase() === 'gtin'
            );
        const text = normalizeSpace(
            row?.querySelector('td')?.textContent || ''
        );
        return text.match(
            /\b(?:\d{14}|\d{13}|\d{12}|\d{8})\b/
        )?.[0] || '';
    }

    async function lookupHarmonyBarcodeByUrl(value) {
        const lookupUrl =
            HARMONY_URL +
            'release?url=' +
            encodeURIComponent(value) +
            '&gtin=&region=&deezer=&spotify=&tidal=&qobuz=';

        try {
            const response = await gmTextRequest(lookupUrl, {
                timeout: 60000,
            });
            return harmonyBarcodeFromHtml(response.text);
        } catch (error) {
            console.debug(
                '[Beatport MB Importer] Harmony provider barcode lookup failed',
                value,
                error
            );
            return '';
        }
    }

    async function lookupProviderBarcode(value) {
        const family = providerFamily(value);
        if (!family) return '';

        return family === 'apple'
            ? lookupAppleBarcodeByUrl(value)
            : lookupHarmonyBarcodeByUrl(value);
    }

    async function validateSourcesByExactBarcode(
        sources,
        barcode,
        sourceBeatportUrl,
        setStatus
    ) {
        if (!barcode) return [];

        const candidates = dedupeSources(sources, sourceBeatportUrl);
        const validated = [];

        for (let index = 0; index < candidates.length; index++) {
            const source = candidates[index];
            const provider = providerFamily(source.url);
            setStatus(
                'Checking ' +
                (provider || 'provider') +
                ' barcode (' +
                (index + 1) +
                '/' +
                candidates.length +
                ')...'
            );

            const providerBarcode =
                await lookupProviderBarcode(source.url);

            if (
                providerBarcode &&
                equalGtin(providerBarcode, barcode)
            ) {
                validated.push(source);
                continue;
            }

            console.warn(
                '[Beatport MB Importer] Rejected release URL: exact barcode check failed',
                {
                    provider,
                    beatportBarcode: barcode,
                    providerBarcode: providerBarcode || '',
                    url: source.url,
                }
            );
        }

        return validated;
    }

    async function findReleaseSources(release, reverseInfo, setStatus) {
        const sourceUrl = cleanBeatportUrl();
        const barcode = String(release?.upc || '').trim();
        if (!barcode) return [];

        const sources = await findMusicBrainzSourcesByBarcode(
            barcode,
            reverseInfo?.linkedReleaseIds || [],
            setStatus
        );

        if (!sources.some(source => providerFamily(source.url) === 'apple')) {
            setStatus('Checking Apple Music by barcode...');
            const apple = await lookupAppleByBarcode(barcode);
            if (apple) sources.push(apple);
        }

        return validateSourcesByExactBarcode(
            sources,
            barcode,
            sourceUrl,
            setStatus
        );
    }

    function buildImport(release, tracks, extraSources = []) {
        const sourceUrl = cleanBeatportUrl();
        const params = [];
        const title = normalizeSpace(release.name);
        const releaseCredits = determineReleaseArtists(release, tracks);
        const date = String(release.new_release_date || release.publish_date || '').split('-');
        const releaseType = mapReleaseType(release?.type?.name);

        params.push(['name', title]);
        params.push(['redirect_uri', __bpMbActionsUrl(sourceUrl)]);
        addArtistCreditParams(params, '', releaseCredits);
        if (releaseType) params.push(['type', releaseType]);
        params.push(['status', 'official']);
        params.push(['packaging', 'None']);

        if (/^\d{4}$/.test(date[0] || '')) params.push(['events.0.date.year', date[0]]);
        if (/^\d{2}$/.test(date[1] || '')) params.push(['events.0.date.month', String(Number(date[1]))]);
        if (/^\d{2}$/.test(date[2] || '')) params.push(['events.0.date.day', String(Number(date[2]))]);

        const worldwide = tracks.length > 0 && tracks.every(track => track.available_worldwide === true);
        if (worldwide) params.push(['events.0.country', 'XW']);

        if (release?.upc) params.push(['barcode', String(release.upc)]);
        if (release?.label?.name) params.push(['labels.0.name', release.label.name]);
        if (release?.label?.mbid) params.push(['labels.0.mbid', release.label.mbid]);
        if (release?.catalog_number) params.push(['labels.0.catalog_number', String(release.catalog_number)]);

        const urls = [
            { url: sourceUrl, linkType: PURCHASE_FOR_DOWNLOAD },
            ...dedupeSources(extraSources, sourceUrl),
        ];
        urls.forEach((entry, index) => {
            params.push([`urls.${index}.url`, entry.url]);
            if (entry.linkType) params.push([`urls.${index}.link_type`, String(entry.linkType)]);
        });

        params.push(['mediums.0.format', 'Digital Media']);

        tracks.forEach((track, index) => {
            const prefix = `mediums.0.track.${index}.`;
            params.push([`${prefix}number`, String(index + 1)]);
            params.push([`${prefix}name`, trackTitle(track)]);

            if (track._mbRecordingId) {
                params.push([`${prefix}recording`, track._mbRecordingId]);
            }

            if (Number.isFinite(Number(track?.length_ms)) && Number(track.length_ms) > 0) {
                params.push([`${prefix}length`, String(Math.round(Number(track.length_ms)))]);
            }
            addArtistCreditParams(params, prefix, makeCredits(__bpMbTrackArtists(track?.artists, trackTitle(track), track?.remixers || [])));
        });

        const editNoteLines = [
            `Imported from Beatport: ${sourceUrl}`,
            'Added: the release',
        ];
        if (extraSources.length) {
            editNoteLines.push(`Added: ${extraSources.length} provider link(s) matched by the barcode`);
        }
        editNoteLines.push(`Script: ${GITHUB_SCRIPT_URL}`);
        params.push(['edit_note', editNoteLines.join('\n')]);

        return {
            params,
            pending: {
                beatportReleaseId: String(release.id),
                sourceUrl,
                title,
                barcode: String(release?.upc || ''),
                createdAt: Date.now(),
                tracks: tracks.map(track => ({
                    title: trackTitle(track),
                    isrc: normalizeIsrc(track?.isrc),
                    recordingId: cacheRecordingId(track?._mbRecordingId),
                    length: Number.isFinite(Number(track?.length_ms))
                        ? Math.round(Number(track.length_ms))
                        : null,
                })),
            },
            releaseCredits,
        };
    }

    function submitMusicBrainzImport(importData) {
        try {
            GM_setValue(PENDING_IMPORT_KEY, JSON.stringify(importData.pending || {}));
        } catch (error) {
            console.warn('[Beatport MB Importer] Could not save pending import state', error);
        }

        const form = document.createElement('form');
        form.method = 'post';
        form.action = MB_ADD_RELEASE;
        form.target = '_blank';
        form.acceptCharset = 'UTF-8';
        form.style.display = 'none';

        for (const [name, value] of importData.params) {
            const input = document.createElement('input');
            input.type = 'hidden';
            input.name = name;
            input.value = String(value);
            form.appendChild(input);
        }

        document.body.appendChild(form);
        form.submit();
        form.remove();
    }

    function openMusicBrainzSearch(importData, tracks) {
        const title = importData.pending.title || '';
        const artist = importData.releaseCredits.map(credit => credit.artist_name).join(', ');
        const barcode = importData.pending.barcode || '';
        const queryParts = [
            `artist:(${artist})`,
            `release:(${title})`,
            `tracks:(${tracks.length})`,
        ];
        if (barcode) queryParts.push(`barcode:${barcode}`);

        const url = new URL('https://musicbrainz.org/search');
        url.searchParams.set('query', queryParts.join(' '));
        url.searchParams.set('type', 'release');
        url.searchParams.set('advanced', '1');
        window.open(url.toString(), '_blank', 'noopener');
    }

    function openAllIsrcs(release, tracks) {
        const isrcs = tracks.map(track => normalizeIsrc(track?.isrc));
        if (!isrcs.some(Boolean)) return;

        const target = new URL(MAGIC_ISRC);
        isrcs.forEach((isrc, index) => {
            if (isrc) target.searchParams.set(`isrc1-${index + 1}`, isrc);
        });
        target.searchParams.set(
            'edit-note',
            `Matched by track position and title to ${cleanBeatportUrl()}\nAdded: the ISRCs\nScript: ${GITHUB_SCRIPT_URL}`
        );
        window.open(target.toString(), '_blank', 'noopener');
    }


    function canonicalBeatportReleaseResource() {
        const parts = releasePathParts();
        if (!parts) return '';
        return `https://www.beatport.com/release/${parts.slug.toLowerCase()}/${String(Number(parts.id))}`;
    }

    function readMbReleaseLinkCache() {
        try {
            const value = GM_getValue(MB_RELEASE_LINK_CACHE_KEY, {});
            return value && typeof value === 'object' ? value : {};
        } catch {
            return {};
        }
    }

    function writeMbReleaseLinkCache(cache) {
        try {
            const entries = Object.entries(cache)
                .sort((a, b) => Number(b[1]?.checkedAt || 0) - Number(a[1]?.checkedAt || 0))
                .slice(0, 500);
            GM_setValue(MB_RELEASE_LINK_CACHE_KEY, Object.fromEntries(entries));
        } catch {
            // Cache failure must never break the importer.
        }
    }

    function cachedMbReleaseLinks(resource, force = false) {
        if (force || !resource) return null;
        const item = readMbReleaseLinkCache()[resource];
        if (!item?.checkedAt || !Array.isArray(item.releases)) return null;

        const hasUnlinked = item.releases.some(
            release => release?.linkState === 'unlinked'
        );
        const ttl =
            item.releases.length && !hasUnlinked
                ? MB_RELEASE_FOUND_TTL
                : MB_RELEASE_MISSING_TTL;
        return Date.now() - Number(item.checkedAt) <= ttl
            ? item.releases
            : null;
    }

    function storeMbReleaseLinks(resource, releases) {
        const cache = readMbReleaseLinkCache();
        cache[resource] = {
            checkedAt: Date.now(),
            releases,
        };
        writeMbReleaseLinkCache(cache);
    }

    function parseMbReleaseRelations(data) {
        const unique = new Map();

        for (const relation of Array.isArray(data?.relations) ? data.relations : []) {
            const release = relation?.release;
            const id = String(release?.id || '').trim().toLowerCase();
            if (!UUID.test(id) || unique.has(id)) continue;

            unique.set(id, {
                id,
                title: normalizeSpace(release?.title),
                disambiguation: normalizeSpace(release?.disambiguation),
                barcode: '',
                linkState: 'linked',
            });
        }

        return [...unique.values()];
    }

    function barcodeSearchVariants(value) {
        const digits = String(value || '').replace(/\D/g, '');
        if (!digits) return [];

        const base = digits.replace(/^0+/, '') || '0';
        const variants = new Set([digits, base]);
        for (let zeros = 1; zeros <= 3; zeros++) {
            variants.add('0'.repeat(zeros) + base);
        }

        return [...variants].filter(value => /^\d{8,14}$/.test(value));
    }

    async function fetchMbReleaseForIndicator(mbid) {
        return mbJson(
            '/release/' + encodeURIComponent(mbid) + '?inc=artist-credits&fmt=json',
            {allow404: true}
        );
    }

    async function searchMbReleasesByExactBarcode(barcode) {
        const variants = barcodeSearchVariants(barcode);
        if (!variants.length) return [];

        const query = variants
            .map(value => 'barcode:' + value)
            .join(' OR ');
        const data = await mbJson(
            '/release?query=' + encodeURIComponent(query) +
            '&fmt=json&limit=100'
        );

        const unique = new Map();
        for (const release of data?.releases || []) {
            const id = String(release?.id || '').trim().toLowerCase();
            if (
                !UUID.test(id) ||
                !release?.barcode ||
                !equalGtin(release.barcode, barcode) ||
                __bpMbIsPhysicalOnly(release)
            ) {
                continue;
            }

            if (!unique.has(id)) {
                unique.set(id, {
                    id,
                    title: normalizeSpace(release?.title),
                    disambiguation: normalizeSpace(release?.disambiguation),
                    barcode: String(release.barcode),
                    artists: __bpMbArtistNames(release),
                    linkState: 'unlinked',
                });
            }
        }

        return [...unique.values()];
    }

    async function lookupMbReleasesForBeatport(
        resource,
        barcode = '',
        force = false
    ) {
        const cached = cachedMbReleaseLinks(resource, force);
        if (cached !== null) return cached;

        const pendingKey =
            resource + '|' + String(barcode || '') + (force ? ':force' : '');
        if (mbReleaseLinkPending.has(pendingKey)) {
            return mbReleaseLinkPending.get(pendingKey);
        }

        const promise = (async () => {
            try {
                // Sequential on purpose: MusicBrainz answers parallel requests with 503.
                const data = await mbJson(
                    '/url?resource=' + encodeURIComponent(resource) +
                    '&inc=release-rels&fmt=json',
                    {allow404: true}
                );

                let releases = parseMbReleaseRelations(data);

                if (barcode) {
                    const barcodeMatches = await searchMbReleasesByExactBarcode(barcode);
                    const exactLinked = [];
                    for (const candidate of releases) {
                        const known = barcodeMatches.find(item => item.id === String(candidate.id).toLowerCase());
                        const full = known || await fetchMbReleaseForIndicator(candidate.id);
                        if (
                            full?.barcode &&
                            equalGtin(full.barcode, barcode)
                        ) {
                            exactLinked.push({
                                ...candidate,
                                title: normalizeSpace(full.title) || candidate.title,
                                disambiguation:
                                    normalizeSpace(full.disambiguation) ||
                                    candidate.disambiguation,
                                barcode: String(full.barcode),
                                artists: full.artists || __bpMbArtistNames(full),
                                linkState: 'linked',
                            });
                        } else if (full?.barcode) {
                            console.warn(
                                '[Beatport MB Importer] Ignoring Beatport URL relation with barcode mismatch:',
                                {
                                    beatportBarcode: barcode,
                                    musicBrainzBarcode: full.barcode,
                                    musicBrainzRelease: candidate.id,
                                    beatportUrl: resource,
                                }
                            );
                        }
                    }
                    releases = exactLinked;

                    if (!releases.length) releases = barcodeMatches;
                }

                storeMbReleaseLinks(resource, releases);
                return releases;
            } catch (error) {
                console.warn(
                    '[Beatport MB Importer] MusicBrainz release-link lookup failed:',
                    resource,
                    error
                );
                return null;
            } finally {
                mbReleaseLinkPending.delete(pendingKey);
            }
        })();

        mbReleaseLinkPending.set(pendingKey, promise);
        return promise;
    }

    function musicBrainzCatalogSearchUrl(catalogNumber) {
        const value = normalizeSpace(catalogNumber);
        if (!value) return 'https://musicbrainz.org/search?type=release&method=indexed&query=';

        const url = new URL('https://musicbrainz.org/search');
        url.searchParams.set('query', 'catno:"' + value.replace(/"/g, '\\"') + '"');
        url.searchParams.set('type', 'release');
        url.searchParams.set('method', 'indexed');
        return url.href;
    }

        function beatportHarmonyReleaseUrl(providerUrl, musicBrainzId = '') {
        const base =
            HARMONY_URL +
            'release?url=' +
            encodeURIComponent(String(providerUrl || '')) +
            '&gtin=&region=&deezer=&spotify=&tidal=&qobuz=';

        return musicBrainzId
            ? base + '&musicbrainz=' +
                encodeURIComponent(String(musicBrainzId))
            : base;
    }

    function installMbReleaseIndicatorStyles() {
        if (document.getElementById(MB_RELEASE_INDICATOR_STYLE_ID)) return;

        const style = document.createElement('style');
        style.id = MB_RELEASE_INDICATOR_STYLE_ID;
        style.textContent = `
            #${MB_RELEASE_INDICATOR_ID} {
                display: inline-flex !important;
                align-items: center !important;
                gap: 4px !important;
                margin-left: 9px !important;
                vertical-align: middle !important;
                text-decoration: none !important;
            }
            #${MB_RELEASE_INDICATOR_ID} > a,
            #${MB_RELEASE_INDICATOR_ID} > span {
                display: inline-flex !important;
                align-items: center !important;
                justify-content: center !important;
            }
            #${MB_RELEASE_INDICATOR_ID} img {
                display: block !important;
                width: 26px !important;
                height: 26px !important;
                max-width: none !important;
                border: 0 !important;
                opacity: .94 !important;
                transition: transform .12s ease, opacity .12s ease !important;
            }
            #${MB_RELEASE_INDICATOR_ID} a:hover img {
                opacity: 1 !important;
                transform: scale(1.12) !important;
            }
            #${MB_RELEASE_INDICATOR_ID} > a.beatport-mb-release-link-missing {
                position: relative !important;
                overflow: visible !important;
            }
            #${MB_RELEASE_INDICATOR_ID} .beatport-mb-broken-chain-badge.beatport-mb-mismatch-badge {
                background: #d32f2f !important;
                color: #fff !important;
                font-weight: 700 !important;
                filter: none !important;
            }
            #${MB_RELEASE_INDICATOR_ID} .beatport-mb-broken-chain-badge {
                position: absolute !important;
                right: -6px !important;
                bottom: -5px !important;
                z-index: 2 !important;
                width: 15px !important;
                height: 15px !important;
                overflow: hidden !important;
                border-radius: 50% !important;
                background: #1a1a1a !important;
                box-shadow: 0 0 0 1px rgba(255,255,255,.35) !important;
                font-size: 10px !important;
                line-height: 15px !important;
                text-align: center !important;
                pointer-events: none !important;
                filter: drop-shadow(0 1px 1px rgba(0,0,0,.9)) !important;
            }
            #${MB_RELEASE_INDICATOR_ID} .beatport-mb-release-spinner {
                display: inline-block !important;
                width: 14px !important;
                height: 14px !important;
                border: 2px solid rgba(255,255,255,.25) !important;
                border-top-color: #fff !important;
                border-radius: 50% !important;
                animation: beatport-mb-spin .8s linear infinite !important;
            }
            @keyframes beatport-mb-spin { to { transform: rotate(360deg); } }
            #${MB_RELEASE_INDICATOR_ID} .beatport-mb-release-search {
                width: 16px !important;
                height: 16px !important;
                border: 1px solid rgba(255,255,255,.48) !important;
                border-radius: 50% !important;
                color: #fff !important;
                background: rgba(0,0,0,.28) !important;
                text-decoration: none !important;
                font: 700 11px/1 "Segoe UI", sans-serif !important;
            }
        `;
        document.head.appendChild(style);
    }

    function findBeatportReleaseHeading() {
        return document.querySelector(
            'main h1, div[class^="ReleaseDetailCard-style__"] h1, h1'
        );
    }

    function makeMbFavicon() {
        const image = document.createElement('img');
        image.src = 'https://musicbrainz.org/favicon.ico';
        image.alt = 'MusicBrainz';
        image.width = 26;
        image.height = 26;
        return image;
    }

    async function updateMusicBrainzReleaseIndicator(release, serial, force = false) {
        const resource = canonicalBeatportReleaseResource();
        if (!resource) {
            document.getElementById(MB_RELEASE_INDICATOR_ID)?.remove();
            return;
        }

        const heading = findBeatportReleaseHeading();
        if (!heading) return;

        const barcode = normalizeSpace(release?.upc);

        // Show that the script is working while MusicBrainz is checked.
        const existing = document.getElementById(MB_RELEASE_INDICATOR_ID);
        if (!existing || existing.dataset.resource !== resource) {
            installMbReleaseIndicatorStyles();
            existing?.remove();
            const loading = document.createElement('span');
            loading.id = MB_RELEASE_INDICATOR_ID;
            loading.dataset.resource = resource;
            loading.dataset.state = 'loading';
            const spinner = document.createElement('span');
            spinner.className = 'beatport-mb-release-spinner';
            spinner.title = 'Checking MusicBrainz…';
            spinner.setAttribute('role', 'status');
            spinner.setAttribute('aria-label', spinner.title);
            loading.appendChild(spinner);
            heading.appendChild(loading);
        }

        const releases = await lookupMbReleasesForBeatport(
            resource,
            barcode,
            force
        );
        if (
            serial !== processSerial ||
            resource !== canonicalBeatportReleaseResource()
        ) {
            return;
        }
        if (!Array.isArray(releases)) {
            const holder = document.getElementById(MB_RELEASE_INDICATOR_ID);
            if (holder?.dataset.state === 'loading') {
                holder.dataset.state = 'error';
                holder.dataset.missing = '1';
                const retry = document.createElement('a');
                retry.className = 'beatport-mb-release-search';
                retry.href = '#';
                retry.textContent = '!';
                retry.title = 'MusicBrainz check failed (see console). Click to retry.';
                retry.setAttribute('aria-label', retry.title);
                retry.addEventListener('click', event => {
                    event.preventDefault();
                    holder.remove();
                    void updateMusicBrainzReleaseIndicator(release, serial, true);
                });
                holder.replaceChildren(retry);
            }
            return;
        }

        const currentHeading = findBeatportReleaseHeading();
        if (!currentHeading) return;

        installMbReleaseIndicatorStyles();
        document.getElementById(MB_RELEASE_INDICATOR_ID)?.remove();

        const holder = document.createElement('span');
        holder.id = MB_RELEASE_INDICATOR_ID;
        holder.dataset.resource = resource;
        const hasUnlinked = releases.some(
            candidate => candidate?.linkState === 'unlinked'
        );
        holder.dataset.missing =
            releases.length && !hasUnlinked ? '0' : '1';

        if (releases.length) {
            for (const candidate of releases) {
                const unlinked = candidate.linkState === 'unlinked';
                const suspect = __bpMbLooksWronglyAssigned(candidate, release?.name, (release?.artists || []).map(a => a?.name).filter(Boolean));
                const link = document.createElement('a');
                link.href = 'https://musicbrainz.org/release/' + candidate.id;
                if (unlinked && !suspect) __bpMbAttachEditSeed(link, candidate.id, resource, () => release?.catalog_number, release?.upc || candidate.barcode);
                link.target = '_blank';
                link.rel = 'noopener noreferrer';
                if (unlinked || suspect) {
                    link.className = 'beatport-mb-release-link-missing';
                }

                const releaseLabel = candidate.disambiguation
                    ? (candidate.title || candidate.id) +
                        ' (' + candidate.disambiguation + ')'
                    : (candidate.title || candidate.id);

                link.title = unlinked
                    ? 'Exact barcode ' +
                        (candidate.barcode || barcode) +
                        ' found on MusicBrainz, but the Beatport release is not linked: ' +
                        releaseLabel
                    : 'Open MusicBrainz release: ' + releaseLabel;
                if (suspect) {
                    link.title = 'Possible wrong barcode: MusicBrainz release "' + releaseLabel + '" has barcode ' + (candidate.barcode || barcode) + ', but its title and artists (' + (candidate.artists || []).join(', ') + ') do not match this Beatport release.';
                }
                link.setAttribute('aria-label', link.title);
                link.appendChild(makeMbFavicon());

                if (unlinked || suspect) {
                    const badge = document.createElement('span');
                    badge.className = suspect ? 'beatport-mb-broken-chain-badge beatport-mb-mismatch-badge' : 'beatport-mb-broken-chain-badge';
                    badge.textContent = suspect ? '!' : '⛓️‍💥';
                    badge.setAttribute('aria-hidden', 'true');
                    link.appendChild(badge);
                }

                if (suspect) holder.append(link); else holder.append(link, __bpMbActionLink(candidate, resource));
            }
        } else {
            // Not found: no MusicBrainz logo (a plain logo means "linked"), only the "?" search button.
            const search = document.createElement('a');
            search.className = 'beatport-mb-release-search';
            search.textContent = '?';
            search.href = musicBrainzCatalogSearchUrl(release?.catalog_number);
            search.target = '_blank';
            search.rel = 'noopener noreferrer';
            search.title = (barcode
                ? 'No exact-barcode MusicBrainz release found. '
                : 'No MusicBrainz release found. ') +
                (release?.catalog_number
                    ? 'Search MusicBrainz by catalog number: ' + release.catalog_number
                    : 'Search MusicBrainz releases');
            search.setAttribute('aria-label', search.title);

            holder.append(search);
        }

        currentHeading.appendChild(holder);
    }

    function refreshMissingMusicBrainzReleaseIndicator() {
        if (!currentReleaseForIndicator) return;

        const resource = canonicalBeatportReleaseResource();
        const holder = document.getElementById(MB_RELEASE_INDICATOR_ID);
        if (!resource || holder?.dataset.resource !== resource) return;

        const cached = cachedMbReleaseLinks(resource);
        if (holder.dataset.missing === '1' && cached !== null) {
            void updateMusicBrainzReleaseIndicator(
                currentReleaseForIndicator.release,
                currentReleaseForIndicator.serial,
                true
            );
        }
    }

    // Release-detail UI: do not rely on Beatport's unstable CSS-module hashes.
    // This block only adds its own controls; it never changes artwork or covers.
    const IMPORTER_STYLE_ID = 'beatport-mb-importer-styles';
    const importerMeta = {barcode: '', artists: '', status: ''};

    function installImporterStyles() {
        if (document.getElementById(IMPORTER_STYLE_ID)) return;
        const style = document.createElement('style');
        style.id = IMPORTER_STYLE_ID;
        style.textContent = `
            #beatport-musicbrainz-importer {
                box-sizing: border-box !important;
                display: block !important;
                position: relative !important;
                clear: both !important;
                flex: 0 1 100% !important;
                width: 100% !important;
                min-width: 0 !important;
                max-width: 620px !important;
                height: auto !important;
                margin: 12px 0 !important;
                padding: 12px !important;
                background: #222 !important;
                color: #f4f4f4 !important;
                border: 1px solid #454545 !important;
                border-radius: 7px !important;
                font: 12px/1.4 "Segoe UI", Arial, sans-serif !important;
                text-align: left !important;
                overflow: visible !important;
                z-index: auto !important;
            }
            #beatport-musicbrainz-importer,
            #beatport-musicbrainz-importer * {
                box-sizing: border-box !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-heading {
                display: block !important;
                margin: 0 0 8px !important;
                padding: 0 !important;
                color: #fff !important;
                font: 700 13px/1.4 "Segoe UI", Arial, sans-serif !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-details {
                display: grid !important;
                gap: 3px !important;
                margin: 0 0 9px !important;
                min-width: 0 !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-detail-row {
                display: flex !important;
                flex-wrap: wrap !important;
                gap: 4px 8px !important;
                min-width: 0 !important;
                overflow-wrap: anywhere !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-detail-label {
                color: #b7b7b7 !important;
                font-weight: 600 !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-detail-value {
                color: #fff !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-detail-row--status {
                color: #d0fce9 !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-detail-row--status .beatport-mb-detail-value {
                color: inherit !important;
            }
            #beatport-musicbrainz-importer .beatport-mb-actions {
                display: flex !important;
                flex-direction: row !important;
                flex-wrap: wrap !important;
                align-items: center !important;
                justify-content: flex-start !important;
                gap: 8px !important;
                width: 100% !important;
                min-width: 0 !important;
                margin: 0 !important;
                padding: 0 !important;
            }
            #beatport-musicbrainz-importer button.beatport-mb-action {
                appearance: none !important;
                display: inline-flex !important;
                position: static !important;
                flex: 0 1 auto !important;
                align-items: center !important;
                justify-content: center !important;
                width: auto !important;
                min-width: 0 !important;
                max-width: 100% !important;
                min-height: 34px !important;
                height: auto !important;
                margin: 0 !important;
                padding: 7px 10px !important;
                border: 1px solid #666 !important;
                border-radius: 4px !important;
                background: #333 !important;
                color: #fff !important;
                cursor: pointer !important;
                white-space: normal !important;
                overflow-wrap: anywhere !important;
                font: 600 12px/1.35 "Segoe UI", Arial, sans-serif !important;
                text-transform: none !important;
                text-shadow: none !important;
                box-shadow: none !important;
                transform: none !important;
            }
            #beatport-musicbrainz-importer button.beatport-mb-action--primary {
                background: #00e59b !important;
                border-color: #00e59b !important;
                color: #111 !important;
            }
            #beatport-musicbrainz-importer button.beatport-mb-action:hover:not(:disabled) {
                filter: brightness(1.15) !important;
            }
            #beatport-musicbrainz-importer button.beatport-mb-action:focus-visible {
                outline: 2px solid #fff !important;
                outline-offset: 2px !important;
            }
            #beatport-musicbrainz-importer button.beatport-mb-action:disabled {
                opacity: .55 !important;
                cursor: not-allowed !important;
            }
            @media (max-width: 480px) {
                #beatport-musicbrainz-importer .beatport-mb-actions button {
                    flex-grow: 1 !important;
                }
            }
        `;
        document.head.appendChild(style);
    }

    function makeButton(text, primary = false) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'beatport-mb-action' +
            (primary ? ' beatport-mb-action--primary' : '');
        button.textContent = text;
        return button;
    }

    function removeImporterMetadata() {
        for (const id of [
            'beatport-mb-barcode-row',
            'beatport-mb-release-artist-row',
            'beatport-mb-status-row',
        ]) {
            document.getElementById(id)?.remove();
        }
        importerMeta.barcode = '';
        importerMeta.artists = '';
        importerMeta.status = '';
    }

    function findBeatportCatalogRow() {
        return [...document.querySelectorAll('h1 ~ div > p:first-child')]
            .find(label => normalizeSpace(label.textContent) === 'Catalog')
            ?.parentElement || null;
    }

    function insertNativeMetadataRowAfterCatalog(catalogRow, id, label, value) {
        document.getElementById(id)?.remove();
        if (!value) return true;
        const row = document.createElement('div');
        row.id = id;
        row.className = catalogRow.className;
        const name = document.createElement('p');
        name.textContent = label;
        const content = document.createElement('span');
        content.textContent = value;
        row.append(name, content);
        catalogRow.insertAdjacentElement('afterend', row);
        return true;
    }

    function renderImporterMetadata() {
        const container = document.querySelector(
            '#beatport-musicbrainz-importer .beatport-mb-details'
        );
        if (!container) return;
        container.replaceChildren();

        function addRow(label, value, status = false) {
            if (!value) return;
            const row = document.createElement('div');
            row.className = 'beatport-mb-detail-row' +
                (status ? ' beatport-mb-detail-row--status' : '');
            if (status) {
                row.setAttribute('role', 'status');
                row.setAttribute('aria-live', 'polite');
            }

            const name = document.createElement('span');
            name.className = 'beatport-mb-detail-label';
            name.textContent = label;

            const content = document.createElement('span');
            content.className = 'beatport-mb-detail-value';
            content.textContent = value;

            row.append(name, content);
            container.appendChild(row);
        }

        // Barcode and Release Artist go inline with Beatport's own Release Date / Label / Catalog rows.
        const catalogRow = findBeatportCatalogRow();
        const insertedNativeRows = catalogRow && [
            ['beatport-mb-release-artist-row', 'Release Artist', importerMeta.artists],
            ['beatport-mb-barcode-row', 'Barcode', importerMeta.barcode],
        ].every(([id, label, value]) => insertNativeMetadataRowAfterCatalog(catalogRow, id, label, value));
        if (!insertedNativeRows) {
            addRow('Barcode:', importerMeta.barcode);
            addRow('Release Artist:', importerMeta.artists);
        }
        addRow('Status:', importerMeta.status, true);
        container.hidden = container.childElementCount === 0;
    }

    function displayReleaseMetadata(release, tracks) {
        // Clean up obsolete native rows from earlier versions on SPA navigation.
        for (const id of [
            'beatport-mb-barcode-row',
            'beatport-mb-release-artist-row',
        ]) {
            document.getElementById(id)?.remove();
        }
        importerMeta.barcode = normalizeSpace(release?.upc);
        importerMeta.artists = determineReleaseArtists(release, tracks)
            .map(credit => normalizeSpace(credit.credited_name || credit.artist_name))
            .filter(Boolean)
            .join(', ');
        renderImporterMetadata();
    }

    function setNativeStatus(text) {
        document.getElementById('beatport-mb-status-row')?.remove();
        importerMeta.status = normalizeSpace(text);
        renderImporterMetadata();
    }

    function insertImporterBesideRelease(box) {
        const heading = findBeatportReleaseHeading();
        if (!heading || !heading.isConnected) return false;

        // Prefer the metadata column containing the heading, catalog and date.
        // Never append to the outer <main> grid: it scatters the action buttons.
        let node = heading.parentElement;
        for (let depth = 0; node && depth < 5; depth++, node = node.parentElement) {
            if (node.matches('main, body') || node.querySelector('table')) break;
            const summary = normalizeSpace(node.textContent).slice(0, 3000);
            const hasReleaseMetadata = /release\s*date/i.test(summary) &&
                /\bcatalog\b/i.test(summary);
            if (hasReleaseMetadata && !node.querySelector('img')) {
                node.appendChild(box);
                return true;
            }
        }

        // Stable structural fallback: under this release's heading, never in
        // the sidebar, page root, track table, or recommendation grid.
        const headingBlock = heading.parentElement || heading;
        headingBlock.insertAdjacentElement('afterend', box);
        return true;
    }

    function makeUiBox() {
        document.getElementById(UI_ID)?.remove();
        installImporterStyles();

        const box = document.createElement('section');
        box.id = UI_ID;
        box.setAttribute('role', 'group');
        box.setAttribute('aria-label', 'MusicBrainz tools');

        const title = document.createElement('div');
        title.className = 'beatport-mb-heading';
        title.textContent = 'MusicBrainz';

        const details = document.createElement('div');
        details.className = 'beatport-mb-details';

        const actions = document.createElement('div');
        actions.className = 'beatport-mb-actions';

        box.append(title, details, actions);
        if (!insertImporterBesideRelease(box)) {
            // On incomplete/transitioning SPA pages we retry after the heading
            // exists instead of breaking the outer page layout.
            return null;
        }
        renderImporterMetadata();
        return actions;
    }

    function installIdleUi(release, trackResults, serial) {
        const box = makeUiBox();
        if (!box) return; // SPA heading not mounted yet; refresh will retry.
        const previewTracks = orderTracks(release, trackResults);
        const allIsrcs = trackResults.map(track => normalizeIsrc(track?.isrc)).filter(Boolean);
        const baseImportData = buildImport(release, previewTracks, []);

        const importButton = makeButton('Import to MusicBrainz', true);
        importButton.title = 'Start MusicBrainz lookups, then open the release editor with the enriched Beatport metadata';

        const searchButton = makeButton('Search MusicBrainz');
        searchButton.title = 'Search MusicBrainz for an existing release without running importer lookups';
        searchButton.addEventListener('click', () => openMusicBrainzSearch(baseImportData, previewTracks));

        const isrcButton = makeButton(`Submit ISRCs (${allIsrcs.length})`);
        isrcButton.title = 'Open MagicISRC with this Beatport release\'s ISRCs prefilled in visible track order';
        isrcButton.disabled = allIsrcs.length === 0;
        isrcButton.addEventListener('click', async () => {
            try {
                setNativeStatus('Verifying Beatport track order...');
                const tracks = await requireRenderedTrackOrder(trackResults);
                if (serial !== processSerial) return;
                setNativeStatus('');
                openAllIsrcs(release, tracks);
            } catch (error) {
                console.error('[Beatport MB Importer]', error);
                setNativeStatus(`Importer error: ${error.message}`);
            }
        });

        importButton.addEventListener('click', async () => {
            if (serial !== processSerial) return;

            importButton.disabled = true;
            searchButton.disabled = true;
            isrcButton.disabled = true;

            const setStatus = text => setNativeStatus(text);

            try {
                setStatus('Verifying Beatport track order...');
                const tracks = await requireRenderedTrackOrder(trackResults);
                if (serial !== processSerial) return;

                setStatus('Syncing shared ISRC cache...');
                try {
                    await pullGithubChoices();
                } catch (error) {
                    console.warn('[Beatport MB Importer] Shared cache pull failed:', error);
                }

                setStatus('Resolving Beatport artist/label links in MusicBrainz...');
                const reverse = await reverseResolveBeatportLinks(release, tracks, setStatus);
                if (serial !== processSerial) return;

                const recordings = await resolveRecordingsByIsrc(tracks, setStatus);
                if (serial !== processSerial) return;

                await resolveMissingEntityMbids(release, tracks, setStatus);
                if (serial !== processSerial) return;

                const entityLinks = await addMissingBeatportEntityLinks(release, tracks, setStatus);
                if (serial !== processSerial) return;

                const sources = await findReleaseSources(release, reverse, setStatus);
                if (serial !== processSerial) return;

                const importData = buildImport(release, tracks, sources);
                setStatus([
                    `Ready: artists linked ${reverse.linkedArtists}/${reverse.artistCount}`,
                    `recordings linked ${recordings.matched}/${allIsrcs.length}`,
                    `Beatport entity links added ${entityLinks.added}`,
                    entityLinks.failed ? `entity-link failures ${entityLinks.failed}` : '',
                    `extra sources ${sources.length}`,
                    release?.label?.mbid ? 'label linked' : 'label unresolved',
                    'opening MusicBrainz...',
                ].filter(Boolean).join(' | '));

                submitMusicBrainzImport(importData);
            } catch (error) {
                console.error('[Beatport MB Importer]', error);
                setStatus(`Importer error: ${error.message}`);
                importButton.disabled = false;
                searchButton.disabled = false;
                isrcButton.disabled = allIsrcs.length === 0;
            }
        });

        box.append(importButton, searchButton, isrcButton);
    }

    async function processBeatportRelease() {
        const serial = ++processSerial;

        if (!releasePathParts()) {
            document.getElementById(UI_ID)?.remove();
            document.getElementById(MB_RELEASE_INDICATOR_ID)?.remove();
            currentReleaseForIndicator = null;
            removeImporterMetadata();
            return;
        }

        // Start the MusicBrainz logo lookup from the server-rendered release data right away,
        // instead of after all Beatport track pages have been fetched (several seconds).
        const parts = releasePathParts();
        const earlyRelease = parseNextData()?.props?.pageProps?.release;
        if (earlyRelease && String(earlyRelease.id) === parts.id) {
            currentReleaseForIndicator = {release: earlyRelease, serial};
            void updateMusicBrainzReleaseIndicator(earlyRelease, serial);
        }

        try {
            const pageProps = await getCurrentPageProps();
            if (serial !== processSerial) return;

            const release = pageProps?.release;
            const trackResults = findTracksQuery(pageProps, release?.id, 1)?.state?.data?.results || [];
            if (!release || !trackResults.length) {
                throw new Error('Beatport release metadata or tracks were not found');
            }

            const tracks = orderTracks(release, trackResults);
            if (!tracks.length) throw new Error('No tracks belonging to this release were found');

            const expected = Number(release.track_count || 0);
            if (expected && tracks.length !== expected) {
                throw new Error(
                    `Beatport track count mismatch (${tracks.length}/${expected}). Import cancelled.`
                );
            }

            displayReleaseMetadata(release, tracks);
            setNativeStatus('');
            installIdleUi(release, trackResults, serial);
            currentReleaseForIndicator = {release, serial};
            void updateMusicBrainzReleaseIndicator(release, serial);
        } catch (error) {
            console.error('[Beatport MB Importer]', error);
            if (serial !== processSerial) return;
            makeUiBox();
            setNativeStatus(`Importer error: ${error.message}`);
        }
    }

    let lastUrl = '';
    let lastUiRepairAt = 0;
    // Large releases load for longer than the repair interval. Restarting a
    // running load supersedes it, so the panel would never appear.
    let loading = 0;
    const run = () => {
        loading++;
        void processBeatportRelease().finally(() => loading--);
    };
    const refresh = () => {
        if (location.href !== lastUrl) {
            lastUrl = location.href;
            lastUiRepairAt = Date.now();
            run();
            return;
        }
        // Beatport's SPA can remount the release details without changing URL.
        // Only repair a missing panel, and throttle retries during transitions.
        if (
            !loading &&
            releasePathParts() &&
            !document.getElementById(UI_ID) &&
            findBeatportReleaseHeading() &&
            Date.now() - lastUiRepairAt >= 8000
        ) {
            lastUiRepairAt = Date.now();
            run();
        }
    };

    window.addEventListener('focus', refreshMissingMusicBrainzReleaseIndicator);
    document.addEventListener('visibilitychange', () => {
        if (document.visibilityState === 'visible') {
            refreshMissingMusicBrainzReleaseIndicator();
        }
    });

    refresh();
    setInterval(refresh, 750);
})();

// MusicBrainz-side support for Beatport imports:
// - preserve exact ISRC-linked recording associations across Tracklist edits
// - highlight tracks that still show "Add new recording"
(() => {
    'use strict';

    if (!/^(?:beta\.)?musicbrainz\.org$/i.test(location.hostname)) return;
    if (!/^\/release\/add\/?$/i.test(location.pathname)) return;

    const PAGE_WINDOW = typeof unsafeWindow !== 'undefined' ? unsafeWindow : window;
    const PENDING_KEY = 'beatport-mb-importer:pending:v1';
    const UNLINKED_CLASS = 'beatport-unlinked-recording';

    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
    const normalize = value => String(value ?? '')
        .normalize('NFKC')
        .replace(/\s+/g, ' ')
        .trim()
        .toLocaleLowerCase();

    function currentRecordingId(trackModel) {
        const recording = typeof trackModel?.recording === 'function'
            ? trackModel.recording()
            : trackModel?.recording;
        const id = String(recording?.gid || recording?.id || '').trim().toLowerCase();
        return /^[0-9a-f-]{36}$/i.test(id) ? id : '';
    }

    function keepExactIsrcAssociationAcrossTracklistEdits(trackModel, recordingEntity) {
        if (
            !trackModel ||
            typeof trackModel.recording !== 'function' ||
            !recordingEntity?.gid
        ) return;

        const expectedGid = String(recordingEntity.gid).toLowerCase();
        const previous = trackModel.__beatportExactIsrcGuard;
        if (previous?.subscriptions) {
            for (const subscription of previous.subscriptions) subscription?.dispose?.();
        }

        const guard = {
            expectedGid,
            recordingEntity,
            subscriptions: [],
            restoring: false,
            recentTracklistChangeUntil: 0,
        };
        trackModel.__beatportExactIsrcGuard = guard;

        const disposeGuard = () => {
            if (trackModel.__beatportExactIsrcGuard !== guard) return;
            for (const subscription of guard.subscriptions) subscription?.dispose?.();
            delete trackModel.__beatportExactIsrcGuard;
        };

        const refreshSavedComparisonState = () => {
            if (trackModel.__beatportExactIsrcGuard !== guard) return;

            if (typeof trackModel.name === 'function') {
                trackModel.name.saved =
                    typeof trackModel.name.peek === 'function'
                        ? trackModel.name.peek()
                        : trackModel.name();
            }

            if (typeof trackModel.length === 'function') {
                trackModel.length.saved =
                    typeof trackModel.length.peek === 'function'
                        ? trackModel.length.peek()
                        : trackModel.length();
            }
        };

        const restoreIfMusicBrainzUnlinked = () => {
            if (guard.restoring || trackModel.__beatportExactIsrcGuard !== guard) return;

            const current = trackModel.recording();
            const gid = String(current?.gid || '').toLowerCase();

            if (gid && gid !== expectedGid) {
                disposeGuard();
                return;
            }
            if (gid === expectedGid) return;
            if (Date.now() > guard.recentTracklistChangeUntil) {
                disposeGuard();
                return;
            }

            guard.restoring = true;
            try {
                refreshSavedComparisonState();
                trackModel.recording(recordingEntity);
                if (typeof trackModel.hasNewRecording === 'function') {
                    trackModel.hasNewRecording(false);
                }
            } finally {
                guard.restoring = false;
            }
        };

        refreshSavedComparisonState();

        for (const observable of [trackModel.name, trackModel.length]) {
            if (typeof observable?.subscribe !== 'function') continue;

            guard.subscriptions.push(observable.subscribe(() => {
                guard.recentTracklistChangeUntil = Date.now() + 1500;
                refreshSavedComparisonState();
                setTimeout(restoreIfMusicBrainzUnlinked, 0);
                setTimeout(restoreIfMusicBrainzUnlinked, 350);
            }));
        }

        if (typeof trackModel.recording.subscribe === 'function') {
            guard.subscriptions.push(trackModel.recording.subscribe(value => {
                if (guard.restoring) return;

                const gid = String(value?.gid || '').toLowerCase();
                if (gid && gid !== expectedGid) {
                    disposeGuard();
                    return;
                }

                if (!gid && Date.now() <= guard.recentTracklistChangeUntil) {
                    setTimeout(restoreIfMusicBrainzUnlinked, 0);
                } else if (!gid) {
                    disposeGuard();
                }
            }));
        }
    }

    function readPendingImport() {
        try {
            const parsed = JSON.parse(String(GM_getValue(PENDING_KEY, '') || '{}'));
            if (!parsed || typeof parsed !== 'object') return null;
            if (!Array.isArray(parsed.tracks) || !parsed.tracks.length) return null;
            if (
                !Number(parsed.createdAt) ||
                Date.now() - Number(parsed.createdAt) > 6 * 60 * 60 * 1000
            ) {
                return null;
            }
            return parsed;
        } catch {
            return null;
        }
    }

    async function installRecordingGuards() {
        const pending = readPendingImport();
        if (!pending) return;

        const deadline = Date.now() + 20000;
        while (Date.now() < deadline) {
            const release = PAGE_WINDOW.MB?.releaseEditor?.rootField?.release?.();
            const tracks = release && typeof release.allTracks === 'function'
                ? [...release.allTracks()]
                : [];

            if (tracks.length === pending.tracks.length) {
                const compatible = tracks.every((track, index) => {
                    const expected = pending.tracks[index];
                    const title = typeof track?.name === 'function' ? track.name() : '';
                    return !expected?.title || !title || normalize(expected.title) === normalize(title);
                });

                if (compatible) {
                    const guarded = [];
                    let ready = true;

                    for (let i = 0; i < tracks.length; i++) {
                        const expected = pending.tracks[i];
                        const track = tracks[i];
                        if (!expected?.isrc || !expected?.recordingId) continue;
                        if (typeof track?.recording !== 'function') {
                            ready = false;
                            break;
                        }

                        const current = track.recording();
                        const gid = currentRecordingId(track);
                        if (
                            gid !== String(expected.recordingId).toLowerCase() ||
                            !current?.gid
                        ) {
                            ready = false;
                            break;
                        }

                        guarded.push([track, current]);
                    }

                    if (ready) {
                        for (const [track, recording] of guarded) {
                            keepExactIsrcAssociationAcrossTracklistEdits(track, recording);
                        }
                        return;
                    }
                }
            }

            await sleep(250);
        }
    }

    function updateUnlinkedHighlights() {
        for (const row of document.querySelectorAll('#recordings tr.track')) {
            const cells = row.querySelectorAll('td.name');
            const recordingCell = cells[1];
            const text = normalize(recordingCell?.textContent);
            const hasRecording = Boolean(
                recordingCell?.querySelector('a[href*="/recording/"]')
            );
            const unlinked = Boolean(recordingCell) &&
                !hasRecording &&
                (
                    text.includes('add new recording') ||
                    row.querySelector('button.edit-track-recording')
                );

            row.classList.toggle(UNLINKED_CLASS, unlinked);
        }
    }

    const style = document.createElement('style');
    style.textContent = `
        #recordings tr.${UNLINKED_CLASS} > td {
            background: #ffb300 !important;
            color: #111 !important;
            font-weight: 600;
        }
        #recordings tr.${UNLINKED_CLASS} > td a,
        #recordings tr.${UNLINKED_CLASS} > td button {
            color: #111 !important;
        }
        #recordings tr.${UNLINKED_CLASS} > td:first-child {
            box-shadow: inset 4px 0 0 #a85b00 !important;
        }
    `;
    document.head.appendChild(style);

    let timer = null;
    const observer = new MutationObserver(() => {
        clearTimeout(timer);
        timer = setTimeout(updateUnlinkedHighlights, 40);
    });
    observer.observe(document.body, {
        subtree: true,
        childList: true,
        attributes: true,
        attributeFilter: ['href'],
    });

    updateUnlinkedHighlights();
    void installRecordingGuards();
})();

// BPTopTracker -> linked MusicBrainz release indicators
(() => {
    'use strict';

    if (!/^(?:www\.)?bptoptracker\.com$/i.test(location.hostname)) return;
    if (window.__beatportMbRedirecting) return;

    const INDICATOR_CLASS = 'beatport-mb-bpt-indicator';
    const LARGE_CLASS = 'beatport-mb-bpt-indicator--large';
    const SEARCH_CLASS = 'beatport-mb-bpt-indicator--search';
    const QUESTION_CLASS = 'beatport-mb-bpt-question';
    const STYLE_ID = 'beatport-mb-bpt-indicator-style';
    const CACHE_KEY = 'beatport-mb-bpt-release-links:v4';
    const FOUND_TTL = 30 * 24 * 60 * 60 * 1000;
    const MISSING_TTL = 15 * 1000;
    const MAX_CACHE_ENTRIES = 1000;
    const REQUEST_INTERVAL = 1100;
    const HARMONY_URL = 'https://harmony.pulsewidth.org.uk/';

    const pendingLookups = new Map();
    const catalogNumberLookups = new Map();
    const beatportBarcodeLookups = new Map();
    const targetLookupGeneration = new WeakMap();
    let requestQueue = Promise.resolve();
    let lastRequestAt = 0;
    let scanQueued = false;

    const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

    function normalizeWhitespace(value) {
        return String(value ?? '').replace(/\s+/g, ' ').trim();
    }

    function catalogNumberFromDocument(doc) {
        const section =
            doc?.querySelector('.wrapper section.g-bg-black-opacity-0_7') ||
            doc;

        for (const iconClass of ['fa-file-o', 'fa-file']) {
            const icon = section?.querySelector('i.' + iconClass);
            if (!icon) continue;

            const holder = icon.closest('div') || icon.parentElement;
            if (!holder) continue;

            const clone = holder.cloneNode(true);
            clone.querySelectorAll('i').forEach(node => node.remove());
            const value = normalizeWhitespace(clone.textContent);
            if (value) return value;
        }

        const text = normalizeWhitespace(section?.textContent || '');
        const match = text.match(
            /(?:catalog(?:ue)?(?:\s+(?:number|no\.?))?|cat\.?\s*no\.?)\s*[:#-]?\s*([a-z0-9][a-z0-9._/ -]{1,60})/i
        );
        return normalizeWhitespace(match?.[1] || '');
    }

    async function catalogNumberForInfo(info) {
        if (!info?.sourceUrl) return '';

        if (catalogNumberLookups.has(info.key)) {
            return catalogNumberLookups.get(info.key);
        }

        const promise = (async () => {
            let source;
            try {
                source = new URL(info.sourceUrl, location.href);
            } catch {
                return '';
            }

            if (
                source.hostname === location.hostname &&
                source.pathname === location.pathname
            ) {
                return catalogNumberFromDocument(document);
            }

            try {
                const response = await __bpMbFetch(source.href, {
                    credentials: 'same-origin',
                });
                if (!response.ok) return '';

                const html = await response.text();
                const doc = new DOMParser().parseFromString(html, 'text/html');
                return catalogNumberFromDocument(doc);
            } catch (error) {
                console.warn(
                    '[Beatport MB Importer] BPTopTracker catalog-number lookup failed:',
                    source.href,
                    error
                );
                return '';
            }
        })();

        catalogNumberLookups.set(info.key, promise);
        return promise;
    }

    function musicBrainzCatalogSearchUrl(catalogNumber) {
        const value = normalizeWhitespace(catalogNumber);
        if (!value) {
            return 'https://musicbrainz.org/search?type=release&method=indexed&query=';
        }

        const escaped = value.replace(/"/g, '\\"');
        const url = new URL('https://musicbrainz.org/search');
        url.searchParams.set('query', 'catno:"' + escaped + '"');
        url.searchParams.set('type', 'release');
        url.searchParams.set('method', 'indexed');
        return url.href;
    }

    function comparableBarcode(value) {
        const digits = String(value || '').replace(/\D/g, '');
        if (!digits) return '';
        return digits.replace(/^0+/, '') || '0';
    }

    function equalBarcode(a, b) {
        const left = comparableBarcode(a);
        const right = comparableBarcode(b);
        return Boolean(left && right && left === right);
    }

    function barcodeVariants(value) {
        const digits = String(value || '').replace(/\D/g, '');
        if (!digits) return [];

        const base = comparableBarcode(digits);
        const variants = new Set([digits, base]);
        for (let zeros = 1; zeros <= 3; zeros++) {
            variants.add('0'.repeat(zeros) + base);
        }
        return [...variants].filter(value => /^\d{8,14}$/.test(value));
    }

    function harmonyReleaseUrl(providerUrl, musicBrainzId = '') {
        const base =
            HARMONY_URL +
            'release?url=' +
            encodeURIComponent(String(providerUrl || '')) +
            '&gtin=&region=&deezer=&spotify=&tidal=&qobuz=';

        return musicBrainzId
            ? base + '&musicbrainz=' +
                encodeURIComponent(String(musicBrainzId))
            : base;
    }

    function gmText(url) {
        return new Promise((resolve, reject) => {
            __bpMbGmXmlhttpRequest({
                method: 'GET',
                url,
                headers: {Accept: 'text/html,application/xhtml+xml'},
                timeout: 30000,
                onload(response) {
                    if (response.status >= 200 && response.status < 400) {
                        resolve(response.responseText || '');
                    } else {
                        reject(new Error('HTTP ' + response.status));
                    }
                },
                ontimeout() {
                    reject(new Error('Request timed out'));
                },
                onerror() {
                    reject(new Error('Request failed'));
                },
            });
        });
    }

    // The release page already shows the barcode when it is the catalog number: no need to
    // load the Beatport page, which may be gone or behind a bot check.
    async function barcodeForInfo(info) {
        const shown = String(await catalogNumberForInfo(info) || '').trim();
        if (!__bpMbIsBarcode(shown)) return beatportBarcodeForInfo(info);
        const heading = document.querySelector('h1');
        __bpMbBeatportMeta.set(info.key, {
            name: String([...(heading?.childNodes || [])].find(node => node.nodeType === 3 && node.textContent.trim())?.textContent || '').trim(),
            artists: [...document.querySelectorAll('h1 + .g-font-size-18 a[href*="/artist/"]')].map(link => link.textContent.trim()),
        });
        return shown;
    }

    async function beatportBarcodeForInfo(info) {
        if (!info?.resource) return '';

        if (beatportBarcodeLookups.has(info.key)) {
            return beatportBarcodeLookups.get(info.key);
        }

        const promise = (async () => {
            try {
                const html = await gmText(info.resource);
                const doc = new DOMParser().parseFromString(html, 'text/html');
                const node = doc.getElementById('__NEXT_DATA__');
                if (!node?.textContent) return '';

                const data = JSON.parse(node.textContent);
                const release =
                    data?.props?.pageProps?.release ||
                    data?.pageProps?.release ||
                    null;

                const wantedId = String(info.key || '').replace(/^beatport:/, '');
                if (
                    wantedId &&
                    release?.id != null &&
                    String(release.id) !== wantedId
                ) {
                    return '';
                }

                __bpMbBeatportMeta.set(info.key, {
                    name: String(release?.name || ''),
                    artists: (release?.artists || []).map(a => a?.name).filter(Boolean),
                });
                return String(release?.upc || '').trim();
            } catch (error) {
                console.warn(
                    '[Beatport MB Importer] BPTopTracker could not read Beatport barcode:',
                    info.resource,
                    error
                );
                return '';
            }
        })();

        beatportBarcodeLookups.set(info.key, promise);
        return promise;
    }

    function queueMusicBrainzRequest(task) {
        const run = requestQueue.then(async () => {
            const wait = Math.max(
                0,
                REQUEST_INTERVAL - (Date.now() - lastRequestAt)
            );
            if (wait) await sleep(wait);
            lastRequestAt = Date.now();
            return task();
        });

        requestQueue = run.catch(() => {});
        return run;
    }

    function readCache() {
        try {
            const value = GM_getValue(CACHE_KEY, {});
            return value && typeof value === 'object' ? value : {};
        } catch {
            return {};
        }
    }

    function writeCache(cache) {
        try {
            const entries = Object.entries(cache)
                .sort(
                    (a, b) =>
                        Number(b[1]?.checkedAt || 0) -
                        Number(a[1]?.checkedAt || 0)
                )
                .slice(0, MAX_CACHE_ENTRIES);

            GM_setValue(CACHE_KEY, Object.fromEntries(entries));
        } catch {
            // Cache failure must never break BPTopTracker.
        }
    }

    function cachedResult(resource, force = false) {
        if (force) return null;

        const item = readCache()[resource];
        if (!item?.checkedAt || !Array.isArray(item.releases)) return null;

        const ttl = item.releases.length ? FOUND_TTL : MISSING_TTL;
        if (Date.now() - Number(item.checkedAt) > ttl) return null;

        return item.releases;
    }

    function storeResult(resource, releases) {
        const cache = readCache();
        cache[resource] = {
            checkedAt: Date.now(),
            releases,
        };
        writeCache(cache);
    }

    function requestJson(url) {
        return new Promise((resolve, reject) => {
            __bpMbGmXmlhttpRequest({
                method: 'GET',
                url,
                headers: {Accept: 'application/json'},
                timeout: 15000,
                onload(response) {
                    if (response.status === 404) {
                        resolve(null);
                        return;
                    }
                    if (response.status < 200 || response.status >= 300) {
                        reject(
                            new Error('MusicBrainz HTTP ' + response.status)
                        );
                        return;
                    }

                    try {
                        resolve(JSON.parse(response.responseText));
                    } catch (error) {
                        reject(error);
                    }
                },
                onerror() {
                    reject(new Error('MusicBrainz request failed'));
                },
                ontimeout() {
                    reject(new Error('MusicBrainz request timed out'));
                },
            });
        });
    }

    function parseReleaseRelations(data) {
        const relations = Array.isArray(data?.relations)
            ? data.relations
            : [];
        const unique = new Map();

        for (const relation of relations) {
            const release = relation?.release;
            const id = String(release?.id || '').trim().toLowerCase();

            if (
                !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
                    id
                )
            ) {
                continue;
            }

            if (!unique.has(id)) {
                unique.set(id, {
                    id,
                    title: String(release?.title || '').trim(),
                    disambiguation: String(
                        release?.disambiguation || ''
                    ).trim(),
                    barcode: '',
                    linkState: 'linked',
                });
            }
        }

        return [...unique.values()];
    }

    async function searchReleasesByExactBarcode(barcode) {
        const variants = barcodeVariants(barcode);
        if (!variants.length) return [];

        const query = variants
            .map(value => 'barcode:' + value)
            .join(' OR ');
        const endpoint =
            'https://musicbrainz.org/ws/2/release?query=' +
            encodeURIComponent(query) +
            '&limit=100&fmt=json';

        const data = await queueMusicBrainzRequest(
            () => requestJson(endpoint)
        );
        const unique = new Map();

        for (const release of data?.releases || []) {
            const id = String(release?.id || '').trim().toLowerCase();
            if (
                !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
                    id
                ) ||
                !release?.barcode ||
                !equalBarcode(release.barcode, barcode) ||
                __bpMbIsPhysicalOnly(release)
            ) {
                continue;
            }

            if (!unique.has(id)) {
                unique.set(id, {
                    id,
                    title: String(release?.title || '').trim(),
                    disambiguation: String(
                        release?.disambiguation || ''
                    ).trim(),
                    barcode: String(release.barcode),
                    artists: __bpMbArtistNames(release),
                    linkState: 'unlinked',
                });
            }
        }

        return [...unique.values()];
    }

    async function lookupResource(resource, barcode = '', force = false) {
        const cacheKey = barcode
            ? resource + '|barcode:' + comparableBarcode(barcode)
            : resource;
        const cached = cachedResult(cacheKey, force);
        if (cached !== null) return cached;

        const pendingKey = cacheKey + (force ? ':force' : '');
        if (pendingLookups.has(pendingKey)) {
            return pendingLookups.get(pendingKey);
        }

        const promise = (async () => {
            const endpoint =
                'https://musicbrainz.org/ws/2/url' +
                '?resource=' +
                encodeURIComponent(resource) +
                '&inc=release-rels&fmt=json';

            try {
                const data = await queueMusicBrainzRequest(
                    () => requestJson(endpoint)
                );
                let releases = parseReleaseRelations(data);

                if (barcode) {
                    const exactLinked = [];
                    for (const candidate of releases) {
                        const full = await queueMusicBrainzRequest(
                            () => requestJson(
                                'https://musicbrainz.org/ws/2/release/' +
                                encodeURIComponent(candidate.id) +
                                '?inc=artist-credits&fmt=json'
                            )
                        );

                        if (
                            full?.barcode &&
                            equalBarcode(full.barcode, barcode)
                        ) {
                            exactLinked.push({
                                ...candidate,
                                title:
                                    String(full.title || '').trim() ||
                                    candidate.title,
                                disambiguation:
                                    String(full.disambiguation || '').trim() ||
                                    candidate.disambiguation,
                                barcode: String(full.barcode),
                                artists: full.artists || __bpMbArtistNames(full),
                                linkState: 'linked',
                            });
                        }
                    }

                    releases = exactLinked;
                    if (!releases.length) {
                        releases =
                            await searchReleasesByExactBarcode(barcode);
                    }
                }

                storeResult(cacheKey, releases);
                return releases;
            } catch (error) {
                console.warn(
                    '[Beatport MB Importer] BPTopTracker MusicBrainz lookup failed:',
                    resource,
                    error
                );
                return null;
            } finally {
                pendingLookups.delete(pendingKey);
            }
        })();

        pendingLookups.set(pendingKey, promise);
        return promise;
    }

    function beatportInfoFromBeatport(value) {
        let url;
        try {
            url = new URL(value, location.href);
        } catch {
            return null;
        }

        const host = url.hostname.toLowerCase().replace(/^www\./, '');
        if (host !== 'beatport.com') return null;

        const match = url.pathname.match(
            /^\/release\/([a-z0-9!-]+)\/([1-9][0-9]*)(?:\/|$)/i
        );
        if (!match) return null;

        const slug = match[1].toLowerCase();
        const id = String(Number(match[2]));
        const resource =
            'https://www.beatport.com/release/' + slug + '/' + id;

        return {
            key: 'beatport:' + id,
            resource,
            sourceUrl: location.href.split(/[?#]/)[0],
        };
    }

    function beatportInfoFromBpTopTracker(value) {
        let url;
        try {
            url = new URL(value, location.href);
        } catch {
            return null;
        }

        const host = url.hostname.toLowerCase().replace(/^www\./, '');
        if (host !== 'bptoptracker.com') return null;

        const match = url.pathname.match(
            /^(\/release\/[^/?#]+\/([1-9][0-9]*))(?:\/|$)/i
        );
        if (!match) return null;

        const releasePath = match[1].replace(/\/+$/, '');
        const id = String(Number(match[2]));
        const resource = 'https://www.beatport.com' + releasePath;
        const sourceUrl = new URL(url.href);
        sourceUrl.hash = '';
        sourceUrl.search = '';

        return {
            key: 'beatport:' + id,
            resource,
            sourceUrl: sourceUrl.href,
        };
    }

    function installStyles() {
        if (document.getElementById(STYLE_ID)) return;

        const style = document.createElement('style');
        style.id = STYLE_ID;
        style.textContent = [
            '.' + INDICATOR_CLASS + ' {',
            'display: inline-flex !important;',
            'align-items: center !important;',
            'justify-content: center !important;',
            'width: 18px !important;',
            'height: 18px !important;',
            'margin-left: 6px !important;',
            'vertical-align: -3px !important;',
            'flex: 0 0 auto !important;',
            'text-decoration: none !important;',
            'opacity: .94 !important;',
            '}',
            '.' + INDICATOR_CLASS + ':hover {',
            'opacity: 1 !important;',
            'transform: scale(1.12) !important;',
            '}',
            '.' + INDICATOR_CLASS + '.' + SEARCH_CLASS + ' {',
            'width: auto !important;',
            'gap: 3px !important;',
            'opacity: 1 !important;',
            'transform: none !important;',
            '}',
            '.' + QUESTION_CLASS + ' {',
            'display: inline-flex !important;',
            'align-items: center !important;',
            'justify-content: center !important;',
            'width: 20px !important;',
            'height: 20px !important;',
            'border: 1px solid #82a832 !important;',
            'border-radius: 50% !important;',
            'color: #fff !important;',
            'background: rgba(0,0,0,.28) !important;',
            'text-decoration: none !important;',
            'font: 700 11px/1 "Segoe UI", sans-serif !important;',
            'cursor: pointer !important;',
            '}',
            '.' + INDICATOR_CLASS + '.beatport-mb-actions {',
            'vertical-align: middle !important;',
            'align-items: center;', 'height: auto !important;',
            'width: auto !important;',
            'gap: 4px;',
            'flex-wrap: wrap;',
            'transform: none !important;',
            '}',
            '.' + INDICATOR_CLASS + ' .beatport-mb-provider-link-missing {',
            'position: relative !important;',
            'overflow: visible !important;',
            '}',
            '.' + INDICATOR_CLASS + ' .beatport-mb-broken-chain-badge.beatport-mb-mismatch-badge {',
            'background: #d32f2f !important;',
            'color: #fff !important;',
            'font-weight: 700 !important;',
            'filter: none !important;',
            '}',
            '.' + INDICATOR_CLASS + ' .beatport-mb-broken-chain-badge {',
            'position: absolute !important;',
            'right: -2px !important;',
            'bottom: -2px !important;',
            'z-index: 2 !important;',
            'width: 14px !important;',
            'height: 14px !important;','border-radius: 50% !important;','background: #1a1a1a !important;','box-shadow: 0 0 0 1px rgba(255,255,255,.35) !important;',
            'overflow: visible !important;',
            'font-size: 9px !important;',
            'line-height: 14px !important;',
            'text-align: center !important;',
            'pointer-events: none !important;',
            'filter: drop-shadow(0 1px 1px rgba(0,0,0,.9)) !important;',
            '}',
            '.' + INDICATOR_CLASS + ' img {',
            'display: block !important;',
            'width: 18px !important;',
            'height: 18px !important;',
            'max-width: none !important;',
            'border: 0 !important;',
            '}',
            '.' + INDICATOR_CLASS + '.' + LARGE_CLASS + ':not(.beatport-mb-actions) {',
            'width: 26px !important;',
            'height: 26px !important;',
            'margin-left: 9px !important;',
            'vertical-align: -4px !important;',
            '}',
            '.' + INDICATOR_CLASS + '.' + LARGE_CLASS + ' img {',
            'width: 26px !important;',
            'height: 26px !important;',
            '}',
        ].join('\n');

        document.head.appendChild(style);
    }

    function indicatorKey(info) {
        return encodeURIComponent(info.key);
    }

    function makeMusicBrainzImage(large = false) {
        const image = document.createElement('img');
        image.src = 'https://musicbrainz.org/favicon.ico';
        image.alt = 'MusicBrainz';
        image.width = large ? 26 : 18;
        image.height = large ? 26 : 18;
        return image;
    }

    async function createIndicator(info, releases, large = false) {
        const key = indicatorKey(info);

        if (releases.length) {
            const group = document.createElement('span');
            group.className = INDICATOR_CLASS + ' beatport-mb-actions' + (large ? ' ' + LARGE_CLASS : '');
            group.dataset.bptMbKey = key;
            group.dataset.bptMbMissing = releases.some(item => item.linkState === 'unlinked') ? '1' : '0';
            for (const release of releases) {
                const unlinked = release.linkState === 'unlinked';
                const meta = __bpMbBeatportMeta.get(info.key) || {};
                const suspect = __bpMbLooksWronglyAssigned(release, meta.name, meta.artists);
                const link = document.createElement('a');
                if (unlinked || suspect) link.className = 'beatport-mb-provider-link-missing';
                link.target = '_blank';
                link.rel = 'noopener noreferrer';
                link.href = 'https://musicbrainz.org/release/' + release.id;
                if (unlinked && !suspect) __bpMbAttachEditSeed(link, release.id, info.resource, () => catalogNumberForInfo(info), release.barcode);

                const releaseLabel = release.disambiguation
                    ? (release.title || release.id) +
                        ' (' + release.disambiguation + ')'
                    : (release.title || release.id);

                link.title = unlinked
                    ? 'Exact barcode ' +
                        (release.barcode || '') +
                        ' found on MusicBrainz, but the Beatport release is not linked: ' +
                        releaseLabel
                    : 'Open MusicBrainz release: ' + releaseLabel;
                if (suspect) {
                    link.title = 'Possible wrong barcode: MusicBrainz release "' + releaseLabel + '" has barcode ' + (release.barcode || '') + ', but its title and artists (' + (release.artists || []).join(', ') + ') do not match this Beatport release.';
                }
                link.setAttribute('aria-label', link.title);
                link.appendChild(makeMusicBrainzImage(large));

                if (unlinked || suspect) {
                    const badge = document.createElement('span');
                    badge.className = suspect ? 'beatport-mb-broken-chain-badge beatport-mb-mismatch-badge' : 'beatport-mb-broken-chain-badge';
                    badge.textContent = suspect ? '!' : '⛓️‍💥';
                    badge.setAttribute('aria-hidden', 'true');
                    link.appendChild(badge);
                }
                group.append(link);
                if (!suspect) {
                    // The site's own small button, without the Beatport-page pill styling.
                    const action = __bpMbActionLink(release, info.resource).cloneNode(true);
                    action.removeAttribute('style');
                    action.className = 'btn btn-sm u-btn-outline-primary';
                    group.append(action);
                }
            }
            return group;
        }

        const wrapper = document.createElement('span');
        wrapper.className =
            INDICATOR_CLASS +
            ' ' +
            SEARCH_CLASS +
            (large ? ' ' + LARGE_CLASS : '');
        wrapper.dataset.bptMbKey = key;
        wrapper.dataset.bptMbMissing = '1';
        wrapper.title = 'No MusicBrainz release link found';

        const catalogNumber = await catalogNumberForInfo(info);

        // Not found: no MusicBrainz logo (a plain logo means "linked"), only the "?" search button.
        const search = document.createElement('a');
        search.className = QUESTION_CLASS;
        search.textContent = '?';
        search.target = '_blank';
        search.rel = 'noopener noreferrer';
        search.href = musicBrainzCatalogSearchUrl(catalogNumber);
        search.title = 'No MusicBrainz release found. ' + (catalogNumber
            ? 'Search MusicBrainz by catalog number: ' + catalogNumber
            : 'Search MusicBrainz releases (no catalog number on BPTopTracker)');
        search.setAttribute('aria-label', search.title);

        wrapper.removeAttribute('title');
        wrapper.appendChild(search);
        return wrapper;
    }

    function existingIndicatorsFor(target) {
        const key = target.dataset.bptMbTargetKey;
        if (!key) return [];

        return [...document.querySelectorAll(
            '.' + INDICATOR_CLASS + '[data-bpt-mb-target="' +
            CSS.escape(key) +
            '"]'
        )];
    }

    function ensureTargetKey(target) {
        if (!target.dataset.bptMbTargetKey) {
            target.dataset.bptMbTargetKey =
                Math.random().toString(36).slice(2);
        }
        return target.dataset.bptMbTargetKey;
    }

    async function decorateTarget(
        target,
        info,
        large = false,
        force = false
    ) {
        if (!target || !info) return;

        const targetKey = ensureTargetKey(target);
        const generation =
            (targetLookupGeneration.get(target) || 0) + 1;
        targetLookupGeneration.set(target, generation);

        const barcode = large
            ? await barcodeForInfo(info)
            : '';
        const cacheKey = barcode
            ? info.resource + '|barcode:' + comparableBarcode(barcode)
            : info.resource;

        const existing = existingIndicatorsFor(target);
        if (
            existing.length &&
            existing[0].dataset.bptMbKey === indicatorKey(info) &&
            !force &&
            cachedResult(cacheKey) !== null
        ) {
            existing.slice(1).forEach(node => node.remove());
            return;
        }

        const releases = await lookupResource(
            info.resource,
            barcode,
            force
        );
        if (
            !Array.isArray(releases) ||
            !target.isConnected ||
            targetLookupGeneration.get(target) !== generation
        ) {
            return;
        }

        installStyles();

        const indicator = await createIndicator(info, releases, large);
        if (
            !target.isConnected ||
            targetLookupGeneration.get(target) !== generation
        ) {
            return;
        }

        existingIndicatorsFor(target).forEach(node => node.remove());
        indicator.dataset.bptMbTarget = targetKey;

        if (large) {
            target.appendChild(indicator);
        } else {
            target.insertAdjacentElement('afterend', indicator);
        }
    }

    function targets() {
        const items = [];

        document.querySelectorAll(
            '#list-releases td.title > a[href*="/release/"]'
        ).forEach(target => {
            const info = beatportInfoFromBpTopTracker(target.href);
            if (info) {
                items.push({
                    target,
                    info,
                    large: false,
                });
            }
        });

        const directBeatportLink = document.querySelector(
            '.wrapper section.g-bg-black-opacity-0_7 a[href*="beatport.com/release/"]'
        );
        const current =
            beatportInfoFromBpTopTracker(location.href) ||
            beatportInfoFromBeatport(directBeatportLink?.href || '');

        if (current) {
            const heading = document.querySelector(
                '.wrapper section.g-bg-black-opacity-0_7 h1'
            );

            if (heading) {
                current.sourceUrl = location.href.split(/[?#]/)[0];
                items.push({
                    target: heading,
                    info: current,
                    large: true,
                });
            }
        }

        return items;
    }

    function scan(forceMissing = false) {
        const tasks = targets().map(async item => {
            let force = false;

            if (forceMissing) {
                const existing = existingIndicatorsFor(item.target)[0];
                force = existing?.dataset.bptMbMissing === '1';
            }

            await decorateTarget(
                item.target,
                item.info,
                item.large,
                force
            );
        });

        return Promise.allSettled(tasks);
    }

    function queueScan() {
        if (scanQueued) return;
        scanQueued = true;

        setTimeout(() => {
            scanQueued = false;
            scan(false);
        }, 80);
    }

    const observer = new MutationObserver(queueScan);
    observer.observe(document.documentElement, {
        childList: true,
        subtree: true,
    });

    window.addEventListener('focus', () => {
        scan(true);
    });

    document.addEventListener('visibilitychange', () => {
        if (document.visibilityState === 'visible') {
            scan(true);
        }
    });

    setInterval(() => scan(false), 5000);
    scan(false);
})();

// BPTopTracker release-page importer
(() => {
    'use strict';

    if (!/^(?:www\.)?bptoptracker\.com$/i.test(location.hostname)) return;
    if (window.__beatportMbRedirecting) return;
    if (!/^\/release\//i.test(location.pathname)) return;

    const MUSICBRAINZ_ADD_RELEASE_URL = 'https://musicbrainz.org/release/add';
    const SCRIPT_URL = 'https://github.com/karpuzikov/userscripts/blob/main/musicbrainz-tools/beatport-musicbrainz-importer/Beatport_MusicBrainz_Importer.user.js';
    const PURCHASE_FOR_DOWNLOAD_LINK_TYPE = '74';

    const normalizeWhitespace = (value) =>
        String(value ?? '').replace(/\s+/g, ' ').trim();

    const absoluteUrl = (value) => {
        try {
            return new URL(value, location.href).href;
        } catch {
            return '';
        }
    };

    function unique(values) {
        return [...new Set(values.filter(Boolean))];
    }

    function defaultJoinPhrase(index, count) {
        if (index >= count - 1) return '';
        return index === count - 2 ? ' & ' : ', ';
    }

    function makeArtistCredit(names) {
        const cleaned = unique(names.map(normalizeWhitespace));
        return cleaned.map((name, index) => ({
            name,
            joinPhrase: defaultJoinPhrase(index, cleaned.length),
        }));
    }

    function artistNamesFrom(container) {
        if (!container) return [];
        return unique(
            [...container.querySelectorAll('a[href*="/artist/"]')]
                .map((link) => normalizeWhitespace(link.textContent))
                .filter(Boolean)
        );
    }

    function normalizeTrackTitle(rawTitle) {
        let title = normalizeWhitespace(rawTitle);

        // MusicBrainz title style keeps extra title information (ETI), while
        // descriptive words such as mix/remix/edit/version are lowercased.
        // Examples:
        //   Ghost Dance (Original Mix) -> Ghost Dance (original mix)
        //   Song (John Doe Remix)      -> Song (John Doe remix)
        title = title.replace(
            /\(([^()]*)\b(Mix|Remix|Edit|Version|Rework|Dub)\)$/i,
            (_, prefix, descriptor) =>
                `(${prefix}${descriptor.toLowerCase()})`
        );

        return normalizeWhitespace(title);
    }

    function findReleaseSection() {
        const beatportLink = document.querySelector(
            'a[href*="beatport.com/release/"]'
        );
        const heading = document.querySelector('h1');

        return (
            beatportLink?.closest('section') ||
            heading?.closest('section') ||
            heading?.closest('.container') ||
            document
        );
    }

    function findIconValue(section, iconClass) {
        const icon = section?.querySelector(`i.${iconClass}`);
        if (!icon) return '';

        const holder = icon.closest('div') || icon.parentElement;
        if (!holder) return '';

        const clone = holder.cloneNode(true);
        clone.querySelectorAll('i').forEach((node) => node.remove());
        return normalizeWhitespace(clone.textContent);
    }

    function parseReleaseDate(section) {
        const calendarIcon = section?.querySelector(
            'i.fa-calendar-check-o, i.fa-calendar'
        );
        const localText =
            calendarIcon?.parentElement?.textContent || section?.textContent || '';

        const match = localText.match(
            /\b(\d{4})-(\d{2})-(\d{2})\b/
        );

        if (!match) return null;

        return {
            year: match[1],
            month: match[2],
            day: match[3],
            text: `${match[1]}-${match[2]}-${match[3]}`,
        };
    }

    function parseTracks() {
        const table =
            document.querySelector('table.table-tracks') ||
            [...document.querySelectorAll('table')].find((candidate) => {
                const headers = [...candidate.querySelectorAll('th')].map((th) =>
                    normalizeWhitespace(th.textContent).toLowerCase()
                );
                return headers.includes('title') && headers.includes('length');
            });

        if (!table) return [];

        const headers = [...table.querySelectorAll('thead th, tr:first-child th')]
            .map((th) => normalizeWhitespace(th.textContent).toLowerCase());

        const indexOf = (name) => headers.indexOf(name.toLowerCase());

        const titleIndex = indexOf('title');
        const artistsIndex = indexOf('artists');
        const lengthIndex = indexOf('length');

        const rows = [...table.querySelectorAll('tbody tr')];
        const usableRows = rows.length
            ? rows
            : [...table.querySelectorAll('tr')].filter(
                  (row) => row.querySelectorAll('td').length > 0
              );

        return usableRows
            .map((row, rowIndex) => {
                const cells = [...row.querySelectorAll('td')];
                if (!cells.length) return null;

                const position =
                    normalizeWhitespace(
                        row.querySelector('td.position')?.textContent
                    ) || String(rowIndex + 1);

                const titleCell =
                    row.querySelector('td.title') ||
                    (titleIndex >= 0 ? cells[titleIndex] : null);

                const artistsCell =
                    row.querySelector('td.artists') ||
                    (artistsIndex >= 0 ? cells[artistsIndex] : null);

                const lengthCell =
                    lengthIndex >= 0 ? cells[lengthIndex] : null;

                const rawTitle = normalizeWhitespace(
                    titleCell?.querySelector('a')?.textContent ||
                        titleCell?.textContent
                );

                const artists = artistNamesFrom(artistsCell);
                const duration = normalizeWhitespace(lengthCell?.textContent);

                if (!rawTitle) return null;

                return {
                    number: position,
                    title: normalizeTrackTitle(rawTitle),
                    artists,
                    duration: bptTrackLength(duration),
                };
            })
            .filter(Boolean);
    }

    // BPTopTracker rounds the minutes instead of truncating them (3:56 is shown as 4:56),
    // so a length with 30 or more seconds is one minute too long.
    function bptTrackLength(shown) {
        const match = /^([0-9]{1,3}):([0-9]{2})$/.exec(shown);
        if (!match) return /^[0-9]{1,3}:[0-9]{2}:[0-9]{2}$/.test(shown) ? shown : '';
        const minutes = Number(match[1]);
        return (Number(match[2]) >= 30 && minutes > 0 ? minutes - 1 : minutes) + ':' + match[2];
    }

    function releaseHeadingText(section) {
        const heading =
            section?.querySelector('h1') ||
            document.querySelector('h1');

        if (!heading) return '';

        const clone = heading.cloneNode(true);
        clone.querySelectorAll(
            [
                '.mb-toolbox-release-list-indicator',
                '.beatport-mb-bpt-indicator',
                '#beatport-mb-release-indicator',
                '#bpt-mb-importer',
                '[data-mbtb-target]',
            ].join(',')
        ).forEach(node => node.remove());

        return normalizeWhitespace(clone.textContent);
    }

    function parsePage() {
        const section = findReleaseSection();

        const title = releaseHeadingText(section);

        const releaseArtistContainer =
            section.querySelector('h1 + .g-font-size-18') ||
            section.querySelector('.g-font-size-18');

        const releaseArtists = artistNamesFrom(releaseArtistContainer);

        const labelLink = section.querySelector('a[href*="/label/"]');
        const label = normalizeWhitespace(labelLink?.textContent);

        const date = parseReleaseDate(section);

        const catalogNumber =
            findIconValue(section, 'fa-file-o') ||
            findIconValue(section, 'fa-file');

        const beatportLink = section.querySelector(
            'a[href*="beatport.com/release/"]'
        );
        const beatportUrl = absoluteUrl(beatportLink?.getAttribute('href'));

        const tracks = parseTracks();

        return {
            title,
            releaseArtists,
            label,
            date,
            catalogNumber,
            beatportUrl,
            artistPages: entityPages('h1 + .g-font-size-18 a[href*="/artist/"], td.artists a[href*="/artist/"]'),
            labelPages: new Map(label ? [[label, beatportPageFor(labelLink.getAttribute('href'))]].filter(entry => entry[1]) : []),
            sourceUrl: location.href.split('#')[0],
            tracks,
        };
    }

    function addArtistCredit(params, prefix, credit) {
        credit.forEach((entry, index) => {
            params.set(`${prefix}.names.${index}.name`, entry.name);
            params.set(`${prefix}.names.${index}.artist.name`, entry.name);
            if (entry.mbid) params.set(`${prefix}.names.${index}.mbid`, entry.mbid);

            if (entry.joinPhrase) {
                params.set(
                    `${prefix}.names.${index}.join_phrase`,
                    entry.joinPhrase
                );
            }
        });
    }

    // BPTopTracker uses Beatport's ids, so its artist and label pages map to Beatport pages,
    // which MusicBrainz stores as links on artists and labels.
    function beatportPageFor(href) {
        const match = /\/(artist|label)\/([^/?#]+)\/([0-9]+)/.exec(href || '');
        return match ? `https://www.beatport.com/${match[1]}/${match[2]}/${match[3]}` : '';
    }

    function entityPages(selector) {
        const pages = new Map();
        for (const link of document.querySelectorAll(selector)) {
            const name = normalizeWhitespace(link.textContent);
            const page = beatportPageFor(link.getAttribute('href'));
            if (name && page) pages.set(name, page);
        }
        return pages;
    }

    // No answer (network error, 429, 5xx) is retried every second until MusicBrainz answers.
    async function musicBrainzUrlLookup(resources) {
        const query = new URLSearchParams();
        resources.forEach(resource => query.append('resource', resource));
        query.set('inc', 'artist-rels+label-rels');
        query.set('fmt', 'json');
        for (;;) {
            const response = await new Promise(resolve => GM_xmlhttpRequest({
                method: 'GET',
                url: 'https://musicbrainz.org/ws/2/url?' + query,
                headers: {Accept: 'application/json'},
                timeout: 20000,
                onload: resolve,
                onerror: () => resolve(null),
                ontimeout: () => resolve(null),
            }));
            if (response && response.status !== 429 && response.status < 500) {
                if (response.status !== 200) return [];
                const data = JSON.parse(response.responseText);
                return data.urls || [data];
            }
            await new Promise(resolve => setTimeout(resolve, 1000));
        }
    }

    async function matchMusicBrainzEntities(release) {
        const resources = [...new Set([...release.artistPages.values(), ...release.labelPages.values()])];
        const mbids = new Map();
        for (let offset = 0; offset < resources.length; offset += 25) {
            for (const row of await musicBrainzUrlLookup(resources.slice(offset, offset + 25))) {
                const kind = String(row.resource || '').includes('/label/') ? 'label' : 'artist';
                const ids = new Set((row.relations || []).map(relation => relation[kind]?.id).filter(Boolean));
                if (ids.size === 1) mbids.set(row.resource, [...ids][0]);
            }
        }
        release.artistMbid = name => mbids.get(release.artistPages.get(name)) || '';
        release.labelMbid = mbids.get(release.labelPages.get(release.label)) || '';
        return release;
    }

    function creditFor(release, names) {
        return makeArtistCredit(names).map(entry => ({...entry, mbid: release.artistMbid?.(entry.name) || ''}));
    }

    function buildSeedParameters(release) {
        const params = new URLSearchParams();

        params.set('name', release.title);
        if (release.beatportUrl) params.set('redirect_uri', __bpMbActionsUrl(release.beatportUrl));
        params.set('status', 'official');
        params.set('packaging', 'None');

        if (release.date) {
            params.set('events.0.date.year', release.date.year);
            params.set('events.0.date.month', release.date.month);
            params.set('events.0.date.day', release.date.day);

            // Deliberately do not seed events.0.country:
            // BPTopTracker does not establish a MusicBrainz release country.
        }

        if (release.label) params.set('labels.0.name', release.label);
        if (release.labelMbid) params.set('labels.0.mbid', release.labelMbid);
        if (release.catalogNumber) {
            params.set('labels.0.catalog_number', release.catalogNumber);
            if (__bpMbIsBarcode(release.catalogNumber)) params.set('barcode', release.catalogNumber);
        }

        if (release.releaseArtists.length) {
            addArtistCredit(
                params,
                'artist_credit',
                creditFor(release, __bpMbReleaseArtists(release.releaseArtists, release.tracks))
            );
        }

        params.set('mediums.0.format', 'Digital Media');

        release.tracks.forEach((track, index) => {
            const prefix = `mediums.0.track.${index}`;

            params.set(`${prefix}.name`, track.title);
            params.set(`${prefix}.number`, track.number);

            if (track.duration) {
                params.set(`${prefix}.length`, track.duration);
            }

            if (track.artists.length) {
                addArtistCredit(
                    params,
                    `${prefix}.artist_credit`,
                    creditFor(release, __bpMbTrackArtists(track.artists, track.title))
                );
            }
        });

        if (release.beatportUrl) {
            params.set('urls.0.url', release.beatportUrl);
            params.set(
                'urls.0.link_type',
                PURCHASE_FOR_DOWNLOAD_LINK_TYPE
            );
        }

        const note = [
            `Imported from BPTopTracker: ${release.sourceUrl}`,
            'Added: the release',
            release.beatportUrl
                ? `Original Beatport release: ${release.beatportUrl}`
                : '',
            `Script: ${SCRIPT_URL}`,
        ]
            .filter(Boolean)
            .join('\n');

        params.set('edit_note', note);

        // Deliberately not seeded unless BPTopTracker explicitly provides them:
        // - release country
        // - language
        // - script
        // - release-group type
        //
        // ISRCs are recording-level identifiers and are not fields supported by
        // MusicBrainz Release Editor seeding.

        return params;
    }

    function submitToMusicBrainz(release, target = '_blank') {
        if (!release.title) {
            alert('MusicBrainz import: release title was not found.');
            return;
        }

        if (!release.tracks.length) {
            alert('MusicBrainz import: no tracks were found.');
            return;
        }

        const params = buildSeedParameters(release);
        const form = document.createElement('form');

        form.method = 'POST';
        form.action = MUSICBRAINZ_ADD_RELEASE_URL;
        form.enctype = 'multipart/form-data';
        form.target = target;
        form.style.display = 'none';

        for (const [name, value] of params.entries()) {
            const input = document.createElement('input');
            input.type = 'hidden';
            input.name = name;
            input.value = value;
            form.appendChild(input);
        }

        document.body.appendChild(form);
        form.submit();
        form.remove();
    }

    // One small button on the title line, next to the MusicBrainz badge: never a row of its own.
    function addImporterUI(release) {
        if (document.getElementById('bpt-mb-importer')) return;

        const heading = findReleaseSection().querySelector('h1') || document.querySelector('h1');
        if (!heading) return;

        const importButton = document.createElement('button');
        importButton.id = 'bpt-mb-importer';
        importButton.type = 'button';
        importButton.className = 'btn btn-sm u-btn-outline-primary g-ml-10';
        importButton.style.verticalAlign = 'middle';

        const logo = document.createElement('img');
        logo.src = 'https://musicbrainz.org/favicon.ico';
        logo.alt = 'MusicBrainz';
        logo.width = 14;
        logo.height = 14;
        logo.style.cssText = 'vertical-align:-2px;margin-right:5px';
        const label = document.createElement('span');
        label.textContent = 'Import';
        importButton.append(logo, label);

        const count = release.tracks.length;
        importButton.title = 'Import to MusicBrainz (' + count + (count === 1 ? ' track)' : ' tracks)');
        if (!release.title || !count) {
            importButton.disabled = true;
            importButton.title = 'Cannot import because required release/track data was not found';
        }

        importButton.addEventListener('click', async () => {
            // The tab is opened during the click, or the browser blocks it after the lookup.
            const target = 'bpt-mb-import-' + Date.now();
            window.open('', target);
            importButton.disabled = true;
            label.textContent = 'Matching...';
            try {
                submitToMusicBrainz(await matchMusicBrainzEntities(parsePage()), target);
            } finally {
                importButton.disabled = false;
                label.textContent = 'Import';
            }
        });

        // Shown only once the lookup says the release is not on MusicBrainz: importing an
        // existing release would create a duplicate. A wrongly barcoded match does not count.
        const refresh = () => {
            const badge = heading.querySelector('.beatport-mb-bpt-indicator');
            const exists = [...(badge?.querySelectorAll('a[href*="musicbrainz.org/release/"]') || [])]
                .some(link => !link.querySelector('.beatport-mb-mismatch-badge'));
            const display = badge && !exists ? '' : 'none';
            if (importButton.style.display !== display) importButton.style.display = display;
            if (importButton.nextElementSibling?.matches('.beatport-mb-bpt-indicator')) heading.appendChild(importButton);
        };

        heading.appendChild(importButton);
        new MutationObserver(refresh).observe(heading, {childList: true});
        refresh();
    }

    try {
        const release = parsePage();

        console.info('[BPTopTracker -> MusicBrainz]', release);
        addImporterUI(release);
    } catch (error) {
        console.error('[BPTopTracker -> MusicBrainz] Importer failed:', error);
    }
})();

// Release actions: the Harmony "Release Actions" workflow for Beatport data.
// Lists missing Beatport links for the saved release's artists, label and
// recordings as seeded MusicBrainz edit pages. The user reviews and submits each.
(() => {
    'use strict';

    if (location.hostname !== 'musicbrainz.org') return;
    const source = new URLSearchParams(location.search).get('bpmb_source');
    if (!source) return;
    const sourceMatch = source.match(/^https:\/\/www\.beatport\.com\/(?:[a-z-]+\/)?release\/[^/?#]+\/(\d+)/i);
    if (!sourceMatch) return;

    const UUID_PART = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
    if (/^\/release\/bpmb-actions\/?$/.test(location.pathname)) {
        const mbid = new URLSearchParams(location.search).get('release_mbid') || '';
        if (new RegExp('^' + UUID_PART + '$', 'i').test(mbid)) {
            location.replace(__bpMbActionsUrl(source, mbid));
        }
        return;
    }
    const releaseMbid = location.pathname.match(new RegExp('^/release/(' + UUID_PART + ')/?$', 'i'))?.[1];
    if (!releaseMbid) return;

    // MusicBrainz "purchase for download" URL relationship type per entity type.
    const LINK_TYPE = { artist: 176, label: 959, recording: 254, release: 74 };
    const SCRIPT_URL = 'https://github.com/karpuzikov/userscripts/blob/main/musicbrainz-tools/beatport-musicbrainz-importer/Beatport_MusicBrainz_Importer.user.js';

    const clean = value => String(value ?? '').replace(/\s+/g, ' ').trim();
    const normalize = value => clean(value).normalize('NFKC').replace(/[\u2018\u2019]/g, "'").toLocaleLowerCase();
    const isrcOf = value => String(value ?? '').replace(/-/g, '').trim().toUpperCase();
    const beatportUrl = (type, entity) => entity?.id
        ? `https://www.beatport.com/${type}/${entity.slug || '-'}/${entity.id}`
        : '';
    const hasBeatportLink = (entity, url) => {
        const [, type, id] = url.match(/\/(artist|label|release|track)\/[^/]+\/(\d+)/);
        const wanted = new RegExp(`beatport\\.com/(?:[a-z-]+/)?${type}/[^/]+/${id}/?$`, 'i');
        return (entity?.relations || []).some(rel => wanted.test(rel?.url?.resource || ''));
    };

    function get(url) {
        return new Promise((resolve, reject) => {
            __bpMbGmXmlhttpRequest({
                method: 'GET',
                url,
                timeout: 30000,
                onload: response => response.status >= 200 && response.status < 300
                    ? resolve(response.responseText)
                    : reject(new Error(`HTTP ${response.status}: ${url}`)),
                onerror: () => reject(new Error('Request failed: ' + url)),
                ontimeout: () => reject(new Error('Request timed out: ' + url)),
            });
        });
    }

    async function mb(path) {
        await __bpMbSleep(1100);
        return JSON.parse(await get(`https://musicbrainz.org/ws/2/${path}&fmt=json`));
    }

    async function loadBeatport() {
        const html = await get(source);
        const node = new DOMParser().parseFromString(html, 'text/html').getElementById('__NEXT_DATA__');
        const next = JSON.parse(node?.textContent || 'null');
        const release = next?.props?.pageProps?.release;
        if (!release || String(release.id) !== sourceMatch[1]) {
            throw new Error('Could not read the Beatport release data');
        }
        const tracks = [];
        for (const trackUrl of release.tracks || []) {
            const id = String(trackUrl).match(/\/tracks\/(\d+)\/?$/)?.[1];
            if (!id) continue;
            const json = JSON.parse(await get(
                `https://www.beatport.com/_next/data/${next.buildId}/en/track/track/${id}.json?id=${id}`
            ));
            const data = (json.pageProps?.dehydratedState?.queries || [])
                .find(query => query?.queryKey?.[0] === `track-details-${id}`)?.state?.data;
            if (!data) throw new Error(`Beatport track ${id} details were not found`);
            const name = clean(data.track_name);
            const mix = clean(data.mix_name);
            const plain = !mix || /^original mix$/i.test(mix) || normalize(name).endsWith(normalize(`(${mix})`));
            tracks.push({
                id: data.track_id,
                // Track data has no slug; derive it the way Beatport builds track URLs.
                slug: name.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
                    .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, ''),
                title: plain ? name : `${name} (${mix})`,
                isrc: isrcOf(data.isrc),
                length: Number(data.track_length_ms) || 0,
                artists: data.artists || [],
            });
        }
        if (!tracks.length) throw new Error('No Beatport tracks were found');
        return { release, tracks };
    }

    // ISRC first, then an unambiguous title (and length) match.
    function matchTracks(mbTracks, bpTracks) {
        const used = new Set();
        const matches = [];
        const take = (mbTrack, candidates) => {
            const free = candidates.filter(track => !used.has(track));
            if (free.length !== 1 || matches.some(match => match.mb === mbTrack)) return;
            used.add(free[0]);
            matches.push({ mb: mbTrack, bp: free[0] });
        };
        for (const track of mbTracks) {
            take(track, bpTracks.filter(bp => bp.isrc && (track.recording.isrcs || []).includes(bp.isrc)));
        }
        for (const track of mbTracks) {
            take(track, bpTracks.filter(bp =>
                normalize(bp.title) === normalize(track.title) &&
                (!bp.length || !track.length || Math.abs(bp.length - track.length) <= 7000)
            ));
        }
        return matches;
    }

    function editUrl(type, mbid, url) {
        const target = new URL(`https://musicbrainz.org/${type}/${mbid}/edit`);
        const prefix = `edit-${type}.`;
        target.searchParams.set(prefix + 'url.0.text', url);
        target.searchParams.set(prefix + 'url.0.link_type_id', String(LINK_TYPE[type]));
        target.searchParams.set(
            prefix + 'edit_note',
            `Credited on release https://musicbrainz.org/release/${releaseMbid}, linked to ${source}\nAdded: the Beatport ${type} link\nScript: ${SCRIPT_URL}`
        );
        return target.href;
    }

    async function collect() {
        const { release: bp, tracks: bpTracks } = await loadBeatport();
        const release = await mb(`release/${releaseMbid}?inc=recordings+artist-credits+labels+isrcs+url-rels`);
        const mbTracks = (release.media || []).flatMap(medium =>
            (medium.tracks || []).map(track => ({ ...track, medium: medium.position }))
        );
        const matches = matchTracks(mbTracks, bpTracks);

        const artists = new Map();
        const addArtists = (credits, bpArtists) => {
            for (const credit of credits || []) {
                const names = [normalize(credit.name), normalize(credit.artist?.name)];
                const found = bpArtists.filter(artist => names.includes(normalize(artist.name)));
                const url = found.length === 1 ? beatportUrl('artist', found[0]) : '';
                if (url && credit.artist.id !== '89ad4ac3-39f7-470e-963a-56509c546377') {
                    artists.set(`${credit.artist.id} ${url}`, { mbid: credit.artist.id, name: credit.artist.name, url });
                }
            }
        };
        addArtists(release['artist-credit'], bp.artists || []);
        for (const match of matches) addArtists(match.mb['artist-credit'], match.bp.artists);

        const labels = (release['label-info'] || [])
            .map(info => info.label)
            .filter(label => label && normalize(label.name) === normalize(bp.label?.name))
            .map(label => ({ mbid: label.id, name: label.name, url: beatportUrl('label', bp.label) }));

        const recordings = matches.map(match => ({
            mbid: match.mb.recording.id,
            name: match.mb.title,
            url: beatportUrl('track', match.bp),
        }));

        const existing = new Map();
        for (const [type, list] of [['artist', artists.size], ['label', labels.length], ['recording', recordings.length]]) {
            if (!list) continue;
            for (let offset = 0, count = 1; offset < count; offset += 100) {
                const data = await mb(`${type}?release=${releaseMbid}&inc=url-rels&limit=100&offset=${offset}`);
                count = data[`${type}-count`] || 0;
                for (const entity of data[`${type}s`] || []) existing.set(entity.id, entity);
            }
        }
        const missing = list => [...new Map(list.map(item => [`${item.mbid} ${item.url}`, item])).values()]
            .filter(item => item.url && !hasBeatportLink(existing.get(item.mbid), item.url));

        const isrcs = matches.filter(match =>
            match.bp.isrc && !(match.mb.recording.isrcs || []).includes(match.bp.isrc)
        );

        return {
            releaseLinked: hasBeatportLink(release, source),
            groups: [
                ['artist', 'Artists', missing([...artists.values()])],
                ['label', 'Labels', missing(labels)],
                ['recording', 'Recordings', missing(recordings)],
            ],
            isrcs,
            unmatched: mbTracks.length - matches.length,
        };
    }

    function element(tag, text, parent) {
        const node = document.createElement(tag);
        if (text) node.textContent = text;
        parent?.appendChild(node);
        return node;
    }

    function anchor(text, href, parent) {
        const link = element('a', text, parent);
        link.href = href;
        link.target = '_blank';
        link.rel = 'noopener noreferrer';
        return link;
    }

    // Same endpoint the MusicBrainz relationship editor submits to.
    async function submitLinks(items, onProgress) {
        for (let offset = 0; offset < items.length; offset += 25) {
            const batch = items.slice(offset, offset + 25);
            await __bpMbSleep(1100);
            const response = await __bpMbFetch('/ws/js/edit/create', {
                method: 'POST',
                credentials: 'same-origin',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                    edits: batch.map(item => ({
                        edit_type: 90, // add relationship
                        linkTypeID: LINK_TYPE[item.type],
                        entities: [
                            { entityType: item.type, gid: item.mbid },
                            { entityType: 'url', name: item.url },
                        ],
                    })),
                    editNote: `Matched by name to the credits of ${source}, linked to https://musicbrainz.org/release/${releaseMbid}
Added: the Beatport artist and label links
Script: ${SCRIPT_URL}`,
                    makeVotable: false,
                }),
            });
            const data = await response.json().catch(() => null);
            if (!response.ok || data?.error) {
                const reason = data?.error?.message || data?.error || `HTTP ${response.status}`;
                throw new Error(`${offset} of ${items.length} submitted, then: ${reason}`);
            }
            onProgress(offset + batch.length);
        }
    }

    // MusicBrainz styles buttons inside ".buttons".
    function buttonRow(parent) {
        const row = element('span', '', parent);
        row.className = 'buttons';
        row.style.cssText = 'display:inline-block;margin-left:10px;vertical-align:middle';
        return row;
    }

    function linkAllButton(items, parent, status) {
        const button = element('button', `Link all ${items.length}`, buttonRow(parent));
        button.style.margin = '0';
        button.type = 'button';
        button.addEventListener('click', async () => {
            button.disabled = true;
            status.textContent = `Submitting 0/${items.length}...`;
            try {
                await submitLinks(items, done => {
                    status.textContent = `Submitting ${done}/${items.length}...`;
                });
                status.textContent = `Done: ${items.length} link(s) submitted.`;
                button.remove();
            } catch (error) {
                console.error('[Beatport MB Importer] Link submission failed', error);
                // Reloading recomputes what is still missing, so nothing is sent twice.
                status.textContent = `Submission failed (${error.message}). Reload the page to retry the rest.`;
            }
        });
    }

    function releaseLinkForm(parent) {
        const form = element('form', '', parent);
        form.style.display = 'inline';
        form.method = 'post';
        form.action = `https://musicbrainz.org/release/${releaseMbid}/edit`;
        form.target = '_blank';
        for (const [name, value] of [
            ['urls.0.url', source],
            ['urls.0.link_type', String(LINK_TYPE.release)],
            ['edit_note', `Matched by the barcode to ${source}\nAdded: the Beatport release link\nScript: ${SCRIPT_URL}`],
        ]) {
            const input = element('input', '', form);
            input.type = 'hidden';
            input.name = name;
            input.value = value;
        }
        const submit = element('button', 'Add Beatport link to this release', buttonRow(form));
        submit.type = 'submit';
        submit.style.margin = '0';
    }

    async function show() {
        const panel = element('section');
        const title = element('h2', 'Beatport release actions', panel);
        const status = element('p', 'Loading Beatport and MusicBrainz data...', panel);
        status.setAttribute('role', 'status');
        // Below the release tabs, like the page's own sections.
        const tabs = document.querySelector('#content .tabs');
        if (tabs) tabs.after(panel);
        else (document.getElementById('content') || document.body).prepend(panel);

        try {
            const result = await collect();
            const total = result.groups.reduce((sum, group) => sum + group[2].length, 0);
            status.textContent = total
                ? `${total} missing link(s).`
                : 'No missing artist, label or recording links found.';
            const all = result.groups.flatMap(([type, , items]) => items.map(item => ({ ...item, type })));
            if (all.length) linkAllButton(all, title, status);
            const review = element('details', '', panel);
            if (total) element('summary', 'Review or link one by one', review);
            if (!result.releaseLinked) releaseLinkForm(title);
            for (const [type, heading, items] of result.groups) {
                if (!items.length) continue;
                element('h3', heading, review);
                const list = element('ul', '', review);
                for (const item of items) {
                    const row = element('li', '', list);
                    anchor(`Link ${item.name}`, editUrl(type, item.mbid, item.url), row);
                    row.append(' to ');
                    anchor('Beatport', item.url, row);
                }
            }
            if (result.isrcs.length) {
                const target = new URL('https://magicisrc.kepstin.ca/');
                target.searchParams.set('mbid', releaseMbid);
                for (const match of result.isrcs) {
                    target.searchParams.set(`isrc${match.mb.medium}-${match.mb.position}`, match.bp.isrc);
                }
                target.searchParams.set('edit-note', `ISRCs from Beatport: ${source}`);
                anchor(`Submit ${result.isrcs.length} missing ISRC(s)`, target.href, element('p', '', panel));
            }
            if (result.unmatched) {
                element('p', `${result.unmatched} track(s) could not be matched safely and were skipped.`, panel);
            }
        } catch (error) {
            console.error('[Beatport MB Importer] Release actions failed', error);
            status.textContent = `Release actions failed: ${error.message}. Reload the page to retry.`;
        }
    }

    void show();
})();

// Broken-chain logo target: seed the release editor with the Beatport link (and catalog number).
(async function () {
    'use strict';

    if (location.hostname !== 'musicbrainz.org') return;
    const params = new URLSearchParams(location.search);
    const beatportUrl = params.get('bpmb_seed') || '';
    if (!/^https:\/\/www\.beatport\.com\/(?:[a-z-]+\/)?release\/[^/?#]+\/\d+\/?$/i.test(beatportUrl)) return;
    const mbid = location.pathname.match(/^\/release\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/?$/i)?.[1];
    if (!mbid) return;

    const fields = [
        ['urls.0.url', beatportUrl],
        ['urls.0.link_type', '74'],
    ];
    const catalogNumber = String(params.get('bpmb_cat') || '').trim();
    let replacedNone = false;
    if (catalogNumber) {
        const info = await __bpMbExistingCatalogInfo(mbid);
        // "\[none\]" is MusicBrainz's marker for "no catalog number": the Beatport number replaces it, like an empty one.
        const isReal = item => item['catalog-number'] && !/^\s*\[none\]\s*$/i.test(item['catalog-number']);
        if (info && !info.some(isReal)) {
            const rows = info.length ? info : [{}];
            const target = Math.max(0, rows.findIndex(item => item.label));
            rows.forEach((item, index) => {
                if (item.label) fields.push(['labels.' + index + '.mbid', item.label.id], ['labels.' + index + '.name', item.label.name || '']);
                const keep = index === target ? catalogNumber : (item['catalog-number'] && !/^\s*\[none\]\s*$/i.test(item['catalog-number']) ? item['catalog-number'] : '');
                fields.push(['labels.' + index + '.catalog_number', keep]);
            });
            replacedNone = info.some(item => /^\s*\[none\]\s*$/i.test(item['catalog-number'] || ''));
        }
    }
    const barcode = String(params.get('bpmb_bc') || '').trim();
    const addedCatalog = fields.length > 2;
    fields.push(['edit_note', [
        (barcode ? 'Matched by the barcode ' + barcode + ' to ' : 'Matched to ') + beatportUrl,
        'Added: the Beatport release link' + (addedCatalog ? ' and the catalog number ' + catalogNumber + (replacedNone ? ' (instead of [none])' : '') : ''),
        'Script: https://github.com/karpuzikov/userscripts/blob/main/musicbrainz-tools/beatport-musicbrainz-importer/Beatport_MusicBrainz_Importer.user.js',
    ].join('\n')]);

    const form = document.createElement('form');
    form.method = 'post';
    form.action = '/release/' + mbid + '/edit';
    form.style.display = 'none';
    for (const [name, value] of fields) {
        const input = document.createElement('input');
        input.type = 'hidden';
        input.name = name;
        input.value = value;
        form.appendChild(input);
    }
    document.body.appendChild(form);
    form.submit();
})();
} // end of the MusicBrainz retry block
