# Whether a QA run may take this machine's foreground and its pointer:
# `drive.ps1 focus`, every command of kbd.ps1, and a launched app left to
# hold the foreground (without it, `drive.ps1 launch` has a watcher kill the
# app that does).
# 🗣️유저 10-31 「컴퓨터 건들거니까 마우스나 키보드 뺏지말아줘」 · card
# a-measured-app-on-the-main-pc-takes-the-users-focus (관제 2026-12-02): no,
# unless the machine says nobody uses it — a file `qa_may_take_focus` in the
# machine's folder (%LOCALAPPDATA%\anicel, tool/machine_cache.dart).
# ⛔Never made on the main PC: the user works there. Any other machine waits
# for the user's word (card …-Q1), never a session's guess.
# 🧭Off unless made (my call): a machine that forgot to say loses a QA
# step; one that said so wrongly loses the person's keys.
function Test-MayTakeFocus {
  Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'anicel\qa_may_take_focus')
}

function Get-FocusRefusal {
  'this machine does not let QA take its foreground or its pointer (tool/qa/may_take_focus.ps1). ' +
  "Drive the app with drive.ps1 act (PostMessage), or put input in the app. Whether a machine is nobody's is the user's call " +
  "(card a-measured-app-on-the-main-pc-takes-the-users-focus-Q1); on their word, create $(Join-Path $env:LOCALAPPDATA 'anicel\qa_may_take_focus')."
}
