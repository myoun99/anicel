#!/usr/bin/env bash
# What tool/shed_idle_builds.sh DOES — run by hand; the suite spawns no
# process (tests_do_not_race_the_code_test).
#
# 🚨IT RUNS A STAGED COPY: the stage is a git repository of its own holding
# the script, with worktrees beside it as lanes are. Nothing of this
# machine's own worktrees is touched.
#
# What it holds (유저 2026-12-18, card the-main-pc-c-drive-keeps-filling-up-
# Q11): a worktree with no file changed for three days loses its build/,
# but the logs at build/'s top · one with a file changed inside them keeps
# it, a file of build/ too · the trunk keeps its own, however old · one a
# running program names keeps it, and says so · one whose build/ holds
# logs alone is not named · --list names them and takes nothing · the run
# says the drive's free GB before and after.
# And (유저 2027-01-01, -Q17) a lane the trunk holds all of by its patches
# loses it at once; one with a commit the trunk lacks, one with an edit
# nobody committed and one just opened keep it.
#
# usage: bash tool/shed_idle_builds_test.sh
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/shed-idle-builds-test.XXXXXX")" || exit 2
holder=
trap '[ -z "$holder" ] || { pkill -P "$holder"; kill "$holder"; } 2>/dev/null
  rm -rf "$TMP"' EXIT
STAGE="$TMP/stage"
mkdir -p "$STAGE/tool"
cp "$HERE/shed_idle_builds.sh" "$STAGE/tool/"
git -C "$STAGE" init -q
git -C "$STAGE" -c user.name=t -c user.email=t@t add tool/shed_idle_builds.sh
git -C "$STAGE" -c user.name=t -c user.email=t@t commit -qm stage
echo /build/ >> "$STAGE/.git/info/exclude"
# Four lanes, built in today: each but the last has a commit of its own, and
# the trunk takes those of the first and the third as a bundle would.
for lane in landed ahead edited opened; do
  git -C "$STAGE" worktree add -q -b "work/$lane" "$TMP/$lane" 2>/dev/null
  [ "$lane" = opened ] && continue
  echo "$lane" > "$TMP/$lane/$lane.txt"
  git -C "$TMP/$lane" add "$lane.txt" 2>/dev/null
  git -C "$TMP/$lane" -c user.name=t -c user.email=t@t commit -qm "$lane"
done
echo past > "$STAGE/past.txt"
git -C "$STAGE" add past.txt 2>/dev/null
git -C "$STAGE" -c user.name=t -c user.email=t@t commit -qm past
git -C "$STAGE" -c user.name=t -c user.email=t@t cherry-pick work/landed work/edited >/dev/null 2>&1
echo more > "$TMP/edited/edited.txt"
for tree in idle fresh freshbuild used logs far farfresh; do
  git -C "$STAGE" worktree add -q --detach "$TMP/$tree" 2>/dev/null
done

