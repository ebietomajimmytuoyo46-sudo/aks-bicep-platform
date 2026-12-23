@description('Prefix for resource names.')
param name string
param location string
param tags object

@description('Address space. Pods use an overlay network, so only nodes and endpoints need addresses here.')
param addressPrefix string

@description('Zones for the outbound address.')
param zones string[]

resource nsg 'Microsoft.Network/networkSecurityGroups@2025-07-01' = {
  name: '${name}-nodes'
  location: location
  tags: tags
  properties: {
    // The defaults already refuse traffic from the internet. AKS adds the load balancer's rules itself.
    securityRules: []
  }
}

resource outbound 'Microsoft.Network/publicIPAddresses@2025-07-01' = {
  name: '${name}-outbound'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  zones: zones
  properties: { publicIPAllocationMethod: 'Static' }
}

// A NAT gateway gives the cluster one known outbound address, and far more ports than a load balancer.
resource nat 'Microsoft.Network/natGateways@2025-07-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    idleTimeoutInMinutes: 10
    publicIpAddresses: [{ id: outbound.id }]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2025-07-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    addressSpace: { addressPrefixes: [addressPrefix] }
    // Subnets belong inside the network. As separate resources, a redeployment would try to remove them.
    subnets: [
      {
        name: 'nodes'
        properties: {
          addressPrefix: cidrSubnet(addressPrefix, 22, 0)
          natGateway: { id: nat.id }
          networkSecurityGroup: { id: nsg.id }
          defaultOutboundAccess: false
        }
      }
      {
        name: 'endpoints'
        properties: {
          addressPrefix: cidrSubnet(addressPrefix, 24, 4)
          networkSecurityGroup: { id: nsg.id }
          defaultOutboundAccess: false
        }
      }
    ]
  }

  resource nodes 'subnets' existing = { name: 'nodes' }
  resource endpoints 'subnets' existing = { name: 'endpoints' }
}

output vnetId string = vnet.id
output nodeSubnetId string = vnet::nodes.id
output endpointSubnetId string = vnet::endpoints.id
output outboundIp string = outbound.properties.ipAddress
