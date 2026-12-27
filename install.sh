#!/usr/bin/env bash
# Stronghold CLI — Closed-Source 1-Command Installer (macOS / Linux)
# Installs the compiled native binary (no Python required, no source code exposed)
# into ~/.stronghold/bin, links ~/.local/bin/stronghold, and runs `stronghold setup`.
set -euo pipefail

INSTALL_DIR="${STRONGHOLD_INSTALL_DIR:-$HOME/.stronghold/bin}"
LINK_DIR="$HOME/.local/bin"
LOCAL_ARCHIVE=""
SKIP_SETUP=0
DOWNLOAD_URL="${STRONGHOLD_DOWNLOAD_URL:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --local-archive) LOCAL_ARCHIVE="$2"; shift 2 ;;
    --install-dir) INSTALL_DIR="$2"; shift 2 ;;
    --url) DOWNLOAD_URL="$2"; shift 2 ;;
    --skip-setup) SKIP_SETUP=1; shift ;;
    *) shift ;;
  esac
done

OS_RAW="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH_RAW="$(uname -m)"
OS_TAG="linux"
[[ "$OS_RAW" == "darwin" ]] && OS_TAG="macos"
ARCH_TAG="x64"
[[ "$ARCH_RAW" == "arm64" || "$ARCH_RAW" == "aarch64" ]] && ARCH_TAG="arm64"
SLUG="${OS_TAG}-${ARCH_TAG}"

echo ""
echo "============================================================"
echo "  STRONGHOLD CLI — Native Installer (${SLUG})"
echo "============================================================"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
ARCHIVE="${TMP_DIR}/stronghold-${SLUG}.tar.gz"

if [[ -n "$LOCAL_ARCHIVE" ]]; then
  echo "[1/4] Using local binary archive: $LOCAL_ARCHIVE"
  cp "$LOCAL_ARCHIVE" "$ARCHIVE"
else
  if [[ -z "$DOWNLOAD_URL" ]]; then
    DOWNLOAD_URL="https://github.com/nandhak6197-a11y/stronghold-releases/releases/latest/download/stronghold-${SLUG}.tar.gz"
  fi
  echo "[1/4] Downloading Stronghold native binary..."
  echo "      $DOWNLOAD_URL"
  curl -fsSL "$DOWNLOAD_URL" -o "$ARCHIVE"
fi

echo "[2/4] Extracting compiled runtime to $INSTALL_DIR ..."
rm -rf "$INSTALL_DIR"
mkdir -p "$INSTALL_DIR" "$LINK_DIR"
tar -xzf "$ARCHIVE" -C "$INSTALL_DIR"
chmod +x "$INSTALL_DIR/stronghold"

echo "[3/4] Linking $LINK_DIR/stronghold ..."
ln -sf "$INSTALL_DIR/stronghold" "$LINK_DIR/stronghold"
case ":$PATH:" in
  *":$LINK_DIR:"*) ;;
  *)
    for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
      if [[ -f "$rc" ]] && ! grep -q "$LINK_DIR" "$rc" 2>/dev/null; then
        printf '\nexport PATH="%s:$PATH"\n' "$LINK_DIR" >> "$rc"
      fi
    done
    export PATH="$LINK_DIR:$PATH"
    ;;
esac

VER_OUT="$("$INSTALL_DIR/stronghold" --version 2>&1 || true)"
echo "[4/4] Installed cleanly: $VER_OUT"

if [[ "$SKIP_SETUP" -eq 0 ]]; then
  echo ""
  "$INSTALL_DIR/stronghold" setup
else
  echo ""
  echo "Install complete! Run 'stronghold setup' to configure your provider & API key, then 'stronghold start'."
fi
