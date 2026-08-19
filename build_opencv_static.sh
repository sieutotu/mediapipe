#!/bin/bash
# Static OpenCV for one arch. Static because the archives end up inside an app
# and must not depend on /opt/homebrew at runtime.
#
# WITH_OPENEXR=OFF is not optional. Left on, cmake finds Homebrew's OpenEXR at
# configure time and compiles grfmt_exr.cpp, but no static OpenEXR ends up in
# 3rdparty/ to satisfy it. Nothing notices until the app force loads the graph
# library, at which point the link dies on ~99 undefined Imf_3_4:: symbols from
# an image codec nothing here ever uses.
#
# Usage:
#   ./build_opencv_static.sh arm64
#   ./build_opencv_static.sh x86_64
#
# Then merge both into the fat tree that WORKSPACE's `macos_opencv` points at
# (lipo -create each lib/*.a and lib/opencv4/3rdparty/*.a; libtegra_hal.a is
# arm64-only and is copied as-is, the x86_64 link simply skips it).
#
# Requires the source first:
#   mkdir -p /tmp/opencv_build && cd /tmp/opencv_build && \
#     curl -fsSL https://github.com/opencv/opencv/archive/4.13.0.tar.gz | tar xz
set -euo pipefail
ARCH="$1"
OPENCV_VERSION="4.13.0"
SRC="/tmp/opencv_build/opencv-${OPENCV_VERSION}"
BUILD="/tmp/opencv_build/build_${ARCH}"
INSTALL="/tmp/opencv_${ARCH}_install"

[ -d "$SRC" ] || { echo "missing source $SRC"; exit 1; }
mkdir -p "$BUILD" && cd "$BUILD"

NEON=OFF
[ "$ARCH" = "arm64" ] && NEON=ON

cmake "$SRC" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 \
  -DCMAKE_INSTALL_PREFIX="$INSTALL" \
  -DBUILD_LIST=core,imgproc,imgcodecs,calib3d,features2d,highgui,video,videoio \
  -DWITH_TBB=OFF -DWITH_OPENMP=OFF -DWITH_ITT=OFF \
  -DWITH_JASPER=OFF -DWITH_OPENJPEG=OFF -DWITH_WEBP=OFF \
  -DWITH_OPENEXR=OFF \
  -DBUILD_TESTS=OFF -DBUILD_PERF_TESTS=OFF -DBUILD_EXAMPLES=OFF \
  -DBUILD_DOCS=OFF -DBUILD_PROTOBUF=OFF -DOPENCV_GENERATE_PKGCONFIG=OFF \
  -DENABLE_NEON=$NEON -DCPU_BASELINE="" -DCPU_DISPATCH="" \
  -DWITH_KLEIDICV=OFF -DBUILD_KLEIDICV=OFF \
  -DBUILD_opencv_apps=OFF -DWITH_GSTREAMER=OFF > /tmp/opencv_${ARCH}_cmake.log 2>&1

make -j$(sysctl -n hw.logicalcpu) > /tmp/opencv_${ARCH}_make.log 2>&1
make install >> /tmp/opencv_${ARCH}_make.log 2>&1

echo "[$ARCH] installed:"
ls "$INSTALL/lib/"*.a | head -12
echo "[$ARCH] 3rdparty:"
ls "$INSTALL/lib/opencv4/3rdparty/"*.a 2>/dev/null | head -12
