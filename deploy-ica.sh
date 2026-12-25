#!/bin/bash
# Renamed to deploy.sh (2.80.78 - the same name as the other apps). Kept for a while so the old command still works.
echo "[INFO]  deploy-ica.sh is now deploy.sh - next time: sudo ./deploy.sh" >&2
exec "$(dirname "$0")/deploy.sh" "$@"
