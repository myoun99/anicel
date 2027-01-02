#!/usr/bin/env bash
# Exercises guard_commands.sh: what it refuses, and everything near it that
# it lets run. Run it by hand after changing the guard or hook_reads.sh —
#   bash tool/session_hooks/guard_commands_test.sh [<name of the cases>]
# — as CI runs no bash here. Starts nothing it is asked about: it only reads.
#
# ↩️The first three parts are the tests of the three guards this one took in
# (`git add`, `cd`, `dart run`), case for case.
set -u
G="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/guard_commands.sh"
root="$(cd "$(dirname "$G")/../.." && pwd)"
root_w="$(cd "$root" && pwd -W 2>/dev/null || pwd)"
# The root as Windows writes it, each backslash escaped for the JSON.
root_bs="$(printf '%s' "$root_w" | sed 's#/#\\\\#g')"
. "$(dirname "$G")/hook_says.sh"
pass=0; fail=0; ONLY="${1:-}"

says() { # what the guard answered, expected(block|allow|<law>[,<law>]), name
  local got=allow law
  if [ -n "$1" ]; then
    got=
    for law in "add:전체 스테이징" "cd:세션의 자리를" "run:은 이 체크아웃에" \
      "analysis:분석은 줄에서" "format:dart format" "chars:cmd 가 먼저" \
      "line:기계의 줄로" "whole:파일을 안 댄" "verdict:종료값" \
      "remove:통째로 지우는데" "sed:줄 번호가 변수" "encoding:소스를 쓰면" "stash:git stash" \
      "hollow:지운 껍데기" "fetch:내려받는다" "ask:AskUserQuestion"; do
      case "$1" in *"${law#*:}"*) got+="${got:+,}${law%%:*}" ;; esac
    done
    [ "$2" != block ] || got=block
  fi
  if [ "$got" = "$2" ]; then pass=$((pass+1)); mark="ok  "
  else fail=$((fail+1)); mark="FAIL"; fi
  printf '%s  %-44s got=%-12s want=%s\n' "$mark" "$3" "$got" "$2"
}
# name, payload, expected
t() { [[ -z "$ONLY" || "$1" =~ $ONLY ]] || return 0; says "$(printf '%s' "$2" | bash "$G")" "$3" "$1"; }
c() { printf '{"tool_input":{"command":"%s"},"cwd":"/x"}' "$1"; }
# name, command as a JSON string's text, expected
d() { t "$1" "{\"tool_input\":{\"command\":\"$2\",\"description\":\"x\"}}" "$3"; }
# name, command as it is typed, expected, tool
n() {
  t "$1" "{\"session_id\":\"s\",\"tool_name\":\"${4:-Bash}\",\"tool_input\":{\"command\":\"$(json_text "$2")\",\"description\":\"git stash; cd /x\"}}" "$3"
}

TRUNK="$root"
LANE="$TRUNK/.claude/worktrees/lane-x"

# --- git add -----------------------------------------------------------
t "bare -A"              '{"tool_input":{"command":"git add -A"}}'                       block
t "-C then -A"           '{"tool_input":{"command":"git -C /x add -A"}}'                 block
t "--all"                '{"tool_input":{"command":"git add --all"}}'                    block
t "dot"                  '{"tool_input":{"command":"git add ."}}'                        block
t "after semicolon"      '{"tool_input":{"command":"cd /x; git add ."}}'                 block
t "after &&"             '{"tool_input":{"command":"cd /x && git add -A"}}'              block
t "after newline"        '{"tool_input":{"command":"cd /x\ngit add -A"}}'               block
t "leading whitespace"   '{"tool_input":{"command":"   git add -A"}}'                    block
t "dot mid-command"      '{"tool_input":{"command":"git add . && git commit -m x"}}'     block

