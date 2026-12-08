# FinOps 3 - Allocation & chargeback (FinOps Framework: Allocation, Invoicing & chargeback, Policy & governance)
Start-Dashboard 'allocation' 'FinOps 3 - Allocation & chargeback' '03-allocation-chargeback.json'
Add-Page 'showback' 'Showback'
Add-Page 'invoice' 'Chargeback & invoices'
Add-Page 'compliance' 'Tag compliance'
Add-StandardFilters -Months 3
Add-QueryParameter -Name 'requiredTags' -Label 'Required tags' -Default 'query-result' -ValueColumn 'TagKey' -Pages @('compliance') `
    -Description 'Tag keys every resource should have (for example cost center, owner, environment). Lists the tag keys in use plus common FinOps tags. Default: the most used tag key.' -Query @'
let tagKeysInUse = Costs()
| where ChargePeriodStart >= ago(400d)
| mv-expand TagKey = bag_keys(Tags) to typeof(string)
| where isnotempty(TagKey)
| summarize Cost = sum(EffectiveCost) by TagKey;
tagKeysInUse
| union (datatable(TagKey: string)['CostCenter', 'Owner', 'Environment', 'Application', 'BusinessUnit', 'Project'] | where TagKey !in~ (tagKeysInUse | project TagKey) | extend Cost = real(null))
| order by Cost desc nulls last, TagKey asc
| project TagKey
'@

$tagValue = "iff(isempty(tostring(Tags[tagKey])), '(not tagged)', tostring(Tags[tagKey]))"

#region Showback
Add-Note 'showback' @(0, 0, 24, 2) '**Showback** - cost by the values of the tag chosen in the **Tag** filter (for example cost center, project or application) and by subscription and resource group. Click a slice to filter by that tag value.'

Add-Tile 'showback' 'Allocation summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5) -Query ((@'
{{CURRENCY}}
let total = coalesce(toscalar(CostsInPeriod | summarize sum(EffectiveCost)), 0.0);
let allocated = coalesce(toscalar(CostsInPeriod | where isnotempty(tostring(Tags[tagKey])) | summarize sum(EffectiveCost)), 0.0);
let valueCount = toscalar(CostsInPeriod | where isnotempty(tostring(Tags[tagKey])) | summarize dcount(tostring(Tags[tagKey])));
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Tag used for allocation', 2, 'Allocated cost', 3, 'Allocated share', 4, 'Unallocated cost', 5, 'Tag values']
| extend Value = case(
    SortOrder == 1, iff(isempty(tagKey), '(no tags yet)', tagKey),
    SortOrder == 2, money(allocated),
    SortOrder == 3, iff(total == 0, '-', strcat(tostring(round(allocated * 100.0 / total, 1)), '%')),
    SortOrder == 4, money(total - allocated),
    tostring(valueCount))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'showback' 'Cost by tag value' 'pie' @(0, 6, 8, 10) -Options (New-PieOptions 'TagValue' 'Cost' -CrossFilter @{ TagValue = 'tagValues' }) -Query (@'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by TagValue = {{TAG}}
| where Cost > 0
| top 12 by Cost
'@).Replace('{{TAG}}', $tagValue)

Add-Tile 'showback' 'Monthly cost by tag value' 'stackedcolumn' @(8, 6, 16, 10) -Options (New-ChartOptions 'Month' @('Cost') @('TagValue') -CrossFilter @{ TagValue = 'tagValues' }) -Query (@'
let topValues = CostsInPeriod | summarize Cost = sum(EffectiveCost) by TagValue = {{TAG}} | top 10 by Cost | project TagValue;
CostsInPeriod
| extend TagValue = {{TAG}}
| extend TagValue = iff(TagValue in (topValues), TagValue, 'Other')
| summarize Cost = round(sum(EffectiveCost), 2) by Month, TagValue
| order by Month asc, TagValue asc
'@).Replace('{{TAG}}', $tagValue)

Add-Tile 'showback' 'Showback by tag value and month' 'table' @(0, 16, 24, 8) -Options (New-TableOptions @((New-ValueRule 'showback/total' 'table' 'Total' 'blue'))) -Query (@'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by TagValue = {{TAG}}, Period = format_datetime(Month, 'yyyy-MM')
| as monthly
| union (monthly | summarize Cost = round(sum(Cost), 2) by TagValue, Period = 'Total')
| evaluate pivot(Period, sum(Cost), TagValue)
| order by column_ifexists('Total', 0.0) desc
'@).Replace('{{TAG}}', $tagValue)

Add-Tile 'showback' 'Showback by subscription and resource group' 'table' @(0, 24, 24, 10) -Options (New-TableOptions (@(New-ChangeRules 'showback/groups') + @(New-ValueRule 'showback/groups/cost' 'table' 'Cost' 'blue')) -CrossFilter @{ Subscription = 'subscriptions'; ResourceGroup = 'resourceGroups' }) `
    -Description 'Change: last 30 days against the 30 days before.' -Query (@'
let latestDay = coalesce(toscalar(CostsInScope | summarize max(Day)), startofday(now()));
let total = toscalar(CostsInPeriod | summarize sum(EffectiveCost));
let recent = CostsInScope | where Day > latestDay - 60d | summarize Last30 = sumif(EffectiveCost, Day > latestDay - 30d), Previous30 = sumif(EffectiveCost, Day <= latestDay - 30d) by Subscription, ResourceGroup;
CostsInPeriod
| summarize Cost = sum(EffectiveCost), Resources = dcount(ResourceId), TagValues = make_set({{TAG}}, 5) by Subscription, ResourceGroup
| join kind=leftouter recent on Subscription, ResourceGroup
| project Subscription, ResourceGroup, Cost = round(Cost, 2), SharePercent = iff(coalesce(total, 0.0) == 0, real(null), round(Cost * 100.0 / total, 1)),
    ChangePercent = iff(coalesce(Previous30, 0.0) == 0, real(null), round((Last30 - Previous30) * 100.0 / Previous30, 1)), Resources, TagValues = strcat_array(TagValues, ', ')
| order by Cost desc
'@).Replace('{{TAG}}', $tagValue)
#endregion

#region Chargeback & invoices
Add-Note 'invoice' @(0, 0, 24, 2) '**Chargeback & invoices** - billed cost (what the invoice shows) against effective cost (amortized, what is charged back) by billing period, charge type and billing hierarchy. Open billing periods are not invoiced yet.'

Add-Tile 'invoice' 'Billing summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 6) -Query ((@'
{{CURRENCY}}
let billed = coalesce(toscalar(CostsInPeriod | summarize sum(BilledCost)), 0.0);
let effective = coalesce(toscalar(CostsInPeriod | summarize sum(EffectiveCost)), 0.0);
let listCost = coalesce(toscalar(CostsInPeriod | summarize sum(ListCost)), 0.0);
let periods = toscalar(CostsInPeriod | summarize dcount(BillingPeriodStart));
let charges = toscalar(CostsInPeriod | count);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Billed cost', 2, 'Effective cost', 3, 'Amortization (billed - effective)', 4, 'List cost', 5, 'Billing periods', 6, 'Charges']
| extend Value = case(
    SortOrder == 1, money(billed),
    SortOrder == 2, money(effective),
    SortOrder == 3, money(billed - effective),
    SortOrder == 4, money(listCost),
    SortOrder == 5, tostring(periods),
    tostring(charges))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'invoice' 'Invoice view by billing period and subscription' 'table' @(0, 6, 24, 9) -Options (New-TableOptions @(
        (New-ConditionRule 'invoice/open' 'table' 'Invoice' '==' 'Open (not invoiced yet)' 'yellow' 'warning' 'Not invoiced yet' 'Invoice'),
        (New-ValueRule 'invoice/billed' 'table' 'BilledCost' 'blue')) -CrossFilter @{ Subscription = 'subscriptions' }) -Query @'
CostsInPeriod
| extend BillingPeriod = format_datetime(coalesce(BillingPeriodStart, Month), 'yyyy-MM')
| summarize BilledCost = sum(BilledCost), EffectiveCost = sum(EffectiveCost), ListCost = sum(ListCost), Invoices = make_set_if(InvoiceId, isnotempty(InvoiceId)), Charges = count(), Currency = take_any(BillingCurrency) by BillingPeriod, Subscription
| project BillingPeriod, Subscription, BilledCost = round(BilledCost, 2), EffectiveCost = round(EffectiveCost, 2), ListCost = round(ListCost, 2), Amortization = round(BilledCost - EffectiveCost, 2),
    Invoice = iff(array_length(Invoices) == 0, 'Open (not invoiced yet)', strcat_array(Invoices, ', ')), Charges, Currency
| order by BillingPeriod desc, BilledCost desc
'@

Add-Tile 'invoice' 'Billed cost by billing period and charge category' 'stackedcolumn' @(0, 15, 12, 9) -Options (New-ChartOptions 'BillingPeriod' @('BilledCost') @('ChargeCategory')) -Query @'
CostsInPeriod
| summarize BilledCost = round(sum(BilledCost), 2) by BillingPeriod = format_datetime(coalesce(BillingPeriodStart, Month), 'yyyy-MM'), ChargeCategory = iff(isempty(ChargeCategory), '(none)', ChargeCategory)
| order by BillingPeriod asc
'@

Add-Tile 'invoice' 'Charges by category, class and frequency' 'table' @(12, 15, 12, 9) -Options (New-TableOptions) `
    -Description 'FOCUS charge categories (usage, purchase, tax, credit, adjustment), classes (corrections) and frequencies (usage-based, recurring, one-time).' -Query @'
CostsInPeriod
| summarize BilledCost = round(sum(BilledCost), 2), EffectiveCost = round(sum(EffectiveCost), 2), Charges = count()
    by ChargeCategory = iff(isempty(ChargeCategory), '(none)', ChargeCategory), ChargeClass = iff(isempty(ChargeClass), 'Regular', ChargeClass), ChargeFrequency = iff(isempty(ChargeFrequency), '(none)', ChargeFrequency)
| order by EffectiveCost desc
'@

Add-Tile 'invoice' 'Billing hierarchy' 'table' @(0, 24, 16, 8) -Options (New-TableOptions) -Description 'Billing account, billing profile and invoice section (Microsoft Customer Agreement) or enrollment (Enterprise Agreement).' -Query @'
CostsInPeriod
| extend BillingAccount = iff(isempty(BillingAccountName), BillingAccountId, BillingAccountName)
| extend BillingProfile = tostring(column_ifexists('x_BillingProfileName', '')), InvoiceSection = tostring(column_ifexists('x_InvoiceSectionName', ''))
| summarize BilledCost = round(sum(BilledCost), 2), EffectiveCost = round(sum(EffectiveCost), 2), Subscriptions = dcount(Subscription)
    by BillingAccount, BillingProfile = iff(isempty(BillingProfile), '(n/a)', BillingProfile), InvoiceSection = iff(isempty(InvoiceSection), '(n/a)', InvoiceSection), BillingAccountType = iff(isempty(BillingAccountType), '(n/a)', BillingAccountType)
| order by BilledCost desc
'@

Add-Tile 'invoice' 'Cost by publisher' 'pie' @(16, 24, 8, 8) -Options (New-PieOptions 'Publisher' 'Cost') -Description 'Microsoft services against Marketplace and third-party publishers.' -Query @'
CostsInPeriod
| summarize Cost = round(sum(EffectiveCost), 2) by Publisher = iff(isempty(PublisherName), '(unknown)', PublisherName)
| where Cost != 0
| top 10 by Cost
'@
#endregion

#region Tag compliance
Add-Note 'compliance' @(0, 0, 24, 2) '**Tag compliance** - choose the tag keys every resource should have in **Required tags**. A resource is compliant when it has all of them. Missing tags make showback and chargeback incomplete.'

Add-Tile 'compliance' 'Compliance summary' 'multistat' @(0, 2, 24, 4) -HideTitle -Options (New-MultiStatOptions -Width 5) -Query ((@'
{{CURRENCY}}
let required = iff(isempty(requiredTags), dynamic([]), requiredTags);
let resources = CostsInPeriod
    | where isnotempty(ResourceId)
    | summarize Cost = sum(EffectiveCost), Tags = take_any(Tags) by ResourceId
    | mv-apply Key = required to typeof(string) on (summarize Missing = countif(isempty(tostring(Tags[Key]))))
    | extend Compliant = Missing == 0;
let total = coalesce(toscalar(resources | summarize sum(Cost)), 0.0);
let compliantCost = coalesce(toscalar(resources | where Compliant | summarize sum(Cost)), 0.0);
let nonCompliant = toscalar(resources | where not(Compliant) | count);
{{MONEY}}
datatable(SortOrder: int, Label: string)[1, 'Required tags', 2, 'Compliant cost', 3, 'Non-compliant cost', 4, 'Non-compliant resources', 5, 'Resources checked']
| extend Value = case(
    SortOrder == 1, iff(array_length(required) == 0, '(none selected)', strcat_array(required, ', ')),
    SortOrder == 2, iff(total == 0, '-', strcat(tostring(round(compliantCost * 100.0 / total, 1)), '%')),
    SortOrder == 3, money(total - compliantCost),
    SortOrder == 4, tostring(nonCompliant),
    tostring(toscalar(resources | count)))
| order by SortOrder asc
| project Label, Value
'@).Replace('{{CURRENCY}}', $script:CurrencyLet).Replace('{{MONEY}}', $script:MoneyFunction))

Add-Tile 'compliance' 'Coverage by required tag (% of cost)' 'bar' @(0, 6, 12, 9) -Options (New-ChartOptions 'TagKey' @('CoveragePercent') $null -HideLegend) -Query @'
let required = iff(isempty(requiredTags), dynamic([]), requiredTags);
CostsInPeriod
| where isnotempty(ResourceId)
| mv-expand TagKey = required to typeof(string)
| summarize Cost = sum(EffectiveCost), Tagged = sumif(EffectiveCost, isnotempty(tostring(Tags[TagKey]))) by TagKey
| project TagKey, CoveragePercent = iff(Cost == 0, 0.0, round(Tagged * 100.0 / Cost, 1))
| order by CoveragePercent asc
'@

Add-Tile 'compliance' 'Compliant and non-compliant cost by subscription' 'stackedcolumn' @(12, 6, 12, 9) -Options (New-ChartOptions 'Subscription' @('Cost') @('Compliance') -CrossFilter @{ Subscription = 'subscriptions' }) -Query @'
let required = iff(isempty(requiredTags), dynamic([]), requiredTags);
CostsInPeriod
| where isnotempty(ResourceId)
| summarize Cost = sum(EffectiveCost), Tags = take_any(Tags), Subscription = take_any(Subscription) by ResourceId
| mv-apply Key = required to typeof(string) on (summarize Missing = countif(isempty(tostring(Tags[Key]))))
| summarize Cost = round(sum(Cost), 2) by Subscription, Compliance = iff(Missing == 0, 'Compliant', 'Missing required tags')
| order by Subscription asc
'@

Add-Tile 'compliance' 'Resources missing required tags' 'table' @(0, 15, 24, 10) -Options (New-TableOptions @((New-ValueRule 'compliance/cost' 'table' 'Cost' 'warm'))) -Query @'
let required = iff(isempty(requiredTags), dynamic([]), requiredTags);
CostsInPeriod
| where isnotempty(ResourceId)
| summarize Cost = sum(EffectiveCost), Tags = take_any(Tags), Resource = take_any(Resource), ResourceType = take_any(ResourceTypeName), ResourceGroup = take_any(ResourceGroup), Subscription = take_any(Subscription) by ResourceId
| mv-apply Key = required to typeof(string) on (summarize MissingTags = make_set_if(Key, isempty(tostring(Tags[Key]))))
| where array_length(MissingTags) > 0
| top 100 by Cost
| project Resource, ResourceType, ResourceGroup, Subscription, MissingTags = strcat_array(MissingTags, ', '), Cost = round(Cost, 2), Portal = strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview')
'@

Add-Tile 'compliance' 'Tag inventory' 'table' @(0, 25, 24, 9) -Options (New-TableOptions @((New-ValueRule 'compliance/inventory' 'table' 'CoveragePercent' 'blue'))) `
    -Description 'Every tag key in use: values, resources and the share of cost it covers. Similar keys with different spelling are candidates for consolidation.' -Query @'
let total = toscalar(CostsInPeriod | summarize sum(EffectiveCost));
CostsInPeriod
| mv-expand TagKey = bag_keys(Tags) to typeof(string)
| where isnotempty(TagKey)
| summarize Cost = sum(EffectiveCost), Values = dcount(tostring(Tags[TagKey])), Resources = dcount(ResourceId), Examples = make_set(tostring(Tags[TagKey]), 4) by TagKey
| project TagKey, Values, Resources, Cost = round(Cost, 2), CoveragePercent = iff(coalesce(total, 0.0) == 0, real(null), round(Cost * 100.0 / total, 1)), Examples = strcat_array(Examples, ', ')
| order by Cost desc
'@
#endregion
