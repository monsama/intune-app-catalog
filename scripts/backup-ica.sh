#!/bin/bash
# Renamed to backup.sh (2.80.78 - the same name as the other apps). Kept for a while so the old command still works.
echo "[INFO]  backup-ica.sh is now backup.sh - next time: sudo ./scripts/backup.sh" >&2
exec "$(dirname "$0")/backup.sh" "$@"
