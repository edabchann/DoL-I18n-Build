#!/usr/bin/env bash
# Local build script for DoL-I18n-Build.
#
# What it does (a Linux-friendly local equivalent of
# .github/workflows/Build-I18N-Json.yml):
#   1. fetch/use vrelnir_localization
#   2. uv sync + uv run build.py -> data/json/i18n.json
#   3. fetch/update edabchann/sugarcube-2-ModLoader
#   4. build ModLoader core and mod/i18n
#   5. copy i18n.json, update boot.json, pack ModI18N.mod.zip
#   6. place the result in DoL-I18n-Build/ as:
#        ModI18N-<game-version>-chs-<chinese-version>.mod.zip
#
# Usage:
#   ./build-local.sh [CHINESE_VERSION]
#
# Environment variables:
#   PARATRANZ_TOKEN   required; if absent, read from VRELNIR_DIR/.env
#   VRELNIR_DIR       existing vrelnir_localization checkout; auto-detected if omitted
#   VRELNIR_REPO      default https://github.com/edabchann/vrelnir_localization.git
#   MODLOADER_REPO    default https://github.com/edabchann/sugarcube-2-ModLoader.git
#   SOURCE_TYPE       default common
#   SKIP_UPDATE=1     don't fetch remote updates
#   SKIP_YARN_INSTALL=1 skip yarn install when node_modules already exists
#   BUILD_ROOT        default <repo>/.local-build
#
# The script never prints the Paratranz token.

set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BUILD_ROOT="${BUILD_ROOT:-$ROOT/.local-build}"
WORK="$BUILD_ROOT/i18n-build"
MODLOADER_DIR="$WORK/ModLoader"
MANAGED_VRELNIR="$WORK/vrelnir_localization"
VRELNIR_REPO="${VRELNIR_REPO:-https://github.com/edabchann/vrelnir_localization.git}"
MODLOADER_REPO="${MODLOADER_REPO:-https://github.com/edabchann/sugarcube-2-ModLoader.git}"
MODLOADER_BRANCH="${MODLOADER_BRANCH:-master}"
SOURCE_TYPE="${SOURCE_TYPE:-common}"
CHINESE_VERSION="${1:-${CHINESE_VERSION:-local-$(date +%Y%m%d-%H%M%S)}}"
SKIP_UPDATE="${SKIP_UPDATE:-0}"
SKIP_YARN_INSTALL="${SKIP_YARN_INSTALL:-0}"

mkdir -p "$WORK" "$BUILD_ROOT"
export npm_config_cache="${LOCAL_NPM_CACHE:-$BUILD_ROOT/npm-cache}"
export NPM_CONFIG_CACHE="$npm_config_cache"
export COREPACK_HOME="${COREPACK_HOME:-$BUILD_ROOT/corepack-cache}"
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0
export YARN_GLOBAL_FOLDER="${YARN_GLOBAL_FOLDER:-$BUILD_ROOT/yarn-global}"
export YARN_CACHE_FOLDER="${YARN_CACHE_FOLDER:-$BUILD_ROOT/yarn-cache}"
export YARN_ENABLE_GLOBAL_CACHE=false
export YARN_ENABLE_IMMUTABLE_INSTALLS=false
export YARN_NODE_LINKER=node-modules
export UV_CACHE_DIR="${UV_CACHE_DIR:-$BUILD_ROOT/uv-cache}"
export UV_PYTHON_INSTALL_DIR="${UV_PYTHON_INSTALL_DIR:-$BUILD_ROOT/uv-python}"

