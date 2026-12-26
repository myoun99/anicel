#!/usr/bin/env bash
# Adversarial test for guard_shared_target.sh, run by hand:
#   bash tool/session_hooks/guard_shared_target_test.sh
# The payloads are what Claude Code hands a PreToolUse hook: the tool's
# name, the command as a JSON string (a Windows backslash doubled), the
# call's description after. TOOL=PowerShell hands it as that tool would.
G="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/guard_shared_target.sh"
pass=0; fail=0

# block: told to take the shared folder's turn · own: told to name its own
# folder to the same script · allow: runs as it is.
t() { # name, command as JSON string text, expected(block|own|allow)
  out=$(printf '{"tool_name":"%s","tool_input":{"command":"%s","description":"x"}}' \
    "${TOOL:-Bash}" "$2" | bash "$G")
  case "$out" in
    '') got=allow ;;
    *'어느 폴더에 짓든'*) got=own ;;
    *) got=block ;;
  esac
  if [ "$got" = "$3" ]; then pass=$((pass+1)); mark="ok  "
  else fail=$((fail+1)); mark="FAIL"; fi
  printf '%s  %-46s got=%-5s want=%s\n' "$mark" "$1" "$got" "$3"
}

# The checkout the guard sits in is the trunk it guards, wherever that is.
TRUNK="$(cd "$(dirname "$G")/../.." && pwd)"
LANE="$TRUNK/.claude/worktrees/lane-x"
# Its Windows spelling as a JSON string holds it — each `\` doubled; the
# bash spelling where there is no other.
WIN="$(cd "$TRUNK" && pwd -W 2>/dev/null || pwd)"
WIN_JSON="$(printf '%s' "$WIN" | sed 's#/#\\\\\\\\#g')"

