# Ends process [1] and every process it started, deepest first. Killing a
# process ends none of its children — a test binary would run on, holding
# the GPU and the target folder. Git Bash keeps who started whom in
# /proc/<pid>/ppid; what a native program started itself (cargo's test
# binary) is in Windows' own tree, which taskkill /T ends by the Windows
# pid. ↩️taskkill /T alone left the stand-in's child running (measured
# 2026-12-15, tool/cargo_turn_test.sh 13). pkill -P is for a system with
# neither.
# Stopped first, so it starts nothing more while its children are read and
# ended. ↩️Ended last, it went on starting them all the while: a stand-in
# starting one each tenth of a second left 54 to 58 running in each of five
# tries, none once stopped first — and lane_test's hung stand-in, slow under
# load to start its sleep, started it after the walk, 3 of 24 runs four side
# by side (2026-12-17, card the-hung-cargo-check-goes-red-under-load). A
# child it started is found only while it stands: Git Bash gives the child
# of a gone parent to init. A Windows program is not stopped — Git Bash
# cannot, and says so on its error stream — and starts no Git Bash child.
# (tool/process_tree.dart cuts a tree from one look, its top first, and
# lets what starts between them go: a batch cut for its silence starts
# none.)
end_tree() {
  local pid=$1 kid win
  if [ ! -e "/proc/$pid/winpid" ] ||
      grep -qE 'msys-2\.0\.dll|cygwin1\.dll' "/proc/$pid/maps" 2>/dev/null; then
    kill -STOP "$pid" 2>/dev/null
  fi
  for kid in $(grep -lx "$pid" /proc/[0-9]*/ppid 2>/dev/null | cut -d/ -f3); do
    end_tree "$kid"
  done
  pkill -KILL -P "$pid" 2>/dev/null
  win="$(cat "/proc/$pid/winpid" 2>/dev/null || true)"
  [ -z "$win" ] || taskkill //F //T //PID "$win" >/dev/null 2>&1
  kill -KILL "$pid" 2>/dev/null
}
