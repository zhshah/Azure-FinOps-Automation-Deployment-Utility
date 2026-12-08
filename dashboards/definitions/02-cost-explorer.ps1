# FinOps 2 - Cost explorer (FinOps Framework: Reporting & analytics, Data ingestion)
Start-Dashboard 'explorer' 'FinOps 2 - Cost explorer' '02-cost-explorer.json'
Add-Page 'explore' 'Explore'
Add-Page 'resources' 'Resources'
Add-Page 'details' 'Resource details'
Add-Page 'meters' 'Meters & prices'
Add-StandardFilters -Months 3
Add-StaticParameter -Name 'groupBy' -Label 'Group by' -Description 'Dimension used to group costs on the Explore page.' -Default 'Service' -Pages @('explore') -Values @(
    'Subscription', 'Subscription', 'Resource group', 'Resource group', 'Region', 'Region', 'Service category', 'Service category', 'Service', 'Service',
    'Resource type', 'Resource type', 'Resource', 'Resource', 'Meter category', 'Meter category', 'Meter', 'Meter', 'Pricing model', 'Pricing model',
    'Charge category', 'Charge category', 'Publisher', 'Publisher', 'Tag value (selected tag)', 'Tag value')
Add-StaticParameter -Name 'granularity' -Label 'Granularity' -Description 'Time buckets of the cost-over-time chart.' -Default 'Day' -Pages @('explore') -Values @('Daily', 'Day', 'Weekly', 'Week', 'Monthly', 'Month')
Add-StaticParameter -Name 'topN' -Label 'Top' -Kind 'int' -Description 'Number of groups shown separately; the rest is combined as Other.' -Default 10 -Pages @('explore') -Values @('5', 5, '10', 10, '15', 15, '25', 25)
Add-FreeTextParameter -Name 'searchText' -Label 'Search resources' -Kind 'string' -Default '' -Pages @('resources') -Description 'Part of a resource name, resource group or resource ID.'
Add-QueryParameter -Name 'selectedResource' -Label 'Resource' -Selection 'scalar' -Default 'query-result' -ValueColumn 'ResourceId' -LabelColumn 'Label' -Pages @('details') `
    -Description 'Resource shown on the Resource details page (or drill through from the Resources table).' -Query @'
let resourceCosts = Costs()
| where ChargePeriodStart >= ago(400d)
| where isnotempty(ResourceId)
| extend Subscription = iff(isempty(SubAccountName), '(billing account)', SubAccountName)
| extend ResourceGroup = iff(isempty(x_ResourceGroupName), '(no resource group)', tolower(x_ResourceGroupName))
| where isempty(subscriptions) or array_length(subscriptions) == 0 or Subscription in (subscriptions)
| where isempty(resourceGroups) or array_length(resourceGroups) == 0 or ResourceGroup in (resourceGroups)
| summarize Cost = sum(EffectiveCost), RecentCost = sumif(EffectiveCost, ChargePeriodStart >= ago(92d)), Name = take_any(ResourceName), Group = take_any(ResourceGroup) by ResourceId
| order by RecentCost desc, Cost desc
| take 300;
resourceCosts
| union (print ResourceId = '(none)', Cost = real(null), RecentCost = real(null), Name = '(no resource cost data yet)', Group = '' | where toscalar(resourceCosts | count) == 0)
| order by RecentCost desc nulls last, Cost desc nulls last
| project ResourceId, Label = iff(isempty(Group), Name, strcat(iff(isempty(Name), ResourceId, Name), ' (', Group, ')'))
'@

$groupExpression = @'
| extend Group = case(
    groupBy == 'Subscription', Subscription,
    groupBy == 'Resource group', ResourceGroup,
    groupBy == 'Region', Region,
    groupBy == 'Service category', ServiceCategory,
    groupBy == 'Service', ServiceName,
    groupBy == 'Resource type', ResourceTypeName,
    groupBy == 'Resource', Resource,
    groupBy == 'Meter category', MeterCategory,
    groupBy == 'Meter', Meter,
    groupBy == 'Pricing model', PricingModel,
    groupBy == 'Charge category', iff(isempty(ChargeCategory), '(none)', ChargeCategory),
    groupBy == 'Publisher', iff(isempty(PublisherName), '(none)', PublisherName),
    groupBy == 'Tag value', iff(isempty(tostring(Tags[tagKey])), '(not tagged)', tostring(Tags[tagKey])),
    ServiceName)
'@

#region Explore
Add-Note 'explore' @(0, 0, 24, 2) '**Explore** - choose **Group by** (any cost dimension), **Granularity** and **Top** above; all filters apply. The table compares each group with the previous period of the same length.'

Add-Tile 'explore' 'Summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5) -Query ((@'
{{CURRENCY}}
let grouped = CostsInPeriod {{GROUP}};
let total = coalesce(toscalar(grouped | summarize sum(EffectiveCost)), 0.0);
let dayCount = toscalar(grouped | summarize dcount(Day));
let groupCount = toscalar(grouped | summarize dcount(Group));
let leader = grouped | summarize Cost = sum(EffectiveCost) by Group | top 1 by Cost;
let leaderName = coalesce(toscalar(leader | project Group), '-');
let leaderCost = coalesce(toscalar(leader | project Cost), 0.0);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Cost', 2, 'Daily average', 3, 'Groups', 4, 'Largest group', 5, 'Largest group share']
| extend Label = iff(SortOrder == 3, strcat(groupBy, ' count'), Label)
| extend Value = case(
    SortOrder == 1, money(total),
    SortOrder == 2, money(iff(dayCount > 0, total / dayCount, real(null))),
    SortOrder == 3, tostring(groupCount),
    SortOrder == 4, leaderName,
    iff(total == 0, '-', strcat(tostring(round(leaderCost * 100.0 / total, 1)), '%')))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{GROUP}}', $groupExpression))

Add-Tile 'explore' 'Cost over time by group' 'stackedcolumn' @(0, 6, 16, 10) -Options (New-ChartOptions 'Period' @('Cost') @('Group')) -Query (@'
let topGroups = CostsInPeriod {{GROUP}} | summarize Cost = sum(EffectiveCost) by Group | top topN by Cost | project Group;
CostsInPeriod
{{GROUP}}
| extend Group = iff(Group in (topGroups), Group, 'Other')
| extend Period = case(granularity == 'Month', Month, granularity == 'Week', startofweek(Day), Day)
| summarize Cost = round(sum(EffectiveCost), 2) by Period, Group
| order by Period asc, Group asc
'@).Replace('{{GROUP}}', $groupExpression)

Add-Tile 'explore' 'Share by group' 'pie' @(16, 6, 8, 10) -Options (New-PieOptions 'Group' 'Cost') -Query (@'
let topGroups = CostsInPeriod {{GROUP}} | summarize Cost = sum(EffectiveCost) by Group | top topN by Cost | project Group;
CostsInPeriod
{{GROUP}}
| extend Group = iff(Group in (topGroups), Group, 'Other')
| summarize Cost = round(sum(EffectiveCost), 2) by Group
| where Cost > 0
| order by Cost desc
'@).Replace('{{GROUP}}', $groupExpression)

Add-Tile 'explore' 'Breakdown with change vs previous period' 'table' @(0, 16, 24, 10) -Options (New-TableOptions (@(New-ChangeRules 'explore') + @(New-ValueRule 'explore/cost' 'table' 'Cost' 'blue'))) `
    -Description 'Previous period: the same number of days directly before the selected time range.' -Query (@'
let periodLength = _endTime - _startTime;
let current = CostsInPeriod {{GROUP}}
    | summarize Cost = sum(EffectiveCost), Resources = dcount(ResourceId), Services = dcount(ServiceName), FirstDay = min(Day), LastDay = max(Day) by Group;
let total = toscalar(current | summarize sum(Cost));
let previous = CostsInScope
    | where ChargePeriodStart >= startofday(_startTime) - periodLength and ChargePeriodStart < startofday(_startTime)
    {{GROUP}}
    | summarize PreviousCost = sum(EffectiveCost) by Group;
current
| join kind=leftouter previous on Group
| extend PreviousCost = coalesce(PreviousCost, 0.0)
| project Group, Cost = round(Cost, 2), SharePercent = iff(coalesce(total, 0.0) == 0, real(null), round(Cost * 100.0 / total, 1)),
    PreviousPeriod = round(PreviousCost, 2), Change = round(Cost - PreviousCost, 2),
    ChangePercent = iff(PreviousCost == 0, real(null), round((Cost - PreviousCost) * 100.0 / PreviousCost, 1)),
    Resources, Services, FirstDay = format_datetime(FirstDay, 'yyyy-MM-dd'), LastDay = format_datetime(LastDay, 'yyyy-MM-dd')
| order by Cost desc
'@).Replace('{{GROUP}}', $groupExpression)
#endregion

#region Resources
Add-Note 'resources' @(0, 0, 24, 2) '**Resources** - every resource with cost in the time range. Type in **Search resources** to find one; select a row and choose **Drill through** to open **Resource details**. Portal opens the resource in the Azure portal.'

Add-Tile 'resources' 'Resources' 'table' @(0, 2, 24, 14) -Options (New-TableOptions @((New-ValueRule 'resources/cost' 'table' 'Cost' 'warm')) -DrillPage 'details' -DrillPairs @{ ResourceId = 'selectedResource' }) -Query @'
let total = toscalar(CostsInPeriod | summarize sum(EffectiveCost));
CostsInPeriod
| where isnotempty(ResourceId)
| where isempty(searchText) or Resource contains searchText or ResourceGroup contains searchText or ResourceId contains searchText
| summarize Cost = sum(EffectiveCost), Days = dcount(Day), LastDay = max(Day), Resource = take_any(Resource), ResourceType = take_any(ResourceTypeName), ResourceGroup = take_any(ResourceGroup),
    Subscription = take_any(Subscription), Region = take_any(Region), Service = take_any(ServiceName), Tags = take_any(Tags) by ResourceId
| top 500 by Cost
| project Resource, ResourceType, ResourceGroup, Subscription, Region, Service, Cost = round(Cost, 2), DailyAverage = round(Cost / max_of(Days, 1), 2),
    SharePercent = iff(coalesce(total, 0.0) == 0, real(null), round(Cost * 100.0 / total, 2)), LastDay = format_datetime(LastDay, 'yyyy-MM-dd'),
    Tags = tostring(Tags), Portal = strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview'), ResourceId
'@

Add-Tile 'resources' 'Top 15 resources' 'bar' @(0, 16, 12, 9) -Options (New-ChartOptions 'Resource' @('Cost') $null -HideLegend) -Query @'
CostsInPeriod
| where isnotempty(ResourceId)
| where isempty(searchText) or Resource contains searchText or ResourceGroup contains searchText or ResourceId contains searchText
| summarize Cost = round(sum(EffectiveCost), 2) by Resource = strcat(Resource, ' (', ResourceGroup, ')')
| top 15 by Cost
'@

Add-Tile 'resources' 'Resources and cost by resource type' 'table' @(12, 16, 12, 9) -Options (New-TableOptions @((New-ValueRule 'resources/types' 'table' 'Cost' 'blue'))) -Query @'
CostsInPeriod
| where isnotempty(ResourceId)
| summarize Resources = dcount(ResourceId), Cost = round(sum(EffectiveCost), 2) by ResourceType = ResourceTypeName
| extend CostPerResource = round(Cost / max_of(Resources, 1), 2)
| order by Cost desc
'@
#endregion

#region Resource details
Add-Note 'details' @(0, 0, 24, 2) '**Resource details** - pick a resource in the **Resource** filter, or drill through from the Resources page. Shows its daily cost, meters, usage, unit prices and tags.'

Add-Tile 'details' 'Resource' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 8) -Query ((@'
let costs = CostsInPeriod | where ResourceId == selectedResource;
{{CURRENCY}}
let info = costs | summarize Name = take_any(Resource), ResourceType = take_any(ResourceTypeName), ResourceGroup = take_any(ResourceGroup), Subscription = take_any(Subscription), Region = take_any(Region), Cost = sum(EffectiveCost), Days = dcount(Day), FirstDay = min(Day), LastDay = max(Day);
{{MONEY}}
info
| extend Rows = pack_array(
    pack('SortOrder', 1, 'Label', 'Resource', 'Value', Name),
    pack('SortOrder', 2, 'Label', 'Type', 'Value', ResourceType),
    pack('SortOrder', 3, 'Label', 'Resource group', 'Value', ResourceGroup),
    pack('SortOrder', 4, 'Label', 'Subscription', 'Value', Subscription),
    pack('SortOrder', 5, 'Label', 'Region', 'Value', Region),
    pack('SortOrder', 6, 'Label', 'Cost in period', 'Value', money(Cost)),
    pack('SortOrder', 7, 'Label', 'Daily average', 'Value', money(Cost / max_of(Days, 1))),
    pack('SortOrder', 8, 'Label', 'Days with cost', 'Value', strcat(Days, ' (', format_datetime(FirstDay, 'yyyy-MM-dd'), ' to ', format_datetime(LastDay, 'yyyy-MM-dd'), ')')))
| mv-expand Row = Rows
| project SortOrder = toint(Row.SortOrder), Label = tostring(Row.Label), Value = tostring(Row.Value)
| where isnotempty(Value)
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'details' 'Daily cost by meter' 'stackedcolumn' @(0, 6, 16, 9) -Options (New-ChartOptions 'Day' @('Cost') @('Meter')) -Query @'
CostsInPeriod
| where ResourceId == selectedResource
| summarize Cost = round(sum(EffectiveCost), 4) by Day, Meter
| order by Day asc, Meter asc
'@

Add-Tile 'details' 'Cost by meter' 'pie' @(16, 6, 8, 9) -Options (New-PieOptions 'Meter' 'Cost') -Query @'
CostsInPeriod
| where ResourceId == selectedResource
| summarize Cost = round(sum(EffectiveCost), 2) by Meter
| where Cost > 0
| order by Cost desc
'@

Add-Tile 'details' 'Meters, usage and unit prices' 'table' @(0, 15, 24, 8) -Options (New-TableOptions) -Query @'
CostsInPeriod
| where ResourceId == selectedResource
| summarize Usage = sum(Usage), Cost = sum(EffectiveCost), ListCost = sum(ListCost), UsageUnit = take_any(UsageUnit), Days = dcount(Day), ListUnitPrice = max(ListUnitPrice) by MeterCategory, Meter, PricingModel
| project MeterCategory, Meter, PricingModel, Usage = round(Usage, 4), UsageUnit, EffectiveUnitPrice = iff(Usage == 0, real(null), round(Cost / Usage, 6)), ListUnitPrice = round(ListUnitPrice, 6), Cost = round(Cost, 2), ListCost = round(ListCost, 2), Days
| order by Cost desc
'@

Add-Tile 'details' 'Tags' 'table' @(0, 23, 12, 7) -Options (New-TableOptions) -Query @'
let resourceTags = CostsInPeriod
| where ResourceId == selectedResource
| summarize arg_max(ChargePeriodStart, Tags)
| mv-expand Tag = Tags
| extend TagKey = tostring(bag_keys(Tag)[0])
| project TagKey, TagValue = tostring(Tag[TagKey])
| where isnotempty(TagKey);
resourceTags
| union (print TagKey = '(no tags)', TagValue = 'The resource has no tags in the selected time range.' | where toscalar(resourceTags | count) == 0)
| order by TagKey asc
'@

Add-Tile 'details' 'Monthly cost' 'table' @(12, 23, 12, 7) -Options (New-TableOptions (New-ChangeRules 'details/monthly')) -Query @'
CostsInScope
| where ResourceId == selectedResource
| summarize Cost = sum(EffectiveCost) by Month
| order by Month asc
| extend Previous = prev(Cost)
| project Month = format_datetime(Month, 'yyyy-MM'), Cost = round(Cost, 2), ChangePercent = iff(isnull(Previous) or Previous == 0, real(null), round((Cost - Previous) * 100.0 / Previous, 1))
| order by Month desc
'@
#endregion

#region Meters & prices
Add-Note 'meters' @(0, 0, 24, 2) '**Meters & prices** - what is billed: meter categories and meters with usage quantities, effective and list unit prices. A rising effective unit price with flat usage points to a price change or a lost discount.'

Add-Tile 'meters' 'Meters' 'table' @(0, 2, 24, 12) -Options (New-TableOptions @((New-ValueRule 'meters/cost' 'table' 'Cost' 'blue'))) -Query @'
let total = toscalar(CostsInPeriod | summarize sum(EffectiveCost));
CostsInPeriod
| summarize Usage = sum(Usage), Cost = sum(EffectiveCost), ListCost = sum(ListCost), UsageUnit = take_any(UsageUnit), Resources = dcount(ResourceId), Service = take_any(ServiceName) by MeterCategory, Meter
| top 200 by Cost
| project MeterCategory, Meter, Service, Usage = round(Usage, 3), UsageUnit, EffectiveUnitPrice = iff(Usage == 0, real(null), round(Cost / Usage, 6)),
    ListUnitPrice = iff(Usage == 0, real(null), round(ListCost / Usage, 6)), Cost = round(Cost, 2), SharePercent = iff(coalesce(total, 0.0) == 0, real(null), round(Cost * 100.0 / total, 2)), Resources
'@

Add-Tile 'meters' 'Top 10 meter categories' 'bar' @(0, 14, 12, 9) -Options (New-ChartOptions 'MeterCategory' @('Cost') $null -HideLegend) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by MeterCategory
| where Cost > 0
| top 10 by Cost
'@

Add-Tile 'meters' 'Daily cost of the top 5 meters' 'timechart' @(12, 14, 12, 9) -Options (New-ChartOptions 'Day' @('Cost') @('Meter')) -Query @'
let topMeters = CostsInPeriod | summarize Cost = sum(EffectiveCost) by Meter | top 5 by Cost | project Meter;
CostsInPeriod
| where Meter in (topMeters)
| summarize Cost = round(sum(EffectiveCost), 2) by Day, Meter
| order by Day asc
'@
#endregion
