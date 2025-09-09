#!/usr/bin/env bash
set -euo pipefail

# =============== Config: targets (package => bad version) ===============
declare -A TARGETS=(
  [backslash]="0.2.1"
  [chalk]="5.6.1"
  [chalk-template]="1.1.1"
  [color-convert]="3.1.1"
  [color-name]="2.0.1"
  [color-string]="2.1.1"
  [wrap-ansi]="9.0.1"
  [supports-hyperlinks]="4.1.1"
  [strip-ansi]="7.1.1"
  [slice-ansi]="7.1.1"
  [simple-swizzle]="0.2.3"
  [is-arrayish]="0.3.3"
  [error-ex]="1.3.3"
  [has-ansi]="6.0.1"
  [ansi-regex]="6.2.1"
  [ansi-styles]="6.2.2"
  [supports-color]="10.2.1"
  [proto-tinker-wc]="1.8.7"
  [debug]="4.4.2"
)

# =============== Helpers ===============
has() { command -v "$1" >/dev/null 2>&1; }

yell() { printf '\033[1;33m%s\033[0m\n' "$*"; }
err()  { printf '\033[1;31m%s\033[0m\n' "$*" >&2; }
ok()   { printf '\033[1;32m%s\033[0m\n' "$*"; }
dim()  { printf '\033[2m%s\033[0m\n' "$*"; }

ROOT="$(pwd)"

PKG_JSON="package.json"
LOCK_NPM="package-lock.json"
LOCK_YARN="yarn.lock"
LOCK_PNPM="pnpm-lock.yaml"

found_any=false

# Collect matches: name|bad_ver|found_ver|source|path
RESULTS=()

add_result() {
  local name="$1" bad="$2" found="$3" source="$4" path="$5"
  RESULTS+=("${name}|${bad}|${found}|${source}|${path}")
  found_any=true
}

# =============== Scanners ===============

scan_node_modules() {
  local name="$1"
  local target_ver="$2"
  if [ -d "node_modules" ]; then
    # Find up to 50 installed copies
    while IFS= read -r pjson; do
      # Read version quickly (jq if present, else grep)
      local ver=""; 
      if has jq; then
        ver="$(jq -r '.version // empty' "$pjson" 2>/dev/null || true)"
      fi
      if [ -z "$ver" ]; then
        ver="$(grep -Eo '"version"\s*:\s*"[^"]+"' "$pjson" 2>/dev/null | head -n1 | sed -E 's/.*"version"\s*:\s*"([^"]+)".*/\1/')"
      fi
      if [ -n "$ver" ] && [ "$ver" = "$target_ver" ]; then
        add_result "$name" "$target_ver" "$ver" "node_modules" "$(dirname "$pjson")"
      fi
    done < <(find node_modules -type f -path "*/${name}/package.json" -maxdepth 6 2>/dev/null | head -n 50)
  fi
}

scan_package_lock() {
  local name="$1"
  local target_ver="$2"
  [ -f "$LOCK_NPM" ] || return 0
  if has jq; then
    # package-lock v2/v3: .packages entries with name + version
    while IFS= read -r v; do
      if [ "$v" = "$target_ver" ]; then
        add_result "$name" "$target_ver" "$v" "$LOCK_NPM" "$LOCK_NPM"
      fi
    done < <(jq -r --arg n "$name" '
      [.packages[]? | select(.name == $n) | .version] // empty | .[]
    ' "$LOCK_NPM" 2>/dev/null || true)
  else
    # Fallback grep: look for blocks "name":"X" then "version":"Y"
    if grep -q "\"name\"\\s*:\\s*\"$name\"" "$LOCK_NPM"; then
      if grep -q "\"version\"\\s*:\\s*\"$target_ver\"" "$LOCK_NPM"; then
        add_result "$name" "$target_ver" "$target_ver" "$LOCK_NPM" "$LOCK_NPM"
      fi
    fi
  fi
}

scan_yarn_lock() {
  local name="$1"
  local target_ver="$2"
  [ -f "$LOCK_YARN" ] || return 0
  # Works for yarn classic/berry locks since the "version" line exists
  # Find stanza(s) for the package and check version line
  # Handle multiple ranges by scanning blocks starting with '<name>@'
  awk -v pkg="$name" -v bad="$target_ver" '
    BEGIN{ inblk=0; v="" }
    /^[^[:space:]]/ { inblk=0; v="" } 
    $0 ~ "^"pkg"@" { inblk=1; next }
    inblk==1 && $1 ~ /version/ {
      if (match($0, /"([^"]+)"/, m)) {
        v=m[1];
        if (v==bad) { print v }
      }
      inblk=0
    }
  ' "$LOCK_YARN" | while read -r v; do
    [ -n "$v" ] && add_result "$name" "$target_ver" "$v" "$LOCK_YARN" "$LOCK_YARN"
  done
}

