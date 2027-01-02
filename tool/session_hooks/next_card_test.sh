#!/usr/bin/env bash
# Test for next_card.sh — run by hand; the suite spawns no process.
#
# It hands the hook a throwaway board folder and a stand-in for curl that
# notes how it was called and answers from a file, so nothing here reaches a
# board. Which card the server picks is a_waiting_session_sees_one_card_test.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/next_card.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/next-card-test.XXXXXX")" || exit 2
trap 'rm -rf "$TMP"' EXIT
MEM="$TMP/board"; STUB="$TMP/stub"
mkdir -p "$MEM/.session-names" "$STUB/bin"
export STUB
cat > "$STUB/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB/argv"
cat > "$STUB/stdin"
[ -f "$STUB/once" ] && { rm -f "$STUB/once"; exit 28; }
[ -f "$STUB/exit" ] && exit "$(cat "$STUB/exit")"
cat "$STUB/answer" 2>/dev/null
exit 0
CURL
chmod +x "$STUB/bin/curl" 2>/dev/null

pass=0; fail=0
chk() {  # chk <what> <got> <want>
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); printf 'ok    %s\n' "$1"
  else fail=$((fail + 1)); printf 'FAIL  %s\n  got:  %s\n  want: %s\n' "$1" "$2" "$3"; fi
}
shell() {  # shell <command>: one shell task in flight, as Claude Code lists it
  printf '{"id":"b1","type":"shell","status":"running","description":"돌리기","command":"%s"}' "$1"
}
RUN="$(shell 'bash tool/run.sh affected_tests --few 30')"
# hook <session id> <tasks> [<stop_hook_active>] [<last words>]
hook() {
  printf '{"session_id":"%s","hook_event_name":"Stop","stop_hook_active":%s,"last_assistant_message":"%s","background_tasks":[%s],"session_crons":[]}' \
    "$1" "${3:-false}" "${4:-끝}" "$2" \
    | PATH="$STUB/bin:$PATH" bash "$HOOK" "$MEM" "http://board.test:4321/"
}
calls() { if [ -f "$STUB/argv" ]; then wc -l < "$STUB/argv" | tr -d ' '; else echo 0; fi; }
why() { tail -n 1 "$MEM/.next-card.log" 2>/dev/null | cut -f 2-; }
fresh() { rm -f "$MEM/.next-card.log" "$STUB/argv" "$STUB/stdin" "$STUB/exit" "$MEM/.session-names/.next-card."*; }
quiet() {  # quiet <what> <the hook's words…>: nothing said, and nobody asked
  local what=$1; shift
  fresh
  chk "조용하다: $what" "$(hook "$@")$(calls)" 0
}

printf '보드/통합\r\n' > "$MEM/.session-names/s"
printf 'made-up-secret\n' > "$MEM/.board-token"
printf 'card-a\n🧭 카드 하나:\n  「"가" 카드」' > "$STUB/answer"

# --- shown, where tests are all that is waited for --------------------------
fresh
out="$(hook s "$RUN")"
chk "시험을 기다리면 막음 한 줄, 첫 줄(id)은 빼고"        "$out" '{"decision":"block","reason":"🧭 카드 하나:\n  「\"가\" 카드」"}'
chk "보드에 한 번 물었다"                                 "$(calls)" 1
chk "제 담당의 이름으로 묻는다"                           "$(grep -c '^data-urlencode = "to=보드/통합"$' "$STUB/stdin")" 1
chk "읽는 길이다"                                         "$(grep -c -x -e 'request = "GET"' -e 'url = "http://board.test:4321/next-card"' "$STUB/stdin")" 2
chk "🚨명령줄에는 옵션뿐이다"                             "$(cat "$STUB/argv")" "-s -f -m 5 -K -"
chk "보인 때와 카드를 남긴다"                             "$(sed -n 2p "$MEM/.session-names/.next-card.s" | sed 's/ [0-9][0-9]*$/ T/')" "card-a T"
chk "15분 안에는 다시 묻지 않는다"                     "$(hook s "$RUN")$(calls)" 1
long=$(($(date +%s) - 901))
printf '%s\ncard-of-before\ncard-y %s\ncard-0 %s\ncard-a %s\n' "$long" "$((long - 90000))" "$long" "$long" \
  > "$MEM/.session-names/.next-card.s"
printf 'card-b,card-c\n둘째' > "$STUB/answer"
chk "15분이 지나면 다음 것을 보인다"                   "$(hook s "$RUN")" '{"decision":"block","reason":"둘째"}'
chk "앞에 보인 것을 그때와 함께 대고 묻는다 — 때 없는 것과 하루 지난 것은 빼고" \
  "$(grep -c "^data-urlencode = \"shown=card-0@$long,card-a@$long,\"\$" "$STUB/stdin")" 1
chk "🚨보인 것이 그때와 함께 쌓인다: 첫 줄이 든 카드 모두" \
  "$(tail -n +2 "$MEM/.session-names/.next-card.s" | sed "s/ $long\$/ L/; s/ [0-9][0-9]*$/ T/" | tr '\n' ',')" "card-0 L,card-a L,card-b T,card-c T,"