# A call carries a description after its command (2026-12-24).
t "dot, described"       '{"tool_input":{"command":"git add .","description":"Stage it"}}' block
t "-A, described"        '{"tool_input":{"command":"git add -A","description":"Stage it"}}' block
t "a folder with a blank" '{"tool_input":{"command":"git -C \"/x y\" add ."}}'           block
t "in a subshell"        '{"tool_input":{"command":"( cd /x && git add . )"}}'           block
t "after then"           '{"tool_input":{"command":"if true; then git add -A; fi"}}'     block

# --- must ALLOW: explicit paths ---
t "one path"             '{"tool_input":{"command":"git add lib/foo.dart"}}'             allow
t "several paths"        '{"tool_input":{"command":"git add a.dart b.dart"}}'            allow
t "path with -C"         '{"tool_input":{"command":"git -C /x add lib/a.dart"}}'         allow
t "dotfile path"         '{"tool_input":{"command":"git add .gitignore"}}'               allow
t "add -p"               '{"tool_input":{"command":"git add -p lib/a.dart"}}'            allow

# --- must ALLOW: not git, or git without add ---
t "not git at all"       '{"tool_input":{"command":"ls -A"}}'                            allow
t "git status"           '{"tool_input":{"command":"git status --short"}}'               allow

# --- must ALLOW: PROSE. this is what v1 and v3 got wrong ---
t "echo about the rule"  '{"tool_input":{"command":"echo rule: git add -A is banned"}}'  allow
t "quoted in a string"   '{"tool_input":{"command":"x=\"git add -A\"; echo $x"}}'      allow
t "json record heredoc"  '{"tool_input":{"command":"cat >> b.jsonl <<E\n{\"t\":\"blocks git add -A\"}\nE"}}' allow
t "grep for the phrase"  '{"tool_input":{"command":"grep -rn \"git add -A\" docs/"}}'  allow
t "comment mentioning"   '{"tool_input":{"command":"ls  # never git add -A here"}}'      allow

t "in a description"     '{"tool_input":{"command":"git status","description":"no git add . here"}}' allow
t "in a commit's words"  '{"tool_input":{"command":"git commit -m \"never add . again\""}}' allow

# --- edge: no command field at all (other tools) ---
t "no command field"     '{"tool_input":{"file_path":"/x/git add -A.txt"}}'              allow

# --- must BLOCK: the recorded moves, in their own shapes -------------------
t "cd then &&"                "$(c 'cd /x && ls')"                         block
t "cd then ;"                 "$(c 'cd /x; ls')"                           block
t "after ;"                   "$(c 'ls; cd /x')"                           block
t "a path in a variable"      "$(c 'P=/x; cd $P && git log')"              block
t "test -f guard, then cd"    "$(c 'test -f \"$P/.git\" && cd $P/test 2>/dev/null; (cd $P && grep a b)')" block
t "leftover before subshell"  "$(c 'cd $L 2>/dev/null; (cd $L && file x)')" block
t "second line"               "$(c 'ls\ncd /x')"                           block
t "line goes on into cd"      "$(c 'ls && \\\ncd /x')"                     block
t "loop body"                 "$(c 'for d in a b; do cd $d; done')"        block
t "brace group"               "$(c '{ cd /x; ls; }')"                      block
t "if condition"              "$(c 'if cd /x; then ls; fi')"               block
t "case body"                 "$(c 'case $a in x) cd /y ;; esac')"         block
t "assignment prefix"         "$(c 'X=1 cd /x')"                           block
t "quoted path"               "$(c 'cd \"/x y\" && ls')"                   block
t "redirect after"            "$(c 'cd /x 2>/dev/null')"                   block
t "comment after"             "$(c 'cd /x # go there')"                    block
t "home"                      "$(c 'cd')"                                  block
t "back"                      "$(c 'cd -')"                                block
t "a folder of the root"      "$(c "cd $root/lib && wc -l a")"            block
t "the root, in a variable"   "$(c "R=$root; cd \$R; ls")"                 block
t "after a heredoc ends"      "$(c 'cat <<EOF\ntext\nEOF\ncd /x')"         block
t "after a quoted one ends"   "$(c "cat <<'EOF'\nx\nEOF\ncd /x")"         block
t "after a tab-stripped one"  "$(c 'cat <<-EOF\n\tx\n\tEOF\ncd /x')"       block
t "assigned by substitution"  "$(c 'x=$(pwd) cd /x')"                      block
t "redirect before it"        "$(c '2>/dev/null cd /x')"                   block

