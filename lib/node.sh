#!/usr/bin/env bash
# Node.js via an existing manager when present, otherwise NVM.

NVM_VERSION=""

load_nvm() {
  export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
  if [[ -s "$NVM_DIR/nvm.sh" ]]; then
    # shellcheck disable=SC1091
    . "$NVM_DIR/nvm.sh"
  fi
}

existing_node_manager() {
  if [[ -s "$HOME/.nvm/nvm.sh" ]] || have nvm; then
    echo nvm
  elif have fnm; then
    echo fnm
  elif have volta; then
    echo volta
  elif have asdf; then
    echo asdf
  elif have node; then
    echo system
  else
    echo none
  fi
}

install_nvm() {
  NVM_VERSION="$(python3 - "$INVENTORY_FILE" <<'PY' 2>/dev/null || true
import json, sys
print(json.load(open(sys.argv[1], encoding="utf-8")).get("nvmVersion", "v0.42.0"))
PY
)"
  NVM_VERSION="${NVM_VERSION:-v0.42.0}"
  if [[ -s "$HOME/.nvm/nvm.sh" ]]; then
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: install NVM ${NVM_VERSION}"
    return 0
  fi
  log "Installing NVM ${NVM_VERSION}..."
  local script
  script="$(make_temp_file)"
  if ! download "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh" "$script"; then
    return 1
  fi
  PROFILE=/dev/null bash "$script"
  load_nvm
}

install_node_toolchain() {
  local manager
  manager="$(existing_node_manager)"
  log "Node manager: ${manager}"

  case "$manager" in
    none)
      if ! install_nvm; then
        record_status "node" "failed" "NVM download failed"
        return
      fi
      load_nvm
      if [[ "${DRY_RUN}" -eq 1 ]]; then
        record_status "node" "ready" "dry-run NVM LTS"
      elif have nvm || declare -F nvm >/dev/null; then
        if [[ "${UPDATE}" -eq 1 ]]; then
          nvm install --lts --latest-npm || true
        else
          nvm install --lts || true
        fi
        nvm alias default 'lts/*' || true
        nvm use --lts || true
        if have node; then
          record_status "node" "ready" "$(node -v) via NVM"
        else
          record_status "node" "failed" "NVM install did not provide node"
          return
        fi
      else
        record_status "node" "failed" "NVM did not load"
        return
      fi
      ;;
    nvm)
      load_nvm
      if have node && [[ "${UPDATE}" -eq 0 ]]; then
        record_status "node" "present" "$(node -v) via existing NVM"
      elif [[ "${DRY_RUN}" -eq 1 ]]; then
        record_status "node" "ready" "dry-run existing NVM"
      else
        nvm install --lts || true
        nvm use --lts || true
        if have node; then
          record_status "node" "ready" "$(node -v) via existing NVM"
        else
          record_status "node" "failed" "existing NVM did not provide node"
          return
        fi
      fi
      ;;
    system|fnm|volta|asdf)
      if have node; then
        record_status "node" "present" "$(node -v) via existing ${manager}; manager left unchanged"
      else
        record_status "node" "blocked" "Existing ${manager} found but node is unavailable"
        return
      fi
      ;;
  esac

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    local pkg
    for pkg in $(inventory_npm_globals); do
      record_status "${pkg//@angular\/cli/angular-cli}" "ready" "dry-run npm global"
    done
    return
  fi

  if ! have npm; then
    record_status "pnpm" "blocked" "npm is unavailable"
    return
  fi

  local pkg id
  local missing=()
  for pkg in $(inventory_npm_globals); do
    id="$pkg"
    [[ "$pkg" == "@angular/cli" ]] && id="angular-cli"
    if npm list -g --depth=0 "$pkg" >/dev/null 2>&1 && [[ "${UPDATE}" -eq 0 ]]; then
      record_status "$id" "present" "npm global already installed"
      continue
    fi
    missing+=("$pkg")
  done

  if [[ "${#missing[@]}" -eq 0 ]]; then
    return
  fi

  log "Installing npm globals: ${missing[*]}"
  if ! npm install -g --allow-scripts="${missing[*]}" "${missing[@]}" && ! npm install -g "${missing[@]}"; then
    warn "Batch npm install failed; retrying packages individually."
    for pkg in "${missing[@]}"; do
      npm install -g --allow-scripts="$pkg" "$pkg" || npm install -g "$pkg" || true
    done
  fi

  for pkg in "${missing[@]}"; do
    id="$pkg"
    [[ "$pkg" == "@angular/cli" ]] && id="angular-cli"
    if npm list -g --depth=0 "$pkg" >/dev/null 2>&1; then
      record_status "$id" "ready" "npm global"
    else
      record_status "$id" "failed" "npm install -g ${pkg} failed"
    fi
  done
}
