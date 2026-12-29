#!/usr/bin/env bash
# What .github/actions/engine-tests does with `answered-by` and
# `answered-at` — run by hand;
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
grep -q 'engine_tests.sh' "$TMP/script.sh" || { echo "FAIL: the action's script did not cut out"; exit 1; }

REPO="$TMP/repo"
STUB="$TMP/stub"
mkdir -p "$REPO/tool" "$STUB"
printf 'echo "the selector ran" >&2\nexit 3\n' > "$REPO/tool/engine_tests.sh"
git -C "$REPO" init -q
git -C "$REPO" add .
git -C "$REPO" -c user.name=t -c user.email=t@t commit -q -m files
TREE=$(git -C "$REPO" rev-parse 'HEAD^{tree}')
HEAD=$(git -C "$REPO" rev-parse HEAD)
git init -q --bare "$TMP/origin"
git -C "$REPO" remote add origin "$TMP/origin"
# The stand-in lists runs as GitHub does: every workflow's, every outcome's,
# unless --workflow and --status narrow them. ↩️It once listed whatever it
# held whatever it was asked, so a script that dropped --workflow — any
# workflow's green run on these files answering — still passed (검증/
# 메인PC 12-15).
cat > "$STUB/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$STUB/calls"
[ -f "$STUB/fail" ] && exit 1
case "$1 $2" in
  "run list")
    workflow= status=
    while [ $# -gt 0 ]; do
      case "$1" in
        --workflow) workflow=$2; shift ;;
        --status) status=$2; shift ;;
      esac
      shift
    done
    while read -r w s sha; do
      [ -z "$workflow" ] || [ "$w" = "$workflow" ] || continue
      [ -z "$status" ] || [ "$s" = "$status" ] || continue
      if grep -q "^$sha " "$STUB/pulls"; then echo "pull_request:$sha"
      else echo "push:$sha"; fi
    done < "$STUB/runs"
    ;;
  "api "*/pulls) sha="${2%/pulls}"; sed -n "s/^${sha##*/} //p" "$STUB/pulls" ;;
  "api "*) sha="${2##*/}"; sed -n "s/^$sha //p" "$STUB/trees" ;;
esac
EOF
chmod +x "$STUB/gh"

runs() { # workflow outcome sha tree, …
  rm -f "$STUB/runs" "$STUB/trees" "$STUB/calls" "$STUB/fail" "$STUB/pulls"
  : > "$STUB/runs"; : > "$STUB/trees"; : > "$STUB/pulls"
  while [ $# -gt 3 ]; do
    echo "$1 $2 $3" >> "$STUB/runs"
    echo "$3 $4" >> "$STUB/trees"
    shift 4
  done
}
pull() { # head merge tree-of-the-merge: that head's run is a pull request's
  echo "$1 $2" >> "$STUB/pulls"
  [ -z "$2" ] || echo "$2 $3" >> "$STUB/trees"
}
E=apple-engine-tests.yml
run() { # answered-by, answered-at; sets OUT, ERR, CODE
  (cd "$REPO" && ANSWERED_BY="$1" ANSWERED_AT="$2" GITHUB_REPOSITORY=o/r RUNNER_TEMP="$TMP" \
    RUNNER_OS=Test STUB="$STUB" PATH="$STUB:$PATH" \
    bash "$TMP/script.sh" > "$TMP/out" 2> "$TMP/err")
  CODE=$?
  OUT=$(cat "$TMP/out")
  ERR=$(cat "$TMP/err")
}

# A green run on these very files answers: not run again, and it says which.
runs $E success aaa1 other-tree  $E success bbb2 "$TREE"
run $E
[ "$CODE" -eq 0 ] || say_fail "same files: exit $CODE ($ERR)"
case "$OUT" in *"went green at bbb2"*"not run again"*) ;; *) say_fail "same files said: $OUT";; esac
case "$ERR" in *"the selector ran"*) say_fail "same files still ran the tests";; esac

# Green runs on other files answer nothing: the tests run.
runs $E success aaa1 other-tree  $E success bbb2 another-tree
run $E
[ "$CODE" -eq 3 ] || say_fail "other files: exit $CODE"
case "$OUT" in *"they run here"*) ;; *) say_fail "other files said: $OUT";; esac
case "$ERR" in *"the selector ran"*) ;; *) say_fail "other files did not run the tests";; esac