# --- must ALLOW: a subshell takes its directory with it --------------------
t "subshell"                  "$(c '(cd /x && ls)')"                       allow
t "spaced subshell"           "$(c '( cd /x && ls )')"                     allow
t "substitution"              "$(c 'x=$(cd /x && pwd); echo $x')"          allow
t "backticks"                 "$(c 'x=`ls; cd /x`; echo $x')"              allow
t "subshell after a cd-less"  "$(c 'ls && (cd /x && ls)')"                 allow
t "quoted to bash -c"         "$(c 'bash -c \"cd /x && ls\"')"             allow

# --- must ALLOW: the way back to the root ----------------------------------
t "back to the root"          "$(c "cd $root")"                            allow
t "root, trailing slash"      "$(c "cd $root/ && ls")"                     allow
t "root, Windows spelling"    "$(c "cd $root_w")"                          allow
t "root, after an option"     "$(c "cd -P $root")"                         allow
t "root, backslashes, quoted" "$(c "cd '$root_bs'")"                       allow

# --- must ALLOW: cd that is only text --------------------------------------
t "echo double-quoted"        "$(c 'echo \"a; cd /x\"')"                   allow
t "escaped quote inside"      "$(c 'echo \"a\\\"; cd /x\"')"               allow
t "echo single-quoted"        "$(c "echo 'a; cd /x'")"                     allow
t "escaped separator"         "$(c 'echo a\\;cd /x')"                      allow
t "grep for it"               "$(c 'grep -rn \"cd /x\" docs/')"            allow
t "comment"                   "$(c 'ls # cd /x')"                          allow
t "comment hides a separator" "$(c 'ls # a; cd /x')"                       allow
t "heredoc body"              "$(c "cat > f.sh <<'EOF'\\ncd /x\\nls\\nEOF\\nbash f.sh")" allow
t "tab-stripped heredoc"      "$(c 'cat <<-EOF\n\tcd /x\n\tEOF\nls')"      allow
t "commit message heredoc"    "$(c "git commit -m \\\"\$(cat <<'EOF'\ncd guard: it did not refuse\nEOF\n)\\\"")" allow
t "argument, not command"     "$(c 'echo cd /x')"                          allow
t "argument after a sub"      "$(c 'echo $(pwd) cd')"                      allow
t "inside a word"             "$(c 'abcd /x; ls cd/x')"                    allow
t "git -C"                    "$(c 'git -C /x status')"                    allow
t "redirect target"           "$(c 'ls >cd')"                              allow
t "a target named cd, first"  "$(c '>cd ls')"                              allow
t "a both-target named cd"    "$(c '&>cd ls')"                             allow

# --- edge: no command field (other tools) -----------------------------------
t "no command field"          '{"tool_input":{"file_path":"/x/cd /y"}}'     allow

