<p align="center">
  <img src="docs/images/hero-banner.jpg" alt="Azure FinOps Tool Deployment: Control, Optimize, Maximize" width="100%">
</p>

<div align="center">

<img src="docs/images/logo.png" alt="Azure FinOps Workspace" width="88">

# Azure FinOps Automation Deployment Utility

**Build 2: a private FinOps workspace on Microsoft Fabric, deployed end to end with one command**

![Build 2](https://img.shields.io/badge/Build-2-16C60C)
![PowerShell 7.2+](https://img.shields.io/badge/PowerShell-7.2%2B-5391FE)
![Azure CLI 2.60+](https://img.shields.io/badge/Azure%20CLI-2.60%2B-0078D4)
![FinOps toolkit 15](https://img.shields.io/badge/FinOps%20toolkit-15.0-053d32)
![Microsoft Fabric](https://img.shields.io/badge/Microsoft%20Fabric-Real--Time%20Intelligence-0e6e57)
![License MIT](https://img.shields.io/badge/license-MIT-c99a2e)

</div>

Every organization on Azure needs a clear, trusted view of what it spends and why. Building that view privately takes network, security, data and FinOps expertise at the same time: cost exports, storage, pipelines, private endpoints and DNS, Microsoft Fabric, dashboards, and the permissions that tie them together. This utility does all of it for you. One PowerShell command deploys, connects, secures and verifies the complete solution inside your existing landing zone, and hands you nine live FinOps dashboards in Microsoft Fabric.

![Start banner of the Azure FinOps Deployment Utility, Build 2](docs/images/console-banner.png)

## Quick start: three steps

```powershell
# Step 1: get the code
git clone https://github.com/zhshah/Azure-FinOps-Automation-Deployment-Utility.git
cd Azure-FinOps-Automation-Deployment-Utility

# Step 2: set your parameters (replace every value with your own)
$p = @{
    SubscriptionId                  = '00000000-0000-0000-0000-000000000000'
    ResourceGroupName               = 'rg-finops-hub'
    Location                        = 'qatarcentral'   # hub: storage, Data Factory, private endpoints
    FabricCapacityLocation          = 'uaenorth'       # Fabric capacity: Qatar Central offers only Power BI
    FabricCapacitySku               = 'F32'
    NetworkMode                     = 'Private'
    VirtualNetworkSubscriptionId    = '00000000-0000-0000-0000-000000000000'
    VirtualNetworkResourceGroupName = 'rg-network'
    VirtualNetworkName              = 'vnet-hub'
    PrivateEndpointSubnetName       = 'snet-private-endpoints'
    PrivateDnsZoneSubscriptionId    = '00000000-0000-0000-0000-000000000000'
    PrivateDnsZoneResourceGroupName = 'rg-private-dns'
    Tags                            = @{ Workload = 'FinOps' }
}

# Step 3: run one command
./Deploy-FinOpsHub-V4-Fabric.ps1 @p
```

The utility shows its disclaimer and asks you to confirm, installs what is missing on your computer, signs you in, checks permissions, quota and Azure Policy, and then deploys everything with no further input. About 40 minutes later it prints the links to your dashboards and the result of 27 health checks.

- **Prefer to be guided?** Run `./Deploy-FinOpsHub-V4-Fabric.ps1` without parameters. It lists your subscriptions, networks, subnets, regions and DNS zones and asks each question.
- **Windows PowerShell says that running scripts is disabled?** Run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` first. It applies to this window only.
- Read [Before you start](#before-you-start) first: it takes five minutes and avoids most problems.

## What's new in Build 2

| Area | What Build 2 adds |
|---|---|
| Dashboards | **Eight new custom FinOps insights dashboards** (33 pages, 197 tiles) next to the FinOps hub dashboard, one for each area of the FinOps Framework: executive overview, cost explorer, allocation and chargeback, anomalies, forecasts and budgets, optimization and savings, services deep dive, AI cost and usage, and governance and data quality |
| Filters and drill-down | Every insights page filters by time range, currency, subscription, resource group, region, service category, service and tag. Click any chart element to filter the dashboard, and drill through from a resource to its details. |
| Savings | Azure Advisor and Azure Resource Graph recommendations are on by default: reservations and savings plans, right-sizing, unused resources, weekend spend, Azure Hybrid Benefit and carbon savings, refreshed every day |
| AI cost | Spend by AI model, input, output and cached tokens, and cost per million tokens |
| Network modes | **Private** (private endpoints plus a NAT Gateway, for subscriptions where Azure Policy requires private subnets) or **VNet** (private endpoints with default outbound access). The pre-flight step asks Azure Policy which mode is allowed. |
| Regions | The Fabric capacity can have its own region (`FabricCapacityLocation`), for example UAE North while the hub stays in Qatar Central, or a region where you have Fabric quota. Regions that offer only Power BI are refused before anything is created, and the nearest regions that work are suggested. |
| Existing Fabric capacity | Use a Fabric capacity you already have instead of a new one (`FabricCapacityMode = 'Existing'`), in any subscription: no new capacity cost, the workspace is created in that capacity's region, and the capacity's size, administrators and tags are not changed. The removal script never deletes it. |
| Safer deployment | The hub template is validated by Azure Resource Manager, including Azure Policy, before anything is created. The run ends with 27 health checks that include every query of every dashboard. |
| Zero-touch workstation | A disclaimer with a Yes/No confirmation, then the utility checks the computer and installs what is missing: PowerShell 7 (it can start from Windows PowerShell 5.1) and the Azure CLI. `-CheckPrerequisites` checks a computer without deploying. |
| Hub release 15 | The FinOps hub release 15: faster queries, no duplicate cost rows, savings and effective savings rate without commitment purchases, and corrected commitment discount eligibility |
| Operations | FinOps workbooks (Optimization and Governance), a ready-made connection for FinOps AI agents, data retention kept on every re-run, in-place upgrade of version 3 hubs, and a removal script |

## Contents

- [What this solution is](#what-this-solution-is)
- [Why it exists](#why-it-exists)
- [What end users get](#what-end-users-get)
- [Architecture](#architecture)
- [How the deployment works](#how-the-deployment-works)
- [Before you start](#before-you-start)
- [Step-by-step deployment](#step-by-step-deployment)
- [Unattended deployment](#unattended-deployment)
- [Upgrade a version 3 deployment](#upgrade-a-version-3-deployment)
- [Give people access to the dashboards](#give-people-access-to-the-dashboards)
- [After deployment](#after-deployment)
- [Security and networking](#security-and-networking)
- [Cost](#cost)
- [Parameters](#parameters)
- [Troubleshooting](#troubleshooting)
- [Remove the solution](#remove-the-solution)
- [Tests](#tests)
- [Repository contents](#repository-contents)
- [Credits, support, disclaimer and license](#credits-support-disclaimer-and-license)

## What this solution is

The **Azure FinOps Deployment Utility** is a fully automated, end-to-end deployment of a private [FinOps hub](https://learn.microsoft.com/cloud-computing/finops/toolkit/hubs/finops-hubs-overview) with **Microsoft Fabric Real-Time Intelligence** as its data store. One script, `Deploy-FinOpsHub-V4-Fabric.ps1`, builds and connects every layer:

| Layer | What is deployed |
|---|---|
| Data collection | Daily and monthly Cost Management exports in the FOCUS format for every subscription, with 12 months of history backfilled |
| Data pipeline | The FinOps hub (release 15): Data Lake storage, Data Factory with a managed private runtime, and event triggers |
| Analytics | A Microsoft Fabric capacity (F2 to F2048), a workspace, an eventhouse and the **Ingestion** and **Hub** KQL databases |
| Insights | Nine Fabric real-time dashboards connected to the Hub database: the FinOps hub dashboard and eight FinOps insights dashboards |
| Recommendations | Azure Advisor and Azure Resource Graph savings recommendations, loaded every day |
| Private networking | Private endpoints in **your** virtual network for storage, Data Factory, Data Factory Studio and Key Vault (when the hub has one), your private DNS zones reused, linked or created, and the Private or VNet network mode |
| Operations | FinOps workbooks, an AI agent connection file, a JSON summary of every run, and a removal script |
| Access | Microsoft Entra ID sign-in and role-based access for people and services, with no anonymous access |

It automates every step of the official [FinOps hub deployment guide](https://learn.microsoft.com/cloud-computing/finops/toolkit/hubs/deploy), including the "Set up Microsoft Fabric" and "Configure Fabric access" sections, and then checks the result with up to 28 health checks. A typical run takes about 40 minutes, and nothing needs to be done by hand afterwards.

**Scope:** Azure public cloud, and the subscriptions in the tenant you sign in to (by default, every enabled subscription you can see). Azure Data Explorer is not deployed, because Fabric is the data store.

## Why it exists

Deploying a FinOps solution by hand needs expertise across many domains at the same time: networking and private DNS, identity and role-based access, storage, Data Factory, Cost Management and Microsoft Fabric. Every step is configured manually, so mistakes creep in, integrations fail, and stitching all the pieces together into a working solution takes weeks. This utility turns all of that into one consistent, repeatable deployment that finishes in minutes.

Some of the problems it solves for you:

| Where manual deployments get stuck | What the utility does |
|---|---|
| Private DNS zones live in a central connectivity subscription, or DNS is managed by policy | Reuses zones already linked to your virtual network in any subscription, links or creates missing zones where you choose, or prints the records for your DNS team |
| Azure Policy ("Subnets should be private") denies subnets with default outbound access | Detects the policy before deploying and uses the Private network mode, with a NAT Gateway for the hub's outbound access |
| A template or policy error appears halfway through the deployment | Validates the hub template with Azure Resource Manager, including Azure Policy, before anything is created |
| Fabric eventhouses cannot load data through a storage firewall ([FinOps toolkit issue #2061](https://github.com/microsoft/finops-toolkit/issues/2061)) | Configures storage access for Fabric ingestion, then re-runs any data loads that failed |
| Data Factory cannot write to the new KQL databases until it is a database admin | Makes the Data Factory identity admin of the Ingestion and Hub databases, then re-runs the hub initialization |
| Exports must be created and backfilled for every subscription | Creates daily and monthly FOCUS exports in each subscription and backfills the history month by month |
| Dashboards show "An error occurred" while the hub has no data yet | Repairs those queries during the import, then runs every query of every dashboard to prove that each tile works |
| Data Factory keeps showing managed private endpoints as "Pending" | Reads the real state from the target resource and approves pending connections |
| Throttling, DNS hiccups and brand-new eventhouses cause transient errors | Retries automatically; every step is idempotent, so a re-run continues where it stopped |

## What end users get

**Nine live dashboards in Microsoft Fabric**, all connected to the same Hub database:

| Dashboard | What it shows |
|---|---|
| FinOps 1 - Executive overview | Spend, month to date, forecast, run rate and potential savings at a glance; a 30-day forecast, a cost map by region, trends and a FinOps KPI scorecard |
| FinOps 2 - Cost explorer | Cost grouped by any dimension, resource search and resource details (drill through), meters, usage and unit prices |
| FinOps 3 - Allocation & chargeback | Showback by tag value, an invoice view (billed and effective cost, billing periods, charge types, billing hierarchy) and tag compliance with a Required tags filter |
| FinOps 4 - Anomalies, forecasts & budgets | Anomaly detection by subscription, service and resource (sensitivity filter), forecasts (horizon filter) and budget tracking (Monthly budget filter) |
| FinOps 5 - Optimization & savings | Azure Advisor and Resource Graph recommendations: reservations and savings plans (term and lookback filters), right-sizing, unused resources, weekend spend, Azure Hybrid Benefit and carbon savings |
| FinOps 6 - Services deep dive | One page per service family (compute, storage, networking, databases, analytics, web, management and security) with meters, usage and unit prices |
| FinOps 7 - AI cost & usage | AI spend and forecast, models, input, output and cached tokens, and cost per million tokens |
| FinOps 8 - Governance & data quality | Data freshness, column completeness, allowed regions, resource types, new and stopped resources, and the hub's datasets and settings |
| FinOps hub dashboard | The FinOps hub's own dashboard: summary, anomaly management, data ingestion, rate optimization, licensing and SaaS, budgeting, and invoicing and chargeback |

Every insights dashboard has the filters **Time range, Currency, Subscription, Resource group, Region, Service category, Service, Tag** and **Tag value**. Click a chart element to filter the dashboard by it; in **Cost explorer > Resources**, select a row and choose **Drill through**.

![Executive overview dashboard in Microsoft Fabric with real cost data](docs/images/fabric-dashboard.jpg)

Also included:

- **Cost data that stays current on its own.** New costs arrive every day, and each closed month is finalized automatically.
- **One trusted dataset for every subscription**, aligned with the FinOps Open Cost and Usage Specification (FOCUS). Query it with KQL (for example `Costs()` in the Hub database), connect Power BI to it, or use it from your own tools.
- **Copilot in Fabric:** ask questions about your Azure costs in plain English. Copilot writes the query and builds the report, or adds a new dashboard tile. See [Copilot in Fabric](#copilot-in-fabric).
- **FinOps workbooks** (Optimization and Governance) in the hub resource group, and a connection file for FinOps AI agents in GitHub Copilot CLI and Claude Code. See [AI agents](#ai-agents).
- **Secure access.** People sign in with Microsoft Entra ID and see the data through Fabric workspace roles.

For the platform team:

- One command, guided or unattended, with pre-flight checks and template validation before anything is created.
- Safe to re-run at any time: to repair, to update, to change the Fabric SKU or the network mode, or to add new subscriptions.
- A full transcript and a JSON deployment summary of every run in `./logs`.

## Architecture

```mermaid
flowchart LR
    subgraph SUBS["Your Azure subscriptions"]
        CM["Cost Management<br/>daily and monthly<br/>FOCUS exports"]
        ARG["Azure Advisor and<br/>Resource Graph"]
    end

    subgraph HUB["FinOps hub resource group"]
        ST[("Storage account<br/>Data Lake Gen2")]
        ADF["Data Factory<br/>managed private runtime"]
        NAT["NAT Gateway<br/>(Private mode)"]
        CAP["Fabric capacity"]
        WB["FinOps workbooks"]
    end

    subgraph NET["Your landing zone"]
        PE["Private endpoints<br/>blob, dfs, Data Factory,<br/>Data Factory Studio, Key Vault"]
        DNS["Your private DNS zones"]
    end

    subgraph FAB["Microsoft Fabric workspace"]
        EH[("Eventhouse<br/>Ingestion and Hub<br/>KQL databases")]
        RTD["9 real-time dashboards<br/>and Copilot in Fabric"]
    end

    USERS["Finance, IT and<br/>business users"]

    CM -->|"Parquet files"| ST
    ARG -->|"daily recommendations"| ADF
    ST -->|"new export event"| ADF
    ADF -->|"load FOCUS data"| EH
    CAP -.->|"compute"| EH
    EH --> RTD
    USERS -->|"Entra ID sign-in"| RTD
    PE -.-> ST
    PE -.-> ADF
    DNS -.-> PE
```

How the data flows:

1. Cost Management writes the daily (month to date) and monthly (closed month) FOCUS exports as Parquet files to the hub storage account.
2. Each new export raises a storage event that starts the Data Factory pipelines. They prepare the data and tell the Fabric eventhouse to load it.
3. Every day, the hub also runs its Azure Resource Graph queries (Azure Advisor recommendations and more) and loads the results.
4. The eventhouse loads the data into the **Ingestion** database. The **Hub** database exposes ready-to-use functions such as `Costs()` and `Recommendations()`.
5. The real-time dashboards query the Hub database live, so every load shows up without a refresh schedule.

## How the deployment works

The script runs eleven steps. All of them are idempotent: running the script again reuses what exists and only adds or repairs what is missing.

| Step | What happens |
|---|---|
| 1. Pre-flight checks | Verifies the Azure CLI sign-in, Microsoft Fabric API access, the release files, any existing hub (version, network mode, retention), the virtual network and subnet, the region, the Fabric SKU, quota and capacity name, the network mode and Azure Policy, the private DNS plan, the resource providers and every permission it needs. Nothing is created until all checks pass. |
| 2. Template validation and Fabric capacity | Validates the hub template with Azure Resource Manager (Azure Policy included), then creates the capacity in its region (the hub region unless `FabricCapacityLocation` is set), or reuses, resumes or resizes the one it created earlier. With `FabricCapacityMode = 'Existing'` it uses your capacity as it is. |
| 3. Fabric workspace | Creates the workspace with a workspace identity, the eventhouse and the Ingestion and Hub databases, and runs the database setup scripts (keeping the current raw data retention). |
| 4. FinOps hub | Deploys the hub template in the chosen network mode, connected to the eventhouse. This is the longest step: about 20 minutes. |
| 5. Private endpoints | Creates the private endpoints in your subnet and registers them in your private DNS zones. |
| 6. Network hardening | Disables Data Factory public network access and configures storage access for Fabric ingestion. |
| 7. Fabric access | Makes Data Factory admin of both databases, gives your viewers access to the workspace, re-runs the hub initialization and re-queues loads that failed. |
| 8. Cost exports | Creates the daily and monthly FOCUS exports in every subscription and backfills 12 months of history. |
| 9. Dashboards | Imports the FinOps hub dashboard (with the repairs for hubs without data) and the eight FinOps insights dashboards into Fabric and connects them to the Hub database. |
| 10. Workbooks and AI agents | Deploys the FinOps workbooks and writes the AI agent connection file. |
| 11. Verification | Runs the health checks below and writes a JSON summary to `./logs`. |

<details>
<summary><b>The health checks</b> (27 in a typical run)</summary>

1. Fabric capacity is active
2. Fabric workspace is on the capacity
3. Fabric workspace identity exists
4. Ingestion and Hub database schema completed
5. Data Factory is admin of both databases
6. Hub initialization pipeline succeeded
7. Storage firewall is configured as expected
8. Fabric workspace resource instance rule is present on the storage account
9. Fabric data loads have no storage access failures
10. Data Factory public network access is disabled
11. Private endpoints are approved
12. Private DNS records point to the private endpoints (skipped with `-SkipPrivateDnsZones`)
13. Data Factory managed private endpoints are approved
14. Data Factory triggers are started
15. Cost exports are configured for every scope (skipped with `-SkipExports`)
16. The FinOps hub dashboard is imported and connected (skipped with `-SkipDashboard`)
17. The FinOps insights dashboards are imported and connected (skipped with `-SkipInsightsDashboards`)
18. Every query of every dashboard runs without errors
19. Recommendations are loading (skipped with `-SkipRecommendations`)
20. The hub network matches the network mode
21. The hub network complies with Azure Policy (when a private subnet policy applies)
22. The hub version in the database matches the template
23. Latest hub release (information only)
24. Data retention matches the plan
25. Data freshness
26. Data Factory Studio DNS record (only when an existing shared record is reused)
27. FinOps workbooks are deployed (skipped with `-SkipWorkbooks`)
28. The AI agent connection is saved (skipped with `-SkipAgentSettings`)

</details>

## Before you start

### Workstation

| Requirement | Notes |
|---|---|
| Windows with PowerShell | The utility installs what is missing after you confirm the disclaimer: PowerShell 7.2 or later (with winget) and the Azure CLI 2.60 or later (with winget, or the per-user ZIP package). It can be started from Windows PowerShell 5.1 and restarts itself in PowerShell 7. No PowerShell modules are needed. |
| macOS or Linux | Install [PowerShell 7.2+](https://learn.microsoft.com/powershell/scripting/install/installing-powershell) and the [Azure CLI 2.60+](https://aka.ms/azcli) first; everything else works the same. |
| Outbound HTTPS | `management.azure.com`, `login.microsoftonline.com`, `graph.microsoft.com`, `api.fabric.microsoft.com`, `*.kusto.fabric.microsoft.com`, `prices.azure.com` (list prices shown during setup) and `api.github.com` (release check) |
| A session that can stay open for about an hour | Run the script from a workstation or jump box. Azure Cloud Shell is not recommended, because it ends sessions after 20 minutes without interaction. |

To check a computer without deploying anything, run `./Deploy-FinOpsHub-V4-Fabric.ps1 -CheckPrerequisites`.

### Azure permissions

| Where | Role | Why |
|---|---|---|
| Hub resource group (or its subscription, if the group doesn't exist yet) | Owner, or Contributor plus User Access Administrator | Deploy the hub, assign roles to its managed identities (including Role Based Access Control Administrator for Data Factory), the NAT Gateway in Private mode and the workbooks |
| Hub subscription | Contributor or Owner, unless the resource providers are already registered | Register the Storage, DataFactory, EventGrid, ManagedIdentity, Network, ContainerInstance, KeyVault, CostManagementExports, Fabric and PolicyInsights providers |
| Virtual network and the private endpoint resource group | Network Contributor | Place the private endpoints in your subnet |
| Private DNS zone resource group | Private DNS Zone Contributor (plus Network Contributor on the virtual network to link zones) | Create or link zones and register the records |
| Every subscription to export | Cost Management Contributor, or higher | Create the exports |
| Every subscription to export, for recommendations | Owner or User Access Administrator | Give the hub's Data Factory Reader access so its Resource Graph queries can see the resources. Without it the utility warns and continues; `-SkipRecommendations` turns recommendations off. |

The pre-flight step tests these permissions. If anything is missing, it stops before deploying and lists the exact action and scope that is needed.

### Microsoft Fabric

| Requirement | How to check |
|---|---|
| Fabric is set up for your tenant and account | Sign in once at <https://app.fabric.microsoft.com> with the account that runs the script. The first sign-in sets up Fabric for the tenant. If this is missing, the script stops with clear guidance and deploys nothing. |
| The account can create workspaces | Fabric tenant setting, on by default |
| Fabric capacity quota in the capacity region (new capacity) | The hub region, or `FabricCapacityLocation` when you set it: Azure portal > **Quotas** > **Microsoft Fabric**. The region must offer all Fabric workloads; Qatar Central, UAE Central and a few others offer only Power BI. The guided setup suggests the nearest regions with quota. |
| Or an existing capacity (`FabricCapacityMode = 'Existing'`) | An active F capacity, in any subscription, in a region that offers all Fabric workloads and outside the hub resource group. The account that runs the script must be one of its capacity administrators or have contributor permissions on it: Fabric admin portal > **Capacity settings** > **Fabric capacity** > your capacity > **Contributor permissions**. No Azure role on the capacity and no quota are needed. |

### Network

| Requirement | Notes |
|---|---|
| An existing virtual network | In any subscription of the tenant, for example your landing zone's spoke or shared-services network. The hub can be in another region, because private endpoints work across regions. |
| A subnet for the private endpoints | No delegation and at least 8 free IP addresses (about 5 are used). A /28 is enough. |
| A network mode | **Private** adds a NAT Gateway with a static public IP for the hub's internal subnets and disables their default outbound access: use it where Azure Policy ("Subnets should be private") requires private subnets. **VNet** keeps default outbound access and has no NAT Gateway charges. Both keep the hub private. The utility picks Private automatically when policy requires it. |
| A private DNS decision | Reuse existing `privatelink` zones (for example in a central connectivity subscription), let the script create them, or skip DNS when Azure Policy or a DNS team manages the records. The zones are `privatelink.blob.core.windows.net`, `privatelink.dfs.core.windows.net`, `privatelink.datafactory.azure.net` and `privatelink.adf.azure.com`, plus `privatelink.vaultcore.azure.net` when the hub has a Key Vault. |
| Custom DNS servers | If the virtual network uses custom DNS servers, they must resolve the `privatelink` zones, for example by forwarding to Azure DNS (168.63.129.16) or through Azure DNS Private Resolver. The pre-flight step warns you when custom DNS servers are configured. |
| Hub internal network | The hub creates its own small isolated network (default `10.20.30.0/26`). Use `-HubVirtualNetworkAddressPrefix` to pick another range if it overlaps networks you may peer later. |

### Checklist

- [ ] You know which subscription, virtual network and subnet to use
- [ ] You know where the private DNS zones live, or that DNS is managed centrally
- [ ] You know whether Azure Policy requires private subnets (the utility checks it anyway)
- [ ] Someone has signed in to Microsoft Fabric in this tenant, and there is Fabric quota in the Fabric capacity's region, or you use an existing capacity that the account administers or contributes to
- [ ] You have the permissions listed above
- [ ] Optional: you have the object ID of the Entra ID group that should see the dashboards

## Step-by-step deployment

```mermaid
flowchart LR
    A["Step 1<br/>Get the code"] --> B["Step 2<br/>Sign in to Azure"] --> C["Step 3<br/>Prepare Fabric"] --> D["Step 4<br/>Run the utility"] --> E["Step 5<br/>Review the plan"] --> F["Step 6<br/>Automated deployment"] --> G["Step 7<br/>Read the summary"] --> H["Step 8<br/>Open the dashboards"] --> I["Step 9<br/>Share access"]
```

### Step 1: Get the code

**Option A: Git**

```powershell
git clone https://github.com/zhshah/Azure-FinOps-Automation-Deployment-Utility.git
cd Azure-FinOps-Automation-Deployment-Utility
```

**Option B: ZIP download.** Select **Code** > **Download ZIP** and extract it. Then unblock the files, because Windows marks downloaded files and PowerShell refuses to run them otherwise:

```powershell
cd <extracted folder>
Get-ChildItem -Recurse | Unblock-File
```

Keep the folder structure as it is. The script expects `toolkit/v15/`, `dashboards/` and `modules/` next to it.

### Step 2: Sign in to Azure

Sign in with the account that has the permissions above:

```powershell
az login                         # add --tenant <tenant-id> to choose a specific tenant
az account show --output table   # confirm the account and the tenant
```

If the Azure CLI is not installed yet, skip this step: the utility installs it and starts `az login` for you.

### Step 3: Prepare Microsoft Fabric (once per tenant)

1. Open <https://app.fabric.microsoft.com> and sign in with the same account. Accept the prompts. This first sign-in sets up Fabric for your account and tenant, and it can't be automated.
2. Optional: check the Fabric quota in the region you plan to use for the Fabric capacity (Azure portal > **Quotas** > **Microsoft Fabric**). The guided setup suggests the nearest regions with quota anyway.

### Step 4: Run the utility

**With your parameters** (as in the [Quick start](#quick-start-three-steps)):

```powershell
./Deploy-FinOpsHub-V4-Fabric.ps1 @p
```

**Guided:**

```powershell
./Deploy-FinOpsHub-V4-Fabric.ps1
```

You can add tags and dashboard viewers in the same command:

```powershell
./Deploy-FinOpsHub-V4-Fabric.ps1 -Tags @{ Workload = 'FinOps'; Owner = 'finops-team@contoso.com' } -FabricViewers '<group-object-id>'
```

Every run starts with the banner, the developer credit and the disclaimer, and asks **Would you like to continue?** Answer `Y` to accept the disclaimer. The utility then checks your computer and installs what is missing. In guided mode it asks only for what it needs. In lists, enter a number (Enter picks 1) or type text to filter the list. For questions, press Enter to accept the default shown in brackets.

| # | The utility asks | What to answer |
|---|---|---|
| 1 | Would you like to continue? | `Y` accepts the disclaimer. `N` stops; nothing is installed or deployed. |
| 2 | Subscription for the FinOps hub and the Fabric capacity | The subscription that will host the solution, often a platform or management subscription |
| 3 | Resource group for the FinOps hub | Press Enter for `rg-finops-hub` or type a name. It is created if it doesn't exist. |
| 4 | Existing virtual network for the private endpoints | Your landing zone's spoke or shared-services virtual network. Networks in every subscription you can read are listed. |
| 5 | Subnet for the private endpoints | A subnet without delegation that has at least 8 free IP addresses. Subnets with names like *private* or *endpoint* are listed first. |
| 6 | Fabric capacity for the hub | Press Enter to create a new capacity, or pick one of the Fabric capacities you already administer or contribute to (any subscription) to avoid a new capacity cost. Asked only when you have such capacities; a re-run keeps the capacity the workspace is on. |
| 7 | Azure region for the hub | Press Enter to accept the suggestion: the virtual network's region when the hub works there, otherwise the nearest region that works. |
| 8 | Azure region for the Fabric capacity (new capacity) | Press Enter to use the hub region. When the hub region has no Fabric quota or offers only Power BI, the nearest regions with quota are suggested. The cost data in Fabric is stored in this region. An existing capacity keeps its region. |
| 9 | Network mode of the hub | Press Enter for the recommended mode. Private is chosen automatically when Azure Policy denies default outbound access; the NAT Gateway price is shown. |
| 10 | Private DNS zones | Choose existing zones (for example in a connectivity subscription), create them in the virtual network's resource group, enter another resource group, or skip when DNS is managed by policy. Zones already linked to the virtual network are always reused. |
| 11 | Fabric capacity SKU (new capacity) | Every SKU that fits your quota is listed with its capacity units and list price per hour and per month. F2 is the lowest cost for a trial. See [Cost](#cost) for production sizing. |
| 12 | Start the deployment? | Review the plan (next step) and answer `Y`. Answer `n` to cancel; nothing is deployed. |

### Step 5: Review the plan

In guided mode, before anything is created, the utility prints the plan. For example:

```text
  Deployment plan
    FinOps hub:        finops-hub in resource group rg-finops-hub (qatarcentral), subscription 'Contoso Platform'
    FinOps toolkit:    15.0 (new hub)
    Network mode:      Private - NAT Gateway for outbound access, default outbound access disabled (~0.050 USD/hour ...)
    Fabric capacity:   fcfinopshub1a2b3c F32 (32 CU) in uaenorth (another region than the hub), resource group rg-finops-hub - ~7.04 USD/hour (~5,139 USD/month if never paused) while active
    Fabric workspace:  FinOps hub - rg-finops-hub - eventhouse FinOpsHub with the Ingestion and Hub databases
    Dashboards:        FinOps toolkit 15.0 (with repairs for hubs without data); 8 FinOps insights dashboards (executive, ...)
    Private endpoints: vnet-hub / snet-private-endpoints (endpoint resources in rg-network)
    Private DNS zones: 4 already linked (reused); 0 to link and 0 to create in rg-private-dns (subscription 00000000-...)
    Cost exports:      3 subscription(s) (every enabled subscription you can see), 12 month(s) of history
    Data retention:    raw tables 0 day(s) [new hub default], final tables 13 month(s) [new hub default], ...
    Storage firewall:  allows all networks with Entra ID/RBAC (required for Fabric ingestion)
    Workbooks:         FinOps - Optimization and FinOps - Governance in rg-finops-hub
    AI agent plugin:   connection saved to ./.ftk/environments.local.md
    Duration:          about 35-60 minutes
    Data in Fabric:    first data about 30-60 minutes after the deployment, full history up to about 2 hours
  Start the deployment? [Y/n]
```

Check the region, the network mode, the SKU, the network and the DNS lines. The Fabric capacity is billed per hour from the moment it is created. Unattended runs skip the question and go straight to the deployment.

### Step 6: Let the deployment run

The utility now runs the eleven steps on its own and shows the elapsed time for each one. From a real run (Private mode, three subscriptions):

```text
==> [1/11] Pre-flight checks   [00:00:05]
==> [2/11] Template validation and Fabric capacity fcfinopshub1a2b3c (F32)   [00:00:54]
==> [3/11] Fabric workspace, eventhouse and databases   [00:01:59]
==> [4/11] Deploying the FinOps hub 15.0 template (Private network mode, Fabric data store)   [00:04:01]
==> [5/11] Private endpoints in vnet-hub/snet-private-endpoints   [00:22:48]
==> [6/11] Network hardening and Fabric storage access   [00:24:06]
==> [7/11] Fabric access: Data Factory, dashboard users and hub initialization   [00:24:10]
==> [8/11] Cost Management exports   [00:28:24]
==> [9/11] Fabric real-time dashboards (FinOps toolkit 15.0 and FinOps insights)   [00:33:59]
==> [10/11] FinOps workbooks and AI agent plugin connection   [00:35:32]
==> [11/11] Verification and hub health check   [00:36:08]
```

If something fails, the utility stops with `DEPLOYMENT FAILED` and the reason. Fix the cause and run the same command again: completed work is reused, and a template deployment that is still running is resumed. A full transcript of every run is saved in `./logs`.

### Step 7: Read the completion summary

![Completion summary of a successful deployment: 27 of 27 checks passed, deployed in 39 minutes](docs/images/deployment-ready.png)

The summary shows how many checks passed and how long the deployment took, followed by these links (left out of the picture above):

| Link | What it is |
|---|---|
| FinOps 1 to FinOps 8 | The eight FinOps insights dashboards. They open in your browser automatically unless you use `-NoBrowser`. |
| FinOps toolkit dashboard | The FinOps hub dashboard |
| Fabric workspace | The workspace with the eventhouse, the databases and the dashboards |
| Eventhouse (KQL) | The query URI of the Ingestion and Hub databases, for KQL tools and Power BI |
| Storage (Power BI) | The Data Lake URL for Power BI storage reports |
| Workbook: optimize, Workbook: governance | The FinOps workbooks in the Azure portal |
| AI agent settings | The connection file for FinOps AI agents |
| Summary | The JSON summary of this run in `./logs` |

It also prints the exact commands to pause and resume the Fabric capacity, the NAT Gateway price in Private mode, and the command that removes everything.

### Step 8: Open the dashboards and let the data arrive

The dashboards fill up gradually. Cost Management first prepares the exports (about 15 to 30 minutes), and then Fabric loads one month of one subscription at a time (about 2 to 3 minutes each). Expect the first data within 30 to 60 minutes. Loading the full history takes longer on large estates: for example, about 2 hours for 3 subscriptions with 13 months each. Recommendations load within about 30 minutes. After that, new costs arrive automatically every day.

To follow the progress, open the eventhouse in the Fabric workspace and run:

```kusto
// Hub database: cost loaded so far, by month
Costs()
| summarize Rows = count(), Cost = round(sum(EffectiveCost), 2) by Month = startofmonth(ChargePeriodStart)
| order by Month desc
```

```kusto
// Ingestion database: failed loads in the last day (this should return nothing)
.show ingestion failures
| where FailedOn > ago(1d)
```

### Step 9: Share access

Give the people who need the dashboards Viewer access. See [Give people access to the dashboards](#give-people-access-to-the-dashboards).

## Unattended deployment

For repeatable deployments, for example across several environments, keep the parameters in a PowerShell data file. A sample is in [`examples/customer-fabric.psd1`](examples/customer-fabric.psd1):

```powershell
Copy-Item ./examples/customer-fabric.psd1 ./customer.local.psd1   # files named *.local.psd1 are ignored by git
# Edit customer.local.psd1, then run:
$p = Import-PowerShellDataFile ./customer.local.psd1
./Deploy-FinOpsHub-V4-Fabric.ps1 @p
```

Or pass the parameters directly:

```powershell
./Deploy-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub `
    -Location qatarcentral -FabricCapacityLocation uaenorth -FabricCapacitySku F32 -NetworkMode Private `
    -VirtualNetworkName vnet-hub -VirtualNetworkResourceGroupName rg-network -PrivateEndpointSubnetName snet-private-endpoints
```

- The guided questions are skipped when `SubscriptionId`, `ResourceGroupName`, `VirtualNetworkName`, `VirtualNetworkResourceGroupName` and `PrivateEndpointSubnetName` are all passed.
- Always pass `Location` and `FabricCapacitySku` as well. Without `Location`, the utility uses the region of an existing hub, else of an existing capacity, else the virtual network's region when the hub works there, else the nearest region that works. Without `FabricCapacitySku`, it asks in an interactive session and otherwise uses F2 (or the current SKU of an existing capacity).
- Pass `FabricCapacityLocation` when the capacity needs another region than the hub. Without it, the capacity uses the hub region (or the region of an existing capacity), and the run stops before creating anything when that region has no Fabric quota or offers only Power BI; the message lists the nearest regions that work.
- Without `NetworkMode`, an existing hub keeps its mode; a new hub uses Private when Azure Policy requires private subnets, and VNet otherwise.
- **Pipelines and scheduled tasks:** add `-AcceptDisclaimer` (or `AcceptDisclaimer = $true` in the data file). A session that cannot ask stops at the disclaimer otherwise.
- In a non-interactive session, the utility stops at once if a required parameter is missing instead of waiting for input.
- The pre-flight checks and the template validation run in every mode.

### Use an existing Fabric capacity

To use a Fabric capacity you already have instead of creating one, replace `FabricCapacitySku` (and `FabricCapacityLocation`) with these four values:

```powershell
$p = @{
    # ... the same subscription, resource group, Location, network and DNS values as above ...
    FabricCapacityMode              = 'Existing'
    FabricCapacitySubscriptionId    = '11111111-1111-1111-1111-111111111111'   # subscription of the capacity
    FabricCapacityResourceGroupName = 'rg-fabric'                              # resource group of the capacity
    FabricCapacityName              = 'fabricprod'                             # name of the capacity
}
./Deploy-FinOpsHub-V4-Fabric.ps1 @p
```

- The workspace, eventhouse and dashboards are created on that capacity, in its region; the hub (storage, Data Factory, private endpoints) stays in `Location`.
- The capacity is used as it is: no new capacity cost, and its size, administrators and tags are not changed. It must be active, outside the hub resource group, and in a region that offers all Fabric workloads. The hub uses part of its capacity units for data loads and dashboard queries.
- The account that runs the script must be one of the capacity's administrators or have contributor permissions on it. An Azure role on the capacity isn't needed.
- A re-run keeps the capacity the workspace is on, even without these values. To switch an existing hub to another capacity in the same region, run with the new values: the workspace moves with its eventhouse, data and dashboards, and the eventhouse keeps its query address. Fabric can't move an eventhouse to another region; the utility then stops and explains the two options (keep the current capacity, or pass a new `FabricWorkspaceName` to build a new workspace and load the data again).

## Upgrade a version 3 deployment

Build 2 upgrades a hub deployed by version 3 in place. Run it with the same resource group, network and DNS values as the version 3 deployment:

```powershell
./Deploy-FinOpsHub-V4-Fabric.ps1 @p -BackfillMonths 0
```

The region, the Fabric capacity and its SKU, the workspace, the eventhouse, the private endpoints, the exports and the data retention are kept. The hub moves to release 15, its dashboard is replaced, and the eight insights dashboards, the recommendations, the workbooks and the AI agent connection are added. `-BackfillMonths 0` skips exporting the history again. Version 3 itself is still available under the [`v3` tag](https://github.com/zhshah/Azure-FinOps-Automation-Deployment-Utility/tree/v3).

## Give people access to the dashboards

People need the **Viewer** role on the Fabric workspace. It lets them use the dashboards and query the Hub and Ingestion databases, and nothing more.

**Option 1: with the utility.** Pass the Entra ID object IDs of users, groups or service principals with `-FabricViewers`, during the first deployment or by running the utility again with the same parameters:

```powershell
$viewers = az ad group show --group "FinOps Dashboard Viewers" --query id --output tsv
./Deploy-FinOpsHub-V4-Fabric.ps1 @p -FabricViewers $viewers
```

**Option 2: in Fabric.** Open the workspace, select **Manage access** > **Add people or groups**, and choose **Viewer**.

Tips:

- Use an Entra ID group, so access is managed in one place.
- Viewers need at least a free Microsoft Fabric license. The real-time dashboards are Fabric items, not Power BI content, so a Power BI Pro license is not needed to view them. See [Microsoft Fabric licenses](https://learn.microsoft.com/fabric/enterprise/licenses).

### Copilot in Fabric

<img src="docs/images/copilot-in-fabric.jpg" alt="Copilot in Fabric answering: top 5 services by billed cost last month, as a bar chart" width="300" align="right">

Copilot works on paid Fabric capacities (F2 and larger, but not trial capacities). Ask about your Azure costs in plain English, for example *"Which five services had the highest cost last month? Show them as a bar chart."* Copilot writes the KQL query and shows the answer, and you can add it to a dashboard as a new tile. A Fabric data agent can also answer questions over the Hub database, including its functions such as `Costs()`. Keep in mind:

- Copilot in Fabric uses Azure OpenAI in the US and EU data boundaries. For capacities in other regions (for example UAE North), a Fabric administrator must turn on the tenant setting that lets data sent to Azure OpenAI be processed outside your capacity's geographic region.
- Copilot uses capacity units from your Fabric capacity.

<br clear="right">

### AI agents

The deployment writes `.ftk/environments.local.md` next to the script, so the FinOps toolkit agent plugin for GitHub Copilot CLI or Claude Code connects straight to the Fabric eventhouse. Install the plugin with `copilot plugin install microsoft/finops-toolkit` (GitHub Copilot CLI) or `/plugin marketplace add microsoft/finops-toolkit` (Claude Code), start it in this folder and run `/ftk/hubs-connect`. People need Viewer access to the Fabric workspace. The file contains your tenant and subscription details and is excluded from git.

## After deployment

### How the data stays current

- Cost Management runs the daily export (month to date) every day, and the monthly export (the closed previous month) around the 5th of each month.
- The exports are named `ftk-<storage account>-daily` and `ftk-<storage account>-monthly`, and they are scheduled for 5 years.
- The hub refreshes the recommendations every day.
- The hub pipelines load every export run into Fabric automatically, and the dashboards always show live data.

### When to run the utility again

Running the utility again is always safe. Run it:

- after you add subscriptions, because new subscriptions are not picked up automatically
- to add dashboard viewers, to change the size of a capacity the utility created (for example `-FabricCapacitySku F64`) or to change the network mode
- to repair the setup after a policy or a person changed the networking or permissions
- to renew the exports before their 5-year schedule ends

Add `-BackfillMonths 0` when the history is already loaded, so it is not exported again. While the hub template deploys (step 4), the hub storage firewall is closed for about 20 minutes, so data loads that run at that moment fail; the utility reopens the firewall in step 6 and re-queues the failed loads.

### Pause and resume the Fabric capacity

The Fabric capacity is billed per hour while it is active. You can pause it when it isn't needed, but no data is loaded while it is paused. Resume it (or run the utility again, which resumes it and re-queues the loads that failed). The completion summary prints the exact commands. They look like this:

```powershell
az rest --method post --url "https://management.azure.com/subscriptions/<subscription-id>/resourceGroups/<resource-group>/providers/Microsoft.Fabric/capacities/<capacity-name>/suspend?api-version=2023-11-01"
az rest --method post --url "https://management.azure.com/subscriptions/<subscription-id>/resourceGroups/<resource-group>/providers/Microsoft.Fabric/capacities/<capacity-name>/resume?api-version=2023-11-01"
```

An existing capacity (`FabricCapacityMode = 'Existing'`) is shared with its other workspaces, so the utility never pauses or resumes it; keep it active so that the data keeps loading.

### Logs

Every run writes a transcript (`logs/Deploy-FinOpsHub-V4-Fabric-<timestamp>.log`) and a JSON summary (`logs/deployment-summary-v4-fabric-<timestamp>.json`). They contain your tenant, subscription and resource details, so keep them private. The `logs` folder is excluded from git.

### Update to a newer FinOps hub release

The files in `toolkit/v15` must come from the same FinOps toolkit release. The verification step reports when a newer release is available. To move to it, replace all of them with the matching files from the [FinOps toolkit releases](https://github.com/microsoft/finops-toolkit/releases), test in a non-production resource group, and then run the utility again. If a file is missing, the utility downloads it from the release 15 page and checks it against its SHA-256 hash.

### Change the insights dashboards

The insights dashboards are generated from the definitions in `dashboards/definitions`. After editing a definition, regenerate and check them, then run the utility again:

```powershell
./dashboards/Build-FinOpsDashboards.ps1
Get-ChildItem ./dashboards/insights/*.json | ForEach-Object { python ./dashboards/validate_dashboard_schema.py $_.FullName }
```

## Security and networking

| Component | How it is configured |
|---|---|
| Data Factory | Public network access is disabled. It is reached through private endpoints in your virtual network (Data Factory and Data Factory Studio), and its managed runtime reaches storage through managed private endpoints. |
| Storage account (Data Lake) | Private endpoints for blob and dfs in your virtual network. Every request needs Microsoft Entra ID (role-based access) or the account key, and anonymous access stays disabled. The firewall allows Fabric to load the data (see the note below). |
| Key Vault | Private endpoint, when the hub template deploys one |
| Hub network | **Private mode:** the hub's internal subnets have default outbound access disabled and reach the internet through a NAT Gateway with a static public IP, which complies with Azure Policy "Subnets should be private". **VNet mode:** default outbound access, no NAT Gateway. Switching from Private to VNet removes the NAT Gateway. |
| Microsoft Fabric | A SaaS service protected by Microsoft Entra ID and workspace roles. The workspace identity has a resource instance rule on the storage account. Fabric private links are not configured by this utility. |
| Identities | In Fabric, the Data Factory managed identity is admin of the Ingestion and Hub databases (not of the workspace), and the workspace identity is Contributor on its own workspace. People get Viewer on the workspace. The account that runs the utility becomes a Fabric capacity administrator. For recommendations, the hub's Data Factory gets Reader on the exported subscriptions. |
| Tags | `-Tags` applies your tags to the resource groups and every resource, including the Fabric capacity. |

**About the storage firewall.** Fabric eventhouses load data by pulling the files from storage. Today, neither the trusted Azure services exception, trusted workspace access, nor Fabric managed private endpoints cover that path. This is [FinOps toolkit issue #2061](https://github.com/microsoft/finops-toolkit/issues/2061), and it was also confirmed while this utility was tested. The utility therefore sets the hub storage firewall to allow all networks, while every request still needs Entra ID or key authentication. If your policy doesn't allow that, use `-KeepStorageFirewallClosed`. The rest of the deployment still works, but the cost data stays in storage and does not reach Fabric until the limitation is lifted. The verification step reports the result either way.

## Cost

The cost depends on the Fabric SKU, the region, the number of subscriptions and your agreement. The utility shows the live list prices for your region when you choose the SKU, and prints them again in the plan and the completion summary.

**Microsoft Fabric capacity** is billed per hour while it is active, whatever the load, and is usually the largest part. Pay-as-you-go list prices for a capacity that runs all month (730 hours):

| Fabric SKU | Capacity units | UAE North ($0.22 per CU-hour) | Sweden Central ($0.19 per CU-hour) | Typical use |
|---|---|---|---|---|
| F2 | 2 | about $321 a month | about $277 a month | Trial and proof of concept |
| F8 | 8 | about $1,285 a month | about $1,110 a month | Smaller estates |
| F16 | 16 | about $2,570 a month | about $2,219 a month | Larger estates and more dashboard users |
| **F32** | **32** | **about $5,139 a month** | **about $4,438 a month** | **Production: the sample parameters use F32** |

The other resources, measured on test deployments at list prices:

- **Data Factory** (managed private runtime): its compute stays reserved for 30 minutes after each processing burst, so the cost depends on how many exports arrive separately. For 15 subscriptions it is about $175 a month when the exports are processed together and up to about $1,450 a month when each subscription's export arrives at its own time.
- **Private endpoints and private DNS:** about $45 to $50 a month.
- **NAT Gateway (Private mode only):** about $0.050 an hour (about $36 a month) plus $0.045 per GB processed.
- **Storage, OneLake, Event Grid and workbooks:** a few dollars a month at most; the workbooks have no charge.

Ways to save:

- A one-year Fabric reservation lowers the capacity cost by about 40%.
- Pause the capacity of demo and proof-of-concept environments. Don't pause production: no data is loaded while the capacity is paused.
- Start with F2 for a trial, then change the SKU by running the utility again with `-FabricCapacitySku`.
- Use a Fabric capacity you already have (`FabricCapacityMode = 'Existing'`): the hub then adds no capacity cost and uses part of that capacity's units. See [Use an existing Fabric capacity](#use-an-existing-fabric-capacity).

## Parameters

Run `Get-Help ./Deploy-FinOpsHub-V4-Fabric.ps1 -Full` for the complete help. Parameters passed to the utility override `toolkit/v15/parametersFile.json`.

**Where to deploy**

| Parameter | Description | Default |
|---|---|---|
| `SubscriptionId` | Subscription for the FinOps hub and a new Fabric capacity | Asked in guided setup |
| `ResourceGroupName` | Resource group for the hub (and by default a new capacity). Created when missing. | Asked in guided setup |
| `Location` | Region of the hub (storage, Data Factory, private endpoints) and, without `FabricCapacityLocation`, of the Fabric capacity, which then needs all Fabric workloads and Fabric quota there | Asked in guided setup |
| `HubName` | FinOps hub name | `finops-hub` |
| `Tags` | Tags for the resource groups and every resource created | none |

**Network**

| Parameter | Description | Default |
|---|---|---|
| `NetworkMode` | `Private` (private endpoints plus a NAT Gateway; required where Azure Policy denies default outbound access) or `VNet` (private endpoints with default outbound access, no NAT Gateway) | The mode of an existing hub; for a new hub, Private when policy requires it, otherwise asked in guided setup and VNet for unattended runs |
| `VirtualNetworkName` | Existing virtual network for the private endpoints | Asked in guided setup |
| `VirtualNetworkResourceGroupName` | Resource group of the virtual network | Asked in guided setup |
| `VirtualNetworkSubscriptionId` | Subscription of the virtual network | `SubscriptionId` |
| `PrivateEndpointSubnetName` | Existing subnet without delegation; about 5 IP addresses are used | Asked in guided setup |
| `PrivateEndpointResourceGroupName` | Resource group for the private endpoint resources, in the virtual network's subscription | Hub resource group, or the virtual network's resource group when it is in another subscription |
| `PrivateDnsZoneSubscriptionId` | Subscription that holds your private DNS zones | `VirtualNetworkSubscriptionId` |
| `PrivateDnsZoneResourceGroupName` | Existing resource group for the private DNS zones. Zones there are reused and linked; missing zones are created there. It can't be the hub resource group. | `VirtualNetworkResourceGroupName` |
| `SkipPrivateDnsZones` | Don't create or link private DNS zones. The records are printed so they can be created elsewhere. | off |
| `HubVirtualNetworkAddressPrefix` | Address space (/26 or larger) of the hub's own isolated network | `10.20.30.0/26` |

**Microsoft Fabric**

| Parameter | Description | Default |
|---|---|---|
| `FabricCapacityMode` | `New`: the utility creates the capacity and manages it (region, size, administrators). `Existing`: the hub uses a capacity you already have, given by the next three parameters, as it is (no new capacity cost; size, administrators and tags unchanged; never removed). | `New`; a re-run keeps the capacity the workspace is on; asked in guided setup |
| `FabricCapacitySubscriptionId` | Subscription of an existing capacity (`Existing`) | Found from the capacity name |
| `FabricCapacityResourceGroupName` | Resource group of the capacity. `New`: in the hub subscription. `Existing`: the capacity's resource group, which can't be the hub resource group. | `New`: hub resource group; `Existing`: found from the capacity name |
| `FabricCapacityName` | Capacity name (3 to 63 lowercase letters and digits, starting with a letter). `New`: reused when the utility created it for this hub, and a paused one is resumed. `Existing`: the name of your capacity (required). | `New`: `fc<hub name><6 characters unique to the subscription and resource group>` |
| `FabricCapacitySku` | Size of a new capacity: F2, F4, F8, F16, F32, F64 ... F2048. Ignored for an existing capacity, which keeps its size. | Asked in interactive sessions; F2 (or the current SKU) otherwise |
| `FabricCapacityLocation` | Region of a new Fabric capacity when it differs from the hub region, for example where you have Fabric quota, or UAE North when the hub is in Qatar Central (which offers only Power BI). The workspace, eventhouse and dashboards, and so the cost data in Fabric, are in this region. A capacity can't move, so with `Existing` it must be the capacity's region when passed. Alias: `FabricLocation`. | The region of the capacity, else the hub region; asked in guided setup |
| `FabricCapacityAdmins` | Extra administrators of a new capacity (user principal names, or object IDs for service principals). The signed-in identity is always an administrator. Ignored for an existing capacity. | none |
| `FabricWorkspaceName` | Workspace for the eventhouse and the dashboards. A workspace on another capacity in the same region moves to the hub's capacity. | `FinOps hub - <resource group name>` |
| `FabricEventhouseName` | Eventhouse name. The databases are always named Ingestion and Hub. | `FinOpsHub` |
| `FabricViewers` | Entra ID object IDs of users, groups or service principals that get Viewer on the workspace | none |

**Cost data and retention**

| Parameter | Description | Default |
|---|---|---|
| `ExportScopes` | Scopes to export, for example `/subscriptions/<id>` | Every enabled subscription in the tenant |
| `BackfillMonths` | Number of previous months to export (0 to 84; 0 skips the backfill) | `12` |
| `FocusDatasetVersion` | FOCUS dataset version | `1.2-preview` (falls back to `1.0r2` where needed) |
| `SkipRecommendations` | Don't load the Azure Advisor and Resource Graph recommendations, and don't give the hub Reader access on the export subscriptions | off (recommendations are on) |
| `ExportRetentionInDays` | Days of raw exports to keep in the msexports container | Kept on re-runs; 0 for a new hub |
| `IngestionRetentionInMonths` | Months of data to keep in the ingestion container | Kept on re-runs; 13 for a new hub |
| `RawRetentionInDays` | Days of data to keep in the Fabric raw tables | Kept on re-runs; 0 for a new hub |
| `FinalRetentionInMonths` | Months of data to keep in the final tables | Kept on re-runs; 13 for a new hub |

**Security**

| Parameter | Description | Default |
|---|---|---|
| `AllowDataFactoryPublicAccess` | Keep Data Factory public network access enabled | off |
| `KeepStorageFirewallClosed` | Keep the hub storage firewall closed. Data then stays in storage and does not reach Fabric (see [Security and networking](#security-and-networking)). | off |

**Run control**

| Parameter | Description | Default |
|---|---|---|
| `AcceptDisclaimer` | Accept the disclaimer without being asked, for pipelines and scheduled tasks | off (the utility asks) |
| `CheckPrerequisites` | Only check this computer, install what is missing, and stop without deploying | off |
| `SkipHubDeployment` | Skip the template deployment and reuse the outputs of the last successful run | off |
| `SkipExports` | Don't create Cost Management exports | off |
| `SkipDashboard` | Don't import the FinOps hub dashboard | off |
| `SkipInsightsDashboards` | Don't import the FinOps insights dashboards | off |
| `SkipWorkbooks` | Don't deploy the FinOps workbooks | off |
| `SkipAgentSettings` | Don't write the AI agent connection file | off |
| `AgentSettingsPath` | Folder whose `.ftk/environments.local.md` receives the AI agent connection | The script's folder |
| `NoBrowser` | Don't open the dashboards in the browser at the end | off |
| `MaxDeploymentAttempts` | Attempts for the template deployment after a transient error (1 to 5) | `3` |

**Files**

| Parameter | Description | Default |
|---|---|---|
| `ToolkitFolder` | Folder with the release 15 files | `toolkit/v15` |
| `TemplateFile` | FinOps hub ARM template | `template.json` in `ToolkitFolder` |
| `TemplateParameterFile` | Template parameter values | `parametersFile.json` in `ToolkitFolder` |
| `DashboardFile` | FinOps hub dashboard definition | `finops-hub-dashboard.json` in `ToolkitFolder` |
| `FabricSetupScriptFolder` | Folder with the Ingestion and Hub setup scripts | `fabric` in `ToolkitFolder` |
| `WorkbooksTemplateFile` | FinOps workbooks ARM template | `workbooks/azuredeploy.json` in `ToolkitFolder` |
| `InsightsDashboardFolder` | Folder with the insights dashboard definitions (imported in name order) | `dashboards/insights` |

## Troubleshooting

| What you see | What to do |
|---|---|
| `running scripts is disabled on this system` | Run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` in the same window, then run the utility again. It applies to this window only. |
| `... is not digitally signed` or `cannot be loaded` | The files came from a ZIP download. Run `Get-ChildItem -Recurse \| Unblock-File` in the folder. |
| The utility stops at the disclaimer in a pipeline | Add `-AcceptDisclaimer`. |
| PowerShell 7 or the Azure CLI can't be installed | winget is missing or blocked. Install [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell) and the [Azure CLI](https://aka.ms/azcli) yourself, then run the utility again. |
| `Microsoft Fabric does not recognize a license ... (UserNotLicensed)` | Sign in once at <https://app.fabric.microsoft.com> with the same account, accept the prompts, wait a few minutes and run the utility again. If it persists, ask your Fabric or Microsoft 365 administrator to allow self-service sign-up or to assign a Fabric (Free) license. |
| `Tenant ... wasn't recognized by Microsoft Fabric` | The tenant has never used Fabric. The same first sign-in fixes it. |
| `no Fabric capacity quota left in <region>` | Add `-FabricCapacityLocation` with one of the nearest regions the message lists (the hub stays where it is), or request quota (Azure portal > **Quotas** > **Microsoft Fabric**). Nothing was deployed. |
| `<region> offers only Power BI in Microsoft Fabric` | Regions such as Qatar Central and UAE Central can't host the eventhouse. Add `-FabricCapacityLocation` with a region the message lists, for example `uaenorth`. Nothing was deployed. |
| `... cannot use the Fabric capacity ...` or `... was not found among the capacities ... can use` | With `FabricCapacityMode = 'Existing'`, the account must be one of the capacity's administrators or have contributor permissions on it (Fabric admin portal > **Capacity settings** > **Fabric capacity** > the capacity > **Contributor permissions**). Check the capacity's name, resource group and subscription. Nothing was deployed. |
| `Fabric capacity ... is Inactive (for example paused)` | An existing capacity is used as it is. Resume it in the Azure portal, then run the utility again. Nothing was deployed. |
| `Fabric capacity ... is in the hub resource group` | The removal script deletes the hub resource group with everything in it, so an existing capacity can't be there. Use another resource group for the hub. Nothing was deployed. |
| `Fabric capacity ... already exists ... and was not created by this utility` | A new capacity can't take the name of a capacity the utility didn't create. Use `FabricCapacityMode = 'Existing'` to use that capacity as it is, or another `FabricCapacityName`. Nothing was deployed. |
| `Fabric cannot move an eventhouse to another region` | The hub's workspace is on a capacity in another region than the one you chose. Keep the current capacity (run without the capacity parameters), or add `-FabricWorkspaceName` with a new name to build a new workspace on the chosen capacity; the cost data is loaded again. Then delete the old workspace, and the old capacity if the utility created it (the completion summary prints the command). Nothing was deployed. |
| `Missing permissions: ...` | The message lists each missing action and its scope. Get the role and run the utility again. |
| The template validation fails with `RequestDisallowedByPolicy` | Azure Policy denies part of the hub. The message names the policy. Use `-NetworkMode Private` when the policy requires private subnets, or ask for an exemption. Nothing was deployed. |
| `Subnet ... is delegated to a service` | Choose or create a subnet without delegation. A /28 is enough. |
| Warning about custom DNS servers | Make sure your DNS servers resolve the `privatelink` zones, for example by forwarding to Azure DNS. |
| `Could not grant Reader on ...` | Recommendations need Owner or User Access Administrator on that subscription. Get the role and run the utility again, or use `-SkipRecommendations`. |
| `AADSTS...` errors in the middle of a long run | Your sign-in expired, for example because of a Conditional Access sign-in frequency policy. Run `az login` and run the utility again; completed steps are reused. |
| `admin command cannot be executed temporarily due to an internal state transition` | A brand-new eventhouse can do this for a few minutes. The utility retries on its own; if it still fails, run it again. |
| `No such host is known` or other network errors | Temporary DNS or network problems are retried. If they continue, check your network or proxy and run the utility again. |
| Cost Management returns 429 (too many requests) during the backfill | The utility retries. The daily schedule isn't affected; run the utility again later to fill any month that is still missing. |
| The dashboards are still empty after an hour | Run `.show ingestion failures` in the Ingestion database. `Download_Forbidden` means that something, often a policy, closed the storage firewall again. Fix that and run the utility again to re-queue the failed loads. |
| `DEPLOYMENT FAILED: ...` | Fix the cause shown in the message and run the same command again. All steps are idempotent. |

## Remove the solution

`Remove-FinOpsHub-V4-Fabric.ps1` (PowerShell 7.2+) removes everything the deployment created, for hubs deployed by Build 2 or version 3. See what it would remove first, then remove it:

```powershell
./Remove-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub -WhatIf
./Remove-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub -Force
```

It removes, in this order: the Cost Management exports that write to the hub, the Reader role assignments of the hub's Data Factory, the Fabric workspace (eventhouse, databases and dashboards), the private endpoints that connect to the hub (with their DNS records), the hub resource group (storage, Data Factory, Key Vault, the hub network and NAT Gateway, workbooks, and the Fabric capacity when it is in that group), a Fabric capacity the utility created for this hub in another resource group, soft-deleted Key Vaults of the hub, and the hub's entry in `.ftk/environments.local.md`.

- An existing capacity the hub used (`FabricCapacityMode = 'Existing'`) is never removed; the script lists it as kept. A capacity the utility creates carries the tag `finops-utility-hub = <subscription id>/<hub resource group>`, and only capacities with that tag, or in the hub resource group, are removed.
- The hub resource group is removed with everything in it, so keep other resources, such as the virtual network, in their own resource groups.
- Private DNS zones and their virtual network links are shared infrastructure and are kept.
- If the hub uses a workspace with another name than the default (`FabricWorkspaceName`), add `-FabricWorkspaceName '<name>'`; the completion summary shows the full command.
- `-RemoveOrphanedPrivateEndpoints` also removes private endpoints left behind by earlier hub deployments whose resources no longer exist.

## Tests

`tests/Test-FinOpsHub-V4.ps1` runs offline tests of the utility, the removal script and the dashboards, and read-only Azure checks when you pass a subscription and resource group. Nothing is created in Azure.

```powershell
./tests/Test-FinOpsHub-V4.ps1
./tests/Test-FinOpsHub-V4.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub
```

With `-EventhouseQueryUri '<eventhouse query URI from the completion summary>'` it also runs every query of all nine dashboards against your hub. The dashboard schema test needs Python with the `jsonschema` package and is skipped otherwise.

## Repository contents

| Path | Purpose |
|---|---|
| `Deploy-FinOpsHub-V4-Fabric.ps1` | The deployment utility (Build 2) |
| `Remove-FinOpsHub-V4-Fabric.ps1` | Removes everything the deployment created |
| `toolkit/v15/template.json` | FinOps hub ARM template (release 15) |
| `toolkit/v15/parametersFile.json` | Template parameter values. `null` means the template default; utility parameters override the file. |
| `toolkit/v15/finops-hub-dashboard.json` | FinOps hub dashboard definition, imported into Fabric |
| `toolkit/v15/fabric/` | Database setup scripts for the Ingestion and Hub databases (release 15, matching `template.json`) |
| `toolkit/v15/workbooks/azuredeploy.json` | FinOps workbooks ARM template (release 15) |
| `dashboards/definitions/` | Definitions of the eight FinOps insights dashboards |
| `dashboards/insights/` | The generated insights dashboards that the utility imports |
| `dashboards/Build-FinOpsDashboards.ps1`, `dashboards/FinOpsDashboardEngine.ps1` | Generate the insights dashboards from their definitions |
| `dashboards/validate_dashboard_schema.py`, `dashboards/schema60/` | Check the dashboards against the Fabric real-time dashboard schema |
| `modules/private-endpoints.bicep`, `modules/private-dns-zones.bicep` | Bicep source of the private endpoint and private DNS templates |
| `modules/private-endpoints.json`, `modules/private-dns-zones.json` | The compiled ARM templates that the utility deploys |
| `examples/customer-fabric.psd1` | Sample parameters for unattended runs |
| `tests/Test-FinOpsHub-V4.ps1` | Offline and read-only tests |
| `docs/images/` | Pictures used in this README |
| `logs/`, `.ftk/` | Created at run time: transcripts, JSON summaries and the AI agent connection (excluded from git) |

## Credits, support, disclaimer and license

- **Built on** the [Microsoft FinOps toolkit](https://github.com/microsoft/finops-toolkit). The files in `toolkit/v15` come from FinOps toolkit release 15 and are used under the toolkit's MIT License.
- **Disclaimer.** The Azure FinOps Deployment Utility is an independent solution, not an official Microsoft product, and it is not owned, published or supported by Microsoft. It is provided "as is", without warranty or guarantee of any kind. The customer is responsible for reviewing and testing it before use, for how it is used, and for the Azure resources it creates and their cost. Prices it shows are list-price estimates; actual charges depend on your agreement and usage.
- **Support.** The Azure and Microsoft Fabric services it deploys are covered by your normal Microsoft support, but the utility itself is community supported. For questions or problems, open a [GitHub issue](https://github.com/zhshah/Azure-FinOps-Automation-Deployment-Utility/issues) or contact your Microsoft account team.
- **License.** MIT. See [LICENSE](LICENSE), which also contains the FinOps toolkit license notice.

<p align="center">
  <img src="docs/images/closing-banner.jpg" alt="Thank you" width="100%">
</p>

<div align="center">

**Solution Developed by**

Zahir Hussain Shah<br>
Senior Cloud & AI Solution Engineer<br>
Microsoft Qatar

</div>
