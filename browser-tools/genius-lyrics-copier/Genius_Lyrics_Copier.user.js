// ==UserScript==
// @name         Genius Lyrics Copier
// @version      1.10.0
// @description  Copies clean lyrics from Genius with one click.
// @match        https://genius.com/*
// @grant        GM_setClipboard
// ==/UserScript==

(function() {
    'use strict';

    const BTN = 'copy-lyrics-btn';
    const SVG = 'http://www.w3.org/2000/svg';
    const COPY_ICON = 'M7 1h9a2 2 0 0 1 2 2v11h-2V3H7V1Zm-3 4h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2Zm0 2v10h8V7H4Z';
    const DONE_ICON = 'M7.5 13.6 3.4 9.5 2 10.9l5.5 5.5L18 5.9l-1.4-1.4-9.1 9.1Z';

    // Mirrors Genius's own "Translations" header button (classes copied at runtime, so hashed class names can change).
    function addCopyButton() {
        if (document.getElementById(BTN)) return;
        const header = document.querySelector('[class*="LyricsHeader__Container"]');
        if (!header || !document.querySelector('div[data-lyrics-container="true"]')) return;
        const native = header.querySelector('[class*="DropdownList__LabeledButton"]');
        const cls = part => native?.querySelector(`[class*="DropdownList__${part}"]`)?.className || '';

        const button = document.createElement('button');
        button.id = BTN;
        button.type = 'button';
        button.title = 'Copy clean lyrics to the clipboard';
        if (native) button.className = native.className;
        else button.style.cssText = 'display:inline-flex;align-items:center;gap:.25rem;background:none;border:0;padding:0;font:inherit;color:inherit;cursor:pointer;text-decoration:underline';
        const content = document.createElement('span');
        content.className = cls('ButtonContent');
        const icon = document.createElement('span');
        icon.className = cls('Icon');
        const svg = document.createElementNS(SVG, 'svg');
        svg.setAttribute('viewBox', '0 0 20 20');
        svg.setAttribute('fill', 'currentColor');
        if (!native) { svg.setAttribute('width', '12'); svg.setAttribute('height', '12'); }
        const path = document.createElementNS(SVG, 'path');
        path.setAttribute('d', COPY_ICON);
        svg.append(path);
        icon.append(svg);
        const label = document.createElement('span');
        label.className = cls('Label');
        label.textContent = 'Copy lyrics';
        content.append(icon, label);
        button.append(content);
        button.addEventListener('click', copyLyrics);

        const wrap = document.createElement('div');
        wrap.style.display = 'flex';
        const anchor = native?.closest('[class*="Dropdown__Container"]');
        if (anchor) anchor.after(wrap); else header.append(wrap);
        wrap.append(button);
    }

    function copyLyrics() {
        const lyricsContainers = document.querySelectorAll('div[data-lyrics-container="true"]');
        let allLyricsText = '';

        lyricsContainers.forEach((container) => {
            const containerText = getCleanContainerText(container);
            if (containerText && containerText.length > 5) {
                allLyricsText += containerText;
            }
        });

        allLyricsText = finalCleanupWithSpacing(allLyricsText);

        if (!allLyricsText) return;

        GM_setClipboard(allLyricsText, 'text');

        const button = document.getElementById(BTN);
        const label = button.querySelector('span span:last-child') || button;
        const path = button.querySelector('path');
        label.textContent = 'Copied';
        path.setAttribute('d', DONE_ICON);
        clearTimeout(copyLyrics.timer);
        copyLyrics.timer = setTimeout(() => {
            label.textContent = 'Copy lyrics';
            path.setAttribute('d', COPY_ICON);
        }, 2000);
    }

    function getCleanContainerText(container) {
        const clone = container.cloneNode(true);

        const removeSelectors = [
            '.ReferentFragmentdesktop__ClickTarget-sc-110r0d9-0',
            '.InlineAnnotation__Footnote-sc-1k009w0-0',
            'a[data-id]',
            'button',
            '.ReactCollapse--collapse'
        ];

        removeSelectors.forEach(selector => {
            clone.querySelectorAll(selector).forEach(el => el.remove());
        });

        let html = clone.innerHTML;
        html = html.replace(/<br\s*\/?>/gi, '\n');
        html = html.replace(/<\/div>/gi, '\n</div>');

        let text = html.replace(/<[^>]*>/g, '');
        text = text.replace(/\u2005/g, ' ');

        text = text
            .replace(/&nbsp;/g, ' ')
            .replace(/&amp;/g, '&')
            .split('\n')
            .map(line => line.trim())
            .filter(line => {
                return !line.match(/^\d+\s+Contributors/) &&
                       !line.match(/Read More/) &&
                       !line.match(/You might also like/) &&
                       !line.match(/See Tech N9ne Live/) &&
                       !line.match(/Get tickets as low as/) &&
                       !line.match(/\bLyrics\b/i) &&
                       !line.match(/^\s*$/);
            })
            .join('\n');

        return text + '\n';
    }

    function finalCleanupWithSpacing(text) {
        const lines = text.split('\n');
        const cleanedLines = [];
        let lastLine = '';
        let lastWasVerseEnd = false;

        for (let i = 0; i < lines.length; i++) {
            let currentLine = lines[i].trim();

            if (!currentLine) {
                if (lastLine !== '') {
                    cleanedLines.push('');
                    lastLine = '';
                }
                continue;
            }

            const isSectionHeader = currentLine.match(/^\[(Verse|Chorus|Interlude|Hook|Bridge|Intro|Outro|Pre-Chorus)/i);

            if (isSectionHeader && lastWasVerseEnd) {
                if (cleanedLines.length > 0 && cleanedLines[cleanedLines.length - 1] !== '') {
                    cleanedLines.push('');
                }
            }

            cleanedLines.push(currentLine);

            if (i + 1 < lines.length) {
                const nextLine = lines[i + 1].trim();
                const nextIsSectionHeader = nextLine.match(/^\[(Verse|Chorus|Interlude|Hook|Bridge|Intro|Outro|Pre-Chorus)/i);

                if (nextIsSectionHeader && currentLine && !currentLine.match(/^\[/)) {
                    cleanedLines.push('');
                    lastWasVerseEnd = true;
                } else {
                    lastWasVerseEnd = false;
                }
            }

            lastLine = currentLine;
        }

        while (cleanedLines.length > 0 && cleanedLines[0] === '') {
            cleanedLines.shift();
        }
        while (cleanedLines.length > 0 && cleanedLines[cleanedLines.length - 1] === '') {
            cleanedLines.pop();
        }

        const finalLines = [];
        for (let i = 0; i < cleanedLines.length; i++) {
            const currentLine = cleanedLines[i];
            const isSectionHeader = currentLine.match(/^\[(Verse|Chorus|Interlude|Hook|Bridge|Intro|Outro|Pre-Chorus)/i);

            if (isSectionHeader && i > 0) {
                if (finalLines.length > 0 && finalLines[finalLines.length - 1] !== '') {
                    finalLines.push('');
                }
            }

            finalLines.push(currentLine);

            if (i + 1 < cleanedLines.length) {
                const nextLine = cleanedLines[i + 1];
                const nextIsSectionHeader = nextLine.match(/^\[(Verse|Chorus|Interlude|Hook|Bridge|Intro|Outro|Pre-Chorus)/i);
                const currentIsLocation = currentLine.match(/^(KC|Denmark|Alabama|Chicago|New York|Kansas|California|Turkey)$/i);
                const nextIsLocation = nextLine.match(/^(KC|Denmark|Alabama|Chicago|New York|Kansas|California|Turkey)$/i);

                if (nextIsSectionHeader && !currentIsLocation && !nextIsLocation) {
                    finalLines.push('');
                }
            }
        }

        return finalLines.join('\n').replace(/\u2005/g, ' ');
    }

    // Genius renders and navigates client-side: (re)insert whenever the lyrics header is present.
    let queued = false;
    new MutationObserver(() => {
        if (queued || document.getElementById(BTN)) return;
        queued = true;
        requestAnimationFrame(() => { queued = false; addCopyButton(); });
    }).observe(document.documentElement, { subtree: true, childList: true });
    addCopyButton();
})();