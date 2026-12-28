# Store Publishing Guide

## Store Name

Reddit Sign-In Popup Blocker

## Short Description

Removes Reddit's blocking sign-in popup while browsing logged out.

## Long Description

Reddit Sign-In Popup Blocker removes Reddit's client-side blocking sign-in popup from otherwise publicly accessible Reddit pages and restores normal scrolling when the dialog locks the page.

The extension runs only on `reddit.com` pages. It uses a small content script and CSS file to hide and remove the specific logged-out blocking sign-in popup, including known selectors such as `#desktop-dynamic-upsell-dialog` and `rpl-dialog-sheet#desktop-dynamic-upsell`.

It also works on posts Reddit labels as mature, such as news about conflicts, by removing the login prompt and blur over content Reddit has already sent to the page.

It does not sign you in or give access to private communities or account-only features, or get around bans, rate limits, or Reddit API access controls. It only changes the local presentation of public pages in the browser.

The project is open source, contains no remote code, does not minify or obfuscate source files, and collects no user data.

This project is not affiliated with, endorsed by, or sponsored by Reddit, Inc. Reddit is a trademark of its respective owner.

## Single-Purpose Statement

Remove the login modals, blurs and scroll locks that Reddit places over page content for signed-out visitors.

## Privacy Answers

No user data is collected, transmitted, sold, or shared.

The extension has:

- No analytics
- No telemetry
- No tracking
- No advertising
- No user accounts
- No backend service
- No external API calls
- No remote code

## Permissions Explanation

The extension needs access to `https://www.reddit.com/*` and `https://reddit.com/*` so its content script and CSS can run on Reddit pages, detect the logged-out blocking sign-in popup, remove it, and restore scrolling.

It does not request `tabs`, `storage`, `cookies`, `webRequest`, `history`, or other broad extension API permissions.

## Chrome Web Store Reviewer Notes

This extension consists of:

- `src/content.css`: hides the known blocking upsell early to reduce flashing.
- `src/blocker.js`: removes narrowly targeted upsell DOM nodes, removes `body.rpl-scroll-lock`, and observes future DOM inserts.
- `src/content.js`: installs the content script once per page.

It removes the login modals and blurs covering page content, and the scroll locks they leave behind. This only affects content Reddit has already sent to the browser.

The code does not modify network requests, does not read credentials, does not collect user data, and does not attempt to access private Reddit content.

Submit:

```text
release/reddit-sign-in-popup-blocker-chrome.zip
```

## Firefox AMO Notes

The Firefox manifest includes the stable Gecko ID:

```text
reddit-sign-in-popup-blocker@ariorostami.github.io
```

AMO reviewer summary:

- Removes Reddit's login modals and blurs covering page content, and scroll locks. This includes any post Reddit labels as mature (NSFW), such as news about conflicts
- No remote code
- No analytics
- No network requests
- No obfuscation or minification
- Content script and CSS only
- Local DOM modifications on `reddit.com`
- No broad extension permissions

Submit:

```text
release/reddit-sign-in-popup-blocker-firefox.zip
```

## Safari / App Store

Submit:

```text
release/reddit-sign-in-popup-blocker-safari.zip
```

Apple packages the ZIP into an app in the browser; no Mac is needed:
https://developer.apple.com/documentation/safariservices/packaging-and-distributing-safari-web-extensions-with-app-store-connect

1. App Store Connect > Apps > + > New App. Platforms: iOS and macOS. Use the values below.
2. Users and Access > Xcode Cloud > Safari Web Extension Packager > Upload the ZIP.
3. Install the build through TestFlight and turn it on:
   - iPhone/iPad: close Safari in the app switcher first. Then Settings > Apps > Safari > Extensions > Reddit Sign-In Popup Blocker > Allow Extension, then reddit.com > Allow.
   - Mac: Safari > Settings > Extensions, tick it, then allow it on reddit.com.
   - If the popup still appears on iPhone or iPad, close Safari and check that Settings still says "Allow" for reddit.com. Safari can put it back to "Ask" if it was open during setup.
4. Signed out, open a public Reddit post on each device. The popup should not appear and the page should scroll.
5. Add the screenshots, complete the age rating, attach the build, and submit.

If the packager is missing or its export fails, use a Mac with Xcode. This also sets the version, category, and encryption answer:

```bash
safari/package.sh
```

Then open the project in `build/`, choose your team under Signing & Capabilities for all four targets, and use Product > Archive > Distribute App once for iOS and once for macOS.

Screenshots (PNG or JPEG, no transparency):

- iPhone: at least one, straight from an iPhone with Dynamic Island. Best: a public Reddit post scrolled partway while signed out; then the extension's Settings screen.
- iPad: required, 2064 x 2752. The Settings screen captured by the Safari workflow is this size.
- Mac: at least one at 1280 x 800, 1440 x 900, 2560 x 1600, or 2880 x 1800. Best: the same post in Safari.

The Safari workflow (`.github/workflows/safari.yml`) builds the Mac and iPhone/iPad apps and tests the popup removal in Safari. It uses a local page with Reddit's popup markup, so step 4 is still needed.

App record:

- Name: `Popup Blocker for Reddit` (App Store names are limited to 30 characters)
- Subtitle: `Read posts while signed out`
- Bundle ID: `com.ariorostami.redditpopupblocker`
- SKU: `reddit-popup-blocker`
- Category: Utilities
- Price: Free
- Privacy policy URL: https://github.com/ariorostami/reddit-sign-in-popup-blocker/blob/main/PRIVACY.md
- Support URL: https://github.com/ariorostami/reddit-sign-in-popup-blocker/issues
- App Privacy: Data Not Collected
- Keywords: `safari,extension,sign in,login,popup,scroll,signed out,browse`

App Review notes:

> This is a Safari web extension. Enable it in Safari's extension settings and allow it on reddit.com. On iPhone and iPad, please close Safari before doing this: if it is open during setup, iOS can return the reddit.com permission to "Ask", and the extension then does not run until it is set to "Allow" again. Then open a public Reddit post while signed out: the extension removes the login modals and blurs covering page content, and removes scroll locks. This includes posts Reddit labels as mature (NSFW), so people can read things like news about conflicts (for example, r/UkraineConflict) without logging in. It applies to any post with that label: the extension removes the login prompt and the blur over media. The extension contains and supplies no content of its own; it only changes how content Reddit has already sent to the browser is displayed. It makes no network requests, collects no data, and does not access private communities or accounts. It is not affiliated with Reddit, Inc.

Complete the age rating questionnaire, taking into account that posts Reddit labels as mature are shown without the blur.
