#!/usr/bin/env bash
# Docker Desktop preferred on native Linux; Engine fallback. WSL uses host Desktop.

docker_cli_ready() {
  have docker && docker compose version >/dev/null 2>&1
}

docker_daemon_ready() {
  docker info >/dev/null 2>&1
}

confirm_experimental_desktop() {
  if [[ "${DEV_SETUP_ACCEPT_EXPERIMENTAL_DOCKER:-0}" -eq 1 ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    return 1
  fi
  local reply
  read -r -p "Install experimental Docker Desktop for Arch/Manjaro? [y/N] " reply
  [[ "${reply}" =~ ^[Yy]$ ]]
}

desktop_prereqs_ok() {
  local reasons=()
  if [[ ! -e /dev/kvm ]]; then
    reasons+=("KVM device /dev/kvm is missing")
  fi
  if ! have systemctl; then
    reasons+=("systemd is required")
  fi
  if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    reasons+=("no desktop session detected")
  fi
  local mem_kb
  mem_kb="$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
  if [[ -n "$mem_kb" && "$mem_kb" -lt 4000000 ]]; then
    reasons+=("less than 4 GB RAM")
  fi
  if [[ "${#reasons[@]}" -gt 0 ]]; then
    printf '%s\n' "${reasons[@]}"
    return 1
  fi
  return 0
}

resolve_desktop_download() {
  local kind="$1"
  local notes url
  notes="$(make_temp_file)"
  if ! download "https://docs.docker.com/desktop/release-notes/" "$notes"; then
    rm -f "$notes"
    return 1
  fi
  if [[ "$kind" == "deb" ]]; then
    url="$(grep -oE 'https://desktop.docker.com/linux/main/amd64/[0-9]+/docker-desktop-amd64.deb' "$notes" | head -n1)"
  else
    url="$(grep -oE 'https://desktop.docker.com/linux/main/amd64/[0-9]+/docker-desktop-x86_64.pkg.tar.zst' "$notes" | head -n1)"
  fi
  rm -f "$notes"
  [[ -n "$url" ]] || return 1
  printf '%s\n' "$url"
}

install_docker() {
  if [[ "${CLI_ONLY}" -eq 1 ]]; then
    log "Skipping Docker provisioning (--cli-only)."
    return
  fi

  if [[ "${IS_WSL}" -eq 1 ]]; then
    if docker_cli_ready && docker_daemon_ready; then
      record_status "docker" "ready" "Docker Desktop WSL integration"
    else
      record_status "docker" "pending" "Start Docker Desktop on Windows and enable WSL integration for this distro"
    fi
    return
  fi

  if docker_cli_ready; then
    if docker_daemon_ready; then
      record_status "docker" "present" "existing Docker CLI and daemon"
    else
      record_status "docker" "pending" "Docker is installed but the daemon is not reachable. Start Docker Desktop or the docker service."
    fi
    return
  fi

  if [[ -d "${DEV_SETUP_DOCKER_DESKTOP_DIR:-/opt/docker-desktop}" ]]; then
    record_status "docker" "pending" "Docker Desktop is installed but not ready. Launch it and accept the license."
    return
  fi

  local prereq_output=""
  if prereq_output="$(desktop_prereqs_ok)"; then
    if [[ "$OS_FAMILY" == "arch" ]]; then
      log "Docker Desktop on Manjaro/Arch is experimental and unverified by Docker."
      if confirm_experimental_desktop; then
        if install_docker_desktop_arch; then
          return
        fi
        warn "Experimental Desktop install failed; falling back to Docker Engine."
      else
        log "Docker Desktop declined or not confirmed; using Docker Engine + Compose."
      fi
    else
      if install_docker_desktop_deb; then
        return
      fi
      warn "Docker Desktop install failed; falling back to Docker Engine."
    fi
  else
    log "Docker Desktop prerequisites are not met:"
    printf '%s\n' "$prereq_output" | while read -r line; do
      [[ -n "$line" ]] && log "  - $line"
    done
    log "Falling back to Docker Engine + Compose."
  fi

  install_docker_engine
}

install_docker_desktop_deb() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "docker" "ready" "dry-run Docker Desktop deb"
    return 0
  fi
  local url tmp deb checksums expected
  url="$(resolve_desktop_download deb)" || return 1
  tmp="$(make_temp_dir)"
  deb="${tmp}/docker-desktop-amd64.deb"
  checksums="${tmp}/checksums.txt"
  download "$url" "$deb" || { rm -rf "$tmp"; return 1; }
  download "${url%/*}/checksums.txt" "$checksums" || true
  if [[ -f "$checksums" ]]; then
    expected="$(awk '/docker-desktop-amd64.deb/ {print $1}' "$checksums")"
    if [[ -n "$expected" ]] && ! verify_sha256 "$deb" "$expected"; then
      rm -rf "$tmp"
      record_status "docker" "failed" "Docker Desktop checksum mismatch"
      return 1
    fi
  fi
  apt_update_once
  if run_as_root apt-get install -y "$deb"; then
    record_status "docker" "pending" "Docker Desktop installed. Launch it, accept the license, then re-run doctor."
    rm -rf "$tmp"
    return 0
  fi
  rm -rf "$tmp"
  return 1
}

install_docker_desktop_arch() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "docker" "ready" "dry-run experimental Docker Desktop"
    return 0
  fi
  local url tmp pkg checksums expected
  url="$(resolve_desktop_download arch)" || return 1
  tmp="$(make_temp_dir)"
  pkg="${tmp}/docker-desktop-x86_64.pkg.tar.zst"
  checksums="${tmp}/checksums.txt"
  download "$url" "$pkg" || { rm -rf "$tmp"; return 1; }
  download "${url%/*}/checksums.txt" "$checksums" || true
  if [[ -f "$checksums" ]]; then
    expected="$(awk '/docker-desktop-x86_64.pkg.tar.zst/ {print $1}' "$checksums")"
    if [[ -n "$expected" ]] && ! verify_sha256 "$pkg" "$expected"; then
      rm -rf "$tmp"
      record_status "docker" "failed" "Docker Desktop checksum mismatch"
      return 1
    fi
  fi
  pacman_sync_upgrade
  if run_as_root pacman -U --noconfirm "$pkg"; then
    record_status "docker" "pending" "Experimental Docker Desktop installed. Launch it and accept the license."
    rm -rf "$tmp"
    return 0
  fi
  rm -rf "$tmp"
  return 1
}

