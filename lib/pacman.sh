#!/usr/bin/env bash
# Manjaro/Arch package helpers. Never perform a partial upgrade.

PACMAN_SYNCED=0

pacman_installed() {
  pacman -Q "$1" >/dev/null 2>&1
}

pacman_sync_upgrade() {
  if [[ "${PACMAN_SYNCED}" -eq 1 ]]; then
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: pacman -Syu --noconfirm (full system update, requires consent)"
    PACMAN_SYNCED=1
    return 0
  fi
  log "Arch-based systems need a full system update before installing packages."
  if ! confirm "Run a full pacman -Syu now?"; then
    die "Stopped before a partial upgrade. Re-run with --yes to allow pacman -Syu, or update the system yourself first."
  fi
  run_as_root pacman -Syu --noconfirm
  PACMAN_SYNCED=1
}

pacman_install() {
  local pkgs=("$@")
  local missing=()
  local pkg
  for pkg in "${pkgs[@]}"; do
    if pacman_installed "$pkg"; then
      continue
    fi
    missing+=("$pkg")
  done
  if [[ "${#missing[@]}" -eq 0 ]]; then
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: pacman -S --needed --noconfirm ${missing[*]}"
    return 0
  fi
  pacman_sync_upgrade
  run_as_root pacman -S --needed --noconfirm "${missing[@]}"
}

pacman_upgrade_packages() {
  pacman_sync_upgrade
}
