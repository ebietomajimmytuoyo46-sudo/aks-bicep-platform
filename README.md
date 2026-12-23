# aks-bicep-platform

An Azure Kubernetes Service (AKS) platform written in Bicep, with a cheap dev environment and a private, zone-resilient prod environment.

This is a reference implementation. It compiles, and its rules are tested against the resources Bicep predicts, but it has not been deployed from this repository. Try it in a test subscription first.

## What it creates

```mermaid
flowchart TB
  subgraph rg[Resource group]
    subgraph vnet[Virtual network]
      nodes[Node subnet<br/>system, general and spot pools]
      endpoints[Endpoint subnet]
    end
    nodes --> nat[NAT gateway<br/>one fixed outbound address]
    endpoints --> acr[Container registry]
    endpoints --> kv[Key Vault]
    logs[Log Analytics and alerts]
  end
  nodes -.-> logs
```

| | Dev | Prod |
| --- | --- | --- |
| Zones | 1 | 3 |
| Kubernetes API | Public, but only for listed addresses | Private |
| Registry and vault | Public endpoint, Entra ID sign-in | Private endpoints only |
| Application nodes | Spot | Regular, plus optional spot |
| Uptime agreement | No | Yes |

## Design choices

- **Everyone signs in as themselves.** Local cluster accounts and the registry's admin password are switched off. Access is through Entra ID and Azure roles.
- **Workloads hold no secrets for Azure.** `modules/workload-identity.bicep` links one service account to its own identity, which can read one vault.
- **Pods use an overlay network.** Only nodes take addresses from the virtual network, so a small range is enough for a large cluster.
- **Azure patches the cluster on Sunday mornings (UTC).** Minor versions are raised by hand, through a pull request.
- **The review shows real resources.** The `*.snapshot.json` files list everything each environment contains. A one-line change that affects ten resources shows up as ten changes in the pull request.

## Check a change

You need [Bicep](https://github.com/Azure/bicep/releases) 0.50+ and Python 3.11+. No Azure account is needed.

```sh
pip install pytest
bash scripts/lint.sh
bash scripts/snapshot.sh overwrite   # after an intended change, then review the diff
pytest
```

## Deploy

1. Register an Entra ID application for GitHub, and add a federated credential for this repository's pull requests and one for each environment. It needs **Contributor** and **Role Based Access Control Administrator** on the subscription, because the platform assigns roles. Limit the second one with a condition to the roles used here.
2. Create the GitHub environments `dev` and `prod`, and add required reviewers to `prod`.
3. Set these repository variables:

   | Variable | Value |
   | --- | --- |
   | `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | From step 1 |
   | `AKS_ADMIN_GROUP_ID` | Object ID of the Entra group that administers the clusters |
   | `ALERT_EMAIL` | Who receives alerts |
   | `API_ALLOWED_RANGES` | Comma-separated ranges that may reach the dev API |

4. Run the `deploy` workflow for `dev`.

The prod API has no public address. Connect over VPN or a bastion host. In an emergency, `az aks command invoke` works without either.

A running cluster, NAT gateway and Premium registry cost money every hour. Delete test deployments when you finish.

## Known limits

- The NAT gateway is the Standard type, which lives in one zone. If that zone fails, nodes in the other zones lose outbound access. Give each zone its own subnet and gateway if that matters to you.
- Key Vault purge protection cannot be undone. After a test deployment is deleted, its vault name stays reserved for 90 days.
- Private DNS zones are created here. If your company manages them centrally, pass in theirs.
- Single region, with no disaster recovery.
