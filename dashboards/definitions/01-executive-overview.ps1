# FinOps 1 - Executive overview (FinOps Framework: Reporting & analytics, Forecasting, KPIs & benchmarking)
Start-Dashboard 'executive' 'FinOps 1 - Executive overview' '01-executive-overview.json'
Add-Page 'overview' 'Overview'
Add-Page 'trends' 'Trends'
Add-Page 'scorecard' 'FinOps scorecard'
Add-StandardFilters -Months 3
Add-RecommendationBase -Term 'P1Y' -Lookback '30'

#region Overview
Add-Note 'overview' @(0, 0, 24, 3) @'
# Executive overview
Spend, forecast and the biggest cost drivers of the Microsoft Cloud, in **effective (amortized) cost** of the selected billing currency. Use the filters above; **click a chart element** to filter the whole dashboard by it. More detail: **2** Cost explorer &#183; **3** Allocation & chargeback &#183; **4** Anomalies, forecasts & budgets &#183; **5** Optimization & savings &#183; **6** Services deep dive &#183; **7** AI cost & usage &#183; **8** Governance & data quality &#183; FinOps hub dashboard. *Azure FinOps Deployment Utility - Build 2 &#183; Zahir Hussain Shah, Microsoft Qatar*
'@

Add-Tile 'overview' 'Key figures' 'multistat' @(0, 3, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6 -Rules @(
        (New-ConditionRule 'kpi/up' 'multistat' 'Trend' '==' 'up' 'red' 'arrowUp' 'Higher than last month' $null),
        (New-ConditionRule 'kpi/down' 'multistat' 'Trend' '==' 'down' 'green' 'arrowDown' 'Lower than last month' $null))) `
    -Description 'Forecast this month = month-to-date cost / elapsed days x days in the month. Run rate = last 30 days x 365 / 30.' -Query ((@'
let thisMonth = startofmonth(now());
let lastMonth = startofmonth(now(), -1);
{{CURRENCY}}
let inPeriod = toscalar(CostsInPeriod | summarize sum(EffectiveCost));
let daily = CostsInScope | where ChargePeriodStart >= lastMonth - 31d | summarize Cost = sum(EffectiveCost) by Day;
let latestDay = toscalar(daily | summarize max(Day));
let monthToDate = toscalar(daily | where Day >= thisMonth | summarize sum(Cost));
let lastMonthCost = toscalar(daily | where Day >= lastMonth and Day < thisMonth | summarize sum(Cost));
let last30 = toscalar(daily | where Day > latestDay - 30d | summarize sum(Cost));
let elapsedDays = iff(isnull(latestDay) or latestDay < thisMonth, 0, toint((latestDay - thisMonth) / 1d) + 1);
let daysInMonth = toint((startofmonth(now(), 1) - thisMonth) / 1d);
let forecast = iff(elapsedDays == 0, real(null), coalesce(monthToDate, 0.0) / elapsedDays * daysInMonth);
let change = iff(isnull(lastMonthCost) or lastMonthCost == 0 or isnull(forecast), real(null), (forecast - lastMonthCost) * 100.0 / lastMonthCost);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Spend in selected period', 2, 'Month to date', 3, 'Forecast this month', 4, 'Last month', 5, 'Forecast vs last month', 6, 'Annualized run rate']
| extend Value = case(
    SortOrder == 1, money(inPeriod),
    SortOrder == 2, money(monthToDate),
    SortOrder == 3, money(forecast),
    SortOrder == 4, money(lastMonthCost),
    SortOrder == 5, iff(isnull(change), '-', strcat(iff(change > 0, '+', ''), tostring(round(change, 1)), '%')),
    money(last30 / 30.0 * 365))
| extend Trend = case(SortOrder != 5 or isnull(change), 'none', change > 5, 'up', change < -5, 'down', 'flat')
| order by SortOrder asc
| project Label, Value, Trend
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'overview' 'Footprint and savings' 'multistat' @(0, 7, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6) `
    -Description 'Potential savings: Azure Advisor and FinOps hub recommendations (1-year reservations, 30-day lookback); see dashboard 5.' -Query ((@'
{{CURRENCY}}
let subscriptionCount = toscalar(CostsInPeriod | summarize dcount(Subscription));
let groupCount = toscalar(CostsInPeriod | summarize dcount(ResourceGroup));
let resourceCount = toscalar(CostsInPeriod | where isnotempty(ResourceId) | summarize dcount(ResourceId));
let serviceCount = toscalar(CostsInPeriod | summarize dcount(ServiceName));
let regionCount = toscalar(CostsInPeriod | summarize dcount(Region));
let savings = toscalar(ActiveRecommendations | summarize sum(MonthlySavings));
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Subscriptions', 2, 'Resource groups', 3, 'Resources', 4, 'Services', 5, 'Regions', 6, 'Potential savings / month']
| extend Value = case(
    SortOrder == 1, tostring(subscriptionCount),
    SortOrder == 2, tostring(groupCount),
    SortOrder == 3, tostring(resourceCount),
    SortOrder == 4, tostring(serviceCount),
    SortOrder == 5, tostring(regionCount),
    money(coalesce(savings, 0.0)))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'overview' 'Daily cost and 30-day forecast' 'timechart' @(0, 11, 16, 9) -Options (New-ChartOptions 'Day' @('Actual cost', 'Forecast') $null) `
    -Description 'Forecast: time-series decomposition (trend and weekly seasonality) of daily effective cost, 30 days ahead.' -Query @'
let horizon = 30;
let latestDay = coalesce(toscalar(CostsInPeriod | summarize max(Day)), startofday(now()));
let firstDay = coalesce(toscalar(CostsInPeriod | summarize min(Day)), latestDay);
CostsInPeriod
| make-series Cost = sum(EffectiveCost) default = 0 on Day from firstDay to latestDay + (horizon + 1) * 1d step 1d
| extend Forecast = series_decompose_forecast(Cost, horizon)
| mv-expand Day to typeof(datetime), Cost to typeof(real), Forecast to typeof(real)
| project Day,
    ['Actual cost'] = iff(Day > latestDay, real(null), round(Cost, 2)),
    ['Forecast'] = case(Day < latestDay, real(null), Day == latestDay, round(Cost, 2), round(max_of(Forecast, 0.0), 2))
'@

Add-Tile 'overview' 'Cost by service category' 'pie' @(16, 11, 8, 9) -Options (New-PieOptions 'ServiceCategory' 'Cost' -CrossFilter @{ ServiceCategory = 'serviceCategories' }) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by ServiceCategory
| where Cost > 0
| order by Cost desc
'@

Add-Tile 'overview' 'Monthly cost by subscription' 'stackedcolumn' @(0, 20, 12, 9) -Options (New-ChartOptions 'Month' @('Cost') @('Subscription') -CrossFilter @{ Subscription = 'subscriptions' }) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by Month, Subscription
| order by Month asc, Subscription asc
'@

Add-Tile 'overview' 'Top 10 services' 'bar' @(12, 20, 12, 9) -Options (New-ChartOptions 'ServiceName' @('Cost') $null -HideLegend -CrossFilter @{ ServiceName = 'services' }) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by ServiceName
| where Cost > 0
| top 10 by Cost
'@

$regionCoordinates = @'
'australiacentral', -35.3075, 149.1244, 'australiacentral2', -35.3075, 149.1244, 'australiaeast', -33.86, 151.2094,
'australiasoutheast', -37.8136, 144.9631, 'austriaeast', 48.2092, 16.3728, 'belgiumcentral', 50.8455, 4.3557,
'brazilsouth', -23.55, -46.633, 'brazilsoutheast', -22.9028, -43.2075, 'canadacentral', 43.653, -79.383,
'canadaeast', 46.817, -71.217, 'centralindia', 18.5822, 73.9197, 'centralus', 41.5908, -93.6208,
'centraluseuap', 41.5908, -93.6208, 'chilecentral', -33.4475, -70.6737, 'denmarkeast', 55.6759, 12.5655,
'eastasia', 22.267, 114.188, 'eastus', 37.3719, -79.8164, 'eastus2', 36.6681, -78.3889,
'eastus2euap', 36.6681, -78.3889, 'francecentral', 46.3772, 2.373, 'francesouth', 43.8345, 2.1972,
'germanynorth', 53.0736, 8.8064, 'germanywestcentral', 50.1109, 8.6821, 'indiasouthcentral', 17.366, 78.476,
'indonesiacentral', -6.2, 106.8167, 'israelcentral', 31.2656, 33.4507, 'italynorth', 45.4689, 9.1811,
'japaneast', 35.68, 139.77, 'japanwest', 34.6939, 135.5022, 'jioindiacentral', 21.1466, 79.0889,
'jioindiawest', 22.4707, 70.0577, 'koreacentral', 37.5665, 126.978, 'koreasouth', 35.1796, 129.0756,
'malaysiawest', 3.1409, 101.6932, 'mexicocentral', 20.5888, -100.3899, 'newzealandnorth', -36.8485, 174.7635,
'northcentralus', 41.8819, -87.6278, 'northeurope', 53.3478, -6.2597, 'norwayeast', 59.9139, 10.7522,
'norwaywest', 58.97, 5.7331, 'polandcentral', 52.2333, 21.0167, 'qatarcentral', 25.5515, 51.4393,
'southafricanorth', -25.7313, 28.2184, 'southafricawest', -34.0757, 18.8433, 'southcentralus', 29.4167, -98.5,
'southeastasia', 1.283, 103.833, 'southindia', 12.9822, 80.1636, 'spaincentral', 40.4168, -3.7038,
'swedencentral', 60.6749, 17.1413, 'switzerlandnorth', 47.4515, 8.5646, 'switzerlandwest', 46.2044, 6.1432,
'taiwannorth', 25.0175, 121.3663, 'uaecentral', 24.4667, 54.3667, 'uaenorth', 25.2667, 55.3167,
'uksouth', 50.941, -0.799, 'ukwest', 53.427, -3.084, 'westcentralus', 40.89, -110.234,
'westeurope', 52.3667, 4.9, 'westindia', 19.088, 72.868, 'westus', 37.783, -122.417,
'westus2', 47.233, -119.852, 'westus3', 33.4484, -112.074
'@
Add-Tile 'overview' 'Cost by region' 'map' @(0, 29, 14, 10) `
    -Options ([ordered]@{ map__type = 'bubble'; map__latitudeColumn = 'Latitude'; map__longitudeColumn = 'Longitude'; map__labelColumn = 'RegionName'; map__sizeColumn = 'Cost'; map__sizeDisabled = $false; map__geoType = 'numeric'; map__geoPointColumn = $null }) `
    -Description 'Bubble size shows effective cost per Azure region. Global and region-less charges are listed in the table next to it.' -Query (@'
let coordinates = datatable(RegionId: string, Latitude: real, Longitude: real)[
'@ + "`n" + $regionCoordinates + "`n" + @'
];
CostsInPeriod
| extend RegionId = tolower(RegionId)
| summarize Cost = round(sum(EffectiveCost), 2), RegionName = take_any(RegionName) by RegionId
| where Cost > 0
| join kind=inner coordinates on RegionId
| project RegionName, Latitude, Longitude, Cost
| order by Cost desc
'@)

Add-Tile 'overview' 'Cost by region' 'table' @(14, 29, 10, 10) -Options (New-TableOptions @((New-ValueRule 'regions/cost' 'table' 'Cost' 'blue')) -CrossFilter @{ Region = 'regions' }) -Query @'
let total = toscalar(CostsInPeriod | summarize sum(EffectiveCost));
CostsInPeriod
| summarize Cost = sum(EffectiveCost), Services = dcount(ServiceName), Resources = dcount(ResourceId) by Region
| where Cost != 0
| extend SharePercent = iff(coalesce(total, 0.0) == 0, real(null), round(Cost * 100.0 / total, 1)), Cost = round(Cost, 2)
| order by Cost desc
| project Region, Cost, SharePercent, Services, Resources
'@

Add-Tile 'overview' 'Biggest movers (last 30 vs previous 30 days)' 'table' @(0, 39, 24, 9) -Options (New-TableOptions @(
        (New-ConditionRule 'movers/up' 'table' 'Change' '>' '0' 'red' 'arrowUp' 'Increase' 'Change'),
        (New-ConditionRule 'movers/down' 'table' 'Change' '<' '0' 'green' 'arrowDown' 'Decrease' 'Change')) -CrossFilter @{ ServiceName = 'services' }) `
    -Description 'Services whose cost changed most. Ignores the time range.' -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
CostsInScope
| where Day > latestDay - 60d
| summarize Current = sumif(EffectiveCost, Day > latestDay - 30d), Previous = sumif(EffectiveCost, Day <= latestDay - 30d), Subscriptions = dcount(Subscription) by ServiceCategory, ServiceName
| extend Change = Current - Previous
| where abs(Change) >= 0.01
| top 15 by abs(Change)
| project ServiceName, ServiceCategory, ['Last 30 days'] = round(Current, 2), ['Previous 30 days'] = round(Previous, 2), Change = round(Change, 2),
    ChangePercent = iff(Previous == 0, real(null), round(Change * 100.0 / Previous, 1)), Subscriptions
'@
#endregion

#region Trends
Add-Note 'trends' @(0, 0, 24, 2) '**Trends** - how spend develops: this month against last month, monthly mix, weekly rhythm and month-over-month change.'

Add-Tile 'trends' 'This month vs last month (cumulative)' 'timechart' @(0, 2, 12, 9) -Options (New-ChartOptions 'Date' @('RunningTotal') @('Series')) `
    -Description 'Running total by day of month; last month is aligned to the same day numbers. The projection extends the month-to-date daily average. Ignores the time range.' -Query @'
let thisMonth = startofmonth(now());
let lastMonth = startofmonth(now(), -1);
let nextMonth = startofmonth(now(), 1);
let daily = CostsInScope
    | where Day >= lastMonth and Day < nextMonth
    | summarize Cost = sum(EffectiveCost) by Month, Day;
let latestDay = toscalar(daily | where Month == thisMonth | summarize max(Day));
let monthToDate = toscalar(daily | where Month == thisMonth | summarize sum(Cost));
let elapsedDays = iff(isnull(latestDay), 0, toint((latestDay - thisMonth) / 1d) + 1);
let dailyRate = iff(elapsedDays == 0, 0.0, monthToDate / elapsedDays);
daily
| order by Month asc, Day asc
| extend RunningTotal = row_cumsum(Cost, Month != prev(Month))
| project Date = thisMonth + (Day - Month), Series = iff(Month == thisMonth, 'This month', 'Last month'), RunningTotal = round(RunningTotal, 2)
| union (
    range Date from coalesce(latestDay, thisMonth) to nextMonth - 1d step 1d
    | where elapsedDays > 0
    | project Date, Series = 'Projection', RunningTotal = round(monthToDate + dailyRate * ((Date - latestDay) / 1d), 2)
)
| where Date < nextMonth
| order by Date asc
'@

Add-Tile 'trends' 'Monthly cost by service category' 'stackedcolumn' @(12, 2, 12, 9) -Options (New-ChartOptions 'Month' @('Cost') @('ServiceCategory') -CrossFilter @{ ServiceCategory = 'serviceCategories' }) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by Month, ServiceCategory
| order by Month asc, ServiceCategory asc
'@

Add-Tile 'trends' 'Weekly cost' 'column' @(0, 11, 12, 8) -Options (New-ChartOptions 'Week' @('Cost') $null -HideLegend) -Description 'Weeks start on Sunday.' -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by Week = startofweek(Day)
| order by Week asc
'@

Add-Tile 'trends' 'Daily cost heatmap (last 12 weeks)' 'heatmap' @(12, 11, 12, 8) `
    -Options ([ordered]@{ xColumn = 'Week'; yColumns = @('Weekday'); xColumnTitle = 'Week (starting Sunday)'; yColumnTitle = ''; heatMap__dataColumn = 'Cost'; heatMap__colorPaletteKey = 'blue' }) `
    -Description 'Effective cost per day: weeks across, weekdays down. Shows weekly patterns and outliers. Ignores the time range.' -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
CostsInScope
| where Day > latestDay - 84d
| summarize Cost = round(sum(EffectiveCost), 2) by Day
| extend Week = format_datetime(startofweek(Day), 'yyyy-MM-dd')
| extend Weekday = case(dayofweek(Day) == 1d, '1 Mon', dayofweek(Day) == 2d, '2 Tue', dayofweek(Day) == 3d, '3 Wed', dayofweek(Day) == 4d, '4 Thu', dayofweek(Day) == 5d, '5 Fri', dayofweek(Day) == 6d, '6 Sat', '7 Sun')
| order by Day asc
| project Week, Weekday, Cost
'@

Add-Tile 'trends' 'Month-over-month change' 'table' @(0, 19, 24, 8) -Options (New-TableOptions (@(New-ChangeRules 'mom') + @(New-ValueRule 'mom/cost' 'table' 'Cost' 'blue'))) `
    -Description 'The current month (to date) is compared with the same days of the previous month; other months with the whole previous month.' -Query @'
let thisMonth = startofmonth(now());
let latestDay = toscalar(CostsInPeriod | where Day >= thisMonth | summarize max(Day));
let elapsedDays = iff(isnull(latestDay), 0, toint((latestDay - thisMonth) / 1d) + 1);
CostsInPeriod
| summarize Cost = sum(EffectiveCost), SameDays = sumif(EffectiveCost, Day < Month + elapsedDays * 1d), Services = dcount(ServiceName), Resources = dcount(ResourceId) by Month
| order by Month asc
| extend Previous = iff(Month == thisMonth, prev(SameDays), prev(Cost))
| extend ComparedWith = case(isnull(Previous), '', Month == thisMonth, strcat('first ', elapsedDays, ' days of the previous month'), 'previous month')
| extend Period = iff(Month == thisMonth, strcat(format_datetime(Month, 'yyyy-MM'), ' (to date)'), format_datetime(Month, 'yyyy-MM'))
| order by Month desc
| project Month = Period, Cost = round(Cost, 2), Change = round(Cost - Previous, 2),
    ChangePercent = iff(isnull(Previous) or Previous == 0, real(null), round((Cost - Previous) * 100.0 / Previous, 1)), ComparedWith, Services, Resources
'@
#endregion

#region FinOps scorecard
Add-Note 'scorecard' @(0, 0, 24, 2) '**FinOps scorecard** - key FinOps KPIs with a status: green on target, yellow needs attention, red action needed. Allocation uses the **Tag** filter; savings come from dashboard 5.'

Add-Tile 'scorecard' 'FinOps KPIs' 'multistat' @(0, 2, 24, 8) -HideTitle -Options (New-MultiStatOptions -Width 4 -Height 2 -Rules (New-StatusRules 'scorecard' 'multistat')) `
    -Description 'Targets: tagged and allocated cost 90%+, commitment coverage 60%+, effective savings rate 20%+, identified savings at most 5% of spend, no anomalies, data at most 2 days old.' -Query @'
let costs = CostsInPeriod;
let total = coalesce(toscalar(costs | summarize sum(EffectiveCost)), 0.0);
let tagged = coalesce(toscalar(costs | where coalesce(array_length(bag_keys(Tags)), 0) > 0 | summarize sum(EffectiveCost)), 0.0);
let allocated = coalesce(toscalar(costs | where isnotempty(tostring(Tags[tagKey])) | summarize sum(EffectiveCost)), 0.0);
let usageCost = coalesce(toscalar(costs | where ChargeCategory == 'Usage' | summarize sum(EffectiveCost)), 0.0);
let committed = coalesce(toscalar(costs | where ChargeCategory == 'Usage' and (PricingCategory == 'Committed' or isnotempty(CommitmentDiscountId)) | summarize sum(EffectiveCost)), 0.0);
let listCost = coalesce(toscalar(costs | where ChargeCategory != 'Purchase' | summarize sum(ListCost)), 0.0);
let effectiveCost = coalesce(toscalar(costs | where ChargeCategory != 'Purchase' | summarize sum(EffectiveCost)), 0.0);
let latestDay = toscalar(CostsInScope | summarize max(Day));
let anchor = coalesce(latestDay, startofday(now()));
let last30 = coalesce(toscalar(CostsInScope | where Day > anchor - 30d | summarize sum(EffectiveCost)), 0.0);
let savings = coalesce(toscalar(ActiveRecommendations | summarize sum(MonthlySavings)), 0.0);
let anomalyCount = toscalar(CostsInScope
    | where Day > anchor - 90d
    | make-series Cost = sum(EffectiveCost) default = 0 on Day from anchor - 89d to anchor + 1d step 1d
    | extend (Flag, Score, Baseline) = series_decompose_anomalies(Cost, 2.5, -1, 'linefit')
    | mv-expand Day to typeof(datetime), Flag to typeof(int)
    | where Day > anchor - 30d and Flag != 0
    | count);
let thisMonth = startofmonth(now());
let elapsedDays = iff(isnull(latestDay) or latestDay < thisMonth, 0, toint((latestDay - thisMonth) / 1d) + 1);
let monthToDate = coalesce(toscalar(CostsInScope | where Day >= thisMonth | summarize sum(EffectiveCost)), 0.0);
let sameDays = coalesce(toscalar(CostsInScope | where Day >= startofmonth(now(), -1) and Day < startofmonth(now(), -1) + elapsedDays * 1d | summarize sum(EffectiveCost)), 0.0);
let momChange = iff(sameDays == 0, real(null), (monthToDate - sameDays) * 100.0 / sameDays);
let ageDays = iff(isnull(latestDay), long(null), datetime_diff('day', now(), latestDay));
let pct = (part: real, whole: real) { iff(whole == 0, real(null), round(part * 100.0 / whole, 1)) };
datatable(SortOrder: int, Label: string)[1, 'Tagged cost', 2, 'Allocated by selected tag', 3, 'Commitment coverage', 4, 'Effective savings rate', 5, 'Identified savings vs spend', 6, 'Anomalies (last 30 days)', 7, 'Month to date vs same days last month', 8, 'Data freshness (days)']
| extend Number = case(
    SortOrder == 1, pct(tagged, total),
    SortOrder == 2, pct(allocated, total),
    SortOrder == 3, pct(committed, usageCost),
    SortOrder == 4, pct(listCost - effectiveCost, listCost),
    SortOrder == 5, pct(savings, last30),
    SortOrder == 6, toreal(anomalyCount),
    SortOrder == 7, round(momChange, 1),
    toreal(ageDays))
| extend Value = case(isnull(Number), '-', SortOrder in (6, 8), tostring(tolong(Number)), strcat(iff(SortOrder == 7 and Number > 0, '+', ''), tostring(Number), '%'))
| extend Status = case(
    isnull(Number), 'none',
    SortOrder in (1, 2), iff(Number >= 90, 'good', iff(Number >= 70, 'warning', 'bad')),
    SortOrder == 3, iff(Number >= 60, 'good', iff(Number >= 30, 'warning', 'bad')),
    SortOrder == 4, iff(Number >= 20, 'good', iff(Number >= 5, 'warning', 'bad')),
    SortOrder == 5, iff(Number <= 5, 'good', iff(Number <= 20, 'warning', 'bad')),
    SortOrder == 6, iff(Number == 0, 'good', iff(Number <= 3, 'warning', 'bad')),
    SortOrder == 7, iff(Number <= 0, 'good', iff(Number <= 10, 'warning', 'bad')),
    iff(Number <= 2, 'good', iff(Number <= 4, 'warning', 'bad')))
| order by SortOrder asc
| project Label, Value, Status
'@

Add-Tile 'scorecard' 'KPIs by subscription' 'table' @(0, 10, 24, 9) -Options (New-TableOptions @(
        (New-ConditionRule 'bysub/change' 'table' 'ChangePercent' '>' '10' 'red' 'arrowUp' 'Up more than 10%' 'ChangePercent'),
        (New-ConditionRule 'bysub/tagged' 'table' 'TaggedPercent' '<' '70' 'red' 'warning' 'Less than 70% tagged' 'TaggedPercent'),
        (New-ValueRule 'bysub/savings' 'table' 'PotentialSavings' 'warm')) -CrossFilter @{ Subscription = 'subscriptions' }) `
    -Description 'Change: last 30 days against the 30 days before. Potential savings: recommendations (1-year reservations, 30-day lookback).' -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let savingsBySubscription = ActiveRecommendations | summarize PotentialSavings = round(sum(MonthlySavings), 2), Recommendations = count() by Subscription;
let recent = CostsInScope | where Day > latestDay - 60d | summarize Last30 = sumif(EffectiveCost, Day > latestDay - 30d), Previous30 = sumif(EffectiveCost, Day <= latestDay - 30d) by Subscription;
CostsInPeriod
| summarize Cost = sum(EffectiveCost), Tagged = sumif(EffectiveCost, coalesce(array_length(bag_keys(Tags)), 0) > 0), Resources = dcount(ResourceId), Services = dcount(ServiceName), Days = dcount(Day) by Subscription
| join kind=leftouter recent on Subscription
| join kind=leftouter savingsBySubscription on Subscription
| project Subscription, Cost = round(Cost, 2), DailyAverage = round(Cost / max_of(Days, 1), 2),
    ChangePercent = iff(coalesce(Previous30, 0.0) == 0, real(null), round((Last30 - Previous30) * 100.0 / Previous30, 1)),
    TaggedPercent = iff(Cost == 0, real(null), round(Tagged * 100.0 / Cost, 1)),
    PotentialSavings = coalesce(PotentialSavings, 0.0), Recommendations = coalesce(Recommendations, 0), Resources, Services
| order by Cost desc
'@
#endregion
