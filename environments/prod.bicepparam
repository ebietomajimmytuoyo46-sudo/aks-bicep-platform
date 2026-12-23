using '../main.bicep'

// Prod is resilient and private: three zones, paid uptime agreement, no public endpoints.
param platform = 'platform'
param environmentName = 'prod'
param location = 'canadacentral'
param costCentre = 'engineering'
param kubernetesVersion = '1.36'
param addressPrefix = '10.41.0.0/20'
param adminGroupId = readEnvironmentVariable('AKS_ADMIN_GROUP_ID')
param alertEmail = readEnvironmentVariable('ALERT_EMAIL')
param privateServices = true
param tier = 'Standard'
param zones = ['1', '2', '3']
param systemVmSize = 'Standard_D4ds_v5'
param systemMinCount = 3
param systemMaxCount = 5
param userPools = [
  { name: 'general', vmSize: 'Standard_D4ds_v5', minCount: 3, maxCount: 15, spot: false }
  { name: 'spot', vmSize: 'Standard_D4ds_v5', minCount: 0, maxCount: 10, spot: true }
]
param logRetentionDays = 90
param dailyLogLimitGb = -1
