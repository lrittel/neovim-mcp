#!/usr/bin/env bash
# PROTOTYPE for INT0001, throwaway. See README.md.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEMO=/tmp/neovim-mcp-demo
CONFIG="{\"mcpServers\":{\"nvim\":{\"command\":\"nvim\",\"args\":[\"-l\",\"$HERE/server.lua\"]}}}"

prepare() {
  if [[ ! -d $DEMO ]]; then
    mkdir "$DEMO"
    cp "$HERE"/demo/*.lua "$DEMO"
    echo 'API_TOKEN=fake-token-for-the-demo' >"$DEMO/.env"
  fi
}

case "${1:-}" in
  nvim)
    prepare
    cd "$DEMO"
    exec nvim cart.lua
    ;;
  claude)
    prepare
    cd "$DEMO"
    exec claude --mcp-config "$CONFIG" --allowedTools mcp__nvim
    ;;
  here)
    # Your own project: run this in the directory where Neovim is open.
    cd "${2:-$PWD}"
    exec claude --mcp-config "$CONFIG" --allowedTools mcp__nvim
    ;;
  reset)
    rm -rf "$DEMO"
    ;;
  test)
    exec nvim -l "$HERE/smoke.lua"
    ;;
  *)
    echo "Usage: $0 nvim | claude | here [dir] | reset | test" >&2
    exit 1
    ;;
esac
