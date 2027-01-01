# Setup Instructions

## Bicep Build Output

Always include the `--outfile` parameter when running `az bicep build`. Write all generated ARM templates under `infra/arm-output/`, preserving the source-relative path:

```bash
mkdir -p infra/arm-output/acr-modules
az bicep build --file infra/main.bicep --outfile infra/arm-output/main.json
az bicep build --file infra/acr-modules/key-vault.bicep --outfile infra/arm-output/acr-modules/key-vault.json
```

## GitHub Settings Steps

### 1. Create Environments

Go to **Settings → Environments** and create three environments:

- `dev`
- `acc`
- `prd`

For `prd`, add a **Required reviewer** protection rule to enforce manual approval before production deployments.

---

### 2. Add Secrets to Each Environment

For each environment, go to **Settings → Environments → {env} → Environment secrets** and add:

| Secret | Description |
|---|---|
| `AZURE_CLIENT_ID` | Application (client) ID of the CI/CD App Registration for this environment |
| `AZURE_ENT_APP_OBJECT_ID` | Object ID of the CI/CD Enterprise Application (service principal); used for Azure RBAC assignments |
| `AZURE_TENANT_ID` | Your Azure Tenant ID |
| `AZURE_SUBSCRIPTION_ID` | Target Azure Subscription ID |
| `ENTRA_ADMINPRINCIPAL_ID` | Object ID of the Entra user who receives administrator roles on deployed resources |
| `HOMELOGISTICS_DNS_DEPLOYMENT_PRINCIPAL_ID` | Object ID of the HomeLogistics DNS deployment service principal; set in the `dev` environment only |

> `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, and `AZURE_SUBSCRIPTION_ID` can differ per environment if you use separate subscriptions.

### HomeLogistics Key Vault deployment role

The custom role in `infra/role-definitions/key-vault-template-deployment.bicep` grants only `Microsoft.KeyVault/vaults/deploy/action` and is assignable only within `rg-core-dev`. The `dev` pipeline deploys its definition before assigning it on the vault.

Before the pipeline's first deployment, bootstrap the pipeline's permission to manage custom role definitions once. Use an account with `Microsoft.Authorization/roleDefinitions/write` and `Microsoft.Authorization/roleAssignments/write` at subscription scope:

```bash
az deployment sub create \
  --name bootstrap-core-role-definition-deployer \
  --location westeurope \
  --subscription <SUBSCRIPTION_ID> \
  --template-file infra/role-definitions/bootstrap-role-definition-deployer.bicep \
  --parameters pipelinePrincipalId=<INFRA_SERVICE_PRINCIPAL_OBJECT_ID>
```

This bootstrap grants `Microsoft.Authorization/roleDefinitions/write` at subscription scope: the pipeline can create or update other custom roles, not just the Key Vault role. Combined with role-assignment rights, this can enable privilege escalation; protect the workflow and its deployment identity accordingly.

The `dev` deployment assigns the Key Vault role to `HOMELOGISTICS_DNS_DEPLOYMENT_PRINCIPAL_ID` on `kv-cdk-v3-dev`; it is not assigned in `acc` or `prd`. If the pipeline's Role Based Access Control Administrator assignment has a role-ID condition, add the custom role's generated ID to its allow-list.

---

### 3. Create a CI/CD App Registration in Azure (OIDC / Workload Identity)

Create one App Registration per environment (or share one across dev/acc) for passwordless GitHub Actions authentication.

1. **Azure Portal → Microsoft Entra ID → App registrations → New registration**
2. Name it, e.g. `sp-azure-cdk-infra-dev`
3. After creation go to **Certificates & secrets → Federated credentials → Add credential**
4. Select **GitHub Actions deploying Azure resources**
5. Fill in:
   - Organization: `thepercival`
   - Repository: `azure-cdk-infra`
   - Entity type: **Environment**
   - GitHub environment name: `dev` (repeat for `acc` and `prd`)
6. Copy the **Application (client) ID** → set it as `AZURE_CLIENT_ID` in the matching GitHub environment secret
7. On the app registration's **Enterprise application**, copy the **Object ID** → set it as `AZURE_ENT_APP_OBJECT_ID` in the matching GitHub environment secret
8. In **Microsoft Entra ID → Users**, open the administrator and copy the **Object ID** → set it as `ENTRA_ADMINPRINCIPAL_ID` in the matching GitHub environment secret

---

### 4. Grant the CI/CD Principal Permissions in Azure

The CI/CD service principal needs **Contributor** on the resource group (or subscription) to create resources.

```bash
az role assignment create \
  --assignee <AZURE_CLIENT_ID> \
  --role Contributor \
  --scope /subscriptions/<SUBSCRIPTION_ID>/resourceGroups/rg-core-dev
```

> The resource group does not need to exist before running this — the workflow creates it automatically. Assign at subscription scope to cover all three resource groups at once.

---

### 5. Grant the CI/CD Principal Permission to Create Role Assignments

To allow the pipeline to automate role assignments via Bicep, the service principal also needs the **Role Based Access Control Administrator** role. This is separate from `Contributor` — `Contributor` alone cannot create role assignments.

```bash
az role assignment create \
  --assignee <AZURE_CLIENT_ID> \
  --role "Role Based Access Control Administrator" \
  --scope /subscriptions/<SUBSCRIPTION_ID>/resourceGroups/rg-core-dev
```

Repeat for `rg-core-acc` and `rg-core-prd`, or assign at subscription scope to cover all three at once:

```bash
az role assignment create \
  --assignee <AZURE_CLIENT_ID> \
  --role "Role Based Access Control Administrator" \
  --scope /subscriptions/<SUBSCRIPTION_ID>
```

> **Recommended:** add a condition to restrict which roles the principal is allowed to assign, preventing privilege escalation. Replace the GUIDs with the role definition IDs your Bicep actually assigns:
>
> ```bash
> az role assignment create \
>   --assignee <AZURE_CLIENT_ID> \
>   --role "Role Based Access Control Administrator" \
>   --scope /subscriptions/<SUBSCRIPTION_ID> \
>   --condition "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {<ROLE_DEFINITION_ID_1>, <ROLE_DEFINITION_ID_2>}))" \
>   --condition-version "2.0"
> ```


