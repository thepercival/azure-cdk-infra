#!/usr/bin/env bash
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -f "$tmp/az" "$tmp/manifest.json" "$tmp/log" "$tmp/out"; rmdir "$tmp"' EXIT

cat > "$tmp/az" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$1 $2" == "account show" ]]; then
  echo "$AZURE_SUBSCRIPTION_ID"
elif [[ "$1 $2 $3" == "role assignment list" ]]; then
  echo "${AZ_MOCK_EXISTING:-[]}"
elif [[ "$1 $2 $3" == "role assignment create" ]]; then
  printf '%s\n' "$*" >> "$AZ_MOCK_LOG"
else
  echo "Unexpected az invocation: $*" >&2
  exit 1
fi
EOF
chmod +x "$tmp/az"
export PATH="$tmp:$PATH"
export AZURE_SUBSCRIPTION_ID='11111111-1111-1111-1111-111111111111'
export AZ_MOCK_LOG="$tmp/log"
export PIPELINE_ACCESS_MANIFEST="$tmp/manifest.json"

jq '{assignments: [.assignments[0], .assignments[2]]}' infra/pipeline-access/assignments.json > "$tmp/manifest.json"
bash infra/pipeline-access/manage.sh validate > /dev/null
bash infra/pipeline-access/manage.sh plan > "$tmp/out"
[[ ! -e "$tmp/log" ]]
[[ "$(grep -c '^Create:' "$tmp/out")" == 2 ]]

bash infra/pipeline-access/manage.sh apply > "$tmp/out"
[[ "$(wc -l < "$tmp/log")" == 2 ]]
grep -q -- '--condition-version 2.0' "$tmp/log"
grep -q -- '/secrets/home-logistics-dev-auth-signing-secret' "$tmp/log"

jq '.assignments[1].secret = "../bad"' "$tmp/manifest.json" > "$tmp/out"
mv "$tmp/out" "$tmp/manifest.json"
if bash infra/pipeline-access/manage.sh validate > /dev/null 2>&1; then
  echo "Invalid secret name was accepted." >&2
  exit 1
fi

jq '{assignments: [.assignments[2]]}' infra/pipeline-access/assignments.json > "$tmp/manifest.json"
scope="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/rg-core-dev/providers/Microsoft.KeyVault/vaults/kv-cdk-v3-dev/secrets/home-logistics-dev-auth-signing-secret"
export AZ_MOCK_EXISTING="[{\"scope\":\"$scope\",\"principalId\":\"202b8fef-3cae-4cd4-806c-9bd082e1a4de\",\"roleDefinitionId\":\"/subscriptions/$AZURE_SUBSCRIPTION_ID/providers/Microsoft.Authorization/roleDefinitions/f58310d9-a9f6-439a-9e8d-f62e7b41a168\",\"condition\":null,\"conditionVersion\":null}]"
if bash infra/pipeline-access/manage.sh plan > /dev/null 2>&1; then
  echo "An unconditioned existing assignment was accepted." >&2
  exit 1
fi

jq '{assignments: [.assignments[0]]}' infra/pipeline-access/assignments.json > "$tmp/manifest.json"
scope="/subscriptions/$AZURE_SUBSCRIPTION_ID/resourceGroups/rg-home-logistics-dev"
export AZ_MOCK_EXISTING="[{\"scope\":\"$scope\",\"principalId\":\"202b8fef-3cae-4cd4-806c-9bd082e1a4de\",\"roleDefinitionId\":\"/subscriptions/$AZURE_SUBSCRIPTION_ID/providers/Microsoft.Authorization/roleDefinitions/b24988ac-6180-42a0-ab88-20f7382dd24c\",\"condition\":null,\"conditionVersion\":null}]"
bash infra/pipeline-access/manage.sh apply > "$tmp/out"
grep -q '^Unchanged:' "$tmp/out"
[[ "$(wc -l < "$tmp/log")" == 2 ]]
echo "Pipeline access tests passed."
