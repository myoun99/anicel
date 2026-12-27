#!/usr/bin/env bash
# Adversarial test for guard_dart_run.sh, run by hand:
#   bash tool/session_hooks/guard_dart_run_test.sh
# The payloads are what Claude Code hands a PreToolUse hook: the command as
# a JSON string (a Windows backslash doubled), the call's description after.
G="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/guard_dart_run.sh"
pass=0; fail=0

t() { # name, command as JSON string text, expected(block|allow)
  out=$(printf '{"tool_input":{"command":"%s","description":"x"}}' "$2" | bash "$G")
  got=$([ -n "$out" ] && echo block || echo allow)
  if [ "$got" = "$3" ]; then pass=$((pass+1)); mark="ok  "
  else fail=$((fail+1)); mark="FAIL"; fi
  printf '%s  %-46s got=%-5s want=%s\n' "$mark" "$1" "$got" "$3"
}

# The machine's folder is the test's own: no window of the machine's is read,
# and none is opened on it.
export LOCALAPPDATA="$(mktemp -d)" XDG_CACHE_HOME=
trap 'rm -rf "$LOCALAPPDATA"' EXIT
. "$(dirname "$G")/../machine_folder.sh"
LINE="$MACHINE_FOLDER/test_queue"
mkdir -p "$LINE"
window() { printf '%s\t%s\n' "$(($(date +%s) + $1))" "a game" > "$LINE/window"; }

# A lane of the checkout the guard sits in, in both spellings a command
# uses: the bash one, and the Windows one as a JSON string holds it — each
# `\` doubled.
TRUNK="$(cd "$(dirname "$G")/../.." && pwd)"
LANE="$TRUNK/.claude/worktrees/lane-x"
WIN="$(cd "$TRUNK" && pwd -W 2>/dev/null || pwd)"
WIN_JSON="$(printf '%s' "$WIN" | sed 's#/#\\\\\\\\#g')"

# --- must BLOCK: `dart run` of a tool, wherever a command starts ---
t "bare"                       "dart run tool/affected_tests.dart --list" block
t "a tool in a folder"         "dart run tool/session_hooks/install.dart --board x --memory y" block
t "a flag before it"           "dart run --enable-asserts tool/import_graph.dart" block
t "the SDK's dart by its path" "/c/flutter/bin/cache/dart-sdk/bin/dart.exe run tool/x.dart" block
t "a lane's tool by its path"  "dart run $LANE/tool/x.dart" block
t "a windows path"             "dart run $WIN_JSON\\\\tool\\\\x.dart" block
t "inside a subshell"          "( cd /c/lane && dart run tool/x.dart )" block
t "after a semicolon"          "echo go; dart run tool/x.dart" block
t "after a newline"            "ls\\ndart run tool/x.dart" block
t "past a variable in front"   "QA_X=1 dart run tool/x.dart" block
t "quoted path"                "dart run \\\"tool/x.dart\\\"" block
# The words in front that only run what follows (card
# dart-run-guard-misses-a-wrapper-word, 관제 12-04: the first one ran).
t "past timeout"               "timeout 600 dart run tool/refactor/clones.dart --top 0" block
t "past timeout's options"     "timeout -k 5 --signal=KILL 10m dart run tool/x.dart" block
t "past nice and its value"    "nice -n 19 dart run tool/x.dart" block
t "past env and a variable"    "env -u HOME QA_X=1 dart run tool/x.dart" block
t "past two of them"           "time timeout 600 dart run tool/x.dart" block
t "past timeout, after a semicolon" "cd /c/lane; timeout 60 dart run tool/x.dart" block

# --- must ALLOW: the two ways that build nothing ---
t "the exe"                    "bash tool/run.sh affected_tests --list" allow
t "by JIT"                     "dart tool/affected_tests.dart --list" allow
t "by JIT, a lane's"           "( cd /c/lane && dart tool/x.dart )" allow
t "the exe past timeout"       "timeout 600 bash tool/run.sh clones --top 0" allow
t "by JIT past timeout"        "timeout 600 dart tool/x.dart" allow

# --- must ALLOW: `dart run` of anything not under tool/, or no dart run ---
t "a package's executable"     "dart run build_runner build" allow
t "a test folder"              "dart run test/x_test.dart" allow
t "a tool that only sounds so" "dart run tools.dart" allow
t "not dart at all"            "ls tool/" allow
t "dart format"                "dart format --output=none tool/x.dart" allow

# --- must ALLOW: PROSE ---
t "echo about the rule"        "echo never dart run tool/x.dart" allow
t "echo about timeout"         "echo use timeout 600 dart run tool/x.dart" allow
t "a commit message"           "git commit -m \\\"refuse dart run tool/ in the guard\\\"" allow
out=$(printf '{"tool_input":{"command":"ls","description":"x; dart run tool/x.dart"}}' | bash "$G")
if [ -z "$out" ]; then pass=$((pass+1)); mark="ok  "; else fail=$((fail+1)); mark="FAIL"; fi
printf '%s  %-46s got=%-5s want=%s\n' "$mark" "the description is not read" "$([ -n "$out" ] && echo block || echo allow)" allow

# --- 🪟 an analysis, by the machine's window ---
t "no window: an analysis runs"  "dart analyze" allow
window -5
t "a window past its deadline"   "flutter analyze" allow
window 600
t "an open window: dart's"       "dart analyze" block
t "flutter's, with its flags"    "flutter analyze --no-pub 2>&1 | tail -3" block
t "in a lane"                    "( cd $LANE && dart analyze lib test )" block
t "past timeout"                 "timeout 900 flutter analyze" block
t "the SDK's by its path"        "/c/flutter/bin/flutter.bat analyze" block
t "handed to the line"           "bash tool/run.sh test_queue flutter analyze --no-pub" allow
t "handed to it with a limit"    "bash tool/run.sh test_queue timeout 900 dart analyze" allow
t "a read beside the word"       "grep -n analyze tool/lane.sh; flutter --version" allow
t "prose about it"               "echo no dart analyze now" allow
t "another word of flutter's"    "echo no flutter analyze; flutter --version" allow
t "another program's analyze"    "echo no flutter analyze; brew analyze" allow
t "a tool is refused as ever"    "dart run tool/x.dart" block
t "a tool runs as ever"          "dart tool/x.dart" allow
out=$(printf '{"tool_input":{"command":"dart analyze","description":"x"}}' | bash "$G")
case "$out" in *'"permissionDecision":"deny"'*'a game'*'test_queue'*) said=yes ;; *) said=no ;; esac
if [ "$said" = yes ]; then pass=$((pass+1)); mark="ok  "; else fail=$((fail+1)); mark="FAIL"; fi
printf '%s  %-46s got=%-5s want=%s\n' "$mark" "it says whose window, and the way" "$said" yes
out=$(printf '{"tool_input":{"command":"dart run tool/x.dart","description":"x"}}' | bash "$G")
case "$out" in *'a game'*) said=no ;; *'dart tool/'*) said=yes ;; *) said=no ;; esac
if [ "$said" = yes ]; then pass=$((pass+1)); mark="ok  "; else fail=$((fail+1)); mark="FAIL"; fi
printf '%s  %-46s got=%-5s want=%s\n' "$mark" "a tool is told of its own way meanwhile" "$said" yes
rm -f "$LINE/window"

echo
echo "== $pass passed, $fail failed"
exit "$fail"
