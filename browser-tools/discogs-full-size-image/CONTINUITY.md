# Discogs - Full Size Image - Continuity

## Product and state
- Userscript `Discogs_Full_Size_Image.user.js`, version 0.3.0 - Under construction ⚠️.
- Repo `karpuzikov/userscripts`, branch `main`, folder `browser-tools/discogs-full-size-image/`.

## How it works
- Discogs images are signed imgproxy URLs (`i.discogs.com/{sig}/rs:fit/g:sm/q:90/h:595/w:600/{base64 s3 path}.jpeg`). Editing size options returns 403 (verified 2026-12-08), so sizes cannot be forged.
- The script harvests every `i.discogs.com` URL the site publishes (page HTML, inline scripts incl. `/`-escaped JSON, fetch/XHR responses; last resort re-fetches the current page with cookies), keys them by the base64 source path, and keeps the largest `w*h` (no size option = original).
- For each displayed `img` whose source has a larger known URL, a small "Full size" link appears in the image's bottom-right corner on hover (opens in new tab). No link when the displayed image is already the largest.
- Public API (`api.discogs.com/releases/{id}`) now requires auth for images; an API-token fallback is a possible next step if page data lacks full-size URLs.

## 0.2.0 (2026-12-08)
- Verified in Chrome on release 39040307: page data (`dsdata`, Apollo `Image.fullsize`) only holds signed URLs up to 600px, though it lists the original as 2268x2250. So 0.1.0's link opened the same 600px image. Page-data harvesting was dropped.
- Public API now returns 401 without auth for any release. 0.2.0 calls `api.discogs.com/{releases|masters}/{id}` via GM_xmlhttpRequest with the user's personal token (stored with GM_setValue; set via the Tampermonkey menu or by clicking "Full size" when no token is set). Results are cached per page in sessionStorage.
- Unknown: whether the API `uri` is larger than 600px. If it is not, full size is unreachable without Discogs signing a larger URL.

## 0.3.0 (2026-12-08)
- User reported no visible link in 0.2.0: hover-only overlay (opacity 0) on PICTURE, also added to every thumbnail. Replaced with native UI:
  - Release/master page: inline ` · Full size` appended to the cover's native "More images" caption (`[class*=more_] [class*=moreImages_]`); click opens the largest API image (or asks for the token).
  - Gallery (`/image/...`): "Full size" button inserted before "Edit Images", cloning its classes and the icon class (`[class*=nav_] > a[class*=button_]`); opens the largest API version of the biggest visible image.
- Verified in Chrome via injection with stubbed GM functions (no token): both render in Discogs style, gallery button click triggers token prompt path. Real API response with token: NOT RUN.

## Tests
- URL regex/parse unit check in Node: PASS.
- 0.1.0 on discogs.com in Chrome: link present on hover, but only 600px available. 0.2.0 with token: NOT RUN (token is the user's).
- Real page test on discogs.com (Tampermonkey, release 39040307 and its `/image/` gallery): NOT RUN — Claude in Chrome was not connected and the built-in browser is blocked by Cloudflare.
- Visual/hover acceptance: NOT RUN.

## Next steps
- User installs and checks release 39040307: does "Full size" appear on the cover and open a larger image? If not, inspect which embedded JSON key holds the full-size URL and adjust.
