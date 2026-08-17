// Copyright 2023 The MediaPipe Authors.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

#import <Foundation/Foundation.h>

#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>

#if TARGET_OS_IOS || TARGET_OS_TV || TARGET_OS_VISION
#import <UIKit/UIKit.h>
#elif TARGET_OS_OSX
#import <AppKit/AppKit.h>
#endif

NS_ASSUME_NONNULL_BEGIN

#if TARGET_OS_OSX
typedef NS_ENUM(NSInteger, UIImageOrientation) {
    UIImageOrientationUp = 0,            // default orientation
    UIImageOrientationDown = 1,          // 180 deg rotation
    UIImageOrientationLeft = 2,          // 90 deg CCW
    UIImageOrientationRight = 3,         // 90 deg CW
    UIImageOrientationUpMirrored = 4,    // horizontal flip
    UIImageOrientationDownMirrored = 5,  // horizontal flip + 180 deg rotation
    UIImageOrientationLeftMirrored = 6,  // horizontal flip + 90 deg CCW
    UIImageOrientationRightMirrored = 7, // horizontal flip + 90 deg CW
};
#endif

/** Types of image sources. */
typedef NSInteger MPPImageSourceType NS_TYPED_ENUM NS_SWIFT_NAME(MPImageSourceType);
/** Image source is a `UIImage` (or `NSImage` on macOS). */
static const MPPImageSourceType MPPImageSourceTypeImage = 0;
/** Image source is a `CVPixelBuffer`. */
static const MPPImageSourceType MPPImageSourceTypePixelBuffer = 1;
/** Image source is a `CMSampleBuffer`. */
static const MPPImageSourceType MPPImageSourceTypeSampleBuffer = 2;

/** An image used in on-device machine learning using MediaPipe Task library. */
NS_SWIFT_NAME(MPImage)
@interface MPPImage : NSObject

/** Width of the image in pixels. */
@property(nonatomic, readonly) CGFloat width;

/** Height of the image in pixels. */
@property(nonatomic, readonly) CGFloat height;

/**
 * The display orientation of the image. If `imageSourceType` is `.image`, the
 * default value is `image.imageOrientation` (or `UIImageOrientationUp` on macOS);
 * otherwise the default value is `UIImageOrientationUp`.
 * If the `MPImage` is being used as input for any MediaPipe vision tasks
 * and is set to any orientation other than `UIImageOrientationUp`, inference will be performed on
 * a rotated copy of the image according to the orientation.
 */
@property(nonatomic, readonly) UIImageOrientation orientation;

/** The type of the image source. */
@property(nonatomic, readonly) MPPImageSourceType imageSourceType;

/** The source image. `nil` if `imageSourceType` is not `.image`. */
#if TARGET_OS_IOS || TARGET_OS_TV || TARGET_OS_VISION
@property(nonatomic, readonly, nullable) UIImage *image;
#elif TARGET_OS_OSX
@property(nonatomic, readonly, nullable) NSImage *image;
#endif

/** The source pixel buffer. `nil` if ``imageSourceType`` is not `.pixelBuffer`. */
@property(nonatomic, readonly, nullable) CVPixelBufferRef pixelBuffer;

/** The source sample buffer. `nil` if ``imageSourceType`` is not `.sampleBuffer`. */
@property(nonatomic, readonly, nullable) CMSampleBufferRef sampleBuffer;

#if TARGET_OS_IOS || TARGET_OS_TV || TARGET_OS_VISION
/**
 * Initializes an `MPImage` object with the given `UIImage`.
 *
 * The orientation of the newly created `MPImage` will be equal to the `imageOrientation` of
 * `UIImage` and when sent to the vision tasks for inference, rotation will be applied accordingly.
 * To create an `MPImage` with an orientation different from its `imageOrientation`, please use
 * `MPImage(uiImage:orientation:)s`.
 *
 * @param image The image to use as the source. Its `CGImage` property must not be `NULL`.
 * @param error An optional error parameter populated when there is an error in initializing the
 * `MPImage`.
 *
 * @return A new `MPImage` instance with the given image as the source. `nil` if the given
 * `image` is `nil` or invalid.
 */
- (nullable instancetype)initWithUIImage:(UIImage *)image error:(NSError **)error;

/**
 * Initializes an `MPImage` object with the given `UIImage` and orientation.
 *
 * The given orientation will be used to calculate the rotation to be applied to the `UIImage`
 * before inference is performed on it by the vision tasks. The `imageOrientation` stored in the
 * `UIImage` is ignored when `MPImage` objects created by this method are sent to the vision tasks
 * for inference. Use `MPImage(uiImage:)` to initialize images with the `imageOrientation` of
 * `UIImage`.
 *
 * If the newly created `MPImage` is used as input for any MediaPipe vision tasks, inference
 * will be performed on a copy of the image rotated according to the orientation.
 *
 * @param image The image to use as the source. Its `CGImage` property must not be `NULL`.
 * @param orientation The display orientation of the image. This will be stored in the property
 *     `orientation` `MPImage` and will override the `imageOrientation` of the passed in `UIImage`.
 * @param error An optional error parameter populated when there is an error in initializing the
 *     `MPImage`.
 *
 * @return A new `MPImage` instance with the given image as the source. `nil` if the given
 *     `image` is `nil` or invalid.
 */
