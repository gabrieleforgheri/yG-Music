<p align="center">
  <img src="docs/icon.png" width="96" alt="yG Music icon">
</p>

<h1 align="center">yG Music</h1>

<p align="center">
  <b>A native music player for iPhone and Mac.</b><br>
  SwiftUI, built for <a href="https://github.com/gabrieleforgheri/ruscello">Ruscello</a>, at home on any Subsonic server.
</p>

<p align="center">
  <a href="https://github.com/gabrieleforgheri/yG-Music/releases"><img alt="Latest release" src="https://img.shields.io/github/v/release/gabrieleforgheri/yG-Music?color=1f6bff"></a>
  <a href="https://github.com/gabrieleforgheri/yG-Music/commits/main"><img alt="Commit activity" src="https://img.shields.io/github/commit-activity/m/gabrieleforgheri/yG-Music/yg-music"></a>
  <a href="https://github.com/gabrieleforgheri/yG-Music/commits/yg-music"><img alt="Last commit" src="https://img.shields.io/github/last-commit/gabrieleforgheri/yG-Music/yg-music"></a>
  <img alt="iOS 17+" src="https://img.shields.io/badge/iOS-17%2B-000000?logo=apple&logoColor=white">
  <img alt="Mac Catalyst" src="https://img.shields.io/badge/Mac-Catalyst-555555?logo=apple&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-F05138?logo=swift&logoColor=white">
  <a href="https://gabrieleforgheri.github.io/yG-Music/apps.json"><img alt="AltStore source" src="https://img.shields.io/badge/AltStore-source-1f6bff"></a>
</p>

<p align="center">
  <img src=".github/assets/servers.svg" width="880" alt="yG Music talks to Ruscello, where it turns on home, mixes, Smart Shuffle, Connect and listening stats, or to Navidrome and any Subsonic server as a classic client">
</p>

## What it is

yG Music is a player app written natively in SwiftUI, for the iPhone and, through Mac Catalyst,
for the Mac with a desktop layout of its own. It is a project of its own: it uses
[Ruscello](https://github.com/gabrieleforgheri/ruscello) as its server, but the two are separate
products, and Ruscello works with any other Subsonic app too. The web version of yG Music lives in
Ruscello's repository (`app/`).

What the app becomes depends on the server it talks to:

- **With Ruscello** it is the whole of yG Music: you sign in with your account, and the extended
  API turns on a personal home, mixes, Smart Shuffle, Connect and your listening stats.
- **With Navidrome or any Subsonic server** it is a classic client: address, user and password,
  your library, playlists, radio and offline downloads.

## Highlights

**Playing**
- A queue you reorder by hand, shuffle that keeps your manual order, repeat, background playback,
  lock-screen controls and AirPlay.
- Synced lyrics, credits and, on Ruscello, the looping video canvases of a track.
- **Resume**: close the app and it comes back with the same track, paused at the same second.
- **Offline**: download albums, playlists and liked songs with their artwork and data; without
  a network the app starts anyway and shows what is on the phone.

**With Ruscello**
- A personal **Home** composed by the server, mixes, charts, new releases and
  genre playlists.
- **Smart Shuffle** and **Autoplay**, which keep the music going with tracks that fit.
- **Connect**: start on the iPhone, carry on on the Mac.
- Your listening history and **stats**, hidden tracks, settings that follow you on every device.

**With any Subsonic server**
- **Made for you**: mixes built on the device from the genres and artists in your library,
  regenerated on demand and saved as real playlists.
- **Radio** from a track or an artist, with Navidrome's `sonicSimilarity`.
- Playlist covers from your own photos (on Navidrome).

**Everywhere**
- Search as you type, with a top result, filters and recent searches; library in a list or a grid.
- Album, artist, playlist and genre pages tinted with the artwork's colour.
- Themes, gestures tested with real fingers, Italian and English.

## Themes

Colours, typeface, sizes and some layout variants come from the active theme, chosen in
Settings › Appearance. Four are bundled (**yG Music**, **Ambra**, **Chiaro**, **Notte**, in
`Resources/Themes/`). *Import theme…* reads a JSON file from the Files app; *Export current
theme* writes the complete file, to use as a template.

Every key is optional: missing keys take the default, unknown keys are ignored, and a wrong value
rejects the file with a message that names the key.

```json
{
  "name": "My theme",
  "scheme": "dark",
  "font": "jakarta",
  "colors": { "accent": "#F5A524", "base": "#0F1115" },
  "metrics": { "artworkRadius": 6, "cardRadius": 10 },
  "layout": {
    "tabBar": "floating",
    "tabLabels": true,
    "playerBackground": "blur",
    "home": "shelves",
    "rowArtwork": true,
    "artistShape": "circle"
  }
}
```

| Key | Values |
| --- | --- |
| `scheme` | `dark`, `light` |
| `font` | `jakarta` (bundled), `system`, `rounded`, `serif`, `mono` |
| `colors.*` | `#RRGGBB` or `#RRGGBBAA`; the names of `Theme.Color` (`base`, `surface`, `accent`, `textPrimary`, …) |
| `metrics.*` | points; radii between 0 and 40, other sizes between half and one and a half times the default |
| `layout.tabBar` | `classic` (full-width bar), `floating` (a floating capsule) |
| `layout.tabLabels` | `true`, `false` |
| `layout.playerBackground` | `gradient` (artwork tint), `blur` (blurred artwork), `solid` (page background) |
| `layout.home` | `shelves` (scrolling rows), `grid` (two columns) |
| `layout.rowArtwork` | `true`, `false` |
| `layout.artistShape` | `circle`, `rounded` |

## Install

yG Music is not on the App Store. It is installed as an unsigned IPA, signed on install with your
own Apple ID.

- **AltStore**: add the source `https://gabrieleforgheri.github.io/yG-Music/apps.json` and
  install from there; new versions show up as updates.
- **Sideloadly** or AltStore by hand: download `yGMusic.ipa` from the
  [latest release](https://github.com/gabrieleforgheri/yG-Music/releases/latest).

With a free Apple ID the app expires after 7 days: AltStore renews it while AltServer runs on a
computer on the same network.

Requirements: iOS 17 or later, and a Ruscello, Navidrome or other Subsonic server (the app speaks
Subsonic 1.16.1). The app follows the device's language, Italian or English.

## Build it

```sh
brew install xcodegen
./Scripts/build_ipa.sh        # build/yGMusic.ipa, Release, unsigned
./Scripts/run_mac.sh          # the Mac version
```

Xcode 26 or later. Tests, debug hooks and the rules learned on the way are in
[DEVELOPMENT.md](DEVELOPMENT.md).

No proprietary assets are included: icons from SF Symbols, the
[Plus Jakarta Sans](https://github.com/tokotype/PlusJakartaSans) typeface (SIL OFL, in
`Resources/Fonts`).

## Credits

yG Music started from **Navify**, the Navidrome client for iPhone by
**Federico Buffagni** ([@fredric27](https://github.com/fredric27)). The base of the app is his,
and his commits stay in this repository's history under his name. From there yG Music grew into
a separate project, with his agreement ("Powered by Navify").
