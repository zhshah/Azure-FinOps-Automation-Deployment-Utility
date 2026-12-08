#Requires -Version 7.2

<#
.SYNOPSIS
    Builds the FinOps insights dashboards: Microsoft Fabric real-time dashboards that Deploy-FinOpsHub-V4-Fabric.ps1
    imports into the hub's Fabric workspace next to the FinOps toolkit dashboard.

.DESCRIPTION
    One dashboard per area of the FinOps Framework, all on the FinOps hub databases (Hub: Costs(), Recommendations(),
    HubSettings) and all with the same filters: time range, currency, subscription, resource group, region, service
    category, service, tag and tag value. Resource group, service and tag value lists follow the subscription, service
    category and tag selections. Clicking a chart element filters the dashboard (cross-filter); resource tables drill
    through to a resource details page.

      1. Executive overview          KPIs, forecast, cost map, trends and a FinOps KPI scorecard.
      2. Cost explorer               Group by any dimension, resources with search and details, meters and unit prices.
      3. Allocation & chargeback     Showback by tag, invoice view (billed vs effective, billing periods), tag compliance.
      4. Anomalies, forecasts & budgets  Anomaly detection with a sensitivity filter, forecasts, budget tracking.
      5. Optimization & savings      Azure Advisor and Resource Graph recommendations, reservations and savings plans,
                                     right-sizing, idle resources, weekend usage, Azure Hybrid Benefit, carbon savings.
      6. Services deep dive          Compute, storage, networking, databases, analytics and every other category.
      7. AI cost & usage             AI spend, models, token usage (input, output, cached) and cost per million tokens.
      8. Governance & data quality   Data freshness and completeness, regions, resource lifecycle, hub datasets.

    Definitions are in definitions\*.ps1 (one file per dashboard, built with FinOpsDashboardEngine.ps1). Identifiers are
    derived from stable keys, so the output only changes when the content changes. Run this script after editing a
    definition, then check the files with validate_dashboard_schema.py.

.PARAMETER OutputFolder
    Folder for the dashboard definitions (JSON). Existing JSON files in it are replaced. Default: insights next to this script.
#>
[CmdletBinding()]
param([string] $OutputFolder = (Join-Path $PSScriptRoot 'insights'))

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'FinOpsDashboardEngine.ps1')

New-Item -ItemType Directory -Force -Path $OutputFolder | Out-Null
Get-ChildItem -Path $OutputFolder -Filter '*.json' -File | Remove-Item -Force
foreach ($definition in @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'definitions') -Filter '*.ps1' -File | Sort-Object Name)) {
    . $definition.FullName
    Save-Dashboard $OutputFolder
}
foreach ($item in $script:Built) {
    Write-Host ("Wrote {0}: '{1}' - {2} pages, {3} tiles, {4} queries, {5} filters" -f $item.File, $item.Title, $item.Pages, $item.Tiles, $item.Queries, $item.Parameters)
}
