// Install-time asset pack for the Google Play bundle (#127).
//
// Play refuses an app whose base download exceeds 200 MB, and the bundled Whisper `base` model
// plus the diarization models are about 235 MB. In the Play bundle (built with
// KOALINO_PLAY_BUNDLE=1, see tools/play/build-bundle.sh) they move into this pack instead of the
// app module. Play installs an install-time pack together with the app and merges its files into
// the app's assets, so WhisperModel.kt and the diarization loader read them exactly as before.
// APK builds (GitHub releases, F-Droid) never reference this module and keep the assets inside.

plugins {
    id("com.android.asset-pack")
}

assetPack {
    packName.set("bundled_models")
    dynamicDelivery {
        deliveryType.set("install-time")
    }
}

// The models are staged outside the Android project (tools/cross/build-flutter-native.sh writes
// ui/native/android-assets). An asset pack reads only src/main/assets, so the staged folder is
// mirrored there before the pack is assembled; the copy is ignored by git.
val stageBundledModels by tasks.registering(Sync::class) {
    from(rootProject.file("../native/android-assets"))
    into(layout.projectDirectory.dir("src/main/assets"))
}
tasks.matching { it.name != stageBundledModels.name && it.name != "clean" }.configureEach {
    dependsOn(stageBundledModels)
}
