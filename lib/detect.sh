#!/usr/bin/env bash
# Detect OS, distribution, architecture, and WSL.

OS_FAMILY=""
DISTRO_ID=""
DISTRO_LIKE=""
DISTRO_VERSION=""
ARCH=""
PACKAGE_MANAGER=""
IS_WSL=0
PRETTY_NAME=""

detect_platform() {
  ARCH="$(uname -m)"
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    DISTRO_ID="${ID:-unknown}"
    DISTRO_LIKE="${ID_LIKE:-}"
    DISTRO_VERSION="${VERSION_ID:-}"
    PRETTY_NAME="${PRETTY_NAME:-$DISTRO_ID}"
  else
    DISTRO_ID="unknown"
    PRETTY_NAME="unknown"
  fi

  if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null || [[ -n "${WSL_DISTRO_NAME:-}" ]]; then
    IS_WSL=1
  fi

  case "$DISTRO_ID" in
    manjaro|arch|endeavouros)
      OS_FAMILY="arch"
      PACKAGE_MANAGER="pacman"
      ;;
    ubuntu|debian)
      OS_FAMILY="debian"
      PACKAGE_MANAGER="apt"
      ;;
    *)
      if [[ "$DISTRO_LIKE" == *arch* ]]; then
        OS_FAMILY="arch"
        PACKAGE_MANAGER="pacman"
      elif [[ "$DISTRO_LIKE" == *debian* || "$DISTRO_LIKE" == *ubuntu* ]]; then
        OS_FAMILY="debian"
        PACKAGE_MANAGER="apt"
      else
        OS_FAMILY="unsupported"
        PACKAGE_MANAGER=""
      fi
      ;;
  esac
}

assert_supported_platform() {
  if [[ "$ARCH" != "x86_64" ]]; then
    die "Unsupported architecture '${ARCH}'. This installer currently supports x86_64 only."
  fi
  if [[ "$OS_FAMILY" == "unsupported" ]]; then
    die "Unsupported distribution '${DISTRO_ID}'. Supported: Manjaro, Arch, Ubuntu, Debian, and those distros under WSL2."
  fi
  if [[ "$OS_FAMILY" == "debian" ]]; then
    case "$DISTRO_ID:$DISTRO_VERSION" in
      ubuntu:24.04|ubuntu:26.04|debian:12|debian:13) ;;
      *)
        warn "Distribution ${DISTRO_ID} ${DISTRO_VERSION} is not in the tested set (Ubuntu 24.04/26.04, Debian 12/13). Continuing with the apt path."
        ;;
    esac
  fi
}

print_platform() {
  local env_name="native Linux"
  if [[ "$IS_WSL" -eq 1 ]]; then
    env_name="WSL2"
  fi
  log "Detected ${PRETTY_NAME} (${DISTRO_ID} ${DISTRO_VERSION}) on ${ARCH}, ${env_name}, packages via ${PACKAGE_MANAGER}."
}
