#!/usr/bin/env bash
# The test files that open the engine, run by the run plan: for a release
# runner (.github/actions/engine-tests) and for a Mac of ours
# (tool/apple_tests.sh), which ask one question and must get one answer.
#
#   bash tool/engine_tests.sh <where the list goes>
#
# The selector is ONE script: Windows ARM64 asks it too, before it leaves
# its own out. It exits 1 when it selects nothing, and so does this.
# ⚠️--no-cache: a green kept on the machine knows every file it was made of,
# and not the Xcode that built the engine. A runner has none kept.
set -euo pipefail
cd "$(dirname "$0")/.."
list=$1
bash tool/native_parity_tests.sh > "$list"
echo "engine subset: $(wc -l < "$list" | tr -d ' ') of $(find test -name '*_test.dart' | wc -l | tr -d ' ') files"
# Run by the run plan, as every list run goes: the pins that wait for the
# collector alone and last (tool/affected_tests.dart).
dart tool/affected_tests.dart --files-from "$list" --no-cache || {
  status=$?
  # A native crash on a Mac is one line here; its stack is in the crash
  # report macOS writes beside it. ⛔A runner's alone: the reports of a
  # person's Mac are of everything on it.
  if [ "${RUNNER_OS:-}" = macOS ]; then
    python3 tool/print_mac_crash_reports.py
  fi
  exit $status
}
