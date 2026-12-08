# FinOps 8 - Governance & data quality (FinOps Framework: Data ingestion, Policy & governance, FinOps practice operations)
Start-Dashboard 'governance' 'FinOps 8 - Governance & data quality' '08-governance-data-quality.json'
Add-Page 'quality' 'Data quality'
Add-Page 'policy' 'Policy & governance'
Add-Page 'lifecycle' 'Resource lifecycle'
Add-Page 'hub' 'FinOps hub'
Add-StandardFilters -Months 3
Add-QueryParameter -Name 'allowedRegions' -Label 'Allowed regions' -ValueColumn 'Region' -Pages @('policy') `
    -Description 'Regions your policy allows. Costs in other regions are flagged. All = every region allowed.' -Query @'
Costs()
| where ChargePeriodStart >= ago(400d)
| where isnotempty(RegionName)
| summarize Cost = sum(EffectiveCost) by Region = RegionName
| order by Cost desc
| project Region
'@

#region Data quality
Add-Note 'quality' @(0, 0, 24, 2) '**Data quality** - is the cost data complete and current? Freshness, coverage per subscription, completeness of the FOCUS columns used for allocation and reporting, and the loads into Microsoft Fabric. Freshness and loads ignore the filters.'

Add-Tile 'quality' 'Data freshness' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6 -Rules @(
        (New-ConditionRule 'freshness/stale' 'multistat' 'Status' '==' 'stale' 'red' 'warning' 'Data is more than 3 days old' $null),
        (New-ConditionRule 'freshness/ok' 'multistat' 'Status' '==' 'fresh' 'green' 'completed' 'Data is current' $null))) -Query @'
let latestCharge = toscalar(Costs() | summarize max(ChargePeriodStart));
let latestLoad = toscalar(Costs() | summarize max(x_IngestionTime));
let months = toscalar(Costs() | summarize dcount(startofmonth(ChargePeriodStart)));
let rows = toscalar(Costs() | count);
let scopes = toscalar(Costs() | summarize dcount(SubAccountId));
let ageDays = iff(isnull(latestCharge), long(null), datetime_diff('day', now(), latestCharge));
datatable(SortOrder: int, Label: string)[1, 'Latest cost date', 2, 'Days since latest cost', 3, 'Last data load (UTC)', 4, 'Months of data', 5, 'Cost rows', 6, 'Subscriptions with data']
| extend Value = case(
    SortOrder == 1, iff(isnull(latestCharge), '-', format_datetime(latestCharge, 'yyyy-MM-dd')),
    SortOrder == 2, iff(isnull(ageDays), '-', tostring(ageDays)),
    SortOrder == 3, iff(isnull(latestLoad), '-', format_datetime(latestLoad, 'yyyy-MM-dd HH:mm')),
    SortOrder == 4, tostring(months),
    SortOrder == 5, tostring(rows),
    tostring(scopes))
| extend Status = case(SortOrder != 2, 'none', isnull(ageDays) or ageDays > 3, 'stale', 'fresh')
| order by SortOrder asc
| project Label, Value, Status
'@

Add-Tile 'quality' 'Column completeness (% of cost)' 'table' @(0, 6, 10, 9) -Options (New-TableOptions @(
        (New-ConditionRule 'completeness/good' 'table' 'Status' '==' 'Good' 'green' 'completed' 'Good' 'Status'),
        (New-ConditionRule 'completeness/review' 'table' 'Status' '==' 'Review' 'yellow' 'warning' 'Review' 'Status'),
        (New-ConditionRule 'completeness/poor' 'table' 'Status' '==' 'Poor' 'red' 'critical' 'Poor' 'Status'))) `
    -Description 'Share of cost with a value in the columns that allocation, showback and optimization rely on.' -Query @'
CostsInPeriod
| summarize Total = sum(abs(EffectiveCost)),
    WithResource = sumif(abs(EffectiveCost), isnotempty(ResourceId)),
    WithRegion = sumif(abs(EffectiveCost), Region != '(no region)'),
    WithGroup = sumif(abs(EffectiveCost), ResourceGroup != '(no resource group)'),
    WithTags = sumif(abs(EffectiveCost), coalesce(array_length(bag_keys(Tags)), 0) > 0),
    WithCategory = sumif(abs(EffectiveCost), ServiceCategory != 'Other'),
    WithMeter = sumif(abs(EffectiveCost), Meter != '(no meter)'),
    WithListCost = sumif(abs(EffectiveCost), ListCost != 0 or EffectiveCost == 0),
    WithQuantity = sumif(abs(EffectiveCost), Usage > 0)
