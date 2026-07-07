#!/bin/bash
# =============================================================================
# build_and_sign_dylib.sh
#
# Build libmediapipe_ffi.dylib as a Universal Binary (arm64 + x86_64)
# using Bazel, then sign it with your Apple Developer certificate so it
# passes Hardened Runtime Library Validation on TestFlight & App Store.
#
# Usage:
#   ./build_and_sign_dylib.sh [SIGNING_IDENTITY]
#
# Examples:
#   ./build_and_sign_dylib.sh
#       -> lists available identities for you to pick
#
#   ./build_and_sign_dylib.sh "Apple Distribution: Your Name (TEAMID)"
#       -> builds universal binary + signs with the specified identity
#
# Requirements:
#   - Bazel 7.4.1 (via Bazelisk or matching .bazelversion)
#   - Xcode Command Line Tools
#   - OpenCV installed via Homebrew (brew install opencv)
#   - A valid Apple Developer certificate in your Keychain
# =============================================================================

set -euo pipefail

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BAZEL_TARGET="//mediapipe/tasks/cc/vision/pose_landmarker:libmediapipe_ffi.dylib"
BUILT_DYLIB_PATH="bazel-bin/mediapipe/tasks/cc/vision/pose_landmarker/libmediapipe_ffi.dylib"
OUTPUT_DIR="${SCRIPT_DIR}/output"
OUTPUT_ARM64="${OUTPUT_DIR}/libmediapipe_ffi_arm64.dylib"
OUTPUT_X86_64="${OUTPUT_DIR}/libmediapipe_ffi_x86_64.dylib"
OUTPUT_DYLIB="${OUTPUT_DIR}/libmediapipe_ffi.dylib"

# Destination in Flutter project
FLUTTER_PROJECT_DIR="${SCRIPT_DIR}/../Developer/Project/Flutter/poscura-app"
FLUTTER_DEST="${FLUTTER_PROJECT_DIR}/macos/Mediapipe/libmediapipe_ffi.dylib"

# ---------------------------------------------------------------------------
# Step 0: Resolve signing identity
# ---------------------------------------------------------------------------
SIGNING_IDENTITY="${1:-}"

if [ -z "$SIGNING_IDENTITY" ]; then
  echo ""
  echo "============================================================"
  echo "  No signing identity specified."
  echo "  Available identities in your Keychain:"
  echo "============================================================"
  security find-identity -v -p codesigning | grep -E "Developer|Distribution" || true
  echo ""
  echo "Usage:"
  echo "  ./build_and_sign_dylib.sh \"Apple Distribution: Your Name (TEAMID)\""
  echo ""
  echo "-> Proceeding with ad-hoc signing ('-') for now."
  SIGNING_IDENTITY="-"
fi

mkdir -p "$OUTPUT_DIR"

# ---------------------------------------------------------------------------
# Step 1: Build arm64
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Step 1: Building arm64 slice"
echo "============================================================"
cd "$SCRIPT_DIR"

bazel build \
  --config=darwin_arm64 \
  --apple_platform_type=macos \
  --macos_minimum_os=13.0 \
  --compilation_mode=opt \
  "$BAZEL_TARGET"

cp "$BUILT_DYLIB_PATH" "$OUTPUT_ARM64"
echo "[✓] arm64 built: $OUTPUT_ARM64"

# ---------------------------------------------------------------------------
# Step 2: Build x86_64
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Step 2: Building x86_64 slice (Intel)"
echo "============================================================"

# Pre-download arm_neon_2_x86_sse (needed for Intel TF build) via curl
# because Bazel's Java downloader may be network-blocked.
DISTDIR="/tmp/bazel_distdir"
NEON_FILE="a15b489e1222b2087007546b4912e21293ea86ff.tar.gz"
NEON_SHA="019fbc7ec25860070a1d90e12686fc160cfb33e22aa063c80f52b363f1361e9d"
mkdir -p "$DISTDIR"
if [ ! -f "${DISTDIR}/${NEON_FILE}" ] || \
   [ "$(shasum -a 256 "${DISTDIR}/${NEON_FILE}" | awk '{print $1}')" != "$NEON_SHA" ]; then
  echo "  Downloading arm_neon_2_x86_sse..."
  curl -fsSL \
    "https://github.com/intel/ARM_NEON_2_x86_SSE/archive/${NEON_FILE}" \
    -o "${DISTDIR}/${NEON_FILE}"
  echo "  [✓] Downloaded."
