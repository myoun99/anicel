# WHAT THE ENGINE'S TESTS ANSWER TO, AND WHERE THEY WERE GREEN HERE — one
# reading for the land (tool/lane.sh) and for what is asked after it: the
# tests in plain release, and that they compile for Android. Sourced; it
# takes ROOT and MACHINE_FOLDER, and MACHINE where the machine has a name.

# What the crate's tests answer to: the crate, and what they read from
# outside the crate's tree — the ledger, the movies and the letters'
# clusters in test/fixtures, the fonts the app ships, and three Dart files a
# pin holds the Rust to. A lane that changed any of it pays refusal 8
# (crate_gate), and a green is kept for all of it (crate_input).
# 🗣️ONE LIST FOR BOTH (관제 2026-11-14, a-land-runs-the-crate-tests-the-
# lane-already-passed-here): both answer 「what do the crate's tests answer
# to」. ↩️Refusal 8 asked of the crate, the ledger and the fx SDK alone, so a
# lane that changed qa_tablet_bridge.dart — which native/pen's tests read —
# landed with no crate test run; two lists would part the same way again.
# ⛔A Rust test that reads one more file outside its tree is refused until
# it is here (a_land_takes_only_what_its_gates_measured_test.dart walks
# them), and one no test reads any more is no input: sdk/fx went when the
# spec 1 fx host did (fx-plugin-sdk-publish, 2026-12-02).
# ⚖️test/fixtures but one folder, not the files by name: two helpers of the
# crate's read a file there by a name handed to them, which no walk can
# list, so what is new there is an input till somebody says it is not.
# public_files are other programs' files the app's own readers are held to;
# two of them more, and no line of Rust, asked a land for an hour of engine
# tests (12-30, card a-public-sample-makes-the-gate-run-every-engine-test).
# The icons' font is the same (2027-01-01, card simple-icons-that-fill-when-
# on): no line of Rust names it, and new icons asked for that hour — while
# the letters' fonts beside it are what the engine's letters are read from.
# emptied_rows are thirteen files of the app that one test of the app opens
# (유저 2027-01-02, a-file-that-kept-a-deleted-rows-pictures-offers-them-back-Q1
# 「이 폴더는 엔진 시험의 재료에서 뺀다」); no line of Rust names them.
# ⚖️a_land_takes_only_what_its_gates_measured_test is red once a line of Rust
# spells the last name of one left out here. What it cannot see is a name put
# together from parts, or handed over by something that is not Rust.
CRATE_INPUTS=(packages/gpu_engine/rust test/fixtures assets/fonts
  lib/src/native/qa_pen_points.dart
  lib/src/native/qa_tablet_bridge.dart
  lib/src/services/audio/audio_resample_stream.dart
  ':!test/fixtures/public_files'
  ':!test/fixtures/emptied_rows'
  ':!assets/fonts/AnicelIcons.ttf')

# WHAT IS EACH PLATFORM'S OWN (tool/landing_steps.tsv, `touched`): whether
# what changed from $1 to $2 can answer otherwise there than here. Asked of
# the lines that changed and of the files they stand in — a source with no
# word of the platform is read by every compiler alike.
_engine_says() {  # _engine_says <from> <to> <words>: a source that changed says one
  [ -n "$(_engine_sayers "$@")" ]
}
_engine_sayers() {  # the same, by their names
  local file
  while IFS= read -r file; do
    if git -C "$ROOT" grep -qE "$3" "$1" -- "$file" 2>/dev/null \
      || git -C "$ROOT" grep -qE "$3" "$2" -- "$file" 2>/dev/null; then echo "$file"; fi
  done < <(git -C "$ROOT" diff --name-only "$1...$2" -- ':(glob)packages/gpu_engine/rust/**/*.rs' 2>/dev/null)
}
_changed() { ! git -C "$ROOT" diff --quiet "$@" 2>/dev/null; }

