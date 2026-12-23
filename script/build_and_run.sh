#!/bin/bash
# Builds Signalwise and launches the real app bundle.
#   script/build_and_run.sh              Debug build, live Wi-Fi
#   script/build_and_run.sh --release    Release build
#   script/build_and_run.sh --fixture apartment-150   Debug build replaying a recorded scan
#   script/build_and_run.sh --no-launch  build only
source "$(dirname "$0")/common.sh"
CONFIG=Debug
LAUNCH=1
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --release) CONFIG=Release ;;
    --no-launch) LAUNCH=0 ;;
    --fixture) ARGS+=(-fixture "$2"); shift ;;
    *) ARGS+=("$1") ;;
  esac
  shift
done
cd "$ROOT"
command -v xcodegen >/dev/null && xcodegen generate --quiet
run_heavy xcodebuild -project Signalwise.xcodeproj -scheme Signalwise -configuration "$CONFIG" \
  -derivedDataPath "$DERIVED" -scmProvider system -allowProvisioningUpdates build | grep -E "error:|warning:|BUILD" || true
APP="$DERIVED/Build/Products/$CONFIG/Signalwise.app"
[ -d "$APP" ] || { echo "Build failed: no app at $APP" >&2; exit 1; }
echo "Built $APP"
if [ "$LAUNCH" = 1 ]; then
  pkill -x Signalwise 2>/dev/null || true
  open -n "$APP" --args "${ARGS[@]+"${ARGS[@]}"}"
fi
