#!/usr/bin/env bash
# Start the App workflow, wait for it, and show what the App did.
#   ./run.sh open-pr
#   ./run.sh push-commit 1
set -euo pipefail
gh workflow run app.yml -f action="${1:?give an action}" -f arg="${2:-}"
sleep 5 # GitHub needs a moment before the run is listed
id=$(gh run list --workflow app.yml --limit 1 --json databaseId --jq '.[0].databaseId')
echo "Run $id, waiting..."
status=0
gh run watch "$id" --exit-status >/dev/null 2>&1 || status=$?
gh run view "$id" --log | cut -f3- | cut -d' ' -f2- | grep -E '^>> |gh: |HTTP [0-9]{3}' | sed 's/^>> //' || true
[ "$status" = 0 ] && echo "OK" || echo "FAILED, see: gh run view $id --log-failed"