install_docker_engine() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    record_status "docker" "ready" "dry-run Docker Engine"
    return
  fi
  log "Docker group membership grants root-equivalent access to the daemon."

  if [[ "$PACKAGE_MANAGER" == "pacman" ]]; then
    pacman_install docker docker-compose docker-buildx
  else
    local distro="ubuntu"
    [[ "$DISTRO_ID" == "debian" ]] && distro="debian"
    local suite="${VERSION_CODENAME:-}"
    if [[ "$DISTRO_ID" == "ubuntu" ]]; then
      suite="${UBUNTU_CODENAME:-$VERSION_CODENAME}"
    fi
    if ! apt_add_repo \
      "https://download.docker.com/linux/${distro}/gpg" \
      /etc/apt/keyrings/docker.asc \
      /etc/apt/sources.list.d/docker.sources \
      "$(cat <<EOF
Types: deb
URIs: https://download.docker.com/linux/${distro}
Suites: ${suite}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
)"; then
      record_status "docker" "failed" "Docker Engine repository setup failed"
      return
    fi
    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || true
  fi

  if have systemctl; then
    run_as_root systemctl enable --now docker.service || true
  fi
  if confirm "Add ${USER} to the docker group?"; then
    run_as_root usermod -aG docker "$USER" || true
    record_status "docker" "pending" "Log out and back in so docker group membership applies"
  elif docker_cli_ready; then
    record_status "docker" "ready" "Docker Engine installed"
  else
    record_status "docker" "failed" "Docker Engine install failed"
  fi
}
