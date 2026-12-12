// ==UserScript==
// @name         Full Size Images
// @namespace    karpuzikov
// @version      1.0.0
// @description  Shows full-quality images instead of resized ones on sites you switch on (userscript manager menu). Uses qsniyg's Image Max URL rules.
// @match        *://*/*
// @noframes
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/full-size-images/Full_Size_Images.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/full-size-images/Full_Size_Images.user.js
// @resource     imu https://raw.githubusercontent.com/qsniyg/maxurl/bee908fac83c5260ba61dd24b62fa0fa121fcb85/userscript.user.js
// @run-at       document-idle
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_registerMenuCommand
// @grant        GM_getResourceText
// @grant        GM_xmlhttpRequest
// @connect      *
// ==/UserScript==
(function () {
  'use strict';

  const host = location.hostname;
  const on = GM_getValue(host, false);
  GM_registerMenuCommand(`${on ? '✅ On' : '❌ Off'} for ${host} (click to switch)`, () => {
    GM_setValue(host, !on);
    location.reload();
  });
  if (!on) return;

  // Loaded only on switched-on sites (7 MB of rules). Hiding GM_xmlhttpRequest and
  // passing imu_variable puts IMU in library mode: no popup, no settings, just rules.
  const maximage = new Function('imu_variable', 'GM', 'GM_xmlhttpRequest',
    GM_getResourceText('imu') + '\nreturn imu_variable;')({}, undefined, undefined);

  const found = new Map(); // small URL -> Promise of the full-size Image, or null
  const done = new Set(); // URLs already swapped in

  const load = (url) => new Promise((resolve) => {
    const image = new Image();
    image.onload = () => resolve(image);
    image.onerror = () => resolve(null);
    image.src = url;
  });

  const lookup = (url) => new Promise((resolve) => {
    maximage(url, {
      fill_object: true,
      iterations: 200,
      exclude_videos: true,
      do_request: GM_xmlhttpRequest,
      cb: async (results) => {
        for (const result of results || []) {
          // OLX: ;f=png is a ~13x heavier PNG conversion of the same picture.
          const big = result.url && result.url.replace(/(olxcdn\.com\/.*;s=0x0);f=png$/, '$1');
          if (!big) continue;
          if (big === url) break;
          const image = await load(big);
          if (image) return resolve(image);
        }
        resolve(null);
      },
    });
  });

  async function upgrade(img) {
    const url = img.currentSrc || img.src;
    if (!/^https?:/.test(url) || done.has(url)) return;
    if (!found.has(url)) found.set(url, lookup(url));
    const big = await found.get(url);
    if (!big || (img.currentSrc || img.src) !== url) return;
    if (big.naturalWidth * big.naturalHeight <= img.naturalWidth * img.naturalHeight) return;

    const width = img.clientWidth;
    const height = img.clientHeight;
    done.add(big.src);
    if (img.parentElement.tagName === 'PICTURE') {
      img.parentElement.querySelectorAll('source').forEach((source) => source.remove());
    }
    img.removeAttribute('srcset');
    img.src = big.src;
    // An image sized by its own pixels must not blow up the page layout.
    img.addEventListener('load', () => {
      if (width && height && img.clientWidth > width) {
        img.style.width = `${width}px`;
        img.style.height = `${height}px`;
      }
    }, { once: true });
  }

  // Only images near the screen are fetched in full.
  const seen = new IntersectionObserver((entries) => {
    for (const { isIntersecting, target } of entries) {
      if (!isIntersecting) continue;
      seen.unobserve(target);
      if (target.complete) upgrade(target);
      else target.addEventListener('load', () => upgrade(target), { once: true });
    }
  }, { rootMargin: '500px' });

  const watch = (img) => { seen.unobserve(img); seen.observe(img); };
  document.querySelectorAll('img').forEach(watch);
  new MutationObserver((mutations) => {
    for (const { type, target, addedNodes } of mutations) {
      if (type === 'attributes') {
        if (target.tagName === 'IMG') watch(target);
        continue;
      }
      for (const node of addedNodes) {
        if (node.nodeType !== 1) continue;
        if (node.tagName === 'IMG') watch(node);
        else node.querySelectorAll('img').forEach(watch);
      }
    }
  }).observe(document.documentElement, {
    subtree: true, childList: true, attributes: true, attributeFilter: ['src', 'srcset'],
  });
})();
