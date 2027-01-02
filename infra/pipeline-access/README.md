# Pipeline access

The manifest [`assignments.json`](assignments.json) lists Azure role assignments for **existing** app pipeline
service principals. This workflow does not create resource groups, identities or GitHub OIDC credentials.
It manages only the listed assignments; removing an entry does not delete any Azure assignment.

| Principal | Scope | Role |
|---|---|---|
| HomeLogistics dev (`202b8fef-3cae-4cd4-806c-9bd082e1a4de`) | `rg-home-logistics-dev` | Contributor |
| Fctoernooi dev (`0ac78a46-0064-4e0e-ae0c-bd9a7839fee1`) | `rg-fctoernooi-dev` | Contributor |
| HomeLogistics dev | Three named secrets in `kv-cdk-v3-dev` | Conditional Role Based Access Control Administrator |
| Fctoernooi dev | `fctoernooi-dev-db-password` in `kv-cdk-v3-dev` | Conditional Role Based Access Control Administrator |

The secret role assignments permit their recipient to assign or remove **Key Vault Secrets User** on that
individual secret. The recipient can assign that role to itself, and thereby read the secret. The secrets and
resource groups must already exist. The manifest uses **service principal object IDs**, not client IDs or
application object IDs.

## Migration: do not merge access changes yet

The Fctoernooi principal is currently shared with `azure-cdk-infra` and `fctoernooi-llm` and has existing broad
Azure permissions. Its federated credentials do not yet include `azure-cdk-fctoernooi`. Before merging a pull
request that changes this directory or the workflow (which triggers deployment), complete these steps:

1. Complete and test the core pipeline migration to `github-infra-dev`, including its required scoped permissions
   and GitHub `dev` environment secrets. The old core workflow currently also needs role assignment permissions.
2. Move the Fctoernooi pipeline to its intended identity and OIDC credential. Remove old shared OIDC credentials
   only after their dependent workflows have been migrated and verified.
3. Review and remove the old excessive assignments **after** replacement access works. Inventory inherited and
   resource-level permissions as well; this manifest does not revoke them.
4. Bootstrap the dedicated `github-pipeline-access-dev` management identity as described below, then review the
   manifest and existing assignments.

The three removed HomeLogistics secret assignments will not be restored until this workflow successfully runs.
Until then, dependent deployment steps may fail.

## Management identity bootstrap

The GitHub environment `pipeline-access` uses the existing `github-pipeline-access-dev` application and its
GitHub OIDC credential. Restrict that environment to `main` and require review. Pull requests validate the manifest
and tests. When a pull request changing this directory or the workflow is merged into `main`, the workflow validates
and deploys. Closing without merging does not deploy. Environment approval happens **before** the preview; the
workflow applies immediately after preview without another approval.

A trusted administrator must give the management identity (`c04325f6-bb70-41a1-a629-d682f5bcf19f`) a
**Role Based Access Control Administrator** assignment at each specific target scope. Constrain **both** the role
and target principal for create and delete operations. For an app resource group permit only Contributor for that
app's service principal; for a secret permit only Role Based Access Control Administrator for that app's service
principal. No subscription-wide Contributor or role-definition write permission is needed by this workflow.

**Risk:** on each bootstrapped secret the manager can give the specified app principal an *unconditioned*
Role Based Access Control Administrator assignment. The app could then grant other permissions on that secret.
The requested workflow creates a more restrictive condition, but Azure's bootstrap condition cannot enforce
the condition on a new assignment. Restrict the manager's OIDC trust and GitHub environment; review all other
assignments for inherited or broader access. Do not bootstrap a still-shared principal without accepting that all
its trusted workflows can use its permissions.

For each assignment in the manifest, a trusted administrator can use this example, replacing **all** placeholders.
Use Contributor's role ID `b24988ac-6180-42a0-ab88-20f7382dd24c` for a resource-group assignment, or
`f58310d9-a9f6-439a-9e8d-f62e7b41a168` for a secret administrator assignment:

```bash
MANAGER_OBJECT_ID='c04325f6-bb70-41a1-a629-d682f5bcf19f'
TARGET_OBJECT_ID='<APP_SERVICE_PRINCIPAL_OBJECT_ID>'
SCOPE='<EXACT_RESOURCE_GROUP_OR_SECRET_RESOURCE_ID>'
ALLOWED_ROLE_ID='<ROLE_DEFINITION_GUID>'
CONDITION="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$ALLOWED_ROLE_ID} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$TARGET_OBJECT_ID})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$ALLOWED_ROLE_ID} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalId] ForAnyOfAnyValues:GuidEquals {$TARGET_OBJECT_ID}))"

az role assignment create \
  --assignee-object-id "$MANAGER_OBJECT_ID" \
  --assignee-principal-type ServicePrincipal \
  --role "Role Based Access Control Administrator" \
  --scope "$SCOPE" \
  --condition "$CONDITION" \
  --condition-version 2.0
```

For example, the HomeLogistics signing secret scope is:
`/subscriptions/<SUBSCRIPTION_ID>/resourceGroups/rg-core-dev/providers/Microsoft.KeyVault/vaults/kv-cdk-v3-dev/secrets/home-logistics-dev-auth-signing-secret`.
Repeat for each scope and principal; inspect the resulting assignments and conditions. Bootstrap does not itself
assign permissions to the app pipelines. When adding a new app, secret, role or principal, an administrator must
first review and update the manager's scoped delegation.

## Running and reviewing

After migration and bootstrap, merge a pull request changing the manifest or workflow into `main`. The job logs
show a preview of assignment changes; it then applies them. The script checks the active subscription and exact
scope, principal, role and condition. There is no manual trigger.
It leaves matching assignments intact, creates missing assignments, and fails on a conflicting existing
assignment rather than weakening it. A failure during apply can leave earlier assignments in place; correct the
error and rerun. Role assignments outside the manifest are neither checked nor removed. Check effective inherited
permissions separately.

To validate locally without Azure access:

```bash
bash infra/pipeline-access/manage.sh validate
bash infra/pipeline-access/test-manage.sh
```
