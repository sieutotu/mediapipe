#!/bin/bash
# =============================================================================
# build_opencv_x86_64.sh
# Build a minimal static OpenCV for x86_64 (Intel Mac cross-compile from arm64)
# Output: /tmp/opencv_x86_64_install/
# =============================================================================
set -euo pipefail

OPENCV_VERSION="4.13.0"
BUILD_DIR="/tmp/opencv_build"
INSTALL_DIR="/tmp/opencv_x86_64_install"

echo "============================================================"
echo "  Building OpenCV $OPENCV_VERSION for x86_64 (Intel)"
echo "============================================================"

# Check source
if [ ! -d "${BUILD_DIR}/opencv-${OPENCV_VERSION}" ]; then
  echo "[!] OpenCV source not found at ${BUILD_DIR}/opencv-${OPENCV_VERSION}"
  echo "    Run: cd /tmp/opencv_build && curl -fsSL https://github.com/opencv/opencv/archive/${OPENCV_VERSION}.tar.gz | tar xz"
  exit 1
fi

mkdir -p "${BUILD_DIR}/build_x86_64"
cd "${BUILD_DIR}/build_x86_64"

echo ""
echo "  Configuring cmake..."
cmake "../opencv-${OPENCV_VERSION}" \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_OSX_ARCHITECTURES=x86_64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 \
  -DCMAKE_INSTALL_PREFIX="$INSTALL_DIR" \
  -DBUILD_LIST=core,imgproc,imgcodecs,calib3d,features2d,highgui,video,videoio \
  -DWITH_FFMPEG=OFF \
  -DWITH_QT=OFF \
  -DWITH_OPENEXR=OFF \
  -DWITH_VTK=OFF \
  -DWITH_TBB=OFF \
  -DWITH_OPENMP=OFF \
  -DWITH_ITT=OFF \
  -DWITH_JASPER=OFF \
  -DWITH_OPENJPEG=OFF \
  -DWITH_WEBP=OFF \
  -DBUILD_TESTS=OFF \
  -DBUILD_PERF_TESTS=OFF \
  -DBUILD_EXAMPLES=OFF \
  -DBUILD_DOCS=OFF \
  -DBUILD_PROTOBUF=OFF \
  -DOPENCV_GENERATE_PKGCONFIG=OFF \
  -DENABLE_NEON=OFF \
  -DCPU_BASELINE="" \
  -DCPU_DISPATCH="" \
  -DWITH_KLEIDICV=OFF \
  -DBUILD_KLEIDICV=OFF \
  -DBUILD_opencv_apps=OFF \
  -DWITH_GSTREAMER=OFF 2>&1

echo ""
echo "  Building (this takes ~10-15 min)..."
make -j$(sysctl -n hw.logicalcpu) 2>&1
make install 2>&1

echo ""
echo "[✓] OpenCV x86_64 installed at: $INSTALL_DIR"
echo "  Libraries:"
ls "$INSTALL_DIR/lib/libopencv_core.a" 2>/dev/null && echo "    libopencv_core.a ✓"
ls "$INSTALL_DIR/include/opencv4/opencv2/core/version.hpp" 2>/dev/null && echo "    headers ✓"
