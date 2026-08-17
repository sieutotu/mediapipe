#!/usr/bin/env bash
# Copyright 2026 The MediaPipe Authors. All Rights Reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

set -e

# Define directories
MPP_ROOT_DIR=$(git rev-parse --show-toplevel)
cd "${MPP_ROOT_DIR}"

FRAMEWORK_NAME="MediaPipeTasksVision"
OUT_DIR="${MPP_ROOT_DIR}/${FRAMEWORK_NAME}.framework"

echo "=== Cleaning and Preparing Output Directory ==="
rm -rf "${OUT_DIR}"
mkdir -p "${OUT_DIR}/Headers"
mkdir -p "${OUT_DIR}/Modules"

echo "=== Building MediaPipeTasksVisionMac for macOS (arm64) ==="
bazel build -c opt --apple_platform_type=macos --cpu=darwin_arm64 \
  //mediapipe/tasks/ios:MediaPipeTasksVisionMac \
  //mediapipe/tasks/ios:MediaPipeTasksVisionHeaders

echo "=== Building ALL CC Proto Libraries ==="
# IMPORTANT: Bazel does NOT compile cc_proto_library targets when building
# an objc_library that depends on them — they must be built explicitly.
# Without this, all mediapipe proto-generated C++ symbols will be undefined at link time.
# We dynamically discover all cc_proto targets to avoid hardcoding a list that goes stale.
ALL_CC_PROTO=$(bazel query 'filter(".*_cc_proto$", kind(".*", //mediapipe/...))' \
  --keep_going 2>/dev/null | grep -v "_java_\|_android_\|_py_" | tr '\n' ' ')

PROTO_COUNT=$(echo "${ALL_CC_PROTO}" | wc -w | tr -d ' ')
echo "Found ${PROTO_COUNT} mediapipe cc_proto targets to build..."

# Build all proto targets; --keep_going so we don't stop on any optional failures
bazel build -c opt --apple_platform_type=macos --cpu=darwin_arm64 \
  --keep_going \
  ${ALL_CC_PROTO} 2>&1 | grep -E "^(INFO|ERROR|WARNING)" | tail -5

echo "=== Building Google Protobuf Well-Known Types ==="
# google::protobuf::Any (and other well-known types) are also NOT compiled
# until the cc_proto_library targets from @com_google_protobuf are explicitly built.
bazel build -c opt --apple_platform_type=macos --cpu=darwin_arm64 \
  @com_google_protobuf//:any_cc_proto \
  @com_google_protobuf//:api_cc_proto \
  @com_google_protobuf//:duration_cc_proto \
  @com_google_protobuf//:empty_cc_proto \
  @com_google_protobuf//:field_mask_cc_proto \
  @com_google_protobuf//:source_context_cc_proto \
  @com_google_protobuf//:struct_cc_proto \
  @com_google_protobuf//:timestamp_cc_proto \
  @com_google_protobuf//:type_cc_proto \
  @com_google_protobuf//:wrappers_cc_proto \
  2>&1 | grep -E "^(INFO|ERROR|WARNING)" | tail -3

echo "=== Building SentencePiece + TensorFlow External Proto Targets ==="
# SentencePiece proto types (sentencepiece::ModelProto, SentencePieceText, TrainerSpec, etc.)
# and TensorFlow framework types (tensorflow::DataType) need to be compiled explicitly.
bazel build -c opt --apple_platform_type=macos --cpu=darwin_arm64 \
  @com_google_sentencepiece//:sentencepiece_cc_proto \
  @com_google_sentencepiece//:sentencepiece_model_cc_proto \
  @org_tensorflow//tensorflow/core/framework:types_proto_cc_impl \
  2>&1 | grep -E "^(INFO|ERROR|WARNING)" | tail -3

echo "=== Collecting Object Files from All Dependencies ==="
# IMPORTANT: Use the explicit opt-config output directory.
# Do NOT use $(readlink bazel-bin) -- bazel-bin may point to a different config
# (e.g. fastbuild) if other bazel commands ran after the build.
# The opt config always lives at: bazel-out/darwin_arm64-opt/bin
BAZEL_ROOT_LINK="${MPP_ROOT_DIR}/bazel-out"
# Resolve the workspace symlink to the real path
BAZEL_WORKSPACE_REAL=$(readlink "${MPP_ROOT_DIR}/bazel-out" 2>/dev/null || echo "${MPP_ROOT_DIR}/bazel-out")
# Strip the trailing /bazel-out from the execroot path if needed
OPT_BIN_DIR="${BAZEL_WORKSPACE_REAL}/../bazel-out/darwin_arm64-opt/bin"
# Normalize the path
OPT_BIN_DIR=$(python3 -c "import os; print(os.path.realpath('${OPT_BIN_DIR}'))" 2>/dev/null || \
              realpath "${OPT_BIN_DIR}" 2>/dev/null || \
              echo "${BAZEL_WORKSPACE_REAL}/darwin_arm64-opt/bin")

# Fallback: find the opt bin path via Bazel's own output_base
if [ ! -d "${OPT_BIN_DIR}" ]; then
  OPT_BIN_DIR=$(bazel info output_path 2>/dev/null)/darwin_arm64-opt/bin