pass=0
fail=0
check() { # name, condition result (0 = holds)
  if [ "$2" -eq 0 ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    echo "FAIL: $1"
  fi
}

# A build/ as a build leaves one: what it built, deep, a log inside, and
# the logs at its top.
build_in() {
  mkdir -p "$1/build/app/deep" "$1/build/sub"
  echo built > "$1/build/app/deep/engine.bin"
  echo inner > "$1/build/sub/inner.log"
  echo red > "$1/build/lane-crate-x-red-1.log"
  echo top > "$1/build/top.log"
}
# Every file of $1 but .git, five days old.
age() {
  find "$1" -path "$1/.git" -prune -o -type f -print \
    | while IFS= read -r f; do touch -d '5 days ago' "$f"; done
}
# Two whose build/ is a link to another folder (lane.sh, build_stands_apart).
for tree in far farfresh; do
  mkdir -p "$TMP/there/$tree"
  if command -v cygpath >/dev/null 2>&1; then
    cmd //c mklink //J "$(cygpath -w "$TMP/$tree/build")" "$(cygpath -w "$TMP/there/$tree")" >/dev/null
  else
    ln -s "$TMP/there/$tree" "$TMP/$tree/build"
  fi
done
for tree in "$STAGE" "$TMP/idle" "$TMP/fresh" "$TMP/freshbuild" "$TMP/used" "$TMP/far" "$TMP/farfresh"; do
  build_in "$tree"
  age "$tree"
done
for lane in landed ahead edited opened; do build_in "$TMP/$lane"; done
mkdir -p "$TMP/logs/build"
echo only > "$TMP/logs/build/only.log"
age "$TMP/logs"
echo now > "$TMP/fresh/tool/edited.txt"
touch "$TMP/freshbuild/build/app/deep/engine.bin"
age "$TMP/there"
touch "$TMP/there/farfresh/app/deep/engine.bin"
# A program run from the worktree's build/, as the recording app is. Its
# output goes nowhere: one that held the run's would hold every $(…) below.
printf 'sleep 120\n' > "$TMP/used/build/app/hold.sh"
touch -d '5 days ago' "$TMP/used/build/app/hold.sh"
bash "$TMP/used/build/app/hold.sh" >/dev/null 2>&1 &
holder=$!

# ⚠️Called by its relative path from the trunk, as the control tower does:
# called by its whole path, the run itself names the trunk, and the trunk
# would be kept as used rather than as the trunk.
shed() { (cd "$STAGE" && bash tool/shed_idle_builds.sh "$@"); }
listed="$(shed --list 2>&1)"
listed_code=$?
check "--list names the idle worktree" \
  "$(grep -q 'idle — its build/ would go' <<<"$listed"; echo $?)"
check "and takes nothing" \
  "$([ "$listed_code" -eq 0 ] && [ -e "$TMP/idle/build/app/deep/engine.bin" ]; echo $?)"

said="$(shed 2>&1)"
code=$?
check "an idle worktree's build/ goes" \
  "$([ ! -e "$TMP/idle/build/app" ] && [ ! -e "$TMP/idle/build/sub" ]; echo $?)"
check "but the logs at its top" \
  "$([ -e "$TMP/idle/build/top.log" ] \
    && [ -e "$TMP/idle/build/lane-crate-x-red-1.log" ]; echo $?)"
check "and its source and its build/ folder itself" \
  "$([ -e "$TMP/idle/tool/shed_idle_builds.sh" ] && [ -d "$TMP/idle/build" ]; echo $?)"
check "a worktree with a file changed in three days keeps it" \
  "$([ -e "$TMP/fresh/build/app/deep/engine.bin" ]; echo $?)"
check "one whose build/ changed in three days too" \
  "$([ -e "$TMP/freshbuild/build/app/deep/engine.bin" ]; echo $?)"
check "a build/ that stands elsewhere goes as well, its logs kept" \
  "$([ ! -e "$TMP/there/far/app" ] && [ -e "$TMP/there/far/top.log" ]; echo $?)"
check "and stays where it changed in three days" \
  "$([ -e "$TMP/there/farfresh/app/deep/engine.bin" ]; echo $?)"
check "the trunk keeps its own, however old" \
  "$([ -e "$STAGE/build/app/deep/engine.bin" ]; echo $?)"
check "one a running program names keeps it" \
  "$([ -e "$TMP/used/build/app/deep/engine.bin" ]; echo $?)"
check "and says so" \
  "$(grep -q 'used — a running program uses it, kept' <<<"$said"; echo $?)"
check "one with logs alone in build/ is not named" \
  "$(! grep -q 'logs —' <<<"$said" && [ -e "$TMP/logs/build/only.log" ]; echo $?)"
check "a lane the trunk holds all of loses it the day it landed, its red logs kept" \
  "$([ ! -e "$TMP/landed/build/app" ] && [ -e "$TMP/landed/build/lane-crate-x-red-1.log" ]; echo $?)"
for lane in ahead edited opened; do
  check "and one that is $lane does not" \
    "$([ -e "$TMP/$lane/build/app/deep/engine.bin" ]; echo $?)"
done
check "the run says what went and the drive's free GB before and after" \
  "$(grep -q 'idle — its build/ went' <<<"$said" \
    && grep -qE '3 build/ folder\(s\) went — the drive had [0-9]+ GB free, [0-9]+ GB now' <<<"$said"; echo $?)"
check "and ends 0" "$([ "$code" -eq 0 ]; echo $?)"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