# --- dart run, and an analysis ------------------------------------------
d "bare"                       "dart run tool/affected_tests.dart --list" block
d "a tool in a folder"         "dart run tool/session_hooks/install.dart --board x --memory y" block
d "a flag before it"           "dart run --enable-asserts tool/import_graph.dart" block
d "the SDK's dart by its path" "/c/flutter/bin/cache/dart-sdk/bin/dart.exe run tool/x.dart" block
d "a lane's tool by its path"  "dart run $LANE/tool/x.dart" block
d "inside a subshell"          "( cd /c/lane && dart run tool/x.dart )" block
d "after a semicolon"          "echo go; dart run tool/x.dart" block
d "after a newline"            "ls\\ndart run tool/x.dart" block
d "past a variable in front"   "QA_X=1 dart run tool/x.dart" block
d "quoted path"                "dart run \\\"tool/x.dart\\\"" block
# The words in front that only run what follows (card
# dart-run-guard-misses-a-wrapper-word, 관제 12-04: the first one ran).
d "past timeout"               "timeout 600 dart run tool/refactor/clones.dart --top 0" block
d "past timeout's options"     "timeout -k 5 --signal=KILL 10m dart run tool/x.dart" block
d "past nice and its value"    "nice -n 19 dart run tool/x.dart" block
d "past env and a variable"    "env -u HOME QA_X=1 dart run tool/x.dart" block
d "past two of them"           "time timeout 600 dart run tool/x.dart" block
d "past timeout, after a semicolon" "cd /c/lane; timeout 60 dart run tool/x.dart" block

# --- must ALLOW: the two ways that build nothing ---
d "the exe"                    "bash tool/run.sh affected_tests --list" allow
d "by JIT"                     "dart tool/affected_tests.dart --list" allow
d "by JIT, a lane's"           "( cd /c/lane && dart tool/x.dart )" allow
d "the exe past timeout"       "timeout 600 bash tool/run.sh clones --top 0" allow
d "by JIT past timeout"        "timeout 600 dart tool/x.dart" allow

# --- must ALLOW: `dart run` of anything not under tool/, or no dart run ---
d "a package's executable"     "dart run build_runner build" allow
d "a test folder"              "dart run test/x_test.dart" allow
d "a tool that only sounds so" "dart run tools.dart" allow
d "not dart at all"            "ls tool/" allow
d "dart format"                "dart format --output=none tool/x.dart" allow

# --- must ALLOW: PROSE ---
d "echo about the rule"        "echo never dart run tool/x.dart" allow
d "echo about timeout"         "echo use timeout 600 dart run tool/x.dart" allow
d "a commit message"           "git commit -m \\\"refuse dart run tool/ in the guard\\\"" allow
out=$(printf '{"tool_input":{"command":"ls","description":"x; dart run tool/x.dart"}}' | bash "$G")
if [ -z "$out" ]; then pass=$((pass+1)); mark="ok  "; else fail=$((fail+1)); mark="FAIL"; fi
printf '%s  %-46s got=%-5s want=%s\n' "$mark" "the description is not read" "$([ -n "$out" ] && echo block || echo allow)" allow

# --- an analysis, outside the machine's line ---
d "dart's"                       "dart analyze" analysis
d "flutter's, with its flags"    "flutter analyze --no-pub > l 2>&1" analysis
d "in a lane"                    "( cd $LANE && dart analyze lib test )" analysis
d "past timeout"                 "timeout 900 flutter analyze" analysis
d "the SDK's by its path"        "/c/flutter/bin/flutter.bat analyze" analysis
d "on purpose, outside"          "ANICEL_OUTSIDE_THE_LINE=1 dart analyze lib" allow
d "what it takes, asked"         "flutter analyze --help" allow
d "handed to the line"           "bash tool/run.sh test_queue flutter analyze --no-pub" allow
d "handed to it with a limit"    "bash tool/run.sh test_queue timeout 900 dart analyze" allow
d "a read beside the word"       "grep -n analyze tool/lane.sh; flutter --version" allow
d "prose about it"               "echo no dart analyze now" allow
d "another word of flutter's"    "echo no flutter analyze; flutter --version" allow
d "another program's analyze"    "echo no flutter analyze; brew analyze" allow
d "a tool is refused as ever"    "dart run tool/x.dart" run
d "a tool runs as ever"          "dart tool/x.dart" allow
out=$(printf '{"tool_input":{"command":"dart analyze","description":"x"}}' | bash "$G")
case "$out" in *'"permissionDecision":"deny"'*'test_queue timeout 2700 dart analyze'*) said=yes ;; *) said=no ;; esac
if [ "$said" = yes ]; then pass=$((pass+1)); mark="ok  "; else fail=$((fail+1)); mark="FAIL"; fi
printf '%s  %-46s got=%-5s want=%s\n' "$mark" "it says the way, with its own word" "$said" yes

