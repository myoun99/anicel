#!/bin/bash
# The two store apps — iPhone and iPad, and the Mac's — built on a Mac of
# ours as app-stores.yml builds them on GitHub's.
#
#   /bin/bash tool/apple_release.sh build <N> [<card>]   both archived, signed
#                                      by nobody, and read from the inside;
#                                      with a card, told on the board
#   /bin/bash tool/apple_release.sh stand <N> [<card>]   both signed for the
#                                      stores, as an .ipa and a .pkg, and read
#   /bin/bash tool/apple_release.sh send <N> <card>      what stands, to App
#                                      Store Connect
#
# 🗣️유저 2027-01-01 「응 맥북으로 배포용 빌드 지어보는거부터 시작하자」 (card
# the-apple-release-builds-are-made-on-the-users-mac, where the whole way is
# drawn). ⛔STAND AND SEND ARE OFF, below, and go on by a commit once the user
# has said so for each: signing for the stores can mint a certificate on their
# account, and what is sent cannot be taken back.
#
# HOW IT SIGNS: by the account Xcode is signed in to, and no key of the
# stores' is kept on this Mac. The archive is signed for development and the
# export for distribution, by a certificate Apple keeps (검증/맥 2027-01-01:
# the iPhone's came out so, beside GitHub's own, which stood). An archive
# signed by nobody holds none of the app's entitlements, so what `build`
# leaves is never exported.
# HOW IT SENDS: the same archive exported once more with Xcode's upload — the
# one way without a key. ⛔Only where both stood here, and the round has not
# taken the number back: it reads the board last, and a board that does not
# answer is a no.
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
# `apple-release begun | built | stands | sent | red | unmeasured n=<N> tree=…
# commit=…`. Exit codes: 0 built, stands or sent · 1 red · 2 unmeasured.
# ⚠️The Mac's own bash, 3.2, as apple_tests.sh.
cd "$(dirname "$0")/.." || exit 2

# The user's word, one by one: yes or no.
# Signing: 🗣️유저 2027-01-01, card the-apple-release-builds-are-made-on-the-
# users-mac-Q2.
MAY_STAND=yes
MAY_SEND=no

APP_ID=com.myoun.anicel
# One line, the developer team: outside the repository, which calls it a
# secret.
TEAM_FILE="$HOME/.anicel-release-team"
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

# ios | macos: Flutter's build, then Xcode's archive of it — signed for
# development where $4 is a team, and by nobody where it is empty.
archive() {
  local platform=$1 number=$2 out=$3 team=$4 signing
  case "$platform" in
    ios) bash tool/release_build.sh ios "$number" --no-codesign ;;
    macos) bash tool/release_build.sh macos "$number" ;;
  esac || return 1
  # The Mac project's own identity is "-", which no team signs by.
  if [ -z "$team" ]; then signing=(CODE_SIGNING_ALLOWED=NO)
  else signing=("DEVELOPMENT_TEAM=$team" CODE_SIGN_STYLE=Automatic "CODE_SIGN_IDENTITY=Apple Development"); fi
  xcodebuild archive -workspace "$platform/Runner.xcworkspace" -scheme Runner \
    -configuration Release -destination "generic/platform=$(sdk_name "$platform")" \
    -archivePath "$out/$platform.xcarchive" "${signing[@]}"
}
sdk_name() { case "$1" in ios) echo iOS ;; macos) echo macOS ;; esac; }

# What the app of $1 in the folder $2 says of itself, a line for each thing
# that is not the number $3, the commit $4 or what the project asks for.
# Nothing: it is the one meant.
app_in() { find "$1" -maxdepth 3 -name '*.app' -not -path '*.app/*' | head -n 1; }
wrong_in() {
  local platform=$1 app plist binary number=$3 commit=$4 least key target
  app="$(app_in "$2")"
  [ -n "$app" ] || { echo "no app in $2"; return; }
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

# The archive of $1 in $2 exported for the stores, as $4 (export: a file in
# $2/$1 · upload: to App Store Connect), by the team $3.
export_it() {
  local platform=$1 out=$2 team=$3 destination=$4 plist
  plist="$out/$platform-$destination.plist"
  cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$destination</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$team</string>
<key>manageAppVersionAndBuildNumber</key><false/>
<key>uploadSymbols</key><true/>
</dict></plist>
PLIST
  xcodebuild -exportArchive -archivePath "$out/$platform.xcarchive" \
    -exportPath "$out/$platform" -exportOptionsPlist "$plist" -allowProvisioningUpdates
}

# What is wrong with the .ipa or .pkg of $1 in $2, as wrong_in says it of the
# app inside, and of its signature.
wrong_in_the_file() {
  local platform=$1 out=$2 opened="$2/$1-opened" file app held key
  rm -rf "$opened"
  case "$platform" in
    ios) file="$(ls "$out/ios"/*.ipa 2>/dev/null | head -n 1)"
      ditto -x -k "$file" "$opened" || { echo "no .ipa that opens"; return; } ;;
    macos) file="$(ls "$out/macos"/*.pkg 2>/dev/null | head -n 1)"
      pkgutil --check-signature "$file" | grep -q 'Mac Developer Installer\|Installer Distribution' \
        || echo "the package is not signed to be installed by the store"
      pkgutil --expand-full "$file" "$opened" || { echo "no .pkg that opens"; return; } ;;
  esac
  wrong_in "$platform" "$opened" "$3" "$4"
  app="$(app_in "$opened")"
  codesign --verify --deep --strict "$app" || echo "its signature does not hold"
  codesign -dvv "$app" 2>&1 | grep -q '^Authority=Apple Distribution' \
    || echo "it is not signed for distribution"
  held="$(codesign -d --entitlements - --xml "$app" 2>/dev/null)"
  [ "$(echo "$held" | plutil -extract get-task-allow raw - 2>/dev/null)" != true ] \
    || echo "a debugger may attach to it"
  [ "$platform" = macos ] || return 0
  for key in $(sed -n 's/.*<key>\(.*\)<\/key>.*/\1/p' macos/Runner/Release.entitlements); do
    case "$held" in *"<key>$key</key>"*) ;; *) echo "it lost $key" ;; esac
  done
}

