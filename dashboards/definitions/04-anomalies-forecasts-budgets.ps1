# FinOps 4 - Anomalies, forecasts & budgets (FinOps Framework: Anomaly management, Forecasting, Budgeting)
Start-Dashboard 'anomalies' 'FinOps 4 - Anomalies, forecasts & budgets' '04-anomalies-forecasts-budgets.json'
Add-Page 'anomalies' 'Anomalies'
Add-Page 'forecast' 'Forecast'
Add-Page 'budget' 'Budget tracking'
Add-StandardFilters -Months 3
Add-StaticParameter -Name 'sensitivity' -Label 'Anomaly sensitivity' -Kind 'real' -Default 2.5 -Pages @('anomalies') -Description 'Threshold of the anomaly detection (series_decompose_anomalies): lower finds more anomalies.' `
    -Values @('High (1.5)', 1.5, 'Medium (2.5)', 2.5, 'Low (3.5)', 3.5)
Add-StaticParameter -Name 'horizon' -Label 'Forecast horizon' -Kind 'int' -Default 30 -Pages @('forecast') -Description 'Number of days to forecast.' -Values @('30 days', 30, '60 days', 60, '90 days', 90)
Add-FreeTextParameter -Name 'monthlyBudget' -Label 'Monthly budget' -Kind 'real' -Default 0 -Pages @('budget') -Description 'Monthly budget in the billing currency. 0 uses last month''s cost as the budget.'

$anomalyWindow = @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let firstDay = coalesce(toscalar(CostsInScope | summarize min(Day)), latestDay);
let startDay = max_of(firstDay, latestDay - 89d);
'@

function Get-AnomalyBody([string] $Dimension) {
    # Daily cost per value of the dimension over the last 90 days; rows are the detected anomalies.
    return @'
CostsInScope
| where Day >= startDay
| make-series Actual = sum(EffectiveCost) default = 0 on Day from startDay to latestDay + 1d step 1d by {{DIM}}
| extend (Flag, Score, Expected) = series_decompose_anomalies(Actual, sensitivity, -1, 'linefit')
| mv-expand Day to typeof(datetime), Actual to typeof(real), Expected to typeof(real), Flag to typeof(int), Score to typeof(real)
| where Flag != 0 and abs(Actual - Expected) >= 1
'@.Replace('{{DIM}}', $Dimension)
}

function Get-AnomalyQuery([string] $Dimension) { return $anomalyWindow + (Get-AnomalyBody $Dimension) }

#region Anomalies
Add-Note 'anomalies' @(0, 0, 24, 2) '**Anomalies** - unexpected spikes and drops in daily cost over the last 90 days (time-series anomaly detection with trend and weekly seasonality), for the total and per subscription, service and resource. Change **Anomaly sensitivity** to find more or fewer.'

Add-Tile 'anomalies' 'Anomaly summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5) -Description 'Anomalies per service, last 90 days.' -Query ((@'
{{WINDOW}}
{{CURRENCY}}
let detected = {{ANOMALIES}};
let spikes = toscalar(detected | where Flag > 0 | count);
let drops = toscalar(detected | where Flag < 0 | count);
let extra = toscalar(detected | where Flag > 0 | summarize sum(Actual - Expected));
let lastAnomaly = toscalar(detected | summarize max(Day));
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Anomalies (90 days)', 2, 'Spikes', 3, 'Drops', 4, 'Extra cost of spikes', 5, 'Latest anomaly']
| extend Value = case(
    SortOrder == 1, tostring(spikes + drops),
    SortOrder == 2, tostring(spikes),
    SortOrder == 3, tostring(drops),
    SortOrder == 4, money(coalesce(extra, 0.0)),
    iff(isnull(lastAnomaly), '-', format_datetime(lastAnomaly, 'yyyy-MM-dd')))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{WINDOW}}', $anomalyWindow.Trim()).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{ANOMALIES}}', (Get-AnomalyBody 'ServiceName').Trim()))

Add-Tile 'anomalies' 'Daily cost vs expected (last 90 days)' 'timechart' @(0, 6, 16, 9) -Options (New-ChartOptions 'Day' @('Actual cost', 'Expected cost', 'Upper bound') $null) `
    -Description 'Expected cost: the baseline of the anomaly model. Upper bound: expected cost plus the sensitivity times the typical deviation.' -Query ($anomalyWindow + @'
CostsInScope
| where Day >= startDay
| make-series Actual = sum(EffectiveCost) default = 0 on Day from startDay to latestDay + 1d step 1d
| extend (Flag, Score, Expected) = series_decompose_anomalies(Actual, sensitivity, -1, 'linefit')
| extend Residual = series_subtract(Actual, Expected)
| extend Deviation = series_stats_dynamic(Residual).stdev
| mv-expand Day to typeof(datetime), Actual to typeof(real), Expected to typeof(real)
| project Day, ['Actual cost'] = round(Actual, 2), ['Expected cost'] = round(max_of(Expected, 0.0), 2), ['Upper bound'] = round(max_of(Expected + sensitivity * toreal(Deviation), 0.0), 2)
'@)

Add-Tile 'anomalies' 'Anomalies per day' 'stackedcolumn' @(16, 6, 8, 9) -Options (New-ChartOptions 'Day' @('Anomalies') @('Direction')) -Description 'Number of services with a spike or drop each day.' -Query ((Get-AnomalyQuery 'ServiceName') + @'

| summarize Anomalies = count() by Day, Direction = iff(Flag > 0, 'Spike', 'Drop')
| order by Day asc
'@)

$directionRules = @(
    (New-ConditionRule 'direction/spike' 'table' 'Direction' '==' 'Spike' 'red' 'arrowUp' 'Spike' 'Direction'),
    (New-ConditionRule 'direction/drop' 'table' 'Direction' '==' 'Drop' 'blue' 'arrowDown' 'Drop' 'Direction'))

Add-Tile 'anomalies' 'Anomalies by subscription' 'table' @(0, 15, 12, 8) -Options (New-TableOptions $directionRules -CrossFilter @{ Subscription = 'subscriptions' }) -Query ((Get-AnomalyQuery 'Subscription') + @'

| project Day = format_datetime(Day, 'yyyy-MM-dd'), Subscription, Direction = iff(Flag > 0, 'Spike', 'Drop'), Actual = round(Actual, 2), Expected = round(max_of(Expected, 0.0), 2), Deviation = round(Actual - Expected, 2), Score = round(Score, 1)
| order by Day desc, Deviation desc
| take 50
'@)

Add-Tile 'anomalies' 'Anomalies by service' 'table' @(12, 15, 12, 8) -Options (New-TableOptions $directionRules -CrossFilter @{ ServiceName = 'services' }) -Query ((Get-AnomalyQuery 'ServiceName') + @'

| project Day = format_datetime(Day, 'yyyy-MM-dd'), ServiceName, Direction = iff(Flag > 0, 'Spike', 'Drop'), Actual = round(Actual, 2), Expected = round(max_of(Expected, 0.0), 2), Deviation = round(Actual - Expected, 2), Score = round(Score, 1)
| order by Day desc, Deviation desc
| take 50
'@)

Add-Tile 'anomalies' 'Anomalies by resource (top 100 resources by cost)' 'table' @(0, 23, 24, 9) -Options (New-TableOptions $directionRules) -Query ($anomalyWindow + @'
let topResources = CostsInScope | where Day >= startDay and isnotempty(ResourceId) | summarize Cost = sum(EffectiveCost) by ResourceId | top 100 by Cost | project ResourceId;
let names = CostsInScope | where ResourceId in (topResources) | summarize Resource = take_any(Resource), ResourceGroup = take_any(ResourceGroup), Service = take_any(ServiceName) by ResourceId;
CostsInScope
| where Day >= startDay and ResourceId in (topResources)
| make-series Actual = sum(EffectiveCost) default = 0 on Day from startDay to latestDay + 1d step 1d by ResourceId
| extend (Flag, Score, Expected) = series_decompose_anomalies(Actual, sensitivity, -1, 'linefit')
| mv-expand Day to typeof(datetime), Actual to typeof(real), Expected to typeof(real), Flag to typeof(int), Score to typeof(real)
| where Flag != 0 and abs(Actual - Expected) >= 1
| join kind=leftouter names on ResourceId
| project Day = format_datetime(Day, 'yyyy-MM-dd'), Resource, ResourceGroup, Service, Direction = iff(Flag > 0, 'Spike', 'Drop'), Actual = round(Actual, 2), Expected = round(max_of(Expected, 0.0), 2),
    Deviation = round(Actual - Expected, 2), Portal = strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview')
| order by Day desc, Deviation desc
| take 100
'@)
#endregion

#region Forecast
Add-Note 'forecast' @(0, 0, 24, 2) '**Forecast** - daily cost projected with time-series decomposition (trend and weekly seasonality) for the chosen **Forecast horizon**, in total and per subscription and service category. Forecasts ignore the time range and use up to 180 days of history.'

$forecastSeries = @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let firstDay = max_of(coalesce(toscalar(CostsInScope | summarize min(Day)), latestDay), latestDay - 179d);
'@

Add-Tile 'forecast' 'Forecast summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5 -Rules @(
        (New-ConditionRule 'forecast/up' 'multistat' 'Trend' '==' 'up' 'red' 'arrowUp' 'Growing' $null),
        (New-ConditionRule 'forecast/down' 'multistat' 'Trend' '==' 'down' 'green' 'arrowDown' 'Shrinking' $null))) -Query ((@'
{{CURRENCY}}
{{SERIES}}
let points = CostsInScope
    | where Day >= firstDay
    | make-series Cost = sum(EffectiveCost) default = 0 on Day from firstDay to latestDay + 63d step 1d
    | extend Forecast = series_decompose_forecast(Cost, 62)
    | mv-expand Day to typeof(datetime), Cost to typeof(real), Forecast to typeof(real)
    | extend Value = iff(Day <= latestDay, Cost, max_of(Forecast, 0.0));
let next30 = toscalar(points | where Day > latestDay and Day <= latestDay + 30d | summarize sum(Value));
let last30 = toscalar(points | where Day > latestDay - 30d and Day <= latestDay | summarize sum(Value));
let thisMonthTotal = toscalar(points | where startofmonth(Day) == startofmonth(now()) | summarize sum(Value));
let nextMonthTotal = toscalar(points | where startofmonth(Day) == startofmonth(now(), 1) | summarize sum(Value));
let change = iff(coalesce(last30, 0.0) == 0, real(null), (next30 - last30) * 100.0 / last30);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Forecast next 30 days', 2, 'Last 30 days (actual)', 3, 'Next 30 vs last 30 days', 4, 'This month (actual + forecast)', 5, 'Next month (forecast)']
| extend Value = case(
    SortOrder == 1, money(next30),
    SortOrder == 2, money(last30),
    SortOrder == 3, iff(isnull(change), '-', strcat(iff(change > 0, '+', ''), tostring(round(change, 1)), '%')),
    SortOrder == 4, money(thisMonthTotal),
    money(nextMonthTotal))
| extend Trend = case(SortOrder != 3 or isnull(change), 'none', change > 5, 'up', change < -5, 'down', 'flat')
| order by SortOrder asc
| project Label, Value, Trend
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{SERIES}}', $forecastSeries))

Add-Tile 'forecast' 'Daily cost and forecast' 'timechart' @(0, 6, 16, 9) -Options (New-ChartOptions 'Day' @('Actual cost', 'Forecast') $null) -Query ($forecastSeries + @'
CostsInScope
| where Day >= firstDay
| make-series Cost = sum(EffectiveCost) default = 0 on Day from firstDay to latestDay + (horizon + 1) * 1d step 1d
| extend Forecast = series_decompose_forecast(Cost, horizon)
| mv-expand Day to typeof(datetime), Cost to typeof(real), Forecast to typeof(real)
| project Day, ['Actual cost'] = iff(Day > latestDay, real(null), round(Cost, 2)), ['Forecast'] = case(Day < latestDay, real(null), Day == latestDay, round(Cost, 2), round(max_of(Forecast, 0.0), 2))
'@)

Add-Tile 'forecast' 'Monthly cost: actual and forecast' 'stackedcolumn' @(16, 6, 8, 9) -Options (New-ChartOptions 'Month' @('Actual', 'Forecast') $null) -Query ($forecastSeries + @'
CostsInScope
| where Day >= firstDay
| make-series Cost = sum(EffectiveCost) default = 0 on Day from firstDay to latestDay + (horizon + 1) * 1d step 1d
| extend Forecast = series_decompose_forecast(Cost, horizon)
| mv-expand Day to typeof(datetime), Cost to typeof(real), Forecast to typeof(real)
| where Day <= latestDay + horizon * 1d
| summarize Actual = round(sumif(Cost, Day <= latestDay), 2), Forecast = round(sumif(max_of(Forecast, 0.0), Day > latestDay), 2) by Month = startofmonth(Day)
| order by Month asc
'@)

Add-Tile 'forecast' 'Forecast by subscription' 'table' @(0, 15, 12, 8) -Options (New-TableOptions (New-ChangeRules 'forecast/subscriptions') -CrossFilter @{ Subscription = 'subscriptions' }) `
    -Description 'Recent: the last horizon days (actual). Forecast: the next horizon days.' -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
CostsInScope
| where Day > latestDay - 90d
| make-series Cost = sum(EffectiveCost) default = 0 on Day from latestDay - 89d to latestDay + (horizon + 1) * 1d step 1d by Subscription
| extend Forecast = series_decompose_forecast(Cost, horizon)
| mv-apply Value = array_slice(Forecast, 90, 89 + horizon) to typeof(real) on (summarize NextForecast = sum(max_of(Value, 0.0)))
| extend Recent = array_sum(array_slice(Cost, 90 - horizon, 89))
| project Subscription, Recent = round(Recent, 2), Forecast = round(NextForecast, 2), ChangePercent = iff(Recent == 0, real(null), round((NextForecast - Recent) * 100.0 / Recent, 1))
| order by Forecast desc
'@

Add-Tile 'forecast' 'Forecast by service category' 'column' @(12, 15, 12, 8) -Options (New-ChartOptions 'ServiceCategory' @('Recent', 'Forecast') $null -CrossFilter @{ ServiceCategory = 'serviceCategories' }) `
    -Description 'Recent: the last horizon days (actual). Forecast: the next horizon days.' -Query @'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
CostsInScope
| where Day > latestDay - 90d
| make-series Cost = sum(EffectiveCost) default = 0 on Day from latestDay - 89d to latestDay + (horizon + 1) * 1d step 1d by ServiceCategory
| extend Forecast = series_decompose_forecast(Cost, horizon)
| mv-apply Value = array_slice(Forecast, 90, 89 + horizon) to typeof(real) on (summarize NextForecast = sum(max_of(Value, 0.0)))
| project ServiceCategory, Recent = round(array_sum(array_slice(Cost, 90 - horizon, 89)), 2), Forecast = round(NextForecast, 2)
| where Recent > 0 or Forecast > 0
| order by Forecast desc
'@
#endregion

#region Budget tracking
Add-Note 'budget' @(0, 0, 24, 2) '**Budget tracking** - enter your **Monthly budget** above (0 uses last month''s cost). Month-to-date spend, projected month end, the day the budget runs out and budget against actual per month. All filters apply, so you can track a budget per subscription, resource group or tag value.'

$budgetLets = @'
let thisMonth = startofmonth(now());
let nextMonth = startofmonth(now(), 1);
let lastMonthCost = toscalar(CostsInScope | where Day >= startofmonth(now(), -1) and Day < thisMonth | summarize sum(EffectiveCost));
let budgetEntered = coalesce(toreal(monthlyBudget), 0.0);
let budget = iff(budgetEntered > 0, budgetEntered, coalesce(lastMonthCost, 0.0));
let daily = CostsInScope | where Day >= thisMonth and Day < nextMonth | summarize Cost = sum(EffectiveCost) by Day;
let latestDay = toscalar(daily | summarize max(Day));
let monthToDate = coalesce(toscalar(daily | summarize sum(Cost)), 0.0);
let elapsedDays = iff(isnull(latestDay), 0, toint((latestDay - thisMonth) / 1d) + 1);
let daysInMonth = toint((nextMonth - thisMonth) / 1d);
let dailyRate = iff(elapsedDays == 0, 0.0, monthToDate / elapsedDays);
let projected = monthToDate + dailyRate * (daysInMonth - elapsedDays);

'@

Add-Tile 'budget' 'Budget status' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6 -Rules @(
        (New-ConditionRule 'budget/over' 'multistat' 'Status' '==' 'over' 'red' 'critical' 'Over budget' $null),
        (New-ConditionRule 'budget/under' 'multistat' 'Status' '==' 'under' 'green' 'completed' 'Within budget' $null))) -Query ((@'
{{CURRENCY}}
{{BUDGET}}
let exhaustDay = iff(dailyRate <= 0 or budget <= 0, datetime(null), thisMonth + toint(budget / dailyRate) * 1d);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Monthly budget', 2, 'Month to date', 3, 'Budget used', 4, 'Projected month end', 5, 'Projected variance', 6, 'Budget runs out']
| extend Value = case(
    SortOrder == 1, strcat(money(budget), iff(budgetEntered > 0, '', ' (last month)')),
    SortOrder == 2, money(monthToDate),
    SortOrder == 3, iff(budget <= 0, '-', strcat(tostring(round(monthToDate * 100.0 / budget, 1)), '%')),
    SortOrder == 4, money(projected),
    SortOrder == 5, iff(budget <= 0, '-', strcat(iff(projected > budget, '+', ''), money(projected - budget))),
    iff(isnull(exhaustDay), '-', iff(exhaustDay >= nextMonth, 'Not this month', format_datetime(exhaustDay, 'yyyy-MM-dd'))))
| extend Status = case(SortOrder !in (5, 6) or budget <= 0, 'none', projected > budget, 'over', 'under')
| order by SortOrder asc
| project Label, Value, Status
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{BUDGET}}', $budgetLets))

Add-Tile 'budget' 'This month: spend, projection and budget' 'timechart' @(0, 6, 16, 9) -Options (New-ChartOptions 'Day' @('Value') @('Series')) -Query ($budgetLets + @'
daily
| order by Day asc
| extend Value = round(row_cumsum(Cost), 2)
| project Day, Series = 'Actual (cumulative)', Value
| union (range Day from thisMonth to nextMonth - 1d step 1d | project Day, Series = 'Budget', Value = round(budget, 2))
| union (range Day from coalesce(latestDay, thisMonth) to nextMonth - 1d step 1d | where elapsedDays > 0 | project Day, Series = 'Projection', Value = round(monthToDate + dailyRate * ((Day - latestDay) / 1d), 2))
| order by Day asc
'@)

Add-Tile 'budget' 'Month to date and projection by subscription' 'bar' @(16, 6, 8, 9) -Options (New-ChartOptions 'Subscription' @('MonthToDate', 'Projected') $null -CrossFilter @{ Subscription = 'subscriptions' }) -Query @'
let thisMonth = startofmonth(now());
let latestDay = toscalar(CostsInScope | where Day >= thisMonth | summarize max(Day));
let elapsedDays = iff(isnull(latestDay), 0, toint((latestDay - thisMonth) / 1d) + 1);
let daysInMonth = toint((startofmonth(now(), 1) - thisMonth) / 1d);
CostsInScope
| where Day >= thisMonth
| summarize MonthToDate = round(sum(EffectiveCost), 2) by Subscription
| extend Projected = round(iff(elapsedDays == 0, 0.0, MonthToDate / elapsedDays * daysInMonth), 2)
| order by Projected desc
'@

Add-Tile 'budget' 'Budget against actual by month' 'table' @(0, 15, 24, 8) -Options (New-TableOptions @(
        (New-ConditionRule 'budget/table/over' 'table' 'Status' '==' 'Over budget' 'red' 'critical' 'Over budget' 'Status'),
        (New-ConditionRule 'budget/table/under' 'table' 'Status' '==' 'Within budget' 'green' 'completed' 'Within budget' 'Status'))) `
    -Description 'Months of the time range against the same monthly budget. The current month uses the projected month end.' -Query ($budgetLets + @'
CostsInPeriod
| summarize Actual = sum(EffectiveCost) by Month
| extend Basis = iff(Month == thisMonth, projected, Actual)
| project Month = iff(Month == thisMonth, strcat(format_datetime(Month, 'yyyy-MM'), ' (projected)'), format_datetime(Month, 'yyyy-MM')), Actual = round(Actual, 2), Projected = round(Basis, 2),
    Budget = round(budget, 2), Variance = round(Basis - budget, 2), VariancePercent = iff(budget == 0, real(null), round((Basis - budget) * 100.0 / budget, 1)),
    Status = iff(budget <= 0, 'No budget', iff(Basis > budget, 'Over budget', 'Within budget'))
| order by Month desc
'@)
#endregion
