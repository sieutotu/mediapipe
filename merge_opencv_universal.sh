#!/usr/bin/env bash
# Merges the two per-arch static OpenCV trees that build_opencv_static.sh
# produces into the single universal tree WORKSPACE's `macos_opencv` points at.
#
# One tree rather than two because Bazel's new_local_repository takes a literal
# path, so --config=darwin_arm64 and --config=darwin_x86_64 both resolve to the
# same one and the archives inside have to carry both slices.
#
# Usage: merge_opencv_universal.sh [dest]   (default: $HOME/opencv_static_universal)

set -euo pipefail

ARM="/tmp/opencv_arm64_install"
X86="/tmp/opencv_x86_64_install"
DEST="${1:-$HOME/opencv_static_universal}"

for d in "$ARM" "$X86"; do
  [ -d "$d" ] || { echo "missing $d — run build_opencv_static.sh first" >&2; exit 1; }
done

rm -rf "$DEST"
mkdir -p "$DEST/lib/opencv4/3rdparty"

# Headers are arch independent.
cp -R "$ARM/include" "$DEST/include"

merge_dir() {
  local rel="$1"
  for a in "$ARM/$rel"/*.a; do
    [ -e "$a" ] || continue
    local name x86_counterpart
    name=$(basename "$a")
    x86_counterpart="$X86/$rel/$name"
    if [ -f "$x86_counterpart" ]; then
      lipo -create "$a" "$x86_counterpart" -output "$DEST/$rel/$name"
    else
      # libtegra_hal.a is arm64 only; the x86_64 link simply never asks for it.
      cp "$a" "$DEST/$rel/$name"
      echo "    (arm64 only) $name"
    fi
  done
}

echo "==> merging lib/"
merge_dir "lib"
echo "==> merging lib/opencv4/3rdparty/"
merge_dir "lib/opencv4/3rdparty"

echo
echo "universal tree: $DEST"
echo "archives: $(find "$DEST" -name '*.a' | wc -l | tr -d ' ')"
echo
echo "Point WORKSPACE's macos_opencv path at it if it is not there already."