fi

echo "OPT bin dir: ${OPT_BIN_DIR}"

# Collect ALL .o files — mediapipe + external (absl, tflite, xnnpack, flatbuffers, ruy, etc.)
#
# TWO-PASS DEDUPLICATION STRATEGY:
#
# Pass 1 (path-based exclusion) — for ALL .o files:
#   Bazel sometimes fetches the same library under two different external repo names:
#     - com_github_glog_glog AND com_github_glog_glog_no_gflags (same glog source)
#     - zlib AND zlib~ (same zlib, bzlmod managed)
#   Exclude the secondary copies. CRITICAL: DO NOT use basename-dedup for non-.pb.o files
#   because different libraries (ruy, absl, flatbuffers, tflite) can have files with the
#   same basename but DIFFERENT symbols (e.g. blocking_counter.o, util.o).
#
# Pass 2 (basename dedup) — ONLY for .pb.o files:
#   Proto-generated .pb.cc files compiled by DIFFERENT Bazel BUILD rules from the SAME .proto
#   file produce IDENTICAL generated code (same AddDescriptors, same _table_, same class).
#   Including both copies causes TWO AddDescriptors() to run for the same proto type at startup,
#   which corrupts TcParser's aux entry table → EXC_BAD_ACCESS crash in TcParser::FastMtR1.
#   Examples: face_geometry.pb.o in tasks/cc/vision AND modules/face_geometry — same proto file.
#   For .pb.o files it is SAFE to dedup by basename because same basename = same proto source.
FILELIST=$(mktemp /tmp/mediapipe_all_XXXXXX.txt)
ALL_O=$(mktemp /tmp/mediapipe_raw_XXXXXX.txt)

# Collect all .o files with path-based exclusion of known duplicate external repos
find "${OPT_BIN_DIR}" -name "*.o" 2>/dev/null | \
  grep -v "/external/com_github_glog_glog_no_gflags/" | \
  grep -v "/external/zlib~/" \
  > "${ALL_O}"

# Keep all .o files as-is!
# Note: Do NOT use basename-based deduplication for .pb.o files. The 8 duplicate pb.o
# basenames in MediaPipe actually represent completely different messages in different
# namespaces and packages (e.g. mediapipe::tasks::TensorsToSegmentationCalculatorOptions
# vs mediapipe::TensorsToSegmentationCalculatorOptions), so they do not conflict and are
# all required to avoid undefined symbol errors at link time.
cat "${ALL_O}" >> "${FILELIST}"

rm -f "${ALL_O}"

PB_TOTAL=$(grep -c "\.pb\.o$" "${FILELIST}" || true)
TOTAL=$(wc -l < "${FILELIST}" | tr -d ' ')
echo "Found ${TOTAL} object files after dedup (${PB_TOTAL} unique .pb.o, rest: all libs preserved)"

if [ "${TOTAL}" -eq 0 ]; then
  echo "Error: No compiled objects found in ${OPT_BIN_DIR}"
  echo "Make sure the bazel build above completed successfully with -c opt."
  rm -f "${FILELIST}"
  exit 1
fi

echo "Merging into framework binary (may take ~30s for 2000+ files)..."
libtool -static -filelist "${FILELIST}" -o "${OUT_DIR}/${FRAMEWORK_NAME}" 2>&1 | \
  grep -v "^/private\|^/Users" | grep -E "error:|warning:" | head -20
rm -f "${FILELIST}"

echo "=== Adding ICU Stub for _uprv_getICUData_conversion ==="
# Bazel's external/icu (v69) compiles udata.o which references this symbol,
# but the ICU conversion data package is NOT in the Bazel build.
# The stub returns NULL — safe for vision tasks (PoseLandmarker, etc.)
# that do not use ICU charset conversion functionality.
ICU_STUB_SRC="/tmp/mediapipe_icu_stub.c"
ICU_STUB_OBJ="/tmp/mediapipe_icu_stub.o"
cat > "${ICU_STUB_SRC}" << 'ICUSTUB'
/* ICU stub: uprv_getICUData_conversion returns NULL (no charset conversion data).
   Safe for MediaPipe Vision tasks which do not use ICU charset conversion. */
const void* uprv_getICUData_conversion(void) { return (void*)0; }
ICUSTUB
clang -target arm64-apple-macos13.0 -c "${ICU_STUB_SRC}" -o "${ICU_STUB_OBJ}"
# Merge stub into the framework binary
FRAMEWORK_BINARY="${OUT_DIR}/${FRAMEWORK_NAME}"
libtool -static "${FRAMEWORK_BINARY}" "${ICU_STUB_OBJ}" -o "${FRAMEWORK_BINARY}.new" 2>/dev/null
mv "${FRAMEWORK_BINARY}.new" "${FRAMEWORK_BINARY}"
rm -f "${ICU_STUB_SRC}" "${ICU_STUB_OBJ}"
echo "ICU stub added ✓"

echo "Binary size: $(ls -lh "${OUT_DIR}/${FRAMEWORK_NAME}" | awk '{print $5}')"

