#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "$#" -eq 0 ]; then
    exec python3 "$DIR/convo_sandbox.py" --gui
fi

exec python3 "$DIR/convo_sandbox.py" "$@"
