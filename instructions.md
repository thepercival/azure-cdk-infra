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
| `AZURE_TENANT_ID` | Your Azure Tenant ID |
| `AZURE_SUBSCRIPTION_ID` | Target Azure Subscription ID |
| `ENTRA_ADMINPRINCIPAL_ID` | Object ID of the Entra user who receives administrator roles on deployed resources |
| `HOMELOGISTICS_DNS_DEPLOYMENT_PRINCIPAL_ID` | Object ID of the HomeLogistics DNS deployment service principal; set in the `dev` environment only |

> `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, and `AZURE_SUBSCRIPTION_ID` can differ per environment if you use separate subscriptions.

### HomeLogistics Key Vault deployment role

The custom role in `infra/role-definitions/key-vault-template-deployment.bicep` grants only
`Microsoft.KeyVault/vaults/deploy/action` and is assignable only within `rg-core-dev`. A trusted administrator
creates or updates its definition separately; the core pipeline does not manage custom role definitions.

Before the pipeline's first deployment, deploy the definition using an administrator with the required
subscription deployment and `Microsoft.Authorization/roleDefinitions/write` permissions:

```bash
az deployment sub create \
  --name key-vault-template-deployment-role \
  --location westeurope \
  --subscription <SUBSCRIPTION_ID> \
  --template-file infra/role-definitions/key-vault-template-deployment.bicep
