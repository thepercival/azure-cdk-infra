targetScope = 'subscription'

@description('Azure region for the resource groups and identities.')
param location string = 'westeurope'

@description('Resource group that holds the pipeline identities.')
param identityResourceGroupName string = 'rg-identity'

@description('Apps whose GitHub workflows may deploy to Azure. Each environment gets its own identity, scoped to one resource group.')
param apps array

@description('Principals that may hand out Key Vault Secrets User on specific secrets. Each entry: principalId, keyVaultName, keyVaultResourceGroup, secretNames.')
param secretRoleAdministrators array = []

// Keep this map in sync with the role allow-list in the management identity's RBAC condition (see README.md).
var roleDefinitionIds = {
  Contributor: 'b24988ac-6180-42a0-ab88-20f7382dd24c'
  Reader: 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
  AcrPull: '7f951dda-4ed3-4680-a7ca-43fe172d538d'
  AcrPush: '8311e382-0749-4cb8-b61a-304f252e45ec'
}

var deployments = flatten(map(apps, app => map(app.environments, env => {
  identityName: 'id-${app.name}-${env.name}'
  githubRepository: app.githubRepository
  githubEnvironment: env.?githubEnvironment ?? env.name
  resourceGroup: env.resourceGroup
  roles: env.roles
  secretRoleAdministrators: env.?secretRoleAdministrators ?? []
})))

var assignments = flatten(map(range(0, length(deployments)), i => map(deployments[i].roles, role => {
  index: i
  role: role
})))

var targetResourceGroupNames = union(map(deployments, d => d.resourceGroup), [])

var identitySecretAdministrators = flatten(map(range(0, length(deployments)), i => map(deployments[i].secretRoleAdministrators, admin => {
  index: i
  keyVaultName: admin.keyVaultName
  keyVaultResourceGroup: admin.keyVaultResourceGroup
  secretNames: admin.secretNames
})))

resource identityResourceGroup 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: identityResourceGroupName
  location: location
}

resource targetResourceGroups 'Microsoft.Resources/resourceGroups@2024-03-01' = [for name in targetResourceGroupNames: {
  name: name
  location: location
}]

module identities 'identity.bicep' = [for d in deployments: {
  name: d.identityName
  scope: identityResourceGroup
  params: {
    location: location
    name: d.identityName
    githubRepository: d.githubRepository
    githubEnvironment: d.githubEnvironment
  }
}]

module roleAssignments 'role-assignment.bicep' = [for a in assignments: {
  name: 'ra-${deployments[a.index].identityName}-${a.role}'
  scope: resourceGroup(deployments[a.index].resourceGroup)
  params: {
    principalId: identities[a.index].outputs.principalId
    roleDefinitionId: roleDefinitionIds[a.role]
  }
  dependsOn: [
    targetResourceGroups
  ]
}]

module secretRoleAdministratorAssignments 'secret-role-administrator.bicep' = [for (admin, i) in secretRoleAdministrators: {
  name: 'secret-role-admin-${i}'
  scope: resourceGroup(admin.keyVaultResourceGroup)
  params: {
    principalId: admin.principalId
    keyVaultName: admin.keyVaultName
    secretNames: admin.secretNames
  }
  dependsOn: [
    targetResourceGroups
  ]
}]

module identitySecretRoleAdministratorAssignments 'secret-role-administrator.bicep' = [for (admin, i) in identitySecretAdministrators: {
  name: 'identity-secret-role-admin-${i}'
  scope: resourceGroup(admin.keyVaultResourceGroup)
  params: {
    principalId: identities[admin.index].outputs.principalId
    keyVaultName: admin.keyVaultName
    secretNames: admin.secretNames
  }
}]

output identities array = [for (d, i) in deployments: {
  name: d.identityName
  githubRepository: d.githubRepository
  githubEnvironment: d.githubEnvironment
  resourceGroup: d.resourceGroup
  clientId: identities[i].outputs.clientId
}]
