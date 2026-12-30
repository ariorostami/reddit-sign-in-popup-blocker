# Reddit Sign-In Popup Blocker

Browse public Reddit posts and comments while signed out. The extension removes Reddit’s blocking sign-in popup and restores scrolling.

## Install

**[Chrome Web Store](https://chromewebstore.google.com/detail/reddit-sign-in-popup-bloc/kmklmilfkklkfomkkghabbfblcmmbfij)** · **[Firefox Add-ons](https://addons.mozilla.org/firefox/addon/reddit-sign-in-popup-blocker/)** · **[App Store (iPhone and iPad)](https://apps.apple.com/us/app/popup-blocker-for-reddit/id6852969486)**

Prefer a userscript? Install it from **[Greasy Fork](https://greasyfork.org/en/scripts/608595-reddit-sign-in-popup-blocker)** with a manager such as Tampermonkey. Use either the extension or the script, not both.

## Why This Exists

Reddit sometimes interrupts logged-out browsing with a full-page sign-in prompt, even on public content. This extension solves that small but annoying problem for people who just want to read public pages without creating an account.

## Highlights

- Works on Chrome, Chromium browsers, Firefox, and Safari on iPhone and iPad.
- Runs only on Reddit pages.
- Uses minimal extension permissions.
- Collects no user data.
- Includes automated DOM tests.
- Ships with reproducible Chrome, Firefox, and Safari builds.

## Privacy

The extension has no analytics, telemetry, tracking, ads, backend service, remote code, or external API calls. Everything runs locally in the browser.

See [PRIVACY.md](PRIVACY.md).

## Install From Source

```bash
npm install
npm run build
```

Chrome:

1. Open `chrome://extensions`.
2. Enable Developer mode.
3. Click "Load unpacked".
4. Select `dist/chrome`.

Firefox:

1. Open `about:debugging#/runtime/this-firefox`.
2. Click "Load Temporary Add-on".
3. Select `dist/firefox/manifest.json`.

## Development

```bash
npm test
npm run build
```

Release packages are generated in `release/`.

## Notes

This extension is intended only for otherwise publicly accessible Reddit pages. It removes login modals and blurs covering page content that has already loaded, and removes scroll locks. It does not access private communities or accounts, change network requests, or automate Reddit activity.

This project is not affiliated with, endorsed by, or sponsored by Reddit, Inc. Reddit is a trademark of its respective owner.

## License

MIT. See [LICENSE](LICENSE).
