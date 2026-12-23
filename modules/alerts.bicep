param clusterName string
param clusterId string
param tags object
param actionGroupId string

type alert = {
  metric: string
  operator: 'GreaterThan' | 'LessThan'
  threshold: int
  severity: 1 | 2 | 3
  description: string
  dimension: string?
  value: string?
}

var alerts alert[] = [
  {
    metric: 'kube_node_status_condition'
    operator: 'GreaterThan'
    threshold: 0
    severity: 1
    description: 'At least one node is not ready.'
    dimension: 'status2'
    value: 'NotReady'
  }
  {
    metric: 'kube_pod_status_phase'
    operator: 'GreaterThan'
    threshold: 5
    severity: 2
    description: 'Pods are pending. Check cluster capacity and the autoscaler limits.'
    dimension: 'phase'
    value: 'Pending'
  }
  {
    metric: 'node_memory_working_set_percentage'
    operator: 'GreaterThan'
    threshold: 90
    severity: 2
    description: 'Node memory is nearly full, so pods may be evicted.'
  }
  {
    metric: 'node_disk_usage_percentage'
    operator: 'GreaterThan'
    threshold: 85
    severity: 2
    description: 'A node disk is nearly full. Image pulls will start to fail.'
  }
]

resource rules 'Microsoft.Insights/metricAlerts@2026-01-01' = [
  for item in alerts: {
    name: '${clusterName}-${item.metric}'
    location: 'global'
    tags: tags
    properties: {
      description: item.description
      severity: item.severity
      enabled: true
      scopes: [clusterId]
      evaluationFrequency: 'PT5M'
      windowSize: 'PT15M'
      criteria: {
        'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
        allOf: [
          {
            criterionType: 'StaticThresholdCriterion'
            name: item.metric
            metricNamespace: 'Microsoft.ContainerService/managedClusters'
            metricName: item.metric
            operator: item.operator
            threshold: item.threshold
            timeAggregation: 'Average'
            dimensions: empty(item.?dimension)
              ? []
              : [{ name: item.dimension!, operator: 'Include', values: [item.value!] }]
          }
        ]
      }
      actions: [{ actionGroupId: actionGroupId }]
    }
  }
]
