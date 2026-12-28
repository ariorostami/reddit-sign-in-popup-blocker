# Changelog

## 1.3.2 - Unreleased

- Hides the "Sign in with Google" box that appears in the corner of Reddit pages. In Chrome, the browser can draw this box itself, and extensions like this one cannot hide it.
- iPhone and iPad: the app now shows how to turn the extension on and allow it on reddit.com, with a button that opens the right Settings page (iOS 26.2 and later).

## 1.3.1 - 2026-12-27

- Removes more of the login modals and blurs that cover page content on desktop, and the scroll lock they leave behind.
- Added a Safari build target for macOS, iPhone, and iPad (Safari 15.4+).

## 1.2.0 - 2026-12-02

- Synced the source with the version published on Firefox Add-ons.
- Added Firefox for Android 142+ support.
- Removes Reddit's mobile sign-in sheet and its backdrop, and restores scrolling.
- Removes blurs covering content Reddit has already sent; spoilers and unrelated dialogs are preserved.

## 1.0.3 - 2026-08-20

- Limited the Firefox submission target to desktop Firefox while Android behavior awaits device testing.

## 1.0.2 - 2026-08-20

- Added Firefox AMO no-data-collection manifest declaration.
- Declared Firefox for Android compatibility in the Firefox manifest.

## 1.0.1 - 2026-08-20

- Renamed the extension to Reddit Sign-In Popup Blocker for clearer store searchability.
- Updated build artifact names and store publishing guidance.

## 1.0.0 - 2026-08-19

- Initial Chrome and Firefox extension release.
- Removes Reddit's logged-out blocking sign-in upsell on public pages.
- Restores normal scrolling when Reddit applies `rpl-scroll-lock`.
- Adds DOM-level tests, reproducible builds, release ZIPs, and store-readiness documentation.
