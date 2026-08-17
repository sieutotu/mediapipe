/* Copyright 2026 The MediaPipe Authors. All Rights Reserved.
   C API FFI Wrapper for MediaPipe PoseLandmarker */

#include <memory>
#include <string>
#include <vector>
#include "mediapipe/tasks/cc/core/base_options.h"
#include "mediapipe/tasks/cc/vision/pose_landmarker/pose_landmarker.h"
#include "mediapipe/framework/formats/image_frame.h"
#include "mediapipe/framework/formats/image.h"

#define EXPORT __attribute__((visibility("default")))

extern "C" {

struct FfiPoseLandmark {
    float x;
    float y;
    float z;
    float visibility;
    float presence;
};

struct FfiPoseLandmarkerResult {
    int num_poses;
    FfiPoseLandmark* pose_landmarks;        // Array of size num_poses * 33
    FfiPoseLandmark* pose_world_landmarks;  // Array of size num_poses * 33
};

// delegate: 0 = CPU, 1 = GPU.
//
// Left unset, BaseOptions defaults to CPU (see base_options.h), which is why
// every FFI caller has been running on CPU even though GPU support is compiled
// in. GPU is real on iOS, where GpuBuffer is CVPixelBuffer backed and the Metal
// path is intact; on macOS the Metal converters in this tree bail out to CPU on
// purpose, so asking for GPU there buys nothing.
EXPORT void* create_pose_landmarker(
    const char* model_path,
    int running_mode, // 0 = IMAGE, 1 = VIDEO
    float min_pose_detection_confidence,
    float min_pose_presence_confidence,
    float min_tracking_confidence,
    int num_poses,
    int delegate) {
    
    auto options = std::make_unique<mediapipe::tasks::vision::pose_landmarker::PoseLandmarkerOptions>();
    options->base_options.model_asset_path = model_path;
    options->base_options.delegate =
        delegate == 1
            ? mediapipe::tasks::core::BaseOptions::Delegate::GPU
            : mediapipe::tasks::core::BaseOptions::Delegate::CPU;
    
    if (running_mode == 1) {
        options->running_mode = mediapipe::tasks::vision::core::RunningMode::VIDEO;
    } else {
        options->running_mode = mediapipe::tasks::vision::core::RunningMode::IMAGE;
    }
    
    options->min_pose_detection_confidence = min_pose_detection_confidence;
    options->min_pose_presence_confidence = min_pose_presence_confidence;
    options->min_tracking_confidence = min_tracking_confidence;
    options->num_poses = num_poses;
    options->output_segmentation_masks = false;

    auto landmarker_or = mediapipe::tasks::vision::pose_landmarker::PoseLandmarker::Create(std::move(options));
    if (!landmarker_or.ok()) {
        return nullptr;
    }
    
    return static_cast<void*>(landmarker_or.value().release());
}

EXPORT FfiPoseLandmarkerResult* detect_pose(
    void* landmarker_ptr,
    const uint8_t* rgba_data,
    int width,
    int height,
    int stride,
    int running_mode,
    int64_t timestamp_ms) {
    
    if (!landmarker_ptr || !rgba_data) return nullptr;
    
    auto* landmarker = static_cast<mediapipe::tasks::vision::pose_landmarker::PoseLandmarker*>(landmarker_ptr);
    
    // Copy the raw pixels into an ImageFrame
    auto image_frame = std::make_unique<mediapipe::ImageFrame>(
        mediapipe::ImageFormat::SRGBA,
        width,
        height,
        stride > 0 ? stride : width * 4,
        const_cast<uint8_t*>(rgba_data),
        mediapipe::ImageFrame::PixelDataDeleter::kNone
    );
    
    mediapipe::Image image(std::move(image_frame));
    
    absl::StatusOr<mediapipe::tasks::vision::pose_landmarker::PoseLandmarkerResult> result_or;
    if (running_mode == 1) {
        result_or = landmarker->DetectForVideo(image, timestamp_ms);
    } else {
        result_or = landmarker->Detect(image);
    }
    
    if (!result_or.ok()) {
        return nullptr;
    }
    
    const auto& res = result_or.value();
    int num_poses = res.pose_landmarks.size();
    
    auto* ffi_result = new FfiPoseLandmarkerResult();
    ffi_result->num_poses = num_poses;
    ffi_result->pose_landmarks = nullptr;
    ffi_result->pose_world_landmarks = nullptr;
    
    if (num_poses > 0) {
        ffi_result->pose_landmarks = new FfiPoseLandmark[num_poses * 33];
        ffi_result->pose_world_landmarks = new FfiPoseLandmark[num_poses * 33];
        
        for (int p = 0; p < num_poses; ++p) {
            const auto& landmarks = res.pose_landmarks[p].landmarks;
            const auto& world_landmarks = res.pose_world_landmarks[p].landmarks;
            
            int lm_count = std::min(33, static_cast<int>(landmarks.size()));
            for (int i = 0; i < lm_count; ++i) {
                int index = p * 33 + i;
                
                ffi_result->pose_landmarks[index].x = landmarks[i].x;
                ffi_result->pose_landmarks[index].y = landmarks[i].y;
                ffi_result->pose_landmarks[index].z = landmarks[i].z;
                ffi_result->pose_landmarks[index].visibility = landmarks[i].visibility.value_or(0.0f);
                ffi_result->pose_landmarks[index].presence = landmarks[i].presence.value_or(0.0f);
            }
            
            int wlm_count = std::min(33, static_cast<int>(world_landmarks.size()));
            for (int i = 0; i < wlm_count; ++i) {
                int index = p * 33 + i;
                
                ffi_result->pose_world_landmarks[index].x = world_landmarks[i].x;
                ffi_result->pose_world_landmarks[index].y = world_landmarks[i].y;
                ffi_result->pose_world_landmarks[index].z = world_landmarks[i].z;
                ffi_result->pose_world_landmarks[index].visibility = world_landmarks[i].visibility.value_or(0.0f);
                ffi_result->pose_world_landmarks[index].presence = world_landmarks[i].presence.value_or(0.0f);
            }
        }
    }
    
    return ffi_result;
}

EXPORT void free_pose_landmarker_result(FfiPoseLandmarkerResult* result) {
    if (result) {
        if (result->pose_landmarks) {
            delete[] result->pose_landmarks;
        }
        if (result->pose_world_landmarks) {
            delete[] result->pose_world_landmarks;
        }
        delete result;
    }
}

EXPORT void destroy_pose_landmarker(void* landmarker_ptr) {
    if (landmarker_ptr) {
        auto* landmarker = static_cast<mediapipe::tasks::vision::pose_landmarker::PoseLandmarker*>(landmarker_ptr);
        landmarker->Close();
        delete landmarker;
    }
}

} // extern "C"
