"""Rules that the platform must keep, checked on the exact resources Bicep predicts."""

import ipaddress
import json
from pathlib import Path

import pytest

ROOT = Path(__file__).parent.parent


class Environment:
    def __init__(self, name):
        text = (ROOT / "environments" / f"{name}.snapshot.json").read_text(encoding="utf-8")
        self.resources = json.loads(text)["predictedResources"]

    def all(self, kind):
        return [r for r in self.resources if r["type"].lower() == f"microsoft.{kind}".lower()]

    def one(self, kind):
        found = self.all(kind)
        assert len(found) == 1, f"expected one {kind}, found {len(found)}"
        return found[0]

    @property
    def cluster(self):
        return self.one("ContainerService/managedClusters")["properties"]

    @property
    def pools(self):
        extra = self.all("ContainerService/managedClusters/agentPools")
        return [*self.cluster["agentPoolProfiles"], *(p["properties"] for p in extra)]


@pytest.fixture(params=["dev", "prod"])
def environment(request):
    return Environment(request.param)


@pytest.fixture
def dev():
    return Environment("dev")


@pytest.fixture
def prod():
    return Environment("prod")


def test_nobody_can_sign_in_without_a_personal_identity(environment):
    assert environment.cluster["disableLocalAccounts"] is True
    assert environment.cluster["aadProfile"]["enableAzureRBAC"] is True
    assert (
        environment.one("ContainerRegistry/registries")["properties"]["adminUserEnabled"] is False
    )
    vault = environment.one("KeyVault/vaults")["properties"]
    assert vault["enableRbacAuthorization"] is True


def test_the_kubernetes_api_is_never_open_to_everyone(environment):
    access = environment.cluster["apiServerAccessProfile"]
    ranges = access.get("authorizedIPRanges", [])
    assert access.get("enablePrivateCluster") or ranges
    assert not any(ipaddress.ip_network(r).prefixlen == 0 for r in ranges)


def test_prod_has_no_public_endpoints(prod):
    assert prod.cluster["apiServerAccessProfile"] == {"enablePrivateCluster": True}
    for kind in ("ContainerRegistry/registries", "KeyVault/vaults"):
        assert prod.one(kind)["properties"]["publicNetworkAccess"] == "Disabled"
    assert len(prod.all("Network/privateEndpoints")) == 2


def test_private_endpoints_need_the_premium_registry(prod):
    assert prod.one("ContainerRegistry/registries")["sku"]["name"] == "Premium"


def test_deleted_secrets_can_be_recovered(environment):
    vault = environment.one("KeyVault/vaults")["properties"]
    assert vault["enablePurgeProtection"] is True
    assert vault["softDeleteRetentionInDays"] == 90


def test_prod_survives_the_loss_of_a_zone(prod):
    assert prod.cluster["agentPoolProfiles"][0]["minCount"] >= 3
    assert all(len(p["availabilityZones"]) == 3 for p in prod.pools)
    assert prod.one("ContainerService/managedClusters")["sku"]["tier"] == "Standard"


def test_prod_does_not_depend_on_spot_nodes(prod):
    regular = [p for p in prod.pools if p["mode"] == "User" and p["scaleSetPriority"] == "Regular"]
    assert any(p["minCount"] >= 3 for p in regular)


def test_only_tolerant_workloads_run_on_system_and_spot_nodes(environment):
    for pool in environment.pools:
        special = pool["mode"] == "System" or pool["scaleSetPriority"] == "Spot"
        assert bool(pool.get("nodeTaints")) is special


def test_autoscaling_limits_make_sense(environment):
    for pool in environment.pools:
        assert pool["enableAutoScaling"] is True
        assert pool["minCount"] < pool["maxCount"]


def test_nodes_leave_through_the_nat_gateway(environment):
    assert environment.cluster["networkProfile"]["outboundType"] == "userAssignedNATGateway"
    subnets = environment.one("Network/virtualNetworks")["properties"]["subnets"]
    nodes = next(s for s in subnets if s["name"] == "nodes")["properties"]
    assert "natGateway" in nodes
    assert nodes["defaultOutboundAccess"] is False


def test_networks_do_not_overlap(dev, prod):
    ranges = [
        ipaddress.ip_network(
            e.one("Network/virtualNetworks")["properties"]["addressSpace"]["addressPrefixes"][0]
        )
        for e in (dev, prod)
    ]
    # Pod and service ranges are reused, because they never leave their cluster.
    profile = prod.cluster["networkProfile"]
    ranges += [ipaddress.ip_network(profile[k]) for k in ("podCidr", "serviceCidr")]
    pairs = [(a, b) for i, a in enumerate(ranges) for b in ranges[i + 1 :]]
    assert not any(a.overlaps(b) for a, b in pairs)
    assert ipaddress.ip_address(profile["dnsServiceIP"]) in ranges[-1]


def test_container_logs_have_a_collection_rule(environment):
    addon = environment.cluster["addonProfiles"]["omsagent"]["config"]
    assert addon["useAADAuth"] == "true"
    # Without both of these, the agent runs but sends nothing.
    assert environment.all("Insights/dataCollectionRules")
    assert environment.all("Insights/dataCollectionRuleAssociations")


def test_changes_to_the_cluster_are_audited(environment):
    settings = environment.all("Insights/diagnosticSettings")
    categories = {log["category"] for s in settings for log in s["properties"]["logs"]}
    assert {"kube-audit-admin", "AuditEvent"} <= categories


def test_every_alert_reaches_someone(environment):
    alerts = environment.all("Insights/metricAlerts")
    assert len(alerts) == 4
    assert all(a["properties"]["actions"] for a in alerts)
    assert environment.one("Insights/actionGroups")["properties"]["emailReceivers"]


def test_everything_that_costs_money_is_tagged(environment):
    billed = [
        "Network/natGateways",
        "Network/publicIPAddresses",
        "OperationalInsights/workspaces",
        "ContainerService/managedClusters",
        "ContainerRegistry/registries",
        "KeyVault/vaults",
    ]
    for kind in billed:
        assert {"environment", "costCentre", "managedBy"} <= environment.one(kind)["tags"].keys()


def test_snapshots_hold_no_real_identifiers(environment):
    text = json.dumps(environment.resources)
    assert "platform-team@example.com" in text
    assert "11111111-1111-1111-1111-111111111111" in text