send() {
  local number=$1 out="$KEPT/$1" commit tree head team told platform
  CARD=$2
  [ -n "$CARD" ] || { echo "usage: apple_release.sh send <N> <card>" >&2; return 2; }
  [ ! -e "$out/stands" ] || read -r tree commit < "$out/stands"
  head="n=$number tree=$tree commit=$commit"
  not_sent() { tell "apple-release unmeasured $head — $1, nothing sent"; }
  [ "$MAY_SEND" = yes ] || { not_sent "sending is not allowed yet"; return 2; }
  [ -n "$commit" ] || { not_sent "both do not stand here"; return 2; }
  team="$(cat "$TEAM_FILE" 2>/dev/null)"
  told="$(bash tool/run.sh board_ask "$ANICEL_BOARD" "/api/records?since=$(/bin/date -v-2d +%FT%T)")" \
    || { not_sent "the board did not answer"; return 2; }
  case "$told" in *"apple-release withdrawn n=$number "*) not_sent "the round took the number back"; return 2 ;; esac
  # One that went stays gone: asked again after a stop, the other goes alone.
  for platform in ios macos; do
    [ ! -e "$out/$platform.sent" ] || continue
    if export_it "$platform" "$out" "$team" upload > "$out/$platform-upload.log" 2>&1; then
      date > "$out/$platform.sent"
    else
      tell "apple-release red $head — $platform was not taken · sent before it: $(ls "$out" | sed -n 's/\.sent$//p' | tr '\n' ' ')"
      return 1
    fi
  done
  tell "apple-release sent $head"
}

# Both apps archived — and, asked to `stand`, signed and exported to files.
build() {
  local goal=$1 number=$2 commit tree head why out platform from took wrong team= answer=built said= how="not signed"
  CARD=$3
  case "$number" in ''|*[!0-9]*) echo "usage: apple_release.sh $goal <N> [<card>]" >&2; return 2 ;; esac
  commit="$(git rev-parse HEAD)" && tree="$(git rev-parse 'HEAD^{tree}')" || return 2
  head="n=$number tree=$tree commit=$commit"
  why="$(unfit "$commit" "$tree")"
  if [ "$goal" = stand ]; then
    team="$(cat "$TEAM_FILE" 2>/dev/null)"
    [ -n "$team" ] || why="no team in $TEAM_FILE"
    [ "$MAY_STAND" = yes ] || why="signing is not allowed yet"
    answer=stands how="signed for the stores, nothing sent"
  fi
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
    if ! archive "$platform" "$number" "$out" "$team" > "$out/$platform.log" 2>&1; then
      wrong="it did not build"
    elif [ "$goal" = build ]; then
      wrong="$(wrong_in "$platform" "$out/$platform.xcarchive/Products" "$number" "$(git rev-parse --short=7 HEAD)")"
    elif ! export_it "$platform" "$out" "$team" export > "$out/$platform-export.log" 2>&1; then
      wrong="it was not signed for the store"
    else
      wrong="$(wrong_in_the_file "$platform" "$out" "$number" "$(git rev-parse --short=7 HEAD)" 2>/dev/null)"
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
  [ $answer != stands ] || echo "$tree $commit" > "$out/stands"
  tell "apple-release $answer $head$said · $how · $(xcodebuild -version | tr '\n' ' ' | tr -cd 'A-Za-z0-9 .')"
  ls -1d "$KEPT"/[0-9]* | sort -t/ -k"$(($(echo "$KEPT" | tr -cd / | wc -c) + 2))" -n | sed '$d' | sed '$d' | sed '$d' \
    | while read -r old; do rm -rf "$old"; done
  [ $answer != red ]
}

case "$1" in
build | stand) build "$@" ;;
send) shift; send "$@" ;;
*) echo "usage: apple_release.sh build | stand | send <N> [<card>]" >&2; exit 2 ;;
esac
