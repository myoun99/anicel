#!/bin/bash
# The two store apps — iPhone and iPad, and the Mac's — built on a Mac of
# ours as app-stores.yml builds them on GitHub's.
#
#   /bin/bash tool/apple_release.sh build <N> [<card>]   both, archived, and
#                                      read from the inside; with a card, told
#                                      on the board
#
# 🗣️유저 2027-01-01 「응 맥북으로 배포용 빌드 지어보는거부터 시작하자」 (card
# the-apple-release-builds-are-made-on-the-users-mac, where the whole way is
# drawn). ⛔SIGNS NOTHING AND SENDS NOTHING. Xcode's signing for the stores can
# mint a certificate on the account, so it waits for the user's word; what is
# archived here says so in every line, and an unsigned archive holds none of
# the app's entitlements: it is never the one that is exported.
#
# <N> is the round's number and no other. ⛔Never one made up here: App Store
# Connect takes only numbers above the last, so one 9001 sent would close it
# to every round after.
#
# Asked first, and `unmeasured` where one does not hold: a Mac, nothing in the
# checkout but the commit, the commit on origin, the Flutter app-stores.yml
# names, and the Apple tests green on these files (refs/apple-tests, as the
# engine-tests action asks).
#
# WHAT IT ANSWERS: one line, told by this file and by nobody's hand —
# `apple-release begun | built | red | unmeasured n=<N> tree=… commit=…`.
# Exit codes: 0 built · 1 red · 2 unmeasured.
# ⚠️The Mac's own bash, 3.2, as apple_tests.sh.
cd "$(dirname "$0")/.." || exit 2

APP_ID=com.myoun.anicel
WORKFLOW=.github/workflows/app-stores.yml
# Where the archives stay, with the symbols a crash report is read by. The
# last three numbers' are kept: one is about a gigabyte.
KEPT="${ANICEL_RELEASE_OUT:-$HOME/anicel-release-out}"

tell() {
  echo "$1"
  [ -n "$CARD" ] || return 0
  mkdir -p build
  printf '{"id":"%s","from":"검증/맥","to":"관제","note":"%s"}\n' "$CARD" "$1" > build/apple-release-told.jsonl
  bash tool/run.sh board_say "$ANICEL_BOARD" build/apple-release-told.jsonl \
    || echo "apple_release: ⚠️the board was not told" >&2
}

# Why this checkout is not one to build a release from, or nothing.
unfit() {
  local commit=$1 tree=$2 wanted here
  [ "$(uname)" = Darwin ] || { echo "not a Mac"; return; }
  [ -z "$(git status --porcelain)" ] || { echo "the checkout holds more than the commit"; return; }
  [ -n "$(git branch -r --contains "$commit" --list 'origin/*')" ] \
    || { echo "origin does not hold the commit"; return; }
  wanted="$(sed -n "s/^  FLUTTER_VERSION: '\(.*\)'.*/\1/p" "$WORKFLOW")"
  here="$(flutter --version --machine | plutil -extract frameworkVersion raw -)"
  [ "$wanted" = "$here" ] || { echo "Flutter here is $here and the builds take $wanted"; return; }
  [ -n "$(git ls-remote origin "refs/apple-tests/$tree")" ] \
    || echo "the Apple tests are not green on these files"
}

# ios | macos: Flutter's build, then Xcode's archive of it.
archive() {
  local platform=$1 number=$2 out=$3
  case "$platform" in
    ios) bash tool/release_build.sh ios "$number" --no-codesign ;;
    macos) bash tool/release_build.sh macos "$number" ;;
  esac || return 1
  xcodebuild archive -workspace "$platform/Runner.xcworkspace" -scheme Runner \
    -configuration Release -destination "generic/platform=$(sdk_name "$platform")" \
    -archivePath "$out/$platform.xcarchive" CODE_SIGNING_ALLOWED=NO
}
sdk_name() { case "$1" in ios) echo iOS ;; macos) echo macOS ;; esac; }

