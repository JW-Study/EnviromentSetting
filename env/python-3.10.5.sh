PY_ROOT="${PY_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PYTHON_HOME="${PY_ROOT}/python/python-3.10.5"
export PATH="${PYTHON_HOME}/bin:${PATH}"
echo "[Python] 3.10.5 loaded: ${PYTHON_HOME}"

