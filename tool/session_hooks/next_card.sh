#!/usr/bin/env bash
# Stop hook: a session that would end its turn with nothing but tests to wait
# for, or nothing at all, is shown ONE card of its own first.
#
#   bash next_card.sh <board folder> <board address>
#
# 🗣️유저 2027-01-01, sessions-pull-their-own-next-work-Q2 「훅 넣자」. That
# sessions take their next work themselves was law since that night, in words
# alone, and the same day three of them stood 23 to 47 minutes waiting on
# tests. What is shown, and which card, is the server's (board_next_card.dart).
#
# IT SHOWS, AND DOES NOT HOLD: the turn goes on once, and a session with
# nothing to do says why and rests. ⛔Never a loop, by four things:
#  · a turn already going on for a hook (`stop_hook_active`) is left alone;
#  · a card is shown to a session once in four hours (관제 2027-01-02; once
#    for good till then, and by noon a session had nothing left to be shown:
#    `kMakingLasts` in board_next_card.dart, which the times kept here go to);
#  · a session is shown one in fifteen minutes at most (관제, the same day;
#    an hour till then: it starts to rest within minutes of starting its tests);
#  · Claude Code ends a turn its hooks carried on eight times in a row.
# `.no-next-card` in the board folder turns it off on this machine.
#
# WHAT IT WAITS FOR is read from `background_tasks`, the work in flight as
# Claude Code hands it to a Stop hook. Left alone while a helper of the
# session's own (a subagent, a workflow) is at work: what that brings back
# is the session's next work. A shell that runs is waited for, other than one
# that stands all day (its command says watch or serve); with none the
# session is at rest, and the words say so (`rest`).
# ↩️One with nothing in flight was left alone till that night (관제, for 유저's
# 「기존의 감시같은 쓸데없는거들 다 안하도록. 도구로 대체되니까」): it had ended
# because it was done, the hook took it — and twenty-eight ends passed by so
# in an evening, two of the sessions standing 26 and 41 minutes with cards
# of their own to do.
# ↩️A command had to name a test tool till later that day (관제): half of
# the runs stood behind a script the session had written itself.
#
# 🚨A QUIET END SAYS WHY, a line each in `.next-card.log` of the board
# folder (관제, the same day): two cards had been shown and the four ends
# after them, each within the hour of that day, read as a hook that did nothing.
#
# THIS RUNS AT THE END OF EVERY TURN, and starts no program until it is to
# ask. Fails OPEN everywhere, as session_letters.sh does.
set -u

MEM="${1:-}"
[ -d "$MEM" ] || exit 0
BOARD="${2:-}"
[ -n "$BOARD" ] || exit 0
[ ! -e "$MEM/.no-next-card" ] || exit 0

here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
read_payload
. "$here/hook_asks.sh"
read_session "$MEM" || exit 0
# When this hook last ran, and when it last spoke, one line each: what a
# watch from outside can read to tell a hook that is set from one that is
# not (관제 2027-01-01, 유저 「시간지나서 안하게 되지 않도록」).
kept() {
  local line ran='' said=''
  printf -v now '%(%s)T' -1
  if [ -f "$MEM/.next-card" ]; then
    while IFS= read -r line; do
      case "$line" in ran\ *) ran=$line ;; said\ *) said=$line ;; esac
    done < "$MEM/.next-card"
  fi
  printf -v "$1" '%s' "$1 $now ${name:-$sid}${2:+ $2}"
  printf '%s\n' "$ran" "$said" 2>/dev/null > "$MEM/.next-card" || true
}
kept ran
# quiet <why>: nothing is shown, and the log says why. Its later half alone
# is kept past 2,000 lines.
quiet() {
  local log="$MEM/.next-card.log" day lines
  printf -v day '%(%m-%d %H:%M:%S)T' -1
  printf '%s\t%s\t%s\n' "$day" "${name:-$sid}" "$1" 2>/dev/null >> "$log" || exit 0
  mapfile -t lines < "$log"
  [ "${#lines[@]}" -le 2000 ] || printf '%s\n' "${lines[@]:1000}" > "$log"
  exit 0
}
[[ "$payload" =~ \"stop_hook_active\"[[:space:]]*:[[:space:]]*true ]] && exit 0
# ⚠️The LAST of the name, and its quotes bare: what the session said stands in
# the payload too, and there a quote is escaped.
case "$payload" in
  *'"background_tasks"'*) ;;
  *) quiet "도는 일을 적지 않은 입력" ;;
esac
tasks="${payload##*\"background_tasks\"}"
tasks="${tasks%%\"session_crons\"*}"
tasks="${tasks%%\"last_assistant_message\"*}"
[[ "$tasks" =~ \"type\"[[:space:]]*:[[:space:]]*\"(subagent|workflow|teammate) ]] && quiet "도움꾼이 일하는 중"
# A task at a time: from one type's name to the next.
at_rest=1 left="$tasks"
while [[ "$left" == *'"type"'* ]]; do
  left="${left#*\"type\"}"
  one="${left%%\"type\"*}"
  [[ "$one" =~ ^[[:space:]]*:[[:space:]]*\"shell\" ]] || continue
  [[ "$one" =~ ([Ww]atch|[Ss]erve) ]] || at_rest=
done

[ -n "$name" ] || quiet "등록하지 않은 세션"

# The time it was last shown one, and the cards shown, a line each: the id
# and when. One with no time is from before that was kept, and long ago.
SHOWN="$MEM/.session-names/.next-card.$sid"
printf -v now '%(%s)T' -1
last=0 ids=''
if [ -f "$SHOWN" ]; then
  {
    IFS= read -r last
    while IFS=' ' read -r id at; do
      # Of a day ago it is nobody's any more.
      [[ "$at" =~ ^[0-9]+$ ]] && [ $((now - at)) -lt 86400 ] && ids+="$id@$at,"
    done
  } < "$SHOWN"
  [[ "$last" =~ ^[0-9]+$ ]] || last=0
fi
[ $((now - last)) -ge 900 ] || quiet "15분 안에 보였음 ($(((now - last) / 60))분 전)"

# Asked once more where no answer came: the board answers in a moment, save
# on a machine so full that five seconds are not enough — and a session then
# rested for eleven minutes beside a card (관제 2027-01-01, 18:49).
next_card() { ask_board "$MEM" GET "${BOARD%/}/next-card" "to=$name" "shown=$ids" \
  "rest=$at_rest"; }
text=$(next_card) || text=$(next_card) || quiet "보드가 안 닿음"
card="${text%%$'\n'*}"
[ -n "$card" ] && [ "$card" != "$text" ] || quiet "보일 카드가 없음"
# Kept before it is said: one that cannot be kept would be shown every turn.
# The line names every card the words do, a comma between them.
ids+="${card//,/@$now,}@$now,"
ids="${ids//@/ }"
{ printf '%s\n' "$now"; printf '%s' "${ids//,/$'\n'}"; } \
  2>/dev/null > "$SHOWN" || exit 0

kept said "$card"

. "$here/hook_says.sh"
say_block "${text#*$'\n'}"
