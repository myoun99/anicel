#!/usr/bin/env bash
# SessionStart hook: make sure the board is up. Never takes it down.
#
# Asymmetric on purpose. Starting it is safe to repeat -- if the port is
# already listening there is nothing to do. STOPPING it is not: parallel
# sessions share one server, so an end-of-session kill would pull the board
# out from under another session, and the hands-on checklist is exactly the
# thing you fill in while testing the app with no session open at all. The
# server costs 14 MB and zero CPU while nobody looks at it, so the shutdown
# logic would cost more than the thing it turns off. It dies at reboot.
#
# It also rebuilds when the source no longer matches the binary. Without that,
# a fix to board_server.dart would sit in the repo while the machine kept
# serving the old build -- the exact "the instrument is lying" shape this
# project keeps stepping in.
#
# 🚨★★★IT ASKED mtime UNTIL 2026-08-31, AND mtime UNDER-REBUILT. 유저 asked
# why a card was 착수 가능 when its 남은 것 was not last; that rule had merged
# twelve minutes earlier (#1395) and the screen was serving a build from
# before it. The source in the main checkout read 16:57:11 and the exe
# 16:57:44 -- OLDER source, NEWER content, because git does not rewrite a
# path whose content it is already holding. So the stat said "fresh" and
# nothing rebuilt, for hours.
#
# ⛔The old note here chose mtime knowing the risk and picked the wrong side
# of its own argument: 「over-rebuilding wastes ten seconds, under-rebuilding
# serves stale code, and only one of those is recoverable by noticing」 -- and
# then took the one that under-rebuilds. A hash of the source, recorded beside
# the exe at build time, does neither: it cannot miss a change and it cannot
# invent one. It costs one sha1 of a 100 KB file.
#
# It fails OPEN everywhere. A session must never fail to start because the
# board would not come up.
#
# 🚨AND WHEN NOTHING IS TO BE DONE IT STARTS NO PROGRAM TO SEE IT (2026-12-25,
# card fewer-programs-start-while-a-game-is-up). It runs at the end of every
# turn of every session, and saw it with 28 — git, cygpath, two of each of
# awk · cat · cmp, a PowerShell — nearly always to find the board up and
# built. `quiet` below asks the same with the shell alone.
# 🏠IN THE REPOSITORY SINCE 2026-10-07, and handed its folder. These hooks
# sat in the memory folder — outside the repository, with no history — and
# found the board and the flags by sitting beside them. A second machine has
# to run the same ones (유저: 「훅 보관위치 알아서 권장대로해줘」 = the
# repository, card work-runs-on-the-surface-too), so the script lives here
# and the BOARD FOLDER of the machine it runs on is its argument: the local
# folder that holds that machine's flags and exes, and on the machine that
# holds the board, the records. `tool/session_hooks/install.dart` writes the
# settings entry that passes it.
#
# ⚠️ON A MACHINE THAT DOES NOT HOLD THE BOARD (a clone that named itself,
# `git config anicel.machine …` — see tool/lane.sh) there is no server to
# bring up: the board is one file on one machine and that machine serves
# it. What this does there is keep the GATE's exe built, which asks that
# server.
set -u

MEM="${1:-}"
[ -d "$MEM" ] || exit 0
# 「이 exe 가 이 소스인가」 -- `stamp_of` · `built_from`, and every decision
# about them, live in tool/exe_stamp.sh since 2026-10-18: a third reader came
# (tool/run.sh), and a second shell spelling of one rule is the copy this
# project does not keep.
HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
. "$HERE/../exe_stamp.sh"
# 🪟The folder as WINDOWS spells it. It goes into PowerShell's own text below
# (whose server is this, start this exe), and PowerShell cannot read a
# `/c/…` path — it answers nothing and exits 0. The installer hands the
# Windows form already; a hand that types the other one gets the same script.
folder_of "$MEM" || exit 0
MEM="$FOLDER"
folder_of "$HERE/../.." || exit 0
REPO="$FOLDER"
SRC="$REPO/tool/board_server.dart"
EXE="$MEM/board_server.exe"
# The BOARD'S GATE, built the same way and for the same reason: `dart run`
# costs 1.8s of JIT on every turn, which is exactly what retired the last
# gate-side dart check (see board_gate.sh's header). An exe starts in tens of
# milliseconds, so the check can run on every Stop without anyone noticing.
CHECK_SRC="$REPO/tool/board_check.dart"
CHECK_EXE="$MEM/board_check.exe"
RECORDS="$MEM/board.jsonl"
PORT=4321

