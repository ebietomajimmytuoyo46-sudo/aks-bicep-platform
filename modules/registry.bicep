@description('Globally unique, letters and digits only.')
@minLength(5)
@maxLength(50)
param name string
param location string
param tags object

@description('Premium adds private endpoints and is required to turn public access off.')
param private bool
param endpointSubnetId string
param vnetId string

@description('Identity that AKS nodes use to pull images.')
param kubeletObjectId string

var pullRole = '7f951dda-4ed3-4680-a7ca-43fe172d538d' // AcrPull

resource registry 'Microsoft.ContainerRegistry/registries@2025-11-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: private ? 'Premium' : 'Basic' }
  properties: {
    // The admin user is one shared password. Pipelines and nodes sign in with their own identity.
    adminUserEnabled: false
    publicNetworkAccess: private ? 'Disabled' : 'Enabled'
  }
}

resource pull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(registry.id, kubeletObjectId, pullRole)
  scope: registry
  properties: {
    principalId: kubeletObjectId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', pullRole)
  }
}

module endpoint 'private-endpoint.bicep' = if (private) {
  name: 'registry-endpoint'
  params: {
    name: '${name}-registry'
    location: location
    tags: tags
    targetId: registry.id
    groupId: 'registry'
    dnsZoneName: 'privatelink${environment().suffixes.acrLoginServer}'
    subnetId: endpointSubnetId
    vnetId: vnetId
  }
}

output loginServer string = registry.properties.loginServer
