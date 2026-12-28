#!/usr/bin/env bash
# What tool/mac_ready.sh says of a Mac that has everything, of one that has
# nothing, and of each thing gone alone — over stand-ins for the Mac's
# programs, on any machine. Run by hand (`bash tool/mac_ready_test.sh
# [<another mac_ready.sh>]`); the suite spawns no process.
# 🚨And that it calls none of the programs that download what they lack:
# every stand-in writes down that it was called.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${1:-$HERE/tool/mac_ready.sh}"
E="$(mktemp -d)"
trap 'rm -rf "$E"' EXIT
FAILS=0
CALLS="$E/calls"
GIT="$(command -v git)"

ok() { printf '  ok   %s\n' "$1"; }
bad() { printf '  FAIL %s\n' "$1"; FAILS=$((FAILS + 1)); }
says() { case "$SAID" in *"$2"*) ok "$1" ;; *) bad "$1 — [$2] not in: $SAID" ;; esac; }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1 — got [$2], want [$3]"; }

# A stand-in named $1 that runs $2.
stand() {
  mkdir -p "$(dirname "$E/bin/$1")"
  printf '#!/bin/bash\necho "%s $*" >> "%s"\n%s\n' "$1" "$CALLS" "$2" > "$E/bin/$1"
  chmod +x "$E/bin/$1"
}

# A Mac with everything, and a clone set up on it.
whole() {
  rm -rf "$E/bin" "$E/home" "$E/clone" "$E/sdk" "$E/memory" "$E/board"
  : > "$CALLS"
  stand uname 'echo Darwin'
  stand sw_vers 'echo 26.6.2'
  stand sysctl 'echo 8589934592'
  stand df 'printf "h\n/dev/disk 1 1 %s 1%% /\n" $((150 * 1048576))'
  stand xcode-select 'echo /Applications/Xcode.app/Contents/Developer'
  stand xcodebuild 'case "$1" in -version) printf "Xcode 27.3\nBuild version 27C47\n" ;; esac'
  stand xcrun 'case "$1" in
--sdk) echo 27.3 ;;
devicectl) printf "Name  State\niPad  connected\nold  unavailable\n" ;;
esac'
  stand security 'printf "  1) AB \"Apple Development: somebody (X)\"\n     1 valid identities found\n"'
  stand rustup ''
  stand cargo ''
  stand rustc ''
  stand pod ''
  stand brew ''
  stand curl 'printf 401'
  stand bash 'echo 5'
  stand timeout ''
  stand stat ''
  stand date ''
  mkdir -p "$E/sdk/bin/cache" "$E/home" "$E/memory" "$E/board" "$E/clone/tool" \
    "$E/clone/.github/workflows" "$E/clone/packages/gpu_engine/rust" "$E/clone/.claude"
  stand ../sdk/bin/flutter ''
  stand git "exec \"$GIT\" \"\$@\""
  cp "$SCRIPT" "$E/clone/tool/mac_ready.sh"
  cp "$HERE/.github/workflows/app-stores.yml" "$E/clone/.github/workflows/"
  cp "$HERE/packages/gpu_engine/rust/rust-toolchain.toml" "$E/clone/packages/gpu_engine/rust/"
  printf '{\n  "frameworkVersion": "%s",\n  "channel": "stable"\n}\n' \
    "$(sed -n "s/^ *FLUTTER_VERSION: *'\(.*\)'.*/\1/p" "$HERE/.github/workflows/app-stores.yml" | head -1)" \
    > "$E/sdk/bin/cache/flutter.version.json"
  RUST="$E/home/.rustup/toolchains/$(sed -n 's/^channel = "\(.*\)".*/\1/p' "$HERE/packages/gpu_engine/rust/rust-toolchain.toml" | tr -d '\r')-aarch64-apple-darwin"
  for target in $(sed -n 's/^  "\(.*\)",.*/\1/p' "$HERE/packages/gpu_engine/rust/rust-toolchain.toml" | tr -d '\r'); do
    mkdir -p "$RUST/lib/rustlib/$target/lib"
  done
  git init -q "$E/clone"
  git -C "$E/clone" config anicel.machine themac
  : > "$E/memory/MEMORY.md"
  echo made-up-secret > "$E/board/.board-token"
  cat > "$E/clone/.claude/settings.local.json" <<JSON
{
  "autoMemoryDirectory": "$E/memory",
  "env": {
    "ANICEL_BOARD": "http://10.0.0.2:4321",
    "ANICEL_BOARD_TOKEN_FILE": "$E/board/.board-token",
    "ANICEL_BOARD_FOLDER": "$E/board"
  }
}
JSON
}

