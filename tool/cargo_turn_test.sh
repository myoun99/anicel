#!/usr/bin/env bash
# What tool/cargo_turn.sh DOES — run by hand; the suite spawns no process
# (tests_do_not_race_the_code_test).
#
# 🚨IT RUNS A STAGED COPY AGAINST A STAND-IN: the stage is a git repository
# of its own holding the script, with a worktree beside it as a lane is,
# and `cargo` is a stand-in that writes down when it ran, where it was
# told to build and what it was asked, then waits a moment and exits as it
# is told. Nothing of this machine's own target folder is touched.
#
# What it holds (관제 2026-11-06, native-memory-safety): cargo builds into
# the trunk's packages/gpu_engine/rust/target, from the trunk or from a
# lane · it is handed its arguments and its exit code is the run's · two
# runs at once never overlap — the second waits, and says so · the turn is
# let go after a run that failed too · a turn left by a dead holder is
# taken over · it keeps no incremental cache (관제 2026-11-08 01:10) ·
# the turn goes to the waiter that came first, and a killed waiter holds no
# one back (2026-11-14) · before the turn is let go, each crate keeps its
# last 3 builds (8 till 유저 2026-12-18) in every folder of builds, and what
# was just built, a crate of one build, `build/` and the hook's copies stay
# (the same day) · a crate's builds that run keep its newest alone, and the
# floor says what it took with the size before and after (2026-11-26) · a
# cargo waits out the machine's measurement window holding no place, and
# the hook's --hold does not wait (2026-11-17) · a hold names its caller,
# and past the ceiling ends what that caller started besides it; every
# kind of run says the ceiling it holds the turn with (2026-12-16) · a
# cargo run in the turn runs at Idle (2026-12-18) · a turn taken on a drive
# under the free GB it is given empties the crate folder first, never the
# hook's, and says so (유저 2026-12-18) · the floor is tool/build_floor.sh's,
# and run by itself, as CI's keep job runs it, lays the same (the same day) ·
# a cargo in a folder of the caller's own waits for no turn but that
# folder's, runs at Idle and out of the window as every other, and keeps
# its builds and the incremental cache it is given (2026-12-27) · a test is
# built first, in the same turn, and the build's time is none of the tests'
# (2027-01-01).
#
# ⛔NO CHECK COUNTS SECONDS THE MACHINE DOES NOT KEEP (관제 2026-12-19, card
# the-cargo-limit-check-counts-seconds-the-machine-does-not-keep): beside
# other runs this went red on what it guessed — that a run ended at its
# limit is back in 15 s (16, 22 and 26 s), that a stand-in is up 2 s after
# it was started (the limit cut it before it wrote its pid down, and 「the
# cargo is gone」 was asked of nobody), that a second run comes within the
# 2 s the first holds the turn. So a run holds until the test has SEEN what
# it waits for (FAKE_UNTIL, until_it), and a limit too short for the
# machine to have started what it cuts is tried again longer (cut_at_a_
# limit). The seconds left here are what a failure costs, never what a
# pass is measured by.
#
# usage: bash tool/cargo_turn_test.sh
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/cargo-turn-test.XXXXXX")" || exit 2
trap 'rm -rf "$TMP"' EXIT
STAGE="$TMP/stage"
LANE="$TMP/lane"
LOG="$TMP/calls"
mkdir -p "$STAGE/tool" "$TMP/bin"
cp "$HERE/cargo_turn.sh" "$HERE/build_floor.sh" "$HERE/machine_folder.sh" "$HERE/measure_window.sh" "$HERE/nap.sh" \
  "$HERE/at_idle.sh" "$HERE/end_tree.sh" "$HERE/whole_run.sh" "$STAGE/tool/"
git -C "$STAGE" init -q
git -C "$STAGE" -c user.name=t -c user.email=t@t add tool/cargo_turn.sh tool/build_floor.sh \
  tool/machine_folder.sh tool/measure_window.sh tool/nap.sh tool/at_idle.sh tool/end_tree.sh tool/whole_run.sh
unset LANE_LAND_TURN GITHUB_ACTIONS ANICEL_WHOLE
# The machine's folder, the run's own: a measurement window open on this
# machine is not this run's to wait for.
export LOCALAPPDATA="$TMP/cache"
# Nor is this machine's free space: no section but 18 empties a folder.
export CARGO_TURN_CLEAN_UNDER_GB=0
WINDOW="$TMP/cache/anicel/test_queue/window"
mkdir -p "${WINDOW%/*}"
git -C "$STAGE" -c user.name=t -c user.email=t@t commit -qm stage
git -C "$STAGE" worktree add -q "$LANE" 2>/dev/null
cat > "$TMP/bin/cargo" <<CARGO
#!/usr/bin/env bash
# The build a test is asked for first (section 21): written down apart, as
# every other section reads the runs alone.
case " \$* " in *" --no-run "*)
  echo "\$([ -e "$STAGE/.git/cargo-target.turn" ] && echo held || echo free) \$*" >> "$TMP/built"
  sleep "\${FAKE_BUILD_SECONDS:-0}"
  exit "\${FAKE_BUILD_EXIT:-0}" ;;
esac
echo "start \$\$ \$(date +%s%N) \$CARGO_TARGET_DIR \$*" >> "$LOG"
echo "incremental \${CARGO_INCREMENTAL-unset}" >> "$TMP/env"
# The class it runs at, as Windows says it (section 17).
[ -z "\${FAKE_PRIORITY:-}" ] || powershell.exe -NoProfile -Command \
  "(Get-Process -Id \$(cat /proc/\$\$/winpid)).PriorityClass" | tr -d '\r' > "$TMP/priority"
if [ -n "\${FAKE_STARTS:-}" ]; then
  # One that starts processes all the while: one each tenth of a second,
  # each named for this cargo, so what is left of them is found by name.
  for _ in \$(seq "\$FAKE_STARTS"); do
    sleep "601.\$\$" &
    echo "child \$!" >> "$LOG"
    sleep 0.1
  done
  wait
elif [ -n "\${FAKE_NATIVE:-}" ]; then
  # A Windows program, as cargo is, and one it started.
  exec cmd //c "echo native>>\$(cygpath -w "$LOG")& ping -n 600 127.0.0.1 >nul"
elif [ -n "\${FAKE_CHILD:-}" ]; then
  # As cargo test does: the time goes in a process it started.
  sleep "\${FAKE_SECONDS:-1}" &
  echo "child \$!" >> "$LOG"
  wait
elif [ -n "\${FAKE_UNTIL:-}" ]; then
  # Until the test says so, by a file: it has seen what it waited for.
  for _ in \$(seq 1200); do
    [ ! -e "\$FAKE_UNTIL" ] || break
    sleep 0.1
  done
else
  sleep "\${FAKE_SECONDS:-1}"
fi
for f in \${FAKE_BUILD:-}; do
  mkdir -p "\$(dirname "\$CARGO_TARGET_DIR/\$f")"
  : > "\$CARGO_TARGET_DIR/\$f"
done
echo "end \$\$ \$(date +%s%N)" >> "$LOG"
exit "\${FAKE_EXIT:-0}"
CARGO
chmod +x "$TMP/bin/cargo"
export PATH="$TMP/bin:$PATH"
TURN="$STAGE/.git/cargo-target.turn"
# The trunk as git spells it, as the script finds it: on Windows the
# system temp is mounted at /tmp, and git says /tmp where `pwd` says the
# folder (three checks failed so till 2026-11-14).
WANT_TARGET="$(cd "$(git -C "$STAGE" rev-parse --path-format=absolute \
  --git-common-dir)/.." && pwd)/packages/gpu_engine/rust/target"

