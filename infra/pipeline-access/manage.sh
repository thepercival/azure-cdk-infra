#!/usr/bin/env bash
set -euo pipefail

manifest="${PIPELINE_ACCESS_MANIFEST:-infra/pipeline-access/assignments.json}"
mode="${1:-}"

if [[ "$mode" != validate && "$mode" != plan && "$mode" != apply ]]; then
  echo "Usage: $0 validate|plan|apply" >&2
  exit 1
fi

jq -e '
  def guid: type == "string" and test("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$");
  def name: type == "string" and test("^[a-zA-Z0-9][a-zA-Z0-9._-]{0,89}$");
  (.assignments | type == "array" and length > 0) and
  all(.assignments[];
    (.name | name) and (.principalId | guid) and (.resourceGroup | name) and
    (if .role == "Contributor" then
       (has("vault") | not) and (has("secret") | not)
     elif .role == "SecretRoleAdministrator" then
       (.vault | name) and (.secret | type == "string" and test("^[a-zA-Z0-9-]{1,127}$"))
     else false end)) and
  ([.assignments[].name] | length == (unique | length)) and
  ([.assignments[] | [(.principalId | ascii_downcase), (.resourceGroup | ascii_downcase), (.vault // "" | ascii_downcase), (.secret // "" | ascii_downcase), .role] | join("|")] | length == (unique | length))
' "$manifest" > /dev/null || { echo "Invalid pipeline access manifest: $manifest" >&2; exit 1; }

if [[ "$mode" == validate ]]; then
  echo "Manifest valid."
  exit 0
fi

subscription="${AZURE_SUBSCRIPTION_ID:?AZURE_SUBSCRIPTION_ID is required}"
if [[ ! "$subscription" =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$ ]]; then
  echo "Invalid subscription ID." >&2
  exit 1
fi
active_subscription="$(az account show --query id -o tsv)"
if [[ "${active_subscription,,}" != "${subscription,,}" ]]; then
  echo "Active Azure subscription does not match AZURE_SUBSCRIPTION_ID." >&2
  exit 1
fi

contributor='b24988ac-6180-42a0-ab88-20f7382dd24c'
rbac_admin='f58310d9-a9f6-439a-9e8d-f62e7b41a168'
secrets_user='4633458b-17de-408f-b874-0de8f8db9e5b'
condition="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$secrets_user})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$secrets_user}))"

while IFS= read -r entry; do
  name="$(jq -r '.name' <<< "$entry")"
  principal="$(jq -r '.principalId' <<< "$entry")"
  group="$(jq -r '.resourceGroup' <<< "$entry")"
  role="$(jq -r '.role' <<< "$entry")"
  scope="/subscriptions/$subscription/resourceGroups/$group"
  expected_condition=''
  role_id="$contributor"
  if [[ "$role" == SecretRoleAdministrator ]]; then
    vault="$(jq -r '.vault' <<< "$entry")"
    secret="$(jq -r '.secret' <<< "$entry")"
    scope+="/providers/Microsoft.KeyVault/vaults/$vault/secrets/$secret"
    role_id="$rbac_admin"
    expected_condition="$condition"
  fi

  existing="$(az role assignment list --scope "$scope" --assignee-object-id "$principal" -o json)"
  matches="$(jq --arg scope "$scope" --arg role "$role_id" --arg principal "$principal" \
    '[.[] | select((.scope | ascii_downcase) == ($scope | ascii_downcase) and
      (.principalId | ascii_downcase) == ($principal | ascii_downcase) and
      (.roleDefinitionId | ascii_downcase | endswith("/" + ($role | ascii_downcase))))]' <<< "$existing")"
  count="$(jq 'length' <<< "$matches")"
  if [[ "$count" != 0 ]]; then
    if ! jq -e --arg condition "$expected_condition" \
      'length == 1 and (.[0].condition // "") == $condition and
       (if $condition == "" then (.[0].conditionVersion == null)
        else (.[0].conditionVersion == "2.0") end)' <<< "$matches" > /dev/null; then
      echo "Conflicting existing assignment for $name at $scope; resolve it explicitly." >&2
      exit 1
    fi
    echo "Unchanged: $name ($scope)"
    continue
  fi
  echo "Create: $name ($scope)"
  if [[ "$mode" == apply ]]; then
    args=(--assignee-object-id "$principal" --assignee-principal-type ServicePrincipal
      --role "$role_id" --scope "$scope" --output none)
    if [[ -n "$expected_condition" ]]; then
      args+=(--condition "$expected_condition" --condition-version 2.0)
    fi
    az role assignment create "${args[@]}"
  fi
done < <(jq -c '.assignments[]' "$manifest")
