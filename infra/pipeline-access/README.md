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

Create a dedicated Entra app registration (or reuse an existing deployment identity) for this workflow, and:

1. Add a federated credential for GitHub environment `pipeline-access` in `thepercival/azure-cdk-infra`.
2. Create the GitHub environment `pipeline-access`, restrict it to the `main` branch, add a required reviewer, and
   set `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` as environment secrets.
3. Grant the identity, at subscription scope, `Contributor` (creates resource groups and identities) and
   `Role Based Access Control Administrator` limited to the roles this template may assign:

```bash
az role assignment create \
  --assignee <MANAGEMENT_CLIENT_ID> \
  --role "Role Based Access Control Administrator" \
  --scope /subscriptions/<SUBSCRIPTION_ID> \
  --condition "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {b24988ac-6180-42a0-ab88-20f7382dd24c, acdd72a7-3385-48ef-bd42-f606fba81ae7, 7f951dda-4ed3-4680-a7ca-43fe172d538d, 8311e382-0749-4cb8-b61a-304f252e45ec, f58310d9-a9f6-439a-9e8d-f62e7b41a168})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {b24988ac-6180-42a0-ab88-20f7382dd24c, acdd72a7-3385-48ef-bd42-f606fba81ae7, 7f951dda-4ed3-4680-a7ca-43fe172d538d, 8311e382-0749-4cb8-b61a-304f252e45ec, f58310d9-a9f6-439a-9e8d-f62e7b41a168}))" \
  --condition-version "2.0"
```

When you add a role to `roleDefinitionIds`, add its ID to this condition as well. The
`f58310d9-…` entry (Role Based Access Control Administrator) is needed for `secretRoleAdministrators` below.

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

This workflow can hand out Azure access, so treat it as the most sensitive pipeline in this repository: the
reviewer rule on the `pipeline-access` environment and the branch restriction on `main` are what keeps it safe.
The repository is public; the job summary therefore only shows client IDs, never secrets.
