#!/bin/bash
# Runs Signalwise's tests: the core package (Swift Testing) and the app's unit tests (headless, no UI driving).
source "$(dirname "$0")/common.sh"
cd "$ROOT/Packages/SignalwiseCore"
run_heavy swift test --scratch-path "$DERIVED/core-spm"
cd "$ROOT"
command -v xcodegen >/dev/null && xcodegen generate --quiet
LOG="$DERIVED/app-tests.log"
mkdir -p "$DERIVED"
status=0
run_heavy xcodebuild test -project Signalwise.xcodeproj -scheme Signalwise -configuration Debug \
  -derivedDataPath "$DERIVED" -scmProvider system -allowProvisioningUpdates -only-testing:SignalwiseTests \
  >"$LOG" 2>&1 || status=$?
grep -E "error:|✔|✘|TEST (SUCCEEDED|FAILED)|Test run with" "$LOG" || true
[ "$status" -eq 0 ] || echo "App tests failed (exit $status); full log: $LOG" >&2
exit "$status"