# --- must BLOCK: a building cargo on the shared folder ---
t "target in the variable"     "export CARGO_TARGET_DIR=$TRUNK/packages/gpu_engine/rust/target; ( cd $LANE/packages/gpu_engine/rust && cargo test --release )" block
t "target as a prefix word"    "CARGO_TARGET_DIR=$TRUNK/packages/gpu_engine/rust/target cargo +1.99.1 test --offline" block
t "windows target, quoted"     "export CARGO_TARGET_DIR='$WIN_JSON\\\\packages\\\\gpu_engine\\\\rust\\\\target'; cargo build" block
t "windows crate, forward"     "( cd $WIN/packages/gpu_engine/rust && cargo test )" block
t "in the trunk's crate"       "( cd $TRUNK/packages/gpu_engine/rust && cargo test --lib -- kernels::flood )" block
t "in a trunk native crate"    "( cd $TRUNK/packages/gpu_engine/rust/native/audio && cargo test )" block
t "relative from the trunk"    "( cd packages/gpu_engine/rust && cargo check )" block
t "manifest path in trunk"     "cargo test --manifest-path $TRUNK/packages/gpu_engine/rust/Cargo.toml" block
t "after a newline"            "export A=1\\n( cd $TRUNK/packages/gpu_engine/rust && cargo t )" block
t "cargo by its full path"     "( cd $TRUNK/packages/gpu_engine/rust && /d/rust/cargo/bin/cargo.exe build --release )" block
t "two env words in front"     "( cd $TRUNK/packages/gpu_engine/rust && RUSTUP_HOME='D:\\\\rust' QA=1 cargo clippy )" block
t "past timeout"               "( cd $TRUNK/packages/gpu_engine/rust && timeout 600 cargo test )" block
t "past nice and its value"    "( cd $TRUNK/packages/gpu_engine/rust && nice -n 19 cargo build )" block
# 🆕A lane builds in the shared folder too, and a place the guard cannot read
# is the engine's (card the-shared-target-guard-misses-a-cargo-run-through-
# a-variable-path: a lane's own target, 3.4 GB on C:).
t "a lane's crate, own target" "( cd $LANE/packages/gpu_engine/rust && cargo test --release )" block
t "a lane's crate, windows"    "( cd $WIN/.claude/worktrees/lane-x/packages/gpu_engine/rust && cargo t )" block
t "a lane's target named"      "CARGO_TARGET_DIR=$LANE/packages/gpu_engine/rust/target cargo build" block
t "crate under a variable"     "R=$LANE; ( cd \$R/packages/gpu_engine/rust && cargo test )" block
t "the place is a variable"    "( cd \$R && cargo test --release )" block
t "the place, braced"          "cd \${W}/x && cargo check" block
t "pushd to a variable"        "pushd \$R && cargo check" block
t "manifest in a variable"     "cargo test --manifest-path \$M" block
t "manifest=, a variable"      "cargo build --manifest-path=\$R/Cargo.toml" block
# 🆕EACH CARGO WHERE IT RUNS (관제 2026-12-16, card the-target-guard-reads-
# the-target-dir-flag, from 검증/메인PC's probes of 71abfc383): the place,
# the target and the program are read for each cargo, not for the call.
t "cd --, to a variable"       "( cd -- \$W && cargo test )" block
t "past unshare"               "unshare -n cargo test --manifest-path $TRUNK/packages/gpu_engine/rust/Cargo.toml" block
t "past if"                    "if cargo test --manifest-path $TRUNK/packages/gpu_engine/rust/Cargo.toml; then echo; fi" block
t "cargo in a variable"        "( cd $TRUNK/packages/gpu_engine/rust && \\\"\$CARGO\\\" test )" block
t "sh -c, its last word"       "sh -c 'cd $TRUNK/packages/gpu_engine/rust && cargo test'" block
t "a target for another cargo" "CARGO_TARGET_DIR=/elsewhere/t cargo fmt; ( cd $TRUNK/packages/gpu_engine/rust && cargo test )" block
t "an export that ended"       "( export CARGO_TARGET_DIR=/elsewhere/t ); ( cd $TRUNK/packages/gpu_engine/rust && cargo test )" block
t "--target-dir, the shared"   "cargo build --target-dir $TRUNK/packages/gpu_engine/rust/target" block
t "a clean of the shared"      "( cd $TRUNK/packages/gpu_engine/rust && cargo clean )" block
t "wsl into the trunk's crate" "wsl.exe -d Ubuntu-24.04 -- bash -c \\\"cd /mnt$TRUNK/packages/gpu_engine/rust && cargo check\\\"" block
t "an export wsl does not get" "export CARGO_TARGET_DIR=/elsewhere/t; wsl.exe -- bash -c \\\"cd /mnt$TRUNK/packages/gpu_engine/rust && cargo check\\\"" block
t "a manifest, double-quoted"  "cargo test --manifest-path \\\"packages\\\\gpu_engine\\\\rust\\\\Cargo.toml\\\"" block
t "a subshell where it began"  "( cd $TRUNK/packages/gpu_engine/rust && ( cargo test ) )" block
TOOL=PowerShell t "PowerShell: cd, then cargo" "cd $WIN_JSON\\\\packages\\\\gpu_engine\\\\rust; cargo test" block
TOOL=PowerShell t "PowerShell: Set-Location" "Set-Location -Path '$WIN_JSON\\\\packages\\\\gpu_engine\\\\rust'; & cargo build --release" block
# 🆕Where a wrapper or cargo itself moves it (검증/메인PC 2026-12-16: these
# went by once each cargo was read where it runs).
t "env -C into the crate"      "env -C packages/gpu_engine/rust cargo test" block
t "env --chdir, its own word"  "env --chdir packages/gpu_engine/rust cargo test" block
t "env --chdir="               "env --chdir=$TRUNK/packages/gpu_engine/rust cargo test" block
t "env -C, the place attached" "env -Cpackages/gpu_engine/rust cargo test" block
t "unshare -w into the crate"  "unshare -n -w packages/gpu_engine/rust cargo check" block
t "unshare --wd="              "unshare --wd=packages/gpu_engine/rust cargo check" block
t "cargo -C into the crate"    "cargo -C packages/gpu_engine/rust test" block
t "env -C, then a shell"       "env -C packages/gpu_engine/rust bash -c 'cargo test'" block
t "a target read from env -C"  "env -C packages/gpu_engine/rust CARGO_TARGET_DIR=target cargo build" block
t "a manifest read from env -C" "env -C packages/gpu_engine/rust cargo test --manifest-path Cargo.toml" block
t "wsl --cd read from env -C"  "env -C packages/gpu_engine wsl.exe --cd rust -- cargo check" block
TOOL=PowerShell t "PowerShell: \$env: to the shared" "\$env:CARGO_TARGET_DIR='$WIN_JSON\\\\packages\\\\gpu_engine\\\\rust\\\\target'; cargo build" block
TOOL=PowerShell t "PowerShell: another variable" "\$env:CARGO_TARGET_DIRS='D:\\\\rust\\\\t'; cd packages\\\\gpu_engine\\\\rust; cargo test" block
# Every option the wrapper table says takes a value, as its own word: its
# value read as the program let the cargo after it by. (검증/메인PC
# 2026-12-16: with nice's --adjustment gone from the table, every case
# here stayed green.) A bare time is the shell's, whose one option is -p
# (`time -f` runs -f); the program time is the one after command.
for w in "nice -n 5" "nice --adjustment 5" \
    "timeout -s KILL 600" "timeout -k 10 600" \
    "timeout --signal KILL 600" "timeout --kill-after 10 600" \
    "env -u QA" "env --unset QA" "env -C ." "env --chdir ." \
    "time -p" "command -p" "command time -f %e" "command time -o t.txt" \
    "command time --format %e" "command time --output t.txt" \
    "exec -a c" "unshare -S 0" "unshare -G 0" "unshare -R /" "unshare -w ." \
    "unshare --setuid 0" "unshare --setgid 0" "unshare --root /" \
    "unshare --wd ."; do
  t "past $w" "$w cargo test --manifest-path $TRUNK/packages/gpu_engine/rust/Cargo.toml" block
