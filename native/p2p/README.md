# P2P build inputs

This directory is the boundary between FeiNiuMusic and the independent Go project `FeiNiuMusicP2PCore`. The app repository tracks only the host integration files here: the Android AAR reference, desktop CMake copy rules, the macOS helper script, and the CocoaPods spec. Go source and compiled P2P binaries are excluded from Git.

## Local development

All local P2P artifacts are stored directly in this directory, using the same flat filenames as GitHub Release assets. Developers normally do not copy files by hand: `flutter pub get` followed by the normal platform build downloads the required file automatically.

~~~powershell
flutter pub get
dart run tool/fetch_p2p_core.dart --target windows
dart run tool/fetch_p2p_core.dart --target android --arch arm64
dart run tool/fetch_p2p_core.dart --target android --arch arm
dart run tool/fetch_p2p_core.dart --target android --arch amd64
~~~

The Android build consumes only the matching ABI-specific `fnp2p-android-<abi>.aar`, `fnp2p-windows-<arch>.exe`, `fnp2p-linux-<arch>`, `fnp2p-darwin-<arch>`, and the unpacked `Fnp2p.xcframework/` directory. All are ignored by the app repository. They remain present locally for `flutter run` and `flutter build`, like other generated build inputs. No per-file subdirectories are needed.

Android is published as three separate compact AARs for `arm64-v8a`, `armeabi-v7a`, and `x86_64`. The release workflow builds each ABI in a separate Gradle invocation and passes exactly one AAR to that build. This avoids duplicate gomobile Java classes and ensures each APK contains only its own `libgojni.so`. The default local build targets arm64-v8a; use `--android-project-arg p2pAndroidAbis=armeabi-v7a` or `x86_64` together with the matching `--target-platform` when building another ABI.

## Automatic release download

The Go project is published at `https://github.com/kuilei0926/FeiNiuMusicP2PCore`. Every push to its `main` branch creates a versioned Release with the Android AARs, six desktop helpers, and `SHA256SUMS`. iOS requires macOS/Xcode and is built through the separate manual `ios-release.yml` workflow; its framework is appended to the same release so macOS queue time never blocks Android or desktop releases.

During a normal app build, `tool/fetch_p2p_core.dart` reads that repository's latest release, verifies the selected asset's SHA-256, and saves it directly under `native/p2p/` with its release filename. Gradle, the Windows/Linux CMake rules, the macOS Xcode phase, and the iOS Podfile invoke the fetcher automatically. Existing local artifacts are kept as an offline fallback. Downloaded files and `.cache` metadata stay ignored by Git.

The app therefore consumes the newest successful core release without a binary ever entering its Git history. Each app bundle includes only the artifacts for its own target platform.

## Build entry points

- Android local: `flutter build apk` or `flutter run`; Gradle downloads and validates the single ABI-specific AAR selected for that build before `preBuild`.
- Windows local: `flutter build windows`; CMake runs the fetcher at configure time and on every build. `scripts/package_windows.ps1 -Build` also refreshes dependencies explicitly before building the zip.
- Linux local: `flutter build linux`; CMake follows the same fetch-before-build flow as Windows.
- macOS local: `flutter build macos`; the Xcode "Copy P2P helper" phase downloads the matching Mach-O helper before copying and signing it.
- iOS local: `flutter pub get` and `flutter build ios`; the Podfile downloads and unpacks `Fnp2p.xcframework` before CocoaPods links it.
- GitHub Actions: `build-validation.yml` and `build-release.yml` call the same Dart fetcher explicitly before each platform build. `build-release.yml` keeps iOS independent from the publish gate, while macOS still produces the dmg and zip.

The fetcher can also be run directly for diagnostics:

~~~powershell
dart run tool/fetch_p2p_core.dart --target android --arch arm64
dart run tool/fetch_p2p_core.dart --target android --arch arm
dart run tool/fetch_p2p_core.dart --target android --arch amd64
dart run tool/fetch_p2p_core.dart --target windows
dart run tool/fetch_p2p_core.dart --target linux
dart run tool/fetch_p2p_core.dart --target macos
dart run tool/fetch_p2p_core.dart --target ios
~~~

Avoid committing these binaries directly or through Git LFS. Removing them from Git keeps normal source changes small; the artifacts can be rebuilt or downloaded again from the core release. Missing artifacts fail clearly in Gradle, CMake, Podfile, and the desktop runtime instead of silently loading an older core.
