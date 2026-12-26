#!/usr/bin/env bash
# Fast unit checks that do not install packages.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fail=0

assert() {
  local name="$1"
  shift
  if "$@"; then
    echo "PASS $name"
  else
    echo "FAIL $name"
    fail=1
  fi
}

assert "inventory validates" bash -lc "DEV_SETUP_ROOT='$ROOT'; . '$ROOT/lib/inventory.sh'; inventory_validate >/dev/null"

ids="$(DEV_SETUP_ROOT="$ROOT" bash -lc ". '$ROOT/lib/inventory.sh'; inventory_ids cli")"
assert "inventory lists git" grep -qx git <<<"$ids"
assert "inventory lists vscode" bash -lc "DEV_SETUP_ROOT='$ROOT'; . '$ROOT/lib/inventory.sh'; inventory_ids desktop | grep -qx vscode"
assert "grok build winget id" bash -lc "DEV_SETUP_ROOT='$ROOT'; . '$ROOT/lib/inventory.sh'; [[ \"\$(inventory_package grok-build winget)\" == Anysphere.Cursor ]]"
assert "dbeaver community winget id" bash -lc "DEV_SETUP_ROOT='$ROOT'; . '$ROOT/lib/inventory.sh'; [[ \"\$(inventory_package dbeaver winget)\" == DBeaver.DBeaver.Community ]]"
assert "bash inventory parser reads apt git" bash -lc "DEV_SETUP_ROOT='$ROOT'; PATH=/usr/bin:/bin; . '$ROOT/lib/inventory.sh'; inventory_python(){ return 1; }; [[ \"\$(inventory_package git apt)\" == git ]]"
assert "bash inventory parser treats null as empty" bash -lc "DEV_SETUP_ROOT='$ROOT'; . '$ROOT/lib/inventory.sh'; inventory_python(){ return 1; }; [[ -z \"\$(inventory_package aws apt)\" ]]"
assert "bash inventory parser preserves python check" bash -lc "DEV_SETUP_ROOT='$ROOT'; . '$ROOT/lib/inventory.sh'; inventory_python(){ return 1; }; inventory_field python3 check | grep -F 'import ensurepip, venv'"

detect_out="$(bash -lc ". '$ROOT/lib/detect.sh'; detect_platform; printf '%s %s %s\n' \"\$DISTRO_ID\" \"\$OS_FAMILY\" \"\$PACKAGE_MANAGER\"")"
assert "detect current host" test -n "$detect_out"

dry_home="$(mktemp -d)"
dry_log="$(mktemp)"
assert "dry-run makes no home changes" bash -lc "
  HOME='$dry_home' '$ROOT/bootstrap.sh' --dry-run --cli-only --yes >'$dry_log'
  test ! -e '$dry_home/.local/share/dev-setup/dev.sh'
  test ! -e '$dry_home/.bashrc'
"

assert "dry-run reports distro" grep -q "Detected" "$dry_log"
assert "help works" bash -lc "'$ROOT/bootstrap.sh' --help >/dev/null"
assert "unknown argument fails" bash -lc "! '$ROOT/bootstrap.sh' --not-a-real-flag >/dev/null 2>&1"
if bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/detect.sh'
  ARCH=aarch64
  OS_FAMILY=debian
  DISTRO_ID=debian
  assert_supported_platform
" >/dev/null 2>&1; then
  echo "FAIL unsupported arch fails closed"
  fail=1
else
  echo "PASS unsupported arch fails closed"
fi

# Shell integration is idempotent and preserves existing settings.
shell_home="$(mktemp -d)"
mkdir -p "$shell_home"
printf 'export KEEP_ME=1\n' > "$shell_home/.bashrc"
HOME="$shell_home" bash -lc "
  set -euo pipefail
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=0
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/shell.sh'
  install_shell_integration
  install_shell_integration
"
assert "existing bash setting preserved" grep -q 'KEEP_ME=1' "$shell_home/.bashrc"
count="$(grep -c '>>> dev-setup >>>' "$shell_home/.bashrc" || true)"
assert "managed block added once" test "$count" -eq 1
HOME="$shell_home" bash -lc "
  set -euo pipefail
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=0
  ASSUME_YES=1
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/clean.sh'
  init_dev_setup_runtime
  run_uninstall
"
assert "uninstall removes managed block" bash -lc "! grep -q '>>> dev-setup >>>' '$shell_home/.bashrc'"
assert "uninstall preserves existing bash setting" grep -q 'KEEP_ME=1' "$shell_home/.bashrc"

