#!/usr/bin/env bash
# IS THIS MAC READY TO BUILD THE APP AND PUT IT ON A DEVICE — asked, and
# nothing else: a line for each thing it needs, ✅ with what is there or ⬜
# with what to do about it.
#
#   bash tool/mac_ready.sh
#
# Exit 0 when nothing is missing, 1 when something is, 2 off a Mac.
#
# ⛔IT DOWNLOADS NOTHING, INSTALLS NOTHING AND WRITES NOTHING (관제
# 2026-12-28, card a-mac-comes-home-and-the-ipad-is-wired-to-it): what a Mac
# is given, its user allows first. So it runs none of the programs that
# fetch what they lack when asked the smallest thing — `flutter` (its
# engine, on any command), `cargo` and `rustc` in the crate's folder
# (rustup: the pinned toolchain and every target) — and reads their files.
# ⛔NOR DOES IT READ A SECRET: whether the board's is there, never what it
# is; how many signing identities there are, never whose.
#
# ⚠️The Mac's own bash is 3.2, and it has no `timeout`: this script runs on
# them, and says so — the sessions' hooks and the board's gate do not, and
# would die unheard (`${x,,}`, `declare -A`, `stat -c`, `date -d`).
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ "$(uname -s)" = Darwin ] || {
  echo "mac_ready: not a Mac" >&2
  exit 2
}

MISSING=0
has() { printf '✅ %s — %s\n' "$1" "$2"; }
lacks() { printf '⬜ %s — %s\n' "$1" "$2"; MISSING=$((MISSING + 1)); }
says() { printf '   %s — %s\n' "$1" "$2"; }

# Whether version $1 is $2 or later, by their first two numbers.
at_least() {
  local a="${1%%.*}" b="${2%%.*}" am=0 bm=0
  case "$1" in *.*) am="${1#*.}"; am="${am%%.*}" ;; esac
  case "$2" in *.*) bm="${2#*.}"; bm="${bm%%.*}" ;; esac
  [ "$a" -gt "$b" ] || { [ "$a" -eq "$b" ] && [ "$am" -ge "$bm" ]; }
}

echo "== 이 맥"
macos="$(sw_vers -productVersion 2>/dev/null)"
says "macOS" "${macos:-모름}"
says "메모리" "$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 )) GB"
free="$(df -Pk "$HOME" | awk 'NR == 2 { printf "%d", $4 / 1048576 }')"
# What a first build of both apps wants, and room to work: the card's sum.
if [ "${free:-0}" -ge 60 ]; then
  has "빈 자리" "$free GB"
else
  lacks "빈 자리" "$free GB — 60 GB 는 있어야 한다"
fi

echo "== Xcode"
xcode=
developer="$(xcode-select -p 2>/dev/null)"
case "$developer" in
*.app/*) xcode="$(xcodebuild -version 2>/dev/null | awk 'NR == 1 { print $2 }')" ;;
esac
if [ -n "$xcode" ]; then
  has "Xcode" "$xcode ($developer)"
  # Apple's table: 27 asks macOS 26.6.
  if at_least "$xcode" 27.0 && ! at_least "${macos:-0}" 26.6; then
    lacks "Xcode 와 macOS" "Xcode $xcode 는 macOS 26.6 부터다 — macOS 를 올린다"
  fi
  if xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    has "첫 실행" "약관과 구성 요소가 끝났다"
  else
    lacks "첫 실행" "Xcode 를 한 번 켜서 약관에 동의한다"
  fi
  sdk="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null)"
  if [ -n "$sdk" ]; then
    has "iOS SDK" "$sdk"
  else
    lacks "iOS SDK" "Xcode ▸ Settings ▸ Components 에서 iOS 를 받는다"
  fi
elif [ -n "$developer" ]; then
  lacks "Xcode" "명령줄 도구만 골라져 있다($developer) — Xcode 가 있으면: sudo xcode-select -s /Applications/Xcode.app"
else
  lacks "Xcode" "App Store 에서 받는다"
fi
signs="$(security find-identity -v -p codesigning 2>/dev/null | grep -c 'Apple Development')"
if [ "${signs:-0}" -gt 0 ]; then
  has "개발용 서명" "$signs 개"
else
  lacks "개발용 서명" "Xcode ▸ Settings ▸ Accounts 에 Apple 계정을 더한다. 처음 지을 때 생긴다"
fi

echo "== 짓는 도구"
# The version the runners build with, so the two are one.
pinned="$(sed -n "s/^ *FLUTTER_VERSION: *'\(.*\)'.*/\1/p" "$HERE/.github/workflows/app-stores.yml" | head -1)"
flutter="$(command -v flutter)"
if [ -z "$flutter" ]; then
  lacks "Flutter" "$pinned 를 받아 풀고 bin 을 PATH 에 둔다"
