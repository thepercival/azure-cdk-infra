using './main.bicep'

// Add an app or environment here and merge to main: the identity, its GitHub OIDC
// credential and its role assignments are created by the pipeline-access workflow.
// The principal may only assign Key Vault Secrets User, and only on the listed secrets
// (the secrets must exist before this is deployed).
param secretRoleAdministrators = [
  {
    // HomeLogistics dev pipeline identity
    principalId: '202b8fef-3cae-4cd4-806c-9bd082e1a4de'
    keyVaultName: 'kv-cdk-v3-dev'
    keyVaultResourceGroup: 'rg-core-dev'
    secretNames: [
      'home-logistics-dev-auth-signing-secret'
      'home-logistics-dev-proton-smtp-token'
      'home-logistics-dev-db-password'
    ]
  }
]

param apps = [
  {
    name: 'fctoernooi'
    githubRepository: 'thepercival/azure-cdk-fctoernooi'
    environments: [
      {
        name: 'dev'
        resourceGroup: 'rg-fctoernooi-dev'
        roles: ['Contributor']
        secretRoleAdministrators: [
          {
            keyVaultName: 'kv-cdk-v3-dev'
            keyVaultResourceGroup: 'rg-core-dev'
            secretNames: [
              'fctoernooi-dev-db-password'
            ]
          }
        ]
      }
    ]
  }
  {
    name: 'home-logistics'
    githubRepository: 'thepercival/azure-cdk-home-logistics'
    environments: [
      {
        name: 'dev'
        resourceGroup: 'rg-home-logistics-dev'
        roles: ['Contributor']
      }
    ]
  }
]