# What the archived app of $1 in $2 says of itself, a line for each thing that
# is not the number $3, the commit $4 or what the project asks for. Nothing:
# it is the one meant.
wrong_in() {
  local platform=$1 app plist binary number=$3 commit=$4 least key target
  app="$(find "$2/$platform.xcarchive/Products/Applications" -maxdepth 1 -name '*.app' | head -n 1)"
  [ -n "$app" ] || { echo "no app in the archive"; return; }
  case "$platform" in
    ios) plist="$app/Info.plist"; binary="$app/Frameworks/App.framework/App"
      key=MinimumOSVersion; target=IPHONEOS_DEPLOYMENT_TARGET ;;
    macos) plist="$app/Contents/Info.plist"; binary="$app/Contents/Frameworks/App.framework/App"
      key=LSMinimumSystemVersion; target=MACOSX_DEPLOYMENT_TARGET ;;
  esac
  says() {
    local got
    got="$(plutil -extract "$1" raw "$plist" 2>/dev/null)" || got=
    [ "$got" = "$2" ] || echo "$1 is [$got], not [$2]"
  }
  says CFBundleIdentifier "$APP_ID"
  says CFBundleVersion "$number"
  says CFBundleShortVersionString "$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)"
  least="$(sed -n "s/.*$target = \(.*\);/\1/p" "$platform/Runner.xcodeproj/project.pbxproj" | sort -u)"
  says "$key" "$least"
  # The stamp a feedback form reads (tool/release_build.sh).
  grep -aq "$commit" "$binary" || echo "the commit $commit is not in the app"
  [ "$platform" != macos ] || case " $(lipo -archs "$binary") " in
    *" x86_64 "*) case " $(lipo -archs "$binary") " in *" arm64 "*) ;; *) echo "no arm64 in the Mac app" ;; esac ;;
    *) echo "no x86_64 in the Mac app" ;;
  esac
}

build() {
  local number=$1 commit tree head why out platform from took wrong answer=built said=
  CARD=$2
  case "$number" in ''|*[!0-9]*) echo "usage: apple_release.sh build <N> [<card>]" >&2; return 2 ;; esac
  commit="$(git rev-parse HEAD)" && tree="$(git rev-parse 'HEAD^{tree}')" || return 2
  head="n=$number tree=$tree commit=$commit"
  why="$(unfit "$commit" "$tree")"
  [ -z "$why" ] || { tell "apple-release unmeasured $head — $why"; return 2; }
  # A Mac that sleeps in the middle stands the clock the round waits by.
  caffeinate -ims -w $$ &
  tell "apple-release begun $head"
  out="$KEPT/$number"
  rm -rf "$out" && mkdir -p "$out" || return 2
  flutter pub get --offline > "$out/pub.log" 2>&1 \
    || { tell "apple-release unmeasured $head — a package is not on this Mac"; return 2; }
  for platform in ios macos; do
    from=$(date +%s)
    if archive "$platform" "$number" "$out" > "$out/$platform.log" 2>&1; then
      wrong="$(wrong_in "$platform" "$out" "$number" "$(git rev-parse --short=7 HEAD)")"
    else
      wrong="it did not build"
    fi
    took=$(($(date +%s) - from))
    if [ -z "$wrong" ]; then
      said="$said · ✅ $platform ${took}s"
    else
      answer=red
      echo "$platform: $wrong"
      said="$said · ❌ $platform ${took}s ($(echo "$wrong" | tr '\n' ' ' | tr -cd 'A-Za-z0-9 ._()[],-'))"
    fi
  done
  [ "$(git rev-parse HEAD)" = "$commit" ] \
    || { tell "apple-release unmeasured $head — the checkout moved to another commit meanwhile"; return 2; }
  tell "apple-release $answer $head$said · not signed · $(xcodebuild -version | tr '\n' ' ' | tr -cd 'A-Za-z0-9 .')"
  ls -1d "$KEPT"/[0-9]* | sort -t/ -k"$(($(echo "$KEPT" | tr -cd / | wc -c) + 2))" -n | sed '$d' | sed '$d' | sed '$d' \
    | while read -r old; do rm -rf "$old"; done
  [ $answer = built ]
}

case "$1" in
build) shift; build "$@" ;;
*) echo "usage: apple_release.sh build <N> [<card>]" >&2; exit 2 ;;
esac
