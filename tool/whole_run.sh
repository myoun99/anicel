# A WHOLE RUN HAS A REASON — the engine's whole tests, started by hand from a
# lane, are refused until the one who asks writes why. Sourced by tool/
# lane.sh and tool/cargo_turn.sh; it takes MACHINE_FOLDER from
# tool/machine_folder.sh.
#
# ⚠️TWO PLACES, NOT THREE: tool/whole_run.dart asks the same of the app's
# tests, and says whose words this is and where the reasons are kept.

# whole_run_allowed <what>: 0 where it may start — ANICEL_WHOLE says why, or
# it is GitHub, or a land that holds the turn — and 2, having said so, where
# it may not.
whole_run_allowed() {
  [ "${GITHUB_ACTIONS:-}" != true ] || return 0
  [ -z "${LANE_LAND_TURN:-}" ] || return 0
  local why="${ANICEL_WHOLE:-}"
  # Not a word of nothing: the tower reads them by the day.
  if [ "${#why}" -ge 6 ]; then
    # Asked again by what this run starts, it is one run.
    [ "${WHOLE_RUN_KEPT:-}" = "$why" ] && return 0
    mkdir -p "$MACHINE_FOLDER" 2>/dev/null
    printf '%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "$PWD" "$1" \
      "$why" >>"$MACHINE_FOLDER/whole_runs.tsv" 2>/dev/null
    export WHOLE_RUN_KEPT="$why"
    return 0
  fi
  echo "통째로 도는 실행입니다($1) — 레인에서는 시작하지 않습니다. 엔진 시험" \
    "전부는 착지가 한 번 돕니다. 레인은 바꾼" \
    "크레이트의 제 시험만 부르세요: bash tool/cargo_turn.sh test -p <크레이트>" \
    "<시험 이름>. 까닭이 있으면 적고 부릅니다: ANICEL_WHOLE=\"<까닭>\"" >&2
  return 2
}