# serves <records>: whether the board that is up on the port says it serves
# them. ⚠️Only ever a reason to do nothing: whose server it is, and so whether
# it may be ended, is `listener`'s to say, by its exe.
serves() {
  local line said=
  { exec 9<>"/dev/tcp/127.0.0.1/$PORT"; } 2>/dev/null || return 1
  printf 'GET /fresh HTTP/1.0\r\nHost: localhost:%s\r\n\r\n' "$PORT" >&9
  while IFS= read -r -t 3 line <&9 || [ -n "$line" ]; do said+="$line"; done
  exec 9>&-
  [[ "$said" == *"\"records\":\"$1\""* ]]
}

# quiet: both exes are what their sources are now, and this folder's board is
# up — there is nothing to do.
quiet() {
  [ -f "$EXE" ] && [ -f "$CHECK_EXE" ] && serves "$RECORDS" \
    && built_from "$SRC" "$EXE.srcs" \
    && built_from "$CHECK_SRC" "$CHECK_EXE.srcs"
}
quiet && exit 0

AWAY="$(git -C "$REPO" config --get anicel.machine 2>/dev/null || true)"
# Where the installer puts gh on Windows; anywhere else, wherever PATH has it.
GH="C:/Program Files/GitHub CLI/gh.exe"
[ -x "$GH" ] || GH="$(cygpath -m "$(command -v gh 2>/dev/null)" 2>/dev/null)"

# 🚨★★★THIS FOLDER'S SERVER IS THE ONLY ONE THIS SCRIPT MAY END (2026-10-07,
# board `board-up-stops-whatever-listens-on-the-port`).
# ⛔`stop` ended WHATEVER LISTENED ON THE PORT, and the last lines started a
# server on the folder the script was handed. So on the machine that holds
# the board, this script — or the gate, which runs it — pointed at any other
# folder (a throwaway one, to try a hook) would have taken the live board
# down and put that folder's records on its port. It never happened: it was
# read before it was run, and until now 「be careful」 was the only guard.
# ⇒ A server is THIS board's when it is this folder's exe — the same file the
# rebuild below needs out of the way, which is the one reason a stop exists.
# Anything else on the port is left alone, whoever it is.
#
# ⚠️The comparing is done INSIDE PowerShell (it ignores case and reads either
# slash) and only a plain word comes back: a path printed out would cross a
# code page on the way.

# Who listens on the board's port: `ours`, `other`, or nothing.
listener() {
  powershell -NoProfile -Command \
    "\$c = Get-NetTCPConnection -LocalPort $PORT -State Listen -EA 0 | Select-Object -First 1; if (\$c) { if ((Get-Process -Id \$c.OwningProcess -EA 0).Path -eq [IO.Path]::GetFullPath('$EXE')) {'ours'} else {'other'} }" \
    2>/dev/null | tr -d '\r '
}

# Ends this folder's server, listening or not.
stop() {
  powershell -NoProfile -Command \
    "Get-Process -Name board_server -EA 0 | Where-Object { \$_.Path -eq [IO.Path]::GetFullPath('$EXE') } | Stop-Process -Force -EA 0" \
    >/dev/null 2>&1
}

# Never silent about failing: a board that did not come up, or a binary that
# could not be built, must leave a trace — or the next person to look assumes
# it is fine.
note() { echo "$(date '+%F %T') board_up: $1" >> "$MEM/.board_up.log"; }

