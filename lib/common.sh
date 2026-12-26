#!/usr/bin/env bash
# Shared helpers for the developer environment installer.

DEV_SETUP_VERSION="$(tr -d '[:space:]' < "${DEV_SETUP_ROOT}/VERSION")"
DEV_SETUP_STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dev-setup"
DEV_SETUP_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dev-setup"
DEV_SETUP_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dev-setup"
DEV_SETUP_BIN_DIR="${DEV_SETUP_DATA_DIR}/bin"
DEV_SETUP_INSTALLER_DIR="${DEV_SETUP_DATA_DIR}/installer"
DEV_SETUP_LOG="${DEV_SETUP_STATE_DIR}/setup.log"
DEV_SETUP_STATUS_FILE="${DEV_SETUP_STATE_DIR}/status.tsv"
DEV_SETUP_TMP="${DEV_SETUP_TMP:-}"

DRY_RUN="${DRY_RUN:-0}"
UPDATE="${UPDATE:-0}"
CLI_ONLY="${CLI_ONLY:-0}"
ASSUME_YES="${ASSUME_YES:-0}"
INSTALL_EXTENSIONS="${INSTALL_EXTENSIONS:-0}"
COMMAND="${COMMAND:-install}"
REQUIRED_FAILURES="${REQUIRED_FAILURES:-0}"

declare -A TOOL_STATUS=()
declare -A TOOL_DETAIL=()

cleanup_dev_setup_tmp() {
  if [[ -n "${DEV_SETUP_TMP}" && -d "${DEV_SETUP_TMP}" ]]; then
    rm -rf "${DEV_SETUP_TMP}"
  fi
}

rotate_log() {
  [[ -f "${DEV_SETUP_LOG}" ]] || return 0
  local size
  size="$(wc -c < "${DEV_SETUP_LOG}" | tr -d ' ')"
  if [[ -n "$size" && "$size" -gt 1048576 ]]; then
    mv -f "${DEV_SETUP_LOG}" "${DEV_SETUP_LOG}.1"
  fi
}

init_dev_setup_runtime() {
  if [[ -z "${DEV_SETUP_TMP}" ]]; then
    DEV_SETUP_TMP="$(mktemp -d "${TMPDIR:-/tmp}/dev-setup.XXXXXX")"
  fi
  if [[ "${BASH_SUBSHELL}" -eq 0 ]]; then
    trap cleanup_dev_setup_tmp EXIT INT TERM
  fi
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    mkdir -p "${DEV_SETUP_STATE_DIR}"
    rotate_log
  fi
}

make_temp_dir() {
  init_dev_setup_runtime
  mktemp -d "${DEV_SETUP_TMP}/work.XXXXXX"
}

make_temp_file() {
  init_dev_setup_runtime
  mktemp "${DEV_SETUP_TMP}/file.XXXXXX"
}

log() {
  local message="$*"
  printf '%s\n' "$message"
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    mkdir -p "${DEV_SETUP_STATE_DIR}"
    printf '%s %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" "$message" >> "${DEV_SETUP_LOG}"
  fi
}

warn() {
  log "WARN: $*"
}

die() {
  log "ERROR: $*"
  exit 1
}

have() {
  command -v "$1" >/dev/null 2>&1
}

is_root() {
  [[ "$(id -u)" -eq 0 ]]
}

run_as_root() {
  if is_root; then
    "$@"
  elif have sudo; then
    sudo "$@"
  else
    die "This step needs root privileges and sudo is not available: $*"
  fi
}

confirm() {
  local prompt="$1"
  if [[ "${ASSUME_YES}" -eq 1 ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    return 1
  fi
  local reply
  read -r -p "${prompt} [y/N] " reply
  [[ "${reply}" =~ ^[Yy]$ ]]
}

record_status() {
  local id="$1"
  local status="$2"
  local detail="${3:-}"
  TOOL_STATUS["$id"]="$status"
  TOOL_DETAIL["$id"]="$detail"
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    mkdir -p "${DEV_SETUP_STATE_DIR}"
    printf '%s\t%s\t%s\n' "$id" "$status" "$detail" >> "${DEV_SETUP_STATUS_FILE}"
  fi
  case "$status" in
    failed|blocked)
      if inventory_required "$id"; then
        REQUIRED_FAILURES=$((REQUIRED_FAILURES + 1))
      fi
      ;;
  esac
}

run_step() {
  local name="$1"
  shift
  local started elapsed
  started="$(date +%s)"
  log "[${name}]"
  if "$@"; then
    elapsed="$(( $(date +%s) - started ))"
    log "[${name}] finished in ${elapsed}s"
    return 0
  fi
  elapsed="$(( $(date +%s) - started ))"
  warn "[${name}] failed after ${elapsed}s; continuing with remaining steps"
  return 0
}

retry() {
  local attempts="$1"
  shift
  local i
  for ((i = 1; i <= attempts; i++)); do
    if "$@"; then
      return 0
    fi
    sleep "$i"
  done
  return 1
}

download() {
  local url="$1"
  local dest="$2"
  mkdir -p "$(dirname "$dest")"
  local curl_opts=(-fL --connect-timeout 15 --speed-time 30 --speed-limit 1024 --retry 2 --retry-delay 1 -o "$dest" "$url")
  if [[ -t 1 ]]; then
    retry 3 curl --progress-bar "${curl_opts[@]}"
  else
    retry 3 curl -sS "${curl_opts[@]}"
  fi
}

verify_sha256() {
  local file="$1"
  local expected="$2"
  local actual
  actual="$(sha256sum "$file" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]]
}

ensure_path() {
  case ":$PATH:" in
    *":${DEV_SETUP_BIN_DIR}:"*) ;;
    *) export PATH="${DEV_SETUP_BIN_DIR}:$HOME/.local/bin:$PATH" ;;
  esac
  if [[ -s "$HOME/.nvm/nvm.sh" ]]; then
    # shellcheck disable=SC1091
    . "$HOME/.nvm/nvm.sh"
  fi
}

print_summary() {
  local id status detail
  log ""
  log "Setup summary (installer ${DEV_SETUP_VERSION})"
  log "----------------------------------------"
  for id in "${!TOOL_STATUS[@]}"; do
    status="${TOOL_STATUS[$id]}"
    detail="${TOOL_DETAIL[$id]}"
    printf '  %-16s %-10s %s\n' "$id" "$status" "$detail"
  done | sort
  log "----------------------------------------"
  if [[ "${REQUIRED_FAILURES}" -gt 0 ]]; then
    log "Required tools failed or are blocked. Re-run the same command after fixing the reported issues."
    return 1
  fi
  log "Required tools are ready or already present. Sign in to editors and CLIs as needed."
  return 0
}
