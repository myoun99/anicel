#!/bin/bash
# THE LANE — one parallel line of work, from its own worktree to master.
#
#   bash tool/lane.sh open  <name>     a worktree + branch off master, ready to run
#   bash tool/lane.sh land  <name>     rebase onto master, run the gates, merge, clean up
#   bash tool/lane.sh land  <name> <name>…   a bundle: stacked, the gates once (A BUNDLE)
#   bash tool/lane.sh firm  <name> ["<what was run>"]   the lane is done: it lands by itself (A FIRM LANE); alone, the line
#   bash tool/lane.sh unfirm <name>    take it out of that line
#   bash tool/lane.sh analyze [whole]  analyze what this checkout's commits changed and what imports it, in the machine's line, and keep its green for `firm`; `whole`: everything, and a land finds it
#   bash tool/lane.sh gate  <name>     run the land's gates on a lane as it stands, and stamp it
#   bash tool/lane.sh hold "<why>" [<name>…]   nothing lands but the lanes named, till `unhold`; alone, what stands
#   bash tool/lane.sh unhold           lands go on
#   bash tool/lane.sh wide [stop|hold "<why>"|free]   the wide check landings begin by themselves: who began it — end it, begin none, begin them again
#   bash tool/lane.sh crate <name>     run the GPU engine crate's tests in the lane
#   bash tool/lane.sh engine <release|android> [<commit>]   the engine, asked of a commit after it landed, in the landing's own place
#   bash tool/lane.sh furnish <dir>    a worktree that is not a lane, made ready to run as `open` makes one
#   bash tool/lane.sh backup           copy the trunk and every open lane to the mirror
#   bash tool/lane.sh list             what is open right now
#   bash tool/lane.sh drop  <name>     throw a lane away (its commits go with it)
#   bash tool/lane.sh sweep            delete the empty shells left by Windows
#   bash tool/lane.sh sync             (away) make this machine's master the trunk's
#   bash tool/lane.sh send  <name>     (away) put a finished lane on the mirror
#   bash tool/lane.sh unsend <name>    (away) take that offer back
#   bash tool/lane.sh receive <machine>/<name>   take a sent lane, ready to land
#   bash tool/lane.sh incoming         what other machines sent that is not here
#   bash tool/lane.sh carry <version> <commit>…   take commits master holds onto release/<version>: picked, measured, pushed (CARRY)
#   bash tool/lane.sh carry <version> --wide      the wide check on release/<version>, from where it was cut
#
# 🚨WHY A SCRIPT AND NOT A PARAGRAPH. Round 8 ran ten lanes at once and every
# rule below was learned by breaking it. A paragraph is read once; this is read
# every time. The account is suspended, so origin is frozen and LOCAL master is
# the trunk — that is not a workaround to remember, it is what `open` does.
#
# ⛔THE NINE THINGS THIS REFUSES TO LET YOU DO (↩️seven of them now: 5 and
# 6 went with the C engine)
#
# 1. Run a git command in a worktree that is not one. Removing a worktree
#    fails on Windows whenever a file is locked, and it leaves the DIRECTORY
#    behind with no `.git` in it. `git -C <that path> rebase` then walks up and
#    rebases THE MAIN CHECKOUT — 2026-09-07, master was rebased that way and
#    came back through the reflog. Every command here checks `test -f "$P/.git"`
#    first, and a lane whose directory survives its removal is re-opened under a
#    NEW path rather than reused.
# 2. Delete a lane before its merge lands. `land` removes the worktree only
#    after `merge --ff-only` returns 0. A rebase conflict stops the whole thing
#    with the worktree intact — resolve it there and run `land` again.
# 3. Merge without measuring. `land` runs `flutter analyze` WITH NO ARGUMENTS
#    and `flutter test test/architecture` after the rebase and before the merge.
#    A merge that rebases cleanly can still not compile: two lanes touching the
#    two ENDS of one type are each green alone (2026-09-07, a required parameter
#    on one side and a fixture on the other). (Measured ONCE: a lane whose
#    gates passed on the very commit that merges is not measured a second
#    time — see MEASURED ONCE below.) Both run on what the lane resolved
#    from this machine's pub cache, and a package not there refuses the
#    land rather than being downloaded (resolve_offline says why).
# 4. Leave master behind. `land` fast-forwards master last, so the next lane
#    someone opens is based on what just landed.
# 5. ↩️Land C that nobody compiled — refused till the C engine went
#    (2026-11-13, what-still-runs-on-the-cpu). `flutter analyze` does not
#    read C, and the parity tests loaded whatever engine the lane was OPENED
#    with. 2026-09-09: a splice left `coverage = 1.0;` above qa_engine.c's
#    first line; MSVC warned and built, every test passed against the old
#    binary, and the iPad build (Apple clang) was the first thing to refuse
#    it, a day later. So a lane that touched the C had it built here —
#    every target, and once more in Debug where the generator held every
#    configuration (2026-10-13: cl D8016, which only Debug refused) — and
#    the parity subset run against what was just built (`lane.sh native`;
#    241 s from a clean directory, 2026-09-10).
# 6. ↩️Hand anyone an engine that was not built from the C beside it —
#    refused till the C engine went, the same day. Every build this file
#    ran stamped the name of the C it came from, and every place that put
#    an engine in a checkout asked: `open`, of the trunk before copying its
#    engine and of the copy in the lane; `land`, of the trunk once the
#    merge had moved it; `native` and `engine`. Five times in five days a
#    lane or the trunk had run its native pins against another checkout's
#    C (2026-09-09..13), each found by running the same files somewhere
#    else. Nothing here builds an engine now, or copies one.
#    ⚠️5 and 6 keep their numbers: 7 and 8 are what their messages, the
#    tests and the cards call them.
# 7. Land a lane that moved while its gates ran. The gates measure the
#    WORKING TREE; the merge takes COMMITS, and the worktree is removed with
#    --force right after it. 2026-09-30: while a land sat in `flutter
#    analyze`, its author fixed the very architecture test that was red — in
#    the lane, uncommitted. The gates measured the fix and passed, the merge
#    took the commits without it, the removal destroyed it, and master's
#    test/architecture, the gate every later land has to pass, stayed red
#    until a lane of its own repaired it (66e598ba4, then 6ab4facd1). So
#    after its last gate `land` asks again what it asked before the rebase —
#    does the tree hold exactly the lane's commits — and whether HEAD is
#    still the commit the rebase made. On either no it refuses and the lane
#    stays as it is: commit the edit (or discard it) and land again.
# 8. Land Rust that nobody tested. `flutter analyze` does not read Rust, and
#    no suite runs the GPU engine crate's own tests — the app depends on it
#    since 2026-11-07, but a suite loads what it builds, not what its tests
#    hold it to — so a lane that changed packages/gpu_engine/rust, or the
#    ledger its tests hold every kernel to (test/fixtures/fingerprints.json),
#    had only the `cargo test` its author ran by hand behind it (저장 · 관제
#    2026-11-05, gpu-engine-skeleton). Such a lane runs the crate's tests
#    here, on this machine's GPU, in one build that answers for debug and
#    for release (crate_tests says why); a lane that touched neither pays
#    nothing.
#    ⚠️A STAMP DOES NOT STAND FOR IT. The ledger says every GPU gives the
#    same bytes, and a row pinned on one GPU is a claim only another can
#    check — so a stamped land still runs it, here (관제 2026-11-05: the
#    Surface's surface11/fx-line-box pinned effects/line-blur and landed on
#    its stamp, with this machine's GPU never asked).
#    ↩️AND THE C WAS THEIR ANSWER KEY (native-to-rust, 2026-11-06, till
#    the C went — 2026-11-13): the native crates were held to the engine
#    the C built, so a lane that changed the C ran them too, and every run
#    built the lane's engine from the lane's C first (refusal 6) — a key
#    built from other C would have held the Rust to the wrong answers.
#    ↩️AND THE fx SDK (2026-11-07 till the spec 1 fx host went —
#    fx-plugin-sdk-publish, 2026-12-02): its spec crate and its example
#    (sdk/fx) were the fx tests' source too, so a lane that changed them
#    ran the crate's tests, and every run built the example as
#    WebAssembly first — the module the fx tests opened.
#    The machine's Rust must be on PATH — the main PC keeps it on D:, the
#    Surface on C:, neither on the default PATH — and a land that cannot
#    find cargo refuses rather than skipping. `bash tool/lane.sh crate
#    <name>` runs the same thing without landing.
#    🆕AND WHAT ITS TESTS READ (2026-11-14): a lane that changed a file the
#    crate's tests read from outside its tree pays too (CRATE_INPUTS).
#    🆕AND NOT TWICE (same day): a profile green on this machine with the
#    same input is not run again — by `crate`, or by a land after it
#    (cmd_crate says what the same input is).
#    🆕AND ITS TESTS COMPILE FOR ANDROID TOO (2026-11-24): tests behind
#    cfg(target_os) compile on that target's cargo only, and none was asked
#    for — crate_compiles_for says why, and how the other targets keep the
#    same law. ↩️Of a lane that touched Android's own alone since 2027-01-01;
#    of the rest beside the wide check (tool/landing_steps.tsv).
# 9. Land while the trunk stands still for a round (card a-landing-can-begin-
#    while-master-stands-still, 관제 2026-12-29). With the round's news landed
#    last, the build waits for a trunk that does not move: a commit after it
#    stops the round at 05:00. That was said in messages alone, and at 06:12 a
#    session that had not read them was landing; it was stopped by hand under
#    its gates. ⛔No door there was answers it: .githooks/pre-push sees what
#    goes to origin, and the round's own sees the commit once it is in.
#    `hold` writes why and since when beside the landing turn, with the lanes
#    let through all the same (the round's own mend). A land asks before it
#    stands in the line, once it has the turn, and right before it merges — a
#    hold put while its gates ran stops it too — and takes from the line no
#    lane that is held.
#    ⚠️관제 puts it and lifts it; the round lifts it once it has the commit it
#    builds. It runs out by no clock: a round that is late still needs it.
# 10. Land what is Apple's own that no Mac has seen (관제 2027-01-01, card
#    bundles-leave-by-the-clock). A lane that touched ios/, macos/ or the
#    engine's cfg for them asks for a Mac's green on the same files
#    (platforms_asked); every other platform's law is on the same list,
#    tool/landing_steps.tsv.
#
# ⚠️WHAT THIS CANNOT DO FOR YOU: judge a LAW COLLISION. Two lanes that never
# touch the same file still invent the same law under two names — seven times in
# round 8. When the rebase conflicts on a law rather than a line, the rule is:
# EQUIVALENT sides keep the name that landed first; UNEQUAL sides keep the one
# that removes more duplication, and the loser's unique contribution is carried
# onto the survivor. ⛔Never resolve by taking one side of a whole file: the
# other side's changes OUTSIDE the conflict markers go with it.
#
# ⚠️ONE FLUTTER COMMAND AT A TIME per machine. Ten concurrent runs exhausted the
# process table on 2026-09-07 (bash fork failures, a dead editor). Concurrent
# runs also share `build/test_cache` and die with PathExistsException; when a
# suite stalls, delete that folder and run it alone.
#
# 🆕A SECOND MACHINE (2026-10-07). 유저: 「작업을 노트북이 해줫으면
# 한단거지」 — one machine queues its Flutter runs, and there are others in
# the house. And on how its branches reach this one: 「브랜치는 깃 랩 미러로
# 하고」 (cards work-runs-on-the-surface-too,
# a-lane-arrives-from-another-machine).
#
# ONE machine holds the trunk: the one whose clone names no machine. Every
# other clone names itself once —
#     git config anicel.machine surface11
# — and from then on it is an AWAY machine, where three things differ:
#   · its master is a COPY of the trunk. `sync` takes it from the mirror
#     (`open` does that first), and nothing ever lands on it: `land`
#     refuses, and it never pushes master anywhere. Two machines that each
#     landed would be two trunks.
#   · its lanes are work/<machine>/<name>. Two machines that both open
#     「fix」 keep apart on the mirror, where lanes are pushed with force —
#     and a lane of the trunk's machine, whose name can hold no slash, can
#     never be taken for one that came from elsewhere.
#   · a finished lane is SENT, not landed: `send <name>` puts it on the
#     mirror — with the stamp of its gates, when it was gated here.
# The trunk's machine takes it with `receive <machine>/<name>` and from
# there it is a lane like any other — `land` merges it, behind every gate
# (run on THIS machine unless they were run on that very commit already:
# MEASURED ONCE, below), and takes it off the mirror.
#
# ⚠️TWO PLACES ON THE MIRROR, BECAUSE THEY MEAN TWO THINGS. work/… is a
# COPY — `backup` keeps one of every open lane, finished or not. sent/…
# is an OFFER — only `send` writes there, `incoming` and `receive` read
# only there, and `land` takes it away. With one place for both, a lane
# that was merely backed up half-done would look exactly like one waiting
# to be landed (found running the commands for real, 2026-10-07). An offer
# that has left the mirror is how an away machine knows to LOOK: its next
# `sync` asks the trunk whether it holds the lane's commits, and lets go of
# the lane only then — an offer can also leave because it was taken back
# (`unsend`) or turned down, and those lanes hold work that is nowhere else.
#
# 🆕MEASURED ONCE (2026-10-08, card a-sent-lane-is-gated-once). 유저, as the
# 관제 session wrote it down that day: 「순서 기다리는게 싫어서 서피스로
# 옮겼던건데 똑같이 순서기다리고 리베이스해야하고 20분소모하고 이러는거
# 싫어서」 — and to the changes it then proposed: 「다 권하는대로 하자.
# 낭비없애자고」. Measured over the seven lanes sent that night: one pass of
# the land's gates took six to ten minutes, and four of the seven arrived
# sitting on master exactly as their machine had measured them — and were
# measured again here.
#   · `gate <name>` runs the land's gates on a lane as it stands and STAMPS
#     the commit they passed on. The stamp is the tool's, never a session's
#     word: nothing else writes it.
#   · `send` carries the stamp with the offer, and no longer asks that the
#     lane sit on the trunk as the mirror has it at that moment. ↩️It did,
#     so that 「what arrives is what was measured」 — the trunk moves some
#     thirty times a day, so the author rebased and measured again, only
#     for the trunk's machine to do both once more.
#   · `land` does not measure twice: a lane that still sits on master and
#     whose stamp names its very commit merges as it is. A master that
#     moved is what it always was — rebase, every gate, once. ⚠️Save
#     refusal 8, whose answer is this machine's GPU's (2026-11-05, above).
# ⚠️A stamp says 「the gates passed on THIS commit」 and nothing about any
# other: one more commit, or a rebase, and it names nothing.
#
# ⚠️ONE LAND AT A TIME. `land` holds the trunk from before its rebase to
# after its merge; a second one waits its turn and then rebases onto what
# the first left. ↩️Two ran side by side, and the one whose gates finished
# second had its fast-forward refused — six minutes of gates thrown away,
# to be run again (2026-10-08, 관제: F-291's land lost that way to
# top-strip-narrows').
#
# ⚠️THE GATES ASK THE MACHINE BEFORE THEY LAUNCH, AND RUN AT IDLE. That is
# CLAUDE.md's 「Flutter 실행은 여유만큼」 (유저 2026-09-26 · 10-01): 4GB of
# commit headroom, fewer than four runs across every session, all of it
# Idle. One tool measures — tool/flutter_room.dart, whose head says what
# takes a place. ↩️Until 2026-10-08 this script measured nothing and
# lowered nothing: every session wrapped it in a waiter of its own, so a
# land waited for one of the four places like any run. 유저 that day, on
# the board (a-sent-lane-is-gated-once-Q1), chose 「착지 게이트는 이 넷에
# 세지 않는다 — 커밋 여유 4GB 는 똑같이 재고, 우선순위도 Idle 그대로」.
# So `land` waits for the headroom alone, `gate` — an ordinary run — for a
# place as well, and neither wants a waiter around it.
#
# ⚠️THE DISPATCH AT THE BOTTOM IS ONE COMMAND, AND IT ENDS IN `exit`.
# bash reads a script LAZILY, so a land that changes this file — its
# `merge --ff-only` swaps the file out from under the interpreter — had
# everything after the dispatch read out of the NEW file, from a byte
# offset that means nothing there. A command is read whole before it runs,
# and the `exit` inside it is reached without reading another byte.
# ↩️Until 2026-10-09 the answer was a sentence here: 「run the land through
# a COPY」. That day a session landed a change to this file without the
# copy (🧪measured on this machine the same day: a script rewritten in
# place while it ran, the old dispatch shape read the new file and failed
# on a line torn in half; this shape read nothing more).

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LANES="$ROOT/.claude/worktrees"
TRUNK=master
. "$ROOT/tool/machine_folder.sh"
. "$ROOT/tool/nap.sh"
. "$ROOT/tool/measure_window.sh"
# …AND AT IDLE: the gates lower this shell (`at_idle`, tool/at_idle.sh).
. "$ROOT/tool/at_idle.sh"
. "$ROOT/tool/end_tree.sh"
# …AND THE TRUNK RESOLVED ONLY WHERE A PUBSPEC MOVED (`pub_moved`,
# tool/pub_moved.sh — trunk_resolved).
. "$ROOT/tool/pub_moved.sh"
# …WHAT THE ENGINE'S TESTS ANSWER TO, AND WHERE THEY WERE GREEN…
. "$ROOT/tool/crate_greens.sh"
# …AND A WHOLE RUN ONLY FOR A REASON.
. "$ROOT/tool/whole_run.sh"
# THE MIRROR. ⛔Not a second trunk, and `.githooks/pre-push` lets it through
# ungated precisely because it runs no CI.
# ↩️Until 2026-10-07 this said 「nothing is ever pulled from it」. 유저 that
# day, on where a second machine's branches travel: 「브랜치는 깃 랩 미러로
# 하고」 (card a-lane-arrives-from-another-machine). What made the old
# sentence true still holds: THE TRUNK'S MACHINE NEVER TAKES MASTER FROM
# IT — master moves by `land`, here, and nowhere else. What changed: a lane
# made on another machine arrives through it (`receive`), and another
# machine takes its copy of master from it (`sync`) — origin's master only
# follows when a bundle is pushed; the mirror's follows every `land`.
MIRROR=backup
# How long one call to the mirror may take, in seconds — a push of the
# trunk or of the lanes, a fetch. The trunk's landing chain gives its own
# fetch the same.
MIRROR_WAIT=120
# Set by `backup` alone, never taken from the environment.
MIRROR_ASKS=

# EVERY CALL THAT REACHES THE MIRROR GOES THROUGH HERE, and none waits for
# somebody who is not there: it asks for no login, and gives up after
# MIRROR_WAIT. 관제 2026-11-05 (gpu-engine-skeleton): the mirror's login
# lapsed at 23:40, and three `git-credential-manager get` stood waiting at
# a login window nobody would see, the commands that started them gone. Only
# the land's push refused to ask (lane-land-hangs-on-mirror-login,
# 2026-09-24); `backup`, `sync`, `send` and `unsend` asked. The trunk's
# landing chain has run its own calls this way since 2026-10-19.
# ⚠️Save a `backup` run IN A TERMINAL, which sets MIRROR_ASKS: that is
# where a person logs in again, and it asks them, with no limit. Run by a
# session, whose input is no terminal, it asks nobody.
# 🚨AND IT DOES ITS ONE JOB — no upkeep after it (card
# receive-dies-when-the-fetchs-auto-gc-fails, 관제 2026-12-03): a fetch
# ends in `git maintenance run --auto --detach`, and this Windows git
# waits for it there — 🧪measured 12-04 on 2.51.2: an upkeep held 8 s
# held the fetch past a 4 s `timeout`, 124 with the ref already in, while
# an upkeep that FAILED fast left the fetch at 0. A chain's `receive`
# (12-03 18:5x, 9.5k loose objects) printed 「fatal: failed to run
# repack」 and `|| die` read the fetch as failed, its branch already here
# — by the probe, the upkeep outran MIRROR_WAIT. `maintenance.auto=false`
# launches none (gc.auto=0 still launched it, same probe).
mirror_git() {
  if [ -n "${MIRROR_ASKS:-}" ]; then
    git -C "$ROOT" -c maintenance.auto=false "$@"
  else
    GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=Never timeout "$MIRROR_WAIT" \
      git -C "$ROOT" -c maintenance.auto=false "$@"
  fi
}

# WHICH MACHINE THIS IS. The one that holds the trunk says nothing; every
# other clone has named itself (the header says what that changes).
MACHINE="$(git -C "$ROOT" config --get anicel.machine 2>/dev/null || true)"
away() { [ -n "$MACHINE" ]; }

die() { echo "lane: $*" >&2; exit 1; }

# A path is a worktree only if it holds a `.git` FILE. See refusal 1.
require_worktree() {
  [ -f "$1/.git" ] || die "not a worktree: $1
  A directory with no .git inside is a leftover shell, and git -C on it runs in
  the MAIN checkout instead. Remove it and open the lane under a new name."
}

# A lane's directory. The slash of another machine's lane becomes a dash:
# the directories all sit side by side.
lane_path() { echo "$LANES/lane-${1//\//-}"; }

# A LANE WHOSE PATH THE ENGINE'S LINK CANNOT REACH IS REFUSED BEFORE IT IS
# MADE (card a-long-lane-name-breaks-the-engine-link, 저장 2026-11-17).
# The app's build hook builds the GPU engine in the trunk's
# rust/target-hook through a junction it stands in the lane while the
# build runs, `<hook output>/target` (packages/gpu_engine/hook/
# target_link.dart), and link.exe opens each dependency by that path: on
# the Surface a lane named 30 characters made it 261, and the link died
# with LNK1104 — which reads like a full disk and is not one. Rust itself
# reads past 259; link.exe does not, so the deepest file it opens is what
# counts: the longest library in a Windows `deps` — the target's and the
# host's, where build scripts and proc macros link — the file the Surface's
# LNK1104 named (x86_64-pc-windows-msvc/release/deps/libwasmtime_internal_
# jit_icache_coherence-<hash>.rlib, 99 characters on the main PC).
# ↩️It was every file under any `deps` (관제 2026-11-17 22:16): a Surface
# lane at 247 was refused at 275, the count taking in what stands there only
# while rustc compiles a library — its objects, which rustc packs into the
# library itself and never hands to link.exe — and Android's folders, which
# link.exe never opens. Asked to be 16 characters shorter, no `surface11/`
# lane could be.
# ⚖️Measured from the folder each time rather than a number of characters
# written here — the users' folders differ from machine to machine, and a
# dependency's name can grow. A machine whose folder is not there yet has
# built nothing to measure, and opens as before. Only Windows has the 259.
# ⚠️TWO READERS, NOT THREE: packages/gpu_engine/hook/target_link.dart
# (`deepestLinkInput`) counts the same files where a build stands, for what
# builds deeper than a lane's app — the probe in packages/gpu_engine/example
# (card the-link-fit-check-measures-the-app-depth-only) — change both or
# neither.
fits_the_link() {
  local p="$1" hook deepest reach
  case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *) return 0 ;; esac
  hook="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)/packages/gpu_engine/rust/target-hook"
  [ -d "$hook" ] || return 0
  deepest=$(cd "$hook" && find . -path '*/deps/*' ! -path '*/deps/*/*' \
    \( -path './*-pc-windows-msvc/*' -o -path './release/*' -o -path './debug/*' \) \
    \( -name '*.rlib' -o -name '*.lib' \) -print \
    | awk '{ l = length($0) - 2; if (l > m) m = l } END { print m + 0 }')
  # <lane>/.dart_tool/hooks_runner/shared/gpu_engine/build/<10>/target/<deepest>
  reach=$(( ${#p} + 49 + 10 + 8 + deepest ))
  [ "$reach" -le 259 ] && return 0
  die "a lane at $p would put the engine's deepest link input $reach characters deep — Windows' link.exe stops at 259 (LNK1104).
  Pick a name $(( reach - 259 )) character(s) shorter."
}

# Where a lane's gate stamp is kept on this machine: the commit `gate` saw
# every gate pass on (MEASURED ONCE, above). ⛔Not under refs/heads — it is
# no branch, and `backup`, `list` and the lanes' own patterns must never
# take it for a lane. On the mirror it travels as gated/<name>, beside the
# offer it vouches for.
gate_ref() { echo "refs/lane-gated/$1"; }

# The commit a lane was gated at, or nothing.
gated_at() {
  git -C "$ROOT" rev-parse -q --verify "$(gate_ref "$1")^{commit}" 2>/dev/null || true
}

# The lane a name means on this machine: an away machine's lanes all live
# under its own name, whether or not the caller spelled it out.
lane_named() {
  local name="$1"
  case "$name" in
    ''|*[!A-Za-z0-9._/-]*|*..*|/*|*/|*/*/*) die "not a lane name: '$name'" ;;
  esac
  if away; then
    case "$name" in
      "$MACHINE"/*) ;;
      */*) die "'$name' is another machine's lane — this one is $MACHINE" ;;
      *) name="$MACHINE/$name" ;;
    esac
  fi
  printf '%s\n' "$name"
}

