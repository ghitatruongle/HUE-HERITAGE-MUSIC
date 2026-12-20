#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CORE_DIR="${APP_DIR}/native/acestep_core"
PATCH_DIR="${CORE_DIR}/patches"
TARGET_DIR="${1:-${ACESTEP_SRC:-${CORE_DIR}/acestep_src}}"
UPSTREAM_URL="${ACESTEP_UPSTREAM_REPO:-https://github.com/ServeurpersoCom/acestep.cpp.git}"
UPSTREAM_SHA="973517be024ff8b6bbd50e0adc9e308ab2ed71b3"
GGML_SHA="ef4555b7aede4467a5de803b103615e0a5f30dd8"

if [ ! -d "${TARGET_DIR}/.git" ]; then
  rm -rf "${TARGET_DIR}"
  mkdir -p "$(dirname "${TARGET_DIR}")"
  git clone --recursive "${UPSTREAM_URL}" "${TARGET_DIR}"
fi

if ! git -C "${TARGET_DIR}" cat-file -e "${UPSTREAM_SHA}^{commit}" 2>/dev/null; then
  git -C "${TARGET_DIR}" fetch --all --tags
fi
git -C "${TARGET_DIR}" checkout -f "${UPSTREAM_SHA}"
git -C "${TARGET_DIR}" reset --hard "${UPSTREAM_SHA}"
git -C "${TARGET_DIR}" clean -fdx
git -C "${TARGET_DIR}" submodule sync --recursive
git -C "${TARGET_DIR}" submodule update --init --recursive --force

if [ -d "${TARGET_DIR}/ggml/.git" ] || [ -f "${TARGET_DIR}/ggml/.git" ]; then
  git -C "${TARGET_DIR}/ggml" checkout -f "${GGML_SHA}"
  git -C "${TARGET_DIR}/ggml" reset --hard "${GGML_SHA}"
  git -C "${TARGET_DIR}/ggml" clean -fdx
fi

git -C "${TARGET_DIR}" apply --whitespace=nowarn "${PATCH_DIR}/acestep_ghm.patch"
git -C "${TARGET_DIR}/ggml" apply --whitespace=nowarn "${PATCH_DIR}/ggml_ghm.patch"

echo "${TARGET_DIR}"
