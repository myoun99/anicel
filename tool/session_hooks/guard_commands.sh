#!/usr/bin/env bash
# PreToolUse guard: what never runs as a command here — one reading of the
# shell, and a table of laws.
#
# 🗣️유저 2027-01-01: 「훅 넣자. 그거말고도 말로만 메모리에 있던거 다른 좋은거
# 최대한 도구활용하는거라던가 … 지금 낡은 훅이나 도구있을텐데 그런거 싹
# 확인하고 정리하는것도 하고싶어」 (card rules-kept-by-tools-and-old-hooks-
# put-away). Each law here had been written down, and broken with the words
# in front of whoever broke it.
#
# ONE GUARD, NOT ONE A LAW: three stood in front of a Bash command, each a
# bash and an awk of its own, and none of them in front of PowerShell's.
# ↩️guard_git_add.sh · guard_bare_cd.sh · guard_dart_run.sh are this file
# now, and their cases are in guard_commands_test.sh.
#
# THE LAWS, each by the key its words stand under at the end:
#   add      `git add` of everything. 2026-08-23, two zero-byte files with
#            typo names, `downs=2` and `seen=6783`, went into a PUBLIC
#            repository (c72e6d01, #1186).
#   cd       a `cd` in the session's own shell. It outlives the call and
#            takes the SESSION with it: twenty-one times from 2026-10-14 to
#            10-16 (card a-bare-cd-into-a-lane-is-refused). In `( )` and
#            `$( )` it runs, and back to the main checkout it runs.
#   run      `dart run tool/…`: it builds the engine's Rust once more, for
#            the Dart VM — 485 MB and a minute (관제 2026-11-07).
#   analysis an analysis outside the machine's line (관제 2027-01-01: three
#            `dart analyze`s ran there over a land, at a priority above
#            its own, where nobody counted them). In the line it is one at
#            a time, and waits out the machine's window. ↩️Until then only
#            an open window refused it (관제 2026-12-27).
#   format   `dart format` that writes: a diff nobody can read.
#   chars    `<` `>` `|` `&` or a newline inside what `dart` or `flutter` is
#            handed: both are .bat here, and cmd reads those itself.
#   line     `flutter test` outside the machine's line, where nobody counts
#            it. whole: with no file named, which is every test there is.
#   verdict  a gate's exit value lost: the gate is piped with no `pipefail`,
#            or an `echo` ends the command after it. Red has been read as
#            green so, more than once.
#   sed      `sed -i` at a line held in a variable: empty, it edits every
#            line of the file.
#   encoding `perl -i`, and PowerShell's Set-Content · Add-Content ·
#            Out-File, on a source: what is Korean in it breaks.
#   remove   a folder removed whole by a name this command did not give a
#            value: empty or another's, it is somebody else's folder. On
#            2027-01-01 a script's `rm -rf "$LOCALAPPDATA"` outlived the line
#            that had made it a folder of its own, and took seven minutes of
#            the user's AppData (관제 that evening). What `mktemp` just made
#            runs.
#   stash    `git stash`: one pile for every worktree of the repository.
#   hollow   `git -C` at a lane's folder that has no .git left: git goes up
#            and works on the main checkout instead.
#   fetch    `cargo tree` · `cargo metadata` · sdkmanager: they download.
#   ask      AskUserQuestion: it stands the session still till somebody
#            comes to look.
#
# THIS READS THE SHELL, NOT THE WORDS (hook_reads.sh's shell_walk): a law's
# words in quotes, in a comment or in a heredoc's body are text, and run.
# Three versions of the `git add` guard learned it: one refused the command
# that would have mended it, one stopped refusing anything at all.
# ⚠️What it cannot see: a command held in a variable or in a script's file,
# or handed to wsl or ssh. It is there for a slip, not against a will.
#
# 🚨IT STARTS NO PROGRAM TO SAY YES (hook_reads.sh says why): the shell asks
# first for what no refusal can be without.
set -u

