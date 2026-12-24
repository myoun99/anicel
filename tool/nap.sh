# WAITING WITHOUT STARTING A PROGRAM — for the loops of tool/cargo_turn.sh
# and tool/lane.sh. Sourced: it starts nothing.
#
# 🚨WHY A WAIT COUNTS (관제 2026-12-24, card fewer-programs-start-while-a-
# game-is-up): while a game runs, its anti-cheat driver counts every handle
# of the machine as each program starts, and the machine froze on that at
# 21:25 that day (tool/session_hooks/hook_reads.sh, the head of it). The
# line of tests stands still for such a game — and what waits for it went
# round every five to twenty seconds, starting `sleep`, `ls`, `sort`, `cat`,
# `find` and `date` each time, with a bash.exe for every `$( )` around them.
# ⇒ A round asks with what the shell has of its own, and what only a program
# can answer (a folder's age) is asked once a minute ([a_minute_round]).

# nap <seconds>: waits as `sleep` does. It reads, for that long, from a
# socket of its own on this machine that nobody writes to (UDP: nothing is
# sent, nothing listens). Where the shell cannot — the Mac's bash 3.2, no
# such socket — `sleep` does it.
# ⛔NO TRAP THAT ENDS A PROCESS RUNS INSIDE IT: an INT or TERM trap that ended
# this shell's own child while `read` waited had the shell abort (exit 134)
# with the child still running — 6 of 6, and none of 6 beside `sleep`
# (2026-12-24, bash 5.2.37). Such a trap leaves a word, and the loop acts on
# it after the nap. An EXIT trap that takes its files away is fine.
nap() {
  local nothing
  if [ -z "${NAP_FROM+set}" ]; then
    NAP_FROM=
    [ "${BASH_VERSINFO[0]}" -lt 5 ] \
      || eval 'exec {NAP_FROM}<>/dev/udp/127.0.0.1/9' 2>/dev/null || NAP_FROM=
  fi
  if [ -n "$NAP_FROM" ]; then
    # Over 128 says the time ran out; anything else, that there was no wait.
    read -r -t "$1" -u "$NAP_FROM" nothing 2>/dev/null
    [ $? -le 128 ] || return 0
  fi
  sleep "$1"
}

# a_minute_round <seconds a round takes>: whether this round of a loop is
# the first, or the first in a minute. It counts in ROUNDS, which a function
# that waits keeps its own (`local ROUNDS=`).
a_minute_round() {
  ROUNDS=$((${ROUNDS:--1} + 1))
  [ $((ROUNDS % (60 / $1))) -eq 0 ]
}

# seconds_now: the time in seconds → $NOW.
seconds_now() {
  if [ "${BASH_VERSINFO[0]}" -ge 5 ]; then printf -v NOW '%(%s)T' -1
  else NOW="$(date +%s)"; fi
}
