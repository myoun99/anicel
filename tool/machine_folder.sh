# The machine's own folder for what the tools keep — per account, never
# synced: Windows' local app data, else the cache folder. It is
# `machineCacheFolder` of tool/test_seconds.dart, spelt for the shell, and
# the one shell spelling: tool/run.sh builds its exes under it and
# tool/lane.sh keeps its crate greens there (2026-11-14 — a third copy was
# about to be written).
# Sourced: it sets MACHINE_FOLDER and starts nothing, for run.sh pays for
# every step on every call.
if [ -n "${LOCALAPPDATA:-}" ]; then
  MACHINE_FOLDER="${LOCALAPPDATA//\\//}/anicel"
else
  MACHINE_FOLDER="${XDG_CACHE_HOME:-$HOME/.cache}/anicel"
fi

# The folder this machine's landings have for themselves (tool/cargo_turn.sh,
# THE LANDING HAS ITS OWN PLACE), as `landing_place` in the folder above
# names it on its one line — or nothing, where it names none. ⚖️A file of the
# machine's and no default: it takes some 20 GB, and which drive has them is
# the machine's to say.
landing_place() {
  local at=
  { IFS= read -r at <"$MACHINE_FOLDER/landing_place"; } 2>/dev/null
  printf '%s' "${at%$'\r'}"
}