else
  # flutter may be a link to the SDK's (a folder of links on the PATH).
  while [ -L "$flutter" ]; do
    to="$(readlink "$flutter")"
    case "$to" in /*) flutter="$to" ;; *) flutter="$(dirname "$flutter")/$to" ;; esac
  done
  sdk_folder="$(cd "$(dirname "$flutter")/.." && pwd)"
  version="$(sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p' "$sdk_folder/bin/cache/flutter.version.json" 2>/dev/null | head -1)"
  if [ "$version" = "$pinned" ]; then
    has "Flutter" "$version ($sdk_folder)"
  else
    lacks "Flutter" "${version:-판을 모르는 것} 이 있다 — GitHub 과 같은 $pinned 이어야 한다"
  fi
fi
crate="$HERE/packages/gpu_engine/rust/rust-toolchain.toml"
rust="$(sed -n 's/^channel = "\(.*\)".*/\1/p' "$crate" | tr -d '\r')"
rustup_home="${RUSTUP_HOME:-$HOME/.rustup}"
if ! command -v rustup >/dev/null 2>&1; then
  lacks "Rust" "rustup 과 $rust 를 받는다"
else
  toolchain=
  for folder in "$rustup_home/toolchains/$rust-"*-apple-darwin; do
    [ -d "$folder" ] && toolchain="$folder"
  done
  if [ -z "$toolchain" ]; then
    lacks "Rust" "rustup 은 있고 $rust 가 없다"
  else
    # Every target the file lists: a cargo here fetches those that lack.
    absent=
    for target in $(sed -n 's/^  "\(.*\)",.*/\1/p' "$crate" | tr -d '\r'); do
      [ -d "$toolchain/lib/rustlib/$target/lib" ] || absent="$absent $target"
    done
    if [ -z "$absent" ]; then
      has "Rust" "$rust 와 대상 전부"
    else
      lacks "Rust" "$rust 에 없는 대상:$absent — 다음 cargo 가 스스로 받는다"
    fi
  fi
fi
if command -v pod >/dev/null 2>&1; then
  has "CocoaPods" "$(command -v pod)"
else
  lacks "CocoaPods" "Homebrew 로 받는다: brew install cocoapods"
fi
shell="$(bash -c 'echo "${BASH_VERSINFO[0]}"' 2>/dev/null)"
if [ "${shell:-0}" -ge 5 ]; then
  has "bash" "$shell ($(command -v bash))"
else
  lacks "bash" "${shell:-모르는 판} 이다. 훅과 보드의 검사는 5 부터 돈다: brew install bash, 그리고 Homebrew 의 bin 을 PATH 앞에"
fi
if timeout 5 true 2>/dev/null && stat -c %Y "$HERE" >/dev/null 2>&1 && date -d @0 >/dev/null 2>&1; then
  has "GNU 도구" "timeout · stat · date"
else
  lacks "GNU 도구" "brew install coreutils, 그리고 그 libexec/gnubin 을 PATH 앞에"
fi

echo "== 이 클론"
machine="$(git -C "$HERE" config --get anicel.machine)"
if [ -n "$machine" ]; then
  has "기계의 이름" "$machine"
else
  lacks "기계의 이름" "git config anicel.machine <이름> — 없으면 보드를 가진 기계로 읽힌다"
fi
settings="$HERE/.claude/settings.local.json"
# The value of $1 in the settings install.dart wrote, a line of its own each.
setting() {
  sed -n "s/^ *\"$1\": *\"\(.*\)\",\{0,1\}\$/\1/p" "$settings" 2>/dev/null | head -1
}
if [ -n "$(setting ANICEL_BOARD)" ]; then
  has "세션의 설정" "$settings"
  memory="$(setting autoMemoryDirectory)"
  if [ -f "$memory/MEMORY.md" ]; then
    has "메모리 폴더" "$memory"
  else
    lacks "메모리 폴더" "$memory 에 MEMORY.md 가 없다 — Dropbox 가 아직 다 못 받았다"
  fi
  if [ -s "$(setting ANICEL_BOARD_TOKEN_FILE)" ]; then
    has "보드의 비밀값" "있다"
  else
    lacks "보드의 비밀값" "유저가 메인 PC 의 보드 폴더에서 옮긴다: $(setting ANICEL_BOARD_TOKEN_FILE)"
  fi
  # Any answer is the board's, a refusal for want of the secret among them.
  answered="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$(setting ANICEL_BOARD)/" 2>/dev/null)"
  case "$answered" in
  '' | 000) lacks "보드" "$(setting ANICEL_BOARD) 가 답하지 않는다 — 같은 집 네트워크인지 본다" ;;
  *) has "보드" "$(setting ANICEL_BOARD)" ;;
  esac
else
  lacks "세션의 설정" "dart tool/session_hooks/install.dart --board <폴더> --memory <폴더> --home http://<메인 PC>:4321"
fi

echo "== 이어진 기기"
if [ -n "$xcode" ]; then
  # The names are the user's own: how many are there is all this asks. A
  # word of its own, for one that is away is 「unavailable」.
  wired="$(xcrun devicectl list devices 2>/dev/null | grep -cwE 'connected|available')"
  if [ "${wired:-0}" -gt 0 ]; then
    has "아이패드 · 아이폰" "$wired 대"
  else
    lacks "아이패드 · 아이폰" "선으로 잇고 「이 컴퓨터를 신뢰」, 그다음 기기의 개발자 모드를 켠다"
  fi
else
  says "아이패드 · 아이폰" "Xcode 가 있어야 물을 수 있다"
fi

echo
if [ "$MISSING" -eq 0 ]; then
  echo "다 갖췄다."
else
  echo "남은 것 $MISSING 가지."
  exit 1
fi
