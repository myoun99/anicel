#!/usr/bin/env bash
# WHAT A GUARD READS OF A CALL: its command, and where each command in it
# starts. Sourced, never run: `. "$HERE/hook_reads.sh"`.
#
# guard_dart_run.sh and guard_shared_target.sh each read both with the same
# awk, and guard_app_launch.sh (2026-12-02) would have been the third copy,
# so the reading is here once.
# 🆕THE SHELL'S OWN READING, ONCE (2026-12-16, card the-target-guard-reads-
# the-target-dir-flag): guard_bare_cd.sh walked the shell by its quoting,
# nesting and heredoc rules; guard_shared_target.sh now asks where each
# cargo runs, which is the same walk. It moved here (READS_AWK below), and
# the words in front of a program that only run it went into one function
# both readings call.
#
# 🚨A GUARD STARTS NO PROGRAM TO SAY YES (관제 2026-12-24, card fewer-
# programs-start-while-a-game-is-up). Five guards run in front of every
# command of every session, and one ordinary command had them start sixty
# programs: on Windows each `$( )` and each side of a pipe is a bash.exe of
# its own, beside the cat, dirname and awk they were for. While a game runs,
# its anti-cheat driver counts every handle of the machine as each program
# starts, and on 2026-12-24 at 21:25 it did so inside four new bash.exe as
# Windows checked its own kernel: the two held each other's lock and the
# machine stood still (card the-main-pc-froze-in-a-game-at-21-25-while-our-
# tests-ran). ⇒ The shell reads the payload itself (read_payload) and asks
# what a refusal cannot be without; only a command that has it is handed to
# awk — one awk, fed by `<<<`. ⛔No `$( )` and no pipe on the way to yes:
# test/tool/a_guard_starts_no_program_to_say_yes_test.dart reads for them.

# read_payload: the hook's payload on stdin → $payload. In blocks: `read`
# up to a delimiter takes a pipe one byte at a time.
read_payload() {
  local part
  payload=
  while IFS= read -r -N 65536 part || [ -n "$part" ]; do payload+=$part; done
}