# --- the shell's words as they are typed: `n <name> <command> <law|allow>
# [tool]` writes the payload, and reads which law refused. ----------------
RUN='bash tool/run.sh'

n "stash"                       'git stash' stash
n "stash in a lane"             'git -C /x stash push -m a' stash
n "stash pop"                   'git stash pop' stash
n "stash list"                  'git stash list' allow
n "stash show"                  'git stash show -p' allow
n "stash, a word"               'git log --grep=stash; echo git stash' allow
n "add, by PowerShell"          'git add .' add PowerShell
n "add, past a variable"        'X=1 git add -A' add

n "gate into tail"              "$RUN affected_tests | tail -3" verdict
n "gate into grep, 2>&1"        "$RUN affected_tests 2>&1 | grep PASSED" verdict
n "the line into tail"          "$RUN test_queue timeout 60 flutter test test/a_test.dart | tail" verdict
n "in brackets, into tail"      "( cd /x && $RUN affected_tests ) | tail -3" verdict
n "in brackets, tail inside"    "( cd /x && $RUN affected_tests 2>&1 | tail -3 )" verdict
n "brackets in brackets"        "( ( cd /x; $RUN affected_tests ); date ) | tail" verdict
n "a land into tee"             'bash tool/lane.sh land x | tee l' verdict
n "analysis into tail"          'flutter analyze | tail -3' analysis,verdict
n "an echo after it"            "$RUN affected_tests > l; echo done" verdict
n "an echo on the next line"    "$RUN affected_tests > l"$'\n''echo done' verdict
n "in brackets, then its log"  "( cd /x && $RUN affected_tests > l ); grep PASSED l" allow
n "pipefail"                    "set -o pipefail; $RUN affected_tests | tail -3" allow
n "pipefail among others"       "set -euo pipefail; $RUN affected_tests | tail" allow
n "PIPESTATUS"                  "$RUN affected_tests | tail; echo \${PIPESTATUS[0]}" allow
n "its value said"              "$RUN affected_tests > l; echo \"exit \$?\"" allow
n "its value kept"              "$RUN affected_tests > l; code=\$?; echo \$code" allow
n "its log read after it"       "$RUN affected_tests > l; grep PASSED l" allow
n "an echo where it is green"   "$RUN affected_tests && echo green" allow
n "an echo where it is red"     "$RUN affected_tests || echo red" allow
n "before a pipe of others"     "$RUN affected_tests > l; cat l | tail" allow
n "a list into head"            "$RUN affected_tests --list | head" allow
n "the line's list"             "$RUN test_queue --list 2>&1 | head -20" allow
n "another tool into head"      "$RUN board_say x y | tail -1" allow
n "dart analyze into tail"      'dart analyze lib | tail -2' analysis
n "brackets beside, piped"      "$RUN affected_tests; ( ls ) | tail" allow
n "PowerShell keeps the value"  "$RUN affected_tests | Select-Object -Last 3" allow PowerShell

n "test outside the line"       'flutter test test/a_test.dart' line
n "in a lane"                   '( cd /x && flutter test --no-pub test/a_test.dart )' line
n "past timeout"                'timeout 60 flutter test test/a_test.dart' line
n "by PowerShell"               'flutter test test\a_test.dart' line PowerShell
n "on purpose"                  'ANICEL_OUTSIDE_THE_LINE=1 flutter test test/a_test.dart' allow
n "in the line"                 "$RUN test_queue timeout 60 flutter test --no-pub test/a_test.dart" allow
n "in the line, a folder"       "$RUN test_queue flutter test test/architecture" allow
n "in the line, a variable"     "$RUN test_queue timeout 60 flutter test \$T" allow
n "in the line, no file"        "$RUN test_queue timeout 60 flutter test --no-pub" whole
n "in the line, all of test"    "$RUN test_queue flutter test test/" whole
n "a name is no file"           "$RUN test_queue flutter test --plain-name abc" whole
n "its help"                    'flutter test --help' allow
n "a word about it"             'echo flutter test' allow
n "a commit's words"            'git commit -m "flutter test runs in the line"' allow

