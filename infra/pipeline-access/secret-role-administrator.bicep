targetScope = 'resourceGroup'

@description('Object ID of the principal that may assign the allowed role on the secrets.')
param principalId string

param keyVaultName string
param secretNames array

@description('Role definition ID the principal may assign. Defaults to Key Vault Secrets User.')
param assignableRoleDefinitionId string = '4633458b-17de-408f-b874-0de8f8db9e5b'

var roleBasedAccessControlAdministratorId = 'f58310d9-a9f6-439a-9e8d-f62e7b41a168'

// Limits the administrator to creating and removing assignments of one role only.
var condition = '((!(ActionMatches{\'Microsoft.Authorization/roleAssignments/write\'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${assignableRoleDefinitionId}})) AND ((!(ActionMatches{\'Microsoft.Authorization/roleAssignments/delete\'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${assignableRoleDefinitionId}}))'

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

// The secrets must already exist: a role assignment cannot be scoped to a missing secret.
resource secrets 'Microsoft.KeyVault/vaults/secrets@2023-07-01' existing = [for secretName in secretNames: {
  parent: keyVault
  name: secretName
}]

resource roleAssignments 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for (secretName, i) in secretNames: {
  name: guid(secrets[i].id, principalId, roleBasedAccessControlAdministratorId)
  scope: secrets[i]
  properties: {
    principalId: principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleBasedAccessControlAdministratorId)
    condition: condition
    conditionVersion: '2.0'
  }
}]
