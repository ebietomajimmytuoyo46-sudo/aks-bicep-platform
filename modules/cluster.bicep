import { userPool } from 'types.bicep'

param name string
param location string
param tags object

@description('Minor version, such as 1.36. Azure applies the patches.')
param kubernetesVersion string
param nodeSubnetId string
param vnetName string
param workspaceId string
param zones string[]

@description('Entra group whose members administer the cluster.')
param adminGroupId string

@description('Address ranges that may reach the Kubernetes API. Empty makes the API private.')
param apiAllowedRanges string[]

@description('Standard has an uptime agreement. Free does not.')
param tier 'Free' | 'Standard'
param systemVmSize string
param systemMinCount int
param systemMaxCount int
param userPools userPool[]

var privateApi = empty(apiAllowedRanges)
var networkContributor = '4d97b98b-1d4f-4787-a291-c67834d212e7'
var clusterAdmin = 'b1ff04bb-8a4e-4dc4-8eb5-8693973ce19b' // Azure Kubernetes Service RBAC Cluster Admin

resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  name: name
  location: location
  tags: tags
}

resource vnet 'Microsoft.Network/virtualNetworks@2025-07-01' existing = {
  name: vnetName

  resource nodes 'subnets' existing = { name: 'nodes' }
}

// Only the node subnet. A role on the whole resource group is the common shortcut.
resource joinSubnet 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(vnet::nodes.id, identity.id, networkContributor)
  scope: vnet::nodes
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', networkContributor)
  }
}

resource cluster 'Microsoft.ContainerService/managedClusters@2026-06-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: 'Base', tier: tier }
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${identity.id}': {} }
  }
  properties: {
    dnsPrefix: name
    kubernetesVersion: kubernetesVersion
    nodeResourceGroup: '${resourceGroup().name}-nodes'

    // People sign in with Entra ID. The built-in admin certificate cannot be traced to a person.
    disableLocalAccounts: true
    enableRBAC: true
    aadProfile: { managed: true, enableAzureRBAC: true }

    apiServerAccessProfile: privateApi ? { enablePrivateCluster: true } : { authorizedIPRanges: apiAllowedRanges }

    // Lets one workload sign in to Azure as itself, with no stored secret.
    oidcIssuerProfile: { enabled: true }
    securityProfile: { workloadIdentity: { enabled: true } }

    networkProfile: {
      networkPlugin: 'azure'
      networkPluginMode: 'overlay'
      networkDataplane: 'cilium'
      networkPolicy: 'cilium'
      loadBalancerSku: 'standard'
      outboundType: 'userAssignedNATGateway'
      podCidr: '192.168.0.0/16'
      serviceCidr: '172.16.0.0/16'
      dnsServiceIP: '172.16.0.10'
    }

    agentPoolProfiles: [
      {
        name: 'system'
        mode: 'System'
        type: 'VirtualMachineScaleSets'
        osSKU: 'AzureLinux'
        vmSize: systemVmSize
        vnetSubnetID: nodeSubnetId
        availabilityZones: zones
        enableAutoScaling: true
        minCount: systemMinCount
        maxCount: systemMaxCount
        // Keeps applications away from CoreDNS and the other cluster services.
        nodeTaints: ['CriticalAddonsOnly=true:NoSchedule']
        upgradeSettings: { maxSurge: '33%' }
      }
    ]

    autoUpgradeProfile: { upgradeChannel: 'patch', nodeOSUpgradeChannel: 'NodeImage' }

    addonProfiles: {
      azurepolicy: { enabled: true }
      azureKeyvaultSecretsProvider: {
        enabled: true
        config: { enableSecretRotation: 'true', rotationPollInterval: '2m' }
      }
      omsagent: {
        enabled: true
        config: { logAnalyticsWorkspaceResourceID: workspaceId, useAADAuth: 'true' }
      }
    }
  }
  dependsOn: [joinSubnet]
}

// Separate resources, so that a pool can be added or removed without touching the cluster.
resource pools 'Microsoft.ContainerService/managedClusters/agentPools@2026-06-01' = [
  for pool in userPools: {
    parent: cluster
    name: pool.name
    properties: {
      mode: 'User'
      type: 'VirtualMachineScaleSets'
      osSKU: 'AzureLinux'
      vmSize: pool.vmSize
      vnetSubnetID: nodeSubnetId
      availabilityZones: zones
      enableAutoScaling: true
      minCount: pool.minCount
      maxCount: pool.maxCount
      scaleSetPriority: pool.spot ? 'Spot' : 'Regular'
      scaleSetEvictionPolicy: pool.spot ? 'Delete' : null
      spotMaxPrice: pool.spot ? json('-1') : null
      nodeTaints: pool.spot ? ['kubernetes.azure.com/scalesetpriority=spot:NoSchedule'] : []
      // Azure does not support surge settings on spot pools.
      upgradeSettings: pool.spot ? null : { maxSurge: '33%' }
    }
  }
]

// Automatic upgrades happen at night on Sunday, never during a working day.
resource maintenance 'Microsoft.ContainerService/managedClusters/maintenanceConfigurations@2026-06-01' = [
  for window in ['aksManagedAutoUpgradeSchedule', 'aksManagedNodeOSUpgradeSchedule']: {
    parent: cluster
    name: window
    properties: {
      maintenanceWindow: {
        schedule: { weekly: { dayOfWeek: 'Sunday', intervalWeeks: 1 } }
        startTime: '06:00'
        utcOffset: '+00:00'
        durationHours: 4
      }
    }
  }
]

resource admins 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(cluster.id, adminGroupId, clusterAdmin)
  scope: cluster
  properties: {
    principalId: adminGroupId
    principalType: 'Group'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', clusterAdmin)
  }
}

// The only later choice is an older version, so the preview is the normal one to use.
#disable-next-line use-recent-api-versions
resource controlPlaneLogs 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'control-plane'
  scope: cluster
  properties: {
    workspaceId: workspaceId
    logAnalyticsDestinationType: 'Dedicated'
    logs: [
      // kube-audit also records every read, which costs far more and is rarely needed.
      for category in ['kube-audit-admin', 'guard', 'cluster-autoscaler', 'kube-controller-manager']: {
        category: category
        enabled: true
      }
    ]
  }
}

// With identity-based sign-in, the agent collects nothing until a rule tells it what to send.
resource containerLogs 'Microsoft.Insights/dataCollectionRules@2024-03-11' = {
  name: '${name}-containers'
  location: location
  tags: tags
  kind: 'Linux'
  properties: {
    dataSources: {
      extensions: [
        {
          name: 'ContainerInsightsExtension'
          extensionName: 'ContainerInsights'
          streams: ['Microsoft-ContainerInsights-Group-Default']
          extensionSettings: {
            dataCollectionSettings: {
              interval: '1m'
              namespaceFilteringMode: 'Off'
              enableContainerLogV2: true
            }
          }
        }
      ]
    }
    destinations: {
      logAnalytics: [{ name: 'workspace', workspaceResourceId: workspaceId }]
    }
    dataFlows: [
      {
        streams: ['Microsoft-ContainerInsights-Group-Default']
        destinations: ['workspace']
      }
    ]
  }
}

resource sendContainerLogs 'Microsoft.Insights/dataCollectionRuleAssociations@2024-03-11' = {
  name: 'ContainerInsightsExtension'
  scope: cluster
  properties: { dataCollectionRuleId: containerLogs.id }
}

output name string = cluster.name
output id string = cluster.id
output kubeletObjectId string = cluster.properties.identityProfile.kubeletidentity.objectId
output oidcIssuerUrl string = cluster.properties.oidcIssuerProfile.issuerURL
