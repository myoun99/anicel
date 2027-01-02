# THE MACHINE'S MEASUREMENT WINDOW, as the shell reads it — for
# tool/cargo_turn.sh and tool/lane.sh. tool/measure_window.dart opens and
# closes it and says what it is for; this reads the same file and says the
# same words (TWO READERS, NOT THREE — change both or neither).
# Sourced after tool/machine_folder.sh and tool/nap.sh: it sets
# MEASURE_WINDOW and starts nothing.
MEASURE_WINDOW="$MACHINE_FOLDER/test_queue/window"

# Whether the window is open, not yet past its deadline: until when
# ($WINDOW_UNTIL) and for whom ($WINDOW_WHO), and whether a land goes on
# through it ($WINDOW_BUT, kButTheGate). What waits asks it every round,
# so it starts no program (tool/nap.sh).
window_is_open() {
  WINDOW_UNTIL= WINDOW_WHO= WINDOW_BUT=
  { IFS=$'\t' read -r WINDOW_UNTIL WINDOW_WHO WINDOW_BUT <"$MEASURE_WINDOW"; } 2>/dev/null \
    || return 1
  case "$WINDOW_UNTIL" in '' | *[!0-9]*) return 1 ;; esac
  seconds_now
  [ "$NOW" -lt "$WINDOW_UNTIL" ]
}

# Whether the open window holds a land too.
window_holds_lands() { window_is_open && [ "$WINDOW_BUT" != but-the-gate ]; }

# What a run that waits for the open window says — asked once, as it starts
# to wait.
window_words() {
  window_is_open || return 1
  # GNU date reads `-d @seconds`; the Mac's reads `-r seconds`.
  echo "기다리는 중 — 측정 창($WINDOW_WHO · $(date -d "@$WINDOW_UNTIL" +%H:%M \
    2>/dev/null || date -r "$WINDOW_UNTIL" +%H:%M)까지)"
}