scan_pnpm_lock() {
  local name="$1"
  local target_ver="$2"
  [ -f "$LOCK_PNPM" ] || return 0
  if has yq; then
    # pnpm-lock.yaml v9+: packages: { '<name>@<range>': { version: X } }
    while IFS= read -r v; do
      if [ "$v" = "$target_ver" ]; then
        add_result "$name" "$target_ver" "$v" "$LOCK_PNPM" "$LOCK_PNPM"
      fi
    done < <(yq -r --arg n "$name" '
      .packages // {} | to_entries[] | select(.key | test("^" + $n + "@"))
      | .value.version // empty
    ' "$LOCK_PNPM" 2>/dev/null || true)
  else
    # Fallback grep: look for "  version: X" lines within a stanza of name@
    if grep -E "^[[:space:]]*$name@" "$LOCK_PNPM" -n >/dev/null 2>&1; then
      # naive: just check if version line with exact version exists
      if grep -E "^[[:space:]]*version:[[:space:]]*$target_ver([[:space:]]|$)" "$LOCK_PNPM" >/dev/null 2>&1; then
        add_result "$name" "$target_ver" "$target_ver" "$LOCK_PNPM" "$LOCK_PNPM"
      fi
    fi
  fi
}

scan_manager_tree() {
  local name="$1"
  local target_ver="$2"

  # npm ls
  if has npm; then
    # Try to use npm ls (ignore non-zero exit when unmet)
    local out
    out="$(npm ls "$name" --all --json 2>/dev/null || true)"
    if [ -n "$out" ]; then
      if has jq; then
        while IFS= read -r v; do
          [ "$v" = "$target_ver" ] && add_result "$name" "$target_ver" "$v" "npm ls" "tree"
        done < <(printf '%s' "$out" | jq -r '..|objects|select(has("name") and .name=="'"$name"'")|.version // empty' 2>/dev/null || true)
      else
        # Grep fallback
        echo "$out" | grep -Eo '"name":"'"$name"'","version":"[^"]+"' \
          | sed -E 's/.*"version":"([^"]+)".*/\1/' \
          | while read -r v; do
              [ "$v" = "$target_ver" ] && add_result "$name" "$target_ver" "$v" "npm ls" "tree"
            done
      fi
    fi
  fi

  # yarn list
  if has yarn; then
    local yout
    # Yarn classic prints trees; berry prints JSON lines; we normalize.
    yout="$(yarn list --pattern "$name" --json 2>/dev/null || true)"
    if [ -n "$yout" ]; then
      # Extract versions like "name@x.y.z"
      echo "$yout" | grep -Eo "$name@[^,} ]+" | sed -E 's/^'"$name"'@//' \
        | while read -r v; do
            [ "$v" = "$target_ver" ] && add_result "$name" "$target_ver" "$v" "yarn list" "tree"
          done
    fi
  fi

  # pnpm list
  if has pnpm; then
    local pout
    pout="$(pnpm list "$name" --depth Infinity --json 2>/dev/null || true)"
    if [ -n "$pout" ]; then
      if has jq; then
        printf '%s' "$pout" | jq -r '..|objects|select(has("name") and .name=="'"$name"'")|.version // empty' \
          | while read -r v; do
              [ "$v" = "$target_ver" ] && add_result "$name" "$target_ver" "$v" "pnpm list" "tree"
            done
      else
        echo "$pout" | grep -Eo '"name":"'"$name"'","version":"[^"]+"' \
          | sed -E 's/.*"version":"([^"]+)".*/\1/' \
          | while read -r v; do
              [ "$v" = "$target_ver" ] && add_result "$name" "$target_ver" "$v" "pnpm list" "tree"
            done
      fi
    fi
  fi
}

# =============== Runner ===============

yell "Scanning for compromised packages (Sep 2025) in: $ROOT"
dim  "Tips: install jq (and yq) for better accuracy. This script is read-only."

for name in "${!TARGETS[@]}"; do
  bad="${TARGETS[$name]}"
  scan_package_lock "$name" "$bad"
  scan_yarn_lock "$name" "$bad"
  scan_pnpm_lock "$name" "$bad"
  scan_node_modules "$name" "$bad"
  scan_manager_tree "$name" "$bad"
done

# =============== Report ===============
printf "\n"
if [ "${#RESULTS[@]}" -eq 0 ]; then
  ok "✅ No exact matches to the compromised versions were found."
  exit 0
fi

yell "⚠️  FOUND potential matches (exact version = compromised):"
printf "\n%-22s | %-10s | %-10s | %-18s | %s\n" "Package" "BadVer" "FoundVer" "Source" "Path/Ref"
printf -- "-----------------------+------------+------------+--------------------+-----------------------------\n"
for row in "${RESULTS[@]}"; do
  IFS='|' read -r n b f s p <<< "$row"
  printf "%-22s | %-10s | %-10s | %-18s | %s\n" "$n" "$b" "$f" "$s" "$p"
done

cat <<'EOF'

Next steps (recommended):
  1) Pin safe versions in package.json and re-generate lockfiles.
  2) Run: npm|yarn|pnpm dedupe && clean install.
  3) Consider SCA tools (e.g., semgrep, socket.dev) for CI checks.
  4) If any wallet-related code runs client-side, re-audit transactions (clear-signing).
EOF
