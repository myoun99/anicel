#!/usr/bin/env bash
# Whose processes tool/end_tree.sh ENDS — run by hand; the suite spawns no
# process (tests_do_not_race_the_code_test).
#
# 관제 2027-01-02: it is the one place of the landing's tools that could end
# another's. 🚨Asked here of a made-up table of processes, with what ends one
# written down and nothing ended, so that what is wrong in it can be tried as
# well: END_TREE_MUTANT=1 reads a child by part of its parent's number, and
# has to be red.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
E="$(mktemp -d)" || exit 1
trap 'rm -rf "$E"' EXIT
FAILS=0
check() { # name, got, want
  if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1 — got [$2], want [$3]"; FAILS=$((FAILS + 1)); fi
}

# A process, who started it, its number in Windows.
while read -r pid parent windows; do
  mkdir -p "$E/proc/$pid"
  echo "$parent" >"$E/proc/$pid/ppid"; echo "$windows" >"$E/proc/$pid/winpid"
done <<'TABLE'
1 1 9001
12 1 9012
34 12 9034
56 34 9056
120 1 9120
112 1 9112
78 120 9078
79 112 9079
80 1 9080
9012 1 9999
TABLE

# Its own words, over that table: /proc/<pid>/ppid stands one word nearer.
LAW="$(tr -d '\r' <"$HERE/end_tree.sh")"
[ -z "${END_TREE_MUTANT:-}" ] || LAW="${LAW/grep -lx/grep -l}"
case "$LAW" in *'cut -d/ -f3'*) ;; *) echo "  FAIL premise: it is not read as it was"; exit 1 ;; esac
LAW="${LAW//\/proc\//proc/}"; LAW="${LAW/cut -d\/ -f3/cut -d/ -f2}"
(
  kill() { echo "kill $*" >>"$E/ended"; }
  pkill() { echo "pkill $*" >>"$E/ended"; }
  taskkill() { echo "taskkill $*" >>"$E/ended"; }
  cd "$E" || exit 1
  eval "$LAW"
  end_tree 12
)
of() { grep "^$1 -*/*" "$E/ended" | grep -v STOP | awk '{print $NF}' | sort -n | tr '\n' ' '; }
check "the process, what it started and what those started" "$(of kill)" "12 34 56 "
check "🚨and none whose parent's number begins or ends alike, or who stands beside" "$(of pkill)" "12 34 56 "
check "by their own numbers in Windows" "$(of taskkill)" "9012 9034 9056 "
check "the one that starts them last" "$(grep '^kill -KILL' "$E/ended" | tail -1)" "kill -KILL 12"
echo "== $FAILS failed"
[ "$FAILS" -eq 0 ]
