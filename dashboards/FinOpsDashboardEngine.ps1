#Requires -Version 7.2
<#
.SYNOPSIS
    Shared building blocks for the FinOps insights dashboards (Microsoft Fabric real-time dashboards, schema version 60).
    Dot-sourced by Build-FinOpsDashboards.ps1; each file in definitions\ describes one dashboard with these functions.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Fabric eventhouses reject these words as let names (they are keywords of other operators).
$script:ReservedNames = 'last', 'first', 'others', 'to', 'kind', 'by'
$script:Built = [System.Collections.Generic.List[object]]::new()

function New-Id([string] $Key) {
    $hash = [System.Security.Cryptography.MD5]::HashData([Text.Encoding]::UTF8.GetBytes("finops-insights/$Key".ToLowerInvariant()))
    return [guid]::new($hash).ToString()
}

function Start-Dashboard([string] $Key, [string] $Title, [string] $File) {
    $script:D = [pscustomobject]@{
        Key          = $Key
        Title        = $Title
        File         = $File
        DataSourceId = (New-Id "$Key/dataSource")
        Pages        = [System.Collections.Generic.List[object]]::new()
        PageIds      = @{}
        Queries      = [System.Collections.Generic.List[object]]::new()
        Tiles        = [System.Collections.Generic.List[object]]::new()
        Parameters   = [System.Collections.Generic.List[object]]::new()
        ParameterIds = @{}
        BaseQueries  = [System.Collections.Generic.List[object]]::new()
        Variables    = [System.Collections.Generic.List[string]]::new()
    }
}

function Add-Query([string] $Key, [string] $Text) {
    $body = $Text.Trim()
    foreach ($word in $script:ReservedNames) { if ($body -match "(?m)\blet\s+$word\s*=") { throw "[$($script:D.Key)] query '$Key' uses the reserved name '$word' in a let statement." } }
    foreach ($name in $script:D.Variables) { if ($body -cmatch "(?m)\blet\s+$([regex]::Escape($name))\s*=") { throw "[$($script:D.Key)] query '$Key' redefines the parameter or base query '$name'." } }
    if ($body -match '\bformat_number\s*\(') { throw "[$($script:D.Key)] query '$Key' uses format_number(), which Fabric eventhouses do not support." }
    $id = New-Id "$($script:D.Key)/query/$Key"
    if (@($script:D.Queries | Where-Object { $_.id -eq $id }).Count) { throw "[$($script:D.Key)] duplicate query key '$Key'." }
    $used = @($script:D.Variables | Where-Object { $body -cmatch "(?<![\w/'.-])$([regex]::Escape($_))(?![\w'-])" })
    $script:D.Queries.Add([ordered]@{ dataSource = [ordered]@{ kind = 'inline'; dataSourceId = $script:D.DataSourceId }; text = $body; id = $id; usedVariables = $used })
    return $id
}

function Add-Parameter([System.Collections.IDictionary] $Definition) {
    $script:D.Parameters.Add($Definition)
    if ($Definition.kind -eq 'duration') {
        $script:D.Variables.Add([string]$Definition.beginVariableName)
        $script:D.Variables.Add([string]$Definition.endVariableName)
        $script:D.ParameterIds['_time'] = $Definition.id
    }
    else {
        $script:D.Variables.Add([string]$Definition.variableName)
        $script:D.ParameterIds[[string]$Definition.variableName] = $Definition.id
    }
}

function Get-ShowOnPages([string[]] $Pages) {
    if (-not $Pages) { return [ordered]@{ kind = 'all' } }
    return [ordered]@{ kind = 'selection'; pageIds = @($Pages | ForEach-Object { $script:D.PageIds[$_] }) }
}

