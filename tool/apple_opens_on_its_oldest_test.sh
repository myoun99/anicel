#!/usr/bin/env bash
# What tool/apple_opens_on_its_oldest.sh says of an app that opens on the
# oldest macOS it names and of one that does not — over small apps made here,
# so on a Mac alone. Run by hand and by apple-engine-tests.yml (`bash
# tool/apple_opens_on_its_oldest_test.sh`); the suite spawns no process.
#
# 🚨THE WEAK ONE IS LINKED AS THE ENGINE IS (rust/build.rs): `-framework
# CoreAudio`, which a crate asks for, and then `-weak_framework CoreAudio`.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$HERE/tool/apple_opens_on_its_oldest.sh"
E="$(mktemp -d)"
trap 'rm -rf "$E"' EXIT
FAILS=0

is() {
  if [ "$2" = "$3" ]; then printf '  ok   %s\n' "$1"
  else printf '  FAIL %s — got [%s], want [%s]\n' "$1" "$2" "$3"; FAILS=$((FAILS + 1)); fi
}

# An app of macOS $1 whose one library is linked with the rest, for 12.0 or
# for $FOR.
app() {
  local oldest="$1"
  shift
  rm -rf "$E/A.app"
  mkdir -p "$E/A.app/Contents/MacOS" "$E/A.app/Contents/Frameworks"
  plutil -create xml1 "$E/A.app/Contents/Info.plist"
  plutil -insert LSMinimumSystemVersion -string "$oldest" "$E/A.app/Contents/Info.plist"
  plutil -insert CFBundleExecutable -string A "$E/A.app/Contents/Info.plist"
  # Declared here and not by the header, which would have the compiler bind
  # it weakly: a Rust crate's `extern` says nothing of when it came.
  printf 'extern int AudioHardwareCreateProcessTap(void *, void *);\nint tap(void) { return AudioHardwareCreateProcessTap(0, 0); }\n' > "$E/tap.c"
  # It binds one name strongly: an app that binds none was not read.
  printf '#include <stdio.h>\nint main(void) { return puts("A") < 0; }\n' > "$E/main.c"
  xcrun clang -mmacosx-version-min=12.0 "$E/main.c" -o "$E/A.app/Contents/MacOS/A" &&
    xcrun clang -dynamiclib -mmacosx-version-min="${FOR:-12.0}" "$E/tap.c" "$@" \
      -o "$E/A.app/Contents/Frameworks/tap.dylib"
}
asked() { /bin/bash "$SCRIPT" "$E/A.app" >"$E/out" 2>&1; RC=$?; }

echo "== a library that binds what came after the app's oldest"
app 12.0 -framework CoreAudio
asked
is "is red" "$RC" 1
is "and it is named, with the library" \
  "$(grep -c '^❌ AudioHardwareCreateProcessTap came with macOS 14.2 — tap.dylib' "$E/out")" 1

echo "== the same one, CoreAudio weak"
app 12.0 -framework CoreAudio -Wl,-weak_framework,CoreAudio
asked
is "opens" "$RC" 0

echo "== the same one, in an app that says 14.2"
app 14.2 -framework CoreAudio
asked
is "opens" "$RC" 0

echo "== the weak one, built for later than the app says"
FOR=13.0 app 12.0 -framework CoreAudio -Wl,-weak_framework,CoreAudio
asked
is "is red" "$RC" 1
is "and it is named" \
  "$(grep -c '^❌ tap.dylib is built for macOS 13.0' "$E/out")" 1
mv "$E/A.app/Contents/Frameworks/tap.dylib" "$E/A.app/Contents/Frameworks/sqlite3.dylib"
asked
is "a package's is said, not red" "$RC $(grep -c '^⚠️ sqlite3.dylib is built for' "$E/out")" "0 1"

echo "== what is not an app"
mkdir -p "$E/None.app"
/bin/bash "$SCRIPT" "$E/None.app" >/dev/null 2>&1
is "is refused, not green" "$?" 2

[ "$FAILS" -eq 0 ] || cat "$E/out"
echo
echo "== $FAILS failed"
exit "$FAILS"
