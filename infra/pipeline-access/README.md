# Pipeline access for other repositories

`main.bicepparam` is the single list of apps whose GitHub Actions workflows may deploy to Azure. The
`deploy-pipeline-access.yml` workflow turns it into:

- one **user-assigned managed identity** per app and environment, in `rg-identity` (`id-<app>-<env>`);
- one **federated credential** per identity (GitHub OIDC), limited to the subject
  `repo:<owner>/<repo>:environment:<env>`;
- **role assignments** for the identity on the resource group(s) listed for that environment.
  The resource group is created when it does not exist.

Nothing is stored in the app repositories except the client ID. No secrets or Graph permissions are involved.

## Add an app

Add an entry to `apps` in `main.bicepparam` and merge to `main`:

```bicep
{
  name: 'my-app'
  githubRepository: 'thepercival/my-app'
  environments: [
    { name: 'dev', resourceGroup: 'rg-my-app-dev', roles: ['Contributor'] }
    { name: 'prd', resourceGroup: 'rg-my-app-prd', roles: ['Contributor'], githubEnvironment: 'production' }
  ]
}
```

`githubEnvironment` is optional and defaults to the environment name. Allowed `roles` are the keys of
`roleDefinitionIds` in `main.bicep`.

After the workflow has run, its job summary lists the client ID per identity. In the app repository's
GitHub environment set `AZURE_CLIENT_ID` (plus `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID`) and sign in with
`azure/login`. The app workflow must use `environment: <env>` and `permissions: id-token: write`.

Removing an entry does **not** delete identities or role assignments (incremental deployment). Remove those
explicitly with `az identity delete` and `az role assignment delete`.

## One-time bootstrap

The bootstrap gives the workflow its own **management identity**. This is separate from the app pipeline identities
the template creates. GitHub authenticates the management identity using OIDC; no client secret is needed.

1. **Identity:** Create a dedicated Entra app registration and service principal. Add a federated credential with
   issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange`, and subject
   `repo:thepercival/azure-cdk-infra:environment:pipeline-access`.
2. **GitHub:** Create the `pipeline-access` environment in this repository. Restrict deployments to branch `main`,
   require a reviewer, and set these environment secrets:

   | Secret | Value |
   | --- | --- |
   | `AZURE_CLIENT_ID` | Application (client) ID of the management app, **not** its object ID |
   | `AZURE_TENANT_ID` | Tenant containing the management app |
   | `AZURE_SUBSCRIPTION_ID` | Subscription where the resource groups and assignments are managed |

   Reviewers approve the deployment **before** the what-if runs. What-if is followed immediately by deployment;
   there is no second approval between them. To require an independent review, configure another reviewer and
   prevent self-review; a single reviewer who starts the run can otherwise approve it themselves.
3. **Azure permissions:** Decide whether the subscription-wide access described below is acceptable before
   granting either role. Use an account authorized to create role assignments at subscription scope.

### Step 3: understand the management identity's Azure permissions

The current template deploys at **subscription scope**, creates `rg-identity` and the app resource groups if
needed, creates managed identities and GitHub federated credentials in `rg-identity`, and assigns roles on app
resource groups and individual Key Vault secrets. Consequently the current bootstrap uses:

| Role | Scope | Why | What else it permits |
| --- | --- | --- | --- |
| Contributor | Entire subscription | Deploy resource groups, identities and federated credentials. | Manage other resources throughout the subscription too; it is not limited to the manifest. Contributor alone cannot assign Azure RBAC roles. |
| Role Based Access Control Administrator | Entire subscription | Assign the app and secret-scoped roles. | Manage role assignments across the subscription, subject to the condition below. |

> **Security warning:** This is a highly privileged identity, not a least-privilege design. The example condition
> restricts the *role IDs* it can assign or remove, but does not restrict the target principal, target scope, or
> condition on a new assignment. Because `Role Based Access Control Administrator` is itself allowed, the
> management identity can grant that role without a condition at subscription scope, including to itself. It can
> then grant further roles and escalate privileges. Subscription-wide Contributor also permits changes outside the
> resources in this repository. A protected GitHub environment reduces exposure but does not remove these Azure
> privileges. Do not execute the example until you have explicitly accepted this risk or redesigned the delegation.

For comparison, a tighter design would pre-create resource groups and use scoped permissions, and separate the
privileged secret-role delegation into a separately controlled bootstrap or management identity. Such a redesign
requires changes to this template and workflow; it is **not** implemented here.

#### Role IDs and condition

The example below allows these roles when the management identity creates or deletes role assignments:

| Role | Role definition ID | Used for |
| --- | --- | --- |
| Contributor | `b24988ac-6180-42a0-ab88-20f7382dd24c` | App pipeline deployment in an app resource group |
| Reader | `acdd72a7-3385-48ef-bd42-f606fba81ae7` | Optional read access configured in the manifest |
| AcrPull | `7f951dda-4ed3-4680-a7ca-43fe172d538d` | Optional container registry pull access |
| AcrPush | `8311e382-0749-4cb8-b61a-304f252e45ec` | Optional container registry push access |
| Role Based Access Control Administrator | `f58310d9-a9f6-439a-9e8d-f62e7b41a168` | Delegation on the listed Key Vault secrets |

The condition checks `@Request` for the role being **created** and `@Resource` for the existing role being
**deleted**. Each `ActionMatches` clause lets other actions pass that part of the condition; the two clauses are
combined with `AND`. The condition applies to this role assignment, not to other permissions the identity may have.
Adding a role to the template's `roleDefinitionIds` also requires updating the allowed IDs here. The Key Vault
Secrets User role is assigned by the app pipeline under its own secret-scoped delegation, not by this management
condition.

#### Example commands — only after accepting the risk

Use the **service principal object ID**, not the app registration's object ID or client ID. Replace both values
below; check the selected subscription and principal before running either assignment command. These examples do
not update existing assignments or remove broader permissions already present.

```bash
SUBSCRIPTION_ID='<SUBSCRIPTION_ID>'
MANAGEMENT_CLIENT_ID='<MANAGEMENT_CLIENT_ID>'
MANAGEMENT_PRINCIPAL_ID="$(az ad sp show --id "$MANAGEMENT_CLIENT_ID" --query id --output tsv)"