# after_command: $payload from its command on → $asked. What stands before
# it is the session's own (its folder is this checkout), and what stands
# after it (`description`) is left on: too much is only one more awk.
after_command() { asked=${payload#*\"command\"}; }

# READS_AWK: awk functions for a guard's own awk program —
# `awk "$READS_AWK"'<its program>'`:
#  · drop_wrappers(s): s past the words in front of a command that only run
#    what follows: any `NAME=value`, and exec · command · time · env · nice ·
#    timeout · unshare with their options (and the value an option takes) and
#    timeout's duration, in any order and number; its blanks in front dropped.
#    ⚠️`env -S` is not taken to carry a value: its string is the command, and
#    read as words its first word is still the program;
#  · payload_command(): $0, a hook's payload, → .tool_input.command with its
#    JSON escapes undone and nothing else — a backslash stays one, for the
#    shell to read; NO_COMMAND set when the payload has none;
#  · shell_walk(text, base, ps): calls the program's own
#    on_command(scope, n, words) for each simple command in text, in order:
#    words[1..n] as the shell hands them on (quotes off, escapes undone, a
#    redirection and its target left out, nothing of a comment or a
#    heredoc's body), scope `base` with one `.<k>` more for each `( )`,
#    `$( )` or backticks the command sits in. ps reads PowerShell's
#    quoting instead: a backslash is a letter, a backtick escapes, and a
#    bracket opens no scope. ⚠️It runs one walk at a time: a string found
#    in a walk (bash -c '…') is walked after that walk returns.
#    As on_command is called, SW_AFTER is what ended the command: `|`
#    `||` `&&` `&` `;`, a newline, `)`, or nothing at the text's end;
#    and once the walk is over SW_PIPED[scope] is set for each `( )` whose
#    words go into a pipe. A program that sets SW_LITERAL has each `$` the
#    shell would not read (in single quotes, or behind a backslash) given
#    to it as that, to tell `'$d'` from "$d";
#  · command_text(): $0, a hook's payload, → its command as payload_command
#    gives it, but a `\\` as `/`, so a Windows path and a bash path read the
#    same — for a guard that reads words, not the shell;
#  · command_starts(text): calls the program's own on_start(s) for each place
#    a command starts in text — after `;` `&&` `||` `|`, a newline, a
#    bracket or a backtick — past the words in front of it that only run what
#    follows (drop_wrappers). A guard reads the first word as the program;
#  · prefix_word(word): a word in front of a command that leaves the next
#    word the command (if · then · do · { · ! · time · builtin · command …);
#  · norm_path(path): a path as the shell on either side spells it, read
#    the same — lower case, `\` as `/`, one `/` at a time, no `/` at the
#    end, `/c/…` as `c:/…`.
IFS= read -r -d '' READS_AWK <<'AWK'
BEGIN {
  # The long names too: `env --chdir <dir>` read as an option alone made
  # <dir> the program (2026-12-16, beside 검증/메인PC's `env -C`).
  WRAPPER_TAKES["nice"] = " -n --adjustment "
  WRAPPER_TAKES["timeout"] = " -s -k --signal --kill-after "
  WRAPPER_TAKES["env"] = " -u -C --unset --chdir "
  WRAPPER_TAKES["time"] = " -f -o --format --output "
  WRAPPER_TAKES["exec"] = " -a "
  WRAPPER_TAKES["unshare"] = " -S -G -R -w --setuid --setgid --root --wd "
}
# [s] without its first word and the blanks after it.
function drop_word(s) { sub(/^[^ \t]+[ \t]*/, "", s); return s }
function drop_wrappers(s,    wrapper, option) {
  sub(/^[ \t]+/, "", s)
  for (;;) {
    if (s ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
      if (!sub(/^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|'[^']*'|[^ \t]*)[ \t]+/, "", s)) break
      continue
    }
    if (s !~ /^(exec|command|time|env|nice|timeout|unshare)[ \t]/) break
    wrapper = s
    sub(/[ \t].*$/, "", wrapper)
    s = drop_word(s)
    while (s ~ /^-/) {
      option = s
      sub(/[ \t].*$/, "", option)
      s = drop_word(s)
      if (index(WRAPPER_TAKES[wrapper], " " option " ")) s = drop_word(s)
    }
    if (wrapper == "timeout" && s ~ /^[0-9.]+[smhd]?[ \t]/) s = drop_word(s)
  }
  return s
}

function prefix_word(word) {
  return word == "if" || word == "then" || word == "elif" ||
    word == "else" || word == "do" || word == "while" || word == "until" ||
    word == "!" || word == "{" || word == "time" || word == "builtin" ||
    word == "command"
}

function norm_path(path) {
  path = tolower(path)
  gsub(/\\/, "/", path)
  gsub(/\/\/+/, "/", path)
  sub(/\/+$/, "", path)
  if (path ~ /^\/[a-z](\/|$)/) path = substr(path, 2, 1) ":" substr(path, 3)
  return path
}

function payload_command(    n, i, c, d, text) {
  NO_COMMAND = !match($0, /"command"[ \t\r\n]*:[ \t\r\n]*"/)
  if (NO_COMMAND) return ""
  n = length($0)
  text = ""
  for (i = RSTART + RLENGTH; i <= n; i++) {
    c = substr($0, i, 1)
    if (c == "\"") break
    if (c == "\\" && i < n) {
      d = substr($0, ++i, 1)
      if (d == "n") c = "\n"
      else if (d == "t") c = "\t"
      else if (d == "r") continue
      else if (d == "u") { c = "?"; i += 4 }
      else c = d
    }
    text = text c
  }
  return text
}

function command_text(    rest, text, i, c, d) {
  if (!match($0, /"command"[ \t]*:[ \t]*"/)) return ""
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
  return text
}
function command_starts(text,    n, i, s, segments) {
  n = split(text, segments, /[;&|\n(){}`]/)
  for (i = 1; i <= n; i++) {
    s = drop_wrappers(segments[i])
    if (s != "") on_start(s)
  }
}

# A word ended: it is one of the command's, unless it is where a
# redirection goes.
function sw_end_word() {
  if (!sw_has) return
  if (sw_skip) sw_skip = 0
  else sw_words[++sw_n] = sw_w
  sw_w = ""
  sw_has = 0
}
function sw_end_command(after) {
  SW_AFTER = after
  sw_end_word()
  if (sw_n > 0) on_command(sw_scope, sw_n, sw_words)
  sw_n = 0
  sw_skip = 0
}
# Into a substitution (its word goes on after it) or a subshell (a command
# of its own): what the level outside was reading is kept to come back to.
function sw_open(kind,    k) {
  sw_kind[++sw_sp] = kind
  sw_saved_w[sw_sp] = sw_w
  sw_saved_has[sw_sp] = sw_has
  sw_saved_n[sw_sp] = sw_n
  for (k = 1; k <= sw_n; k++) sw_saved[sw_sp, k] = sw_words[k]
  sw_saved_scope[sw_sp] = sw_scope
  if (!sw_ps) sw_scope = sw_scope "." (++sw_count)
  sw_w = ""
  sw_has = 0
  sw_n = 0
}
# Out of it. A substitution leaves a `$` in its word: what it printed is
# not read.
function sw_close(    k) {
  sw_end_command(")")
  sw_closed = sw_kind[sw_sp] == "subshell" && !sw_ps ? sw_scope : ""
  sw_n = sw_saved_n[sw_sp]
  for (k = 1; k <= sw_n; k++) sw_words[k] = sw_saved[sw_sp, k]
  sw_scope = sw_saved_scope[sw_sp]
  if (sw_kind[sw_sp] == "substitution") {
    sw_w = sw_saved_w[sw_sp] "$"
    sw_has = 1
  }
  sw_sp--
}
# What the shell hands on of a character it does not read.
function sw_plain(c) { return c == "$" && SW_LITERAL != "" ? SW_LITERAL : c }
function shell_walk(text, base, ps,    m, i, c, d, h, line, delim, after) {
  delete sw_ch
  delete SW_PIPED
  sw_closed = ""
  m = split(text, sw_ch, "")
  sw_scope = base; sw_ps = ps; sw_sp = 0; sw_w = ""; sw_has = 0; sw_n = 0
  sw_skip = 0; sw_pending = 0; sw_tick = 0
  i = 1
  while (i <= m) {
    c = sw_ch[i]
    if (c == "\047") {
      for (i++; i <= m && sw_ch[i] != "\047"; i++) sw_w = sw_w sw_plain(sw_ch[i])
      sw_has = 1; i++; continue
    }
    # In double quotes bash takes a backslash only in front of $ ` " \ or
    # a line break; PowerShell takes a backtick in front of anything.
    if (c == "\"") {
      for (i++; i <= m && sw_ch[i] != "\""; i++) {
        d = sw_ch[i]
        if (ps && d == "`" && i < m) d = sw_ch[++i]
        else if (!ps && d == "\\" && i < m && index("$`\"\\\n", sw_ch[i + 1])) {
          d = sw_ch[++i]
          if (d == "\n") continue
          d = sw_plain(d)
        }
        sw_w = sw_w d
      }
      sw_has = 1; i++; continue
    }
    if (c == (ps ? "`" : "\\")) {
      if (sw_ch[i + 1] != "\n") { sw_w = sw_w sw_plain(sw_ch[i + 1]); sw_has = 1 }
      i += 2; continue  # a line break escaped: the line goes on
    }
    if (c == "#" && !sw_has) {
      while (i <= m && sw_ch[i] != "\n") i++
      continue
    }
    if (c == "$" && sw_ch[i + 1] == "(") {
      sw_open("substitution"); i += 2; continue
    }
    if (c == "`") {
      if (sw_tick) { sw_close(); sw_tick = 0 }
      else { sw_open("substitution"); sw_tick = 1 }
      i++; continue
    }
    if (c == "(") {
      sw_end_word(); sw_open("subshell"); i++; continue
    }
    if (c == ")") {
      if (sw_sp > 0) sw_close()
      else sw_end_command(")")  # a case pattern: its body starts here
      i++; continue
    }
    if (c == "<" && sw_ch[i + 1] == "<" && sw_ch[i + 2] != "<") {
      sw_end_word()
      i += 2
      if (sw_ch[i] == "-") { sw_strip[sw_pending + 1] = 1; i++ }
      else sw_strip[sw_pending + 1] = 0
      while (sw_ch[i] == " " || sw_ch[i] == "\t") i++
      delim = ""
      while (i <= m && sw_ch[i] !~ /[ \t\n;&|<>()]/) {
        if (sw_ch[i] != "\047" && sw_ch[i] != "\"" && sw_ch[i] != "\\") delim = delim sw_ch[i]
        i++
      }
      if (delim != "") sw_heredoc[++sw_pending] = delim
      continue
    }
    if (c == "<" || c == ">") {
      if (c == ">" && sw_ch[i + 1] == "&") i++
      if (sw_w ~ /^[0-9]+$/) { sw_w = ""; sw_has = 0 }  # the fd it redirects
      sw_end_word()
      sw_skip = 1
      i++; continue
    }
    if (c == "&" && sw_ch[i + 1] == ">") {
      sw_end_word(); sw_skip = 1; i += 2; continue
    }
    if (c == ";" || c == "&" || c == "|" || c == "\n") {
      after = c
      if ((c == "&" || c == "|") && sw_ch[i + 1] == c) after = c c
      sw_end_word()
      if (after == "|" && sw_n == 0 && sw_closed != "") SW_PIPED[sw_closed] = 1
      sw_closed = ""
      sw_end_command(after)
      if (length(after) == 2) i++
      if (c == "\n" && sw_pending > 0) {
        # The heredocs this line opened: their bodies are text.
        for (h = 1; h <= sw_pending; h++) {
          for (;;) {
            i++
            line = ""
            while (i <= m && sw_ch[i] != "\n") line = line sw_ch[i++]
            if (sw_strip[h]) sub(/^\t+/, "", line)
            if (line == sw_heredoc[h] || i > m) break
          }
        }
        sw_pending = 0
      }
      i++; continue
    }
    if (c == " " || c == "\t") { sw_end_word(); i++; continue }
    sw_w = sw_w c; sw_has = 1; i++
  }
  sw_end_command("")
}
AWK

# 🆕TIMEOUT, AND A WRAPPER'S OPTIONS (관제 2026-12-04 07:00, card
# dart-run-guard-misses-a-wrapper-word): `timeout 600 dart run
# tool/refactor/clones.dart` ran past guard_dart_run.sh — `timeout` was not
# among the words, `nice -n 19` left `-n` as the program, and a
# `NAME=value` after `env` was not skipped.
# 🆕And unshare (2026-12-16, card the-target-guard-reads-the-target-dir-
# flag): the brush session's `unshare -n cargo …` read `unshare` as the
# program.
# ⛔NOT TO THE LAST QUOTE (guard_bare_cd.sh's lesson): a command is read up to
# the first quote the JSON does not escape, so the call's `description` after
# it is never read as a command.
