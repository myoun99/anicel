#!/bin/bash
# Whether the probe's report (lib/main.dart) says the window showed a
# picture put up beneath it — the GPU engine's CI asks it of the Mac
# (.github/workflows/gpu-engine.yml), whose screen nobody here sees.
#
#   bash report_beneath.sh <report.txt>
#
# exit 0: seen. exit 1: wrong, or the probe never came to it. exit 2: not
# measured — the runner hands an app nothing of its own window, and nothing
# is known of the picture. ⛔Red too: a green would be read as seen.

report="$1"
said="$(grep -a '^beneath: ' "$report" 2>/dev/null | tail -n 1)"
case "$said" in
  'beneath: SEEN')
    echo "$said"
    ;;
  'beneath: NOT MEASURED'*)
    echo "::error title=NOT MEASURED::$said"
    exit 2
    ;;
  *)
    echo "::error title=WRONG::${said:-the report says nothing of it}"
    exit 1
    ;;
esac