pass=0; fail=0
check() { # name, condition result (0 = holds)
  if [ "$2" -eq 0 ]; then pass=$((pass+1)); echo "ok    $1"
  else fail=$((fail+1)); echo "FAIL  $1"; fi
}
# This run, as its system numbers it: the caller a hold names (on Windows
# the Windows pid, as the hook's own).
ME="$(cat "/proc/$$/winpid" 2>/dev/null || echo "$$")"
# Whether process $1, written down as running $2 (a word of its command
# line), runs on. ⚠️A pid alone is not that process (관제 2026-12-16, card
# the-build-hook-s-own-cargo-has-no-ceiling): the system gives a gone
# process's pid to the next one, and lane_test's check of a pid alone went
# red once with a second run beside it, never in 80 alone.
runs_as() {
  kill -0 "$1" 2>/dev/null || return 1
  { tr '\0' ' ' <"/proc/$1/cmdline" 2>/dev/null || ps -p "$1" -o args= 2>/dev/null; } \
    | grep -q -- "$2"
}
# Waits until $@ succeeds, and says whether it did — 60 s, which only a
# failure takes.
until_it() {
  local end=$((SECONDS + 60))
  until "$@" 2>/dev/null; do
    [ "$SECONDS" -lt "$end" ] || return 1
    sleep 0.1
  done
}
# Whether it is gone, or goes: a process ended goes a moment after, not at
# once (Windows' TerminateProcess returns before it is done).
not_running() { ! runs_as "$1" "$2"; }
gone() { [ -n "$1" ] && until_it not_running "$1" "$2"; }
# What lets go a stand-in that holds until the test says so.
GO="$TMP/go"
logged() { grep -q "$1" "$LOG"; }
# Runs the stand-in as $3… say, from the trunk, under a limit that cuts it,
# what it says going to the file $2 — and under a longer one when the
# machine was too slow for what the check is about to be there by then: $1,
# a command, says whether it was. Leaves the code and the limit in $code
# and $limit.
cut_at_a_limit() {
  local was_there="$1" err="$2"
  shift 2
  for limit in 2 8 30; do
    : > "$LOG"
    (cd "$STAGE" && env "$@" CARGO_TURN_LIMIT="$limit" \
      timeout 300 bash tool/cargo_turn.sh test) 2>"$err"
    code=$?
    ! $was_there || return 0
  done
}

# 1. One run from the trunk: the trunk's target, the arguments, the code.
: > "$LOG"
(cd "$STAGE" && FAKE_EXIT=3 bash tool/cargo_turn.sh test --release -p media) 2>/dev/null
code=$?
check "its exit code is cargo's" "$([ "$code" -eq 3 ]; echo $?)"
check "cargo builds into the trunk's target" \
  "$(grep -q "^start [0-9]* [0-9]* $WANT_TARGET test --release -p media\$" "$LOG"; echo $?)"
check "the turn is let go after a run that failed" "$([ ! -e "$TURN" ]; echo $?)"

# 2. From a lane: still the trunk's target, and the trunk's turn.
: > "$LOG"
(cd "$LANE" && bash tool/cargo_turn.sh build) 2>/dev/null
check "from a lane, the trunk's target" \
  "$(grep -q "^start [0-9]* [0-9]* $WANT_TARGET build\$" "$LOG"; echo $?)"

