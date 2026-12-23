#!/bin/bash
# Shared settings for Signalwise's scripts.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/Signalwise-local"
# Optional build queue: SIGNALWISE_BUILD_SLOT (or ../.parallel-build/build-slot.sh next to the repo) is called as
# "<script> Signalwise -- <command>" for heavy builds. Without one, builds run directly.
run_heavy() {
  if [ -n "$SLOT" ] && [ -x "$SLOT" ]; then "$SLOT" Signalwise -- "$@"; else "$@"; fi
}