```

Repeat this administrator deployment when the role definition changes. Do not grant the pipeline the legacy
`Core Role Definition Deployer` role just to deploy this definition: that role grants subscription-wide custom
role definition writes. Removing the pipeline step does not automatically remove an existing assignment of that
legacy role; review it separately after migrating and testing the pipeline.

The `dev` deployment assigns the Key Vault role to `HOMELOGISTICS_DNS_DEPLOYMENT_PRINCIPAL_ID` on `kv-cdk-v3-dev`; it is not assigned in `acc` or `prd`. If the pipeline's Role Based Access Control Administrator assignment has a role-ID condition, add the custom role's generated ID to its allow-list.

#### Custom role inventory and updates

The following inventory describes the current custom roles in the subscription. Assignable scope says where a
role *can* be assigned; each actual role assignment has its own scope. The roles have no data actions or
exclusions. Always inspect the live definition and assignments before changing a role: an update affects **every**
identity holding it, not just one pipeline.

| Custom role | Actions | Assignable scope | Management |
|---|---|---|---|
| Key Vault Template Deployment | `Microsoft.KeyVault/vaults/deploy/action` | `rg-core-dev` | Defined in `infra/role-definitions/key-vault-template-deployment.bicep`; deploy separately with the administrator command above. |
| HomeLogistics Core Deployment Operator | `Microsoft.Resources/deployments/*`, `Microsoft.Resources/subscriptions/resourceGroups/read` | `rg-core-dev` | Currently an existing Azure role; no definition in this repository. Deployment operations include writes, not just reads. |
| Core Role Definition Deployer | `Microsoft.Authorization/roleDefinitions/read`, `Microsoft.Authorization/roleDefinitions/write` | Subscription | Legacy role defined in `infra/role-definitions/bootstrap-role-definition-deployer.bicep`. Its write permission covers custom role definitions throughout the subscription; do not grant it to the new pipeline identity. |

Inspect the live actions and actual assignments before editing:

```bash
az role definition list --custom-role-only true \
  --query '[].{name:roleName,permissions:permissions,assignableScopes:assignableScopes}' --output json
az role assignment list --all \
  --query "[?roleDefinitionName=='<CUSTOM_ROLE_NAME>'].{principalId:principalId,scope:scope}" --output json
```

For **Key Vault Template Deployment**, edit the Bicep definition, review it and run the administrator deployment
command above. That command creates or updates the role definition; it does not assign the role.

For a role without a Bicep definition here, the following commands generate an editable JSON definition from
Azure and apply it after review. Run them as an authorized administrator, not from the pipeline:

```bash
az role definition list --name "HomeLogistics Core Deployment Operator" \
  --query '[0].{Name:roleName,Id:name,IsCustom:`true`,Description:description,Actions:permissions[0].actions,NotActions:permissions[0].notActions,DataActions:permissions[0].dataActions,NotDataActions:permissions[0].notDataActions,AssignableScopes:assignableScopes}' \
  --output json > home-logistics-role.json

# Edit home-logistics-role.json and review the complete definition and its existing assignments.
az role definition update --role-definition home-logistics-role.json
```

Keep the existing `Id` and review `AssignableScopes`; changes affect existing assignments immediately after
propagation. The JSON is a manual snapshot, not an automatically generated source of truth. If the role is later
managed in Bicep, update that definition instead. Do not run the legacy bootstrap template to update its role:
it also creates a role assignment.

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
7. In **Microsoft Entra ID → Users**, open the administrator and copy the **Object ID** → set it as `ENTRA_ADMINPRINCIPAL_ID` in the matching GitHub environment secret

---

### 4. Grant the CI/CD Principal Permissions in Azure

The CI/CD service principal needs **Contributor** on the resource group (or subscription) to create resources.

```bash
az role assignment create \
  --assignee <AZURE_CLIENT_ID> \
  --role Contributor \
  --scope /subscriptions/<SUBSCRIPTION_ID>/resourceGroups/rg-core-dev
```

> The target resource group must already exist. Grant each environment access on its own resource group rather
> than granting Contributor on the entire subscription.

---

### 5. Grant the CI/CD Principal Permission to Create Role Assignments

To automate role assignments via Bicep, the service principal needs role-assignment permissions in addition to
`Contributor`. Scope those permissions to the relevant resources or resource group, not the subscription.
Use an ABAC condition to
restrict both creation and deletion of assignments to the specific roles required by the templates, and where
possible restrict target principals as well. A role-ID-only condition is not a complete privilege-escalation
boundary: for example, an identity that can assign Key Vault Administrator may grant itself access to vault
data. Review effective permissions and protect the workflow and its GitHub environment accordingly.

The template no longer assigns Key Vault Administrator to the pipeline itself. Incremental deployments do not
remove its existing assignment: review and remove that assignment separately after the replacement pipeline has
been tested. The administrator user assignment remains in the template.

#### Core dev migration: scoped role management

The replacement `github-infra-dev` service principal has Contributor on `rg-core-dev` and conditional
Role Based Access Control Administrator assignments only on the following resources:

| Scope | Roles and allowed target principals |
|---|---|
| `kv-cdk-v3-dev` | Key Vault Administrator for the configured administrator user; Key Vault Template Deployment for the HomeLogistics deployment principal |
| `ais-cdk-dev` | Cognitive Services Contributor for the configured administrator user; Cognitive Services User for that user and the APIM managed identity |

Both conditions constrain the role **and** principal for writes and deletes. The APIM principal is a
system-assigned identity; recreating APIM changes its object ID and requires an administrator to update the
Foundry condition. Likewise, changes to the administrator, HomeLogistics principal, or roles in the templates
require reviewing the corresponding condition. These role assignments were bootstrapped separately in Azure;
the core deployment template does not create its own permissions.

To review the actual scopes and conditions, use the service principal **object ID**:

```bash
az role assignment list --assignee-object-id "<CORE_DEV_SERVICE_PRINCIPAL_OBJECT_ID>" --all \
  --query '[].{role:roleDefinitionName,scope:scope,condition:condition,conditionVersion:conditionVersion}' \
  --output json
```

The scoped conditions constrain role-assignment operations, not the broader Contributor role. Contributor can
modify resources within `rg-core-dev`, so it should not be treated as a guarantee that vault data is inaccessible.
The replacement identity has not been validated by a deployment until its GitHub OIDC login and the complete
core workflow have been tested. Do not remove the old identity's permissions before that test.