# Rebuild when the recorded source hash is not this source. Windows will not
# let us overwrite a running exe, so the old one has to come down first --
# which is what we want anyway: the point of rebuilding is to serve the new
# code. ⚠️The stamp is written only after a compile that EXITED 0, so a
# failed build leaves the old stamp and is retried next turn instead of being
# recorded as done.
# And it is the source as it was BEFORE the compile: one that changes under
# the compiler is then built again next turn.
# 🆕And a failed build is SAID (`note`). `stop` ends only what it can tell is
# this folder's server; one it could not tell (the same folder reached by
# another spelling) keeps the exe open, the build fails on it, and the old
# code would go on serving with nothing written anywhere.
if [ -z "$AWAY" ] && [ -f "$SRC" ] && command -v dart >/dev/null 2>&1; then
  if [ ! -f "$EXE" ] || ! built_from "$SRC" "$EXE.srcs"; then
    stop
    stamp_of "$SRC"
    if (cd "$REPO" && dart compile exe "$SRC" -o "$EXE") >/dev/null 2>&1
    then printf '%s' "$STAMP" > "$EXE.srcs"
    else note "could not build $EXE -- what was there goes on"; fi
  fi
fi

# ⚠️Same reader: the gate's own binary went stale the same way, and a gate
# built from last week's rules is worse than no gate -- it answers with
# confidence.
if [ -f "$CHECK_SRC" ] && command -v dart >/dev/null 2>&1; then
  if [ ! -f "$CHECK_EXE" ] || ! built_from "$CHECK_SRC" "$CHECK_EXE.srcs"; then
    stamp_of "$CHECK_SRC"
    if (cd "$REPO" && dart compile exe "$CHECK_SRC" -o "$CHECK_EXE") >/dev/null 2>&1
    then printf '%s' "$STAMP" > "$CHECK_EXE.srcs"
    else note "could not build $CHECK_EXE -- what was there goes on"; fi
  fi
fi

[ -z "$AWAY" ] || exit 0
[ -f "$EXE" ] || exit 0
case "$(listener)" in
  ours) exit 0 ;;
  # Another board's server, or another program: not this script's to end, and
  # a second server cannot have the port.
  other)
    note "port $PORT is held by something that is not $EXE -- left alone"
    exit 0 ;;
esac

# 🆕2026-10-07 — THE DOOR TO THE HOME NETWORK. 유저: 「서피스는 집에서만
# 쓸거야. 컴은 랜선 서피스들은 같은 모뎀?에서 흘러오는 와이파이」 (card
# the-board-is-one-server-for-both-machines, 답 「집 네트워크에서 보드
# 서버를 연다」). The server listens beyond this machine only together with a
# secret (tool/board_door.dart), and the secret is made HERE, once: 24 random
# bytes as 48 hex digits, in a dot-file beside the records — a flag of this
# machine, which no sync folder and no repository ever holds. ⛔Never print
# it: this script's output lands in hook logs and transcripts.
# ⚠️An exe from before the door ignores the two flags (it reads only the
# names it knows) and goes on listening on loopback, so this script and the
# code it launches may arrive in either order.
# ⚠️The firewall rule is the user's (`Anicel board`, TCP 4321, LocalSubnet —
# made by hand 2026-10-07; a session does not change security settings).
TOKEN="$MEM/.board-token"
if [ ! -s "$TOKEN" ]; then
  (umask 077; head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$TOKEN") \
    2>/dev/null
fi

# Start-Process, not `&`: the child has to outlive this shell.
# Each value carries its own quotes. `Start-Process -ArgumentList` joins the
# array with spaces and does NOT quote anything, so a path containing a space
# arrives at the exe as several arguments -- which is how `--gh` spent an
# evening receiving "C:/Program" and the board rendered its PR sections empty
# while returning a perfectly healthy 200.
launch() {
  powershell -NoProfile -Command "Start-Process -FilePath '$EXE' -ArgumentList \
'--records','\"$RECORDS\"','--gh','\"$GH\"','--git','\"$REPO\"','--port','$PORT','--open-to','lan','--token-file','\"$TOKEN\"' -WindowStyle Hidden" \
    >/dev/null 2>&1 || true
}

# Launch, then CONFIRM, then launch once more. The first attempt after a
# rebuild lost a race with the freshly written exe and failed silently -- the
# script reported success and no server was running. Each `listener` call
# costs a couple of hundred milliseconds, which doubles as the settle time.
up() {
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ "$(listener)" = "ours" ] && return 0
  done
  return 1
}

launch
up && exit 0
launch
up && exit 0

note "server did not come up on port $PORT"
exit 0
