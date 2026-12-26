#!/usr/bin/env bash
# Read the shared tool inventory. Uses Python 3 when present, otherwise a
# controlled parser so --dry-run never installs prerequisites.

INVENTORY_FILE="${DEV_SETUP_ROOT}/config/tools.json"

inventory_python() {
  command -v python3 >/dev/null 2>&1
}

inventory_ids() {
  local scope="${1:-}"
  if inventory_python; then
    python3 - "$INVENTORY_FILE" "$scope" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
scope = sys.argv[2]
for tool in data["tools"]:
    if not scope or tool["scope"] == scope:
        print(tool["id"])
PY
    return
  fi
  awk -v scope="$scope" '
    /"id":/ { id=$0; sub(/.*"id": "/, "", id); sub(/".*/, "", id) }
    /"scope":/ {
      sc=$0; sub(/.*"scope": "/, "", sc); sub(/".*/, "", sc)
      if (scope == "" || sc == scope) print id
    }
  ' "$INVENTORY_FILE"
}

inventory_field() {
  local id="$1"
  local field="$2"
  if inventory_python; then
    python3 - "$INVENTORY_FILE" "$id" "$field" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
wanted, field = sys.argv[2], sys.argv[3]
for tool in data["tools"]:
    if tool["id"] == wanted:
        value = tool.get(field, "")
        if isinstance(value, bool):
            print("true" if value else "false")
        elif isinstance(value, dict):
            print(json.dumps(value))
        elif isinstance(value, list):
            print(" ".join(value))
        else:
            print("" if value is None else value)
        break
PY
    return
  fi
  awk -v wanted="$id" -v field="$field" '
    $0 ~ "\"id\": \"" wanted "\"" { in_tool=1 }
    in_tool && $0 ~ "\"" field "\":" {
      line=$0
      sub(/^[^:]*:[[:space:]]*/, "", line)
      sub(/,$/, "", line)
      if (line ~ /^"/) {
        sub(/^"/, "", line)
        sub(/"$/, "", line)
        gsub(/\\"/, "\"", line)
      }
      print line
      exit
    }
    in_tool && /^    }/ { in_tool=0 }
  ' "$INVENTORY_FILE"
}

inventory_package() {
  local id="$1"
  local manager="$2"
  if inventory_python; then
    python3 - "$INVENTORY_FILE" "$id" "$manager" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
wanted, manager = sys.argv[2], sys.argv[3]
for tool in data["tools"]:
    if tool["id"] == wanted:
        value = (tool.get("packages") or {}).get(manager)
        print("" if value is None else value)
        break
PY
    return
  fi
  awk -v wanted="$id" -v manager="$manager" '
    $0 ~ "\"id\": \"" wanted "\"" { in_tool=1 }
    in_tool && /"packages":/ {
      line=$0
      pattern="\"" manager "\": "
      idx=index(line, pattern)
      if (idx == 0) { print ""; exit }
      rest=substr(line, idx + length(pattern))
      if (rest ~ /^null/) { print ""; exit }
      sub(/^"/, "", rest)
      sub(/".*/, "", rest)
      print rest
      exit
    }
    in_tool && /^    }/ { in_tool=0 }
  ' "$INVENTORY_FILE"
}

inventory_required() {
  local id="$1"
  local value
  value="$(inventory_field "$id" required)"
  [[ "$value" == "true" ]]
}

inventory_npm_globals() {
  if inventory_python; then
    python3 - "$INVENTORY_FILE" <<'PY'
import json, sys
print(" ".join(json.load(open(sys.argv[1], encoding="utf-8"))["npmGlobals"]))
PY
    return
  fi
  awk '/"npmGlobals"/,/]/ { if ($0 ~ /"/ && $0 !~ /npmGlobals/) { gsub(/[", ]/, "", $0); if ($0 != "") print } }' "$INVENTORY_FILE" | paste -sd' ' -
}

inventory_validate() {
  if inventory_python; then
    python3 - "$INVENTORY_FILE" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
assert data["schemaVersion"] == 1
ids = [tool["id"] for tool in data["tools"]]
assert len(ids) == len(set(ids)), "duplicate tool ids"
for tool in data["tools"]:
    for key in ("id", "name", "scope", "required", "versionPolicy", "check", "packages"):
        assert key in tool, f"missing {key} on {tool.get('id')}"
print("inventory ok")
PY
    return
  fi
  grep -q '"schemaVersion": 1' "$INVENTORY_FILE"
}
