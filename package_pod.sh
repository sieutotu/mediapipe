#!/usr/bin/env bash
#
# Packages the MediaPipeTasksVisionApple pod from a mediapipe fork checkout.
#
# Google's published MediaPipeTasksVision pod has no macOS slices, so this
# repo builds its own from github.com/sieutotu/mediapipe and ships iOS and
# macOS from one artifact — same framework, same PoseEstimationService, same
# native camera architecture on both platforms.
#
# Two things here are not obvious and are the whole reason this script exists:
#
#   1. Bazel emits archives with full DWARF debug info: 3.2 GB for one slice.
#      Google strips theirs before release. Without `strip -S` the download is
#      unusable; with it, the same archive is 187 MB and no symbol needed for
#      linking is lost.
#
#   2. MediaPipe registers calculators through static initialisers that nothing
#      references. Bazel keeps them with `alwayslink = 1` on :MediaPipeTaskGraphs,
#      but that attribute does not survive being packaged as a prebuilt archive,
#      so ld drops them and the graph fails at runtime — the Metal inference
#      calculator among them, which silently costs you the GPU delegate. The
#      fix is -force_load, and it has to point at a plain .a sitting in
#      PODS_ROOT: pointing it at a slice inside the xcframework makes Xcode
#      treat a build product as a declared link input and fail with
#      "Build input file cannot be found". Hence graph_libraries/ below, which
#      is exactly how Google's own MediaPipeTasksCommon pod ships.
#
# Usage: package_pod.sh [path-to-mediapipe-fork]

set -euo pipefail

MEDIAPIPE_DIR="${1:-$HOME/mediapipe}"
OUT_DIR="${TMPDIR:-/tmp}/mediapipe-pod-$$"
DIST="${OUT_DIR}/dist"

BIN="${MEDIAPIPE_DIR}/bazel-bin/mediapipe/tasks/ios"
VISION_ZIP="${BIN}/MediaPipeTasksVision_framework.xcframework.zip"
GRAPHS_ZIP="${BIN}/MediaPipeVisionTaskGraphs_library.xcframework.zip"

for z in "${VISION_ZIP}" "${GRAPHS_ZIP}"; do
  [ -f "$z" ] || {
    echo "missing: $z" >&2
    echo "build first: cd ${MEDIAPIPE_DIR} && bazel build --compilation_mode=opt \\" >&2
    echo "  //mediapipe/tasks/ios:MediaPipeTasksVision_framework \\" >&2
    echo "  //mediapipe/tasks/ios:MediaPipeVisionTaskGraphs_library" >&2
    exit 1
  }
done

rm -rf "${OUT_DIR}"
mkdir -p "${DIST}/graph_libraries" "${OUT_DIR}/vision" "${OUT_DIR}/graphs"

echo "==> unpacking vision framework"
(cd "${OUT_DIR}/vision" && unzip -q "${VISION_ZIP}")
mv "${OUT_DIR}/vision/MediaPipeTasksVision.xcframework" "${DIST}/"

echo "==> stripping framework slices"
find "${DIST}/MediaPipeTasksVision.xcframework" -type f -name MediaPipeTasksVision | while read -r bin; do
  chmod u+w "$bin"
  before=$(du -h "$bin" | cut -f1)
  strip -S "$bin" 2>/dev/null || true
  echo "    $(basename "$(dirname "$(dirname "$bin")")"): ${before} -> $(du -h "$bin" | cut -f1)"
done

echo "==> unpacking graph libraries"
(cd "${OUT_DIR}/graphs" && unzip -q "${GRAPHS_ZIP}")

# Slice directory name -> the name the podspec's sdk-conditional flags expect.
map_slice() {
  case "$1" in
    ios-arm64)                  echo "ios_device" ;;
    ios-arm64_x86_64-simulator) echo "ios_simulator" ;;
    macos-arm64_x86_64)         echo "macos" ;;
    *)                          echo "" ;;
  esac
}

