#!/bin/bash
# Renamed to update.sh (2.80.77 - the same name as the other apps). Kept for a while so the old command still works.
echo "[INFO]  update-ica.sh is now update.sh - next time: sudo ./scripts/update.sh $*" >&2
exec "$(dirname "$0")/update.sh" "$@"
