#!/usr/bin/env bash
# Predict every resource of each environment, without an Azure account.
#   snapshot.sh validate    fail if the committed snapshots are out of date (default)
#   snapshot.sh overwrite   update them after an intended change
set -euo pipefail
cd "$(dirname "$0")/.."

# Example values, so that snapshots never contain real identifiers.
export AKS_ADMIN_GROUP_ID=00000000-0000-0000-0000-000000000000
export ALERT_EMAIL=platform-team@example.com
export API_ALLOWED_RANGES=203.0.113.0/24

for environment in dev prod; do
  bicep snapshot "environments/$environment.bicepparam" \
    --mode "${1:-validate}" \
    --subscription-id 11111111-1111-1111-1111-111111111111 \
    --tenant-id 22222222-2222-2222-2222-222222222222 \
    --location canadacentral
done
