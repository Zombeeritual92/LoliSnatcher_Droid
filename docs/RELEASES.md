# Releases

## Version history

### wp-1.1 (2026-12-22)

- App version 2.5.3, versionCode 5221, based on LoliSnatcher 2.5.3
- Commit: the one tagged `wp-1.1`
- Files: `LoliSnatcherWP-1.1.apk` (normal), `LoliSnatcherWP-1.1-AI.apk` (AI filter, experimental)
- SHA-256:
  - `53a6c84bcdfb881e6910e14e9f8c8295f5c6fa493a3341fa173d2371935a90cc` LoliSnatcherWP-1.1.apk
  - `cd7246f28f6d44f3b64bc717cbe9fec30a8c08e749b6efa768a477b9048fc697` LoliSnatcherWP-1.1-AI.apk
- Keeps the feed position when Android closes the app, wallpaper no longer restarts open apps (colours reported
  once), retry on timeouts and dropped connections, own loading image / home screen icon, back to the original
  Kanna icon and loading gif, "what's new" link points to this fork
- The next release must use versionCode 5222 or higher

### wp-1.0 (2026-12-22)

- App version 2.5.3, versionCode 5220, based on LoliSnatcher 2.5.3
- Commit `2e7fbcb`
- Files: `LoliSnatcherWP-1.0.apk` (normal), `LoliSnatcherWP-1.0-AI.apk` (AI filter, experimental)
- SHA-256:
  - `d47bc8133b9c656aad3f0a9fd5763e3265794b059bf4989c005dc88872c3d434` LoliSnatcherWP-1.0.apk
  - `42f348bb614f91f5ec6377904eb5b143bfc7e38d038a0d5441281d1a9d171da2` LoliSnatcherWP-1.0-AI.apk
- First release: live wallpaper, hide selected / hide button, page retry on 403/429/503, captcha back-off, favourite
  fix, case-insensitive booru URLs, masked logs, fork-only support links, Lucoa icon and loading animation
- The next release must use versionCode 5221 or higher

## Release checklist

1. `git switch live-wallpaper && git pull`, and make sure the working tree is clean
2. Raise the version in `pubspec.yaml` (see "Versions" in [DEVELOPMENT.md](DEVELOPMENT.md)). The versionCode must be higher than the last release
3. `dart analyze lib` reports no issues
4. Build both release APKs with the real key (`android/key.properties` present):
   ```
   flutter build apk
   flutter build apk --dart-define=LS_AI=true
   ```
   Both write to `build/app/outputs/flutter-apk/app-release.apk`, so copy or rename the first before building the second.
5. `apksigner verify --print-certs` on both: the certificate must be `CN=LoliSnatcher WP` (SHA-256 in [DEVELOPMENT.md](DEVELOPMENT.md))
6. Install the normal APK over the previous release on a phone (`adb install -r`). Check that the data is kept, the app
   starts, and the live wallpaper shows and changes
7. Name the files `LoliSnatcherWP-X.Y.apk` and `LoliSnatcherWP-X.Y-AI.apk`, and note their SHA-256
8. Release notes: start with the unofficial-fork notice (report problems here, not to the LoliSnatcher developers),
   then what changed, the hashes and the signing certificate. Don't name specific sites
9. `gh release create wp-X.Y <both apks> --target live-wallpaper --title "LoliSnatcher WP X.Y" --notes-file notes.md`
   (uploading ~190 MB takes a few minutes)
10. Add the release to the version table in [DEVELOPMENT.md](DEVELOPMENT.md) and to the history above, then commit and push
