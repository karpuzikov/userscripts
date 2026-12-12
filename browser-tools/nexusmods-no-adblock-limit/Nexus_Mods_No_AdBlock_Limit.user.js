// ==UserScript==
// @name         Nexus Mods - no AdBlock speed limit
// @namespace    local.nexusmods
// @version      1.1.0
// @author       karpuzikov
// @description  Stops the site from marking you as blocking ads (the free-user cap still applies) and presses Slow download on Vortex download pages.
// @match        *://*.nexusmods.com/*
// @run-at       document-start
// @grant        none
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/nexusmods-no-adblock-limit/Nexus_Mods_No_AdBlock_Limit.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/nexusmods-no-adblock-limit/Nexus_Mods_No_AdBlock_Limit.user.js
// ==/UserScript==

(() => {
    'use strict';

    // The page looks for this element, normally added by /Contents/Scripts/rectangle_ad.js
    const bait = document.createElement('div');
    bait.id = 'eSTdHLCPsMFO';
    bait.style.display = 'none';
    document.documentElement.appendChild(bait);

    // "ab" cookie: 0 = not blocking. Valid for 5 minutes, same format as the site writes.
    const mark = () => {
        const expiry = Math.round(Date.now() / 1000) + 300;
        document.cookie = `ab=0|${expiry}; path=/; max-age=300`;
    };
    mark();
    setInterval(mark, 30000);
    addEventListener('click', mark, true); // fresh value right before a download starts

    // Vortex's "Download manually" opens ?file_id=…&nmm=1: press Slow download there, once.
    if (new URLSearchParams(location.search).get('nmm') !== '1') return;
    const timer = setInterval(() => {
        const root = document.querySelector('mod-file-download')?.shadowRoot;
        // A <button> only: logged out, "Slow download" is a link to the sign-in page.
        const button = [...(root?.querySelectorAll('button') ?? [])]
            .find((b) => b.textContent.trim() === 'Slow download');
        if (!button) return;
        clearInterval(timer);
        button.click();
    }, 500);
})();
