#!/usr/bin/env bash
# What tool/which_commit.sh DOES — run by hand; the suite spawns no process.
# A staged copy in a scratch repository, with a stand-in for the runner that
# reads its verdict off the tree: a listed test is red where red.txt says so.
#
# usage: bash tool/which_commit_test.sh
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/which-commit-test.XXXXXX")" || exit 2
trap 'rm -rf "$TMP"' EXIT
pass=0 fail=0
check() { # name, got, want
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"
  else fail=$((fail + 1)); echo "FAIL  $1 — got [$2], want [$3]"; fi
}
mkdir -p "$TMP/tools"
cp "$HERE/which_commit.sh" "$TMP/tools/"
cat > "$TMP/tools/run.sh" <<'RUN'
#!/usr/bin/env bash
# affected_tests --files-from <list> --no-bundle, in a checkout.
echo "$(git rev-parse HEAD) $(tr '\n' ' ' < "$3")" >> "$ASKED"
[ "${NO_VERDICT:-}" ] && exit 1
red=
while IFS= read -r file; do grep -qx "$file" red.txt 2>/dev/null && red=1; done < "$3"
[ "${FLICKERS:-}" ] && { [ -e "$TMP_ONCE" ] || { : > "$TMP_ONCE"; red=1; }; }
[ -z "$red" ] || { echo "[affected] FAILED — batch(es) 1 of 1, exit 1"; exit 1; }
echo "[affected] PASSED (1 batch(es), exit 0)"
RUN
cat > "$TMP/tools/cargo_turn.sh" <<'RUN'
#!/usr/bin/env bash
echo "$*" >> "$ASKED"
! grep -qx crate "$(git rev-parse --show-toplevel)/red.txt" 2>/dev/null
RUN
export ASKED="$TMP/asked" TMP_ONCE="$TMP/once"
R="$TMP/repo"; git init -q "$R"; echo /build/ >> "$R/.git/info/exclude"
g() { git -C "$R" -c user.name=t -c user.email=t@t "$@"; }
put() { mkdir -p "$(dirname "$R/$1")"; printf '%s\n' "$2" > "$R/$1"; g add "$1" 2>/dev/null; g commit -qm "$3"; }
mkdir -p "$R/packages/gpu_engine/rust"
put packages/gpu_engine/rust/a.rs a "the crate"
put test/a_test.dart a "base"
BASE="$(g rev-parse HEAD)"
for i in 1 2 3 4 5; do put "f$i.txt" "$i" "green $i"; done
g branch work/the-lane-that-did; put red.txt test/a_test.dart "the one that did"
g branch -f work/the-lane-that-did HEAD
for i in 6 7 8; do put "f$i.txt" "$i" "green $i"; done
put test/late_test.dart late "a test that comes late"
TIP="$(g rev-parse HEAD)"
g worktree add -q --detach "$TMP/at" "$BASE" 2>/dev/null
which() { : > "$ASKED"; bash "$TMP/tools/which_commit.sh" "$TMP/at" "$@" 2>&1; }

said="$(which "$BASE" "$TIP" test/a_test.dart)"; code=$?
check "it names the commit that made the test red" \
  "$code $(grep -c '^which_commit: [0-9a-f]* the one that did$' <<<"$said")" "0 1"
check "and the lane that holds it" "$(grep -c 'on work/the-lane-that-did$' <<<"$said")" 1
check "by halves: ten commits in seven asks at most" "$([ "$(wc -l < "$ASKED")" -le 7 ] && echo yes)" yes
check "the worktree stands where it stood" "$(git -C "$TMP/at" rev-parse HEAD)" "$BASE"

said="$(which "$BASE" "$(g rev-parse work/the-lane-that-did~1)" test/a_test.dart)"; code=$?
check "green at the tip names nobody" "$code $(grep -c 'comes and goes' <<<"$said")" "1 1"

said="$(which "$(g rev-parse work/the-lane-that-did)" "$TIP" test/a_test.dart)"; code=$?
check "red before the bundle names nobody" "$code $(grep -c 'no commit named' <<<"$said")" "1 1"

rm -f "$TMP_ONCE"
said="$(FLICKERS=1 which "$BASE" "$(g rev-parse work/the-lane-that-did~1)" test/a_test.dart)"; code=$?
check "🚨a red seen once, at the tip alone, names nobody" \
  "$code $(grep -c 'comes and goes; no commit named' <<<"$said")" "1 1"

said="$(NO_VERDICT=1 which "$BASE" "$TIP" test/a_test.dart)"; code=$?
check "a run that came to no verdict ends it" "$code $(grep -c 'no verdict' <<<"$said")" "2 1"

put red.txt test/late_test.dart "late is red"
said="$(which "$BASE" "$(g rev-parse HEAD)" test/late_test.dart)"; code=$?
check "where the test is not there yet, it is not red" \
  "$code $(grep -c '^which_commit: [0-9a-f]* late is red$' <<<"$said") $(grep -c 'not there yet' <<<"$said" | sed 's/[1-9].*/some/')" "0 1 some"

put red.txt crate "the crate is red"
said="$(which "$BASE" "$(g rev-parse HEAD)" --crate gpu_engine grid)"; code=$?
check "an engine's test is asked of its crate" \
  "$code $(grep -c 'the crate is red$' <<<"$said") $(head -n 1 "$ASKED")" \
  "0 1 test --locked --offline -p gpu_engine grid"

echo edited > "$TMP/at/f0.txt"
which "$BASE" "$TIP" test/a_test.dart >/dev/null; check "a worktree with an edit is left alone" "$?" 2
rm -f "$TMP/at/f0.txt"
bash "$TMP/tools/which_commit.sh" "$R" "$BASE" "$TIP" x >/dev/null 2>&1
check "the main checkout is never moved" "$?" 2

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
