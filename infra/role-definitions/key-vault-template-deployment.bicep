targetScope = 'subscription'

var roleDefinitionId = guid(subscription().id, 'home-logistics-key-vault-template-deployment')

resource keyVaultTemplateDeploymentRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: roleDefinitionId
  properties: {
    roleName: 'Key Vault Template Deployment'
    description: 'Allows ARM deployments in rg-core-dev to resolve Key Vault references without granting direct secret read access.'
    type: 'CustomRole'
    permissions: [
      {
        actions: [
          'Microsoft.KeyVault/vaults/deploy/action'
        ]
      }
    ]
    assignableScopes: [
      subscriptionResourceId('Microsoft.Resources/resourceGroups', 'rg-core-dev')
    ]
  }
}

output roleDefinitionId string = keyVaultTemplateDeploymentRole.id
