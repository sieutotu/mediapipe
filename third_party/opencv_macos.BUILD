# Description:
#   OpenCV libraries for video/image processing on MacOS

load("@bazel_skylib//lib:paths.bzl", "paths")

licenses(["notice"])  # BSD license

exports_files(["LICENSE"])

# Example configurations:
#
# # OpenCV 3
# To configure OpenCV 3, obtain the path of OpenCV 3 from Homebrew. The
# following commands show the output of the command with version 3.4.16_10:
#
# $ brew ls opencv@3 | grep version.hpp
# $ /opt/homebrew/Cellar/opencv@3/3.4.16_10/include/opencv2/core/version.hpp
#
# Then set path in "macos_opencv" rule in the WORKSPACE file to
# "/opt/homebrew/Cellar" and the PREFIX below to "opencv/<version>" (e.g.
# "opencv/3.4.16_10" for the example above).
#
# # OpenCV 4
# To configure OpenCV 4, obtain the path of OpenCV 4 from Homebrew. The
# following commands show the output of the command with version 4.10.0_12:
#
# $ brew ls opencv | grep version.hpp
# $ /opt/homebrew/Cellar/opencv/4.10.0_12/include/opencv4/opencv2/core/version.hpp
# $ /opt/homebrew/Cellar/opencv/4.10.0_12/include/opencv4/opencv2/dnn/version.hpp
#
# Then set path in "macos_opencv" rule in the WORKSPACE file to
# "/opt/homebrew/Cellar" and the PREFIX below to "opencv/<version>" (e.g.
# "opencv/4.10.0_12" for the example above). For OpenCV 4, you will also need to
# adjust the include paths. The header search path should be
# "include/opencv4/opencv2/**/*.h*" and the include prefix needs to be set to
# "include/opencv4".

# Two layouts are supported, and which one is in play depends on whether
# `macos_opencv` was pointed somewhere else with --override_repository:
#
#  * Homebrew (the WORKSPACE default, /opt/homebrew): shared .dylib under
#    opt/opencv/lib. Fine for local tools, but anything linked against it
#    carries a runtime dependency on a Homebrew path, so a shipped artifact
#    built this way dies on any machine without that exact install.
#  * A cmake install tree built with BUILD_SHARED_LIBS=OFF: static .a directly
#    under lib/, plus OpenCV's bundled 3rdparty archives. This is what
#    libmediapipe_ffi.dylib must use — see build_and_sign_dylib.sh.
#
# Globbing both keeps one BUILD file working for either, since `glob` simply
# drops the patterns that match nothing.
BREW_PREFIX = "opt/opencv"

cc_library(
    name = "opencv",
    srcs = glob(
        [
            paths.join(BREW_PREFIX, "lib/libopencv_core.dylib"),
            paths.join(BREW_PREFIX, "lib/libopencv_calib3d.dylib"),
            paths.join(BREW_PREFIX, "lib/libopencv_features2d.dylib"),
            paths.join(BREW_PREFIX, "lib/libopencv_highgui.dylib"),
            paths.join(BREW_PREFIX, "lib/libopencv_imgcodecs.dylib"),
            paths.join(BREW_PREFIX, "lib/libopencv_imgproc.dylib"),
            paths.join(BREW_PREFIX, "lib/libopencv_video.dylib"),
            paths.join(BREW_PREFIX, "lib/libopencv_videoio.dylib"),
            # Static cmake install. The 3rdparty archives (libjpeg-turbo,
            # libpng, ...) are what imgcodecs resolves against, and they have
            # to be listed or the link fails on their symbols.
            "lib/libopencv_*.a",
            "lib/opencv4/3rdparty/*.a",
        ],
        # OpenCV bundles its own zlib, and so does MediaPipe. Both end up in
        # the graph library, and force loading it then makes them collide for
        # real: 39 duplicate symbol errors, not warnings, because the two
        # copies sit inside the same archive. Dropping OpenCV's leaves
        # MediaPipe's to resolve both.
        exclude = ["lib/opencv4/3rdparty/libzlib.a"],
    ),
    hdrs = glob([
        paths.join(BREW_PREFIX, "include/opencv4/opencv2/**/*.h*"),
        "include/opencv4/opencv2/**/*.h*",
    ]),
    includes = [
        paths.join(BREW_PREFIX, "include/opencv4"),
        "include/opencv4",
    ],
    # The Homebrew .dylib files carry these dependencies themselves; the static
    # archives do not, so linking them leaves the frameworks OpenCV's own code
    # calls into undefined. OpenCL is the one that bites first (core's
    # opencl_core.cpp resolves the whole cl* API), and it is exactly what the
    # previously shipped dylib linked too.
    linkopts = [
        "-framework OpenCL",
        "-framework Accelerate",
        "-framework AppKit",
        "-framework AVFoundation",
        "-framework CoreMedia",
        "-framework CoreVideo",
        "-framework CoreGraphics",
        "-framework QuartzCore",
        "-framework Cocoa",
    ],
    linkstatic = 1,
    visibility = ["//visibility:public"],
)
