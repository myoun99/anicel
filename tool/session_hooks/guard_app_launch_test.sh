#!/usr/bin/env bash
# Adversarial test for guard_app_launch.sh, run by hand:
#   bash tool/session_hooks/guard_app_launch_test.sh
# The payloads are what Claude Code hands a PreToolUse hook: the command as
# a JSON string (a Windows backslash doubled), the call's description after.
# The PowerShell tool hands the same shape.
G="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/guard_app_launch.sh"
pass=0; fail=0

t() { # name, command as JSON string text, expected(block|allow)
  out=$(printf '{"tool_input":{"command":"%s","description":"x"}}' "$2" | bash "$G")
  got=$([ -n "$out" ] && echo block || echo allow)
  if [ "$got" = "$3" ]; then pass=$((pass+1)); mark="ok  "
  else fail=$((fail+1)); mark="FAIL"; fi
  printf '%s  %-46s got=%-5s want=%s\n' "$mark" "$1" "$got" "$3"
}

# --- must BLOCK: the executable started, wherever a command starts ---
t "a lane's build, bash"        "./build/windows/x64/runner/Release/Anicel.exe" block
t "without .exe"                "./build/windows/x64/runner/Release/Anicel" block
t "a quoted path with a space"  "\\\"/g/My Drive/rel/Anicel.exe\\\" --x" block
t "a windows path"              "E:\\\\Park\\\\Release\\\\Anicel.exe" block
t "lower case"                  "/c/x/anicel.exe" block
t "past a variable in front"    "ANICEL_STAY_BEHIND=1 ./Anicel.exe" block
t "after a semicolon"           "cd /c/x; ./Anicel.exe" block
t "past timeout"                "timeout 30 ./build/windows/x64/runner/Release/Anicel.exe" block
t "in the background"           "./Anicel.exe & sleep 1" block
t "Start-Process -FilePath"     "Start-Process -FilePath 'C:\\\\x\\\\Anicel.exe' -PassThru" block
t "Start-Process, positional"   "Start-Process \$env:ANICEL_QA_EXE" block
t "saps"                        "saps c:/x/Anicel.exe" block
t "the call operator"           "& \$env:ANICEL_QA_EXE" block
t "the bash variable"           "\\\"\$ANICEL_QA_EXE\\\" &" block
t "the variable in braces"      "\${ANICEL_QA_EXE}" block
t "inside powershell -Command"  "powershell.exe -Command \\\"Start-Process 'e:/x/Anicel.exe'\\\"" block
t "inside bash -c"              "bash -c \\\"./build/Anicel.exe --x\\\"" block
t "inside cmd /c"               "cmd /c \\\"C:\\\\x\\\\Anicel.exe arg\\\"" block
t "cmd start"                   "cmd //c start '' 'c:/x/Anicel.exe'" block
t "Invoke-Item"                 "Invoke-Item c:/x/Anicel.exe" block
t "flutter run, no device"      "flutter run --profile" block
t "flutter run -d windows"      "flutter run -d windows --release" block
t "flutter run --device-id="    "flutter run --device-id=windows" block
t "flutter run -dwindows"       "flutter run -dwindows" block
t "flutter by its path"         "/c/flutter/bin/flutter run" block

# --- must ALLOW: the one way, and the executable named, not started ---
t "drive.ps1 launch"            "ANICEL_QA_EXE=c:/x/Anicel.exe powershell -NoProfile -File tool/qa/drive.ps1 launch" allow
t "set in PowerShell"           "\$env:ANICEL_QA_EXE = 'C:\\\\x\\\\Anicel.exe'; powershell -File tool/qa/drive.ps1 launch" allow
t "set with no spaces"          "\$env:ANICEL_QA_EXE='c:/x/Anicel.exe'" allow
t "set in bash, alone"          "ANICEL_QA_EXE=c:/x/Anicel.exe" allow
t "exported"                    "export ANICEL_QA_EXE=c:/x/Anicel.exe" allow
t "ls"                          "ls -la build/windows/x64/runner/Release/Anicel.exe" allow
t "cp"                          "cp e:/Park/Release/Anicel.exe /c/x/" allow
t "Stop-Process"                "Stop-Process -Name Anicel -Force" allow
t "Get-Process, by path"        "Get-Process | Where-Object Path -like '*Anicel.exe'" allow
t "signtool"                    "signtool sign /fd sha256 Anicel.exe" allow
t "flutter build"               "flutter build windows --release" allow
t "flutter run on an emulator"  "flutter run -d emulator-5554 --profile" allow
t "flutter test"                "flutter test test/x_test.dart" allow
t "no app at all"               "ls tool/qa" allow

# --- must ALLOW: PROSE ---
t "a quoted sentence"           "echo \\\"Start-Process Anicel.exe\\\"" allow
t "a commit message"            "git commit -m \\\"start Anicel.exe behind\\\"" allow
out=$(printf '{"tool_input":{"command":"ls","description":"x; ./Anicel.exe"}}' | bash "$G")
if [ -z "$out" ]; then pass=$((pass+1)); mark="ok  "; else fail=$((fail+1)); mark="FAIL"; fi
printf '%s  %-46s got=%-5s want=%s\n' "$mark" "the description is not read" "$([ -n "$out" ] && echo block || echo allow)" allow

echo
echo "== $pass passed, $fail failed"
exit "$fail"