ask() {
  SAID="$(env -u RUSTUP_HOME HOME="$E/home" PATH="$E/bin:${SDK_AT-$E/sdk/bin}:/usr/bin:/bin" "$BASH" "$E/clone/tool/mac_ready.sh" 2>&1)"
  RC=$?
}
# How many lines say something is missing.
missing() { printf '%s\n' "$SAID" | grep -c '^⬜'; }

echo "== a Mac with everything"
whole
ask
is "is ready" "$RC" 0
is "with nothing missing" "$(missing)" 0
says "and says so" "다 갖췄다."
says "one device, the one away not counted" "아이패드 · 아이폰 — 1 대"
is "it called nothing that downloads what it lacks" \
  "$(grep -E '(^|/)(flutter|cargo|rustc|rustup|pod|brew) ' "$CALLS" | tr '\n' ';')" ""
case "$SAID" in *made-up-secret*) bad "it says the secret" ;; *) ok "it says no secret" ;; esac
case "$SAID" in *somebody*) bad "it says whose identity" ;; *) ok "nor whose identity" ;; esac

echo "== each thing gone alone"
# gone <what is said> <how it goes>
gone() {
  whole
  eval "$2"
  ask
  is "$1: not ready" "$RC" 1
  is "$1: that alone" "$(missing)" 1
  says "$1: is said" "⬜ $1"
}
gone "빈 자리" 'stand df "printf \"h\n/dev/disk 1 1 %s 1%% /\n\" \$((20 * 1048576))"'
gone "Xcode 와 macOS" 'stand sw_vers "echo 26.5"'
gone "첫 실행" 'stand xcodebuild "case \"\$1\" in -version) echo Xcode 27.3 ;; *) exit 69 ;; esac"'
gone "iOS SDK" 'stand xcrun "case \"\$1\" in devicectl) echo iPad connected ;; *) exit 1 ;; esac"'
gone "개발용 서명" 'stand security "echo \"     0 valid identities found\""'
gone "Flutter" 'echo "{ \"frameworkVersion\": \"3.50.4\" }" > "$E/sdk/bin/cache/flutter.version.json"'
gone "Rust" 'rm -rf "$RUST/lib/rustlib/aarch64-apple-ios"'
says "Rust: the target it lacks" "없는 대상: aarch64-apple-ios —"
gone "CocoaPods" 'rm "$E/bin/pod"'
gone "bash" 'stand bash "echo 3"'
gone "GNU 도구" 'stand timeout "exit 127"'
gone "GNU 도구" 'stand stat "exit 1"'
gone "GNU 도구" 'stand date "exit 1"'
gone "기계의 이름" 'git -C "$E/clone" config --unset anicel.machine'
gone "세션의 설정" 'rm "$E/clone/.claude/settings.local.json"'
gone "메모리 폴더" 'rm "$E/memory/MEMORY.md"'
gone "보드의 비밀값" 'rm "$E/board/.board-token"'
gone "보드" 'stand curl "printf 000; exit 7"'
gone "아이패드 · 아이폰" 'stand xcrun "case \"\$1\" in --sdk) echo 27.3 ;; *) echo old unavailable ;; esac"'

echo "== a Mac as it comes out of its box"
whole
rm -f "$E"/bin/{rustup,cargo,rustc,pod,brew} "$E/clone/.claude/settings.local.json"
# /usr/bin holds these two on every Mac, and they ask for an Xcode.
stand xcodebuild 'exit 1'
stand xcrun 'exit 1'
stand xcode-select 'exit 2'
stand security ''
git -C "$E/clone" config --unset anicel.machine
SDK_AT="$E/none" ask
is "is not ready" "$RC" 1
is "and lacks these seven" "$(missing)" 7
says "Xcode from the App Store" "⬜ Xcode — App Store"

echo "== flutter found through a link"
whole
if ln -s "$E/sdk/bin/flutter" "$E/bin/flutter" 2>/dev/null && [ -L "$E/bin/flutter" ]; then
  SDK_AT="$E/none" ask
  is "is read at its own folder" "$(missing)" 0
else
  echo "  skip this machine makes copies for links"
fi

echo "== an older Xcode"
whole
stand xcodebuild 'case "$1" in -version) echo "Xcode 26.6" ;; esac'
stand sw_vers 'echo 26.2'
ask
is "is no fault on an older macOS" "$RC" 0

echo
echo "== $FAILS failed"
exit "$FAILS"
