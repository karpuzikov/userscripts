// ==UserScript==
// @name         MusicBrainz ToolBox
// @namespace    https://github.com/karpuzikov/userscripts
// @homepageURL  https://github.com/karpuzikov/musicbrainz-toolbox
// @version      1.0.138
// @description  Combined MusicBrainz release-editor, recording, barcode, Spotify/Apple Music linking, search, cover-art, Disc ID, and duplicate-edit tools.
// @author       karpuzikov
// @license      MIT
// @match        https://musicbrainz.org/*
// @match        https://beta.musicbrainz.org/*
// @match        https://open.spotify.com/*
// @match        https://music.apple.com/*
// @match        https://www.metal-archives.com/albums/*
// @match        https://listen.tidal.com/album/*
// @match        https://tidal.com/album/*
// @match        https://www.setlist.fm/setlist/*
// @match        https://magicisrc.kepstin.ca/*
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/musicbrainz-toolbox/main/MusicBrainz_ToolBox.user.js
// @updateURL    https://raw.githubusercontent.com/karpuzikov/musicbrainz-toolbox/main/MusicBrainz_ToolBox.meta.js
// @supportURL   https://github.com/karpuzikov/musicbrainz-toolbox/issues
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_xmlhttpRequest
// @grant        unsafeWindow
// @grant        GM_removeValueChangeListener
// @grant        GM_addValueChangeListener
// @grant        GM_deleteValue
// @grant        GM_openInTab
// @grant        GM_info
// @grant        GM_registerMenuCommand
// @connect      api.github.com
// @connect      coverartarchive.org
// @connect      eventartarchive.org
// @connect      archive.org
// @connect      musicbrainz.org
// @connect      harmony.pulsewidth.org.uk
// @connect      music.apple.com
// @connect      amp-api.music.apple.com
// @connect      tidal.com
// @connect      music.youtube.com
// @connect      www.metal-archives.com
// @connect      www.deezer.com
// @connect      api.deezer.com
// @connect      deezer.com
// @connect      www.qobuz.com
// @connect      qobuz.com
// @run-at       document-idle
// ==/UserScript==