cmd_open() {
  local name="${1:-}"; [ -n "$name" ] || die "open needs a name"
  name="$(lane_named "$name")" || exit 1
  if away; then
    # A lane is cut from the trunk as the mirror has it. Offline is not a
    # reason to refuse a lane — but it is said, because the lane will have
    # to be rebased before it can be sent.
    (cmd_sync) >/dev/null 2>&1 \
      || echo "lane: ⚠️could not take $TRUNK from $MIRROR — this lane starts from the $TRUNK this machine last saw" >&2
  else
    case "$name" in */*) die "'$name' names another machine's lane — \`receive\` takes those" ;; esac
  fi
  # Clear the shells first, so a name freed by a landed lane is usable again
  # rather than burned for ever. It only ever removes what is not a worktree.
  cmd_sweep >/dev/null
  local p; p="$(lane_path "$name")"
  [ -e "$p" ] && die "already there: $p (pick another name — reusing a path mixes the old build cache in)"
  fits_the_link "$p"
  git -C "$ROOT" worktree add "$p" -b "work/$name" "$TRUNK" >/dev/null || die "worktree add failed"
  build_stands_apart "$p"
  furnish "$p"
  echo "$p"
}

# A NEW LANE'S build/ STANDS ON ANOTHER DRIVE, where this machine names a
# folder for it ($MACHINE_FOLDER/lane_builds, one line) — a link in the lane,
# and a folder of the lane's name there. ↩️2027-01-02: each lane's first test
# leaves some 250 MB in it, 76 of 142 worktrees held one, and C: went from
# 14.2 GB to 9.4 in two hours. Beside the folder a note names the lane it is
# of: that folder alone goes, once its lane is gone (the_builds_left_go).
# ⛔The lanes that stand already keep theirs: a run may be in it.
builds_place() {
  local at; at="$(sed -n '1s/\r*$//p' "$MACHINE_FOLDER/lane_builds" 2>/dev/null)"
  [ -n "$at" ] && [ -d "$at" ] && echo "$at"
}
build_stands_apart() {
  local p="$1" place at
  place="$(builds_place)" && [ ! -e "$p/build" ] || return 0
  the_builds_left_go
  at="$place/$(basename "$p")"
  [ ! -e "$at" ] && mkdir "$at" && echo "$p" >"$at.lane" || { echo "lane: ⚠️$at is not this lane's to take — its build/ stays in it" >&2; return 0; }
  if command -v cygpath >/dev/null 2>&1; then
    cmd //c mklink //J "$(cygpath -w "$p/build")" "$(cygpath -w "$at")" >/dev/null 2>&1
  else
    ln -s "$at" "$p/build"
  fi
  [ -d "$p/build" ] || echo "lane: ⚠️no link to $at could be made — its build/ stays in it" >&2
}
the_builds_left_go() {
  local place note lane
  place="$(builds_place)" || return 0
  for note in "$place"/*.lane; do
    [ -f "$note" ] || continue
    lane="$(head -n 1 "$note")"
    [ -n "$lane" ] && [ ! -e "$lane" ] \
      && [ "$(basename "$lane").lane" = "$(basename "$note")" ] || continue
    rm -rf "${note%.lane}" && rm -f "$note"
  done
}

# What a fresh worktree needs before anything can run in it. `open` and
# `receive` both end here, so a lane that arrived from another machine is
# given exactly what one cut on this machine is.
furnish() {
  local p="$1"
  # ↩️The trunk's C engine was copied in here, so that parity pins RAN
  # instead of skipping, till the C went (2026-11-13): brought up to the
  # trunk's C first, its CMake cache thrown away — a cache names the
  # directory it was made in, and a lane building on the trunk's built
  # into the MAIN CHECKOUT (2026-09-08) — and asked again of the lane
  # (refusal 6). The engine a lane's tests open is the one its own build
  # hook builds.
  resolve_offline "$p"
  hook_downloads "$p"
}

# 🚨WHAT TWO PACKAGES' BUILD HOOKS FETCH IS COPIED FROM THE TRUNK, NOT
# FETCHED AGAIN (card a-new-lanes-first-test-downloads-pdfium-and-sqlite3,
# 브러시/렌더링 · 관제 2026-12-01). pdfium_dart's and sqlite3's hooks take a
# prebuilt library from GitHub into the checkout's
# .dart_tool/hooks_runner/shared when it is not there, and a lane's
# .dart_tool is new — so every lane's first `flutter test` fetched both
# again, unasked (7.2 MB, 1.7 MB), and at 08:25 that day GitHub did not
# answer and a lane could run no test. Each hook takes what is there:
# pdfium a file that exists (pdfium_dart 0.2.5, hook/build.dart), sqlite3
# one whose sha256 is the one the package names (sqlite3 3.3.4,
# lib/src/hook/description.dart). So the trunk's are copied in, by the
# names the trunk holds — a release, a hash — and a trunk that holds none
# is refused as a package not here is (resolve_offline, the law above it).
# ⛔Not the hooks' other folders beside them (ten hex characters, one per
# build): what those record names the trunk's paths.
# ⚠️WHAT THIS CANNOT SEE: a package moved to a release the trunk has not
# fetched. The name a hook wants is a constant inside the package, so the
# trunk's older folder is copied, the hook passes it by, and the lane's
# first test fetches the new one unasked, as before this. What says so is
# the pin beside this one's: the lock that moves either package goes red
# there, the day it moves
# (test/tool/a_new_lane_takes_the_trunks_hook_downloads_test.dart).
hook_downloads() {
  local p="$1" trunk shared kind from to none=
  trunk="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
  shared="$trunk/.dart_tool/hooks_runner/shared"
  for kind in 'pdfium_dart/build/chromium_*' 'sqlite3/build/download-*'; do
    local held=("$shared"/$kind)
    [ -d "${held[0]}" ] || { none="$none ${kind%%/*}"; continue; }
    for from in "${held[@]}"; do
      to="$p/.dart_tool/hooks_runner/shared/${from#"$shared"/}"
      [ -e "$to" ] && continue
      mkdir -p "$(dirname "$to")" && cp -R "$from" "$to" \
        || die "could not copy $from into $p"
    done
  done
  [ -z "$none" ] || not_downloaded \
    "the trunk holds no library fetched by the build hook of:$none — this lane's first \`flutter test\` would fetch it from GitHub" \
    "${none# }" "$shared" "any one test, run in the trunk: (cd $trunk && flutter test --no-pub <a test file>)"
}

# ⛔NOTHING HERE DOWNLOADS (관제 2026-11-06, native-memory-safety): a
# download is the user's to allow, in chat. The Surface's crate gate
# fetched cpal and dasp_sample from crates.io before anyone was asked, and
# `pub get` — here, and inside `flutter analyze` and `flutter test`
# whenever a pubspec is newer than its resolution — does the same for a
# package a lane adds. So the app at $1 and the packages it does not
# depend on resolve from this machine's pub cache alone, the gates run
# with --no-pub, and a miss is refused with what is missing; $2 is the
# refusal it is, when it is one. Anything else pub could not resolve is
# left as it was: the gates' analyze reads it as errors.
resolve_offline() {
  local p="$1" log="$1/build/lane-pub.log" rc=0 missing
  mkdir -p "$p/build"
  (cd "$p" && flutter pub get --offline) >"$log" 2>&1 || rc=1
  resolve_packages "$p" >>"$log" 2>&1 || rc=1
  [ "$rc" -eq 0 ] && return 0
  missing="$(packages_not_here "$p" | tr '\n' ' ')"
  [ -n "$missing" ] || return 0
  not_downloaded \
    "this machine has not downloaded every package the locks name${2:+ — this is refusal $2}" \
    "$missing" "$(pub_cache)/hosted" "(cd $p && flutter pub get)" "$log"
}

# The packages the app does not depend on, which the merge gate still
# analyzes — why, and the list, are in tool/resolve_packages.sh. Called
# wherever the gate can next run on a tree: a furnished lane, the gates
# themselves (a rebase can bring a package in), and the trunk wherever it
# moves (trunk_resolved).
#
# ⛔THE TRUNK'S SCRIPT, NOT THE CHECKOUT'S — as a land runs the trunk's
# lane.sh. ↩️2026-11-07 (관제, 캔버스 베이스 22:14): it was the checkout's
# own copy, so that its own list ran — and a checkout older than the offline
# fix holds a copy that drops what it is handed (`b60cbd54d`, where a
# measuring worktree is kept on purpose): it resolved online, and the
# Surface downloaded code_assets 2.2.0 unasked. ⚠️So a package a lane adds
# to the list is resolved once the list has landed — land the list first.
resolve_packages() {
  bash "$ROOT/tool/resolve_packages.sh" "$@" --offline
}

# The packages the locks of the checkout at $1 take from a pub host that
# this machine's pub cache lacks: what `flutter pub get` would download.
packages_not_here() {
  local cache lock
  cache="$(pub_cache)"
  for lock in $(git -C "$1" ls-files -- pubspec.lock '*/pubspec.lock'); do
    awk '/^  [^ ]+:$/ { n = $1; sub(/:$/, "", n); h = 0 }
      /^    source: hosted$/ { h = 1 }
      h && /^    version: / { v = $2; gsub(/"/, "", v); print n "-" v }' "$1/$lock"
  done | sort -u | grep -vxF -f <(ls "$cache"/hosted/*/ 2>/dev/null)
}

# The pub cache pub reads here, and the cargo home cargo reads: what each
# would download into, and where a refusal says it looked.
pub_cache() {
  local cache="${PUB_CACHE:-${LOCALAPPDATA:+$LOCALAPPDATA/Pub/Cache}}"
  printf '%s\n' "${cache:-$HOME/.pub-cache}"
}
cargo_home() {
  printf '%s\n' "${CARGO_HOME:-$HOME/.cargo}"
}

# What a refusal to download says — the law is above resolve_offline: what
# is missing, where it was looked for, and what would fetch it once the
# user says yes. 🆕Where (관제 2026-11-07, gpu-engine-skeleton): the main
# PC has two cargo homes — a session's shell, started before Rust was
# installed, reads none from the machine's settings and falls back to C: —
# and a list that does not say which one it read cannot be checked.
not_downloaded() {  # not_downloaded <head> <missing> <looked in> <command> [<log>]
  die "$1
  A download is the user's to allow, in chat.
  Not here: $2
  Looked in: $3
  With their yes: $4${5:+
  The whole log: $5}"
}

cmd_list() {
  git -C "$ROOT" worktree list | grep -E "lane-" || echo "(none)"
}

# 🚨THE SHELLS ACCUMULATE, AND THEY ARE NOT HARMLESS. `land` and `drop` both
# remove the lane with `rm -rf`, and on Windows it fails while any
# file under the directory is locked — a dart analysis server, a flutter_tester
# that has not exited, an editor with the folder open. What is left is a
# directory with no `.git` in it, and refusal 1 exists because `git -C` on one
# of those runs in the MAIN CHECKOUT.
#
# 🧪Measured 2026-09-10: 88 of the 96 directories under `.claude/worktrees`
# were shells, three days after the round that made them. They also BURN THE
# NAME — `open` refuses a path that exists, so every landed lane's name is
# unusable for ever unless something removes it.
#
# ⛔It deletes ONLY a directory that git does not list as a worktree AND that
# holds no `.git`. Either test alone is not enough: a live worktree that git
# has not been pruned about still holds its `.git` file, and a directory git
# still lists must never be removed behind git's back.
cmd_sweep() {
  local registered
  registered="|$(git -C "$ROOT" worktree list --porcelain \
    | sed -n 's|^worktree .*/worktrees/||p' | tr '\n' '|')"
  local gone=0 kept=0 d name
  for d in "$LANES"/*/; do
    [ -d "$d" ] || continue
    name="$(basename "$d")"
    if [ -e "$d/.git" ] || [ "$name" = "logs" ] \
      || echo "$registered" | grep -q "|$name|"; then
      kept=$((kept + 1))
      continue
    fi
    rm -rf "$d" 2>/dev/null && gone=$((gone + 1)) || kept=$((kept + 1))
  done
  git -C "$ROOT" worktree prune
  the_builds_left_go
  echo "lane: swept $gone shell(s); $kept left (live worktrees and locked ones)"
}

cmd_drop() {
  local name="${1:-}"; [ -n "$name" ] || die "drop needs a name"
  name="$(lane_named "$name")" || exit 1
  local p; p="$(lane_path "$name")"
  # ⛔rm, and not `git worktree remove`: Git for Windows deletes through a
  # junction, and the engine's build hook stands one in a lane's .dart_tool
  # into the trunk's hook folder while it builds — a run killed there leaves
  # it standing. A landing emptied that folder so, under another checkout's
  # build (the-hook-folder-lost-an-android-dep-file, 2026-11-08). rm takes
  # the link and not what it points at; prune then forgets the worktree.
  # 🆕THE BRANCH THAT GOES IS THE ONE ITS WORKTREE HOLDS (관제 2026-11-20,
  # card folders-still-appear-at-the-top-of-temp-on-the-main-pc). 공통
  # dropped lane-measure-grid-on-the-engine, whose worktree held
  # work/measure-grid-box — and the branch of the NAME went,
  # work/measure-grid-on-the-engine, 31 commits on neither master nor a keep/
  # branch (공통 set keep/ again from its sha; nothing was lost). A worktree
  # that holds no branch (a check's, moved by commit) leaves the name's; one
  # that holds a branch no lane's is refused, worktree and all.
  local branch="work/$name" held=
  if [ -e "$p/.git" ]; then
    held="$(git -C "$p" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
  fi
  case "$held" in
    '') ;;
    work/*) branch="$held" ;;
    *) die "lane-$name holds $held, which is no lane's branch — nothing dropped" ;;
  esac
  rm -rf "$p"
  the_builds_left_go
  git -C "$ROOT" worktree prune
  git -C "$ROOT" branch -D "$branch" 2>/dev/null
  # Its stamp goes with it: a lane opened later under the same name is
  # another lane. So does what a bundle laid it on.
  git -C "$ROOT" update-ref -d "$(gate_ref "$name")" 2>/dev/null
  git -C "$ROOT" update-ref -d "$(below_ref "$name")" 2>/dev/null
  echo "dropped $branch"
}

# 🚨THE TRUNK LIVES ON ONE DISK UNTIL SOMETHING COPIES IT. origin is frozen
# while the account is suspended, so `land` advancing local master is the whole
# record of a day's work — on 2026-09-10 there were 969 commits in exactly one
# place, and it had been that way for nine days without anyone noticing. A
# backup that waits for somebody to remember it is the failure mode this file
# exists to refuse, so `land` pushes the mirror itself.
#
# ⚠️A FAILED PUSH MUST NOT FAIL THE LAND. The merge already happened, and
# calling the lane broken would send the author looking for a problem that is
# not there. It says loudly what to run instead.
mirror_trunk() {
  # ⛔AN AWAY MACHINE NEVER PUSHES MASTER. Its master is a copy; the mirror's
  # is the trunk's, and a copy pushed over it — stale, or carrying a commit
  # somebody made on the wrong branch — is what the trunk's next `land`
  # would then fail to mirror.
  away && return 0
  git -C "$ROOT" remote get-url "$MIRROR" >/dev/null 2>&1 || {
    echo "lane: ⚠️no '$MIRROR' remote — $TRUNK exists on this disk only." >&2
    return 0
  }
  echo "lane: mirroring $TRUNK -> $MIRROR"
  mirror_git push --quiet "$MIRROR" "$TRUNK" && return 0
  echo "lane: ⚠️THE MIRROR PUSH FAILED — $TRUNK is on this disk only." >&2
  echo "lane:   The merge landed; it is the COPY that is missing. Retry with:" >&2
  echo "lane:   bash tool/lane.sh backup — in a terminal when the mirror wants a login" >&2
  # Said, and ANSWERED: `land` goes on whatever this returns — nothing of
  # its own depends on the copy — and `backup` fails on it.
  return 1
}

# Every open lane too, not just the trunk: a lane's commits live in its branch
# and nowhere else, and a lane can sit open for days. FORCED, because a lane
# rebases — the mirror is a copy of what is here now, not a history to protect.
#
# ⚠️EACH MACHINE PUSHES ITS OWN LANES AND NOBODY ELSE'S. The push is forced,
# so a lane this machine merely RECEIVED — work/<machine>/<name> — pushed
# back from here would overwrite whatever its author sent since. The
# trunk's machine therefore leaves every lane under a machine's name alone,
# and an away machine pushes only the ones under its own.
# ⛔A BACKUP SAYS WHAT REACHED THE MIRROR, AND FAILS WHEN ITS COPY DID NOT.
# ↩️It ended on 「mirrored master and N open lane(s)」 and on 0, whatever
# had happened. 2026-10-08: the mirror's login was gone, both pushes failed,
# and that line stood under their two warnings — on the one command whose
# whole job is the copy.
cmd_backup() {
  local missed= MIRROR_ASKS=
  # A person at a terminal is asked for a login (mirror_git says why).
  [ -t 0 ] && MIRROR_ASKS=1
  mirror_trunk || missed=1
  git -C "$ROOT" remote get-url "$MIRROR" >/dev/null 2>&1 || return 0
  if away; then
    # First take the trunk and let go of what landed there — a lane the
    # trunk already has, pushed again, is a copy of nothing. `sync` does
    # both, and in that order: whether a lane landed is asked of THIS
    # machine's master, which has to be the trunk's before the answer means
    # anything. A master `sync` refuses is said, and is no reason not to
    # back up.
    (cmd_sync) || true
    mirror_git push --quiet "$MIRROR" \
      "+refs/heads/work/$MACHINE/*:refs/heads/work/$MACHINE/*" \
      || die "the open lanes did not reach $MIRROR — nothing was copied"
    echo "lane: mirrored $(git -C "$ROOT" for-each-ref \
      --format='%(refname)' "refs/heads/work/$MACHINE/**" | wc -l) open lane(s)"
    return 0
  fi
  # ⚠️Named one by one. `refs/heads/work/*` stops at a slash in
  # for-each-ref and does NOT in a push refspec, where it would sweep the
  # received lanes along — and a refspec may hold one `*`, so there is no
  # pattern that says 「one level」.
  local own; own="$(git -C "$ROOT" for-each-ref \
    --format='+%(refname):%(refname)' 'refs/heads/work/*')"
  if [ -n "$own" ]; then
    # shellcheck disable=SC2086
    mirror_git push --quiet "$MIRROR" $own || {
      echo "lane: ⚠️the open lanes did not reach $MIRROR." >&2
      missed=1
    }
  fi
  [ -z "$missed" ] || die "the backup did not reach $MIRROR — what is said above is what is missing"
  echo "lane: mirrored $TRUNK and $(printf '%s' "$own" | grep -c .) open lane(s)"
}

# (away) This machine's master becomes the trunk's, as the mirror has it.
# ⛔The trunk's machine refuses: its master IS the trunk, and taking
# another over it is the one thing the mirror must never be used for.
cmd_sync() {
  away || die "sync is for an away machine — this one holds the trunk"
  git -C "$ROOT" remote get-url "$MIRROR" >/dev/null 2>&1 \
    || die "no '$MIRROR' remote — add the mirror first"
  [ "$(git -C "$ROOT" branch --show-current)" = "$TRUNK" ] \
    || die "the main checkout is not on $TRUNK — lanes are worktrees, the main checkout stays on $TRUNK"
  # ⚠️THE OFFERS ARE ASKED BEFORE THE TRUNK IS TAKEN. `land` takes an offer
  # off the mirror only once the trunk that holds the lane is there, so an
  # offer already gone NOW is a lane the master fetched below holds. Asked
  # the other way round, a land that fell between the fetch and the asking
  # read as a lane nobody took (card
  # a-lane-landed-during-a-sync-is-kept-as-turned-down, 2026-10-08).
  local offers asked=
  offers="$(offers_here)" && asked=1
  mirror_git fetch --quiet "$MIRROR" "$TRUNK" \
    || die "could not fetch $TRUNK from $MIRROR"
  # ⚠️ASKED BEFORE THE MERGE, not left to it. `merge --ff-only` of a commit
  # this master is already AHEAD of succeeds — there is nothing to do — and
  # that is exactly the master that must be refused: it holds a commit the
  # trunk does not (found running this for real, 2026-10-07).
  git -C "$ROOT" merge-base --is-ancestor "$TRUNK" FETCH_HEAD \
    || die "this machine's $TRUNK holds commits the trunk does not
  Nothing lands on an away machine. Keep them — git branch work/$MACHINE/rescue $TRUNK —
  then put $TRUNK back: git reset --keep FETCH_HEAD."
  git -C "$ROOT" merge --ff-only FETCH_HEAD >/dev/null 2>&1 \
    || die "could not move $TRUNK to the trunk's — is the main checkout clean?"
  echo "lane: $TRUNK is the trunk's $(git -C "$ROOT" rev-parse --short HEAD)"
  trunk_resolved
  [ -z "$asked" ] || landed_lanes_leave "$offers"
}

# (away) This machine's offers on the mirror, a ref a line — or a failure
# when the mirror cannot be asked.
offers_here() {
  mirror_git ls-remote --heads "$MIRROR" "refs/heads/sent/$MACHINE/*" 2>/dev/null
}

# (away) Let go of the lanes that landed. A lane this machine sent, whose
# offer is no longer on the mirror, is ASKED ABOUT — and dropped here only
# when the trunk holds every commit of it, it has not grown since it was
# sent, and its worktree holds nothing uncommitted. Everything else stays
# and says why: commits written after the send exist nowhere else, neither
# does work typed into the worktree and never committed, and neither does a
# lane whose offer left the mirror without landing.
# ⚠️Called only on the mirror's own word ($1, what `offers_here` answered —
# `sync` does not call it when the mirror could not be asked): a lane is
# only ever looked at on that word that the offer is gone.
#
# ⛔「THE OFFER IS GONE」 IS NOT 「IT LANDED」. The first version dropped on
# that alone, and an offer leaves the mirror three ways — `land`, `unsend`,
# and somebody deleting the branch. Two of the three would have thrown away
# the only copy of the work (2026-10-07, read before any machine used it).
# ↩️「THE TRUNK DOES NOT HOLD IT」 IS NOT 「IT WAS TURNED DOWN」 EITHER. A
# lane the trunk does not hold YET — it landed while the mirror's copy of
# the trunk lagged — was let go of as one nobody took: its `sent` was
# unset, and no later sync asked again, so the lane that HAD landed was
# kept for ever under a warning that sent its author looking (2026-10-08,
# the second machine — card a-lane-landed-during-a-sync-is-kept-as-turned-down).
# So it is said ONCE for the commit that was sent, and asked about at every
# sync until the trunk holds it.
landed_lanes_leave() {
  local offers="$1"
  local ref name sent p
  git -C "$ROOT" for-each-ref --format='%(refname:short)' \
    "refs/heads/work/$MACHINE/*" | while read -r ref; do
      name="${ref#work/}"
      sent="$(git -C "$ROOT" config --get "branch.$ref.sent" 2>/dev/null)" || continue
      printf '%s\n' "$offers" | grep -q "refs/heads/sent/$name\$" && continue
      if ! trunk_holds "$sent"; then
        [ "$(git -C "$ROOT" config --get "branch.$ref.unheld" 2>/dev/null)" = "$sent" ] \
          && continue
        git -C "$ROOT" config "branch.$ref.unheld" "$sent"
        echo "lane: ⚠️$name is no longer offered on $MIRROR, and $TRUNK does not hold it." >&2
        echo "lane:   Taken back, turned down, landed with its conflicts resolved by hand — or landed while the mirror's $TRUNK lags: the lane is kept, and let go at the sync that finds it in $TRUNK." >&2
      elif [ "$(git -C "$ROOT" rev-parse "$ref")" = "$sent" ]; then
        # ⛔ITS COMMITS LANDED; WHAT WAS TYPED INTO ITS WORKTREE SINCE DID
        # NOT. The tip only says no commit was added, and a drop removes the
        # worktree with --force. 2026-10-08, the second machine: a session
        # kept working in a lane it had sent, uncommitted; the lane landed,
        # ANOTHER session's `open` ran this, and two files went with the
        # worktree (card a-landed-lane-is-dropped-with-its-uncommitted-work).
        # So the worktree is asked, through the one check a land asks — new
        # files count. It stays asked about: once it is clean it is let go,
        # and once its edits are committed it is 「has commits since」, below.
        p="$(lane_path "$name")"
        if [ -f "$p/.git" ] && ! lane_is_clean "$p"; then
          echo "lane: ⚠️$name landed, and its worktree holds changes nobody committed (above) — it is kept." >&2
          echo "lane:   They are in no commit and on no other machine: commit them, or move them to a new lane." >&2
          continue
        fi
        echo "lane: $name landed — letting go of it here"
        (cmd_drop "$name") >/dev/null 2>&1
      else
        git -C "$ROOT" config --unset "branch.$ref.sent"
        echo "lane: ⚠️$name landed as it was sent (${sent:0:10}), and has commits since." >&2
        echo "lane:   They are on no other machine: rebase the lane onto $TRUNK and send it again." >&2
      fi
    done
}

# Does the trunk hold every commit that leads to $1? Asked by PATCH, not by
# name: `land` rebases a lane before it merges, so what landed carries other
# hashes than what was sent. A `+` from `git cherry` is a commit whose patch
# the trunk does not have; none of them means all of it landed.
trunk_holds() {
  local missing
  missing="$(git -C "$ROOT" cherry "$TRUNK" "$1" 2>/dev/null)" || return 1
  ! printf '%s\n' "$missing" | grep -q '^+'
}

# (away) Put a finished lane on the mirror for the trunk's machine — as it
# stands, with the stamp of its gates when `gate` made one for this very
# commit.
# ↩️Until 2026-10-08 the lane had to sit on top of the trunk as the mirror
# had it at that moment (「what arrives there is what was measured here」),
# and `send` took the trunk first to ask. The trunk moves some thirty times
# a day: the author rebased and ran the gates again just to be allowed to
# send, and the trunk's machine then did both once more. 유저 that day, of
# the waiting: 「다 권하는대로 하자. 낭비없애자고」 (MEASURED ONCE, above). A
# lane behind the trunk is rebased where it lands, as every lane is.
cmd_send() {
  away || die "send is for an away machine — on the trunk's machine a lane lands"
  local name="${1:-}"; [ -n "$name" ] || die "send needs a name"
  name="$(lane_named "$name")" || exit 1
  local p; p="$(lane_path "$name")"
  require_worktree "$p"
  lane_is_clean "$p" || die "uncommitted changes in the lane — commit them first
  A '??' line is a file nobody added; it does NOT travel with the push."
  local head; head="$(git -C "$p" rev-parse HEAD)"
  # The stamp travels only when it names the commit that is offered: one of
  # an earlier commit vouches for nothing here, and leaves the mirror.
  local stamped=; [ "$(gated_at "$name")" = "$head" ] && stamped=1
  mirror_git push --quiet "$MIRROR" \
    "+refs/heads/work/$name:refs/heads/sent/$name" \
    ${stamped:+"+$(gate_ref "$name"):refs/heads/gated/$name"} \
    || die "the lane did not reach $MIRROR"
  [ -n "$stamped" ] || mirror_git push --quiet "$MIRROR" \
    --delete "gated/$name" >/dev/null 2>&1 || true
  # What was offered, so `landed_lanes_leave` can tell a lane that landed
  # from one that landed AND was worked on since.
  git -C "$ROOT" config "branch.work/$name.sent" "$head"
  echo "lane: sent work/$name at ${head:0:10}"
  if [ -n "$stamped" ]; then
    echo "lane:   gated here at that commit — it lands unmeasured again while the trunk has not moved"
  else
    echo "lane:   not gated here (\`gate $name\` stamps it) — the trunk's machine runs the gates"
  fi
  echo "lane:   on the trunk's machine: bash tool/lane.sh receive $name"
}

# (away) Take an offer back — sent by mistake, or not ready after all. The
# lane itself is not touched, and it stops being asked about.
cmd_unsend() {
  away || die "unsend is for an away machine — offers are made there"
  local name="${1:-}"; [ -n "$name" ] || die "unsend needs a name"
  name="$(lane_named "$name")" || exit 1
  mirror_git push --quiet "$MIRROR" --delete "sent/$name" 2>/dev/null \
    || die "nothing sent as $name on $MIRROR"
  # The stamp that went with the offer leaves with it; this machine's own
  # stays, and travels again if the same commit is sent again.
  mirror_git push --quiet "$MIRROR" --delete "gated/$name" >/dev/null 2>&1 || true
  git -C "$ROOT" config --unset "branch.work/$name.sent" 2>/dev/null
  echo "lane: took back the offer of work/$name — the lane is as it was"
}

# Take a lane another machine sent. It comes in as a worktree furnished
# like any other, and `land <machine>/<name>` does the rest — the rebase,
# every gate, the merge — on this machine.
# ⚠️It fetches THAT BRANCH and nothing else: master never comes from the
# mirror to the machine that holds the trunk.
cmd_receive() {
  away && die "receive is for the machine that holds the trunk"
  local name="${1:-}"
  case "$name" in
    */*) ;;
    *) die "receive needs <machine>/<name> — \`incoming\` lists what waits" ;;
  esac
  name="$(lane_named "$name")" || exit 1
  local p; p="$(lane_path "$name")"
  cmd_sweep >/dev/null
  [ -e "$p" ] && die "already there: $p (drop it first to take the lane again)"
  fits_the_link "$p"
  git -C "$ROOT" show-ref --verify --quiet "refs/heads/work/$name" \
    && die "a branch work/$name is already here (drop it first to take the lane again)"
  mirror_git fetch --quiet "$MIRROR" "refs/heads/sent/$name:refs/heads/work/$name" \
    || die "nothing sent as $name on $MIRROR (or no saved login for it — \`backup\` in a terminal asks for one)"
  # The stamp its machine's `gate` made, when it sent one (MEASURED ONCE).
  # Whatever stamp an earlier lane of this name left here goes first: a
  # lane that arrives without one arrives unmeasured.
  git -C "$ROOT" update-ref -d "$(gate_ref "$name")" 2>/dev/null
  mirror_git fetch --quiet \
    "$MIRROR" "+refs/heads/gated/$name:$(gate_ref "$name")" >/dev/null 2>&1 || true
  git -C "$ROOT" worktree add "$p" "work/$name" >/dev/null || die "worktree add failed"
  build_stands_apart "$p"
  furnish "$p"
  echo "$p"
}

# What other machines have sent. A lane already received says so.
cmd_incoming() {
  away && die "incoming is for the machine that holds the trunk"
  mirror_git ls-remote --heads "$MIRROR" 'refs/heads/sent/*/*' \
    | sed -n 's|.*refs/heads/sent/||p' \
    | while read -r name; do
        if git -C "$ROOT" show-ref --verify --quiet "refs/heads/work/$name"; then
          echo "$name (received)"
        else
          echo "$name"
        fi
      done
}

# What `open` and `receive` do to a lane's worktree, for one that is not a
# lane: the release round cuts its builds in `rel-<n>`, and runs the guide's
# screenshots there. The same function, so what a checkout needs before
# anything runs in it stays one answer for every checkout.
# ↩️It was made for the C engine's copy: the screenshots' sound scene read
# its peaks through that engine, and a worktree that only ever built
# release bundles had none — the import answered false, the pool stayed
# empty and every language's media pool shot failed (2026-10-22). The C
# went (2026-11-13); the packages are resolved here still.
cmd_furnish() {
  local p="${1:-}"
  [ -n "$p" ] || die "furnish needs a directory"
  require_worktree "$p"
  furnish "$p"
}

# The crates this machine's build of the workspace at $1 takes from a
# registry and has not downloaded: what `cargo fetch --locked --target
# <host_triple>` would download. ↩️The lock's every crate, every
# platform's, until 2026-11-07 — the Surface was told to fetch them all and
# 29 crates nobody had allowed came down with its four (관제,
# native-memory-safety). Why the list is not cargo's own, and how it was
# measured against cargo's: tool/crates_for_host.dart.
crates_not_here() {
  local home facts
  home="$(cargo_home)"
  facts="$(mktemp -d "${TMPDIR:-/tmp}/lane-crates.XXXXXX")"
  rustc --print cfg >"$facts/cfg" \
    && (cd "$1" && cargo metadata --locked --offline --no-deps --format-version 1) >"$facts/members.json" \
    && bash "$ROOT/tool/run.sh" crates_for_host "$1/Cargo.lock" "$facts/members.json" \
      "$facts/cfg" "$(host_triple)" "$home/registry/index" \
    | grep -vxF -f <(ls "$home"/registry/cache/*/ 2>/dev/null | sed -n 's/\.crate$//p') \
    | git_sources_not_here "$home"
  rm -rf "$facts"
}

# Of the lines on stdin, a git source (`git+<url>#<commit>`, as the lock
# names one) only where no database of it under the cargo home at $1 holds
# its commit — an offline build checks it out from there, and refuses with
# 「can't checkout … offline mode」 without; every other line as it is.
# 🗣️the-fx-sdk-zip-has-no-public-path (2026-12-09): the fx SDK came from
# git, and the refusal named registry crates alone — 「Not here:」 and none.
# ⛔`--git-dir`, never `-C`: a folder that is no repository would send git
# up to whichever repository holds it.
git_sources_not_here() {
  local line url name rev db
  while IFS= read -r line; do
    case "$line" in
      git+*'#'*) ;;
      *) printf '%s\n' "$line"; continue ;;
    esac
    url="${line#git+}"; url="${url%%#*}"; url="${url%%\?*}"
    rev="${line##*#}"
    name="${url##*/}"; name="${name%.git}"
    for db in "$1"/git/db/"$name"-*/; do
      [ -d "$db" ] && git --git-dir="$db" cat-file -e "$rev^{commit}" 2>/dev/null \
        && continue 2
    done
    printf '%s\n' "$line"
  done
}

# The platform this machine builds for when cargo is given none.
host_triple() {
  rustc -vV | tr -d '\r' | sed -n 's/^host: //p'
}

# The Android NDK's clang for the target $2 at the app's minSdk, then its
# llvm-ar, a line each — or nothing when this machine has no NDK. The SDK
# is the one Android Studio and Flutter name (ANDROID_HOME, or the trunk's
# android/local.properties — a lane has none of its own), its newest NDK:
# no version is named, each machine has its own (관제 12-10: the main PC
# 28.2, the Surface 30.0).
ndk_tools() {
  local p="$1" target="$2" sdk ndk bin api cc ar
  sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  [ -n "$sdk" ] || sdk="$(sed -n 's/^sdk\.dir=//p' "$ROOT/android/local.properties" \
    2>/dev/null | sed 's/\\:/:/g; s/\\\\/\//g; s/\\/\//g' | tr -d '\r')"
  ndk="$(ls -d "$sdk"/ndk/*/ 2>/dev/null | sort -V | tail -n 1)"
  bin="$(ls -d "$ndk"toolchains/llvm/prebuilt/*/bin 2>/dev/null | head -n 1)"
  api="$(sed -n 's/^ *minSdk = \([0-9][0-9]*\).*/\1/p' \
    "$p/android/app/build.gradle.kts" | head -n 1)"
  for cc in "$bin/$target$api-clang.cmd" "$bin/$target$api-clang"; do
    [ -f "$cc" ] && break
  done
  for ar in "$bin/llvm-ar.exe" "$bin/llvm-ar"; do
    [ -f "$ar" ] && break
  done
  [ -n "$bin" ] && [ -f "$cc" ] && [ -f "$ar" ] || return 0
  printf '%s\n%s\n' "$cc" "$ar"
}

# Whether the crate's library and tests compile for the target $4 — run in
# the lane $1, green kept by the input $2, written to the log $3.
# 🗣️ONE LAW, EACH TARGET ITS WAY OF KEEPING IT (공통 · 보드/인프라
# 2026-11-24, card the-linux-platform-tests-do-not-compile; 유저 11-24
# 「전플랫폼 최대한 통일하는방향으로」): the crate's tests compile for every
# target the engine ships on. fe9f8155b broke four tests behind
# cfg(target_os = "linux") and "macos", which compile on that target's cargo
# only — and no gate, CI or land asked any but Windows, so 브러시 found them
# by hand in WSL. Android is kept here — a check, never a run: no Android
# device is asked. Linux and Apple are a CI runner of their own OS (the
# card's (A) and (B)); the reason then was that the NDK's clang has Bionic's
# headers, not glibc's or the SDK's.
# THE NDK'S CLANG AND llvm-ar ARE HANDED OVER, and a machine without the
# NDK refuses: a check builds the build scripts, and image_encode's compiles
# libwebp for the target (유저 12-10, I-214-Q2 = 1 「libwebp 를 엔진에
# 넣는다」 — `cc` comes back into the lock with it). ↩️So they were while
# wasmtime's build script compiled C (🔬공통 07:2x: NDK 29, exit 0), and
# 9344cedb2 let them go when no crate compiled C (fx-plugin-sdk-publish,
# 2026-12-02): the reason it gave goes, and this is what it took away (관제
# 12-10 18:3x). Landed before libwebp: the land's check is the trunk's
# lane.sh, which a lane bringing both could not pass.
crate_compiles_for() {
  local p="$1" input="$2" log="$3" target="$4" commit="$5" green tools cc ar var from kept
  green="$(crate_green "$input" "compile-$target")"
  if [ -n "$green" ]; then
    echo "lane: crate — the tests compiled for $target here with the same input ($green) — not asked again"
    return 0
  fi
  tools="$(ndk_tools "${p:-$ROOT}" "$target")"
  cc="$(echo "$tools" | sed -n 1p)"
  ar="$(echo "$tools" | sed -n 2p)"
  if [ -z "$cc" ]; then
    echo "lane: crate — no Android NDK here to compile the tests for $target with" \
      "(ANDROID_HOME, or sdk.dir in $ROOT/android/local.properties, and its ndk/ —" \
      "Android Studio's SDK Manager installs one)" >&2
    return 1
  fi
  var="$(echo "$target" | tr '-' '_')"
  echo "lane: crate — the tests compile for $target"
  from=$(wc -l <"$log")
  (export "CC_$var=$cc" "AR_$var=$ar"; crate_cargo "$([ -n "$p" ] && echo gate || echo release)" "$p" "$commit" \
    check --locked --offline --target "$target" --lib --tests) >>"$log" 2>&1 || {
    tail -n +$((from + 1)) "$log" | grep -aqE 'offline mode|--offline was specified' \
      && echo "lane: crate — this machine has not downloaded every crate $target takes" \
        "(the engine's Android build fetches them; a download is the user's to allow)" >&2
    tail -n +$((from + 1)) "$log" | grep -aE -A4 '^error' | head -20 >&2
    kept="${log%/*}/lane-crate-$target-red-$(date +%Y%m%d-%H%M%S).log"
    tail -n +$((from + 1)) "$log" >"$kept"
    echo "lane: crate — the tests do not compile for $target (kept: $kept)" >&2
    return 1
  }
  keep_crate_green "$input" "compile-$target" "compiled" "$commit"
}

# The test cargo named running past 60 seconds first in [1] — the one that
# began to wait first, where a hang holds the rest behind it — and how many
# said so. Empty when none did (a hang in the build).
hung_tests() {
  local said
  said="$(tr -d '\r' <"$1" | grep -a ' has been running for over 60 seconds$' \
    | sed -E 's/^test (.*) has been running for over 60 seconds$/\1/')"
  [ -n "$said" ] || return 0
  echo "$(echo "$said" | head -n 1)$( n=$(echo "$said" | wc -l | tr -d ' ');
    [ "$n" -gt 1 ] && echo " (and $((n - 1)) more past 60 s)")"
}

