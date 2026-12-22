<div align="center">
  <img src="assets/images/app_icon.png" width="128" height="128" alt="LoliSnatcher Logo">
  <h1>LoliSnatcher</h1>
  <p><em>Client for booru imageboards. View images and videos, do batch downloads from many booru sites with extensive customization</em></p>

  [![GitHub Release](https://img.shields.io/github/v/release/NO-ob/LoliSnatcher_Droid)](https://github.com/NO-ob/LoliSnatcher_Droid/releases)
  [![GitHub Downloads](https://img.shields.io/github/downloads/NO-ob/LoliSnatcher_Droid/total)](https://github.com/NO-ob/LoliSnatcher_Droid/releases)
  [![Google Play](https://img.shields.io/badge/Google%20Play-Download-green?logo=google-play)](https://play.google.com/store/apps/details?id=com.noaisu.play.losn)
  [![Discord](https://img.shields.io/badge/Discord-Join-blue?logo=discord&logoColor=white)](https://discord.gg/yD47ANdEXW)
  [![License](https://img.shields.io/github/license/NO-ob/LoliSnatcher_Droid)](https://www.gnu.org/licenses/agpl-3.0.html)
</div>

## About this fork

An unofficial fork of LoliSnatcher that adds a live wallpaper and a few extras. It installs as its own app
(`com.noaisu.loliSnatcher.wallpaper`, shown as "LoliSnatcher WP"), so it can sit next to the official app without touching its data.
Everything else is upstream LoliSnatcher, and all credit for the app goes to its developers.

**Live wallpaper**
- Rotates images from any of your boorus, from a search or from your favourites
- Blur, tint, saturation, parallax and pan & zoom, with options for fitting images that don't match your screen's shape
- Changes on a timer or when the screen turns on. Double tap the home screen or use the Quick Settings tile for the next image
- Your hidden tags and filters still apply

**Other changes**
- Hide posts without opening them: long-press to select, then "Hide selected" in the side drawer. There's also a hide button for the viewer toolbar. Hidden posts can be brought back in the filter settings
- A page the site refuses while you scroll (403 / 429 / 503) gets retried once instead of being skipped
- Captcha prompts back off for 90 seconds after you close one, and favouriting no longer asks for a captcha just to refresh tags
- Booru URLs are matched regardless of capitalisation, which fixes a case where every page load got a 403
- API keys, user IDs and cookies are masked in the app's log files
- Lucoa loading animation and launcher icon

**Optional AI filter (separate build)**

There is also an AI build. It can tag images that have missing or stripped tags and spot real photos or edits, then hide them using your filters.
It works, but it was mostly made for testing. The models are a separate download (about 360 MB for the tagger and 85 MB for the
photo check), and scanning every image is heavy on battery and data. The normal build contains no AI code at all.
Models used: [wd-vit-tagger-v3](https://huggingface.co/SmilingWolf/wd-vit-tagger-v3) (Apache 2.0) and
[CLIP ViT-B/32](https://huggingface.co/Xenova/clip-vit-base-patch32) (MIT).

**Building**
```
flutter build apk                            # normal build
flutter build apk --dart-define=LS_AI=true   # with the optional AI filter
```
`scripts/build_wp.ps1` builds both as profile APKs into `build/wp/`.

## Screenshots

<table>
  <tr>
    <td><img src="wiki/screenshots/losn1.png" alt="LoliSnatcher screenshot 1" width="220"></td>
    <td><img src="wiki/screenshots/losn2.png" alt="LoliSnatcher screenshot 2" width="220"></td>
    <td><img src="wiki/screenshots/losn3.png" alt="LoliSnatcher screenshot 3" width="220"></td>
    <td><img src="wiki/screenshots/losn4.png" alt="LoliSnatcher screenshot 4" width="220"></td>
  </tr>
  <tr>
    <td><img src="wiki/screenshots/losn5.png" alt="LoliSnatcher screenshot 5" width="220"></td>
    <td><img src="wiki/screenshots/losn6.png" alt="LoliSnatcher screenshot 6" width="220"></td>
    <td><img src="wiki/screenshots/losn7.png" alt="LoliSnatcher screenshot 7" width="220"></td>
    <td><img src="wiki/screenshots/losn8.png" alt="LoliSnatcher screenshot 8" width="220"></td>
  </tr>
</table>

## Features

- **Massive list of supported Booru engines** - Browse content from Danbooru, Gelbooru, e621, and many more
- **Extensive Tabs system** - Run multiple searches simultaneously with independent tab sessions, each with their own booru, tags, and scroll position. Search all your tabs using Tabs manager with detailed filters.
- **Customization** - Deep settings for UI and behavior: themes, interface, layouts, image scaling, and much more
- **Batch download** - Download multiple images/videos at once with customizable settings
- **Sync** - Sync favourites and settings across multiple devices
- **Tag management** - Favourites, filters, blacklists, and tag history
- **Privacy-First** - No data collection, all data stored locally
- **Material 3** - Modern theming with dynamic colors and dark mode

<details>
<summary><strong>Supported Booru Platforms</strong></summary>

- Danbooru

- Gelbooru

- GelbooruV1 (Booru.org)

- Moebooru

- Philomena

- Shimmie

- e621

- Szurubooru

- Hydrus Network

- Sankaku (Default and Idol)

- rule34.xyz / rule34.world

- rule34hentai

- Booru On Rails (Twibooru)

- InkBunny

- AGNPH

- FurAffinity

- Realbooru

- RainBooru

- r34world/xyz

- And more...

</details>

## Install

### Android

[<img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="90">](https://play.google.com/store/apps/details?id=com.noaisu.play.losn)
[<img src="https://raw.githubusercontent.com/Kunzisoft/Github-badge/refs/heads/main/get-it-on-github.png" alt="Get it on Github" height="90">](https://github.com/NO-ob/LoliSnatcher_Droid/releases)
[<img src="assets/images/izzyondroid_badge_padded.png" alt="Get it at IzzyOnDroid" height="90">](https://apt.izzysoft.de/packages/com.noaisu.loliSnatcher)

## Building from Source

See [BUILDING.md](.github/BUILDING.md) for instructions.

## Contributing

Contributions are welcome! Please read our [Contributing Guidelines](CONTRIBUTING.md) before submitting a pull request.

We especially welcome:
- Bug fixes
- New booru platform support
- Translations (see [localization guide](CONTRIBUTING.md#localization--translations))
- Documentation improvements

## Translation

<a href="https://poeditor.com/"> 
  <img height="64" src="https://raw.githubusercontent.com/NO-ob/LoliSnatcher_Droid/master/poeditor.png">
</a>

We are working on translating the app to other languages using [POEditor](https://poeditor.com/join/project/RgscnzeWts), please get in touch there or in our Discord server if you are interested in helping us.

## Links

- [Discord Server](https://discord.gg/yD47ANdEXW) - Community and support
- [Privacy Policy](privacypolicy.md)
- [Report Issues](https://github.com/NO-ob/LoliSnatcher_Droid/issues)

## Credits

- **App Icon** - [Showers-U](https://www.pixiv.net/en/users/28366691) on Pixiv
- Built with [Flutter](https://flutter.dev/)

## License

This project is licensed under the **GNU Affero General Public License v3.0** - see the [LICENSE](LICENSE) file for details.

[![AGPL-3.0](https://www.gnu.org/graphics/agplv3-with-text-162x68.png)](https://www.gnu.org/licenses/agpl-3.0.html)
