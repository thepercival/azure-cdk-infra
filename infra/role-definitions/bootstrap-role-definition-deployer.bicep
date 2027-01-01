targetScope = 'subscription'

@description('Object ID of the infrastructure deployment service principal.')
param pipelinePrincipalId string

var roleDefinitionId = guid(subscription().id, 'core-role-definition-deployer')

resource roleDefinitionDeployer 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: roleDefinitionId
  properties: {
    roleName: 'Core Role Definition Deployer'
    description: 'Allows the core infrastructure pipeline to create and update custom role definitions.'
    type: 'CustomRole'
    permissions: [
      {
        actions: [
          'Microsoft.Authorization/roleDefinitions/read'
          'Microsoft.Authorization/roleDefinitions/write'
        ]
      }
    ]
    assignableScopes: [
      subscription().id
    ]
  }
}

resource pipelineRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, pipelinePrincipalId, roleDefinitionDeployer.id)
  properties: {
    roleDefinitionId: roleDefinitionDeployer.id
    principalId: pipelinePrincipalId
    principalType: 'ServicePrincipal'
  }
}
