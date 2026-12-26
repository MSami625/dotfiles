#!/usr/bin/env bash
# Remote or local launcher. Verifies a release checksum when not running from a checkout.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="$(tr -d '[:space:]' < "${ROOT}/VERSION" 2>/dev/null || echo "1.0.0")"
REPO="${DEV_SETUP_REPO:-MSami625/dotfiles}"
ASSET="dev-setup-${VERSION}.tar.gz"
BASE_URL="${DEV_SETUP_RELEASE_URL:-https://github.com/${REPO}/releases/download/v${VERSION}}"

if [[ -x "${ROOT}/bootstrap.sh" && -f "${ROOT}/config/tools.json" ]]; then
  exec "${ROOT}/bootstrap.sh" "$@"
fi

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing required command: $1" >&2
    exit 1
  }
}

need curl
need sha256sum
need tar

TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "Downloading developer setup ${VERSION}..."
curl -fsSL "${BASE_URL}/${ASSET}" -o "${TMP}/${ASSET}"
curl -fsSL "${BASE_URL}/${ASSET}.sha256" -o "${TMP}/${ASSET}.sha256"
(
  cd "$TMP"
  sha256sum -c "${ASSET}.sha256"
)
tar -xzf "${TMP}/${ASSET}" -C "$TMP"
BUNDLE="$(find "$TMP" -maxdepth 1 -type d -name 'dev-setup-*' | head -n1)"
exec "${BUNDLE}/bootstrap.sh" "$@"
