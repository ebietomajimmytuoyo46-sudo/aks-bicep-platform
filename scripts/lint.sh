#!/usr/bin/env bash
# Any warning fails. Formatting is checked too.
set -euo pipefail
cd "$(dirname "$0")/.."

export AKS_ADMIN_GROUP_ID=x ALERT_EMAIL=x API_ALLOWED_RANGES=x
failed=0
for file in main.bicep modules/*.bicep; do
  output=$(bicep lint "$file" 2>&1) || failed=1
  if [ -n "$output" ]; then
    echo "$output"
    failed=1
  fi
done
for file in main.bicep modules/*.bicep environments/*.bicepparam; do
  if ! bicep format "$file" --stdout | diff -q - "$file" > /dev/null; then
    echo "$file is not formatted. Run: bicep format $file"
    failed=1
  fi
done
exit "$failed"
