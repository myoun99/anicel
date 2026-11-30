#!/usr/bin/env bash
# lay_android.sh on a made-up baked out folder, by hand:
#
#   bash tool/flutter_engine/lay_android_test.sh
#
# Each case says what it checks; the run ends `lay_android_test: N passed`
# or names the first that failed.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
lay="$here/lay_android.sh"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
passed=0

fail() {
  echo "lay_android_test: FAILED — $1" >&2
  exit 1
}

pom_of() { # <artifactId> <version>
  cat <<EOF
<project>
  <groupId>io.flutter</groupId>
  <artifactId>$1</artifactId>
  <version>$2</version>
  <dependencies>
    <dependency>
      <groupId>androidx.annotation</groupId>
      <artifactId>annotation</artifactId>
      <version>1.9.1</version>
    </dependency>
  </dependencies>
</project>
EOF
}

sdk="$scratch/sdk"
mkdir -p "$sdk/bin/cache"
echo "06a2e2a1stamp" > "$sdk/bin/cache/engine.stamp"
patch=$(tr -d '[:space:]' < "$here/android_patch")
want="1.0.0-06a2e2a1stamp-anicel.$patch"

out="$scratch/out_release"
mkdir -p "$out"
for name in flutter_embedding_release arm64_v8a_release; do
  pom_of "$name" "1.0.0-9584c6713b" > "$out/$name.pom"
  echo "jar of $name" > "$out/$name.jar"
done
echo "sources" > "$out/flutter_embedding_release-sources.jar"
root="$scratch/maven"

# 1 — each module under the patched name, its pom's own version written
# over and its dependencies' left as they were.
bash "$lay" "$out" "$sdk" "$root" > /dev/null || fail "a whole mode was refused"
for name in flutter_embedding_release arm64_v8a_release; do
  dir="$root/io/flutter/$name/$want"
  [ -f "$dir/$name-$want.jar" ] || fail "no $name jar under $want"
  grep -q "<version>$want</version>" "$dir/$name-$want.pom" ||
    fail "$name's pom does not name $want"
  grep -q "1.0.0-9584c6713b" "$dir/$name-$want.pom" &&
    fail "$name's pom still names the baked version"
  grep -q "<version>1.9.1</version>" "$dir/$name-$want.pom" ||
    fail "$name's dependency version changed"
done
passed=$((passed + 1))

# 2 — nothing is left beside a laid mode, and laying again replaces it.
ls "$root/io/flutter/arm64_v8a_release" | grep -q laying &&
  fail "a .laying folder was left"
echo "jar again" > "$out/arm64_v8a_release.jar"
bash "$lay" "$out" "$sdk" "$root" > /dev/null || fail "laying again failed"
grep -q "jar again" \
  "$root/io/flutter/arm64_v8a_release/$want/arm64_v8a_release-$want.jar" ||
  fail "laying again kept the old jar"
passed=$((passed + 1))

# 3 — a mode with one of its two modules is refused, and lays nothing new.
half="$scratch/out_half"
mkdir -p "$half"
pom_of flutter_embedding_debug "1.0.0-9584c6713b" > "$half/flutter_embedding_debug.pom"
echo jar > "$half/flutter_embedding_debug.jar"
bash "$lay" "$half" "$sdk" "$scratch/maven_half" > /dev/null 2>&1 &&
  fail "half a mode was laid without a word"
[ -e "$scratch/maven_half" ] && fail "half a mode laid its one module"
passed=$((passed + 1))

# 4 — a pom with no jar beside it is refused.
nojar="$scratch/out_nojar"
mkdir -p "$nojar"
pom_of flutter_embedding_debug "1.0.0-9584c6713b" > "$nojar/flutter_embedding_debug.pom"
pom_of arm64_v8a_debug "1.0.0-9584c6713b" > "$nojar/arm64_v8a_debug.pom"
echo jar > "$nojar/flutter_embedding_debug.jar"
bash "$lay" "$nojar" "$sdk" "$scratch/maven_nojar" > /dev/null 2>&1 &&
  fail "a pom with no jar was laid"
[ -e "$scratch/maven_nojar" ] && fail "a mode missing a jar laid the other"
passed=$((passed + 1))

# 5 — another ABI's bake lays its own library beside the embedding.
x64="$scratch/out_x64"
mkdir -p "$x64"
for name in flutter_embedding_release x86_64_release; do
  pom_of "$name" "1.0.0-9584c6713b" > "$x64/$name.pom"
  echo "jar of $name" > "$x64/$name.jar"
done
bash "$lay" "$x64" "$sdk" "$root" > /dev/null || fail "an x86_64 bake was refused"
[ -f "$root/io/flutter/x86_64_release/$want/x86_64_release-$want.jar" ] ||
  fail "no x86_64 library under $want"
passed=$((passed + 1))

# A mv that refuses the rename its first $refusals times, as the Dropbox
# folder did on the 0008 bake (2026-11-24).
shim="$scratch/shim"
mkdir -p "$shim"
cat > "$shim/mv" <<'EOF'
#!/usr/bin/env bash
count="$SHIM_COUNT"
n=$(( $(cat "$count" 2> /dev/null || echo 0) + 1 ))
echo "$n" > "$count"
if [ "$n" -le "$SHIM_REFUSALS" ]; then
  echo "mv: cannot move '$1' to '$2': Permission denied" >&2
  exit 1
fi
exec /bin/mv "$@"
EOF
chmod +x "$shim/mv"

# 6 — a rename refused a few times is tried again, and lays the mode.
refused="$scratch/maven_refused"
PATH="$shim:$PATH" SHIM_COUNT="$scratch/count6" SHIM_REFUSALS=3 \
  LAY_TRIES=5 LAY_PAUSE=0 bash "$lay" "$out" "$sdk" "$refused" \
  > /dev/null 2>&1 || fail "a rename refused three times was not tried again"
[ -f "$refused/io/flutter/flutter_embedding_release/$want/flutter_embedding_release-$want.jar" ] ||
  fail "the module whose rename was refused was not laid"
[ -f "$refused/io/flutter/arm64_v8a_release/$want/arm64_v8a_release-$want.jar" ] ||
  fail "the module after the refused one was not laid"
passed=$((passed + 1))

# 7 — a rename refused every time dies naming the folder and the refusal,
# and leaves what it wrote beside its place.
stuck="$scratch/maven_stuck"
said=$(PATH="$shim:$PATH" SHIM_COUNT="$scratch/count7" SHIM_REFUSALS=99 \
  LAY_TRIES=3 LAY_PAUSE=0 bash "$lay" "$out" "$sdk" "$stuck" 2>&1) &&
  fail "a rename refused every time was laid without a word"
echo "$said" | grep -q "could not be renamed to .* in 3 tries: mv: cannot move .*Permission denied" ||
  fail "the death did not say what was refused: $said"
echo "$said" | grep -q "holds it\|held by" ||
  fail "the death did not say who holds it: $said"
[ "$(cat "$scratch/count7")" -eq 3 ] || fail "not tried the three times asked"
[ -f "$stuck/io/flutter/flutter_embedding_release/$want.laying/flutter_embedding_release-$want.jar" ] ||
  fail "the folder whose rename was refused was not left as it is"
passed=$((passed + 1))

echo "lay_android_test: $passed passed"
