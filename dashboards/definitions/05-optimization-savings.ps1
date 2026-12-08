# FinOps 5 - Optimization & savings (FinOps Framework: Usage optimization, Rate optimization, Licensing & SaaS, Sustainability)
Start-Dashboard 'optimization' 'FinOps 5 - Optimization & savings' '05-optimization-savings.json'
Add-Page 'summary' 'Savings opportunities'
Add-Page 'rate' 'Rate optimization'
Add-Page 'usage' 'Usage optimization'
Add-Page 'licensing' 'Licensing & sustainability'
Add-StandardFilters -Months 3
Add-StaticParameter -Name 'recommendationAreas' -Label 'Optimization area' -Selection 'array' -Pages @('summary') -Description 'Rate optimization (reservations, savings plans), usage optimization (right-size, shut down, clean up) or licensing (Azure Hybrid Benefit).' `
    -Values @('Rate optimization', 'Rate optimization', 'Usage optimization', 'Usage optimization', 'Licensing', 'Licensing')
Add-StaticParameter -Name 'reservationTerm' -Label 'Reservation term' -Default 'P1Y' -Pages @('summary', 'rate') -Description 'Term of the Azure Advisor reservation and savings plan recommendations.' -Values @('1 year', 'P1Y', '3 years', 'P3Y')
Add-StaticParameter -Name 'lookbackDays' -Label 'Usage lookback' -Default '30' -Pages @('summary', 'rate') -Description 'Days of usage Azure Advisor analyzed for reservation and savings plan recommendations.' -Values @('7 days', '7', '30 days', '30', '60 days', '60')
Add-RecommendationBase

$eligibleServices = "ServiceName has_any ('Virtual Machines', 'SQL Database', 'SQL Managed Instance', 'Cosmos DB', 'App Service', 'Fabric', 'Databricks', 'Synapse', 'Redis', 'PostgreSQL', 'MySQL', 'Data Explorer', 'Azure Files', 'Storage', 'Dedicated Host', 'VMware', 'Container Apps', 'Functions', 'Red Hat', 'NetApp', 'Backup', 'Kubernetes')"

#region Savings opportunities
Add-Note 'summary' @(0, 0, 24, 2) '**Savings opportunities** - Azure Advisor cost recommendations and FinOps hub Resource Graph checks, refreshed daily. Savings: Advisor''s estimate, or for clean-up items the resource''s cost of the last 30 days. Reservation recommendations follow **Reservation term** and **Usage lookback**.'

Add-Tile 'summary' 'Savings summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6) `
    -Description 'Advisor reports savings in its own currency (usually USD).' -Query ((@'
{{CURRENCY}}
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let monthlySpend = coalesce(toscalar(CostsInScope | where Day > latestDay - 30d | summarize sum(EffectiveCost)), 0.0);
let savings = coalesce(toscalar(ActiveRecommendations | summarize sum(MonthlySavings)), 0.0);
let recommendationCount = toscalar(ActiveRecommendations | count);
let affected = toscalar(ActiveRecommendations | where isnotempty(ResourceId) | summarize dcount(tolower(ResourceId)));
let carbon = coalesce(toscalar(ActiveRecommendations | summarize sum(CarbonSavings)), 0.0);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Potential savings / month', 2, 'Potential savings / year', 3, 'Recommendations', 4, 'Resources and scopes affected', 5, 'Savings vs monthly spend', 6, 'Carbon savings (kgCO2e / month)']
| extend Value = case(
    SortOrder == 1, money(savings),
    SortOrder == 2, money(savings * 12),
    SortOrder == 3, tostring(recommendationCount),
    SortOrder == 4, tostring(affected),
    SortOrder == 5, iff(monthlySpend == 0, '-', strcat(tostring(round(savings * 100.0 / monthlySpend, 1)), '%')),
    tostring(round(carbon, 1)))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'summary' 'Potential savings by recommendation' 'bar' @(0, 6, 12, 9) -Options (New-ChartOptions 'Recommendation' @('MonthlySavings') $null -HideLegend) -Query @'
ActiveRecommendations
| summarize MonthlySavings = round(sum(MonthlySavings), 2) by Recommendation
| where MonthlySavings > 0
| top 10 by MonthlySavings
'@

Add-Tile 'summary' 'Savings by optimization area' 'pie' @(12, 6, 6, 9) -Options (New-PieOptions 'Area' 'MonthlySavings' -CrossFilter @{ Area = 'recommendationAreas' }) -Query @'
ActiveRecommendations
| summarize MonthlySavings = round(sum(MonthlySavings), 2) by Area
| where MonthlySavings > 0
'@

Add-Tile 'summary' 'Recommendations by area' 'pie' @(18, 6, 6, 9) -Options (New-PieOptions 'Area' 'Recommendations' -CrossFilter @{ Area = 'recommendationAreas' }) -Query @'
ActiveRecommendations
| summarize Recommendations = count() by Area
'@

Add-Tile 'summary' 'Potential savings by subscription' 'column' @(0, 15, 12, 8) -Options (New-ChartOptions 'Subscription' @('MonthlySavings') @('Area') -CrossFilter @{ Subscription = 'subscriptions' }) -Query @'
ActiveRecommendations
| summarize MonthlySavings = round(sum(MonthlySavings), 2) by Subscription, Area
| order by MonthlySavings desc
'@

Add-Tile 'summary' 'Recommendations by impact and source' 'table' @(12, 15, 12, 8) -Options (New-TableOptions) -Query @'
ActiveRecommendations
| summarize Recommendations = count(), MonthlySavings = round(sum(MonthlySavings), 2) by Source, Impact
| order by MonthlySavings desc
'@

Add-Tile 'summary' 'All recommendations' 'table' @(0, 23, 24, 12) -Options (New-TableOptions @((New-ValueRule 'summary/savings' 'table' 'MonthlySavings' 'warm'))) -Query @'
ActiveRecommendations
| project Area, Recommendation, Resource, ResourceGroup, Subscription, Impact, MonthlySavings = round(MonthlySavings, 2), AnnualSavings = round(MonthlySavings * 12, 2), SavingsBasis,
    Term, LookbackDays, Action, Source, Portal
| order by MonthlySavings desc
'@
#endregion

#region Rate optimization
Add-Note 'rate' @(0, 0, 24, 2) '**Rate optimization** - commitment discounts (reservations and savings plans): coverage, the effective savings rate and Azure Advisor purchase recommendations for steady on-demand usage.'

Add-Tile 'rate' 'Commitment summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5) `
    -Description 'Coverage: share of usage cost on commitment discounts (last 30 days). Effective savings rate: (list - effective) / list, purchases excluded.' -Query ((@'
{{CURRENCY}}
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let recentUsage = CostsInScope | where Day > latestDay - 30d and ChargeCategory == 'Usage';
let usageCost = coalesce(toscalar(recentUsage | summarize sum(EffectiveCost)), 0.0);
let covered = coalesce(toscalar(recentUsage | where PricingCategory == 'Committed' or isnotempty(CommitmentDiscountId) | summarize sum(EffectiveCost)), 0.0);
let eligible = coalesce(toscalar(recentUsage | where PricingCategory == 'Standard' and isempty(CommitmentDiscountId) | where {{ELIGIBLE}} | summarize sum(EffectiveCost)), 0.0);
let listCost = coalesce(toscalar(CostsInPeriod | where ChargeCategory != 'Purchase' | summarize sum(ListCost)), 0.0);
let effectiveCost = coalesce(toscalar(CostsInPeriod | where ChargeCategory != 'Purchase' | summarize sum(EffectiveCost)), 0.0);
let rateSavings = coalesce(toscalar(ActiveRecommendations | where Area == 'Rate optimization' | summarize sum(MonthlySavings)), 0.0);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Commitment coverage', 2, 'On-demand spend on eligible services (30 days)', 3, 'Reservation and savings plan savings / month', 4, 'Effective savings rate', 5, 'Commitment savings in period']
| extend Value = case(
    SortOrder == 1, iff(usageCost == 0, '-', strcat(tostring(round(covered * 100.0 / usageCost, 1)), '%')),
    SortOrder == 2, money(eligible),
    SortOrder == 3, money(rateSavings),
    SortOrder == 4, iff(listCost == 0, '-', strcat(tostring(round((listCost - effectiveCost) * 100.0 / listCost, 1)), '%')),
    money(coalesce(toscalar(CostsInPeriod | where ChargeCategory != 'Purchase' | summarize sum(ContractedCost - EffectiveCost)), 0.0)))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{ELIGIBLE}}', $eligibleServices))

Add-Tile 'rate' 'Reservation and savings plan recommendations' 'table' @(0, 6, 24, 10) -Options (New-TableOptions @((New-ValueRule 'rate/savings' 'table' 'MonthlySavings' 'warm'))) `
    -Description 'Azure Advisor purchase recommendations for the selected term and lookback. Buy in the Azure portal (Reservations or Savings plans).' -Query @'
ActiveRecommendations
| where Area == 'Rate optimization'
| project Recommendation, ResourceType = iff(isnotempty(tostring(Details.x_ReservedResourceType)), tostring(Details.x_ReservedResourceType), 'Savings plan'),
    Sku = iff(isnotempty(tostring(Details.x_DisplaySKU)), tostring(Details.x_DisplaySKU), tostring(Details.x_Sku)), Region = tostring(Details.x_Region),
    Quantity = iff(isnotempty(tostring(Details.x_DisplayQty)), tostring(Details.x_DisplayQty), iff(isnotempty(tostring(Details.x_Commitment)), strcat(tostring(Details.x_Commitment), ' per hour'), '')),
    Term, LookbackDays, Scope = tostring(Details.x_Scope), MonthlySavings = round(MonthlySavings, 2), AnnualSavings = round(coalesce(toreal(Details.x_AnnualSavingsAmount), MonthlySavings * 12), 2), Subscription,
    Portal = iff(Recommendation has 'savings plan', 'https://portal.azure.com/#view/Microsoft_Azure_Billing/SavingsPlansBrowseBlade', 'https://portal.azure.com/#view/Microsoft_Azure_Reservations/CreateBlade')
| order by MonthlySavings desc
'@

Add-Tile 'rate' 'Steady on-demand spend on eligible services (last 30 days)' 'bar' @(0, 16, 12, 9) -Options (New-ChartOptions 'ServiceName' @('Cost') $null -HideLegend -CrossFilter @{ ServiceName = 'services' }) `
    -Description 'On-demand usage of services that offer reservations or savings plans, used on at least 20 of the last 30 days. Ignores the time range.' -Query (@'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
CostsInScope
| where Day > latestDay - 30d
| where ChargeCategory == 'Usage' and PricingCategory == 'Standard' and isempty(CommitmentDiscountId)
| where {{ELIGIBLE}}
| summarize Cost = round(sum(EffectiveCost), 2), ActiveDays = dcount(Day) by ServiceName
| where ActiveDays >= 20 and Cost > 0
| top 10 by Cost
| project ServiceName, Cost
'@).Replace('{{ELIGIBLE}}', $eligibleServices)

Add-Tile 'rate' 'Spend by pricing model' 'stackedcolumn' @(12, 16, 12, 9) -Options (New-ChartOptions 'Month' @('Cost') @('PricingModel')) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by Month, PricingModel
| order by Month asc, PricingModel asc
'@

Add-Tile 'rate' 'Reservation and savings plan savings by resource type' 'column' @(0, 25, 24, 8) -Options (New-ChartOptions 'ResourceType' @('MonthlySavings') @('Term') -CrossFilter @{}) -Query @'
ActiveRecommendations
| where Area == 'Rate optimization'
| extend ResourceType = iff(isempty(tostring(Details.x_ReservedResourceType)), 'Savings plan', tostring(Details.x_ReservedResourceType))
| summarize MonthlySavings = round(sum(MonthlySavings), 2) by ResourceType, Term
| order by MonthlySavings desc
'@
#endregion

#region Usage optimization
Add-Note 'usage' @(0, 0, 24, 2) '**Usage optimization** - right-size or shut down underused resources, clean up unused ones (unattached disks, network interfaces and public IP addresses, empty network security groups and plans) and stop non-production resources outside working days.'

$rightSize = "Recommendation has_any ('Right-size', 'underutilized', 'shutdown', 'Shutdown')"
Add-Tile 'usage' 'Usage optimization summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6) -Query ((@'
{{CURRENCY}}
let usageRecommendations = ActiveRecommendations | where Area == 'Usage optimization';
let rightSizeSavings = coalesce(toscalar(usageRecommendations | where {{RIGHTSIZE}} | summarize sum(MonthlySavings)), 0.0);
let cleanupSavings = coalesce(toscalar(usageRecommendations | where not({{RIGHTSIZE}}) | summarize sum(MonthlySavings)), 0.0);
let disks = toscalar(usageRecommendations | where Recommendation startswith 'Unattached (orphaned) disk' or Recommendation contains 'unattached disks' | summarize dcount(ResourceKey));
let addresses = toscalar(usageRecommendations | where Recommendation startswith 'Unattached (orphaned) public IP' or Recommendation contains 'unassociated public IP' | summarize dcount(ResourceKey));
let interfaces = toscalar(usageRecommendations | where Recommendation startswith 'Network interface is not attached' | summarize dcount(ResourceKey));
let securityGroups = toscalar(usageRecommendations | where Recommendation startswith 'Network security group is not associated' | summarize dcount(ResourceKey));
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Right-size and shut down / month', 2, 'Clean-up / month', 3, 'Unattached disks', 4, 'Unused public IP addresses', 5, 'Unattached network interfaces', 6, 'Empty network security groups']
| extend Value = case(
    SortOrder == 1, money(rightSizeSavings),
    SortOrder == 2, money(cleanupSavings),
    SortOrder == 3, tostring(disks),
    SortOrder == 4, tostring(addresses),
    SortOrder == 5, tostring(interfaces),
    tostring(securityGroups))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction).Replace('{{RIGHTSIZE}}', $rightSize))

Add-Tile 'usage' 'Right-size and shut down' 'table' @(0, 6, 24, 9) -Options (New-TableOptions @((New-ValueRule 'usage/rightsize' 'table' 'MonthlySavings' 'warm'))) `
    -Description 'Azure Advisor: virtual machines and databases with low CPU and memory use (95th percentile) over the observation period.' -Query (@'
ActiveRecommendations
| where Area == 'Usage optimization' and {{RIGHTSIZE}}
| project Recommendation, Resource, ResourceGroup, Subscription, CurrentSku = iff(isnotempty(tostring(Details.x_CurrentSku)), tostring(Details.x_CurrentSku), tostring(Details.x_DatabaseName)),
    Action = iff(isnotempty(Action), Action, tostring(Details.x_Recommended_SKU)), TargetSku = iff(isnotempty(tostring(Details.x_TargetSku)), tostring(Details.x_TargetSku), tostring(Details.x_Recommended_SKU)),
    CpuP95 = toreal(Details.x_MaxCpuP95), MemoryP95 = toreal(Details.x_MaxMemoryP95),
    MonthlySavings = round(MonthlySavings, 2), CarbonSavings = round(CarbonSavings, 2), Portal
| order by MonthlySavings desc
'@).Replace('{{RIGHTSIZE}}', $rightSize)

Add-Tile 'usage' 'Unused, idle and retiring resources' 'table' @(0, 15, 16, 10) -Options (New-TableOptions @((New-ValueRule 'usage/idle' 'table' 'CostLast30Days' 'warm'))) `
    -Description 'FinOps hub Resource Graph checks and Azure Advisor clean-up recommendations, with the cost each resource had in the last 30 days. Savings are estimated for unused resources only (their cost); retiring SKUs and other changes show Not estimated.' -Query (@'
ActiveRecommendations
| where Area == 'Usage optimization' and not({{RIGHTSIZE}})
| project Recommendation, Resource, ResourceType, ResourceGroup, Subscription, CostLast30Days = round(coalesce(ResourceCost30, 0.0), 2), MonthlySavings = round(MonthlySavings, 2), SavingsBasis, Source, Portal
| order by MonthlySavings desc, Recommendation asc
'@).Replace('{{RIGHTSIZE}}', $rightSize)

Add-Tile 'usage' 'Clean-up recommendations by type' 'bar' @(16, 15, 8, 10) -Options (New-ChartOptions 'Recommendation' @('Resources') $null -HideLegend) -Query (@'
ActiveRecommendations
| where Area == 'Usage optimization' and not({{RIGHTSIZE}})
| summarize Resources = count() by Recommendation
| top 10 by Resources
'@).Replace('{{RIGHTSIZE}}', $rightSize)

Add-Tile 'usage' 'Weekend spend of compute, web, database and analytics resources' 'table' @(0, 25, 24, 9) -Options (New-TableOptions @((New-ValueRule 'usage/weekend' 'table' 'WeekendSavingsPerMonth' 'warm'))) `
    -Description 'Resource groups that cost as much on Saturday and Sunday as on weekdays are candidates for auto-shutdown or scale-down schedules. Weekend savings per month = weekend daily average x 8.7 days.' -Query @'
CostsInPeriod
| where ServiceCategory in ('Compute', 'Web', 'Containers', 'Databases', 'Analytics')
| summarize Cost = sum(EffectiveCost) by Subscription, ResourceGroup, Day
| extend Weekend = dayofweek(Day) in (0d, 6d)
| summarize WeekdayAverage = avgif(Cost, not(Weekend)), WeekendAverage = avgif(Cost, Weekend), Days = count() by Subscription, ResourceGroup
| where WeekdayAverage > 0 and isnotnull(WeekendAverage)
| project ResourceGroup, Subscription, WeekdayAverage = round(WeekdayAverage, 2), WeekendAverage = round(WeekendAverage, 2), WeekendRatioPercent = round(WeekendAverage * 100.0 / WeekdayAverage, 1),
    WeekendSavingsPerMonth = round(WeekendAverage * 8.7, 2), Days
| order by WeekendSavingsPerMonth desc
| take 25
'@
#endregion

#region Licensing & sustainability
Add-Note 'licensing' @(0, 0, 24, 2) '**Licensing & sustainability** - Azure Hybrid Benefit candidates (Windows Server and SQL Server licenses with Software Assurance), Marketplace and third-party spend, and the carbon emissions that right-sizing would avoid (Azure Advisor).'

Add-Tile 'licensing' 'Licensing and carbon summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5) -Query ((@'
{{CURRENCY}}
let hybridBenefit = toscalar(ActiveRecommendations | where Area == 'Licensing' | count);
let carbon = coalesce(toscalar(ActiveRecommendations | summarize sum(CarbonSavings)), 0.0);
let carbonResources = toscalar(ActiveRecommendations | where CarbonSavings > 0 | count);
let thirdParty = coalesce(toscalar(CostsInPeriod | where isnotempty(PublisherName) and PublisherName !has 'Microsoft' | summarize sum(EffectiveCost)), 0.0);
let publishers = toscalar(CostsInPeriod | summarize dcount(PublisherName));
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Azure Hybrid Benefit candidates', 2, 'Carbon savings (kgCO2e / month)', 3, 'Resources with carbon savings', 4, 'Marketplace and third-party spend', 5, 'Publishers']
| extend Value = case(
    SortOrder == 1, tostring(hybridBenefit),
    SortOrder == 2, tostring(round(carbon, 1)),
    SortOrder == 3, tostring(carbonResources),
    SortOrder == 4, money(thirdParty),
    tostring(publishers))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'licensing' 'Azure Hybrid Benefit candidates' 'table' @(0, 6, 24, 7) -Options (New-TableOptions) `
    -Description 'Virtual machines and SQL virtual machines without Azure Hybrid Benefit. Applies when you own eligible licenses with Software Assurance or subscriptions.' -Query @'
ActiveRecommendations
| where Area == 'Licensing'
| project Recommendation, Resource, ResourceType, ResourceGroup, Subscription, CostLast30Days = round(coalesce(ResourceCost30, 0.0), 2), Source, Portal
'@

Add-Tile 'licensing' 'Carbon savings from right-sizing (kgCO2e / month)' 'bar' @(0, 13, 12, 9) -Options (New-ChartOptions 'Resource' @('CarbonSavings') $null -HideLegend) -Query @'
ActiveRecommendations
| where CarbonSavings > 0
| summarize CarbonSavings = round(sum(CarbonSavings), 3) by Resource
| top 15 by CarbonSavings
'@

Add-Tile 'licensing' 'Spend by publisher' 'table' @(12, 13, 12, 9) -Options (New-TableOptions) -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2), Services = dcount(ServiceName), Resources = dcount(ResourceId) by Publisher = iff(isempty(PublisherName), '(unknown)', PublisherName), ChargeCategory
| order by Cost desc
'@
#endregion
