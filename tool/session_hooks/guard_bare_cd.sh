#!/usr/bin/env bash
# ↩️guard_commands.sh is this now. The name stays for the machines, and the
# sessions, whose settings still call it (관제 2027-01-01): with the file
# gone they would run with no guard at all, and a line of error for each
# command. It goes once every machine has been installed anew —
# session_letters.sh says of one that has not.
. "${BASH_SOURCE[0]%/*}/guard_commands.sh"
