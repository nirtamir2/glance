# Glance for iPhone and Android

Tap **Try a sample** for an offline demo, or **Start listening** to use the
microphone. Choose English captions, Hebrew captions, or English with Hebrew
translation. **Aa** enlarges the text. Open **Transcript** while listening
and use **Back to live** to return to the current phrase.

Glance captures nearby speech while in the foreground. It stops on backgrounding
and keeps audio and captions in memory. **Clear** discards the transcript.
The sample feeds synthetic speech through the same on-device recognition and
translation engines. It plays no sound and needs no microphone access.

## Build on an Apple silicon Mac

Use Xcode with the iOS SDK, Blood 0.0.25, CMake, Python 3, curl, Git and
rustup. The sample generator uses the Samantha and Carmit voices from macOS.
Check them with `say -v '?'`. Android also needs a JDK with Java 17 support,
SDK platform 36, Build Tools 36.0.0 and NDK 27.1.12297006. The build defaults
to Android Studio's JDK and the SDK under `~/Library/Android/sdk`. Set
`JAVA_HOME`, `ANDROID_HOME` or `ANDROID_NDK_HOME` to override those paths.

Run from the repository root. Install the Rust targets for the platforms you
want to build. Run one build at a time because they share model staging.

```sh
rustup toolchain install 1.93.1
rustup target add --toolchain 1.93.1 aarch64-apple-ios-sim aarch64-apple-ios aarch64-linux-android
bash mobile/build.sh sim
bash mobile/build.sh ios
bash mobile/build.sh android
```

The first build fetches pinned dependencies and any missing model files.
The build verifies the packs against [models.sha256](models.sha256) and
bundles them with the app. Android extracts them to private storage on first
launch after installation. The app has no runtime network dependency.

### iPhone

With an ARM64 iPhone simulator booted, install and launch the simulator build.

```sh
xcrun simctl install booted build/mobile/sim/Glance.app
xcrun simctl launch booted com.nirtamir.glance.mobile
bash mobile/tests/stream.sh booted
```

The stream test injects 16 kHz PCM at the microphone boundary. It checks
permission failure, early cancellation, stale callbacks, draft and final
captions in all three modes, and completion of pending translations.
To exercise the simulator UI through its accessibility controls, run

```sh
SIMCTL_CHILD_GLANCE_SMOKE='2=Try a sample,8=Transcript,10=Back to live,17=Transcript,19=Aa' \
  xcrun simctl launch --terminate-running-process booted com.nirtamir.glance.mobile
```

The device build at `build/mobile/ios/Glance.app` targets iOS 17.4 or later.
It has an ad hoc signature. Installing on a phone requires Apple development
signing and a matching provisioning profile.

### Android

Use an ARM64 phone or emulator with Android 9 or later and Vulkan 1.1.

```sh
adb install -r build/mobile/android/Glance.apk
adb shell am start -n com.nirtamir.glance.mobile/.MainActivity
```

For a visual check, run the default sample, open **Transcript** and tap
**Aa**. Check that all four English and Hebrew pairs fit or scroll, including
the time `10:30`. Clear the transcript and deny microphone permission. The
sample should still work.

### Google Play handoff

Package `com.nirtamir.glance.mobile`, version 0.1.0 (1), arm64-v8a, minimum
API 28, target API 36. The only requested permission is RECORD_AUDIO. The
APK uses a debug key for local testing. Before closed testing, check real
microphone capture, interruptions, latency and battery use on hardware,
review distribution rights for the bundled models and sample voices, and
prepare a release-signed app bundle and Play listing.

## Source layout

- [screen.blood](src/screen.blood) draws both mobile interfaces. The
  [shared host](src/host.blood) connects the platform surfaces to the
  [desktop caption state machine](../src/captions.blood).
- [voice.cc](voice.cc) runs TinyASR and the existing
  [SentencePiece and CTranslate2 translator](../mac/Translate.cc) on a worker.
- [Main.m](ios/Main.m) and [MainActivity.java](android/MainActivity.java)
  own platform lifecycle, permissions and audio input.
