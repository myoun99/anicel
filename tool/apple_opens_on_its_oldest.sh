#!/usr/bin/env bash
# DOES AN APP OPEN ON THE OLDEST macOS OR iOS IT SAYS IT RUNS ON — asked of
# the app as it was built, on a Mac: every symbol the libraries in it cannot
# open without, against when the SDK's headers say the OS got it.
#
#   bash tool/apple_opens_on_its_oldest.sh <App.app>...
#
# Exit 0 when each does, 1 when one does not, 2 for a question it cannot take.
#
# 🔬검증/맥 2026-12-29 (card the-mac-app-says-macos-12-and-three-of-its-
# libraries-say-13): the public 1.0.0 says macOS 12 and holds an engine that
# asks CoreAudio for AudioHardwareCreateProcessTap, which came with 14.2. It
# is called by nothing of ours — but bound as the library is opened, so a Mac
# before 14.2 finds no such symbol and opens no engine. No machine here is
# old enough to show it, GitHub's included.
#
# ⚠️What it cannot see: a class or a method looked up by its name as the app
# runs (objc2's), and a weak symbol called with no question first.
# ⛔A symbol no header declares is counted and named, not red: the
# compiler's own, and Swift's, which its compiler guards.
#
# It runs on the Mac's own bash, 3.2.
set -u
[ "$(uname -s)" = Darwin ] || {
  echo "apple_opens_on_its_oldest: not a Mac" >&2
  exit 2
}
[ $# -gt 0 ] || {
  echo "apple_opens_on_its_oldest: name an app" >&2
  exit 2
}
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
RED=0

# Every library and program in the app $1.
binaries_in() {
  find "$1" -type f ! -path '*/flutter_assets/*' ! -path '*/_CodeSignature/*' \
    \( -path '*/Contents/MacOS/*' -o -name '*.dylib' -o -path '*.framework/*' \
    -o -path "$1/$2" \) | while IFS= read -r file; do
    lipo -archs "$file" >/dev/null 2>&1 && printf '%s\n' "$file"
  done
}

# "<symbol> <the library it is of>" for each that $1 cannot open without.
bound_by() {
  local arch
  for arch in $(lipo -archs "$1"); do
    nm -arch "$arch" -um "$1" 2>/dev/null
  done | sed -n 's/^ *(undefined) external \([^ ]*\) .*(from \([^)]*\)).*/\1 \2/p' \
    | sort -u
}

# Whether the header $1 can be read by itself.
reads_alone() {
  printf '#import <%s>\n' "$1" > "$W/alone.m"
  "${CLANG[@]}" -w "$W/alone.m" >/dev/null 2>&1
}

# Leaves out of $W/headers those of usr/include that cannot be read beside the
# rest. 🔬The Mac's 27.3: NSSystemDirectories.h defines again what Foundation
# has defined, and each is read by itself (검증/맥 2026-12-29).
drop_what_clashes() {
  while :; do
    sed 's/.*/#import <&>/' "$W/headers" > "$W/together.m"
    "${CLANG[@]}" -ferror-limit=0 -w "$W/together.m" > "$W/said" 2>&1 && return
    sed -n 's|^.*/usr/include/\([^:]*\):[0-9]*:[0-9]*: .*error:.*|\1|p' "$W/said" \
      | sort -u > "$W/clashing"
    # None to leave out: what is wrong is said where the names are asked.
    [ -s "$W/clashing" ] || return
    grep -vxF -f "$W/clashing" "$W/headers" > "$W/kept"
    cmp -s "$W/kept" "$W/headers" && return
    mv "$W/kept" "$W/headers"
  done
}

# The program that takes the address of every name in $W/names, over the
# headers in $W/headers.
asks() {
  sed 's/.*/#import <&>/' "$W/headers"
  awk '
    sub(/^OBJC_CLASS_\$_/, "") { printf "void u%d(void) { (void)[%s class]; }\n", NR, $0; next }
    { printf "void u%d(void) { (void)&(%s); }\n", NR, $0 }' "$W/names"
}

