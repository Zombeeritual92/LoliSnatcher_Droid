# Contributing to LoliSnatcher WP

This is an unofficial fork of [LoliSnatcher](https://github.com/NO-ob/LoliSnatcher_Droid). The LoliSnatcher
developers are not involved with it, so please keep fork issues and pull requests here.

## Reporting problems

Open an [issue](https://github.com/Zombeeritual92/LoliSnatcher_Droid/issues) and say which build you use (normal or AI),
your Android version and how to reproduce it. If the same thing happens in the official app, it's not caused by this
fork and should go to the original project instead.

## Pull requests

- Branch from `live-wallpaper` and keep changes small and in the style of the surrounding code
- Run `dart analyze lib` before opening the PR
- Keep the AI filter optional: AI code goes in `android/app/src/ai/` and must not be needed by the normal build

## Translations

The app's translations come from the original project, so translation work belongs there.
