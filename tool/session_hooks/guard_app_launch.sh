#!/usr/bin/env bash
# PreToolUse guard (Bash and PowerShell): a session starts the app's
# Windows build only through `tool/qa/drive.ps1 launch`.
#
# 🗣️card a-measured-app-on-the-main-pc-takes-the-users-focus (관제
# 2026-12-02, 유저 「왜 앱을 백그라운드로 안띄우고 포커스 가져가는거야」 ·
# 10-31 「컴퓨터 건들거니까 마우스나 키보드 뺏지말아줘」): drive.ps1 launch
# starts the app staying behind (windows/runner/utils.h), kills it if the
# foreground moved, and watches it while it runs. Started any other way the
# app shows the way a person's start does: over the windows of whoever is
# at the machine, and activated. A rule written down is broken by the
# session that does not read it, so this refuses instead.
#
# WHAT IS REFUSED — the program a command starts (hook_reads.sh says
# where), or the word after one that starts a program (Start-Process ·
# saps · start · Invoke-Item · ii · call · cmd's /c · -FilePath):
#   the app's executable — a word ending in `anicel.exe`, or a path ending
#   in `/anicel`, in any case;
#   the QA variable that names it — $ANICEL_QA_EXE, ${ANICEL_QA_EXE},
#   $env:ANICEL_QA_EXE;
#   `flutter run` on this desktop — with no -d / --device-id, or `windows`.
# WHAT RUNS: drive.ps1 itself; the executable named as an argument (ls ·
# cp · stat · signtool · Get-Item · Stop-Process); `flutter run` on another
# device; a quoted sentence that names the executable.
#
# ⚠️This reads words, not the whole shell (guard_bare_cd.sh does that for
# `cd`): `echo Start-Process Anicel.exe` is refused too. The refusal says
# what to run instead, so the cost of that mistake is one more call.
set -u
here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
read_payload
after_command
asked=${asked,,}
# No refusal without a word that ends in anicel.exe or in /anicel, the
# variable, or `flutter run`. This checkout's own folder ends in the second,
# and `cd` to it stands in front of most commands: a place to go to starts
# nothing, so those words are taken out first.
home=${here%/tool/session_hooks}
home=${home,,}
asked=${asked//cd "$home"/cd .}
[[ $home =~ ^([a-z]):(/.*)$ ]] && home="/${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
asked=${asked//cd "$home"/cd .}
[[ $asked =~ anicel\.exe|anicel_qa_exe|[/\\]anicel([^a-z0-9_./\\-]|\\[^\\])|flutter(\.bat)?([^a-z0-9]|\\t)+run ]] || exit 0
verdict=$(awk "$READS_AWK"'
# The words of one command; a quoted stretch is one word, its quotes gone.
function words_of(s, out,   n, i, c, q, w, has) {
  n = 0; w = ""; q = ""; has = 0
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (q != "") { if (c == q) q = ""; else w = w c; continue }
    if (c == "\"" || c == "\047") { q = c; has = 1; continue }
    if (c == " " || c == "\t") {
      if (has) { out[++n] = w; w = ""; has = 0 }
      continue
    }
    w = w c; has = 1
  }
  if (has) out[++n] = w
  return n
}
# `${ANICEL_QA_EXE}` reaches here as the bare name: hook_reads.sh splits a
# command at braces.
function the_app(word,   low) {
  low = tolower(word)
  return low ~ /anicel\.exe$/ || low ~ /\/anicel$/ ||
    low ~ /^\$?(env:)?anicel_qa_exe$/
}
# Whether the command [s] starts the app. The quoted command a shell is
# handed (`powershell -Command "…"`, `bash -c "…"`, `cmd /c "…"`) is read
# as a command of its own.
function starts_the_app(s,   words, n, k, prev, word, low, starts, assigns,
                        first, device) {
  n = words_of(s, words)
  prev = ""
  for (k = 1; k <= n; k++) {
    word = words[k]
    if (word == "") continue
    low = tolower(prev)
    if (low ~ /^(-command|-c|\/c|\/\/c)$/ && word ~ /[ \t]/ &&
        starts_the_app(word)) return 1
    starts = k == 1 || low ~ /^(start-process|saps|start|invoke-item|ii|call|\/c|\/\/c|-filepath)$/
    # An assignment names the executable, it does not start it:
    # `$env:ANICEL_QA_EXE = …`, `ANICEL_QA_EXE=…` standing alone.
    assigns = word ~ /=/ || words[k + 1] ~ /^=/
    if (starts && !assigns && the_app(word)) return 1
    prev = word
  }
  first = tolower(words[1])
  sub(/^.*\//, "", first)
  if ((first == "flutter" || first == "flutter.bat") && words[2] == "run") {
    device = ""
    for (k = 3; k <= n; k++) {
      if (words[k] ~ /^(-d|--device-id)$/) device = words[k + 1]
      else if (words[k] ~ /^(-d|--device-id)=/) device = substr(words[k], index(words[k], "=") + 1)
      else if (words[k] ~ /^-d./) device = substr(words[k], 3)
    }
    if (device == "" || tolower(device) == "windows") return 1
  }
  return 0
}
function on_start(s) {
  if (starts_the_app(s)) { print "refuse"; exit }
}
BEGIN { RS = "^$" }
{ command_starts(command_text()) }' <<<"$payload")

[ "$verdict" = refuse ] || exit 0

. "$here/hook_says.sh"
say_deny '⛔ 앱의 윈도 빌드를 직접 띄우면 사람이 띄운 것처럼 뜬다 — 자리에 있는 사람의 창 위에, 활성화되어(유저 10-31 「마우스나 키보드 뺏지말아줘」 · 12-02 「왜 앱을 백그라운드로 안띄우고 포커스 가져가는거야」). 띄우는 길은 하나: ANICEL_QA_EXE 에 빌드한 exe 를 두고 `powershell -NoProfile -ExecutionPolicy Bypass -File tool/qa/drive.ps1 launch` — 맨 뒤에 활성화 없이 띄우고, 전경이 바뀌면 끄고, 사는 동안 지킨다(windows/runner/utils.h). 유저가 자리에 있을 때는 그것도 띄우지 않는다(관제 12-02).'