# 3. Two at once, one from each checkout: never overlapping.
: > "$LOG"
rm -f "$GO"
(cd "$STAGE" && FAKE_UNTIL="$GO" bash tool/cargo_turn.sh test) 2>"$TMP/first.err" &
until_it grep -q '^start' "$LOG"
(cd "$LANE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh test) 2>"$TMP/second.err" &
until_it grep -q 'held' "$TMP/second.err"
: > "$GO"
wait
first_end=$(awk '$1 == "end" { print $3; exit }' "$LOG")
second_start=$(awk '$1 == "start" { n++; if (n == 2) { print $3; exit } }' "$LOG")
check "two runs at once: the second starts after the first ends" \
  "$([ -n "$first_end" ] && [ -n "$second_start" ] && [ "$second_start" -ge "$first_end" ]; echo $?)"
check "the one that waits says so" "$(grep -q 'held' "$TMP/second.err"; echo $?)"
check "and nothing is left held" "$([ ! -e "$TURN" ]; echo $?)"

# 4. A turn whose holder is gone is taken over.
: > "$LOG"
mkdir "$TURN"
echo 999999 > "$TURN/pid"
echo "a run that was killed" > "$TURN/what"
(cd "$STAGE" && timeout 120 bash tool/cargo_turn.sh check) 2>/dev/null
check "a dead holder's turn is taken over" "$(grep -q ' check$' "$LOG"; echo $?)"

# 5. --hold: no cargo — the folder on its first line, the turn held until
# what it reads ends (the engine's build hook).
: > "$LOG"
: > "$TMP/hold.out"
: > "$TMP/behind.err"
{ until_it grep -q 'held' "$TMP/behind.err"; date +%s%N > "$TMP/fed"; } \
  | (cd "$LANE" && bash tool/cargo_turn.sh --hold "$ME") > "$TMP/hold.out" 2>/dev/null &
until_it [ -s "$TMP/hold.out" ]
(cd "$STAGE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh build) 2>"$TMP/behind.err"
wait
said_folder="$(head -1 "$TMP/hold.out")"
want_folder="$(cd "$WANT_TARGET" && { pwd -W 2>/dev/null || pwd; })"
check "--hold says the trunk's target, as this system writes it" \
  "$([ -n "$said_folder" ] && [ "$said_folder" = "$want_folder" ]; echo $?)"
check "--hold runs no cargo" "$([ "$(grep -c '^start' "$LOG")" -eq 1 ]; echo $?)"
check "a cargo started while it holds waits until what it reads ends" \
  "$(awk -v fed="$(cat "$TMP/fed")" '$1 == "start" { exit !($3 >= fed) }' "$LOG"; echo $?)"
check "and the turn is let go then" "$([ ! -e "$TURN" ]; echo $?)"
(cd "$LANE" && : | bash tool/cargo_turn.sh --hold) 2>"$TMP/nopid.err"
code=$?
check "a hold that names no caller is refused, and takes no turn (got $code)" \
  "$([ "$code" -eq 2 ] && grep -q -- '--hold <pid>' "$TMP/nopid.err" \
    && [ -z "$(ls "$TURN.line")" ] && [ ! -e "$TURN" ]; echo $?)"

# 6. --folder hook: the build hook's folder and a turn of its own — a run
# there and one in the crate folder at once do not wait for each other.
: > "$LOG"
(cd "$LANE" && bash tool/cargo_turn.sh --folder hook build) 2>/dev/null
check "--folder hook builds into the trunk's target-hook" \
  "$(grep -q "^start [0-9]* [0-9]* ${WANT_TARGET}-hook build\$" "$LOG"; echo $?)"
: > "$LOG"
rm -f "$GO"
(cd "$STAGE" && FAKE_UNTIL="$GO" bash tool/cargo_turn.sh test) 2>/dev/null &
until_it grep -q '^start' "$LOG"
(cd "$LANE" && FAKE_SECONDS=0 timeout 60 bash tool/cargo_turn.sh --folder hook build) \
  2>"$TMP/hook.err"
: > "$GO"
wait
crate_pid=$(awk '$1 == "start" && $4 !~ /-hook$/ { print $2; exit }' "$LOG")
crate_end=$(awk -v p="$crate_pid" '$1 == "end" && $2 == p { print $3; exit }' "$LOG")
hook_start=$(awk '$1 == "start" && $4 ~ /-hook$/ { print $3; exit }' "$LOG")
check "a hook run does not wait for a crate run" \
  "$([ -n "$hook_start" ] && [ -n "$crate_end" ] && [ "$hook_start" -lt "$crate_end" ]; echo $?)"
check "and says no wait" "$(! grep -q 'held' "$TMP/hook.err"; echo $?)"
: > "$LOG"
(cd "$STAGE" && bash tool/cargo_turn.sh --folder elsewhere build) 2>/dev/null
code=$?
check "a folder of no name is refused, and runs no cargo" \
  "$([ "$code" -eq 2 ] && [ ! -s "$LOG" ]; echo $?)"

# 7. No incremental cache in a shared folder, whatever the caller asks.
: > "$TMP/env"
(cd "$LANE" && CARGO_INCREMENTAL=1 bash tool/cargo_turn.sh test) 2>/dev/null
check "cargo builds there with no incremental cache" \
  "$([ "$(cat "$TMP/env")" = "incremental 0" ]; echo $?)"

# 8. First come, first served (a-batch-is-cut-silent-while-it-waits-for-
# the-hook-turn, 2026-11-14): one that comes the moment the holder lets go,
# while another has waited, waits behind it — the one waiting tries again
# only seconds later, and the folder was free for whoever tried first.
: > "$LOG"
: > "$TMP/second.err"
rm -f "$GO"
(cd "$STAGE" && FAKE_UNTIL="$GO" bash tool/cargo_turn.sh first) 2>/dev/null &
until_it grep -q '^start' "$LOG"
(cd "$LANE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh second) 2>"$TMP/second.err" &
until_it grep -q 'held' "$TMP/second.err"
: > "$GO"
until_it grep -q '^end' "$LOG"
(cd "$STAGE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh third) 2>/dev/null &
wait
second_start=$(awk '$1 == "start" && $5 == "second" { print $3 }' "$LOG")
third_start=$(awk '$1 == "start" && $5 == "third" { print $3 }' "$LOG")
check "one that came later waits behind one already waiting" \
  "$([ -n "$second_start" ] && [ -n "$third_start" ] && [ "$second_start" -lt "$third_start" ]; echo $?)"
check "and no ticket is left in the line" \
  "$([ -z "$(ls "$TURN.line" 2>/dev/null)" ]; echo $?)"

# 8b. The build stands first (유저 10-22 Q18, 관제 12-14 a-build-round-
# spends-hours-waiting-not-building ①): one that comes later from a
# checkout where a release build runs goes before one already waiting —
# after the holder, which runs to its end — and a mark three hours old
# puts nobody first.
# The trunk's first holds the turn, the lane's second waits, and the one
# named $1 comes last, from the folder $2 of the trunk, by the path $3.
three_in_line() {
  : > "$LOG"
  : > "$TMP/second.err"
  : > "$TMP/last.err"
  rm -f "$GO"
  (cd "$STAGE" && FAKE_UNTIL="$GO" bash tool/cargo_turn.sh first) 2>/dev/null &
  until_it grep -q '^start' "$LOG"
  (cd "$LANE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh second) 2>"$TMP/second.err" &
  until_it grep -q 'held' "$TMP/second.err"
  (cd "$STAGE/$2" && FAKE_SECONDS=0 bash "$3" "$1") 2>"$TMP/last.err" &
  until_it grep -q 'held' "$TMP/last.err"
  : > "$GO"
  wait
}
mkdir -p "$STAGE/build" && date +%s > "$STAGE/build/.release-build"
three_in_line third . tool/cargo_turn.sh
first_end=$(awk '$1 == "end" { print $3; exit }' "$LOG")
second_start=$(awk '$1 == "start" && $5 == "second" { print $3 }' "$LOG")
third_start=$(awk '$1 == "start" && $5 == "third" { print $3 }' "$LOG")
check "a release build's cargo goes before one already waiting" \
  "$([ -n "$second_start" ] && [ -n "$third_start" ] && [ "$third_start" -lt "$second_start" ]; echo $?)"
check "after the holder, which ran to its end" \
  "$([ -n "$first_end" ] && [ "$first_end" -lt "$third_start" ]; echo $?)"
# The mark is the checkout's, wherever in it the cargo is called from: the
# engine's build hook gives it no working folder and the engine's tests run
# in packages/gpu_engine/rust (🔬검증/메인PC 12-15 — asked from $PWD, every
# check above stayed green).
mkdir -p "$STAGE/packages/x"
three_in_line deep packages/x ../../tool/cargo_turn.sh
second_start=$(awk '$1 == "start" && $5 == "second" { print $3 }' "$LOG")
deep_start=$(awk '$1 == "start" && $5 == "deep" { print $3 }' "$LOG")
check "and so does one called from a folder below the checkout's root" \
  "$([ -n "$second_start" ] && [ -n "$deep_start" ] && [ "$deep_start" -lt "$second_start" ]; echo $?)"
rm -rf "$STAGE/packages"
touch -d '-181 minutes' "$STAGE/build/.release-build"
three_in_line third . tool/cargo_turn.sh
second_start=$(awk '$1 == "start" && $5 == "second" { print $3 }' "$LOG")
third_start=$(awk '$1 == "start" && $5 == "third" { print $3 }' "$LOG")
check "a mark past three hours puts nobody first" \
  "$([ -n "$second_start" ] && [ -n "$third_start" ] && [ "$second_start" -lt "$third_start" ]; echo $?)"
rm -rf "$STAGE/build"

# 9. A waiter that was killed leaves its ticket: it holds no one back.
: > "$LOG"
mkdir -p "$TURN.line"
: > "$TURN.line/1000000000-999999"
(cd "$STAGE" && timeout 120 bash tool/cargo_turn.sh check) 2>/dev/null
check "a dead waiter's ticket holds no one back" \
  "$(grep -q ' check$' "$LOG"; echo $?)"
check "and goes" "$([ ! -e "$TURN.line/1000000000-999999" ]; echo $?)"

# 10 (2026-11-14). --where: the folder --hold says, while another holds the
# turn — no wait and no cargo.
: > "$LOG"
rm -f "$GO"
: > "$TMP/hold.out"
{ until_it [ -e "$GO" ]; } \
  | (cd "$STAGE" && bash tool/cargo_turn.sh --folder hook --hold "$ME") \
  > "$TMP/hold.out" 2>/dev/null &
until_it [ -s "$TMP/hold.out" ]
said_where="$(cd "$LANE" && timeout 50 bash tool/cargo_turn.sh --folder hook \
  --where 2>"$TMP/where.err")"
code=$?
: > "$GO"
wait
check "--where says the hook folder, as --hold does, and does not wait" \
  "$([ "$code" -eq 0 ] && [ "$said_where" = "$(cd "${WANT_TARGET}-hook" && { pwd -W 2>/dev/null || pwd; })" ] && ! grep -q held "$TMP/where.err"; echo $?)"
check "and runs no cargo" "$([ ! -s "$LOG" ]; echo $?)"

# 11 (the-shared-crate-target-never-shrinks-itself, 2026-11-14). A floor
# under every folder of builds, laid before the turn is let go: three
# builds of a crate stand (eight till 유저 2026-12-18, the-main-pc-c-drive-
# keeps-filling-up-Q12), a run builds a fourth, and the oldest goes alone.
built() { # folder crate hash minutes-ago: a library's build, as cargo leaves one
  local f
  for f in "$2-$3.d" "lib$2-$3.rlib" "lib$2-$3.rmeta"; do
    : > "$1/$f"
    touch -d "$4 minutes ago" "$1/$f"
  done
  mkdir -p "${1%/*}/.fingerprint/$2-$3"
}
ran() { # folder crate hash minutes-ago ext: a build that runs, a MB a file
  local f
  for f in "$2-$3.d" "$2-$3$5" "$2-$3.pdb"; do
    head -c 1048576 /dev/zero > "$1/$f"
    touch -d "$4 minutes ago" "$1/$f"
  done
  mkdir -p "${1%/*}/.fingerprint/$2-$3"
}
D="$WANT_TARGET/debug/deps"
X="$WANT_TARGET/debug/examples"
B="$WANT_TARGET/debug/build/many-00000000000000b0"
mkdir -p "$D" "$X" "$B"
: > "$B/out"
for i in 1 2 3; do
  built "$D" many "00000000000000a$i" $((100 - i))
  built "$X" sample "00000000000000e$i" $((100 - i))
done
built "$D" few 00000000000000c1 5000
built "$X" sample 00000000000000e9 1
# A crate's library builds and its test binary's, four between them: one
# crate, which a library's lib<crate> files alone would split in two.
for i in 1 2 3; do built "$D" aaa "00000000000000d$i" $((100 - i)); done
ran "$D" aaa 00000000000000d9 91 .exe
# 12 (the-main-pc-c-drive-keeps-filling-up, 2026-11-26). A crate's builds
# that run keep its newest alone, a Windows .exe or a binary of no
# extension, and do not count against the three its library keeps.
for i in 1 2 3; do
  ran "$D" tests "00000000000000b$i" $((100 - i)) .exe
  ran "$D" bare "00000000000000f$i" $((100 - i)) ""
done
for i in 4 5; do built "$D" tests "00000000000000b$i" $((100 - i)); done
# Two of a library and three that run after them: the two that go are
# none of the three the library keeps.
for i in 1 2; do built "$D" mix "000000000000ee0$i" $((200 - i)); done
for i in 8 9; do ran "$D" mix "000000000000ee0$i" $((200 - i)) .exe; done
ran "$D" mix 000000000000ee10 190 .exe
(cd "$LANE" && FAKE_SECONDS=0 FAKE_BUILD="debug/deps/many-00000000000000a9.d \
  debug/deps/libmany-00000000000000a9.rlib" bash tool/cargo_turn.sh test) \
  2>"$TMP/floor.err"
check "a fourth build takes out the oldest, its files and its fingerprint" \
  "$([ -z "$(ls "$D" | grep 00000000000000a1)" ] \
    && [ ! -e "$WANT_TARGET/debug/.fingerprint/many-00000000000000a1" ]; echo $?)"
check "and only the oldest" \
  "$([ "$(ls "$D" | grep -c '^\(lib\)\?many-00000000000000a[2-3]')" -eq 6 ] \
    && [ -d "$WANT_TARGET/debug/.fingerprint/many-00000000000000a2" ]; echo $?)"
check "what the run just built stays" \
  "$([ -e "$D/many-00000000000000a9.d" ] && [ -e "$D/libmany-00000000000000a9.rlib" ]; echo $?)"
check "a crate's library and its test binary are one crate's builds" \
  "$([ -z "$(ls "$D" | grep 00000000000000d1)" ] \
    && [ "$(ls "$D" | grep -c 00000000000000d2)" -eq 3 ]; echo $?)"
check "a crate of one build stays, however old" \
  "$([ "$(ls "$D" | grep -c 00000000000000c1)" -eq 3 ]; echo $?)"
check "an example folder keeps its last three as well" \
  "$([ -z "$(ls "$X" | grep 00000000000000e1)" ] \
    && [ "$(ls "$X" | grep -c 'sample-00000000000000e[2-9]')" -eq 9 ]; echo $?)"
check "build/ is not touched" "$([ -e "$B/out" ]; echo $?)"
check "a crate's builds that run keep its newest alone" \
  "$([ -z "$(ls "$D" | grep '00000000000000b[12]')" ] \
    && [ "$(ls "$D" | grep -c 00000000000000b3)" -eq 3 ] \
    && [ ! -e "$WANT_TARGET/debug/.fingerprint/tests-00000000000000b1" ]; echo $?)"
check "one of no extension as well" \
  "$([ -z "$(ls "$D" | grep '00000000000000f[12]')" ] \
    && [ -e "$D/bare-00000000000000f3" ]; echo $?)"
check "and its library's builds stay" \
  "$([ "$(ls "$D" | grep -c '00000000000000b[45]')" -eq 6 ]; echo $?)"
check "and the ones taken out leave the library its three" \
  "$([ "$(ls "$D" | grep -c '^\(lib\)\?mix-000000000000ee0[1-2]')" -eq 6 ] \
    && [ -z "$(ls "$D" | grep '000000000000ee0[89]')" ] \
    && [ -e "$D/mix-000000000000ee10.exe" ]; echo $?)"
check "the floor says what it took, and the size before and after" \
  "$(awk '/the floor took [0-9]+ build/ { if ($9 - $12 >= 10) ok = 1 }
    END { exit !ok }' "$TMP/floor.err"; echo $?)"
H="${WANT_TARGET}-hook"
HD="$H/x86_64-pc-windows-msvc/release/deps"
mkdir -p "$HD" "$H/copies/0123456789abcdef/key"
: > "$H/copies/0123456789abcdef/key/engine.dll"
for i in 1 2 3 4; do
  built "$HD" fx "00000000000000f$i" $((100 - i))
done
: | (cd "$LANE" && bash tool/cargo_turn.sh --folder hook --hold "$ME") >/dev/null 2>&1
check "a target's folder in the hook's floors too, after a --hold" \
  "$([ -z "$(ls "$HD" | grep 00000000000000f1)" ] \
    && [ "$(ls "$HD" | grep -c '^\(lib\)\?fx-')" -eq 9 ]; echo $?)"
check "and the hook's copies are not touched" \
  "$([ -e "$H/copies/0123456789abcdef/key/engine.dll" ]; echo $?)"

# 10. The machine's measurement window (tool/measure_window.dart): a cargo
# waits it out, says so, and holds no place meanwhile; the hook's --hold
# does not wait; a window past its deadline is closed.
: > "$LOG"
# Open far longer than this takes, then closed by a deadline a second off.
printf '%s\t%s\n' "$(( $(date +%s) + 3600 ))" "브러시 측정" > "$WINDOW"
: > "$TMP/window.err"
# The ceiling is for a window that never closes: a red, not a test that hangs.
(cd "$STAGE" && FAKE_SECONDS=0 timeout 180 bash tool/cargo_turn.sh build) \
  2>"$TMP/window.err" &
until_it grep -q '측정 창' "$TMP/window.err"
check "a cargo waiting for the window holds no place in the line" \
  "$([ -z "$(ls "$TURN.line")" ]; echo $?)"
: | (cd "$LANE" && timeout 60 bash tool/cargo_turn.sh --hold "$ME") \
  >"$TMP/hold.out" 2>/dev/null
code=$?
closes=$(( $(date +%s) + 1 ))
printf '%s\t%s\n' "$closes" "브러시 측정" > "$WINDOW"
wait
started=$(awk '$1 == "start" { print substr($3, 1, 10); exit }' "$LOG")
check "the hook's --hold takes the turn inside the window" \
  "$([ "$code" -eq 0 ] && [ -s "$TMP/hold.out" ]; echo $?)"
check "a cargo starts once the window has closed" \
  "$([ -n "$started" ] && [ "$started" -ge "$closes" ]; echo $?)"
check "and says what it waited for, and whose" \
  "$(grep -q '기다리는 중 — 측정 창(브러시 측정 · [0-9][0-9]:[0-9][0-9]까지)' \
    "$TMP/window.err"; echo $?)"
: > "$LOG"
printf '%s\t%s\n' "$(( $(date +%s) - 1 ))" "지난 창" > "$WINDOW"
(cd "$STAGE" && FAKE_SECONDS=0 timeout 60 bash tool/cargo_turn.sh build) \
  2>"$TMP/past.err"
check "a window past its deadline holds nothing" \
  "$(grep -q ' build$' "$LOG" && ! grep -q '측정 창' "$TMP/past.err"; echo $?)"
rm -f "$WINDOW"

# 13 (a-hung-crate-test-holds-the-landing-turn-for-everyone, 2026-12-15).
# CARGO_TURN_LIMIT: a cargo that hangs is ended at it, with what it
# started, and the turn goes back; one that ends inside it keeps its code;
# the wait for the turn is not counted.
# ⚖️WHAT ENDED IT IS WHAT IT SAYS, not how soon it was back: 124 is the
# limit's code and an outer `timeout`'s alike, and the line is the limit's
# alone. ↩️It was held to 15 s till 2026-12-19 — the head says why not.
cut_at_a_limit 'logged ^child' "$TMP/hung.err" FAKE_CHILD=1 FAKE_SECONDS=600
check "a hung cargo ends with timeout's code (got $code at $limit s)" \
  "$([ "$code" -eq 124 ]; echo $?)"
check "and it is the limit that ended it" \
  "$(grep -q "cargo ran past $limit s" "$TMP/hung.err"; echo $?)"
hung_cargo="$(awk '$1 == "start" { print $2 }' "$LOG")"
hung_child="$(awk '$1 == "child" { print $2 }' "$LOG")"
check "the cargo is gone" "$(gone "$hung_cargo" bin/cargo; echo $?)"
check "and what it started is gone with it" \
  "$(gone "$hung_child" 'sleep 600'; echo $?)"
check "and the turn is free" "$([ ! -e "$TURN" ]; echo $?)"
# One that goes on starting processes while it is ended leaves none: ended
# last, it started more while the ones before were read and ended
# (2026-12-17, card the-hung-cargo-check-goes-red-under-load).
cut_at_a_limit 'logged ^child' "$TMP/starter.err" FAKE_STARTS=1000
starter="$(awk '$1 == "start" { print $2 }' "$LOG")"
none_left() {
  left="$(ps -ef | grep -c "[s]leep 601\.$starter")"
  [ "$left" -eq 0 ]
}
until_it none_left
check "one starting processes while it is ended leaves none (got $code, $left left)" \
  "$([ "$code" -eq 124 ] && [ -n "$starter" ] && [ "$left" -eq 0 ]; echo $?)"
ps -ef | awk -v m="sleep 601.$starter" 'index($0, m) { print $2 }' \
  | xargs -r kill -KILL 2>/dev/null
# A Windows program is ended unstopped: Git Bash cannot stop one, and says
# so on the error stream of what it was told to stop.
if [ -e "/proc/$$/winpid" ]; then
  # ⚖️A CUT THAT FELL WHILE THE STAND-IN WAS TURNING INTO THE PROGRAM is no
  # cut of a program: bash still, when it was asked, and a program when it
  # was stopped — 3 of 12 at 2 s beside five others, none of 12 at 8 s
  # (2026-12-19). One that is always stopped says so at every limit.
  native_unstopped() {
    logged '^native' && ! grep -q 'Suppressing signal' "$TMP/native.err"
  }
  cut_at_a_limit native_unstopped "$TMP/native.err" FAKE_NATIVE=1
  check "a Windows program is ended unstopped (got $code at $limit s)" \
    "$([ "$code" -eq 124 ] && native_unstopped; echo $?)"
fi
: > "$LOG"
(cd "$STAGE" && CARGO_TURN_LIMIT=300 FAKE_SECONDS=0 FAKE_EXIT=5 \
  bash tool/cargo_turn.sh test) 2>"$TMP/inside.err"
code=$?
check "a cargo that ends inside the limit keeps its code" \
  "$([ "$code" -eq 5 ] && ! grep -q 'ran past' "$TMP/inside.err"; echo $?)"
# One that waited longer than its limit and was not cut proves it, whatever
# the limit; one cut proves nothing on a machine that took the limit to run
# a stand-in of no time — so a longer one is tried.
for limit in 3 12 48; do
  : > "$LOG"
  : > "$TMP/waited.err"
  rm -f "$GO"
  (cd "$STAGE" && FAKE_UNTIL="$GO" bash tool/cargo_turn.sh build) 2>/dev/null &
  until_it grep -q '^start' "$LOG"
  { until_it grep -q 'held' "$TMP/waited.err"; sleep $((limit + 1)); : > "$GO"; } &
  (cd "$LANE" && CARGO_TURN_LIMIT="$limit" FAKE_SECONDS=0 \
    bash tool/cargo_turn.sh test) 2>"$TMP/waited.err"
  code=$?
  wait
  [ "$code" -ne 0 ] || break
done
check "the wait for the turn is not counted (got $code at $limit s)" \
  "$([ "$code" -eq 0 ] && grep -q 'held' "$TMP/waited.err" \
    && ! grep -q 'ran past' "$TMP/waited.err"; echo $?)"

# 14 (2026-12-15): the ceiling is every run's, so cargo runs behind a `&`,
# deaf to an interrupt — stopped, the turn ends what it started. (A script's
# `&` ignores INT from its start, which no trap can take back: TERM it is.)
: > "$LOG"
(cd "$STAGE" && FAKE_CHILD=1 FAKE_SECONDS=600 exec bash tool/cargo_turn.sh test) \
  2>/dev/null &
outer=$!
until_it grep -q '^child ' "$LOG"
kill -TERM "$outer"
wait "$outer"
code=$?
stopped_cargo="$(awk '$1 == "start" { print $2 }' "$LOG")"
stopped_child="$(awk '$1 == "child" { print $2 }' "$LOG")"
check "a stopped run says so (got $code)" "$([ "$code" -eq 143 ]; echo $?)"
check "its cargo is gone" "$(gone "$stopped_cargo" bin/cargo; echo $?)"
check "and what it started" "$(gone "$stopped_child" 'sleep 600'; echo $?)"
check "and the turn is free" "$([ ! -e "$TURN" ]; echo $?)"

# 15 (관제 2026-12-16, card the-build-hook-s-own-cargo-has-no-ceiling): the
# ceiling every kind of run holds the turn with, as the turn says it to a
# waiter — 45 minutes, unless the caller says otherwise.
HOOK_TURN="$STAGE/.git/cargo-target-hook.turn"
ceiling_said() { # the turn of a run that holds it till this has read it
  until_it [ -s "$1/what" ]
  sed -n 's/.* · at most \([0-9]*\) s$/\1/p' "$1/what"
  : > "$GO"
}
rm -f "$GO"
(cd "$STAGE" && env -u CARGO_TURN_LIMIT FAKE_UNTIL="$GO" \
  bash tool/cargo_turn.sh test) 2>/dev/null &
got="$(ceiling_said "$TURN")"
wait
check "a run holds the turn for 45 minutes (got $got)" \
  "$([ "$got" = 2700 ]; echo $?)"
rm -f "$GO"
(cd "$LANE" && env -u CARGO_TURN_LIMIT FAKE_UNTIL="$GO" \
  bash tool/cargo_turn.sh --folder hook build --release) 2>/dev/null &
got="$(ceiling_said "$HOOK_TURN")"
wait
check "so does one in the hook's folder (got $got)" \
  "$([ "$got" = 2700 ]; echo $?)"
rm -f "$GO"
{ until_it [ -e "$GO" ]; } | (cd "$LANE" && env -u CARGO_TURN_LIMIT \
  bash tool/cargo_turn.sh --folder hook --hold "$ME") >/dev/null 2>&1 &
got="$(ceiling_said "$HOOK_TURN")"
wait
check "and a hold (got $got)" "$([ "$got" = 2700 ]; echo $?)"
rm -f "$GO"
(cd "$STAGE" && CARGO_TURN_LIMIT=777 FAKE_UNTIL="$GO" \
  bash tool/cargo_turn.sh test --release) 2>/dev/null &
got="$(ceiling_said "$TURN")"
wait
check "a caller that says otherwise is held to its word (got $got)" \
  "$([ "$got" = 777 ]; echo $?)"

# 16 (the same card): a hold past the ceiling ends what its caller started
# besides the hold — the build, a program that started another, as rustup
# starts cargo — and gives the turn back; the caller lives on, as does the
# hold's own bash. On Windows the caller is a native program, as the hook
# (dart) is: PowerShell, holding through each bash the hook may start —
# Git's usr\bin one, and its bin\ launcher that starts that one in turn.
: > "$LOG"
if [ -e "/proc/$$/winpid" ]; then
  cat > "$TMP/caller.ps1" <<'PS'
param([string]$Bash, [string]$Lane, [string]$Err)
$hold = New-Object System.Diagnostics.Process
$hold.StartInfo.FileName = $Bash
$hold.StartInfo.Arguments = "tool/cargo_turn.sh --folder hook --hold $PID"
$hold.StartInfo.WorkingDirectory = $Lane
$hold.StartInfo.UseShellExecute = $false
$hold.StartInfo.RedirectStandardInput = $true
$hold.StartInfo.RedirectStandardOutput = $true
$hold.StartInfo.RedirectStandardError = $true
[void]$hold.Start()
$said = $hold.StandardError.ReadToEndAsync()
$folder = $hold.StandardOutput.ReadLine()
$build = Start-Process -PassThru -NoNewWindow `
  -FilePath "$env:SystemRoot\System32\cmd.exe" `
  -ArgumentList '/c', 'ping -n 600 127.0.0.1 >nul'
[void]$build.Handle
$child = $null
foreach ($i in 1..600) {
  if ($hold.HasExited) { break }
  $c = Get-CimInstance Win32_Process `
    -Filter "ParentProcessId=$($build.Id) AND Name='PING.EXE'"
  if ($c) { $child = Get-Process -Id $c.ProcessId; [void]$child.Handle; break }
  Start-Sleep -Milliseconds 100
}
$ended = $hold.WaitForExit(180000)
"folder $folder"
"hold $(if ($ended) { $hold.ExitCode } else { 'held on' })"
"build gone $($build.WaitForExit(60000))"
"its child gone $(if ($child) { $child.WaitForExit(60000) } else { 'never seen' })"
"caller lives"
# As the hook's release does; and a hold that ended itself may leave its
# reader of this pipe, holding what it says open — so the wait is bounded.
try { $hold.StandardInput.Close() } catch { }
if ($said.Wait(10000)) { $said.Result | Out-File -Encoding utf8 $Err }
if (-not $ended) { $hold.Kill() }
if (-not $build.HasExited) { & taskkill /F /T /PID $build.Id | Out-Null }
PS
  for bash_exe in "$(cygpath -w /usr/bin/bash.exe)" \
    "$(cygpath -w /)bin\\bash.exe"; do
    # A longer ceiling when the build had started nothing by this one.
    for limit in 3 12 48; do
      CARGO_TURN_LIMIT="$limit" powershell.exe -NoProfile -NonInteractive \
        -ExecutionPolicy Bypass -File "$(cygpath -w "$TMP/caller.ps1")" \
        -Bash "$bash_exe" -Lane "$(cygpath -w "$LANE")" \
        -Err "$(cygpath -w "$TMP/caller.err")" | tr -d '\r' > "$TMP/caller.out"
      grep -q 'never seen' "$TMP/caller.out" || break
    done
    check "through $bash_exe: past the ceiling the hold ends, with timeout's code" \
      "$(grep -qx 'hold 124' "$TMP/caller.out"; echo $?)"
    check "and says so" "$(grep -q "cargo ran past $limit s" "$TMP/caller.err"; echo $?)"
    check "its caller's build is gone" \
      "$(grep -qx 'build gone True' "$TMP/caller.out"; echo $?)"
    check "and what the build started" \
      "$(grep -qx 'its child gone True' "$TMP/caller.out"; echo $?)"
    check "the caller lives on" "$(grep -qx 'caller lives' "$TMP/caller.out"; echo $?)"
    check "and the hook's turn is free" "$([ ! -e "$HOOK_TURN" ]; echo $?)"
  done
  # A process born before the caller is no build of it, whatever parent its
  # line names. The table here is one of pids no process has (Windows'
  # are multiples of 4), so a hold that read it wrong ends nobody.
  mkdir -p "$TMP/table"
  printf '%s\n' '#!/bin/sh' 'echo "4000003 4 1000"' \
    'echo "4000005 4000003 500"' 'echo "4000007 4000003 2000"' \
    > "$TMP/table/powershell.exe"
  chmod +x "$TMP/table/powershell.exe"
  : > "$TMP/table.err"
  { until_it grep -q 'started ended' "$TMP/table.err"; } \
    | (cd "$LANE" && PATH="$TMP/table:$PATH" CARGO_TURN_LIMIT=1 \
    bash tool/cargo_turn.sh --folder hook --hold 4000003) >/dev/null \
    2>"$TMP/table.err"
  check "a process born before the caller is not its build, whatever its parent's pid" \
    "$(grep -q 'what process 4000003 started ended — 4000007$' \
      "$TMP/table.err"; echo $?)"
else
  mkfifo "$TMP/feed"
  cat > "$TMP/caller.sh" <<'CALLER'
cd "$1" || exit 2
bash tool/cargo_turn.sh --folder hook --hold $$ <"$2/feed" >/dev/null \
  2>"$2/caller.err" &
hold=$!
exec 3>"$2/feed"
sh -c 'echo $$ >"$0/build"; sleep 600 & echo $! >>"$0/build"; wait' "$2" &
wait "$hold"
echo "hold $?"
echo "caller lives"
CALLER
  # A longer ceiling when the build had started nothing by this one.
  for limit in 3 12 48; do
    rm -f "$TMP/build"
    CARGO_TURN_LIMIT="$limit" bash "$TMP/caller.sh" "$LANE" "$TMP" > "$TMP/caller.out"
    [ -z "$(sed -n 2p "$TMP/build" 2>/dev/null)" ] || break
  done
  check "past the ceiling the hold ends, with timeout's code" \
    "$(grep -qx 'hold 124' "$TMP/caller.out"; echo $?)"
  check "and says so" "$(grep -q "cargo ran past $limit s" "$TMP/caller.err"; echo $?)"
  check "its caller's build is gone" \
    "$(gone "$(sed -n 1p "$TMP/build")" 'sh -c'; echo $?)"
  check "and what the build started" \
    "$(gone "$(sed -n 2p "$TMP/build")" 'sleep 600'; echo $?)"
  check "the caller lives on" "$(grep -qx 'caller lives' "$TMP/caller.out"; echo $?)"
  check "and the hook's turn is free" "$([ ! -e "$HOOK_TURN" ]; echo $?)"
fi

# 17 (유저 2026-12-18, card an-engine-test-waits-30-s-for-the-adapters-under-
# load-Q1): a cargo run in the turn runs at Idle however it was called —
# the script lowers itself before it starts cargo (tool/at_idle.sh). On
# Windows alone: elsewhere there is no class to lower. The premise: this
# run itself is not at Idle, or the stand-in would be lowered by it.
if command -v powershell.exe >/dev/null 2>&1; then
  mine="$(powershell.exe -NoProfile -Command \
    "(Get-Process -Id $ME).PriorityClass" | tr -d '\r')"
  check "premise: this run is not at Idle (got $mine)" \
    "$([ "$mine" != Idle ]; echo $?)"
  rm -f "$TMP/priority"
  (cd "$STAGE" && FAKE_PRIORITY=1 bash tool/cargo_turn.sh build) 2>/dev/null
  got="$(cat "$TMP/priority" 2>/dev/null)"
  check "a cargo run in the turn runs at Idle (got ${got:-nothing})" \
    "$([ "$got" = Idle ]; echo $?)"
fi

# 18 (유저 2026-12-18, card the-main-pc-c-drive-keeps-filling-up-Q12): a
# cargo that takes the crate folder's turn on a drive with less free than
# it is given empties that folder first, says so, and runs; a drive with
# more leaves it; the hook's folder is never emptied. Every drive has less
# than a million GB free, and more than none.
mkdir -p "$WANT_TARGET/debug/deps" "${WANT_TARGET}-hook/copies/k"
: > "$WANT_TARGET/debug/deps/libold-0000000000000001.rlib"
: > "${WANT_TARGET}-hook/copies/k/engine.dll"
: > "$LOG"
(cd "$LANE" && FAKE_SECONDS=0 CARGO_TURN_CLEAN_UNDER_GB=0 \
  bash tool/cargo_turn.sh build) 2>"$TMP/roomy.err"
check "a drive with the room it is given leaves the crate folder" \
  "$([ -e "$WANT_TARGET/debug/deps/libold-0000000000000001.rlib" ] \
    && ! grep -q emptied "$TMP/roomy.err"; echo $?)"
(cd "$LANE" && FAKE_SECONDS=0 CARGO_TURN_CLEAN_UNDER_GB=1000000 \
  FAKE_BUILD=debug/deps/libnew-0000000000000002.rlib \
  bash tool/cargo_turn.sh build) 2>"$TMP/crowded.err"
code=$?
check "under the free GB it is given, the crate folder goes before the run" \
  "$([ ! -e "$WANT_TARGET/debug/deps/libold-0000000000000001.rlib" ] \
    && [ -e "$WANT_TARGET/debug/deps/libnew-0000000000000002.rlib" ]; echo $?)"
check "and cargo runs, its code the run's" \
  "$([ "$code" -eq 0 ] && [ "$(grep -c '^start' "$LOG")" -eq 2 ]; echo $?)"
check "and it says so" \
  "$(grep -q 'under 1000000 — the crate folder is emptied' "$TMP/crowded.err"; echo $?)"
: | (cd "$LANE" && CARGO_TURN_CLEAN_UNDER_GB=1000000 \
  bash tool/cargo_turn.sh --folder hook --hold "$ME") >/dev/null 2>"$TMP/hook.err"
check "the hook's folder is never emptied" \
  "$([ -e "${WANT_TARGET}-hook/copies/k/engine.dll" ] \
    && ! grep -q emptied "$TMP/hook.err"; echo $?)"

# 19 (card ci-shards-build-the-engine-cold, 2026-12-18): the floor is one
# script's, tool/build_floor.sh, and run by itself on a target folder — as
# CI's keep job runs it on the hook folder it keeps — it lays the same
# floor and says so; with no folder it says what it wants.
K="$TMP/kept"
KD="$K/release/deps"
mkdir -p "$KD"
for i in 1 2 3 4; do built "$KD" kept "0000000000000ab$i" $((100 - i)); done
bash "$STAGE/tool/build_floor.sh" "$K" 2>"$TMP/kept.err"
code=$?
check "run by itself, the floor takes the oldest of four" \
  "$([ "$code" -eq 0 ] && [ -z "$(ls "$KD" | grep 0000000000000ab1)" ] \
    && [ "$(ls "$KD" | grep -c '^\(lib\)\?kept-')" -eq 9 ]; echo $?)"
check "and says so, as itself" \
  "$(grep -q '^build_floor: the floor took 1 build(s) out' "$TMP/kept.err"; echo $?)"
bash "$STAGE/tool/build_floor.sh" "$TMP/nowhere" 2>/dev/null
check "a folder that is not there is the caller's mistake (exit 2)" \
  "$([ $? -eq 2 ]; echo $?)"

# 20 (card an-engine-test-waits-30-s-for-the-adapters-under-load,
# 2026-12-27): --folder <path> is a folder of the caller's own. A cargo
# there waits for no shared folder's turn, but for another in the same
# folder; it is lowered to Idle and waits out the measurement window as
# every cargo here; and what is a shared folder's alone — the floor, the
# word against an incremental cache — stays off it.
MINE="$TMP/mine"
MD="$MINE/release/deps"
mkdir -p "$MD"
for i in 1 2 3 4; do built "$MD" own "0000000000000cd$i" $((100 - i)); done
: > "$LOG"
: > "$TMP/env"
rm -f "$GO" "$TMP/priority"
(cd "$STAGE" && FAKE_UNTIL="$GO" bash tool/cargo_turn.sh test) 2>/dev/null &
until_it logged '^start'
(cd "$LANE" && FAKE_SECONDS=0 FAKE_PRIORITY=1 CARGO_INCREMENTAL=1 timeout 60 \
  bash tool/cargo_turn.sh --folder "$MINE" test --lib) 2>"$TMP/mine.err"
code=$?
: > "$GO"
wait
check "a cargo in a folder of its own waits for no shared one's turn" \
  "$([ "$code" -eq 0 ] && ! grep -q held "$TMP/mine.err"; echo $?)"
check "and builds there, with its arguments" \
  "$(grep -q "^start [0-9]* [0-9]* $MINE test --lib\$" "$LOG"; echo $?)"
check "and keeps the incremental cache it is given" \
  "$(grep -qx 'incremental 1' "$TMP/env"; echo $?)"
check "and every build that stood there" \
  "$([ -n "$(ls "$MD" | grep 0000000000000cd1)" ]; echo $?)"
check "and leaves no turn behind" "$([ ! -e "$MINE/.turn" ]; echo $?)"
if command -v powershell.exe >/dev/null 2>&1; then
  got="$(cat "$TMP/priority" 2>/dev/null)"
  check "and runs at Idle (got ${got:-nothing})" "$([ "$got" = Idle ]; echo $?)"
fi
: > "$LOG"
rm -f "$GO"
(cd "$LANE" && FAKE_UNTIL="$GO" bash tool/cargo_turn.sh --folder "$MINE" test) 2>/dev/null &
until_it logged '^start'
(cd "$TMP" && FAKE_SECONDS=0 bash "$LANE/tool/cargo_turn.sh" --folder ./mine test) \
  2>"$TMP/mine.err" &
until_it grep -q held "$TMP/mine.err"
check "a second one in the same folder waits for the first, however it is named" \
  "$([ "$(grep -c '^start' "$LOG")" -eq 1 ]; echo $?)"
: > "$GO"
wait
check "and then runs" "$([ "$(grep -c '^end' "$LOG")" -eq 2 ]; echo $?)"
: > "$LOG"
printf '%s\ttest\n' "$(($(date +%s) + 600))" > "$WINDOW"
(cd "$LANE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh --folder "$MINE" test) \
  2>"$TMP/mine.err" &
until_it grep -q '측정 창' "$TMP/mine.err"
check "and it waits out the measurement window" \
  "$([ $? -eq 0 ] && [ ! -s "$LOG" ]; echo $?)"
rm -f "$WINDOW"
wait
check "and runs once it closes" "$([ "$(grep -c '^end' "$LOG")" -eq 1 ]; echo $?)"
(cd "$LANE" && bash tool/cargo_turn.sh --folder mine test) 2>"$TMP/mine.err"
check "a folder named by a bare word is refused, and told how (exit 2)" \
  "$([ $? -eq 2 ] && grep -q 'has a / in it' "$TMP/mine.err"; echo $?)"

# 21 (card the-engine-tests-limit-counts-their-build-too, 2027-01-01): a
# test is two cargos in one turn, the build and then the tests, and the
# ceiling is each one's.
: > "$LOG"; rm -f "$TMP/built"
(cd "$STAGE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh test --release -p media -- a_name) 2>/dev/null
check "a test is built first, with what it was asked, holding the turn" \
  "$([ "$(cat "$TMP/built" 2>/dev/null)" = "held test --no-run --release -p media -- a_name" ]; echo $?)"
check "and then run as it was asked, once" \
  "$([ "$(grep -c '^start' "$LOG")" -eq 1 ] && grep -q ' test --release -p media -- a_name$' "$LOG"; echo $?)"
# Each is given two thirds of the ceiling: past it together, inside it alone.
# A machine too slow for that is given a longer one, of the same shares.
for limit in 9 30 90; do
  (cd "$STAGE" && CARGO_TURN_LIMIT="$limit" FAKE_BUILD_SECONDS=$((limit * 2 / 3)) \
    FAKE_SECONDS=$((limit * 2 / 3)) bash tool/cargo_turn.sh test) 2>/dev/null
  code=$?
  [ "$code" -ne 0 ] || break
done
check "the build's time is none of the tests' (got $code at $limit s)" \
  "$([ "$code" -eq 0 ]; echo $?)"
: > "$LOG"
(cd "$STAGE" && CARGO_TURN_LIMIT=2 FAKE_BUILD_SECONDS=600 \
  bash tool/cargo_turn.sh test) 2>"$TMP/built.err"
code=$?
check "a build that hangs is ended at the ceiling, and no test is asked" \
  "$([ "$code" -eq 124 ] && grep -q 'ran past 2 s' "$TMP/built.err" && [ ! -s "$LOG" ]; echo $?)"
(cd "$STAGE" && FAKE_BUILD_EXIT=101 bash tool/cargo_turn.sh test) 2>/dev/null
code=$?
check "nor after one that does not compile, whose code is the run's (got $code)" \
  "$([ "$code" -eq 101 ] && [ ! -s "$LOG" ] && [ ! -e "$TURN" ]; echo $?)"
rm -f "$TMP/built"
for asked in "build --release" "test --no-run" "test --doc"; do
  # shellcheck disable=SC2086
  (cd "$STAGE" && FAKE_SECONDS=0 bash tool/cargo_turn.sh $asked) 2>/dev/null
done
check "what is no test, builds alone, or is built as it runs has no build before it" \
  "$([ "$(wc -l < "$TMP/built" | tr -d ' ')" = 1 ] && grep -qx 'held test --no-run' "$TMP/built"; echo $?)"

# 22 (관제 2027-01-01, card bundles-leave-by-the-clock): a landing has its own
# place — one checkout at one path, laid at the commit it is given once the
# turn is its, and a target folder nobody else builds in.
mkdir -p "$STAGE/packages/gpu_engine/rust"
echo one > "$STAGE/packages/gpu_engine/rust/lib.rs"
git -C "$STAGE" add packages/gpu_engine/rust/lib.rs 2>/dev/null
git -C "$STAGE" -c user.name=t -c user.email=t@t commit -qm one
ONE="$(git -C "$STAGE" rev-parse HEAD)"
echo two > "$STAGE/packages/gpu_engine/rust/lib.rs"
git -C "$STAGE" -c user.name=t -c user.email=t@t commit -qam two
TWO="$(git -C "$STAGE" rev-parse HEAD)"
landing() { (cd "$STAGE" && bash tool/cargo_turn.sh --landing "$@"); }
: > "$LOG"
landing gate "$ONE" check 2>"$TMP/landing.err"; code=$?
check "a machine that names no place for its landings is told so" \
  "$([ "$code" -eq 2 ] && grep -q landing_place "$TMP/landing.err" && [ ! -s "$LOG" ]; echo $?)"
PLACE="$TMP/place"; printf '%s\r\n' "$PLACE" > "$TMP/cache/anicel/landing_place"
FAKE_SECONDS=0 landing gate "$ONE" check 2>/dev/null
at="$PLACE/gate/checkout"
check "the checkout is laid at the commit it is given" \
  "$([ "$(git -C "$at" rev-parse HEAD)" = "$ONE" ] && [ "$(cat "$at/packages/gpu_engine/rust/lib.rs")" = one ]; echo $?)"
check "and it builds into a folder of the landing's own" \
  "$(grep -q " $PLACE/gate/target check" "$LOG"; echo $?)"
# What a run left there goes, and a file that did not change keeps its time.
touch -d '2001-01-01' "$at/tool/nap.sh"; echo edited > "$at/packages/gpu_engine/rust/lib.rs"
# It waits for its own turn and no other, and moves nothing till it is its.
mkdir -p "$TURN" "$PLACE/gate/target.turn"
echo "$$" > "$TURN/pid"; echo "$$" > "$PLACE/gate/target.turn/pid"; echo held > "$PLACE/gate/target.turn/what"
FAKE_SECONDS=0 landing gate "$TWO" check 2>"$TMP/landing.err" &
waiter=$!
until_it grep -q waiting "$TMP/landing.err"
check "while another holds the place it moves nothing" \
  "$([ "$(git -C "$at" rev-parse HEAD)" = "$ONE" ]; echo $?)"
rm -rf "$PLACE/gate/target.turn"
wait "$waiter"; code=$?
check "it moves there once the turn is its, the lanes' own turn held all the while (got $code)" \
  "$([ "$code" -eq 0 ] && [ "$(cat "$at/packages/gpu_engine/rust/lib.rs")" = two ] && [ -d "$TURN" ]; echo $?)"
check "🚨a file the commit did not change keeps its time, which cargo builds again by" \
  "$([ "$(date -r "$at/tool/nap.sh" +%Y)" = 2001 ]; echo $?)"
rm -rf "$TURN"
FAKE_SECONDS=0 landing release "$ONE" check 2>/dev/null
check "release has a place of its own beside it" \
  "$([ "$(git -C "$PLACE/release/checkout" rev-parse HEAD)" = "$ONE" ] && [ "$(git -C "$at" rev-parse HEAD)" = "$TWO" ]; echo $?)"
: > "$LOG"
landing gate 0123456789012345678901234567890123456789 check 2>/dev/null; code=$?
landing nightly "$ONE" check 2>/dev/null; code="$code $?"
check "no such commit, and no such build, run nothing (got $code)" \
  "$([ "$code" = "2 2" ] && [ ! -s "$LOG" ]; echo $?)"

# 23 (the same day): the whole tests, asked by hand, want a reason.
: > "$LOG"
(cd "$STAGE" && bash tool/cargo_turn.sh test --workspace) 2>"$TMP/whole.err"; code=$?
check "the whole tests without a reason are refused (got $code)" \
  "$([ "$code" -eq 2 ] && grep -q ANICEL_WHOLE "$TMP/whole.err" && [ ! -s "$LOG" ]; echo $?)"
(cd "$STAGE" && FAKE_SECONDS=0 ANICEL_WHOLE="section 23" bash tool/cargo_turn.sh test --workspace) 2>/dev/null
check "and run with one, which is kept" \
  "$(grep -q '^start' "$LOG" && grep -q 'section 23' "$TMP/cache/anicel/whole_runs.tsv"; echo $?)"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
