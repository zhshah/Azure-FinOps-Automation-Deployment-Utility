<#
.SYNOPSIS
    Azure FinOps Deployment Utility - Build 2 (V4, FinOps toolkit 15, Microsoft Fabric): end-to-end, fully automated
    deployment of a PRIVATE FinOps hub that uses a Microsoft Fabric capacity and eventhouse (Real-Time Intelligence) as
    its data store, with private endpoints in your own virtual network, Cost Management exports for every subscription,
    the FinOps hub dashboard and eight FinOps insights dashboards as Fabric real-time dashboards, the FinOps workbooks
    and a ready-to-use connection for the FinOps toolkit AI agent plugin.

.DESCRIPTION
    This is version 4 of Deploy-FinOpsHub.ps1, published as the Azure FinOps Deployment Utility - Build 2. It starts
    with the utility banner, the disclaimer and a Yes/No confirmation (-AcceptDisclaimer for unattended runs), then
    checks what it needs on this computer and installs what is missing: PowerShell 7.2 or later (started automatically
    from Windows PowerShell 5.1, installed with winget when missing), the execution policy for this window only, and the
    Azure CLI 2.60 or later (installed or updated with winget, or the per-user Azure CLI ZIP package). -CheckPrerequisites
    stops after these checks. It deploys the FinOps toolkit 15 (October 2026) release - template,
    Fabric database scripts and dashboard from toolkit\v15 - with the same private, Fabric-based design and guided setup
    as version 3, and adds the toolkit 15 features:
      - Network modes: Private (private endpoints plus an opt-in NAT Gateway for explicit outbound access, for
        subscriptions where Azure Policy requires private subnets) or VNet (private endpoints with default outbound
        access, no NAT Gateway charges). The pre-flight asks Azure Policy which mode is allowed, and a re-run keeps the
        mode the hub already has unless -NetworkMode is passed.
      - Data retention is kept on re-runs and upgrades: retention values are only sent to the template when passed as
        parameters, and the Fabric raw-table retention is read back from the hub (HubSettings) instead of being reset.
      - In-place upgrade of hubs deployed by version 3 (FinOps toolkit 14): same resource group, Fabric workspace,
        eventhouse, private endpoints and exports; the toolkit 15 database scripts and dashboard replace the old ones.
      - Toolkit 15 data fixes (faster queries, no duplicate cost rows, savings and effective savings rate without
        commitment purchases, corrected commitment discount eligibility) through the toolkit 15 template, database
        scripts and dashboard.
      - FinOps workbooks (Optimization and Governance) in the hub resource group.
      - AI agent plugin: writes .ftk/environments.local.md so the FinOps toolkit agent plugin (GitHub Copilot CLI,
        Claude Code) connects to the Fabric eventhouse directly; the plugin's own discovery only finds Data Explorer hubs.
      - Health check like the plugin's /ftk/hubs-health-check: hub version in the database against the latest toolkit
        release, and data freshness.
      - FinOps insights dashboards (dashboards\insights, built by dashboards\Build-FinOpsDashboards.ps1): eight Fabric
        real-time dashboards next to the toolkit dashboard, one per area of the FinOps Framework - 1 Executive overview
        (KPIs, forecast, cost map, FinOps scorecard), 2 Cost explorer (group by any dimension, resource search and
        details, meters and unit prices), 3 Allocation & chargeback (showback by tag, invoice view, tag compliance),
        4 Anomalies, forecasts & budgets, 5 Optimization & savings (Azure Advisor and Resource Graph recommendations,
        reservations, right-sizing, idle resources, Azure Hybrid Benefit, carbon savings), 6 Services deep dive,
        7 AI cost & usage (models, tokens, cost per million tokens) and 8 Governance & data quality. Every dashboard
        has time range, currency, subscription, resource group, region, service category, service and tag filters;
        clicking a chart element filters the dashboard and resource tables drill through to details.
      - Recommendations: the hub's Azure Resource Graph recommendation queries (including Azure Hybrid Benefit) are
        enabled and run once during the deployment, so the optimization dashboard has data right away.
      - The toolkit dashboard queries that fail while the hub has no data (or no commitment discounts or hub cost tags)
        are repaired during the import, and every query of every dashboard is run after the import to prove that no
        tile shows "An error occurred".
    Also new: the hub template is validated by Azure Resource Manager (including Azure Policy) before any resource is
    created, a shared Data Factory Studio (portal) DNS record is only reused when its private endpoint still has a
    data factory behind it, a NAT Gateway left over after switching from Private to VNet mode is removed, a missing
    toolkit file is downloaded from the FinOps toolkit 15 GitHub release and checked against its SHA-256 hash, and an
    unattended run without -Location picks the region the guided setup would suggest. The Fabric capacity can be in
    another region than the hub (-FabricCapacityLocation), for example where the subscription has Fabric quota or where
    all Fabric workloads are offered, while storage, Data Factory and the private endpoints stay in the hub region;
    regions that offer only Power BI (no eventhouses) are refused before anything is created. Instead of a new capacity,
    the hub can use a Fabric capacity you already have (-FabricCapacityMode Existing), in any subscription: the workspace
    is created in that capacity's region, and the capacity is used as it is (no new capacity cost; its SKU,
    administrators and tags are not changed, and the removal script never deletes it). All steps are idempotent - it is
    safe to re-run. Remove-FinOpsHub-V4-Fabric.ps1 removes everything this script creates.

      1. Pre-flight checks: Azure CLI sign-in, Fabric API access, toolkit 15 files, existing hub (version, network mode,
         retention), virtual network/subnet, Fabric region, SKU, quota and capacity name, network mode and Azure Policy,
         private DNS plan, providers and permissions. Asks for the Fabric capacity SKU and the network mode.
      2. Validates the hub template with Azure Resource Manager, then creates (or reuses/resumes) the Fabric capacity, or
         checks the existing capacity it was given (-FabricCapacityMode Existing).
      3. Creates (or reuses) the Fabric workspace on that capacity with a workspace identity, the eventhouse and the
         Ingestion and Hub KQL databases, and runs the toolkit 15 setup scripts (keeping the current raw retention).
      4. Deploys the toolkit 15 hub template in the chosen network mode, connected to the eventhouse query URI.
      5. Creates private endpoints in YOUR subnet for storage (blob + dfs), Data Factory (+ Studio portal endpoint)
         and Key Vault (when present). Private DNS zones already linked to the virtual network are reused (any
         subscription); otherwise zones in -PrivateDnsZoneResourceGroupName are linked, and missing zones are created
         there.
      6. Network hardening: disables Data Factory public access and sets the hub storage firewall so the Fabric
         eventhouse can load data (see NOTES > Networking), plus a resource instance rule for this Fabric workspace.
      7. Fabric access: the Data Factory identity becomes admin of the Ingestion and Hub databases, -FabricViewers get
         Viewer on the workspace, the hub initialization pipeline is run again, and data loads that failed are re-run.
      8. Creates daily + monthly FOCUS cost exports in every subscription and backfills history (default 12 months).
      9. Imports the toolkit 15 dashboard (with the empty-hub repairs) and the eight FinOps insights dashboards as
         Fabric real-time dashboards connected to the Hub database.
     10. Deploys the FinOps workbooks and writes the AI agent plugin connection file.
     11. Verifies the deployment and the hub health (version, network mode, Fabric load failures, data freshness, every
         dashboard query) and writes a JSON summary to .\logs.

    Values come from toolkit\v15\parametersFile.json (null values fall back to template defaults or, for retention,
    to the hub's current settings). Parameters passed to this script override the file. Public access is always
    disabled and Azure Data Explorer is never deployed by this version.

    Guided setup: run the script without the subscription, resource group, virtual network or subnet parameters in an
    interactive session. It lists your subscriptions, virtual networks and subnets, offers a new Fabric capacity or one of
    the capacities you already administer or contribute to, asks for the hub region and (for a new capacity) the
    capacity region (suggesting the nearest regions with Fabric quota), lists the network modes (with the Azure Policy
    result and the NAT Gateway price) and private DNS zone locations, asks for the Fabric SKU of a new capacity, runs all
    pre-flight checks, shows the plan and asks for confirmation. When -FabricCapacitySku is not passed,
    the SKU is always asked for in interactive sessions (F2 is used for unattended runs).

    Requirements:
      - PowerShell 7.2+ and Azure CLI 2.60+ (signed in with 'az login'). The utility installs both when they are missing
        (winget; the Azure CLI falls back to the per-user ZIP package) and starts itself in PowerShell 7 when it is run
        from Windows PowerShell 5.1. No PowerShell modules are needed.
      - Azure: Owner (or Contributor + User Access Administrator) on the hub resource group (the toolkit 15 template
        assigns the Role Based Access Control Administrator role to the hub's Data Factory), Network Contributor on
        the virtual network, private DNS zone permissions on the DNS zone resource group, Cost Management Contributor
        (or better) on the subscriptions to export, and, for a new capacity, Fabric capacity quota in the Fabric capacity
        region (the hub region unless -FabricCapacityLocation is passed; Azure portal > Quotas > Microsoft Fabric).
      - Fabric: the signed-in account must be able to use Microsoft Fabric (sign in once at
        https://app.fabric.microsoft.com), create workspaces and Fabric items (tenant settings, on by default). To use an
        existing capacity, it must be one of the capacity's administrators or have contributor permissions on it (Fabric
        admin portal > Capacity settings); no Azure role on the capacity is needed.

.PARAMETER SubscriptionId
    Subscription for the FinOps hub and the Fabric capacity. Prompted with a list when omitted.

.PARAMETER ResourceGroupName
    Resource group for the FinOps hub (and by default the Fabric capacity). Created when missing. Prompted when omitted.

.PARAMETER VirtualNetworkName
    Existing virtual network that will host the private endpoints. Prompted with a list when omitted.

.PARAMETER VirtualNetworkResourceGroupName
    Resource group of the virtual network. Prompted (with the virtual network) when omitted.

.PARAMETER PrivateEndpointSubnetName
    Existing subnet (not delegated) for the private endpoints; about 5 IP addresses are used. Prompted with a list
    when omitted.

.PARAMETER VirtualNetworkSubscriptionId
    Subscription of the virtual network. Default: SubscriptionId.

.PARAMETER PrivateEndpointResourceGroupName
    Resource group for the private endpoint resources. Must be in the virtual network subscription.
    Default: the hub resource group when the virtual network is in the hub subscription, otherwise the virtual
    network resource group.

.PARAMETER PrivateDnsZoneSubscriptionId
    Subscription that holds your private DNS zones, for example a central connectivity subscription.
    Default: VirtualNetworkSubscriptionId.

.PARAMETER PrivateDnsZoneResourceGroupName
    Existing resource group that holds your private DNS zones. Zones found there are reused and linked to the
    virtual network; missing zones are created there and linked. Zones the virtual network is already linked to
    are reused wherever they are. Default: VirtualNetworkResourceGroupName. Cannot be the hub resource group.

.PARAMETER SkipPrivateDnsZones
    Do not create/link private DNS zones or DNS zone groups (use when DNS is managed by policy or custom DNS).
    The private endpoint FQDNs and IP addresses are printed so the records can be created elsewhere.

.PARAMETER HubName
    FinOps hub name. Overrides parametersFile.json. Default: finops-hub.

.PARAMETER Location
    Azure region of the hub (storage, Data Factory, Key Vault, workbooks) and, unless -FabricCapacityLocation is
    passed, of the Fabric capacity. Overrides the parameters file. Without -FabricCapacityLocation the region must offer
    all Fabric workloads and the subscription needs Fabric quota there. Unattended runs without a location use the
    region of an existing hub, else of an existing capacity (without -FabricCapacityLocation), else the virtual network
    region when the hub works there, else the nearest region that works.

.PARAMETER NetworkMode
    Private: private endpoints plus a NAT Gateway (with a static public IP) that gives the hub's internal script and
    data subnets explicit outbound access; all hub subnets have default outbound access disabled. Required where Azure
    Policy (for example 'Subnets should be private') denies subnets with default outbound access. Adds NAT Gateway
    charges. VNet: private endpoints with default outbound access and no NAT Gateway. Both modes keep the hub private.
    Default: the mode an existing hub already uses; for a new hub, Private when Azure Policy denies default outbound
    access, otherwise asked for in guided setup and VNet for unattended runs.

.PARAMETER ExportRetentionInDays
    Days of raw exports to keep in the msexports container. Only sent to the template when passed; otherwise the hub
    keeps its current value (0 for a new hub).

.PARAMETER IngestionRetentionInMonths
    Months of data to keep in the ingestion container. Only sent when passed; otherwise kept (13 for a new hub).

.PARAMETER RawRetentionInDays
    Days of data to keep in the Fabric *_raw tables. Only applied when passed; otherwise the current value is read back
    from the hub (HubSettings, then the Costs_raw retention policy) and kept (0 for a new hub).

.PARAMETER FinalRetentionInMonths
    Months of data to keep in the *_final tables. Only sent when passed; otherwise kept (13 for a new hub).

.PARAMETER FabricCapacityMode
    New: the utility creates the Fabric capacity (in the hub subscription, -FabricCapacityLocation, -FabricCapacitySku)
    and manages it: a re-run resizes it to -FabricCapacitySku and resumes it when paused. Existing: the hub uses a
    Fabric capacity you already have, identified by -FabricCapacitySubscriptionId, -FabricCapacityResourceGroupName and
    -FabricCapacityName. The capacity can be in any subscription and region (one that offers all Fabric workloads); the
    workspace, eventhouse and dashboards are created in its region. It is used as it is: no new capacity cost, its SKU,
    administrators and tags are not changed, it must be active, and Remove-FinOpsHub-V4-Fabric.ps1 never deletes it. The
    signed-in account must be one of its capacity administrators or have contributor permissions on it (Fabric admin
    portal > Capacity settings); no Azure role on the capacity is needed. Default: New, except on a re-run where the
    hub's workspace already is on a capacity and no capacity parameter is passed: that capacity is kept. Guided setup
    offers a new capacity or the capacities you can use.

.PARAMETER FabricCapacitySku
    Size of a new Fabric capacity: F2 (lowest cost, recommended for testing), F4, F8, F16, F32, F64 ... F2048. Asked for
    in interactive sessions when omitted; unattended runs use F2 (or the current SKU of the capacity). An existing
    capacity (-FabricCapacityMode Existing) keeps its size, and the parameter is ignored.

.PARAMETER FabricCapacityName
    Fabric capacity name (3-63 lowercase letters and digits, starting with a letter). New: reused when it exists and
    this utility created it for this hub (a paused capacity is resumed). Default: fc<hub name><6 characters unique to the
    subscription and resource group>. Existing: the name of your capacity (required).

.PARAMETER FabricCapacityResourceGroupName
    Resource group of the Fabric capacity. New: in the hub subscription; default: the hub resource group. Existing: the
    resource group of your capacity; when omitted, the capacity is found by its name. An existing capacity cannot be in
    the hub resource group, because the removal script deletes that resource group.

.PARAMETER FabricCapacitySubscriptionId
    Subscription of an existing Fabric capacity (-FabricCapacityMode Existing). Default: found with the capacity's
    name. A new capacity is always created in SubscriptionId.

.PARAMETER FabricCapacityLocation
    Azure region of a new Fabric capacity when it should differ from the hub region (-Location), for example when the
    subscription has no Fabric quota in the hub region, or the hub region offers only Power BI (such as Qatar Central or
    UAE Central). The Fabric workspace, eventhouse and dashboards - and so the cost data in Fabric - are in this region;
    storage, Data Factory and the private endpoints stay in the hub region, and the eventhouse loads the export files
    from the hub storage across regions. The region must offer all Fabric workloads and the subscription needs Fabric
    quota there (Azure portal > Quotas > Microsoft Fabric). Default: the region of an existing capacity, else the hub
    region; guided setup asks and suggests the nearest regions with quota. A capacity cannot move to another region, so
    with -FabricCapacityMode Existing the value, when passed, must be the region of that capacity. Alias:
    -FabricLocation.

.PARAMETER FabricCapacityAdmins
    Extra administrators of a new Fabric capacity (user principal names, or object IDs for service principals). The
    signed-in identity is always an administrator (it needs to assign the workspace to the capacity). The administrators
    of an existing capacity (-FabricCapacityMode Existing) are not changed, and the parameter is ignored.

.PARAMETER FabricWorkspaceName
    Fabric workspace for the eventhouse and dashboard. Created when missing. An existing workspace on another capacity
    moves to the hub's capacity when both are in the same region; Fabric cannot move an eventhouse to another region, so
    pass a new name to build a new workspace there. Default: "FinOps hub - <resource group name>".

.PARAMETER FabricEventhouseName
    Eventhouse name (letters, digits, _ . -). Default: FinOpsHub. The databases are always named Ingestion and Hub.

.PARAMETER FabricViewers
    Entra object IDs (users, groups or service principals) that get Viewer access to the Fabric workspace, which lets
    them use the dashboard and query the Hub and Ingestion databases.

.PARAMETER HubVirtualNetworkAddressPrefix
    Address space (/26 or larger) of the hub's isolated internal network. Overrides the parameters file.
    Default: 10.20.30.0/26. Pick a range that does not overlap your networks if you ever plan to peer it.

.PARAMETER SkipRecommendations
    Do not ingest recommendations. By default the hub runs its Azure Resource Graph recommendation queries (Azure
    Advisor cost recommendations such as reservations, savings plans and right-sizing; unattached disks, network
    interfaces and public IP addresses; empty network security groups and App Service plans; VMs and SQL VMs without
    Azure Hybrid Benefit; and more) every day, and this script grants the hub Data Factory Reader access on the export
    subscriptions so the queries can see them. The optimization dashboard shows these recommendations. The deployment
    starts the first run right away; it takes 20-30 minutes and each result loads into Fabric as its query completes.

.PARAMETER Tags
    Tags for the resource groups and every Azure resource created (including the Fabric capacity).

.PARAMETER ExportScopes
    Scopes to export (for example /subscriptions/<id>). Default: every enabled subscription in the tenant.

.PARAMETER BackfillMonths
    Number of previous months to export after the exports are created. Default: 12. Use 0 to skip.

.PARAMETER FocusDatasetVersion
    FOCUS dataset version. Default: 1.2-preview (falls back to 1.0r2 if the scope does not support it).

.PARAMETER AllowDataFactoryPublicAccess
    Keep Data Factory public network access enabled (Data Factory Studio reachable from the internet).

.PARAMETER KeepStorageFirewallClosed
    Keep the hub storage firewall closed (default action Deny). Fabric eventhouses cannot load data through a storage
    firewall today, so data then stays in storage and does not reach Fabric (see NOTES > Networking).

.PARAMETER SkipHubDeployment
    Skip the template deployment and reuse the outputs of the last successful run (all other steps still run).

.PARAMETER SkipExports
    Do not create Cost Management exports.

.PARAMETER SkipDashboard
    Do not import the FinOps toolkit dashboard.

.PARAMETER SkipInsightsDashboards
    Do not import the FinOps insights dashboards.

.PARAMETER SkipWorkbooks
    Do not deploy the FinOps workbooks (Optimization and Governance) to the hub resource group.

.PARAMETER AgentSettingsPath
    Folder whose .ftk\environments.local.md receives the hub connection for the FinOps toolkit AI agent plugin (other
    environments in the file are kept). Run GitHub Copilot CLI or Claude Code from this folder. Default: the folder of
    this script.

.PARAMETER SkipAgentSettings
    Do not write the AI agent plugin connection file.

.PARAMETER NoBrowser
    Do not open the dashboards in the browser at the end.

.PARAMETER AcceptDisclaimer
    Accept the disclaimer without being asked, for unattended runs (pipelines, scheduled tasks). Without it the utility
    shows the disclaimer and asks "Would you like to continue?" before it checks, installs or deploys anything; a
    session that cannot ask stops.

.PARAMETER CheckPrerequisites
    Only check this computer (PowerShell 7, execution policy, Azure CLI and its sign-in, internet access to Azure and
    Fabric, the utility files), install what is missing, and stop without deploying anything.

.PARAMETER MaxDeploymentAttempts
    Number of attempts for the template deployment when a transient error occurs. Default: 3.

.PARAMETER ToolkitFolder
    Folder with the FinOps toolkit 15 files: template.json, parametersFile.json, finops-hub-dashboard.json,
    fabric\*.kql and workbooks\azuredeploy.json. Missing files are downloaded from the toolkit 15 GitHub release and
    checked against their SHA-256 hashes. Default: toolkit\v15 next to this script.

.PARAMETER TemplateFile
    FinOps hub ARM template. Default: template.json in -ToolkitFolder.

.PARAMETER TemplateParameterFile
    Template parameter values. Default: parametersFile.json in -ToolkitFolder.

.PARAMETER DashboardFile
    FinOps hub dashboard definition to import into Fabric. Default: finops-hub-dashboard.json in -ToolkitFolder.

.PARAMETER InsightsDashboardFolder
    Folder with the FinOps insights dashboard definitions (*.json, imported in name order; the title is in each file).
    Default: dashboards\insights next to this script; generated with dashboards\Build-FinOpsDashboards.ps1 when empty.

.PARAMETER FabricSetupScriptFolder
    Folder with finops-hub-fabric-setup-Ingestion.kql and finops-hub-fabric-setup-Hub.kql (the FinOps toolkit release
    assets that match the template). Default: the fabric folder in -ToolkitFolder.

.PARAMETER WorkbooksTemplateFile
    FinOps workbooks ARM template. Default: workbooks\azuredeploy.json in -ToolkitFolder.

.EXAMPLE
    ./Deploy-FinOpsHub-V4-Fabric.ps1

    Guided setup: choose the subscription, virtual network, subnet, region, network mode, Fabric SKU and private DNS
    zone location.

.EXAMPLE
    $p = Import-PowerShellDataFile ./customer-fabric.psd1; ./Deploy-FinOpsHub-V4-Fabric.ps1 @p

    Unattended run with the parameters kept in a PowerShell data file (keys are the parameter names).

.EXAMPLE
    ./Deploy-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub `
        -Location swedencentral -FabricCapacitySku F2 -NetworkMode Private `
        -VirtualNetworkName vnet-hub -VirtualNetworkResourceGroupName rg-network -PrivateEndpointSubnetName snet-pe

.EXAMPLE
    ./Deploy-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub `
        -Location qatarcentral -FabricCapacityLocation uaenorth -FabricCapacitySku F2 -NetworkMode Private `
        -VirtualNetworkName vnet-hub -VirtualNetworkResourceGroupName rg-network -PrivateEndpointSubnetName snet-pe

    The hub (storage, Data Factory, private endpoints) in Qatar Central, which offers only Power BI, and the Fabric
    capacity in UAE North, the nearest region with all Fabric workloads.

.EXAMPLE
    ./Deploy-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub `
        -Location westeurope -NetworkMode Private `
        -FabricCapacityMode Existing -FabricCapacitySubscriptionId 11111111-1111-1111-1111-111111111111 `
        -FabricCapacityResourceGroupName rg-fabric -FabricCapacityName fabricprod `
        -VirtualNetworkName vnet-hub -VirtualNetworkResourceGroupName rg-network -PrivateEndpointSubnetName snet-pe

    Uses the existing Fabric capacity fabricprod (another subscription) instead of creating one: the workspace is created
    in its region, and the capacity's SKU, administrators and tags are not changed.

.EXAMPLE
    ./Deploy-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub `
        -VirtualNetworkName vnet-hub -VirtualNetworkResourceGroupName rg-network -PrivateEndpointSubnetName snet-pe -BackfillMonths 0

    Upgrades a hub deployed by version 3 (FinOps toolkit 14) in place: same region, capacity SKU, network setup and
    retention, toolkit 15 template, database scripts, dashboard and workbooks.

.NOTES
    Azure FinOps Deployment Utility - Build 2. Solution developed by Zahir Hussain Shah, Senior Cloud & AI Solution
    Engineer, Microsoft Qatar. This is not a Microsoft product; it is provided "as is", without warranty or guarantee of
    any kind, and the customer is responsible for its use and for the Azure resources it creates (see the disclaimer
    the utility shows before it starts).
    Azure public cloud only. FinOps toolkit 15: https://github.com/microsoft/finops-toolkit/releases/tag/v15
    Cost: a Fabric capacity is billed per hour while it is active, whether it is used or not. It can be paused (the
    script prints the command), but no data is loaded while it is paused; re-running the script resumes it and re-runs
    the loads that failed. Private network mode adds a NAT Gateway and a static public IP (billed per hour, plus the
    data the NAT Gateway processes). Workbooks have no charge.
    Regions: with -FabricCapacityLocation the cost data in Fabric is stored in the capacity region, and the eventhouse
    reads the export files from the hub storage in the hub region (inter-region data transfer charges apply to them).
    Regions that offer only Power BI (Microsoft Learn, Fabric region availability) cannot host the eventhouse and are
    refused for the capacity.
    Existing capacity: the hub adds its load (data loads, dashboard queries) to the capacity's units and adds no capacity
    cost. A capacity created by this utility is tagged finops-utility-hub = <subscription>/<hub resource group>; the
    removal script deletes only capacities with that tag (or in the hub resource group), never an existing one.
    Updates: Cost Management runs the daily export (month to date) every day and the monthly export (the closed previous
    month) around the 5th of each month. The hub pipelines load every export run into the eventhouse and the dashboard
    queries it live. Exports are scheduled for 5 years. Re-run the script (it is idempotent) after adding
    subscriptions (new ones are not picked up automatically), after redeploying the hub template, and to renew the
    exports. Failed loads are listed by '.show ingestion failures' in the Ingestion database.
    Networking: Data Factory, Key Vault (when present) and the private endpoints in your virtual network are private as
    in version 1. The FinOps toolkit manages the hub's internal virtual network; customer-managed private endpoints, as
    created here, are the toolkit's preferred way to reach a private hub. The hub storage firewall is set to allow all
    networks: the Fabric eventhouse loads data by pulling the files from storage (.ingest ... ;impersonate), and
    neither the trusted services exception, trusted workspace access nor Fabric managed private endpoints cover that
    (FinOps toolkit issue #2061, unchanged in toolkit 15). Every request still needs authentication (Entra ID RBAC or
    the account key); anonymous access stays disabled. Use -KeepStorageFirewallClosed where policy forbids it (data then
    stops at storage). Fabric itself is a SaaS service protected by Entra ID and workspace roles; Fabric private links
    are not configured by this script.
    AI agents: install the FinOps toolkit agent plugin with 'copilot plugin install microsoft/finops-toolkit' (GitHub
    Copilot CLI) or '/plugin marketplace add microsoft/finops-toolkit' (Claude Code), start it in -AgentSettingsPath
    and run /ftk/hubs-connect. Users need Viewer access to the Fabric workspace (-FabricViewers). The plugin's own hub
    discovery only finds Data Explorer clusters and its connection check uses format_number(), which Fabric
    eventhouses do not support; the connection file therefore names the eventhouse directly and carries notes that
    tell the agents how to query a Fabric hub.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Parameters are read by the step functions.')]
[CmdletBinding()]
param(
    [ValidatePattern('^([0-9a-fA-F-]{36})?$')][string] $SubscriptionId,
    [ValidateLength(0, 90)][string] $ResourceGroupName,
    [string] $VirtualNetworkName,
    [string] $VirtualNetworkResourceGroupName,
    [string] $PrivateEndpointSubnetName,
    [ValidatePattern('^([0-9a-fA-F-]{36})?$')][string] $VirtualNetworkSubscriptionId,
    [string] $PrivateEndpointResourceGroupName,
    [ValidatePattern('^([0-9a-fA-F-]{36})?$')][string] $PrivateDnsZoneSubscriptionId,
    [string] $PrivateDnsZoneResourceGroupName,
    [switch] $SkipPrivateDnsZones,
    [string] $HubName,
    [string] $Location,
    [ValidateSet('Private', 'VNet')][string] $NetworkMode,
    [ValidateRange(0, 3650)][Nullable[int]] $ExportRetentionInDays,
    [ValidateRange(0, 999)][Nullable[int]] $IngestionRetentionInMonths,
    [ValidateRange(0, 36500)][Nullable[int]] $RawRetentionInDays,
    [ValidateRange(0, 999)][Nullable[int]] $FinalRetentionInMonths,
    [ValidateSet('New', 'Existing')][string] $FabricCapacityMode,
    [ValidatePattern('^(F\d{1,4})?$')][string] $FabricCapacitySku,
    [ValidatePattern('^([a-z][a-z0-9]{2,62})?$')][string] $FabricCapacityName,
    [ValidateLength(0, 90)][string] $FabricCapacityResourceGroupName,
    [ValidatePattern('^([0-9a-fA-F-]{36})?$')][string] $FabricCapacitySubscriptionId,
    [Alias('FabricLocation')][string] $FabricCapacityLocation,
    [string[]] $FabricCapacityAdmins = @(),
    [ValidateLength(0, 256)][string] $FabricWorkspaceName,
    [ValidatePattern('^[A-Za-z0-9_.-]{1,128}$')][string] $FabricEventhouseName = 'FinOpsHub',
    [string[]] $FabricViewers = @(),
    [string] $HubVirtualNetworkAddressPrefix,
    [switch] $SkipRecommendations,
    [hashtable] $Tags = @{},
    [string[]] $ExportScopes,
    [ValidateRange(0, 84)][int] $BackfillMonths = 12,
    [ValidateSet('1.2-preview', '1.0r2', '1.0')][string] $FocusDatasetVersion = '1.2-preview',
    [switch] $AllowDataFactoryPublicAccess,
    [switch] $KeepStorageFirewallClosed,
    [switch] $SkipHubDeployment,
    [switch] $SkipExports,
    [switch] $SkipDashboard,
    [switch] $SkipInsightsDashboards,
    [switch] $SkipWorkbooks,
    [string] $AgentSettingsPath,
    [switch] $SkipAgentSettings,
    [switch] $NoBrowser,
    [switch] $AcceptDisclaimer,
    [switch] $CheckPrerequisites,
    [ValidateRange(1, 5)][int] $MaxDeploymentAttempts = 3,
    [string] $ToolkitFolder,
    [string] $TemplateFile,
    [string] $TemplateParameterFile,
    [string] $DashboardFile,
    [string] $InsightsDashboardFolder,
    [string] $FabricSetupScriptFolder,
    [string] $WorkbooksTemplateFile
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Kept for a restart in PowerShell 7 from Windows PowerShell 5.1 (Start-UtilityInPowerShell7).
$script:BoundParameters = @{}
foreach ($key in $PSBoundParameters.Keys) { $script:BoundParameters[$key] = $PSBoundParameters[$key] }
# Windows PowerShell 5.1 has no $PSScriptRoot while it binds parameter defaults, so these defaults are set here.
if (-not $ToolkitFolder) { $ToolkitFolder = Join-Path $PSScriptRoot 'toolkit/v15' }
if (-not $AgentSettingsPath) { $AgentSettingsPath = $PSScriptRoot }

if (-not $TemplateFile) { $TemplateFile = Join-Path $ToolkitFolder 'template.json' }
if (-not $TemplateParameterFile) { $TemplateParameterFile = Join-Path $ToolkitFolder 'parametersFile.json' }
if (-not $DashboardFile) { $DashboardFile = Join-Path $ToolkitFolder 'finops-hub-dashboard.json' }
if (-not $InsightsDashboardFolder) { $InsightsDashboardFolder = Join-Path $PSScriptRoot 'dashboards/insights' }
if (-not $FabricSetupScriptFolder) { $FabricSetupScriptFolder = Join-Path $ToolkitFolder 'fabric' }
if (-not $WorkbooksTemplateFile) { $WorkbooksTemplateFile = Join-Path $ToolkitFolder 'workbooks/azuredeploy.json' }

$script:ArmUrl = 'https://management.azure.com'
$script:ArmResource = 'https://management.azure.com/'
$script:FabricApi = 'https://api.fabric.microsoft.com/v1'
$script:FabricResource = 'https://api.fabric.microsoft.com'
$script:KustoResource = 'https://kusto.kusto.windows.net'
$script:FabricArmApiVersion = '2023-11-01'
$script:ExportsApiVersion = '2025-03-01'
$script:DeploymentPrefix = 'finopshub-fabric'
$script:ScriptName = 'Deploy-FinOpsHub-V4-Fabric.ps1'
$script:ToolkitVersion = '15.0'
$script:ToolkitReleaseUrl = 'https://github.com/microsoft/finops-toolkit/releases/download/v15'
# FinOps toolkit 15 release files. Local files are used as they are; downloaded files must match these SHA-256 hashes.
$script:ToolkitAssets = @(
    [pscustomobject]@{ Path = 'template.json'; Asset = 'finops-hub-v15.zip'; AssetSha256 = '9E668D8CF4EEEE6264FAFBBFE9B3AC4512596349ED2633829EA95F01B14C2939'; Entry = 'azuredeploy.json'; Sha256 = 'D4C2C0362BFD677ED54CA506AB79716EF7EA0C9940AF6591F96BD0AC6828DF34' }
    [pscustomobject]@{ Path = 'finops-hub-dashboard.json'; Asset = 'finops-hub-dashboard.json'; AssetSha256 = ''; Entry = ''; Sha256 = '6413933C985ECB1665D05744B0E4B15E0B4DE36163B6C287A08F7BBACA8AEF56' }
    [pscustomobject]@{ Path = 'fabric/finops-hub-fabric-setup-Ingestion.kql'; Asset = 'finops-hub-fabric-setup-Ingestion.kql'; AssetSha256 = ''; Entry = ''; Sha256 = '8AD833EE0971387FD94FCEA4DDDAE6E4A3163E654D2CF77C62DC7E0C1FBB9D68' }
    [pscustomobject]@{ Path = 'fabric/finops-hub-fabric-setup-Hub.kql'; Asset = 'finops-hub-fabric-setup-Hub.kql'; AssetSha256 = ''; Entry = ''; Sha256 = '5D84AFBD2991F5F09AEEEC782037A8D941060D0E898D03FC0654147304152E76' }
    [pscustomobject]@{ Path = 'workbooks/azuredeploy.json'; Asset = 'finops-workbooks-v15.zip'; AssetSha256 = '0963EBC33EB6AC037AA64C3C3F5D5AA359AACE4977DEE4A7E16C845625AEBE4A'; Entry = 'azuredeploy.json'; Sha256 = '2BB84F9858A6867207C6B08F417AD02B58E2DCFF989D5C6EC7D1070236D09A69' }
)
# Built-in Azure Policy 'Subnets should be private' (Audit, Deny or Disabled).
$script:PrivateSubnetPolicyId = '7bca8353-aa3b-429b-904a-9229c4385837'
# Regions where Fabric runs only Power BI workloads, so no eventhouse (Microsoft Learn, Fabric region availability,
# December 2026: https://learn.microsoft.com/fabric/admin/region-availability). Azure still sells F SKUs there.
$script:PowerBIOnlyFabricRegions = @('austriaeast', 'belgiumcentral', 'chilecentral', 'denmarkeast', 'francesouth', 'germanynorth',
    'koreasouth', 'norwaywest', 'qatarcentral', 'southafricawest', 'uaecentral', 'westindia')
# Tag on Fabric capacities this utility creates; its value is <subscription id>/<hub resource group> (lowercase).
$script:CapacityOwnerTagName = 'finops-utility-hub'
$script:TokenCache = @{}
$script:PermissionCache = @{}
$script:FabricSkuCatalog = $null
$script:HubServiceRegions = $null
$script:TenantId = $null
$script:Warnings = [System.Collections.Generic.List[string]]::new()
$script:StepNumber = 0
$script:TotalSteps = 11
$script:LookupCache = @{}
$script:PortalRecord = [pscustomobject]@{ Action = 'NotManaged'; Reason = 'private DNS zones are not managed by this script' }
$script:RunStart = Get-Date

#region Output helpers
function Write-Step([string] $Message) {
    $script:StepNumber++
    Write-Host ''
    Write-Host ("==> [{0}/{1}] {2}" -f $script:StepNumber, $script:TotalSteps, $Message) -ForegroundColor Cyan -NoNewline
    Write-Host ("   [{0:hh\:mm\:ss}]" -f ((Get-Date) - $script:RunStart)) -ForegroundColor DarkGray
}
function Write-Info([string] $Message) { Write-Host "    $Message" }
function Write-Ok([string] $Message) { Write-Host "    [OK] $Message" -ForegroundColor Green }
function Write-Warn([string] $Message) {
    $script:Warnings.Add($Message)
    Write-Host "    [WARN] $Message" -ForegroundColor Yellow
}
function Write-Rule([string] $Character = '=', [ConsoleColor] $Color = 'DarkCyan') { Write-Host ('  ' + ($Character * 93)) -ForegroundColor $Color }

function Write-Paragraph([string] $Text, [ConsoleColor] $Color = 'Gray', [string] $Indent = '    ', [int] $Width = 95) {
    $line = ''
    foreach ($word in @($Text -split '\s+' | Where-Object { $_ })) {
        if ($line -and ($Indent.Length + $line.Length + 1 + $word.Length) -gt $Width) {
            Write-Host ($Indent + $line) -ForegroundColor $Color
            $line = $word
        }
        else { $line = if ($line) { "$line $word" } else { $word } }
    }
    if ($line) { Write-Host ($Indent + $line) -ForegroundColor $Color }
}

#endregion

#region Branding, disclaimer and prerequisites
# Everything in this region also runs in Windows PowerShell 5.1, which only finds (or installs) PowerShell 7 and
# starts the utility there. Block and box characters are built from code points so the file stays ASCII.
$script:UtilityName = 'Azure FinOps Deployment Utility'
$script:UtilityBuild = 'Build 2'
# Banner title font: five pixel rows per letter ('#' = lit), drawn two pixel rows per console line with half blocks.
$script:BannerFont = @{
    'A' = '.###.', '#...#', '#####', '#...#', '#...#'
    'B' = '####.', '#...#', '####.', '#...#', '####.'
    'D' = '####.', '#...#', '#...#', '#...#', '####.'
    'E' = '#####', '#....', '####.', '#....', '#####'
    'F' = '#####', '#....', '####.', '#....', '#....'
    'I' = '###', '.#.', '.#.', '.#.', '###'
    'L' = '#...', '#...', '#...', '#...', '####'
    'M' = '#...#', '##.##', '#.#.#', '#...#', '#...#'
    'N' = '#...#', '##..#', '#.#.#', '#..##', '#...#'
    'O' = '.###.', '#...#', '#...#', '#...#', '.###.'
    'P' = '####.', '#...#', '####.', '#....', '#....'
    'R' = '####.', '#...#', '####.', '#..#.', '#...#'
    'S' = '.####', '#....', '.###.', '....#', '####.'
    'T' = '#####', '..#..', '..#..', '..#..', '..#..'
    'U' = '#...#', '#...#', '#...#', '#...#', '.###.'
    'Y' = '#...#', '.#.#.', '..#..', '..#..', '..#..'
    'Z' = '#####', '...#.', '..#..', '.#...', '#####'
    '2' = '.###.', '#...#', '..##.', '.#...', '#####'
    ' ' = '...', '...', '...', '...', '...'
}

function ConvertTo-BannerPixelText([string] $Text) {
    # The three console lines that draw $Text in the banner font.
    $rows = @('', '', '', '', '', '')
    $first = $true
    foreach ($character in $Text.ToUpperInvariant().ToCharArray()) {
        $glyph = $script:BannerFont[[string]$character]
        if (-not $glyph) { throw "The banner font has no '$character'." }
        for ($row = 0; $row -lt 5; $row++) { $rows[$row] += $(if ($first) { '' } else { '.' }) + $glyph[$row] }
        $first = $false
    }
    $rows[5] = '.' * $rows[0].Length
    $full = [string][char]0x2588
    $upper = [string][char]0x2580
    $lower = [string][char]0x2584
    foreach ($pair in 0, 2, 4) {
        $line = [System.Text.StringBuilder]::new()
        for ($column = 0; $column -lt $rows[0].Length; $column++) {
            $top = $rows[$pair][$column] -eq '#'
            $bottom = $rows[$pair + 1][$column] -eq '#'
            $null = $line.Append($(if ($top -and $bottom) { $full } elseif ($top) { $upper } elseif ($bottom) { $lower } else { ' ' }))
        }
        $line.ToString()
    }
}

function Get-ConsoleWidth {
    try {
        $width = [int]$Host.UI.RawUI.WindowSize.Width
        if ($width -gt 0) { return $width }
    }
    catch { Write-Verbose "Console width unknown: $($_.Exception.Message)" }
    return 120
}

function Test-ConsoleColorCodes {
    # True when the console shows 24-bit ANSI colours (the Microsoft logo); otherwise the console colours are used.
    try { return [bool]$Host.UI.SupportsVirtualTerminal -and -not [Console]::IsOutputRedirected }
    catch { return $false }
}

function Write-Wrapped {
    # Writes $Text word-wrapped to the console (at most 100 columns): the first line after $Prefix, the next lines under it.
    param([string] $Text, [string] $Prefix = '  ', [ConsoleColor] $Color = 'Gray', [ConsoleColor] $PrefixColor = 'Gray')
    $width = [Math]::Min(100, (Get-ConsoleWidth) - 1)
    $indent = ' ' * $Prefix.Length
    $lead = $Prefix
    $leadColor = $PrefixColor
    $line = ''
    foreach ($word in @($Text -split '\s+' | Where-Object { $_ })) {
        if ($line -and ($indent.Length + $line.Length + 1 + $word.Length) -gt $width) {
            Write-Host $lead -ForegroundColor $leadColor -NoNewline
            Write-Host $line -ForegroundColor $Color
            $lead = $indent
            $leadColor = $Color
            $line = $word
        }
        else { $line = if ($line) { "$line $word" } else { $word } }
    }
    if ($line) {
        Write-Host $lead -ForegroundColor $leadColor -NoNewline
        Write-Host $line -ForegroundColor $Color
    }
}

function Write-Banner {
    $title = @(
        [pscustomobject]@{ Text = 'AZURE FINOPS'; Color = 'Cyan' }
        [pscustomobject]@{ Text = 'DEPLOYMENT'; Color = 'White' }
        [pscustomobject]@{ Text = 'UTILITY'; Color = 'Cyan' }
    )
    $tagline = 'One command.  Private by design.  Every Azure cost in view.'
    $subline = 'Private FinOps workspace on Microsoft Fabric, in your landing zone'
    $art = @(foreach ($item in $title) { [pscustomobject]@{ Lines = @(ConvertTo-BannerPixelText $item.Text); Color = $item.Color } })
    $inner = 8 + (@($art | ForEach-Object { $_.Lines[0].Length }) + $tagline.Length + $subline.Length | Measure-Object -Maximum).Maximum
    Write-Host ''
    if ((Get-ConsoleWidth) -lt $inner + 4) {
        Write-Host ('  {0}  |  {1}' -f $script:UtilityName.ToUpperInvariant(), $script:UtilityBuild.ToUpperInvariant()) -ForegroundColor Cyan
        Write-Host "  $tagline" -ForegroundColor White
        Write-Host "  $subline" -ForegroundColor DarkGray
    }
    else {
        $horizontal = [string][char]0x2500
        $vertical = [string][char]0x2502
        $row = {
            param([string] $Text, [ConsoleColor] $Color = 'White', $Background = $null)
            $left = [int][Math]::Floor(($inner - $Text.Length) / 2)
            Write-Host "  $vertical" -ForegroundColor DarkGray -NoNewline
            Write-Host (' ' * $left) -NoNewline
            if ($null -ne $Background) { Write-Host $Text -ForegroundColor $Color -BackgroundColor $Background -NoNewline }
            else { Write-Host $Text -ForegroundColor $Color -NoNewline }
            Write-Host (' ' * ($inner - $Text.Length - $left)) -NoNewline
            Write-Host $vertical -ForegroundColor DarkGray
        }
        Write-Host ('  ' + [char]0x250C + ($horizontal * $inner) + [char]0x2510) -ForegroundColor DarkGray
        & $row ''
        foreach ($word in $art) {
            foreach ($line in $word.Lines) { & $row $line $word.Color }
            & $row ''
        }
        & $row " $($script:UtilityBuild.ToUpperInvariant()) " 'Black' 'Green'
        & $row ''
        & $row $tagline 'White'
        & $row $subline 'DarkGray'
        & $row ''
        Write-Host ('  ' + [char]0x2514 + ($horizontal * $inner) + [char]0x2518) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-DeveloperCredit
}

function Write-DeveloperCredit {
    # The Microsoft logo (four 4 x 4 pixel squares with a 1-pixel gap, two pixel rows per line) next to the author.
    $full = [string][char]0x2588
    $logo = @(
        @{ Glyph = $full; Left = 'Red'; Right = 'Green' }
        @{ Glyph = $full; Left = 'Red'; Right = 'Green' }
        @{ Glyph = [string][char]0x2584; Left = 'Blue'; Right = 'Yellow' }
        @{ Glyph = $full; Left = 'Blue'; Right = 'Yellow' }
        @{ Glyph = [string][char]0x2580; Left = 'Blue'; Right = 'Yellow' }
    )
    $rgb = @{ Red = '242;80;34'; Green = '127;186;0'; Blue = '0;164;239'; Yellow = '255;185;0' }
    $consoleColor = @{ Red = 'Red'; Green = 'Green'; Blue = 'DarkCyan'; Yellow = 'DarkYellow' }
    $credit = @(
        @{ Text = 'Solution Developed by'; Color = 'DarkGray' }
        @{ Text = 'Zahir Hussain Shah'; Color = 'White' }
        @{ Text = 'Senior Cloud & AI Solution Engineer'; Color = 'Gray' }
        @{ Text = 'Microsoft Qatar'; Color = 'Cyan' }
        @{ Text = ''; Color = 'Gray' }
    )
    $ansi = Test-ConsoleColorCodes
    for ($i = 0; $i -lt $logo.Count; $i++) {
        Write-Host '  ' -NoNewline
        foreach ($side in 'Left', 'Right') {
            $square = $logo[$i].Glyph * 4
            $color = $logo[$i][$side]
            if ($ansi) { Write-Host ('{0}[38;2;{1}m{2}{0}[0m' -f [char]27, $rgb[$color], $square) -NoNewline }
            else { Write-Host $square -ForegroundColor $consoleColor[$color] -NoNewline }
            if ($side -eq 'Left') { Write-Host ' ' -NoNewline }
        }
        Write-Host ('   ' + $credit[$i].Text) -ForegroundColor $credit[$i].Color
    }
}

function Write-Disclaimer {
    Write-Host ''
    Write-Host '  ' -NoNewline
    Write-Host ' THIS UTILITY CREATES AZURE RESOURCES: PLEASE READ BEFORE YOU CONTINUE ' -ForegroundColor Black -BackgroundColor Yellow
    Write-Host ''
    Write-Wrapped ('With one command, this utility deploys a complete, private FinOps workspace on Microsoft Fabric and keeps the ' +
        'cost data of your Azure subscriptions current every day:') -Color White
    Write-Host ''
    foreach ($feature in @(
            'A FinOps hub in your existing landing zone, reached through private endpoints in your own virtual network and your existing private DNS zones',
            'Private network mode with a NAT Gateway for Azure Policy compliance, or VNet mode without it',
            'A Microsoft Fabric capacity, workspace and eventhouse with nine real-time dashboards, eight of them custom FinOps insights dashboards',
            'Daily FOCUS cost exports for every subscription with 12 months of history, loaded into Fabric automatically every day',
            'Azure Advisor and Azure Resource Graph savings recommendations, FinOps workbooks and an AI agent connection',
            'Health checks that verify every component and every dashboard query; safe to re-run to update, repair or add subscriptions')) {
        Write-Wrapped $feature -Prefix '  - ' -PrefixColor Cyan -Color Gray
    }
    Write-Host ''
    Write-Host '  DISCLAIMER' -ForegroundColor Yellow
    Write-Wrapped ('This is not a Microsoft product, and it is not owned, published or supported by Microsoft. It is a custom ' +
        'utility developed to help Azure customers deploy and run a private FinOps workspace on Microsoft Fabric.') -Color Gray
    Write-Host ''
    foreach ($term in @(
            'It is provided "as is", without warranty or guarantee of any kind, express or implied, and without support. Use it at your own risk.',
            'The customer is solely responsible for reviewing and testing it before use, for how it is used, and for the Azure resources it creates and their cost (for example the Microsoft Fabric capacity, storage, Data Factory, private endpoints and NAT Gateway).',
            'It creates and changes Azure resources, role assignments, Cost Management exports and a Microsoft Fabric workspace in the subscriptions, resource groups and virtual network you choose.',
            'Prices it shows are list-price estimates; actual charges depend on your agreement and usage.')) {
        Write-Wrapped $term -Prefix '  - ' -Color Gray
    }
    Write-Host ''
    Write-Wrapped ('When you answer Yes, the utility relaxes the PowerShell execution policy for this window only (nothing is ' +
        'saved), checks the tools it needs on this computer, installs any that are missing and starts.') -Color Gray
    Write-Host ''
}

function Confirm-UtilityDisclaimer {
    # True when the user accepts the disclaimer (or passed -AcceptDisclaimer); a session that cannot ask stops.
    if ($AcceptDisclaimer) {
        Write-Host '  Disclaimer accepted (-AcceptDisclaimer).' -ForegroundColor DarkGray
        return $true
    }
    if (-not (Test-CanPrompt)) {
        throw 'This session cannot ask for confirmation. Read the disclaimer above, then run the utility again with -AcceptDisclaimer to accept it.'
    }
    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
        [System.Management.Automation.Host.ChoiceDescription]::new('&Yes', 'Accept the disclaimer, check this computer, install what is missing and start.')
        [System.Management.Automation.Host.ChoiceDescription]::new('&No', 'Stop now. Nothing is installed, created or changed.')
    )
    return $Host.UI.PromptForChoice('', 'Would you like to continue?', $choices, 1) -eq 0
}

function Write-CheckLine([string] $State, [string] $Text) {
    $label = switch ($State) { 'ok' { '[OK]  ' } 'warn' { '[WARN]' } 'fail' { '[FAIL]' } default { '[..]  ' } }
    $color = switch ($State) { 'ok' { 'Green' } 'warn' { 'Yellow' } 'fail' { 'Red' } default { 'Gray' } }
    Write-Host "  $label " -ForegroundColor $color -NoNewline
    Write-Host $Text -ForegroundColor Gray
}

function Test-MinimumVersion([string] $Version, [string] $Minimum) {
    $match = [regex]::Match([string]$Version, '\d+(\.\d+){1,3}')
    return $match.Success -and [version]$match.Value -ge [version]$Minimum
}

function Update-SessionPath {
    # Picks up programs installed while this window is open (installers only change the saved PATH).
    $saved = @([Environment]::GetEnvironmentVariable('Path', 'Machine'), [Environment]::GetEnvironmentVariable('Path', 'User')) -join ';'
    $env:PATH = (@($env:PATH -split ';') + @($saved -split ';') | Where-Object { $_ } | Select-Object -Unique) -join ';'
}

function Find-PowerShell7 {
    # Path of PowerShell 7.2 or later on this computer, or $null.
    $candidates = @(
        @(Get-Command pwsh -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
        (Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe')
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
    foreach ($candidate in $candidates) {
        $version = [string](& $candidate -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>$null)
        if (Test-MinimumVersion $version '7.2') { return $candidate }
    }
    return $null
}

function ConvertTo-ForwardedParameters([System.Collections.IDictionary] $Bound) {
    # Script parameters for a new PowerShell process (Export-Clixml): switches become booleans.
    $forward = @{}
    foreach ($key in $Bound.Keys) {
        $value = $Bound[$key]
        $forward[$key] = if ($value -is [System.Management.Automation.SwitchParameter]) { $value.IsPresent } else { $value }
    }
    return $forward
}

function Get-RelaunchCommand([string] $ArgumentFile, [string] $ScriptPath) {
    # The command PowerShell 7 runs: read the parameters, delete their file, run this script with them.
    $quote = { param([string] $Text) "'" + $Text.Replace("'", "''") + "'" }
    return ('& {{ $p = Import-Clixml -LiteralPath {0}; Remove-Item -LiteralPath {0} -Force; try {{ & {1} @p; exit 0 }} catch {{ exit 1 }} }}' -f (& $quote $ArgumentFile), (& $quote $ScriptPath))
}

function Start-UtilityInPowerShell7 {
    <# Windows PowerShell 5.1 (or PowerShell 7.0/7.1): the utility runs in PowerShell 7.2 or later. Uses the one on this
       computer, or installs it with winget once the disclaimer is accepted, then runs this script there with the same
       parameters in this console window. Returns the exit code. #>
    $pwsh = Find-PowerShell7
    $forward = ConvertTo-ForwardedParameters $script:BoundParameters
    if ($pwsh) { Write-Host "  Starting the utility in PowerShell 7 ($pwsh)..." -ForegroundColor DarkGray }
    else {
        Write-Banner
        Write-Disclaimer
        if (-not (Confirm-UtilityDisclaimer)) {
            Write-Host '  Stopped. Nothing was installed, created or changed.' -ForegroundColor Yellow
            return 0
        }
        Write-Host ''
        Write-Host '  Checking what the utility needs on this computer' -ForegroundColor White
        Write-CheckLine 'info' "Windows PowerShell $($PSVersionTable.PSVersion): the utility needs PowerShell 7.2 or later. Installing PowerShell 7 with winget (Windows may ask for permission)..."
        if (Get-Command winget -ErrorAction SilentlyContinue) {
            $null = & winget install --exact --id Microsoft.PowerShell --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
            Update-SessionPath
            $pwsh = Find-PowerShell7
        }
        if (-not $pwsh) {
            Write-CheckLine 'fail' 'PowerShell 7 could not be installed automatically.'
            throw 'Install PowerShell 7 (https://aka.ms/powershell), then run the utility with pwsh.'
        }
        Write-CheckLine 'ok' "PowerShell 7 installed: $pwsh"
        $forward['AcceptDisclaimer'] = $true
    }
    $argumentFile = Join-Path ([IO.Path]::GetTempPath()) ('azure-finops-utility-' + [guid]::NewGuid().ToString('N') + '.xml')
    $forward | Export-Clixml -LiteralPath $argumentFile
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes((Get-RelaunchCommand -ArgumentFile $argumentFile -ScriptPath $PSCommandPath)))
    $process = Start-Process -FilePath $pwsh -ArgumentList @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded) -NoNewWindow -Wait -PassThru
    return $process.ExitCode
}

function Set-ProcessExecutionPolicy {
    # Bypass for this window only, so the scripts of the utility (such as the dashboard builder) run without prompts.
    if (-not $IsWindows) { return 'not used on this platform' }
    $effective = [string](Get-ExecutionPolicy)
    if ($effective -in 'Bypass', 'Unrestricted') { return $effective }
    try {
        Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force -ErrorAction Stop
        return 'Bypass for this PowerShell window only (not saved)'
    }
    catch { return "$effective, kept: $($_.Exception.Message)" }
}

function Install-AzureCli {
    # Installs the Azure CLI: winget on Windows, else the Azure CLI ZIP package for this user (no administrator rights).
    if (-not $IsWindows) { throw 'The Azure CLI is not installed. Install it (https://aka.ms/azcli) and run the utility again.' }
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        Write-CheckLine 'info' 'Azure CLI not found: installing it with winget (Microsoft.AzureCLI). Windows may ask for permission...'
        $null = & winget install --exact --id Microsoft.AzureCLI --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        Update-SessionPath
        if (Get-Command az -ErrorAction SilentlyContinue) { return 'winget' }
    }
    Write-CheckLine 'info' 'Installing the Azure CLI ZIP package for your user (no administrator rights needed)...'
    $folder = Join-Path $env:LOCALAPPDATA 'Programs\AzureCLI'
    $zip = Join-Path ([IO.Path]::GetTempPath()) ('azure-cli-' + [guid]::NewGuid().ToString('N') + '.zip')
    try {
        Invoke-WebRequest -Uri 'https://aka.ms/installazurecliwindowszipx64' -OutFile $zip -UseBasicParsing
        Expand-Archive -LiteralPath $zip -DestinationPath $folder -Force
    }
    finally { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
    $az = Get-ChildItem -Path $folder -Filter 'az.cmd' -Recurse -File | Select-Object -First 1
    if (-not $az) { throw "The Azure CLI package has no az.cmd ($folder). Install the Azure CLI (https://aka.ms/azcli) and run the utility again." }
    $userPath = [string][Environment]::GetEnvironmentVariable('Path', 'User')
    if (@($userPath -split ';') -notcontains $az.DirectoryName) {
        [Environment]::SetEnvironmentVariable('Path', ((@($userPath -split ';') + $az.DirectoryName | Where-Object { $_ }) -join ';'), 'User')
    }
    $env:PATH = "$env:PATH;$($az.DirectoryName)"
    return 'zip'
}

function Get-AzureCliVersion {
    $result = Invoke-AzCli -Arguments @('version', '--output', 'json') -AllowFailure
    if ($result.ExitCode -ne 0) { return '' }
    try { return [string](Get-Value ($result.StdOut | ConvertFrom-Json) 'azure-cli' '') } catch { return '' }
}

function Test-UtilityEndpoints {
    # Names of the cloud endpoints that give no answer at all (any HTTP status counts as an answer).
    $endpoints = [ordered]@{
        'Azure Resource Manager' = 'https://management.azure.com/'
        'Microsoft Entra ID'     = 'https://login.microsoftonline.com/'
        'Microsoft Fabric'       = 'https://api.fabric.microsoft.com/'
    }
    $silent = foreach ($name in $endpoints.Keys) {
        try { $null = Invoke-WebRequest -Uri $endpoints[$name] -Method Head -TimeoutSec 10 -SkipHttpErrorCheck -UseBasicParsing -ErrorAction Stop }
        catch { $name }
    }
    return @($silent)
}

function Invoke-UtilityPrerequisites {
    <# Checks what the utility needs on this computer and installs what is missing: PowerShell 7.2+ (already running),
       the execution policy for this window, the Azure CLI 2.60+ (installed or updated with winget, or the per-user ZIP
       package), the Azure CLI sign-in, internet access to Azure and Fabric, and the utility's own files. #>
    Write-Host ''
    Write-Host '  Checking what the utility needs on this computer' -ForegroundColor White
    Write-CheckLine 'ok' ('PowerShell {0} ({1})' -f $PSVersionTable.PSVersion, [System.Runtime.InteropServices.RuntimeInformation]::OSDescription.Trim())
    $policy = Set-ProcessExecutionPolicy
    Write-CheckLine $(if ($policy -match '^(Bypass|Unrestricted|not used)') { 'ok' } else { 'warn' }) "Execution policy: $policy"
    Write-CheckLine 'ok' 'PowerShell modules: nothing to install (the utility needs only PowerShell 7 and the Azure CLI, no Az modules)'
    $installed = ''
    if (-not (Get-Command az -ErrorAction SilentlyContinue)) { $installed = Install-AzureCli }
    $azCommand = Get-Command az -ErrorAction SilentlyContinue
    if (-not $azCommand) {
        Write-CheckLine 'fail' 'Azure CLI: not installed'
        throw 'The Azure CLI could not be installed. Install it (https://aka.ms/azcli) and run the utility again.'
    }
    $azVersion = Get-AzureCliVersion
    if (-not (Test-MinimumVersion $azVersion '2.60') -and $IsWindows -and (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-CheckLine 'info' "Azure CLI $azVersion is older than 2.60: updating it with winget (Windows may ask for permission)..."
        $null = & winget upgrade --exact --id Microsoft.AzureCLI --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        Update-SessionPath
        $azVersion = Get-AzureCliVersion
        $installed = 'updated'
    }
    if (-not (Test-MinimumVersion $azVersion '2.60')) {
        Write-CheckLine 'fail' "Azure CLI $azVersion ($($azCommand.Source)): version 2.60 or later is needed"
        throw "Update the Azure CLI to 2.60 or later ('az upgrade' or https://aka.ms/azcli) and run the utility again."
    }
    $how = switch ($installed) { 'winget' { ', installed now' } 'zip' { ', installed now for your user' } 'updated' { ', updated now' } default { '' } }
    Write-CheckLine 'ok' "Azure CLI $azVersion$how ($($azCommand.Source)) - sign-in and tokens for Azure, Microsoft Fabric and the eventhouse"
    $account = Invoke-AzCli -Arguments @('account', 'show', '--output', 'json') -AllowFailure
    if ($account.ExitCode -eq 0) {
        $signedIn = $account.StdOut | ConvertFrom-Json
        Write-CheckLine 'ok' "Azure sign-in: $(Get-Value $signedIn 'user.name' '') (tenant $(Get-Value $signedIn 'tenantId' ''))"
    }
    else { Write-CheckLine 'info' 'Azure sign-in: not signed in yet; the pre-flight checks open the Azure sign-in' }
    $silent = @(Test-UtilityEndpoints)
    if ($silent.Count) { Write-CheckLine 'warn' "Internet access: no answer from $($silent -join ', ') (proxy or firewall?); the pre-flight checks will tell more" }
    else { Write-CheckLine 'ok' 'Internet access: Azure Resource Manager, Microsoft Entra ID and Microsoft Fabric answer' }
    $templates = @($TemplateParameterFile, (Join-Path $PSScriptRoot 'modules/private-endpoints.json'), (Join-Path $PSScriptRoot 'modules/private-dns-zones.json'))
    $missingTemplates = @($templates | Where-Object { -not (Test-Path -LiteralPath $_) })
    $dashboards = @(if (Test-Path $InsightsDashboardFolder) { Get-ChildItem -Path $InsightsDashboardFolder -Filter '*.json' -File }).Count + [int](Test-Path $DashboardFile)
    $hubFiles = @($TemplateFile, $DashboardFile, $WorkbooksTemplateFile) + @(Get-ChildItem -Path $FabricSetupScriptFolder -Filter '*.kql' -File -ErrorAction SilentlyContinue | ForEach-Object FullName)
    $download = if (@($hubFiles | Where-Object { -not (Test-Path -LiteralPath $_) }).Count -or @($hubFiles).Count -lt 5) { '; missing release files are downloaded and verified in the pre-flight checks' } else { '' }
    if ($missingTemplates.Count) {
        Write-CheckLine 'fail' "Utility files missing: $($missingTemplates -join ', ')"
        throw 'Some files of the utility are missing. Copy the complete utility folder and run it again.'
    }
    Write-CheckLine 'ok' "Utility files: hub template, Fabric database scripts, $dashboards dashboards, workbooks, private endpoint and DNS templates$download"
}
#endregion

#region Completion summary
function Get-DataArrivalEstimate([int] $Scopes, [int] $Months) {
    # Measured on test deployments: exports take about 20 minutes, then Fabric loads one scope-month at a time in about 2.5 minutes.
    $minutes = 20 + [Math]::Ceiling([Math]::Max(1, $Scopes) * [Math]::Max(1, $Months) * 2.5)
    if ($minutes -lt 60) { return 'up to about {0} minutes' -f ([Math]::Ceiling($minutes / 5) * 5) }
    $hours = [Math]::Ceiling($minutes / 30) / 2
    if ($hours -lt 48) { return 'up to about {0} hour{1}' -f $hours, $(if ($hours -eq 1) { '' } else { 's' }) }
    return 'up to about {0} days' -f ([Math]::Ceiling($minutes / 720) / 2)
}

function Write-CompletionSummary($Checks, [TimeSpan] $Duration, $Links, [string[]] $Notes, [int] $ExportScopes, [int] $Months, [string] $ScopeLabel = 'subscription(s)') {
    $passed = @($Checks | Where-Object Pass).Count
    $total = @($Checks).Count
    $ready = $passed -eq $total
    Write-Host ''
    Write-Rule
    Write-Host ('    {0,-56}{1,35}' -f $(if ($ready) { 'AZURE FINOPS WORKSPACE IS READY' } else { 'AZURE FINOPS WORKSPACE DEPLOYED WITH WARNINGS' }), "$passed of $total checks passed") -ForegroundColor $(if ($ready) { 'Green' } else { 'Yellow' })
    Write-Host ('    Deployed in {0:N0} minutes' -f $Duration.TotalMinutes) -ForegroundColor Gray
    Write-Rule
    foreach ($name in $Links.Keys) {
        Write-Host ('    {0,-44}' -f $name) -ForegroundColor Gray -NoNewline
        Write-Host $Links[$name] -ForegroundColor White
    }
    if ($Notes) {
        Write-Host ''
        foreach ($note in $Notes) { Write-Info $note }
    }
    if ($script:Warnings.Count -gt 0) { Write-Host "    Completed with $($script:Warnings.Count) warning(s) - see above." -ForegroundColor Yellow }
    Write-Rule '-' 'DarkGray'
    Write-Host '    PLEASE NOTE: the dashboards fill up gradually' -ForegroundColor Yellow
    if ($ExportScopes -gt 0) {
        Write-Paragraph (('Data can take some time to appear in the dashboards. How long depends on the amount of cost data and the ' +
                'number of subscriptions: Cost Management first prepares the exports (about 15-30 minutes), then Microsoft ' +
                'Fabric loads the data one month at a time for each subscription (about 2-3 minutes each). For this deployment ' +
                '({0} {1}, {2} month(s) each) expect the first data within about 30-60 minutes; loading the full history takes ' +
                '{3}. After that, new costs arrive automatically every day.') -f $ExportScopes, $ScopeLabel, $Months, (Get-DataArrivalEstimate -Scopes $ExportScopes -Months $Months))
    }
    else { Write-Paragraph 'No cost exports were created in this run, so no data is loaded yet. Data appears once Cost Management exports write to the hub storage.' }
    Write-Rule
}
#endregion

#region Generic helpers
function Get-Value {
    param($Object, [string] $Path, $Default = $null)
    $current = $Object
    foreach ($segment in $Path.Split('.')) {
        if ($null -eq $current) { return $Default }
        if ($current -is [System.Collections.IDictionary]) {
            if (-not $current.Contains($segment)) { return $Default }
            $current = $current[$segment]
        }
        else {
            $property = $current.PSObject.Properties[$segment]
            if (-not $property) { return $Default }
            $current = $property.Value
        }
    }
    if ($null -eq $current) { return $Default }
    return $current
}

function Invoke-AzCli {
    param([Parameter(Mandatory)][string[]] $Arguments, [switch] $AllowFailure)
    $ErrorActionPreference = 'Continue'
    $output = & az @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    $stdout = (@($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n").Trim()
    $stderr = (@($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { $_.ToString() }) -join "`n").Trim()
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw "az $($Arguments[0]) $($Arguments[1]) failed (exit code $exitCode): $stderr"
    }
    return [pscustomobject]@{ ExitCode = $exitCode; StdOut = $stdout; StdErr = $stderr }
}

function Test-NetworkError([string] $Message) {
    # Name-resolution and connection failures never reached the service, so retrying them is safe.
    return $Message -match 'No such host is known|Name or service not known|nodename nor servname|NameResolutionError|Failed to resolve|getaddrinfo|No connection could be made|network is unreachable|host is unreachable|connection attempt failed|Failed to establish a new connection|ServerOrProxyNotFound|server or proxy was not found'
}

function Get-AccessToken([string] $Resource) {
    $cached = $script:TokenCache[$Resource]
    if ($cached -and $cached.ExpiresOn -gt [DateTimeOffset]::UtcNow.AddMinutes(5)) { return $cached.Token }
    for ($attempt = 1; ; $attempt++) {
        $result = Invoke-AzCli -Arguments @('account', 'get-access-token', '--resource', $Resource, '--tenant', $script:TenantId, '--output', 'json') -AllowFailure
        if ($result.ExitCode -eq 0) { break }
        $network = Test-NetworkError $result.StdErr
        $limit = if ($network) { 10 } elseif ($result.StdErr -match 'AADSTS|az login|interaction_required|invalid_grant') { 1 } else { 3 }
        if ($attempt -ge $limit) {
            if ($network) { throw "Could not reach Microsoft Entra ID to get an access token for $Resource. Check this computer's network connection (DNS, VPN or proxy). Details: $($result.StdErr)" }
            throw "Could not get an access token for $Resource. Sign in again with 'az login --tenant $script:TenantId'. Details: $($result.StdErr)"
        }
        Write-Info "Could not get an access token for $Resource$(if ($network) { ' (network problem)' }); retrying in 30 seconds (attempt $($attempt + 1) of $limit)..."
        Start-Sleep -Seconds 30
    }
    $tokenInfo = $result.StdOut | ConvertFrom-Json
    $epoch = Get-Value $tokenInfo 'expires_on'
    $expiresOn = if ($epoch) { [DateTimeOffset]::FromUnixTimeSeconds([long]$epoch) } else { [DateTimeOffset]::UtcNow.AddMinutes(30) }
    $script:TokenCache[$Resource] = @{ Token = $tokenInfo.accessToken; ExpiresOn = $expiresOn }
    return $tokenInfo.accessToken
}

function Get-TokenClaims([string] $Resource) {
    $payload = (Get-AccessToken $Resource).Split('.')[1].Replace('-', '+').Replace('_', '/')
    switch ($payload.Length % 4) { 2 { $payload += '==' } 3 { $payload += '=' } }
    return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json
}

function Get-ErrorText($Content) {
    # ARM ({error:{code,message}}), Fabric ({errorCode,message}) and Kusto ({error:{code,@message}}) error bodies.
    if ($null -eq $Content) { return '' }
    if ($Content -is [string]) { return $Content }
    $inner = Get-Value $Content 'error' $Content
    if ($inner -is [string]) { return $inner }
    $code = Get-Value $inner 'code' (Get-Value $inner 'errorCode' '')
    $message = Get-Value $inner '@message' (Get-Value $inner 'message' '')
    if ($code -or $message) { return "$code $message".Trim() }
    return ($Content | ConvertTo-Json -Depth 10 -Compress)
}

function Invoke-Arm {
    <# Calls ARM (or any Entra-protected REST API) with retries for throttling and transient errors. #>
    param(
        [ValidateSet('GET', 'PUT', 'POST', 'PATCH', 'DELETE')][string] $Method = 'GET',
        [Parameter(Mandatory)][string] $Path,
        $Body,
        [string] $Resource = $script:ArmResource,
        [int[]] $OkStatus = @(200, 201, 202, 204),
        [switch] $AllowNotFound,
        [switch] $RetryOnConflict,
        [int] $MaxAttempts = 8,
        [int] $TimeoutSec = 300
    )
    $uri = if ($Path -match '^https://') { $Path } else { "$script:ArmUrl$Path" }
    $payload = $null
    if ($null -ne $Body) { $payload = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 50 -Compress } }
    for ($attempt = 1; ; $attempt++) {
        $request = @{
            Method             = $Method
            Uri                = $uri
            Headers            = @{ Authorization = "Bearer $(Get-AccessToken $Resource)" }
            SkipHttpErrorCheck = $true
            TimeoutSec         = $TimeoutSec
        }
        if ($null -ne $payload) {
            $request.Body = [Text.Encoding]::UTF8.GetBytes($payload)
            $request.ContentType = 'application/json'
        }
        try { $response = Invoke-WebRequest @request }
        catch {
            $message = $_.Exception.Message
            $network = Test-NetworkError $message
            $limit = if ($network) { [Math]::Max($MaxAttempts, 20) } else { $MaxAttempts }
            if ($attempt -ge $limit) {
                if ($network) { throw "Could not reach $(([uri]$uri).Host) for about $([Math]::Round(($limit - 1) / 2)) minutes ($message). Check this computer's network connection (DNS, VPN or proxy)." }
                throw "Request $Method $uri failed: $message"
            }
            $wait = if ($network) { 30 } else { [Math]::Min(60, 5 * $attempt) }
            if ($network) { Write-Info "Network problem reaching $(([uri]$uri).Host) ($message); retrying in $wait seconds (attempt $($attempt + 1) of $limit)..." }
            Start-Sleep -Seconds $wait
            continue
        }
        $status = [int]$response.StatusCode
        $content = $null
        if ($response.Content) {
            $raw = if ($response.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($response.Content) } else { [string]$response.Content }
            if ($raw.Trim()) { try { $content = $raw | ConvertFrom-Json -Depth 100 } catch { $content = $raw } }
        }
        if ($OkStatus -contains $status) {
            return [pscustomobject]@{ StatusCode = $status; Content = $content; Headers = $response.Headers }
        }
        if ($status -eq 404 -and $AllowNotFound) { return $null }
        if ($status -eq 401 -and $null -eq $content -and $attempt -lt [Math]::Min($MaxAttempts, 4)) {
            # Cost Management intermittently answers authorized calls with an empty 401; retry with a fresh token.
            $script:TokenCache.Remove($Resource)
            Write-Verbose "HTTP 401 without details for $Method $uri - retrying (attempt $attempt)."
            Start-Sleep -Seconds (5 * $attempt)
            continue
        }
        if ($status -eq 409 -and $RetryOnConflict -and $attempt -lt $MaxAttempts) {
            Write-Verbose "HTTP 409 for $Method $uri (resource busy) - retrying in 30 seconds."
            Start-Sleep -Seconds 30
            continue
        }
        if (($status -eq 429 -or $status -ge 500) -and $attempt -lt $MaxAttempts) {
            $wait = if ($status -eq 429) { 60 } else { [Math]::Min(120, 10 * $attempt) }
            $retryAfter = $response.Headers['Retry-After']
            if ($retryAfter) {
                $seconds = 0
                if ([int]::TryParse(@($retryAfter)[0], [ref]$seconds) -and $seconds -gt 0) { $wait = [Math]::Min(300, $seconds + 1) }
            }
            Write-Verbose "HTTP $status for $Method $uri - retrying in $wait seconds (attempt $attempt of $MaxAttempts)."
            Start-Sleep -Seconds $wait
            continue
        }
        $exception = [System.Exception]::new("HTTP $status for $Method $uri : $(Get-ErrorText $content)")
        $exception.Data['StatusCode'] = $status
        $exception.Data['Content'] = $content
        throw $exception
    }
}

function Get-ArmList([string] $Path) {
    $items = [System.Collections.Generic.List[object]]::new()
    $next = $Path
    while ($next) {
        $page = (Invoke-Arm -Path $next).Content
        foreach ($item in @(Get-Value $page 'value' @())) { $items.Add($item) }
        $next = Get-Value $page 'nextLink'
    }
    return $items.ToArray()
}

function Invoke-ResourceGraph([string] $Query) {
    $rows = [System.Collections.Generic.List[object]]::new()
    $skipToken = $null
    do {
        $body = @{ query = $Query; options = @{ resultFormat = 'objectArray' } }
        if ($skipToken) { $body.options['$skipToken'] = $skipToken }
        $page = (Invoke-Arm -Method POST -Path '/providers/Microsoft.ResourceGraph/resources?api-version=2022-10-01' -Body $body).Content
        foreach ($row in @(Get-Value $page 'data' @())) { $rows.Add($row) }
        $skipToken = Get-Value $page '$skipToken'
    } while ($skipToken)
    return $rows.ToArray()
}

function New-DeterministicGuid([string] $Seed) {
    $hash = [System.Security.Cryptography.MD5]::HashData([Text.Encoding]::UTF8.GetBytes($Seed.ToLowerInvariant()))
    return [guid]::new($hash).ToString()
}

function ConvertTo-Minified([string] $Json) {
    $options = [System.Text.Json.JsonSerializerOptions]::new()
    $options.Encoder = [System.Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
    return [System.Text.Json.Nodes.JsonNode]::Parse($Json).ToJsonString($options)
}

function Test-CidrOverlap([string] $A, [string] $B) {
    $toRange = {
        param([string] $Cidr)
        $parts = $Cidr.Split('/')
        $bytes = [System.Net.IPAddress]::Parse($parts[0]).GetAddressBytes()
        $ip = [double]$bytes[0] * 16777216 + [double]$bytes[1] * 65536 + [double]$bytes[2] * 256 + [double]$bytes[3]
        $size = [Math]::Pow(2, 32 - [int]$parts[1])
        $start = [Math]::Floor($ip / $size) * $size
        return @($start, ($start + $size - 1))
    }
    $ra = & $toRange $A
    $rb = & $toRange $B
    return ($ra[0] -le $rb[1]) -and ($rb[0] -le $ra[1])
}

function ConvertTo-ToolkitVersion([string] $Value) {
    # Toolkit versions look like 15, v15, 15.0 or 15.0-dev.
    $match = [regex]::Match([string]$Value, '(\d+)(?:\.(\d+))?')
    if (-not $match.Success) { return $null }
    return [version]::new([int]$match.Groups[1].Value, $(if ($match.Groups[2].Success) { [int]$match.Groups[2].Value } else { 0 }))
}

function Get-ToolkitTemplateVersion([string] $Path) {
    # Bicep stores loadTextContent('ftkver.txt') in "$fxv#N" variables; the toolkit version is the most frequent value.
    $text = Get-Content -Path $Path -Raw
    $versions = @([regex]::Matches($text, '"\$fxv#\d+"\s*:\s*"(\d+\.\d+(?:-[0-9A-Za-z.]+)?)"') | ForEach-Object { $_.Groups[1].Value })
    if ($versions.Count -eq 0) { return '' }
    return [string]@($versions | Group-Object | Sort-Object Count -Descending)[0].Name
}

function Get-FileSha256([string] $Path) { return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToUpperInvariant() }

function Save-ToolkitAsset($Asset, [string] $Target) {
    # Downloads one release file (or extracts it from a release zip) and checks the pinned SHA-256 hashes.
    $temp = Join-Path ([IO.Path]::GetTempPath()) ("ftk-{0}-{1}" -f [guid]::NewGuid().ToString('N').Substring(0, 8), $Asset.Asset)
    try {
        for ($attempt = 1; ; $attempt++) {
            try {
                Invoke-WebRequest -Uri "$script:ToolkitReleaseUrl/$($Asset.Asset)" -OutFile $temp -TimeoutSec 300 -UserAgent $script:ScriptName
                break
            }
            catch {
                if ($attempt -ge 3) { throw }
                Start-Sleep -Seconds (10 * $attempt)
            }
        }
        $file = $temp
        if ($Asset.Entry) {
            if ((Get-FileSha256 $temp) -ne $Asset.AssetSha256) { throw "$($Asset.Asset) does not match the SHA-256 hash of the FinOps toolkit $script:ToolkitVersion release." }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $zip = [IO.Compression.ZipFile]::OpenRead($temp)
            try {
                $entry = $zip.GetEntry($Asset.Entry)
                if (-not $entry) { throw "$($Asset.Asset) has no $($Asset.Entry)." }
                $file = "$temp.extracted"
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file, $true)
            }
            finally { $zip.Dispose() }
        }
        if ((Get-FileSha256 $file) -ne $Asset.Sha256) { throw "$($Asset.Path) does not match the SHA-256 hash of the FinOps toolkit $script:ToolkitVersion release." }
        New-Item -ItemType Directory -Force -Path (Split-Path $Target -Parent) | Out-Null
        Move-Item -Path $file -Destination $Target -Force
    }
    finally { Remove-Item -Path $temp, "$temp.extracted" -Force -ErrorAction SilentlyContinue }
}

function Initialize-ToolkitAssets {
    <# Makes sure the FinOps toolkit files this run needs exist: missing files are downloaded from the toolkit release
       (hash-checked). Local files that differ from the release are used as they are and reported. #>
    $targets = @{
        'template.json'                                = $TemplateFile
        'finops-hub-dashboard.json'                    = $DashboardFile
        'fabric/finops-hub-fabric-setup-Ingestion.kql' = (Join-Path $FabricSetupScriptFolder 'finops-hub-fabric-setup-Ingestion.kql')
        'fabric/finops-hub-fabric-setup-Hub.kql'       = (Join-Path $FabricSetupScriptFolder 'finops-hub-fabric-setup-Hub.kql')
        'workbooks/azuredeploy.json'                   = $WorkbooksTemplateFile
    }
    $results = foreach ($asset in $script:ToolkitAssets) {
        if (($asset.Path -eq 'finops-hub-dashboard.json' -and $SkipDashboard) -or ($asset.Path -eq 'workbooks/azuredeploy.json' -and $SkipWorkbooks)) { continue }
        $target = $targets[$asset.Path]
        $state = 'release'
        if (-not (Test-Path $target)) {
            Write-Info "Downloading $($asset.Path) from the FinOps toolkit $script:ToolkitVersion release..."
            try { Save-ToolkitAsset -Asset $asset -Target $target }
            catch { throw "Required file not found: $target, and it could not be downloaded from $script:ToolkitReleaseUrl ($($_.Exception.Message)). Copy the FinOps toolkit $script:ToolkitVersion release files to $ToolkitFolder (https://github.com/microsoft/finops-toolkit/releases/tag/v15)." }
            $state = 'downloaded'
        }
        elseif ((Get-FileSha256 $target) -ne $asset.Sha256) { $state = 'local' }
        [pscustomobject]@{ Path = $asset.Path; File = $target; State = $state }
    }
    return @($results)
}

function Get-LatestToolkitRelease {
    # Best effort: anonymous GitHub API calls are rate limited, and the computer may not reach github.com.
    try {
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/microsoft/finops-toolkit/releases/latest' -Headers @{ Accept = 'application/vnd.github+json' } -UserAgent $script:ScriptName -TimeoutSec 20
        return [pscustomobject]@{ Tag = [string]$release.tag_name; Version = (ConvertTo-ToolkitVersion $release.tag_name); Url = [string]$release.html_url }
    }
    catch {
        Write-Verbose "The latest FinOps toolkit release could not be read: $($_.Exception.Message)"
        return $null
    }
}
#endregion

#region Azure helpers
function Test-ArmPermission([string] $Scope, [string] $Action) {
    # Effective permissions of the caller (includes inherited role assignments).
    if (-not $script:PermissionCache.ContainsKey($Scope)) {
        try { $script:PermissionCache[$Scope] = @(Get-ArmList "$Scope/providers/Microsoft.Authorization/permissions?api-version=2022-04-01") }
        catch {
            if ([int]$_.Exception.Data['StatusCode'] -notin 403, 404) { throw }
            $script:PermissionCache[$Scope] = @()
        }
    }
    foreach ($permission in $script:PermissionCache[$Scope]) {
        $allowed = @(Get-Value $permission 'actions' @() | Where-Object { $Action -like $_ }).Count -gt 0
        $denied = @(Get-Value $permission 'notActions' @() | Where-Object { $Action -like $_ }).Count -gt 0
        if ($allowed -and -not $denied) { return $true }
    }
    return $false
}
function Register-Providers([string] $Subscription, [string[]] $Namespaces) {
    $pending = @()
    foreach ($namespace in $Namespaces) {
        $provider = (Invoke-Arm -Path "/subscriptions/$Subscription/providers/$namespace`?api-version=2021-04-01").Content
        if ($provider.registrationState -ne 'Registered') {
            Write-Info "Registering resource provider $namespace in subscription $Subscription..."
            Invoke-Arm -Method POST -Path "/subscriptions/$Subscription/providers/$namespace/register?api-version=2021-04-01" | Out-Null
            $pending += $namespace
        }
    }
    $deadline = (Get-Date).AddMinutes(15)
    foreach ($namespace in $pending) {
        while ((Invoke-Arm -Path "/subscriptions/$Subscription/providers/$namespace`?api-version=2021-04-01").Content.registrationState -ne 'Registered') {
            if ((Get-Date) -gt $deadline) { throw "Resource provider $namespace did not finish registering in subscription $Subscription." }
            Start-Sleep -Seconds 10
        }
    }
}

function Set-ResourceGroup([string] $Subscription, [string] $Name, [string] $RegionName, [hashtable] $ResourceTags, [switch] $MergeTags) {
    $path = "/subscriptions/$Subscription/resourcegroups/$Name`?api-version=2021-04-01"
    $existing = Invoke-Arm -Path $path -AllowNotFound
    if (-not $existing) {
        Invoke-Arm -Method PUT -Path $path -Body @{ location = $RegionName; tags = $ResourceTags } | Out-Null
        Write-Ok "Created resource group $Name ($RegionName)"
        return $RegionName
    }
    if ($MergeTags -and $ResourceTags.Count -gt 0) {
        $body = @{ operation = 'Merge'; properties = @{ tags = $ResourceTags } }
        Invoke-Arm -Method PATCH -Path "/subscriptions/$Subscription/resourceGroups/$Name/providers/Microsoft.Resources/tags/default?api-version=2021-04-01" -Body $body | Out-Null
    }
    return $existing.Content.location
}

function Clear-HubDeploymentScripts([string] $Subscription, [string] $ResourceGroup) {
    # The template's deployment scripts are kept for an hour and are not re-run while they exist, so a redeploy within that hour skips stopping the Data Factory triggers (TriggerEnabledCannotUpdate).
    $scripts = @(Get-ArmList "/subscriptions/$Subscription/resourceGroups/$ResourceGroup/providers/Microsoft.Resources/deploymentScripts?api-version=2023-08-01" |
        Where-Object { (Get-Value $_ 'tags.ftk-tool' '') -eq 'FinOps hubs' -and (Get-Value $_ 'properties.provisioningState' '') -in 'Succeeded', 'Failed', 'Canceled' })
    foreach ($deploymentScript in $scripts) { Invoke-Arm -Method DELETE -Path "$($deploymentScript.id)?api-version=2023-08-01" -AllowNotFound | Out-Null }
    if ($scripts.Count -gt 0) { Write-Info "Removed $($scripts.Count) finished FinOps hub deployment script record(s) so the template runs its trigger steps again." }
}

function Invoke-GroupDeployment {
    <# Runs an ARM group deployment through REST, streams progress, retries transient failures, returns outputs. #>
    param(
        [string] $Subscription,
        [string] $ResourceGroup,
        [string] $NamePrefix,
        [string] $TemplateJson,
        [hashtable] $Parameters,
        [int] $MaxAttempts = 1,
        [int] $TimeoutMinutes = 180,
        [switch] $ShowNestedProgress,
        [switch] $ResumeRunning,
        [scriptblock] $BeforeAttempt
    )
    $parameterObject = [ordered]@{}
    foreach ($key in $Parameters.Keys) { $parameterObject[$key] = @{ value = $Parameters[$key] } }
    $parametersJson = $parameterObject | ConvertTo-Json -Depth 50 -Compress
    $body = '{"properties":{"mode":"Incremental","template":' + $TemplateJson + ',"parameters":' + $parametersJson + '}}'
    $fatalCodes = @('InvalidTemplate', 'InvalidTemplateDeployment', 'AuthorizationFailed', 'LinkedAuthorizationFailed',
        'RequestDisallowedByPolicy', 'QuotaExceeded', 'SkuNotAvailable', 'LocationNotAvailableForResourceType',
        'StorageAccountAlreadyTaken', 'DeploymentActive', 'InvalidResourceLocation', 'LocationRequired',
        'MissingSubscriptionRegistration', 'SubscriptionNotRegistered', 'ResourceGroupNotFound', 'NameNotAvailable')

    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        $name = '{0}-{1}' -f $NamePrefix, (Get-Date).ToUniversalTime().ToString('yyyyMMddHHmmss')
        $deploymentPath = "/subscriptions/$Subscription/resourcegroups/$ResourceGroup/providers/Microsoft.Resources/deployments/$name"
        $started = [DateTime]::UtcNow
        $running = $null
        if ($ResumeRunning -and $attempt -eq 1) {
            $running = @(Get-ArmList "/subscriptions/$Subscription/resourcegroups/$ResourceGroup/providers/Microsoft.Resources/deployments?api-version=2024-03-01" |
                Where-Object { $_.name -like "$NamePrefix-*" -and $_.properties.provisioningState -notin 'Succeeded', 'Failed', 'Canceled', 'Deleted', 'Deleting' }) | Select-Object -First 1
        }
        if ($running) {
            $name = $running.name
            $deploymentPath = "/subscriptions/$Subscription/resourcegroups/$ResourceGroup/providers/Microsoft.Resources/deployments/$name"
            $started = ([DateTime](Get-Value $running 'properties.timestamp' ([DateTime]::UtcNow))).ToUniversalTime()
            Write-Info "Deployment '$name' is already running (started earlier); waiting for it instead of starting a new one."
        }
        else {
            if ($BeforeAttempt) { & $BeforeAttempt }
            Write-Info "Starting deployment '$name' (attempt $attempt of $MaxAttempts)..."
            try {
                Invoke-Arm -Method PUT -Path "$deploymentPath`?api-version=2024-03-01" -Body $body -OkStatus 200, 201 -MaxAttempts 4 | Out-Null
            }
            catch {
                $content = $_.Exception.Data['Content']
                $code = Get-Value $content 'error.code'
                $details = @(Get-Value $content 'error.details' @()) | ForEach-Object { "$(Get-Value $_ 'code'): $(Get-Value $_ 'message')" }
                throw "Deployment '$name' was rejected ($code): $(Get-ErrorText $content) $($details -join ' | ')"
            }
        }

        $lastLine = ''
        $lastPrint = [DateTime]::MinValue
        do {
            Start-Sleep -Seconds 30
            $deployment = (Invoke-Arm -Path "$deploymentPath`?api-version=2024-03-01").Content
            $state = $deployment.properties.provisioningState
            $elapsed = [DateTime]::UtcNow - $started
            $line = "state: $state"
            if ($ShowNestedProgress) {
                $nested = @(Get-ArmList "/subscriptions/$Subscription/resourcegroups/$ResourceGroup/providers/Microsoft.Resources/deployments?api-version=2024-03-01" |
                    Where-Object { $_.name -ne $name -and ([DateTime](Get-Value $_ 'properties.timestamp' ([DateTime]::MinValue))).ToUniversalTime() -ge $started.AddMinutes(-1) })
                $running = @($nested | Where-Object { $_.properties.provisioningState -notin 'Succeeded', 'Failed', 'Canceled' })
                $succeeded = @($nested | Where-Object { $_.properties.provisioningState -eq 'Succeeded' }).Count
                $failed = @($nested | Where-Object { $_.properties.provisioningState -eq 'Failed' }).Count
                $line = "state: $state | nested: $succeeded succeeded, $($running.Count) running, $failed failed"
                if ($running.Count -gt 0) { $line += ' | running: ' + ((@($running | Select-Object -First 4 | ForEach-Object name)) -join ', ') }
            }
            if ($line -ne $lastLine -or ([DateTime]::UtcNow - $lastPrint).TotalMinutes -ge 5) {
                Write-Info ("[{0:hh\:mm\:ss}] {1}" -f $elapsed, $line)
                $lastLine = $line
                $lastPrint = [DateTime]::UtcNow
            }
            if ($elapsed.TotalMinutes -gt $TimeoutMinutes) { throw "Deployment '$name' did not finish within $TimeoutMinutes minutes." }
        } while ($state -notin 'Succeeded', 'Failed', 'Canceled')

        if ($state -eq 'Succeeded') {
            Write-Ok ("Deployment '{0}' succeeded in {1:hh\:mm\:ss}" -f $name, ([DateTime]::UtcNow - $started))
            return [pscustomobject]@{ Name = $name; Outputs = (Get-Value $deployment 'properties.outputs') }
        }

        $failures = @(Get-DeploymentFailures -DeploymentPath $deploymentPath)
        $topError = Get-Value $deployment 'properties.error'
        Write-Host "    Deployment '$name' $state. Errors:" -ForegroundColor Red
        if ($failures.Count -eq 0 -and $topError) { Write-Host "      - $(Get-ErrorText @{ error = $topError })" -ForegroundColor Red }
        foreach ($failure in $failures) {
            Write-Host "      - [$($failure.Resource)] $($failure.Code): $($failure.Message)" -ForegroundColor Red
            if ($failure.Log) { Write-Host ($failure.Log -replace '(?m)^', '          | ') -ForegroundColor DarkGray }
        }
        $codes = @($failures | ForEach-Object { $_.Code }) + @(Get-Value $topError 'code')
        $fatal = @($codes | Where-Object { $_ -in $fatalCodes })
        if ($fatal.Count -gt 0) { throw "Deployment '$name' failed with a non-transient error ($($fatal -join ', ')). Fix the error above and re-run the script." }
        if ($attempt -lt $MaxAttempts) { Write-Warn "Deployment attempt $attempt failed with transient errors; retrying (deployments are idempotent)." }
    }
    throw "Deployment failed after $MaxAttempts attempt(s). See the errors above."
}

function Get-DeploymentFailures([string] $DeploymentPath, [int] $Depth = 0) {
    $operations = @(Get-ArmList "$DeploymentPath/operations?api-version=2024-03-01")
    foreach ($operation in $operations) {
        if ((Get-Value $operation 'properties.provisioningState') -ne 'Failed') { continue }
        $target = Get-Value $operation 'properties.targetResource'
        $type = Get-Value $target 'resourceType' ''
        $id = Get-Value $target 'id' ''
        if ($type -eq 'Microsoft.Resources/deployments' -and $id -and $Depth -lt 8) {
            Get-DeploymentFailures -DeploymentPath $id -Depth ($Depth + 1)
            continue
        }
        $statusMessage = Get-Value $operation 'properties.statusMessage'
        $errorObject = Get-Value $statusMessage 'error' $statusMessage
        $code = Get-Value $errorObject 'code' (Get-Value $operation 'properties.statusCode' 'Unknown')
        $message = Get-Value $errorObject 'message' ''
        $details = @(Get-Value $errorObject 'details' @())
        if ($details.Count -gt 0) {
            $message += ' ' + ((@($details | ForEach-Object { "$(Get-Value $_ 'code'): $(Get-Value $_ 'message')" })) -join ' | ')
            if ($code -in 'DeploymentFailed', 'ResourceDeploymentFailure') { $code = Get-Value $details[0] 'code' $code }
        }
        $log = $null
        if ($type -eq 'Microsoft.Resources/deploymentScripts' -and $id) {
            try {
                $logText = Get-Value (Invoke-Arm -Path "$id/logs/default?api-version=2023-08-01" -AllowNotFound).Content 'properties.log' ''
                $log = (@($logText -split "`n") | Select-Object -Last 25) -join "`n"
            }
            catch { $log = $null }
        }
        [pscustomobject]@{ Resource = "$type/$(Get-Value $target 'resourceName' '')"; Code = $code; Message = $message.Trim(); Log = $log }
    }
}

function Invoke-TemplateValidation {
    <# Preflight validation by Azure Resource Manager (template, parameters, Azure Policy deny effects) before any
       resource is created. Returns Valid, Fatal (an error the real deployment would hit too) and the error text. #>
    param([string] $Subscription, [string] $ResourceGroup, [string] $TemplateJson, [hashtable] $Parameters)
    $parameterObject = [ordered]@{}
    foreach ($key in $Parameters.Keys) { $parameterObject[$key] = @{ value = $Parameters[$key] } }
    $body = '{"properties":{"mode":"Incremental","template":' + $TemplateJson + ',"parameters":' + ($parameterObject | ConvertTo-Json -Depth 50 -Compress) + '}}'
    $name = '{0}-validate-{1}' -f $script:DeploymentPrefix, (Get-Date).ToUniversalTime().ToString('yyyyMMddHHmmss')
    $response = Invoke-Arm -Method POST -Path "/subscriptions/$Subscription/resourcegroups/$ResourceGroup/providers/Microsoft.Resources/deployments/$name/validate?api-version=2024-03-01" -Body $body -OkStatus 200, 202, 400 -MaxAttempts 4
    $deadline = (Get-Date).AddMinutes(15)
    while ($response.StatusCode -eq 202) {
        $location = [string](@($response.Headers['Location']) | Select-Object -First 1)
        if (-not $location) { break }
        if ((Get-Date) -gt $deadline) { throw 'The template validation did not finish within 15 minutes.' }
        Start-Sleep -Seconds 10
        $response = Invoke-Arm -Path $location -OkStatus 200, 202, 400
    }
    $errorObject = Get-Value $response.Content 'error'
    if ($response.StatusCode -ne 400 -and -not $errorObject) { return [pscustomobject]@{ Valid = $true; Fatal = $false; Codes = @(); Message = '' } }
    if (-not $errorObject) { $errorObject = $response.Content }
    $details = @(Get-Value $errorObject 'details' @())
    $codes = @([string](Get-Value $errorObject 'code' '')) + @($details | ForEach-Object { [string](Get-Value $_ 'code' '') }) | Where-Object { $_ }
    $fatalCodes = @('RequestDisallowedByPolicy', 'InvalidTemplate', 'AuthorizationFailed', 'LinkedAuthorizationFailed', 'InvalidResourceLocation',
        'LocationNotAvailableForResourceType', 'SkuNotAvailable', 'QuotaExceeded', 'MissingSubscriptionRegistration', 'NoRegisteredProviderFound', 'InvalidParameter')
    $message = (@("$(Get-Value $errorObject 'code' ''): $(Get-Value $errorObject 'message' '')") + @($details | ForEach-Object { "$(Get-Value $_ 'code' ''): $(Get-Value $_ 'message' '')" })) -join ' | '
    return [pscustomobject]@{ Valid = $false; Fatal = (@($codes | Where-Object { $_ -in $fatalCodes }).Count -gt 0); Codes = $codes; Message = $message }
}

function New-HubNetworkContent([string] $Name, [string] $RegionName, [string[]] $AddressPrefixes, $Subnets) {
    return [ordered]@{
        type       = 'Microsoft.Network/virtualNetworks'
        name       = $Name
        location   = $RegionName
        properties = [ordered]@{ addressSpace = @{ addressPrefixes = @($AddressPrefixes) }; subnets = @($Subnets) }
    }
}

function Invoke-PolicyRestrictionCheck([string] $Subscription, [string] $ResourceGroup, $Content) {
    # Azure Policy evaluation of a resource before it exists (deny and audit effects, any assignment level).
    $body = @{ resourceDetails = @{ resourceContent = $Content; apiVersion = '2023-11-01'; scope = "/subscriptions/$Subscription/resourceGroups/$ResourceGroup" }; includeAuditEffect = $true }
    $result = (Invoke-Arm -Method POST -Path "/subscriptions/$Subscription/providers/Microsoft.PolicyInsights/checkPolicyRestrictions?api-version=2023-03-01" -Body $body -MaxAttempts 3).Content
    foreach ($evaluation in @(Get-Value $result 'contentEvaluationResult.policyEvaluations' @() | Where-Object { (Get-Value $_ 'evaluationResult' '') -eq 'NonCompliant' })) {
        $name = [string](Get-Value $evaluation 'evaluationDetails.reason' '')
        if (-not $name) { $name = [string](Get-Value $evaluation 'policyInfo.policyAssignmentName' 'unnamed assignment') }
        [pscustomobject]@{
            Key        = ('{0}|{1}|{2}' -f (Get-Value $evaluation 'policyInfo.policyAssignmentId' ''), (Get-Value $evaluation 'policyInfo.policyDefinitionId' ''), (Get-Value $evaluation 'policyInfo.policyDefinitionReferenceId' '')).ToLowerInvariant()
            Name       = $name
            Effect     = [string](Get-Value $evaluation 'policyInfo.policyDefinitionEffect' (Get-Value $evaluation 'effectDetails.policyEffect' ''))
            BuiltIn    = ([string](Get-Value $evaluation 'policyInfo.policyDefinitionName' '')) -eq $script:PrivateSubnetPolicyId
            Assignment = [string](Get-Value $evaluation 'policyInfo.policyAssignmentId' '')
        }
    }
}

function Get-NetworkModePolicy([string] $Subscription, [string] $ResourceGroup, [string] $RegionName, [string] $AddressPrefix) {
    <# Asks Azure Policy whether the hub network may keep default outbound access (VNet mode) in the hub resource group.
       The same network is evaluated with default outbound access on and off: only policies that object to the first
       and not to the second are about outbound access (the built-in 'Subnets should be private' or custom ones). #>
    $subnet = { param([bool] $Open) @{ name = 'script-subnet'; properties = [ordered]@{ addressPrefix = $AddressPrefix; defaultOutboundAccess = $Open } } }
    try {
        $open = @(Invoke-PolicyRestrictionCheck -Subscription $Subscription -ResourceGroup $ResourceGroup -Content (New-HubNetworkContent 'finops-hub-network-check' $RegionName @($AddressPrefix) @(& $subnet $true)))
        $closedKeys = @(Invoke-PolicyRestrictionCheck -Subscription $Subscription -ResourceGroup $ResourceGroup -Content (New-HubNetworkContent 'finops-hub-network-check' $RegionName @($AddressPrefix) @(& $subnet $false)) | ForEach-Object Key)
    }
    catch { return [pscustomobject]@{ Checked = $false; Deny = @(); Audit = @(); Keys = @(); Error = $_.Exception.Message } }
    $entries = @($open | Where-Object { $_.BuiltIn -or $_.Key -notin $closedKeys })
    return [pscustomobject]@{
        Checked = $true
        Deny    = @($entries | Where-Object { $_.Effect -ieq 'Deny' })
        Audit   = @($entries | Where-Object { $_.Effect -ine 'Deny' })
        Keys    = @($entries | ForEach-Object Key)
        Error   = ''
    }
}

function Test-HubNetworkPolicy([string] $Subscription, [string] $ResourceGroup, $Policy) {
    # Evaluates the deployed hub network against the policies that restrict default outbound access; returns the violations.
    $network = @(Get-ArmList "/subscriptions/$Subscription/resourceGroups/$ResourceGroup/providers/Microsoft.Network/virtualNetworks?api-version=2024-05-01" | Where-Object { (Get-Value $_ 'tags.ftk-tool' '') -eq 'FinOps hubs' }) | Select-Object -First 1
    if (-not $network -or @($Policy.Keys).Count -eq 0) { return @() }
    $subnets = @(foreach ($item in @(Get-Value $network 'properties.subnets' @())) {
            $properties = [ordered]@{ addressPrefix = [string](Get-Value $item 'properties.addressPrefix' '') }
            $outbound = Get-Value $item 'properties.defaultOutboundAccess'
            if ($null -ne $outbound) { $properties['defaultOutboundAccess'] = [bool]$outbound }
            @{ name = [string]$item.name; properties = $properties }
        })
    $content = New-HubNetworkContent ([string]$network.name) ([string]$network.location) @(Get-Value $network 'properties.addressSpace.addressPrefixes' @()) $subnets
    return @(Invoke-PolicyRestrictionCheck -Subscription $Subscription -ResourceGroup $ResourceGroup -Content $content | Where-Object { $_.Key -in @($Policy.Keys) })
}

function Get-NatGatewayPrice([string] $RegionName) {
    # Pay-as-you-go list prices of the NAT Gateway (a global meter) and its Standard static public IP (best effort).
    try {
        $retail = 'https://prices.azure.com/api/retail/prices?$filter='
        $nat = @((Invoke-RestMethod -Uri ($retail + [uri]::EscapeDataString("serviceName eq 'NAT Gateway' and priceType eq 'Consumption' and armRegionName eq 'Global' and skuName eq 'Standard'")) -TimeoutSec 20).Items)
        $ip = @((Invoke-RestMethod -Uri ($retail + [uri]::EscapeDataString("serviceName eq 'Virtual Network' and priceType eq 'Consumption' and armRegionName eq '$RegionName' and meterName eq 'Standard IPv4 Static Public IP'")) -TimeoutSec 20).Items) | Select-Object -First 1
        $hourly = @($nat | Where-Object { $_.unitOfMeasure -eq '1 Hour' }) | Select-Object -First 1
        $perGb = @($nat | Where-Object { $_.unitOfMeasure -eq '1 GB' }) | Select-Object -First 1
        if (-not $hourly) { return $null }
        $ipHourly = if ($ip) { [double]$ip.retailPrice } else { 0 }
        return [pscustomobject]@{ PerHour = [double]$hourly.retailPrice + $ipHourly; PerGb = $(if ($perGb) { [double]$perGb.retailPrice } else { 0 }); Currency = [string]$hourly.currencyCode }
    }
    catch {
        Write-Verbose "NAT Gateway prices could not be read: $($_.Exception.Message)"
        return $null
    }
}

function Format-NatGatewayCost($Price) {
    if (-not $Price) { return 'NAT Gateway and public IP charges apply (see Azure pricing)' }
    return '~{0:N3} {1}/hour (~{2:N0} {1}/month) plus {3:N3} {1} per GB processed' -f $Price.PerHour, $Price.Currency, ($Price.PerHour * 730), $Price.PerGb
}

function Get-HubNetworkState([string] $Subscription, [string] $ResourceGroup) {
    <# The hub's own (toolkit-managed) network: Private mode routes the script and Data Explorer subnets through a NAT
       Gateway with default outbound access disabled, VNet mode keeps default outbound access, Public has no network. #>
    $base = "/subscriptions/$Subscription/resourceGroups/$ResourceGroup/providers/Microsoft.Network"
    $network = @(Get-ArmList "$base/virtualNetworks?api-version=2024-05-01" | Where-Object { (Get-Value $_ 'tags.ftk-tool' '') -eq 'FinOps hubs' }) | Select-Object -First 1
    $natGateways = @(Get-ArmList "$base/natGateways?api-version=2024-05-01" | Where-Object { (Get-Value $_ 'tags.ftk-tool' '') -eq 'FinOps hubs' })
    $subnets = @(foreach ($subnet in @(Get-Value $network 'properties.subnets' @())) {
            [pscustomobject]@{
                Name                  = [string]$subnet.name
                DefaultOutboundAccess = Get-Value $subnet 'properties.defaultOutboundAccess'
                NatGateway            = [string](Get-Value $subnet 'properties.natGateway.id' '')
            }
        })
    $mode = if (-not $network) { 'Public' } elseif (@($subnets | Where-Object NatGateway).Count -gt 0) { 'Private' } else { 'VNet' }
    return [pscustomobject]@{
        Mode           = $mode
        VirtualNetwork = [string](Get-Value $network 'name' '')
        Subnets        = $subnets
        NatGateways    = @($natGateways | ForEach-Object { [pscustomobject]@{ Id = [string]$_.id; Name = [string]$_.name; Subnets = @(Get-Value $_ 'properties.subnets' @()).Count; PublicIps = @(Get-Value $_ 'properties.publicIpAddresses' @() | ForEach-Object { [string]$_.id }) } })
    }
}

function Remove-UnusedNatGateway([string] $Subscription, [string] $ResourceGroup) {
    # After a switch from Private to VNet mode the template detaches the NAT Gateway but leaves it (and its public IP) billed.
    $state = Get-HubNetworkState -Subscription $Subscription -ResourceGroup $ResourceGroup
    $removed = foreach ($natGateway in @($state.NatGateways | Where-Object { $_.Subnets -eq 0 })) {
        Wait-ArmAsyncOperation (Invoke-Arm -Method DELETE -Path "$($natGateway.Id)?api-version=2024-05-01" -OkStatus 200, 202, 204 -AllowNotFound -RetryOnConflict)
        foreach ($ipId in $natGateway.PublicIps) { Wait-ArmAsyncOperation (Invoke-Arm -Method DELETE -Path "$($ipId)?api-version=2024-05-01" -OkStatus 200, 202, 204 -AllowNotFound -RetryOnConflict) }
        $natGateway.Name
    }
    return @($removed)
}

function Get-ExistingHub([string] $Subscription, [string] $ResourceGroup) {
    <# The FinOps hub already in the resource group (deployed by version 3, version 4 or the toolkit itself): toolkit
       version, storage account, Data Factory and network mode, or $null when there is none. #>
    if (-not (Invoke-Arm -Path "/subscriptions/$Subscription/resourcegroups/$ResourceGroup`?api-version=2021-04-01" -AllowNotFound)) { return $null }
    $resources = @(Get-ArmList "/subscriptions/$Subscription/resourceGroups/$ResourceGroup/resources?api-version=2021-04-01" | Where-Object { (Get-Value $_ 'tags.ftk-tool' '') -eq 'FinOps hubs' })
    $factory = @($resources | Where-Object { $_.type -eq 'Microsoft.DataFactory/factories' }) | Select-Object -First 1
    if (-not $factory) { return $null }
    $versions = @($resources | ForEach-Object { [string](Get-Value $_ 'tags.ftk-version' '') } | Where-Object { $_ })
    $version = if ($versions.Count) { [string]@($versions | Group-Object | Sort-Object Count -Descending)[0].Name } else { '' }
    $storage = @($resources | Where-Object { $_.type -eq 'Microsoft.Storage/storageAccounts' -and (Get-Value $_ 'kind' '') -eq 'BlockBlobStorage' }) | Select-Object -First 1
    if (-not $storage) { $storage = @($resources | Where-Object { $_.type -eq 'Microsoft.Storage/storageAccounts' }) | Select-Object -First 1 }
    $network = Get-HubNetworkState -Subscription $Subscription -ResourceGroup $ResourceGroup
    return [pscustomobject]@{
        Version         = $version
        DataFactoryName = [string]$factory.name
        StorageName     = [string](Get-Value $storage 'name' '')
        Location        = ConvertTo-RegionName ([string](Get-Value $factory 'location' ''))
        NetworkMode     = $network.Mode
        Network         = $network
    }
}
#endregion

#region Microsoft Fabric helpers
function Invoke-Fabric {
    <# Calls the Fabric REST API (with the retry logic of Invoke-Arm) and waits for long running operations. #>
    param(
        [ValidateSet('GET', 'POST', 'PATCH', 'DELETE')][string] $Method = 'GET',
        [Parameter(Mandatory)][string] $Path,
        $Body,
        [switch] $AllowNotFound,
        [int] $TimeoutMinutes = 20
    )
    $uri = if ($Path -match '^https://') { $Path } else { "$script:FabricApi$Path" }
    $response = Invoke-Arm -Method $Method -Path $uri -Body $Body -Resource $script:FabricResource -AllowNotFound:$AllowNotFound -OkStatus 200, 201, 202
    if (-not $response) { return $null }
    if ($response.StatusCode -ne 202) { return $response.Content }
    $operationUrl = [string](@($response.Headers['Location']) | Select-Object -First 1)
    if (-not $operationUrl) { return $response.Content }
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ($true) {
        $wait = 5
        $retryAfter = 0
        if ([int]::TryParse([string](@($response.Headers['Retry-After']) | Select-Object -First 1), [ref]$retryAfter) -and $retryAfter -gt 0) { $wait = [Math]::Min(60, $retryAfter) }
        Start-Sleep -Seconds $wait
        $response = Invoke-Arm -Path $operationUrl -Resource $script:FabricResource -OkStatus 200, 201, 202
        $status = [string](Get-Value $response.Content 'status' '')
        if ($status -eq 'Succeeded') { break }
        if ($status -in 'Failed', 'Cancelled') { throw "Fabric operation $Method $Path ended with status ${status}: $(Get-ErrorText (Get-Value $response.Content 'error'))" }
        if ((Get-Date) -gt $deadline) { throw "Fabric operation $Method $Path did not finish within $TimeoutMinutes minutes (last status: $status)." }
    }
    try { return (Invoke-Arm -Path "$($operationUrl.TrimEnd('/'))/result" -Resource $script:FabricResource -OkStatus 200 -MaxAttempts 3).Content }
    catch {
        # Some operations have no result document.
        if ([int]$_.Exception.Data['StatusCode'] -in 400, 404) { return $null }
        throw
    }
}

function Get-FabricList([string] $Path) {
    $items = [System.Collections.Generic.List[object]]::new()
    $next = $Path
    while ($next) {
        $page = Invoke-Fabric -Path $next
        foreach ($item in @(Get-Value $page 'value' @())) { $items.Add($item) }
        $next = [string](Get-Value $page 'continuationUri' '')
    }
    return $items.ToArray()
}

function Get-FabricAccessProblem([string] $UserName) {
    try {
        Invoke-Arm -Path "$script:FabricApi/workspaces" -Resource $script:FabricResource -MaxAttempts 3 | Out-Null
        return $null
    }
    catch {
        $status = [int]$_.Exception.Data['StatusCode']
        $code = [string](Get-Value $_.Exception.Data['Content'] 'errorCode' '')
        if ($code -eq 'UserNotLicensed') {
            return "Microsoft Fabric does not recognize a license for $UserName yet (UserNotLicensed). This usually means the account - or the whole tenant - has never used Fabric or Power BI; in such a tenant Azure also refuses to create Fabric capacities ('Tenant ... wasn't recognized by Microsoft Fabric'). Sign in once at https://app.fabric.microsoft.com with this account and accept the prompts (the first sign-in sets up Fabric for the user and the tenant), wait a few minutes and re-run. If Fabric still reports no license, ask your Fabric or Microsoft 365 administrator to allow self-service sign-up or to assign a Fabric (Free) or Power BI license. Nothing was deployed."
        }
        if ($status -eq 401) { return "The Fabric API rejected the sign-in ($code). Run 'az login --tenant $script:TenantId' and re-run. Details: $($_.Exception.Message)" }
        if ($status -eq 403) { return "The Fabric API denied access ($code). A Fabric administrator must allow this identity to use Fabric (for service principals: Fabric admin portal > Tenant settings > Developer settings). Details: $($_.Exception.Message)" }
        return "Could not reach the Fabric API (https://api.fabric.microsoft.com): $($_.Exception.Message)"
    }
}

function Get-FabricSkuUnits([string] $Sku) { return [int]$Sku.Substring(1) }

function Get-FabricRegionSkus([string] $Subscription, [string] $RegionName) {
    # One catalog entry per SKU and region; region display names are normalized to ARM names (West Europe -> westeurope).
    if ($null -eq $script:FabricSkuCatalog) {
        $script:FabricSkuCatalog = @(Get-ArmList "/subscriptions/$Subscription/providers/Microsoft.Fabric/skus?api-version=$script:FabricArmApiVersion" |
            Where-Object { ([string]$_.name) -match '^F\d+$' -and (Get-FabricSkuUnits $_.name) -ge 2 -and @(Get-Value $_ 'restrictions' @()).Count -eq 0 } |
            ForEach-Object {
                $sku = [string]$_.name
                foreach ($region in @(Get-Value $_ 'locations' @())) { [pscustomobject]@{ Sku = $sku; Region = ([string]$region).ToLowerInvariant().Replace(' ', '') } }
            })
    }
    return @($script:FabricSkuCatalog | Where-Object Region -eq $RegionName | ForEach-Object Sku | Sort-Object { Get-FabricSkuUnits $_ } -Unique)
}

function Get-FabricQuota([string] $Subscription, [string] $RegionName) {
    try {
        $usage = @(Get-ArmList "/subscriptions/$Subscription/providers/Microsoft.Fabric/locations/$RegionName/usages?api-version=$script:FabricArmApiVersion" |
            Where-Object { (Get-Value $_ 'name.value' '') -eq 'CapacityQuota' }) | Select-Object -First 1
        if ($usage) { return [pscustomobject]@{ Limit = [int]$usage.limit; Used = [int]$usage.currentValue; Available = [int]$usage.limit - [int]$usage.currentValue } }
    }
    catch { Write-Verbose "Fabric quota for $RegionName could not be read: $($_.Exception.Message)" }
    return $null
}

function Get-FabricRegionProblem([string] $Subscription, [string] $RegionName, [int] $Units = 2) {
    if ($script:PowerBIOnlyFabricRegions -contains $RegionName) { return "$RegionName offers only Power BI in Microsoft Fabric, so it cannot host the eventhouse." }
    if (@(Get-FabricRegionSkus -Subscription $Subscription -RegionName $RegionName).Count -eq 0) { return "Microsoft Fabric capacities are not offered in $RegionName." }
    $quota = Get-FabricQuota -Subscription $Subscription -RegionName $RegionName
    if ($quota -and $quota.Available -lt $Units) {
        return "The subscription has $($quota.Available) of $($quota.Limit) Fabric capacity units (CU) of quota available in $RegionName (F$Units needs $Units). Choose another region or request quota (Azure portal > Quotas > Microsoft Fabric)."
    }
    return $null
}

function Get-FabricRegionsWithQuota([string] $Subscription, [string[]] $Regions = @(), [int] $Limit = 0, [int] $Units = 2, [switch] $FabricOnly) {
    # Regions (in the given order) with all Fabric workloads and Fabric quota where the whole hub can be deployed, or
    # with -FabricOnly where the Fabric capacity alone can be.
    if ($Regions.Count -eq 0) {
        $null = Get-FabricRegionSkus -Subscription $Subscription -RegionName ''
        $Regions = @($script:FabricSkuCatalog | Where-Object Sku -eq "F$Units" | ForEach-Object Region | Sort-Object -Unique)
    }
    $found = [System.Collections.Generic.List[string]]::new()
    foreach ($region in $Regions) {
        if ($script:PowerBIOnlyFabricRegions -contains $region) { continue }
        if (-not $FabricOnly -and (Get-HubRegionProblem -Subscription $Subscription -RegionName $region)) { continue }
        $quota = Get-FabricQuota -Subscription $Subscription -RegionName $region
        if ($quota -and $quota.Available -ge $Units) {
            $found.Add($region)
            if ($Limit -gt 0 -and $found.Count -ge $Limit) { break }
        }
    }
    return $found.ToArray()
}

function Get-HubRegionProblem([string] $Subscription, [string] $RegionName) {
    # Besides Fabric, the hub template needs Data Factory and deployment scripts (Azure Container Instances) in its region.
    if ($null -eq $script:HubServiceRegions) {
        $script:HubServiceRegions = @{}
        foreach ($type in @('Microsoft.DataFactory/factories', 'Microsoft.ContainerInstance/containerGroups', 'Microsoft.Resources/deploymentScripts')) {
            $namespace, $resourceType = $type.Split('/')
            $provider = (Invoke-Arm -Path "/subscriptions/$Subscription/providers/$namespace`?api-version=2021-04-01").Content
            $entry = @(Get-Value $provider 'resourceTypes' @() | Where-Object { (Get-Value $_ 'resourceType' '') -eq $resourceType }) | Select-Object -First 1
            $script:HubServiceRegions[$type] = @(Get-Value $entry 'locations' @() | ForEach-Object { ([string]$_).ToLowerInvariant().Replace(' ', '') })
        }
    }
    $missing = @($script:HubServiceRegions.Keys | Where-Object { $script:HubServiceRegions[$_] -notcontains $RegionName } | Sort-Object)
    if ($missing.Count -gt 0) { return "The FinOps hub needs $($missing -join ', ') in its region, and $RegionName does not offer it for this subscription." }
    return $null
}

function ConvertTo-RegionName([string] $Name) {
    # ARM region name from a display or ARM name: 'West Europe' -> westeurope.
    return ([string]$Name).ToLowerInvariant().Replace(' ', '')
}

function Get-AzureRegions([string] $Subscription) {
    # Physical regions of the subscription, with their coordinates (cached).
    $key = "regions|$Subscription".ToLowerInvariant()
    if (-not $script:LookupCache.ContainsKey($key)) {
        $script:LookupCache[$key] = @(Get-ArmList "/subscriptions/$Subscription/locations?api-version=2022-12-01" | Where-Object { (Get-Value $_ 'metadata.regionType' '') -eq 'Physical' })
    }
    return $script:LookupCache[$key]
}

function Get-RegionsByDistance([string] $Subscription, [string] $From, [string[]] $Regions) {
    # $Regions sorted by great-circle distance from $From; regions without coordinates come last.
    $coordinates = @{}
    $style = [Globalization.NumberStyles]::Float
    $culture = [Globalization.CultureInfo]::InvariantCulture
    foreach ($region in @(Get-AzureRegions -Subscription $Subscription)) {
        $latitude = 0.0
        $longitude = 0.0
        if ([double]::TryParse([string](Get-Value $region 'metadata.latitude' ''), $style, $culture, [ref]$latitude) -and
            [double]::TryParse([string](Get-Value $region 'metadata.longitude' ''), $style, $culture, [ref]$longitude)) { $coordinates[[string]$region.name] = @($latitude, $longitude) }
    }
    $distance = {
        param([string] $Name)
        $origin = $coordinates[$From]
        $to = $coordinates[$Name]
        if (-not $origin -or -not $to) { return [double]::MaxValue }
        $radians = [Math]::PI / 180
        $h = [Math]::Pow([Math]::Sin(($to[0] - $origin[0]) * $radians / 2), 2) +
        [Math]::Cos($origin[0] * $radians) * [Math]::Cos($to[0] * $radians) * [Math]::Pow([Math]::Sin(($to[1] - $origin[1]) * $radians / 2), 2)
        return 12742 * [Math]::Asin([Math]::Sqrt($h))
    }
    return @($Regions | Sort-Object { & $distance $_ })
}

function Get-NearestFabricRegions([string] $Subscription, [string] $From, [int] $Limit = 6) {
    # Regions nearest to $From with all Fabric workloads and Fabric quota, for the Fabric capacity alone.
    $null = Get-FabricRegionSkus -Subscription $Subscription -RegionName ''
    $fabricRegions = @($script:FabricSkuCatalog | Where-Object Sku -eq 'F2' | ForEach-Object Region | Sort-Object -Unique)
    if ($fabricRegions.Count -eq 0) { return @() }
    return @(Get-FabricRegionsWithQuota -Subscription $Subscription -Regions (Get-RegionsByDistance -Subscription $Subscription -From $From -Regions $fabricRegions) -Limit $Limit -FabricOnly)
}

function Get-ExistingFabricCapacity([string] $Subscription, [string] $Group) {
    # The capacity this run uses (-FabricCapacityName or the default name, in its resource group) when it exists.
    $capacityName = if ($FabricCapacityName) { $FabricCapacityName.ToLowerInvariant() } else { Get-DefaultFabricCapacityName -Hub (Get-HubNameValue) -Subscription $Subscription -Group $Group }
    $capacityGroup = if ($FabricCapacityResourceGroupName) { $FabricCapacityResourceGroupName } else { $Group }
    return Get-Value (Invoke-Arm -Path "/subscriptions/$Subscription/resourceGroups/$capacityGroup/providers/Microsoft.Fabric/capacities/$capacityName`?api-version=$script:FabricArmApiVersion" -AllowNotFound) 'Content'
}

function Resolve-FabricCapacityRegion([string] $Requested, [string] $ExistingRegion, [string] $HubRegion, [string] $CapacityName) {
    # -FabricCapacityLocation, else the region of an existing capacity (a capacity cannot move), else the hub region.
    $requestedRegion = ConvertTo-RegionName $Requested
    $existing = ConvertTo-RegionName $ExistingRegion
    if ($existing -and $requestedRegion -and $existing -ne $requestedRegion) {
        throw "Fabric capacity $CapacityName already exists in $existing and cannot move to $requestedRegion. Use -FabricCapacityLocation $existing, or another -FabricCapacityName for a new capacity in $requestedRegion. Nothing was deployed."
    }
    if ($requestedRegion) { return [pscustomobject]@{ Region = $requestedRegion; Source = '-FabricCapacityLocation' } }
    if ($existing) { return [pscustomobject]@{ Region = $existing; Source = 'region of the existing capacity' } }
    return [pscustomobject]@{ Region = (ConvertTo-RegionName $HubRegion); Source = 'hub region' }
}

function Split-ArmId([string] $Id) {
    # Subscription, resource group and name of an Azure resource ID, or $null when it is not one.
    $parts = ([string]$Id).Trim().Trim('/').Split('/')
    if ($parts.Count -lt 8 -or $parts[0] -ine 'subscriptions' -or $parts[2] -ine 'resourceGroups') { return $null }
    return [pscustomobject]@{ Subscription = $parts[1]; ResourceGroup = $parts[3]; Name = $parts[-1] }
}

function Test-SameArmId([string] $Left, [string] $Right) {
    $a = Split-ArmId $Left
    $b = Split-ArmId $Right
    return [bool]($a -and $b -and $a.Subscription -ieq $b.Subscription -and $a.ResourceGroup -ieq $b.ResourceGroup -and $a.Name -ieq $b.Name)
}

function Get-CapacityOwnerTag([string] $Subscription, [string] $ResourceGroup) {
    # Value of the finops-utility-hub tag of a Fabric capacity this utility created for the hub in this resource group.
    return "$Subscription/$ResourceGroup".ToLowerInvariant()
}

function Test-UtilityCapacity([string] $CapacityId, $Tags, [string] $Subscription, [string] $ResourceGroup, [string] $HubName) {
    <# True when this utility created the capacity for this hub: tagged finops-utility-hub = <subscription>/<hub resource
       group>, or (capacities created before the tag existed) in the hub resource group or named like the default name.
       A capacity tagged for another hub never is. #>
    $id = Split-ArmId $CapacityId
    if (-not $id) { return $false }
    $tag = [string](Get-Value $Tags $script:CapacityOwnerTagName '')
    if ($tag) { return $tag -ieq (Get-CapacityOwnerTag -Subscription $Subscription -ResourceGroup $ResourceGroup) }
    if ($id.Subscription -ine $Subscription) { return $false }
    if ($id.ResourceGroup -ieq $ResourceGroup) { return $true }
    return $id.Name -ieq (Get-DefaultFabricCapacityName -Hub $HubName -Subscription $Subscription -Group $ResourceGroup)
}

function Find-FabricCapacityMatch([object[]] $Capacities, [string] $Name, [string] $ResourceGroup, [string] $Subscription) {
    # Capacities from the Fabric API (those the caller administers or contributes to) with this name and, when given,
    # this resource group and subscription in their Azure resource ID.
    return @($Capacities | Where-Object {
            $id = Split-ArmId ([string](Get-Value $_ 'azureResourceId' ''))
            $id -and $id.Name -ieq $Name -and (-not $ResourceGroup -or $id.ResourceGroup -ieq $ResourceGroup) -and (-not $Subscription -or $id.Subscription -ieq $Subscription)
        })
}

function Resolve-FabricCapacityMode([string] $Mode, [bool] $CapacityParameters, $WorkspaceCapacity, [bool] $WorkspaceCapacityOwned) {
    <# -FabricCapacityMode when passed. Otherwise a re-run keeps the capacity the hub's workspace is on (New when this
       utility created it, Existing otherwise) unless a capacity parameter asks for another one; else New. #>
    if ($Mode) { return [pscustomobject]@{ Mode = $Mode; Source = '-FabricCapacityMode'; CapacityId = '' } }
    $id = [string](Get-Value $WorkspaceCapacity 'azureResourceId' '')
    if (-not $CapacityParameters -and (Split-ArmId $id)) {
        return [pscustomobject]@{ Mode = $(if ($WorkspaceCapacityOwned) { 'New' } else { 'Existing' }); Source = 'capacity of the existing workspace'; CapacityId = $id }
    }
    return [pscustomobject]@{ Mode = 'New'; Source = 'default'; CapacityId = '' }
}

function Get-WorkspaceCapacityAction($Workspace, $CurrentCapacity, [string] $TargetCapacityId, [string] $TargetRegion) {
    <# What step 3 does with the hub's workspace: Create (none yet), Reuse (already on the target capacity), Assign (on no
       capacity), Move (on another capacity in the same region), OtherRegion (Fabric cannot move an eventhouse to another
       region) or Unknown (on a capacity the caller cannot use). #>
    if (-not $Workspace) { return 'Create' }
    if (-not [string](Get-Value $Workspace 'capacityId' '')) { return 'Assign' }
    if (-not $CurrentCapacity) { return 'Unknown' }
    if (Test-SameArmId ([string](Get-Value $CurrentCapacity 'azureResourceId' '')) $TargetCapacityId) { return 'Reuse' }
    if ((ConvertTo-RegionName ([string](Get-Value $CurrentCapacity 'region' ''))) -ne (ConvertTo-RegionName $TargetRegion)) { return 'OtherRegion' }
    return 'Move'
}

function Get-ArmResourceIfReadable([string] $Id, [string] $ApiVersion) {
    # The resource, or $null when it does not exist or the caller may not read it (for example an existing Fabric
    # capacity in a subscription where the caller has no Azure role).
    try { return Get-Value (Invoke-Arm -Path "$Id`?api-version=$ApiVersion" -AllowNotFound -MaxAttempts 3) 'Content' }
    catch {
        if ([int]$_.Exception.Data['StatusCode'] -eq 403) { return $null }
        throw
    }
}

function Get-UsableFabricCapacity {
    # Fabric capacities the signed-in identity administers or contributes to, with their Azure resource IDs (read once).
    if (-not $script:LookupCache.ContainsKey('fabric-capacities')) { $script:LookupCache['fabric-capacities'] = @(Get-FabricList '/capacities') }
    return $script:LookupCache['fabric-capacities']
}

function Get-FabricUnitPrice([string] $RegionName) {
    # Pay-as-you-go list price of one capacity unit hour from the public Azure retail prices API (best effort).
    try {
        $filter = [uri]::EscapeDataString("serviceName eq 'Microsoft Fabric' and armRegionName eq '$RegionName' and priceType eq 'Consumption' and productName eq 'Fabric Capacity'")
        $page = Invoke-RestMethod -Uri "https://prices.azure.com/api/retail/prices?`$filter=$filter" -TimeoutSec 20
        $items = @($page.Items | Where-Object { $_.unitOfMeasure -eq '1 Hour' -and $_.meterName -like '*Capacity Usage CU' -and $_.meterName -notlike '*Overage*' })
        if ($items.Count -eq 0) { return $null }
        $price = @($items | Group-Object { [double]$_.retailPrice } | Sort-Object Count -Descending)[0].Group[0].retailPrice
        return [pscustomobject]@{ PerUnitHour = [double]$price; Currency = [string]$items[0].currencyCode }
    }
    catch {
        Write-Verbose "Fabric prices could not be read: $($_.Exception.Message)"
        return $null
    }
}

function Format-FabricCost($Price, [int] $Units) {
    if (-not $Price) { return 'see Azure pricing' }
    return '~{0:N2} {1}/hour (~{2:N0} {1}/month if never paused)' -f ($Units * $Price.PerUnitHour), $Price.Currency, ($Units * $Price.PerUnitHour * 730)
}

function Get-HubNameValue {
    if ($HubName) { return $HubName }
    $fromFile = [string](Get-Value (Get-Content -Path $TemplateParameterFile -Raw | ConvertFrom-Json -AsHashtable) 'parameters.hubName.value' '')
    if ($fromFile) { return $fromFile }
    return 'finops-hub'
}

function Get-DefaultFabricCapacityName([string] $Hub, [string] $Subscription, [string] $Group) {
    $base = $Hub.ToLowerInvariant() -replace '[^a-z0-9]', ''
    if ($base.Length -gt 40) { $base = $base.Substring(0, 40) }
    return "fc$base$((New-DeterministicGuid "$Subscription/$Group").Replace('-', '').Substring(0, 6))"
}

function Read-FabricCapacitySku([string[]] $Skus, $Price, $AvailableUnits, [string] $CurrentSku, [string] $RegionName) {
    $choices = @($Skus | Where-Object { $null -eq $AvailableUnits -or (Get-FabricSkuUnits $_) -le $AvailableUnits -or $_ -eq $CurrentSku } | Sort-Object { Get-FabricSkuUnits $_ })
    if ($CurrentSku -and $choices -contains $CurrentSku) { $choices = @($CurrentSku) + @($choices | Where-Object { $_ -ne $CurrentSku }) }
    $labels = @(foreach ($sku in $choices) {
            $units = Get-FabricSkuUnits $sku
            $note = if ($sku -eq $CurrentSku) { '  <- current SKU' } elseif ($units -eq 2) { '  <- lowest cost, recommended for testing' } else { '' }
            '{0,-6} {1,5} CU   {2}{3}' -f $sku, $units, (Format-FabricCost -Price $Price -Units $units), $note
        })
    $quotaText = if ($null -ne $AvailableUnits) { " ($AvailableUnits CU of quota available)" } else { '' }
    Write-Host ''
    Write-Info 'The Fabric capacity is billed per hour while it is active (pay-as-you-go list price); it can be paused when not in use.'
    return (Read-Selection -Title "Fabric capacity SKU in $RegionName$quotaText" -Items $choices -Labels $labels)
}

function Wait-FabricCapacity([string] $CapacityId, [int] $TimeoutMinutes = 30) {
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ($true) {
        $capacity = (Invoke-Arm -Path "$CapacityId`?api-version=$script:FabricArmApiVersion").Content
        $provisioning = [string](Get-Value $capacity 'properties.provisioningState' '')
        $state = [string](Get-Value $capacity 'properties.state' '')
        if ($provisioning -eq 'Succeeded' -and $state -eq 'Active') { return $capacity }
        if ($provisioning -in 'Failed', 'Canceled' -or $state -eq 'Failed') { throw "Fabric capacity $($CapacityId.Split('/')[-1]) is $provisioning/$state." }
        if ((Get-Date) -gt $deadline) { throw "Fabric capacity $($CapacityId.Split('/')[-1]) did not become active within $TimeoutMinutes minutes ($provisioning/$state)." }
        Start-Sleep -Seconds 15
    }
}

function Set-FabricCapacity([string] $CapacityId, [string] $RegionName, [string] $Sku, [string[]] $Admins, [hashtable] $ResourceTags) {
    $path = "$CapacityId`?api-version=$script:FabricArmApiVersion"
    $existing = Invoke-Arm -Path $path -AllowNotFound
    if (-not $existing) {
        Write-Info "Creating Fabric capacity $($CapacityId.Split('/')[-1]) ($Sku) in $RegionName..."
        $body = @{ location = $RegionName; sku = @{ name = $Sku; tier = 'Fabric' }; properties = @{ administration = @{ members = @($Admins) } }; tags = $ResourceTags }
        try { Invoke-Arm -Method PUT -Path $path -Body $body -OkStatus 200, 201 | Out-Null }
        catch {
            if ($_.Exception.Message -match "wasn't recognized by Microsoft Fabric") {
                throw "Azure refused to create the Fabric capacity because tenant $script:TenantId has not been set up in Microsoft Fabric yet. A user must sign in once at https://app.fabric.microsoft.com (this sets up Fabric for the tenant); then re-run."
            }
            throw
        }
        return (Wait-FabricCapacity -CapacityId $CapacityId)
    }
    $capacity = $existing.Content
    $state = [string](Get-Value $capacity 'properties.state' '')
    if ($state -in 'Paused', 'Suspended') {
        Write-Info "Fabric capacity is $state; resuming it (billing restarts while it is active)..."
        Invoke-Arm -Method POST -Path "$CapacityId/resume?api-version=$script:FabricArmApiVersion" -OkStatus 200, 202 | Out-Null
    }
    $capacity = Wait-FabricCapacity -CapacityId $CapacityId
    $members = @(Get-Value $capacity 'properties.administration.members' @())
    $newAdmins = @($Admins | Where-Object { $_ -notin $members })
    $tags = @{}
    $currentTags = Get-Value $capacity 'tags'
    if ($currentTags) { foreach ($tag in $currentTags.PSObject.Properties) { $tags[$tag.Name] = $tag.Value } }
    $tagsChanged = $false
    foreach ($key in $ResourceTags.Keys) { if ($tags[$key] -ne $ResourceTags[$key]) { $tags[$key] = $ResourceTags[$key]; $tagsChanged = $true } }
    $currentSku = [string](Get-Value $capacity 'sku.name' '')
    if ($currentSku -ne $Sku -or $newAdmins.Count -gt 0 -or $tagsChanged) {
        Write-Info "Updating Fabric capacity (SKU $currentSku -> $Sku, $($newAdmins.Count) new administrator(s), tags changed: $tagsChanged)..."
        $body = @{ sku = @{ name = $Sku; tier = 'Fabric' }; properties = @{ administration = @{ members = @($members + $newAdmins) } }; tags = $tags }
        Invoke-Arm -Method PATCH -Path $path -Body $body -OkStatus 200, 202 -RetryOnConflict | Out-Null
        Start-Sleep -Seconds 10
        $capacity = Wait-FabricCapacity -CapacityId $CapacityId
    }
    return $capacity
}

function Get-FabricCapacityGuid([string] $CapacityName, [string] $RegionName, [int] $TimeoutMinutes = 10) {
    # Fabric lists the capacities the caller administers; a new capacity can take a few minutes to appear.
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    while ($true) {
        $match = @(Get-FabricList '/capacities' | Where-Object {
                (Get-Value $_ 'displayName' '') -ieq $CapacityName -and ([string](Get-Value $_ 'region' '')).ToLowerInvariant().Replace(' ', '') -eq $RegionName }) | Select-Object -First 1
        if ($match -and (Get-Value $match 'state' '') -eq 'Active') { return [string]$match.id }
        if ((Get-Date) -gt $deadline) { throw "Fabric capacity '$CapacityName' is not listed as active by the Fabric API. The signed-in identity must be one of its capacity administrators." }
        Start-Sleep -Seconds 15
    }
}

function Find-FabricWorkspace([string] $Name) {
    return @(Get-FabricList '/workspaces' | Where-Object { (Get-Value $_ 'displayName' '') -ieq $Name -and (Get-Value $_ 'type' '') -eq 'Workspace' }) | Select-Object -First 1
}

function Set-FabricWorkspace([string] $Name, [string] $CapacityGuid, [switch] $AllowMove) {
    # -AllowMove: the pre-flight checked that the workspace's current capacity is in the same region as the target.
    $description = "Private FinOps workspace - $script:UtilityName, $script:UtilityBuild (managed by $script:ScriptName)"
    $workspace = Find-FabricWorkspace $Name
    if (-not $workspace) {
        $workspace = Invoke-Fabric -Method POST -Path '/workspaces' -Body @{ displayName = $Name; capacityId = $CapacityGuid; description = $description }
        if (-not (Get-Value $workspace 'id')) { $workspace = Find-FabricWorkspace $Name }
        Write-Ok "Created Fabric workspace '$Name'"
    }
    else {
        # Workspaces created by earlier versions of this script get the current description.
        $current = [string](Get-Value $workspace 'description' '')
        if ($current -ne $description -and $current -match 'managed by Deploy-FinOpsHub') {
            Invoke-Fabric -Method PATCH -Path "/workspaces/$($workspace.id)" -Body @{ description = $description } | Out-Null
        }
        $assigned = [string](Get-Value $workspace 'capacityId' '')
        if (-not $assigned) {
            Invoke-Fabric -Method POST -Path "/workspaces/$($workspace.id)/assignToCapacity" -Body @{ capacityId = $CapacityGuid } | Out-Null
            Write-Ok "Assigned the existing workspace '$Name' to the capacity"
        }
        elseif ($assigned -ne $CapacityGuid) {
            if (-not $AllowMove) { throw "Fabric workspace '$Name' is assigned to another capacity ($assigned). Use -FabricWorkspaceName with a new name." }
            Write-Info "Moving the workspace '$Name' to the capacity (same region; the eventhouse, databases and dashboards move with it)..."
            Invoke-Fabric -Method POST -Path "/workspaces/$($workspace.id)/assignToCapacity" -Body @{ capacityId = $CapacityGuid } | Out-Null
        }
        else { Write-Ok "Fabric workspace '$Name' already exists on the capacity" }
    }
    $deadline = (Get-Date).AddMinutes(10)
    while ($true) {
        $current = Invoke-Fabric -Path "/workspaces/$($workspace.id)"
        $progress = [string](Get-Value $current 'capacityAssignmentProgress' 'Completed')
        if ($progress -eq 'Completed' -and (Get-Value $current 'capacityId' '') -eq $CapacityGuid) { return $current }
        if ($progress -eq 'Failed') { throw "Assigning Fabric workspace '$Name' to the capacity failed." }
        if ((Get-Date) -gt $deadline) { throw "Fabric workspace '$Name' was not assigned to the capacity within 10 minutes (progress: $progress)." }
        Start-Sleep -Seconds 10
    }
}

function Set-FabricWorkspaceIdentity([string] $WorkspaceId) {
    $identity = Get-Value (Invoke-Fabric -Path "/workspaces/$WorkspaceId") 'workspaceIdentity'
    if (-not (Get-Value $identity 'servicePrincipalId' '')) {
        Write-Info 'Provisioning the workspace identity (used for trusted access through the storage firewall)...'
        $identity = Invoke-Fabric -Method POST -Path "/workspaces/$WorkspaceId/provisionIdentity"
        if (-not (Get-Value $identity 'servicePrincipalId' '')) { $identity = Get-Value (Invoke-Fabric -Path "/workspaces/$WorkspaceId") 'workspaceIdentity' }
    }
    if (-not (Get-Value $identity 'servicePrincipalId' '')) { throw 'The Fabric workspace identity could not be provisioned.' }
    return [pscustomobject]@{ ApplicationId = [string](Get-Value $identity 'applicationId' ''); ServicePrincipalId = [string]$identity.servicePrincipalId }
}

function Set-FabricWorkspaceRole([string] $WorkspaceId, [string] $PrincipalId, [string] $PrincipalType, [string] $Role) {
    # Adds the role, or raises a lower one; never lowers an existing role.
    $rank = @{ Viewer = 1; Contributor = 2; Member = 3; Admin = 4 }
    $existing = @(Get-FabricList "/workspaces/$WorkspaceId/roleAssignments" | Where-Object { (Get-Value $_ 'principal.id' '') -eq $PrincipalId }) | Select-Object -First 1
    if ($existing) {
        $current = [string](Get-Value $existing 'role' '')
        if ($rank[$current] -ge $rank[$Role]) { return "$current (existing)" }
        Invoke-Fabric -Method PATCH -Path "/workspaces/$WorkspaceId/roleAssignments/$($existing.id)" -Body @{ role = $Role } | Out-Null
        return "$Role (raised from $current)"
    }
    Invoke-Fabric -Method POST -Path "/workspaces/$WorkspaceId/roleAssignments" -Body @{ principal = @{ id = $PrincipalId; type = $PrincipalType }; role = $Role } | Out-Null
    return $Role
}

function Set-FabricEventhouse([string] $WorkspaceId, [string] $Name) {
    $find = { @(Get-FabricList "/workspaces/$WorkspaceId/eventhouses" | Where-Object { (Get-Value $_ 'displayName' '') -ieq $Name }) | Select-Object -First 1 }
    $eventhouse = & $find
    if (-not $eventhouse) {
        Write-Info "Creating eventhouse '$Name'..."
        $eventhouse = Invoke-Fabric -Method POST -Path "/workspaces/$WorkspaceId/eventhouses" -Body @{ displayName = $Name; description = 'FinOps hub eventhouse (Ingestion and Hub databases)' }
        if (-not (Get-Value $eventhouse 'id')) { $eventhouse = & $find }
        Write-Ok "Created eventhouse '$Name'"
    }
    else { Write-Ok "Eventhouse '$Name' already exists" }
    # The query URI is available once the eventhouse is provisioned.
    $deadline = (Get-Date).AddMinutes(15)
    while ($true) {
        $eventhouse = Invoke-Fabric -Path "/workspaces/$WorkspaceId/eventhouses/$($eventhouse.id)"
        if (Get-Value $eventhouse 'properties.queryServiceUri' '') { return $eventhouse }
        if ((Get-Date) -gt $deadline) { throw "Eventhouse '$Name' has no query URI after 15 minutes." }
        Start-Sleep -Seconds 10
    }
}

function Set-FabricKqlDatabase([string] $WorkspaceId, [string] $EventhouseId, [string] $Name) {
    $find = { @(Get-FabricList "/workspaces/$WorkspaceId/kqlDatabases" | Where-Object { (Get-Value $_ 'displayName' '') -ieq $Name }) | Select-Object -First 1 }
    $database = & $find
    if ($database) {
        $parent = [string](Get-Value $database 'properties.parentEventhouseItemId' '')
        if ($parent -and $parent -ne $EventhouseId) { throw "The workspace already has a KQL database named '$Name' in another eventhouse. Use another -FabricWorkspaceName (the FinOps hub needs the Ingestion and Hub databases in one eventhouse)." }
        Write-Ok "KQL database '$Name' already exists"
    }
    else {
        $database = Invoke-Fabric -Method POST -Path "/workspaces/$WorkspaceId/kqlDatabases" -Body @{ displayName = $Name; creationPayload = @{ databaseType = 'ReadWrite'; parentEventhouseItemId = $EventhouseId } }
        if (-not (Get-Value $database 'id')) { $database = & $find }
        Write-Ok "Created KQL database '$Name'"
    }
    return (Invoke-Fabric -Path "/workspaces/$WorkspaceId/kqlDatabases/$($database.id)")
}

function Test-KustoTransientError([string] $Message) {
    # A new or resizing eventhouse briefly rejects admin commands while it moves databases between nodes.
    return $Message -match 'cannot be executed temporarily|internal state transition|BecomingSecondary|please try again later'
}

function Invoke-KustoCommand {
    <# Runs a management command (default) or a query against a Fabric eventhouse and returns the first result table. #>
    param(
        [Parameter(Mandatory)][string] $ClusterUri,
        [Parameter(Mandatory)][string] $Database,
        [Parameter(Mandatory)][string] $Command,
        [switch] $Query,
        [int] $TimeoutSec = 300,
        [int] $MaxAttempts = 4
    )
    $endpoint = if ($Query) { 'query' } else { 'mgmt' }
    for ($attempt = 1; ; $attempt++) {
        try {
            $response = Invoke-Arm -Method POST -Path "$($ClusterUri.TrimEnd('/'))/v1/rest/$endpoint" -Resource $script:KustoResource -Body @{ db = $Database; csl = $Command } -OkStatus 200 -TimeoutSec $TimeoutSec -MaxAttempts $MaxAttempts
            break
        }
        catch {
            if ($attempt -ge 6 -or -not (Test-KustoTransientError $_.Exception.Message)) { throw }
            $wait = [Math]::Min(120, 30 * $attempt)
            Write-Info "The eventhouse is busy with a temporary internal change; retrying in $wait seconds (attempt $($attempt + 1) of 6)..."
            Start-Sleep -Seconds $wait
        }
    }
    $tables = @(Get-Value $response.Content 'Tables' @())
    if ($tables.Count -eq 0) { return }
    $columns = @($tables[0].Columns | ForEach-Object { [string]$_.ColumnName })
    foreach ($row in $tables[0].Rows) {
        $record = [ordered]@{}
        for ($i = 0; $i -lt $columns.Count; $i++) { $record[$columns[$i]] = $row[$i] }
        [pscustomobject]$record
    }
}

function Invoke-FabricSetupScript([string] $QueryUri, [string] $Database, [string] $ScriptPath, [int] $RawRetentionInDays, [int] $MaxAttempts = 8) {
    # The FinOps toolkit setup scripts are single '.execute database script' commands; every inner command is checked.
    $text = (Get-Content -Path $ScriptPath -Raw).Replace('$$rawRetentionInDays$$', [string]$RawRetentionInDays)
    if ($text -notmatch '^\s*\.execute database script') { throw "$ScriptPath is not a FinOps hub Fabric setup script (.execute database script)." }
    $leftover = [regex]::Match($text, '\$\$[A-Za-z0-9_]+\$\$')
    if ($leftover.Success) { throw "$ScriptPath contains the unsupported placeholder $($leftover.Value)." }
    for ($attempt = 1; ; $attempt++) {
        $rows = @(Invoke-KustoCommand -ClusterUri $QueryUri -Database $Database -Command $text -TimeoutSec 900 -MaxAttempts 2)
        $failed = @($rows | Where-Object { [string](Get-Value $_ 'Result' '') -ne 'Completed' })
        # Re-running the idempotent script also completes commands that failed only because an earlier one was rejected.
        $transient = @($failed | Where-Object { Test-KustoTransientError ([string](Get-Value $_ 'Reason' '')) })
        if ($transient.Count -eq 0 -or $attempt -ge $MaxAttempts) { break }
        $wait = [Math]::Min(120, 30 * $attempt)
        Write-Info "The new eventhouse is still getting ready ($($transient.Count) of $($rows.Count) commands were asked to try again later); re-running the script in $wait seconds (attempt $($attempt + 1) of $MaxAttempts)..."
        Start-Sleep -Seconds $wait
    }
    return [pscustomobject]@{
        Database = $Database
        Commands = $rows.Count
        Failed   = $failed.Count
        Attempts = $attempt
        Errors   = @($failed | Select-Object -First 5 | ForEach-Object { "$(Get-Value $_ 'CommandType' ''): $(Get-Value $_ 'Reason' '')" })
    }
}

function Grant-FabricDatabaseAdmin([string] $QueryUri, [string[]] $Databases, [string] $PrincipalObjectId) {
    # Documented step "Configure Fabric access": .add database <db> admins ('aadapp=<Data Factory identity>').
    $appId = ''
    try { $appId = [string](Get-Value (Invoke-Arm -Resource 'https://graph.microsoft.com/' -Path "https://graph.microsoft.com/v1.0/servicePrincipals/$PrincipalObjectId`?`$select=appId" -MaxAttempts 3).Content 'appId' '') }
    catch { Write-Verbose "Could not read the application ID of $PrincipalObjectId from Microsoft Graph: $($_.Exception.Message)" }
    $fqn = "aadapp=$(if ($appId) { $appId } else { $PrincipalObjectId });$script:TenantId"
    $isAdmin = {
        param([string] $Name)
        @(Invoke-KustoCommand -ClusterUri $QueryUri -Database $Name -Command ".show database ['$Name'] principals" | Where-Object {
                ([string](Get-Value $_ 'Role' '')) -like '*Admin*' -and (([string](Get-Value $_ 'PrincipalObjectId' '')) -eq $PrincipalObjectId -or ($appId -and ([string](Get-Value $_ 'PrincipalFQN' '')) -like "*$appId*")) }).Count -gt 0
    }
    foreach ($database in $Databases) {
        $already = & $isAdmin $database
        if (-not $already) { Invoke-KustoCommand -ClusterUri $QueryUri -Database $database -Command ".add database ['$database'] admins ('$fqn') 'FinOps hub Data Factory'" | Out-Null }
        $granted = $already -or (& $isAdmin $database)
        if ($granted) { Write-Ok "Data Factory identity is admin of the $database database$(if ($already) { ' (existing)' })" }
        else { Write-Warn "Data Factory identity was added to the $database database but does not show as admin yet." }
        [pscustomobject]@{ Database = $database; Principal = $fqn; Admin = $granted }
    }
}

function Grant-FabricWorkspaceViewers([string] $WorkspaceId, [string[]] $PrincipalIds) {
    $ids = @($PrincipalIds | Where-Object { $_ })
    if ($ids.Count -eq 0) { Write-Info 'No -FabricViewers given; only workspace members can use the dashboard.'; return }
    $lookup = (Invoke-Arm -Method POST -Resource 'https://graph.microsoft.com/' -Path 'https://graph.microsoft.com/v1.0/directoryObjects/getByIds' -Body @{ ids = $ids; types = @('user', 'group', 'servicePrincipal') }).Content
    $found = @(Get-Value $lookup 'value' @())
    foreach ($object in $found) {
        # The '@odata.type' property name contains a dot, so it is read directly (not with Get-Value).
        $odataType = [string]$object.PSObject.Properties['@odata.type'].Value
        $type = switch ($odataType) { '#microsoft.graph.group' { 'Group' } '#microsoft.graph.servicePrincipal' { 'ServicePrincipal' } default { 'User' } }
        $result = Set-FabricWorkspaceRole -WorkspaceId $WorkspaceId -PrincipalId $object.id -PrincipalType $type -Role 'Viewer'
        Write-Ok "Workspace access for $type $($object.id): $result"
    }
    foreach ($missing in @($ids | Where-Object { $_ -notin @($found | ForEach-Object id) })) { Write-Warn "Entra object $missing was not found; no workspace access granted." }
}

function Set-FabricStorageAccess($Hub, [string] $WorkspaceId, [switch] $KeepFirewallClosed) {
    # Eventhouse ingestion can't pass a storage firewall (FinOps toolkit #2061); the template resets these rules on every deployment.
    $ruleId = "/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/Fabric/providers/Microsoft.Fabric/workspaces/$WorkspaceId"
    $storage = (Invoke-Arm -Path "$($Hub.StorageId)?api-version=2023-05-01").Content
    $acls = Get-Value $storage 'properties.networkAcls'
    $rules = @(Get-Value $acls 'resourceAccessRules' @())
    $hasRule = @($rules | Where-Object { (Get-Value $_ 'resourceId' '') -ieq $ruleId }).Count -gt 0
    $currentAction = [string](Get-Value $acls 'defaultAction' 'Deny')
    $defaultAction = if ($KeepFirewallClosed) { $currentAction } else { 'Allow' }
    if ($hasRule -and $currentAction -eq $defaultAction) { return [pscustomobject]@{ RuleId = $ruleId; DefaultAction = $defaultAction; Changed = $false } }
    if (-not $hasRule) { $rules += [ordered]@{ tenantId = $script:TenantId; resourceId = $ruleId } }
    $networkAcls = [ordered]@{
        bypass              = Get-Value $acls 'bypass' 'AzureServices'
        defaultAction       = $defaultAction
        ipRules             = @(Get-Value $acls 'ipRules' @())
        virtualNetworkRules = @(Get-Value $acls 'virtualNetworkRules' @())
        resourceAccessRules = $rules
    }
    Invoke-Arm -Method PATCH -Path "$($Hub.StorageId)?api-version=2023-05-01" -Body @{ properties = @{ networkAcls = $networkAcls } } -RetryOnConflict | Out-Null
    return [pscustomobject]@{ RuleId = $ruleId; DefaultAction = $defaultAction; Changed = $true }
}

function Get-FabricIngestionHealth([string] $QueryUri, [DateTime] $SinceUtc) {
    # Load failures after the storage settings took effect, and the cost rows the Hub database returns.
    $since = $SinceUtc.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $failures = @(Invoke-KustoCommand -ClusterUri $QueryUri -Database 'Ingestion' -Command ".show ingestion failures | where FailedOn > datetime($since) | summarize Failures = count() by ErrorCode" -MaxAttempts 2)
    $rows = [long](@(Invoke-KustoCommand -ClusterUri $QueryUri -Database 'Hub' -Command 'Costs() | count' -Query -MaxAttempts 2) | Select-Object -First 1 | ForEach-Object { Get-Value $_ 'Count' 0 })
    $forbidden = [long](@($failures | Where-Object { (Get-Value $_ 'ErrorCode' '') -like 'Download_Forbidden*' } | ForEach-Object { [long](Get-Value $_ 'Failures' 0) }) | Measure-Object -Sum).Sum
    return [pscustomobject]@{
        CostRows           = $rows
        StorageAccessFails = $forbidden
        OtherFailures      = @($failures | Where-Object { (Get-Value $_ 'ErrorCode' '') -notlike 'Download_Forbidden*' } | ForEach-Object { "$(Get-Value $_ 'ErrorCode' '') x$(Get-Value $_ 'Failures' 0)" })
        Since              = $since
    }
}

function Get-HubSettings([string] $QueryUri) {
    # Latest settings the hub initialization pipeline loaded (version and retention from settings.json), or $null.
    try { $row = @(Invoke-KustoCommand -ClusterUri $QueryUri -Database 'Ingestion' -Command 'HubSettings | project version, retention = tostring(retention)' -Query -MaxAttempts 2) | Select-Object -First 1 }
    catch {
        Write-Verbose "HubSettings could not be read: $($_.Exception.Message)"
        return $null
    }
    if (-not $row) { return $null }
    $retention = $null
    $retentionText = [string](Get-Value $row 'retention' '')
    if ($retentionText) { try { $retention = $retentionText | ConvertFrom-Json } catch { $retention = $null } }
    return [pscustomobject]@{
        Version          = [string](Get-Value $row 'version' '')
        RawDays          = Get-Value $retention 'raw.days'
        FinalMonths      = Get-Value $retention 'final.months'
        IngestionMonths  = Get-Value $retention 'ingestion.months'
        MsexportsDays    = Get-Value $retention 'msexports.days'
    }
}

function Get-FabricRawRetention([string] $QueryUri) {
    # Raw-table retention (days) the setup script applied last time, or $null when the table does not exist yet.
    try {
        $policy = @(Invoke-KustoCommand -ClusterUri $QueryUri -Database 'Ingestion' -Command '.show table Costs_raw policy retention' -MaxAttempts 2) | Select-Object -First 1
        $json = [string](Get-Value $policy 'Policy' '')
        if (-not $json -or $json -eq 'null') { return $null }
        $period = [string](Get-Value ($json | ConvertFrom-Json) 'SoftDeletePeriod' '')
        if (-not $period) { return $null }
        return [int][Math]::Round([TimeSpan]::Parse($period, [Globalization.CultureInfo]::InvariantCulture).TotalDays)
    }
    catch {
        Write-Verbose "The Costs_raw retention policy could not be read: $($_.Exception.Message)"
        return $null
    }
}

function ConvertTo-UtcDateTime($Value) {
    # JSON values arrive as DateTime (kind Utc); a string round trip would lose the kind and shift them by the local offset.
    if ($null -eq $Value -or [string]$Value -eq '') { return $null }
    if ($Value -is [DateTimeOffset]) { return $Value.UtcDateTime }
    if ($Value -is [DateTime]) { return $(if ($Value.Kind -eq [DateTimeKind]::Unspecified) { [DateTime]::SpecifyKind($Value, [DateTimeKind]::Utc) } else { $Value.ToUniversalTime() }) }
    return [DateTime]::Parse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal)
}

function Get-HubDataFreshness([string] $QueryUri) {
    try {
        $row = @(Invoke-KustoCommand -ClusterUri $QueryUri -Database 'Hub' -Command 'Costs() | summarize Rows = count(), Months = dcount(startofmonth(ChargePeriodStart)), LastCharge = max(ChargePeriodStart), LastLoad = max(x_IngestionTime)' -Query -MaxAttempts 2) | Select-Object -First 1
        $last = ConvertTo-UtcDateTime (Get-Value $row 'LastCharge' $null)
        return [pscustomobject]@{
            Rows       = [long](Get-Value $row 'Rows' 0)
            Months     = [int](Get-Value $row 'Months' 0)
            LastCharge = $(if ($last) { $last.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) } else { '' })
            LastLoad   = ConvertTo-UtcDateTime (Get-Value $row 'LastLoad' $null)
        }
    }
    catch {
        Write-Verbose "Data freshness could not be read: $($_.Exception.Message)"
        return $null
    }
}

function Get-HubLoadsInProgress([string] $FactoryId) {
    # Cost data loads (export ingestion pipelines) that are queued or running; the initial history loads one month at a time.
    try {
        $query = @{ lastUpdatedAfter = [DateTime]::UtcNow.AddHours(-12).ToString('o'); lastUpdatedBefore = [DateTime]::UtcNow.AddMinutes(5).ToString('o') }
        return @(Get-Value (Invoke-Arm -Method POST -Path "$FactoryId/queryPipelineRuns?api-version=2018-06-01" -Body $query).Content 'value' @() |
                Where-Object { (Get-Value $_ 'status' '') -in 'InProgress', 'Queued' -and ([string](Get-Value $_ 'pipelineName' '')) -match '(msexports|ingestion)_(ExecuteETL|ETL_\w+)$' }).Count
    }
    catch {
        Write-Verbose "Data Factory runs could not be read: $($_.Exception.Message)"
        return 0
    }
}

function Get-EventhouseQueryUri([string] $WorkspaceId, [string] $Name) {
    # Query URI of an existing eventhouse (re-runs and upgrades), or '' when it does not exist yet.
    $eventhouse = @(Get-FabricList "/workspaces/$WorkspaceId/eventhouses" | Where-Object { (Get-Value $_ 'displayName' '') -ieq $Name }) | Select-Object -First 1
    if (-not $eventhouse) { return '' }
    return ([string](Get-Value (Invoke-Fabric -Path "/workspaces/$WorkspaceId/eventhouses/$($eventhouse.id)") 'properties.queryServiceUri' '')).TrimEnd('/')
}

function Restart-FailedHubIngestion([string] $FactoryId, [int] $Days = 7) {
    # Re-queues every folder whose most recent ingestion run failed or was cancelled (for example, before storage access worked).
    $pipeline = @(Get-ArmList "$FactoryId/pipelines?api-version=2018-06-01" | Where-Object { ([string]$_.name) -like '*ingestion_ExecuteETL' }) | Select-Object -First 1
    if (-not $pipeline) { return @() }
    $window = @{
        lastUpdatedAfter  = [DateTime]::UtcNow.AddDays(-$Days).ToString('o')
        lastUpdatedBefore = [DateTime]::UtcNow.AddMinutes(5).ToString('o')
        filters           = @(@{ operand = 'PipelineName'; operator = 'Equals'; values = @([string]$pipeline.name) })
    }
    $runs = [System.Collections.Generic.List[object]]::new()
    $body = $window
    do {
        $page = (Invoke-Arm -Method POST -Path "$FactoryId/queryPipelineRuns?api-version=2018-06-01" -Body $body).Content
        foreach ($run in @(Get-Value $page 'value' @())) { $runs.Add($run) }
        $token = [string](Get-Value $page 'continuationToken' '')
        $body = if ($token) { $window + @{ continuationToken = $token } } else { $null }
    } while ($body)
    $latest = @($runs | Where-Object { Get-Value $_ 'parameters.folderPath' '' } | Group-Object { ([string](Get-Value $_ 'parameters.folderPath' '')).ToLowerInvariant() } | ForEach-Object {
            @($_.Group | Sort-Object { [DateTime](Get-Value $_ 'runStart' ([DateTime]::MinValue)) } -Descending)[0]
        })
    $restarted = foreach ($run in @($latest | Where-Object { (Get-Value $_ 'status' '') -in 'Failed', 'Cancelled' })) {
        $folder = [string](Get-Value $run 'parameters.folderPath' '')
        Invoke-Arm -Method POST -Path "$FactoryId/pipelines/$($pipeline.name)/createRun?api-version=2018-06-01" -Body @{ folderPath = $folder } | Out-Null
        $folder
    }
    return @($restarted)
}

function Get-LatestHubPipelineRun([string] $FactoryId, [string] $NameSuffix, [int] $Hours = 24) {
    # Most recent run of a hub pipeline in the last hours (RunId, Status, Start in UTC), or $null.
    $pipeline = @(Get-ArmList "$FactoryId/pipelines?api-version=2018-06-01" | Where-Object { ([string]$_.name) -like "*$NameSuffix" }) | Select-Object -First 1
    if (-not $pipeline) { return $null }
    $query = @{
        lastUpdatedAfter  = [DateTime]::UtcNow.AddHours(-$Hours).ToString('o')
        lastUpdatedBefore = [DateTime]::UtcNow.AddMinutes(5).ToString('o')
        filters           = @(@{ operand = 'PipelineName'; operator = 'Equals'; values = @([string]$pipeline.name) })
    }
    $latest = @(Get-Value (Invoke-Arm -Method POST -Path "$FactoryId/queryPipelineRuns?api-version=2018-06-01" -Body $query).Content 'value' @() |
            Sort-Object { ConvertTo-UtcDateTime (Get-Value $_ 'runStart' ([DateTime]::MinValue)) } -Descending) | Select-Object -First 1
    if (-not $latest) { return $null }
    return [pscustomobject]@{ Pipeline = [string]$pipeline.name; RunId = [string](Get-Value $latest 'runId' ''); Status = [string](Get-Value $latest 'status' ''); Start = (ConvertTo-UtcDateTime (Get-Value $latest 'runStart' $null)); Error = '' }
}

function Invoke-HubPipeline([string] $FactoryId, [string] $NameSuffix, [int] $TimeoutMinutes = 20, [string] $Description = 'initialization', [switch] $NoWait) {
    <# The template starts the initialization pipeline at the end of its deployment, before Data Factory can use the Fabric
       databases; that run retries (up to 2 hours) until it has access. The pipeline allows one run at a time, so a run in
       progress is awaited instead of queueing another; a new run is started when none is active or the awaited run failed.
       -NoWait starts the run (or picks up the one in progress) and returns without waiting for it to finish. #>
    $pipeline = @(Get-ArmList "$FactoryId/pipelines?api-version=2018-06-01" | Where-Object { ([string]$_.name) -like "*$NameSuffix" }) | Select-Object -First 1
    if (-not $pipeline) { return [pscustomobject]@{ Pipeline = "*$NameSuffix"; RunId = ''; Status = 'NotFound'; Error = 'Pipeline not found in the Data Factory.' } }
    $query = @{
        lastUpdatedAfter  = [DateTime]::UtcNow.AddDays(-1).ToString('o')
        lastUpdatedBefore = [DateTime]::UtcNow.AddMinutes(5).ToString('o')
        filters           = @(@{ operand = 'PipelineName'; operator = 'Equals'; values = @([string]$pipeline.name) })
    }
    $active = @(Get-Value (Invoke-Arm -Method POST -Path "$FactoryId/queryPipelineRuns?api-version=2018-06-01" -Body $query).Content 'value' @() |
        Where-Object { (Get-Value $_ 'status' '') -in 'InProgress', 'Queued' } | Sort-Object { [DateTime](Get-Value $_ 'runStart' ([DateTime]::MaxValue)) })
    $attempts = if ($active.Count -gt 0) { @('existing', 'new') } else { @('new') }
    $result = $null
    foreach ($attempt in $attempts) {
        if ($attempt -eq 'existing') {
            $runId = [string]$active[0].runId
            if ($NoWait) { return [pscustomobject]@{ Pipeline = [string]$pipeline.name; RunId = $runId; Status = [string](Get-Value $active[0] 'status' 'InProgress'); Error = '' } }
            Write-Info "Waiting for the $Description run already in progress ($runId)..."
        }
        else { $runId = [string](Get-Value (Invoke-Arm -Method POST -Path "$FactoryId/pipelines/$($pipeline.name)/createRun?api-version=2018-06-01" -Body @{}).Content 'runId' '') }
        if ($NoWait) { return [pscustomobject]@{ Pipeline = [string]$pipeline.name; RunId = $runId; Status = 'Queued'; Error = '' } }
        $started = [DateTime]::UtcNow
        $deadline = $started.AddMinutes($TimeoutMinutes)
        do {
            Start-Sleep -Seconds 20
            $run = (Invoke-Arm -Path "$FactoryId/pipelineruns/$runId`?api-version=2018-06-01").Content
            $status = [string](Get-Value $run 'status' 'Unknown')
        } while ($status -in 'Queued', 'InProgress', 'Canceling' -and [DateTime]::UtcNow -lt $deadline)
        $errorText = ''
        if ($status -eq 'Failed') {
            try {
                $window = @{ lastUpdatedAfter = $started.AddHours(-3).ToString('o'); lastUpdatedBefore = [DateTime]::UtcNow.AddMinutes(5).ToString('o') }
                $activities = @(Get-Value (Invoke-Arm -Method POST -Path "$FactoryId/pipelineruns/$runId/queryActivityruns?api-version=2018-06-01" -Body $window).Content 'value' @())
                $failedActivity = @($activities | Where-Object { (Get-Value $_ 'status' '') -eq 'Failed' } | Sort-Object { [DateTime](Get-Value $_ 'activityRunStart' ([DateTime]::MinValue)) } -Descending) | Select-Object -First 1
                if ($failedActivity) { $errorText = "$(Get-Value $failedActivity 'activityName' ''): $(Get-Value $failedActivity 'error.message' '')" }
            }
            catch { Write-Verbose "Could not read the activity runs: $($_.Exception.Message)" }
            if (-not $errorText) { $errorText = [string](Get-Value $run 'message' '') }
        }
        $result = [pscustomobject]@{ Pipeline = [string]$pipeline.name; RunId = $runId; Status = $status; Error = $errorText }
        if ($status -ne 'Failed') { break }
    }
    return $result
}
#endregion

#region Dashboards
function Repair-ToolkitDashboard([System.Text.Json.Nodes.JsonNode] $Document) {
    <# Repairs FinOps toolkit 15 dashboard queries that fail on hubs without data (or without commitment discounts or
       FinOps hub cost tags): the Currency parameter returns no value on an empty hub, so every tile shows "An error
       occurred", the tables that pivot by month sort by (or compute percentages of) a Total column that only
       exists when the pivoted data has rows, and the cost forecast builds its series from the first to the last day
       with cost, which are null while the hub has no cost in the forecast window (make-series rejects null bounds).
       Changes the document in place; returns the names of the repaired queries. #>
    $names = @{}
    foreach ($tile in $Document['tiles'].AsArray()) {
        $reference = $tile['queryRef']
        if ($reference -and $reference['queryId']) { $names[[string]$reference['queryId']] = "tile '$([string]$tile['title'])'" }
    }
    $currencyQueries = @{}
    foreach ($parameter in $Document['parameters'].AsArray()) {
        # Assigned directly: PowerShell would enumerate a JsonObject written to the output of an if block.
        $source = $parameter['dataSource']
        if (-not $source) { continue }
        $reference = $source['queryRef']
        if (-not $reference -or -not $reference['queryId']) { continue }
        $names[[string]$reference['queryId']] = "parameter '$([string]$parameter['displayName'])'"
        if ([string]$parameter['variableName'] -eq 'selectedBillingCurrency') { $currencyQueries[[string]$reference['queryId']] = $true }
    }
    $repaired = foreach ($query in $Document['queries'].AsArray()) {
        $id = [string]$query['id']
        $text = [string]$query['text']
        $new = $text
        if ($currencyQueries.ContainsKey($id)) {
            # Offer the "All" choice also when there is no currency yet, so the parameter always has a value.
            $new = [regex]::Replace($new, "(Label\s*=\s*)('[^'\r\n]*')(\s*,\s*_Order\s*=\s*0\s*\|\s*where\s+currencyCount\s*)>\s*1\b", '${1}iff(currencyCount == 0, ''All (no data yet)'', ${2})${3}!= 1')
        }
        if ($new -match 'evaluate\s+pivot\s*\(') {
            $new = [regex]::Replace($new, "(?<![\w'.])Total(?=\s+desc\b|\s*\*\s*1000\b)", "column_ifexists('Total', 0.0)")
        }
        if ($new -match '\bmake-series\b') {
            $new = [regex]::Replace($new, '(\bmake-series\b[^|]*?\bfrom\s+)([A-Za-z_]\w*)(\s+to\s+)([A-Za-z_]\w*)\b(?!\s*\()', '${1}coalesce(${2}, startofday(now()))${3}coalesce(${4}, startofday(now()))')
        }
        if ($new -ne $text) {
            $query['text'] = [System.Text.Json.Nodes.JsonValue]::Create($new)
            if ($names.ContainsKey($id)) { $names[$id] } else { "query $id" }
        }
    }
    return @($repaired)
}

function Get-DashboardDefinition([string] $Path, [switch] $Repair) {
    # The JSON document is wrapped because PowerShell would enumerate a returned JsonObject.
    $document = [System.Text.Json.Nodes.JsonNode]::Parse((Get-Content -Path $Path -Raw))
    $repairs = @(if ($Repair) { Repair-ToolkitDashboard $document })
    return [pscustomobject]@{ Document = $document; Repairs = $repairs }
}

function Import-FabricDashboard {
    <# Imports a real-time dashboard definition into the Fabric workspace (or updates the dashboard with the same title),
       connected to the Hub database. Same result as the documented "Replace with file" + "Data sources > Eventhouse /
       KQL database > Hub". -Repair applies Repair-ToolkitDashboard first. #>
    param(
        [Parameter(Mandatory)][string] $WorkspaceId,
        [Parameter(Mandatory)][string] $QueryUri,
        [Parameter(Mandatory)][string] $HubDatabaseId,
        [Parameter(Mandatory)][string] $Title,
        [Parameter(Mandatory)][string] $Path,
        [string] $Description = '',
        [switch] $Repair
    )
    $dashboardDefinition = Get-DashboardDefinition -Path $Path -Repair:$Repair
    $document = $dashboardDefinition.Document
    foreach ($key in @('$schema', 'id', 'eTag')) { $null = $document.AsObject().Remove($key) }
    $document['title'] = [System.Text.Json.Nodes.JsonValue]::Create($Title)
    $sources = 0
    foreach ($dataSource in $document['dataSources'].AsArray()) {
        if ([string]$dataSource['kind'] -notlike '*kusto*') { continue }
        $dataSource['kind'] = [System.Text.Json.Nodes.JsonValue]::Create('kusto-trident')
        $dataSource['scopeId'] = [System.Text.Json.Nodes.JsonValue]::Create('kusto-trident')
        $dataSource['clusterUri'] = [System.Text.Json.Nodes.JsonValue]::Create($QueryUri)
        $dataSource['database'] = [System.Text.Json.Nodes.JsonValue]::Create($HubDatabaseId)
        $dataSource['workspace'] = [System.Text.Json.Nodes.JsonValue]::Create($WorkspaceId)
        $sources++
    }
    if ($sources -eq 0) { throw "No Kusto data source found in $Path." }
    $payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($document.ToJsonString()))
    $definition = @{ parts = @(@{ path = 'RealTimeDashboard.json'; payload = $payload; payloadType = 'InlineBase64' }) }
    $find = { @(Get-FabricList "/workspaces/$WorkspaceId/kqlDashboards" | Where-Object { (Get-Value $_ 'displayName' '') -ieq $Title }) | Select-Object -First 1 }
    $existing = & $find
    if ($existing) {
        Invoke-Fabric -Method POST -Path "/workspaces/$WorkspaceId/kqlDashboards/$($existing.id)/updateDefinition?updateMetadata=false" -Body @{ definition = $definition } | Out-Null
        $dashboardId = [string]$existing.id
        Write-Ok "Updated the existing Fabric real-time dashboard '$Title'"
    }
    else {
        $created = Invoke-Fabric -Method POST -Path "/workspaces/$WorkspaceId/kqlDashboards" -Body @{ displayName = $Title; description = $Description; definition = $definition }
        $dashboardId = [string](Get-Value $created 'id' '')
        if (-not $dashboardId) { $dashboardId = [string](Get-Value (& $find) 'id' '') }
        Write-Ok "Imported the Fabric real-time dashboard '$Title'"
    }
    # Read the definition back to confirm Fabric kept the pages, tiles and the Hub database connection.
    $tiles = 0
    $pages = 0
    $connected = $false
    $saved = Invoke-Fabric -Method POST -Path "/workspaces/$WorkspaceId/kqlDashboards/$dashboardId/getDefinition"
    $part = @(Get-Value $saved 'definition.parts' @() | Where-Object { (Get-Value $_ 'path' '') -eq 'RealTimeDashboard.json' }) | Select-Object -First 1
    if ($part) {
        $content = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([string]$part.payload)) | ConvertFrom-Json -Depth 100
        $tiles = @(Get-Value $content 'tiles' @()).Count
        $pages = @(Get-Value $content 'pages' @()).Count
        $connected = @(Get-Value $content 'dataSources' @() | Where-Object { (Get-Value $_ 'database' '') -eq $HubDatabaseId }).Count -gt 0
    }
    return [pscustomobject]@{
        Id        = $dashboardId
        Title     = $Title
        Pages     = $pages
        Tiles     = $tiles
        Connected = $connected
        Repairs   = $dashboardDefinition.Repairs
        Url       = "https://app.fabric.microsoft.com/groups/$WorkspaceId/kustodashboards/$dashboardId`?experience=fabric-developer"
    }
}

function ConvertTo-DashboardParameterLiteral($Parameter, $Value) {
    # Kusto literal of a dashboard parameter value, as the dashboard declares it in front of the queries that use it.
    $kind = [string](Get-Value $Parameter 'kind' 'string')
    $format = {
        param($Item)
        if ($null -eq $Item) { return $(if ($kind -eq 'string') { "''" } elseif ($kind -eq 'duration') { 'timespan(null)' } else { "$kind(null)" }) }
        switch ($kind) {
            'string' { return "'" + ([string]$Item).Replace('\', '\\').Replace("'", "\'").Replace("`r", '\r').Replace("`n", '\n') + "'" }
            'bool' { return ([string]$Item).ToLowerInvariant() }
            'datetime' { return "datetime($Item)" }
            'duration' { return "timespan($Item)" }
            { $_ -in @('real', 'decimal', 'int', 'long') } { return "$kind(" + [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0}', $Item) + ')' }
            default { return [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0}', $Item) }
        }
    }
    if ((Get-Value $Parameter 'selectionType' '') -eq 'array') {
        # "All" is sent as null when allIsNull is set, otherwise as every value of the drop-down.
        if ($null -eq $Value) { return 'dynamic(null)' }
        return 'dynamic(' + (ConvertTo-Json -InputObject @($Value) -Compress -Depth 5) + ')'
    }
    return & $format $Value
}

function Test-FabricDashboardQueries {
    <# Runs every tile and parameter query of a dashboard definition against the Hub database the way the Fabric
       real-time dashboard does when it opens: parameters take their default values (query-based defaults run their own
       query first) and base queries are declared in front of the queries that use them. Read-only. A tile whose query
       fails shows "An error occurred" in the dashboard; a tile whose query returns no rows shows "No results". #>
    param(
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][string] $QueryUri,
        [string] $Database = 'Hub',
        [switch] $Repair,
        [hashtable] $ParameterValues = @{},
        [string] $Prelude = ''
    )
    $started = Get-Date
    $definition = (Get-DashboardDefinition -Path $Path -Repair:$Repair).Document.ToJsonString() | ConvertFrom-Json -Depth 100
    $queries = @{}
    foreach ($query in @(Get-Value $definition 'queries' @())) { $queries[[string]$query.id] = $query }
    $bases = @{}
    foreach ($base in @(Get-Value $definition 'baseQueries' @())) { $bases[[string]$base.variableName] = [string]$base.queryId }
    $pages = @{}
    foreach ($page in @(Get-Value $definition 'pages' @())) { $pages[[string]$page.id] = [string]$page.name }
    $parameters = @(Get-Value $definition 'parameters' @())
    # Variable names in the order the dashboard declares them; a time range parameter declares a start and an end.
    $variables = [System.Collections.Generic.List[object]]::new()
    foreach ($parameter in $parameters) {
        $label = [string](Get-Value $parameter 'displayName' '')
        if ((Get-Value $parameter 'kind' '') -eq 'duration') {
            foreach ($name in @((Get-Value $parameter 'beginVariableName' '_startTime'), (Get-Value $parameter 'endVariableName' '_endTime'))) { $variables.Add([pscustomobject]@{ Name = [string]$name; Label = $label }) }
        }
        else { $variables.Add([pscustomobject]@{ Name = [string](Get-Value $parameter 'variableName' ''); Label = $label }) }
    }
    $values = [ordered]@{}
    $missing = @{}
    $run = { param([string] $Text) @(Invoke-KustoCommand -ClusterUri $QueryUri -Database $Database -Command $Text -Query -MaxAttempts 2 -TimeoutSec 180) }
    $compose = {
        param([string] $QueryId)
        $text = [string]$queries[$QueryId].text
        if ($text.TrimStart().StartsWith('.')) { return $text }
        $order = [System.Collections.Generic.List[string]]::new()
        $visit = {
            param([string] $Name)
            if ($order.Contains($Name) -or -not $bases.ContainsKey($Name)) { return }
            foreach ($dependency in @(Get-Value $queries[$bases[$Name]] 'usedVariables' @())) { & $visit ([string]$dependency) }
            $order.Add($Name)
        }
        foreach ($variable in @(Get-Value $queries[$QueryId] 'usedVariables' @())) { & $visit ([string]$variable) }
        $body = (@(foreach ($name in $order) { "let $name = view () {`n$([string]$queries[$bases[$name]].text)`n};" }) + $text) -join "`n"
        $declarations = foreach ($variable in $variables) {
            $name = $variable.Name
            if (-not $name -or $body -cnotmatch "(?<!\w)$([regex]::Escape($name))(?!\w)") { continue }
            if ($missing.ContainsKey($name)) { throw "the '$($variable.Label)' parameter has no value ($($missing[$name]))" }
            if ($values.Contains($name)) { "let $name = $($values[$name]);" }
        }
        return (@($Prelude) + @($declarations) + $body | Where-Object { $_ }) -join "`n"
    }
    foreach ($parameter in $parameters) {
        $default = Get-Value $parameter 'defaultValue'
        if ((Get-Value $parameter 'kind' '') -eq 'duration') {
            # Default time range: "last N units" (dynamic) or fixed start and end (milliseconds since 1970).
            $begin = [string](Get-Value $parameter 'beginVariableName' '_startTime')
            $end = [string](Get-Value $parameter 'endVariableName' '_endTime')
            if ((Get-Value $default 'kind' '') -eq 'fixed') {
                $values[$begin] = "unixtime_milliseconds_todatetime($([long](Get-Value $default 'start' 0)))"
                $values[$end] = "unixtime_milliseconds_todatetime($([long](Get-Value $default 'end' 0)))"
            }
            else {
                $unit = ([string](Get-Value $default 'unit' 'days')).TrimEnd('s')
                $values[$begin] = "datetime_add('$unit', -$([int](Get-Value $default 'count' 1)), now())"
                $values[$end] = 'now()'
            }
            foreach ($name in @($begin, $end)) { if ($ParameterValues.ContainsKey($name)) { $values[$name] = [string]$ParameterValues[$name] } }
            continue
        }
        $name = [string](Get-Value $parameter 'variableName' '')
        if ($ParameterValues.ContainsKey($name)) {
            $values[$name] = ConvertTo-DashboardParameterLiteral $parameter $ParameterValues[$name]
            continue
        }
        $source = Get-Value $parameter 'dataSource'
        $queryId = [string](Get-Value $source 'queryRef.queryId' '')
        $valueColumn = [string](Get-Value $source 'columns.value' '')
        $isArray = (Get-Value $parameter 'selectionType' '') -eq 'array'
        switch ([string](Get-Value $default 'kind' 'no-selection')) {
            'value' { $values[$name] = ConvertTo-DashboardParameterLiteral $parameter (Get-Value $default 'value') }
            'values' { $values[$name] = ConvertTo-DashboardParameterLiteral $parameter @(Get-Value $default 'values' @()) }
            'all' {
                if (-not $isArray -or (Get-Value $parameter 'allIsNull' $false)) { $values[$name] = ConvertTo-DashboardParameterLiteral $parameter $null }
                elseif ($queryId) {
                    try {
                        $rows = @(& $run (& $compose $queryId))
                        $column = if ($valueColumn) { $valueColumn } elseif ($rows.Count) { @($rows[0].PSObject.Properties)[0].Name } else { '' }
                        $values[$name] = ConvertTo-DashboardParameterLiteral $parameter @($rows | ForEach-Object { Get-Value $_ $column })
                    }
                    catch { $missing[$name] = "its query failed: $($_.Exception.Message)" }
                }
                else { $values[$name] = ConvertTo-DashboardParameterLiteral $parameter @(Get-Value $source 'values' @() | ForEach-Object { Get-Value $_ 'value' }) }
            }
            'query-result' {
                try {
                    $rows = @(& $run (& $compose $queryId))
                    if ($rows.Count -eq 0) { $missing[$name] = 'its query returned no rows' }
                    else {
                        $column = if ($valueColumn) { $valueColumn } else { @($rows[0].PSObject.Properties)[0].Name }
                        $values[$name] = ConvertTo-DashboardParameterLiteral $parameter (Get-Value $rows[0] $column)
                    }
                }
                catch { $missing[$name] = "its query failed: $($_.Exception.Message)" }
            }
            default {
                if ($isArray) { $values[$name] = 'dynamic([])' }
                else { $missing[$name] = 'no default value' }
            }
        }
    }
    $targets = [ordered]@{}
    foreach ($tile in @(Get-Value $definition 'tiles' @())) {
        $queryId = [string](Get-Value $tile 'queryRef.queryId' '')
        if ($queryId -and -not $targets.Contains($queryId)) { $targets[$queryId] = "$($pages[[string]$tile.pageId]) / $([string](Get-Value $tile 'title' ''))" }
    }
    foreach ($parameter in $parameters) {
        $queryId = [string](Get-Value $parameter 'dataSource.queryRef.queryId' '')
        if ($queryId -and -not $targets.Contains($queryId)) { $targets[$queryId] = "parameter $([string](Get-Value $parameter 'displayName' (Get-Value $parameter 'variableName' '')))" }
    }
    $results = foreach ($queryId in $targets.Keys) {
        try {
            $rows = @(& $run (& $compose $queryId))
            [pscustomobject]@{ Name = $targets[$queryId]; Ok = $true; Rows = $rows.Count; Error = '' }
        }
        catch {
            $message = (($_.Exception.Message -split '\r?\n')[0]).Trim() -replace '^HTTP \d+ for POST \S+ : ', ''
            [pscustomobject]@{ Name = $targets[$queryId]; Ok = $false; Rows = 0; Error = $message }
        }
    }
    $results = @($results)
    return [pscustomobject]@{
        Dashboard  = [string](Get-Value $definition 'title' (Split-Path $Path -Leaf))
        Queries    = $results.Count
        Passed     = @($results | Where-Object Ok).Count
        WithRows   = @($results | Where-Object { $_.Ok -and $_.Rows -gt 0 }).Count
        Failed     = @($results | Where-Object { -not $_.Ok })
        Empty      = @($results | Where-Object { $_.Ok -and $_.Rows -eq 0 })
        Parameters = $values
        NoValue    = $missing
        Seconds    = [int]((Get-Date) - $started).TotalSeconds
        Results    = $results
    }
}
#endregion

#region Step implementations
function Get-EffectiveTemplateParameters {
    $raw = Get-Content -Path $TemplateParameterFile -Raw | ConvertFrom-Json -AsHashtable
    $fileParameters = Get-Value $raw 'parameters' @{}
    $values = [ordered]@{}
    foreach ($key in $fileParameters.Keys) {
        $entry = $fileParameters[$key]
        if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('value') -and $null -ne $entry['value']) { $values[$key] = $entry['value'] }
    }
    $values['hubName'] = Get-HubNameValue
    if ($Location) { $values['location'] = $Location }
    if (-not $values.Contains('location') -or -not $values['location']) { throw 'No location. Pass -Location or set "location" in the parameters file.' }
    $values['location'] = ([string]$values['location']).ToLowerInvariant().Replace(' ', '')
    # Fabric is the data store: never deploy Azure Data Explorer. fabricQueryUri is set once the eventhouse exists.
    $values['dataExplorerName'] = ''
    $values['fabricQueryUri'] = ''
    if ($HubVirtualNetworkAddressPrefix) { $values['virtualNetworkAddressPrefix'] = $HubVirtualNetworkAddressPrefix }
    # Recommendations (Azure Resource Graph queries, including Azure Hybrid Benefit) feed the optimization dashboard.
    $values['enableRecommendations'] = -not $SkipRecommendations
    $values['enableAHBRecommendations'] = -not $SkipRecommendations
    # This script creates the exports itself; managed exports stay off unless explicitly enabled in the file.
    if (-not $values.Contains('enableManagedExports')) { $values['enableManagedExports'] = $false }
    # Toolkit 15 keeps the hub's current retention (settings.json) when a value is not passed, so only explicit values are sent.
    if ($null -ne $ExportRetentionInDays) { $values['exportRetentionInDays'] = [int]$ExportRetentionInDays }
    if ($null -ne $IngestionRetentionInMonths) { $values['ingestionRetentionInMonths'] = [int]$IngestionRetentionInMonths }
    if ($null -ne $RawRetentionInDays) { $values['dataExplorerRawRetentionInDays'] = [int]$RawRetentionInDays }
    if ($null -ne $FinalRetentionInMonths) { $values['dataExplorerFinalRetentionInMonths'] = [int]$FinalRetentionInMonths }
    # Always private: VNet mode (default outbound access) or Private mode (NAT Gateway); enableNatGateway is set once the mode is known.
    $values['enablePublicAccess'] = $false
    $values['enableNatGateway'] = $false
    $mergedTags = @{}
    foreach ($source in @((Get-Value $values 'tags' @{}), $Tags)) { foreach ($key in $source.Keys) { $mergedTags[$key] = $source[$key] } }
    $values['tags'] = $mergedTags
    $prefix = [string](Get-Value $values 'virtualNetworkAddressPrefix' '10.20.30.0/26')
    if ($prefix -notmatch '^\d{1,3}(\.\d{1,3}){3}/(\d|1\d|2[0-6])$') { throw "virtualNetworkAddressPrefix '$prefix' must be a valid CIDR of /26 or larger." }
    return $values
}

function Get-RetentionPlan($TemplateValues, $Settings) {
    # Effective retention per setting: a value sent to the template (parameter or parameters file), else the hub's current
    # value (HubSettings), else the toolkit default for a new hub.
    $pick = {
        param([string] $Key, $Current, [int] $Default)
        if ($TemplateValues.Contains($Key)) { return [pscustomobject]@{ Value = [int]$TemplateValues[$Key]; Source = 'set' } }
        if ($null -ne $Current) { return [pscustomobject]@{ Value = [int]$Current; Source = 'kept' } }
        return [pscustomobject]@{ Value = $Default; Source = 'default' }
    }
    return [pscustomobject]@{
        Raw       = & $pick 'dataExplorerRawRetentionInDays' (Get-Value $Settings 'RawDays') 0
        Final     = & $pick 'dataExplorerFinalRetentionInMonths' (Get-Value $Settings 'FinalMonths') 13
        Ingestion = & $pick 'ingestionRetentionInMonths' (Get-Value $Settings 'IngestionMonths') 13
        Msexports = & $pick 'exportRetentionInDays' (Get-Value $Settings 'MsexportsDays') 0
    }
}

function Format-RetentionPlan($Plan) {
    $sources = @{ set = 'set'; kept = 'kept'; default = 'new hub default' }
    return 'raw tables {0} day(s) [{1}], final tables {2} month(s) [{3}], ingestion {4} month(s) [{5}], msexports {6} day(s) [{7}]' -f
    $Plan.Raw.Value, $sources[$Plan.Raw.Source], $Plan.Final.Value, $sources[$Plan.Final.Source], $Plan.Ingestion.Value, $sources[$Plan.Ingestion.Source], $Plan.Msexports.Value, $sources[$Plan.Msexports.Source]
}

function Get-HubResourceIds($Outputs, [hashtable] $TemplateValues) {
    $storageId = [string](Get-Value $Outputs 'storageAccountId.value')
    $factoryName = [string](Get-Value $Outputs 'dataFactoryName.value')
    return [pscustomobject]@{
        StorageId         = $storageId
        StorageName       = $storageId.Split('/')[-1]
        DataFactoryName   = $factoryName
        DataFactoryId     = "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.DataFactory/factories/$factoryName"
        QueryUri          = [string](Get-Value $Outputs 'clusterUri.value' '')
        HubDatabase       = [string](Get-Value $Outputs 'hubDbName.value' 'Hub')
        IngestionDatabase = [string](Get-Value $Outputs 'ingestionDbName.value' 'Ingestion')
        PrincipalId       = [string](Get-Value $Outputs 'managedIdentityId.value' '')
        StorageUrlPowerBI = [string](Get-Value $Outputs 'storageUrlForPowerBI.value' '')
        Location          = [string]$TemplateValues['location']
    }
}

function Get-HubDnsZoneNames {
    # Private endpoints of a Fabric hub: storage (blob, dfs), Data Factory (dataFactory, portal); Key Vault is added when present.
    return @('privatelink.blob.core.windows.net', 'privatelink.dfs.core.windows.net', 'privatelink.datafactory.azure.net', 'privatelink.adf.azure.com')
}

function Get-PrivateDnsZonePlan([string[]] $ZoneNames, [string] $VirtualNetworkId, [string] $DnsSubscription, [string] $DnsResourceGroup) {
    <# Per zone: Reuse the zone already linked to the virtual network (any subscription), else Link the zone that exists
       in the DNS resource group, else Create it there. A virtual network can link only one zone of a given name. #>
    $linked = @{}
    $query = "resources | where type =~ 'microsoft.network/privatednszones/virtualnetworklinks' | where tolower(tostring(properties.virtualNetwork.id)) == '$($VirtualNetworkId.ToLowerInvariant())' | project id"
    foreach ($row in @(Invoke-ResourceGraph $query)) {
        $zoneId = ($row.id -split '/virtualNetworkLinks/')[0]
        $linked[$zoneId.Split('/')[-1].ToLowerInvariant()] = $zoneId
    }
    $inGroup = @{}
    foreach ($zone in @(Get-ArmList "/subscriptions/$DnsSubscription/resourceGroups/$DnsResourceGroup/providers/Microsoft.Network/privateDnsZones?api-version=2024-06-01")) {
        $inGroup[$zone.name.ToLowerInvariant()] = $zone
    }
    $hubRgPrefix = "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/".ToLowerInvariant()
    foreach ($name in $ZoneNames) {
        if ($linked.ContainsKey($name)) {
            if ($linked[$name].ToLowerInvariant().StartsWith($hubRgPrefix)) {
                throw "Your virtual network is linked to the hub-internal DNS zone $name in $ResourceGroupName. Remove that link; hub-internal zones must stay linked only to the hub network."
            }
            [pscustomobject]@{ Name = $name; Id = $linked[$name]; Action = 'Reuse' }
        }
        elseif ($inGroup.ContainsKey($name)) {
            if ((Get-Value $inGroup[$name] 'tags.ftk-tool' '') -eq 'FinOps hubs') {
                throw "Zone $name in resource group $DnsResourceGroup belongs to a FinOps hub's internal network. Use the resource group that holds your own private DNS zones."
            }
            [pscustomobject]@{ Name = $name; Id = $inGroup[$name].id; Action = 'Link' }
        }
        else {
            [pscustomobject]@{ Name = $name; Id = "/subscriptions/$DnsSubscription/resourceGroups/$DnsResourceGroup/providers/Microsoft.Network/privateDnsZones/$name"; Action = 'Create' }
        }
    }
}

function Get-PortalRecordOwner($Record) {
    <# A private DNS record written by a private endpoint names that endpoint (and its resource GUID) in its metadata.
       The shared Data Factory Studio (portal) record is only worth reusing while that endpoint and the data factory
       behind it exist; a record left behind by a deleted hub resolves Data Factory Studio to an address that no
       longer works. Records that cannot be traced are reused, as before. #>
    $creator = [string](Get-Value $Record 'properties.metadata.creator' '')
    $match = [regex]::Match($creator, 'private endpoint (?<name>\S+) with resource guid (?<guid>[0-9a-fA-F-]{36})')
    if (-not $match.Success) { return [pscustomobject]@{ Reusable = $true; Reason = 'record not written by a private endpoint, so it is managed outside this script' } }
    $endpointName = $match.Groups['name'].Value
    $owner = @(Invoke-ResourceGraph ("resources | where type =~ 'microsoft.network/privateendpoints' | where tostring(properties.resourceGuid) =~ '{0}' " -f $match.Groups['guid'].Value +
            "| project id, target = tostring(properties.privateLinkServiceConnections[0].properties.privateLinkServiceId), manualTarget = tostring(properties.manualPrivateLinkServiceConnections[0].properties.privateLinkServiceId)")) | Select-Object -First 1
    if (-not $owner) { return [pscustomobject]@{ Reusable = $true; Reason = "owned by private endpoint $endpointName, which is not visible to you" } }
    $target = if ($owner.target) { [string]$owner.target } else { [string]$owner.manualTarget }
    if (-not $target) { return [pscustomobject]@{ Reusable = $true; Reason = "owned by private endpoint $endpointName" } }
    try { $exists = [bool](Invoke-Arm -Path "$target`?api-version=2018-06-01" -AllowNotFound -MaxAttempts 3) }
    catch { return [pscustomobject]@{ Reusable = $true; Reason = "owned by private endpoint $endpointName (its data factory could not be checked)" } }
    if (-not $exists) { return [pscustomobject]@{ Reusable = $false; Reason = "its private endpoint $endpointName points to data factory $($target.Split('/')[-1]), which no longer exists" } }
    return [pscustomobject]@{ Reusable = $true; Reason = "owned by private endpoint $endpointName of data factory $($target.Split('/')[-1])" }
}

function Set-HubPrivateEndpoints($Hub, $VirtualNetwork, [string] $SubnetId, [string] $VnetSubscription, [string] $EndpointResourceGroup,
    [string] $DnsSubscription, [string] $DnsResourceGroup, [hashtable] $ResourceTags) {
    $zones = @{
        blob   = 'privatelink.blob.core.windows.net'
        dfs    = 'privatelink.dfs.core.windows.net'
        vault  = 'privatelink.vaultcore.azure.net'
        adf    = 'privatelink.datafactory.azure.net'
        portal = 'privatelink.adf.azure.com'
    }
    $definitions = [System.Collections.Generic.List[object]]::new()
    $add = {
        param([string] $ResourceName, [string] $ResourceId, [string] $GroupId, [string[]] $ZoneNames)
        $peName = "pe-$ResourceName-$($GroupId.ToLowerInvariant())"
        if ($peName.Length -gt 60) { $peName = $peName.Substring(0, 60) }
        $definitions.Add([pscustomobject]@{ Name = $peName; ResourceId = $ResourceId; GroupId = $GroupId; Zones = $ZoneNames })
    }
    & $add $Hub.StorageName $Hub.StorageId 'blob' @($zones.blob)
    & $add $Hub.StorageName $Hub.StorageId 'dfs' @($zones.dfs)
    foreach ($vault in @(Get-ArmList "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.KeyVault/vaults?api-version=2023-07-01")) {
        & $add $vault.name $vault.id 'vault' @($zones.vault)
    }
    & $add $Hub.DataFactoryName $Hub.DataFactoryId 'dataFactory' @($zones.adf)
    & $add $Hub.DataFactoryName $Hub.DataFactoryId 'portal' @($zones.portal)

    $zoneIds = @{}
    if (-not $SkipPrivateDnsZones) {
        $requiredZones = @($definitions | ForEach-Object { $_.Zones } | Sort-Object -Unique)
        $dnsPlan = @(Get-PrivateDnsZonePlan -ZoneNames $requiredZones -VirtualNetworkId $VirtualNetwork.id -DnsSubscription $DnsSubscription -DnsResourceGroup $DnsResourceGroup)
        foreach ($zone in $dnsPlan) {
            $zoneIds[$zone.Name] = $zone.Id
            if ($zone.Action -eq 'Reuse') { Write-Info "Reusing private DNS zone already linked to the virtual network: $($zone.Id)" }
        }
        $toLink = @($dnsPlan | Where-Object Action -ne 'Reuse')
        if ($toLink.Count -gt 0) {
            $toCreate = @($toLink | Where-Object Action -eq 'Create' | ForEach-Object Name)
            # Unique per virtual network: same-named networks in other subscriptions can share central zones.
            $linkName = "$($VirtualNetwork.name)-$((New-DeterministicGuid $VirtualNetwork.id).Substring(0, 8))"
            Write-Info "Private DNS zones in $DnsResourceGroup (subscription $DnsSubscription) - create: $($toCreate.Count), link to $($VirtualNetwork.name): $($toLink.Count)"
            $dnsTemplate = ConvertTo-Minified (Get-Content -Path (Join-Path $PSScriptRoot 'modules/private-dns-zones.json') -Raw)
            Invoke-GroupDeployment -Subscription $DnsSubscription -ResourceGroup $DnsResourceGroup -NamePrefix 'finopshub-dns' -TemplateJson $dnsTemplate -MaxAttempts 3 -TimeoutMinutes 30 -Parameters @{
                zonesToCreate    = $toCreate
                zonesToLink      = @($toLink | ForEach-Object Name)
                virtualNetworkId = $VirtualNetwork.id
                linkName         = $linkName
                tags             = $ResourceTags
            } | Out-Null
        }

        # There is a single Data Factory Studio (portal) endpoint for all factories: one portal private endpoint per
        # DNS zone. Keep ours if it exists, otherwise reuse a portal record that another private endpoint already owns,
        # unless that endpoint or the data factory behind it is gone - then this hub's portal endpoint takes it over.
        $portalDefinition = $definitions | Where-Object { $_.GroupId -eq 'portal' } | Select-Object -First 1
        $ourPortal = Invoke-Arm -Path "/subscriptions/$VnetSubscription/resourceGroups/$EndpointResourceGroup/providers/Microsoft.Network/privateEndpoints/$($portalDefinition.Name)?api-version=2024-05-01" -AllowNotFound
        $portalRecord = Invoke-Arm -Path "$($zoneIds[$zones.portal])/A/portal?api-version=2024-06-01" -AllowNotFound
        $script:PortalRecord = [pscustomobject]@{ Action = $(if ($ourPortal) { 'Own' } else { 'Created' }); Reason = '' }
        if (-not $ourPortal -and $portalRecord) {
            $owner = Get-PortalRecordOwner -Record $portalRecord.Content
            if ($owner.Reusable) {
                Write-Info "Data Factory Studio already resolves privately through an existing portal record in $($zones.portal) ($($owner.Reason)); reusing it instead of creating a second portal endpoint."
                $null = $definitions.Remove($portalDefinition)
                $script:PortalRecord = [pscustomobject]@{ Action = 'Reused'; Reason = $owner.Reason }
            }
            else {
                Write-Info "The Data Factory Studio (portal) record in $($zones.portal) is stale: $($owner.Reason). This hub's portal private endpoint takes it over."
                $script:PortalRecord = [pscustomobject]@{ Action = 'TakenOver'; Reason = $owner.Reason }
            }
        }
    }

    $endpoints = @($definitions | ForEach-Object {
            $definition = $_
            [ordered]@{
                name                 = $definition.Name
                privateLinkServiceId = $definition.ResourceId
                groupId              = $definition.GroupId
                privateDnsZoneIds    = @(if ($SkipPrivateDnsZones) { } else { $definition.Zones | ForEach-Object { $zoneIds[$_] } })
            }
        })
    Set-ResourceGroup -Subscription $VnetSubscription -Name $EndpointResourceGroup -RegionName $VirtualNetwork.location -ResourceTags $ResourceTags | Out-Null
    Write-Info "Creating/updating $($endpoints.Count) private endpoints in $EndpointResourceGroup (subnet $PrivateEndpointSubnetName)..."
    $peTemplate = ConvertTo-Minified (Get-Content -Path (Join-Path $PSScriptRoot 'modules/private-endpoints.json') -Raw)
    Invoke-GroupDeployment -Subscription $VnetSubscription -ResourceGroup $EndpointResourceGroup -NamePrefix 'finopshub-pe' -TemplateJson $peTemplate -MaxAttempts 3 -TimeoutMinutes 45 -Parameters @{
        location         = $VirtualNetwork.location
        subnetId         = $SubnetId
        privateEndpoints = $endpoints
        tags             = $ResourceTags
    } | Out-Null

    # Approve any connection that ended up pending (for example when permissions on the target are delegated).
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($definition in $definitions) {
        $peId = "/subscriptions/$VnetSubscription/resourceGroups/$EndpointResourceGroup/providers/Microsoft.Network/privateEndpoints/$($definition.Name)"
        $pe = (Invoke-Arm -Path "$peId`?api-version=2024-05-01").Content
        $connection = @(@(Get-Value $pe 'properties.privateLinkServiceConnections' @()) + @(Get-Value $pe 'properties.manualPrivateLinkServiceConnections' @())) | Select-Object -First 1
        $status = Get-Value $connection 'properties.privateLinkServiceConnectionState.status' 'Unknown'
        if ($status -eq 'Pending') {
            $targetConnections = @(Get-Value (Invoke-Arm -Path "$($definition.ResourceId)/privateEndpointConnections?api-version=$(Get-PrivateLinkApiVersion $definition.ResourceId)").Content 'value' @())
            foreach ($targetConnection in $targetConnections) {
                if ((Get-Value $targetConnection 'properties.privateEndpoint.id' '') -ieq $peId) {
                    $approval = @{ properties = @{ privateLinkServiceConnectionState = @{ status = 'Approved'; description = "Approved by $script:ScriptName" } } }
                    Invoke-Arm -Method PUT -Path "$($targetConnection.id)?api-version=$(Get-PrivateLinkApiVersion $definition.ResourceId)" -Body $approval | Out-Null
                    $status = 'Approved'
                }
            }
        }
        $records = [System.Collections.Generic.List[string]]::new()
        $endpointIps = [System.Collections.Generic.List[string]]::new()
        foreach ($nicRef in @(Get-Value $pe 'properties.networkInterfaces' @())) {
            $nic = (Invoke-Arm -Path "$($nicRef.id)?api-version=2024-05-01").Content
            foreach ($ipConfig in @(Get-Value $nic 'properties.ipConfigurations' @())) {
                $ip = Get-Value $ipConfig 'properties.privateIPAddress'
                $endpointIps.Add($ip)
                foreach ($fqdn in @(Get-Value $ipConfig 'properties.privateLinkConnectionProperties.fqdns' @())) { $records.Add("$fqdn=$ip") }
            }
        }
        $dnsIssues = @()
        if (-not $SkipPrivateDnsZones -and $definition.Zones.Count -gt 0) {
            $dnsIssues = @(Get-EndpointDnsIssue -PrivateEndpointId $peId -EndpointIps $endpointIps.ToArray())
            $zoneGroupPath = "$peId/privateDnsZoneGroups/default?api-version=2024-05-01"
            $zoneGroup = Invoke-Arm -Path $zoneGroupPath -AllowNotFound
            $staleRecord = @($dnsIssues | Where-Object { $_ -like '*no record*' }).Count -gt 0 -or ($definition.GroupId -eq 'portal' -and $dnsIssues.Count -gt 0 -and $script:PortalRecord.Action -eq 'TakenOver')
            if ($zoneGroup -and $staleRecord) {
                # Records can disappear when another private endpoint sharing the zone is deleted, and a taken-over portal
                # record can still hold the old address: re-register ours.
                Write-Info "Re-registering the DNS records of $($definition.Name)..."
                $configs = @(Get-Value $zoneGroup.Content 'properties.privateDnsZoneConfigs' @() | ForEach-Object { @{ name = $_.name; properties = @{ privateDnsZoneId = $_.properties.privateDnsZoneId } } })
                Wait-ArmAsyncOperation (Invoke-Arm -Method DELETE -Path $zoneGroupPath -OkStatus 200, 202, 204)
                Wait-ArmAsyncOperation (Invoke-Arm -Method PUT -Path $zoneGroupPath -Body @{ properties = @{ privateDnsZoneConfigs = $configs } } -OkStatus 200, 201)
                $dnsIssues = @(Get-EndpointDnsIssue -PrivateEndpointId $peId -EndpointIps $endpointIps.ToArray())
            }
        }
        $results.Add([pscustomobject]@{ Name = $definition.Name; GroupId = $definition.GroupId; Status = $status; Records = $records.ToArray(); DnsIssues = $dnsIssues })
        if ($status -ne 'Approved') { Write-Warn "Private endpoint $($definition.Name) connection status is '$status'." }
        foreach ($issue in $dnsIssues) { Write-Warn "Private endpoint $($definition.Name): DNS record does not point to the endpoint ($issue)." }
    }
    return $results.ToArray()
}

function Get-EndpointDnsIssue([string] $PrivateEndpointId, [string[]] $EndpointIps) {
    $zoneGroup = Invoke-Arm -Path "$PrivateEndpointId/privateDnsZoneGroups/default?api-version=2024-05-01" -AllowNotFound
    if (-not $zoneGroup) { return 'DNS zone group missing' }
    foreach ($config in @(Get-Value $zoneGroup.Content 'properties.privateDnsZoneConfigs' @())) {
        $zoneId = Get-Value $config 'properties.privateDnsZoneId'
        foreach ($recordSet in @(Get-Value $config 'properties.recordSets' @() | Where-Object { (Get-Value $_ 'recordType') -eq 'A' })) {
            $record = Invoke-Arm -Path "$zoneId/A/$($recordSet.recordSetName)?api-version=2024-06-01" -AllowNotFound
            $zoneIpList = @(Get-Value $record 'Content.properties.aRecords' @() | ForEach-Object { Get-Value $_ 'ipv4Address' })
            if (@($zoneIpList | Where-Object { $EndpointIps -contains $_ }).Count -eq 0) {
                "$($recordSet.fqdn) -> $(if ($zoneIpList) { $zoneIpList -join ',' } else { 'no record' })"
            }
        }
    }
}

function Wait-ArmAsyncOperation($Response, [int] $TimeoutMinutes = 10) {
    if (-not $Response) { return }
    $url = @($Response.Headers['Azure-AsyncOperation'])[0]
    if (-not $url) { return }
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    do {
        Start-Sleep -Seconds 5
        $state = Get-Value (Invoke-Arm -Path $url).Content 'status' 'InProgress'
    } while ($state -notin 'Succeeded', 'Failed', 'Canceled' -and (Get-Date) -lt $deadline)
    if ($state -ne 'Succeeded') { throw "Asynchronous operation ended with status '$state'." }
}

function Get-PrivateLinkApiVersion([string] $ResourceId) {
    switch -Regex ($ResourceId) {
        'Microsoft.Storage/' { return '2023-05-01' }
        'Microsoft.KeyVault/' { return '2023-07-01' }
        'Microsoft.DataFactory/' { return '2018-06-01' }
        default { return '2023-05-01' }
    }
}

function Sync-ManagedPrivateEndpoints($Hub) {
    <# Data Factory caches the state of its managed private endpoints and can keep reporting 'Pending' long after the
       target approved the connection, so the target resource is used as the source of truth (and pending ones are approved). #>
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($endpoint in @(Get-ArmList "$($Hub.DataFactoryId)/managedVirtualNetworks/default/managedPrivateEndpoints?api-version=2018-06-01")) {
        $targetId = Get-Value $endpoint 'properties.privateLinkResourceId' ''
        $endpointId = Get-Value $endpoint 'properties.resourceId' ''
        $factoryStatus = Get-Value $endpoint 'properties.connectionState.status' 'Unknown'
        $status = $factoryStatus
        if ($targetId -and $endpointId) {
            try {
                $apiVersion = Get-PrivateLinkApiVersion $targetId
                $connection = @(Get-ArmList "$targetId/privateEndpointConnections?api-version=$apiVersion") |
                    Where-Object { (Get-Value $_ 'properties.privateEndpoint.id' '') -ieq $endpointId } | Select-Object -First 1
                if ($connection) {
                    $status = Get-Value $connection 'properties.privateLinkServiceConnectionState.status' $factoryStatus
                    if ($status -eq 'Pending') {
                        $approval = @{ properties = @{ privateLinkServiceConnectionState = @{ status = 'Approved'; description = "Approved by $script:ScriptName" } } }
                        Invoke-Arm -Method PUT -Path "$($connection.id)?api-version=$apiVersion" -Body $approval -RetryOnConflict | Out-Null
                        $status = 'Approved'
                        Write-Info "Approved Data Factory managed private endpoint '$($endpoint.name)' on $(($targetId -split '/')[-1])."
                    }
                }
            }
            catch { Write-Info "Could not read the private endpoint connections of $(($targetId -split '/')[-1]): $($_.Exception.Message)" }
        }
        $results.Add([pscustomobject]@{ Name = $endpoint.name; Target = ($targetId -split '/')[-1]; FactoryStatus = $factoryStatus; Status = $status })
    }
    return $results.ToArray()
}

function Set-HubCostExport([string] $Scope, [string] $Name, [string] $Recurrence, [string] $StorageId, [string] $DataVersion) {
    $path = "$Scope/providers/Microsoft.CostManagement/exports/$Name`?api-version=$script:ExportsApiVersion"
    $existing = Invoke-Arm -Path $path -AllowNotFound
    $from = [DateTime]::UtcNow.Date.AddDays(1)
    $body = [ordered]@{
        identity   = @{ type = 'SystemAssigned' }
        location   = 'global'
        properties = [ordered]@{
            exportDescription     = "FOCUS cost export for FinOps hub storage $($StorageId.Split('/')[-1]) ($script:ScriptName)"
            schedule              = [ordered]@{
                status           = 'Active'
                recurrence       = $Recurrence
                recurrencePeriod = [ordered]@{ from = $from.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'"); to = $from.AddYears(5).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") }
            }
            format                = 'Parquet'
            compressionMode       = 'Snappy'
            partitionData         = $true
            dataOverwriteBehavior = 'CreateNewReport'
            deliveryInfo          = @{ destination = [ordered]@{ type = 'AzureBlob'; resourceId = $StorageId; container = 'msexports'; rootFolderPath = ($Scope.Trim('/') -replace '^providers/Microsoft.Billing/', '') } }
            definition            = [ordered]@{
                type      = 'FocusCost'
                timeframe = $(if ($Recurrence -eq 'Monthly') { 'TheLastMonth' } else { 'MonthToDate' })
                dataSet   = [ordered]@{ granularity = 'Daily'; configuration = @{ dataVersion = $DataVersion } }
            }
        }
    }
    if ($existing) { $body['eTag'] = Get-Value $existing.Content 'eTag' }
    Invoke-Arm -Method PUT -Path $path -Body $body -OkStatus 200, 201 | Out-Null
    return "$Scope/providers/Microsoft.CostManagement/exports/$Name"
}

function Invoke-HubCostExportRun([string] $ExportId, [Nullable[DateTime]] $MonthStart) {
    $body = $null
    if ($MonthStart) {
        $start = [DateTime]$MonthStart
        $end = $start.AddMonths(1).AddSeconds(-1)
        $yesterday = [DateTime]::UtcNow.Date.AddSeconds(-1)
        if ($end -gt $yesterday) { $end = $yesterday }
        $body = @{ timePeriod = @{ from = $start.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'"); to = $end.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") } }
    }
    Invoke-Arm -Method POST -Path "$ExportId/run?api-version=$script:ExportsApiVersion" -Body $body -OkStatus 200, 202, 204 -MaxAttempts 10 | Out-Null
}

function Set-AllCostExports($Hub, [string[]] $Scopes, [bool] $GrantReader) {
    $results = [System.Collections.Generic.List[object]]::new()
    $currentMonth = [DateTime]::new([DateTime]::UtcNow.Year, [DateTime]::UtcNow.Month, 1, 0, 0, 0, [DateTimeKind]::Utc)
    foreach ($scope in $Scopes) {
        $result = [ordered]@{ Scope = $scope; Exports = @(); Backfilled = 0; DataVersion = $FocusDatasetVersion; Error = $null }
        try {
            if ($scope -match '^/subscriptions/([0-9a-fA-F-]{36})') {
                Register-Providers -Subscription $Matches[1] -Namespaces @('Microsoft.CostManagementExports')
            }
            $version = $FocusDatasetVersion
            $daily = $null
            try { $daily = Set-HubCostExport -Scope $scope -Name "ftk-$($Hub.StorageName)-daily" -Recurrence 'Daily' -StorageId $Hub.StorageId -DataVersion $version }
            catch {
                if ($version -ne '1.0r2' -and ([int]$_.Exception.Data['StatusCode']) -eq 400) {
                    Write-Warn "FOCUS $version was rejected for $scope ($($_.Exception.Message)); falling back to 1.0r2."
                    $version = '1.0r2'
                    $daily = Set-HubCostExport -Scope $scope -Name "ftk-$($Hub.StorageName)-daily" -Recurrence 'Daily' -StorageId $Hub.StorageId -DataVersion $version
                }
                else { throw }
            }
            $monthly = Set-HubCostExport -Scope $scope -Name "ftk-$($Hub.StorageName)-monthly" -Recurrence 'Monthly' -StorageId $Hub.StorageId -DataVersion $version
            $result.DataVersion = $version
            $result.Exports = @($daily, $monthly)
            Write-Ok "Exports ready for $scope (FOCUS $version)"

            try { Invoke-HubCostExportRun -ExportId $daily; Write-Info 'Started month-to-date export run.' }
            catch { Write-Warn "Could not start the month-to-date run for ${scope}: $($_.Exception.Message)" }
            for ($i = 1; $i -le $BackfillMonths; $i++) {
                $month = $currentMonth.AddMonths(-$i)
                try { Invoke-HubCostExportRun -ExportId $monthly -MonthStart $month; $result['Backfilled'] = $result['Backfilled'] + 1 }
                catch { Write-Warn "Backfill $($month.ToString('yyyy-MM')) failed for ${scope}: $($_.Exception.Message)" }
            }
            if ($BackfillMonths -gt 0) { Write-Info "Queued $($result.Backfilled) of $BackfillMonths backfill month(s)." }

            if ($GrantReader -and $Hub.PrincipalId) {
                $roleId = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
                $assignmentName = New-DeterministicGuid "$scope|$roleId|$($Hub.PrincipalId)"
                $body = @{ properties = @{ roleDefinitionId = "$scope/providers/Microsoft.Authorization/roleDefinitions/$roleId"; principalId = $Hub.PrincipalId; principalType = 'ServicePrincipal' } }
                try {
                    Invoke-Arm -Method PUT -Path "$scope/providers/Microsoft.Authorization/roleAssignments/$assignmentName`?api-version=2022-04-01" -Body $body -OkStatus 200, 201 | Out-Null
                    Write-Info 'Granted Reader to the hub Data Factory identity (recommendations).'
                }
                catch {
                    if ($_.Exception.Message -notmatch 'RoleAssignmentExists') { Write-Warn "Could not grant Reader on ${scope}: $($_.Exception.Message)" }
                }
            }
        }
        catch {
            $result.Error = $_.Exception.Message
            Write-Warn "Exports failed for ${scope}: $($_.Exception.Message)"
        }
        $results.Add([pscustomobject]$result)
    }
    return $results.ToArray()
}

function Get-DefaultExportScopes {
    $subscriptions = (Invoke-AzCli -Arguments @('account', 'list', '--all', '--output', 'json')).StdOut | ConvertFrom-Json
    return @($subscriptions | Where-Object { $_.tenantId -eq $script:TenantId -and $_.state -eq 'Enabled' } | ForEach-Object { "/subscriptions/$($_.id)" } | Sort-Object -Unique)
}

function Sync-MissedExportRuns($Hub, [string[]] $ExportIds, [int] $Days = 3) {
    <# The hub template stops the Data Factory triggers while it deploys, so an export run that finishes in that window
       (or whose storage event is lost) is never processed. Completed export runs of the last days without a matching
       msexports_ExecuteETL run are processed now; the pipeline output is keyed by the export run folder. #>
    $pipeline = @(Get-ArmList "$($Hub.DataFactoryId)/pipelines?api-version=2018-06-01" | Where-Object { ([string]$_.name) -like '*msexports_ExecuteETL' }) | Select-Object -First 1
    if (-not $pipeline -or @($ExportIds).Count -eq 0) { return @() }
    $since = [DateTime]::UtcNow.AddDays(-$Days)
    $window = @{
        lastUpdatedAfter  = $since.ToString('o')
        lastUpdatedBefore = [DateTime]::UtcNow.AddMinutes(5).ToString('o')
        filters           = @(@{ operand = 'PipelineName'; operator = 'Equals'; values = @([string]$pipeline.name) })
    }
    $processed = @{}
    $body = $window
    do {
        $page = (Invoke-Arm -Method POST -Path "$($Hub.DataFactoryId)/queryPipelineRuns?api-version=2018-06-01" -Body $body).Content
        foreach ($run in @(Get-Value $page 'value' @())) { $processed[([string](Get-Value $run 'parameters.folderPath' '')).Trim('/').ToLowerInvariant()] = $true }
        $continuation = [string](Get-Value $page 'continuationToken' '')
        $body = if ($continuation) { $window + @{ continuationToken = $continuation } } else { $null }
    } while ($body)
    $replayed = foreach ($exportId in @($ExportIds)) {
        $history = @(Get-Value (Invoke-Arm -Path "$exportId`?api-version=$script:ExportsApiVersion&`$expand=runHistory" -MaxAttempts 6).Content 'properties.runHistory.value' @())
        foreach ($run in $history) {
            $manifest = ([string](Get-Value $run 'properties.manifestFile' '')).Trim('/')
            $ended = Get-Value $run 'properties.processingEndTime'
            if ((Get-Value $run 'properties.status' '') -ne 'Completed' -or -not $manifest -or -not $ended -or ([DateTime]$ended).ToUniversalTime() -lt $since) { continue }
            $folder = "msexports/$manifest"
            if ($processed.ContainsKey($folder.ToLowerInvariant())) { continue }
            Invoke-Arm -Method POST -Path "$($Hub.DataFactoryId)/pipelines/$($pipeline.name)/createRun?api-version=2018-06-01" -Body @{ folderPath = $folder; fileName = 'manifest.json' } | Out-Null
            $processed[$folder.ToLowerInvariant()] = $true
            $folder
        }
    }
    return @($replayed)
}

function Set-HubWorkbooks([string] $RegionName, [hashtable] $ResourceTags) {
    # FinOps workbooks (toolkit release): Optimization and Governance, in the hub resource group. Re-runs update them in place.
    $template = ConvertTo-Minified (Get-Content -Path $WorkbooksTemplateFile -Raw)
    $deployment = Invoke-GroupDeployment -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -NamePrefix 'finops-workbooks' -TemplateJson $template -MaxAttempts 2 -TimeoutMinutes 30 -Parameters @{
        location = $RegionName
        tags     = $ResourceTags
    }
    return [pscustomobject]@{
        Deployment      = $deployment.Name
        OptimizationId  = [string](Get-Value $deployment.Outputs 'optimizationId.value' '')
        OptimizationUrl = [string](Get-Value $deployment.Outputs 'optimizationUrl.value' '')
        GovernanceId    = [string](Get-Value $deployment.Outputs 'governanceId.value' '')
        GovernanceUrl   = [string](Get-Value $deployment.Outputs 'governanceUrl.value' '')
    }
}

function Set-AgentPluginSettings([string] $Folder, [string] $Name, [System.Collections.Specialized.OrderedDictionary] $Values) {
    <# Adds or updates one environment in .ftk/environments.local.md, the settings file of the FinOps toolkit agent plugin
       (YAML front matter: default + environments), keeping other environments and any notes below the front matter.
       The agents read the notes too, so a marked block tells them how a Fabric-based hub differs from Data Explorer. #>
    $path = Join-Path $Folder '.ftk/environments.local.md'
    $default = ''
    $environments = [ordered]@{}
    $body = "`n# FinOps hub environments`n"
    if (Test-Path $path) {
        $match = [regex]::Match((Get-Content -Path $path -Raw), '(?s)\A---\r?\n(?<yaml>.*?)\r?\n---[ \t]*(?:\r?\n(?<body>.*))?\z')
        if (-not $match.Success) { throw "$path exists but has no YAML front matter; fix or remove it and re-run." }
        if ($match.Groups['body'].Success) { $body = "`n" + $match.Groups['body'].Value.TrimStart("`r", "`n") }
        $current = $null
        foreach ($line in ($match.Groups['yaml'].Value -split '\r?\n')) {
            if ($line -match '^default:\s*(?<value>.*?)\s*$') { $default = $Matches['value'].Trim('"', "'") }
            elseif ($line -match '^\s{2}(?<env>[^\s#][^:]*):\s*$') { $current = $Matches['env'].Trim('"', "'"); $environments[$current] = [ordered]@{} }
            elseif ($current -and $line -match '^\s{4}(?<key>[A-Za-z0-9_-]+):\s*(?<value>.*?)\s*$') { $environments[$current][$Matches['key']] = $Matches['value'].Trim('"', "'") }
        }
    }
    $environments[$Name] = $Values
    if (-not $default -or -not $environments.Contains($default)) { $default = $Name }
    $notes = @(
        '<!-- ftk-fabric-notes:start -->'
        '## Microsoft Fabric hubs'
        ''
        "Environments whose cluster-uri ends with kusto.fabric.microsoft.com were written by $script:ScriptName and use a Microsoft Fabric eventhouse instead of Azure Data Explorer:"
        ''
        '- Azure Resource Graph discovery in /ftk/hubs-connect only finds Data Explorer clusters; use these environments directly.'
        '- Query the Hub database with the cluster-uri. HubSettings (hub version, scopes and retention) is in the Ingestion database: database(''Ingestion'').HubSettings.'
        '- Fabric eventhouses do not support format_number(): use round() or tostring() in queries and format numbers in the answer.'
        '- Users need at least Viewer access to the Fabric workspace of the hub to query it.'
        '<!-- ftk-fabric-notes:end -->'
    ) -join "`n"
    $body = [regex]::Replace($body, '(?s)\r?\n?<!-- ftk-fabric-notes:start -->.*?<!-- ftk-fabric-notes:end -->\r?\n?', "`n")
    $body = $body.TrimEnd() + "`n`n" + $notes
    $quote = { param([string] $Value) if ($Value -match '^[A-Za-z0-9._:/()+-]*$' -and $Value -notmatch ':\s') { $Value } else { '"' + $Value.Replace('\', '\\').Replace('"', '\"') + '"' } }
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('---')
    $lines.Add("default: $(& $quote $default)")
    $lines.Add('environments:')
    foreach ($environment in $environments.Keys) {
        $lines.Add("  $(& $quote $environment):")
        foreach ($key in $environments[$environment].Keys) { $lines.Add("    ${key}: $(& $quote ([string]$environments[$environment][$key]))") }
    }
    $lines.Add('---')
    New-Item -ItemType Directory -Force -Path (Split-Path $path -Parent) | Out-Null
    [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n" + $body.TrimEnd() + "`n"), [Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{ Path = $path; Environment = $Name; Default = $default; Environments = @($environments.Keys) }
}
#endregion

#region Guided setup
function Test-CanPrompt {
    return [Environment]::UserInteractive -and -not [Console]::IsInputRedirected -and
    @([Environment]::GetCommandLineArgs() | Where-Object { $_ -match '^-noni' }).Count -eq 0
}

function Read-Selection([string] $Title, [object[]] $Items, [string[]] $Labels) {
    # A number picks an item (Enter = 1); any other text filters the list.
    if ($Items.Count -eq 0) { throw "Nothing to choose from: $Title" }
    $filter = ''
    while ($true) {
        $indexes = @(0..($Items.Count - 1) | Where-Object { -not $filter -or $Labels[$_].IndexOf($filter, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
        Write-Host ''
        Write-Host "  $Title" -ForegroundColor Cyan
        if ($indexes.Count -eq 0) {
            Write-Host "    Nothing matches '$filter'." -ForegroundColor Yellow
            $filter = ''
            continue
        }
        $shown = [Math]::Min($indexes.Count, 30)
        for ($n = 0; $n -lt $shown; $n++) { Write-Host ('    [{0,2}] {1}' -f ($n + 1), $Labels[$indexes[$n]]) }
        if ($indexes.Count -gt $shown) { Write-Host "    ... $($indexes.Count - $shown) more - type part of a name to filter" -ForegroundColor DarkGray }
        $answer = ([string](Read-Host '  Number (Enter = 1) or text to filter')).Trim()
        if (-not $answer) { return $Items[$indexes[0]] }
        $number = 0
        if ([int]::TryParse($answer, [ref]$number)) {
            if ($number -ge 1 -and $number -le $shown) { return $Items[$indexes[$number - 1]] }
            Write-Host "    Enter a number from 1 to $shown." -ForegroundColor Yellow
            continue
        }
        $filter = $answer
    }
}

function Read-Text([string] $Prompt, [string] $Default, [scriptblock] $Validate) {
    # $Validate gets the value and returns an error message, or nothing when the value is valid.
    while ($true) {
        $answer = ([string](Read-Host $(if ($Default) { "  $Prompt [$Default]" } else { "  $Prompt" }))).Trim()
        if (-not $answer) { $answer = $Default }
        if (-not $answer) { Write-Host '    A value is required.' -ForegroundColor Yellow; continue }
        $problem = if ($Validate) { & $Validate $answer } else { $null }
        if (-not $problem) { return $answer }
        Write-Host "    $problem" -ForegroundColor Yellow
    }
}

function Read-YesNo([string] $Prompt) {
    while ($true) {
        $answer = ([string](Read-Host "  $Prompt [Y/n]")).Trim()
        if ($answer -match '^(y|yes)?$') { return $true }
        if ($answer -match '^(n|no)$') { return $false }
    }
}

function Get-SuggestedHubRegion([string] $Subscription, [string] $Group, [string] $VnetRegion, [string] $FabricRegion) {
    <# Region for the hub: the region of an existing hub, else of an existing Fabric capacity (unless the capacity has its
       own region, -FabricCapacityLocation), else the virtual network region when the hub works there - with Fabric quota
       unless the capacity has its own region - else the nearest region (great-circle distance) that works. #>
    $existingHub = Get-ExistingHubCached -Subscription $Subscription -ResourceGroup $Group
    if ($existingHub -and $existingHub.Location) {
        return [pscustomobject]@{ Region = $existingHub.Location; Reason = 'region of the existing hub'; ExistingHub = $true; ExistingCapacity = ''; Regions = @(); Candidates = @() }
    }
    if (-not $FabricRegion) {
        $existingCapacity = Get-ExistingFabricCapacity -Subscription $Subscription -Group $Group
        if ($existingCapacity) {
            return [pscustomobject]@{ Region = (ConvertTo-RegionName $existingCapacity.location); Reason = "region of the existing Fabric capacity $($existingCapacity.name)"; ExistingHub = $false; ExistingCapacity = [string]$existingCapacity.name; Regions = @(); Candidates = @() }
        }
    }
    $regions = @(Get-AzureRegions -Subscription $Subscription | ForEach-Object name)
    $withFabric = -not $FabricRegion
    if ($withFabric) { Register-Providers -Subscription $Subscription -Namespaces @('Microsoft.Fabric') }
    $problem = Get-HubRegionProblem -Subscription $Subscription -RegionName $VnetRegion
    if (-not $problem -and $withFabric) { $problem = Get-FabricRegionProblem -Subscription $Subscription -RegionName $VnetRegion }
    if (-not $problem) { return [pscustomobject]@{ Region = $VnetRegion; Reason = 'region of the virtual network'; ExistingHub = $false; ExistingCapacity = ''; Regions = $regions; Candidates = @() } }
    if ($withFabric) {
        Write-Info "The hub cannot use $VnetRegion (no Fabric capacity quota, only Power BI, or a missing service there); looking for the nearest regions that work..."
        $null = Get-FabricRegionSkus -Subscription $Subscription -RegionName ''
        $fabricRegions = @($script:FabricSkuCatalog | Where-Object Sku -eq 'F2' | ForEach-Object Region | Sort-Object -Unique | Where-Object { $regions -contains $_ })
        $candidates = @(Get-FabricRegionsWithQuota -Subscription $Subscription -Regions (Get-RegionsByDistance -Subscription $Subscription -From $VnetRegion -Regions $fabricRegions) -Limit 6)
        if ($candidates.Count -eq 0) { throw 'The subscription has no Microsoft Fabric capacity quota in any region where the hub can be deployed. Request quota (Azure portal > Quotas > Microsoft Fabric) or use another subscription. Nothing was deployed.' }
        Write-Info "Nearest regions with Fabric capacity quota: $($candidates -join ', ')"
        $reason = 'nearest region with Fabric capacity quota'
    }
    else {
        Write-Info "The hub cannot use $VnetRegion ($problem); looking for the nearest regions that offer the hub services..."
        $candidates = @(Get-RegionsByDistance -Subscription $Subscription -From $VnetRegion -Regions $regions | Where-Object { -not (Get-HubRegionProblem -Subscription $Subscription -RegionName $_) } | Select-Object -First 6)
        if ($candidates.Count -eq 0) { throw 'No region offers the services the FinOps hub needs (Data Factory, Container Instances, deployment scripts) for this subscription. Nothing was deployed.' }
        Write-Info "Nearest regions for the hub: $($candidates -join ', ')"
        $reason = 'nearest region that offers the hub services'
    }
    return [pscustomobject]@{ Region = $candidates[0]; Reason = $reason; ExistingHub = $false; ExistingCapacity = ''; Regions = $regions; Candidates = $candidates }
}

function Get-HubAddressPrefix {
    if ($HubVirtualNetworkAddressPrefix) { return $HubVirtualNetworkAddressPrefix }
    $fromFile = [string](Get-Value (Get-Content -Path $TemplateParameterFile -Raw | ConvertFrom-Json -AsHashtable) 'parameters.virtualNetworkAddressPrefix.value' '')
    if ($fromFile) { return $fromFile }
    return '10.20.30.0/26'
}

function Get-ExistingHubCached([string] $Subscription, [string] $ResourceGroup) {
    $key = "hub|$Subscription|$ResourceGroup".ToLowerInvariant()
    if (-not $script:LookupCache.ContainsKey($key)) { $script:LookupCache[$key] = Get-ExistingHub -Subscription $Subscription -ResourceGroup $ResourceGroup }
    return $script:LookupCache[$key]
}

function Get-NetworkModePolicyCached([string] $Subscription, [string] $ResourceGroup, [string] $RegionName) {
    $key = "policy|$Subscription|$ResourceGroup|$RegionName".ToLowerInvariant()
    if (-not $script:LookupCache.ContainsKey($key)) { $script:LookupCache[$key] = Get-NetworkModePolicy -Subscription $Subscription -ResourceGroup $ResourceGroup -RegionName $RegionName -AddressPrefix (Get-HubAddressPrefix) }
    return $script:LookupCache[$key]
}

function Read-NetworkMode($Policy, [string] $ExistingMode, $Price) {
    Write-Host ''
    Write-Info 'Both network modes keep the hub private: private endpoints in your virtual network and no public access to Data Factory.'
    if ($Policy.Deny.Count -gt 0) {
        Write-Info "Azure Policy denies subnets with default outbound access in this resource group ($(@($Policy.Deny | ForEach-Object Name) -join '; ')): the hub uses Private mode with a NAT Gateway ($(Format-NatGatewayCost $Price))."
        return 'Private'
    }
    if (-not $Policy.Checked) { Write-Info "Azure Policy could not be checked ($($Policy.Error)). Choose Private if your organization requires private subnets." }
    $recommended = if ($ExistingMode -in 'Private', 'VNet') { $ExistingMode } elseif ($Policy.Audit.Count -gt 0) { 'Private' } else { 'VNet' }
    $note = if ($ExistingMode -in 'Private', 'VNet') { '  <- current mode of this hub' }
    elseif ($Policy.Audit.Count -gt 0) { "  <- recommended: Azure Policy audits default outbound access ($(@($Policy.Audit | ForEach-Object Name) -join '; '))" }
    else { '  <- recommended: no policy requires private subnets, lowest cost' }
    $choices = @(
        [pscustomobject]@{ Mode = 'Private'; Label = "Private  NAT Gateway for explicit outbound access, default outbound access disabled ($(Format-NatGatewayCost $Price))" }
        [pscustomobject]@{ Mode = 'VNet'; Label = 'VNet     default outbound access, no NAT Gateway charges' }
    ) | Sort-Object { $_.Mode -ne $recommended }
    $labels = @($choices | ForEach-Object { if ($_.Mode -eq $recommended) { $_.Label + $note } else { $_.Label } })
    return (Read-Selection -Title 'Network mode of the hub' -Items @($choices) -Labels $labels).Mode
}

function Invoke-GuidedSetup([string] $CurrentSubscriptionId) {
    <# Asks only for values that were not passed as parameters and returns them keyed by parameter name.
       The pre-flight checks validate every answer again. The Fabric SKU is asked for by the pre-flight. #>
    $answers = @{}
    Write-Host ''
    Write-Host '  Guided setup' -ForegroundColor Cyan
    Write-Info "Tenant $($script:TenantId). For another tenant, press Ctrl+C and run 'az login --tenant <tenant-id>' first."
    Write-Info 'Lists: enter a number (Enter = 1) or type text to filter. Questions: press Enter to accept the [default].'

    $subscriptions = @(Get-ArmList '/subscriptions?api-version=2022-12-01' | Where-Object { $_.state -eq 'Enabled' -and $_.tenantId -eq $script:TenantId } |
        Sort-Object @{ Expression = { $_.subscriptionId -ne $CurrentSubscriptionId } }, displayName)
    if ($subscriptions.Count -eq 0) { throw "No enabled subscription is visible to you in tenant $($script:TenantId)." }
    $subscriptionNames = @{}
    foreach ($subscription in $subscriptions) { $subscriptionNames[$subscription.subscriptionId.ToLowerInvariant()] = $subscription.displayName }
    $subscriptionLabels = @($subscriptions | ForEach-Object { "$($_.displayName)  ($($_.subscriptionId))" })
    $nameOf = { param($Id) if ($subscriptionNames.ContainsKey($Id.ToLowerInvariant())) { $subscriptionNames[$Id.ToLowerInvariant()] } else { $Id } }

    $hubSubscription = $SubscriptionId
    if (-not $hubSubscription) {
        $hubSubscription = (Read-Selection -Title 'Subscription for the FinOps hub and the Fabric capacity' -Items $subscriptions -Labels $subscriptionLabels).subscriptionId
        $answers['SubscriptionId'] = $hubSubscription
    }

    $hubGroup = $ResourceGroupName
    if (-not $hubGroup) {
        Write-Host ''
        $hubGroup = Read-Text -Prompt 'Resource group for the FinOps hub (created if it does not exist)' -Default 'rg-finops-hub' -Validate {
            param($value)
            if ($value -notmatch '^[-\w\.\(\)]{1,90}$' -or $value.EndsWith('.')) { 'Use up to 90 letters, digits and - _ . ( ), not ending with a period.' }
        }
        $existingGroup = Invoke-Arm -Path "/subscriptions/$hubSubscription/resourcegroups/$hubGroup`?api-version=2021-04-01" -AllowNotFound
        Write-Info $(if ($existingGroup) { "Resource group $hubGroup exists ($($existingGroup.Content.location)) and will be used." } else { "Resource group $hubGroup will be created." })
        $answers['ResourceGroupName'] = $hubGroup
    }

    $vnetName = $VirtualNetworkName
    $vnetGroup = $VirtualNetworkResourceGroupName
    $vnetSubscription = $VirtualNetworkSubscriptionId
    if (-not ($vnetName -and $vnetGroup)) {
        $query = "resources | where type =~ 'microsoft.network/virtualnetworks' | where tostring(tags['ftk-tool']) != 'FinOps hubs' | project id, name, subscriptionId, location, prefixes = properties.addressSpace.addressPrefixes"
        $vnets = @(Invoke-ResourceGraph $query | Where-Object {
                (-not $vnetName -or $_.name -ieq $vnetName) -and (-not $vnetGroup -or $_.id.Split('/')[4] -ieq $vnetGroup) -and (-not $vnetSubscription -or $_.subscriptionId -ieq $vnetSubscription)
            } | Sort-Object @{ Expression = { $_.subscriptionId -ne $hubSubscription } }, name)
        if ($vnets.Count -eq 0) { throw 'No matching virtual network was found. Create the virtual network and a subnet for the private endpoints first (Reader access is enough to list it).' }
        $vnetLabels = @($vnets | ForEach-Object { '{0}  |  rg {1}  |  {2}  |  {3}  |  {4}' -f $_.name, $_.id.Split('/')[4], $_.location, (@($_.prefixes) -join ', '), (& $nameOf $_.subscriptionId) })
        $vnetChoice = Read-Selection -Title 'Existing virtual network for the private endpoints' -Items $vnets -Labels $vnetLabels
        $vnetName = $vnetChoice.name
        $vnetGroup = $vnetChoice.id.Split('/')[4]
        $vnetSubscription = $vnetChoice.subscriptionId
        $answers['VirtualNetworkName'] = $vnetName
        $answers['VirtualNetworkResourceGroupName'] = $vnetGroup
        $answers['VirtualNetworkSubscriptionId'] = $vnetSubscription
    }
    if (-not $vnetSubscription) { $vnetSubscription = $hubSubscription }
    $vnetResponse = Invoke-Arm -Path "/subscriptions/$vnetSubscription/resourceGroups/$vnetGroup/providers/Microsoft.Network/virtualNetworks/$vnetName`?api-version=2024-05-01" -AllowNotFound
    if (-not $vnetResponse) { throw "Virtual network $vnetName was not found in resource group $vnetGroup (subscription $vnetSubscription)." }
    $vnet = $vnetResponse.Content

    if (-not $PrivateEndpointSubnetName) {
        $reserved = 'GatewaySubnet', 'AzureFirewallSubnet', 'AzureFirewallManagementSubnet', 'AzureBastionSubnet', 'RouteServerSubnet'
        $subnets = @(Get-Value $vnet 'properties.subnets' @() | Where-Object { $_.name -notin $reserved -and @(Get-Value $_ 'properties.delegations' @()).Count -eq 0 } | ForEach-Object {
                $prefix = [string](Get-Value $_ 'properties.addressPrefix' '')
                if (-not $prefix) { $prefix = [string](@(Get-Value $_ 'properties.addressPrefixes' @()) | Select-Object -First 1) }
                $free = if ($prefix -match '/(\d+)$') { [Math]::Pow(2, 32 - [int]$Matches[1]) - 5 - @(Get-Value $_ 'properties.ipConfigurations' @()).Count } else { 0 }
                [pscustomobject]@{ Name = $_.name; Prefix = $prefix; Free = $free }
            } | Sort-Object @{ Expression = { $_.Name -notmatch 'private|endpoint|(^|[-_])pe([-_]|$)' } }, @{ Expression = 'Free'; Descending = $true })
        if ($subnets.Count -eq 0) { throw "Virtual network $vnetName has no subnet that can host private endpoints (one without delegation that is not a gateway, firewall, Bastion or Route Server subnet). Add one (a /28 is enough) and re-run." }
        $subnetLabels = @($subnets | ForEach-Object { '{0,-32} {1,-18} ~{2} free IPs{3}' -f $_.Name, $_.Prefix, $_.Free, $(if ($_.Free -lt 8) { '  (too small)' } else { '' }) })
        $answers['PrivateEndpointSubnetName'] = (Read-Selection -Title "Subnet in $vnetName for the private endpoints (about 5 IP addresses are used)" -Items $subnets -Labels $subnetLabels).Name
    }

    $vnetRegion = ([string]$vnet.location).ToLowerInvariant().Replace(' ', '')
    $hubRegion = ConvertTo-RegionName $Location
    $fabricRegion = ConvertTo-RegionName $FabricCapacityLocation

    # Fabric capacity: a new one, or one the signed-in account already administers or contributes to (no new cost).
    $existingCapacityMode = $FabricCapacityMode -eq 'Existing'
    if ($FabricCapacityMode -or $FabricCapacityName -or $FabricCapacityResourceGroupName -or $FabricCapacitySubscriptionId -or $FabricCapacityLocation) {
        if ($existingCapacityMode -and $FabricCapacityName) {
            $found = @(Find-FabricCapacityMatch -Capacities (Get-UsableFabricCapacity) -Name $FabricCapacityName -ResourceGroup $FabricCapacityResourceGroupName -Subscription $FabricCapacitySubscriptionId)
            if ($found.Count -eq 1) { $fabricRegion = ConvertTo-RegionName ([string](Get-Value $found[0] 'region' '')) }
        }
    }
    else {
        $workspaceName = if ($FabricWorkspaceName) { $FabricWorkspaceName } else { "FinOps hub - $hubGroup" }
        $workspace = Find-FabricWorkspace $workspaceName
        $usable = @(Get-UsableFabricCapacity | Where-Object { Split-ArmId ([string](Get-Value $_ 'azureResourceId' '')) })
        if ($workspace -and (Get-Value $workspace 'capacityId' '')) {
            $current = @($usable | Where-Object { (Get-Value $_ 'id' '') -eq $workspace.capacityId }) | Select-Object -First 1
            Write-Host ''
            Write-Info "The Fabric workspace '$workspaceName' is on capacity $(if ($current) { "$($current.displayName) ($(ConvertTo-RegionName $current.region))" } else { $workspace.capacityId }); the hub keeps it."
            if ($current) { $fabricRegion = ConvertTo-RegionName ([string]$current.region) }
        }
        else {
            $choices = [System.Collections.Generic.List[object]]::new()
            $choices.Add([pscustomobject]@{ Mode = 'New'; Label = 'Create a new Fabric capacity for the hub (region and SKU are asked next; billed per hour while active)' })
            $skipped = 0
            foreach ($capacity in @($usable | Sort-Object { [string]$_.displayName })) {
                $id = Split-ArmId ([string]$capacity.azureResourceId)
                $region = ConvertTo-RegionName ([string]$capacity.region)
                if ((Get-Value $capacity 'state' '') -ne 'Active' -or $script:PowerBIOnlyFabricRegions -contains $region -or ($id.Subscription -ieq $hubSubscription -and $id.ResourceGroup -ieq $hubGroup)) { $skipped++; continue }
                $choices.Add([pscustomobject]@{ Mode = 'Existing'; Id = $id; Region = $region
                        Label = ('Use the existing capacity {0}  |  {1}  |  {2}  |  rg {3}  |  {4}' -f $id.Name, (Get-Value $capacity 'sku' ''), $region, $id.ResourceGroup, (& $nameOf $id.Subscription))
                    })
            }
            if ($choices.Count -gt 1) {
                Write-Host ''
                Write-Info 'Use a Fabric capacity you already have to avoid the cost of a new one: the workspace is created in its region, and its SKU, administrators and tags are not changed.'
                if ($skipped) { Write-Info "Not listed: $skipped capacit$(if ($skipped -eq 1) { 'y' } else { 'ies' }) that are paused, in regions that offer only Power BI, or in the hub resource group." }
                $choice = Read-Selection -Title 'Fabric capacity for the hub (capacities you administer or contribute to)' -Items $choices.ToArray() -Labels @($choices | ForEach-Object Label)
                $answers['FabricCapacityMode'] = $choice.Mode
                if ($choice.Mode -eq 'Existing') {
                    $answers['FabricCapacityName'] = $choice.Id.Name
                    $answers['FabricCapacityResourceGroupName'] = $choice.Id.ResourceGroup
                    $answers['FabricCapacitySubscriptionId'] = $choice.Id.Subscription
                    $fabricRegion = $choice.Region
                    $existingCapacityMode = $true
                }
            }
        }
    }

    if (-not $hubRegion) {
        $suggested = Get-SuggestedHubRegion -Subscription $hubSubscription -Group $hubGroup -VnetRegion $vnetRegion -FabricRegion $(if ($existingCapacityMode -and -not $fabricRegion) { 'existing' } else { $fabricRegion })
        if ($suggested.ExistingHub) {
            $hubRegion = $suggested.Region
            Write-Host ''
            Write-Info "The FinOps hub in $hubGroup is in $hubRegion and stays there."
        }
        elseif ($suggested.ExistingCapacity) {
            $hubRegion = $suggested.Region
            Write-Host ''
            Write-Info "Fabric capacity $($suggested.ExistingCapacity) already exists in $hubRegion; the hub uses the same region."
        }
        else {
            $regions = @($suggested.Regions)
            Write-Host ''
            if ($existingCapacityMode) { Write-Info "The Fabric capacity is in $(if ($fabricRegion) { $fabricRegion } else { 'its own region' }). The hub (storage, Data Factory, private endpoints) can be in another region, for example the virtual network's; data loads and private endpoints work across regions." }
            else { Write-Info 'The hub (storage, Data Factory, private endpoints) and the Fabric capacity are usually in one region; the next question can put the capacity in another region, for example where the subscription has Fabric quota.' }
            $hubRegion = ConvertTo-RegionName (Read-Text -Prompt "Azure region for the hub (the virtual network is in $vnetRegion)" -Default $suggested.Region -Validate {
                    param($value)
                    $name = ConvertTo-RegionName $value
                    if ($regions.Count -gt 0 -and $regions -notcontains $name) { return "Unknown region '$value' (example: swedencentral)." }
                    Get-HubRegionProblem -Subscription $hubSubscription -RegionName $name
                })
        }
        $answers['Location'] = $hubRegion
    }
    if (-not $fabricRegion -and -not $existingCapacityMode) {
        $existingCapacity = Get-ExistingFabricCapacity -Subscription $hubSubscription -Group $hubGroup
        if ($existingCapacity) {
            $fabricRegion = ConvertTo-RegionName $existingCapacity.location
            if ($fabricRegion -ne $hubRegion) { Write-Info "Fabric capacity $($existingCapacity.name) already exists in $fabricRegion and is used there." }
        }
        else {
            Register-Providers -Subscription $hubSubscription -Namespaces @('Microsoft.Fabric')
            $regions = @(Get-AzureRegions -Subscription $hubSubscription | ForEach-Object name)
            $fabricDefault = $hubRegion
            $hubFabricProblem = Get-FabricRegionProblem -Subscription $hubSubscription -RegionName $hubRegion
            if ($hubFabricProblem) {
                $nearest = @(Get-NearestFabricRegions -Subscription $hubSubscription -From $hubRegion)
                if ($nearest.Count -eq 0) { throw 'The subscription has no Microsoft Fabric capacity quota in any region that offers all Fabric workloads. Request quota (Azure portal > Quotas > Microsoft Fabric) or use another subscription. Nothing was deployed.' }
                Write-Host ''
                Write-Info "The Fabric capacity cannot be in the hub region: $hubFabricProblem"
                Write-Info "Nearest regions with Fabric capacity quota: $($nearest -join ', ')"
                $fabricDefault = $nearest[0]
            }
            Write-Host ''
            Write-Info 'The Fabric capacity holds the eventhouse and the dashboards, so the cost data in Fabric is stored in its region.'
            $fabricRegion = ConvertTo-RegionName (Read-Text -Prompt "Azure region for the Fabric capacity (the hub is in $hubRegion)" -Default $fabricDefault -Validate {
                    param($value)
                    $name = ConvertTo-RegionName $value
                    if ($regions.Count -gt 0 -and $regions -notcontains $name) { return "Unknown region '$value' (example: swedencentral)." }
                    Get-FabricRegionProblem -Subscription $hubSubscription -RegionName $name
                })
        }
        if ($fabricRegion -ne $hubRegion) { $answers['FabricCapacityLocation'] = $fabricRegion }
    }

    if (-not $NetworkMode) {
        $existingHub = Get-ExistingHubCached -Subscription $hubSubscription -ResourceGroup $hubGroup
        $policy = Get-NetworkModePolicyCached -Subscription $hubSubscription -ResourceGroup $hubGroup -RegionName $hubRegion
        $answers['NetworkMode'] = Read-NetworkMode -Policy $policy -ExistingMode $(if ($existingHub) { $existingHub.NetworkMode } else { '' }) -Price (Get-NatGatewayPrice -RegionName $hubRegion)
    }

    if (-not $SkipPrivateDnsZones -and -not $PrivateDnsZoneResourceGroupName) {
        $needed = @(Get-HubDnsZoneNames)
        $query = "resources | where type =~ 'microsoft.network/privatednszones' and name startswith 'privatelink.' | where tostring(tags['ftk-tool']) != 'FinOps hubs' | project id, name"
        $groups = @(Invoke-ResourceGraph $query | Group-Object { ($_.id -split '/providers/')[0].ToLowerInvariant() } | ForEach-Object {
                $parts = $_.Group[0].id.Split('/')
                $names = @($_.Group | ForEach-Object { ([string]$_.name).ToLowerInvariant() })
                [pscustomobject]@{ SubscriptionId = $parts[2]; ResourceGroup = $parts[4]; Matching = @($needed | Where-Object { $names -contains $_ }).Count }
            } | Where-Object Matching -gt 0 | Sort-Object Matching -Descending)
        $options = [System.Collections.Generic.List[object]]::new()
        foreach ($group in $groups) {
            $options.Add([pscustomobject]@{ Mode = 'Group'; SubscriptionId = $group.SubscriptionId; ResourceGroup = $group.ResourceGroup
                    Label = "Existing zones in $($group.ResourceGroup) ($(& $nameOf $group.SubscriptionId)): $($group.Matching) of $($needed.Count) found, missing ones created there" })
        }
        if (-not @($groups | Where-Object { $_.SubscriptionId -ieq $vnetSubscription -and $_.ResourceGroup -ieq $vnetGroup }).Count) {
            $options.Add([pscustomobject]@{ Mode = 'Group'; SubscriptionId = $vnetSubscription; ResourceGroup = $vnetGroup; Label = "Create the zones in the virtual network resource group ($vnetGroup)" })
        }
        $options.Add([pscustomobject]@{ Mode = 'Other'; Label = 'Another subscription and resource group (you enter it)' })
        $options.Add([pscustomobject]@{ Mode = 'Skip'; Label = 'Skip: DNS is managed by Azure Policy or a DNS team (the script prints the records to create)' })
        Write-Info "Zones already linked to $vnetName are always reused, wherever they are."
        $choice = Read-Selection -Title "Private DNS zones for the private endpoints ($($needed.Count) zones needed, plus Key Vault's when the hub has one)" -Items $options.ToArray() -Labels @($options | ForEach-Object Label)
        switch ($choice.Mode) {
            'Skip' { $answers['SkipPrivateDnsZones'] = $true }
            'Other' {
                $dnsSubscription = (Read-Selection -Title 'Subscription that holds (or will hold) the private DNS zones' -Items $subscriptions -Labels $subscriptionLabels).subscriptionId
                Write-Host ''
                $answers['PrivateDnsZoneResourceGroupName'] = Read-Text -Prompt 'Resource group for the private DNS zones (must exist)' -Validate {
                    param($value)
                    if ($value -notmatch '^[-\w\.\(\)]{1,90}$') { return 'That is not a valid resource group name.' }
                    try { $found = Invoke-Arm -Path "/subscriptions/$dnsSubscription/resourcegroups/$value`?api-version=2021-04-01" -AllowNotFound }
                    catch { return "Cannot read resource group '$value': $($_.Exception.Message)" }
                    if (-not $found) { return "Resource group '$value' was not found in that subscription." }
                }
                $answers['PrivateDnsZoneSubscriptionId'] = $dnsSubscription
            }
            default {
                $answers['PrivateDnsZoneSubscriptionId'] = $choice.SubscriptionId
                $answers['PrivateDnsZoneResourceGroupName'] = $choice.ResourceGroup
            }
        }
    }
    return $answers
}
#endregion

# Dot-sourcing the script (for example from tests) loads the functions without starting a deployment.
if ($MyInvocation.InvocationName -eq '.') { return }

#region Main
# Windows PowerShell 5.1 (or PowerShell 7.0/7.1): continue in PowerShell 7.2 or later, installed first when needed.
if ($PSVersionTable.PSVersion.Major -lt 7 -or ($PSVersionTable.PSVersion.Major -eq 7 -and $PSVersionTable.PSVersion.Minor -lt 2)) {
    exit (Start-UtilityInPowerShell7)
}
$logDirectory = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Force -Path $logDirectory | Out-Null
$runStamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
Start-Transcript -Path (Join-Path $logDirectory "Deploy-FinOpsHub-V4-Fabric-$runStamp.log") -UseMinimalHeader | Out-Null
$overallStart = Get-Date
try {
    Write-Banner
    Write-Disclaimer
    if (-not (Confirm-UtilityDisclaimer)) {
        Write-Host '  Stopped. Nothing was installed, created or changed.' -ForegroundColor Yellow
        return
    }
    Invoke-UtilityPrerequisites
    if ($CheckPrerequisites) {
        Write-Host ''
        Write-Host '  This computer is ready. Run the utility without -CheckPrerequisites to deploy.' -ForegroundColor Green
        return
    }

    # --- 1. Pre-flight -------------------------------------------------------------------------------------
    Write-Step 'Pre-flight checks'
    $missing = @('SubscriptionId', 'ResourceGroupName', 'VirtualNetworkName', 'VirtualNetworkResourceGroupName', 'PrivateEndpointSubnetName' | Where-Object { -not (Get-Variable -Name $_ -ValueOnly) })
    $guided = $missing.Count -gt 0
    if ($guided -and -not (Test-CanPrompt)) {
        throw "Missing parameter(s): -$($missing -join ', -'). Pass them (see Get-Help $PSCommandPath -Full) or run the script in an interactive PowerShell session for guided setup."
    }
    if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is not installed. See https://aka.ms/azcli.' }
    foreach ($file in @($TemplateParameterFile, (Join-Path $PSScriptRoot 'modules/private-endpoints.json'), (Join-Path $PSScriptRoot 'modules/private-dns-zones.json'))) {
        if (-not (Test-Path $file)) { throw "Required file not found: $file" }
    }
    $toolkitFiles = @(Initialize-ToolkitAssets)
    $ingestionScript = Join-Path $FabricSetupScriptFolder 'finops-hub-fabric-setup-Ingestion.kql'
    $hubScript = Join-Path $FabricSetupScriptFolder 'finops-hub-fabric-setup-Hub.kql'
    $templateVersion = Get-ToolkitTemplateVersion $TemplateFile
    if (-not $templateVersion) { throw "$TemplateFile is not a FinOps hub template (no FinOps toolkit version found in it)." }
    if ((ConvertTo-ToolkitVersion $templateVersion) -lt [version]'15.0') {
        throw "$TemplateFile is FinOps toolkit $templateVersion. This script needs FinOps toolkit 15 or later (network modes and retention handling); use -ToolkitFolder with the toolkit 15 files, or Deploy-FinOpsHub-V3-Fabric.ps1 for toolkit 14."
    }
    $downloadedFiles = @($toolkitFiles | Where-Object State -eq 'downloaded').Count
    Write-Ok ("FinOps toolkit {0} files ready ({1} of {2} match the release{3})" -f $templateVersion, @($toolkitFiles | Where-Object State -ne 'local').Count, $toolkitFiles.Count, $(if ($downloadedFiles) { ", $downloadedFiles downloaded" } else { '' }))
    foreach ($file in @($toolkitFiles | Where-Object State -eq 'local')) { Write-Info "Using the local $($file.Path), which differs from the FinOps toolkit $script:ToolkitVersion release file." }
    $insightsDashboards = @()
    if (-not $SkipInsightsDashboards) {
        $dashboardBuilder = Join-Path $PSScriptRoot 'dashboards/Build-FinOpsDashboards.ps1'
        $hasDefinitions = (Test-Path $InsightsDashboardFolder) -and @(Get-ChildItem -Path $InsightsDashboardFolder -Filter '*.json' -File).Count -gt 0
        if (-not $hasDefinitions -and (Test-Path $dashboardBuilder)) {
            try { & $dashboardBuilder -OutputFolder $InsightsDashboardFolder 6>$null }
            catch { Write-Warn "The FinOps insights dashboard definitions could not be generated: $($_.Exception.Message)" }
        }
        $insightsDashboards = @(if (Test-Path $InsightsDashboardFolder) {
                Get-ChildItem -Path $InsightsDashboardFolder -Filter '*.json' -File | Sort-Object Name | ForEach-Object {
                    $title = [string](Get-Value (Get-Content -Path $_.FullName -Raw | ConvertFrom-Json -Depth 100) 'title' '')
                    [pscustomobject]@{ Path = $_.FullName; Title = $(if ($title) { $title } else { $_.BaseName }) }
                }
            })
        if ($insightsDashboards.Count) { Write-Ok "FinOps insights dashboards ready: $($insightsDashboards.Count) ($(@($insightsDashboards | ForEach-Object { $_.Title }) -join '; '))" }
        else {
            Write-Warn "No FinOps insights dashboard definitions found in $InsightsDashboardFolder; only the FinOps toolkit dashboard is imported."
            $SkipInsightsDashboards = $true
        }
    }
    $templateJson = ConvertTo-Minified (Get-Content -Path $TemplateFile -Raw)

    $account = Invoke-AzCli -Arguments @('account', 'show', '--output', 'json') -AllowFailure
    if ($account.ExitCode -ne 0) {
        Write-Info 'Not signed in to Azure CLI. Starting az login...'
        & az login --output none
        if ($LASTEXITCODE -ne 0) { throw 'az login failed.' }
    }
    $cloud = (Invoke-AzCli -Arguments @('cloud', 'show', '--query', 'name', '--output', 'tsv')).StdOut
    if ($cloud -ne 'AzureCloud') { throw "Only the Azure public cloud is supported (current: $cloud)." }
    $signedIn = (Invoke-AzCli -Arguments @('account', 'show', '--output', 'json')).StdOut | ConvertFrom-Json
    $script:TenantId = $signedIn.tenantId

    # Fabric first: without Fabric API access no other step can complete, so fail before asking any question.
    $fabricProblem = Get-FabricAccessProblem -UserName $signedIn.user.name
    if ($fabricProblem) { throw $fabricProblem }
    Write-Ok "Microsoft Fabric API access verified for $($signedIn.user.name)"

    $capacityModeChosen = $false
    if ($guided) {
        $answers = Invoke-GuidedSetup -CurrentSubscriptionId $signedIn.id
        foreach ($name in $answers.Keys) { Set-Variable -Name $name -Value $answers[$name] }
        $capacityModeChosen = $answers.ContainsKey('FabricCapacityMode')
        Write-Host ''
    }
    Invoke-AzCli -Arguments @('account', 'set', '--subscription', $SubscriptionId) | Out-Null
    $account = (Invoke-AzCli -Arguments @('account', 'show', '--output', 'json')).StdOut | ConvertFrom-Json
    $script:TenantId = $account.tenantId
    if ($account.tenantId -ne $signedIn.tenantId) {
        # The subscription is in another tenant: drop tokens of the first tenant and check Fabric there.
        $script:TokenCache = @{}
        $fabricProblem = Get-FabricAccessProblem -UserName $account.user.name
        if ($fabricProblem) { throw $fabricProblem }
    }
    Write-Ok "Signed in as $($account.user.name) | subscription '$($account.name)' | tenant $($script:TenantId)"

    if (-not $VirtualNetworkSubscriptionId) { $VirtualNetworkSubscriptionId = $SubscriptionId }
    if ($PrivateDnsZoneSubscriptionId -and $PrivateDnsZoneSubscriptionId -ne $VirtualNetworkSubscriptionId -and -not $PrivateDnsZoneResourceGroupName) {
        throw 'Pass -PrivateDnsZoneResourceGroupName together with -PrivateDnsZoneSubscriptionId (the existing resource group that holds your private DNS zones).'
    }
    if (-not $PrivateDnsZoneSubscriptionId) { $PrivateDnsZoneSubscriptionId = $VirtualNetworkSubscriptionId }
    if (-not $PrivateDnsZoneResourceGroupName) { $PrivateDnsZoneResourceGroupName = $VirtualNetworkResourceGroupName }
    if (-not $PrivateEndpointResourceGroupName) {
        $PrivateEndpointResourceGroupName = if ($VirtualNetworkSubscriptionId -eq $SubscriptionId) { $ResourceGroupName } else { $VirtualNetworkResourceGroupName }
    }
    if (-not $SkipPrivateDnsZones -and $PrivateDnsZoneSubscriptionId -eq $SubscriptionId -and $PrivateDnsZoneResourceGroupName -ieq $ResourceGroupName) {
        throw 'PrivateDnsZoneResourceGroupName cannot be the hub resource group: the hub creates its own internal zones with the same names there.'
    }

    $fileLocation = [string](Get-Value (Get-Content -Path $TemplateParameterFile -Raw | ConvertFrom-Json -AsHashtable) 'parameters.location.value' '')
    if (-not $Location -and -not $fileLocation) {
        $vnetLookup = Invoke-Arm -Path "/subscriptions/$VirtualNetworkSubscriptionId/resourceGroups/$VirtualNetworkResourceGroupName/providers/Microsoft.Network/virtualNetworks/$VirtualNetworkName`?api-version=2024-05-01" -AllowNotFound
        if (-not $vnetLookup) { throw "Virtual network $VirtualNetworkName was not found in resource group $VirtualNetworkResourceGroupName (subscription $VirtualNetworkSubscriptionId)." }
        # An existing capacity keeps its own region, so the hub region needs no Fabric quota.
        $capacityRegionForHub = ConvertTo-RegionName $FabricCapacityLocation
        if ($FabricCapacityMode -eq 'Existing') {
            $found = @(Find-FabricCapacityMatch -Capacities (Get-UsableFabricCapacity) -Name $FabricCapacityName -ResourceGroup $FabricCapacityResourceGroupName -Subscription $FabricCapacitySubscriptionId)
            $capacityRegionForHub = if ($found.Count -eq 1) { ConvertTo-RegionName ([string](Get-Value $found[0] 'region' '')) } else { 'existing' }
        }
        $suggested = Get-SuggestedHubRegion -Subscription $SubscriptionId -Group $ResourceGroupName -VnetRegion ([string]$vnetLookup.Content.location).ToLowerInvariant().Replace(' ', '') -FabricRegion $capacityRegionForHub
        $Location = $suggested.Region
        Write-Ok "No -Location given: using $Location ($($suggested.Reason))"
    }

    $templateValues = Get-EffectiveTemplateParameters
    $templateValues['location'] = ConvertTo-RegionName ([string]$templateValues['location'])
    $hubLocation = [string]$templateValues['location']
    $resourceTags = [hashtable]$templateValues['tags']
    Write-Ok "Hub '$($templateValues['hubName'])' in $hubLocation with Microsoft Fabric as the data store (FinOps toolkit $templateVersion)"
    $leftoverClusters = @()
    try { $leftoverClusters = @(Get-ArmList "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/providers/Microsoft.Kusto/clusters?api-version=2023-08-15") }
    catch { Write-Verbose "No Data Explorer clusters listed (the resource group may not exist yet): $($_.Exception.Message)" }
    foreach ($cluster in $leftoverClusters) {
        Write-Warn "Azure Data Explorer cluster $($cluster.name) is in $ResourceGroupName (for example from version 1). This version switches the hub to Fabric, so the cluster is no longer used; delete it to stop its cost."
    }

    $hubProviders = @('Microsoft.Storage', 'Microsoft.DataFactory', 'Microsoft.EventGrid', 'Microsoft.ManagedIdentity', 'Microsoft.Network', 'Microsoft.ContainerInstance', 'Microsoft.KeyVault', 'Microsoft.CostManagementExports', 'Microsoft.Fabric', 'Microsoft.PolicyInsights')
    if (-not $SkipWorkbooks) { $hubProviders += 'Microsoft.Insights' }
    Register-Providers -Subscription $SubscriptionId -Namespaces $hubProviders
    if ($VirtualNetworkSubscriptionId -ne $SubscriptionId) { Register-Providers -Subscription $VirtualNetworkSubscriptionId -Namespaces @('Microsoft.Network') }
    Write-Ok 'Resource providers registered'
    $hubRegionProblem = Get-HubRegionProblem -Subscription $SubscriptionId -RegionName $hubLocation
    if ($hubRegionProblem) { throw "$hubRegionProblem Use -Location with another region." }

    # Existing hub: updated or upgraded in place, never downgraded.
    $existingHub = Get-ExistingHubCached -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName
    $hubChange = 'new hub'
    if ($existingHub) {
        $fromVersion = ConvertTo-ToolkitVersion $existingHub.Version
        $toVersion = ConvertTo-ToolkitVersion $templateVersion
        if ($fromVersion -and $fromVersion -gt $toVersion) {
            throw "The FinOps hub in $ResourceGroupName is FinOps toolkit $($existingHub.Version), newer than the files in $ToolkitFolder ($templateVersion). Downgrading a hub is not supported; use the toolkit files that match the hub. Nothing was deployed."
        }
        $hubChange = if ($fromVersion -and $fromVersion -lt $toVersion) { "upgrade from FinOps toolkit $($existingHub.Version) to $templateVersion" } else { "update of the existing FinOps toolkit $(if ($existingHub.Version) { $existingHub.Version } else { 'hub' })" }
        Write-Ok "Existing FinOps hub found (storage $($existingHub.StorageName), Data Factory $($existingHub.DataFactoryName), $($existingHub.NetworkMode) network): $hubChange"
    }

    # Network mode (toolkit 15): Private (NAT Gateway, default outbound access disabled) or VNet (default outbound access).
    $networkPolicy = Get-NetworkModePolicyCached -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -RegionName $hubLocation
    $networkModeSource = if ($PSBoundParameters.ContainsKey('NetworkMode')) { '-NetworkMode' } elseif ($NetworkMode -and $networkPolicy.Deny.Count -gt 0) { 'required by Azure Policy' } else { 'your choice' }
    if (-not $NetworkMode) {
        if ($existingHub -and $existingHub.NetworkMode -in 'Private', 'VNet') { $NetworkMode = $existingHub.NetworkMode; $networkModeSource = 'current mode of the hub' }
        elseif ($networkPolicy.Deny.Count -gt 0) { $NetworkMode = 'Private'; $networkModeSource = 'required by Azure Policy' }
        else { $NetworkMode = 'VNet'; $networkModeSource = 'default, no policy requires private subnets' }
    }
    $NetworkMode = if ($NetworkMode -ieq 'Private') { 'Private' } else { 'VNet' }
    $denyNames = @($networkPolicy.Deny | ForEach-Object Name) -join '; '
    $auditNames = @($networkPolicy.Audit | ForEach-Object Name) -join '; '
    if ($NetworkMode -eq 'VNet' -and $networkPolicy.Deny.Count -gt 0) {
        throw "Azure Policy denies subnets with default outbound access in $ResourceGroupName ($denyNames), so VNet mode would fail. Use -NetworkMode Private (NAT Gateway). Nothing was deployed."
    }
    if ($NetworkMode -eq 'VNet' -and $networkPolicy.Audit.Count -gt 0) { Write-Warn "Azure Policy audits subnets with default outbound access ($auditNames): the hub network will show as non-compliant in VNet mode. Use -NetworkMode Private to comply." }
    if (-not $networkPolicy.Checked) { Write-Warn "Azure Policy could not be checked for the network mode ($($networkPolicy.Error)); the template validation in step 2 still stops on a policy denial." }
    $templateValues['enableNatGateway'] = ($NetworkMode -eq 'Private')
    $natPrice = if ($NetworkMode -eq 'Private') { Get-NatGatewayPrice -RegionName $hubLocation } else { $null }
    $networkModeText = if ($NetworkMode -eq 'Private') { "Private - NAT Gateway for outbound access, default outbound access disabled ($(Format-NatGatewayCost $natPrice))" } else { 'VNet - default outbound access, no NAT Gateway' }
    Write-Ok "Network mode: $networkModeText [$networkModeSource]"
    if ($networkPolicy.Checked) {
        Write-Ok ("Azure Policy for the hub network: {0}" -f $(if ($denyNames) { "default outbound access denied by $denyNames (Private mode complies)" } elseif ($auditNames) { "default outbound access audited by $auditNames" } else { "no policy restricts default outbound access in $ResourceGroupName" }))
    }
    if ($existingHub -and $existingHub.NetworkMode -in 'Private', 'VNet' -and $existingHub.NetworkMode -ne $NetworkMode) {
        Write-Info "The network mode changes from $($existingHub.NetworkMode) to $NetworkMode$(if ($NetworkMode -eq 'VNet') { '; the NAT Gateway and its public IP are removed after the template deployment' })."
    }

    # Fabric capacity. New: created in the hub subscription (or reused when this utility created it for this hub) and
    # kept at -FabricCapacitySku. Existing: a capacity the signed-in identity administers or contributes to, in any
    # subscription and region, used as it is. Without -FabricCapacityMode, a re-run keeps the capacity the workspace is on.
    $claims = Get-TokenClaims $script:ArmResource
    $caller = if (Get-Value $claims 'scp') { [string](Get-Value $claims 'upn' (Get-Value $claims 'unique_name' $account.user.name)) } else { [string]$claims.oid }
    $hubNameValue = [string]$templateValues['hubName']
    $ownerTag = Get-CapacityOwnerTag -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName
    $defaultWorkspaceName = "FinOps hub - $ResourceGroupName"
    if (-not $FabricWorkspaceName) { $FabricWorkspaceName = $defaultWorkspaceName }
    $existingWorkspace = Find-FabricWorkspace $FabricWorkspaceName
    $usableCapacities = @(Get-UsableFabricCapacity)
    $workspaceCapacity = $null
    $workspaceCapacityId = ''
    $workspaceCapacityOwned = $false
    if ($existingWorkspace -and (Get-Value $existingWorkspace 'capacityId' '')) {
        $workspaceCapacity = @($usableCapacities | Where-Object { (Get-Value $_ 'id' '') -eq $existingWorkspace.capacityId }) | Select-Object -First 1
        $workspaceCapacityId = [string](Get-Value $workspaceCapacity 'azureResourceId' '')
        if (Split-ArmId $workspaceCapacityId) {
            $workspaceCapacityArm = Get-ArmResourceIfReadable -Id $workspaceCapacityId -ApiVersion $script:FabricArmApiVersion
            $workspaceCapacityOwned = Test-UtilityCapacity -CapacityId $workspaceCapacityId -Tags (Get-Value $workspaceCapacityArm 'tags') -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -HubName $hubNameValue
        }
    }
    $capacityParameters = [bool]($FabricCapacityName -or $FabricCapacityResourceGroupName -or $FabricCapacitySubscriptionId -or $FabricCapacityLocation)
    $modeChoice = Resolve-FabricCapacityMode -Mode $FabricCapacityMode -CapacityParameters $capacityParameters -WorkspaceCapacity $workspaceCapacity -WorkspaceCapacityOwned $workspaceCapacityOwned
    $FabricCapacityMode = $modeChoice.Mode
    $capacityModeSource = if ($capacityModeChosen) { 'your choice' } else { $modeChoice.Source }
    if ($modeChoice.CapacityId) {
        $keep = Split-ArmId $modeChoice.CapacityId
        $FabricCapacityName = $keep.Name.ToLowerInvariant()
        $FabricCapacityResourceGroupName = $keep.ResourceGroup
        if ($FabricCapacityMode -eq 'Existing') { $FabricCapacitySubscriptionId = $keep.Subscription }
    }
    $fabricRegionHint = {
        $nearest = @(Get-NearestFabricRegions -Subscription $SubscriptionId -From $hubLocation)
        if ($nearest.Count -eq 0) { return 'No region with all Fabric workloads has Fabric capacity quota for this subscription; -FabricCapacityMode Existing uses a capacity you already have.' }
        "Regions nearest to $hubLocation with all Fabric workloads and Fabric quota: $($nearest -join ', '). Use -FabricCapacityLocation with one of them$(if (-not $fabricElsewhere) { " to create the capacity there; the hub stays in $hubLocation" }), or -FabricCapacityMode Existing to use a capacity you already have."
    }
    $selectedCapacity = $null
    $existingCapacity = $null
    $fabricPrice = $null
    $quota = $null
    if ($FabricCapacityMode -eq 'Existing') {
        if (-not $FabricCapacityName) { throw 'Pass -FabricCapacityName (and -FabricCapacityResourceGroupName and -FabricCapacitySubscriptionId of the capacity) with -FabricCapacityMode Existing. Nothing was deployed.' }
        $candidates = @(Find-FabricCapacityMatch -Capacities $usableCapacities -Name $FabricCapacityName -ResourceGroup $FabricCapacityResourceGroupName -Subscription $FabricCapacitySubscriptionId)
        if ($candidates.Count -gt 1) { throw "Several Fabric capacities named $FabricCapacityName can be used by $caller ($(@($candidates | ForEach-Object { $_.azureResourceId }) -join '; ')). Add -FabricCapacityResourceGroupName and -FabricCapacitySubscriptionId. Nothing was deployed." }
        if ($candidates.Count -eq 0) {
            # Tell a capacity the account may not use from one that does not exist (or that the account cannot see).
            $where = @(@(if ($FabricCapacityResourceGroupName) { "resource group $FabricCapacityResourceGroupName" }) + @(if ($FabricCapacitySubscriptionId) { "subscription $FabricCapacitySubscriptionId" })) -join ', '
            $query = "resources | where type =~ 'microsoft.fabric/capacities' and name =~ '$FabricCapacityName'$(if ($FabricCapacityResourceGroupName) { " and resourceGroup =~ '$FabricCapacityResourceGroupName'" })$(if ($FabricCapacitySubscriptionId) { " and subscriptionId =~ '$FabricCapacitySubscriptionId'" }) | project id"
            $seen = @()
            try { $seen = @(Invoke-ResourceGraph $query) } catch { Write-Verbose "Azure Resource Graph could not be queried: $($_.Exception.Message)" }
            if ($seen.Count) { throw "$caller cannot use the Fabric capacity $FabricCapacityName ($($seen[0].id)): the account must be one of the capacity's administrators, or have contributor permissions on it (Fabric admin portal > Capacity settings > Fabric capacity > $FabricCapacityName > Contributor permissions). Nothing was deployed." }
            throw "Fabric capacity $FabricCapacityName was not found$(if ($where) { " in $where" }) among the capacities $caller can use. Check -FabricCapacityName, -FabricCapacityResourceGroupName and -FabricCapacitySubscriptionId; the account must be one of the capacity's administrators or have contributor permissions on it. Nothing was deployed."
        }
        $selectedCapacity = $candidates[0]
        $capacityArmId = [string]$selectedCapacity.azureResourceId
        $capacityIdParts = Split-ArmId $capacityArmId
        $capacitySubscription = $capacityIdParts.Subscription
        $capacityGroup = $capacityIdParts.ResourceGroup
        $FabricCapacityName = $capacityIdParts.Name.ToLowerInvariant()
        $fabricLocation = ConvertTo-RegionName ([string](Get-Value $selectedCapacity 'region' ''))
        $fabricElsewhere = $fabricLocation -ne $hubLocation
        if ($capacitySubscription -ieq $SubscriptionId -and $capacityGroup -ieq $ResourceGroupName) {
            throw "Fabric capacity $FabricCapacityName is in the hub resource group $ResourceGroupName. Remove-FinOpsHub-V4-Fabric.ps1 deletes that resource group with everything in it, so an existing capacity there would be deleted with the hub. Use another resource group for the hub. Nothing was deployed."
        }
        if ($FabricCapacityLocation -and (ConvertTo-RegionName $FabricCapacityLocation) -ne $fabricLocation) {
            throw "Fabric capacity $FabricCapacityName is in $fabricLocation, not in $(ConvertTo-RegionName $FabricCapacityLocation) (-FabricCapacityLocation). A capacity cannot move to another region: remove -FabricCapacityLocation, or choose another capacity. Nothing was deployed."
        }
        if ($script:PowerBIOnlyFabricRegions -contains $fabricLocation) {
            throw "Fabric capacity $FabricCapacityName is in $fabricLocation, which offers only Power BI in Microsoft Fabric, so it cannot host the eventhouse. Use a capacity in a region with all Fabric workloads, or -FabricCapacityMode New. Nothing was deployed."
        }
        $currentSku = ([string](Get-Value $selectedCapacity 'sku' '')).ToUpperInvariant()
        if ($currentSku -notmatch '^F\d+$') { throw "Fabric capacity $FabricCapacityName has SKU '$currentSku'; the hub needs a Fabric (F) capacity. Nothing was deployed." }
        $capacityState = [string](Get-Value $selectedCapacity 'state' '')
        if ($capacityState -ne 'Active') {
            throw "Fabric capacity $FabricCapacityName is $(if ($capacityState) { $capacityState } else { 'not active' }) (for example paused). An existing capacity is used as it is: resume it (Azure portal > $FabricCapacityName > Resume), then run the utility again. Nothing was deployed."
        }
        if ($FabricCapacitySku -and $FabricCapacitySku.ToUpperInvariant() -ne $currentSku) { Write-Warn "-FabricCapacitySku $FabricCapacitySku is ignored: an existing capacity keeps its size ($currentSku)." }
        if (@($FabricCapacityAdmins).Count) { Write-Warn '-FabricCapacityAdmins is ignored: the administrators of an existing capacity are not changed.' }
        $FabricCapacitySku = $currentSku
        $capacityUnits = Get-FabricSkuUnits $FabricCapacitySku
        $existingCapacity = Get-ArmResourceIfReadable -Id $capacityArmId -ApiVersion $script:FabricArmApiVersion
        $templateValues['fabricCapacityUnits'] = [Math]::Min(2048, $capacityUnits)
        Write-Ok ("Fabric capacity {0}: existing {1} ({2} CU) in {3}, resource group {4}, subscription {5} | Active | used as it is: no new capacity cost; its SKU, administrators and tags are not changed [{6}]" -f $FabricCapacityName, $FabricCapacitySku, $capacityUnits,
            $(if ($fabricElsewhere) { "$fabricLocation (the hub is in $hubLocation)" } else { $fabricLocation }), $capacityGroup, $capacitySubscription, $capacityModeSource)
    }
    else {
        if ($FabricCapacitySubscriptionId -and $FabricCapacitySubscriptionId -ine $SubscriptionId) {
            throw "-FabricCapacitySubscriptionId is used with -FabricCapacityMode Existing; a new capacity is created in the hub subscription ($SubscriptionId). Nothing was deployed."
        }
        $capacitySubscription = $SubscriptionId
        $capacityGroup = if ($FabricCapacityResourceGroupName) { $FabricCapacityResourceGroupName } else { $ResourceGroupName }
        $FabricCapacityName = if ($FabricCapacityName) { $FabricCapacityName.ToLowerInvariant() } else { Get-DefaultFabricCapacityName -Hub $hubNameValue -Subscription $SubscriptionId -Group $ResourceGroupName }
        $capacityArmId = "/subscriptions/$SubscriptionId/resourceGroups/$capacityGroup/providers/Microsoft.Fabric/capacities/$FabricCapacityName"
        $existingCapacity = Get-Value (Invoke-Arm -Path "$capacityArmId`?api-version=$script:FabricArmApiVersion" -AllowNotFound) 'Content'
        if ($existingCapacity -and -not (Test-UtilityCapacity -CapacityId $capacityArmId -Tags (Get-Value $existingCapacity 'tags') -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -HubName $hubNameValue)) {
            throw "Fabric capacity $FabricCapacityName already exists in $capacityGroup and was not created by this utility for this hub. Use -FabricCapacityMode Existing to use it as it is (its SKU, administrators and tags are not changed), or another -FabricCapacityName for a new capacity. Nothing was deployed."
        }
        $fabricRegionChoice = Resolve-FabricCapacityRegion -Requested $FabricCapacityLocation -ExistingRegion ([string](Get-Value $existingCapacity 'location' '')) -HubRegion $hubLocation -CapacityName $FabricCapacityName
        $fabricLocation = $fabricRegionChoice.Region
        $fabricElsewhere = $fabricLocation -ne $hubLocation
        if ($script:PowerBIOnlyFabricRegions -contains $fabricLocation) {
            throw "$fabricLocation offers only Power BI in Microsoft Fabric, so it cannot host the eventhouse. $(& $fabricRegionHint) Nothing was deployed."
        }
        $regionSkus = @(Get-FabricRegionSkus -Subscription $SubscriptionId -RegionName $fabricLocation)
        if ($regionSkus.Count -eq 0) {
            throw "Microsoft Fabric capacities are not offered in $fabricLocation for this subscription. $(& $fabricRegionHint) Nothing was deployed."
        }
        $existingUnits = if ($existingCapacity) { Get-FabricSkuUnits ([string](Get-Value $existingCapacity 'sku.name' 'F2')) } else { 0 }
        $quota = Get-FabricQuota -Subscription $SubscriptionId -RegionName $fabricLocation
        $availableUnits = if ($quota) { $quota.Available + $existingUnits } else { $null }
        if ($null -ne $availableUnits -and $availableUnits -lt 2) {
            throw "The subscription has no Fabric capacity quota left in $fabricLocation ($($quota.Used) of $($quota.Limit) CU used). $(& $fabricRegionHint) Or request quota (Azure portal > Quotas > Microsoft Fabric). Nothing was deployed."
        }
        $fabricPrice = Get-FabricUnitPrice -RegionName $fabricLocation
        $currentSku = [string](Get-Value $existingCapacity 'sku.name' '')
        if (-not $FabricCapacitySku) {
            if (Test-CanPrompt) { $FabricCapacitySku = Read-FabricCapacitySku -Skus $regionSkus -Price $fabricPrice -AvailableUnits $availableUnits -CurrentSku $currentSku -RegionName $fabricLocation }
            else {
                $FabricCapacitySku = if ($currentSku) { $currentSku } else { 'F2' }
                Write-Warn "No -FabricCapacitySku in a non-interactive session; using $FabricCapacitySku."
            }
        }
        $FabricCapacitySku = $FabricCapacitySku.ToUpperInvariant()
        if ($regionSkus -notcontains $FabricCapacitySku) { throw "Fabric SKU $FabricCapacitySku is not offered in $fabricLocation. Offered: $($regionSkus -join ', ')." }
        $capacityUnits = Get-FabricSkuUnits $FabricCapacitySku
        if ($null -ne $availableUnits -and $capacityUnits -gt $availableUnits) {
            throw "Fabric SKU $FabricCapacitySku needs $capacityUnits CU but only $availableUnits CU of quota is available in $fabricLocation. Choose a smaller SKU or request quota (Azure portal > Quotas > Microsoft Fabric)."
        }
        if (-not $existingCapacity) {
            $nameCheck = (Invoke-Arm -Method POST -Path "/subscriptions/$SubscriptionId/providers/Microsoft.Fabric/locations/$fabricLocation/checkNameAvailability?api-version=$script:FabricArmApiVersion" -Body @{ name = $FabricCapacityName; type = 'Microsoft.Fabric/capacities' }).Content
            if (-not (Get-Value $nameCheck 'nameAvailable' $false)) { throw "Fabric capacity name '$FabricCapacityName' is not available: $(Get-Value $nameCheck 'message' (Get-Value $nameCheck 'reason' ''))" }
        }
        $FabricCapacityAdmins = @(@($FabricCapacityAdmins) + $caller | Where-Object { $_ } | Sort-Object -Unique)
        $templateValues['fabricCapacityUnits'] = [Math]::Min(2048, $capacityUnits)
        Write-Ok ("Fabric capacity {0}: {1} ({2} CU, {3}) in {4} | {5} | quota: {6} [{7}]" -f $FabricCapacityName, $FabricCapacitySku, $capacityUnits, (Format-FabricCost -Price $fabricPrice -Units $capacityUnits),
            $(if ($fabricElsewhere) { "$fabricLocation ($($fabricRegionChoice.Source); the hub is in $hubLocation)" } else { $fabricLocation }),
            $(if ($existingCapacity) { "created earlier by this utility ($currentSku, $(Get-Value $existingCapacity 'properties.state' ''))" } else { 'new' }), $(if ($quota) { "$($quota.Available) of $($quota.Limit) CU available" } else { 'unknown' }),
            $(if ($capacityModeSource -eq 'default') { 'new capacity' } else { $capacityModeSource }))
    }

    # The hub's workspace: created, reused, or moved to this capacity when its current capacity is in the same region.
    $workspaceAction = Get-WorkspaceCapacityAction -Workspace $existingWorkspace -CurrentCapacity $workspaceCapacity -TargetCapacityId $capacityArmId -TargetRegion $fabricLocation
    $workspaceCapacityName = if ($workspaceCapacity) { [string]$workspaceCapacity.displayName } elseif ($existingWorkspace) { [string](Get-Value $existingWorkspace 'capacityId' '') } else { '' }
    switch ($workspaceAction) {
        'Create' { Write-Ok "Fabric workspace '$FabricWorkspaceName' will be created (eventhouse '$FabricEventhouseName', databases Ingestion + Hub)" }
        'Reuse' { Write-Ok "Fabric workspace '$FabricWorkspaceName' exists and will be reused (eventhouse '$FabricEventhouseName', databases Ingestion + Hub)" }
        'Assign' { Write-Ok "Fabric workspace '$FabricWorkspaceName' exists without a capacity and will be assigned to $FabricCapacityName" }
        'Move' { Write-Ok "Fabric workspace '$FabricWorkspaceName' is on capacity $workspaceCapacityName and moves to $FabricCapacityName (same region, $fabricLocation; the eventhouse, databases and dashboards move with it)" }
        'OtherRegion' {
            throw "Fabric workspace '$FabricWorkspaceName' is on capacity $workspaceCapacityName in $(ConvertTo-RegionName ([string]$workspaceCapacity.region)), and Fabric cannot move an eventhouse to another region ($fabricLocation). Either keep that capacity (run without the Fabric capacity parameters), or add -FabricWorkspaceName with a new name to build a new workspace on $FabricCapacityName (the cost data is loaded again), then delete the workspace '$FabricWorkspaceName'$(if ($workspaceCapacityOwned) { " and the capacity $workspaceCapacityName" }) when it is no longer needed. Nothing was deployed."
        }
        default { throw "Fabric workspace '$FabricWorkspaceName' is on a capacity ($workspaceCapacityName) that $caller cannot use. Pass -FabricWorkspaceName with another name, or ask for administrator or contributor permissions on that capacity. Nothing was deployed." }
    }
    $previousCapacityId = if ($workspaceAction -eq 'Move' -and $workspaceCapacityOwned) { $workspaceCapacityId } else { '' }
    $previousWorkspaceName = ''
    if ($FabricWorkspaceName -ne $defaultWorkspaceName) {
        # A new workspace name after a change of region: the earlier workspace (default name) and, when this utility
        # created it, its capacity are no longer used by the hub.
        $defaultWorkspace = Find-FabricWorkspace $defaultWorkspaceName
        if ($defaultWorkspace) {
            $previousWorkspaceName = $defaultWorkspaceName
            $oldCapacity = @($usableCapacities | Where-Object { (Get-Value $_ 'id' '') -eq (Get-Value $defaultWorkspace 'capacityId' '') }) | Select-Object -First 1
            $oldCapacityId = [string](Get-Value $oldCapacity 'azureResourceId' '')
            if ((Split-ArmId $oldCapacityId) -and -not (Test-SameArmId $oldCapacityId $capacityArmId) -and
                (Test-UtilityCapacity -CapacityId $oldCapacityId -Tags (Get-Value (Get-ArmResourceIfReadable -Id $oldCapacityId -ApiVersion $script:FabricArmApiVersion) 'tags') -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -HubName $hubNameValue)) {
                $previousCapacityId = $oldCapacityId
            }
            Write-Info "The workspace '$defaultWorkspaceName' (the default name) also exists, for example from an earlier deployment of this hub. The hub uses '$FabricWorkspaceName'; delete the other workspace$(if ($previousCapacityId) { " and its capacity $($previousCapacityId.Split('/')[-1]) (created by this utility)" }) when no longer needed."
        }
    }

    # Retention (toolkit 15 keeps current values): explicit values win, then the hub's current settings, then new-hub defaults.
    # The current settings are read from the eventhouse, which can be read while the workspace's capacity is active.
    $existingSettings = $null
    $capacityActive = (-not $existingWorkspace) -or (-not $workspaceCapacity) -or ((Get-Value $workspaceCapacity 'state' '') -eq 'Active')
    if ($existingWorkspace -and $capacityActive) {
        $existingQueryUri = ''
        try { $existingQueryUri = Get-EventhouseQueryUri -WorkspaceId ([string]$existingWorkspace.id) -Name $FabricEventhouseName }
        catch { Write-Verbose "The existing eventhouse could not be read: $($_.Exception.Message)" }
        if ($existingQueryUri) { $existingSettings = Get-HubSettings -QueryUri $existingQueryUri }
    }
    $retentionPlan = Get-RetentionPlan -TemplateValues $templateValues -Settings $existingSettings
    if ($existingWorkspace -and -not $capacityActive) { Write-Ok 'Data retention: kept as configured in the hub (read once the paused capacity is resumed)' }
    else { Write-Ok "Data retention: $(Format-RetentionPlan $retentionPlan)" }

    $vnetPath = "/subscriptions/$VirtualNetworkSubscriptionId/resourceGroups/$VirtualNetworkResourceGroupName/providers/Microsoft.Network/virtualNetworks/$VirtualNetworkName"
    $vnetResponse = Invoke-Arm -Path "$vnetPath`?api-version=2024-05-01" -AllowNotFound
    if (-not $vnetResponse) { throw "Virtual network $VirtualNetworkName was not found in resource group $VirtualNetworkResourceGroupName (subscription $VirtualNetworkSubscriptionId)." }
    $vnet = $vnetResponse.Content
    $subnet = @(Get-Value $vnet 'properties.subnets' @() | Where-Object { $_.name -eq $PrivateEndpointSubnetName })
    if ($subnet.Count -eq 0) { throw "Subnet $PrivateEndpointSubnetName was not found in virtual network $VirtualNetworkName." }
    $subnet = $subnet[0]
    if (@(Get-Value $subnet 'properties.delegations' @()).Count -gt 0) { throw "Subnet $PrivateEndpointSubnetName is delegated to a service; private endpoints need a subnet without delegations." }
    $subnetPrefix = [string](Get-Value $subnet 'properties.addressPrefix' '')
    if (-not $subnetPrefix) { $subnetPrefix = [string](@(Get-Value $subnet 'properties.addressPrefixes' @()) | Select-Object -First 1) }
    if ($subnetPrefix -notmatch '/\d+$') { throw "Could not read the address prefix of subnet $PrivateEndpointSubnetName." }
    $freeIps = [Math]::Pow(2, 32 - [int]$subnetPrefix.Split('/')[1]) - 5 - @(Get-Value $subnet 'properties.ipConfigurations' @()).Count
    Write-Ok "Virtual network $VirtualNetworkName ($($vnet.location)) | subnet $PrivateEndpointSubnetName $subnetPrefix | ~$freeIps free IPs"
    if ($freeIps -lt 8) { Write-Warn "Subnet $PrivateEndpointSubnetName has only ~$freeIps free IP addresses; the private endpoints use about 5." }
    $vnetRegion = ([string]$vnet.location).ToLowerInvariant().Replace(' ', '')
    if ($vnetRegion -ne $hubLocation) { Write-Info "The hub ($hubLocation) is in another region than the virtual network ($vnetRegion); private endpoints work across regions." }
    $dnsServers = @(Get-Value $vnet 'properties.dhcpOptions.dnsServers' @())
    if ($dnsServers.Count -gt 0 -and -not $SkipPrivateDnsZones) {
        Write-Warn "The virtual network uses custom DNS servers ($($dnsServers -join ', ')). They must resolve the privatelink zones, for example by forwarding to Azure DNS (168.63.129.16) from a network linked to the zones, or through Azure DNS Private Resolver."
    }
    $hubPrefix = [string](Get-Value $templateValues 'virtualNetworkAddressPrefix' '10.20.30.0/26')
    foreach ($space in @(Get-Value $vnet 'properties.addressSpace.addressPrefixes' @())) {
        if (Test-CidrOverlap $hubPrefix $space) { Write-Warn "Hub internal network $hubPrefix overlaps your virtual network range $space. That is fine for private endpoints, but blocks peering later. Use -HubVirtualNetworkAddressPrefix to change it." }
    }

    $dnsPlan = @()
    if ($SkipPrivateDnsZones) { Write-Info 'Private DNS: not managed (-SkipPrivateDnsZones). Create the records printed at step 5 in your DNS.' }
    else {
        if (-not (Invoke-Arm -Path "/subscriptions/$PrivateDnsZoneSubscriptionId/resourcegroups/$PrivateDnsZoneResourceGroupName`?api-version=2021-04-01" -AllowNotFound)) {
            throw "Private DNS zone resource group '$PrivateDnsZoneResourceGroupName' was not found in subscription $PrivateDnsZoneSubscriptionId. Create it first, or pass the resource group that holds your private DNS zones."
        }
        $dnsPlan = @(Get-PrivateDnsZonePlan -ZoneNames (Get-HubDnsZoneNames) -VirtualNetworkId $vnet.id -DnsSubscription $PrivateDnsZoneSubscriptionId -DnsResourceGroup $PrivateDnsZoneResourceGroupName)
        Write-Ok ("Private DNS zones: {0} already linked to the virtual network, {1} to link, {2} to create (in {3}, subscription {4})" -f @($dnsPlan | Where-Object Action -eq 'Reuse').Count, @($dnsPlan | Where-Object Action -eq 'Link').Count, @($dnsPlan | Where-Object Action -eq 'Create').Count, $PrivateDnsZoneResourceGroupName, $PrivateDnsZoneSubscriptionId)
        foreach ($zone in $dnsPlan) {
            $parts = $zone.Id.Split('/')
            $where = if ($zone.Action -eq 'Reuse') { "$($parts[4]) (subscription $($parts[2]))" } else { "$PrivateDnsZoneResourceGroupName (subscription $PrivateDnsZoneSubscriptionId)" }
            Write-Info ("  {0,-42} {1,-7} {2}" -f $zone.Name, $zone.Action.ToLowerInvariant(), $where)
        }
    }

    $hubScope = if (Invoke-Arm -Path "/subscriptions/$SubscriptionId/resourcegroups/$ResourceGroupName`?api-version=2021-04-01" -AllowNotFound) { "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName" } else { "/subscriptions/$SubscriptionId" }
    $capacityScope = if ($FabricCapacityMode -ne 'New') { '' } elseif (Invoke-Arm -Path "/subscriptions/$SubscriptionId/resourcegroups/$capacityGroup`?api-version=2021-04-01" -AllowNotFound) { "/subscriptions/$SubscriptionId/resourceGroups/$capacityGroup" } else { "/subscriptions/$SubscriptionId" }
    $peScope = if (Invoke-Arm -Path "/subscriptions/$VirtualNetworkSubscriptionId/resourcegroups/$PrivateEndpointResourceGroupName`?api-version=2021-04-01" -AllowNotFound) { "/subscriptions/$VirtualNetworkSubscriptionId/resourceGroups/$PrivateEndpointResourceGroupName" } else { "/subscriptions/$VirtualNetworkSubscriptionId" }
    $requiredPermissions = [System.Collections.Generic.List[object]]::new()
    $require = {
        param([string] $Scope, [string] $Action, [string] $Why)
        if (-not @($requiredPermissions | Where-Object { $_.Scope -eq $Scope -and $_.Action -eq $Action }).Count) { $requiredPermissions.Add(@{ Scope = $Scope; Action = $Action; Why = $Why }) }
    }
    & $require $hubScope 'Microsoft.Resources/deployments/write' 'deploy the hub'
    & $require $hubScope 'Microsoft.Authorization/roleAssignments/write' 'grant hub managed identities access, including Role Based Access Control Administrator for Data Factory (Owner or User Access Administrator)'
    & $require $hubScope 'Microsoft.Storage/storageAccounts/write' 'set the storage firewall for Fabric ingestion'
    if ($NetworkMode -eq 'Private') {
        & $require $hubScope 'Microsoft.Network/natGateways/write' 'create the NAT Gateway (Private network mode)'
        & $require $hubScope 'Microsoft.Network/publicIPAddresses/write' 'create the NAT Gateway public IP (Private network mode)'
    }
    if (-not $SkipWorkbooks) { & $require $hubScope 'Microsoft.Insights/workbooks/write' 'deploy the FinOps workbooks' }
    if ($FabricCapacityMode -eq 'New') { & $require $capacityScope 'Microsoft.Fabric/capacities/write' 'create or update the Fabric capacity' }
    & $require $subnet.id 'Microsoft.Network/virtualNetworks/subnets/join/action' 'place private endpoints in the subnet'
    & $require $peScope 'Microsoft.Network/privateEndpoints/write' 'create private endpoints'
    & $require $peScope 'Microsoft.Resources/deployments/write' 'deploy the private endpoints'
    $dnsScope = "/subscriptions/$PrivateDnsZoneSubscriptionId/resourceGroups/$PrivateDnsZoneResourceGroupName"
    foreach ($zone in $dnsPlan) {
        $zoneScope = if ($zone.Action -eq 'Create') { $dnsScope } else { $zone.Id }
        & $require $zoneScope 'Microsoft.Network/privateDnsZones/join/action' "register DNS records in $($zone.Name)"
        if ($zone.Action -ne 'Reuse') {
            & $require $dnsScope 'Microsoft.Resources/deployments/write' 'deploy private DNS zones and links'
            & $require $vnet.id 'Microsoft.Network/virtualNetworks/join/action' 'link private DNS zones to the virtual network'
            & $require $zoneScope 'Microsoft.Network/privateDnsZones/virtualNetworkLinks/write' "link $($zone.Name) to the virtual network"
        }
        if ($zone.Action -eq 'Create') { & $require $dnsScope 'Microsoft.Network/privateDnsZones/write' 'create missing private DNS zones' }
    }
    $missingPermissions = @($requiredPermissions | Where-Object { -not (Test-ArmPermission -Scope $_.Scope -Action $_.Action) })
    if ($missingPermissions.Count -gt 0) {
        throw "Missing permissions: " + (($missingPermissions | ForEach-Object { "$($_.Action) on $($_.Scope) (to $($_.Why))" }) -join '; ')
    }
    Write-Ok "Permissions verified ($($requiredPermissions.Count) checks: deployments, role assignments, storage$(if ($FabricCapacityMode -eq 'New') { ', Fabric capacity' })$(if ($NetworkMode -eq 'Private') { ', NAT Gateway' }), subnet, private endpoints$(if ($dnsPlan.Count) { ', private DNS zones and links' })$(if (-not $SkipWorkbooks) { ', workbooks' }))"
    $agentFolder = if ($AgentSettingsPath) { $AgentSettingsPath } else { $PSScriptRoot }

    if ($guided) {
        $planScopes = if ($SkipExports) { 0 } elseif ($ExportScopes) { @($ExportScopes).Count } else { @(Get-DefaultExportScopes).Count }
        $exportPlan = if ($SkipExports) { 'skipped' } elseif ($ExportScopes) { "$planScopes scope(s), $BackfillMonths month(s) of history" } else { "$planScopes subscription(s) (every enabled subscription you can see), $BackfillMonths month(s) of history" }
        Write-Host ''
        Write-Host '  Deployment plan' -ForegroundColor Cyan
        Write-Info "FinOps hub:        $($templateValues['hubName']) in resource group $ResourceGroupName ($hubLocation), subscription '$($account.name)'"
        Write-Info "FinOps toolkit:    $templateVersion ($hubChange)"
        Write-Info "Network mode:      $networkModeText"
        if ($FabricCapacityMode -eq 'Existing') { Write-Info "Fabric capacity:   existing $FabricCapacityName $FabricCapacitySku ($capacityUnits CU) in $fabricLocation$(if ($fabricElsewhere) { ' (another region than the hub)' }), resource group $capacityGroup, subscription $capacitySubscription - used as it is, no new capacity cost" }
        else { Write-Info "Fabric capacity:   $FabricCapacityName $FabricCapacitySku ($capacityUnits CU) in $fabricLocation$(if ($fabricElsewhere) { ' (another region than the hub)' }), resource group $capacityGroup - $(Format-FabricCost -Price $fabricPrice -Units $capacityUnits) while active$(if ($existingCapacity) { ' (created earlier by this utility)' })" }
        Write-Info "Fabric workspace:  $FabricWorkspaceName$(if ($workspaceAction -eq 'Move') { " (moves from capacity $workspaceCapacityName)" }) - eventhouse $FabricEventhouseName with the Ingestion and Hub databases"
        $dashboardPlan = @(@(if (-not $SkipDashboard) { "FinOps toolkit $templateVersion (with repairs for hubs without data)" }) + @(if (-not $SkipInsightsDashboards) { "$($insightsDashboards.Count) FinOps insights dashboards (executive, cost explorer, allocation, anomalies and budgets, optimization, services, AI, governance)" }))
        Write-Info "Dashboards:        $(if ($dashboardPlan) { $dashboardPlan -join '; ' } else { 'skipped' })"
        Write-Info "Private endpoints: $VirtualNetworkName / $PrivateEndpointSubnetName (endpoint resources in $PrivateEndpointResourceGroupName)"
        $dnsSummary = if ($SkipPrivateDnsZones) { 'not managed by this script' } else {
            '{0} already linked (reused); {1} to link and {2} to create in {3} (subscription {4})' -f @($dnsPlan | Where-Object Action -eq 'Reuse').Count,
            @($dnsPlan | Where-Object Action -eq 'Link').Count, @($dnsPlan | Where-Object Action -eq 'Create').Count, $PrivateDnsZoneResourceGroupName, $PrivateDnsZoneSubscriptionId
        }
        Write-Info "Private DNS zones: $dnsSummary"
        Write-Info "Cost exports:      $exportPlan"
        Write-Info "Data retention:    $(if ($existingWorkspace -and -not $capacityActive) { 'kept as configured in the hub' } else { Format-RetentionPlan $retentionPlan })"
        Write-Info "Storage firewall:  $(if ($KeepStorageFirewallClosed) { 'kept closed (-KeepStorageFirewallClosed): data will not reach Fabric' } else { 'allows all networks with Entra ID/RBAC (required for Fabric ingestion)' })"
        Write-Info "Workbooks:         $(if ($SkipWorkbooks) { 'skipped' } else { "FinOps - Optimization and FinOps - Governance in $ResourceGroupName" })"
        Write-Info "AI agent plugin:   $(if ($SkipAgentSettings) { 'skipped' } else { "connection saved to $(Join-Path $agentFolder '.ftk/environments.local.md')" })"
        Write-Info 'Duration:          about 35-60 minutes'
        if ($planScopes -gt 0) { Write-Info "Data in Fabric:    first data about 30-60 minutes after the deployment, full history $(Get-DataArrivalEstimate -Scopes $planScopes -Months ($BackfillMonths + 1))" }
        if (-not (Read-YesNo 'Start the deployment?')) {
            Write-Host '    Cancelled. Nothing was deployed.' -ForegroundColor Yellow
            return
        }
    }

    # --- 2. Template validation and Fabric capacity ---------------------------------------------------------
    Write-Step "Template validation and Fabric capacity $FabricCapacityName ($FabricCapacitySku$(if ($FabricCapacityMode -eq 'Existing') { ', existing' }))"
    Set-ResourceGroup -Subscription $SubscriptionId -Name $ResourceGroupName -RegionName $hubLocation -ResourceTags $resourceTags -MergeTags | Out-Null
    if ($FabricCapacityMode -eq 'New' -and $capacityGroup -ne $ResourceGroupName) { Set-ResourceGroup -Subscription $SubscriptionId -Name $capacityGroup -RegionName $fabricLocation -ResourceTags $resourceTags -MergeTags | Out-Null }
    $validation = $null
    if ($SkipHubDeployment) { Write-Info 'Template validation skipped (-SkipHubDeployment).' }
    else {
        # The eventhouse does not exist yet on a first run; any Fabric query URI validates the same way.
        Write-Info 'Validating the hub template with Azure Resource Manager (template, parameters and Azure Policy) before anything is created...'
        $validationValues = @{}
        foreach ($key in $templateValues.Keys) { $validationValues[$key] = $templateValues[$key] }
        $validationValues['fabricQueryUri'] = 'https://finopshub-validation.z0.kusto.fabric.microsoft.com'
        $validation = Invoke-TemplateValidation -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -TemplateJson $templateJson -Parameters $validationValues
        if (-not $validation.Valid -and $validation.Codes -contains 'RequestDisallowedByPolicy' -and $NetworkMode -eq 'VNet' -and $networkModeSource -notin '-NetworkMode', 'your choice') {
            # Azure Policy can deny default outbound access without the pre-flight seeing it (for example a policy assigned moments ago).
            Write-Info "Azure Policy denied the hub network in VNet mode ($($validation.Message)); switching to Private mode (NAT Gateway) and validating again..."
            $NetworkMode = 'Private'
            $networkModeSource = 'required by Azure Policy (template validation)'
            $templateValues['enableNatGateway'] = $true
            $validationValues['enableNatGateway'] = $true
            $natPrice = Get-NatGatewayPrice -RegionName $hubLocation
            $networkModeText = "Private - NAT Gateway for outbound access, default outbound access disabled ($(Format-NatGatewayCost $natPrice))"
            $validation = Invoke-TemplateValidation -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -TemplateJson $templateJson -Parameters $validationValues
            foreach ($action in 'Microsoft.Network/natGateways/write', 'Microsoft.Network/publicIPAddresses/write') {
                if (-not (Test-ArmPermission -Scope "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName" -Action $action)) { throw "Private mode needs $action on $ResourceGroupName (to create the NAT Gateway). Nothing was deployed." }
            }
        }
        if ($validation.Valid) { Write-Ok "Hub template validated by Azure Resource Manager ($NetworkMode mode, Azure Policy included)" }
        elseif ($validation.Fatal) { throw "Azure Resource Manager rejected the hub template, so nothing was deployed: $($validation.Message)" }
        else { Write-Warn "The template validation reported a problem that may be transient; continuing (the deployment retries transient errors): $($validation.Message)" }
    }
    if ($FabricCapacityMode -eq 'Existing') {
        # Used as it is: nothing is written to the capacity; the pre-flight checked that it is active and usable.
        $capacityGuid = [string]$selectedCapacity.id
        Write-Ok "Fabric capacity $FabricCapacityName is Active ($FabricCapacitySku, existing in $fabricLocation) | used as it is: SKU, administrators and tags unchanged"
    }
    else {
        # The finops-utility-hub tag marks the capacity as created by this utility for this hub (see Remove-FinOpsHub-V4-Fabric.ps1).
        $capacityTags = @{}
        if ($resourceTags) { foreach ($key in $resourceTags.Keys) { $capacityTags[$key] = $resourceTags[$key] } }
        $capacityTags[$script:CapacityOwnerTagName] = $ownerTag
        $capacity = Set-FabricCapacity -CapacityId $capacityArmId -RegionName $fabricLocation -Sku $FabricCapacitySku -Admins $FabricCapacityAdmins -ResourceTags $capacityTags
        Write-Ok "Fabric capacity $FabricCapacityName is $(Get-Value $capacity 'properties.state' '') ($(Get-Value $capacity 'sku.name' '')) | administrators: $(@(Get-Value $capacity 'properties.administration.members' @()) -join ', ')"
        $capacityGuid = Get-FabricCapacityGuid -CapacityName $FabricCapacityName -RegionName $fabricLocation
    }
    Write-Ok "Capacity is active in Fabric (capacity ID $capacityGuid)"

    # --- 3. Fabric workspace, eventhouse and databases ----------------------------------------------------
    Write-Step 'Fabric workspace, eventhouse and databases'
    $workspace = Set-FabricWorkspace -Name $FabricWorkspaceName -CapacityGuid $capacityGuid -AllowMove:($workspaceAction -eq 'Move')
    if ($workspaceAction -eq 'Move') { Write-Ok "Moved the workspace '$FabricWorkspaceName' from capacity $workspaceCapacityName to $FabricCapacityName" }
    $workspaceId = [string]$workspace.id
    $workspaceIdentity = Set-FabricWorkspaceIdentity -WorkspaceId $workspaceId
    $identityRole = Set-FabricWorkspaceRole -WorkspaceId $workspaceId -PrincipalId $workspaceIdentity.ServicePrincipalId -PrincipalType 'ServicePrincipal' -Role 'Contributor'
    Write-Ok "Workspace identity $($workspaceIdentity.ApplicationId) | workspace role: $identityRole"
    $eventhouse = Set-FabricEventhouse -WorkspaceId $workspaceId -Name $FabricEventhouseName
    $queryUri = ([string](Get-Value $eventhouse 'properties.queryServiceUri' '')).TrimEnd('/')
    Write-Ok "Eventhouse query URI: $queryUri"
    $ingestionDatabase = Set-FabricKqlDatabase -WorkspaceId $workspaceId -EventhouseId $eventhouse.id -Name 'Ingestion'
    $hubDatabase = Set-FabricKqlDatabase -WorkspaceId $workspaceId -EventhouseId $eventhouse.id -Name 'Hub'
    # Keep the raw-table retention the hub already has (toolkit 15 behavior) unless a value was passed.
    $hubSettingsBefore = Get-HubSettings -QueryUri $queryUri
    $rawRetention = (Get-RetentionPlan -TemplateValues $templateValues -Settings $hubSettingsBefore).Raw
    if ($rawRetention.Source -eq 'default') {
        $tableRetention = Get-FabricRawRetention -QueryUri $queryUri
        if ($null -ne $tableRetention) { $rawRetention = [pscustomobject]@{ Value = $tableRetention; Source = 'kept' } }
    }
    $rawRetentionInDays = [int]$rawRetention.Value
    if ($hubSettingsBefore -and $hubSettingsBefore.Version) { Write-Info "The Hub database reports FinOps hub version $($hubSettingsBefore.Version); running the FinOps toolkit $templateVersion setup scripts." }
    $setupResults = [System.Collections.Generic.List[object]]::new()
    foreach ($setup in @(@{ Database = 'Ingestion'; Path = $ingestionScript }, @{ Database = 'Hub'; Path = $hubScript })) {
        Write-Info "Running $(Split-Path $setup.Path -Leaf) in the $($setup.Database) database (raw retention $rawRetentionInDays day(s), $(@{ set = 'set'; kept = 'kept from the hub'; default = 'new hub default' }[$rawRetention.Source]))..."
        $result = Invoke-FabricSetupScript -QueryUri $queryUri -Database $setup.Database -ScriptPath $setup.Path -RawRetentionInDays $rawRetentionInDays
        $setupResults.Add($result)
        if ($result.Failed -gt 0) { throw "The $($setup.Database) setup script had $($result.Failed) failed command(s) of $($result.Commands) after $($result.Attempts) attempt(s): $($result.Errors -join ' | '). Re-run the script (the setup scripts are idempotent)." }
        Write-Ok "$($setup.Database) database schema: $($result.Commands) commands completed$(if ($result.Attempts -gt 1) { " (attempt $($result.Attempts))" })"
    }
    $templateValues['fabricQueryUri'] = $queryUri

    # --- 4. FinOps hub template ----------------------------------------------------------------------------
    Write-Step "Deploying the FinOps hub $templateVersion template ($NetworkMode network mode, Fabric data store)"
    if ($SkipHubDeployment) {
        $previous = @(Get-ArmList "/subscriptions/$SubscriptionId/resourcegroups/$ResourceGroupName/providers/Microsoft.Resources/deployments?api-version=2024-03-01" |
            Where-Object { $_.name -like "$script:DeploymentPrefix-*" -and $_.name -notlike "$script:DeploymentPrefix-validate-*" -and $_.properties.provisioningState -eq 'Succeeded' } |
            Sort-Object { [DateTime](Get-Value $_ 'properties.timestamp') } -Descending)
        if ($previous.Count -eq 0) { throw "-SkipHubDeployment was used but no successful '$script:DeploymentPrefix-*' deployment exists in $ResourceGroupName." }
        $hubDeployment = [pscustomobject]@{ Name = $previous[0].name; Outputs = (Get-Value $previous[0] 'properties.outputs') }
        Write-Ok "Reusing outputs of deployment '$($hubDeployment.Name)'"
    }
    else {
        if (-not $templateValues['fabricQueryUri']) { throw 'The eventhouse query URI is missing; the template cannot be deployed without it.' }
        Write-Info "This takes 20-35 minutes (private networking, deployment scripts$(if ($NetworkMode -eq 'Private') { ', NAT Gateway' }))."
        $hubDeployment = Invoke-GroupDeployment -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -NamePrefix $script:DeploymentPrefix `
            -TemplateJson $templateJson -Parameters ([hashtable]$templateValues) -MaxAttempts $MaxDeploymentAttempts -TimeoutMinutes 180 -ShowNestedProgress -ResumeRunning `
            -BeforeAttempt { Clear-HubDeploymentScripts -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName }
    }
    $hub = Get-HubResourceIds -Outputs $hubDeployment.Outputs -TemplateValues ([hashtable]$templateValues)
    if (-not $hub.StorageId) { throw 'The deployment outputs do not contain the storage account.' }
    if ($hub.QueryUri -and $hub.QueryUri.TrimEnd('/') -ne $queryUri) { Write-Warn "The hub deployment points to $($hub.QueryUri), not to eventhouse $queryUri. Re-run without -SkipHubDeployment." }
    $factoryPrincipalId = [string](Get-Value (Invoke-Arm -Path "$($hub.DataFactoryId)?api-version=2018-06-01").Content 'identity.principalId' $hub.PrincipalId)
    Write-Ok "Storage: $($hub.StorageName) | Data Factory: $($hub.DataFactoryName) | data store: $queryUri"
    $removedNatGateways = @()
    if ($NetworkMode -eq 'VNet' -and -not $SkipHubDeployment) {
        $removedNatGateways = @(Remove-UnusedNatGateway -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName)
        if ($removedNatGateways.Count -gt 0) { Write-Ok "Removed the NAT Gateway left over from Private mode and its public IP: $($removedNatGateways -join ', ')" }
    }
    $hubNetwork = Get-HubNetworkState -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName
    $privateSubnets = @($hubNetwork.Subnets | Where-Object { $_.DefaultOutboundAccess -eq $false }).Count
    Write-Ok ("Hub network {0}: {1} mode | {2} of {3} subnets without default outbound access{4}" -f $hubNetwork.VirtualNetwork, $hubNetwork.Mode, $privateSubnets, $hubNetwork.Subnets.Count,
        $(if ($hubNetwork.NatGateways.Count) { " | NAT Gateway $(@($hubNetwork.NatGateways | ForEach-Object Name) -join ', ') on $(@($hubNetwork.Subnets | Where-Object NatGateway | ForEach-Object Name) -join ', ')" } else { '' }))

    # --- 5. Private endpoints ------------------------------------------------------------------------------
    Write-Step "Private endpoints in $VirtualNetworkName/$PrivateEndpointSubnetName"
    $privateEndpoints = @(Set-HubPrivateEndpoints -Hub $hub -VirtualNetwork $vnet -SubnetId $subnet.id -VnetSubscription $VirtualNetworkSubscriptionId `
            -EndpointResourceGroup $PrivateEndpointResourceGroupName -DnsSubscription $PrivateDnsZoneSubscriptionId -DnsResourceGroup $PrivateDnsZoneResourceGroupName -ResourceTags $resourceTags)
    foreach ($endpoint in $privateEndpoints) {
        Write-Ok "$($endpoint.Name) [$($endpoint.GroupId)] $($endpoint.Status)"
        foreach ($record in $endpoint.Records) { Write-Info "      $record" }
    }

    # --- 6. Hardening ------------------------------------------------------------------------------------------
    Write-Step 'Network hardening and Fabric storage access'
    if (-not $AllowDataFactoryPublicAccess) {
        Invoke-Arm -Method PATCH -Path "$($hub.DataFactoryId)?api-version=2018-06-01" -Body @{ properties = @{ publicNetworkAccess = 'Disabled' } } -RetryOnConflict | Out-Null
        Write-Ok 'Data Factory public network access disabled (self-hosted integration runtime traffic only through private link)'
    }
    else { Write-Info 'Data Factory public network access left enabled (-AllowDataFactoryPublicAccess).' }
    $storageAccess = Set-FabricStorageAccess -Hub $hub -WorkspaceId $workspaceId -KeepFirewallClosed:$KeepStorageFirewallClosed
    $storageAccessUtc = [DateTime]::UtcNow
    $fabricRuleId = $storageAccess.RuleId
    $storage = (Invoke-Arm -Path "$($hub.StorageId)?api-version=2023-05-01").Content
    $fabricRuleCount = @(Get-Value $storage 'properties.networkAcls.resourceAccessRules' @() | Where-Object { (Get-Value $_ 'resourceId' '') -ieq $fabricRuleId }).Count
    $firewallText = "default action $(Get-Value $storage 'properties.networkAcls.defaultAction'), bypass $(Get-Value $storage 'properties.networkAcls.bypass'), Fabric workspace rule $(if ($fabricRuleCount) { 'present' } else { 'MISSING' })"
    if ($KeepStorageFirewallClosed) { Write-Warn "Storage firewall kept closed (-KeepStorageFirewallClosed): $firewallText. Fabric eventhouses cannot load data through a storage firewall, so cost data will stay in storage." }
    else { Write-Ok "Storage firewall: $firewallText. All networks are allowed (Entra ID/RBAC still required) because Fabric eventhouse ingestion cannot pass a storage firewall." }
    foreach ($managed in @(Sync-ManagedPrivateEndpoints -Hub $hub)) {
        $note = if ($managed.FactoryStatus -ne $managed.Status) { " (Data Factory still shows '$($managed.FactoryStatus)'; the target resource is authoritative)" } else { '' }
        if ($managed.Status -eq 'Approved') { Write-Ok "Data Factory managed private endpoint to $($managed.Target): Approved$note" }
        else { Write-Warn "Data Factory managed private endpoint to $($managed.Target): $($managed.Status)$note" }
    }

    # --- 7. Fabric access ----------------------------------------------------------------------------------
    Write-Step 'Fabric access: Data Factory, dashboard users and hub initialization'
    $adminResults = @(Grant-FabricDatabaseAdmin -QueryUri $queryUri -Databases @('Ingestion', 'Hub') -PrincipalObjectId $factoryPrincipalId)
    Grant-FabricWorkspaceViewers -WorkspaceId $workspaceId -PrincipalIds $FabricViewers
    Write-Info 'Running the hub initialization pipeline again now that Data Factory can use the databases...'
    $initialization = Invoke-HubPipeline -FactoryId $hub.DataFactoryId -NameSuffix '_InitializeHub'
    if ($initialization.Status -eq 'Succeeded') { Write-Ok "Pipeline $($initialization.Pipeline) succeeded (run $($initialization.RunId))" }
    else { Write-Warn "Pipeline $($initialization.Pipeline) is $($initialization.Status) (run $($initialization.RunId)): $($initialization.Error)" }
    $restartedFolders = @()
    if (-not $KeepStorageFirewallClosed) {
        $restartedFolders = @(Restart-FailedHubIngestion -FactoryId $hub.DataFactoryId)
        if ($restartedFolders.Count -gt 0) { Write-Ok "Re-queued $($restartedFolders.Count) data load(s) that failed earlier (for example while the storage firewall was closed)" }
        else { Write-Info 'No failed data loads to re-run.' }
    }

    # --- 8. Cost Management exports ------------------------------------------------------------------------
    Write-Step 'Cost Management exports'
    $exportResults = @()
    if ($SkipExports) { Write-Info 'Skipped (-SkipExports).' }
    else {
        if (-not $ExportScopes -or $ExportScopes.Count -eq 0) { $ExportScopes = Get-DefaultExportScopes }
        Write-Info "Scopes: $($ExportScopes.Count) | FOCUS $FocusDatasetVersion | Parquet/Snappy | container msexports | backfill $BackfillMonths month(s)"
        $grantReader = [bool](Get-Value $templateValues 'enableRecommendations' $false)
        $exportResults = @(Set-AllCostExports -Hub $hub -Scopes $ExportScopes -GrantReader $grantReader)
    }
    $replayedExports = @()
    if (-not $KeepStorageFirewallClosed) {
        try {
            $exportIds = @($exportResults | ForEach-Object { $_.Exports } | Where-Object { $_ })
            $replayedExports = @(Sync-MissedExportRuns -Hub $hub -ExportIds $exportIds)
            if ($replayedExports.Count -gt 0) { Write-Ok "Processing $($replayedExports.Count) export run(s) that finished while the Data Factory triggers were stopped (template deployment)" }
        }
        catch { Write-Warn "Export runs missed by the Data Factory triggers could not be checked: $($_.Exception.Message)" }
    }
    $recommendationRun = $null
    if ([bool](Get-Value $templateValues 'enableRecommendations' $false)) {
        # The schedule runs the Resource Graph queries later; start them now so the optimization dashboard has data.
        # Role assignments take a moment to reach Azure Resource Graph. The queries run one after another (20-30 minutes),
        # and each result loads into Fabric as soon as its query completes, so the deployment does not wait for them.
        # Each run loads ~20 results one at a time; a re-run does not start another when one ran within the last day.
        try {
            $recommendationRun = Get-LatestHubPipelineRun -FactoryId $hub.DataFactoryId -NameSuffix 'queries_ExecuteETL' -Hours 20
            if ($recommendationRun -and $recommendationRun.Status -in 'Succeeded', 'InProgress', 'Queued') {
                Write-Ok "Recommendation queries already ran today (run $($recommendationRun.RunId), $($recommendationRun.Status), started $($recommendationRun.Start.ToString('HH:mm')) UTC); the daily schedule refreshes them"
            }
            else {
                Write-Info 'Starting the hub recommendation queries (Azure Advisor and Resource Graph) once the new Reader roles reach Resource Graph...'
                Start-Sleep -Seconds 60
                $recommendationRun = Invoke-HubPipeline -FactoryId $hub.DataFactoryId -NameSuffix 'queries_ExecuteETL' -Description 'recommendation queries' -NoWait
                if ($recommendationRun.RunId) { Write-Ok "Started the recommendation queries (Azure Advisor and Resource Graph, run $($recommendationRun.RunId)); they take 20-30 minutes and each result loads into Fabric as it completes" }
                else { Write-Warn "Recommendation queries: $($recommendationRun.Status) $($recommendationRun.Error) - the daily schedule runs them." }
            }
        }
        catch { Write-Warn "The recommendation queries could not be started: $($_.Exception.Message) - the daily schedule runs them." }
    }

    # --- 9. Dashboards ------------------------------------------------------------------------------------------
    Write-Step "Fabric real-time dashboards (FinOps toolkit $templateVersion and FinOps insights)"
    $dashboard = $null
    $dashboardTitle = "FinOps hub - $($templateValues['hubName'])"
    if ($SkipDashboard) { Write-Info 'FinOps toolkit dashboard skipped (-SkipDashboard).' }
    else {
        try {
            $dashboard = Import-FabricDashboard -WorkspaceId $workspaceId -QueryUri $queryUri -HubDatabaseId $hubDatabase.id -Title $dashboardTitle -Path $DashboardFile -Description "FinOps hub dashboard (FinOps toolkit $templateVersion)" -Repair
            Write-Info "FinOps toolkit dashboard: $($dashboard.Pages) pages, $($dashboard.Tiles) tiles | connected to the Hub database: $($dashboard.Connected)"
            if ($dashboard.Repairs.Count) { Write-Info "Repaired $($dashboard.Repairs.Count) toolkit queries that fail while the hub has no data, commitment discounts or hub cost tags (Currency filter, monthly pivot tables, cost forecast)." }
            Write-Info "URL: $($dashboard.Url)"
        }
        catch { Write-Warn "FinOps toolkit dashboard import failed: $($_.Exception.Message)" }
    }
    $insightsResults = [System.Collections.Generic.List[object]]::new()
    if ($SkipInsightsDashboards) { Write-Info 'FinOps insights dashboards skipped.' }
    else {
        foreach ($item in $insightsDashboards) {
            try {
                $imported = Import-FabricDashboard -WorkspaceId $workspaceId -QueryUri $queryUri -HubDatabaseId $hubDatabase.id -Title $item.Title -Path $item.Path `
                    -Description "FinOps insights dashboard ($script:UtilityName - $script:UtilityBuild) on the FinOps hub Hub database"
                $imported | Add-Member -NotePropertyName Path -NotePropertyValue $item.Path
                $insightsResults.Add($imported)
                Write-Info "  $($imported.Pages) pages, $($imported.Tiles) tiles, Hub connected: $($imported.Connected) | $($imported.Url)"
            }
            catch { Write-Warn "Dashboard '$($item.Title)' could not be imported: $($_.Exception.Message)" }
        }
        # Version 4 builds before the FinOps insights dashboards imported a single "Advanced insights" dashboard.
        foreach ($legacy in @(Get-FabricList "/workspaces/$workspaceId/kqlDashboards" | Where-Object { (Get-Value $_ 'displayName' '') -ieq "$dashboardTitle - Advanced insights" })) {
            try {
                Invoke-Fabric -Method DELETE -Path "/workspaces/$workspaceId/kqlDashboards/$($legacy.id)" | Out-Null
                Write-Info "Removed the earlier '$dashboardTitle - Advanced insights' dashboard (its pages are part of the FinOps insights dashboards)."
            }
            catch { Write-Warn "The earlier 'Advanced insights' dashboard could not be removed: $($_.Exception.Message)" }
        }
    }
    if (-not $NoBrowser) {
        foreach ($item in @(@(@($insightsResults) | Select-Object -First 1) + @($dashboard) | Where-Object { $_ })) { try { Start-Process $item.Url } catch { Write-Info 'Open the URL above in your browser.' } }
    }

    # --- 10. Workbooks and AI agent plugin --------------------------------------------------------------------
    Write-Step 'FinOps workbooks and AI agent plugin connection'
    $workbooks = $null
    if ($SkipWorkbooks) { Write-Info 'Skipped (-SkipWorkbooks).' }
    else {
        try {
            $workbooks = Set-HubWorkbooks -RegionName $hubLocation -ResourceTags $resourceTags
            Write-Ok "Workbooks 'FinOps - Optimization' and 'FinOps - Governance' deployed to $ResourceGroupName (they query Azure Resource Graph live, no data load needed)"
        }
        catch { Write-Warn "Workbooks deployment failed: $($_.Exception.Message)" }
    }
    $agentSettings = $null
    $agentEnvironment = '{0}.{1}' -f ([string]$templateValues['hubName']).ToLowerInvariant(), $hubLocation
    if ($SkipAgentSettings) { Write-Info 'Skipped (-SkipAgentSettings).' }
    else {
        try {
            $agentValues = [ordered]@{ 'cluster-uri' = $queryUri; tenant = $script:TenantId; subscription = $SubscriptionId; 'resource-group' = $ResourceGroupName }
            $agentSettings = Set-AgentPluginSettings -Folder $agentFolder -Name $agentEnvironment -Values $agentValues
            Write-Ok "AI agent plugin connection saved: $($agentSettings.Path) (environment '$agentEnvironment'$(if ($agentSettings.Default -eq $agentEnvironment) { ', default' }))"
            $clients = @(@('copilot', 'claude') | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue })
            Write-Info "Install the FinOps toolkit agent plugin$(if ($clients) { " ($($clients -join ' and ') found on this computer)" }): GitHub Copilot CLI 'copilot plugin install microsoft/finops-toolkit'; Claude Code '/plugin marketplace add microsoft/finops-toolkit' then '/plugin install microsoft-finops-toolkit@finops-toolkit'."
            Write-Info "Then start it in $agentFolder and run /ftk/hubs-connect, /ftk/hubs-health-check, /ftk/mom-report or /ftk/ytd-report. Users need Viewer access to the Fabric workspace (-FabricViewers). The file's notes tell the agents how a Fabric hub differs (no Resource Graph discovery, no format_number())."
        }
        catch { Write-Warn "The AI agent plugin connection could not be saved: $($_.Exception.Message)" }
    }

    # --- 11. Verification and health check -----------------------------------------------------------------------
    Write-Step 'Verification and hub health check'
    $checks = [System.Collections.Generic.List[object]]::new()
    $capacityNow = @(Get-FabricList '/capacities' | Where-Object { (Get-Value $_ 'id' '') -eq $capacityGuid }) | Select-Object -First 1
    $checks.Add([pscustomobject]@{ Check = 'Fabric capacity active'; Result = "$(Get-Value $capacityNow 'sku' '') $(Get-Value $capacityNow 'state' '')$(if ($FabricCapacityMode -eq 'Existing') { ' (existing, unchanged)' })"; Pass = ((Get-Value $capacityNow 'state' '') -eq 'Active') })
    $workspaceNow = Invoke-Fabric -Path "/workspaces/$workspaceId"
    $checks.Add([pscustomobject]@{ Check = 'Fabric workspace on the capacity'; Result = $FabricWorkspaceName; Pass = ((Get-Value $workspaceNow 'capacityId' '') -eq $capacityGuid) })
    $checks.Add([pscustomobject]@{ Check = 'Fabric workspace identity'; Result = $workspaceIdentity.ApplicationId; Pass = [bool]$workspaceIdentity.ServicePrincipalId })
    $schemaOk = @($setupResults | Where-Object { $_.Failed -eq 0 -and $_.Commands -gt 0 }).Count -eq 2
    $checks.Add([pscustomobject]@{ Check = 'Ingestion and Hub database schema'; Result = (($setupResults | ForEach-Object { "$($_.Database): $($_.Commands) commands" }) -join ', '); Pass = $schemaOk })
    $adminOk = @($adminResults | Where-Object Admin).Count -eq 2
    $checks.Add([pscustomobject]@{ Check = 'Data Factory admin of both databases'; Result = (($adminResults | ForEach-Object { "$($_.Database)=$($_.Admin)" }) -join ', '); Pass = $adminOk })
    $checks.Add([pscustomobject]@{ Check = 'Hub initialization pipeline'; Result = $initialization.Status; Pass = ($initialization.Status -eq 'Succeeded') })
    $storageNow = (Invoke-Arm -Path "$($hub.StorageId)?api-version=2023-05-01").Content
    $actionNow = [string](Get-Value $storageNow 'properties.networkAcls.defaultAction' '')
    $expectedAction = if ($KeepStorageFirewallClosed) { 'Deny' } else { 'Allow' }
    $checks.Add([pscustomobject]@{ Check = 'Storage firewall'; Result = "defaultAction=$actionNow (expected $expectedAction$(if (-not $KeepStorageFirewallClosed) { ' for Fabric ingestion' }))"; Pass = ($actionNow -eq $expectedAction) })
    $ruleNow = @(Get-Value $storageNow 'properties.networkAcls.resourceAccessRules' @() | Where-Object { (Get-Value $_ 'resourceId' '') -ieq $fabricRuleId }).Count -gt 0
    $checks.Add([pscustomobject]@{ Check = 'Fabric workspace resource instance rule'; Result = $(if ($ruleNow) { 'present' } else { 'missing' }); Pass = $ruleNow })
    # Firewall changes take up to about a minute to apply; loads that failed before that are re-run in step 7.
    # Loads still running at step 7 can fail afterwards (the template deployment closes the storage firewall on re-runs):
    # a second pass re-queues them, so no month of history goes missing.
    if (-not $KeepStorageFirewallClosed) {
        try {
            $lateRestarts = @(Restart-FailedHubIngestion -FactoryId $hub.DataFactoryId)
            if ($lateRestarts.Count -gt 0) {
                Write-Info "Re-queued $($lateRestarts.Count) more data load(s) that failed while the storage firewall was closed."
                $restartedFolders = @($restartedFolders) + $lateRestarts
            }
        }
        catch { Write-Warn "Failed data loads could not be checked: $($_.Exception.Message)" }
    }
    $ingestion = Get-FabricIngestionHealth -QueryUri $queryUri -SinceUtc $storageAccessUtc.AddMinutes(2)
    $ingestionText = if ($ingestion.StorageAccessFails -gt 0) { "$($ingestion.StorageAccessFails) storage access failure(s) since $($ingestion.Since)" }
    elseif ($KeepStorageFirewallClosed) { 'storage firewall kept closed (-KeepStorageFirewallClosed): data cannot reach Fabric' }
    elseif ($ingestion.CostRows -gt 0) { "$($ingestion.CostRows) cost rows in Hub.Costs(), no storage access failures" }
    else { 'no loads yet (exports are still running), no storage access failures' }
    $checks.Add([pscustomobject]@{ Check = 'Fabric data loads'; Result = $ingestionText; Pass = ($ingestion.StorageAccessFails -eq 0 -and -not $KeepStorageFirewallClosed) })
    $factory = (Invoke-Arm -Path "$($hub.DataFactoryId)?api-version=2018-06-01").Content
    $factoryAccess = Get-Value $factory 'properties.publicNetworkAccess' 'Enabled'
    $checks.Add([pscustomobject]@{ Check = 'Data Factory public access'; Result = $factoryAccess; Pass = ($AllowDataFactoryPublicAccess -or $factoryAccess -eq 'Disabled') })
    $approved = @($privateEndpoints | Where-Object Status -eq 'Approved').Count
    $checks.Add([pscustomobject]@{ Check = 'Private endpoints approved'; Result = "$approved of $($privateEndpoints.Count)"; Pass = ($approved -eq $privateEndpoints.Count) })
    if (-not $SkipPrivateDnsZones) {
        $dnsIssueCount = @($privateEndpoints | ForEach-Object { $_.DnsIssues }).Count
        $checks.Add([pscustomobject]@{ Check = 'Private DNS records point to endpoints'; Result = $(if ($dnsIssueCount) { "$dnsIssueCount issue(s)" } else { 'all records OK' }); Pass = ($dnsIssueCount -eq 0) })
    }
    $managedEndpoints = @(Sync-ManagedPrivateEndpoints -Hub $hub)
    $managedApproved = @($managedEndpoints | Where-Object Status -eq 'Approved').Count
    $checks.Add([pscustomobject]@{ Check = 'Data Factory managed private endpoints'; Result = "$managedApproved of $($managedEndpoints.Count) approved ($(($managedEndpoints | ForEach-Object { $_.Target }) -join ', '))"; Pass = ($managedEndpoints.Count -gt 0 -and $managedApproved -eq $managedEndpoints.Count) })
    $triggers = @(Get-ArmList "$($hub.DataFactoryId)/triggers?api-version=2018-06-01")
    $started = @($triggers | Where-Object { (Get-Value $_ 'properties.runtimeState') -eq 'Started' }).Count
    $checks.Add([pscustomobject]@{ Check = 'Data Factory triggers started'; Result = "$started of $($triggers.Count)"; Pass = ($started -gt 0) })
    if (-not $SkipExports) {
        $okScopes = @($exportResults | Where-Object { -not $_.Error }).Count
        $checks.Add([pscustomobject]@{ Check = 'Export scopes configured'; Result = "$okScopes of $($exportResults.Count)"; Pass = ($okScopes -eq $exportResults.Count -and $okScopes -gt 0) })
    }
    if (-not $SkipDashboard) {
        $repairText = if ($dashboard -and $dashboard.Repairs.Count) { ", $($dashboard.Repairs.Count) queries repaired" } else { '' }
        $checks.Add([pscustomobject]@{ Check = 'FinOps toolkit dashboard imported'; Result = $(if ($dashboard) { "$($dashboard.Pages) pages, $($dashboard.Tiles) tiles, Hub connected: $($dashboard.Connected)$repairText" } else { 'failed' }); Pass = ([bool]$dashboard -and $dashboard.Connected -and $dashboard.Tiles -gt 0) })
    }
    if (-not $SkipInsightsDashboards) {
        $connectedInsights = @($insightsResults | Where-Object { $_.Connected -and $_.Tiles -gt 0 })
        $insightsText = "$($connectedInsights.Count) of $($insightsDashboards.Count) imported ($((@($insightsResults | ForEach-Object { $_.Pages }) | Measure-Object -Sum).Sum) pages, $((@($insightsResults | ForEach-Object { $_.Tiles }) | Measure-Object -Sum).Sum) tiles), Hub connected"
        $checks.Add([pscustomobject]@{ Check = 'FinOps insights dashboards'; Result = $insightsText; Pass = ($insightsDashboards.Count -gt 0 -and $connectedInsights.Count -eq $insightsDashboards.Count) })
    }
    # Every dashboard query is run the way the dashboard runs it when it opens; a failing query shows "An error occurred".
    $dashboardQueries = @()
    $queryTargets = @(@([pscustomobject]@{ Label = 'toolkit'; Dashboard = $dashboard; Path = $DashboardFile; Repair = $true }) +
        @($insightsResults | ForEach-Object { [pscustomobject]@{ Label = $_.Title; Dashboard = $_; Path = $_.Path; Repair = $false } }))
    foreach ($item in $queryTargets) {
        if (-not $item.Dashboard) { continue }
        try {
            $test = Test-FabricDashboardQueries -Path $item.Path -QueryUri $queryUri -Repair:$item.Repair
            $dashboardQueries += [pscustomobject]@{ Dashboard = $item.Label; Title = $item.Dashboard.Title; Queries = $test.Queries; Passed = $test.Passed; WithRows = $test.WithRows; Failed = $test.Failed; Empty = @($test.Empty | ForEach-Object { $_.Name }); Seconds = $test.Seconds }
        }
        catch { Write-Warn "The queries of '$($item.Label)' could not be checked: $($_.Exception.Message)" }
    }
    if ($dashboardQueries.Count) {
        $failedQueries = @($dashboardQueries | ForEach-Object { $_.Failed })
        $totalQueries = ($dashboardQueries | Measure-Object -Property Queries -Sum).Sum
        $passedQueries = ($dashboardQueries | Measure-Object -Property Passed -Sum).Sum
        $queryText = "$passedQueries of $totalQueries queries in $($dashboardQueries.Count) dashboards run without errors, $(($dashboardQueries | Measure-Object -Property WithRows -Sum).Sum) return data"
        if ($ingestion.CostRows -eq 0) { $queryText += ' (no cost data yet: tiles show "No results" until the first load)' }
        $checks.Add([pscustomobject]@{ Check = 'Dashboard queries'; Result = $queryText; Pass = ($failedQueries.Count -eq 0) })
    }
    if ([bool](Get-Value $templateValues 'enableRecommendations' $false)) {
        $recommendationRows = 0
        try { $recommendationRows = [long](@(Invoke-KustoCommand -ClusterUri $queryUri -Database 'Hub' -Command 'Recommendations() | count' -Query -MaxAttempts 2) | Select-Object -First 1 | ForEach-Object { Get-Value $_ 'Count' 0 }) }
        catch { Write-Verbose "Recommendations could not be counted: $($_.Exception.Message)" }
        $runStatus = 'not started'
        if ($recommendationRun -and $recommendationRun.RunId) {
            $runStatus = [string]$recommendationRun.Status
            try { $runStatus = [string](Get-Value (Invoke-Arm -Path "$($hub.DataFactoryId)/pipelineruns/$($recommendationRun.RunId)?api-version=2018-06-01").Content 'status' $runStatus) }
            catch { Write-Verbose "The recommendation run could not be read: $($_.Exception.Message)" }
            $recommendationRun.Status = $runStatus
        }
        $running = $runStatus -in 'Queued', 'InProgress'
        $recommendationText = if ($recommendationRows -gt 0) { "$recommendationRows recommendation rows in Hub.Recommendations() (Azure Advisor and Resource Graph queries, daily)" } else { "no rows yet; query run $runStatus" }
        if ($running) { $recommendationText += ' (queries still running; results keep loading for up to 30 minutes)' }
        $checks.Add([pscustomobject]@{ Check = 'Recommendations'; Result = $recommendationText; Pass = ($recommendationRows -gt 0 -or $running -or $runStatus -eq 'Succeeded') })
    }
    # FinOps toolkit 15: network mode, Azure Policy, hub version, retention, data freshness, workbooks and AI agent connection.
    $networkNow = Get-HubNetworkState -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName
    $openSubnets = @($networkNow.Subnets | Where-Object { $_.DefaultOutboundAccess -ne $false })
    $natSubnets = @($networkNow.Subnets | Where-Object NatGateway | ForEach-Object Name)
    $networkOk = if ($NetworkMode -eq 'Private') { $networkNow.Mode -eq 'Private' -and $networkNow.Subnets.Count -gt 0 -and $openSubnets.Count -eq 0 } else { $networkNow.Mode -eq 'VNet' -and $networkNow.NatGateways.Count -eq 0 }
    $networkText = if ($NetworkMode -eq 'Private') { "NAT Gateway on $(if ($natSubnets) { $natSubnets -join ', ' } else { 'no subnet' }); $($networkNow.Subnets.Count - $openSubnets.Count) of $($networkNow.Subnets.Count) subnets without default outbound access" }
    else { "default outbound access on $($openSubnets.Count) of $($networkNow.Subnets.Count) subnets, $($networkNow.NatGateways.Count) NAT Gateway(s)" }
    $checks.Add([pscustomobject]@{ Check = "Hub network mode ($NetworkMode)"; Result = $networkText; Pass = [bool]$networkOk })
    $policyViolations = @()
    if ($networkPolicy.Checked -and @($networkPolicy.Keys).Count -gt 0) {
        $policyViolations = @(Test-HubNetworkPolicy -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -Policy $networkPolicy)
        $policyNames = @(@($networkPolicy.Deny) + @($networkPolicy.Audit) | ForEach-Object Name) -join '; '
        $checks.Add([pscustomobject]@{ Check = 'Azure Policy (private subnets)'; Result = $(if ($policyViolations.Count) { "non-compliant: $(@($policyViolations | ForEach-Object Name) -join '; ')" } else { "compliant: $policyNames" }); Pass = ($policyViolations.Count -eq 0) })
    }
    $hubSettingsAfter = Get-HubSettings -QueryUri $queryUri
    $hubVersion = if ($hubSettingsAfter) { [string]$hubSettingsAfter.Version } else { '' }
    $checks.Add([pscustomobject]@{ Check = 'Hub version in the database'; Result = $(if ($hubVersion) { "$hubVersion (HubSettings) | template $templateVersion$(if ($existingHub -and $existingHub.Version -and $existingHub.Version -ne $hubVersion) { " | upgraded from $($existingHub.Version)" })" } else { 'not reported yet (the initialization pipeline has not loaded the settings)' }); Pass = [bool]($hubVersion -and (ConvertTo-ToolkitVersion $hubVersion) -eq (ConvertTo-ToolkitVersion $templateVersion)) })
    $latestRelease = Get-LatestToolkitRelease
    $latestText = if (-not $latestRelease) { 'could not be checked (api.github.com not reachable)' }
    elseif ($latestRelease.Version -gt (ConvertTo-ToolkitVersion $templateVersion)) { "FinOps toolkit $($latestRelease.Tag) is available ($($latestRelease.Url)); this hub runs $templateVersion" }
    else { "up to date (latest release $($latestRelease.Tag))" }
    $checks.Add([pscustomobject]@{ Check = 'Latest FinOps toolkit release'; Result = $latestText; Pass = $true })
    $retentionExpected = Get-RetentionPlan -TemplateValues $templateValues -Settings $hubSettingsBefore
    $tableRetentionNow = Get-FabricRawRetention -QueryUri $queryUri
    $retentionActual = if ($hubSettingsAfter) { @($hubSettingsAfter.RawDays, $hubSettingsAfter.FinalMonths, $hubSettingsAfter.IngestionMonths, $hubSettingsAfter.MsexportsDays) -join '/' } else { '' }
    $retentionWanted = @($rawRetentionInDays, $retentionExpected.Final.Value, $retentionExpected.Ingestion.Value, $retentionExpected.Msexports.Value) -join '/'
    $retentionOk = $retentionActual -eq $retentionWanted -and $tableRetentionNow -eq $rawRetentionInDays
    $checks.Add([pscustomobject]@{ Check = 'Data retention (raw/final/ingestion/msexports)'; Result = "$(if ($retentionActual) { $retentionActual } else { 'not reported' }) (expected $retentionWanted; raw tables $tableRetentionNow day(s))"; Pass = [bool]$retentionOk })
    $freshness = Get-HubDataFreshness -QueryUri $queryUri
    $freshText = if (-not $freshness) { 'could not be read' } elseif ($freshness.Rows -eq 0) { 'no cost data yet (exports and loads are still running)' } else { "$($freshness.Rows) cost rows over $($freshness.Months) month(s), latest charge $($freshness.LastCharge)" }
    $fresh = (-not $freshness) -or $freshness.Rows -eq 0 -or ([DateTime]::Parse($freshness.LastCharge, [Globalization.CultureInfo]::InvariantCulture) -ge [DateTime]::UtcNow.Date.AddDays(-3))
    if (-not $fresh) {
        # The first history load brings the months in any order: an old latest charge is expected while loads still run.
        $loadsRunning = Get-HubLoadsInProgress -FactoryId $hub.DataFactoryId
        $recentLoad = $freshness.LastLoad -and $freshness.LastLoad -ge [DateTime]::UtcNow.AddHours(-2)
        if ($loadsRunning -gt 0 -or $recentLoad) {
            $fresh = $true
            $freshText += "; history still loading ($(if ($loadsRunning) { "$loadsRunning data load(s) running, " })last load $($freshness.LastLoad.ToString('HH:mm')) UTC) - recent days follow as the exports finish"
        }
    }
    $checks.Add([pscustomobject]@{ Check = 'Data freshness'; Result = $freshText; Pass = [bool]$fresh })
    if ($script:PortalRecord.Action -in 'Reused', 'TakenOver') {
        $checks.Add([pscustomobject]@{ Check = 'Data Factory Studio DNS record'; Result = "$(if ($script:PortalRecord.Action -eq 'TakenOver') { 'stale record taken over' } else { 'existing record reused' }): $($script:PortalRecord.Reason)"; Pass = $true })
    }
    if (-not $SkipWorkbooks) { $checks.Add([pscustomobject]@{ Check = 'FinOps workbooks'; Result = $(if ($workbooks) { 'Optimization and Governance deployed' } else { 'failed' }); Pass = [bool]$workbooks }) }
    if (-not $SkipAgentSettings) { $checks.Add([pscustomobject]@{ Check = 'AI agent plugin connection'; Result = $(if ($agentSettings) { "environment '$agentEnvironment' in $($agentSettings.Path)" } else { 'not saved' }); Pass = [bool]$agentSettings }) }
    foreach ($check in $checks) {
        if ($check.Pass) { Write-Ok ("{0,-46} {1}" -f $check.Check, $check.Result) } else { Write-Warn ("{0,-46} {1}" -f $check.Check, $check.Result) }
    }
    if ($ingestion.StorageAccessFails -gt 0) {
        Write-Warn "The Fabric eventhouse could not read storage account $($hub.StorageName) ($($ingestion.StorageAccessFails) Download_Forbidden failure(s) since $($ingestion.Since)). Check that no policy closes the storage firewall again, then re-run the script to re-queue the failed loads."
    }
    if ($ingestion.OtherFailures.Count -gt 0) { Write-Warn "Other Fabric ingestion failures since $($ingestion.Since): $($ingestion.OtherFailures -join ', ')" }
    foreach ($test in $dashboardQueries) {
        foreach ($failure in $test.Failed) { Write-Warn "Dashboard query failed ($($test.Dashboard)) - $($failure.Name): $($failure.Error)" }
    }

    $summary = [ordered]@{
        utility          = "$script:UtilityName - $script:UtilityBuild"
        disclaimerAccepted = $true
        completedUtc     = [DateTime]::UtcNow.ToString('o')
        durationMinutes  = [Math]::Round(((Get-Date) - $overallStart).TotalMinutes, 1)
        hubDeployment    = $hubDeployment.Name
        subscriptionId   = $SubscriptionId
        resourceGroup    = $ResourceGroupName
        region           = $hubLocation
        hub              = $hub
        fabric           = [ordered]@{
            capacityMode       = $FabricCapacityMode
            capacityId         = $capacityArmId
            capacitySku        = $FabricCapacitySku
            capacityUnits      = $capacityUnits
            region             = $fabricLocation
            fabricCapacityGuid = $capacityGuid
            workspaceId        = $workspaceId
            workspaceName      = $FabricWorkspaceName
            workspaceUrl       = "https://app.fabric.microsoft.com/groups/$workspaceId`?experience=fabric-developer"
            workspaceIdentity  = $workspaceIdentity
            eventhouseId       = [string]$eventhouse.id
            queryUri           = $queryUri
            ingestionDatabase  = [string]$ingestionDatabase.id
            hubDatabase        = [string]$hubDatabase.id
            setupScripts       = $setupResults
            databaseAdmins     = $adminResults
            initialization     = $initialization
            storageFirewall    = $storageAccess
            restartedLoads     = $restartedFolders
            replayedExports    = $replayedExports
            ingestion          = $ingestion
        }
        privateEndpoints = $privateEndpoints
        exports          = $exportResults
        recommendations  = [ordered]@{ enabled = [bool](Get-Value $templateValues 'enableRecommendations' $false); run = $recommendationRun }
        dashboard        = $dashboard
        insightsDashboards = @($insightsResults | ForEach-Object { [ordered]@{ title = $_.Title; id = $_.Id; pages = $_.Pages; tiles = $_.Tiles; url = $_.Url } })
        dashboardQueries = $dashboardQueries
        toolkit          = [ordered]@{
            version         = $templateVersion
            change          = $hubChange
            previousVersion = $(if ($existingHub) { $existingHub.Version } else { '' })
            files           = $toolkitFiles
            latestRelease   = $latestRelease
            validation      = $validation
        }
        network          = [ordered]@{
            mode               = $NetworkMode
            source             = $networkModeSource
            policy             = $networkPolicy
            policyViolations   = $policyViolations
            hubNetwork         = $networkNow
            removedNatGateways = $removedNatGateways
            portalRecord       = $script:PortalRecord
        }
        retention        = [ordered]@{
            rawRetentionInDays = $rawRetentionInDays
            expected           = $retentionWanted
            hubSettings        = $hubSettingsAfter
        }
        health           = [ordered]@{ hubVersion = $hubVersion; freshness = $freshness }
        workbooks        = $workbooks
        agentPlugin      = $agentSettings
        checks           = $checks
        warnings         = $script:Warnings
    }
    $summaryPath = Join-Path $logDirectory "deployment-summary-v4-fabric-$runStamp.json"
    $summary | ConvertTo-Json -Depth 10 | Set-Content -Path $summaryPath -Encoding utf8

    $links = [ordered]@{}
    foreach ($item in $insightsResults) { $links[$item.Title] = $item.Url }
    if ($dashboard) { $links['FinOps toolkit dashboard'] = $dashboard.Url }
    $links['Fabric workspace'] = "https://app.fabric.microsoft.com/groups/$workspaceId`?experience=fabric-developer"
    $links['Eventhouse (KQL)'] = "$queryUri (databases Ingestion and Hub)"
    $links['Storage (Power BI)'] = $hub.StorageUrlPowerBI
    if ($workbooks -and $workbooks.OptimizationUrl) { $links['Workbook: optimize'] = $workbooks.OptimizationUrl }
    if ($workbooks -and $workbooks.GovernanceUrl) { $links['Workbook: governance'] = $workbooks.GovernanceUrl }
    if ($agentSettings) { $links['AI agent settings'] = $agentSettings.Path }
    $links['Summary'] = $summaryPath
    $exportedScopes = @($exportResults | Where-Object { -not $_.Error } | ForEach-Object { $_.Scope })
    $scopeLabel = if (@($exportedScopes | Where-Object { $_ -notmatch '^/subscriptions/' }).Count) { 'export scope(s)' } else { 'subscription(s)' }
    $notes = @(if ($FabricCapacityMode -eq 'Existing') {
            "Fabric capacity $FabricCapacityName ($FabricCapacitySku) is an existing capacity: the hub uses part of its capacity units and adds no capacity cost."
            '  Keep it active: no data is loaded while it is paused. The removal script never deletes it.'
        }
        else {
            "Fabric capacity $FabricCapacityName ($FabricCapacitySku) is billed while active: $(Format-FabricCost -Price $fabricPrice -Units $capacityUnits)."
            "  Pause:  az rest --method post --url `"https://management.azure.com$capacityArmId/suspend?api-version=$script:FabricArmApiVersion`""
            "  Resume: az rest --method post --url `"https://management.azure.com$capacityArmId/resume?api-version=$script:FabricArmApiVersion`" (or re-run this script)"
        })
    if ($previousWorkspaceName) { $notes += "The workspace '$previousWorkspaceName' is no longer used by the hub; delete it in Fabric when it is no longer needed." }
    if ($previousCapacityId) {
        $notes += "Fabric capacity $($previousCapacityId.Split('/')[-1]), created earlier by this utility, no longer hosts the hub workspace and is still billed while active."
        $notes += "  Delete it if nothing else uses it: az resource delete --ids $previousCapacityId"
    }
    if ($NetworkMode -eq 'Private') { $notes += "Private network mode: the NAT Gateway and its public IP are billed while they exist: $(Format-NatGatewayCost $natPrice)." }
    $notes += "Remove everything this script created: ./Remove-FinOpsHub-V4-Fabric.ps1 -SubscriptionId $SubscriptionId -ResourceGroupName $ResourceGroupName$(if ($FabricWorkspaceName -ne $defaultWorkspaceName) { " -FabricWorkspaceName '$FabricWorkspaceName'" })"
    Write-CompletionSummary -Checks $checks -Duration ((Get-Date) - $overallStart) -Links $links -ExportScopes $exportedScopes.Count -Months ($BackfillMonths + 1) -ScopeLabel $scopeLabel -Notes $notes
}
catch {
    Write-Host ''
    Write-Host "DEPLOYMENT FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Re-run the script after fixing the issue; all steps are idempotent." -ForegroundColor Red
    throw
}
finally {
    Stop-Transcript | Out-Null
}
#endregion
