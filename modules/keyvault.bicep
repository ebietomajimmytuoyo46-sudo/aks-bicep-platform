@description('Globally unique.')
@minLength(3)
@maxLength(24)
param name string
param location string
param tags object
param private bool
param endpointSubnetId string
param vnetId string
param workspaceId string

resource vault 'Microsoft.KeyVault/vaults@2026-02-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    tenantId: tenant().tenantId
    sku: { family: 'A', name: 'standard' }
    // Access goes through Azure roles, so it is reviewed in the same place as everything else.
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    // This can never be switched off again. It is what stops an attacker from destroying the secrets.
    enablePurgeProtection: true
    publicNetworkAccess: private ? 'Disabled' : 'Enabled'
  }
}

// The only later choice is an older version, so the preview is the normal one to use.
#disable-next-line use-recent-api-versions
resource audit 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'audit'
  scope: vault
  properties: {
    workspaceId: workspaceId
    logs: [{ category: 'AuditEvent', enabled: true }]
  }
}

module endpoint 'private-endpoint.bicep' = if (private) {
  name: 'vault-endpoint'
  params: {
    name: '${name}-vault'
    location: location
    tags: tags
    targetId: vault.id
    groupId: 'vault'
    // The vault suffix is .vault.azure.net, but its private zone is privatelink.vaultcore.azure.net.
    dnsZoneName: 'privatelink${replace(environment().suffixes.keyvaultDns, '.vault.', '.vaultcore.')}'
    subnetId: endpointSubnetId
    vnetId: vnetId
  }
}

output name string = vault.name