done

# --- the turn runs; a cargo with a target of its own is told of --folder ---
t "its own folder, named"      "bash $TRUNK/tool/cargo_turn.sh --folder /d/rust/target-x test --release" allow
t "a clean of its own folder"  "cargo clean --target-dir /elsewhere/t" allow
t "wsl, a target of its own"   "wsl.exe -- bash -c \\\"cd /mnt$TRUNK/packages/gpu_engine/rust && cargo test --target-dir /root/t\\\"" allow
t "a target in a variable"     "( cd $TRUNK/packages/gpu_engine/rust && cargo test --target-dir \$T )" own
t "own, then the shared"       "cargo test --target-dir /elsewhere/t; ( cd packages/gpu_engine/rust && cargo test )" block
t "the turn, trunk crate"      "( cd $TRUNK/packages/gpu_engine/rust && bash $TRUNK/tool/cargo_turn.sh test --release )" allow
t "the turn, relative"         "( cd packages/gpu_engine/rust && bash ../../../tool/cargo_turn.sh test )" allow
t "the turn past timeout"      "( cd $TRUNK/packages/gpu_engine/rust && timeout 900 bash $TRUNK/tool/cargo_turn.sh test )" allow
t "own target on D:"           "export CARGO_TARGET_DIR='D:\\\\rust\\\\target-fuzzcheck'; ( cd $TRUNK/packages/gpu_engine/rust && cargo test )" own
t "a variable place, D: target" "export CARGO_TARGET_DIR='D:\\\\rust\\\\target-x'; ( cd \$R && cargo test )" own
t "the turn from a variable"   "( cd \$R && bash $TRUNK/tool/cargo_turn.sh test )" allow
t "a variable, builds nothing" "( cd \$R && cargo metadata --format-version 1 )" allow
t "the fuzz crate"             "( cd $TRUNK/packages/gpu_engine/rust/fuzz && cargo build )" own
t "a lane's fuzz crate"        "( cd $LANE/packages/gpu_engine/rust/fuzz && cargo build )" own
t "the reading dictionary"     "( cd $TRUNK/tool/reading_dictionary && cargo test )" own
t "home, written out"          "( cd ~/scratch && cargo build )" own
t "a scratch crate"            "( cd /c/tmp/fuzzcheck && cargo +1.99.1 build --offline )" own
t "builds nothing: metadata"   "( cd $TRUNK/packages/gpu_engine/rust && cargo metadata --offline --format-version 1 )" allow
t "builds nothing: tree"       "( cd $TRUNK/packages/gpu_engine/rust && cargo tree -p media )" allow
t "no cargo at all"            "ls $TRUNK/packages/gpu_engine/rust/target" allow
t "cargo only in prose"        "echo run cargo test in $TRUNK/packages/gpu_engine/rust later" allow
t "cargo in a grep pattern"    "grep -n 'cargo test' $TRUNK/packages/gpu_engine/rust/README.md" allow
t "lane.sh land"               "bash tool/lane.sh land some-lane" allow
# 🆕Each cargo where it runs (same card): a call that names the engine for
# one command does not refuse another's cargo.
t "--target-dir elsewhere"     "cargo build --target-dir /elsewhere/target-x --manifest-path packages/gpu_engine/rust/Cargo.toml" own
t "--target-dir=, elsewhere"   "( cd $TRUNK/packages/gpu_engine/rust && cargo test --target-dir=/elsewhere/t )" own
t "the dictionary, then a turn" "( cd tool/reading_dictionary && cargo test ) && ( cd packages/gpu_engine/rust && bash ../../../tool/cargo_turn.sh test )" own
t "a scratch build, a look"    "( cd ~/scratch/x && cargo build ) ; ls packages/gpu_engine/rust/src" own
t "out of the crate by .."     "( cd $TRUNK/packages/gpu_engine/rust && cd ../../../tool/reading_dictionary && cargo test )" own
t "a commit message heredoc"   "( cd $TRUNK/packages/gpu_engine/rust && git commit -q -F - <<'EOF'\\ncargo test --release\\nEOF\\n)" allow
t "pushd, then back"           "pushd packages/gpu_engine/rust && popd && cargo build" own
t "cd, then cd -"              "cd packages/gpu_engine/rust && cd - && cargo build" own
t "a target in front of bash"  "CARGO_TARGET_DIR=/elsewhere/t bash -c 'cd packages/gpu_engine/rust && cargo test'" own
t "a clean elsewhere"          "( cd /c/tmp/x && cargo clean )" allow
t "wsl, its own tree"          "wsl.exe -d Ubuntu-24.04 -- bash -c \\\"cd /root/anicel-verify/packages/gpu_engine/rust && cargo check --offline\\\"" allow
t "wsl, unshare in its own"    "MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -- bash -c \\\"cd /root/anicel-brush/packages/gpu_engine/rust && unshare -n cargo check --offline\\\"" allow
TOOL=PowerShell t "PowerShell: a target elsewhere" "\$env:CARGO_TARGET_DIR = 'D:\\\\rust\\\\t'; cd $WIN_JSON\\\\packages\\\\gpu_engine\\\\rust; cargo test" own
TOOL=PowerShell t "PowerShell: the dictionary" "cd $WIN_JSON\\\\tool\\\\reading_dictionary; cargo test" own
# 🆕The same 12-16: the most usual PowerShell form, its value one word with
# the name; and a wrapper or cargo that moves out of the crate.
TOOL=PowerShell t "PowerShell: \$env:X='D:\\…'" "\$env:CARGO_TARGET_DIR='D:\\\\rust\\\\target-x'; Set-Location packages\\\\gpu_engine\\\\rust; cargo test" own
# The drive in small letters: a script here names no path of one machine
# (a_machine_is_set_up_by_one_command_test reads every line for one).
TOOL=PowerShell t "PowerShell: \$env:X='d:/…'" "\$env:CARGO_TARGET_DIR='d:/rust/target-x'; cd packages/gpu_engine/rust; cargo test" own
t "env -C out of the crate"    "( cd packages/gpu_engine/rust && env -C ../../../tool/reading_dictionary cargo test )" own
t "cargo -C out of the crate"  "( cd packages/gpu_engine/rust && cargo -C ../../../tool/reading_dictionary test )" own
t "command -v cargo, in it"    "( cd packages/gpu_engine/rust && command -v cargo )" allow

# --- the description after the command is never read as one ---
out=$(printf '{"tool_input":{"command":"ls","description":"x; cd %s/packages/gpu_engine/rust && cargo test"}}' "$TRUNK" | bash "$G")
if [ -z "$out" ]; then pass=$((pass+1)); echo "ok    description is not the command"; else fail=$((fail+1)); echo "FAIL  description is not the command"; fi

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
