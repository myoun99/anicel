#!/usr/bin/env bash
# PreToolUse guard: a tool of this repository is not run by `dart run` —
# and no analysis starts while the machine's window is open (the second
# half, below).
#
# 관제 2026-11-07 (connection-round-checklist 22:10): the app depends on
# the GPU engine, whose build hook compiles its Rust, and `dart run` runs
# the hooks for the Dart VM — a configuration of its own, so a checkout
# that a `flutter test` already built the engine in builds it once more:
# 485 MB and a minute (measured that day in a fresh lane, beside the
# test's 485 MB and 110 s). `bash tool/run.sh <tool>` runs the tool's
# exe, and `dart tool/<tool>.dart` runs it by JIT: neither runs a hook
# (measured the same day: 2 s, nothing built). A rule written down is
# broken by the session that does not read it, so this refuses instead.
#
# 🪟AND NO ANALYSIS PAST THE OPEN WINDOW (관제 2026-12-27, card what-runs-
# outside-the-line-rests-during-a-game-too): while it is open nothing new
# starts on this machine — a measurement is under way, or the user plays a
# game the tests rest for — and the line, a cargo and a land's gates all
# wait for it by themselves (tool/measure_window.sh). A session's own
# `dart analyze` asked nobody: minutes of CPU at the class of the user's
# own programs. The line takes any command, waits the window out and runs it
# at Idle, so the refusal names that way. ⚠️Only while it is open: a short
# analysis would stand in line behind the tests for nothing on any other day.
#
# WHAT IS REFUSED: `dart run` where a command starts — after `;` `&&` `||`
# `|`, a newline or a bracket, past the words in front of it that only run
# what follows (`NAME=value` · timeout · env · nice · time · command · exec
# — hook_reads.sh, `command_starts`) — naming a file under a `tool/`
# folder, in either spelling of a path. And `dart analyze` · `flutter
# analyze` where a command starts, while the window is open.
# WHAT RUNS: `bash tool/run.sh …` and `dart tool/….dart`; `dart run` of
# anything that is not under `tool/`; `dart run` that is only a word in a
# sentence; an analysis with no window open, or handed to the line.
#
# ⚠️This reads words, not the whole shell (guard_bare_cd.sh does that for
# `cd`): a heredoc whose body has a line starting with `dart run tool/` is
# refused too. The refusal says what to run instead, so the cost of that
# mistake is one more call.
# ⛔NOT TO THE LAST QUOTE (guard_bare_cd.sh's lesson): the command is read
# up to the first quote the JSON does not escape, so the call's
# `description` after it is never read as a command.
set -u
here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
read_payload
# No refusal without the two words side by side, whatever is between them —
# and none of an analysis unless the window is open, which the shell reads
# off its file itself.
window=
if [[ ${payload,,} =~ (dart|flutter)(\.exe|\.bat)?([^a-z0-9]|\\t)+analyze ]]; then
  . "$here/../machine_folder.sh"
  . "$here/../nap.sh"
  . "$here/../measure_window.sh"
  if window_is_open; then window=open; fi
fi
[[ -n "$window" || ${payload,,} =~ dart(\.exe)?([^a-z0-9]|\\t)+run ]] || exit 0
verdict=$(awk -v window="$window" "$READS_AWK"'
function on_start(s,    w, words, first, k, word) {
  w = split(s, words, /[ \t]+/)
  if (w < 2) return
  first = words[1]
  gsub(/["'"'"']/, "", first)
  sub(/^.*\//, "", first)
  first = tolower(first)
  sub(/\.(exe|bat)$/, "", first)
  if (window != "" && (first == "dart" || first == "flutter") &&
      words[2] == "analyze") {
    print "analyze"
    exit
  }
  if (first != "dart") return
  if (words[2] != "run") return
  for (k = 3; k <= w; k++) {
    word = words[k]
    if (word ~ /^-/) continue
    gsub(/["'"'"']/, "", word)
    if (word ~ /(^|\/)tool\//) {
      print "refuse"
      exit
    }
    break
  }
}
BEGIN { RS = "^$" }
{ command_starts(command_text()) }' <<<"$payload")

[ -n "$verdict" ] || exit 0

. "$here/hook_says.sh"
if [ "$verdict" = analyze ]; then
  say_deny "⛔ 지금 이 기계에서는 새로 무거운 것을 시작하지 않는다($(window_words)) — 재는 중이거나 유저가 게임 중이다. 분석도 줄에서 기다린다: \`bash tool/run.sh test_queue <그 명령 그대로>\`. 창이 닫히면 스스로 시작하고 맨 뒤 순위로 돈다. 배경으로 띄워라."
  exit 0
fi
say_deny '⛔ `dart run tool/…` 은 이 체크아웃에 엔진 Rust 를 한 벌 더 짓는다(Dart VM 의 설정으로 — 485 MB · 1분, 2026-11-07 실측). `bash tool/run.sh <도구> <인자…>`(도구의 exe) 또는 `dart tool/<도구>.dart <인자…>`(JIT — 예: `dart tool/session_hooks/install.dart --board …`) 로 돌려라 — 둘 다 훅을 안 돌린다.'