nvm_home="$(mktemp -d)"
mkdir -p "$nvm_home/.nvm/versions/node/v22.0.0/bin" "$nvm_home/.nvm/alias"
printf 'v22.0.0\n' > "$nvm_home/.nvm/alias/default"
printf '#!/bin/sh\necho v22.0.0\n' > "$nvm_home/.nvm/versions/node/v22.0.0/bin/node"
chmod +x "$nvm_home/.nvm/versions/node/v22.0.0/bin/node"
assert "shell puts default node on PATH without sourcing nvm" bash -lc "
  HOME='$nvm_home'
  . '$ROOT/shell/dev.sh'
  [[ \"\$(node -v)\" == v22.0.0 ]]
  declare -F nvm >/dev/null
"

# Docker selection fixtures
assert "cli-only skips docker" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  CLI_ONLY=1
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/docker.sh'
  install_docker | grep -q 'Skipping Docker'
"

assert "existing docker is preserved" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  CLI_ONLY=0
  IS_WSL=0
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/inventory.sh'
  . '$ROOT/lib/docker.sh'
  have() { [[ \"\$1\" == docker ]]; }
  docker() {
    if [[ \"\$1\" == compose ]]; then return 0; fi
    if [[ \"\$1\" == info ]]; then return 0; fi
    return 0
  }
  docker_cli_ready() { return 0; }
  docker_daemon_ready() { return 0; }
  install_docker
  [[ \"\${TOOL_STATUS[docker]}\" == present ]]
"

assert "stopped docker reports recovery" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  CLI_ONLY=0
  IS_WSL=0
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/inventory.sh'
  . '$ROOT/lib/docker.sh'
  docker_cli_ready() { return 0; }
  docker_daemon_ready() { return 1; }
  install_docker
  [[ \"\${TOOL_STATUS[docker]}\" == pending ]]
"

assert "desktop prereq failure falls back" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  CLI_ONLY=0
  IS_WSL=0
  OS_FAMILY=debian
  PACKAGE_MANAGER=apt
  DEV_SETUP_DOCKER_DESKTOP_DIR=/tmp/dev-setup-missing-desktop
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/inventory.sh'
  . '$ROOT/lib/docker.sh'
  docker_cli_ready() { return 1; }
  desktop_prereqs_ok() { echo 'no desktop session detected'; return 1; }
  install_docker_engine() { record_status docker ready 'fallback engine'; }
  install_docker | grep -q 'Falling back to Docker Engine'
"

assert "experimental desktop requires confirmation" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  CLI_ONLY=0
  IS_WSL=0
  OS_FAMILY=arch
  PACKAGE_MANAGER=pacman
  ASSUME_YES=1
  DEV_SETUP_DOCKER_DESKTOP_DIR=/tmp/dev-setup-missing-desktop
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/inventory.sh'
  . '$ROOT/lib/docker.sh'
  docker_cli_ready() { return 1; }
  desktop_prereqs_ok() { return 0; }
  confirm_experimental_desktop() { return 1; }
  install_docker_engine() { record_status docker ready 'fallback engine'; }
  install_docker | grep -q 'using Docker Engine'
"

assert "cursor install counts as grok build" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/desktop.sh'
  have() { [[ \"\$1\" == cursor ]]; }
  grok_build_present
"

assert "package selection uses apt git" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  . '$ROOT/lib/inventory.sh'
  [[ \"\$(inventory_package git apt)\" == git ]]
"
assert "package selection uses pacman github-cli" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  . '$ROOT/lib/inventory.sh'
  [[ \"\$(inventory_package gh pacman)\" == github-cli ]]
"

download_tmp="$(mktemp -d)"
cat > "$download_tmp/curl" <<EOF
#!/usr/bin/env bash
count_file="$download_tmp/count"
count=0
[[ -f "\$count_file" ]] && count=\$(cat "\$count_file")
count=\$((count + 1))
echo "\$count" > "\$count_file"
if [[ "\$count" -lt 2 ]]; then
  exit 1
fi
dest=""
while [[ \$# -gt 0 ]]; do
  if [[ "\$1" == -o ]]; then dest="\$2"; shift 2; continue; fi
  shift
done
printf 'ok' > "\$dest"
EOF
chmod +x "$download_tmp/curl"
assert "download retries then succeeds" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  . '$ROOT/lib/common.sh'
  PATH='$download_tmp:'\"\$PATH\"
  download 'https://example.invalid/file' '$download_tmp/out'
  [[ \"\$(cat '$download_tmp/out')\" == ok ]]
"

fail_home="$(mktemp -d)"
assert "unavailable package records failure" bash -lc "
  HOME='$fail_home'
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=0
  UPDATE=0
  PACKAGE_MANAGER=apt
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/inventory.sh'
  . '$ROOT/lib/packages.sh'
  command_ready() { return 1; }
  pkg_install_names() { return 1; }
  have() { return 0; }
  install_cli_packages >/dev/null
  [[ \"\${TOOL_STATUS[git]}\" == failed ]]
"

assert "explicit update upgrades present packages" bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=1
  UPDATE=1
  PACKAGE_MANAGER=apt
  . '$ROOT/lib/common.sh'
  . '$ROOT/lib/inventory.sh'
  . '$ROOT/lib/packages.sh'
  command_ready() { return 0; }
  pkg_upgrade_names() { return 0; }
  have() { return 0; }
  aws() { echo 'aws-cli/2'; }
  install_aws_cli() { record_status aws ready updated; }
  install_cli_packages | grep -q 'Updating git'
"

assert "help mentions uninstall" bash -lc "'$ROOT/bootstrap.sh' --help | grep -q uninstall"

rm -rf "$dry_home" "$shell_home" "$download_tmp" "$fail_home" "$nvm_home"
exit "$fail"
