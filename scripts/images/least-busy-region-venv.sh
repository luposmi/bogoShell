#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/../python-runtime.sh"
exec "$quickshell_python" "$SCRIPT_DIR/least_busy_region.py" "$@"
