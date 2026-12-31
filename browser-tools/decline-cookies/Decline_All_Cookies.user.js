// ==UserScript==
// @name         Decline All Cookies
// @namespace    karpuzikov
// @version      1.2.7
// @description  Automatically rejects cookie/consent banners (known CMPs + generic text matching). No UI.
// @match        *://*/*
// @exclude      https://challenges.cloudflare.com/*
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/decline-cookies/Decline_All_Cookies.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/decline-cookies/Decline_All_Cookies.user.js
// @run-at       document-idle
// @grant        none
// ==/UserScript==
(function () {
  'use strict';

  // Known CMP "reject / necessary only" buttons
  const SELECTORS = [
    '#onetrust-reject-all-handler', '.ot-pc-refuse-all-handler',
    '#CybotCookiebotDialogBodyButtonDecline', '#CybotCookiebotDialogBodyLevelButtonLevelOptinDeclineAll',
    '.qc-cmp2-summary-buttons button[mode="secondary"]', '.qc-cmp2-footer button[mode="secondary"]',
    '#didomi-notice-disagree-button', '.didomi-continue-without-agreeing',
    'button[data-testid="uc-deny-all-button"]', '#uc-btn-deny-banner',
    '#truste-consent-required', '.truste-button2',
    'button.sp_choice_type_REJECT_ALL', 'button[title="Reject All"]', 'button[title="Reject all"]',
    '.klaro .cn-decline', '.cky-btn-reject', '.cmplz-deny', '#cookie_action_close_header_reject',
    '.osano-cm-denyAll', '.osano-cm-deny', '#cc-deny', '.cc-deny', '.cc-btn.cc-dismiss.cc-deny',
    '#cookie-law-info-bar .cli_action_button.wt-cli-reject-btn', '.wt-cli-reject-btn',
    '.iubenda-cs-reject-btn', '#iubenda-cs-banner .iubenda-cs-reject-btn',
    '[data-cookiefirst-action="reject"]', '.cookie-consent__reject', '#reject-cookies', '.cookiesplus-reject',
    '[data-role="reject-rodo"]',
    '#cookieBannerWrapper .cbSecondaryCTA'
  ];

  const REJECT_RE = new RegExp('^(' + [
    'reject( all)?( cookies)?', 'decline( all)?( cookies)?', 'deny( all)?', 'refuse( all)?',
    'only (necessary|essential|required)( cookies)?', 'necessary (cookies )?only', 'essential (cookies )?only',
    'use necessary cookies only', 'continue without accepting', 'no,? thanks', 'disagree', 'i do not accept',
    'do not accept', "don'?t accept", 'opt[- ]out( of all)?',
    'отклонить( все)?', 'отказаться( от всех)?', 'только необходимые( cookie| файлы cookie)?', 'не принимать', 'не согласен', 'nie zgadzam się',
    'alle ablehnen', 'ablehnen', 'nur notwendige( cookies)?', 'nur erforderliche( cookies)?',
    'tout refuser', 'refuser( tout)?', 'continuer sans accepter',
    'rechazar( todo| todas)?( las)?( cookies)?', 'solo necesarias', 'rifiuta( tutti)?', 'rifiuta tutto',
    'recusar( todos)?', 'rejeitar( todos)?', 'weiger(en)?( alles)?', 'alles weigeren', 'odrzuć( wszystkie)?',
    'odmítnout( vše)?', 'odmietnuť', 'avvisa( alla)?', 'afvis( alle)?', 'avslå( alle)?', 'hylkää( kaikki)?',
    'reddet', 'tümünü reddet', 'απόρριψη( όλων)?', 'відхилити( все)?'
  ].join('|') + ')\\.?$', 'i');

  const BANNER_HINT = /cookie|consent|gdpr|privacy|cmp|onetrust|cookiebot|didomi|usercentrics|truste|sp_message|qc-cmp|klaro|osano|iubenda/i;

  const visible = el => !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length);

  function inBanner(el) {
    for (let n = el, i = 0; n && n !== document.body && i < 8; n = n.parentElement, i++) {
      // Utility-class sites (mod.io) have no telling ids/classes: accept a small box whose text mentions cookies
      const txt = n.textContent || '';
      if (txt.length < 1500 && /cookie|куки/i.test(txt)) return true;
      if (BANNER_HINT.test((n.id || '') + ' ' + (typeof n.className === 'string' ? n.className : '') + ' ' + (n.getAttribute('role') || '') + ' ' + (n.getAttribute('aria-label') || ''))) return true;
    }
    return false;
  }

  // Button text without icon-font ligatures ("clear Reject all cookies" -> "Reject all cookies")
  function label(el) {
    let t = el.innerText || el.value || el.getAttribute('aria-label') || '';
    el.querySelectorAll('i, svg, [class*="material-icons"], [class*="material-symbols"]').forEach(icon => {
      const x = (icon.textContent || '').trim();
      if (x) t = t.replace(x, '');
    });
    return t.replace(/\s+/g, ' ').trim();
  }

  function clickEl(el) {
    if (el.dataset.dcDone) return false;
    el.dataset.dcDone = '1';
    el.click();
    return true;
  }

  const shown = s => [...document.querySelectorAll(s)].some(e => visible(e) && getComputedStyle(e).visibility !== 'hidden');

  // Didomi, Cookiebot, Usercentrics: their own "deny everything" calls
  let apiDone = false;
  function apiReject() {
    if (apiDone) return false;
    try {
      const d = window.Didomi;
      if (d && d.setUserDisagreeToAll && shown('#didomi-notice, #didomi-host [role="dialog"]')) {
        d.setUserDisagreeToAll(); // consent and legitimate interest
        return (apiDone = true);
      }
      const c = window.Cookiebot;
      if (c && c.submitCustomConsent && shown('#CybotCookiebotDialog')) {
        c.submitCustomConsent(false, false, false);
        if (c.hide) c.hide();
        return (apiDone = true);
      }
      const u = window.__ucCmp || window.UC_UI;
      if (u && u.denyAllConsents && document.querySelector('#usercentrics-cmp-ui, #usercentrics-root')) {
        apiDone = true;
        (async () => {
          if (!(await u.isConsentRequired())) return; // already decided, leave it alone
          await u.denyAllConsents();
          await u.saveConsents();
          const close = u.closeCmp || u.closeCMP;
          if (close) await close.call(u);
        })().catch(() => { apiDone = false; }); // not ready yet, the poll retries
        return true;
      }
    } catch (e) { /* fall back to buttons */ }
    return false;
  }

  // OneTrust: object to legitimate interest and untick everything before "reject all"
  function oneTrust() {
    if (!shown('#onetrust-banner-sdk, #onetrust-pc-sdk')) return false;
    const sdk = document.getElementById('onetrust-consent-sdk');
    const reject = sdk && sdk.querySelector('#onetrust-reject-all-handler, .ot-pc-refuse-all-handler');
    if (!reject || reject.dataset.dcDone) return false;
    sdk.querySelectorAll('.ot-obj-leg-btn-handler, input[type="checkbox"]:checked:not(:disabled)').forEach(e => e.click());
    return clickEl(reject);
  }

  // Google Funding Choices: "Do not consent" leaves legitimate interest on, so go through
  // Manage options -> untick all -> Confirm choices
  function googleFC() {
    const root = document.querySelector('.fc-consent-root');
    if (!root) return false;
    const vis = s => { const e = root.querySelector(s); return e && visible(e) ? e : null; };
    const confirm = vis('.fc-confirm-choices');
    if (confirm) {
      root.querySelectorAll('.fc-preference-slider input:checked, .fc-preference-consent input:checked, .fc-preference-legitimate-interest input:checked, input[type=checkbox]:checked').forEach(i => i.click());
      return clickEl(confirm);
    }
    const next = vis('.fc-cta-manage-options') || vis('.fc-cta-do-not-consent');
    if (next) return clickEl(next);
    return false;
  }

  // consentmanager.net (lives in a shadow root): its API rejects every purpose and vendor,
  // including those not shown on the first screen. Buttons are the fallback.
  function consentManager() {
    const wrap = document.getElementById('cmpwrapper');
    const box = (wrap && wrap.shadowRoot || document).querySelector('#cmpbox');
    if (!box) return false;
    const vis = s => { const e = box.querySelector(s); return e && visible(e) ? e : null; };
    const no = vis('.cmpboxbtnno');
    const save = vis('.cmpboxbtnsave');
    const btn = no || save;
    if (!btn || btn.dataset.dcDone) return false;
    if (typeof window.__cmp === 'function') {
      btn.dataset.dcDone = '1';
      window.__cmp('setConsent', 0);
      return true;
    }
    if (no) return clickEl(no);
    box.querySelectorAll('[data-cmp-purpose][role="checkbox"][aria-checked="true"]').forEach(c => c.click());
    return clickEl(save);
  }

  // Gamurs sites draw the banner in a closed shadow root, so its buttons can't be reached: save the refusal the way
  // their own "Reject All" does (never patch page functions for this: Cloudflare's check then loops)
  function gamurs() {
    const host = document.querySelector('div[role="dialog"][aria-label$="privacy choices"]:not([aria-modal])');
    if (!window.gamursPrivacy || !host || host.hidden) return false;
    try {
      const last = JSON.parse(localStorage.getItem('gamurs-privacy-last'));
      const choices = {};
      last.key.split(',').forEach(u => { choices[u] = u === 'sale_share_optout' ? 'granted' : 'denied'; });
      localStorage.setItem('gamurs-privacy-choices', JSON.stringify({ variant: last.variant, uses: last.key, choices, at: Date.now(), gpc: false }));
      host.hidden = true;
      // In opt-out places the tags are already running: reload once so they start refused
      if (last.variant === 'opt_out' && !sessionStorage.getItem('dc-gamurs')) {
        sessionStorage.setItem('dc-gamurs', '1');
        location.reload();
      }
      return true;
    } catch (e) { return false; }
  }

  function run() {
    if (consentManager() || apiReject() || oneTrust() || googleFC() || gamurs()) return;
    for (const s of SELECTORS) {
      let el;
      try { el = document.querySelector(s); } catch (e) { continue; }
      if (el && visible(el) && clickEl(el)) return;
    }
    // Sourcepoint (runs in its own iframe) with only Agree/Settings: open Settings, "Reject All" is there
    const spSettings = document.querySelector('button.sp_choice_type_12');
    if (spSettings && visible(spSettings) && clickEl(spSettings)) return;
    // Banner with only OK/Customize: open Customize, "Accept only essential cookies" is there
    const customize = document.querySelector('.js-customizeGlobalCookies');
    if (customize && visible(customize) && clickEl(customize)) return;
    const buttons = 'button, a[role="button"], [role="button"], input[type="button"], input[type="submit"], a.btn, a';
    for (const el of document.querySelectorAll(buttons)) {
      if (el.dataset.dcDone || !visible(el)) continue;
      const t = label(el);
      if (t && t.length < 40 && REJECT_RE.test(t) && inBanner(el)) { if (clickEl(el)) return; }
    }
  }

  // Throttle, not debounce: pages that mutate constantly would postpone run() forever
  let timer;
  const schedule = () => { if (!timer) timer = setTimeout(() => { timer = 0; run(); }, 300); };
  new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
  run();
  // The observer can't see inside shadow roots, so also poll while the page settles
  const poll = setInterval(run, 1000);
  setTimeout(() => clearInterval(poll), 30000);
})();
