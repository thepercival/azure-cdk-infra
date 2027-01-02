using './main.bicep'

// Add an app or environment here and merge to main: the identity, its GitHub OIDC
// credential and its role assignments are created by the pipeline-access workflow.
param apps = [
  {
    name: 'fctoernooi'
    githubRepository: 'thepercival/azure-cdk-fctoernooi'
    environments: [
      {
        name: 'dev'
        resourceGroup: 'rg-fctoernooi-dev'
        roles: ['Contributor']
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
