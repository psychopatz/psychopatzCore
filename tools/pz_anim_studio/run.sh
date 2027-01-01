#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PYTHONPATH="${ROOT}${PYTHONPATH:+:${PYTHONPATH}}"

ensure_frontend() {
  local fe_dir="$ROOT/frontend"
  local dist_idx="$fe_dir/dist/index.html"
  if [[ -d "$fe_dir" && -f "$fe_dir/package.json" ]]; then
    if [[ ! -f "$dist_idx" ]] || [[ -n "$(find "$fe_dir/src" -type f -newer "$dist_idx" 2>/dev/null | head -n 1)" ]]; then
      echo "Building PZ Anim Studio Three.js frontend..." >&2
      (cd "$fe_dir" && [[ -d node_modules ]] || npm install --no-audit --no-fund >&2)
      (cd "$fe_dir" && npm run build >&2)
    fi
  fi
}

# Default (no args or flags starting with -): start the interactive 3D Workbench and open browser
if [[ $# -eq 0 || "${1:-}" == -* ]]; then
  ensure_frontend
  OPEN_FLAG=(--open)
  EXTRA=()
  for arg in "$@"; do
    if [[ "$arg" == "--no-browser" ]]; then
      OPEN_FLAG=()
    else
      EXTRA+=("$arg")
    fi
  done
  exec python3 -m pz_anim_studio workbench "${OPEN_FLAG[@]}" "${EXTRA[@]}"
fi

CMD="$1"
shift

case "$CMD" in
  test|tests)
    exec python3 -m unittest discover -s "$ROOT/tests" -v "$@"
    ;;
  workbench|wb|ui)
    ensure_frontend
    exec python3 -m pz_anim_studio workbench --open "$@"
    ;;
  mcp|list|inspect|render|verify|import|faces)
    exec python3 -m pz_anim_studio "$CMD" "$@"
    ;;
  help|-h|--help)
    cat <<'EOF'
PZ Anim Studio — Project Zomboid Build 42 Animation Workbench & MCP

Usage:
  ./run.sh                         Start 3D Skinned Workbench & open browser (auto-syncs AI edits)
  ./run.sh --port 9000             Start Workbench on custom port
  ./run.sh --no-browser            Start Workbench without opening browser
  ./run.sh --clip PNC_CarryIdle --pair PNC_Carried
                                   Start Workbench pre-loaded with 1 or 2 clips
  ./run.sh mcp                     Run stdio MCP server (used by FolderPass)
  ./run.sh test                    Run full automated verification suite
  ./run.sh list [query]            Search vanilla & Workshop mod .x clips
  ./run.sh inspect <clip>          Print JSON spatial telemetry for a clip
  ./run.sh render <clip> -o out.png [--pair <clip2>]
                                   Render headless multi-view PNG contact sheet
  ./run.sh verify <mod_root>       Run pz-anim-verify + .x math audit
  ./run.sh import <file> [-o out.x] [--in-place] [--ground-feet] [--loop]
                                   Import & auto-retarget .fbx/.glb/.gltf/.bvh to PZ .x
  ./run.sh faces [--qa-sheet out.png]
                                   Generate original 256x256 PC_Faces overlay PNGs
EOF
    ;;
  *)
    exec python3 -m pz_anim_studio "$CMD" "$@"
    ;;
esac