# Android: the engine's cfg for it, and what its compiler reads otherwise — a
# manifest, the lock, a build script, a line of C (the NDK's clang compiles
# libwebp). ⛔Not android/ itself: the compile asked here reads no line of
# it, and the PR's Android job builds the app.
android_touched() {
  _changed "$1...$2" -- ':(glob)packages/gpu_engine/rust/**/Cargo.toml' \
    packages/gpu_engine/rust/Cargo.toml packages/gpu_engine/rust/Cargo.lock \
    packages/gpu_engine/rust/rust-toolchain.toml packages/gpu_engine/rust/.cargo \
    ':(glob)packages/gpu_engine/rust/**/build.rs' \
    ':(glob)packages/gpu_engine/rust/**/*.c' ':(glob)packages/gpu_engine/rust/**/*.h' \
    || _engine_says "$1" "$2" '"android"'
}

# A Mac and an iPad: their two projects, and the engine's cfg for them.
apple_touched() {
  [ -n "$(apple_files "$1" "$2")" ]
}
apple_files() {  # what of it changed, by name
  git -C "$ROOT" diff --name-only "$1...$2" -- ios macos packages/gpu_engine/ios \
    packages/gpu_engine/macos packages/gpu_engine/darwin 2>/dev/null
  _engine_sayers "$1" "$2" '"(macos|ios|apple)"'
}

# Linux: the same of it.
linux_touched() {
  _changed "$1...$2" -- linux packages/gpu_engine/linux || _engine_says "$1" "$2" '"linux"'
}

# Whether a Mac was green on the Apple files the commit $1 holds: a commit it
# told the board it is green on, or a name under refs/apple-tests, that holds
# the same two projects and the same engine. ⚠️Those and not the whole tree: a
# lane is tested there as it stands, and lands rebased.
# ↩️By the names alone till 2027-01-02: somebody read each answer and pushed
# the name by hand, while the lane stood in the line.
apple_green() {
  local name from some
  APPLE_GREENS=()
  for from in apple_told apple_named; do
    mapfile -t some < <($from)
    for name in ${some[@]+"${some[@]}"}; do
      git -C "$ROOT" diff --quiet "$name" "$1" -- "${APPLES[@]}" 2>/dev/null && return 0
    done
    APPLE_GREENS+=(${some[@]+"${some[@]}"})
  done
  return 1
}
APPLES=(ios macos packages/gpu_engine)
APPLE_GREENS=()  # those [apple_green] asked, and was told no by
apple_told() {
  [ -z "${ANICEL_BOARD:-}" ] \
    || (cd "$ROOT" && bash tool/run.sh apple_answer "$ANICEL_BOARD" --greens 2>/dev/null) | tr -d '\r'
}
apple_named() {
  GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=Never timeout 60 git -C "$ROOT" fetch -q origin \
    '+refs/apple-tests/*:refs/apple-tests/*' 2>/dev/null
  git -C "$ROOT" for-each-ref --format='%(refname)' refs/apple-tests
}

# What keeps the nearest of them from being the commit $1's: that green,
# how many files of Apple's and the engine's are another's there, and the
# first of them. ↩️A lane a Mac had been green on was refused with no reason
# said, and it took two sessions to read that the trunk's engine had moved
# under it since (관제 2027-01-03).
apple_nearest() {
  local name files count near= least=
  for name in ${APPLE_GREENS[@]+"${APPLE_GREENS[@]}"}; do
    files="$(git -C "$ROOT" diff --name-only "$name" "$1" -- "${APPLES[@]}" 2>/dev/null)" || continue
    count="$(grep -c . <<<"$files")"
    [ -z "$least" ] || [ "$count" -lt "$least" ] || continue
    least="$count"
    near="$(git -C "$ROOT" log -1 --format='%h of %cd' --date=format:'%m-%d %H:%M' "$name"): $(head -n 5 <<<"$files" | tr '\n' ' ')"
  done
  [ -z "$near" ] || echo "the nearest a Mac was green on is another in $least file(s) — $near"
}

