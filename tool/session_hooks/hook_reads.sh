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
# backtick — past any `NAME=value` words in front of it and the words that
# run what follows (exec · command · time · env · nice), its blanks in
# front dropped. A guard reads each line's first word as the program.
command_starts() {
  awk '
BEGIN { RS = "^$" }
{
  n = split($0, segments, /[;&|\n(){}`]/)
  for (i = 1; i <= n; i++) {
    s = segments[i]
    sub(/^[ \t]+/, "", s)
    while (s ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
      if (!sub(/^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|'"'"'[^'"'"']*'"'"'|[^ \t]*)[ \t]+/, "", s)) break
    }
    while (s ~ /^(exec|command|time|env|nice)[ \t]/) sub(/^[a-z]+[ \t]+/, "", s)
    if (s != "") print s
  }
}'
}
