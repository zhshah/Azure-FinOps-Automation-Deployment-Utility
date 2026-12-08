# FinOps 6 - Services deep dive (FinOps Framework: Architecting & workload placement, Usage optimization, Reporting & analytics)
Start-Dashboard 'services' 'FinOps 6 - Services deep dive' '06-services-deep-dive.json'
Add-Page 'overview' 'All services'
$categoryPages = [ordered]@{
    compute    = @('Compute', "ServiceCategory == 'Compute'", 'Virtual machines, scale sets, Kubernetes node pools, container and serverless compute.')
    storage    = @('Storage', "ServiceCategory == 'Storage'", 'Storage accounts, disks, files and backup storage: capacity, transactions and data retrieval.')
    networking = @('Networking', "ServiceCategory == 'Networking'", 'Private endpoints, NAT gateways, load balancers, public IP addresses, DNS and data transfer.')
    databases  = @('Databases', "ServiceCategory == 'Databases'", 'Azure SQL, Cosmos DB, PostgreSQL, MySQL and caches.')
    analytics  = @('Analytics & data', "ServiceCategory in ('Analytics', 'Integration')", 'Microsoft Fabric capacity, Data Factory, Databricks, Synapse, Event Hubs and other data services.')
    web        = @('Web, apps & developer', "ServiceCategory in ('Web', 'Containers', 'Developer Tools', 'Mobile', 'Internet of Things', 'Media')", 'App Service, Static Web Apps, Functions, API Management, communication and developer services.')
    platform   = @('Management & security', "ServiceCategory in ('Management and Governance', 'Security', 'Identity', 'Multicloud', 'Migration', 'Other')", 'Monitoring, Log Analytics, Defender for Cloud, Key Vault, identity and other platform services.')
}
foreach ($key in $categoryPages.Keys) { Add-Page $key $categoryPages[$key][0] }
Add-Page 'category' 'Any category'
Add-StandardFilters -Months 3
Add-QueryParameter -Name 'focusCategory' -Label 'Category' -Selection 'scalar' -Default 'query-result' -ValueColumn 'ServiceCategory' -Pages @('category') -Description 'Service category shown on the Any category page.' -Query @'
let categoryCosts = Costs()
| where ChargePeriodStart >= ago(400d)
| summarize Cost = sum(EffectiveCost) by ServiceCategory = iff(isempty(ServiceCategory), 'Other', ServiceCategory);
categoryCosts
| union (print ServiceCategory = 'Compute', Cost = real(null) | where toscalar(categoryCosts | count) == 0)
| order by Cost desc nulls last
| project ServiceCategory
'@

#region All services
Add-Note 'overview' @(0, 0, 24, 2) '**All services** - the service catalog behind your spend: categories, services, how each develops and what it is billed by. Each page that follows looks at one family of services (**Any category** shows the category chosen in the Category filter).'

Add-Tile 'overview' 'Daily cost by service category' 'stackedarea' @(0, 2, 16, 9) -Options (New-ChartOptions 'Day' @('Cost') @('ServiceCategory') -CrossFilter @{ ServiceCategory = 'serviceCategories' }) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by Day, ServiceCategory
| order by Day asc
'@

Add-Tile 'overview' 'Services by category' 'pie' @(16, 2, 8, 9) -Options (New-PieOptions 'ServiceCategory' 'Services' -CrossFilter @{ ServiceCategory = 'serviceCategories' }) -Description 'Number of services used in each category.' -Query @'
CostsInPeriod
| summarize Services = dcount(ServiceName) by ServiceCategory
| order by Services desc
'@

