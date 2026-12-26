#!/usr/bin/env bash
# PreToolUse guard: a cargo that builds on this machine runs through
# tool/cargo_turn.sh, or not at all — in the shared target folder's turn
# when it builds there, at Idle and out of the machine's window wherever
# it builds.
#
# 관제 2026-11-06 (native-memory-safety): two cargos in that folder at once
# replace each other's builds — a land's doc-tests failed twice with
# `E0463 can't find crate for media` while another checkout built under
# them. "No cargo there while a gate runs" was written down and broken the
# same day; tool/cargo_turn.sh is the turn, and this keeps a session from
# walking past it.
#
# WHAT IS REFUSED: a cargo — by name or full path, or a variable named for
# it ("$CARGO"), past the words in front of it that only run it
# (hook_reads.sh, `drop_wrappers`: `NAME=value` · timeout · env · nice ·
# time · command · exec · unshare, and if · then · ! …) — running a
# subcommand that builds (build · check · test · run · bench · clippy · doc
# · rustc · rustdoc · fix, their one-letter forms) or empties the folder
# (clean), that builds into the engine's target in any checkout, the
# trunk's or a lane's: its target folder (--target-dir, else a
# CARGO_TARGET_DIR in front of it or exported before it) is the engine's;
# or with none, its crate (--manifest-path, else where it runs) is in the
# engine's folder, or is not read — a variable, a substitution.
# …AND A CARGO THAT BUILDS ANYWHERE ELSE (card an-engine-test-waits-30-s-
# for-the-adapters-under-load, 2026-12-27) — into a target folder of its
# own (a variable there is taken for one), in the fuzz crate, in a crate
# outside the engine: it is told `--folder <path>` of the same script.
# ↩️These ran as they were, sharing no build. But they share the machine:
# the user's 12-18 answer is that a cargo a session runs is at Idle, and at
# 05:22 on 12-27 one with a folder of its own ran at Normal on the Surface
# while an engine test beside it waited 30 s for its adapter and went red.
# WHAT RUNS: that script itself (`bash tool/cargo_turn.sh …`); a cargo in
# a WSL distribution's own tree, which Windows' classes do not reach; a
# clean of a folder of one's own; a cargo that builds nothing (metadata ·
# tree · fmt …); `cargo` that is only text — an argument, a quoted word, a
# comment, a heredoc's body.
# 🆕A LANE TOO, AND A PLACE NOT READ (관제 2026-12-14 00:21, card the-
# shared-target-guard-misses-a-cargo-run-through-a-variable-path): a lane's
# `cd $R && cargo …` built a target of its own, 3.4 GB on C:. Until then a
# lane's folder was let through as 「its own target」 — true of the builds
# it replaces (none), not of the disk: cargo_turn.sh's WHY is that one
# target per checkout does not fit on C:, so every checkout builds in the
# trunk's. And the guard read only the trunk's path written out, so a
# variable walked past it. ⚠️A variable may hold anything; what it holds is
# not read, so it is taken for the engine — the refusal says how to run a
# cargo elsewhere.
# 🆕EACH CARGO WHERE IT RUNS (관제 2026-12-16, card the-target-guard-reads-
# the-target-dir-flag, from 검증/메인PC's probes of 71abfc383): the guard
# read the CALL — the engine named anywhere in it and a building cargo
# anywhere in it refused it — so a dictionary crate's test beside a turn on
# the engine was refused, a --target-dir elsewhere was not read, a WSL
# tree of its own was refused, and one CARGO_TARGET_DIR anywhere let every
# cargo of the call through; and it read words, so `cd -- $W`, `sh -c '…
# cargo test'`, `if cargo …`, "$CARGO" and unshare walked past it. Now the
# shell's own reading (hook_reads.sh, `shell_walk`) hands each command with
# its words, and each cargo is judged where it runs: a `cd` · `pushd`
# (`Set-Location` in PowerShell) moves its scope, a `( )` keeps its own, an
# `export` (`$env:` in PowerShell) holds for the rest of its scope, and a
# `bash -c` · `sh -c` string, or what `wsl` runs, is read as a shell of its
# own. In a WSL shell, a place under /mnt/<drive> is that Windows folder —
# the trunk's crate there is the engine's — and any other is the
# distribution's own tree, which cannot reach the trunk's target.
# ⚠️What the shell would only know when it runs is not read: a cwd the call
# did not set is taken for none of the engine's (a session stands at its
# checkout's root), and a variable as said above.
set -u

