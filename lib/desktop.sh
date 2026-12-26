#!/usr/bin/env bash
# Desktop applications for native Linux. WSL uses the Windows host apps.

grok_build_present() {
  have cursor || have grok-build || [[ -x /usr/bin/cursor ]] || [[ -d /opt/Cursor ]] || [[ -d "$HOME/.local/opt/grok-build" ]]
}

vscode_present() {
  have code || [[ -x /usr/bin/code ]] || [[ -x "$HOME/.local/bin/code" ]]
}

install_desktop_apps() {
  if [[ "${CLI_ONLY}" -eq 1 ]]; then
    log "Skipping desktop applications (--cli-only)."
    return
  fi
  if [[ "${IS_WSL}" -eq 1 ]]; then
    log "WSL detected. Desktop apps belong on the Windows host; skipping Linux desktop installs."
    record_status "vscode" "pending" "install on Windows host"
    record_status "grok-build" "pending" "install on Windows host"
    record_status "dbeaver" "pending" "install on Windows host"
    record_status "chrome" "pending" "install on Windows host"
    record_status "postman" "pending" "install on Windows host"
    return
  fi

  install_vscode
  install_grok_build
  install_dbeaver
  install_chrome
  install_postman
  install_optional_extensions
}

install_optional_extensions() {
  if [[ "${INSTALL_EXTENSIONS}" -ne 1 ]]; then
    log "Skipping editor extensions. Re-run with --extensions to install the optional list."
    return
  fi
  local list="${DEV_SETUP_ROOT}/config/vscode-extensions.txt"
  if [[ ! -f "$list" ]]; then
    warn "Optional extension list is missing: ${list}"
    return
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: install optional editor extensions from ${list}"
    return
  fi
  local ext
  while IFS= read -r ext || [[ -n "$ext" ]]; do
    [[ -z "$ext" || "$ext" == \#* ]] && continue
    if have code; then
      code --install-extension "$ext" --force >/dev/null 2>&1 || warn "VS Code extension failed: ${ext}"
    fi
    if have cursor; then
      cursor --install-extension "$ext" --force >/dev/null 2>&1 || warn "Grok Build extension failed: ${ext}"
    elif have grok-build; then
      grok-build --install-extension "$ext" --force >/dev/null 2>&1 || warn "Grok Build extension failed: ${ext}"
    fi
  done < "$list"
}

install_vscode() {
  if vscode_present; then
    if [[ "${UPDATE}" -eq 1 && "$PACKAGE_MANAGER" == "apt" ]]; then
      apt_upgrade_packages code || true
    fi
    record_status "vscode" "present" "Microsoft VS Code or existing code command"
    return
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "vscode" "ready" "dry-run"
    return
  fi
  if [[ "$PACKAGE_MANAGER" == "apt" ]]; then
    if apt_add_repo \
      "https://packages.microsoft.com/keys/microsoft.asc" \
      /etc/apt/keyrings/packages.microsoft.gpg \
      /etc/apt/sources.list.d/vscode.list \
      "deb [arch=amd64 signed-by=/etc/apt/keyrings/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main" \
      && apt_install code; then
      record_status "vscode" "ready" "Microsoft apt repository"
      return
    fi
  fi
  install_vscode_tarball
}

install_vscode_tarball() {
  log "Installing Microsoft VS Code from the official Linux tarball..."
  local tmp archive stage extracted
  tmp="$(make_temp_dir)"
  archive="${tmp}/vscode.tar.gz"
  stage="${tmp}/stage"
  mkdir -p "$stage"
  if download "https://update.code.visualstudio.com/latest/linux-x64/stable" "$archive" \
    && tar -xzf "$archive" -C "$stage"; then
    extracted="$(find "$stage" -maxdepth 1 -type d -name 'VSCode-linux-x64' | head -n1)"
    if [[ -n "$extracted" && -x "${extracted}/bin/code" ]]; then
      mkdir -p "$HOME/.local/opt" "$HOME/.local/bin"
      rm -rf "$HOME/.local/opt/VSCode-linux-x64"
      mv "$extracted" "$HOME/.local/opt/VSCode-linux-x64"
      ln -sfn "$HOME/.local/opt/VSCode-linux-x64/bin/code" "$HOME/.local/bin/code"
      record_status "vscode" "ready" "official tarball"
    else
      record_status "vscode" "failed" "tarball layout unexpected"
    fi
  else
    record_status "vscode" "failed" "download failed"
  fi
}

install_grok_build() {
  if grok_build_present; then
    record_status "grok-build" "present" "Cursor/Grok Build already installed"
    return
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "grok-build" "ready" "dry-run"
    return
  fi
  if [[ "$PACKAGE_MANAGER" == "apt" ]]; then
    if apt_add_repo \
      "https://downloads.cursor.com/keys/anysphere.asc" \
      /etc/apt/keyrings/cursor.gpg \
      /etc/apt/sources.list.d/cursor.list \
      "deb [arch=amd64,arm64 signed-by=/etc/apt/keyrings/cursor.gpg] https://downloads.cursor.com/aptrepo stable main" \
      && apt_install cursor; then
      record_status "grok-build" "ready" "official apt repository"
      return
    fi
  fi
  install_grok_build_appimage
}

install_grok_build_appimage() {
  log "Installing Grok Build from the official Linux AppImage..."
  mkdir -p "$HOME/.local/opt/grok-build" "$HOME/.local/bin"
  local dest="$HOME/.local/opt/grok-build/GrokBuild.AppImage"
  local staged
  staged="$(make_temp_file)"
  # Official download page currently serves Cursor/Grok Build AppImages from cursor.com.
  if download "https://downloader.cursor.sh/linux/appImage/x64" "$staged" \
    || download "https://api2.cursor.sh/updates/download/golden/linux-x64/cursor/latest" "$staged"; then
    chmod +x "$staged"
    mv "$staged" "$dest"
    ln -sfn "$dest" "$HOME/.local/bin/cursor"
    ln -sfn "$dest" "$HOME/.local/bin/grok-build"
    record_status "grok-build" "ready" "official AppImage"
  else
    record_status "grok-build" "failed" "AppImage download failed"
  fi
}

install_dbeaver() {
  if have dbeaver || have dbeaver-ce; then
    record_status "dbeaver" "present" "DBeaver Community already installed"
    return
  fi
  if [[ "$PACKAGE_MANAGER" == "pacman" ]] && pacman_installed dbeaver; then
    record_status "dbeaver" "present" "DBeaver Community already installed"
    return
  fi
  if [[ "$PACKAGE_MANAGER" == "apt" ]] && apt_installed dbeaver-ce; then
    record_status "dbeaver" "present" "DBeaver Community already installed"
    return
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "dbeaver" "ready" "dry-run"
    return
  fi
  if [[ "$PACKAGE_MANAGER" == "pacman" ]]; then
    if pacman_install dbeaver; then
      record_status "dbeaver" "ready" "official extra package"
      return
    fi
  fi
  if [[ "$PACKAGE_MANAGER" == "apt" ]]; then
    if apt_add_repo \
      "https://dbeaver.io/debs/dbeaver.gpg.key" \
      /etc/apt/keyrings/dbeaver.gpg \
      /etc/apt/sources.list.d/dbeaver.list \
      "deb [signed-by=/etc/apt/keyrings/dbeaver.gpg] https://dbeaver.io/debs/dbeaver-ce /" \
      && apt_install dbeaver-ce; then
      record_status "dbeaver" "ready" "official DBeaver CE repository"
      return
    fi
  fi
  record_status "dbeaver" "failed" "Community package install failed"
}

install_chrome() {
  if have google-chrome || have google-chrome-stable; then
    record_status "chrome" "present" "Google Chrome already installed"
    return
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "chrome" "ready" "dry-run"
    return
  fi
  local tmp deb
  tmp="$(make_temp_dir)"
  deb="${tmp}/google-chrome-stable_current_amd64.deb"
  if ! download "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb" "$deb"; then
    record_status "chrome" "failed" "official Chrome download failed"
    return
  fi
  if [[ "$PACKAGE_MANAGER" == "apt" ]]; then
    if run_as_root apt-get install -y "$deb"; then
      record_status "chrome" "ready" "official Google deb"
    else
      record_status "chrome" "failed" "deb install failed"
    fi
  else
    mkdir -p "$HOME/.local/opt"
    local extract="${tmp}/extract"
    mkdir -p "$extract"
    (cd "$extract" && ar x "$deb" && tar -xf data.tar.*)
    mkdir -p "$HOME/.local/opt/google-chrome"
    cp -a "${extract}/opt/google/chrome/." "$HOME/.local/opt/google-chrome/"
    ln -sfn "$HOME/.local/opt/google-chrome/google-chrome" "$HOME/.local/bin/google-chrome"
    record_status "chrome" "ready" "extracted official deb"
  fi
}

install_postman() {
  if [[ -x "$HOME/.local/opt/postman/Postman" ]] || have postman; then
    record_status "postman" "present" "Postman already installed"
    return
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "postman" "ready" "dry-run"
    return
  fi
  local tmp archive stage
  tmp="$(make_temp_dir)"
  archive="${tmp}/postman.tar.gz"
  stage="${tmp}/stage"
  mkdir -p "$stage"
  if download "https://dl.pstmn.io/download/latest/linux64" "$archive" \
    && tar -xzf "$archive" -C "$stage"; then
    mkdir -p "$HOME/.local/opt" "$HOME/.local/bin"
    if [[ -x "$stage/Postman/Postman" ]]; then
      rm -rf "$HOME/.local/opt/postman"
      mv "$stage/Postman" "$HOME/.local/opt/postman"
    elif [[ -x "$stage/postman/Postman" ]]; then
      rm -rf "$HOME/.local/opt/postman"
      mv "$stage/postman" "$HOME/.local/opt/postman"
    fi
    if [[ -x "$HOME/.local/opt/postman/Postman" ]]; then
      ln -sfn "$HOME/.local/opt/postman/Postman" "$HOME/.local/bin/postman"
      record_status "postman" "ready" "official Linux tarball"
    else
      record_status "postman" "failed" "tarball layout unexpected"
    fi
  else
    record_status "postman" "failed" "download failed"
  fi
}
