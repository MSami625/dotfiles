#!/usr/bin/env bash
# Build a versioned installer bundle and checksum. Does not publish.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(tr -d '[:space:]' < "${ROOT}/VERSION")"
NAME="dev-setup-${VERSION}"
DIST="${ROOT}/dist"
STAGE="${DIST}/${NAME}"

rm -rf "$STAGE"
mkdir -p "$STAGE" "$DIST"

copy() {
  local path="$1"
  mkdir -p "${STAGE}/$(dirname "$path")"
  cp -a "${ROOT}/${path}" "${STAGE}/${path}"
}

copy VERSION
copy bootstrap.sh
copy install.sh
copy setup.ps1
copy compose.yaml
copy README.md
copy config/tools.json
copy config/vscode-extensions.txt
copy shell/dev.sh
copy bin/dev
for file in "${ROOT}"/lib/*.sh; do
  copy "lib/$(basename "$file")"
done

chmod +x "${STAGE}/bootstrap.sh" "${STAGE}/install.sh" "${STAGE}/bin/dev"

tar -C "$DIST" -czf "${DIST}/${NAME}.tar.gz" "$NAME"
(
  cd "$DIST"
  sha256sum "${NAME}.tar.gz" > "${NAME}.tar.gz.sha256"
)
echo "Wrote ${DIST}/${NAME}.tar.gz"
cat "${DIST}/${NAME}.tar.gz.sha256"
