#!/usr/bin/env bash
# DOES AN APP OPEN ON THE OLDEST macOS OR iOS IT SAYS IT RUNS ON — asked of
# the app as it was built, on a Mac: every symbol the libraries in it cannot
# open without, against when the SDK's headers say the OS got it, and the
# lowest OS each of them was built for.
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
# 🚨AND NONE IS BUILT FOR A LATER ONE: 검증/맥 opened the engine on macOS
# 12.6 the same day, and it opened by no try of three — built for 13, as
# Flutter asks, it takes for given all that came with 13, and asked that Mac
# for Metal 3.0. Built for 12.0 it opened. ↩️The app says 15 since that day
# (card the-lowest-os-follows-the-security-updates), later than Flutter asks.
#
# ⚠️What it cannot see: a class or a method looked up by its name as the app
# runs (objc2's), and a weak symbol called with no question first.
# ⛔A symbol no header declares is counted and named, not red: the
# compiler's own, and Swift's, which its compiler guards.
#
# It runs on the Mac's own bash, 3.2.
set -u
# 🚨THE HEADERS ARE READ IN ONE ORDER ON EVERY MAC, the frameworks' before the
# system's: expat_config.h makes a macro of VERSION, sys/dtrace.h one of
# proc_t, and what is read after them breaks on it. ↩️Sorted as the Mac's
# language sorts, they came before IOKit on GitHub's and after it on the
# user's (검증/맥 2026-12-31): one commit was red there and green here.
export LC_ALL=C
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

# The latest of the lowest OSes the file $1 was built for, one an arch.
built_for() {
  otool -arch all -l "$1" 2>/dev/null | awk '
    $1 == "cmd" { min = $2 ~ /^LC_VERSION_MIN_/ }
    $1 == "minos" || (min && $1 == "version") { print $2 }' \
    | sort -t. -k1,1n -k2,2n -k3,3n | tail -1
}

# Whether the version $1 is later than $2.
is_later() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    split(a, x, "."); split(b, y, ".")
    for (i = 1; i <= 3; i++) if (x[i] + 0 != y[i] + 0) exit !(x[i] + 0 > y[i] + 0)
    exit 1 }'
}

# Whether the header $1 can be read by itself.
reads_alone() {
  printf '#import <%s>\n' "$1" > "$W/alone.m"
  "${CLANG[@]}" -w "$W/alone.m" >/dev/null 2>&1
}

# Leaves out of $W/headers, one by one, what cannot be read after those before
# it, and names each in $W/left. 🔬The Mac's 27.3: NSSystemDirectories.h
# defines again what Foundation has defined, and each is read by itself
# (검증/맥 2026-12-29).
#
# 🚨THE ONE THE LIST NAMES, by clang's "In file included from": the error may
# stand in a header that one reads, and in a framework's as in the system's.
# ↩️Left out by where the error stood, and of usr/include alone, two clashes
# stayed in and nothing was asked at all (GitHub's Mac, 검증/맥 2026-12-31).
drop_what_clashes() {
  local line
  : > "$W/left"
  while :; do
    sed 's/.*/#import <&>/' "$W/headers" > "$W/together.m"
    "${CLANG[@]}" -w "$W/together.m" > "$W/said" 2>&1 && return
    line="$(awk '
      match($0, /\/together\.m:[0-9]+/) { at = substr($0, RSTART + 12, RLENGTH - 12) }
      /error:/ { print at; exit }' "$W/said")"
    # None to leave out: what is wrong is said where the names are asked.
    [ -n "$line" ] || return
    sed -n "${line}p" "$W/headers" >> "$W/left"
    sed "${line}d" "$W/headers" > "$W/kept"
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
  if [ -s "$W/left" ]; then
    echo "⚠️headers left out, which clash with those before them: $(tr '\n' ' ' < "$W/left")"
  fi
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

  later=0
  while IFS= read -r file; do
    library="${file##*/}" built="$(built_for "$file")"
    if [ -z "$built" ]; then
      echo "apple_opens_on_its_oldest: $library says no OS it was built for" >&2
      exit 2
    fi
    is_later "$built" "$oldest" || continue
    later=1
    echo "❌ $library is built for $name $built — it takes for given what $oldest lacks"
  done < "$W/binaries"
  if [ "$later" = 1 ]; then
    RED=1
  else
    echo "✅ nothing in it is built for later than $name $oldest"
  fi
done
exit "$RED"
