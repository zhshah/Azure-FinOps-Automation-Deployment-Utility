# FinOps 7 - AI cost & usage (FinOps Framework: FinOps for AI - Reporting, Usage optimization, Unit economics)
Start-Dashboard 'ai' 'FinOps 7 - AI cost & usage' '07-ai-cost-usage.json'
Add-Page 'spend' 'AI spend'
Add-Page 'tokens' 'Models & tokens'
Add-Page 'resources' 'AI resources & anomalies'
Add-StandardFilters -Months 3
Add-BaseQuery 'AICosts' (@'
CostsInPeriod
| where {{AI}}
| extend ModelFamily = iff(isnotempty(x_SkuMeterSubcategory), x_SkuMeterSubcategory, ServiceName)
| extend MeterText = trim(@'\s+', replace_regex(replace_regex(Meter, @'[-_]+', ' '), @'\s+', ' '))
| extend TokenType = case(
    Meter !contains 'token' or ModelFamily has 'Defender', 'Not token based',
    MeterText matches regex @'(?i)\b(cd inp|cached|cchd)\b', 'Cached input',
    MeterText matches regex @'(?i)\b(cd wr|cache write|cache wr)\b', 'Cache write',
    MeterText matches regex @'(?i)\b(inp|inpt|input)\b', 'Input',
    MeterText matches regex @'(?i)\b(opt|outp|outpt|output)\b', 'Output',
    'Other tokens')
| extend ModelName = trim(@'\s+', replace_regex(replace_regex(MeterText, @'(?i)\s+((cd|cached|cchd)\s+)?(inp|inpt|input|opt|outp|outpt|output|cd wr|cache write|cache wr|cached|cchd)\b.*$', ''), @'(?i)(\s+(gl|glbl|global|regnl|regional|dz|data zone))?(\s+(1M|1K))?\s+tokens?$', ''))
| extend Model = strcat(ModelFamily, ' - ', iff(TokenType == 'Not token based', Meter, ModelName))
| extend TokensMillions = case(TokenType == 'Not token based', 0.0, UsageUnit has '1M', Usage, UsageUnit has '1K', Usage / 1000.0, Usage / 1000000.0)
'@).Replace('{{AI}}', $script:AiFilter)

#region AI spend
Add-Note 'spend' @(0, 0, 24, 2) '**AI spend** - generative AI and machine learning services (Azure OpenAI, AI Foundry, AI Services, AI Search, Machine Learning): spend, share of the cloud bill, forecast and allocation. Click a chart element to filter by it.'

Add-Tile 'spend' 'AI summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6) -Query ((@'
{{CURRENCY}}
let thisMonth = startofmonth(now());
let aiCost = coalesce(toscalar(AICosts | summarize sum(EffectiveCost)), 0.0);
let total = coalesce(toscalar(CostsInPeriod | summarize sum(EffectiveCost)), 0.0);
let daily = CostsInScope | where {{AI}} | where Day >= thisMonth | summarize Cost = sum(EffectiveCost) by Day;
let latestDay = toscalar(daily | summarize max(Day));
let monthToDate = coalesce(toscalar(daily | summarize sum(Cost)), 0.0);
let elapsedDays = iff(isnull(latestDay), 0, toint((latestDay - thisMonth) / 1d) + 1);
let forecast = iff(elapsedDays == 0, real(null), monthToDate / elapsedDays * toint((startofmonth(now(), 1) - thisMonth) / 1d));
let resourceCount = toscalar(AICosts | where isnotempty(ResourceId) | summarize dcount(ResourceId));
let tokens = coalesce(toscalar(AICosts | summarize sum(TokensMillions)), 0.0);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'AI spend in period', 2, 'Share of total spend', 3, 'AI month to date', 4, 'AI forecast this month', 5, 'AI resources', 6, 'Tokens (millions)']
| extend Value = case(
    SortOrder == 1, money(aiCost),
    SortOrder == 2, iff(total == 0, '-', strcat(tostring(round(aiCost * 100.0 / total, 1)), '%')),
    SortOrder == 3, money(monthToDate),
    SortOrder == 4, money(forecast),
    SortOrder == 5, tostring(resourceCount),
    tostring(round(tokens, 2)))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{AI}}', $script:AiFilter))

Add-Tile 'spend' 'Daily AI spend by service' 'stackedarea' @(0, 6, 16, 9) -Options (New-ChartOptions 'Day' @('Cost') @('ServiceName') -CrossFilter @{ ServiceName = 'services' }) -Query @'
AICosts
| summarize Cost = round(sum(EffectiveCost), 2) by Day, ServiceName
| order by Day asc
'@

Add-Tile 'spend' 'AI spend by subscription' 'pie' @(16, 6, 8, 9) -Options (New-PieOptions 'Subscription' 'Cost' -CrossFilter @{ Subscription = 'subscriptions' }) -Query @'
AICosts
| summarize Cost = round(sum(EffectiveCost), 2) by Subscription
| where Cost > 0
'@

