@export()
@description('A node pool for application workloads.')
type userPool = {
  @maxLength(12)
  name: string
  vmSize: string
  minCount: int
  maxCount: int
  @description('Spot nodes are cheap, but Azure can take them back at any time.')
  spot: bool
}
