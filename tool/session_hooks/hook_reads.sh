#!/usr/bin/env bash
# WHAT A GUARD READS OF A CALL: its command, and where each command in it
# starts. Sourced, never run: `. "$HERE/hook_reads.sh"`.
#
# guard_dart_run.sh and guard_shared_target.sh each read both with the same
# awk, and guard_app_launch.sh (2026-12-02) would have been the third copy,
# so the reading is here once.
# guard_bare_cd.sh reads the whole shell (quotes, brackets, heredocs), and
# guard_git_add.sh reads `git` lines with sed; neither reads these.

# command_text: the payload on stdin → .tool_input.command, its JSON escapes
# undone, a `\\` as `/` so a Windows path and a bash path read the same.
# ⛔NOT TO THE LAST QUOTE (guard_bare_cd.sh's lesson): read up to the first
# quote the JSON does not escape, so the call's `description` after it is
# never read as a command. Nothing printed when there is no command.
command_text() {
  awk '
BEGIN { RS = "^$" }
{
  if (!match($0, /"command"[ \t]*:[ \t]*"/)) exit
  rest = substr($0, RSTART + RLENGTH)
  text = ""
  for (i = 1; i <= length(rest); i++) {
    c = substr(rest, i, 1)
    if (c == "\"") break
    if (c == "\\") {
      d = substr(rest, ++i, 1)
      if (d == "n") c = "\n"
      else if (d == "t") c = "\t"
      else if (d == "\\") c = "/"
      else c = d
    }
    text = text c
  }
  printf "%s", text
}'
}

# command_starts: a command's text on stdin → one line for each place a
# command starts in it — after `;` `&&` `||` `|`, a newline, a bracket or a
# backtick — past the words in front of it that only run what follows: any
# `NAME=value`, and exec · command · time · env · nice · timeout with their
# options (and the value an option takes) and timeout's duration, in any
# order and number; its blanks in front dropped. A guard reads each line's
# first word as the program.
# 🆕TIMEOUT, AND A WRAPPER'S OPTIONS (관제 2026-12-04 07:00, card
# dart-run-guard-misses-a-wrapper-word): `timeout 600 dart run
# tool/refactor/clones.dart` ran past guard_dart_run.sh — `timeout` was not
# among the words, `nice -n 19` left `-n` as the program, and a
# `NAME=value` after `env` was not skipped.
# ⚠️`env -S` is not taken to carry a value: its string is the command, and
# read as words its first word is still the program.
command_starts() {
  awk '
BEGIN {
  RS = "^$"
  takes["nice"] = " -n "
  takes["timeout"] = " -s -k "
  takes["env"] = " -u -C "
  takes["time"] = " -f -o "
  takes["exec"] = " -a "
}
# [s] without its first word and the blanks after it.
function drop(s) { sub(/^[^ \t]+[ \t]*/, "", s); return s }
{
  n = split($0, segments, /[;&|\n(){}`]/)
  for (i = 1; i <= n; i++) {
    s = segments[i]
    sub(/^[ \t]+/, "", s)
    for (;;) {
      if (s ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
        if (!sub(/^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|'"'"'[^'"'"']*'"'"'|[^ \t]*)[ \t]+/, "", s)) break
        continue
      }
      if (s !~ /^(exec|command|time|env|nice|timeout)[ \t]/) break
      wrapper = s
      sub(/[ \t].*$/, "", wrapper)
      s = drop(s)
      while (s ~ /^-/) {
        option = s
        sub(/[ \t].*$/, "", option)
        s = drop(s)
        if (index(takes[wrapper], " " option " ")) s = drop(s)
      }
      if (wrapper == "timeout" && s ~ /^[0-9.]+[smhd]?[ \t]/) s = drop(s)
    }
    if (s != "") print s
  }
}'
}