function Add-QueryParameter {
    param(
        [string] $Name, [string] $Label, [string] $Description, [string] $Query, [string] $ValueColumn, [string] $LabelColumn,
        [ValidateSet('scalar', 'array')][string] $Selection = 'array', [ValidateSet('all', 'query-result')][string] $Default = 'all', [string[]] $Pages
    )
    $queryId = Add-Query "parameter/$Name" $Query
    $definition = [ordered]@{
        kind = 'string'; id = (New-Id "$($script:D.Key)/parameter/$Name"); displayName = $Label; description = $Description
        variableName = $Name; selectionType = $Selection; includeAllOption = ($Selection -eq 'array')
    }
    if ($Selection -eq 'array') { $definition['allIsNull'] = $true }
    $definition['defaultValue'] = [ordered]@{ kind = $Default }
    $columns = [ordered]@{ value = $ValueColumn }
    if ($LabelColumn) { $columns['label'] = $LabelColumn }
    $definition['dataSource'] = [ordered]@{ kind = 'query'; columns = $columns; queryRef = [ordered]@{ kind = 'query'; queryId = $queryId } }
    $definition['showOnPages'] = Get-ShowOnPages $Pages
    Add-Parameter $definition
}

function Add-StaticParameter {
    param(
        [string] $Name, [string] $Label, [string] $Description, [ValidateSet('string', 'int', 'real')][string] $Kind = 'string',
        [object[]] $Values, $Default, [ValidateSet('scalar', 'array')][string] $Selection = 'scalar', [string[]] $Pages
    )
    $definition = [ordered]@{
        kind = $Kind; id = (New-Id "$($script:D.Key)/parameter/$Name"); displayName = $Label; description = $Description
        variableName = $Name; selectionType = $Selection; includeAllOption = ($Selection -eq 'array')
    }
    if ($Selection -eq 'array') {
        $definition['allIsNull'] = $true
        $definition['defaultValue'] = [ordered]@{ kind = 'all' }
    }
    else { $definition['defaultValue'] = [ordered]@{ kind = 'value'; value = $Default } }
    $definition['dataSource'] = [ordered]@{ kind = 'static'; values = @(for ($i = 0; $i -lt $Values.Count; $i += 2) { [ordered]@{ displayText = [string]$Values[$i]; value = $Values[$i + 1] } }) }
    $definition['showOnPages'] = Get-ShowOnPages $Pages
    Add-Parameter $definition
}

function Add-FreeTextParameter([string] $Name, [string] $Label, [string] $Description, [ValidateSet('string', 'real')][string] $Kind, $Default, [string[]] $Pages) {
    Add-Parameter ([ordered]@{
            kind = $Kind; selectionType = 'freetext'; id = (New-Id "$($script:D.Key)/parameter/$Name"); displayName = $Label; variableName = $Name
            description = $Description; defaultValue = [ordered]@{ kind = 'value'; value = $Default }; showOnPages = (Get-ShowOnPages $Pages)
        })
}

function Add-BaseQuery([string] $Name, [string] $Text) {
    if ($Text -match '(?m)^\s*let\s') { throw "[$($script:D.Key)] base query '$Name' must not contain let statements." }
    $queryId = Add-Query "base/$Name" $Text
    $script:D.BaseQueries.Add([ordered]@{ id = (New-Id "$($script:D.Key)/baseQuery/$Name"); queryId = $queryId; variableName = $Name })
    $script:D.Variables.Add($Name)
}

function Add-Page([string] $Key, [string] $Name) {
    $script:D.PageIds[$Key] = New-Id "$($script:D.Key)/page/$Key"
    $script:D.Pages.Add([ordered]@{ name = $Name; id = $script:D.PageIds[$Key] })
}