else
  echo "  [✓] arm_neon_2_x86_sse already cached."
fi

bazel build \
  --config=darwin_x86_64 \
  --apple_platform_type=macos \
  --macos_minimum_os=13.0 \
  --compilation_mode=opt \
  --distdir="$DISTDIR" \
  --override_repository=macos_opencv=/tmp/opencv_x86_64_install \
  "$BAZEL_TARGET"

cp "$BUILT_DYLIB_PATH" "$OUTPUT_X86_64"
echo "[✓] x86_64 built: $OUTPUT_X86_64"

# ---------------------------------------------------------------------------
# Step 3: Create Universal Binary (fat binary)
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Step 3: Creating Universal Binary (arm64 + x86_64)"
echo "============================================================"

lipo -create "$OUTPUT_ARM64" "$OUTPUT_X86_64" -output "$OUTPUT_DYLIB"
lipo -info "$OUTPUT_DYLIB"
echo "[✓] Universal binary created: $OUTPUT_DYLIB"

# ---------------------------------------------------------------------------
# Step 4: Verify install name (@rpath)
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Step 4: Verifying install name"
echo "============================================================"
INSTALL_NAME=$(otool -D "$OUTPUT_DYLIB" | tail -1)
echo "  Install name: $INSTALL_NAME"

if [[ "$INSTALL_NAME" != "@rpath/libmediapipe_ffi.dylib" ]]; then
  echo "  [!] Fixing install name to @rpath/libmediapipe_ffi.dylib"
  install_name_tool -id "@rpath/libmediapipe_ffi.dylib" "$OUTPUT_DYLIB"
  echo "  [✓] Fixed."
else
  echo "  [✓] Install name is correct."
fi

# ---------------------------------------------------------------------------
# Step 5: Code sign
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Step 5: Code signing"
echo "  Identity: $SIGNING_IDENTITY"
echo "============================================================"

if [ "$SIGNING_IDENTITY" = "-" ]; then
  codesign --force --sign - "$OUTPUT_DYLIB"
  echo "[!] Signed with ad-hoc. Will NOT pass Library Validation."
else
  # Note: --timestamp omitted intentionally.
  # Xcode will re-sign with full timestamp during archive (CodeSignOnCopy).
  codesign \
    --force \
    --sign "$SIGNING_IDENTITY" \
    --options runtime \
    "$OUTPUT_DYLIB"
  echo "[✓] Signed with Hardened Runtime."
fi

# ---------------------------------------------------------------------------
# Step 6: Verify signature
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Step 6: Verifying signature"
echo "============================================================"
codesign -dv "$OUTPUT_DYLIB" 2>&1 | grep -E "Identifier|TeamIdentifier|Signature|flags"

# ---------------------------------------------------------------------------
# Step 7: Deploy to Flutter project
# ---------------------------------------------------------------------------
echo ""
echo "============================================================"
echo "  Step 7: Deploying to Flutter project"
echo "============================================================"

if [ -d "$FLUTTER_PROJECT_DIR" ]; then
  cp "$OUTPUT_DYLIB" "$FLUTTER_DEST"
  echo "[✓] Deployed to: $FLUTTER_DEST"
  lipo -info "$FLUTTER_DEST"
else
  echo "[!] Flutter project not found at: $FLUTTER_PROJECT_DIR"
  echo "    Copy manually:"
  echo "    cp '$OUTPUT_DYLIB' <your-flutter-project>/macos/Mediapipe/libmediapipe_ffi.dylib"
fi

# Cleanup intermediate slices
rm -f "$OUTPUT_ARM64" "$OUTPUT_X86_64"

echo ""
echo "============================================================"
echo "  All done!"
echo ""
echo "  Universal binary: $OUTPUT_DYLIB"
if [ -d "$FLUTTER_PROJECT_DIR" ]; then
  echo "  Deployed:         $FLUTTER_DEST"
fi
echo "============================================================"