here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
read_payload
case "${payload,,}" in *cargo*) ;; *) exit 0 ;; esac

verdict=$(awk "$READS_AWK"'
# Where a scope stands, the target folder it exported, and whether it is a
# WSL shell: what the scope it began in had, when it began.
function scope_of(s,    p) {
  if (s in PLACE) return
  p = s
  sub(/\.[^.]*$/, "", p)
  scope_of(p)
  PLACE[s] = PLACE[p]
  TARGET[s] = TARGET[p]
  LINUX[s] = LINUX[p]
}
# [path] with its . and .. folded away.
function folded(path,    n, parts, k, d, st, out) {
  n = split(path, parts, "/")
  d = 0
  for (k = 1; k <= n; k++) {
    if (parts[k] == "." || (parts[k] == "" && k > 1)) continue
    if (parts[k] == ".." && d > 0 && st[d] != ".." && st[d] != "" &&
        st[d] !~ /^[a-z]:$/) { d--; continue }
    st[++d] = parts[k]
  }
  out = ""
  for (k = 1; k <= d; k++) out = out (k > 1 ? "/" : "") st[k]
  return out
}
# Where [path] leads from [from]: "?" when it is not read, "linux:<path>"
# in a WSL distribution own tree, else as norm_path spells it.
function place_of(from, path, linux) {
  if (path ~ /^[$`]/) return "?"
  if (linux) {
    if (path ~ /^\/mnt\/[A-Za-z](\/|$)/) path = substr(path, 5)
    else if (path ~ /^[\/~]/) return "linux:" folded(path)
    else if (from ~ /^linux:/) return "linux:" folded(substr(from, 7) "/" path)
  }
  path = norm_path(path)
  if (path !~ /^([a-z]:|\/|~)/) {
    if (from == "?") return "?"
    if (from != "") path = from "/" path
  }
  return folded(path)
}
function in_engine(place) {
  if (place == "?") return 1
  if (place ~ /^linux:/) return 0
  return place ~ /(^|\/)gpu_engine\/rust(\/|$)/ &&
    place !~ /(^|\/)gpu_engine\/rust\/fuzz(\/|$)/
}
function is_shared(place) {
  return place !~ /^linux:/ && place ~ /(^|\/)gpu_engine\/rust\/target(\/|$)/
}
# words[from..n] as one line drop_wrappers reads, a word with a blank in
# it quoted (a NAME=value word, its value alone).
function joined(words, from, n,    k, s, w, e) {
  s = ""
  for (k = from; k <= n; k++) {
    w = words[k]
    if (w ~ /[ \t]/) {
      e = (w ~ /^[A-Za-z_][A-Za-z_0-9]*=/) ? index(w, "=") : 0
      w = substr(w, 1, e) "\047" substr(w, e + 1) "\047"
    }
    s = s (k > from ? " " : "") w
  }
  return s
}
# A string a shell of its own will read, walked once this walk is done,
# where it runs: what its scope had now, and the target in front of it.
function nest(scope, place, text, linux, target,    s) {
  s = "n" (++NESTS)
  PLACE[s] = place
  TARGET[s] = target != "" ? target : TARGET[scope]
  LINUX[s] = linux
  NEST_TEXT[NESTS] = text
}
function on_command(scope, n, words) { judge(scope, n, words, 1) }
function judge(scope, n, words, k,
    j, rest, w, prog, front, target, manifest, verb, shared, here, wrapper) {
  scope_of(scope)
  # Not time nor command: they are wrappers, read below with their options.
  # (2026-12-16, pinning the wrapper table beside 검증/메인PC: eaten here,
  # `time -p cargo test` and `command -p cargo test` ran -p.)
  while (k <= n && prefix_word(words[k]) && words[k] !~ /^(time|command)$/) k++
  if (k > n) return
  rest = drop_wrappers(joined(words, k, n))
  for (j = k; j <= n; j++) if (joined(words, j, n) == rest) break
  if (j > n) return
  front = ""
  here = PLACE[scope]
  wrapper = ""
  # The words in front: a target folder, and where a wrapper moves what it
  # runs — env -C, unshare -w. (검증/메인PC 2026-12-16: `env -C <engine>
  # cargo test`, refused before each cargo was read where it runs, went by.)
  for (; k < j; k++) {
    w = words[k]
    if (w ~ /^CARGO_TARGET_DIR=/) front = substr(w, 18)
    else if (w ~ /^(exec|command|time|env|nice|timeout|unshare)$/) wrapper = w
    else if ((wrapper == "env" && (w == "-C" || w == "--chdir")) ||
        (wrapper == "unshare" && (w == "-w" || w == "--wd"))) {
      here = place_of(here, words[k + 1], LINUX[scope])
      k++
    } else if ((wrapper == "env" && w ~ /^(-C|--chdir=)./) ||
        (wrapper == "unshare" && w ~ /^--wd=./)) {
      sub(/^(-C|--chdir=|--wd=)/, "", w)
      here = place_of(here, w, LINUX[scope])
    }
  }
  prog = tolower(words[j])
  # Before a path loses its folders: `$env:X=<path>` is one word, and the
  # folders of its value name no program. (검증/메인PC 2026-12-16: the most
  # usual PowerShell form, `$env:CARGO_TARGET_DIR=` a quoted D:\rust\t, was
  # read as a program named t, and the cargo after it refused.)
  if (prog ~ /^\$env:cargo_target_dir(=|$)/) {
    w = words[j]
    if (sub(/^[^=]*=/, "", w)) TARGET[scope] = w
    else if (words[j + 1] == "=") TARGET[scope] = words[j + 2]
    return
  }
  sub(/^.*[\/\\]/, "", prog)

  if (prog ~ /^(bash|sh|zsh|dash)(\.exe)?$/) {
    for (k = j + 1; k <= n; k++) {
      if (words[k] ~ /^-[A-Za-z]*c[A-Za-z]*$/) {
        if (k < n) nest(scope, here, words[k + 1], LINUX[scope], front)
        return
      }
      if (words[k] !~ /^-/) return
    }
    return
  }
  if (prog ~ /^wsl(\.exe)?$/) {
    nest(scope, here, "", 1, "")
    TARGET["n" NESTS] = ""
    for (k = j + 1; k <= n; k++) {
      w = words[k]
      if (w == "--" || w == "-e" || w == "--exec") { k++; break }
      if (w ~ /^(-d|--distribution|-u|--user|--shell-type)$/) { k++; continue }
      if (w == "--cd") {
        PLACE["n" NESTS] = place_of(here, words[k + 1], 1)
        k++; continue
      }
      if (w !~ /^-/) break
    }
    if (k <= n) judge("n" NESTS, n, words, k)
    return
  }
  if (prog ~ /^(cd|pushd|chdir|set-location|sl|push-location)$/) {
    w = ""
    # Its first word that is no option: the place (-- · -P · PowerShell
    # -Path go by).
    for (k = j + 1; k <= n; k++) {
      if (words[k] ~ /^-./) continue
      w = words[k]; break
    }
    if (prog ~ /push/) PUSHED[scope, ++PUSHES[scope]] = PLACE[scope]
    place = PLACE[scope]
    if (w == "") PLACE[scope] = LINUX[scope] ? "linux:~" : "~"
    else if (w == "-") PLACE[scope] = (scope in BEFORE) ? BEFORE[scope] : "?"
    else PLACE[scope] = place_of(place, w, LINUX[scope])
    BEFORE[scope] = place
    return
  }
  if (prog ~ /^(popd|pop-location)$/) {
    PLACE[scope] = PUSHES[scope] > 0 ? PUSHED[scope, PUSHES[scope]--] : ""
    return
  }
  if (prog ~ /^(export|declare|typeset)$/) {
    for (k = j + 1; k <= n; k++)
      if (words[k] ~ /^CARGO_TARGET_DIR=/) TARGET[scope] = substr(words[k], 18)
    return
  }
  if (prog == "unset") {
    for (k = j + 1; k <= n; k++)
      if (words[k] == "CARGO_TARGET_DIR") TARGET[scope] = ""
    return
  }

  if (prog != "cargo" && prog != "cargo.exe" &&
      prog !~ /^\$\{?[a-z0-9_]*cargo/) return
  verb = ""
  for (k = j + 1; k <= n; k++) {
    w = words[k]
    if (w ~ /^\+/) continue
    if (w ~ /^-/) {
      # cargo -C <dir> runs where it says, as cd would (the same 12-16).
      if (w == "-C") here = place_of(here, words[k + 1], LINUX[scope])
      if (w ~ /^(--manifest-path|--target-dir|--config|-Z|-C|--color)$/) k++
      continue
    }
    verb = w
    break
  }
  if (verb !~ /^(build|b|check|c|test|t|run|r|bench|clippy|doc|d|rustc|rustdoc|fix|clean)$/) return
  target = ""; manifest = ""
  for (k = j + 1; k <= n; k++) {
    w = words[k]
    if (w == "--") break
    if (w == "--manifest-path") manifest = words[k + 1]
    else if (w ~ /^--manifest-path=/) manifest = substr(w, 17)
    else if (w == "--target-dir") target = words[k + 1]
    else if (w ~ /^--target-dir=/) target = substr(w, 14)
  }
  if (target == "") target = front
  if (target == "") target = TARGET[scope]
  if (target != "") {
    shared = target !~ /^[$`]/ &&
      is_shared(place_of(here, target, LINUX[scope]))
  } else {
    if (manifest != "") here = place_of(here, manifest, LINUX[scope])
    shared = in_engine(here)
  }
  if (shared) REFUSE = 1
  else if (!LINUX[scope] && verb != "clean") OWN = 1
}
BEGIN { RS = "^$" }
{
  text = payload_command()
  if (NO_COMMAND) exit
  ps = $0 ~ /"tool_name"[ \t\r\n]*:[ \t\r\n]*"PowerShell"/
  PLACE["0"] = ""; TARGET["0"] = ""; LINUX["0"] = 0
  shell_walk(text, "0", ps)
  for (q = 1; q <= NESTS; q++)
    if (NEST_TEXT[q] != "") shell_walk(NEST_TEXT[q], "n" q, 0)
  if (REFUSE) print "refuse"
  else if (OWN) print "own"
}' <<<"$payload")

[ -n "$verdict" ] || exit 0

. "$here/hook_says.sh"
[ "$verdict" = refuse ] || {
  say_deny '⛔ 이 기계에서 짓는 cargo 는 어느 폴더에 짓든 tool/cargo_turn.sh 를 거친다: `bash tool/cargo_turn.sh --folder <그 target 폴더> <cargo 인자>` — 크레이트가 있는 자리에서, --target-dir · CARGO_TARGET_DIR 는 빼고(폴더 이름에 / 가 있어야 한다). 공유 폴더의 차례는 안 기다리고, Idle 로 돌며 측정 창과 시간 한도를 지킨다. 그냥 부르면 보통 순위로 돌아 옆의 시험을 굶긴다(12-27 05:22 서피스: 엔진 시험이 어댑터를 30초 기다리다 빨개졌다).'
  exit 0
}
say_deny '⛔ 트렁크의 공유 target(packages/gpu_engine/rust/target)에 짓는 cargo 는 차례를 잡고 돈다: `bash tool/cargo_turn.sh <cargo 인자>` — 트렁크든 레인이든 그 자리에서. 두 cargo 가 겹치면 서로의 빌드를 갈아 끼운다(11-06 착지 게이트의 doc-test 가 `E0463 can'"'"'t find crate for media` 로 두 번 떨어졌다). 레인도 같다 — 레인 폴더의 제 target 은 C: 에 3.4 GB 를 쌓았다(12-14). 변수로 적은 자리(cd $R · --manifest-path $M)는 읽지 못해 엔진으로 본다 — 엔진 밖이면 경로를 글자로 쓴다. 공유가 필요 없으면 `bash tool/cargo_turn.sh --folder <다른 폴더> <cargo 인자>`(예: /d/rust/target-<이름>) — 그 폴더의 차례만 잡는다.'
