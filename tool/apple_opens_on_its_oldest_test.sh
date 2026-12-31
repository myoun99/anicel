#!/usr/bin/env bash
# What tool/apple_opens_on_its_oldest.sh says of an app that opens on the
# oldest macOS it names and of one that does not — over small apps made here,
# so on a Mac alone. Run by hand and by apple-engine-tests.yml (`bash
# tool/apple_opens_on_its_oldest_test.sh`); the suite spawns no process.
#
# The weak one is linked as an engine for older Macs would be: `-framework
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

# An SDK that is the Mac's and a framework more, Clash: each of its headers is
# read by itself, and after B.h the one a.h reads breaks on B's macro. Sorted
# as English is, a.h would come first.
echo "== two headers of a framework that clash"
real="$(xcrun --sdk macosx --show-sdk-path)"
frameworks="$E/sdk/System/Library/Frameworks"
mkdir -p "$frameworks/Clash.framework/Headers" "$E/bin"
ln -s "$real/usr" "$E/sdk/usr"
ln -s "$real"/SDKSettings.* "$E/sdk"
ln -s "$real"/System/Library/Frameworks/* "$frameworks"
heads="$frameworks/Clash.framework/Headers"
printf '#define VERSION "2.6.3"\nextern int clash_b(void);\n' > "$heads/B.h"
printf '#pragma once\nstruct clash { int VERSION; };\n' > "$heads/Within.h"
printf '#import <Clash/Within.h>\nextern int clash_a(void);\n' > "$heads/a.h"
printf '#!/bin/bash\ncase "$*" in\n*--show-sdk-path) echo "%s" ;;\n*) exec /usr/bin/xcrun "$@" ;;\nesac\n' \
  "$E/sdk" > "$E/bin/xcrun"
chmod +x "$E/bin/xcrun"
printf 'int clash_a(void) { return 1; }\nint clash_b(void) { return 2; }\n' > "$E/clash.c"
xcrun clang -dynamiclib -mmacosx-version-min=12.0 "$E/clash.c" -o "$E/clash.dylib" \
  -install_name /System/Library/Frameworks/Clash.framework/Clash
app 12.0 -framework CoreAudio
printf 'extern int clash_a(void), clash_b(void);\nint both(void) { return clash_a() + clash_b(); }\n' > "$E/both.c"
xcrun clang -dynamiclib -mmacosx-version-min=12.0 "$E/both.c" "$E/clash.dylib" \
  -o "$E/A.app/Contents/Frameworks/both.dylib"
PATH="$E/bin:$PATH" LC_ALL=en_US.UTF-8 asked
is "the rest is asked still" \
  "$RC $(grep -c '^❌ AudioHardwareCreateProcessTap came with macOS 14.2' "$E/out")" "1 1"
is "the one that breaks is left out, and named" \
  "$(sed -n 's/^⚠️headers left out.*: //p' "$E/out")" "Clash/a.h "

echo "== what is not an app"
mkdir -p "$E/None.app"
/bin/bash "$SCRIPT" "$E/None.app" >/dev/null 2>&1
is "is refused, not green" "$?" 2

[ "$FAILS" -eq 0 ] || cat "$E/out"
echo
echo "== $FAILS failed"
exit "$FAILS"