# Another workflow green on these very files is no answer — an Android or a
# Windows build never ran the Apple engine tests: they run.
runs $E success aaa1 other-tree  android.yml success ccc3 "$TREE"  windows-release.yml success ddd4 "$TREE"
run $E
[ "$CODE" -eq 3 ] || say_fail "another workflow's green: exit $CODE ($OUT)"
case "$ERR" in *"the selector ran"*) ;; *) say_fail "another workflow's green run on these files skipped the engine tests";; esac

# The engine tests failing on these very files is no answer: they run.
runs $E failure eee5 "$TREE"  $E success aaa1 other-tree
run $E
[ "$CODE" -eq 3 ] || say_fail "a failed run: exit $CODE ($OUT)"
case "$ERR" in *"the selector ran"*) ;; *) say_fail "a failed run on these files skipped the engine tests";; esac

# A pull request's run tested its head merged into its base. Where the merge
# holds the head's files and no others, that is these files.
runs ci.yml success bbb2 "$TREE"
pull bbb2 fff6 "$TREE"
run ci.yml
[ "$CODE" -eq 0 ] || say_fail "a pull request's green: exit $CODE ($ERR)"
case "$OUT" in *"went green at bbb2"*"not run again"*) ;; *) say_fail "a pull request's green said: $OUT";; esac

# Where the base held something more, what went green is other files than the
# head's, though the run is listed by the head: they run.
runs ci.yml success bbb2 "$TREE"
pull bbb2 fff6 merged-tree
run ci.yml
[ "$CODE" -eq 3 ] || say_fail "a merge with more in it: exit $CODE ($OUT)"
case "$ERR" in *"the selector ran"*) ;; *) say_fail "a merge that holds more than the head skipped the engine tests";; esac

# A pull request GitHub made no merge of tells nothing of what was tested.
runs ci.yml success bbb2 "$TREE"
pull bbb2 "" ""
run ci.yml
[ "$CODE" -eq 3 ] || say_fail "no merge: exit $CODE ($OUT)"
case "$ERR" in *"the selector ran"*) ;; *) say_fail "a pull request with no merge skipped the engine tests";; esac

# GitHub not answering is no answer: the tests run.
runs $E success bbb2 "$TREE"
: > "$STUB/fail"
run $E
[ "$CODE" -eq 3 ] || say_fail "no answer: exit $CODE"
case "$ERR" in *"the selector ran"*) ;; *) say_fail "no answer did not run the tests";; esac

# No answering workflow named: nothing is asked, the tests run.
runs $E success bbb2 "$TREE"
run ""
[ "$CODE" -eq 3 ] || say_fail "none named: exit $CODE"
[ -f "$STUB/calls" ] && say_fail "none named, and gh was asked: $(cat "$STUB/calls")"

# A Mac of ours answers by a mark named after the tree, on a commit of these
# files: not run again, with no green run on GitHub. (The mark's commit is
# asked of the stand-in gh, which knows the trees it was given.)
A=refs/apple-tests
mark() { git -C "$REPO" push -qf origin "HEAD:$A/$1"; }
unmark() { git -C "$TMP/origin" for-each-ref --format='delete %(refname)' "$A" | git -C "$TMP/origin" update-ref --stdin; }
runs $E success "$HEAD" "$TREE"; : > "$STUB/runs"
mark "$TREE"
run $E $A
[ "$CODE" -eq 0 ] || say_fail "a Mac's mark: exit $CODE ($ERR)"
case "$OUT" in *"a Mac of ours went green at $HEAD"*"not run again"*) ;; *) say_fail "a Mac's mark said: $OUT";; esac

# A workflow that asks for no mark is answered by none.
run $E ""
[ "$CODE" -eq 3 ] || say_fail "a mark nobody asked for: exit $CODE ($OUT)"

# The mark of another tree is none of these files'; nor is one of this name
# put on a commit of other files.
unmark; mark other-tree
run $E $A
[ "$CODE" -eq 3 ] || say_fail "another tree's mark: exit $CODE ($OUT)"
unmark; mark "$TREE"
runs $E success "$HEAD" other-tree; : > "$STUB/runs"
run $E $A
[ "$CODE" -eq 3 ] || say_fail "a mark on another's commit: exit $CODE ($OUT)"

# No mark, and GitHub's own green still answers.
unmark
runs $E success bbb2 "$TREE"
run $E $A
[ "$CODE" -eq 0 ] || say_fail "no mark, a green run: exit $CODE ($ERR)"
case "$OUT" in *"went green at bbb2"*) ;; *) say_fail "no mark, a green run said: $OUT";; esac

[ $fail -eq 0 ] && echo "ALL OK (a Mac's mark · another tree's · a slipped one · same files · other files · another workflow · a failed run · a pull request's merge, the same · more in it · none · no answer · none named)"
exit $fail
