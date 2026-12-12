// ==UserScript==
// @name         YouTube - Black Level Control
// @namespace    youtube-black-level
// @version      1.4.0
// @description  Adds Black level and Deband items to the YouTube player settings menu: fix washed-out blacks (remembered per video, channel default) and smooth colour banding (remembered per video, channel default).
// @match        https://www.youtube.com/*
// @updateURL    https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/youtube-black-level/YouTube_Black_Level.user.js
// @downloadURL  https://raw.githubusercontent.com/karpuzikov/userscripts/main/browser-tools/youtube-black-level/YouTube_Black_Level.user.js
// @run-at       document-idle
// @grant        GM_getValue
// @grant        GM_setValue
// @sandbox      JavaScript
// ==/UserScript==

(() => {
    'use strict';
    const ITEM = 'ybl-item', KEY = 'ybl:', MAX = 20;
    const SVG = 'http://www.w3.org/2000/svg';
    const style = document.createElement('style');
    document.head.append(style);
    const ui = document.createElement('style');
    ui.textContent = `#ybl-item .ybl-ctl{display:inline-flex;align-items:center;gap:2px;vertical-align:middle}
#ybl-item .ybl-btn{width:24px;height:24px;padding:0;border:0;border-radius:50%;background:none;color:inherit;font:inherit;font-size:18px;line-height:24px;cursor:pointer}
#ybl-item .ybl-btn:hover{background:rgba(255,255,255,.1)}
#ybl-item .ybl-btn:disabled{opacity:.3;cursor:default;background:none}
#ybl-item .ybl-val{min-width:3.2em;text-align:center}`;
    document.head.append(ui);
    // Tampermonkey storage survives clearing the browser cache and site data; localStorage is the fallback.
    const store = typeof GM_getValue === 'function'
        ? { get: k => GM_getValue(k, null), set: (k, v) => GM_setValue(k, v) }
        : { get: k => localStorage.getItem(k), set: (k, v) => localStorage.setItem(k, v) };
    let level = 0, current = { v: '', c: '' };

    const player = () => document.getElementById('movie_player');
    const text = () => level ? `${level}%` : 'Off';
    const clamp = n => Math.min(MAX, Math.max(0, n | 0));

    // Maps input black level b to 0 while keeping white at 1: y = (x - b) / (1 - b).
    // brightness(k) then contrast(c) reproduces that line with no intermediate clipping.
    function apply() {
        if (level) {
            const b = level / 100, s = 1 / (1 - b), c = 1 + 2 * s * b, k = s / c;
            style.textContent = `.html5-video-player video.html5-main-video,#ybl-deband{filter:brightness(${k.toFixed(4)}) contrast(${c.toFixed(4)})!important}`;
        } else style.textContent = '';
        const item = document.getElementById(ITEM);
        if (item) {
            item.querySelector('.ybl-val').textContent = text();
            item.querySelector('.ybl-dec').disabled = level <= 0;
            item.querySelector('.ybl-inc').disabled = level >= MAX;
            item.setAttribute('aria-label', `Black level ${text()}`);
        }
    }

    function ids() {
        const p = player();
        return {
            v: p?.getVideoData?.()?.video_id || '',
            c: p?.getPlayerResponse?.()?.videoDetails?.channelId || '',
        };
    }

    function load() {
        const next = ids();
        if (!next.v || (next.v === current.v && next.c === current.c)) return;
        current = next;
        const get = k => store.get(KEY + k);
        const saved = get(`v:${next.v}`) ?? (next.c ? get(`c:${next.c}`) : null);
        level = clamp(parseInt(saved, 10) || 0);
        apply();
        const db = get(`dv:${next.v}`) ?? (next.c ? get(`dc:${next.c}`) : null);
        showDeband(String(db) === '1');
    }

    function set(n) {
        load();
        level = clamp(n);
        if (current.v) store.set(`${KEY}v:${current.v}`, level);
        if (current.c) store.set(`${KEY}c:${current.c}`, level);
        apply();
    }

    function el(tag, cls, txt) {
        const e = document.createElement(tag);
        if (cls) e.className = cls;
        if (txt) e.textContent = txt;
        return e;
    }

    // ---- Deband: each video frame goes through a WebGL pass (mpv-style deband + dither) drawn on a canvas
    // placed exactly over the video. The black-level filter above also applies to the canvas, after debanding.
    const DEBAND = 'ybl-deband', DITEM = 'ybl-deband-item';
    let deband = false;
    let gl = null, canvas = null, uPx = null, uSeed = null, raf = 0, dirty = true, hooked = null;
    const VERT = 'attribute vec2 pos;varying vec2 uv;void main(){uv=vec2(pos.x*.5+.5,.5-pos.y*.5);gl_Position=vec4(pos,0.,1.);}';
    // 3 iterations of 4 random samples within 16 px; a sample average replaces the pixel only where it differs by
    // less than ~1 code value (real detail is kept), then +-0.75 code value of dither hides the remaining steps.
    const FRAG = `precision highp float;
uniform sampler2D tex;uniform vec2 px;uniform float seed;varying vec2 uv;
float rnd(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233))+seed)*43758.5453);}
void main(){
  vec3 c=texture2D(tex,uv).rgb;
  for(int i=1;i<=3;i++){
    float fi=float(i);
    float d=16.0*fi/3.0*rnd(gl_FragCoord.xy+fi*17.0);
    float a=6.2831853*rnd(gl_FragCoord.yx+fi*29.0);
    vec2 o=vec2(cos(a),sin(a))*d*px;
    vec3 avg=(texture2D(tex,uv+o).rgb+texture2D(tex,uv-o).rgb+texture2D(tex,uv+vec2(-o.y,o.x)).rgb+texture2D(tex,uv+vec2(o.y,-o.x)).rgb)*.25;
    c=mix(avg,c,step(vec3(.0045/fi),abs(c-avg)));
  }
  c+=(rnd(gl_FragCoord.xy+.71)-.5)*(1.5/255.);
  gl_FragColor=vec4(c,1.);
}`;

    function initGL() {
        canvas = document.createElement('canvas');
        canvas.id = DEBAND;
        canvas.style.cssText = 'position:absolute;pointer-events:none';
        gl = canvas.getContext('webgl', { alpha: false, antialias: false, depth: false, stencil: false, desynchronized: true, powerPreference: 'high-performance' });
        if (!gl) throw new Error('WebGL is not available');
        const shader = (type, src) => {
            const sh = gl.createShader(type);
            gl.shaderSource(sh, src);
            gl.compileShader(sh);
            if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(sh));
            return sh;
        };
        const prog = gl.createProgram();
        gl.attachShader(prog, shader(gl.VERTEX_SHADER, VERT));
        gl.attachShader(prog, shader(gl.FRAGMENT_SHADER, FRAG));
        gl.linkProgram(prog);
        gl.useProgram(prog);
        gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
        gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
        const pos = gl.getAttribLocation(prog, 'pos');
        gl.enableVertexAttribArray(pos);
        gl.vertexAttribPointer(pos, 2, gl.FLOAT, false, 0, 0);
        gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
        for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
            [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
        uPx = gl.getUniformLocation(prog, 'px');
        uSeed = gl.getUniformLocation(prog, 'seed');
        canvas.addEventListener('webglcontextlost', e => {
            e.preventDefault();
            stopDeband();
            if (deband) setTimeout(startDeband, 1000);
        });
    }

    function frame() {
        raf = requestAnimationFrame(frame);
        const v = player()?.querySelector('video.html5-main-video');
        if (!v || v.readyState < 2 || !v.videoWidth) {
            if (canvas) canvas.style.display = 'none';
            return;
        }
        if (canvas.previousElementSibling !== v) v.after(canvas);
        const st = canvas.style, box = [v.offsetLeft, v.offsetTop, v.offsetWidth, v.offsetHeight].map(n => `${n}px`);
        if (st.left !== box[0] || st.top !== box[1] || st.width !== box[2] || st.height !== box[3]) {
            [st.left, st.top, st.width, st.height] = box;
        }
        st.display = '';
        if (canvas.width !== v.videoWidth || canvas.height !== v.videoHeight) {
            canvas.width = v.videoWidth;
            canvas.height = v.videoHeight;
            gl.viewport(0, 0, canvas.width, canvas.height);
            dirty = true;
        }
        if (hooked !== v && v.requestVideoFrameCallback) {
            hooked = v;
            const onFrame = () => { dirty = true; if (gl && hooked === v) v.requestVideoFrameCallback(onFrame); };
            v.requestVideoFrameCallback(onFrame);
        }
        if (!dirty && (v.requestVideoFrameCallback || v.paused)) return;
        dirty = false;
        try {
            gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, v);
        } catch (e) {
            console.warn('[Black Level Control] Deband disabled:', e);
            stopDeband();
            const item = document.getElementById(DITEM);
            if (item) item.title = `Deband unavailable: ${e.message}`;
            return;
        }
        gl.uniform2f(uPx, 1 / v.videoWidth, 1 / v.videoHeight);
        gl.uniform1f(uSeed, Math.random() * 100);
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    }

    function startDeband() {
        if (gl) return;
        try {
            initGL();
        } catch (e) {
            console.warn('[Black Level Control] Deband unavailable:', e);
            canvas = gl = null;
            return;
        }
        dirty = true;
        raf = requestAnimationFrame(frame);
    }

    function stopDeband() {
        cancelAnimationFrame(raf);
        canvas?.remove();
        gl?.getExtension('WEBGL_lose_context')?.loseContext();
        gl = canvas = hooked = null;
    }

    function showDeband(on) {
        if (on !== deband) {
            deband = on;
            if (on) startDeband(); else stopDeband();
        }
        document.getElementById(DITEM)?.setAttribute('aria-checked', String(on));
    }

    // Remembered per video; the channel keeps the last choice as its default.
    function setDeband(on) {
        load();
        if (current.v) store.set(`${KEY}dv:${current.v}`, on ? 1 : 0);
        if (current.c) store.set(`${KEY}dc:${current.c}`, on ? 1 : 0);
        showDeband(on);
    }

    function debandItem() {
        const item = el('div', 'ytp-menuitem');
        item.id = DITEM;
        item.setAttribute('role', 'menuitemcheckbox');
        item.setAttribute('aria-checked', String(deband));
        item.setAttribute('aria-label', 'Deband');
        item.tabIndex = 0;
        item.title = 'Smooth colour banding in gradients (uses the GPU)';
        const icon = el('div', 'ytp-menuitem-icon');
        const svg = document.createElementNS(SVG, 'svg');
        svg.setAttribute('height', '24');
        svg.setAttribute('width', '24');
        svg.setAttribute('viewBox', '0 0 24 24');
        const path = document.createElementNS(SVG, 'path');
        // Square filled with bars that thin out: a stepped gradient.
        path.setAttribute('d', 'M3 3h18v18H3V3Zm2 2v14h5V5H5Zm7 0v14h3V5h-3Zm5 0v14h2V5h-2Z');
        path.setAttribute('fill', 'white');
        svg.append(path);
        icon.append(svg);
        const content = el('div', 'ytp-menuitem-content');
        content.append(el('div', 'ytp-menuitem-toggle-checkbox'));
        item.append(icon, el('div', 'ytp-menuitem-label', 'Deband'), content);
        item.addEventListener('click', e => { e.stopPropagation(); setDeband(!deband); });
        item.addEventListener('keydown', e => {
            if (e.key !== 'Enter' && e.key !== ' ') return;
            e.preventDefault();
            e.stopPropagation();
            setDeband(!deband);
        });
        return item;
    }

    function ensureItem() {
        const menu = document.querySelector('#movie_player .ytp-settings-menu .ytp-panel-menu');
        if (!menu || menu.querySelector(`#${ITEM}`)) return;
        const item = el('div', 'ytp-menuitem');
        item.id = ITEM;
        item.setAttribute('role', 'menuitem');
        item.tabIndex = 0;
        const icon = el('div', 'ytp-menuitem-icon');
        const svg = document.createElementNS(SVG, 'svg');
        svg.setAttribute('height', '24');
        svg.setAttribute('width', '24');
        svg.setAttribute('viewBox', '0 0 24 24');
        const path = document.createElementNS(SVG, 'path');
        path.setAttribute('d', 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18Zm0 2v14a7 7 0 0 1 0-14Z');
        path.setAttribute('fill', 'white');
        svg.append(path);
        icon.append(svg);
        const content = el('div', 'ytp-menuitem-content');
        const button = (cls, label, d) => {
            const b = el('button', `ybl-btn ${cls}`, label === 'Decrease' ? '−' : '+');
            b.type = 'button';
            b.tabIndex = -1;
            b.setAttribute('aria-label', `${label} black level`);
            b.addEventListener('click', () => set(level + d));
            return b;
        };
        // Keep the content a native table cell (YouTube's menu is a table) so it stays vertically centred.
        const ctl = el('span', 'ybl-ctl');
        ctl.append(button('ybl-dec', 'Decrease', -1), el('span', 'ybl-val', text()), button('ybl-inc', 'Increase', 1));
        content.append(ctl);
        item.append(icon, el('div', 'ytp-menuitem-label', 'Black level'), content);
        item.title = 'Scroll / ←→: ±1%';
        item.addEventListener('click', e => e.stopPropagation());
        item.addEventListener('wheel', e => {
            e.preventDefault();
            e.stopPropagation();
            set(level + (e.deltaY < 0 ? 1 : -1));
        }, { passive: false });
        item.addEventListener('keydown', e => {
            const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
            if (!d) return;
            e.preventDefault();
            e.stopPropagation();
            set(level + d);
        });
        menu.append(item, debandItem());
        apply();
    }

    // Insert before YouTube measures and opens the settings menu, and again whenever
    // YouTube rebuilds the main panel (e.g. after returning from a submenu).
    const watched = new WeakSet();
    document.addEventListener('click', e => {
        if (!e.target.closest?.('.ytp-settings-button')) return;
        load();
        ensureItem();
        const popup = document.querySelector('#movie_player .ytp-settings-menu');
        if (popup && !watched.has(popup)) {
            watched.add(popup);
            new MutationObserver(ensureItem).observe(popup, { childList: true, subtree: true });
        }
    }, true);
    document.addEventListener('loadeddata', e => {
        if (e.target.matches?.('video.html5-main-video')) load();
    }, true);
    for (const ev of ['yt-navigate-finish', 'yt-player-updated']) document.addEventListener(ev, () => setTimeout(load, 0));
    load();
})();
