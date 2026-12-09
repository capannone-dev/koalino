#!/bin/bash
# Builds Koalino's Android App Bundle for Google Play (#127).
#
# It differs from the APK builds (GitHub releases, F-Droid) in two ways:
#   - KOALINO_PLAY_BUNDLE=1 moves the bundled Whisper and diarization models into the
#     install-time asset pack ui/android/bundled_models, because Play limits the app's own
#     download to 200 MB;
#   - --dart-define=KOALINO_PLAY_STORE=true hides the NPU download, because Play forbids
#     downloading native code (Qualcomm's QNN libraries) from outside Google Play.
# The bundle is signed with the release key named by ~/.android/koalino-key.properties (or
# $KOALINO_SIGNING_PROPERTIES), which Play uses as the upload key.
#
# Usage: tools/play/build-bundle.sh
# Output: ui/build/app/outputs/bundle/release/app-release.aab
# Needs: the toolchains of tools/cross (env.sh) and the Flutter SDK on PATH.
set -euo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$REPO"

bash tools/cross/build-flutter-native.sh android
cd ui
KOALINO_PLAY_BUNDLE=1 flutter build appbundle --release \
  --target-platform android-arm64 \
  --dart-define=KOALINO_PLAY_STORE=true
echo "Bundle: $REPO/ui/build/app/outputs/bundle/release/app-release.aab"
