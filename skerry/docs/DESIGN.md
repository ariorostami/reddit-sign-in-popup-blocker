# Skerry design

Skerry is an original, open-source iPhone and iPad player for open video, podcasts and your own files, with YouTube available through YouTube's own embedded player. It gives people who like PipePipe on Android the same kind of app on iOS: no account, no tracking, a local library, strong filters, and a player with real controls. It shares no code, name, artwork or screen layouts with PipePipe or NewPipe.

## The constraint that shapes everything

The app must be accepted by App Review. Guideline 5.2.3 forbids saving media from third-party sources (it names YouTube) without authorization, and YouTube's terms forbid ad removal, background play, audio-only play, downloads and drawing over the player. Skerry keeps to all of these except ad removal (rule 1). So there are two tiers:

| | Native tier: PeerTube, media.ccc.de, podcasts/RSS, Internet Archive, My Files | YouTube tier |
|---|---|---|
| Playback | Skerry's own AVPlayer screen | Official IFrame player, unobscured, with its own controls. Ads blocked unless the user switches that off |
| Background audio, lock screen, PiP, AirPlay | Yes | No. Paused when the app leaves the screen |
| Gestures, bullet comments over video | Yes | No. Controls and comments sit below the player |
| Downloads | When the publisher or licence permits | Never |
| Speed, resume, queue, chapters, sleep timer | Yes | Yes, through the public player API |
| SponsorBlock, estimated dislikes, DeArrow titles | n/a | Opt-in, each with its own consent line |
| Search, trending, comments | Yes | With the user's own YouTube Data API key; otherwise paste or share links |
| Subscriptions, groups, feed, playlists, history, filters, backup | Yes | Yes |

Rules that follow, and that code must keep:
1. No YouTube stream URL is ever requested, extracted or played natively. No visibility spoofing, no hidden controls.
   The one script run inside YouTube's player is the ad blocker (`App/Player/YouTubeAdBlock.swift`). The owner decided on 2 January 2027 to include it, knowing that it breaks YouTube's terms and that Apple may reject or remove the app for it. It is a visible setting, on by default, and is stated in the README, the App Store text and the review notes. `SKERRY_NO_AD_BLOCK` leaves it out of a build.
2. A `DownloadOption` is created only with a recorded permission.
3. Nothing is hidden or remotely switchable (guideline 2.5.19). `SKERRY_NO_YOUTUBE` is a compile-time flag that removes the YouTube tier if review ever demands it.
4. Sensitive items are always filtered. Report and block are on every item, channel and comment (guideline 1.2).
5. Third-party lookups (SponsorBlock, Return YouTube Dislike, DeArrow) are off until the user turns them on. SponsorBlock and DeArrow use hash prefixes, so the service never sees which video was opened.
6. YouTube is first used only after agreeing to its terms in the app.
7. PeerTube is limited to a reviewed list of instances compiled into the app.
8. No ads, purchases or tips: SponsorBlock data is licensed for non-commercial use.

## Extras PipePipe does not have
Trim the start/end of every episode of a show, mark your own skip segments on any native-tier item, an open JSON backup format, resume inside playlists, system PiP.

## Structure
- `Core/`: Swift package, no UIKit, tested on Linux and macOS. No third-party dependencies.
  - `SkerryModel` shared types and the `MediaSource` protocol
  - `SkerrySources` PeerTube, CCC, podcasts, Archive, YouTube, plus SponsorBlock/dislike/DeArrow clients
  - `SkerryStore` SQLite library: subscriptions, groups, feed, playlists, history, positions, filters, downloads
  - `SkerryTransfer` import/export: NewPipe/PipePipe JSON and backup zip, Takeout CSV, OPML, Skerry backup
  - `SkerryLogic` filters, queue, skip engine, subtitles, timed-comment layout, sleep timer, sorting
- `App/`: SwiftUI app, iOS 18+, Swift 6, `@Observable` models on the main actor
- `Share/`: share extension that puts a link in the app's inbox
- `project.yml`: XcodeGen project

## Look
The name is a small rocky island, and the look follows: slate water, pale foam, one lichen-yellow accent.
- Colours: Deep `#0E1B22`, Slate `#1B2D36`, Foam `#EEF3F1`, Paper `#FBFCFA`, Lichen `#D9A514` (light mode text-safe variant `#8A6500`), Tide `#2F7F86` for secondary marks, Kelp `#B4473A` for destructive/live. A true-black option for OLED.
- Type: system text styles with full Dynamic Type; `.rounded` is not used. Titles use the system serif (New York) in semibold, for a quiet, bookish feel that no video app has; everything else is SF.
- Signature: the **waterline**, a 3 pt progress line along the bottom edge of artwork and of the mini player, lichen where watched. Skip segments and chapters sit on the same line.
- Artwork corners 10 pt. No card boxes around list rows; whitespace and hairlines separate them.
- Tabs: Home (feed), Explore, Library, Settings, with the mini player docked above the tab bar. Home opens on the subscriptions feed with group chips.

## Testing
Core is test-first with own fixtures. CI runs Core tests on Linux, app build plus unit and UI tests on iPhone and iPad simulators with fixture data (`-SkerryDemo`), and a separate job checks the live services' response shapes.