# cargo with the arguments after $3, on the engine at the commit $3 — in the
# landing's own place for the profile $1 (cargo_turn.sh, THE LANDING HAS ITS
# OWN PLACE) where this is a land, or there is no checkout at $2; else in the
# checkout at $2, in the turn every lane takes.
# 🚨A commit, not what lies in the lane: a land measures what it merges.
crate_cargo() {
  local profile="$1" p="$2" commit="$3"; shift 3
  if [ -n "$(landing_place)" ] && { [ -n "$HELD_TURN" ] || [ -z "$p" ]; }; then
    bash "$ROOT/tool/cargo_turn.sh" --landing "$profile" "$commit" "$@"
  else
    (cd "$p/packages/gpu_engine/rust" && bash "$ROOT/tool/cargo_turn.sh" "$@")
  fi
}

# Refusal 8, runnable on its own. The header says why it is there. 🆕For a
# reason (관제 2027-01-01, tool/whole_run.sh): a land asks it of what it
# lands, and a lane runs its own tests.
cmd_crate() {
  local name="${1:-}"; [ -n "$name" ] || die "crate needs a name"
  name="$(lane_named "$name")" || exit 1
  local p; p="$(lane_path "$name")"
  require_worktree "$p"
  whole_run_allowed "엔진 시험 전체 — $name" || exit 2
  crate_tests "$name" "$p" "$(git -C "$p" rev-parse HEAD)" gate android
}

# What a land leaves for after it, asked of the commit $2 — the trunk as it
# stands when none is given: the tests in plain `release`, as the app ships
# the engine, before a build goes out; that they compile for `android`,
# beside the wide check (tool/master_check.dart).
cmd_engine() {
  local what="${1:-}" asked="${2:-$TRUNK}" commit
  case "$what" in release | android | ahead) ;; *) die "engine takes release or android, and a commit" ;; esac
  commit="$(git -C "$ROOT" rev-parse -q --verify "$asked^{commit}")" \
    || die "engine $what needs a commit, and $asked is none"
  [ -n "$(landing_place)" ] || die "engine $what runs in the landing's own place, and this machine names none
  Write the folder it may take — some 20 GB — in $MACHINE_FOLDER/landing_place."
  export ANICEL_WHOLE="${ANICEL_WHOLE:-착지 뒤의 엔진 시험}"
  if [ "$what" = ahead ]; then  # what a land would ask of it ([crate_gate])
    local android=; ! android_touched "$TRUNK" "$commit" || android=android
    crate_tests "${commit:0:10}" "" "$commit" gate ${android:+"$android"}
  else
    crate_tests "${commit:0:10}" "" "$commit" "$what"
  fi
}

# The engine's tests at the commit $3 in each profile after it, the checkout
# at $2 holding it — or none, and the landing's place lays it. $1 names it
# in what is said. `android`, the last of them, is no profile: that they
# compile for it.
# The builds that answer for the landing's one (`gate`) at the commit $1:
# itself, where that commit's engine has it ([profile.gate], Cargo.toml), and
# the two it stands for where it does not — this script lands before it does,
# and a release branch may be cut from before it.
gate_builds() {
  if git -C "$ROOT" show "$1:packages/gpu_engine/rust/Cargo.toml" 2>/dev/null \
    | tr -d '\r' | grep -qxF '[profile.gate]'; then echo gate
  else echo "debug release"; fi
}

