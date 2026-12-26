#!/usr/bin/env bash
# Linux/WSL entry point for the portable developer environment.
set -euo pipefail

DEV_SETUP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
. "${DEV_SETUP_ROOT}/lib/common.sh"
. "${DEV_SETUP_ROOT}/lib/inventory.sh"
. "${DEV_SETUP_ROOT}/lib/detect.sh"
. "${DEV_SETUP_ROOT}/lib/apt.sh"
. "${DEV_SETUP_ROOT}/lib/pacman.sh"
. "${DEV_SETUP_ROOT}/lib/preflight.sh"
. "${DEV_SETUP_ROOT}/lib/packages.sh"
. "${DEV_SETUP_ROOT}/lib/node.sh"
. "${DEV_SETUP_ROOT}/lib/python.sh"
. "${DEV_SETUP_ROOT}/lib/desktop.sh"
. "${DEV_SETUP_ROOT}/lib/docker.sh"
. "${DEV_SETUP_ROOT}/lib/shell.sh"
. "${DEV_SETUP_ROOT}/lib/doctor.sh"
. "${DEV_SETUP_ROOT}/lib/clean.sh"

usage() {
  cat <<'EOF'
Usage:
  ./bootstrap.sh [--dry-run] [--update] [--cli-only] [--yes] [--extensions]
  ./bootstrap.sh doctor [--cli-only]
  ./bootstrap.sh clean [--dry-run]
  ./bootstrap.sh uninstall [--dry-run] [--yes]

Options:
  --dry-run      Preview changes without installing or writing files
  --update       Upgrade managed tools that are already installed
  --cli-only     Skip desktop apps and Docker provisioning
  --yes          Accept prompts such as Arch system updates
  --extensions   Install the optional VS Code/Grok Build extension list
  doctor         Check readiness without installing anything
  clean          Remove temp downloads and incomplete extracts
  uninstall      Remove managed shell blocks and installer files
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) DRY_RUN=1 ;;
      --update) UPDATE=1 ;;
      --cli-only) CLI_ONLY=1 ;;
      --yes|-y) ASSUME_YES=1 ;;
      --extensions) INSTALL_EXTENSIONS=1 ;;
      doctor) COMMAND="doctor" ;;
      clean) COMMAND="clean" ;;
      uninstall) COMMAND="uninstall" ;;
      -h|--help) usage; exit 0 ;;
      *) die "Unknown argument: $1" ;;
    esac
    shift
  done
}

main() {
  parse_args "$@"
  inventory_validate >/dev/null
  init_dev_setup_runtime
  ensure_path

  if [[ "$COMMAND" == "doctor" ]]; then
    run_doctor
    exit $?
  fi
  if [[ "$COMMAND" == "clean" ]]; then
    run_clean
    exit $?
  fi
  if [[ "$COMMAND" == "uninstall" ]]; then
    run_uninstall
    exit $?
  fi

  if [[ "${DRY_RUN}" -eq 0 ]]; then
    mkdir -p "${DEV_SETUP_STATE_DIR}"
    : > "${DEV_SETUP_STATUS_FILE}"
  fi

  log "Starting developer environment setup ${DEV_SETUP_VERSION}"
  preflight

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    log "Dry-run only. No packages, files, or services will be changed."
  fi

  run_step "CLI packages" install_cli_packages
  run_step "Git defaults" configure_git_defaults
  run_step "Node.js toolchain" install_node_toolchain
  run_step "Python toolchain" install_python_toolchain
  run_step "Shell integration" install_shell_integration
  run_step "Desktop apps" install_desktop_apps
  run_step "Docker" install_docker

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    print_summary || true
    log "Dry-run complete. No changes were made."
    exit 0
  fi

  if print_summary; then
    log "Open a new terminal, then run: ./bootstrap.sh doctor"
    exit 0
  fi
  exit 1
}

main "$@"