| mv-expand Column = pack_array('Resource ID', 'Region', 'Resource group', 'Tags', 'Service category', 'Meter', 'List cost', 'Usage quantity') to typeof(string),
    Covered = pack_array(WithResource, WithRegion, WithGroup, WithTags, WithCategory, WithMeter, WithListCost, WithQuantity) to typeof(real)
| project Column, CoveragePercent = iff(Total == 0, real(null), round(Covered * 100.0 / Total, 1))
| extend Status = case(isnull(CoveragePercent), 'n/a', CoveragePercent >= 95, 'Good', CoveragePercent >= 80, 'Review', 'Poor')
'@

Add-Tile 'quality' 'Coverage by subscription' 'table' @(10, 6, 14, 9) -Options (New-TableOptions @(
        (New-ConditionRule 'coverage/gap' 'table' 'DaysMissing' '>' '0' 'yellow' 'warning' 'Days without cost' 'DaysMissing')) -CrossFilter @{ Subscription = 'subscriptions' }) `
    -Description 'Days missing: days between the first and latest cost date without any cost row.' -Query @'
CostsInScope
| summarize FirstDay = min(Day), LatestDay = max(Day), Days = dcount(Day), Rows = count(), Cost = round(sum(EffectiveCost), 2), Versions = make_set(x_SourceVersion), LastLoad = max(x_IngestionTime) by Subscription
| project Subscription, FirstDay = format_datetime(FirstDay, 'yyyy-MM-dd'), LatestDay = format_datetime(LatestDay, 'yyyy-MM-dd'), Days,
    DaysMissing = toint((LatestDay - FirstDay) / 1d) + 1 - Days, Rows, Cost, FocusVersions = strcat_array(Versions, ', '), LastLoad = format_datetime(LastLoad, 'yyyy-MM-dd HH:mm')
| order by Cost desc
'@

Add-Tile 'quality' 'Rows loaded per day (last 30 days)' 'stackedcolumn' @(0, 15, 12, 8) -Options (New-ChartOptions 'LoadDay' @('Rows') @('Subscription')) -Query @'
Costs()
| where x_IngestionTime > ago(30d)
| summarize Rows = count() by LoadDay = startofday(x_IngestionTime), Subscription = iff(isempty(SubAccountName), '(billing account)', SubAccountName)
| order by LoadDay asc
'@

Add-Tile 'quality' 'Rows by month and subscription' 'table' @(12, 15, 12, 8) -Options (New-TableOptions) -Query @'
CostsInScope
| summarize Rows = count(), Days = dcount(Day), Cost = round(sum(EffectiveCost), 2), LastLoad = max(x_IngestionTime) by Month = format_datetime(Month, 'yyyy-MM'), Subscription
| extend LastLoad = format_datetime(LastLoad, 'yyyy-MM-dd HH:mm')
| order by Month desc, Cost desc
'@
#endregion

#region Policy & governance
Add-Note 'policy' @(0, 0, 24, 2) '**Policy & governance** - where and what is deployed: costs by region against the **Allowed regions** filter, resource types in use, charge categories and Marketplace purchases.'

Add-Tile 'policy' 'Governance summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5 -Rules @(
        (New-ConditionRule 'policy/outside' 'multistat' 'Status' '==' 'bad' 'red' 'critical' 'Cost outside allowed regions' $null))) -Query ((@'
{{CURRENCY}}
let allowed = iff(isempty(allowedRegions), dynamic([]), allowedRegions);
let regional = CostsInPeriod | extend Allowed = array_length(allowed) == 0 or Region in (allowed) or Region in ('Global', '(no region)', 'Unassigned');
let outside = coalesce(toscalar(regional | where not(Allowed) | summarize sum(EffectiveCost)), 0.0);
let outsideResources = toscalar(regional | where not(Allowed) and isnotempty(ResourceId) | summarize dcount(ResourceId));
let regionCount = toscalar(CostsInPeriod | summarize dcount(Region));
let typeCount = toscalar(CostsInPeriod | summarize dcount(ResourceTypeName));
let marketplace = coalesce(toscalar(CostsInPeriod | where isnotempty(PublisherName) and PublisherName !has 'Microsoft' | summarize sum(EffectiveCost)), 0.0);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Cost outside allowed regions', 2, 'Resources outside allowed regions', 3, 'Regions in use', 4, 'Resource types in use', 5, 'Marketplace and third-party spend']
| extend Value = case(SortOrder == 1, money(outside), SortOrder == 2, tostring(outsideResources), SortOrder == 3, tostring(regionCount), SortOrder == 4, tostring(typeCount), money(marketplace))
| extend Status = iff(SortOrder in (1, 2) and outside > 0, 'bad', 'none')
| order by SortOrder asc
| project Label, Value, Status
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'policy' 'Cost by region and policy status' 'table' @(0, 6, 12, 9) -Options (New-TableOptions @(
        (New-ConditionRule 'regions/denied' 'table' 'Status' '==' 'Not allowed' 'red' 'critical' 'Not allowed' 'Status'),
        (New-ConditionRule 'regions/allowed' 'table' 'Status' '==' 'Allowed' 'green' 'completed' 'Allowed' 'Status')) -CrossFilter @{ Region = 'regions' }) -Query @'
let allowed = iff(isempty(allowedRegions), dynamic([]), allowedRegions);
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2), Resources = dcount(ResourceId), Subscriptions = dcount(Subscription), Services = dcount(ServiceName) by Region
| extend Status = iff(array_length(allowed) == 0 or Region in (allowed) or Region in ('Global', '(no region)', 'Unassigned'), 'Allowed', 'Not allowed')
| order by Cost desc
'@

Add-Tile 'policy' 'Charges by category and class' 'pie' @(12, 6, 12, 9) -Options (New-PieOptions 'Charge' 'Cost') -Description 'Usage, purchases, taxes, credits, adjustments and corrections.' -Query @'
CostsInPeriod
| summarize Cost = round(sum(abs(EffectiveCost)), 2) by Charge = strcat(iff(isempty(ChargeCategory), '(none)', ChargeCategory), iff(isempty(ChargeClass), '', strcat(' (', ChargeClass, ')')))
| where Cost > 0
'@

Add-Tile 'policy' 'Resource types in use' 'table' @(0, 15, 24, 10) -Options (New-TableOptions @((New-ValueRule 'policy/types' 'table' 'Cost' 'blue'))) -Query @'
CostsInPeriod
| where isnotempty(ResourceId)
| summarize Resources = dcount(ResourceId), Cost = round(sum(EffectiveCost), 2), Regions = make_set(Region, 5), Subscriptions = dcount(Subscription), ArmType = take_any(tostring(column_ifexists('x_ResourceType', ''))) by ResourceType = ResourceTypeName
| project ResourceType, ArmType, Resources, Cost, CostPerResource = round(Cost / max_of(Resources, 1), 2), Regions = strcat_array(Regions, ', '), Subscriptions
| order by Cost desc
'@
#endregion

#region Resource lifecycle
Add-Note 'lifecycle' @(0, 0, 24, 2) '**Resource lifecycle** - new spend (resources billed for the first time in the last 30 days) and resources that stopped billing (deleted, deallocated or stopped) in the last 60 days. Ignores the time range.'

Add-Tile 'lifecycle' 'New resources (first cost in the last 30 days)' 'table' @(0, 2, 24, 10) -Options (New-TableOptions @((New-ValueRule 'lifecycle/new' 'table' 'CostSinceStart' 'warm'))) -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
CostsInScope
| where isnotempty(ResourceId)
| summarize FirstDay = min(Day), LastDay = max(Day), Cost = sum(EffectiveCost), Resource = take_any(Resource), ResourceType = take_any(ResourceTypeName), ResourceGroup = take_any(ResourceGroup), Subscription = take_any(Subscription) by ResourceId
| where FirstDay > latestDay - 30d
| project Resource, ResourceType, ResourceGroup, Subscription, FirstDay = format_datetime(FirstDay, 'yyyy-MM-dd'), CostSinceStart = round(Cost, 2),
    DailyAverage = round(Cost / max_of(toint((LastDay - FirstDay) / 1d) + 1, 1), 2), Portal = strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview')
| order by CostSinceStart desc
| take 100
'@

Add-Tile 'lifecycle' 'Resources that stopped billing (last 60 days)' 'table' @(0, 12, 24, 10) -Options (New-TableOptions) -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
CostsInScope
| where isnotempty(ResourceId)
| summarize FirstDay = min(Day), LastDay = max(Day), Cost = sum(EffectiveCost), Resource = take_any(Resource), ResourceType = take_any(ResourceTypeName), ResourceGroup = take_any(ResourceGroup), Subscription = take_any(Subscription) by ResourceId
| where LastDay < latestDay - 2d and LastDay >= latestDay - 60d
| project Resource, ResourceType, ResourceGroup, Subscription, FirstDay = format_datetime(FirstDay, 'yyyy-MM-dd'), LastDay = format_datetime(LastDay, 'yyyy-MM-dd'), TotalCost = round(Cost, 2)
| order by LastDay desc, TotalCost desc
| take 100
'@

Add-Tile 'lifecycle' 'Active resources per week' 'column' @(0, 22, 24, 8) -Options (New-ChartOptions 'Week' @('Resources') $null -HideLegend) -Description 'Resources with cost in each week (weeks start on Sunday).' -Query @'
CostsInScope
| where isnotempty(ResourceId)
| summarize Resources = dcount(ResourceId) by Week = startofweek(Day)
| order by Week asc
'@
#endregion

#region FinOps hub
Add-Note 'hub' @(0, 0, 24, 2) '**FinOps hub** - what the hub has loaded into Microsoft Fabric and how it is configured. Prices, reservation transactions and commitment discount usage need Cost Management exports at billing account level (Enterprise Agreement or Microsoft Customer Agreement).'

Add-Tile 'hub' 'Hub datasets' 'table' @(0, 2, 24, 7) -Options (New-TableOptions @(
        (New-ConditionRule 'hub/loaded' 'table' 'Status' '==' 'Loaded' 'green' 'completed' 'Loaded' 'Status'))) -Query @'
union
    (Costs() | summarize Rows = count(), Latest = max(x_IngestionTime) | extend Dataset = 'Costs (FOCUS cost and usage)', SortOrder = 1),
    (Recommendations() | summarize Rows = count(), Latest = max(x_IngestionTime) | extend Dataset = 'Recommendations (Azure Advisor and Resource Graph)', SortOrder = 2),
    (Prices() | summarize Rows = count(), Latest = max(todatetime(column_ifexists('x_IngestionTime', datetime(null)))) | extend Dataset = 'Prices (price sheet)', SortOrder = 3),
    (Transactions() | summarize Rows = count(), Latest = max(todatetime(column_ifexists('x_IngestionTime', datetime(null)))) | extend Dataset = 'Transactions (reservation purchases and refunds)', SortOrder = 4),
    (CommitmentDiscountUsage() | summarize Rows = count(), Latest = max(todatetime(column_ifexists('x_IngestionTime', datetime(null)))) | extend Dataset = 'Commitment discount usage', SortOrder = 5)
| order by SortOrder asc
| project Dataset, Rows, LatestLoad = iff(isnull(Latest), '-', format_datetime(Latest, 'yyyy-MM-dd HH:mm')), Status = iff(Rows > 0, 'Loaded', 'No data (needs billing account exports)')
'@

Add-Tile 'hub' 'Hub settings' 'table' @(0, 9, 12, 7) -Options (New-TableOptions) -Query @'
database('Ingestion').HubSettings
| project Version = tostring(version), Retention = tostring(retention)
| extend Settings = parse_json(Retention)
| project Setting = pack_array('FinOps hub version', 'Raw data retention (days)', 'Final data retention (months)', 'Ingestion files retention (months)', 'Export files retention (days)'),
    Value = pack_array(Version, tostring(Settings.raw.days), tostring(Settings.final.months), tostring(Settings.ingestion.months), tostring(Settings.msexports.days))
| mv-expand Setting to typeof(string), Value to typeof(string)
'@

Add-Tile 'hub' 'Recommendations loaded per day' 'column' @(12, 9, 12, 7) -Options (New-ChartOptions 'LoadDay' @('Recommendations') @('Source') -HideLegend) -Query @'
Recommendations()
| summarize Recommendations = dcount(x_RecommendationId) by LoadDay = startofday(x_IngestionTime), Source = iff(isempty(x_SourceName), 'FinOps hub', x_SourceName)
| order by LoadDay asc
'@
#endregion
