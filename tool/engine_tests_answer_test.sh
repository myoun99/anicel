#!/usr/bin/env bash
# What .github/actions/engine-tests does with `answered-by` — run by hand;
# the suite spawns no process (tests_do_not_race_the_code_test). Its wiring
# is pinned there instead (an_apple_build_asks_the_engine_tests_once_for_
# its_files_test).
#
# The action's own script, cut out of action.yml, runs in a scratch
# repository of one commit, with a stand-in `gh` that answers from files
# and a stand-in selector that says it ran and fails — so a run that goes on
# to the tests cannot pass by accident (관제 12-14, card a-build-round-
# spends-hours-waiting-not-building ②).
#
# usage: bash tool/engine_tests_answer_test.sh
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/engine-tests-answer.XXXXXX")" || exit 2
trap 'rm -rf "$TMP"' EXIT
fail=0
say_fail() { echo "FAIL: $*"; fail=1; }

# The `run: |` block, unindented as the runner runs it.
awk '/^      run: \|$/ { on = 1; next }
     on && /^ {0,7}[^ ]/ { exit }
     on { print substr($0, 9) }' "$HERE/.github/actions/engine-tests/action.yml" \
  > "$TMP/script.sh"
grep -q 'native_parity_tests.sh' "$TMP/script.sh" || { echo "FAIL: the action's script did not cut out"; exit 1; }

REPO="$TMP/repo"
STUB="$TMP/stub"
mkdir -p "$REPO/tool" "$STUB"
printf 'echo "the selector ran" >&2\nexit 3\n' > "$REPO/tool/native_parity_tests.sh"
git -C "$REPO" init -q
git -C "$REPO" add .
git -C "$REPO" -c user.name=t -c user.email=t@t commit -q -m files
TREE=$(git -C "$REPO" rev-parse 'HEAD^{tree}')
cat > "$STUB/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$STUB/calls"
[ -f "$STUB/fail" ] && exit 1
case "$1 $2" in
  "run list") cat "$STUB/runs" ;;
  "api "*) sha="${2##*/}"; sed -n "s/^$sha //p" "$STUB/trees" ;;
esac
EOF
chmod +x "$STUB/gh"

runs() { # sha tree, sha tree …
  rm -f "$STUB/runs" "$STUB/trees" "$STUB/calls" "$STUB/fail"
  : > "$STUB/runs"; : > "$STUB/trees"
  while [ $# -gt 1 ]; do
    echo "$1" >> "$STUB/runs"
    echo "$1 $2" >> "$STUB/trees"
    shift 2
  done
}
run() { # answered-by; sets OUT, ERR, CODE
  (cd "$REPO" && ANSWERED_BY="$1" GITHUB_REPOSITORY=o/r RUNNER_TEMP="$TMP" \
    RUNNER_OS=Test STUB="$STUB" PATH="$STUB:$PATH" \
    bash "$TMP/script.sh" > "$TMP/out" 2> "$TMP/err")
  CODE=$?
  OUT=$(cat "$TMP/out")
  ERR=$(cat "$TMP/err")
}

# A green run on these very files answers: not run again, and it says which.
runs aaa1 other-tree bbb2 "$TREE"
run apple-engine-tests.yml
[ "$CODE" -eq 0 ] || say_fail "same files: exit $CODE ($ERR)"
case "$OUT" in *"went green at bbb2"*"not run again"*) ;; *) say_fail "same files said: $OUT";; esac
case "$ERR" in *"the selector ran"*) say_fail "same files still ran the tests";; esac

# Green runs on other files answer nothing: the tests run.
runs aaa1 other-tree bbb2 another-tree
run apple-engine-tests.yml
[ "$CODE" -eq 3 ] || say_fail "other files: exit $CODE"
case "$OUT" in *"they run here"*) ;; *) say_fail "other files said: $OUT";; esac
case "$ERR" in *"the selector ran"*) ;; *) say_fail "other files did not run the tests";; esac

# GitHub not answering is no answer: the tests run.
runs bbb2 "$TREE"
: > "$STUB/fail"
run apple-engine-tests.yml
[ "$CODE" -eq 3 ] || say_fail "no answer: exit $CODE"
case "$ERR" in *"the selector ran"*) ;; *) say_fail "no answer did not run the tests";; esac

# No answering workflow named: nothing is asked, the tests run.
runs bbb2 "$TREE"
run ""
[ "$CODE" -eq 3 ] || say_fail "none named: exit $CODE"
[ -f "$STUB/calls" ] && say_fail "none named, and gh was asked: $(cat "$STUB/calls")"

[ $fail -eq 0 ] && echo "ALL OK (same files · other files · no answer · none named)"
exit $fail
