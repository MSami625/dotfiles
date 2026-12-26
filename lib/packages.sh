#!/usr/bin/env bash
# Install distro packages listed in the inventory.

pkg_install_names() {
  local names="$1"
  # shellcheck disable=SC2206
  local pkgs=($names)
  case "$PACKAGE_MANAGER" in
    apt) apt_install "${pkgs[@]}" ;;
    pacman) pacman_install "${pkgs[@]}" ;;
  esac
}

pkg_upgrade_names() {
  local names="$1"
  # shellcheck disable=SC2206
  local pkgs=($names)
  case "$PACKAGE_MANAGER" in
    apt) apt_upgrade_packages "${pkgs[@]}" ;;
    pacman) pacman_upgrade_packages ;;
  esac
}

command_ready() {
  local check="$1"
  bash -lc "$check" >/dev/null 2>&1
}

set_git_default() {
  local key="$1"
  local value="$2"
  if git config --global --get "$key" >/dev/null 2>&1; then
    return 0
  fi
  git config --global "$key" "$value"
}

configure_git_defaults() {
  if ! have git; then
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: set Git defaults that are not already configured"
    return 0
  fi
  set_git_default init.defaultBranch main
  set_git_default pull.rebase false
  if have delta; then
    set_git_default core.pager delta
    set_git_default interactive.diffFilter "delta --color-only"
    set_git_default delta.navigate true
  fi
}

install_cli_packages() {
  local id packages check
  local pending_ids=()
  local batch=""

  for id in $(inventory_ids cli); do
    packages="$(inventory_package "$id" "$PACKAGE_MANAGER")"
    check="$(inventory_field "$id" check)"
    if [[ -z "$packages" ]]; then
      continue
    fi
    if command_ready "$check"; then
      if [[ "${UPDATE}" -eq 1 ]]; then
        log "Updating ${id}..."
        if pkg_upgrade_names "$packages"; then
          record_status "$id" "ready" "updated"
        else
          record_status "$id" "failed" "upgrade failed"
        fi
      else
        record_status "$id" "present" "already installed"
      fi
      continue
    fi
    pending_ids+=("$id")
    batch="${batch} ${packages}"
  done

  if [[ "${#pending_ids[@]}" -gt 0 ]]; then
    log "Installing missing distro packages in one batch:${batch}"
    if ! pkg_install_names "$batch"; then
      warn "Batch package install failed; retrying each tool separately."
      for id in "${pending_ids[@]}"; do
        packages="$(inventory_package "$id" "$PACKAGE_MANAGER")"
        pkg_install_names "$packages" || true
      done
    fi
    for id in "${pending_ids[@]}"; do
      check="$(inventory_field "$id" check)"
      if [[ "${DRY_RUN}" -eq 1 ]] || command_ready "$check"; then
        record_status "$id" "ready" "installed"
      else
        record_status "$id" "failed" "installed but check failed: ${check}"
      fi
    done
  fi

  if [[ "$PACKAGE_MANAGER" == "apt" ]] && ! have gh && [[ "${DRY_RUN}" -eq 0 ]]; then
    install_github_cli_apt
  fi
  if ! have aws; then
    if [[ "${DRY_RUN}" -eq 1 && -n "$(inventory_package aws "$PACKAGE_MANAGER")" ]]; then
      record_status "aws" "ready" "dry-run distro package"
    else
      install_aws_cli
    fi
  elif [[ "${UPDATE}" -eq 1 ]]; then
    install_aws_cli
  else
    record_status "aws" "present" "$(aws --version 2>&1 | head -n1)"
  fi
  if ! have delta && [[ "${DRY_RUN}" -eq 0 ]]; then
    install_delta_release
  fi
}

install_github_cli_apt() {
  log "Installing GitHub CLI from the official apt repository..."
  if ! apt_add_repo \
    "https://cli.github.com/packages/githubcli-archive-keyring.gpg" \
    /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    /etc/apt/sources.list.d/github-cli.list \
    "deb [arch=$(dpkg --print-architecture 2>/dev/null || echo amd64) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main"; then
    record_status "gh" "failed" "official apt repository setup failed"
    return 0
  fi
  if apt_install gh; then
    record_status "gh" "ready" "official apt repository"
  else
    record_status "gh" "failed" "official apt repository install failed"
  fi
}

install_aws_cli() {
  if [[ "$PACKAGE_MANAGER" == "pacman" ]] && pacman_installed aws-cli-v2; then
    record_status "aws" "present" "aws-cli-v2"
    return
  fi
  if [[ "$PACKAGE_MANAGER" == "pacman" ]]; then
    if pacman_install aws-cli-v2 && { [[ "${DRY_RUN}" -eq 1 ]] || have aws; }; then
      record_status "aws" "ready" "aws-cli-v2"
      return
    fi
  fi
  log "Installing AWS CLI v2 from the official vendor bundle..."
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: install AWS CLI v2"
    record_status "aws" "ready" "dry-run"
    return
  fi
  local tmp zip
  tmp="$(make_temp_dir)"
  zip="${tmp}/awscliv2.zip"
  if download "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" "$zip"; then
    if ! unzip -q "$zip" -d "$tmp"; then
      record_status "aws" "failed" "vendor bundle extract failed"
      return
    fi
    if [[ -x /usr/local/bin/aws || -x "$HOME/.local/bin/aws" ]]; then
      "${tmp}/aws/install" --update --bin-dir "$HOME/.local/bin" --install-dir "$HOME/.local/aws-cli" || true
    else
      "${tmp}/aws/install" --bin-dir "$HOME/.local/bin" --install-dir "$HOME/.local/aws-cli" || true
    fi
    ensure_path
    if have aws; then
      record_status "aws" "ready" "$(aws --version 2>&1 | head -n1)"
    else
      record_status "aws" "failed" "vendor installer finished but aws is not on PATH"
    fi
  else
    record_status "aws" "failed" "download failed"
  fi
}

install_delta_release() {
  log "Installing git-delta from the official GitHub release..."
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "delta" "ready" "dry-run"
    return
  fi
  local tmp archive
  tmp="$(make_temp_dir)"
  archive="${tmp}/delta.tar.gz"
  if download "https://github.com/dandavison/delta/releases/latest/download/delta-x86_64-unknown-linux-gnu.tar.gz" "$archive" \
    || download "https://github.com/dandavison/delta/releases/download/0.18.2/delta-0.18.2-x86_64-unknown-linux-gnu.tar.gz" "$archive"; then
    if ! tar -xzf "$archive" -C "$tmp"; then
      record_status "delta" "failed" "release extract failed"
      return
    fi
    mkdir -p "$HOME/.local/bin"
    find "$tmp" -type f -name delta -exec install -m 0755 {} "$HOME/.local/bin/delta" \;
    ensure_path
    if have delta; then
      record_status "delta" "ready" "$(delta --version)"
    else
      record_status "delta" "failed" "binary install failed"
    fi
  else
    record_status "delta" "failed" "release download failed"
  fi
}