# What the crate's tests answer to at the commit $1, as one word: this
# machine (its GPU answers), its toolchain, and what they read as the commit
# holds it — or nothing where that cannot be told.
# 🚨ONE WAY OF COUNTING, FOR EVERY ASKER, AND ANOTHER WAY IS ANOTHER WORD:
# on 2027-01-01 the count changed in the morning, every green of that night
# stopped answering without a sound, and the landing that waited on them ran
# both builds again. A change here costs the next land its whole run —
# crate_last_green says so when it happens.
crate_input_at() {
  local index
  index="$(mktemp "${TMPDIR:-/tmp}/crate-input.XXXXXX")" || return 0
  {
    echo "${MACHINE:-trunk}"
    rustc -vV
    # Through an index of its own: `ls-tree` takes no path left out.
    GIT_INDEX_FILE="$index" git -C "$ROOT" read-tree "$1" \
      && GIT_INDEX_FILE="$index" git -C "$ROOT" ls-files --stage -- "${CRATE_INPUTS[@]}"
  } >"$index.says" 2>/dev/null \
    && git -C "$ROOT" hash-object --stdin <"$index.says"
  rm -f "$index" "$index.says" "$index.lock"
}

# The same of the checkout at $1 — or nothing while any of it holds an edit
# nobody committed, for then the commit is not what ran.
crate_input() {
  [ -z "$(git -C "$1" status --porcelain -- "${CRATE_INPUTS[@]}")" ] || return 0
  crate_input_at "$(git -C "$1" rev-parse HEAD)"
}

# Where this machine keeps the crate's greens.
crate_greens() { echo "$MACHINE_FOLDER/crate_greens.tsv"; }

# When the profile $2 was green here with the input $1, and what passed —
# or nothing.
crate_green() {
  [ -n "$1" ] || return 0
  grep -aF "$1 $2	" "$(crate_greens)" 2>/dev/null | tail -n 1 | cut -f2
}

# Keeps the profile $2 green with the input $1, $3 having passed at the
# commit $4. ⛔Only a green: a red is asked again, every time.
keep_crate_green() {
  [ -n "$1" ] || return 0
  mkdir -p "$MACHINE_FOLDER"
  printf '%s %s\t%s, %s\t%s\n' "$1" "$2" "$(date '+%Y-%m-%d %H:%M')" "$3" "$4" \
    >>"$(crate_greens)"
}

# Why the profile $1 is asked at the commit $2: the last commit it was green
# at here, and what changed since — so that a green that stopped answering
# for no change of anybody's says so.
crate_last_green() {
  local said at when changed count
  said="$(grep -aE "^[0-9a-f]+ $1	[^	]*	[0-9a-f]+$" "$(crate_greens)" 2>/dev/null | tail -n 1)"
  [ -n "$said" ] || return 0
  at="${said##*	}"
  when="$(printf '%s' "$said" | cut -f2)"
  git -C "$ROOT" cat-file -e "$at^{commit}" 2>/dev/null || return 0
  changed="$(git -C "$ROOT" diff --name-only "$at" "$2" -- "${CRATE_INPUTS[@]}" 2>/dev/null)"
  if [ -z "$changed" ]; then
    echo "lane: crate — ⚠️$1 was green at ${at:0:10} (${when%%,*}) and NOTHING its tests read" \
      "changed since: the toolchain did, or the way the input is counted (crate_input_at)"
    return 0
  fi
  count="$(printf '%s\n' "$changed" | wc -l | tr -d ' ')"
  echo "lane: crate — $1 was last green at ${at:0:10} (${when%%,*}); since then $count" \
    "file(s) changed: $(printf '%s\n' "$changed" | head -n 4 | tr '\n' ' ')$([ "$count" -le 4 ] || echo …)"
}
