#!/usr/bin/env bash
# Debian/Ubuntu package helpers.

APT_UPDATED=0

apt_update_once() {
  if [[ "${APT_UPDATED}" -eq 1 ]]; then
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: apt-get update"
    APT_UPDATED=1
    return 0
  fi
  if ! run_as_root apt-get update; then
    return 1
  fi
  APT_UPDATED=1
}

apt_installed() {
  local pkg="$1"
  dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed'
}

apt_install() {
  local pkgs=("$@")
  local missing=()
  local pkg
  for pkg in "${pkgs[@]}"; do
    if apt_installed "$pkg"; then
      continue
    fi
    missing+=("$pkg")
  done
  if [[ "${#missing[@]}" -eq 0 ]]; then
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: apt-get install -y ${missing[*]}"
    return 0
  fi
  apt_update_once
  DEBIAN_FRONTEND=noninteractive run_as_root apt-get install -y "${missing[@]}"
}

apt_upgrade_packages() {
  local pkgs=("$@")
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: apt-get install -y --only-upgrade ${pkgs[*]}"
    return 0
  fi
  apt_update_once
  DEBIAN_FRONTEND=noninteractive run_as_root apt-get install -y --only-upgrade "${pkgs[@]}"
}

apt_add_keyring() {
  local url="$1"
  local dest="$2"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: install keyring ${dest}"
    return 0
  fi
  run_as_root install -m 0755 -d /etc/apt/keyrings
  local tmp armored
  tmp="$(make_temp_file)"
  armored="$(make_temp_file)"
  if ! download "$url" "$armored"; then
    return 1
  fi
  if grep -q "BEGIN PGP PUBLIC KEY BLOCK" "$armored" && have gpg; then
    if ! gpg --dearmor --yes -o "$tmp" "$armored"; then
      return 1
    fi
  else
    cp "$armored" "$tmp"
  fi
  run_as_root install -m 0644 "$tmp" "$dest"
  APT_UPDATED=0
}

apt_add_list() {
  local dest="$1"
  local content="$2"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "DRY-RUN: write ${dest}"
    return 0
  fi
  printf '%s\n' "$content" | run_as_root tee "$dest" >/dev/null
  APT_UPDATED=0
}

apt_add_repo() {
  local key_url="$1"
  local key_dest="$2"
  local list_dest="$3"
  local content="$4"
  if ! apt_add_keyring "$key_url" "$key_dest"; then
    return 1
  fi
  apt_add_list "$list_dest" "$content"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    return 0
  fi
  if ! apt_update_once; then
    warn "APT update failed after adding ${list_dest}; removing the incomplete source."
    run_as_root rm -f "$list_dest"
    APT_UPDATED=0
    return 1
  fi
}
