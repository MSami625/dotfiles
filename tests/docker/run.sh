#!/usr/bin/env bash
# Disposable Linux matrix: Manjaro, Arch, Ubuntu, Debian.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGETS=("$@")
if [[ "${#TARGETS[@]}" -eq 0 ]]; then
  TARGETS=(manjaro arch ubuntu debian)
fi

if ! docker info >/dev/null 2>&1; then
  echo "Docker daemon is not reachable. Start Docker Desktop or the docker service." >&2
  exit 1
fi
if ! docker compose version >/dev/null 2>&1; then
  echo "Docker Compose is required." >&2
  exit 1
fi

image_for() {
  case "$1" in
    manjaro) echo "manjarolinux/base:latest" ;;
    arch) echo "archlinux:base" ;;
    ubuntu) echo "ubuntu:26.04" ;;
    debian) echo "debian:13" ;;
    *) echo "unknown target $1" >&2; return 1 ;;
  esac
}

prepare_cmd() {
  case "$1" in
    manjaro)
      cat <<'EOF'
set -euo pipefail
pacman-key --init
pacman -Syu --noconfirm
pacman -S --needed --noconfirm manjaro-keyring sudo bash zsh ca-certificates curl tar gzip
id devtest >/dev/null 2>&1 || useradd -m -s /bin/bash devtest
echo 'devtest ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/devtest
printf 'export KEEP_ME=1\n' > /home/devtest/.bashrc
chown devtest:devtest /home/devtest/.bashrc
EOF
      ;;
    arch)
      cat <<'EOF'
set -euo pipefail
pacman-key --init
pacman -Syu --noconfirm
pacman -S --needed --noconfirm sudo bash zsh ca-certificates curl tar gzip
id devtest >/dev/null 2>&1 || useradd -m -s /bin/bash devtest
echo 'devtest ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/devtest
printf 'export KEEP_ME=1\n' > /home/devtest/.bashrc
chown devtest:devtest /home/devtest/.bashrc
EOF
      ;;
    ubuntu|debian)
      cat <<'EOF'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y sudo bash zsh ca-certificates curl tar gzip
id devtest >/dev/null 2>&1 || useradd -m -s /bin/bash devtest
echo 'devtest ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/devtest
printf 'export KEEP_ME=1\n' > /home/devtest/.bashrc
chown devtest:devtest /home/devtest/.bashrc
EOF
      ;;
  esac
}

failures=0
for target in "${TARGETS[@]}"; do
  image="$(image_for "$target")"
  name="dev-setup-test-${target}-$$"
  echo "==== ${target} (${image}) ===="
  if ! docker pull "$image"; then
    echo "BASE IMAGE UNAVAILABLE: ${image}"
    failures=$((failures + 1))
    continue
  fi
  digest="$(docker image inspect --format '{{index .RepoDigests 0}}' "$image" 2>/dev/null || echo "$image")"
  echo "Using ${digest}"

  cleanup() {
    docker rm -f "$name" >/dev/null 2>&1 || true
  }
  trap cleanup EXIT

  mkdir -p "${ROOT}/tests/docker/logs"
  if ! docker run -d --rm --name "$name" \
    --dns 1.1.1.1 --dns 8.8.8.8 \
    -v "${ROOT}:/opt/dev-setup:ro" \
    "$image" sleep 3600; then
    echo "FAILED to start ${target}"
    failures=$((failures + 1))
    trap - EXIT
    continue
  fi

  if ! docker exec "$name" bash -lc "$(prepare_cmd "$target")"; then
    echo "FAILED to prepare ${target}"
    failures=$((failures + 1))
    cleanup
    trap - EXIT
    continue
  fi

  if docker exec -u devtest -e HOME=/home/devtest "$name" bash /opt/dev-setup/tests/docker/inside.sh \
    | tee "${ROOT}/tests/docker/logs/${target}.log"; then
    echo "PASS ${target}"
  else
    echo "FAIL ${target}"
    failures=$((failures + 1))
  fi
  cleanup
  trap - EXIT
done

if [[ "$failures" -gt 0 ]]; then
  echo "${failures} target(s) failed"
  exit 1
fi
echo "All requested container targets passed"
