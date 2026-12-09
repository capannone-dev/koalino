# bundled_models

Install-time [asset pack](https://developer.android.com/guide/playcore/asset-delivery) used only by
the Google Play bundle (#127).

Google Play limits an app's base download to 200 MB. The Whisper `base` model and the diarization
models that Koalino ships (about 235 MB) therefore leave the app module when the bundle is built
with `KOALINO_PLAY_BUNDLE=1` (`tools/play/build-bundle.sh`) and travel in this pack. Play installs
an install-time pack together with the app and merges it into the app's assets, so the app reads
the models through `AssetManager` exactly as in the APK builds.

- `build.gradle.kts`: declares the pack and mirrors `ui/native/android-assets` into
  `src/main/assets` before it is assembled.
- `src/main/assets/`: that generated copy; ignored by git.

APK builds (GitHub releases, F-Droid) never use this module: the app module keeps the models
inside the APK.
