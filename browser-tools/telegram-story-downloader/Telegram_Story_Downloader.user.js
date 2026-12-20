// ==UserScript==
// @name         Telegram - Story Downloader
// @namespace    https://github.com/karpuzikov/userscripts
// @version      1.0.0
// @description  Adds a Save button to the Telegram Web K story viewer to download the current story photo or video.
// @match        https://web.telegram.org/k/*
// @grant        none
// @run-at       document-idle
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/telegram-story-downloader/Telegram_Story_Downloader.user.js
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/telegram-story-downloader/Telegram_Story_Downloader.user.js
// ==/UserScript==
(function () {
  'use strict';
  const BTN = 'tsd-save';

  const svg = '<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 4v11m0 0l-4-4m4 4l4-4M5 20h14"/></svg>';

  function current() {
    return document.querySelector('#stories-viewer [class*="_ViewerStoryContainer_"][class*="_current_"]');
  }

  function media(box) {
    return box.querySelector('video[src], video source') && box.querySelector('video')
      || box.querySelector('img.media-photo');
  }

  function name(box, el) {
    const who = (box.querySelector('[class*="_ViewerStoryHeaderName_"]')?.textContent || 'story').trim();
    const when = (box.querySelector('[class*="_ViewerStoryHeaderTime_"]')?.textContent || '').trim();
    const ext = el.tagName === 'VIDEO' ? 'mp4' : 'jpg';
    return (who + ' ' + when).replace(/[\\/:*?"<>|]+/g, '-').replace(/\s+/g, ' ').trim() + '.' + ext;
  }

  async function save(box) {
    const el = media(box);
    const src = el && (el.currentSrc || el.src);
    if (!src) return;
    const blob = await (await fetch(src)).blob();
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = name(box, el);
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 10000);
  }

  function inject() {
    const box = current();
    if (!box) return;
    const right = box.querySelector('[class*="_ViewerStoryHeaderRight_"]');
    if (!right || right.querySelector('.' + BTN)) return;
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn-icon rp ' + BTN;
    b.setAttribute('aria-label', 'Save');
    b.title = 'Save';
    b.innerHTML = '<div class="c-ripple"></div>' + svg;
    b.addEventListener('click', e => { e.stopPropagation(); save(current() || box); });
    right.insertBefore(b, right.firstChild);
  }

  new MutationObserver(inject).observe(document.body, { childList: true, subtree: true });
  inject();
})();
