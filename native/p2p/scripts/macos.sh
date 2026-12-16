#!/bin/sh
set -eu
raw_arch="${CURRENT_ARCH:-}"
case "$raw_arch" in
  arm64) arch=arm64 ;;
  x86_64) arch=amd64 ;;
  *)
    raw_arch="${NATIVE_ARCH_ACTUAL:-}"
    case "$raw_arch" in
      arm64) arch=arm64 ;;
      x86_64) arch=amd64 ;;
      *)
        raw_arch="$(uname -m)"
        case "$raw_arch" in
          arm64) arch=arm64 ;;
          x86_64) arch=amd64 ;;
          *) echo "Unsupported P2P helper architecture: $raw_arch" >&2; exit 1 ;;
        esac
        ;;
    esac
    ;;
esac
app_root="$SRCROOT/.."
dart="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"
"$dart" run "$app_root/tool/fetch_p2p_core.dart" --target macos --arch "$arch"
source="$SRCROOT/../native/p2p/fnp2p-darwin-${arch}"
helper="$TARGET_BUILD_DIR/$EXECUTABLE_FOLDER_PATH/fn-p2p"
if [ ! -f "$source" ]; then
  echo "Missing $source after fetching the latest P2P release." >&2
  exit 1
fi
cp "$source" "$helper"
chmod +x "$helper"
if [ "${CODE_SIGNING_ALLOWED:-NO}" = "YES" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  /usr/bin/codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --options runtime "$helper"
fi