function Add-Tile {
    param(
        [string] $Page, [string] $Title, [string] $Visual, [int[]] $Layout, [string] $Query,
        [System.Collections.IDictionary] $Options = ([ordered]@{}), [string] $Description, [string] $Markdown, [switch] $HideTitle
    )
    $key = "$Page/$Title/$($Layout -join ',')"
    $tile = [ordered]@{ id = (New-Id "$($script:D.Key)/tile/$key"); title = $Title }
    if ($HideTitle) { $tile['hideTitle'] = $true }
    if ($Description) { $tile['description'] = $Description }
    $tile['visualType'] = $Visual
    $tile['pageId'] = $script:D.PageIds[$Page]
    $tile['layout'] = [ordered]@{ x = $Layout[0]; y = $Layout[1]; width = $Layout[2]; height = $Layout[3] }
    if ($Query) { $tile['queryRef'] = [ordered]@{ kind = 'query'; queryId = (Add-Query "tile/$key" $Query) } }
    if ($Markdown) { $tile['markdownText'] = $Markdown.Trim() }
    $tile['visualOptions'] = $Options
    $script:D.Tiles.Add($tile)
}

function Add-Note([string] $Page, [int[]] $Layout, [string] $Markdown) {
    Add-Tile -Page $Page -Title 'About' -Visual 'markdownCard' -Layout $Layout -HideTitle -Markdown $Markdown
}

#region Visual options (same structure as the dashboards Fabric saves, schema version 60)
function New-CrossFilter([hashtable] $Map) {
    # Column of the visual -> parameter variable name. Clicking a data point sets the parameter (filters the dashboard).
    if (-not $Map) { return , @() }
    return , @(foreach ($column in @($Map.Keys | Sort-Object)) { [ordered]@{ interaction = 'column'; property = $column; parameterId = $script:D.ParameterIds[$Map[$column]]; disabled = $false } })
}

function New-Drillthrough([string] $Page, [hashtable] $Pairs) {
    if (-not $Page) { return , @() }
    $items = @(foreach ($column in @($Pairs.Keys | Sort-Object)) { [ordered]@{ property = $column; parameterId = $script:D.ParameterIds[$Pairs[$column]] } })
    return , @([ordered]@{ pairs = $items; destinationPages = @($script:D.PageIds[$Page]); notes = '' })
}

function New-ChartOptions {
    param([AllowNull()][string] $X, [AllowNull()][string[]] $Y, [AllowNull()][string[]] $Series, [switch] $HideLegend, [string] $YLabel = '', [hashtable] $CrossFilter, [string] $Legend = 'bottom')
    return [ordered]@{
        multipleYAxes        = [ordered]@{
            base               = [ordered]@{ id = '-1'; label = $YLabel; columns = @(); yAxisMaximumValue = $null; yAxisMinimumValue = $null; yAxisScale = 'linear'; horizontalLines = @() }
            additional         = @()
            showMultiplePanels = $false
        }
        hideLegend           = [bool]$HideLegend
        legendLocation       = $Legend
        xColumnTitle         = ''
        xColumn              = $(if ($X) { $X } else { $null })
        yColumns             = $(if ($Y) { , @($Y) } else { $null })
        seriesColumns        = $(if ($Series) { , @($Series) } else { $null })
        xAxisScale           = 'linear'
        verticalLine         = ''
        crossFilterDisabled  = $false
        drillthroughDisabled = $false
        crossFilter          = (New-CrossFilter $CrossFilter)
        drillthrough         = @()
        selectedDataOnLoad   = [ordered]@{ all = $true; limit = 10 }
        dataPointsTooltip    = [ordered]@{ all = $false; limit = 1 }
    }
}

function New-PieOptions([string] $X, [string] $Y, [string] $Kind = 'donut', [hashtable] $CrossFilter) {
    return [ordered]@{
        hideLegend = $false; legendLocation = 'bottom'; xColumn = $X; yColumns = @($Y); seriesColumns = $null
        crossFilterDisabled = $false; drillthroughDisabled = $false; labelDisabled = $false; pie__label = @('name', 'percentage')
        tooltipDisabled = $false; pie__tooltip = @('name', 'percentage', 'value'); pie__orderBy = 'size'; pie__kind = $Kind
        pie__topNSlices = $null; crossFilter = (New-CrossFilter $CrossFilter); drillthrough = @()
    }
}

