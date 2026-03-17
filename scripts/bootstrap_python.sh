#!/usr/bin/env bash
set -euo pipefail

PYTHON_VERSION="3.10.5"

PYTHON_TARBALL="Python-${PYTHON_VERSION}.tgz"
PYTHON_URL="https://www.python.org/ftp/python/${PYTHON_VERSION}/${PYTHON_TARBALL}"

# sha256 captured from python.org tarball for Python 3.10.5.
PYTHON_SHA256="18f57182a2de3b0be76dfc39fdcfd28156bb6dd23e5f08696f7492e9e3d0bf2d"

usage() {
  cat <<'EOF'
Usage: scripts/bootstrap_python.sh [options]

Builds and installs CPython 3.10.5 under $ROOT/python and writes an env script under $ROOT/env.

Options:
  --root DIR             Install root (default: auto-detect repo root, else $HOME/opt)
  --jobs N               Parallel build jobs (default: nproc)
  --install-packages     Attempt to install build prerequisites (Rocky/RHEL via dnf, Debian/Ubuntu via apt)
  --force-rebuild        Reconfigure + rebuild even if already installed
  --no-download          Fail if tarball is missing instead of downloading
EOF
}

ROOT=""
JOBS=""
INSTALL_PACKAGES="0"
FORCE_REBUILD="0"
NO_DOWNLOAD="0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2;;
    --jobs) JOBS="${2:-}"; shift 2;;
    --install-packages) INSTALL_PACKAGES="1"; shift;;
    --force-rebuild) FORCE_REBUILD="1"; shift;;
    --no-download) NO_DOWNLOAD="1"; shift;;
    -h|--help) usage; exit 0;;
    *) echo "Unknown option: $1" >&2; usage; exit 2;;
  esac
done

if [[ -z "${ROOT}" ]]; then
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [[ -d "${script_dir}/../env" && -d "${script_dir}/../src" ]]; then
    ROOT="$(cd "${script_dir}/.." && pwd)"
  else
    ROOT="${HOME}/opt"
  fi
fi

if [[ -z "${JOBS}" ]]; then
  if command -v nproc >/dev/null 2>&1; then
    JOBS="$(nproc)"
  else
    JOBS="4"
  fi
fi

SRC_DIR="${ROOT}/src"
ENV_DIR="${ROOT}/env"
BUILD_DIR="${ROOT}/build"
PY_DIR="${ROOT}/python"

PY_PREFIX="${PY_DIR}/python-${PYTHON_VERSION}"
PY_SRC_TOP="Python-${PYTHON_VERSION}"

mkdir -p "${SRC_DIR}" "${ENV_DIR}" "${BUILD_DIR}" "${PY_DIR}"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "Missing required command: $1" >&2; return 1; }
}

install_prereqs() {
  if command -v dnf >/dev/null 2>&1; then
    sudo dnf -y groupinstall "Development Tools"
    sudo dnf -y install \
      gcc make \
      bzip2-devel zlib-devel xz-devel \
      openssl-devel libffi-devel \
      readline-devel sqlite-devel tk-devel \
      gdbm-devel ncurses-devel \
      uuid-devel \
      perl python3 \
      tar gzip bzip2 xz \
      which findutils patch \
      libtool autoconf automake m4 \
      pkgconf-pkg-config \
      curl ca-certificates
    return 0
  fi

  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get -y install \
      build-essential \
      libbz2-dev zlib1g-dev liblzma-dev \
      libssl-dev libffi-dev \
      libreadline-dev libsqlite3-dev tk-dev \
      libgdbm-dev libncursesw5-dev \
      uuid-dev \
      perl python3 \
      tar gzip bzip2 xz-utils \
      libtool autoconf automake m4 pkg-config \
      curl ca-certificates
    return 0
  fi

  echo "Unsupported OS/package manager. Install Python build prerequisites manually." >&2
  return 1
}

download_if_missing() {
  local url="$1"
  local dest="$2"
  if [[ -f "${dest}" ]]; then
    return 0
  fi
  if [[ "${NO_DOWNLOAD}" == "1" ]]; then
    echo "Tarball missing and --no-download set: ${dest}" >&2
    return 1
  fi
  echo "Downloading: ${url}"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "${url}" -o "${dest}"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "${dest}" "${url}"
  else
    echo "Need curl or wget to download ${url}" >&2
    return 1
  fi
}

verify_sha256() {
  local file="$1"
  local expected="$2"
  local actual
  actual="$(sha256sum "${file}" | awk '{print $1}')"
  if [[ "${actual}" != "${expected}" ]]; then
    echo "SHA256 mismatch for ${file}" >&2
    echo "  expected: ${expected}" >&2
    echo "  actual:   ${actual}" >&2
    return 1
  fi
}

extract_tarball() {
  local tarball="$1"
  local dest_dir="$2"
  local top_dir="$3"

  if [[ -d "${dest_dir}/${top_dir}" ]]; then
    if [[ "${FORCE_REBUILD}" == "1" ]]; then
      rm -rf "${dest_dir:?}/${top_dir}"
    else
      return 0
    fi
  fi

  mkdir -p "${dest_dir}"
  tar -C "${dest_dir}" -xzf "${tarball}"
}

build_install() {
  local src_path="$1"
  local prefix="$2"
  local build_path="$3"

  if [[ -d "${prefix}" && "${FORCE_REBUILD}" != "1" ]]; then
    echo "[skip] Python already installed: ${prefix}"
    return 0
  fi

  rm -rf "${build_path}"
  mkdir -p "${build_path}"

  echo "[build] Python ${PYTHON_VERSION}"
  pushd "${build_path}" >/dev/null
  "${src_path}/configure" \
    --prefix="${prefix}" \
    --with-ensurepip=install
  make -j"${JOBS}"
  make install
  popd >/dev/null
}

write_env_script() {
  cat > "${ENV_DIR}/python-${PYTHON_VERSION}.sh" <<'EOF'
PY_ROOT="${PY_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PYTHON_HOME="${PY_ROOT}/python/python-3.10.5"
export PATH="${PYTHON_HOME}/bin:${PATH}"
echo "[Python] 3.10.5 loaded: ${PYTHON_HOME}"
EOF
}

main() {
  if [[ "${INSTALL_PACKAGES}" == "1" ]]; then
    install_prereqs
  fi

  need_cmd tar
  need_cmd make
  need_cmd sha256sum

  py_tar="${SRC_DIR}/${PYTHON_TARBALL}"
  download_if_missing "${PYTHON_URL}" "${py_tar}"
  verify_sha256 "${py_tar}" "${PYTHON_SHA256}"
  extract_tarball "${py_tar}" "${SRC_DIR}" "${PY_SRC_TOP}"

  build_install "${SRC_DIR}/${PY_SRC_TOP}" "${PY_PREFIX}" "${BUILD_DIR}/${PY_SRC_TOP}"
  write_env_script

  echo
  echo "Done."
  echo "  Source env:"
  echo "    source \"${ENV_DIR}/python-${PYTHON_VERSION}.sh\""
  echo "  Check:"
  echo "    python3.10 -V"
}

main "$@"

