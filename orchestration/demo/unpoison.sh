#!/usr/bin/env bash
# Deletes the poisoned dataset created by poison.sh. Refuses to touch anything else.
set -euo pipefail
PROJECT="${PROJECT:-data-engineering-i2}"
bq --project_id="$PROJECT" rm -r -f -d "${PROJECT}:poison_cp"
echo "poison_cp deleted."
