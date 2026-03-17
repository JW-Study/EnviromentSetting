#!/usr/bin/env bash
set -euo pipefail

OPENMPI_VERSION="4.1.6"
MPICH_VERSION="4.3.2"

OPENMPI_TARBALL="openmpi-${OPENMPI_VERSION}.tar.gz"
MPICH_TARBALL="mpich-${MPICH_VERSION}.tar.gz"

OPENMPI_URL="https://download.open-mpi.org/release/open-mpi/v4.1/${OPENMPI_TARBALL}"
MPICH_URL="https://www.mpich.org/static/downloads/${MPICH_VERSION}/${MPICH_TARBALL}"

# sha256 sums captured from the tarballs currently in this environment.
OPENMPI_SHA256="44da277b8cdc234e71c62473305a09d63f4dcca292ca40335aab7c4bf0e6a566"
MPICH_SHA256="47d774587a7156a53752218c811c852e70ac44db9c502dc3f399b4cb817e3818"

usage() {
  cat <<'EOF'
Usage: scripts/bootstrap_mpi.sh [options]

Installs OpenMPI 4.1.6 and MPICH 4.3.2 under $ROOT/mpi and writes env scripts under $ROOT/env.

Options:
  --root DIR            Install root (default: auto-detect repo root, else $HOME/opt)
  --jobs N              Parallel build jobs (default: nproc)
  --install-packages     Attempt to install build prerequisites (Rocky/RHEL via dnf, Debian/Ubuntu via apt)
  --force-rebuild        Reconfigure + rebuild even if already installed
  --skip-openmpi         Skip OpenMPI build/install
  --skip-mpich           Skip MPICH build/install
  --no-download          Fail if tarballs are missing instead of downloading
EOF
}

ROOT=""
JOBS=""
INSTALL_PACKAGES="0"
FORCE_REBUILD="0"
SKIP_OPENMPI="0"
SKIP_MPICH="0"
NO_DOWNLOAD="0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2;;
    --jobs) JOBS="${2:-}"; shift 2;;
    --install-packages) INSTALL_PACKAGES="1"; shift;;
    --force-rebuild) FORCE_REBUILD="1"; shift;;
    --skip-openmpi) SKIP_OPENMPI="1"; shift;;
    --skip-mpich) SKIP_MPICH="1"; shift;;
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
MPI_DIR="${ROOT}/mpi"
ENV_DIR="${ROOT}/env"
BUILD_DIR="${ROOT}/build"

mkdir -p "${SRC_DIR}" "${MPI_DIR}" "${ENV_DIR}" "${BUILD_DIR}"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "Missing required command: $1" >&2; return 1; }
}

detect_os_id() {
  if [[ -r /etc/os-release ]]; then
    . /etc/os-release
    echo "${ID:-unknown}"
  else
    echo "unknown"
  fi
}

install_prereqs() {
  local os_id
  os_id="$(detect_os_id)"

  if command -v dnf >/dev/null 2>&1; then
    sudo dnf -y groupinstall "Development Tools"
    sudo dnf -y install \
      gcc gcc-c++ gcc-gfortran make \
      perl python3 tar gzip bzip2 xz \
      which findutils patch \
      libtool autoconf automake m4 \
      curl ca-certificates
    return 0
  fi

  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get -y install \
      build-essential gfortran make \
      perl python3 tar gzip bzip2 xz-utils \
      libtool autoconf automake m4 \
      curl ca-certificates
    return 0
  fi

  echo "Unsupported OS/package manager (os_id=${os_id}). Install build tools manually." >&2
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
  local name="$1"
  local src_path="$2"
  local prefix="$3"
  local build_path="$4"
  local configure_args=("${@:5}")

  if [[ -d "${prefix}" && "${FORCE_REBUILD}" != "1" ]]; then
    echo "[skip] ${name} already installed: ${prefix}"
    return 0
  fi

  rm -rf "${build_path}"
  mkdir -p "${build_path}"

  echo "[build] ${name}"
  pushd "${build_path}" >/dev/null
  "${src_path}/configure" "${configure_args[@]}" --prefix="${prefix}"
  make -j"${JOBS}"
  make install
  popd >/dev/null
}

write_env_scripts() {
  cat > "${ENV_DIR}/mpi-openmpi.sh" <<'EOF'
MPI_ROOT="${MPI_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export MPI_HOME="${MPI_ROOT}/mpi/openmpi-4.1.6"
export PATH="${MPI_HOME}/bin:${PATH}"
export LD_LIBRARY_PATH="${MPI_HOME}/lib:${MPI_HOME}/lib64:${LD_LIBRARY_PATH:-}"
echo "[MPI] OpenMPI 4.1.6 loaded"
EOF

  cat > "${ENV_DIR}/mpi-mpich-4.3.2.sh" <<'EOF'
MPI_ROOT="${MPI_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export MPI_HOME="${MPI_ROOT}/mpi/mpich-4.3.2"
export PATH="${MPI_HOME}/bin:${PATH}"
export LD_LIBRARY_PATH="${MPI_HOME}/lib:${LD_LIBRARY_PATH:-}"
echo "[MPI] MPICH 4.3.2 loaded: ${MPI_HOME}"
EOF
}

main() {
  if [[ "${INSTALL_PACKAGES}" == "1" ]]; then
    install_prereqs
  fi

  need_cmd tar
  need_cmd make
  need_cmd sha256sum

  if [[ "${SKIP_OPENMPI}" != "1" ]]; then
    openmpi_tar="${SRC_DIR}/${OPENMPI_TARBALL}"
    download_if_missing "${OPENMPI_URL}" "${openmpi_tar}"
    verify_sha256 "${openmpi_tar}" "${OPENMPI_SHA256}"
    extract_tarball "${openmpi_tar}" "${SRC_DIR}" "openmpi-${OPENMPI_VERSION}"
    build_install \
      "OpenMPI ${OPENMPI_VERSION}" \
      "${SRC_DIR}/openmpi-${OPENMPI_VERSION}" \
      "${MPI_DIR}/openmpi-${OPENMPI_VERSION}" \
      "${BUILD_DIR}/openmpi-${OPENMPI_VERSION}"
  fi

  if [[ "${SKIP_MPICH}" != "1" ]]; then
    mpich_tar="${SRC_DIR}/${MPICH_TARBALL}"
    download_if_missing "${MPICH_URL}" "${mpich_tar}"
    verify_sha256 "${mpich_tar}" "${MPICH_SHA256}"
    extract_tarball "${mpich_tar}" "${SRC_DIR}" "mpich-${MPICH_VERSION}"
    build_install \
      "MPICH ${MPICH_VERSION}" \
      "${SRC_DIR}/mpich-${MPICH_VERSION}" \
      "${MPI_DIR}/mpich-${MPICH_VERSION}" \
      "${BUILD_DIR}/mpich-${MPICH_VERSION}"
  fi

  write_env_scripts

  echo
  echo "Done."
  echo "  Source env:"
  echo "    source \"${ENV_DIR}/mpi-openmpi.sh\""
  echo "    source \"${ENV_DIR}/mpi-mpich-${MPICH_VERSION}.sh\""
}

main "$@"
