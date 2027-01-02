# Skerry privacy policy

Effective 2 January 2027

Skerry has no accounts, no analytics, no ads and no server of its own. We, the developers, receive nothing about you or what you play. Your library stays on your device.

To show and play things, Skerry talks directly to the services listed below. Each of them sees your device's IP address, as any website does, and what you ask it for. Their own privacy policies apply to that.

## What stays on your device

- **Your library:** channels you follow, groups, playlists, history, search history, playback positions, the queue, blocks, filters and your own skip segments.
- **Your settings**, and links you share to Skerry from other apps until Skerry opens them.
- **Your files:** downloads, and copies of the files you add to My Files.
- **Backups and exports** that you make. Skerry keeps them on the device and never uploads them. An export goes only where you send it.
- **In the iOS Keychain:** your YouTube Data API key, if you enter one, and a random SponsorBlock ID, if you vote or submit there. Both are left out of Skerry's backups and never synced to other devices.

If you back up your device to iCloud or a computer, iOS includes Skerry's library, settings and My Files in that backup. Downloads are left out because you can download them again.

## Services Skerry contacts

| Service | When | What it receives |
|---|---|---|
| **PeerTube servers** on Skerry's reviewed list: framatube.org, tilvids.com, video.blender.org, diode.zone, makertube.net, spectra.video, and the storage they keep their files on | You browse, search, open a PeerTube video, channel or comments, or Skerry checks a channel you follow | Your search words, with filters and sorting. Which video or channel is asked for. A search goes to every server you have left on |
| **media.ccc.de** (api., static. and cdn.media.ccc.de, and its mirrors) | The same, for talks and conferences | Your search words. Which talk or conference is asked for |
| **Apple's podcast directory** (itunes.apple.com) | You search for a podcast, or open an Apple Podcasts link | Your search words, or the show's number, and your region's two-letter country code |
| **Podcast and RSS publishers**, and the hosting companies they use | You open a show or episode, play or save it, or Skerry checks a show you follow | Which feed, episode, picture, chapter list or transcript is asked for. Publishers often count downloads, and some send the request through a measuring company first |
| **Internet Archive** (archive.org) | You browse, search, open or play an item, or Skerry checks a creator or collection you follow | Your search words. Which item is asked for |
| **YouTube** (youtube.com, its picture server ytimg.com, and the other Google addresses its player uses) | You open a video, channel, playlist or YouTube link, a list shows YouTube pictures, Skerry checks a channel you follow, or you import a list with YouTube links | Which video, channel or playlist is asked for. YouTube's own player also receives what it would on a website, such as your device type and what you watch. See [YouTube](#youtube) |
| **YouTube Data API** (googleapis.com) | Only if you enter your own API key: search, popular videos, comments and details | Your key, your search words, which video or channel is asked for, your region's country code, and Skerry's app identifier |
| **SponsorBlock** (sponsor.ajay.app) | Only if you turn SponsorBlock on: for each YouTube video you open | The first 5 characters of a hash of the video's ID. Many videos share them, so the service can't be sure which one you opened |
| | Only when you vote on or submit a segment | The segment, or the video's ID, its length and the segment you marked; your random SponsorBlock ID; Skerry's version. Submissions become part of SponsorBlock's public database |
| **DeArrow** (sponsor.ajay.app) | Only if you turn DeArrow on: for each YouTube video you open | The first 4 characters of the same kind of hash |
| **Return YouTube Dislike** (returnyoutubedislikeapi.com) | Only if you turn it on: for each YouTube video you open | The video's full ID. This service can see which video your IP address asked about |

What applies to all of them:

- Requests Skerry makes itself carry its name and version ("Skerry/1.0.0 (iOS; open source)"), because services such as the Internet Archive ask apps to say who they are. Pictures, media and downloads are requested with iOS's standard app identification. None of it contains anything about you.
- Skerry sends no cookies when it asks for lists, details, pictures or downloads. iOS's media player may keep and send cookies that a media server sets.
- Skerry checks followed channels every hour by default, when the app opens and when iOS allows it in the background. You can change this or turn it off in Settings > Feed and notifications. Notifications are made on your device; there is no push server.
- Skerry tries an encrypted connection first. Some podcast publishers offer only unencrypted addresses, and others on the same network could see those requests.
- When you import a list of links, Skerry asks the service each link belongs to what it is.
- PeerTube's peer-to-peer sharing isn't used, so other viewers never see your IP address.
- You can turn any source off in Settings > Sources. Skerry then stops browsing it and checking its channels.

Links that Skerry opens in your browser, including "Report on …" pages, follow your browser's rules and that website's policy.

## YouTube

Skerry uses YouTube API Services and plays YouTube videos in YouTube's embedded player. By using YouTube in Skerry you agree to the [YouTube Terms of Service](https://www.youtube.com/t/terms). The [Google Privacy Policy](https://policies.google.com/privacy) says what Google does with what it receives.

- The player is a YouTube web page inside Skerry. It can store cookies and other data on your device and read them again, as on youtube.com. You aren't signed in to Google there. Settings > YouTube removes this data.
- Skerry's ad blocker, which is on unless you turn it off, runs inside that page on your device. It reads nothing about you and sends nothing anywhere.
- Skerry keeps the titles, channel names and similar details of YouTube items on your device, for your library. Nobody else receives them from Skerry.
- If you entered an API key, you can remove it in Settings > YouTube, or delete it in the [Google Cloud console](https://console.cloud.google.com/apis/credentials), which also stops it from working anywhere else.

## Deleting your data

- **History, searches and playback positions:** Settings > History and privacy. You can also stop Skerry from recording history or searches.
- **Downloads, My Files and stored pictures:** in the Library, or Settings > Downloads and storage.
- **Your SponsorBlock ID:** Settings > History and privacy, once you have one.
- **Automatic backups:** Settings > Import, export and backup.
- **Everything else in the library:** unfollow the channel, or delete the playlist, block or filter.
- **All of it at once:** delete the app. iOS keeps Keychain entries when an app is deleted, so remove your API key and your SponsorBlock ID in Skerry first. Backups of your device keep what they had until you delete them.

We hold no data about you, so there is nothing for us to look up or delete. What a service above has recorded, only that service can delete.

## Information from Apple

If you agreed in iOS Settings to share analytics with app developers, Apple may show us crash reports and totals, such as the number of installations. They don't tell us who you are.

## Changes and contact

A new version of this policy appears here, and its [history](https://github.com/ariorostami/reddit-sign-in-popup-blocker/commits/main/skerry/docs/PRIVACY.md) is public.

Questions, and reports about something you found in Skerry: [open an issue on GitHub](https://github.com/ariorostami/reddit-sign-in-popup-blocker/issues). Issues are public, so leave out anything private.
