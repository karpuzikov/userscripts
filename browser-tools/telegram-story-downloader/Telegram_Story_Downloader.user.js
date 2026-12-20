// ==UserScript==
// @name         Telegram - Story Downloader
// @namespace    https://github.com/karpuzikov/userscripts
// @version      1.0.1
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

  // Header button row of the open story: the one holding Close + Pause/Play.
  function rows() {
    return [...document.querySelectorAll('button[aria-label="Close"]')]
      .map(c => c.parentElement)
      .filter(r => r && r.querySelector('button[aria-label="Pause"], button[aria-label="Play"]')
        && r.closest('[role="dialog"], #stories-viewer'));
  }

  // Walk up from the header until the story's own media is found.
  function storyOf(row) {
    for (let n = row; n && n !== document.body; n = n.parentElement) {
      const m = n.querySelector('video, img.media-photo');
      if (m) return { box: n, el: m };
    }
    return null;
  }

  function name(box, el) {
    const who = (box.querySelector('[class*="HeaderName"]')?.textContent || 'story').trim();
    const when = (box.querySelector('[class*="HeaderTime"]')?.textContent || '').trim();
    const ext = el.tagName === 'VIDEO' ? 'mp4' : 'jpg';
    return (who + ' ' + when).replace(/[\\/:*?"<>|]+/g, '-').replace(/\s+/g, ' ').trim() + '.' + ext;
  }

  async function save(row) {
    const s = storyOf(row);
    const src = s && (s.el.currentSrc || s.el.src || s.el.querySelector('source')?.src);
    if (!src) return;
    const blob = await (await fetch(src)).blob();
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = name(s.box, s.el);
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 10000);
  }

  function inject() {
    for (const row of rows()) {
      if (row.querySelector('.' + BTN)) continue;
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'btn-icon rp ' + BTN;
      b.setAttribute('aria-label', 'Save');
      b.title = 'Save';
      b.innerHTML = '<div class="c-ripple"></div>' + svg;
      b.addEventListener('click', e => { e.stopPropagation(); save(row); });
      row.insertBefore(b, row.firstChild);
    }
  }

  new MutationObserver(inject).observe(document.body, { childList: true, subtree: true });
  setInterval(inject, 1000);
  inject();
})();
