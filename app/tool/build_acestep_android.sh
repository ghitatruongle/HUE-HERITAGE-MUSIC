#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CORE_DIR="${APP_DIR}/native/acestep_core"
ACESTEP_SRC="${ACESTEP_SRC:-${CORE_DIR}/acestep_src}"
ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
VULKAN_SDK="${VULKAN_SDK:-}"
BUILD_DIR="${BUILD_DIR:-${CORE_DIR}/.build/android-arm64}"
JNI_OUT_DIR="${APP_DIR}/android/app/src/main/jniLibs/arm64-v8a"

if [ ! -f "${ACESTEP_SRC}/src/pipeline-synth.cpp" ]; then
  echo "Set ACESTEP_SRC to prepared acestep.cpp checkout" >&2
  exit 1
fi

if [ -z "${ANDROID_NDK_HOME}" ] || [ ! -f "${ANDROID_NDK_HOME}/build/cmake/android.toolchain.cmake" ]; then
  echo "Set ANDROID_NDK_HOME to valid Android NDK" >&2
  exit 1
fi

HOST_TAG=""
for d in "${ANDROID_NDK_HOME}/toolchains/llvm/prebuilt/"*; do
  if [ -d "$d" ]; then
    HOST_TAG="$(basename "$d")"
    break
  fi
done
if [ -z "${HOST_TAG}" ]; then
  echo "Unable to locate NDK LLVM prebuilt directory" >&2
  exit 1
fi

NDK_SYSROOT="${ANDROID_NDK_HOME}/toolchains/llvm/prebuilt/${HOST_TAG}/sysroot"
NDK_VULKAN_LIB="${NDK_SYSROOT}/usr/lib/aarch64-linux-android/29/libvulkan.so"
if [ ! -f "${NDK_VULKAN_LIB}" ]; then
  echo "Missing Android 29 libvulkan.so at ${NDK_VULKAN_LIB}" >&2
  exit 1
fi

GLSLC_BIN="$(command -v glslc || true)"
if [ -z "${GLSLC_BIN}" ] && [ -n "${VULKAN_SDK}" ] && [ -x "${VULKAN_SDK}/bin/glslc" ]; then
  GLSLC_BIN="${VULKAN_SDK}/bin/glslc"
fi
if [ -z "${GLSLC_BIN}" ]; then
  echo "glslc not found in PATH or VULKAN_SDK/bin" >&2
  exit 1
fi

VK_INC=""
if [ -n "${VULKAN_SDK}" ] && [ -d "${VULKAN_SDK}/include" ]; then
  VK_INC="${VULKAN_SDK}/include"
else
  VK_INC="${NDK_SYSROOT}/usr/include"
fi

PREFIX_PATHS="${NDK_SYSROOT}/usr"
if [ -n "${VULKAN_SDK}" ]; then
  PREFIX_PATHS="${VULKAN_SDK};${PREFIX_PATHS}"
fi
if [ -d "/usr/share/cmake" ]; then
  PREFIX_PATHS="${PREFIX_PATHS};/usr/share/cmake;/usr"
fi

SPIRV_CFG_DIR=""
for cand in \
  "${VULKAN_SDK}/lib/cmake/SPIRV-Headers" \
  "${VULKAN_SDK}/share/cmake/SPIRV-Headers" \
  "/usr/share/cmake/SPIRV-Headers" \
  "/usr/lib/cmake/SPIRV-Headers" \
  "/usr/local/lib/cmake/SPIRV-Headers" \
  "/usr/local/share/cmake/SPIRV-Headers"; do
  if [ -d "${cand}" ]; then
    SPIRV_CFG_DIR="${cand}"
    break
  fi
done

CMAKE_ARGS=(
  -S "${CORE_DIR}"
  -B "${BUILD_DIR}"
  -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_TOOLCHAIN_FILE="${ANDROID_NDK_HOME}/build/cmake/android.toolchain.cmake"
  -DANDROID_ABI=arm64-v8a
  -DANDROID_PLATFORM=android-29
  -DANDROID_STL=c++_shared
  -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON
  -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,max-page-size=16384"
  -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH
  -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH
  -DCMAKE_PREFIX_PATH="${PREFIX_PATHS}"
  -DACESTEP_SOURCE_DIR="${ACESTEP_SRC}"
  -DACESTEP_BUILD_ANDROID_JNI=ON
  -DBUILD_SHARED_LIBS=ON
  -DGGML_BACKEND_DL=ON
  -DGGML_CPU_ALL_VARIANTS=ON
  -DGGML_VULKAN=ON
  -DGGML_OPENMP=OFF
  -DGGML_CCACHE=OFF
  -DVulkan_GLSLC_EXECUTABLE="${GLSLC_BIN}"
  -DVulkan_INCLUDE_DIR="${VK_INC}"
  -DVulkan_LIBRARY="${NDK_VULKAN_LIB}"
)

if [ -n "${SPIRV_CFG_DIR}" ]; then
  CMAKE_ARGS+=(-DSPIRV-Headers_DIR="${SPIRV_CFG_DIR}")
fi

rm -rf "${BUILD_DIR}"
cmake "${CMAKE_ARGS[@]}"
cmake --build "${BUILD_DIR}" --config Release -j "$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN)"

rm -rf "${JNI_OUT_DIR}"
mkdir -p "${JNI_OUT_DIR}"
cp -L "${BUILD_DIR}"/out/*.so "${JNI_OUT_DIR}/"

LIBCPP_SO="${NDK_SYSROOT}/usr/lib/aarch64-linux-android/libc++_shared.so"
if [ -f "${LIBCPP_SO}" ]; then
  cp "${LIBCPP_SO}" "${JNI_OUT_DIR}/"
fi

ls -lh "${JNI_OUT_DIR}"