az account show --subscription "$SUBSCRIPTION_ID" --query '{name:name,id:id,tenantId:tenantId}' --output table
az ad sp show --id "$MANAGEMENT_CLIENT_ID" --query '{name:displayName,clientId:appId,objectId:id}' --output json
```

Grant Contributor, then grant the conditional RBAC administrator role:

```bash
az role assignment create \
  --assignee-object-id "$MANAGEMENT_PRINCIPAL_ID" \
  --assignee-principal-type ServicePrincipal \
  --role Contributor \
  --scope "/subscriptions/$SUBSCRIPTION_ID"

az role assignment create \
  --assignee-object-id "$MANAGEMENT_PRINCIPAL_ID" \
  --assignee-principal-type ServicePrincipal \
  --role "Role Based Access Control Administrator" \
  --scope "/subscriptions/$SUBSCRIPTION_ID" \
  --condition "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {b24988ac-6180-42a0-ab88-20f7382dd24c, acdd72a7-3385-48ef-bd42-f606fba81ae7, 7f951dda-4ed3-4680-a7ca-43fe172d538d, 8311e382-0749-4cb8-b61a-304f252e45ec, f58310d9-a9f6-439a-9e8d-f62e7b41a168})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {b24988ac-6180-42a0-ab88-20f7382dd24c, acdd72a7-3385-48ef-bd42-f606fba81ae7, 7f951dda-4ed3-4680-a7ca-43fe172d538d, 8311e382-0749-4cb8-b61a-304f252e45ec, f58310d9-a9f6-439a-9e8d-f62e7b41a168}))" \
  --condition-version "2.0"
```

Verify the actual roles, scopes and condition, including any existing broader assignments:

```bash
az role assignment list \
  --assignee-object-id "$MANAGEMENT_PRINCIPAL_ID" \
  --all \
  --query '[].{role:roleDefinitionName,scope:scope,condition:condition}' \
  --output json
```

Azure RBAC changes can take time to propagate. After setup, merging changes under `infra/pipeline-access/` to
`main` triggers validation and deployment. The workflow can also be started from GitHub Actions or with
`gh workflow run deploy-pipeline-access.yml --ref main`. A pull request only validates; it does not deploy.

## Per-secret Key Vault access

`secretRoleAdministrators` in `main.bicepparam` gives a principal the **Role Based Access Control Administrator** role on
individual Key Vault secrets (`<vault>/secrets/<name>`), not on the vault. The assignment carries an ABAC condition:
the principal can only create or delete assignments of **Key Vault Secrets User**, and only on those secrets. A
pipeline can therefore grant an app read access to exactly its own secrets and cannot hand out other roles through
this assignment. It can also grant itself Key Vault Secrets User and thereby read those secrets.

- The principal is given by object ID. Use the object ID of the identity that runs the app's pipeline.
- The secrets must exist before deployment; a role assignment cannot target a missing secret. The vault must use
  RBAC authorization (`kv-cdk-v3-*` does).
- Adding a secret name to the list is the only step needed to let that pipeline grant access to it.

For an identity created by this template, put `secretRoleAdministrators` inside the app's environment entry
instead. The role assignment uses that identity's principal ID automatically; no object ID needs to be supplied.
The fctoernooi dev entry demonstrates this for `fctoernooi-dev-db-password`. The existing HomeLogistics entry
instead targets its separately specified principal; it does not automatically grant the new managed identity access.

This workflow can hand out Azure access, so treat it as the most sensitive pipeline in this repository. Protect
both `main` and the `pipeline-access` environment, and periodically review the identity's actual Azure roles.
The repository is public; the job summary therefore only shows client IDs, never secrets.