echo "=== Generating module.modulemap ==="
cat > "${OUT_DIR}/Modules/module.modulemap" <<EOF
framework module ${FRAMEWORK_NAME} {
    umbrella header "${FRAMEWORK_NAME}.h"
    export *
    module * { export * }
}
EOF

echo "=== Copying Headers ==="
# Copy stripped headers generated by Bazel
cp bazel-out/darwin_arm64-opt/bin/mediapipe/tasks/ios/*.h "${OUT_DIR}/Headers/"

# Copy additional headers that are imported by the above but not output by Bazel's strip rule.
# MPPCoreRunningMode.h is imported by MPPRunningMode.h but lives in ios/core/sources/.
cp mediapipe/tasks/ios/core/sources/MPPCoreRunningMode.h "${OUT_DIR}/Headers/"

echo "=== Generating Flat Umbrella Header ==="
# The umbrella header must use flat <FrameworkName/Header.h> style imports
# so Xcode/Clang can resolve them from the framework's Headers/ directory.
cat > "${OUT_DIR}/Headers/${FRAMEWORK_NAME}.h" <<EOF
#ifndef MediaPipeTasksVision_h
#define MediaPipeTasksVision_h

#import <MediaPipeTasksVision/MPPBaseOptions.h>
#import <MediaPipeTasksVision/MPPCategory.h>
#import <MediaPipeTasksVision/MPPClassificationResult.h>
#import <MediaPipeTasksVision/MPPClassifierOptions.h>
#import <MediaPipeTasksVision/MPPDetection.h>
#import <MediaPipeTasksVision/MPPEmbedding.h>
#import <MediaPipeTasksVision/MPPEmbeddingResult.h>
#import <MediaPipeTasksVision/MPPLandmark.h>
#import <MediaPipeTasksVision/MPPRegionOfInterest.h>
#import <MediaPipeTasksVision/MPPConnection.h>
#import <MediaPipeTasksVision/MPPCommon.h>
#import <MediaPipeTasksVision/MPPTaskOptions.h>
#import <MediaPipeTasksVision/MPPTaskResult.h>
#import <MediaPipeTasksVision/MPPImage.h>
#import <MediaPipeTasksVision/MPPMask.h>
#import <MediaPipeTasksVision/MPPRunningMode.h>
#import <MediaPipeTasksVision/MPPFaceDetector.h>
#import <MediaPipeTasksVision/MPPFaceDetectorOptions.h>
#import <MediaPipeTasksVision/MPPFaceDetectorResult.h>
#import <MediaPipeTasksVision/MPPFaceLandmarker.h>
#import <MediaPipeTasksVision/MPPFaceLandmarkerOptions.h>
#import <MediaPipeTasksVision/MPPFaceLandmarkerResult.h>
#import <MediaPipeTasksVision/MPPImageClassifier.h>
#import <MediaPipeTasksVision/MPPImageClassifierOptions.h>
#import <MediaPipeTasksVision/MPPImageClassifierResult.h>
#import <MediaPipeTasksVision/MPPImageEmbedder.h>
#import <MediaPipeTasksVision/MPPImageEmbedderOptions.h>
#import <MediaPipeTasksVision/MPPImageEmbedderResult.h>
#import <MediaPipeTasksVision/MPPImageSegmenter.h>
#import <MediaPipeTasksVision/MPPImageSegmenterOptions.h>
#import <MediaPipeTasksVision/MPPImageSegmenterResult.h>
#import <MediaPipeTasksVision/MPPInteractiveSegmenter.h>
#import <MediaPipeTasksVision/MPPInteractiveSegmenterOptions.h>
#import <MediaPipeTasksVision/MPPInteractiveSegmenterResult.h>
#import <MediaPipeTasksVision/MPPHandLandmarker.h>
#import <MediaPipeTasksVision/MPPHandLandmarkerOptions.h>
#import <MediaPipeTasksVision/MPPHandLandmarkerResult.h>
#import <MediaPipeTasksVision/MPPHolisticLandmarker.h>
#import <MediaPipeTasksVision/MPPHolisticLandmarkerOptions.h>
#import <MediaPipeTasksVision/MPPHolisticLandmarkerResult.h>
#import <MediaPipeTasksVision/MPPGestureRecognizer.h>
#import <MediaPipeTasksVision/MPPGestureRecognizerOptions.h>
#import <MediaPipeTasksVision/MPPGestureRecognizerResult.h>
#import <MediaPipeTasksVision/MPPObjectDetector.h>
#import <MediaPipeTasksVision/MPPObjectDetectorOptions.h>
#import <MediaPipeTasksVision/MPPObjectDetectorResult.h>
#import <MediaPipeTasksVision/MPPPoseLandmarker.h>
#import <MediaPipeTasksVision/MPPPoseLandmarkerOptions.h>
#import <MediaPipeTasksVision/MPPPoseLandmarkerResult.h>

#endif /* MediaPipeTasksVision_h */
EOF

echo "=== Framework Assembled Successfully ==="
echo "Output: ${OUT_DIR}"
ls -la "${OUT_DIR}"