Add-Tile 'spend' 'AI spend and 30-day forecast' 'timechart' @(0, 15, 12, 9) -Options (New-ChartOptions 'Day' @('Actual cost', 'Forecast') $null) `
    -Description 'Time-series decomposition of daily AI spend (up to 180 days of history), 30 days ahead. Ignores the time range.' -Query (@'
let ai = CostsInScope | where {{AI}};
let latestDay = coalesce(toscalar(ai | summarize max(Day)), startofday(now()));
let firstDay = max_of(coalesce(toscalar(ai | summarize min(Day)), latestDay), latestDay - 179d);
ai
| where Day >= firstDay
| make-series Cost = sum(EffectiveCost) default = 0 on Day from firstDay to latestDay + 31d step 1d
| extend Forecast = series_decompose_forecast(Cost, 30)
| mv-expand Day to typeof(datetime), Cost to typeof(real), Forecast to typeof(real)
| project Day, ['Actual cost'] = iff(Day > latestDay, real(null), round(Cost, 2)), ['Forecast'] = case(Day < latestDay, real(null), Day == latestDay, round(Cost, 2), round(max_of(Forecast, 0.0), 2))
'@).Replace('{{AI}}', $script:AiFilter)

Add-Tile 'spend' 'AI spend by tag value' 'bar' @(12, 15, 12, 9) -Options (New-ChartOptions 'TagValue' @('Cost') $null -HideLegend -CrossFilter @{ TagValue = 'tagValues' }) `
    -Description 'Allocation of AI spend by the tag chosen in the Tag filter (for example project or application).' -Query @'
AICosts
| summarize Cost = round(sum(EffectiveCost), 2) by TagValue = iff(isempty(tostring(Tags[tagKey])), '(not tagged)', tostring(Tags[tagKey]))
| where Cost > 0
| top 10 by Cost
'@
#endregion

#region Models & tokens
Add-Note 'tokens' @(0, 0, 24, 2) '**Models & tokens** - token-based AI usage by model (from the billing meters): input, output, cached input and cache writes, cost per million tokens and how much input is served from the cache (cheaper).'

Add-Tile 'tokens' 'Token summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6) -Query ((@'
{{CURRENCY}}
let tokenCosts = AICosts | where TokenType != 'Not token based';
let tokens = coalesce(toscalar(tokenCosts | summarize sum(TokensMillions)), 0.0);
let tokenCost = coalesce(toscalar(tokenCosts | summarize sum(EffectiveCost)), 0.0);
let inputTokens = coalesce(toscalar(tokenCosts | where TokenType in ('Input', 'Cached input') | summarize sum(TokensMillions)), 0.0);
let cachedTokens = coalesce(toscalar(tokenCosts | where TokenType == 'Cached input' | summarize sum(TokensMillions)), 0.0);
let outputTokens = coalesce(toscalar(tokenCosts | where TokenType == 'Output' | summarize sum(TokensMillions)), 0.0);
let models = toscalar(tokenCosts | summarize dcount(Model));
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Tokens (millions)', 2, 'Token-based spend', 3, 'Average cost per million tokens', 4, 'Output tokens (millions)', 5, 'Input served from cache', 6, 'Models']
| extend Value = case(
    SortOrder == 1, tostring(round(tokens, 2)),
    SortOrder == 2, money(tokenCost),
    SortOrder == 3, money(iff(tokens == 0, real(null), tokenCost / tokens)),
    SortOrder == 4, tostring(round(outputTokens, 2)),
    SortOrder == 5, iff(inputTokens == 0, '-', strcat(tostring(round(cachedTokens * 100.0 / inputTokens, 1)), '%')),
    tostring(models))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'tokens' 'Tokens by model and type (millions)' 'stackedcolumn' @(0, 6, 12, 9) -Options (New-ChartOptions 'Model' @('Tokens') @('TokenType')) -Query @'
AICosts
| where TokenType != 'Not token based'
| summarize Tokens = round(sum(TokensMillions), 3) by Model, TokenType
| order by Model asc
'@

Add-Tile 'tokens' 'Spend by model and service' 'pie' @(12, 6, 12, 9) -Options (New-PieOptions 'Model' 'Cost') -Query @'
AICosts
| summarize Cost = round(sum(EffectiveCost), 2) by Model
| where Cost > 0
| top 10 by Cost
'@

Add-Tile 'tokens' 'Daily tokens by type (millions)' 'stackedcolumn' @(0, 15, 12, 9) -Options (New-ChartOptions 'Day' @('Tokens') @('TokenType')) -Query @'
AICosts
| where TokenType != 'Not token based'
| summarize Tokens = round(sum(TokensMillions), 4) by Day, TokenType
| order by Day asc
'@

