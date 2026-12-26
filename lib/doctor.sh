#!/usr/bin/env bash
# Readiness checks. Does not install anything.

doctor_check_tool() {
  local id="$1"
  local check="$2"
  local scope="$3"
  if [[ "${CLI_ONLY}" -eq 1 && ( "$scope" == "desktop" || "$scope" == "docker" ) ]]; then
    record_status "$id" "pending" "skipped by --cli-only"
    return
  fi
  if [[ "${IS_WSL}" -eq 1 && "$scope" == "desktop" ]]; then
    record_status "$id" "pending" "desktop apps live on the Windows host"
    return
  fi
  if [[ "$scope" == "service" ]]; then
    record_status "$id" "pending" "start with: dev db start ${id/mongodb/mongo}"
    return
  fi
  if bash -lc "ensure_path(){ :; }; . \"${DEV_SETUP_DATA_DIR}/dev.sh\" 2>/dev/null; ${check}" >/dev/null 2>&1 \
    || bash -lc "$check" >/dev/null 2>&1; then
    record_status "$id" "ready" "check passed"
  else
    record_status "$id" "failed" "check failed: ${check}"
  fi
}

run_doctor() {
  detect_platform
  print_platform
  ensure_path
  local id scope check
  for id in $(inventory_ids); do
    scope="$(inventory_field "$id" scope)"
    check="$(inventory_field "$id" check)"
    doctor_check_tool "$id" "$check" "$scope"
  done
  print_summary
}