crate_tests() {
  local name="$1" p="$2" commit="$3"; shift 3
  # shellcheck disable=SC2046
  [ "$1" != gate ] || { shift; set -- $(gate_builds "$commit") "$@"; }
  command -v cargo >/dev/null 2>&1 || die "cargo is not on PATH — this is refusal 8
  The lane changed what the GPU engine crate's tests answer to. Put this
  machine's Rust on PATH, with its RUSTUP_HOME and CARGO_HOME, and run it again."
  local logs="$p/build" profile flag from passed red= unasked= code hung past
  local at="$p"
  [ -n "$p" ] || { logs="$(landing_place)/release/build"; at="$(landing_place)/release/checkout"; }
  local log="$logs/lane-crate.log"
  mkdir -p "$logs"
  : >"$log"
  # 🆕THE SAME INPUT, GREEN HERE, IS NOT ASKED AGAIN (관제 2026-11-14, card
  # a-land-runs-the-crate-tests-the-lane-already-passed-here; 유저 「레인
  # 보낼때도 검사하고 착지때도 검사하는건가? 비효율적아닌가?」): a lane run
  # with `crate` before it landed, or a land whose rebase changed nothing
  # the tests read, asked this GPU the same question twice — the picture
  # pool's land that day ran both profiles again on a rebase that changed
  # no Rust. A profile green on this machine with the same input
  # (crate_input) answers for itself, as the test cache's green does for a
  # suite; everything else runs as it always did. Another machine's green
  # answers for nothing here (the header: A STAMP DOES NOT STAND FOR IT).
  # ⚖️What the input leaves out: the GPU's driver. A driver Windows updated
  # under a green is not asked until the input changes.
  local input todo= green kept android= built
  if [ -n "$p" ]; then input="$(crate_input "$p")"; else input="$(crate_input_at "$commit")"; fi
  for profile in "$@"; do
    [ "$profile" != android ] || { android=1; continue; }
    green="$(crate_green "$input" "$profile")"
    if [ -n "$green" ]; then
      echo "lane: crate — $profile green here with the same input ($green) — not run again"
    else
      crate_last_green "$profile" "$commit"
      todo="$todo $profile"
    fi
  done
  # The profiles green here: what is left to ask is the Android build.
  if [ -z "$todo" ]; then
    [ -n "$android" ] || return 0
    step android crate_compiles_for "$p" "$input" "$log" aarch64-linux-android "$commit" \
      || die "the GPU engine crate's tests do not compile for aarch64-linux-android — this is refusal 8; the whole log: $log"
    return 0
  fi
  # 🗣️ONE BUILD ANSWERS WHAT TWO DID (유저 2027-01-01 「개발용엔진을 따로
  # 돌리는 이유가뭐야? 못합치나?」): [profile.gate], the engine's Cargo.toml —
  # release's optimizer and the shaders the app ships, with the assertions,
  # the overflow checks and the validation layer of a debug build.
  # ↩️Both builds (관제 2026-11-05, gpu-engine-skeleton) till then: a debug
  # build's wgpu turned InstanceFlags::DEBUG on, and on DX12 that compiles
  # every shader with optimizations skipped (wgpu-hal 30, dx12/shader_
  # compilation.rs) — the grid kernel's X3507 failed in release alone, with
  # debug green on the same tree. The flags are the engine's own word now
  # (platform::instance).
  # 🚨ONE RED HIDES NOTHING (관제 2026-11-07, gpu-engine-skeleton): every
  # crate runs past a red one (--no-fail-fast) and release runs after a red
  # gate, as the GPU engine's CI runs them (.github/workflows/gpu-engine.yml
  # says why) — a gate that named the first red alone refused again, for
  # the next one, once that was fixed.
  # ↩️BUT A LAND STOPS AT ITS FIRST RED (관제 2026-12-03, card
  # a-land-gate-runs-on-after-its-first-red): page-apart-vulkan's debug
  # went red at 20:00, and the land ran release and the Android check on
  # to 20:12 while three lands waited for its turn. A run that holds the
  # turn (HELD_TURN) names its red and what it left unasked, and gives the
  # turn back; `crate`, which holds none, still runs past every red.
  for profile in $todo; do
    if [ -n "$red" ] && [ -n "$HELD_TURN" ]; then
      unasked="$unasked $profile"
      continue
    fi
    case "$profile" in
      release) flag=--release ;;
      debug) flag=--profile=dev ;;
      *) flag=--profile=gate ;;
    esac
    still_landing
    echo "lane: crate — the GPU engine's tests ($profile)"
    from=$(wc -l <"$log")
    # The trunk's target folder: every lane reuses what the trunk and the
    # lanes before it compiled (wgpu is minutes cold) — in its turn, which
    # every cargo building there takes (tool/cargo_turn.sh says why).
    # Offline — the law is above resolve_offline. Cargo names one missing
    # crate at a time, and not always the one: with cpal gone it said no
    # `symphonia` was found, so the list is crates_not_here's.
    # 🆕A HUNG RUN ENDS AT THE TURN'S CEILING (cargo_turn.sh, A HUNG RUN
    # GIVES THE TURN BACK — card
    # a-hung-crate-test-holds-the-landing-turn-for-everyone): red here,
    # naming the test that waited first, and the land gives its turn back.
    crate_cargo "$profile" "$p" "$commit" \
      test --locked --offline --no-fail-fast --workspace "$flag" >>"$log" 2>&1 || {
      code=$?
      # It ran for nobody in a turn, and the machine was wanted elsewhere.
      [ "$code" -ne 75 ] || die "$(grep -a 'gave way after' "$log" | tail -n 1)"
      if [ "$code" -eq 124 ]; then
        tail -n +$((from + 1)) "$log" >"$log.part"
        hung="$(hung_tests "$log.part")"
        past="$(grep -ao 'cargo ran past [0-9]* s' "$log.part" | tail -n 1 | sed 's/cargo //')"
        rm -f "$log.part"
        echo "lane: crate tests $past — ${hung:-no test said it ran past 60 s (the build, or between crates)}" >&2
        red="$red $profile($past — ${hung:-in the build})"
        kept="$logs/lane-crate-$profile-red-$(date +%Y%m%d-%H%M%S).log"
        tail -n +$((from + 1)) "$log" >"$kept"
        echo "lane: crate — $profile red (kept: $kept)" >&2
        continue
      fi
      tail -n +$((from + 1)) "$log" | grep -aqE 'offline mode|--offline was specified' \
        && not_downloaded \
          "this machine has not downloaded every crate its build takes — this is refusal 8" \
          "$(crates_not_here "$at/packages/gpu_engine/rust" | tr '\n' ' ')" \
          "$(cargo_home)/registry/cache · $(cargo_home)/git/db" \
          "(cd $at/packages/gpu_engine/rust && cargo fetch --locked --target $(host_triple))" "$log"
      tail -n +$((from + 1)) "$log" | grep -aE '^test .*FAILED|panicked|^error' | head -15 >&2
      # 🗣️A RED KEEPS ITS EVIDENCE (관제 2026-11-14, same card): the next
      # run empties the log, and a red seen under load and run again green
      # left nothing to read — canvas base's posed-row mask test, that day.
      # Its part of the log stays under a name no run reuses.
      kept="$logs/lane-crate-$profile-red-$(date +%Y%m%d-%H%M%S).log"
      tail -n +$((from + 1)) "$log" >"$kept"
      echo "lane: crate — $profile red (kept: $kept)" >&2
      red="$red $profile"
      continue
    }
    # Each crate of the workspace says its own `test result`, the last one
    # a doc-test of nothing ("0 passed"): what passed is their sum.
    built=$(tail -n +$((from + 1)) "$log" | sed -n 's/^cargo_turn: built in \([0-9]*\) s$/\1/p' | tail -n 1)
    step_took engine_build "${built:-0}"
    passed=$(tail -n +$((from + 1)) "$log" | grep -a '^test result' \
      | awk '{ n += $4 } END { print n + 0 }')
    # ⛔A RUN THAT PASSED NO TEST IS NOT GREEN (관제 2026-11-06): it exits 0
    # as a run of every test does.
    [ "$passed" -gt 0 ] \
      || die "the GPU engine crate ran no test in $profile — this is refusal 8; the whole log: $log"
    echo "lane: crate — $profile green ($passed passed)"
    keep_crate_green "$input" "$profile" "$passed passed" "$commit"
  done
  if [ -n "$red" ] && [ -n "$HELD_TURN" ] && [ -n "$android" ]; then
    unasked="$unasked aarch64-linux-android(compile)"
  elif [ -n "$android" ]; then
    step android crate_compiles_for "$p" "$input" "$log" aarch64-linux-android "$commit" \
      || red="$red aarch64-linux-android(compile)"
  fi
  [ -z "$red" ] \
    || die "the GPU engine crate's tests are red in$red — this is refusal 8; the whole log: $log${unasked:+
  Not asked, for this land holds the turn the others wait for:$unasked —
  \`ANICEL_WHOLE=\"<why>\" bash tool/lane.sh crate $name\` asks them all, holding no turn.}"
}

# Is the lane's working tree exactly its commits? Printing what is not.
# `land` asks it twice — before the rebase, and after the gates (refusal 7) —
# and both times through this one function, so the two answers cannot drift.
lane_is_clean() {
  local p="$1"
  # The platform folders are rewritten by the build hooks on every run; they are
  # never anyone's change.
  git -C "$p" checkout -- linux macos windows 2>/dev/null
  # ⚠️UNTRACKED FILES COUNT. `--untracked-files=no` would let a new file the
  # author forgot to `git add` sit in the lane and vanish with the worktree —
  # the merge would take the callers and leave the file they call. Anything
  # .gitignore covers is already invisible here, so what is left is real work.
  # ⚠️REFRESH THE STAT CACHE FIRST. git calls a file modified when its mtime
  # moved, before comparing any bytes — and anything that merely READS a
  # worktree can move an mtime (a fleet of review agents opening files did it
  # twice on 2026-09-08). Without this, `land` refuses a lane whose content is
  # identical to HEAD and the author goes looking for a change that is not
  # there. `--refresh` compares the bytes and rewrites the cache; it changes
  # no file and stages nothing, so a REAL edit still stops the land.
  git -C "$p" update-index -q --really-refresh >/dev/null 2>&1 || true
  [ -z "$(git -C "$p" status --short)" ] && return 0
  git -C "$p" status --short >&2
  return 1
}

# The turn this process holds while it lands (`land_turn` sets it).
HELD_TURN=

# A LAND THAT MOVES ON IS ALIVE, as one that waits is. Its turn's age is
# how long since it last did either, so a land refreshes the turn at every
# gate and while it waits; a turn taken over for its age is a hung land's,
# never a long one's.
# ↩️It was stamped once, when it was taken (관제 2026-11-11, card
# a-long-land-loses-its-turn-at-45-minutes): a land that touched the crate
# ran its gates for 48 minutes, the next land took its turn at 45, and that
# land's fast-forward was refused — its gates run for nothing.
# `touch -c`: a turn that is gone stays gone — a FILE of that name would
# stand in every land's way after.
# ↩️And it was stamped between the gates alone (관제 2026-11-12, same card,
# 브러시/렌더링's reading): `tile-blocks-on-rust`'s native gate ran for 61
# minutes beside a wide test run, and a Surface lane took the turn at 45 —
# so the native gate stamped between its steps too, and its parity run
# wrote a beat inside the turn at every batch (`affected_tests.dart`) —
# till both went with the C engine (2026-11-13).
# 🚨A LAND WHOSE TURN WAS TAKEN STOPS HERE (same day): that land ran its gates
# on for sixteen minutes beside the land that took the turn — two at once,
# what the turn is there to prevent — to have its fast-forward refused.
still_landing() {
  [ -n "$HELD_TURN" ] || return 0
  local holder=
  { read -r holder <"$HELD_TURN/pid"; } 2>/dev/null
  [ "$holder" = "$$" ] || die "this land's turn was taken over — another land holds it now
  Its gates went longer than the turn's 45 minutes without a sign of life.
  Land again once that land is done: this one would be refused at the
  fast-forward, on a master it never measured."
  touch -c "$HELD_TURN"
}

# ROOM FIRST (the head of this file: THE GATES ASK THE MACHINE). $1 is
# `land` for a land's gates — the headroom alone — and anything else for a
# run that takes one of the four places.
# ⛔An instrument that cannot measure launches nothing: 「no answer」 is not
# 「room」.
# 🪟Nor while the machine's measurement window is open (card
# a-quiet-window-drains-in-minutes, 2026-11-17 — tool/measure_window.dart):
# asked in the same loop as the room, so a window that opens while the
# gates wait for room holds them too. Gates already running run to their
# end; the crate's cargo after them waits in cargo_turn.sh.
room_first() {
  local flag= seen= rc told= ROUNDS=
  [ "$1" = land ] && flag=--land
  while :; do
    if window_holds_lands; then
      [ "$told" = window ] || echo "lane: $(window_words)"
      told=window
    elif seen="$(bash "$ROOT/tool/run.sh" flutter_room ${flag:+"$flag"} 2>&1)"; then
      return 0
    else
      rc=$?
      [ "$rc" -eq 1 ] || die "the machine's room could not be measured — nothing was launched
  $seen"
      [ "$told" = room ] || echo "lane: no room for the gates yet ($seen) — waiting"
      told=room
    fi
    if a_minute_round 20; then
      still_landing
    fi
    nap 20
  done
}

# gates_folder: a folder of this run's own in the temp folder → $GATES_IN;
# those of runs that are gone go first.
# 🚨WHAT A GATE MAKES GOES WITH IT (2026-12-27, card the-main-pc-c-drive-
# keeps-filling-up). `flutter test` removes what it compiled only when it
# ends by itself: a land cut in the middle — the machine froze, a session
# was stopped — left its flutter_tools.* on C: for good, 0.3 to 0.8 GB each,
# five of them in eight days. The tests a session runs keep theirs in a
# folder of the run (RunTemp, tool/test_queue.dart); the gates now do too.
# ⛔Not a sweep of flutter_tools.* itself: the user's Android Studio makes
# those as well.
gates_folder() {
  local at="${TMPDIR:-/tmp}" left
  for left in "$at"/lane-gates-*; do
    [ -d "$left" ] || continue
    kill -0 "${left##*-}" 2>/dev/null || rm -rf "$left"
  done
  GATES_IN="$at/lane-gates-$$"
  rm -rf "$GATES_IN"
  mkdir -p "$GATES_IN/made"
}

# THE GATES A LANDING STANDS BEHIND, on the lane at $2 as it is checked
# out — refusals 3, 5 and 8. `land` runs them after its rebase and `gate` on a
# lane as it stands: the same lines, so a stamp vouches for exactly what a
# land would have measured. $3 says which of the two is asking, for the
# room alone.
# ⚡ANALYZE AND THE ARCHITECTURE TESTS RUN TOGETHER (유저 2026-10-18,
# tests-crowd-the-machine-Q2 「착지 게이트만 예외로 동시에」 — the one
# exception to CLAUDE.md's 「같은 워크트리 동시 금지」). Measured on the idle
# main PC that night: analyze held about one core for 77s, and the
# architecture tests queued on one compiler for 93s. One after the other a
# land paid both; side by side it pays the longer. They share no file:
# analyze writes nothing under build/, and the gates run on a furnished tree.
# 🆕THE STRUCTURE TESTS ARE ASKED THROUGH `affected_tests` (관제
# 2027-01-01): ten files a compile — the 252 of them took 19 minutes of one
# suite a file each, and 5 as one program (캔버스 베이스, card tests-without-
# a-window-run-as-one-program) — and a file green here with the same inputs
# is not run again: they are run once at a bundle's end, and the land that
# follows on the same tree asked the machine for all of them over.
# Each one's output is KEPT, so a red one is shown without being run again
# — the old shape ran a red gate a second time just to print it.
# The tests a land asks, a file a line: every one of test/architecture, and
# what stands near what the lanes changed — one import away, past no hub's
# tests. 🆕NEAR TOO (관제 2027-01-01): a bundle's end was asked its near tests
# by hand, and no land by itself asked any; that day they held two lanes
# that were green apart and red on each other.
# 🚨NONE OF THEM IS LEFT TO THE WIDE CHECK, HOWEVER MANY (관제 2027-01-02): a
# change every test reads (test/flutter_test_config.dart) chose all of them,
# which was past 1,500, so none was asked. The icon font was drawn anew in a
# bundle of eighteen lanes and they landed unasked, in six minutes, while the
# wide check stood still. Such a change is asked of the tests that read it
# themselves, the rest of the bundle as ever, and its name goes into the file
# $2 — and where they cannot be chosen at all, the gate is red.
tests_of_the_land() {
  local p="$1" past="${2:-/dev/null}" said near
  said="$(cd "$p" && bash "$ROOT/tool/run.sh" \
    affected_tests --base "$TRUNK" --few 30 --readers-alone --list 2>&1)" \
    || { echo "lane: the tests near the change could not be chosen: $(tail -n 3 <<<"$said")" >&2; return 1; }
  said="$(tr -d '\r' <<<"$said")"
  sed -n 's/^\[affected\] read by every test, asked of their own readers: //p' <<<"$said" >"$past"
  near="$(grep '^test/.*_test\.dart$' <<<"$said")"
  { (cd "$p" && find test/architecture -name '*_test.dart' 2>/dev/null); printf '%s\n' "$near"; } \
    | grep . | sort -u
}

# Whether `flutter analyze` said nothing of this very tree on this machine —
# the tests keep their own greens by what each reads (tool/test_results.dart);
# an analyze reads all of it, so its key is the tree's and Flutter's.
# Empty of a checkout with an edit in it.
analyze_key() {
  [ -z "$(git -C "$1" status --porcelain)" ] || return 0
  echo "$(git -C "$1" rev-parse 'HEAD^{tree}') $(git hash-object \
    "$(dirname "$(command -v flutter)")/cache/flutter.version.json" 2>/dev/null)"
}
analyze_was_clean() { [ -n "$1" ] && grep -qxF -- "$1" "$MACHINE_FOLDER/analyze_greens" 2>/dev/null; }
# Kept for the tree $2 that was asked, where $1 still holds it.
analyze_is_clean() {
  [ -n "$2" ] && [ "$(analyze_key "$1")" = "$2" ] || return 0
  mkdir -p "$MACHINE_FOLDER"
  echo "$2" >>"$MACHINE_FOLDER/analyze_greens"
}

# The checkout $1 analyzed in the machine's line, where it was not yet: its
# green is kept for its tree, so a land of that very tree asks no more.
analyzed_clean() {
  local tree; tree="$(analyze_key "$1")"
  [ -n "$tree" ] || { echo "lane: $1 holds an edit nobody committed — an analysis of it is nobody's green" >&2; return 1; }
  analyze_was_clean "$tree" && { echo "lane: analyze was clean on this very tree — not run again"; return 0; }
  (cd "$1" && bash "$ROOT/tool/run.sh" test_queue timeout 2700 flutter analyze --no-pub) || return 1
  analyze_is_clean "$1" "$tree"
  analyze_was_clean "$(analyze_key "$1")" \
    || { echo "lane: $1 was written in while it was analyzed" >&2; return 1; }
}

# The whole analysis of the checkout it stands in, asked once more where it
# ended with no word of what it found. 🔬2027-01-03 00:44: one stopped after
# 「Analyzing…」 with 127 on the full machine, on a tree it then had nothing
# to say of, and the bundle of two was halved for it.
analyzed_to_a_word() {
  local said rc
  said="$(flutter analyze --no-pub 2>&1)"; rc=$?
  printf '%s\n' "$said"
  [ "$rc" -ne 0 ] && ! grep -qE 'issues? found|[^ ] • ' <<<"$said" || return "$rc"
  echo "lane: the analysis ended ($rc) and said nothing of what it found — asked once more"
  step_took analyze_again 1
  flutter analyze --no-pub
}

# The same of what the lane in $1 changed and what imports it alone
# (tool/near_analysis.dart says what that is, and what it misses): what a lane
# is asked before it is firm (관제 2027-01-02). ⛔The land's own stays of
# everything ([gates]), and this green is none of it.
analyzed_near() {
  local tree near; tree="$(analyze_key "$1")"
  [ -n "$tree" ] || { echo "lane: $1 holds an edit nobody committed — an analysis of it is nobody's green" >&2; return 1; }
  analyze_was_clean "$tree" || analyze_was_clean "near $tree" \
    && { echo "lane: analyze was clean on this very tree — not run again"; return 0; }
  mapfile -t near < <(cd "$1" && bash "$ROOT/tool/run.sh" near_analysis "$TRUNK" 2>/dev/null | tr -d '\r' | grep .)
  [ "${near[0]:-}" != whole ] || { analyzed_clean "$1"; return; }
  if [ "${#near[@]}" -gt 0 ]; then
    echo "lane: dart analyze of ${#near[@]} files — what changed, and what imports it"
    (cd "$1" && bash "$ROOT/tool/run.sh" test_queue timeout 1200 dart analyze --fatal-infos "${near[@]}") || return 1
  fi
  [ "$(analyze_key "$1")" = "$tree" ] || { echo "lane: $1 was written in while it was analyzed" >&2; return 1; }
  mkdir -p "$MACHINE_FOLDER" && echo "near $tree" >>"$MACHINE_FOLDER/analyze_greens"
}
# Tells 관제, once a commit, that the lane in $1 needs a Mac's green before it
# lands: a Mac takes only what stands on origin, and what goes there is a
# person's to send. ↩️관제 2027-01-02: a lane's need of the Mac was first
# known as it was firm, and the night lost an hour to it. Asked where its
# owner has it analyzed, which is before that.
the_mac_is_asked_for() {
  local head files name line; head="$(git -C "$1" rev-parse HEAD)"
  apple_touched "$TRUNK" "$head" && ! apple_green "$head" || return 0
  echo "lane: Apple's own changed, and no Mac was green on it — it lands once one is"
  ! grep -qxF "$head" "$MACHINE_FOLDER/mac_asked" 2>/dev/null && [ -n "${ANICEL_BOARD:-}" ] || return 0
  name="$(git -C "$1" branch --show-current)"
  files="$(apple_files "$TRUNK" "$head" | head -8 | tr '\n' ' ')"
  line="$(mktemp "${TMPDIR:-/tmp}/lane-mac.XXXXXX")"
  printf '{"id":"a-lane-asks-for-the-mac","kind":"item","title":"맥의 초록이 있어야 앉는 레인","owner":"관제","from":"보드/인프라","to":"관제","note":"도구가 적음: **%s** @%s 는 애플 쪽을 바꿨고 맥의 초록이 없다. 그 끝을 origin 에 올리고 맥에 `tool/apple_tests.sh all` 을 청한다. 바뀐 것: %s"}\n' \
    "${name:-이름 없는 끝}" "$head" "$files" >"$line"
  if bash "$ROOT/tool/run.sh" board_say "$ANICEL_BOARD" "$line" >/dev/null 2>&1; then
    echo "$head" >>"$MACHINE_FOLDER/mac_asked"
    echo "lane: 관제 is told of it on the board"
  else
    echo "lane: ⚠️the board did not take it — tell 관제: $name @$head needs the Mac" >&2
  fi
  rm -f "$line"
}
cmd_analyze() {
  local at; at="$(git rev-parse --show-toplevel 2>/dev/null)" || die "stand in the checkout to analyze"
  the_mac_is_asked_for "$at"
  if [ "${1:-}" = whole ]; then analyzed_clean "$at"; else analyzed_near "$at"; fi || die "analyze is not clean in $at"
}

gates() {
  local name="$1" p="$2" out analyze architecture analyzed tested tree reds
  # Asked first: a refusal that takes no run.
  [ "${3:-}" != land ] || step apple platforms_asked "$p"
  room_first "${3:-}"
  at_idle
  resolve_offline "$p" 3
  gates_folder
  out="$GATES_IN"
  echo "lane: flutter analyze (no arguments) and the tests in test/architecture, together"
  tree="$(analyze_key "$p")"
  if analyze_was_clean "$tree"; then
    echo "lane: analyze was clean on this very tree — not run again"
    : > "$out/analyze" &
  else
    (cd "$p" && step analyze analyzed_to_a_word) > "$out/analyze" 2>&1 &
  fi
  analyze=$!
  tests_of_the_land "$p" "$out/past" > "$out/tests" \
    || { end_tree "$analyze"; die "no tests, no landing"; }
  asked_by_the_land "$out/tests" "$out/past"
  (cd "$p" && TMP="$out/made" TEMP="$out/made" TMPDIR="$out/made" \
    ANICEL_WHOLE="착지의 관문 — $name" step tests bash "$ROOT/tool/run.sh" affected_tests \
    --files-from "$out/tests" --red-words "$out/words" --outside-the-line) > "$out/architecture" 2>&1 &
  architecture=$!
  wait "$analyze"; analyzed=$?
  wait "$architecture"; tested=$?
  # A red gate keeps its whole output in the lane, beside the crate log.
  # 관제 2026-11-05 (i163-dropper-no-paper): an architecture run went red
  # with no [E] line, the folder was removed, and the same tree was green
  # again — which test it was is lost for good.
  mkdir -p "$p/build"
  cp "$out/analyze" "$p/build/lane-analyze.log"
  cp "$out/architecture" "$p/build/lane-architecture.log"
  rm -f "$p/build/lane-red-words"
  [ ! -s "$out/words" ] || cp "$out/words" "$p/build/lane-red-words"
  rm -rf "$out"
  # A red gate says both exit codes. 저장 2026-12-01 (card
  # a-gate-red-with-every-test-passing-keeps-no-exit-code): the Surface's
  # architecture run passed all 689 — 「All tests passed!」 its last line,
  # no [E] — and flutter test still ended non-zero; the same tree was green
  # again, and the code, the one witness left, was read and dropped.
  if [ "$analyzed" -ne 0 ] || [ "$tested" -ne 0 ]; then
    echo "lane: the gates ended analyze=$analyzed · architecture=$tested" >&2
  fi
  if [ "$analyzed" -ne 0 ]; then
    tail -20 "$p/build/lane-analyze.log" >&2
    die "analyze is not clean — this is refusal 3; the whole log: $p/build/lane-analyze.log"
  fi
  if [ "$tested" -ne 0 ] && [ "${3:-}" = land ] && better_is_mended "$name" "$p"; then
    tested=0
    tree="$(analyze_key "$p")"
  fi
  if [ "$tested" -ne 0 ] && [ "${3:-}" = land ] && red_as_the_trunk_is "$name" "$p/build/lane-red-words"; then
    tested=0
  fi
  if [ "$tested" -ne 0 ]; then
    # Which tests hold landings up, and how often: when, whose, which.
    # ↩️Asked on 2027-01-02 which of them a lane is to ask before its gate,
    # there was no count: a landed lane's logs go with it.
    cut -f1 "$p/build/lane-red-words" 2>/dev/null | sort -u \
      | sed "s#^#$(date +%Y-%m-%dT%H:%M:%S)\t$name\t#" >>"$MACHINE_FOLDER/gate_reds.tsv"
    reds="$(grep -a '^\[affected\] RED ' "$p/build/lane-architecture.log")"
    if [ -n "$reds" ]; then
      echo "$reds" >&2
    elif grep -q '\[E\]' "$p/build/lane-architecture.log"; then
      grep -A4 '\[E\]' "$p/build/lane-architecture.log" | head -20 >&2
    else
      # Red without [E]: a crash, or a run that never reported a test.
      tail -20 "$p/build/lane-architecture.log" >&2
    fi
    reds="$(sed 's/^\[affected\] RED \([^ ]*\) .*/\1/' <<<"$reds" | tr '\n' ' ')"
    die "the architecture gate is red${reds:+ — ${reds% }}; the whole log: $p/build/lane-architecture.log
  A 'grew past' failure is the lane's. A 'ceiling is slack' failure is the
  trunk's: land the lane, then lower the ceiling to the measured number."
  fi

  # The files that took minutes, for whose they are to divide (affected_tests'
  # longFiles): a gate ends no sooner than its longest.
  sed -n '/^\[affected\] ⏳/,/^\[affected\] [^ ]/{/^\[affected\] ⏳/p;/^\[affected\]   /p;}' "$p/build/lane-architecture.log"
  analyze_is_clean "$p" "$tree"
  still_landing
  crate_gate "$name" "$p"
}

# Whether the trunk, as it stands in the main checkout, was green in a file
# the words in $1 are red in: then a red is the lane's, and nothing is run.
# Its own last landing asked most of them, and every green is kept by what
# its file read (affected_tests), a landing's with the other bundles'.
# ↩️A checkout of the trunk was made and furnished first, and its tests run,
# to hear the same: 18:51 to past 18:58 on 2027-01-02, seven lanes waiting,
# for two files master had been green in.
trunk_is_known_green() {
  local asked left
  asked="$(mktemp "${TMPDIR:-/tmp}/lane-known.XXXXXX")"
  cut -f1 "$1" | sort -u >"$asked"
  left="$(cd "$ROOT" && bash tool/run.sh affected_tests --list --bundle --files-from "$asked" 2>/dev/null)" \
    || { rm -f "$asked"; return 1; }
  left="$(comm -23 "$asked" <(tr -d '\r' <<<"$left" | tr '\\' / | sort -u))"
  rm -f "$asked"
  [ -n "$left" ] || return 1
  echo "lane: $TRUNK was green in $(tr '\n' ' ' <<<"$left")— the red is the lane's"
}

# Whether all that is red in the lane at $2 is a ratchet saying something got
# BETTER: then its ceilings are lowered and its ledgers' lines taken out here
# (tool/mend_ratchets.dart, which goes down only), those files are asked
# again with the analyzer's word on them, and they are committed on the lane.
# Anything less and the lane is as it was, and red.
# ↩️A gate was lost for each, twenty minutes (관제 2027-01-02: 「좋아진 쪽의
# 빨강은 관문이 스스로 고쳐 커밋하고 그 파일만 다시 물어」): a lane asks the
# architecture tests here first, and what two lanes lower together neither
# can know.
better_is_mended() {
  local p="$2" log="$2/build/lane-better.log" files list
  [ -s "$p/build/lane-red-words" ] && lane_is_clean "$p" 2>/dev/null || return 1
  files="$(cd "$ROOT" && dart tool/mend_ratchets.dart "$p" "$p/build/lane-architecture.log" "$p/build/lane-red-words" 2>/dev/null)" \
    && [ -n "$files" ] || return 1
  files="$(tr -d '\r' <<<"$files")"
  list="$p/build/lane-better"; printf '%s\n' "$files" >"$list"
  if (cd "$p" && dart analyze --fatal-infos $files \
      && bash "$ROOT/tool/run.sh" affected_tests --outside-the-line --files-from "$list") >"$log" 2>&1 \
    && git -C "$p" commit -q -m "Lower what got better in the ratchets" -m "By the landing of work/$1: a count that fell, a line paid off." \
      -m "$MENDED" -- $files; then
    echo "lane: the ratchets got better, and are lowered on work/$1 — $(tr '\n' ' ' <"$list")"
    return 0
  fi
  git -C "$p" checkout -q -- $files
  return 1
}

# What the commit of a mended ratchet ends with, and no other.
MENDED="Mended-by: the landing's gate"

# The commit the lane at $1 was measured on, its gates begun at $2: that
# one, or the one they laid on it themselves.
measured_at() {
  local now; now="$(git -C "$1" rev-parse HEAD)"
  [ "$now" != "$2" ] && [ "$(git -C "$1" rev-parse HEAD~1)" = "$2" ] \
    && git -C "$1" log -1 --format=%b | grep -qxF "$MENDED" || now="$2"
  echo "$now"
}

# Whether the trunk is red by itself with every word in $2 — each red test of
# the lane at $1, by its file, its name and its reason (affected_tests'
# `--red-words`) — asked of the trunk as it stands, in a checkout of its own
# beside the landing's. Then the red is none of the lane's: it lands, and the
# board and the control tower are told what stands red under everybody.
# ⛔A FILE IS NOT ENOUGH, NOR A TEST'S NAME (관제 2027-01-02: 「파일이 아니라
# 시험의 이름과 실패의 말로 견주어야」): that morning one file held a red of the
# trunk's, 318 pixels off, and two of the lane that stood here, 404 and 948.
# A red that gives no reason is the lane's.
red_as_the_trunk_is() {
  local name="$1" words="$2" place at log theirs mine
  place="$(landing_place)"
  [ -n "$place" ] && [ -s "$words" ] && ! grep -q $'\t$' "$words" || return 1
  trunk_is_known_green "$words" && return 1
  at="$place-trunk" log="$place-trunk/build/lane-architecture.log"
  echo "lane: the red tests are asked of $TRUNK as it stands"
  [ -f "$at/.git" ] || git -C "$ROOT" worktree add --detach "$at" "$TRUNK" >/dev/null 2>&1 \
    || { echo "lane: ⚠️no checkout of it could be made at $at"; return 1; }
  git -C "$at" checkout -q --force --detach "$(git -C "$ROOT" rev-parse "$TRUNK")" \
    || { echo "lane: ⚠️$at could not stand on it"; return 1; }
  mkdir -p "$at/build"
  theirs="$at/build/lane-red-words"
  rm -f "$theirs"
  (furnish "$at") >/dev/null 2>&1 || echo "lane: it is asked with what is here"
  cut -f1 "$words" | sort -u >"$at/build/tests-red"
  ! (cd "$at" && bash "$ROOT/tool/run.sh" affected_tests --no-cache --outside-the-line \
    --files-from "$at/build/tests-red" --red-words "$theirs") >"$log" 2>&1 \
    || { echo "lane: $TRUNK is green in them"; return 1; }
  [ -s "$theirs" ] || { echo "lane: $TRUNK is not red in them, or came to no answer: $log"; return 1; }
  mine="$(comm -23 <(sort -u "$words") <(sort -u "$theirs"))"
  if [ -n "$mine" ]; then
    echo "lane: of the red tests, not the trunk's:" >&2
    cut -c1-300 <<<"$mine" >&2
    return 1
  fi
  echo "lane: ⚠️$TRUNK is red by itself, in the same words — not work/$name's, and it is not held for it:"
  cut -c1-300 "$words"
  red_trunk_told "$words"
}

# Tells the board, and the control tower, that the trunk stands red with $1
# (red_as_the_trunk_is) — once for the same words.
red_trunk_told() {
  local sum line; sum="$(sort -u "$1" | cksum | tr ' ' '-')"
  ! grep -qxF "$sum" "$MACHINE_FOLDER/red_trunk_told" 2>/dev/null && [ -n "${ANICEL_BOARD:-}" ] || return 0
  line="$(mktemp "${TMPDIR:-/tmp}/lane-red-trunk.XXXXXX")"
  printf '{"kind":"item","id":"master-stands-red-%s","title":"master 에 빨강이 서 있다","at":"할 일","owner":"관제","from":"보드/인프라","to":"관제","note":"🔴%s 가 홀로도 빨갛다: %s. 착지하는 레인의 것이 아니라 그 레인은 지나갔다. 그 빨강을 만든 착지의 주인이 고친다."}\n' \
    "$(git -C "$ROOT" rev-parse --short=9 "$TRUNK")" "$(git -C "$ROOT" rev-parse --short=9 "$TRUNK")" \
    "$(cut -c1-300 "$1" | sed 's/[\\"]/\\&/g; s/\t/ · /g' | paste -sd'|' | sed 's/|/ ∥ /g')" >"$line"
  if bash "$ROOT/tool/run.sh" board_say "$ANICEL_BOARD" "$line" >/dev/null 2>&1; then
    mkdir -p "$MACHINE_FOLDER" && echo "$sum" >>"$MACHINE_FOLDER/red_trunk_told"
  else
    echo "lane: ⚠️the board was not told that $TRUNK stands red: $line"
    return 0
  fi
  rm -f "$line"
}

# 📏EVERY STEP OF A LANDING IS ON ONE LIST (tool/landing_steps.tsv says
# why): `step <name> <command…>` runs the command and refuses a name the list
# does not hold before a landing. What each took goes beside the turn, and on
# the landing's line (landing_told).
step() {
  local name="$1" began rc=0; shift
  grep -qE "^$name	before	" "$ROOT/tool/landing_steps.tsv" 2>/dev/null \
    || die "a landing has no step '$name' — tool/landing_steps.tsv lists them, with who asked and the minutes"
  began=$SECONDS
  "$@" || rc=$?
  step_took "$name" $((SECONDS - began))
  return "$rc"
}

# The seconds $2 a step $1 took, kept while this land holds its turn.
step_took() {
  [ -z "$HELD_TURN" ] || echo "$1=$2" >>"$HELD_TURN/steps" 2>/dev/null
}

# How many test files (the list $1) the gate that lands asks, and what it left
# to fewer than read it ($2, tests_of_the_land): the last gate's, of a bundle
# asked again.
asked_by_the_land() {
  local past; past="$(tr ' ' ',' <"$2")"
  [ ! -s "$2" ] || echo "lane: read by every test, and asked of their own readers alone: $(cat "$2")"
  [ -z "$HELD_TURN" ] \
    || echo "asked=$(wc -l <"$1" | tr -d ' ')${past:+ readers_alone=$past}" >"$HELD_TURN/asked" 2>/dev/null
}

# One line a landing, in landings.tsv of the machine's folder — what 관제's
# watch reads (2027-01-01): when it landed, the trunk's commit and the
# lanes, then name=value words, each there when it is known:
#   commits · engine=yes|no · firm (its newest commit, before any rebase) ·
#   waited (for the turn) · analyze · tests · engine (all of it, of
#   which engine_build and android) · took (from the turn to the merge), in
#   seconds · analyze_again (how often an analysis ended with no word and was
#   asked anew) · asked (how many test files) · readers_alone (files every test
#   reads that changed, asked of their own readers alone).
# The steps are summed: a bundle that was halved asked them again.
landing_told() {
  local to="$1" from="$2" engine=no steps; shift 2
  git -C "$ROOT" diff --quiet "$from" "$to" -- "${CRATE_INPUTS[@]}" || engine=yes
  steps="$(awk -F= '{ took[$1] += $2 } END { for (name in took) printf "%s=%d ", name, took[name] }' \
    "$HELD_TURN/steps" 2>/dev/null)"
  mkdir -p "$MACHINE_FOLDER"
  printf '%s\t%s\t%s\tcommits=%s engine=%s firm=%s waited=%s %stook=%s%s\n' \
    "$(date '+%Y-%m-%dT%H:%M:%S')" "${to:0:10}" "$*" \
    "$(git -C "$ROOT" rev-list --count --no-merges "$from..$to")" "$engine" \
    "$FIRM" "$WAITED" "$steps" "$((SECONDS - TOOK_AT))" \
    "$(sed 's/^/ /' "$HELD_TURN/asked" 2>/dev/null)" >>"$MACHINE_FOLDER/landings.tsv"
  : >"$HELD_TURN/steps"
  TOOK_AT=$SECONDS
}

# What the other machines answer, asked of a lane that touched what is theirs
# (tool/landing_steps.tsv, ONE LAW FOR EVERY PLATFORM).
platforms_asked() {
  local head; head="$(git -C "$1" rev-parse HEAD)"
  ! linux_touched "$TRUNK" "$head" \
    || echo "lane: Linux's own changed — nothing here builds it; the PR's jobs do"
  apple_touched "$TRUNK" "$head" || return 0
  apple_green "$head" && { echo "lane: Apple's own changed, and a Mac was green on it"; return 0; }
  [ -z "${LANE_APPLE_LATER:-}" ] \
    || { echo "lane: Apple's own changed, and no Mac has seen it — $LANE_APPLE_LATER"; return 0; }
  die "what is Apple's own changed, and no Mac was green on it — this is refusal 10
  $(apple_nearest "$head")
  Give the lane to the user's Mac first (tool/apple_tests.sh all, its green
  under refs/apple-tests), or say why it goes on without:
  LANE_APPLE_LATER=\"<why>\" bash tool/lane.sh land …"
}

# Did the lane at $1 itself change anything under the paths that follow?
# THREE dots: from where the lane left the trunk to the lane. After a
# land's rebase that is the trunk; a `gate` measures a lane as it stands.
# ↩️Two dots compared the trunk's tip with the lane, so a lane opened
# before the trunk took crate commits read them as its own: the Surface's
# surface11/xdts-viewer-frames, four Dart files, was refused for want of
# cargo (저장 2026-11-05).
lane_touched() {
  local p="$1"; shift
  [ -n "$(git -C "$p" diff --name-only "$TRUNK"...HEAD -- "$@")" ]
}

# Refusal 8, for a lane that touched what the crate's tests answer to
# (CRATE_INPUTS). `gates` asks it, and so does a stamped land: the header
# says why a stamp does not stand for it.
crate_gate() {
  local name="$1" p="$2" head android=
  if lane_touched "$p" "${CRATE_INPUTS[@]}"; then
    head="$(git -C "$p" rev-parse HEAD)"
    if android_touched "$TRUNK" "$head"; then
      android=android
      echo "lane: crate — Android's own changed: its compile is asked before it lands"
    fi
    step engine crate_tests "$name" "$p" "$head" gate ${android:+"$android"}
  fi
}

# Refusal 7, asked after the LAST gate: every gate read the working tree,
# and what follows — a merge, or a stamp — takes only the commit $2 that
# was read before the first. $3 is the command to run again.
unmoved_since() {
  local p="$1" measured="$2" again="$3"
  local now; now="$(git -C "$p" rev-parse HEAD)"
  [ "$now" = "$measured" ] || die "the lane got a commit while its gates ran — this is refusal 7
  HEAD was ${measured:0:10} when they started and is ${now:0:10} now: what
  the gates never measured would pass as measured. Run $again again."
  lane_is_clean "$p" || die "the lane was edited while its gates ran — this is refusal 7
  The gates measured these edits, but only the commits go on from here — a
  land merges them and removes the worktree with --force right after:
  master would get what nobody measured, and the edits would be destroyed.
  Commit them (or discard them) and run $again again."
}

# Run the land's gates on a lane as it stands, and STAMP the commit they
# passed on (MEASURED ONCE, at the head of this file). On an away machine
# this is what lets the trunk's machine land the lane without measuring it
# a second time.
# ⛔The stamp is written HERE and nowhere else — after the last gate, and
# only for the commit read before the first.
cmd_gate() {
  local name="${1:-}"; [ -n "$name" ] || die "gate needs a name"
  name="$(lane_named "$name")" || exit 1
  local p; p="$(lane_path "$name")"
  require_worktree "$p"
  lane_is_clean "$p" || die "uncommitted changes in the lane — commit them first
  A stamp names a COMMIT; the gates would be measuring more than it holds."
  local measured; measured="$(git -C "$p" rev-parse HEAD)"
  gates "$name" "$p" gate
  unmoved_since "$p" "$measured" gate
  git -C "$ROOT" update-ref "$(gate_ref "$name")" "$measured" \
    || die "the gates passed, and the stamp could not be written"
  echo "lane: gated work/$name at ${measured:0:10}"
}

# THE HOLD (refusal 9): its first line says since when and why, every line
# after it names a lane let through. In the repository's own .git, as the
# turn is — one for every worktree and every session.
hold_file() { echo "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/lane-land.hold"; }

# Whether the lane $1 may land as things stand.
let_through() {
  local file; file="$(hold_file)"
  [ ! -f "$file" ] || tail -n +2 "$file" | grep -qxF -- "$1"
}

# Refusal 9, for the lanes named.
refuse_the_held() {
  local name held=()
  for name in "$@"; do let_through "$name" || held+=("$name"); done
  [ "${#held[@]}" -eq 0 ] || die "$TRUNK stands still — this is refusal 9
  $(head -n 1 "$(hold_file)")
  Not landed: ${held[*]}. Each stays as it is; land it once the hold is
  lifted. ⛔Not yours to lift: 관제 put it, and lets a lane through by name."
}

# WHAT A LANE DECIDES BY ITSELF WAS THE USER'S TO DECIDE (유저 2027-01-02:
# 「왜 멋대로 바꾸려는거고」): one that brings a line to lib marked as a
# session's own does not go in before the user answered — the law and what it
# does not see are tool/decided_by_the_user.dart's. Asked at `firm`, where
# its owner still sits, and by the land, for a lane another hand brought.
refuse_undecided() {
  local name
  for name in "$@"; do
    (cd "$ROOT" && dart tool/decided_by_the_user.dart "$(own_base "work/$name")" "work/$name") \
      || die "work/$name does not go in yet — the lines above"
  done
}

cmd_hold() {
  away && die "$TRUNK stands still on the trunk's machine — an away one only copies it"
  local file name names=(); file="$(hold_file)"
  if [ $# -eq 0 ]; then
    if [ -f "$file" ]; then
      echo "lane: $TRUNK stands still — $(head -n 1 "$file")"
      echo "lane: let through — $(tail -n +2 "$file" | tr '\n' ' ' | grep . || echo none)"
    else
      echo "lane: nothing holds $TRUNK"
    fi
    return
  fi
  local why="$1"; shift
  case "$why" in ''|*$'\n'*) die "hold needs why, in one line — it is all a refused land is told" ;; esac
  for name in "$@"; do
    name="$(lane_named "$name")" || exit 1
    names+=("$name")
  done
  # Moved into place whole: a land may be reading it.
  printf '%s\n' "$(date '+%Y-%m-%d %H:%M') $why" ${names[@]+"${names[@]}"} >"$file.$$" \
    && mv -f "$file.$$" "$file" || die "the hold could not be written — $TRUNK is not held"
  cmd_hold
  echo "lane: $TRUNK is at $(git -C "$ROOT" log --oneline -1 "$TRUNK")"
}

cmd_unhold() {
  rm -f "$(hold_file)"
  cmd_hold
}

# ONE LAND AT A TIME (the head of this file says what two at once cost).
# The turn is a directory in the repository's own .git — one for every
# worktree and every session — held from here to the end of the land,
# however it ends.
# ⚠️A lander that was killed leaves its turn behind. It is taken over when
# the process that held it is gone, or when it has not moved on for longer
# than any one gate takes — a hung land (`still_landing` says why it is
# not the whole land's length).
# 🚨FIRST COME, FIRST SERVED (관제 2026-11-14 05:31, card
# a-land-takes-its-turn-before-one-that-waited): a land takes the turn only
# when its ticket is the oldest of a land that waits and lives. With every
# waiter trying the turn every 10 s, the one that tried first after a land
# ended took it — that morning a land waiting since 04:53 was passed by a
# Surface lane that came at 05:09, then waited behind two more, and took
# the turn at 06:1x.
land_turn() {
  local turn; turn="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/lane-land.turn"
  local line="$turn.line" ticket holder told= minute ROUNDS=
  mkdir -p "$line" "$turn.taken"
  ticket="$(date +%s)-$$"
  STOOD_AT=$SECONDS
  ticket_names "$line/$ticket"
  # shellcheck disable=SC2064
  trap "rm -f '$line/$ticket' '$turn.taken/$ticket'; cleared_by_the_taker" EXIT
  # 🚨A ROUND STARTS NO PROGRAM (tool/nap.sh), as cargo_turn.sh's: a turn
  # that stands is not asked for, and its age is once a minute's.
  while :; do
    if [ -e "$turn.taken/$ticket" ]; then
      told_what_was_taken "$turn.taken/$ticket" "$line/$ticket" || nap 10
      continue
    fi
    first_in_line "$line"
    [ "$FIRST" = "$ticket" ] && [ ! -d "$turn" ] && ! notes_unread "$turn.taken" && mkdir "$turn" 2>/dev/null && break
    minute=
    a_minute_round 10 && minute=1
    holder=
    { read -r holder <"$turn/pid"; } 2>/dev/null
    # Its age is its newest sign of life: when it was taken (the pid inside
    # it), or the last time its land moved on and stamped it
    # (`still_landing`, cargo_turn.sh). A turn nobody holds, while a land
    # before this one in the line is about to take it, has no age.
    if [ -d "$turn" ] && { { [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; } \
      || { [ -n "$minute" ] && [ -z "$(find "$turn" -mmin -45 2>/dev/null)" ]; }; }; then
      rm -rf "$turn"
      continue
    fi
    [ -n "$told" ] || echo "lane: another lane is landing — waiting for its turn to end"
    told=1
    nap 10
  done
  rm -f "$line/$ticket"
  echo "$$" >"$turn/pid"
  HELD_TURN="$turn"
  WAITED=$((SECONDS - STOOD_AT))
  TOOK_AT=$SECONDS
  # What the land runs keeps it alive while it waits too (cargo_turn.sh).
  export LANE_LAND_TURN="$turn"
  # The lands whose lanes it takes are told before the turn is free, and what
  # landed is cleared once it is (THE TURN ENDS BEFORE THE CLEARING, below).
  # shellcheck disable=SC2064
  trap "tell_the_taken; give_turn_back '$turn'; clear_the_landed; cleared_by_the_taker" EXIT
}

# The ticket $1 names the lanes this land waits to land (THE LINE IS A
# BUNDLE, below); a land that lands alone names none.
ticket_names() {
  if [ -n "$ALONE" ]; then : >"$1"; else printf '%s\n' "${NAMES[@]}" >"$1"; fi
}

# Whether a land that waits has still to read, in $1, what became of its lanes
# in the land before. The next land starts when all have: a lane that land did
# not reach is back in the line by then, for this one to take. ↩️Until
# 2026-12-25 nothing said so: the first of a killed land's lanes to come back
# took the turn at once, and the rest landed alone unless the machine was
# slow enough to let them in (lane_test.sh, 4 — red in two runs of three).
notes_unread() {
  local note
  for note in "$1"/*; do
    [ -e "$note" ] && kill -0 "${note##*-}" 2>/dev/null && return 0
  done
  return 1
}

# The oldest ticket in the line at $1 of a waiter that lives → $FIRST; a dead
# waiter's goes.
# ⚠️TWO PLACES, NOT THREE: tool/cargo_turn.sh keeps the same line for the
# shared target's turn — change both or neither.
first_in_line() {
  local ticket
  FIRST=
  # The shell lists them in order itself, and lists the pattern where there
  # is none.
  for ticket in "$1"/*; do
    [ -e "$ticket" ] || continue
    ticket="${ticket##*/}"
    if kill -0 "${ticket##*-}" 2>/dev/null; then
      FIRST="$ticket"
      return 0
    fi
    rm -f "$1/$ticket"
  done
}

# Gives the turn at $1 back — ONLY WHILE IT IS STILL THIS LAND'S.
# ↩️It was removed whoever held it (관제 2026-11-12, 브러시/렌더링's reading
# on card a-long-land-loses-its-turn-at-45-minutes): a land whose turn was
# taken over, ending, would remove the turn of the land that held it then,
# and a third land would walk in beside that one.
give_turn_back() {
  if [ "$(cat "$1/pid" 2>/dev/null)" = "$$" ]; then
    rm -rf "$1"
  fi
}

# A BUNDLE LEAVES SMALL (관제 2027-01-01 for 유저's 「착지때문에 계속
# 병목발생하고있으니까」, card bundles-leave-by-the-clock): what is
# firm when the line comes free, some twenty commits. ↩️That morning's held 166: one red
# in it asked for all of it again, and everybody's next work waited on it.
# So past LUMP_OVER commits a land wants its reason, which its log then shows.
# 🆕AND THE REASON IS WRITTEN WITH THE LANE, AS IT IS CALLED FIRM (관제
# 2027-01-02): a lane is landed by whoever holds the line, whose environment
# knows nothing of it. One of 66 commits was called firm without, its land
# refused it, and it stood in the line with nobody landing.
LUMP_OVER=40
# When the lanes asked for were last written to, how long the land stood for
# its turn and when it took it (landing_told).
FIRM= STOOD_AT=0 WAITED=0 TOOK_AT=0
refuse_the_lump() {
  local name count all=0
  for name in "${NAMES[@]}"; do
    count="$(own_count "$name")"
    all=$(( all + ${count:-0} ))
    [ -n "${LANE_LUMP:-}" ] || LANE_LUMP="$(sed -n 3p "$(firm_file "$name")" 2>/dev/null)"
  done
  [ "$all" -gt "$LUMP_OVER" ] || return 0
  [ -n "${LANE_LUMP:-}" ] || die "$all commits in one land, over $LUMP_OVER — a bundle leaves small
  A red among them takes all of them down. Land the first part that stands by
  itself, or say why they go as one: LANE_LUMP=\"<why>\" bash tool/lane.sh firm …"
  echo "lane: $all commits in one land — $LANE_LUMP"
}

# 🆕A FIRM LANE LANDS BY ITSELF (유저 2027-01-01, card bundles-leave-by-the-
# clock: 「그냥 되는대로 착지하면서 쌓이면 묶음하고 … 되는대로 하는게
# 효율적이지않나?」). Its owner says it is done (`firm`), and whoever said so
# lands it: when nobody lands, every lane that is firm goes at once, one
# alone or several as a bundle; what becomes firm meanwhile goes next, by
# the same run, till none is left. ⛔No hour is waited for and nothing is
# gathered: a lane that waits waits for the land before it.
# ↩️That day a bundle was laid by hand, tested, told to the control tower
# and landed by another hand — six lanes stood done for an evening while
# the line between them was people.
#
# · The one firm the longest goes first, and with it those of its kind: what
#   changed the engine's tests goes apart from what did not, for the engine's
#   are asked once and hold up nobody else (유저, the same day).
# · A SMALL ONE GOES BEFORE A LARGE ONE, AND NOT WITH IT (관제 2027-01-02, for
#   유저's 「병목안생기게 가장 빠르게 착지하는걸 최우선으로」): by the tests its
#   gate asks, $FIRM_LARGE or more being large — ten minutes against
#   thirty-five. One small was laid with a large that noon, and lost the
#   large one's time to a red of a third. A large one that has been firm for
#   an hour goes next, whatever is small.
# · A bundle holds $LUMP_OVER commits at most; what does not fit goes next.
# · A LANE THAT WENT RED, OR DOES NOT REBASE, LEAVES THE LINE and is named,
#   with its logs: its owner mends it and says `firm` again.
# · A lane written in after it was called firm is not: it leaves the line.
# · ONE THAT WAITS FOR THE MAC KEEPS ITS PLACE and holds up nobody: the rest
#   goes without it, and it goes by itself as the Mac's answer comes
#   ([the_line_is_answered]), or when `firm` is said again.
# · ONE THAT CHANGED WHAT THE ENGINE'S TESTS READ WAITS FOR THEM THE SAME WAY,
#   and they run meanwhile, holding no turn ([run_the_engine_ahead]).
firm_folder() { echo "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/lane-firm"; }
firm_file() { echo "$(firm_folder)/$(tr '/' '%' <<<"$1")"; }

# The lane $1, firm at $2, was laid on another end by its land: firm where it
# is now. ↩️2027-01-02, 브러시/렌더링: somebody looked at the line while a lane
# landed, and it was let go as one written in after it was firm — and so it
# was by the look that measures what goes next, which nobody asks.
firm_follows() {
  local file sha rest; file="$(firm_file "$1")"
  { read -r sha && rest="$(cat)"; } 2>/dev/null <"$file" || return 0
  [ "$sha" = "$2" ] || return 0
  printf '%s\n%s\n' "$(git -C "$ROOT" rev-parse "work/$1")" "$rest" >"$file.$$" && mv -f "$file.$$" "$file"
}

# The lanes of the line, the longest firm first; what is firm no more goes.
firm_lanes() {
  local file name sha
  for file in $(ls -tr "$(firm_folder)" 2>/dev/null); do
    name="$(tr '%' '/' <<<"$file")"
    { read -r sha; } 2>/dev/null <"$(firm_folder)/$file"
    if [ "$(git -C "$ROOT" rev-parse -q --verify "work/$name")" != "$sha" ]; then
      echo "lane: work/$name was written in after it was firm, or is gone — out of the line" >&2
      rm -f "$(firm_folder)/$file"
      continue
    fi
    echo "$name"
  done
}

# What the lane $1 is of: what the engine's tests read, or the app alone.
lane_kind() {
  if git -C "$ROOT" diff --quiet "$TRUNK...work/$1" -- "${CRATE_INPUTS[@]}"; then echo app; else echo engine; fi
}

# What goes next: a name a line, passing by those named.
firm_batch() {
  local batch
  mapfile -t batch < <(firm_of any "$@")
  [ "${#batch[@]}" -gt 0 ] || return 0
  if [ "$(lane_kind "${batch[0]}")" = engine ]; then
    mapfile -t batch < <(engine_may_go "${batch[@]}")
    if [ "${#batch[@]}" -eq 0 ]; then
      mapfile -t batch < <(firm_of app "$@" 2>/dev/null)
      [ "${#batch[@]}" -gt 0 ] || return 0
    fi
  fi
  printf '%s\n' "${batch[@]}"
}

# How many tests a gate asks of a lane that is large, and the seconds such a
# one lets the small go before it.
FIRM_LARGE=400
FIRM_LARGE_WAITS="${LANE_LARGE_WAITS:-3600}"

# How many tests its gate asks of the lane $1, as it was called firm.
firm_size() {
  local size; size="$(sed -n 4p "$(firm_file "$1")" 2>/dev/null)"
  [[ "$size" =~ ^[0-9]+$ ]] && echo "$size" || echo 0
}

# The seconds since the lane $1 was called firm.
firm_for() {
  local since; since="$(sed -n 5p "$(firm_file "$1")" 2>/dev/null)"
  [[ "$since" =~ ^[0-9]+$ ]] && echo $(( $(date +%s) - since )) || echo 0
}

# The firm lanes of the kind $1 (`any`: the kind of the one firm longest)
# that go as one, passing by those named after it: the small of them, or the
# large.
firm_of() {
  local name small=() large=() waited=
  while IFS= read -r name; do
    if [ "$(firm_size "$name")" -lt "$FIRM_LARGE" ] || [ "$(lane_kind "$name")" = engine ]; then
      small+=("$name"); continue
    fi
    large+=("$name")
    [ "$(firm_for "$name")" -lt "$FIRM_LARGE_WAITS" ] || waited=1
  done < <(firm_together "$@")
  if [ "${#small[@]}" -gt 0 ] && [ -z "$waited" ]; then printf '%s\n' "${small[@]}"
  elif [ "${#large[@]}" -gt 0 ]; then printf '%s\n' "${large[@]}"; fi
}

# The firm lanes of a kind, as firm_of is asked for them, whatever their size.
firm_together() {
  local name count all=0 kind="$1" its; shift
  [ "$kind" != any ] || kind=
  while IFS= read -r name; do
    named_in "$name" "$@" && continue
    let_through "$name" || continue
    if waits_for_the_mac "$name"; then
      echo "lane: work/$name waits in the line for the Mac's green" >&2
      continue
    fi
    its="$(lane_kind "$name")"
    [ -n "$kind" ] || kind="$its"
    [ "$its" = "$kind" ] || continue
    count="$(own_count "$name")"
    [ "$all" -eq 0 ] || [ $(( all + count )) -le "$LUMP_OVER" ] || continue
    all=$(( all + count ))
    echo "$name"
  done < <(firm_lanes)
}

# THE ENGINE'S TESTS ARE RUN BEFORE THE TURN, NOT IN IT (관제 2027-01-02).
# A lane that changed what they read stands in the line till they were green
# on the tree it would leave; whoever is firm with the app's own goes past it
# meanwhile, and its land then finds the green and runs none of them.
# ↩️That morning a bundle with one fixture of the sheets' asked them all in
# its turn: thirty-nine minutes, every other lane waiting.
# ⚖️A machine with no place of the landing's own (landing_place) has nowhere
# to run them but the turn, and runs them there.
engine_said() { echo "$(firm_folder).engine-said"; }

# The commit the lanes named would leave the trunk at, one laid on another —
# or nothing where two of them do not lie together, which their land says.
# ⚖️The same lanes on the same trunk make the same commit, whenever asked.
as_it_would_land() {
  local at tree name when='2027-01-02T00:00:00Z'
  at="$(git -C "$ROOT" rev-parse "$TRUNK")"
  for name in "$@"; do
    tree="$(git -C "$ROOT" merge-tree --write-tree "$at" "work/$name" 2>/dev/null)" || return 0
    at="$(GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" \
      git -C "$ROOT" commit-tree "$tree" -p "$at" -m "$name, as it would land")" || return 0
  done
  echo "$at"
}

# What the engine's tests say of the commit $1: `green`, `red`, `unsaid`
# where they were asked and came to no answer — or nothing yet.
engine_word() {
  local input build; input="$(crate_input_at "$1")"
  [ -n "$input" ] || { echo unsaid; return; }
  for build in $(gate_builds "$1"); do
    [ -n "$(crate_green "$input" "$build")" ] && continue
    grep -aF "$input " "$(engine_said)" 2>/dev/null | tail -n 1 | cut -d' ' -f2
    return
  done
  echo green
}

# Of the engine's lanes named, those that may go now: all of them green as
# they would land, or asked to no answer — the land asks those itself, as it
# did. Red together, the first goes alone: whose the red is, is asked so.
engine_may_go() {
  local at
  [ -n "$(landing_place)" ] && [ -z "${LANE_ENGINE_LATER:-}" ] \
    && at="$(as_it_would_land "$@")" && [ -n "$at" ] || { printf '%s\n' "$@"; return; }
  case "$(engine_word "$at")" in
    green|unsaid) printf '%s\n' "$@"; return ;;
    red) [ $# -eq 1 ] || { engine_may_go "$1"; return; } ;;
  esac
  echo "lane: $(printf 'work/%s ' "$@")waits in the line for the engine's tests" >&2
}

# The lanes the engine's tests are to be asked for next, as they would land.
engine_next() {
  local batch
  mapfile -t batch < <(firm_of engine 2>/dev/null)
  while [ "${#batch[@]}" -gt 0 ]; do
    [ -z "$(engine_may_go "${batch[@]}" 2>/dev/null)" ] || return 0
    # Two or more red together come back here as the first of them alone.
    if [ "${#batch[@]}" -gt 1 ] && [ "$(engine_word "$(as_it_would_land "${batch[@]}")")" = red ]; then
      batch=("${batch[0]}"); continue
    fi
    printf '%s\n' "${batch[@]}"; return 0
  done
}

# The real memory a build of the engine and its tests begin in, in MB, and
# what they give way under (관제 2027-01-02): they run beside everything else
# now, while the user is at the machine too, and a compiler holds one to two
# GB. Stopped, they begin again as there is room, and each stop is a line of
# engine_gave_way.tsv — when, the seconds thrown away and why: often, and
# they are to be cut in parts that are remembered green one by one.
# ↩️Five GB stopped them early that morning, sixteen minutes thrown away.
ENGINE_ROOM="${LANE_ENGINE_ROOM:-8000}"
ENGINE_GIVES_WAY="${LANE_ENGINE_GIVES_WAY:-3000}"

# Asks them, one set after another till none is left to ask, one such run on
# this machine at a time; what it says goes where the line's words go.
run_the_engine_ahead() {
  [ -n "$(landing_place)" ] || return 0
  bash "$0" engine-ahead &
}
cmd_engine_ahead() {
  local one at log input free word batch gave; one="$(firm_folder).engine"
  only_one "$one" || return 0
  # shellcheck disable=SC2064
  trap "rm -rf '$one'" EXIT
  at_idle
  log="$MACHINE_FOLDER/engine_ahead.log"
  while mapfile -t batch < <(engine_next) && [ "${#batch[@]}" -gt 0 ]; do
    window_is_open && { echo "lane: the engine's tests wait — $(window_words)"; return 0; }
    free="$(cd "$ROOT" && bash tool/run.sh test_queue --free-memory 2>/dev/null | tr -d '\r')"
    [ -z "$free" ] || [ "$free" -ge "$ENGINE_ROOM" ] || {
      echo "lane: the engine's tests wait for memory — $free MB free, and they begin at $ENGINE_ROOM"; return 0; }
    at="$(as_it_would_land "${batch[@]}")"
    input="$(crate_input_at "$at")"
    echo "lane: the engine's tests, before the turn — ${batch[*]}"
    CARGO_GIVES_WAY_MB="$ENGINE_GIVES_WAY" LANE_ENGINE_AHEAD=1 \
      ANICEL_WHOLE="착지할 것의 엔진 시험을 차례 밖에서" bash "$0" engine ahead "$at" >"$log" 2>&1
    [ "$(engine_word "$at")" != green ] \
      || { echo "lane: the engine's tests are green as it would land — ${batch[*]}"; continue; }
    gave="$(grep -ao 'gave way after .*' "$log" | tail -n 1)"
    [ -z "$gave" ] || {
      printf '%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "${batch[*]}" "$gave" >>"$MACHINE_FOLDER/engine_gave_way.tsv"
      echo "lane: the engine's tests $gave — they begin again as there is room"; return 0; }
    word=unsaid; ! grep -q "crate's tests are red" "$log" || word=red
    echo "$input $word" >>"$(engine_said)"
    grep -a '^test .*FAILED' "$log" | sort -u | head -20
    if [ "$word" = unsaid ]; then
      echo "lane: ⚠️the engine's tests came to no answer before the turn — the land asks them; their words: $log"
    elif [ "${#batch[@]}" -eq 1 ]; then
      rm -f "$(firm_file "${batch[0]}")"
      echo "lane: ⚠️work/${batch[0]} went down — the engine's tests are red; mend it and say \`firm\` again; its log: $log"
    else
      echo "lane: ⚠️the engine's tests are red — asked again of ${batch[0]} alone"
    fi
  done
}

cmd_firm() {
  away && die "a lane is firm on the trunk's machine — `send` it there"
  local name p file
  if [ $# -eq 0 ]; then
    firm_lanes | while IFS= read -r name; do
      echo "$name  $(sed -n 2p "$(firm_file "$name")")"
    done
    return
  fi
  name="$(lane_named "$1")" || exit 1
  p="$(lane_path "$name")"
  require_worktree "$p"
  lane_is_clean "$p" || die "uncommitted changes in work/$name — commit them first"
  git -C "$ROOT" merge-base --is-ancestor "work/$name" "$TRUNK" \
    && die "work/$name holds nothing the trunk does not"
  refuse_undecided "$name"
  # Here and not by its land, which another hand may start.
  (NAMES=("$name"); refuse_the_lump) || exit 1
  the_mac_is_asked_for "$p"
  # 🚨NOT FIRM WHERE THE ANALYZER SAID A WORD, OR WAS NOT ASKED (관제
  # 2027-01-01): a bundle was put in the line while its analysis still ran,
  # the analysis found three, and the lane it stood with came down too.
  analyzed_near "$p" || die "work/$name is not firm: analyze is not clean — mend it and say \`firm\` again"
  file="$(firm_file "$name")"
  mkdir -p "$(firm_folder)"
  printf '%s\n%s\n%s\n%s\n%s\n' "$(git -C "$ROOT" rev-parse "work/$name")" \
    "$(date '+%m-%d %H:%M') ${2:-}" "${LANE_LUMP:-}" "$(tests_of_the_land "$p" | wc -l | tr -d ' ')" \
    "$(date +%s)" >"$file.$$" && mv -f "$file.$$" "$file" \
    || die "work/$name could not be put in the line"
  unset LANE_LUMP  # this lane's, and its land reads it where it is written
  echo "lane: work/$name is firm at $(git -C "$ROOT" rev-parse --short "work/$name")"
  land_the_firm
}

cmd_unfirm() {
  local name; name="$(lane_named "${1:-}")" || exit 1
  rm -f "$(firm_file "$name")"
  echo "lane: work/$name is out of the line — a land that has taken it goes on"
}

# Whether this process has the folder $1 to itself: 1 where a live one has.
only_one() {
  local holder
  while ! mkdir "$1" 2>/dev/null; do
    holder=
    { read -r holder <"$1/pid"; } 2>/dev/null
    [ -z "$holder" ] || ! kill -0 "$holder" 2>/dev/null || return 1
    # Made a moment ago, its number still to come; or a dead one's.
    [ -n "$holder" ] || [ -n "$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)" ] || { nap 1; continue; }
    rm -rf "$1"
  done
  echo "$$" >"$1/pid"
}

# WHAT GOES NEXT IS MEASURED WHILE ANOTHER LANDS (관제 2027-01-01): laid on
# the end the land under way would leave, in a checkout of its own, and asked
# what its own land will ask — analyze, and the tests of test/architecture
# and near the change, where nobody else waits for the machine. Green, the land after finds the same tree and runs none of it
# again. ↩️That evening a bundle waited an hour for the one before it, and
# then went red at its own structure tests, eighteen minutes into the turn.
# 🚨IT HOLDS NOBODY'S PLACE: who lands the line stands in the land's own line
# first, and this runs beside, by a process of its own — cut as soon as the
# trunk's end it was laid on is no longer the one under way (`on_its_ground`).
# ↩️2027-01-02: the one who lands the line measured first and stood in line
# after, and measured again for each land that had come meanwhile; what was
# firm at 13:18 was passed by three bundles somebody called by name.
# ⚠️A red is said, not judged: no lane leaves the line for it, and the land
# asks again. The engine's tests are asked apart ([run_the_engine_ahead]).
where_the_land_stands() { echo "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/lane-land.turn/tip"; }
# The land that holds the turn says the end it measures, and its lanes.
land_stands_on() {
  [ -n "$HELD_TURN" ] || return 0
  printf '%s\n' "$@" >"$HELD_TURN/tip.$$" && mv -f "$HELD_TURN/tip.$$" "$HELD_TURN/tip"
}
# Whether what goes next may be measured now: nobody waits in the machine's
# line, and its memory holds one run more as it does the engine's.
# ↩️2027-01-02 it stood at the line's head: five suites beside a gate's ten,
# while fifteen runs waited and the memory ran out.
room_to_measure_ahead() {
  local free
  ! (cd "$ROOT" && bash tool/run.sh test_queue --list 2>/dev/null) | grep 'waiting' | grep -qv 'last in line' || return 1
  free="$(cd "$ROOT" && bash tool/run.sh test_queue --free-memory 2>/dev/null | tr -d '\r')"
  [ -z "$free" ] || [ "$free" -ge "$ENGINE_ROOM" ]
}

measure_the_next() {
  local one stands p was= name landing batch
  one="$(firm_folder).next" stands="$(where_the_land_stands)"
  p="$ROOT/.claude/worktrees/next-in-line"
  [ -f "$stands" ] || return 0
  only_one "$one" || { echo "lane: what goes next is being measured already"; return 0; }
  (
    # shellcheck disable=SC2064
    trap "rm -rf '$one'" EXIT
    at_idle
    while { mapfile -t landing <"$stands"; } 2>/dev/null && [ "${#landing[@]}" -gt 1 ]; do
      mapfile -t batch < <(firm_batch "${landing[@]:1}")
      [ "${#batch[@]}" -gt 0 ] && [ "${landing[0]} ${batch[*]}" != "$was" ] || break
      was="${landing[0]} ${batch[*]}"
      [ -f "$p/.git" ] || { rm -rf "$p"; git -C "$ROOT" worktree add --detach "$p" "${landing[0]}" >/dev/null 2>&1; } \
        || die "the checkout of what goes next could not be made: $p"
      git -C "$p" cherry-pick --abort >/dev/null 2>&1
      git -C "$p" checkout -q --force --detach "${landing[0]}" || die "could not stand on ${landing[0]}"
      for name in "${batch[@]}"; do
        git -C "$p" cherry-pick "$(own_base "work/$name" "$(git -C "$p" rev-parse HEAD)")..work/$name" >/dev/null 2>&1 && continue
        git -C "$p" cherry-pick --abort >/dev/null 2>&1
        echo "lane: ⚠️work/$name does not lie on what goes before it — its owner rebases it"
      done
      room_to_measure_ahead || return 0
      (furnish "$p") || echo "lane: what goes next is asked with what is here"
      echo "lane: measuring what goes next, on ${landing[*]:1} — ${batch[*]}"
      (TRUNK="${landing[0]}"; measure_ahead "$p")
    done
  )
}

# Runs $2… while the land under way still stands on $1, and ends it where it
# does not: that land is over, or measures another end.
on_its_ground() {
  local ground="$1" run now; shift
  "$@" & run=$!
  while kill -0 "$run" 2>/dev/null; do
    now=; { read -r now <"$(where_the_land_stands)"; } 2>/dev/null
    [ "$now" = "$ground" ] || { end_tree "$run"; wait "$run" 2>/dev/null; return 3; }
    nap 5
  done
  wait "$run"
}

measure_ahead() {
  local p="$1" tree red= rc
  mkdir -p "$p/build"
  tree="$(analyze_key "$p")"
  if ! analyze_was_clean "$tree"; then
    (cd "$p" && on_its_ground "$TRUNK" flutter analyze --no-pub) >"$p/build/lane-analyze.log" 2>&1
    rc=$?
    [ "$rc" -ne 3 ] || { echo "lane: what goes next is measured no further — the land before it is over"; return 0; }
    if [ "$rc" -eq 0 ]; then
      analyze_is_clean "$p" "$tree"
    else
      red=1; tail -20 "$p/build/lane-analyze.log"
    fi
  fi
  tests_of_the_land "$p" >"$p/build/tests-of-the-land"
  (cd "$p" && export ANICEL_WHOLE="다음 착지를 미리 잰다" && on_its_ground "$TRUNK" bash "$ROOT/tool/run.sh" affected_tests \
    --files-from "$p/build/tests-of-the-land") >"$p/build/lane-architecture.log" 2>&1
  rc=$?
  [ "$rc" -ne 3 ] || { echo "lane: what goes next is measured no further — the land before it is over"; return 0; }
  [ "$rc" -eq 0 ] || { red=1; grep -a '\[E\]' "$p/build/lane-architecture.log" | sort -u | head -20; }
  if [ -n "$red" ]; then echo "lane: ⚠️what goes next is red as it would land — its logs: $p/build"
  else echo "lane: what goes next is green as it would land"; fi
}

# WHAT LANDED IS RUN WIDE BY ITSELF (관제 2027-01-01, for 유저's 「도구로
# 대체되니까」): apart from this run, which ends as the line is empty, and
# on what nobody else uses (master_check --when-free). One that runs already
# goes on to what landed since, so each land may ask.
# ↩️Somebody asked for it by hand, and an alarm said when nobody had.
# 🆕WHOSE IT IS STANDS IN ITS LOG, WITH HOW TO END IT (관제 2027-01-02): that
# afternoon two of them held three gigabytes as the memory ran out, and who
# had begun them was asked around the sessions.
check_what_landed() {
  local log="$MACHINE_FOLDER/wide_check.log" waits="$MACHINE_FOLDER/wide_check_waits"
  [ ! -f "$waits" ] || { echo "lane: what landed is not run wide — $(head -n 1 "$waits")"; return; }
  # One that runs goes on to what landed since, and stays its own.
  if [ -z "$(wide_check_runs)" ]; then
    printf '== %s · after %s · by %s · to end it: bash tool/lane.sh wide stop\n' "$(date '+%Y-%m-%d %H:%M')" \
      "$*" "${CLAUDE_CODE_SESSION_ID:-a terminal}" | tee "$MACHINE_FOLDER/wide_check.by" >>"$log"
    nohup bash "$ROOT/tool/run.sh" master_check --when-free >>"$log" 2>&1 </dev/null &
    echo "$!" >"$MACHINE_FOLDER/wide_check.pid"
    disown 2>/dev/null
  fi
  echo "lane: what landed is run wide by itself, on what nobody uses — $log"
}

# The number of the wide check a landing began, while it runs. ⚠️A number is
# given again once its process is gone: it is the check's only where the
# check's name stands beside it.
wide_check_runs() {
  local pid=; { read -r pid <"$MACHINE_FOLDER/wide_check.pid"; } 2>/dev/null
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null \
    && tr '\0' ' ' 2>/dev/null <"/proc/$pid/cmdline" | grep -q master_check && echo "$pid"
}

cmd_wide() {
  local pid waits="$MACHINE_FOLDER/wide_check_waits"; pid="$(wide_check_runs)"
  case "${1:-}" in
    '') ;;
    stop) [ -z "$pid" ] || { end_tree "$pid"; echo "lane: the wide check is ended"; pid=; } ;;
    hold)
      case "${2:-}" in ''|*$'\n'*) die "wide hold needs why, in one line" ;; esac
      echo "$(date '+%Y-%m-%d %H:%M') $2" >"$waits" ;;
    free) rm -f "$waits" ;;
    *) die "wide [stop|hold \"<why>\"|free]" ;;
  esac
  if [ -n "$pid" ]; then cat "$MACHINE_FOLDER/wide_check.by"; else echo "lane: no wide check that a landing began runs"; fi
  [ ! -f "$waits" ] || echo "lane: landings begin none — $(head -n 1 "$waits")"
}

# Lands the line till it is empty, one run on this machine at a time.
# Waits, holding no turn, while a firm lane stands in the line for the Mac's
# green or the engine's alone: till one may go — or 1 where none waits so, or
# three hours are up. ↩️2027-01-02: a lane firm at 01:59 waited for a person to read the
# Mac's answer and say `firm` again.
the_line_is_answered() {
  local round said
  for (( round = 0; round < ${LANE_MAC_ROUNDS:-180}; round++ )); do
    said="$(firm_batch 2>&1 >/dev/null)"
    grep -q 'waits in the line for ' <<<"$said" || return 1
    run_the_engine_ahead
    [ "$round" -gt 0 ] || echo "lane: and is asked for each minute — it goes as the answer comes"
    nap "${LANE_MAC_NAP:-60}"
    [ -z "$(firm_batch 2>/dev/null)" ] || return 0
  done
  return 1
}

land_the_firm() {
  local one; one="$(firm_folder).turn"
  local name rc log batch was landed=(); was="$(git -C "$ROOT" rev-parse "$TRUNK")"
  mkdir -p "$MACHINE_FOLDER"
  log="$MACHINE_FOLDER/land_firm.log"
  run_the_engine_ahead
  while :; do
    if ! only_one "$one"; then
      echo "lane: the line is being landed already — it takes this one next"
      measure_the_next
      return 0
    fi
    # shellcheck disable=SC2064
    trap "rm -rf '$one'" EXIT
    # A land somebody called by itself may stand before this one: what goes
    # next is measured beside, and this one stands in line at once.
    bash "$0" measure-next &
    while mapfile -t batch < <(firm_batch) && [ "${#batch[@]}" -gt 0 ]; do
      echo "lane: firm — ${batch[*]}"
      : >"$log"
      bash "$0" land "${batch[@]}" 2>&1 | tee "$log"
      rc="${PIPESTATUS[0]}"
      for name in "${batch[@]}"; do firm_no_more "$name" "$log"; done
      landed+=("${batch[@]}")
      # The land could not be asked at all (no room, no turn, a download):
      # what it was given stays firm, and a person is told.
      if [ "$rc" -ne 0 ] && [ "$(firm_batch | tr '\n' ' ')" = "${batch[*]} " ]; then
        rm -rf "$one"
        die "the land did not come to an answer — ${batch[*]} stay firm; its words: $log"
      fi
    done
    rm -rf "$one"
    trap - EXIT
    # Firm in the moment between the last look and the turn's end.
    [ -z "$(firm_batch)" ] || continue
    if [ "$(git -C "$ROOT" rev-parse "$TRUNK")" != "$was" ]; then
      check_what_landed "${landed[@]}"
      landed=()
      was="$(git -C "$ROOT" rev-parse "$TRUNK")"
    fi
    the_line_is_answered || return 0
  done
}

# Takes the lane $1 out of the line where the land that wrote $2 answered
# for it: it landed, or it went down.
firm_no_more() {
  local file; file="$(firm_file "$1")"
  if ! git -C "$ROOT" rev-parse -q --verify "work/$1" >/dev/null \
    || git -C "$ROOT" merge-base --is-ancestor "work/$1" "$TRUNK"; then
    rm -f "$file"
  elif grep -E "^lane: (refused, red|left out, a conflict) — " "$2" | grep -qwF -- "$1" \
    || grep -qE "^REBASE CONFLICT|this is refusal (3|8|10)|the architecture gate is red|REBASE CONFLICT in" "$2"; then
    rm -f "$file"
    echo "lane: ⚠️work/$1 went down — mend it and say \`firm\` again; its logs: $(lane_path "$1")/build"
  fi
}

cmd_land() {
  # ⛔NOTHING LANDS ON AN AWAY MACHINE. Its master is a copy of the trunk;
  # a merge into it would be a second trunk that no other machine has.
  away && die "nothing lands on an away machine ($MACHINE) — \`send\` the lane to the trunk's"
  [ $# -gt 0 ] || die "land needs a name"
  local name p
  for name in "$@"; do
    name="$(lane_named "$name")" || exit 1
    p="$(lane_path "$name")"
    require_worktree "$p"
    ASKED+=("$name")
  done
  NAMES=("${ASKED[@]}")

  refuse_the_lump
  for name in "${NAMES[@]}"; do
    FIRM="$(printf '%s\n' "$FIRM" "$(git -C "$ROOT" log -1 --format=%cd \
      --date=format-local:%Y-%m-%dT%H:%M:%S "work/$name")" | sort | tail -n 1)"
  done
  refuse_undecided "${NAMES[@]}"
  refuse_the_held "${NAMES[@]}"
  land_turn
  refuse_the_held "${NAMES[@]}"

  for name in "${NAMES[@]}"; do
    p="$(lane_path "$name")"
    lane_is_clean "$p" || die "uncommitted changes in work/$name — commit them first
  A '??' line is a file nobody added; it does NOT travel with the merge."
  done
  take_the_waiting
  if [ $(( ${#NAMES[@]} + ${#TAKEN[@]} )) -gt 1 ]; then
    land_bundle "${NAMES[@]}" ${TAKEN[@]+"${TAKEN[@]}"}
    land_said
    return
  fi
  name="${NAMES[0]}"
  p="$(lane_path "$name")"

  # MEASURED ONCE: the gates passed on this very commit, and the trunk has
  # not moved from under it — the tree that merges is the tree that was
  # measured, and measuring it again would say the same. Save refusal 8:
  # on another machine's GPU it may not (the header).
  # Nor does it stand for a lane that sits on others a bundle never landed:
  # they were measured with it, and nobody asked for them.
  local head below; head="$(git -C "$p" rev-parse HEAD)"
  below="$(own_base "work/$name")"
  if [ "$(gated_at "$name")" = "$head" ] \
    && git -C "$p" merge-base --is-ancestor "$TRUNK" HEAD \
    && git -C "$p" merge-base --is-ancestor "$below" "$TRUNK"; then
    echo "lane: work/$name was gated at ${head:0:10} and sits on $TRUNK as it stands — not measured again, save refusals 8 and 10"
    step apple platforms_asked "$p"
    # The stamp says nothing of where it was made: a lane gated and landed
    # here pays one more run of the crate (minutes) — rare, since this
    # machine's lanes land without a `gate`.
    crate_gate "$name" "$p"
    unmoved_since "$p" "$head" land
  else
    echo "lane: rebasing work/$name onto $TRUNK"
    if [ "$below" = "$(git -C "$ROOT" merge-base "$TRUNK" "work/$name")" ]; then
      git -C "$p" rebase "$TRUNK" >/dev/null 2>&1
    else
      echo "lane: work/$name sat on another lane — its own commits alone, from ${below:0:10}"
      git -C "$p" rebase --onto "$TRUNK" "$below" >/dev/null 2>&1
    fi || die "REBASE CONFLICT in $p
  Resolve it IN THE REBASE, commit by commit: fix the files, \`git -C $p add\`
  them, \`git -C $p rebase --continue\`, repeat. Then run land again.
  ⛔DO NOT abort and merge master into the lane instead. \`git rebase\` DROPS
  merge commits, so the merge you just resolved is thrown away and the same
  commits conflict again at the same places — 2026-09-08, 36 hunks resolved
  and lost that way before anyone noticed.
  If the conflict is a LAW rather than a line, read the rule at the top of
  this file before choosing a side."
    firm_follows "$name" "$head"
    # Refusal 7: the commit the gates below are measuring.
    local measured; measured="$(git -C "$p" rev-parse HEAD)"
    land_stands_on "$measured" "$name"
    gates "$name" "$p" land
    unmoved_since "$p" "$(measured_at "$p" "$measured")" land
  fi

  local from; from="$(git -C "$ROOT" rev-parse "$TRUNK")"
  refuse_the_held "$name"
  git -C "$ROOT" merge --ff-only "work/$name" >/dev/null || die "fast-forward refused — someone moved $TRUNK under you; run land again"
  landing_told "$(git -C "$ROOT" rev-parse "$TRUNK")" "$from" "$name"
  echo "lane: merged work/$name -> $(git -C "$ROOT" log --oneline -1)"
  lanes_landed "$name"
  LANDED+=("$name")
  # Asked for more than this one, it says what became of each.
  [ "${#ASKED[@]}" -eq 1 ] || land_said
}

# What follows a merge while the turn is held, for the lanes named that
# master now holds — one `land`'s lane, or the lanes of a bundle's stack (A
# BUNDLE, below): the trunk's copy and the trunk's packages. The lanes
# themselves go once the turn is given back.
# ⛔NOBODY IS THERE TO ANSWER A LOGIN. A land runs unattended, and with no
# saved login git-credential-manager waited for one: the land never
# returned, the trunk's C engine was never rebuilt (↩️a step that stood
# below, till the C went), and the copy was never made
# (lane-land-hangs-on-mirror-login, 2026-09-24). Here the push
# fails at once (mirror_git) and says to run `backup`, which still asks
# in a terminal — a person can log in there.
lanes_landed() {
  echo "lane: $TRUNK is now $(git -C "$ROOT" rev-parse --short HEAD)"
  mirror_trunk
  trunk_resolved
  TO_CLEAR+=("$@")
}

# 🧹THE TURN ENDS BEFORE THE CLEARING (card the-landing-turn-is-held-while-
# landed-lanes-are-cleared, 관제 2026-12-28): a bundle of 36 merged at 10:5x
# and held the turn till 11:10, deleting 34 worktrees and asking the mirror
# about each, while the next land waited. Nothing the next land reads is in
# it, so it runs as the land exits, the turn given back — the lanes a bundle
# landed on the way included, whatever ends it.
# ⚠️A LAND STILL ENDS WITH ITS LANES CLEARED: 관제's landing chain reads 「its
# worktree is gone」 as 「it landed」 once `land` returns. So a land whose lanes
# another one took stays till that one has cleared them
# (cleared_by_the_taker), its ticket and its note gone first: it holds
# nobody back.
# ⛔A LANE WRITTEN IN SINCE IT LANDED STAYS. Its author may see it on the
# trunk and go on in its worktree before the clearing comes to it.
# The lanes this land has still to clear; those another land landed for it,
# and that land.
TO_CLEAR=() TAKER_CLEARS=() TAKER=
clear_the_landed() {
  local name p
  [ "${#TO_CLEAR[@]}" -gt 0 ] || return 0
  for name in "${TO_CLEAR[@]}"; do
    p="$(lane_path "$name")"
    if ! as_it_landed "$p"; then
      echo "lane: ⚠️work/$name was written in after it landed — its worktree and its branch stay" >&2
      continue
    fi
    # rm, and not `git worktree remove`, as `drop` says why.
    rm -rf "$p" 2>/dev/null
    git -C "$ROOT" worktree prune
    git -C "$ROOT" branch -d "work/$name" 2>/dev/null
    # The stamp was for the lane that just merged; the name is free again.
    git -C "$ROOT" update-ref -d "$(gate_ref "$name")" 2>/dev/null
    git -C "$ROOT" update-ref -d "$(below_ref "$name")" 2>/dev/null
  done
  the_builds_left_go
  # A landed lane is finished on the mirror too: its OFFER goes — that is
  # how the machine that sent it, and `incoming` here, see that it landed —
  # and so do its stamp and its copy. (A lane that was never there has
  # nothing to take off.)
  # ⚠️AFTER THE TRUNK IS MIRRORED (lanes_landed), never before: the machine
  # that sent the lane reads 「the offer is gone」 as 「look in the trunk」, and
  # the trunk it looks in is the mirror's. Gone before the trunk was there,
  # the lane read as one nobody took (card
  # a-lane-landed-during-a-sync-is-kept-as-turned-down, 2026-10-08).
  mirror_lets_go_of_what_landed "${TO_CLEAR[@]}"
  # The lanes a bundle was laid of stand in worktrees of their own yet.
  [ ! -e "$ROOT/tool/shed_idle_builds.sh" ] || bash "$ROOT/tool/shed_idle_builds.sh" || true
}

# Whether the landed lane at $1 holds nothing but what landed: no edit, and
# no commit the trunk lacks.
as_it_landed() {
  [ -e "$1/.git" ] || return 0
  git -C "$ROOT" merge-base --is-ancestor "$(git -C "$1" rev-parse HEAD)" "$TRUNK" 2>/dev/null \
    && lane_is_clean "$1"
}

# Waits till the land that took this one's lanes has cleared those it landed,
# or is gone.
cleared_by_the_taker() {
  local name
  for name in ${TAKER_CLEARS[@]+"${TAKER_CLEARS[@]}"}; do
    while [ -e "$(lane_path "$name")" ] && kill -0 "$TAKER" 2>/dev/null; do nap 2; done
  done
}

# The mirror's offer, stamp and copy of each lane named — each taken off only
# when the trunk holds every commit of it, and only at the commit that was
# asked about.
# ⚠️WHAT LANDED GOES, AND NOTHING ELSE. A machine may send its lane again
# while the land waits its turn: the offer is then a commit the land never
# saw. Taken off unasked, it was on no machine but its own, whose sync
# reads 「the offer is gone」 as 「look in the trunk」 (card
# a-landing-drops-an-offer-sent-again-while-it-waited, 관제 2026-12-15:
# paths-fold-home was sent again at 17:22, and the land of the commit
# received at 16:54 took the new one off at 19:18). The question is the
# one the away machine asks of its own lanes (trunk_holds, by patch): a
# branch the trunk holds all of goes, a lease keeping a send made since;
# one that holds more stays, and the next `receive` takes it.
# The mirror is asked once and told once, however many lanes landed: a call
# to it takes about three seconds, and a bundle of 34 made over a hundred. A
# lease that fails keeps its own branch and no other.
mirror_lets_go_of_what_landed() {
  local name at ref asked=() leases=() goes=()
  for name in "$@"; do
    asked+=("refs/heads/sent/$name" "refs/heads/gated/$name" "refs/heads/work/$name")
  done
  while read -r at ref; do
    git -C "$ROOT" cat-file -e "$at^{commit}" 2>/dev/null \
      || mirror_git fetch --quiet --no-write-fetch-head "$MIRROR" "$ref" \
        >/dev/null 2>&1
    if trunk_holds "$at"; then
      leases+=("--force-with-lease=$ref:$at")
      goes+=("${ref#refs/heads/}")
    else
      echo "lane: ⚠️${ref#refs/heads/} on $MIRROR is at ${at:0:10}, which $TRUNK does not hold — it stays: a lane sent again while this land waited is taken by the next receive" >&2
    fi
  done < <(mirror_git ls-remote "$MIRROR" "${asked[@]}" 2>/dev/null)
  [ "${#goes[@]}" -eq 0 ] \
    || mirror_git push --quiet "$MIRROR" "${leases[@]}" --delete "${goes[@]}" \
      >/dev/null 2>&1 || true
}

# 🚨THE TRUNK'S PACKAGES FOLLOW ITS PUBSPEC, wherever it moves — a land's
# merge, a bundle's, an away machine's sync (card
# a-landing-that-changes-the-lock-leaves-the-main-checkout-unresolved,
# 관제 2026-12-04 for 유저 「마스터 빨간건 아직 안고쳐졋나? 안드스튜디오에서
# 빨간데」). A merge moves the trunk's pubspec and nothing resolved it: a
# lane resolves in its own worktree, and its gates run with --no-pub. So
# the trunk kept its package list of 11-13 while gallery-camera
# (fb97181f2) brought image_picker in, and Android Studio, which reads the
# trunk's list, showed every import of it red — the gates had been green.
# The rule is the one `flutter run` and `flutter analyze` ask before they
# resolve for themselves: a pubspec newer than its resolution — 🆕the later
# of pub's list and the stamp a resolve here leaves, as pub writes nothing
# when nothing changed (관제 2026-12-18 — tool/pub_moved.sh says why), for
# the app and for each package resolve_packages names. Offline, as
# everything here (the law is above resolve_offline): the lane's gates
# already took every package its lock names from this machine's cache.
# ⚠️THE TRUNK IS THE USER'S STUDIO — their builds run from it. Weighed that
# day: the merge has already put the new sources and the new lock under any
# build of theirs that is running, and that build's next start resolves the
# same way on its own; this only brings the resolution to what the merge
# wrote, and asks nothing of a trunk whose pubspec did not move.
# A list that does not resolve takes nothing back: the land stands, and
# says so, for whoever reads it to tell the studio's user to Pub get.
trunk_resolved() {
  local log
  if pub_moved "$ROOT"; then
    log="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/lane-trunk-pub.log"
    if (cd "$ROOT" && flutter pub get --offline) >"$log" 2>&1; then
      pub_resolved "$ROOT"
      echo "lane: the trunk's pubspec moved — its packages are resolved again, offline"
    else
      echo "lane: ⚠️the trunk's pubspec moved and its packages did not resolve offline — an IDE on $ROOT reads the old list till a Pub get there (what pub said: $log)"
    fi
  fi
  # A package missing here is the next open's to name.
  resolve_packages "$ROOT" --moved >/dev/null 2>&1 || true
}

# 🧺A BUNDLE: `land <a> <b> …` (card queued-lanes-land-under-one-gate, 관제
# 2026-11-17 for 유저 「할수있는거 최대한하자」). The landing chain gated its
# lanes one at a time: four took 58 minutes that day, 7 to 22 a lane. As a
# merge queue's batch does (Google's TAP, Uber's SubmitQueue, GitHub's merge
# queue) and master_check's wide run: each lane is rebased onto the one
# before it, so the last holds them all, and ONE run of the gates on it
# stands for the stack. Green, master fast-forwards to it. Red, the stack is
# halved — the gates run on the middle lane, which holds every lane up to it
# — down to the first lane whose stack is red: each green half lands where
# it is found, the red lane is refused, and the lanes after it are bundled
# again without it. A lane that does not rebase onto the ones before it is
# left out as it was, to land alone, where its conflict is resolved.
# The refusals hold for every lane of it — 1 (each is a worktree), 2 (none
# is removed before the merge that holds it), 4 (master moves last), 7 (each
# is unmoved since its stack was measured) — and 3 and 8 for the stack,
# which is what merges. ⚠️A stamp is for a lane on the trunk alone, not for
# a stack: a bundle measures every lane in it.
# Its exit is 0 when every lane it was asked for landed, and 1 when one was
# refused or left out; the last lines say which (`land_said`).

# The commit a lane's OWN commits sit on — the one a land rebases from, a
# lone land and a bundle alike. Below a lane is the trunk where it forked,
# unless it was sent stacked on another lane:
#   · on a lane earlier in the same bundle — $2… are those lanes' heads as
#     they were sent: the nearest one it holds;
#   · on the lanes a bundle laid it on and never landed, the bundle having
#     ended first: the commit that bundle laid it on (below_ref);
#   · on a lane that has landed since — its commits are on the trunk as
#     copies, each with its author, author's time and subject: the run of
#     the lane's first commits that are. ↩️2026-12-30, ten lanes together:
#     an earlier lane of the bundle that was mended after this one was laid
#     on it holds them so too, and was asked for its end alone — this one
#     carried the old ones, met the mended, and was left out.
# 🐞관제 2026-11-18 03:35 (queued-lanes-land-under-one-gate): the name tag
# fold and the pan keys were sent stacked. Measured from the fork alone, the
# pan keys laid the fold's commits as sent again on their copies, and a
# later edit of the same lines met an earlier one: the bundle left it out,
# and alone after the fold landed it conflicted again.
own_base() {
  local lane="$1" below c landed; shift
  below="$(git -C "$ROOT" merge-base "$TRUNK" "$lane")"
  for c in "$@" $(git -C "$ROOT" rev-parse -q --verify "$(below_ref "${lane#work/}")"); do
    if git -C "$ROOT" merge-base --is-ancestor "$c" "$lane" \
      && git -C "$ROOT" merge-base --is-ancestor "$below" "$c"; then
      below="$c"
    fi
  done
  landed="$(git -C "$ROOT" log --format='%at %ae %s' "$TRUNK" "$@" "^$below")"
  while read -r c; do
    grep -qxF -- "$(git -C "$ROOT" log -1 --format='%at %ae %s' "$c")" \
      <<<"$landed" || break
    below="$c"
  done < <(git -C "$ROOT" rev-list --reverse "$below..$lane")
  echo "$below"
}

# How many commits are the lane $1's own. ↩️Counted from the trunk, a lane of
# seven that a stopped land had left lying on eight others was refused as a
# lump of 48, and its session took it off them by hand (관제 2027-01-02).
own_count() {
  git -C "$ROOT" rev-list --count --no-merges "$(own_base "work/$1")..work/$1" 2>/dev/null
}

# The ref that says which commit a bundle laid the lane $1 on.
# 🚨A BUNDLE THAT ENDS BEFORE IT LANDS LEAVES ITS LANES STACKED (12-20, card
# a-green-half-waits-for-the-whole-search): each branch holds every lane
# before it, and a land of one of them alone took those into the trunk with
# it — lanes nobody had asked to land, one of them dropped. Nothing is put
# back: a land can be killed outright, and the lane's session may have
# committed since. It is written before the gates run, read by own_base, and
# goes with the lane; landed under, or rebased by hand, it says nothing more.
below_ref() { echo "refs/lane-below/$1"; }

# The bundle being landed: each lane, the commit its own commits sit on, the
# commit it held when the land began, the one its stack was measured at, and
# what below_ref said of it then.
BUNDLE=() BELOW=() ORIG=() HEADS=() WAS_BELOW=() LANDED=() REFUSED=() LEFT_OUT=()

land_bundle() {
  local name t
  for name in "$@"; do
    BUNDLE+=("$name")
    BELOW+=("$(own_base "work/$name" ${ORIG[@]+"${ORIG[@]}"})")
    ORIG+=("$(git -C "$ROOT" rev-parse "work/$name")")
    WAS_BELOW+=("$(git -C "$ROOT" rev-parse -q --verify "$(below_ref "$name")")")
  done
  echo "lane: a bundle of ${#BUNDLE[@]} — ${BUNDLE[*]}"
  while [ "${#BUNDLE[@]}" -gt 0 ]; do
    stack_bundle
    [ "${#BUNDLE[@]}" -gt 0 ] || break
    t=$(( ${#BUNDLE[@]} - 1 ))
    if stack_is_green "$t"; then
      land_stack "$t"
      break
    fi
    ! the_writers_go_down "$t" || continue
    ! the_first_red_goes_down "$t" || continue
    land_up_to_the_red
    REFUSED+=("${BUNDLE[0]}")
    echo "lane: work/${BUNDLE[0]} is red on the lanes before it — refused; its gates' logs: $(lane_path "${BUNDLE[0]}")/build"
    # The lanes after it, bundled again: their own commits sit on its.
    bundle_goes_on_past 0
  done
}

# THE LANES THAT WROTE WHAT IS RED GO DOWN, AND THE REST GOES AT ONCE (관제
# 2027-01-02): each red the gates of the stack up to $1 came to was written by
# one lane of the bundle (the_writer_of) — those are refused, and the rest is
# asked again as one. Red for what two lanes do together, a lane is red all
# the same, and its owner reads why. 1 where one red has no one writer, or
# nobody would be left: the halving finds it.
# ↩️That noon three stood thirty-five minutes and were red in one test of the
# second's; the halving then asked the first two again, its red among them.
# ↩️And that evening nine stood together, red in two lanes' files: one was a
# scan of every test, which neither had written, and its words named the line
# that it was red for.
the_writers_go_down() {
  local i name from wrote="" files=() one file said
  from="$(lane_path "${BUNDLE[$1]}")/build"
  [ "${#BUNDLE[@]}" -gt 1 ] || return 1
  while IFS=$'\t' read -r file said; do
    [ -n "$file" ] || continue
    one="$(the_writer_of "$file" "$said")" || return 1
    files+=("$file")
    wrote="$(printf '%s\n' $wrote $one | sort -un | tr '\n' ' ')"
  done < <({
    cat "$from/lane-red-words"
    grep -aoE '(lib|test|tool|packages|integration_test)[/\\][^ :]+\.dart:[0-9]+:[0-9]+' "$from/lane-analyze.log" \
      | sed 's/:.*//; s@\\@/@g'
  } 2>/dev/null | sort -u)
  set -- $wrote
  [ "$#" -gt 0 ] && [ "$#" -lt "${#BUNDLE[@]}" ] || return 1
  mapfile -t files < <(printf '%s\n' "${files[@]}" | sort -u)
  local names=()
  # The last first, so that the places before it stay as they are.
  while [ "$#" -gt 0 ]; do
    i="${!#}"; set -- "${@:1:$(( $# - 1 ))}"
    names=("${BUNDLE[$i]}" ${names[@]+"${names[@]}"})
    off_the_bundle "$i" "$from"
  done
  REFUSED+=("${names[@]}")
  for name in "${names[@]}"; do
    echo "lane: work/$name wrote what is red — ${files[*]} — and goes down$([ "${#names[@]}" -gt 1 ] || echo ' alone'), as it was; its gates' logs: $(lane_path "$name")/build"
  done
}

# Takes the lane at $1 off the bundle, as it was before it was laid on the
# others, with the red's logs in $2 by it.
off_the_bundle() {
  local i="$1" from="$2" name="${BUNDLE[$1]}" p f
  p="$(lane_path "$name")"
  mkdir -p "$p/build"
  for f in lane-analyze.log lane-architecture.log lane-red-words; do
    [ "$from" = "$p/build" ] || [ ! -e "$from/$f" ] || cp "$from/$f" "$p/build/$f"
  done
  git -C "$p" reset -q --hard "${ORIG[$i]}"
  if [ -n "${WAS_BELOW[$i]}" ]; then git -C "$ROOT" update-ref "$(below_ref "$name")" "${WAS_BELOW[$i]}"
  else git -C "$ROOT" update-ref -d "$(below_ref "$name")"; fi
  for f in BUNDLE BELOW ORIG HEADS WAS_BELOW; do
    local -n its="$f"; unset "its[$i]"; its=(${its[@]+"${its[@]}"}); unset -n its
  done
}

# THE FIRST LANE THEY ARE RED WITH GOES DOWN, FOUND BY THE RED TESTS ALONE
# (2027-01-02): a count that grew names no file, so no lane is its writer.
# Every lane of the bundle stands as it was laid, and the red tests are
# asked of them by halves — minutes, where each half's whole gate took
# twenty. 1 where the red is not tests' alone, where they are green asked
# by themselves, or where the trunk is red in them too: the halving finds it.
the_first_red_goes_down() {
  local from reds green=-1 red="$1" mid name rc
  from="$(lane_path "${BUNDLE[$1]}")/build"
  [ "${#BUNDLE[@]}" -gt 1 ] && [ -s "$from/lane-red-words" ] && [ -n "${RED_IN_TESTS_ALONE:-}" ] || return 1
  reds="$(mktemp "${TMPDIR:-/tmp}/lane-first-red.XXXXXX")"
  cut -f1 "$from/lane-red-words" | sort -u >"$reds"
  echo "lane: the $(wc -l <"$reds" | tr -d ' ') red test files are asked of the lanes one by one, by halves"
  while [ $(( red - green )) -gt 1 ]; do
    mid=$(( (red + green) / 2 ))
    rc=0; the_reds_at "$mid" "$reds" || rc=$?
    case "$rc" in 0) green=$mid ;; 1) red=$mid ;; *) rm -f "$reds"; return 1 ;; esac
  done
  # Found red so far in the gates' company alone.
  if [ "$red" -eq "$1" ]; then
    rc=0; the_reds_at "$red" "$reds" || rc=$?
    [ "$rc" -eq 1 ] || { rm -f "$reds"; return 1; }
  fi
  rm -f "$reds"
  name="${BUNDLE[$red]}"
  # Red under every lane: the first's, or the trunk's.
  if [ "$red" -eq 0 ] && red_as_the_trunk_is "$name" "$(lane_path "$name")/build/lane-first-red-words"; then
    return 1
  fi
  off_the_bundle "$red" "$from"
  REFUSED+=("$name")
  echo "lane: work/$name is the first they are red with — $(cut -f1 "$from/lane-red-words" | sort -u | tr '\n' ' ')— and goes down alone, as it was; the gates' logs: $(lane_path "$name")/build"
}

# Asks the tests listed in $2 of the bundle's lane at $1, as it is laid: 0
# green, 1 red, and anything else no answer.
the_reds_at() {
  local p rc=0; p="$(lane_path "${BUNDLE[$1]}")"
  mkdir -p "$p/build"
  rm -f "$p/build/lane-first-red-words"
  (cd "$p" && bash "$ROOT/tool/run.sh" affected_tests --outside-the-line \
    --files-from "$2" --red-words "$p/build/lane-first-red-words") >"$p/build/lane-first-red.log" 2>&1 || rc=$?
  still_landing
  [ "$rc" -ne 1 ] || [ -s "$p/build/lane-first-red-words" ] || rc=2
  echo "lane:   $(case $rc in 0) echo green ;; 1) echo red ;; *) echo 'no answer' ;; esac) on the stack up to work/${BUNDLE[$1]}"
  return "$rc"
}

# The place in the bundle of the one lane that wrote the red $1, a test or
# what the analyzer named: its file, or else every file that its words $2
# list as an offender, where the test wanted a list with nothing in it. 1
# where no lane did, or more than one.
the_writer_of() {
  local f i one found="" list=
  one="$(the_lanes_of "$1")"
  if [ -z "$one" ] && [[ "$2" == *"Expected: empty Actual: ["* ]]; then
    # Windows' paths come as a test prints a list of them, two strokes each.
    list="$(sed 's@\\\\*@/@g' <<<"${2#*Expected: empty Actual: [}")"
    for f in $(grep -oE '(lib|test|tool|packages|integration_test)/[A-Za-z0-9_/.-]+\.(dart|rs|sh)' <<<"$list" | sort -u); do
      i="$(the_lanes_of "$f")"
      [[ "$i" != *' '* ]] || return 1
      one="$(printf '%s\n' $one $i | sort -un | tr '\n' ' ')"; one="${one% }"
    done
  fi
  [[ -n "$one" && "$one" != *' '* ]] || return 1
  echo "$one"
}

# The places in the bundle, a space between them, of the lanes that wrote in $1.
the_lanes_of() {
  local i of=()
  for i in "${!BUNDLE[@]}"; do
    git -C "$ROOT" diff --quiet "${BELOW[$i]}" "${HEADS[$i]}" -- "$1" || of+=("$i")
  done
  echo "${of[*]-}"
}

# The bundle without its lanes up to the one at $1, landed or refused.
bundle_goes_on_past() {
  local from=$(( $1 + 1 ))
  BUNDLE=("${BUNDLE[@]:$from}")
  BELOW=("${BELOW[@]:$from}")
  ORIG=("${ORIG[@]:$from}")
  HEADS=("${HEADS[@]:$from}")
  WAS_BELOW=("${WAS_BELOW[@]:$from}")
}

# Rebases each lane of the bundle onto the one before it, the first onto the
# trunk: its own commits alone, the ones over BELOW. A lane that does not
# rebase is put back as it was and leaves the bundle (LEFT_OUT) — back to
# the commit it held, for a stack it sat on may since have been refused.
stack_bundle() {
  local i name p base
  local kept=() below=() orig=() heads=() was_below=()
  base="$(git -C "$ROOT" rev-parse "$TRUNK")"
  for i in "${!BUNDLE[@]}"; do
    name="${BUNDLE[$i]}"
    p="$(lane_path "$name")"
    require_worktree "$p"
    # Written before the lane is laid there: a land killed between the two
    # left it stacked with no word of it (2027-01-01, lane_test.sh on a
    # crowded machine). Until it is laid, own_base passes the word by.
    git -C "$ROOT" update-ref "$(below_ref "$name")" "$base"
    if git -C "$p" rebase --onto "$base" "${BELOW[$i]}" >/dev/null 2>&1; then
      firm_follows "$name" "${ORIG[$i]}"
      kept+=("$name")
      below+=("$base")
      orig+=("${ORIG[$i]}")
      base="$(git -C "$p" rev-parse HEAD)"
      heads+=("$base")
      was_below+=("${WAS_BELOW[$i]}")
    else
      git -C "$p" rebase --abort >/dev/null 2>&1
      git -C "$p" reset -q --hard "${ORIG[$i]}"
      if [ -n "${WAS_BELOW[$i]}" ]; then git -C "$ROOT" update-ref "$(below_ref "$name")" "${WAS_BELOW[$i]}"
      else git -C "$ROOT" update-ref -d "$(below_ref "$name")"; fi
      LEFT_OUT+=("$name")
      echo "lane: work/$name does not rebase onto the lanes before it — left out, as it was; land it alone, where the conflict is resolved"
    fi
  done
  BUNDLE=(${kept[@]+"${kept[@]}"})
  BELOW=(${below[@]+"${below[@]}"})
  ORIG=(${orig[@]+"${orig[@]}"})
  HEADS=(${heads[@]+"${heads[@]}"})
  WAS_BELOW=(${was_below[@]+"${was_below[@]}"})
  [ "${#HEADS[@]}" -eq 0 ] || land_stands_on "$base" "${BUNDLE[@]}"
}

# Whether the gates are green on the stack up to the lane at $1 of the
# bundle — that lane as it is checked out. Red is a gate's own refusal (3 or
# 8); a gate that could not run at all stops the land, for halving would
# only refuse every lane in turn.
stack_is_green() {
  local name="${BUNDLE[$1]}" p out rc=0
  p="$(lane_path "$name")"
  out="$(mktemp "${TMPDIR:-/tmp}/lane-stack.XXXXXX")"
  echo "lane: the gates on the stack up to work/$name ($(( $1 + 1 )) of the bundle's lanes)"
  ( gates "$name" "$p" land ) >"$out" 2>&1 || rc=$?
  still_landing
  RED_IN_TESTS_ALONE=
  ! grep -q "the gates ended analyze=0 " "$out" || RED_IN_TESTS_ALONE=1
  if [ "$rc" -eq 0 ]; then
    HEADS[$1]="$(measured_at "$p" "${HEADS[$1]}")"
    rm -f "$out"
    return 0
  fi
  if ! grep -q "analyze is not clean\|the architecture gate is red\|crate's tests are red\|ran no test in\|has not downloaded every package" "$out"; then
    cat "$out" >&2
    rm -f "$out"
    UNMEASURED=1
    die "the gates could not run on the stack up to work/$name — nothing more of the bundle lands"
  fi
  tail -5 "$out"
  rm -f "$out"
  return 1
}

# Brings the first lane whose stack is red to the head of the bundle, the
# whole stack being red: halved down, and each green half lands then and
# there — measured, it waits for nothing the search has still to ask. The
# lanes after it sit on it already: the trunk moves up to where they are.
# ↩️The halves landed once the search was over (관제 12-20, card
# a-green-half-waits-for-the-whole-search): four lanes, two of them what
# that night's build waited for, were green at 04:08, and were to merge
# two runs of an hour later.
land_up_to_the_red() {
  local red=$(( ${#BUNDLE[@]} - 1 )) mid
  while [ "$red" -gt 0 ]; do
    mid=$(( red / 2 ))
    if stack_is_green "$mid"; then
      land_stack "$mid"
      bundle_goes_on_past "$mid"
      red=$(( red - mid - 1 ))
    else
      red=$mid
    fi
  done
}

# Lands the lanes of the bundle up to the one at $1, whose stack was
# measured green: refusal 7 for each, master to the last, and then each
# leaves as a land's lane does.
land_stack() {
  local i merging=()
  for (( i = 0; i <= $1; i++ )); do
    unmoved_since "$(lane_path "${BUNDLE[$i]}")" "${HEADS[$i]}" land
    merging+=("work/${BUNDLE[$i]}")
  done
  # The trunk's log names every lane of the stack, for whatever reads a
  # landing from it (관제's watch finds each lane's card by its name).
  local from; from="$(git -C "$ROOT" rev-parse "$TRUNK")"
  refuse_the_held "${BUNDLE[@]:0:$(( $1 + 1 ))}"
  GIT_REFLOG_ACTION="merge ${merging[*]}" git -C "$ROOT" merge --ff-only "work/${BUNDLE[$1]}" >/dev/null || die "fast-forward refused — someone moved $TRUNK under you; run land again"
  landing_told "$(git -C "$ROOT" rev-parse "$TRUNK")" "$from" "${BUNDLE[@]:0:$(( $1 + 1 ))}"
  echo "lane: merged ${BUNDLE[*]:0:$(( $1 + 1 ))} -> $(git -C "$ROOT" log --oneline -1)"
  lanes_landed "${BUNDLE[@]:0:$(( $1 + 1 ))}"
  LANDED+=("${BUNDLE[@]:0:$(( $1 + 1 ))}")
}

# 🧺THE LINE IS A BUNDLE (card the-land-turn-takes-every-waiting-lane-as-
# one-bundle, 관제 2026-12-16 for 유저 06:2x 「메인pc 레인도 묶어서 착지하면
# 안되나? 프로들어떻게하지」). Sixteen lands stood in the line that morning,
# five to six hours from the last of them to the turn, each paying the gates
# alone: only the landing chain's `land a b …` bundled. A merge queue
# batches what is queued when its turn comes (GitHub's merge queue, Bors,
# Zuul), and so does this: the land that takes the turn takes the lanes of
# every land that waits and lives into its bundle — its own first, theirs in
# the line's order — the bundle above as it is, no gate or refusal of its
# own. A lane taken is measured on the lanes before it, so taking never
# refuses the taker's own lane or leaves it out; a red one costs the
# halving's runs.
# A land whose lanes were taken waits, reads what became of each, and ends
# as its own land would have: landed — said, and 0 (once the taker has
# cleared its worktree, as any landed lane's); refused — said, and 1: the
# stack that refused it is the trunk now under it, the very tree its own land
# would measure; left out — back in the line on the ticket it had, to land ALONE,
# where its conflict is resolved; not reached when the taker ended — back in
# the line by name, for the next land to take (↩️alone too, till 12-20: a
# land killed sent each lane it had taken to an hour of its own). ⚠️Alone as
# well when the taker ended because its gates could not run: what stops them
# may be a lane of that bundle, and together it would end every land in turn.
# ⚠️A TICKET NAMES ITS LANES, AND ONE THAT NAMES NONE IS NOT TAKEN: a land
# back to land alone writes none, and so did every lane.sh before this one —
# the lands already waiting when it landed run on as they were read (the
# dispatch is read whole, the_lane_script_reads_nothing_after_its_dispatch_
# test) and could not be told; they land alone, as before. Nor is a lane
# that is not a clean worktree: its own land refuses it, in its own words.
# The lanes this land was asked for, those it still waits to land, those it
# took from the line and the tickets they waited on, and whether it lands
# alone.
ASKED=() NAMES=() TAKEN=() TAKEN_TICKETS=() ALONE= UNMEASURED=

# Whether $1 is one of the names after it.
named_in() {
  local name="$1" other; shift
  for other in "$@"; do [ "$other" = "$name" ] && return 0; done
  return 1
}

# Whether the lane $1 by itself — past what it lies on ([own_base]) — changed
# what is Apple's, no Mac was green on it, and nobody said why it goes before
# one. ↩️Asked of the firm alone till 2027-01-03: a land took such a lane out
# of the line, whose own land had said why, and the whole bundle came down
# for it with no test run.
waits_for_the_mac() {
  [ -z "${LANE_APPLE_LATER:-}" ] && apple_touched "$(own_base "work/$1")" "work/$1" \
    && ! apple_green "work/$1"
}

# Takes into this land's bundle the lanes of every land that waits and lives,
# oldest first, and tells each land at once that its lanes are this one's.
take_the_waiting() {
  [ -z "$ALONE" ] || return 0
  local line="$HELD_TURN.line" taken="$HELD_TURN.taken" ticket name names ok
  # A note whose land is gone (its ticket goes with it) is nobody's.
  for ticket in $(ls "$taken" 2>/dev/null); do
    [ -e "$line/$ticket" ] || rm -f "$taken/$ticket"
  done
  for ticket in $(ls "$line" 2>/dev/null | sort); do
    kill -0 "${ticket##*-}" 2>/dev/null || continue
    [ -e "$taken/$ticket" ] && continue
    mapfile -t names <"$line/$ticket" 2>/dev/null || continue
    [ "${#names[@]}" -gt 0 ] || continue
    ok=1
    for name in "${names[@]}"; do
      { (lane_named "$name") >/dev/null 2>&1 \
        && ! named_in "$name" "${NAMES[@]}" ${TAKEN[@]+"${TAKEN[@]}"} \
        && let_through "$name" \
        && ! waits_for_the_mac "$name" \
        && [ -f "$(lane_path "$name")/.git" ] \
        && lane_is_clean "$(lane_path "$name")" 2>/dev/null; } || ok=
    done
    [ -n "$ok" ] || continue
    echo "taken by $$" >"$taken/$ticket"
    TAKEN+=("${names[@]}")
    TAKEN_TICKETS+=("$ticket")
  done
  [ "${#TAKEN[@]}" -eq 0 ] \
    || echo "lane: the lanes waiting in the line come into this land's bundle — ${TAKEN[*]}"
}

# What became of every lane taken, on the tickets they were taken from, and
# then `end`. It runs as the taker exits, however it exits: a lane it never
# reached is named on no line.
tell_the_taken() {
  [ "${#TAKEN_TICKETS[@]}" -gt 0 ] || return 0
  local told=() name ticket
  for name in "${TAKEN[@]}"; do
    if named_in "$name" ${LANDED[@]+"${LANDED[@]}"}; then told+=("landed $name")
    elif named_in "$name" ${REFUSED[@]+"${REFUSED[@]}"}; then told+=("refused $name")
    elif named_in "$name" ${LEFT_OUT[@]+"${LEFT_OUT[@]}"}; then told+=("left out $name")
    fi
  done
  [ -z "$UNMEASURED" ] || told+=(unmeasured)
  told+=("$TRUNK $(git -C "$ROOT" log --oneline -1 "$TRUNK")" end)
  for ticket in "${TAKEN_TICKETS[@]}"; do
    printf '%s\n' "${told[@]}" >>"$HELD_TURN.taken/$ticket"
  done
}

# A land whose lanes were taken reads what became of them from $1 once the
# land that took them has ended — 1 while it still lands. What landed or was
# refused is said, and a land with nothing left ends there; the rest wait in
# the line again on the ticket $2, by name or to land alone (THE LINE IS A
# BUNDLE, above).
told_what_was_taken() {
  local told="$1" ticket="$2" by= ended= line name left=()
  # Read by the shell: it is asked every ten seconds for as long as the land
  # that took it runs (tool/nap.sh).
  while IFS= read -r line; do
    case "$line" in
      unmeasured) ALONE=1 ;;
      end) ended=1 ;;
      'taken by '*) by="${by:-${line#taken by }}" ;;
    esac
  done <"$told"
  if [ -z "$ended" ] && kill -0 "$by" 2>/dev/null; then return 1; fi
  for name in "${NAMES[@]}"; do
    if grep -qxF "landed $name" "$told"; then
      LANDED+=("$name")
      TAKER_CLEARS+=("$name") TAKER="$by"
      echo "lane: merged work/$name in the bundle of the land that took it -> $(sed -n "s/^$TRUNK //p" "$told" | tail -1)"
    elif grep -qxF "refused $name" "$told"; then
      REFUSED+=("$name")
      echo "lane: work/$name is red on the lanes before it in the bundle of the land that took it — refused; its gates' logs: $(lane_path "$name")/build"
    else
      [ -f "$(lane_path "$name")/.git" ] || die "work/$name's worktree is gone — the land that took it ended without saying what became of it; $TRUNK's log says whether it landed"
      if grep -qxF "left out $name" "$told"; then
        ALONE=1
        echo "lane: work/$name does not rebase onto the lanes before it in the bundle of the land that took it — back in the line, to land alone"
      else
        echo "lane: the land that took work/$name ended before it was landed — back in the line${ALONE:+, to land alone}"
      fi
      left+=("$name")
    fi
  done
  if [ "${#left[@]}" -eq 0 ]; then
    land_said
    exit 0
  fi
  NAMES=("${left[@]}")
  # Its ticket says what it waits for before it is free to be taken again.
  ticket_names "$ticket"
  rm -f "$told"
}

# What the land says last of the lanes it was asked for and those it took,
# and its exit: 0 only when every lane it was asked for landed.
land_said() {
  local name
  echo "lane: landed — ${LANDED[*]:-none}"
  [ "${#REFUSED[@]}" -eq 0 ] || echo "lane: refused, red — ${REFUSED[*]}"
  [ "${#LEFT_OUT[@]}" -eq 0 ] || echo "lane: left out, a conflict — ${LEFT_OUT[*]}"
  for name in "${ASKED[@]}"; do
    named_in "$name" ${LANDED[@]+"${LANDED[@]}"} || exit 1
  done
}

# 🆕CARRY — A FIX ONTO A RELEASE BRANCH (2026-12-14, card
# a-fix-for-a-candidate-moves-onto-its-release-branch). 유저
# (release-train-after-launch-Q4, chat 00:4x): 「릴리즈 브랜치가 젤
# 근본적이고 좋아보이는데. 고친거 넣을때마다 다른 작업 섞여서 넓은검사
# 여러번 해야한다는 것의 가장 근본적인 해결」. A promotion candidate is cut
# from master as release/<version> and master flows on; a fix the candidate
# needs lands on MASTER first, by a lane like any other, and `carry` takes
# exactly those commits onto the branch.
#   · ⛔A COMMIT MASTER DOES NOT HOLD IS REFUSED — upstream first (관제's
#     design, 유저 00:43 「프로들 방식대로 하는거 좋네. 그렇게하자」): a fix
#     made on the branch alone is one master forgets, and the next
#     candidate ships the bug again.
#   · Picked in master's order, whatever order they were named in, with -x
#     so the branch says where each came from. A merge is refused — name
#     the commits it brought.
#   · ⛔A CONFLICT STOPS IT, and nothing is resolved here: the branch stays
#     where it was. A fix that does not pick cleanly is a fix to write for
#     the branch — on master first, as above.
#   · The picks are measured before the branch moves: the tests near them
#     (`affected_tests --base` the branch as it was), the land's gates —
#     the same `gates` a land runs (refusals 3 and 8) — and refusal 7.
#     Then the branch moves by compare-and-swap and is pushed to origin —
#     no PR: the build workflow builds that ref, and .githooks/pre-push
#     gates master alone. The push goes through `mirror_git`, so it waits
#     for no login, as no call to the mirror does.
#   · `--wide` is the wide check on the branch as it stands, from where it
#     was cut — what master_check is to master, asked of the fixes alone.
#     관제 runs it before a candidate.
# The branch is measured in <worktrees>/lane-release-<version>, always on a
# DETACHED head: the branch itself moves only once every check is green, so
# a red never leaves it half-carried.
ORIGIN=origin

release_named() {
  case "$1" in
    ''|*[!0-9A-Za-z._-]*|*..*|.*|*.) die "not a version: '$1'" ;;
  esac
  printf '%s\n' "$1"
}

# release/<version> here — taken from origin when only origin has it. The
# branch is cut with its candidate (release_round.sh), never by a carry.
release_branch() {
  local branch="$1"
  git -C "$ROOT" rev-parse -q --verify "refs/heads/$branch^{commit}" >/dev/null && return 0
  mirror_git fetch -q "$ORIGIN" "refs/heads/$branch:refs/heads/$branch" >/dev/null 2>&1
  git -C "$ROOT" rev-parse -q --verify "refs/heads/$branch^{commit}" >/dev/null \
    || die "no $branch here or on $ORIGIN — a candidate's branch is cut with the candidate, not by a carry"
}

# The worktree release/<version> is measured in, made the first time.
# ⚠️It is FURNISHED by every carry, on the tree that carry measures, and not
# here once: a furnish that failed the first time left a worktree that the
# next carry took as ready (measured in lane_test.sh's first writing of
# CARRY — its trunk held no hook download, and every later scene ran on a
# tree nobody had furnished).
release_worktree() {
  local version="$1" branch="$2" p
  p="$(lane_path "release-$version")"
  if [ ! -e "$p" ]; then
    fits_the_link "$p"
    git -C "$ROOT" worktree add --detach "$p" "$branch" >/dev/null 2>&1 \
      || die "worktree add failed: $p"
  fi
  require_worktree "$p"
  printf '%s\n' "$p"
}

# The commits named, each checked, in master's order.
carry_order() {
  local branch="$1" cut arg sha wanted=" "
  shift
  cut="$(git -C "$ROOT" merge-base "$TRUNK" "$branch")" \
    || die "$branch shares no history with $TRUNK"
  for arg in "$@"; do
    sha="$(git -C "$ROOT" rev-parse -q --verify "$arg^{commit}")" \
      || die "not a commit: $arg"
    git -C "$ROOT" merge-base --is-ancestor "$sha" "$TRUNK" \
      || die "${sha:0:10} is not on $TRUNK — land it there first, then carry it (upstream first)"
    if git -C "$ROOT" merge-base --is-ancestor "$sha" "$branch"; then
      die "${sha:0:10} is on $branch already — it was there when the branch was cut"
    fi
    [ "$(git -C "$ROOT" rev-list --no-walk --count --min-parents=2 "$sha")" = 0 ] \
      || die "${sha:0:10} is a merge — name the commits it brought"
    if git -C "$ROOT" cherry "$branch" "$sha" "$sha^" | grep -q '^-'; then
      die "${sha:0:10} is on $branch already — carried before"
    fi
    wanted="$wanted$sha "
  done
  git -C "$ROOT" rev-list --reverse --topo-order "$cut..$TRUNK" \
    | while read -r sha; do
      case "$wanted" in *" $sha "*) echo "$sha" ;; esac
    done
}

# Where a carry that did not finish puts the worktree back: the branch as
# it was. ⛔Never `reset --hard` — an edit made in the worktree while the
# gates ran (refusal 7) is somebody's, and it stays.
CARRY_BACK=
carry_undo() {
  [ -n "$CARRY_BACK" ] || return 0
  local p="${CARRY_BACK% *}" head="${CARRY_BACK##* }"
  git -C "$p" cherry-pick --abort >/dev/null 2>&1
  git -C "$p" checkout -q --detach "$head" >/dev/null 2>&1
}

cmd_carry() {
  away && die "carry runs on the trunk's machine — it takes commits from the trunk, which an away machine only copies"
  local version; version="$(release_named "${1:-}")" || exit 1
  shift
  [ $# -gt 0 ] || die "carry needs the commits to take onto release/$version, or --wide"
  local branch="release/$version" p head
  release_branch "$branch"
  p="$(release_worktree "$version" "$branch")" || exit 1
  head="$(git -C "$ROOT" rev-parse "$branch")"
  lane_is_clean "$p" || die "uncommitted changes in $p — a carry measures commits only"
  git -C "$p" checkout -q --detach "$head" || die "could not stand $p on $branch"
  if [ "$1" = --wide ]; then
    [ $# -eq 1 ] || die "--wide takes nothing more"
    carry_wide "$branch" "$p"
    return
  fi
  local picks; picks="$(carry_order "$branch" "$@")" || exit 1
  CARRY_BACK="$p $head"
  trap carry_undo EXIT
  echo "lane: carrying $(echo "$picks" | wc -l | tr -d ' ') commit(s) onto $branch (${head:0:10})"
  # shellcheck disable=SC2086
  if ! git -C "$p" cherry-pick -x $picks >/dev/null 2>&1; then
    local at files
    at="$(git -C "$p" rev-parse -q --verify CHERRY_PICK_HEAD 2>/dev/null || true)"
    files="$(git -C "$p" diff --name-only --diff-filter=U | tr '\n' ' ')"
    die "CONFLICT picking ${at:0:10} onto $branch${files:+ — in $files}
  Nothing moved: $branch is still ${head:0:10}, and nothing is resolved by
  hand here. Write the fix for the branch on $TRUNK first, then carry that."
  fi
  local measured; measured="$(git -C "$p" rev-parse HEAD)"
  furnish "$p"
  echo "lane: the tests near what was carried"
  (cd "$p" && bash tool/run.sh affected_tests --base "$head") \
    || die "the tests near the carried commits are red — nothing moved: $branch is still ${head:0:10}"
  gates "release-$version" "$p" carry
  unmoved_since "$p" "$measured" carry
  git -C "$ROOT" update-ref "refs/heads/$branch" "$measured" "$head" \
    || die "$branch moved while this carry ran — nothing changed; carry again"
  CARRY_BACK=
  echo "lane: $branch -> $(git -C "$ROOT" log --oneline -1 "$branch")"
  mirror_git push -q "$ORIGIN" "refs/heads/$branch:refs/heads/$branch" \
    || die "$branch moved here and was NOT pushed to $ORIGIN — push it: git push $ORIGIN $branch"
  echo "lane: pushed $branch to $ORIGIN"
}

carry_wide() {
  local branch="$1" p="$2" cut
  cut="$(git -C "$ROOT" merge-base "$TRUNK" "$branch")"
  if [ "$cut" = "$(git -C "$p" rev-parse HEAD)" ]; then
    echo "lane: nothing was carried onto $branch since it was cut — the candidate's own check stands"
    return
  fi
  furnish "$p"
  echo "lane: the wide check on $branch, from where it was cut (${cut:0:10})"
  (cd "$p" && ANICEL_WHOLE="넓은 검사 — $branch" \
    bash tool/run.sh affected_tests --wide --base "$cut") \
    || die "the wide check on $branch is red"
  echo "lane: $branch is green wide at $(git -C "$p" rev-parse --short HEAD)"
}

{ case "${1:-}" in
  open) shift; cmd_open "$@" ;;
  land) shift; cmd_land "$@" ;;
  hold) shift; cmd_hold "$@" ;;
  unhold) shift; cmd_unhold "$@" ;;
  wide) shift; cmd_wide "$@" ;;
  analyze) shift; cmd_analyze "$@" ;;
  firm) shift; cmd_firm "$@" ;;
  unfirm) shift; cmd_unfirm "$@" ;;
  crate) shift; cmd_crate "$@" ;;
  engine) shift; cmd_engine "$@" ;;
  engine-ahead) cmd_engine_ahead ;;
  measure-next) measure_the_next ;;
  furnish) shift; cmd_furnish "$@" ;;
  backup) shift; cmd_backup "$@" ;;
  list) shift; cmd_list "$@" ;;
  drop) shift; cmd_drop "$@" ;;
  sweep) shift; cmd_sweep "$@" ;;
  sync) shift; cmd_sync "$@" ;;
  send) shift; cmd_send "$@" ;;
  unsend) shift; cmd_unsend "$@" ;;
  receive) shift; cmd_receive "$@" ;;
  incoming) shift; cmd_incoming "$@" ;;
  gate) shift; cmd_gate "$@" ;;
  carry) shift; cmd_carry "$@" ;;
  *) sed -n '2,26p' "$0"; exit 2 ;;
esac; exit; }