for run in 'bash mine/go_bank.sh' 'until grep -q exit run.log; do sleep 15; done' \
  'bash tool/run.sh test_queue timeout 900 flutter test a_test.dart' \
  'bash tool/lane.sh crate x' 'bash tool/run.sh named_mutants s.json' \
  'bash tool/cargo_turn.sh test' 'bash tool/run.sh master_check'; do
  fresh
  chk "기다리는 일이다: $run" "$(hook s "$(shell "$run")" | grep -c '"block"')" 1
done
fresh
chk "칸 사이가 떨어져 있어도 읽는다"                      "$(hook s "${RUN//\":\"/\": \"}" | grep -c '"block"')" 1

# --- and where nothing is waited for -----------------------------------------
rested() { grep -c '^data-urlencode = "rest=1"$' "$STUB/stdin"; }
fresh
chk "🚨도는 일이 없으면 보이고, 쉰다고 대고 묻는다"        "$(hook s "" | grep -c '"block"') $(rested)" "1 1"
chk "그때도 15분 안에는 다시 묻지 않는다"                 "$(hook s "")$(calls)" 1
fresh
chk "늘 도는 것뿐이어도 그렇다"                           "$(hook s "$(shell 'node serve_site.mjs'),$(shell 'bash user_item_watch.sh')" | grep -c '"block"') $(rested)" "1 1"
fresh
chk "시험을 기다리면 쉰다고 대지 않는다"                  "$(hook s "$RUN" | grep -c '"block"') $(rested)" "1 0"
fresh
chk "🚨시험이 제 끝말에만 있으면 쉬는 것이다"             "$(hook s "" false 'affected_tests 를 걸었습니다 \"background_tasks\":[flutter test]' | grep -c '"block"') $(rested)" "1 1"
fresh
chk "🚨끝말이 도는 일의 뒤에 와도 끝말이다"               "$(printf '{"session_id":"s","stop_hook_active":false,"background_tasks":[],"last_assistant_message":"flutter test 를 봤습니다"}' | PATH="$STUB/bin:$PATH" bash "$HOOK" "$MEM" "http://board.test:4321" | grep -c '"block"') $(rested)" "1 1"

# --- left alone --------------------------------------------------------------
quiet "🚨훅이 이미 이어 준 턴"                            s "$RUN" true
chk "늘 도는 것 곁에 시험이 돌면 보인다"                  "$(hook s "$(shell 'bash user_item_watch.sh'),$RUN" | grep -c '"block"')" 1
hook s "$RUN" > /dev/null
chk "15분 안이라 조용했다고 남긴다"                    "$(why)" $'보드/통합\t15분 안에 보였음 (0분 전)'
quiet "보조 에이전트가 함께 돈다"                         s "$RUN,{\"id\":\"a1\",\"type\":\"subagent\",\"status\":\"running\",\"description\":\"x\"}"
chk "도움꾼이라고 남긴다"                                 "$(why)" $'보드/통합\t도움꾼이 일하는 중'
quiet "등록하지 않은 세션"                                nobody "$RUN"
: > "$MEM/.no-next-card"
quiet "🚨.no-next-card 가 있다"                           s "$RUN"
rm -f "$MEM/.no-next-card"
fresh
chk "조용하다: 도는 일을 모르는 입력"                     "$(printf '{"session_id":"s","stop_hook_active":false}' | PATH="$STUB/bin:$PATH" bash "$HOOK" "$MEM" "http://board.test:4321")$(calls)" 0

# --- asked, and nothing to show: silent, and nothing kept -------------------
: > "$STUB/answer"; fresh
chk "보일 카드가 없으면 조용하다"                         "$(hook s "$RUN")$(calls)" 1
chk "없었다고 남긴다"                                     "$(why)" $'보드/통합\t보일 카드가 없음'
chk "보인 것으로는 적지 않는다"                       "$(ls -A "$MEM/.session-names" | grep -c next-card)" 0
printf 'card-c\n셋째' > "$STUB/answer"; echo 22 > "$STUB/exit"
chk "🚨보드가 안 닿거나 길을 모르면 조용하다"             "$(hook s "$RUN")" ""
chk "안 닿았다고 남긴다"                                  "$(why)" $'보드/통합\t보드가 안 닿음'
rm -f "$STUB/exit"; : > "$STUB/once"; fresh
chk "🚨한 번 안 닿으면 한 번 더 묻고 보인다"              "$(hook s "$RUN" | grep -c '셋째')$(calls)" 12
for i in $(seq 1 2000); do echo "$i"; done > "$MEM/.next-card.log"
hook s "$RUN" > /dev/null
chk "🚨기록은 2,000줄을 넘으면 뒤의 반만 남는다"          "$(wc -l < "$MEM/.next-card.log" | tr -d ' ')" 1001
rm -f "$STUB/exit"
printf '오류 한 줄' > "$STUB/answer"; fresh
chk "카드의 꼴이 아닌 답이면 조용하다"                    "$(hook s "$RUN")" ""
chk "보드 폴더가 없으면 조용하다"                         "$(hook s "$RUN" | wc -c | tr -d ' ')$(printf '{}' | bash "$HOOK" "$TMP/none" x)" 0

echo
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ] && echo "All tests passed!" || echo "SOME TESTS FAILED"
exit "$fail"