function New-TableOptions([object[]] $Rules = @(), [hashtable] $CrossFilter, [string] $DrillPage, [hashtable] $DrillPairs) {
    return [ordered]@{
        table__enableRenderLinks = $true; colorRulesDisabled = (@($Rules).Count -eq 0); colorStyle = 'light'; crossFilterDisabled = $false
        drillthroughDisabled = $false; crossFilter = (New-CrossFilter $CrossFilter); drillthrough = (New-Drillthrough $DrillPage $DrillPairs)
        table__renderLinks = @(); colorRules = @($Rules)
    }
}

function New-MultiStatOptions([int] $Width, [int] $Height = 1, [object[]] $Rules = @()) {
    return [ordered]@{
        multiStat__textSize = 'auto'; multiStat__valueColumn = 'Value'; colorRulesDisabled = (@($Rules).Count -eq 0); colorStyle = 'light'
        multiStat__displayOrientation = 'horizontal'; multiStat__labelColumn = 'Label'; multiStat__slot = [ordered]@{ width = $Width; height = $Height }
        colorRules = @($Rules)
    }
}

function New-ConditionRule([string] $Key, [string] $Visual, [string] $Column, [string] $Operator, [string] $Value, [string] $Color, [AllowNull()][string] $Icon, [string] $Tag, [AllowNull()][string] $ApplyToColumn) {
    return [ordered]@{
        id = (New-Id "$($script:D.Key)/rule/$Key"); ruleType = 'colorByCondition'; applyToColumn = $(if ($ApplyToColumn) { $ApplyToColumn } else { $null }); hideText = $false
        applyTo = 'cells'; conditions = @([ordered]@{ column = $Column; operator = $Operator; values = @($Value) }); chainingOperator = 'and'
        colorStyle = 'bold'; color = $Color; tag = $Tag; icon = $(if ($Icon) { $Icon } else { $null }); ruleName = $Tag; visualType = $Visual
    }
}

function New-ValueRule([string] $Key, [string] $Visual, [string] $Column, [string] $Theme) {
    return [ordered]@{
        id = (New-Id "$($script:D.Key)/rule/$Key"); ruleName = "$Column scale"; applyTo = 'cells'; visualType = $Visual; ruleType = 'colorByValue'
        column = $Column; themeName = $Theme; maxValue = $null; minValue = $null; reverseTheme = $false
    }
}

function New-StatusRules([string] $Key, [string] $Visual, [string] $Column = 'Status') {
    # good / warning / bad status values of KPI rows.
    return @(
        (New-ConditionRule "$Key/good" $Visual $Column '==' 'good' 'green' 'completed' 'On target' $null),
        (New-ConditionRule "$Key/warning" $Visual $Column '==' 'warning' 'yellow' 'warning' 'Needs attention' $null),
        (New-ConditionRule "$Key/bad" $Visual $Column '==' 'bad' 'red' 'critical' 'Action needed' $null))
}

function New-ChangeRules([string] $Key, [string] $Column = 'ChangePercent') {
    return @(
        (New-ConditionRule "$Key/up" 'table' $Column '>' '10' 'red' 'arrowUp' 'Up more than 10%' $Column),
        (New-ConditionRule "$Key/down" 'table' $Column '<' '0' 'green' 'arrowDown' 'Down' $Column))
}
#endregion

