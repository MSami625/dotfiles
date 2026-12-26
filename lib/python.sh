#!/usr/bin/env bash
# Isolated Python tools. Never modify the system interpreter.

PY_TOOLS_VENV="${DEV_SETUP_DATA_DIR}/py-tools"
PY_APP_VENV="${DEV_SETUP_DATA_DIR}/py-app"

install_python_toolchain() {
  if ! have python3; then
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      record_status "poetry" "ready" "dry-run after python3 install"
      record_status "virtualenv" "ready" "dry-run after python3 install"
      record_status "fastapi" "ready" "dry-run after python3 install"
      return
    fi
    record_status "python3" "failed" "python3 is missing"
    record_status "poetry" "blocked" "python3 is missing"
    record_status "virtualenv" "blocked" "python3 is missing"
    record_status "fastapi" "blocked" "python3 is missing"
    return
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "poetry" "ready" "dry-run isolated venv"
    record_status "virtualenv" "ready" "dry-run isolated venv"
    record_status "fastapi" "ready" "dry-run app venv"
    return
  fi

  mkdir -p "${DEV_SETUP_DATA_DIR}" "${DEV_SETUP_BIN_DIR}"

  if ! python3 -c "import ensurepip, venv" >/dev/null 2>&1; then
    if [[ "$PACKAGE_MANAGER" == "apt" ]]; then
      local pyver
      pyver="$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')"
      apt_install python3-venv python3-pip "python${pyver}-venv" || apt_install python3-venv python3-pip
    fi
  fi

  if [[ ! -x "${PY_TOOLS_VENV}/bin/python" ]]; then
    if ! python3 -m venv "${PY_TOOLS_VENV}"; then
      record_status "poetry" "failed" "python venv creation failed"
      record_status "virtualenv" "failed" "python venv creation failed"
      record_status "fastapi" "failed" "python venv creation failed"
      return
    fi
  fi
  if [[ "${UPDATE}" -eq 1 || ! -x "${PY_TOOLS_VENV}/bin/poetry" ]]; then
    if ! "${PY_TOOLS_VENV}/bin/pip" install --upgrade pip \
      || ! "${PY_TOOLS_VENV}/bin/pip" install --upgrade poetry virtualenv; then
      record_status "poetry" "failed" "isolated Poetry install failed"
      record_status "virtualenv" "failed" "isolated virtualenv install failed"
    fi
  fi
  ln -sfn "${PY_TOOLS_VENV}/bin/poetry" "${DEV_SETUP_BIN_DIR}/poetry"
  ln -sfn "${PY_TOOLS_VENV}/bin/virtualenv" "${DEV_SETUP_BIN_DIR}/virtualenv"

  if [[ ! -x "${PY_APP_VENV}/bin/python" ]]; then
    if ! python3 -m venv "${PY_APP_VENV}"; then
      record_status "fastapi" "failed" "app venv creation failed"
    fi
  fi
  if [[ -x "${PY_APP_VENV}/bin/pip" && ( "${UPDATE}" -eq 1 || ! -x "${PY_APP_VENV}/bin/uvicorn" ) ]]; then
    if ! "${PY_APP_VENV}/bin/pip" install --upgrade pip \
      || ! "${PY_APP_VENV}/bin/pip" install --upgrade fastapi uvicorn; then
      record_status "fastapi" "failed" "app environment install failed"
    fi
  fi
  ln -sfn "${PY_APP_VENV}/bin/uvicorn" "${DEV_SETUP_BIN_DIR}/uvicorn"
  ln -sfn "${PY_APP_VENV}/bin/fastapi" "${DEV_SETUP_BIN_DIR}/fastapi"

  ensure_path
  if "${DEV_SETUP_BIN_DIR}/poetry" --version >/dev/null 2>&1; then
    record_status "poetry" "ready" "$("${DEV_SETUP_BIN_DIR}/poetry" --version)"
  else
    record_status "poetry" "failed" "isolated Poetry install failed"
  fi
  if "${DEV_SETUP_BIN_DIR}/virtualenv" --version >/dev/null 2>&1; then
    record_status "virtualenv" "ready" "$("${DEV_SETUP_BIN_DIR}/virtualenv" --version)"
  else
    record_status "virtualenv" "failed" "isolated virtualenv install failed"
  fi
  if "${PY_APP_VENV}/bin/python" -c "import fastapi, uvicorn" >/dev/null 2>&1; then
    record_status "fastapi" "ready" "isolated FastAPI/Uvicorn environment"
  else
    record_status "fastapi" "failed" "app environment import failed"
  fi
}