echo "==> stripping graph libraries"
for slice_dir in "${OUT_DIR}/graphs/MediaPipeVisionTaskGraphs_library.xcframework"/*/; do
  slice=$(basename "${slice_dir}")
  suffix=$(map_slice "${slice}")
  [ -n "${suffix}" ] || continue
  src="${slice_dir}MediaPipeVisionTaskGraphs_library.framework/MediaPipeVisionTaskGraphs_library"
  [ -f "${src}" ] || continue
  dst="${DIST}/graph_libraries/libMediaPipeTaskGraphs_${suffix}.a"
  cp "${src}" "${dst}"
  chmod u+w "${dst}"
  before=$(du -h "${dst}" | cut -f1)
  strip -S "${dst}" 2>/dev/null || true
  echo "    ${suffix}: ${before} -> $(du -h "${dst}" | cut -f1)"
done

# MediaPipe's model-bundle reader, protobuf and libpng each bring their own
# zlib, so the graph library ends up with two or three copies of it. Normally ld
# just picks one; under -force_load every copy is loaded and they collide for
# real — 39 duplicate symbol errors, and not the tolerable cross-library kind,
# because the copies sit inside a single archive. Google's own graph library
# carries exactly one zlib, so this reduces ours to one as well.
ZLIB_MEMBERS="adler32.o compress.o crc32.o deflate.o gzclose.o gzlib.o gzread.o \
gzwrite.o infback.o inffast.o inflate.o inftrees.o trees.o uncompr.o zutil.o"

# Drops every copy of zlib from an archive and puts a single one back.
# Handles thin and fat archives alike: the iOS device slice is arm64 only,
# while the simulator and macOS ones carry two architectures.
dedupe_zlib() {
  local archive="$1" work slices arch

  work="$(mktemp -d)"
  if lipo -info "${archive}" 2>/dev/null | grep -q "^Architectures in the fat file"; then
    slices=""
    for arch in $(lipo -archs "${archive}"); do
      lipo -thin "${arch}" "${archive}" -output "${work}/${arch}.a"
      slices="${slices} ${work}/${arch}.a"
    done
  else
    cp "${archive}" "${work}/thin.a"
    slices="${work}/thin.a"
  fi

  local slice
  for slice in ${slices}; do
    rm -rf "${work}/keep"
    mkdir -p "${work}/keep"
    # `ar x` writes one file per member name, so this keeps a single copy.
    # shellcheck disable=SC2086
    ( cd "${work}/keep" && ar x "${slice}" ${ZLIB_MEMBERS} 2>/dev/null || true )
    # BSD ar deletes one matching member per name per call, so a single pass
    # leaves the other copies behind. Loop until the archive holds none.
    #
    # grep -c rather than grep -q on purpose: -q exits at the first match, which
    # SIGPIPEs `ar t`, and under `set -o pipefail` that makes the whole condition
    # look false. The loop then silently never runs.
    for m in ${ZLIB_MEMBERS}; do
      while ar d "${slice}" "$m" 2>/dev/null; do :; done
    done
    if compgen -G "${work}/keep/*.o" > /dev/null; then
      ar r "${slice}" "${work}"/keep/*.o 2>/dev/null || true
      ranlib "${slice}" 2>/dev/null || true
    fi
  done

  # shellcheck disable=SC2086
  if [ "$(echo ${slices} | wc -w)" -gt 1 ]; then
    lipo -create ${slices} -output "${archive}"
  else
    cp ${slices} "${archive}"
  fi
  rm -rf "${work}"
}

# Counts copies of one zlib member, in the first slice if the archive is fat.
count_zlib() {
  local archive="$1" tmpdir target n
  tmpdir="$(mktemp -d)"
  target="${tmpdir}/one.a"
  if lipo -info "${archive}" 2>/dev/null | grep -q "^Architectures in the fat file"; then
    lipo -thin "$(lipo -archs "${archive}" | awk '{print $1}')" "${archive}" -output "${target}"
  else
    cp "${archive}" "${target}"
  fi
  n=$(ar t "${target}" 2>/dev/null | grep -c '^zutil\.o$' || true)
  rm -rf "${tmpdir}"
  echo "${n}"
}

echo "==> de-duplicating zlib in graph libraries"
for archive in "${DIST}/graph_libraries"/*.a; do
  before=$(count_zlib "${archive}")
  dedupe_zlib "${archive}"
  echo "    $(basename "${archive}"): ${before} copies -> $(count_zlib "${archive}")"
done

echo "==> patching iOS simulator platform tags"
sim_lib="${DIST}/graph_libraries/libMediaPipeTaskGraphs_ios_simulator.a"
if [ -f "${sim_lib}" ]; then
  python3 - <<'PYEOF' "${sim_lib}"
import sys, os, tempfile, subprocess

def patch_thin_archive(input_path, output_path, arch):
    with tempfile.TemporaryDirectory() as tmpdir:
        with open(input_path, 'rb') as fin, open(output_path, 'wb') as fout:
            magic = fin.read(8)
            if magic != b'!<arch>\n':
                raise ValueError(f"Invalid magic in {input_path}: {magic}")
            fout.write(magic)
            
            member_idx = 0
            patched_count = 0
            
            while True:
                hdr = fin.read(60)
                if not hdr or len(hdr) < 60:
                    break
                member_idx += 1
                name_field = hdr[:16].decode('ascii', errors='replace')
                size_str = hdr[48:58].decode('ascii', errors='replace').strip()
                size = int(size_str)
                data = fin.read(size)
                if size % 2 != 0:
                    fin.read(1)
                
                name = name_field.strip()
                ext_name = b''
                obj_data = data
                if name.startswith('#1/'):
                    ext_len = int(name[3:])
                    ext_name = data[:ext_len]
                    obj_data = data[ext_len:]
                    full_name = ext_name.decode('ascii', errors='replace').rstrip('\x00')
                else:
                    full_name = name
                
                if full_name in ('__.SYMDEF', '__.SYMDEF SORTED', '/'):
                    continue
                
                is_macho = len(obj_data) >= 4 and obj_data[:4] in (b'\xcf\xfa\xed\xfe', b'\xfe\xed\xfa\xcf')
                if is_macho:
                    temp_obj = os.path.join(tmpdir, f'obj_{member_idx}.o')
                    with open(temp_obj, 'wb') as fobj:
                        fobj.write(obj_data)
                    
                    vcheck = subprocess.run(['xcrun', 'vtool', '-show-build', temp_obj], capture_output=True, text=True)
                    if 'LC_VERSION_MIN_IPHONEOS' in vcheck.stdout or ('platform IOS' in vcheck.stdout and 'IOSSIMULATOR' not in vcheck.stdout):
                        vrun = subprocess.run(
                            ['xcrun', 'vtool', '-set-build-version', '7', '15.0', '15.0', '-replace', '-output', temp_obj, temp_obj],
                            capture_output=True, text=True
                        )
                        if vrun.returncode == 0:
                            patched_count += 1
                            with open(temp_obj, 'rb') as fobj:
                                obj_data = fobj.read()
                
                new_size = len(ext_name) + len(obj_data)
                new_hdr = hdr[:48] + f'{new_size:<10}'.encode('ascii') + b'\x60\n'
                fout.write(new_hdr)
                if ext_name:
                    fout.write(ext_name)
                fout.write(obj_data)
                if new_size % 2 != 0:
                    fout.write(b'\n')
            
            print(f"    {arch}: patched {patched_count} objects")
        
        subprocess.run(['ranlib', output_path], check=True)

def patch_archive(archive_path):
    with tempfile.TemporaryDirectory() as tmpdir:
        for arch in ['arm64', 'x86_64']:
            thin_in = os.path.join(tmpdir, f'{arch}_in.a')
            thin_out = os.path.join(tmpdir, f'{arch}_out.a')
            subprocess.run(['lipo', '-thin', arch, archive_path, '-output', thin_in], check=True)
            patch_thin_archive(thin_in, thin_out, arch)
        
        temp_fat = os.path.join(tmpdir, 'fat.a')
        subprocess.run(['lipo', '-create', os.path.join(tmpdir, 'arm64_out.a'), os.path.join(tmpdir, 'x86_64_out.a'), '-output', temp_fat], check=True)
        os.replace(temp_fat, archive_path)

patch_archive(sys.argv[1])
PYEOF
fi

ZIP="${OUT_DIR}/MediaPipeTasksVisionApple.zip"
echo "==> zipping"
(cd "${DIST}" && ditto -c -k --sequesterRsrc . "${ZIP}")

echo
echo "artifact: ${ZIP}"
echo "size:     $(du -h "${ZIP}" | cut -f1)"
echo "sha256:   $(shasum -a 256 "${ZIP}" | cut -d' ' -f1)"
echo
echo "Publish it as a release asset on the public fork, then point :http and"
echo ":sha256 in native/mediapipe/MediaPipeTasksVisionApple.podspec at it:"
echo
echo "  gh release create apple-pod-vX.Y.Z --repo sieutotu/mediapipe \\"
echo "     --title 'MediaPipeTasksVisionApple X.Y.Z' --notes '...' \\"
echo "     \"${ZIP}\""
echo
echo "A file:// or otherwise machine-local :http builds only on the machine that"
echo "produced the zip; every other checkout and every CI runner fails at"
echo "pod install."
