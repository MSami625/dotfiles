#!/usr/bin/env bash
# Runs inside a disposable distro container.
set -euo pipefail

ROOT="/opt/dev-setup"
export HOME="${HOME:-/home/devtest}"
cd "$ROOT"

echo "== detect =="
detect_line="$(bash -lc ". '$ROOT/lib/detect.sh'; detect_platform; echo DISTRO=\$DISTRO_ID FAMILY=\$OS_FAMILY PM=\$PACKAGE_MANAGER")"
echo "$detect_line"
case "$detect_line" in
  *"PM=apt"*|*"PM=pacman"*) ;;
  *) echo "unexpected package manager: $detect_line" >&2; exit 1 ;;
esac
if [[ -f /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  echo "$detect_line" | grep -q "DISTRO=${ID}"
fi

echo "== dry-run =="
before="$(find "$HOME" -mindepth 1 -maxdepth 2 2>/dev/null | sort || true)"
"$ROOT/bootstrap.sh" --dry-run --cli-only --yes
after="$(find "$HOME" -mindepth 1 -maxdepth 2 2>/dev/null | sort || true)"
if [[ "$before" != "$after" ]]; then
  echo "dry-run changed the home directory" >&2
  exit 1
fi

echo "== first install =="
"$ROOT/bootstrap.sh" --cli-only --yes

echo "== fresh shells =="
bash -lc 'source "$HOME/.local/share/dev-setup/dev.sh"; git --version; node -v; python3 --version; g++ --version | head -n1'
zsh -lc 'source "$HOME/.local/share/dev-setup/dev.sh"; node -v; pnpm -v; prisma --version >/dev/null'

echo "== smoke programs =="
tmpdir="$(mktemp -d)"
cat > "$tmpdir/hello.cpp" <<'EOF'
#include <iostream>
int main() { std::cout << "ok\n"; return 0; }
EOF
g++ "$tmpdir/hello.cpp" -o "$tmpdir/hello"
test "$("$tmpdir/hello")" = "ok"

bash -lc 'source "$HOME/.nvm/nvm.sh"; node -e "console.log(\"node-ok\")"' | grep -q node-ok

"$HOME/.local/share/dev-setup/py-app/bin/python" - <<'PY'
from fastapi import FastAPI
app = FastAPI()
@app.get("/health")
def health():
    return {"ok": True}
print("fastapi-ok")
PY

echo "== preserve existing setting =="
grep -q 'KEEP_ME=1' "$HOME/.bashrc"

echo "== second install =="
first_node="$(bash -lc 'source "$HOME/.nvm/nvm.sh"; node -v')"
"$ROOT/bootstrap.sh" --cli-only --yes
second_node="$(bash -lc 'source "$HOME/.nvm/nvm.sh"; node -v')"
test "$first_node" = "$second_node"
test "$(grep -c '>>> dev-setup >>>' "$HOME/.bashrc")" -eq 1
test "$(grep -c '>>> dev-setup >>>' "$HOME/.zshrc")" -eq 1

echo "== doctor =="
"$ROOT/bootstrap.sh" doctor --cli-only

echo "== recovery and update fixtures =="
# Interrupted download: a missing vendor URL must fail closed, then recover on rerun.
if ! bash -lc "
  DEV_SETUP_ROOT='$ROOT'
  DRY_RUN=0
  . '$ROOT/lib/common.sh'
  download 'https://127.0.0.1:1/missing-dev-setup-fixture' /tmp/missing-dev-setup-fixture
"; then
  echo "interrupted download failed closed"
else
  echo "interrupted download unexpectedly succeeded" >&2
  exit 1
fi
"$ROOT/bootstrap.sh" --cli-only --yes
"$ROOT/bootstrap.sh" --cli-only --yes --update
echo "container checks passed"
