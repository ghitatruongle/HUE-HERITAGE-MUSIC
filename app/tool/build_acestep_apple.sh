#!/usr/bin/env bash
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
APPLE_DIR="${APP_DIR}/native/acestep_apple"
CORE_DIR="${APP_DIR}/native/acestep_core"
APPLE_BRIDGE_DIR="${APPLE_DIR}/bridge"
BUILD_TMP="${APPLE_DIR}/.build"
XCFRAMEWORK_OUT="${APPLE_DIR}/AceStepCore.xcframework"
ACESTEP_SRC="${ACESTEP_SRC:-${CORE_DIR}/acestep_src}"

if [ -z "${ACESTEP_SRC}" ] || [ ! -d "${ACESTEP_SRC}/src" ]; then
  echo "Set ACESTEP_SRC to your local acestep.cpp checkout (missing src/)" >&2
  exit 1
fi

cp "${CORE_DIR}/acestep_bridge.h" "${APPLE_BRIDGE_DIR}/acestep_bridge.h"

rm -rf "${BUILD_TMP}" "${XCFRAMEWORK_OUT}"
mkdir -p "${BUILD_TMP}/headers"
cp "${CORE_DIR}/acestep_bridge.h" "${BUILD_TMP}/headers/acestep_bridge.h"

COMMON_CMAKE_FLAGS=(
  -DBUILD_SHARED_LIBS=OFF
  -DGGML_METAL=ON
  -DGGML_METAL_EMBED_LIBRARY=ON
  -DGGML_ACCELERATE=ON
  -DGGML_BLAS=ON
  -DGGML_BLAS_VENDOR=Apple
  -DGGML_CPU_REPACK=ON
  -DGGML_CCACHE=OFF
)

build_slice() {
  local slice="$1"
  local build_dir="$2"
  local cmake_sys="$3"
  local sdk_name="$4"
  local min_ver_flag="$5"
  local dep_target="$6"
  local force_reuse="$7"
  local extra_cmake="${8:-}"

  local core_a="${build_dir}/libacestep-core.a"
  if [ "${force_reuse}" != "1" ] || [ ! -f "${core_a}" ]; then
    cmake -S "${ACESTEP_SRC}" -B "${build_dir}" \
      ${cmake_sys} \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_OSX_SYSROOT="${sdk_name}" \
      -DCMAKE_OSX_ARCHITECTURES=arm64 \
      -DCMAKE_OSX_DEPLOYMENT_TARGET="${dep_target}" \
      ${extra_cmake} \
      "${COMMON_CMAKE_FLAGS[@]}"
    cmake --build "${build_dir}" --target acestep-core --parallel 4
  fi

  local sdk_path
  sdk_path="$(xcrun --sdk "${sdk_name}" --show-sdk-path)"
  local out_dir="${BUILD_TMP}/${slice}"
  mkdir -p "${out_dir}"

  xcrun --sdk "${sdk_name}" clang++ \
    -std=c++17 \
    -O2 \
    -arch arm64 \
    -isysroot "${sdk_path}" \
    "${min_ver_flag}" \
    -DGGML_MAX_NAME=128 \
    -I"${CORE_DIR}" \
    -I"${ACESTEP_SRC}/src" \
    -I"${ACESTEP_SRC}" \
    -I"${build_dir}" \
    -I"${ACESTEP_SRC}/ggml/include" \
    -I"${ACESTEP_SRC}/vendor/yyjson" \
    -c "${CORE_DIR}/acestep_bridge.cpp" \
    -o "${out_dir}/acestep_bridge.o"

  local lib_metal="${build_dir}/ggml/src/ggml-metal/libggml-metal.a"
  local lib_cpu="${build_dir}/ggml/src/libggml-cpu.a"
  local lib_blas="${build_dir}/ggml/src/ggml-blas/libggml-blas.a"
  local lib_base="${build_dir}/ggml/src/libggml-base.a"
  local lib_ggml="${build_dir}/ggml/src/libggml.a"
  local lib_yyjson="${build_dir}/libyyjson.a"

  local merge_inputs=("${out_dir}/acestep_bridge.o" "${core_a}" "${lib_yyjson}" "${lib_ggml}" "${lib_base}" "${lib_cpu}")
  if [ -f "${lib_blas}" ]; then
    merge_inputs+=("${lib_blas}")
  fi
  if [ -f "${lib_metal}" ]; then
    merge_inputs+=("${lib_metal}")
  fi

  xcrun libtool -static -o "${out_dir}/libacestep_all.a" "${merge_inputs[@]}"
}

build_slice \
  "ios-arm64-simulator" \
  "${ACESTEP_SRC}/build-ios-sim" \
  "-DCMAKE_SYSTEM_NAME=iOS" \
  "iphonesimulator" \
  "-mios-simulator-version-min=16.0" \
  "16.0" \
  "0"

build_slice \
  "ios-arm64" \
  "${ACESTEP_SRC}/build-ios-device" \
  "-DCMAKE_SYSTEM_NAME=iOS" \
  "iphoneos" \
  "-miphoneos-version-min=16.0" \
  "16.0" \
  "0" \
  "-DGGML_CPU_ARM_ARCH=armv8.2-a+fp16+dotprod"

build_slice \
  "macos-arm64" \
  "${ACESTEP_SRC}/build-macos-static" \
  "" \
  "macosx" \
  "-mmacosx-version-min=12.0" \
  "12.0" \
  "0"

xcodebuild -create-xcframework \
  -library "${BUILD_TMP}/ios-arm64-simulator/libacestep_all.a" -headers "${BUILD_TMP}/headers" \
  -library "${BUILD_TMP}/ios-arm64/libacestep_all.a" -headers "${BUILD_TMP}/headers" \
  -library "${BUILD_TMP}/macos-arm64/libacestep_all.a" -headers "${BUILD_TMP}/headers" \
  -output "${XCFRAMEWORK_OUT}"

echo "Built XCFramework: ${XCFRAMEWORK_OUT}"