Add-Tile 'overview' 'Service catalog' 'table' @(0, 11, 24, 12) -Options (New-TableOptions (@(New-ChangeRules 'catalog') + @(New-ValueRule 'catalog/cost' 'table' 'Cost' 'blue')) -CrossFilter @{ ServiceName = 'services' }) `
    -Description 'Change: last 30 days against the 30 days before.' -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let total = toscalar(CostsInPeriod | summarize sum(EffectiveCost));
let recent = CostsInScope | where Day > latestDay - 60d | summarize Last30 = sumif(EffectiveCost, Day > latestDay - 30d), Previous30 = sumif(EffectiveCost, Day <= latestDay - 30d) by ServiceName;
CostsInPeriod
| summarize Cost = sum(EffectiveCost), Resources = dcount(ResourceId), Meters = dcount(Meter), Regions = dcount(Region), Subscriptions = dcount(Subscription) by ServiceCategory, ServiceName
| join kind=leftouter recent on ServiceName
| project ServiceCategory, ServiceName, Cost = round(Cost, 2), SharePercent = iff(coalesce(total, 0.0) == 0, real(null), round(Cost * 100.0 / total, 1)),
    ChangePercent = iff(coalesce(Previous30, 0.0) == 0, real(null), round((Last30 - Previous30) * 100.0 / Previous30, 1)), Resources, Meters, Regions, Subscriptions
| order by Cost desc
'@
#endregion

function Add-ServicePage([string] $Page, [string] $Name, [string] $Filter, [string] $About) {
    # One family of services: KPIs, daily cost by service, regions, meters with usage and unit prices, and resources.
    Add-Note $Page @(0, 0, 24, 2) "**$Name** - $About Usage quantities and effective unit prices per meter show what drives the cost."
    Add-Tile $Page "$Name summary" 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6 -Rules @(
            (New-ConditionRule "$Page/kpi/up" 'multistat' 'Trend' '==' 'up' 'red' 'arrowUp' 'Growing' $null),
            (New-ConditionRule "$Page/kpi/down" 'multistat' 'Trend' '==' 'down' 'green' 'arrowDown' 'Shrinking' $null))) -Query ((@'
{{CURRENCY}}
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let inPeriod = coalesce(toscalar(CostsInPeriod | where {{FILTER}} | summarize sum(EffectiveCost)), 0.0);
let total = coalesce(toscalar(CostsInPeriod | summarize sum(EffectiveCost)), 0.0);
let last30 = coalesce(toscalar(CostsInScope | where {{FILTER}} | where Day > latestDay - 30d | summarize sum(EffectiveCost)), 0.0);
let previous30 = coalesce(toscalar(CostsInScope | where {{FILTER}} | where Day <= latestDay - 30d and Day > latestDay - 60d | summarize sum(EffectiveCost)), 0.0);
let change = iff(previous30 == 0, real(null), (last30 - previous30) * 100.0 / previous30);
let serviceCount = toscalar(CostsInPeriod | where {{FILTER}} | summarize dcount(ServiceName));
let resourceCount = toscalar(CostsInPeriod | where {{FILTER}} | where isnotempty(ResourceId) | summarize dcount(ResourceId));
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Cost in period', 2, 'Share of total', 3, 'Last 30 days', 4, 'Change vs previous 30 days', 5, 'Services', 6, 'Resources']
| extend Value = case(
    SortOrder == 1, money(inPeriod),
    SortOrder == 2, iff(total == 0, '-', strcat(tostring(round(inPeriod * 100.0 / total, 1)), '%')),
    SortOrder == 3, money(last30),
    SortOrder == 4, iff(isnull(change), '-', strcat(iff(change > 0, '+', ''), tostring(round(change, 1)), '%')),
    SortOrder == 5, tostring(serviceCount),
    tostring(resourceCount))
| extend Trend = case(SortOrder != 4 or isnull(change), 'none', change > 5, 'up', change < -5, 'down', 'flat')
| order by SortOrder asc
| project Label, Value, Trend
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{FILTER}}', $Filter))

    Add-Tile $Page "Daily $($Name.ToLowerInvariant()) cost by service" 'stackedarea' @(0, 6, 16, 9) -Options (New-ChartOptions 'Day' @('Cost') @('ServiceName') -CrossFilter @{ ServiceName = 'services' }) -Query (@'
CostsInPeriod
| where {{FILTER}}
| summarize Cost = round(sum(EffectiveCost), 2) by Day, ServiceName
| order by Day asc
'@).Replace('{{FILTER}}', $Filter)

    Add-Tile $Page 'Cost by region' 'pie' @(16, 6, 8, 9) -Options (New-PieOptions 'Region' 'Cost' -CrossFilter @{ Region = 'regions' }) -Query (@'
CostsInPeriod
| where {{FILTER}}
| summarize Cost = round(sum(EffectiveCost), 2) by Region
| where Cost > 0
| top 10 by Cost
'@).Replace('{{FILTER}}', $Filter)

    Add-Tile $Page 'Meters, usage and unit prices' 'table' @(0, 15, 24, 9) -Options (New-TableOptions @((New-ValueRule "$Page/meters" 'table' 'Cost' 'blue'))) `
        -Description 'Usage: consumed quantity in the meter''s unit. Effective unit price = cost / usage.' -Query (@'
CostsInPeriod
| where {{FILTER}}
| summarize Usage = sum(Usage), Cost = sum(EffectiveCost), UsageUnit = take_any(UsageUnit), Resources = dcount(ResourceId), Days = dcount(Day) by ServiceName, MeterCategory, Meter
| top 50 by Cost
| project ServiceName, MeterCategory, Meter, Usage = round(Usage, 3), UsageUnit, EffectiveUnitPrice = iff(Usage == 0, real(null), round(Cost / Usage, 6)), Cost = round(Cost, 2), Resources, Days
'@).Replace('{{FILTER}}', $Filter)

    Add-Tile $Page 'Resources' 'table' @(0, 24, 16, 10) -Options (New-TableOptions @((New-ValueRule "$Page/resources" 'table' 'Cost' 'warm')) -CrossFilter @{ ResourceGroup = 'resourceGroups' }) -Query (@'
CostsInPeriod
| where {{FILTER}}
| where isnotempty(ResourceId)
| summarize Cost = sum(EffectiveCost), Days = dcount(Day), Resource = take_any(Resource), ResourceType = take_any(ResourceTypeName), ResourceGroup = take_any(ResourceGroup),
    Subscription = take_any(Subscription), Region = take_any(Region), Meters = dcount(Meter) by ResourceId
| top 30 by Cost
| project Resource, ResourceType, ResourceGroup, Subscription, Region, Meters, Cost = round(Cost, 2), DailyAverage = round(Cost / max_of(Days, 1), 2), Portal = strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview')
'@).Replace('{{FILTER}}', $Filter)

    Add-Tile $Page 'Cost by meter category' 'bar' @(16, 24, 8, 10) -Options (New-ChartOptions 'MeterCategory' @('Cost') $null -HideLegend) -Query (@'
CostsInPeriod
| where {{FILTER}}
| summarize Cost = round(sum(EffectiveCost), 2) by MeterCategory
| where Cost > 0
| top 10 by Cost
'@).Replace('{{FILTER}}', $Filter)
}

foreach ($key in $categoryPages.Keys) { Add-ServicePage $key $categoryPages[$key][0] $categoryPages[$key][1] $categoryPages[$key][2] }
Add-ServicePage 'category' 'Selected category' 'ServiceCategory == focusCategory' 'the service category chosen in the **Category** filter.'
