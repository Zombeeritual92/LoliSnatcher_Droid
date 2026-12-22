# Working on LoliSnatcher WP

Notes for anyone picking up this fork. Read this before changing code or publishing.

## What this repo is

An unofficial fork of [LoliSnatcher](https://github.com/NO-ob/LoliSnatcher_Droid), a Flutter booru client, that adds a live
wallpaper and some quality of life changes. The original developers are not involved. Never point users, issues or links
at them: support goes to this repo's Issues.

- Default branch: `live-wallpaper`. All fork work lives here.
- `master` mirrors the original project and stays untouched.
- Remotes: `origin` is this fork, `upstream` is NO-ob/LoliSnatcher_Droid.

## Versions

| Release | App version (`pubspec.yaml`) | versionCode | Based on | Commit | Date |
|---|---|---|---|---|---|
| wp-1.0 | 2.5.3 | 5220 | LoliSnatcher 2.5.3 | 2e7fbcb | 2026-12-22 |
| wp-1.1 | 2.5.3 | 5221 | LoliSnatcher 2.5.3 | b192059 | 2026-12-22 |

The app version is inherited from the original project, and the fork's own version is the release tag (`wp-X.Y`).
Android only installs an update if its versionCode (the number after `+` in `pubspec.yaml`) is higher than the installed
one, so every release must raise it:

- No upstream merge: bump only the code, e.g. `2.5.3+5220` → `2.5.3+5221`, and tag `wp-1.1`.
- After merging a new upstream version: take theirs (e.g. `2.5.4+5230`) as long as its code is higher than our last release.

Add every release to the table above, and to the "Version history" in [RELEASES.md](RELEASES.md).

## Builds

**Only the normal build is released.** The AI build was discontinued after wp-1.1 (the maintainer's decision): don't
build or publish it, and don't spend time on the AI code unless asked. The code stays in the repo, unmaintained.

Two variants from one codebase, switched by a dart-define:

| | Normal | AI |
|---|---|---|
| Command | `flutter build apk` | `flutter build apk --dart-define=LS_AI=true` |
| Launcher label | LoliSnatcher WP | LoliSnatcher WP+AI |
| Native code | `android/app/src/lite/kotlin` (stub) | `android/app/src/ai/kotlin` + ONNX Runtime |
| Dart switch | `AiTagFilter.isBuiltIn == false` | `true` |

- `android/app/build.gradle.kts` reads `LS_AI` (`withAi`) to pick the source dir, the ONNX dependency and the label.
- Normal is the default, and it must never need AI code. Keep the AI parts optional.
- Every build type (debug, profile, release) uses app id `com.noaisu.loliSnatcher.wallpaper`, so it sits next to the
  official app. Release builds take their manifest (label) from `src/profile/`.
  The icon and loading gif are upstream's Kanna art (the artist allowed LoliSnatcher to use them); users can set
  their own in Settings > Theme. Don't add other character art to the repo.
- `scripts/build_wp.ps1` builds both variants as profile APKs into `build/wp/`. Profile builds are optimised but still
  debuggable (`run-as` works), which is handy for testing on a phone. Release builds are not debuggable.
- Check code with `dart analyze lib` (it should report no issues).

## Signing

- Builds are signed from `android/key.properties` + a `.jks` keystore kept outside the repo. Both are gitignored, so
  never commit them. Without `key.properties` the build falls back to the debug key, and that APK can't update
  installs of the published releases.
- The keystore and its password are with the maintainer. Ask them, never generate a new key for releases. A new key
  forces every user to uninstall and lose their data.
- Check a release APK with `apksigner verify --print-certs`. The certificate must be `CN=LoliSnatcher WP` with SHA-256
  `6D:09:CE:FA:4C:F9:EA:FD:5F:67:81:0E:31:01:99:43:CC:8D:55:5D:D3:3D:EC:D5:FB:09:E8:70:7C:0F:61:BA`.

## Where things are

| Feature | Files |
|---|---|
| Live wallpaper (native) | `android/app/src/main/kotlin/com/noaisu/loliSnatcher/wallpaper/` (service, repository, effects, config, Quick Settings tile, method channel) |
| Live wallpaper (Dart) | `lib/src/handlers/live_wallpaper_handler.dart`, `lib/src/pages/settings/live_wallpaper_page.dart` |
| Hide selected / hide button | `lib/src/widgets/drawers/downloads/dd_selection_actions.dart`, `lib/src/widgets/gallery/hideable_appbar.dart`, `GalleryButton.aiFlag` in `lib/src/data/settings/gallery_button.dart`, hidden list in `AiTagFilter` |
| AI filter (optional) | `lib/src/handlers/ai_tag_filter_handler.dart`, `lib/src/pages/settings/ai_tag_filter_page.dart`, `lib/src/widgets/gallery/ai_flag_sheet.dart`, `android/app/src/ai/` |
| Network fixes | `_fetchSearchWithRetry` in `booru_handler.dart`, captcha cooldown in `Tools.checkForCaptcha` (`tools.dart`), favourite fix in `search_handler.dart`, case-insensitive host checks |
| Log masking | `_maskSecrets` in `lib/src/utils/logger.dart` |
| Fork links / no upstream contact | `Constants.githubURL`, `forkNotice`, `upstreamURL` in `constants.dart`; `about_page.dart`; `settings_page.dart` (no Discord button, "check for updates" opens Releases); automatic update check removed in `settings_handler.dart`; `language_page.dart` |
| CLIP prompt embeddings | `assets/ai/clip_prompts.json`, rebuilt with `scripts/clip_prompts.py` |
| Keep scroll place after the app is closed in the background | `lib/src/handlers/tab_snapshot_handler.dart` (saved on hide/pause in `main.dart`, applied in `restoreTabsNew` in `search_handler.dart`) |
| Own loading image / home screen icon | `lib/src/handlers/custom_look_handler.dart`, buttons in `theme_page.dart`, `media_loading.dart`, `android/.../HomeShortcut.kt` (`pinHomeShortcut` in `MainActivity.kt`) |

Things that are easy to miss:

- The hidden-posts list (`ai_flagged.json`) works in both variants, not just the AI one.
- ONNX Runtime 1.32 auto-starts a telemetry uploader (`ai.onnxruntime.TelemetryInitializer`). It's removed in
  `src/main/AndroidManifest.xml` (`tools:node="remove"`), and `ortEnvironment()` in `AiTagger.kt` calls
  `setTelemetry(false)`. Check both again after any ONNX Runtime upgrade.
- `android/app/proguard-rules.pro` keeps `ai.onnxruntime.**`, because R8 would otherwise break its JNI lookups in release builds.
- Strings added by the fork are English only, not in the slang i18n files.
- The live wallpaper reports its colours once and keeps them (`saveColors` / `loadColors` in `BooruWallpaperService.kt`).
  When the phone's system colours follow the wallpaper, every colour change makes Android rebuild the theme and
  restart all open apps, which used to send this app back to page 1. Don't call `notifyColorsChanged()` per image.
- Tab snapshots are skipped for merged tabs, favourites, downloads, Hydrus and handlers with their own paging state
  (`canSnapshot`). They expire after 24 hours. Posts that moved to a later page because of new uploads are
  dropped by the duplicate check in `filterFetched`, so nothing is skipped when loading continues.
- Android can't change an app's launcher icon to an arbitrary picture; the "own icon" option pins a home screen shortcut.

## Merging upstream updates

```
git fetch upstream
git switch live-wallpaper
git merge upstream/master
```

Conflicts usually land in the files listed under "Where things are", plus `pubspec.yaml`, `build.gradle.kts`, the
manifests, `README.md` and `CONTRIBUTING.md`. For the docs, keep the fork's versions. The fork deleted `update*.json`,
`fastlane/` and the upstream release workflows. If a merge brings them back, delete them again.

## Rules for changes and anything published

- Don't put personal information in commits, code, docs or release notes: no local paths, usernames, emails, device
  names or IDs. Commit with the GitHub no-reply email.
- Don't name specific booru sites in docs, comments, commit messages or release notes. Which sites people use is up to
  them. (Code that has to recognise a host is fine.)
- Write commits and docs in plain wording. No AI co-author lines or "generated by" notes.
- Before every push, check the whole published result, README top to bottom and the root files, not only the diff.
- Test release builds on a real phone before publishing: the app starts, the wallpaper shows and changes, and the
  user's data survives the update.

## Publishing

The release checklist is in [RELEASES.md](RELEASES.md).
