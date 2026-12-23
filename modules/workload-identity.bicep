// Gives one Kubernetes service account its own Azure identity. Not used by main.bicep:
// application teams deploy it next to their service. See the README.
param name string
param location string = resourceGroup().location
param tags object = {}

@description('The oidcIssuerUrl output of the platform deployment.')
param oidcIssuerUrl string
param namespace string
param serviceAccount string

@description('Vault whose secrets the workload may read.')
param vaultName string

var secretsUser = '4633458b-17de-408a-b874-0445c86b69e6' // Key Vault Secrets User

resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  name: name
  location: location
  tags: tags

  resource federation 'federatedIdentityCredentials' = {
    name: 'kubernetes'
    properties: {
      issuer: oidcIssuerUrl
      // Exactly one service account in one namespace.
      subject: 'system:serviceaccount:${namespace}:${serviceAccount}'
      audiences: ['api://AzureADTokenExchange']
    }
  }
}

resource vault 'Microsoft.KeyVault/vaults@2026-02-01' existing = {
  name: vaultName
}

resource readSecrets 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(vault.id, identity.id, secretsUser)
  scope: vault
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', secretsUser)
  }
}

@description('Put this in the azure.workload.identity/client-id annotation of the service account.')
output clientId string = identity.properties.clientId
