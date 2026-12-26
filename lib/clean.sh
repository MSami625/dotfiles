#!/usr/bin/env bash
# Cleanup and uninstall helpers. Does not remove GUI apps, Docker, or user data.

remove_managed_block() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  local tmp
  tmp="$(make_temp_file)"
  awk '
    $0 == "# >>> dev-setup >>>" { skip=1; next }
    $0 == "# <<< dev-setup <<<" { skip=0; next }
    skip != 1 { print }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

remove_owned_link() {
  local link="$1"
  local prefix="$2"
  if [[ -L "$link" ]]; then
    local target
    target="$(readlink "$link" || true)"
    case "$target" in
      "$prefix"*) rm -f "$link" ;;
    esac
  fi
}

run_clean() {
  init_dev_setup_runtime
  log "Cleaning temporary installer files and incomplete extracts..."
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: remove temp downloads, rotated logs, and incomplete venvs"
    return 0
  fi
  rm -rf "${TMPDIR:-/tmp}"/dev-setup.* 2>/dev/null || true
  if [[ -d "${DEV_SETUP_DATA_DIR}/py-tools" && ! -x "${DEV_SETUP_DATA_DIR}/py-tools/bin/poetry" ]]; then
    rm -rf "${DEV_SETUP_DATA_DIR}/py-tools"
  fi
  if [[ -d "${DEV_SETUP_DATA_DIR}/py-app" && ! -x "${DEV_SETUP_DATA_DIR}/py-app/bin/python" ]]; then
    rm -rf "${DEV_SETUP_DATA_DIR}/py-app"
  fi
  if [[ -d "$HOME/.local/opt/VSCode-linux-x64" && ! -x "$HOME/.local/opt/VSCode-linux-x64/bin/code" ]]; then
    rm -rf "$HOME/.local/opt/VSCode-linux-x64"
  fi
  if [[ -d "$HOME/.local/opt/postman" && ! -x "$HOME/.local/opt/postman/Postman" ]]; then
    rm -rf "$HOME/.local/opt/postman"
  fi
  log "Clean complete. Installed tools and database volumes were left in place."
}

run_uninstall() {
  init_dev_setup_runtime
  log "Removing managed developer-environment files..."
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: remove managed shell blocks, installer files, and owned symlinks"
    return 0
  fi
  if ! confirm "Remove managed shell blocks and ~/.local/share/dev-setup files?"; then
    die "Uninstall cancelled."
  fi
  remove_managed_block "$HOME/.bashrc"
  remove_managed_block "$HOME/.zshrc"
  remove_owned_link "$HOME/.local/bin/dev" "${DEV_SETUP_DATA_DIR}"
  remove_owned_link "$HOME/.local/bin/code" "$HOME/.local/opt/VSCode-linux-x64"
  remove_owned_link "$HOME/.local/bin/cursor" "$HOME/.local/opt/grok-build"
  remove_owned_link "$HOME/.local/bin/grok-build" "$HOME/.local/opt/grok-build"
  remove_owned_link "$HOME/.local/bin/google-chrome" "$HOME/.local/opt/google-chrome"
  remove_owned_link "$HOME/.local/bin/postman" "$HOME/.local/opt/postman"
  remove_owned_link "$HOME/.local/bin/poetry" "${DEV_SETUP_DATA_DIR}"
  remove_owned_link "$HOME/.local/bin/virtualenv" "${DEV_SETUP_DATA_DIR}"
  rm -rf "${DEV_SETUP_DATA_DIR}" "${DEV_SETUP_CONFIG_DIR}" "${DEV_SETUP_STATE_DIR}"
  log "Uninstall complete. Distro packages, Docker, NVM, and database volumes were left in place."
}
