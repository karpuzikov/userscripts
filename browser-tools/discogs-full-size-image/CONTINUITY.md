# Discogs - Full Size Image - Continuity

## Product and state
- Userscript `Discogs_Full_Size_Image.user.js`, version 0.1.0 - Under construction ⚠️.
- Repo `karpuzikov/userscripts`, branch `main`, folder `browser-tools/discogs-full-size-image/`.

## How it works
- Discogs images are signed imgproxy URLs (`i.discogs.com/{sig}/rs:fit/g:sm/q:90/h:595/w:600/{base64 s3 path}.jpeg`). Editing size options returns 403 (verified 2026-12-08), so sizes cannot be forged.
- The script harvests every `i.discogs.com` URL the site publishes (page HTML, inline scripts incl. `/`-escaped JSON, fetch/XHR responses; last resort re-fetches the current page with cookies), keys them by the base64 source path, and keeps the largest `w*h` (no size option = original).
- For each displayed `img` whose source has a larger known URL, a small "Full size" link appears in the image's bottom-right corner on hover (opens in new tab). No link when the displayed image is already the largest.
- Public API (`api.discogs.com/releases/{id}`) now requires auth for images; an API-token fallback is a possible next step if page data lacks full-size URLs.

## Tests
- URL regex/parse unit check in Node: PASS.
- Real page test on discogs.com (Tampermonkey, release 39040307 and its `/image/` gallery): NOT RUN — Claude in Chrome was not connected and the built-in browser is blocked by Cloudflare.
- Visual/hover acceptance: NOT RUN.

## Next steps
- User installs and checks release 39040307: does "Full size" appear on the cover and open a larger image? If not, inspect which embedded JSON key holds the full-size URL and adjust.
