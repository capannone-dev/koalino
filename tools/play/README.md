# tools/play

Builds the Google Play release of the Android app (#127).

- `build-bundle.sh`: builds the signed Android App Bundle (`.aab`) that is uploaded to the Play
  Console. It moves the bundled models into the install-time asset pack
  `ui/android/bundled_models` (Play's 200 MB limit on the app's own download) and builds the app
  with `KOALINO_PLAY_STORE=true`, which hides the NPU download (Play forbids downloading native
  code from outside Play).
- `make-store-images.sh`: makes the store's phone screenshots (1080 × 2160, the 1:2 ratio Play
  accepts) from the website's screenshots, and the 1024 × 500 feature graphic from the logo.
- `LISTING.md`: the listing texts and the Play Console answers (content rating, data safety,
  foreground service, signing, testing tracks), ready to paste.

The store texts and images are shared with F-Droid in `fastlane/metadata/android`.