- (nullable instancetype)initWithUIImage:(UIImage *)image
                             orientation:(UIImageOrientation)orientation
                                   error:(NSError **)error NS_DESIGNATED_INITIALIZER;
#elif TARGET_OS_OSX
/**
 * Initializes an `MPImage` object with the given `NSImage`.
 *
 * The orientation of the newly created `MPImage` will be `UIImageOrientationUp`.
 *
 * @param image The image to use as the source. It must contain a valid underlying CGImage.
 * @param error An optional error parameter populated when there is an error in initializing the
 * `MPImage`.
 *
 * @return A new `MPImage` instance with the given image as the source. `nil` if the given
 * `image` is `nil` or invalid.
 */
- (nullable instancetype)initWithNSImage:(NSImage *)image error:(NSError **)error;

/**
 * Initializes an `MPImage` object with the given `NSImage` and orientation.
 *
 * @param image The image to use as the source. It must contain a valid underlying CGImage.
 * @param orientation The display orientation of the image.
 * @param error An optional error parameter populated when there is an error in initializing the
 *     `MPImage`.
 *
 * @return A new `MPImage` instance with the given image as the source. `nil` if the given
 *     `image` is `nil` or invalid.
 */
- (nullable instancetype)initWithNSImage:(NSImage *)image
                              orientation:(UIImageOrientation)orientation
                                    error:(NSError **)error NS_DESIGNATED_INITIALIZER;
#endif

/**
 * Initializes an `MPImage` object with the given pixel buffer.
 *
 * The orientation of the newly created `MPImage` will be `UIImageOrientationUp`.
 * Hence, if this image is used as input for any MediaPipe vision tasks, inference will be
 * performed on the it without any rotation. To create an `MPImage` with a different
 * orientation, please use `MPImage(pixelBuffer:orientation:)`.
 *
 * @param pixelBuffer The pixel buffer to use as the source. It will be retained by the new
 *     `MPImage` instance for the duration of its lifecycle.
 * @param error An optional error parameter populated when there is an error in initializing the
 *     `MPImage`.
 *
 * @return A new `MPImage` instance with the given pixel buffer as the source. `nil` if the
 * given pixel buffer is `nil` or invalid.
 */
- (nullable instancetype)initWithPixelBuffer:(CVPixelBufferRef)pixelBuffer error:(NSError **)error;

/**
 * Initializes an `MPImage` object with the given pixel buffer and orientation.
 *
 * If the newly created `MPImage` is used as input for any MediaPipe vision tasks, inference
 * will be performed on a copy of the image rotated according to the orientation.
 *
 * @param pixelBuffer The pixel buffer to use as the source. It will be retained by the new
 *     `MPImage` instance for the duration of its lifecycle.
 * @param orientation The display orientation of the image.
 * @param error An optional error parameter populated when there is an error in initializing the
 *     `MPImage`.
 *
 * @return A new `MPImage` instance with the given orientation and pixel buffer as the source.
 * `nil` if the given pixel buffer is `nil` or invalid.
 */
- (nullable instancetype)initWithPixelBuffer:(CVPixelBufferRef)pixelBuffer
                                 orientation:(UIImageOrientation)orientation
                                       error:(NSError **)error NS_DESIGNATED_INITIALIZER;

/**
 * Initializes an `MPImage` object with the given sample buffer.
 *
 * The orientation of the newly created `MPImage` will be `UIImageOrientationUp`.
 * Hence, if this image is used as input for any MediaPipe vision tasks, inference will be
 * performed on the it without any rotation. To create an `MPImage` with a different orientation,
 * please use `MPImage(sampleBuffer:orientation:)`.
 *
 * @param sampleBuffer The sample buffer to use as the source. It will be retained by the new
 *     `MPImage` instance for the duration of its lifecycle. The sample buffer must be based on
 *     a pixel buffer (not compressed data). In practice, it should be the video output of the
 *     camera on an iOS device, not other arbitrary types of `CMSampleBuffer`s.
 * @return A new `MPImage` instance with the given sample buffer as the source. `nil` if the
 *     given sample buffer is `nil` or invalid.
 */
- (nullable instancetype)initWithSampleBuffer:(CMSampleBufferRef)sampleBuffer
                                        error:(NSError **)error;

/**
 * Initializes an `MPImage` object with the given sample buffer and orientation.
 *
 * If the newly created `MPImage` is used as input for any MediaPipe vision tasks, inference
 * will be performed on a copy of the image rotated according to the orientation.
 *
 * @param sampleBuffer The sample buffer to use as the source. It will be retained by the new
 *     `MPImage` instance for the duration of its lifecycle. The sample buffer must be based on
 *     a pixel buffer (not compressed data). In practice, it should be the video output of the
 *     camera on an iOS device, not other arbitrary types of `CMSampleBuffer`s.
 * @param orientation The display orientation of the image.
 * @return A new `MPImage` instance with the given orientation and sample buffer as the source.
 *     `nil` if the given sample buffer is `nil` or invalid.
 */
- (nullable instancetype)initWithSampleBuffer:(CMSampleBufferRef)sampleBuffer
                                  orientation:(UIImageOrientation)orientation
                                        error:(NSError **)error NS_DESIGNATED_INITIALIZER;

/** Unavailable. */
- (instancetype)init NS_UNAVAILABLE;

+ (instancetype)new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