n "a bar in a test's name"      "$RUN test_queue flutter test test/a_test.dart --plain-name 'a | b'" chars
n "an arrow for dart"           'dart tool/x.dart "a > b"' chars
n "a newline for dart"          $'dart tool/x.dart "a\nb"' chars
n "the exe is no .bat"          '/c/f/dart.exe tool/x.dart "a > b"' allow
n "a pipe of dart's"            'dart tool/x.dart a | grep b' allow
n "where its words go"          'dart tool/x.dart a > b 2>&1' allow
n "a tool's exe"                "$RUN clones 'a|b'" allow

n "format"                      'dart format lib/a.dart' format
n "format in a lane"            '( cd /x; dart format . )' format
n "format that writes none"     'dart format --output=none --set-exit-if-changed lib' allow
n "format, -o none"             'dart format -o none lib' allow
n "run, by a whole Windows path" "dart run ${root_w//\//\\}\\tool\\x.dart" run PowerShell
n "run, by PowerShell"          'dart run tool/x.dart' run PowerShell

n "sed at a line held"          'sed -i "${N}s/a/b/" f' sed
n "sed up to a line held"       'sed -i "3,${N}d" f' sed
n "sed at what a grep said"     'sed -i "$(grep -n a f | cut -d: -f1)d" f' sed
n "sed, -e"                     'sed -E -i -e "$N s/a/b/" f' sed
n "sed at a line it set"        'N=5; sed -i "${N}s/a/b/" f' allow
n "sed that stops at empty"     'sed -i "${N:?}s/a/b/" f' allow
n "sed at the last line"        "sed -i '\$d' f" allow
n "sed after the last line"     "sed -i '\$a text' f" allow
n "sed of a word held"          'sed -i "s/$OLD/$NEW/" f' allow
n "sed on a file held"          'sed -i "s/a/b/" "$F"' allow
n "sed that only reads"         'sed -n "${N}p" f' allow

n "perl -i"                     "perl -pi -e 's/a/b/' lib/a.dart" encoding
n "perl -i.bak"                 "perl -i.bak -pe 's/a/b/' CLAUDE.md" encoding
n "perl -i of a log"              "perl -pi -e 's/a/b/' out.log" allow
n "perl that reads"             "perl -ne 'print' lib/a.dart" allow
n "perl's module"               "perl -MList::Util -e 1 a.dart" allow
n "Set-Content"                 '(Get-Content a.dart) -replace "a","b" | Set-Content a.dart' encoding PowerShell
n "Out-File in a block"         'ForEach-Object { $_ | Out-File -FilePath lib\a.dart }' encoding PowerShell
n "Set-Content of a log"        'Get-Date | Set-Content E:\x\now.txt' allow PowerShell
n "Set-Content of a scratch"    '1 | Set-Content C:\Users\a\AppData\Local\Temp\x\a.ps1' allow PowerShell
n "Get-Content"                 'Get-Content a.dart' allow PowerShell

