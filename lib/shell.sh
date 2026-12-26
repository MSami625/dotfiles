#!/usr/bin/env bash
# Non-destructive shell integration.

MANAGED_BEGIN="# >>> dev-setup >>>"
MANAGED_END="# <<< dev-setup <<<"
MANAGED_LINE='[ -f "$HOME/.local/share/dev-setup/dev.sh" ] && . "$HOME/.local/share/dev-setup/dev.sh"'

backup_once() {
  local file="$1"
  local backup="${file}.dev-setup.bak"
  if [[ -f "$file" && ! -f "$backup" ]]; then
    cp -a "$file" "$backup"
  fi
}

ensure_rc_block() {
  local file="$1"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: ensure managed block in ${file}"
    return
  fi
  mkdir -p "$(dirname "$file")"
  touch "$file"
  backup_once "$file"
  if grep -Fqx "$MANAGED_BEGIN" "$file"; then
    return
  fi
  {
    printf '\n%s\n' "$MANAGED_BEGIN"
    printf '%s\n' "$MANAGED_LINE"
    printf '%s\n' "$MANAGED_END"
  } >> "$file"
}

install_installer_copy() {
  local dest="${DEV_SETUP_INSTALLER_DIR}"
  mkdir -p "$dest/lib" "$dest/config" "$dest/shell" "$dest/bin"
  install -m 0755 "${DEV_SETUP_ROOT}/bootstrap.sh" "$dest/bootstrap.sh"
  install -m 0644 "${DEV_SETUP_ROOT}/VERSION" "$dest/VERSION"
  install -m 0644 "${DEV_SETUP_ROOT}/compose.yaml" "$dest/compose.yaml"
  install -m 0644 "${DEV_SETUP_ROOT}/config/tools.json" "$dest/config/tools.json"
  if [[ -f "${DEV_SETUP_ROOT}/config/vscode-extensions.txt" ]]; then
    install -m 0644 "${DEV_SETUP_ROOT}/config/vscode-extensions.txt" "$dest/config/vscode-extensions.txt"
  fi
  install -m 0644 "${DEV_SETUP_ROOT}/shell/dev.sh" "$dest/shell/dev.sh"
  install -m 0755 "${DEV_SETUP_ROOT}/bin/dev" "$dest/bin/dev"
  local file
  for file in "${DEV_SETUP_ROOT}"/lib/*.sh; do
    install -m 0644 "$file" "$dest/lib/$(basename "$file")"
  done
}

install_shell_integration() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: install shell/dev.sh and managed Bash/Zsh blocks"
    return
  fi
  mkdir -p "${DEV_SETUP_DATA_DIR}" "${DEV_SETUP_BIN_DIR}" "${DEV_SETUP_CONFIG_DIR}" "$HOME/.local/bin"
  install_installer_copy
  install -m 0644 "${DEV_SETUP_ROOT}/shell/dev.sh" "${DEV_SETUP_DATA_DIR}/dev.sh"
  install -m 0755 "${DEV_SETUP_ROOT}/bin/dev" "${DEV_SETUP_BIN_DIR}/dev"
  mkdir -p "${DEV_SETUP_DATA_DIR}/compose"
  install -m 0644 "${DEV_SETUP_ROOT}/compose.yaml" "${DEV_SETUP_DATA_DIR}/compose/compose.yaml"
  ln -sfn "${DEV_SETUP_BIN_DIR}/dev" "$HOME/.local/bin/dev"
  ensure_rc_block "$HOME/.bashrc"
  ensure_rc_block "$HOME/.zshrc"
  log "Shell integration installed. Open a new terminal to load aliases and PATH."
}
