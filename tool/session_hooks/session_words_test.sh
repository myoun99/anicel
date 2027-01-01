#!/usr/bin/env bash
# Exercises the three hooks that only say a word: korean_last.sh,
# after_compact.sh and promises_watched.sh. Run it by hand after changing
# one of them, or hook_reads.sh · hook_asks.sh —
#   bash tool/session_hooks/session_words_test.sh
set -u
H="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/board/.session-names" "$TMP/memory/control-tower"
: > "$TMP/memory/control-tower/promises.mjs"
printf '관제\r\n' > "$TMP/board/.session-names/tower"
printf '공통\n' > "$TMP/board/.session-names/other"
pass=0; fail=0
chk() { # name, what was said, held|quiet
  local got=quiet
  case "$2" in *'"decision":"block"'*) got=held ;; '') ;; *) got=other ;; esac
  if [ "$got" = "$3" ]; then pass=$((pass+1)); mark="ok  "; else fail=$((fail+1)); mark="FAIL"; fi
  printf '%s  %-46s got=%-5s want=%s\n' "$mark" "$1" "$got" "$3"
}
last() { # message as JSON text, active
  printf '{"session_id":"s","stop_hook_active":%s,"background_tasks":[],"last_assistant_message":"%s","x":"y"}' "${2:-false}" "$1" | bash "$H/korean_last.sh"
}
chk "English alone"                     "$(last 'All tests are green and the lane is pushed.')" held
chk "English of several lines"          "$(last 'Done.\n\nThe lane \"x\" is pushed\nand green.')" held
chk "Japanese alone is no Korean"       "$(last 'これは four words of text here 日本語')" held
chk "the second time it ends"           "$(last 'All tests are green and pushed.' true)" quiet
chk "Korean"                            "$(last '모두 초록입니다.')" quiet
chk "one Korean word among English"     "$(last 'lane.sh land x is green 끝')" quiet
chk "Korean as JSON spells it"          "$(last 'the lane is pushed \ub05d now')" quiet
chk "three words"                       "$(last 'All tests green.')" quiet
chk "nothing said"                      "$(last '')" quiet
chk "no such field"                     "$(printf '{"session_id":"s","stop_hook_active":false}' | bash "$H/korean_last.sh")" quiet

tower() { # session, tasks, active
  printf '{"session_id":"%s","stop_hook_active":%s,"background_tasks":[%s],"session_crons":[],"last_assistant_message":"node promises.mjs 를 켰다"}' "$1" "${3:-false}" "$2" \
    | bash "$H/promises_watched.sh" "$TMP/board" "$TMP/memory"
}
W='{"id":"b1","type":"shell","status":"running","command":"node /e/m/control-tower/promises.mjs"}'
chk "the tower, its watch gone"         "$(tower tower '')" held
chk "the tower, another task alone"     "$(tower tower '{"id":"b2","type":"shell","command":"sleep"}')" held
chk "the tower, its watch running"      "$(tower tower "$W")" quiet
chk "the second time it ends"           "$(tower tower '' true)" quiet
chk "another session"                   "$(tower other '')" quiet
chk "a session with no name"            "$(tower nobody '')" quiet
chk "no list of tasks"                  "$(printf '{"session_id":"tower","stop_hook_active":false}' | bash "$H/promises_watched.sh" "$TMP/board" "$TMP/memory")" quiet
chk "a machine with no such watch"      "$(printf '{"session_id":"tower","stop_hook_active":false,"background_tasks":[]}' | bash "$H/promises_watched.sh" "$TMP/board" "$TMP")" quiet

has() { # name, text, words
  case "$2" in *"$3"*) pass=$((pass+1)); printf 'ok    %s\n' "$1" ;; *) fail=$((fail+1)); printf 'FAIL  %s: %s\n' "$1" "$2" ;; esac
}
said="$(printf '{"session_id":"other","source":"compact"}' | bash "$H/after_compact.sh" "$TMP/board")"
has "after a summary: the event"        "$said" '"hookEventName":"SessionStart"'
has "after a summary: whose it is"      "$said" '담당: 공통.'
has "a session with no name is told how" "$(printf '{"session_id":"nobody"}' | bash "$H/after_compact.sh" "$TMP/board")" 'board_me'
echo
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ] && echo "All tests passed!" || echo "SOME TESTS FAILED"
exit "$fail"