n "a folder by the machine's name" 'rm -rf "$LOCALAPPDATA"' remove
n "under a name nobody gave"    'rm -rf "$X/one"' remove
n "its flags apart"             'rm -f -r $X' remove
n "in a loop"                   'for d in a b; do rm -rf "$d"; done' remove
n "given nothing"               'X=; rm -rf "$X/"' remove
n "what another command says"   'X=$(cat where); rm -rf "$X"' remove
n "given in this command"       'X=/srv/one; rm -rf "$X" && mkdir "$X"' allow
n "made by mktemp"              'T=$(mktemp -d); rm -rf "$T"' allow
n "made by mktemp, quoted"      'T="$(mktemp -d)"; cp a "$T/"; rm -rf "$T/a"' allow
n "a folder by its own name"    'rm -rf /srv/one; echo $HOME' allow
n "a file, by a variable"       'rm -f "$X"' allow
n "quoted, it is a name"        "rm -rf '\$X'" allow
n "Remove-Item"                 'Remove-Item -Recurse -Force $env:LOCALAPPDATA' remove PowerShell
n "Remove-Item, the flag after" 'Remove-Item "$d\x" -Recurse' remove PowerShell
n "Remove-Item, given here"     '$d = "E:\x\one"; Remove-Item -Recurse $d' allow PowerShell
n "Remove-Item of a file"       'Remove-Item $d' allow PowerShell

n "cargo tree"                  'cargo tree -i wgpu' fetch
n "cargo metadata, its turn"    'bash tool/cargo_turn.sh metadata' fetch
n "cargo tree offline"          'cargo tree --offline' allow
n "cargo build"                 'bash tool/cargo_turn.sh build' allow
n "cargo test of a tree"        'cargo test tree' allow
n "sdkmanager"                  '/c/sdk/bin/sdkmanager.bat --list' fetch
n "sdkmanager's version"        'sdkmanager --version' allow

n "cd, by PowerShell"           'cd lib; ls' cd PowerShell
n "Set-Location"                'Set-Location C:\x' cd PowerShell
n "back to the root"            "Set-Location '$root_w'; ls" allow PowerShell
n "Push-Location"               'Push-Location C:\x; ls; Pop-Location' allow PowerShell
n "PowerShell's own backslash"  'Get-ChildItem C:\cd\ ; ls' allow PowerShell

n "a shell's own command"       "bash -c 'git add -A'" add
n "a shell's gate"              "bash -c \"$RUN affected_tests | tail\"" verdict
n "two laws are both told"      'git add . ; git stash' add,stash
n "a heredoc of all of them"    $'cat > f <<\'E\'\ngit stash\ndart format .\ndart run tool/x.dart\nflutter test | tail\nE' allow

# A lane's folder with no .git: made here, under this checkout's.
mkdir -p "$root/.claude/worktrees"
shell_of=$(mktemp -d "$root/.claude/worktrees/zz-hollow-XXXXXX")
live_of=$(mktemp -d "$root/.claude/worktrees/zz-live-XXXXXX"); : > "$live_of/.git"
trap 'rm -rf "$shell_of" "$live_of"' EXIT
gone="${shell_of##*/}" live="${live_of##*/}"
n "a lane's empty shell"        "git -C .claude/worktrees/$gone log" hollow
n "by its whole path"           "git -C '$root_w/.claude/worktrees/$gone' log" hollow
n "in a variable"               "L=$root/.claude/worktrees/$gone; git -C \$L log" hollow
n "a lane that stands"          "git -C .claude/worktrees/$live log" allow
n "both, git in the live one"   "ls .claude/worktrees/$gone; git -C .claude/worktrees/$live log" allow
n "a folder in the shell"       "ls .claude/worktrees/$gone" allow
n "a lane not there yet"        'git worktree add .claude/worktrees/zz-none && git -C .claude/worktrees/zz-none log' allow

says "$(printf '{"tool_name":"AskUserQuestion","tool_input":{"questions":[]}}' | bash "$G")" ask "AskUserQuestion"
says "$(printf '{"tool_name":"Bash","tool_input":{"command":"ls AskUserQuestion"}}' | bash "$G")" allow "its name in a command"

echo
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ] && echo "All tests passed!" || echo "SOME TESTS FAILED"
exit "$fail"
