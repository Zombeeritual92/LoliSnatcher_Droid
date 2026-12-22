<div align="center">
  <img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="128" height="128" alt="LoliSnatcher WP icon">
  <h1>LoliSnatcher WP</h1>
  <p><em>An unofficial fork of <a href="https://github.com/NO-ob/LoliSnatcher_Droid">LoliSnatcher</a> with a live wallpaper and a few extras</em></p>

  [![License](https://img.shields.io/badge/license-AGPL--3.0-orange)](LICENSE)
</div>

> [!IMPORTANT]
> The LoliSnatcher developers are not involved with this fork and can't help with it. Please don't contact them,
> their Discord or their issue tracker about this build. Report problems in this fork's
> [Issues](https://github.com/Zombeeritual92/LoliSnatcher_Droid/issues) instead.

## About this fork

LoliSnatcher WP is LoliSnatcher plus a live wallpaper and some quality of life changes. It installs as its own app
(`com.noaisu.loliSnatcher.wallpaper`), so it sits next to the official app without touching its data.
Everything else is the original LoliSnatcher, and all credit for the app goes to its developers.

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
- The Discord button, contact email and update check are removed, and the app's support links point to this fork
- Use your own picture for the loading animation, or add a home screen icon with your own picture (Settings > Theme)
- Keeps your place in a feed when Android closes the app in the background, instead of starting again from page 1

**Optional AI filter (separate build)**

There is also an AI build. It can tag images that have missing or stripped tags and spot real photos or edits, then hide them using your filters.
It works, but it was mostly made for testing. The models are a separate download from Hugging Face (about 360 MB for the tagger and
85 MB for the photo check), and scanning every image is heavy on battery and data. Scanning runs on the phone, and ONNX Runtime's
built-in telemetry is switched off. The normal build contains no AI code at all.
Models used: [wd-vit-tagger-v3](https://huggingface.co/SmilingWolf/wd-vit-tagger-v3) (Apache 2.0) and
[CLIP ViT-B/32](https://huggingface.co/Xenova/clip-vit-base-patch32) (MIT).

## Install

Download the APK from this fork's [Releases](https://github.com/Zombeeritual92/LoliSnatcher_Droid/releases) when one is
available, or build it yourself (below). The official app's store listings and releases don't include these changes.

## Building

Install Flutter (the version is pinned in `.fvmrc`), then:

```
git clone https://github.com/Zombeeritual92/LoliSnatcher_Droid.git
cd LoliSnatcher_Droid
flutter pub get
flutter build apk                            # normal build
flutter build apk --dart-define=LS_AI=true   # with the optional AI filter
```

Without your own signing key the APK is signed with the debug key. `scripts/build_wp.ps1` builds both versions as
profile APKs into `build/wp/`. The original project's [BUILDING.md](.github/BUILDING.md) has more on the Flutter setup.

## Contributing

Bug reports and pull requests for the fork's features are welcome here. If something is also broken in the official
app, it's not caused by this fork, and the original project is the right place for it.

Before working on the code, read [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) (how the fork is put together, versions,
signing, merging upstream) and [docs/RELEASES.md](docs/RELEASES.md) (version history and release checklist).

## Credits

- [LoliSnatcher](https://github.com/NO-ob/LoliSnatcher_Droid) by NO-ob and NANI-SORE, which this fork is built on
- Original app icon by [Showers-U](https://www.pixiv.net/en/users/28366691)
- Built with [Flutter](https://flutter.dev/)

## License

GNU Affero General Public License v3.0, same as the original project. See [LICENSE](LICENSE).