for app in "$@"; do
  app="${app%/}"
  if [ -f "$app/Contents/Info.plist" ]; then
    plist="$app/Contents/Info.plist" key=LSMinimumSystemVersion
    sdk=macosx os=macos name=macOS
  else
    plist="$app/Info.plist" key=MinimumOSVersion
    sdk=iphoneos os=ios name=iOS
  fi
  oldest="$(plutil -extract "$key" raw "$plist" 2>/dev/null)" || oldest=
  program="$(plutil -extract CFBundleExecutable raw "$plist" 2>/dev/null)" || program=
  if [ -z "$oldest" ] || [ -z "$program" ]; then
    echo "apple_opens_on_its_oldest: $app says no $key — not an app" >&2
    exit 2
  fi
  root="$(xcrun --sdk "$sdk" --show-sdk-path)"
  CLANG=(xcrun --sdk "$sdk" clang -fsyntax-only -isysroot "$root" -target "arm64-apple-$os$oldest")

  : > "$W/bound"
  binaries_in "$app" "$program" > "$W/binaries"
  while IFS= read -r file; do
    bound_by "$file" | sed "s|\$| ${file##*/}|" >> "$W/bound"
  done < "$W/binaries"
  if ! [ -s "$W/bound" ]; then
    echo "apple_opens_on_its_oldest: $app binds nothing — it was not read" >&2
    exit 2
  fi

  # The C name of each: one underscore off, and a variant's `$…`. Swift's and
  # C++'s have no header to ask here.
  awk '{ print $1 }' "$W/bound" | sort -u | sed 's/^_//' \
    | grep -vE '^\$s|^_Z|^OBJC_(METACLASS|IVAR|EHTYPE)_' \
    | sed '/^OBJC_CLASS_/!s/\$.*//' | sort -u > "$W/names"
  sed 's/^OBJC_CLASS_\$_//' "$W/names" > "$W/words"

  # The headers that write any of those names: each library's own framework's,
  # and the system's — those that can be read by themselves.
  {
    awk '{ print $2 }' "$W/bound" | sort -u | while IFS= read -r library; do
      heads="$root/System/Library/Frameworks/$library.framework/Headers"
      [ -d "$heads/" ] && ( cd "$heads" && grep -rlwF -f "$W/words" . ) \
        | sed "s|^\./|$library/|"
    done
    ( cd "$root/usr/include" && grep -lwF -f "$W/words" ./*.h malloc/*.h mach/*.h \
      os/*.h dispatch/*.h objc/*.h pthread/*.h sys/*.h 2>/dev/null ) | sed 's|^\./||'
  } | grep '\.h$' | sort -u > "$W/written"
  : > "$W/headers"
  while IFS= read -r header; do
    reads_alone "$header" && printf '%s\n' "$header" >> "$W/headers"
  done < "$W/written"
  drop_what_clashes

  # Once for the names no header declares, and once more without them: a
  # program with an error in it may be told of nothing else.
  asks > "$W/asks.m"
  "${CLANG[@]}" -ferror-limit=0 -w "$W/asks.m" > "$W/said" 2>&1
  sed -n 's|^[^:]*asks\.m:\([0-9]*\):.*error:.*|\1|p' "$W/said" | sort -un > "$W/lines"
  awk 'FILENAME == ARGV[1] { bad[$1]; next } !(FNR in bad)' "$W/lines" "$W/asks.m" > "$W/asked.m"
  if ! "${CLANG[@]}" -Wno-everything -Wunguarded-availability \
    -Wunguarded-availability-new "$W/asked.m" > "$W/said" 2>&1; then
    echo "apple_opens_on_its_oldest: the headers of $sdk could not be read:" >&2
    grep 'error:' "$W/said" | head -5 >&2
    exit 2
  fi
  sed -n "s/.*warning: '\([^']*\)' is only available on \(.*\) or newer.*/\1 \2/p" "$W/said" \
    | sort -u > "$W/newer"

  names="$(grep -c . "$W/names")"
  unasked="$(grep -c . "$W/lines")"
  if [ "$((names - unasked))" -lt 1 ]; then
    echo "apple_opens_on_its_oldest: no header declares one of $names names — nothing was asked" >&2
    exit 2
  fi
  echo "== $app — $name $oldest, $(grep -c . "$W/binaries") files, $names names, $unasked no header declares"
  awk 'FILENAME == ARGV[1] { bad[$1]; next } FNR in bad' "$W/lines" "$W/asks.m" \
    | sed -n 's/.*&(\(.*\)); }.*/\1/p; s/.*(void)\[\(.*\) class\].*/\1/p' | tr '\n' ' '
  echo
  if [ -s "$W/newer" ]; then
    RED=1
    while read -r symbol since; do
      holders="$(awk -v a="_$symbol" -v b="_OBJC_CLASS_\$_$symbol" \
        '$1 == a || $1 == b || index($1, a "$") == 1 { print $3 }' "$W/bound" | sort -u | tr '\n' ' ')"
      echo "❌ $symbol came with $since — ${holders% } does not open before it"
    done < "$W/newer"
  else
    echo "✅ nothing in it asks for what $name $oldest lacks"
  fi
done
exit "$RED"
