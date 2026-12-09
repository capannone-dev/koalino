# .cargo

Cargo configuration shared by every build of the workspace.

- `config.toml`: links the Android core library (`aarch64-linux-android`, `x86_64-linux-android`)
  with 16 KB page alignment, which Android 15 devices with 16 KB pages and Google Play require
  (#127). A `RUSTFLAGS` environment variable would replace these flags, so the Android build
  scripts (`tools/cross/build-flutter-native.sh`, `tools/fdroid/build-core.sh`) do not set one.
