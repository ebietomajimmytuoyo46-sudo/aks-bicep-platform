targetScope = 'subscription'

import { userPool } from 'modules/types.bicep'

@description('Short platform name. Used in every resource name.')
@minLength(3)
@maxLength(12)
param platform string

@description('Environment name.')
param environmentName 'dev' | 'prod'
param location string

@description('Who pays for this environment.')
param costCentre string

@description('Kubernetes minor version. Raise it one minor version at a time.')
param kubernetesVersion string

@description('Address space for the virtual network. Must not overlap with networks you connect to.')
param addressPrefix string

@description('Entra group that administers the cluster.')
param adminGroupId string

@description('Address ranges that may reach the Kubernetes API. Empty makes the API private.')
param apiAllowedRanges string[] = []

@description('Keep the registry and the vault off the public internet.')
param privateServices bool

param tier 'Free' | 'Standard'
param zones string[]
param systemVmSize string
param systemMinCount int
param systemMaxCount int
param userPools userPool[]
param alertEmail string
param logRetentionDays int
param dailyLogLimitGb int

var name = '${platform}-${environmentName}'
var tags = {
  platform: platform
  environment: environmentName
  costCentre: costCentre
  managedBy: 'bicep'
}
// Registry and vault names are shared by all Azure customers, so add a stable suffix.
var suffix = take(uniqueString(subscription().id, name, location), 6)

resource group 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: name
  location: location
  tags: tags
}

module network 'modules/network.bicep' = {
  scope: group
  params: {
    name: name
    location: location
    tags: tags
    addressPrefix: addressPrefix
    zones: zones
  }
}

module monitoring 'modules/monitoring.bicep' = {
  scope: group
  params: {
    name: name
    location: location
    tags: tags
    retentionDays: logRetentionDays
    dailyLimitGb: dailyLogLimitGb
    alertEmail: alertEmail
  }
}

module cluster 'modules/cluster.bicep' = {
  scope: group
  params: {
    name: name
    location: location
    tags: tags
    kubernetesVersion: kubernetesVersion
    nodeSubnetId: network.outputs.nodeSubnetId
    vnetName: last(split(network.outputs.vnetId, '/'))
    workspaceId: monitoring.outputs.workspaceId
    zones: zones
    adminGroupId: adminGroupId
    apiAllowedRanges: apiAllowedRanges
    tier: tier
    systemVmSize: systemVmSize
    systemMinCount: systemMinCount
    systemMaxCount: systemMaxCount
    userPools: userPools
  }
}

module registry 'modules/registry.bicep' = {
  scope: group
  params: {
    name: replace('${platform}${environmentName}${suffix}', '-', '')
    location: location
    tags: tags
    private: privateServices
    endpointSubnetId: network.outputs.endpointSubnetId
    vnetId: network.outputs.vnetId
    kubeletObjectId: cluster.outputs.kubeletObjectId
  }
}

module vault 'modules/keyvault.bicep' = {
  scope: group
  params: {
    name: '${name}-${suffix}'
    location: location
    tags: tags
    private: privateServices
    endpointSubnetId: network.outputs.endpointSubnetId
    vnetId: network.outputs.vnetId
    workspaceId: monitoring.outputs.workspaceId
  }
}

module alerts 'modules/alerts.bicep' = {
  scope: group
  params: {
    clusterName: cluster.outputs.name
    clusterId: cluster.outputs.id
    tags: tags
    actionGroupId: monitoring.outputs.actionGroupId
  }
}

output clusterName string = cluster.outputs.name
output resourceGroupName string = group.name
output registryLoginServer string = registry.outputs.loginServer
output vaultName string = vault.outputs.name
output oidcIssuerUrl string = cluster.outputs.oidcIssuerUrl
output outboundIp string = network.outputs.outboundIp