#region KQL snippets
# Amount with thousands separators and the currency (Fabric eventhouses do not support format_number()).
# Needs a "currency" let statement before it.
$script:MoneyFunction = @'
let money = (value: real) {
    let amount = round(abs(value), 2);
    let whole = tolong(amount);
    let cents = tolong(round((amount - whole) * 100, 0));
    iff(isnull(value), '-', strcat(iff(value < 0, '-', ''), reverse(strcat_array(extract_all(@'(\d{1,3})', reverse(tostring(whole))), ',')), '.', iff(cents < 10, '0', ''), tostring(cents), iff(isempty(currency), '', strcat(' ', currency))))
};
'@
$script:CurrencyLet = "let currency = coalesce(toscalar(CostsInScope | summarize take_any(BillingCurrency)), '');"
$script:PortalLink = "strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview')"
$script:AiFilter = "(ServiceCategory == 'AI and Machine Learning' or ServiceName has_any ('OpenAI', 'Cognitive', 'AI Services', 'Machine Learning', 'AI Foundry', 'Bot Service', 'AI Search'))"
#endregion

#region Standard filters and base queries
function Add-StandardFilters([int] $Months = 3) {
    <# Time range, currency, subscription, resource group, region, service category, service and tag filters, plus the
       CostsInScope (all filters except the time range) and CostsInPeriod (all filters) base queries. Resource group,
       service and tag value lists depend on the subscription, service category and tag key selections. #>
    Add-Parameter ([ordered]@{
            kind = 'duration'; id = (New-Id "$($script:D.Key)/parameter/timeRange"); displayName = 'Time range'
            description = 'Charge period of the costs. Tiles that compare periods, forecast or detect anomalies use their own windows (see the tile descriptions).'
            beginVariableName = '_startTime'; endVariableName = '_endTime'; defaultValue = [ordered]@{ kind = 'dynamic'; count = $Months; unit = 'months' }
            showOnPages = [ordered]@{ kind = 'all' }
        })
    Add-QueryParameter -Name 'selectedBillingCurrency' -Label 'Currency' -Selection 'scalar' -Default 'query-result' -ValueColumn 'BillingCurrency' -LabelColumn 'Label' `
        -Description 'Billing currency. Costs in different currencies are not converted, so totals use one currency at a time.' -Query @'
let currencies = Costs()
    | where ChargePeriodStart >= ago(400d)
    | where isnotempty(BillingCurrency)
    | summarize Cost = sum(EffectiveCost) by BillingCurrency;
let currencyCount = toscalar(currencies | count);
currencies
| project BillingCurrency, Label = BillingCurrency, SortOrder = 0, Cost
| union (
    print BillingCurrency = '', Label = iff(currencyCount == 0, '(no data yet)', 'All currencies (not converted)'), SortOrder = 1, Cost = 0.0
    | where currencyCount != 1
)
| order by SortOrder asc, Cost desc
| project BillingCurrency, Label
'@
    Add-QueryParameter -Name 'subscriptions' -Label 'Subscription' -ValueColumn 'Subscription' -Description 'Subscriptions (FOCUS sub accounts).' -Query @'
Costs()
| where ChargePeriodStart >= ago(400d)
| summarize Cost = sum(EffectiveCost) by Subscription = iff(isempty(SubAccountName), '(billing account)', SubAccountName)
| order by Cost desc
| project Subscription
'@
    Add-QueryParameter -Name 'resourceGroups' -Label 'Resource group' -ValueColumn 'ResourceGroup' -Description 'Resource groups of the selected subscriptions.' -Query @'
Costs()
| where ChargePeriodStart >= ago(400d)
| extend Subscription = iff(isempty(SubAccountName), '(billing account)', SubAccountName)
| where isempty(subscriptions) or array_length(subscriptions) == 0 or Subscription in (subscriptions)
| summarize Cost = sum(EffectiveCost) by ResourceGroup = iff(isempty(x_ResourceGroupName), '(no resource group)', tolower(x_ResourceGroupName))
| order by Cost desc
| project ResourceGroup
'@
    Add-QueryParameter -Name 'regions' -Label 'Region' -ValueColumn 'Region' -Description 'Azure regions.' -Query @'
Costs()
| where ChargePeriodStart >= ago(400d)
| summarize Cost = sum(EffectiveCost) by Region = iff(isempty(RegionName), '(no region)', RegionName)
| order by Cost desc
| project Region
'@
    Add-QueryParameter -Name 'serviceCategories' -Label 'Service category' -ValueColumn 'ServiceCategory' -Description 'FOCUS service categories.' -Query @'
Costs()
| where ChargePeriodStart >= ago(400d)
| summarize Cost = sum(EffectiveCost) by ServiceCategory = iff(isempty(ServiceCategory), 'Other', ServiceCategory)
| order by Cost desc
| project ServiceCategory
'@
    Add-QueryParameter -Name 'services' -Label 'Service' -ValueColumn 'ServiceName' -Description 'Services of the selected service categories.' -Query @'
Costs()
| where ChargePeriodStart >= ago(400d)
| extend ServiceCategory = iff(isempty(ServiceCategory), 'Other', ServiceCategory)
| where isempty(serviceCategories) or array_length(serviceCategories) == 0 or ServiceCategory in (serviceCategories)
| summarize Cost = sum(EffectiveCost) by ServiceName = iff(isempty(ServiceName), '(unknown service)', ServiceName)
| order by Cost desc
| project ServiceName
'@
    Add-QueryParameter -Name 'tagKey' -Label 'Tag' -Selection 'scalar' -Default 'query-result' -ValueColumn 'TagKey' -LabelColumn 'Label' `
        -Description 'Tag key used by the "by tag" visuals and by the Tag value filter.' -Query @'
let tagKeys = Costs()
    | where ChargePeriodStart >= ago(400d)
    | mv-expand TagKey = bag_keys(Tags) to typeof(string)
    | where isnotempty(TagKey)
    | summarize Cost = sum(EffectiveCost) by TagKey;
let keyCount = toscalar(tagKeys | count);
tagKeys
| project TagKey, Label = TagKey, SortOrder = 0, Cost
| union (print TagKey = '', Label = '(no tags yet)', SortOrder = 1, Cost = 0.0 | where keyCount == 0)
| order by SortOrder asc, Cost desc
| project TagKey, Label
'@
    Add-QueryParameter -Name 'tagValues' -Label 'Tag value' -ValueColumn 'TagValue' -Description 'Values of the selected tag.' -Query @'
Costs()
| where ChargePeriodStart >= ago(400d)
| extend TagValue = tostring(Tags[tagKey])
| where isnotempty(TagValue)
| summarize Cost = sum(EffectiveCost) by TagValue
| order by Cost desc
| project TagValue
'@
    Add-BaseQuery 'CostsInScope' @'
Costs()
| extend Day = startofday(ChargePeriodStart), Month = startofmonth(ChargePeriodStart)
| extend Subscription = iff(isempty(SubAccountName), '(billing account)', SubAccountName)
| extend ResourceGroup = iff(isempty(x_ResourceGroupName), '(no resource group)', tolower(x_ResourceGroupName))
| extend Region = iff(isempty(RegionName), '(no region)', RegionName)
| extend ServiceCategory = iff(isempty(ServiceCategory), 'Other', ServiceCategory)
| extend ServiceName = iff(isempty(ServiceName), '(unknown service)', ServiceName)
| where isempty(selectedBillingCurrency) or BillingCurrency == selectedBillingCurrency
| where isempty(subscriptions) or array_length(subscriptions) == 0 or Subscription in (subscriptions)
| where isempty(resourceGroups) or array_length(resourceGroups) == 0 or ResourceGroup in (resourceGroups)
| where isempty(regions) or array_length(regions) == 0 or Region in (regions)
| where isempty(serviceCategories) or array_length(serviceCategories) == 0 or ServiceCategory in (serviceCategories)
| where isempty(services) or array_length(services) == 0 or ServiceName in (services)
| where isempty(tagValues) or array_length(tagValues) == 0 or tostring(Tags[tagKey]) in (tagValues)
| extend Resource = iff(isempty(ResourceName), '(no resource)', ResourceName)
| extend ResourceTypeName = iff(isempty(ResourceType), '(no resource type)', ResourceType)
| extend Meter = iff(isnotempty(SkuMeter), SkuMeter, iff(isnotempty(x_SkuMeterSubcategory), x_SkuMeterSubcategory, '(no meter)'))
| extend MeterCategory = iff(isnotempty(x_SkuMeterCategory), x_SkuMeterCategory, ServiceName)
| extend PricingModel = case(PricingCategory == 'Standard', 'On-demand', PricingCategory == 'Committed', 'Commitment discount', PricingCategory == 'Dynamic', 'Spot / dynamic', isempty(PricingCategory), 'Other', PricingCategory)
| extend Usage = toreal(ConsumedQuantity), UsageUnit = iff(isnotempty(ConsumedUnit), ConsumedUnit, PricingUnit)
'@
    Add-BaseQuery 'CostsInPeriod' @'
CostsInScope
| where ChargePeriodStart >= startofday(_startTime) and ChargePeriodStart <= _endTime
'@
}