Add-Tile 'tokens' 'Model economics' 'table' @(12, 15, 12, 9) -Options (New-TableOptions @((New-ValueRule 'tokens/cost' 'table' 'Cost' 'warm'))) `
    -Description 'Cost per million tokens by model and token type. Output tokens usually cost several times more than input tokens; cached input costs less.' -Query @'
AICosts
| where TokenType != 'Not token based'
| summarize Tokens = sum(TokensMillions), Cost = sum(EffectiveCost), Meters = dcount(Meter) by Model, TokenType
| project Model, TokenType, TokensMillions = round(Tokens, 3), Cost = round(Cost, 2), CostPerMillionTokens = iff(Tokens == 0, real(null), round(Cost / Tokens, 4)), Meters
| order by Cost desc
'@

Add-Tile 'tokens' 'AI meters' 'table' @(0, 24, 24, 8) -Options (New-TableOptions) -Description 'Every AI billing meter with its usage and unit.' -Query @'
AICosts
| summarize Usage = sum(Usage), Cost = sum(EffectiveCost), UsageUnit = take_any(UsageUnit), Resources = dcount(ResourceId) by ServiceName, Meter, Model, TokenType
| project ServiceName, Meter, Model, TokenType, Usage = round(Usage, 4), UsageUnit, Cost = round(Cost, 2), EffectiveUnitPrice = iff(Usage == 0, real(null), round(Cost / Usage, 6)), Resources
| order by Cost desc
'@
#endregion

#region AI resources & anomalies
Add-Note 'resources' @(0, 0, 24, 2) '**AI resources & anomalies** - which AI resources (accounts, projects, search services) spend what, and days on which AI spend was unexpectedly high or low.'

Add-Tile 'resources' 'AI resources' 'table' @(0, 2, 24, 10) -Options (New-TableOptions @((New-ValueRule 'resources/cost' 'table' 'Cost' 'warm')) -CrossFilter @{ ResourceGroup = 'resourceGroups' }) -Query @'
AICosts
| where isnotempty(ResourceId)
| summarize Cost = sum(EffectiveCost), Tokens = sum(TokensMillions), Models = make_set_if(Model, TokenType != 'Not token based', 5), Days = dcount(Day), Resource = take_any(Resource), Service = take_any(ServiceName),
    ResourceGroup = take_any(ResourceGroup), Subscription = take_any(Subscription), Region = take_any(Region) by ResourceId
| project Resource, Service, ResourceGroup, Subscription, Region, Models = strcat_array(Models, ', '), TokensMillions = round(Tokens, 3), Cost = round(Cost, 2),
    CostPerMillionTokens = iff(Tokens == 0, real(null), round(Cost / Tokens, 4)), DailyAverage = round(Cost / max_of(Days, 1), 2), Portal = strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview')
| order by Cost desc
'@

Add-Tile 'resources' 'Daily AI spend vs expected (last 90 days)' 'timechart' @(0, 12, 14, 9) -Options (New-ChartOptions 'Day' @('Actual cost', 'Expected cost') $null) -Query (@'
let ai = CostsInScope | where {{AI}};
let latestDay = coalesce(toscalar(ai | summarize max(Day)), startofday(now()));
let firstDay = coalesce(toscalar(ai | summarize min(Day)), latestDay);
let startDay = max_of(firstDay, latestDay - 89d);
ai
| where Day >= startDay
| make-series Actual = sum(EffectiveCost) default = 0 on Day from startDay to latestDay + 1d step 1d
| extend (Flag, Score, Expected) = series_decompose_anomalies(Actual, 2.0, -1, 'linefit')
| mv-expand Day to typeof(datetime), Actual to typeof(real), Expected to typeof(real)
| project Day, ['Actual cost'] = round(Actual, 2), ['Expected cost'] = round(max_of(Expected, 0.0), 2)
'@).Replace('{{AI}}', $script:AiFilter)

Add-Tile 'resources' 'AI spend by resource and day (last 30 days)' 'heatmap' @(14, 12, 10, 9) `
    -Options ([ordered]@{ xColumn = 'Day'; yColumns = @('Resource'); xColumnTitle = ''; yColumnTitle = ''; heatMap__dataColumn = 'Cost'; heatMap__colorPaletteKey = 'orange' }) -Query (@'
let ai = CostsInScope | where {{AI}} | where isnotempty(ResourceId);
let latestDay = coalesce(toscalar(ai | summarize max(Day)), startofday(now()));
let topResources = ai | where Day > latestDay - 30d | summarize Cost = sum(EffectiveCost) by Resource | top 8 by Cost | project Resource;
ai
| where Day > latestDay - 30d and Resource in (topResources)
| summarize Cost = round(sum(EffectiveCost), 2) by Day = format_datetime(Day, 'MM-dd'), Resource
| order by Day asc
'@).Replace('{{AI}}', $script:AiFilter)
#endregion
