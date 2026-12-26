#!/usr/bin/env bash
# Preflight checks. Dry-run reports missing prerequisites without installing them.

preflight() {
  detect_platform
  print_platform
  assert_supported_platform

  if is_root; then
    warn "Running as root. User tools will be installed for root; prefer a normal user account."
  fi

  if ! have curl && ! have wget; then
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      warn "Neither curl nor wget is installed. A real run would install download tools first."
    else
      install_download_tools
    fi
  fi

  if ! have curl; then
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      warn "curl is missing. Dry-run will continue with the local inventory only."
    else
      die "curl is required after installing download tools."
    fi
  fi

  if ! have python3; then
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      warn "python3 is missing. Dry-run will use the fallback inventory parser."
    else
      install_python_parser
    fi
  fi

  if [[ "${DRY_RUN}" -eq 0 ]] && have curl; then
    if ! retry 3 curl -fsSL --max-time 20 https://github.com >/dev/null \
      && ! retry 2 curl -fsSL --max-time 20 https://deb.debian.org >/dev/null; then
      die "Network check failed. Connect to the internet and re-run."
    fi
  fi

  local avail_kb
  avail_kb="$(df -Pk "$HOME" | awk 'NR==2 {print $4}')"
  if [[ -n "$avail_kb" && "$avail_kb" -lt 5242880 ]]; then
    warn "Less than 5 GB free on the home filesystem. Desktop apps and Docker images may fail."
  fi

  if [[ "$PACKAGE_MANAGER" == "apt" ]] && ! have apt-get; then
    die "apt-get is required on Debian/Ubuntu."
  fi
  if [[ "$PACKAGE_MANAGER" == "pacman" ]] && ! have pacman; then
    die "pacman is required on Manjaro/Arch."
  fi

  if [[ "${DRY_RUN}" -eq 0 ]] && ! is_root && ! have sudo; then
    die "sudo is required to install system packages."
  fi
}

install_python_parser() {
  log "Installing Python 3 so the inventory can be parsed..."
  case "$PACKAGE_MANAGER" in
    apt)
      run_as_root apt-get update
      run_as_root apt-get install -y python3
      ;;
    pacman)
      pacman_sync_upgrade
      run_as_root pacman -S --needed --noconfirm python
      ;;
  esac
}

install_download_tools() {
  log "Installing download prerequisites..."
  case "$PACKAGE_MANAGER" in
    apt)
      run_as_root apt-get update
      run_as_root apt-get install -y ca-certificates curl
      ;;
    pacman)
      pacman_sync_upgrade
      run_as_root pacman -S --needed --noconfirm ca-certificates curl
      ;;
  esac
}