function Add-RecommendationBase([string] $Term, [string] $Lookback) {
    <# ActiveRecommendations: the latest recommendations of the hub (Azure Advisor and Resource Graph queries), one row per
       recommendation, filtered by subscription and resource group. Reservation recommendations exist per term and
       lookback period; one combination is kept (fixed values, or the reservationTerm and lookbackDays parameters).
       Savings: Advisor's estimate, otherwise the resource's cost of the last 30 days (cleanup recommendations). #>
    $termFilter = if ($Term) { "Term == '$Term' and LookbackDays == '$Lookback'" } else { 'Term == reservationTerm and LookbackDays == lookbackDays' }
    $areaFilter = if ($Term) { '' } else { "`n| where isempty(recommendationAreas) or array_length(recommendationAreas) == 0 or Area in (recommendationAreas)" }
    Add-BaseQuery 'ActiveRecommendations' (@'
Recommendations()
| where x_IngestionTime > toscalar(Recommendations() | summarize max(x_IngestionTime)) - 2d
| summarize arg_max(x_IngestionTime, *) by x_RecommendationId
| extend Details = todynamic(x_RecommendationDetails)
| extend Subscription = iff(isempty(SubAccountName), SubAccountId, SubAccountName)
| extend ResourceGroup = iff(isempty(x_ResourceGroupName), '(subscription)', tolower(x_ResourceGroupName))
| where isempty(subscriptions) or array_length(subscriptions) == 0 or Subscription in (subscriptions)
| where isempty(resourceGroups) or array_length(resourceGroups) == 0 or ResourceGroup in (resourceGroups)
| extend Recommendation = iff(isempty(x_RecommendationDescription), '(unspecified)', x_RecommendationDescription)
| extend Term = tostring(Details.x_Term), LookbackDays = tostring(Details.x_LookbackPeriod)
| where isempty(Term) or ({{TERM}})
| extend Area = case(Recommendation has_any ('reserved instance', 'reservation', 'reservations', 'reserved capacity', 'savings plan'), 'Rate optimization', Recommendation has 'Hybrid Benefit', 'Licensing', 'Usage optimization'){{AREA}}
| extend ResourceKey = tolower(ResourceId)
| join kind=leftouter (Costs() | where ChargePeriodStart > ago(31d) and isnotempty(ResourceId) | summarize ResourceCost30 = sum(EffectiveCost) by ResourceKey = tolower(ResourceId)) on ResourceKey
| extend AdvisorSavings = max_of(coalesce(x_EffectiveCostSavings, 0.0), coalesce(toreal(Details.x_SavingsAmount), 0.0), coalesce(toreal(Details.x_AnnualSavingsAmount) / 12.0, 0.0))
| extend IsCleanup = Recommendation matches regex @'(?i)(unattached|orphaned|not attached|not associated|without (any|a) backend|no apps hosted|no associated databases|has no connections|powered off but not deallocated|not in provisioned state|not connected to any resource)'
| extend CostKey = iff(AdvisorSavings <= 0 and IsCleanup and isnotempty(ResourceKey), ResourceKey, x_RecommendationId)
| sort by CostKey asc, x_RecommendationId asc
| extend FirstForResource = row_number(1, prev(CostKey) != CostKey) == 1
| extend MonthlySavings = iff(AdvisorSavings > 0, AdvisorSavings, iff(IsCleanup and FirstForResource, coalesce(ResourceCost30, 0.0), 0.0))
| extend SavingsBasis = case(AdvisorSavings > 0, 'Azure Advisor estimate', not(IsCleanup) or coalesce(ResourceCost30, 0.0) <= 0, 'Not estimated', FirstForResource, 'Resource cost, last 30 days', 'Counted in another recommendation for this resource')
| extend Impact = iff(isempty(tostring(Details.x_RecommendationImpact)), '-', tostring(Details.x_RecommendationImpact))
| extend Source = iff(isnotempty(tostring(Details.x_RecommendationProvider)), tostring(Details.x_RecommendationProvider), iff(isempty(x_SourceName), 'FinOps hub', x_SourceName))
| extend Resource = iff(isempty(ResourceName), Subscription, ResourceName)
| extend Action = iff(isnotempty(tostring(Details.x_RecommendationMessage)), tostring(Details.x_RecommendationMessage), tostring(Details.x_RecommendationSolution))
| extend CarbonSavings = toreal(Details.x_PotentialMonthlyCarbonSavings)
| extend Portal = iff(ResourceId startswith '/subscriptions/' and ResourceId contains '/providers/', strcat('https://portal.azure.com/#@/resource', ResourceId, '/overview'), 'https://portal.azure.com/#view/Microsoft_Azure_Expert/AdvisorMenuBlade/~/Cost')
'@).Replace('{{TERM}}', $termFilter).Replace('{{AREA}}', $areaFilter)
}
#endregion

function Save-Dashboard([string] $OutputFolder) {
    # A parameter whose query uses the parameter itself would never get a value in the dashboard.
    $queryById = @{}
    foreach ($query in $script:D.Queries) { $queryById[$query.id] = $query }
    foreach ($parameter in $script:D.Parameters) {
        if (-not $parameter.Contains('dataSource') -or $parameter.dataSource.kind -ne 'query') { continue }
        if ($queryById[$parameter.dataSource.queryRef.queryId].usedVariables -ccontains $parameter.variableName) { throw "[$($script:D.Key)] the query of parameter '$($parameter.displayName)' uses the parameter itself." }
    }
    $document = [ordered]@{
        '$schema'      = 'https://dataexplorer.azure.com/static/d/schema/60/dashboard.json'
        id             = (New-Id "$($script:D.Key)/dashboard")
        schema_version = '60'
        title          = $script:D.Title
        tiles          = $script:D.Tiles.ToArray()
        baseQueries    = $script:D.BaseQueries.ToArray()
        parameters     = $script:D.Parameters.ToArray()
        dataSources    = @([ordered]@{ id = $script:D.DataSourceId; kind = 'manual-kusto'; scopeId = 'kusto'; name = 'Hub'; clusterUri = 'https://help.kusto.windows.net/'; database = 'Hub' })
        pages          = $script:D.Pages.ToArray()
        queries        = $script:D.Queries.ToArray()
    }
    $path = Join-Path $OutputFolder $script:D.File
    [IO.File]::WriteAllText($path, ($document | ConvertTo-Json -Depth 50) + "`n", [Text.UTF8Encoding]::new($false))
    $script:Built.Add([pscustomobject]@{ File = $script:D.File; Title = $script:D.Title; Pages = $script:D.Pages.Count; Tiles = $script:D.Tiles.Count; Queries = $script:D.Queries.Count; Parameters = $script:D.Parameters.Count })
}