log()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die()  { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

for tool in git node npm uv zip sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "missing required command: $tool"
done

# ---------- vrelnir_localization ----------
find_vrelnir_dir() {
  if [[ -n "${VRELNIR_DIR:-}" ]]; then
    [[ -d "$VRELNIR_DIR" ]] || die "VRELNIR_DIR does not exist: $VRELNIR_DIR"
    printf '%s\n' "$VRELNIR_DIR"
    return
  fi
  local c
  for c in "$ROOT/../vrelnir_localization" "$ROOT/../../vrelnir_localization" "$MANAGED_VRELNIR"; do
    if [[ -d "$c" ]]; then printf '%s\n' "$c"; return; fi
  done
  printf '%s\n' "$MANAGED_VRELNIR"
}

VRELNIR_DIR="$(find_vrelnir_dir)"
if [[ ! -d "$VRELNIR_DIR/.git" ]]; then
  log "Clone vrelnir_localization"
  rm -rf "$VRELNIR_DIR"
  git clone --depth 1 --branch main "$VRELNIR_REPO" "$VRELNIR_DIR"
elif [[ "$SKIP_UPDATE" != 1 ]]; then
  log "Update vrelnir_localization"
  if [[ "$VRELNIR_DIR" == "$MANAGED_VRELNIR" ]]; then
    git -C "$VRELNIR_DIR" fetch --depth 1 origin main
    git -C "$VRELNIR_DIR" checkout -f -B local-build FETCH_HEAD
  else
    info "using user checkout without modifying its branch: $VRELNIR_DIR"
  fi
fi

if [[ -z "${PARATRANZ_TOKEN:-}" && -f "$VRELNIR_DIR/.env" ]]; then
  PARATRANZ_TOKEN="$(sed -nE 's/^[[:space:]]*PARATRANZ_TOKEN[[:space:]]*=[[:space:]]*//p' "$VRELNIR_DIR/.env" | head -n1 | tr -d '\r')"
  [[ -n "$PARATRANZ_TOKEN" ]] && info "PARATRANZ_TOKEN loaded from $VRELNIR_DIR/.env"
fi
[[ -n "${PARATRANZ_TOKEN:-}" ]] || die "PARATRANZ_TOKEN is not set. Put it in the environment or in $VRELNIR_DIR/.env"
export PARATRANZ_TOKEN
export CHINESE_VERSION
export SOURCE_TYPE

log "Build i18n.json (uv sync + build.py)"
cd "$VRELNIR_DIR"
uv sync
uv run build.py
I18N_JSON="$VRELNIR_DIR/data/json/i18n.json"
[[ -s "$I18N_JSON" ]] || die "i18n.json was not generated: $I18N_JSON"
GAME_VERSION="$(cat "$VRELNIR_DIR/degrees-of-lewdity-master/version" | tr -d '\r\n')"
[[ -n "$GAME_VERSION" ]] || die "cannot read game version from vrelnir_localization"
info "game version: $GAME_VERSION"

# ---------- ModLoader + mod/i18n ----------
if [[ ! -d "$MODLOADER_DIR/.git" ]]; then
  log "Clone ModLoader"
  rm -rf "$MODLOADER_DIR"
  git clone --depth 1 --branch "$MODLOADER_BRANCH" "$MODLOADER_REPO" "$MODLOADER_DIR"
elif [[ "$SKIP_UPDATE" != 1 ]]; then
  log "Update ModLoader"
  git -C "$MODLOADER_DIR" fetch --depth 1 origin "$MODLOADER_BRANCH"
  git -C "$MODLOADER_DIR" checkout -f -B master FETCH_HEAD
fi
log "Update mod/i18n submodule"
git -C "$MODLOADER_DIR" submodule sync -- mod/i18n
git -C "$MODLOADER_DIR" submodule update --init --remote --depth 1 -- mod/i18n

# Local corepack fallback; Node 24 no longer ships it in all distributions.
if command -v corepack >/dev/null 2>&1; then
  COREPACK_BIN="$(command -v corepack)"
else
  COREPACK_BIN="$WORK/tools/corepack/node_modules/.bin/corepack"
  if [[ ! -x "$COREPACK_BIN" ]]; then
    log "Install local corepack"
    mkdir -p "$WORK/tools/corepack"
    npm install --prefix "$WORK/tools/corepack" --no-audit --no-fund corepack@0.34.5
  fi
fi
yarn_in() {
  local dir="$1"; shift
  ( cd "$dir" && "$COREPACK_BIN" yarn "$@" )
}

log "Build ModLoader core"
if [[ "$SKIP_YARN_INSTALL" != 1 || ! -d "$MODLOADER_DIR/node_modules" ]]; then
  yarn_in "$MODLOADER_DIR" install
fi
for task in ts:BeforeSC2 webpack:BeforeSC2 webpack:BeforeSC2-comp ts:ForSC2 webpack:insertTools tras:babel; do
  info "ModLoader: $task"
  yarn_in "$MODLOADER_DIR" run "$task"
done
[[ -f "$MODLOADER_DIR/dist-insertTools/packModZip.js" ]] || die "packModZip.js was not generated"

log "Build mod/i18n"
I18N_MOD_DIR="$MODLOADER_DIR/mod/i18n"
if [[ "$SKIP_YARN_INSTALL" != 1 || ! -d "$I18N_MOD_DIR/node_modules" ]]; then
  yarn_in "$I18N_MOD_DIR" install
fi
yarn_in "$I18N_MOD_DIR" run ts:build
yarn_in "$I18N_MOD_DIR" run build:webpack

cp -f "$I18N_JSON" "$I18N_MOD_DIR/i18n.json"
node "$ROOT/change_mod_version.js" "$I18N_MOD_DIR/boot.json" "$CHINESE_VERSION" "$GAME_VERSION"
(
  cd "$I18N_MOD_DIR"
  node "$MODLOADER_DIR/dist-insertTools/packModZip.js" boot.json
)
[[ -s "$I18N_MOD_DIR/ModI18N.mod.zip" ]] || die "ModI18N.mod.zip was not generated"

SAFE_VERSION="$(printf '%s' "$CHINESE_VERSION" | tr -cs 'A-Za-z0-9._-' '-' | sed 's/^-//;s/-$//')"
OUT_ZIP="$ROOT/ModI18N-${GAME_VERSION}-chs-${SAFE_VERSION}.mod.zip"
cp -f "$I18N_MOD_DIR/ModI18N.mod.zip" "$OUT_ZIP"

log "Done"
info "zip:  $OUT_ZIP"
info "size: $(stat -c '%s bytes' "$OUT_ZIP")"
info "sha256: $(sha256sum "$OUT_ZIP" | awk '{print $1}')"