here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
root=${here%/tool/session_hooks}
if [[ $here != */tool/session_hooks || ! $root =~ ^(/|[A-Za-z]:/) || $root == */..* ]]
then root="$(cd "$here/../.." && pwd)"
elif [[ $root =~ ^([A-Za-z]):(/.*)$ ]]
then root="/${BASH_REMATCH[1],,}${BASH_REMATCH[2]}"; fi

read_payload
tool=
if [[ $payload =~ \"tool_name\"[[:space:]]*:[[:space:]]*\"([A-Za-z]+)\" ]]
then tool=${BASH_REMATCH[1]}; fi
after_command
# The way back to the root stands in front of most commands, and is none.
for ends in ';' ' ;' '&&' ' &&' '\n' '"'; do
  asked=${asked//cd "$root$ends"/"$ends"}
done
asked=${asked,,}
# A word begins after what is no letter, or after the JSON's own `\n`; a
# blank may have the quote of the word before it in front.
begins='(\\[nrt]|[^a-z0-9_.-])'
ends='([^a-z0-9_]|$)'
blank='([\"'\'']*[[:space:]]|\\[nt])'
words="$begins(cd|chdir|sl|set-location|stash|perl|set-content|add-content|out-file)$ends"
words+="|add$blank+(-a|--all|\\.)|$begins(dart|flutter)(\\.bat|\\.exe)?$blank"
words+="|affected_tests|test_queue|master_check|lane\\.sh|sdkmanager"
words+="|(cargo|cargo_turn).*$blank(tree|metadata)$ends|${begins}sed$blank"
words+="|${begins}(rm|rmdir|remove-item|ri|rd|del|erase)$blank.*[\$]"
# The lanes it names whose folder is there and whose .git is not.
hollow=
rest=$asked
while [[ $rest =~ \.claude[/\\]+worktrees[/\\]+([a-z0-9._-]+) ]]; do
  rest=${rest#*"${BASH_REMATCH[0]}"}
  lane=$root/.claude/worktrees/${BASH_REMATCH[1]}
  if [ -d "$lane" ] && [ ! -e "$lane/.git" ]; then hollow+=" ${BASH_REMATCH[1]}"; fi
done
[[ "$tool" == AskUserQuestion || -n "$hollow" || $asked =~ $words ]] || exit 0

powershell=
[ "$tool" != PowerShell ] || powershell=1
found=ask
[ "$tool" = AskUserQuestion ] || found=$(awk -v root="$root" \
  -v hollow="$hollow " -v ps="$powershell" "$READS_AWK"'
function refuse(key, detail) {
  if (!(key in said)) print key "\t" detail
  said[key] = 1
}
# A program by its name: no folder, no .exe or .bat, in small letters.
function name_of(word) {
  gsub(/\\/, "/", word)
  sub(/^.*\//, "", word)
  word = tolower(word)
  sub(/\.(exe|bat|cmd)$/, "", word)
  return word
}
# [word] with the variables this command set itself put in it.
function known(word,    name, out) {
  out = ""
  while (match(word, /\$(\{[A-Za-z_][A-Za-z_0-9]*\}|[A-Za-z_][A-Za-z_0-9]*)/)) {
    name = substr(word, RSTART + 1, RLENGTH - 1)
    gsub(/[{}]/, "", name)
    out = out substr(word, 1, RSTART - 1) \
      (name in variable ? variable[name] : substr(word, RSTART, RLENGTH))
    word = substr(word, RSTART + RLENGTH)
  }
  return out word
}
# What a variable is given: what `mktemp` just made is a folder of its own,
# whatever it is called.
function value_of(word) {
  if (word ~ /^\$\(mktemp / || (made && word == "$")) return "/made/here"
  return word
}
function is_source(word) {
  word = tolower(word)
  return word ~ /\.(dart|rs|sh|ps1|md|jsonl?|ya?ml|swift|kts?|java|cc?|cpp|hh?|hpp|mm?|wgsl|hlsl|frag|arb|m?js|toml|gradle|xml|plist|iss|rc)$/ &&
    word !~ /[\/\\](temp|tmp)[\/\\]/
}
# The first word from [k] on that is run: past what sets a variable, and
# past what only runs the words after it.
function program_from(k, n, words,    wrapper) {
  for (; k <= n; k++) {
    if (words[k] ~ /^[A-Za-z_][A-Za-z_0-9]*=/) {
      if (words[k] ~ /^ANICEL_OUTSIDE_THE_LINE=./) outside = 1
      continue
    }
    if (prefix_word(words[k])) continue
    if (words[k] !~ /^(exec|command|time|env|nice|timeout|unshare|xargs)$/) return k
    wrapper = words[k]
    while (k < n && words[k + 1] ~ /^-/) {
      k++
      if (index(WRAPPER_TAKES[wrapper], " " words[k] " ")) k++
    }
    if (wrapper == "timeout" && words[k + 1] ~ /^[0-9.]+[smhd]?$/) k++
  }
  return n + 1
}
# A gate runs here. ⚠️Not asked of PowerShell: its pipe keeps the value.
function gate() {
  if (ps || queued) return
  gates++
  gate_scope[gates] = at_scope
  gate_after[gates] = SW_AFTER
  followed[gates] = answered[gates] = 0
}
function git_law(k, n, words,    path, lane) {
  for (k++; k <= n && words[k] ~ /^-/; k++) {
    if (words[k] == "-C") {
      path = norm_path(known(words[k + 1]))
      if (match(path, /\.claude\/worktrees\/[^\/]+$/)) {
        lane = substr(path, RSTART + 18)
        if (index(hollow, " " lane " ")) refuse("hollow", lane)
      }
    }
    if (words[k] == "-C" || words[k] == "-c") k++
  }
  if (words[k] == "add" && k < n && words[k + 1] ~ /^(-A|--all|\.)$/) refuse("add")
  if (words[k] == "stash" && (k == n || words[k + 1] !~ /^(list|show)$/)) refuse("stash")
}
function dart_law(name, k, n, words,    j, verb, file, dry) {
  verb = k < n ? words[k + 1] : ""
  if (words[k] !~ /\.exe$/)
    for (j = k + 1; j <= n; j++)
      if (words[j] ~ /[<>|&\n]/) { refuse("chars", name); break }
  if (verb == "analyze" && !queued && !outside) {
    for (j = k + 2; j <= n && words[j] !~ /^(-h|--help)$/; j++) ;
    if (j > n) refuse("analysis", name)
  }
  if (name == "dart" && verb == "run") {
    for (j = k + 2; j <= n && words[j] ~ /^-/; j++) ;
    if (j <= n && words[j] ~ /(^|[\/\\])tool[\/\\]/) refuse("run")
  }
  if (name == "dart" && verb == "format") {
    for (j = k + 2; j <= n; j++)
      if (words[j] ~ /^(--output=none|-o=?none|-h|--help)$/ ||
          (words[j] ~ /^(--output|-o)$/ && words[j + 1] == "none")) dry = 1
    if (!dry) refuse("format")
  }
  if (name != "flutter") return
  if (verb == "test" || verb == "analyze") gate()
  if (verb != "test" || outside) return
  for (j = k + 2; j <= n; j++) {
    if (words[j] ~ /^(-h|--help)$/) return
    if (words[j] !~ /^-/ &&
        words[j] ~ /\$|_test\.dart|(^|[\/\\])(test|integration_test)[\/\\]./) file = 1
  }
  if (!queued) refuse("line")
  else if (!file) refuse("whole")
}
# One of this repository tools, its name at [k].
function tool_law(k, n, words,    j) {
  if (k > n || words[k] !~ /^(affected_tests|test_queue|master_check)$/) return
  for (j = k + 1; j <= n; j++) if (words[j] == "--list") return
  gate()
  if (words[k] != "test_queue") return
  for (j = k + 1; j <= n && words[j] ~ /^-/; j++) ;
  # What the line runs is held to the laws too, and the line is its gate.
  queued = 1
  laws(j, n, words)
  queued = 0
}
function cargo_law(k, n, words,    j, verb) {
  if (k <= n && words[k] ~ /^\+/) k++
  while (k <= n && words[k] ~ /^-/) k++
  verb = k <= n ? words[k] : ""
  if (verb != "tree" && verb != "metadata") return
  for (j = 1; j <= n; j++) if (words[j] ~ /^--(offline|frozen)$/) return
  refuse("fetch", "cargo " verb)
}
# The line an edit in place works at, where its script begins with one.
function sed_law(k, n, words,    j, in_place, script, first) {
  for (j = k; j <= n; j++)
    if (words[j] ~ /^(-[nErsuz]*i|--in-place)/) in_place = 1
  if (!in_place) return
  for (j = k; j <= n; j++) {
    script = ""
    if (words[j] == "-e" || words[j] == "--expression") script = words[++j]
    else if (words[j] !~ /^-/) script = words[j]
    if (script == "") continue
    script = known(script)
    if (script ~ /^[ \t]*([0-9]+,)?\$/ && script !~ /^[ \t]*([0-9]+,)?\$\{[A-Za-z_0-9]+:?\?/)
      refuse("sed")
    # Past the one script of a call with no -e, the words are its files.
    if (words[j - 1] != "-e" && words[j - 1] != "--expression") return
  }
}
# A folder removed whole, where the name for it is not this command\047s own.
function remove_law(k, n, words,    j, whole, path) {
  for (j = k; j <= n; j++)
    if (words[j] ~ /^(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)$/ && words[j] !~ /^-([fF]orce|[eE]rror.*|[cC]onfirm.*)$/) whole = 1
  if (!whole) return
  for (j = k; j <= n; j++) {
    if (words[j] !~ /\$/) continue
    path = known(words[j])
    if (path ~ /\$/ || path ~ /^[\/\\]*$/) { refuse("remove", words[j]); return }
  }
}
function perl_law(k, n, words,    j) {
  for (j = k; j <= n && words[j] !~ /^-[0-9pnlaswuCE]*i/; j++) ;
  for (j++; j <= n; j++)
    if (is_source(words[j]) || words[j] ~ /\$/) refuse("encoding", "perl -i")
}
# PowerShell writes from anywhere in a pipe, and from inside a block.
function writes_law(n, words,    j, writer) {
  for (j = 1; j <= n; j++) {
    if (tolower(words[j]) ~ /^(set-content|add-content|out-file)$/) writer = words[j]
    else if (writer != "" && is_source(words[j])) refuse("encoding", writer)
  }
}
function laws(from, n, words,    k, name, script) {
  k = program_from(from, n, words)
  if (k > n) return
  name = name_of(words[k])
  if (ps) writes_law(n, words)
  if (name == "git") git_law(k, n, words)
  else if (name == "dart" || name == "flutter") dart_law(name, k, n, words)
  else if (name == "cargo") cargo_law(k + 1, n, words)
  else if (name == "perl") perl_law(k + 1, n, words)
  else if (name == "rm" || (ps && name ~ /^(rmdir|remove-item|ri|rd|del|erase)$/))
    remove_law(k + 1, n, words)
  else if (name == "sed") sed_law(k + 1, n, words)
  else if (name == "sdkmanager") {
    if (words[n] != "--version") refuse("fetch", name)
  } else {
    script = k
    if (name == "bash" || name == "sh")
      for (script++; script <= n && words[script] ~ /^-/; script++)
        if (words[script] ~ /^-[a-z]*c$/) { inner[++inners] = words[script + 1]; return }
    name = script <= n ? name_of(words[script]) : ""
    if (name == "run.sh") tool_law(script + 1, n, words)
    else if (name == "cargo_turn.sh") cargo_law(script + 1, n, words)
    else if (name == "lane.sh" && words[script + 1] ~ /^(open|land|crate)$/) gate()
  }
}
function cd_law(k, n, words,    j, to) {
  for (j = k + 1; j <= n && words[j] ~ /^-./; j++) ;
  to = j <= n ? words[j] : ""
  if (to == "" || norm_path(to) != norm_path(root))
    refuse("cd", "cd" (to == "" ? "" : " " to))
}
# What comes after a gate: whether it says the exit value, or does more
# than say a word.
function after_gates(name, n, words,    j, t, says) {
  says = name != "" && name !~ /^(echo|printf|date|true|:)$/
  for (t = 1; t <= n; t++) if (index(words[t], "$?")) says = 1
  for (j = 1; j <= gates; j++) {
    followed[j] = 1
    if (says) answered[j] = 1
  }
}
function on_command(scope, n, words,    k, j, name) {
  at_scope = scope
  outside = 0
  for (j = 1; j <= n; j++) if (words[j] ~ /pipefail/) pipefail = 1
  k = program_from(1, n, words)
  name = k > n ? "" : name_of(words[k])
  after_gates(name, n, words)
  if (name == "mktemp") made = 1
  if (k > n || name == "export" || name == "local") {
    for (j = 1; j <= n; j++)
      if (match(words[j], /^[A-Za-z_][A-Za-z_0-9]*=/))
        variable[substr(words[j], 1, RLENGTH - 1)] = \
          value_of(substr(words[j], RLENGTH + 1))
    made = 0
    return
  }
  if (ps && n >= 3 && words[1] ~ /^\$[A-Za-z_][A-Za-z_0-9]*$/ && words[2] == "=") {
    variable[substr(words[1], 2)] = words[3]
    return
  }
  if (name == "cd" || (ps && name ~ /^(chdir|sl|set-location)$/)) {
    if (scope == "0") cd_law(k, n, words)
    return
  }
  laws(1, n, words)
}
# Whether [scope], or brackets round it, goes into a pipe.
function piped(scope) {
  for (;;) {
    if (scope in SW_PIPED) return 1
    if (!sub(/\.[0-9]+$/, "", scope)) return 0
  }
}
function judge_gates(text,    i) {
  for (i = 1; i <= gates && !pipefail && !index(text, "PIPESTATUS"); i++) {
    if (gate_after[i] == "|" || piped(gate_scope[i])) refuse("verdict", "|")
    if ((gate_after[i] == ";" || gate_after[i] == "\n") && followed[i] && !answered[i])
      refuse("verdict", "echo")
  }
  gates = pipefail = 0
}
BEGIN {
  RS = "\001"
  SW_LITERAL = "\002"
  WRAPPER_TAKES["xargs"] = " -n -I -P -L -d -a "
}
{
  text = payload_command()
  if (NO_COMMAND) exit
  shell_walk(text, "0", ps)
  judge_gates(text)
  # What a shell was handed as its command is one in a shell of its own.
  for (i = 1; i <= inners; i++) {
    shell_walk(inner[i], "0.1", 0)
    judge_gates(inner[i])
  }
}' <<<"$payload")
[ -n "$found" ] || exit 0

. "$here/hook_says.sh"
outside='일부러면 앞에 `ANICEL_OUTSIDE_THE_LINE=1`.'
told=
while IFS=$'\t' read -r law detail; do
  case "$law" in
    add) word='⛔ 전체 스테이징(-A / --all / .)은 이 리포에서 금지입니다. 2026-08-23 에 이걸로 오타 파일 둘(`downs=2`·`seen=6783`)이 공개 리포에 커밋됐습니다(c72e6d01). 올릴 파일 경로를 직접 적으세요.' ;;
    cd) word="⛔ 맨 \`$detail\` — 세션의 자리를 옮깁니다(10-14~16 스물한 번: 레인 · 본진 하위 폴더 · \`cd \$변수\`). 괄호 서브셸 \`( cd X && … )\` · 절대 경로 · \`git -C <경로>\` 로 쓰세요(PowerShell 은 Push-Location · Pop-Location). 통과하는 맨 \`cd\` 는 본진으로 돌아오는 \`cd $root\` 하나입니다." ;;
    run) word='⛔ `dart run tool/…` 은 이 체크아웃에 엔진 Rust 를 한 벌 더 짓는다(Dart VM 의 설정으로 — 485 MB · 1분). `bash tool/run.sh <도구> <인자…>`(도구의 exe) 또는 `dart tool/<도구>.dart <인자…>`(JIT) 로 돌려라.' ;;
    analysis) word="⛔ 분석은 줄에서 돈다: 레인 전체는 \`bash tool/lane.sh analyze\`(초록이 남아 \`firm\` 과 착지가 다시 안 돈다), 파일 몇은 \`bash tool/run.sh test_queue timeout 2700 $detail analyze …\`. 줄 밖의 분석은 착지보다 앞서 CPU 를 쓰고, 줄에서는 한 번에 하나다. $outside" ;;
    format) word='⛔ `dart format` 은 파일 하나에도 안 쓴다 — 온 파일이 바뀌어 무엇을 고쳤는지 못 읽는다. 새 코드만 손으로 80자에 맞춘다. 보기만 하려면 `--output=none`.' ;;
    chars) word="⛔ \`$detail\` 에 넘기는 글 안의 < > | & 와 줄바꿈은 cmd 가 먼저 읽는다(여기서 dart · flutter 는 .bat). 시험 이름이면 그 글자 앞까지만 적고, 긴 글이면 파일로 넘긴다." ;;
    line) word="⛔ \`flutter test\` 는 기계의 줄로: \`bash tool/run.sh test_queue timeout <초> flutter test <파일>\`, 바뀐 곳의 시험은 \`bash tool/run.sh affected_tests\`. $outside" ;;
    whole) word="⛔ 파일을 안 댄 \`flutter test\` 는 시험 전부를 돌린다. 파일을 대거나 \`affected_tests\` 로. $outside" ;;
    verdict)
      if [ "$detail" = echo ]
      then word='⛔ 관문 뒤의 `echo` 가 종료값을 0 으로 덮는다. `echo "exit $?"` 로 그 값을 말하거나 관문을 마지막에 둔다.'
      else word='⛔ 관문을 `|` 로 넘기면 종료값이 사라진다(빨강이 초록으로 읽힌다). 맨 앞에 `set -o pipefail;` 을 두거나, 파일로 받고 그 파일에서 판정 줄을 읽는다.'
      fi ;;
    sed) word='⛔ `sed -i` 의 줄 번호가 변수다 — 비면 모든 줄을 고친다. Edit 도구를 쓰거나, 비면 멈추게 `${N:?}` 로 적는다.' ;;
    encoding) word="⛔ \`$detail\` 로 소스를 쓰면 한글이 깨진다. Edit · Write 도구나 node 로 고친다." ;;
    remove) word="⛔ \`$detail\` 를 통째로 지우는데, 그 변수는 이 명령이 정한 것이 아니다 — 비었거나 남의 폴더일 수 있다(01-01 에 유저의 AppData 를 지우기 시작했다). 지울 폴더를 글자 그대로 적는다. 이 명령 안에서 정했거나 \`mktemp -d\` 로 만든 것은 된다." ;;
    stash) word='⛔ `git stash` 는 리포 전역이라 다른 워크트리의 것과 한 더미에 섞인다. 가지에 커밋해 둔다(`list` · `show` 는 된다).' ;;
    hollow) word="⛔ 레인 \`$detail\` 의 폴더에 .git 이 없다(지운 껍데기) — \`git -C\` 가 위로 올라가 본진에서 돈다. 살아 있는 자리는 \`git worktree list\`." ;;
    fetch) word="⛔ \`$detail\` 는 내려받는다 — 내려받기는 유저가 채팅에서 허락한 뒤에만. cargo 는 \`--offline\` 을 붙이면 된다." ;;
    ask) word='⛔ AskUserQuestion 은 세션을 세운다. 결정은 보드의 결정 카드로 적고 다음 일로 간다. 유저와 지금 이야기하는 중이면 채팅에 그냥 묻는다.' ;;
    *) word="⛔ $law $detail" ;;
  esac
  told+=${told:+$'\n'}$word
done <<<"$found"
say_deny "$told"
