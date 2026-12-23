using '../main.bicep'

// Dev is cheap: no uptime agreement, one spot pool, small limits, no private endpoints.
param platform = 'platform'
param environmentName = 'dev'
param location = 'canadacentral'
param costCentre = 'engineering'
param kubernetesVersion = '1.36'
param addressPrefix = '10.40.0.0/20'
param adminGroupId = readEnvironmentVariable('AKS_ADMIN_GROUP_ID')
param alertEmail = readEnvironmentVariable('ALERT_EMAIL')
// Comma-separated, for example the office and VPN addresses.
param apiAllowedRanges = split(readEnvironmentVariable('API_ALLOWED_RANGES'), ',')
param privateServices = false
param tier = 'Free'
param zones = ['1']
param systemVmSize = 'Standard_D2ds_v5'
param systemMinCount = 1
param systemMaxCount = 2
param userPools = [
  { name: 'spot', vmSize: 'Standard_D4ds_v5', minCount: 0, maxCount: 3, spot: true }
]
param logRetentionDays = 30
param dailyLogLimitGb = 1
