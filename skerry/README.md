# Skerry

An open-source iPhone and iPad player for open video, podcasts and your own files, with YouTube through YouTube's own embedded player. No account, no tracking, no ads, nothing to buy.

If you liked NewPipe or PipePipe on Android and miss that kind of app on iOS, Skerry is meant for you. It is an original app and shares no code, artwork or screens with them. What iOS and the App Store allow also makes it different; [Limits](#limits) says where.

Skerry needs iOS or iPadOS 18. It isn't on the App Store yet, so for now you [build it yourself](#build).

## What works where

Skerry plays open sources itself. YouTube videos play in YouTube's player, so its tier can do less.

| | PeerTube, media.ccc.de, podcasts and RSS, Internet Archive, My Files | YouTube |
|---|---|---|
| Player | Skerry's own | YouTube's embedded player, with YouTube's controls |
| Background audio, lock screen, Picture in Picture, AirPlay | Yes | No. Playback pauses when you leave the player or the app |
| Gestures, comments moving over the video | Yes | No |
| Downloads | When the publisher or the licence allows it | Never |
| Speed, queue, resume, chapters, sleep timer | Yes | Yes |
| Search, trending, comments | Yes, where the service offers them | With your own free YouTube Data API key. Without one, paste or share links |
| Skipping | Trim the start and end of every episode of a show, and mark your own segments | SponsorBlock, if you turn it on |
| Estimated dislikes, DeArrow titles | No | Yes, each if you turn it on |
| Follow channels, groups, feed, playlists, history, filters, blocks, backup | Yes | Yes |

The open sources differ too:

| Source | Search | Trending | Comments | Downloads |
|---|---|---|---|---|
| PeerTube | Videos and channels | Yes | Read only | If the uploader allows them |
| media.ccc.de | Talks | Recent and popular | No | No. Its API doesn't give the licence |
| Podcasts and RSS | Shows, through Apple's directory, or any feed address | No | No | Yes |
| Internet Archive | Video and audio | Popular this week | No | Only items with an open licence |
| My Files | – | – | – | They are already yours |

## Limits

- **YouTube is never played natively.** That means no background play, no audio-only mode, no Picture in Picture and no downloads for YouTube. Videos whose owners don't allow embedding can only be opened on YouTube itself.
- **Without an API key** YouTube gives Skerry a channel's or playlist's 15 newest videos, without their lengths. With a key, Google allows about 100 searches a day.
- **PeerTube means six servers**, chosen in the app's code: Framatube, TILvids, Blender Video, Diode Zone, MakerTube and Spectra Video. Videos that a server marks as sensitive are always hidden.
- **No SoundCloud, Bandcamp, BiliBili or NicoNico**, no signing in, no posting comments, no Chromecast.
- **iOS decides when Skerry may check your feed in the background.** It can be hours apart, and there is no push server.
- **Skip segments, dislike counts and DeArrow titles come from volunteers and estimates.** They can be wrong or missing.

## YouTube ad blocking

Skerry blocks ads in YouTube's embedded player. It is on by default, and you can turn it off in Settings > YouTube.

You should know what that means:

- It breaks YouTube's Terms of Service. YouTube may refuse to play videos in Skerry because of it.
- It takes ad income from the people who make the videos. If you watch someone often, consider supporting them another way.
- It can stop working whenever YouTube changes its player.
- Apple may reject or remove the app because of it. A later App Store version may have to leave it out, or leave YouTube out.

It works on your device, reads nothing about you and sends nothing anywhere. All of it is in one file, [`App/Player/YouTubeAdBlock.swift`](App/Player/YouTubeAdBlock.swift), and a [build flag](#build-flags) removes it.

## Privacy

Skerry has no analytics and no server of its own. SponsorBlock, DeArrow and Return YouTube Dislike are off until you turn them on. [docs/PRIVACY.md](docs/PRIVACY.md) lists every service Skerry contacts, when, and what it receives.

## Moving from NewPipe or PipePipe

1. In the old app, export the database from its backup settings. You get a `.zip` file.
2. Get the file to your iPhone or iPad, for example with a cloud drive.
3. In Skerry, open Settings > Import, export and backup, and choose the file. An `.opml` or `.json` file can also be shared from the Files app to Skerry.

Skerry shows what it found before it saves anything.

| Comes along | Doesn't |
|---|---|
| Subscriptions and channel groups | Settings and sign-ins |
| Local playlists | Bookmarked online playlists |
| Watch history and positions | Downloaded files |
| Search history | SoundCloud, Bandcamp, BiliBili, NicoNico, and PeerTube servers that Skerry doesn't include |

Skerry also reads NewPipe's subscriptions `.json`, Google Takeout's YouTube subscriptions, OPML from podcast apps, and a plain text list of links.

You can leave again just as easily: export subscriptions as OPML or as the file NewPipe and PipePipe import, and everything else as readable JSON.

## Build

You need a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
cd skerry
xcodegen generate
open Skerry.xcodeproj
```

Choose the Skerry scheme and a simulator, and run. To look around without a network, add the launch argument `-SkerryDemo` (Debug builds only).

To run it on your own device, choose your team under Signing & Capabilities and replace the identifier `com.ariorostami.skerry` with your own in `project.yml`, `App/Config.swift` and `App/Services/LinkInbox.swift`. The App Group needs the same change.

The core needs no Mac:

```bash
swift test --package-path Core
# Also ask the real services whether they still answer as expected:
SKERRY_LIVE=1 swift test --package-path Core --filter SkerryLiveTests
```

On Linux, install `libsqlite3-dev` and `zlib1g-dev` first.

### Build flags

| Flag | Effect |
|---|---|
| `SKERRY_NO_AD_BLOCK` | Leaves the YouTube ad blocker out |
| `SKERRY_NO_YOUTUBE` | Leaves YouTube out, with its player, its settings and the ad blocker |

Pass them to `xcodebuild`. In Debug builds keep `DEBUG` in the list:

```bash
xcodebuild build -project Skerry.xcodeproj -scheme Skerry -destination "generic/platform=iOS Simulator" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS="DEBUG SKERRY_NO_YOUTUBE"
```

[docs/DESIGN.md](docs/DESIGN.md) explains how the app is built and the rules it keeps. [CONTRIBUTING.md](CONTRIBUTING.md) says how to help.

## Licence and credits

Skerry is under the [MIT licence](LICENSE). It has no third-party code.

- Uses SponsorBlock and DeArrow data from <https://sponsor.ajay.app/> and <https://dearrow.ajay.app/>, under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The licence is for non-commercial use, which is one reason Skerry has no ads and nothing to buy.
- Estimated dislikes come from [Return YouTube Dislike](https://returnyoutubedislike.com/).
- Podcast search uses Apple's public directory.
- Videos, podcasts and other works belong to their makers, under the licences they chose.

Skerry isn't affiliated with or endorsed by YouTube, Google, Apple, PeerTube, Framasoft, the Chaos Computer Club, the Internet Archive, SponsorBlock, DeArrow, Return YouTube Dislike, NewPipe or PipePipe. Their names belong to their owners and are used only to say what Skerry works with.
