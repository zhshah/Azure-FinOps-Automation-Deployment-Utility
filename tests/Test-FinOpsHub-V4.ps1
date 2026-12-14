#Requires -Version 7.2

<#
.SYNOPSIS
    Tests for Deploy-FinOpsHub-V4-Fabric.ps1 and Remove-FinOpsHub-V4-Fabric.ps1.

.DESCRIPTION
    Offline tests (always): toolkit version parsing, toolkit file checks and download with hash verification, retention
    plan, AI agent plugin settings (write, merge, remove), HTTP retries, the toolkit dashboard repairs, the dashboard
    query check (with a simulated eventhouse), the FinOps insights dashboards builder (8 dashboards, deterministic, up to date,
    schema version 60 when Python with jsonschema is available), the Fabric capacity region (-FabricCapacityLocation,
    Power BI-only regions, nearest regions with quota), the Fabric capacity mode (new or existing capacity, ownership,
    re-runs, workspace moves, the guided capacity question) and the network mode question of the guided setup.
    Live tests (-SubscriptionId and -ResourceGroupName): read-only Azure calls - network mode policy detection, ARM
    preflight validation of the toolkit 15 template in both network modes, existing hub detection, NAT Gateway prices
    and the latest toolkit release; with -EventhouseQueryUri also every query of both dashboards against the hub.
    Nothing is created in Azure.

.EXAMPLE
    ./tests/Test-FinOpsHub-V4.ps1

.EXAMPLE
    ./tests/Test-FinOpsHub-V4.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub -ExpectDeny `
        -EventhouseQueryUri https://trd-abc.z0.kusto.fabric.microsoft.com
#>
[CmdletBinding()]
param(
    [string] $SubscriptionId,
    [string] $ResourceGroupName,
    [string] $Location = 'swedencentral',
    [switch] $ExpectDeny,
    [string] $PortalZoneId,
    [string] $EventhouseQueryUri
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
# Dot-sourcing the deployment script below resets variables that share its parameter names.
$live = [pscustomobject]@{ Subscription = $SubscriptionId; Group = $ResourceGroupName; Location = $Location; ExpectDeny = [bool]$ExpectDeny; PortalZoneId = $PortalZoneId; QueryUri = $EventhouseQueryUri }
$script:Failures = 0
$script:Passed = 0
function Assert([bool] $Condition, [string] $Name, [string] $Detail = '') {
    if ($Condition) { $script:Passed++; Write-Host "  [PASS] $Name" -ForegroundColor Green }
    else { $script:Failures++; Write-Host "  [FAIL] $Name $Detail" -ForegroundColor Red }
}

. (Join-Path $root 'Deploy-FinOpsHub-V4-Fabric.ps1')
$ErrorActionPreference = 'Stop'

Write-Host 'Toolkit versions' -ForegroundColor Cyan
Assert ((ConvertTo-ToolkitVersion 'v15') -eq [version]'15.0') 'v15 -> 15.0'
Assert ((ConvertTo-ToolkitVersion '15.0-dev') -eq [version]'15.0') '15.0-dev -> 15.0'
Assert ((ConvertTo-ToolkitVersion '14') -lt [version]'15.0') '14 < 15.0'
Assert ($null -eq (ConvertTo-ToolkitVersion '')) 'empty -> null'
Assert ((Get-ToolkitTemplateVersion (Join-Path $root 'toolkit/v15/template.json')) -eq '15.0') 'toolkit 15 template reports 15.0'
# The version 3 template is only present in folders that still hold version 3 next to Build 2.
if (Test-Path -LiteralPath (Join-Path $root 'template.json')) {
    Assert ((Get-ToolkitTemplateVersion (Join-Path $root 'template.json')) -eq '14.0') 'version 3 template reports 14.0'
}

Write-Host 'Toolkit files' -ForegroundColor Cyan
$TemplateFile = Join-Path $ToolkitFolder 'template.json'
$DashboardFile = Join-Path $ToolkitFolder 'finops-hub-dashboard.json'
$FabricSetupScriptFolder = Join-Path $ToolkitFolder 'fabric'
$WorkbooksTemplateFile = Join-Path $ToolkitFolder 'workbooks/azuredeploy.json'
$files = @(Initialize-ToolkitAssets)
Assert ($files.Count -eq 5 -and @($files | Where-Object State -ne 'release').Count -eq 0) 'all 5 toolkit 15 files match the release hashes' (($files | ForEach-Object { "$($_.Path)=$($_.State)" }) -join ', ')
$temp = Join-Path ([IO.Path]::GetTempPath()) "ftk-v4-test-$([guid]::NewGuid().ToString('N').Substring(0, 6))"
try {
    New-Item -ItemType Directory -Path (Join-Path $temp 'fabric') -Force | Out-Null
    Copy-Item (Join-Path $ToolkitFolder 'fabric/*.kql') (Join-Path $temp 'fabric')
    Copy-Item $TemplateFile (Join-Path $temp 'template.json')
    Set-Content -Path (Join-Path $temp 'fabric/finops-hub-fabric-setup-Hub.kql') -Value '// changed locally'
    $TemplateFile = Join-Path $temp 'template.json'
    $DashboardFile = Join-Path $temp 'finops-hub-dashboard.json'
    $FabricSetupScriptFolder = Join-Path $temp 'fabric'
    $WorkbooksTemplateFile = Join-Path $temp 'workbooks/azuredeploy.json'
    $SkipWorkbooks = $true
    $files = @(Initialize-ToolkitAssets)
    Assert ((@($files | Where-Object { $_.Path -eq 'finops-hub-dashboard.json' }).State -eq 'downloaded') -and (Get-FileSha256 $DashboardFile) -eq '6413933C985ECB1665D05744B0E4B15E0B4DE36163B6C287A08F7BBACA8AEF56') 'missing dashboard downloaded from the v15 release and hash-checked'
    Assert (@($files | Where-Object { $_.Path -eq 'fabric/finops-hub-fabric-setup-Hub.kql' }).State -eq 'local') 'changed local file is used and reported'
    Assert (-not (Test-Path $WorkbooksTemplateFile) -and $files.Count -eq 4) 'workbooks file not required with -SkipWorkbooks'
    $SkipWorkbooks = $false
    Remove-Item $TemplateFile
    $files = @(Initialize-ToolkitAssets)
    Assert ((Get-FileSha256 $TemplateFile) -eq 'D4C2C0362BFD677ED54CA506AB79716EF7EA0C9940AF6591F96BD0AC6828DF34' -and (Test-Path $WorkbooksTemplateFile)) 'template and workbooks extracted from the release zips and hash-checked'
    $bad = $script:ToolkitAssets[1].PSObject.Copy(); $bad.Sha256 = '00'
    $failed = $false
    try { Save-ToolkitAsset -Asset $bad -Target (Join-Path $temp 'bad.json') } catch { $failed = $_.Exception.Message -match 'SHA-256' }
    Assert ($failed -and -not (Test-Path (Join-Path $temp 'bad.json'))) 'download with a wrong hash is rejected and not saved'
}
finally { Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host 'Retention plan' -ForegroundColor Cyan
$settings = [pscustomobject]@{ Version = '14.0'; RawDays = 7; FinalMonths = 36; IngestionMonths = 24; MsexportsDays = 3 }
$plan = Get-RetentionPlan -TemplateValues ([ordered]@{ dataExplorerFinalRetentionInMonths = 48 }) -Settings $settings
Assert ($plan.Raw.Value -eq 7 -and $plan.Raw.Source -eq 'kept') 'raw retention kept from the hub'
Assert ($plan.Final.Value -eq 48 -and $plan.Final.Source -eq 'set') 'explicit final retention wins'
$plan = Get-RetentionPlan -TemplateValues ([ordered]@{}) -Settings $null
Assert ($plan.Raw.Value -eq 0 -and $plan.Final.Value -eq 13 -and $plan.Ingestion.Value -eq 13 -and $plan.Msexports.Value -eq 0 -and $plan.Raw.Source -eq 'default') 'new hub gets toolkit defaults'
$plan = Get-RetentionPlan -TemplateValues ([ordered]@{}) -Settings ([pscustomobject]@{ RawDays = 0; FinalMonths = 13; IngestionMonths = 13; MsexportsDays = 0 })
Assert ($plan.Raw.Source -eq 'kept' -and $plan.Raw.Value -eq 0) 'a stored 0 is kept, not treated as missing'
Assert ((Format-RetentionPlan $plan) -match 'raw tables 0 day\(s\) \[kept\]') 'retention plan text'
$parsedJson = '{"d":"2026-08-31T00:00:00Z"}' | ConvertFrom-Json
Assert ((ConvertTo-UtcDateTime $parsedJson.d).ToString('yyyy-MM-dd HH:mm') -eq '2026-08-31 00:00' -and (ConvertTo-UtcDateTime '2026-08-31T03:00:00+03:00').ToString('yyyy-MM-dd HH:mm') -eq '2026-08-31 00:00') 'UTC times from JSON are not shifted by the local time zone (latest charge date)'

Write-Host 'Build 2: banner, disclaimer, confirmation and prerequisites' -ForegroundColor Cyan
$pixelLines = @(ConvertTo-BannerPixelText 'AZURE FINOPS')
Assert ($pixelLines.Count -eq 3 -and @($pixelLines | ForEach-Object Length | Select-Object -Unique).Count -eq 1 -and $pixelLines[0].Length -le 72 -and ($pixelLines -join '') -match [char]0x2588) 'banner title is drawn in the pixel font (three equal lines, fits 80 columns)'
$bannerText = & { Write-Banner; Write-Disclaimer } 6>&1 | Out-String
Assert ($bannerText -match 'BUILD 2' -and $bannerText -match 'Solution Developed by' -and $bannerText -match 'Zahir Hussain Shah' -and $bannerText -match 'Senior Cloud & AI Solution Engineer' -and $bannerText -match 'Microsoft Qatar') 'banner shows Build 2 and the developer credit'
Assert ($bannerText -match 'not a Microsoft product' -and $bannerText -match 'without warranty or guarantee' -and $bannerText -match 'customer is solely responsible') 'disclaimer: not a Microsoft product, no warranty or guarantee, the customer is responsible'
Assert (& { $AcceptDisclaimer = $true; (Confirm-UtilityDisclaimer 6>$null) -eq $true }) '-AcceptDisclaimer accepts without asking'
$stopMessage = & {
    $AcceptDisclaimer = $false
    function Test-CanPrompt { $false }
    try { $null = Confirm-UtilityDisclaimer; '' } catch { $_.Exception.Message }
}
Assert ($stopMessage -match '-AcceptDisclaimer') 'a session that cannot ask stops before anything is installed or deployed' $stopMessage
Assert ((Test-MinimumVersion '2.81.0' '2.60') -and (Test-MinimumVersion 'azure-cli 2.60.0' '2.60') -and -not (Test-MinimumVersion '2.59.1' '2.60') -and -not (Test-MinimumVersion '' '2.60')) 'minimum version check (Azure CLI 2.60, PowerShell 7.2)'
$relaunchFolder = Join-Path ([IO.Path]::GetTempPath()) "ftk-relaunch-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $relaunchFolder | Out-Null
try {
    $echoScript = Join-Path $relaunchFolder "echo it's.ps1"
    Set-Content -LiteralPath $echoScript -Value 'param([hashtable] $Tags, [switch] $NoBrowser, [switch] $AcceptDisclaimer, [string[]] $FabricViewers, [int] $BackfillMonths) "$($Tags.SecurityControl)|$NoBrowser|$AcceptDisclaimer|$($FabricViewers -join ",")|$BackfillMonths"'
    $forward = ConvertTo-ForwardedParameters @{ Tags = @{ SecurityControl = 'Ignore' }; NoBrowser = [System.Management.Automation.SwitchParameter]::new($true); FabricViewers = @('a@contoso.com', 'b@contoso.com'); BackfillMonths = 0 }
    $forward['AcceptDisclaimer'] = $true
    $argumentFile = Join-Path $relaunchFolder 'arguments.xml'
    $forward | Export-Clixml -LiteralPath $argumentFile
    $relaunchCommand = Get-RelaunchCommand -ArgumentFile $argumentFile -ScriptPath $echoScript
    $parseErrors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($relaunchCommand, [ref]$null, [ref]$parseErrors)
    $echo = & (Get-Process -Id $PID).Path -NoLogo -NoProfile -EncodedCommand ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($relaunchCommand)))
    Assert ($parseErrors.Count -eq 0 -and $echo -eq 'Ignore|True|True|a@contoso.com,b@contoso.com|0' -and -not (Test-Path $argumentFile)) 'restart in PowerShell 7 keeps the parameters (hashtable, switches, arrays) and deletes their file' "$echo"
}
finally { Remove-Item -LiteralPath $relaunchFolder -Recurse -Force -ErrorAction SilentlyContinue }
if ($IsWindows -and (Get-Command powershell.exe -ErrorAction SilentlyContinue)) {
    $fromWindowsPowerShell = powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Deploy-FinOpsHub-V4-Fabric.ps1') -CheckPrerequisites -AcceptDisclaimer 2>&1 | Out-String
    Assert ($fromWindowsPowerShell -match 'Starting the utility in PowerShell 7' -and $fromWindowsPowerShell -match 'Azure CLI \d' -and $fromWindowsPowerShell -match 'This computer is ready') 'Windows PowerShell 5.1 starts the utility in PowerShell 7, which checks this computer (-CheckPrerequisites)' ($fromWindowsPowerShell -split "`n" | Select-Object -Last 8 | Out-String)
}

Write-Host 'AI agent plugin settings' -ForegroundColor Cyan
$agent = Join-Path ([IO.Path]::GetTempPath()) "ftk-agent-$([guid]::NewGuid().ToString('N').Substring(0, 6))"
try {
    $values = [ordered]@{ 'cluster-uri' = 'https://trd-abc.z6.kusto.fabric.microsoft.com'; tenant = '11111111-1111-1111-1111-111111111111'; subscription = '22222222-2222-2222-2222-222222222222'; 'resource-group' = 'rg-hub' }
    $result = Set-AgentPluginSettings -Folder $agent -Name 'finops-hub.swedencentral' -Values $values
    $text = Get-Content $result.Path -Raw
    Assert ($text -match '(?m)^default: finops-hub\.swedencentral$' -and $text -match '(?m)^    cluster-uri: https://trd-abc\.z6\.kusto\.fabric\.microsoft\.com$') 'new settings file with default environment'
    Assert ($text -match 'format_number' -and @([regex]::Matches($text, 'ftk-fabric-notes:start')).Count -eq 1) 'Fabric notes for the agents written once'
    $existing = "---`ndefault: prod.eastus`nenvironments:`n  prod.eastus:`n    cluster-uri: https://prod.eastus.kusto.windows.net`n    tenant: 11111111-1111-1111-1111-111111111111`n---`n`n# Notes`n`nKeep this note.`n"
    Set-Content -Path $result.Path -Value $existing -NoNewline
    $result = Set-AgentPluginSettings -Folder $agent -Name 'finops-hub.swedencentral' -Values $values
    $result = Set-AgentPluginSettings -Folder $agent -Name 'finops-hub.swedencentral' -Values $values
    $text = Get-Content $result.Path -Raw
    Assert ($result.Default -eq 'prod.eastus' -and $text -match 'prod\.eastus:' -and $text -match 'finops-hub\.swedencentral:' -and $text -match 'Keep this note\.' -and @([regex]::Matches($text, 'ftk-fabric-notes:start')).Count -eq 1) 'merge keeps other environments, default and notes; Fabric notes not duplicated'
    $values['resource-group'] = 'rg hub (test)'
    $result = Set-AgentPluginSettings -Folder $agent -Name 'finops-hub.swedencentral' -Values $values
    $text = Get-Content $result.Path -Raw
    Assert (@([regex]::Matches($text, 'finops-hub\.swedencentral:')).Count -eq 1 -and $text -match 'resource-group: "rg hub \(test\)"') 'update in place, values with spaces quoted'
    $removeAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Remove-FinOpsHub-V4-Fabric.ps1'), [ref]$null, [ref]$null).FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Remove-AgentEnvironment' }, $true) | Select-Object -First 1
    . ([scriptblock]::Create($removeAst.Extent.Text))
    $removed = @(Remove-AgentEnvironment -Folder $agent -Subscription '22222222-2222-2222-2222-222222222222' -ResourceGroup 'rg hub (test)')
    $text = Get-Content $result.Path -Raw
    Assert ($removed -contains 'finops-hub.swedencentral' -and $text -notmatch 'finops-hub\.swedencentral' -and $text -match 'prod\.eastus' -and $text -match 'Keep this note\.' -and $text -notmatch 'ftk-fabric-notes') 'removal script removes only the hub environment (and the Fabric notes when no Fabric hub is left)'
    $removed = @(Remove-AgentEnvironment -Folder $agent -Subscription 'other' -ResourceGroup 'other')
    Assert ($removed.Count -eq 0) 'no change for another hub'
}
finally { Remove-Item $agent -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host 'HTTP retries' -ForegroundColor Cyan
$retry = & {
    $script:Calls = 0
    function Get-AccessToken { 'token' }
    function Start-Sleep { }
    function Invoke-WebRequest {
        $script:Calls++
        if ($script:Calls -le 2) { return [pscustomobject]@{ StatusCode = 401; Content = ''; Headers = @{} } }
        return [pscustomobject]@{ StatusCode = 200; Content = '{"ok":true}'; Headers = @{} }
    }
    $response = Invoke-Arm -Path '/subscriptions/x/providers/Microsoft.CostManagement/exports/y?api-version=2025-03-01'
    [pscustomobject]@{ Status = $response.StatusCode; Calls = $script:Calls }
}
Assert ($retry.Status -eq 200 -and $retry.Calls -eq 3) 'empty 401 (Cost Management) is retried with a fresh token' "status $($retry.Status), calls $($retry.Calls)"
$denied = & {
    $script:Calls = 0
    function Get-AccessToken { 'token' }
    function Start-Sleep { }
    function Invoke-WebRequest { $script:Calls++; [pscustomobject]@{ StatusCode = 401; Content = '{"error":{"code":"InvalidAuthenticationToken","message":"expired"}}'; Headers = @{} } }
    try { Invoke-Arm -Path '/subscriptions/x' | Out-Null; 'no error' } catch { "$($_.Exception.Data['StatusCode']) after $script:Calls call(s)" }
}
Assert ($denied -eq '401 after 1 call(s)') '401 with an error body fails at once' $denied

Write-Host 'Dashboards: toolkit repairs and query check' -ForegroundColor Cyan
$toolkitDashboard = Join-Path $root 'toolkit/v15/finops-hub-dashboard.json'
$plain = Get-DashboardDefinition -Path $toolkitDashboard
$repaired = Get-DashboardDefinition -Path $toolkitDashboard -Repair
$plainTexts = @{}
foreach ($query in ($plain.Document.ToJsonString() | ConvertFrom-Json -Depth 100).queries) { $plainTexts[$query.id] = $query.text }
$repairedJson = $repaired.Document.ToJsonString() | ConvertFrom-Json -Depth 100
$changed = @($repairedJson.queries | Where-Object { $plainTexts[$_.id] -ne $_.text })
$currencyQueryId = @($repairedJson.parameters | Where-Object variableName -eq 'selectedBillingCurrency')[0].dataSource.queryRef.queryId
$currencyText = @($repairedJson.queries | Where-Object id -eq $currencyQueryId)[0].text
Assert ($currencyText -match 'where currencyCount != 1' -and $currencyText -match "iff\(currencyCount == 0, 'All \(no data yet\)', '") 'Currency filter keeps a value on a hub without data'
$pivots = @($repairedJson.queries | Where-Object { $_.text -match 'evaluate\s+pivot' })
Assert ($pivots.Count -ge 12 -and @($pivots | Where-Object { $_.text -match "(?<![\w'.])Total(\s+desc|\s*\*\s*1000)" }).Count -eq 0) 'monthly pivot tables work without a Total column' "$($pivots.Count) pivot queries"
$forecastTexts = @($repairedJson.queries | Where-Object { $_.text -match '\bmake-series\b' } | ForEach-Object text)
Assert ($forecastTexts.Count -ge 1 -and @($forecastTexts | Where-Object { $_ -notmatch 'from coalesce\(startOfPeriod, startofday\(now\(\)\)\) to coalesce\(endOfPeriod, startofday\(now\(\)\)\)' }).Count -eq 0) 'cost forecast works without cost in the forecast window (no null make-series bounds)'
Assert ($plain.Repairs.Count -eq 0 -and $repaired.Repairs.Count -eq $changed.Count -and $changed.Count -ge 14 -and $repaired.Repairs -contains "parameter 'Currency'") 'repairs listed, definition unchanged without -Repair' ($repaired.Repairs -join '; ')
Assert (@(Repair-ToolkitDashboard $repaired.Document).Count -eq 0) 'repairs are idempotent'
Assert ((ConvertTo-DashboardParameterLiteral ([pscustomobject]@{ kind = 'string'; selectionType = 'scalar' }) "it's") -eq "'it\'s'") 'string parameter value is escaped'
Assert ((ConvertTo-DashboardParameterLiteral ([pscustomobject]@{ kind = 'real'; selectionType = 'freetext' }) 0) -eq 'real(0)' -and (ConvertTo-DashboardParameterLiteral ([pscustomobject]@{ kind = 'int'; selectionType = 'freetext' }) 28) -eq 'int(28)') 'numeric parameter values keep their type (real(0), not the int 0)'
Assert ((ConvertTo-DashboardParameterLiteral ([pscustomobject]@{ kind = 'string'; selectionType = 'array' }) $null) -eq 'dynamic(null)') 'multi-select "All" (allIsNull) is null'
Assert ((ConvertTo-DashboardParameterLiteral ([pscustomobject]@{ kind = 'string'; selectionType = 'array' }) @('a', 'b')) -eq 'dynamic(["a","b"])') 'multi-select values'
$mockRun = {
    param([bool] $NoCurrency)
    $script:Sent = [System.Collections.Generic.List[string]]::new()
    function Invoke-KustoCommand {
        param([string] $ClusterUri, [string] $Database, [string] $Command, [switch] $Query, [int] $MaxAttempts, [int] $TimeoutSec)
        $script:Sent.Add($Command)
        if ($Command -match "'\(no data yet\)'") { if (-not $NoCurrency) { [pscustomobject]@{ BillingCurrency = 'USD'; Label = 'USD' } }; return }
        if ($Command -match "'\(no tags yet\)'") { [pscustomobject]@{ TagKey = 'project'; Label = 'project' }; return }
        [pscustomobject]@{ Value = 1 }
    }
    $result = Test-FabricDashboardQueries -Path $insightsDashboard -QueryUri 'https://example.z0.kusto.fabric.microsoft.com'
    [pscustomobject]@{ Result = $result; Sent = $script:Sent.ToArray() }
}
$insightsFolder = Join-Path $root 'dashboards/insights'
$insightsFiles = @(Get-ChildItem -Path $insightsFolder -Filter '*.json' -File | Sort-Object Name)
$insightsDashboard = Join-Path $insightsFolder '01-executive-overview.json'
$insightsJson = Get-Content $insightsDashboard -Raw | ConvertFrom-Json -Depth 100
$expectedQueries = @($insightsJson.queries).Count - @($insightsJson.baseQueries).Count
$run = & $mockRun $false
Assert ($run.Result.Queries -eq $expectedQueries -and $run.Result.Failed.Count -eq 0) 'every tile and filter query of an insights dashboard is run' "$($run.Result.Passed) of $($run.Result.Queries) (expected $expectedQueries)"
$monthly = @($run.Sent | Where-Object { $_ -match 'by Month, Subscription' })[0]
$declared = $monthly -match "let _startTime = datetime_add\('month', -3, now\(\)\);" -and $monthly -match 'let _endTime = now\(\);' -and $monthly -match "let selectedBillingCurrency = 'USD';" -and
    $monthly -match 'let subscriptions = dynamic\(null\);' -and $monthly -match "let tagKey = 'project';"
Assert ($declared -and $monthly.IndexOf('let CostsInScope = view ()') -lt $monthly.IndexOf('let CostsInPeriod = view ()')) 'time range, filters with their defaults and base queries (dependencies first) are declared like the dashboard does'
Assert (@($run.Sent | Where-Object { $_ -match 'Recommendations\(\)' -and $_ -match "Term == 'P1Y' and LookbackDays == '30'" }).Count -gt 0) 'recommendation base query is declared for the tiles that use it'
$empty = & $mockRun $true
$noValue = @($empty.Result.Failed | Where-Object { $_.Error -match "'Currency' parameter has no value" })
Assert ($empty.Result.Failed.Count -gt 0 -and $noValue.Count -eq $empty.Result.Failed.Count -and $empty.Result.Passed -gt 0) 'a filter without a value fails its tiles ("An error occurred")' "$($empty.Result.Failed.Count) failed"

Write-Host 'FinOps insights dashboards builder' -ForegroundColor Cyan
$builderTemp = Join-Path ([IO.Path]::GetTempPath()) "ftk-v4-builder-$([guid]::NewGuid().ToString('N').Substring(0, 6))"
try {
    $builder = Join-Path $root 'dashboards/Build-FinOpsDashboards.ps1'
    & $builder -OutputFolder (Join-Path $builderTemp 'a') 6>$null
    & $builder -OutputFolder (Join-Path $builderTemp 'b') 6>$null
    $first = @(Get-ChildItem (Join-Path $builderTemp 'a') -Filter '*.json' | Sort-Object Name | ForEach-Object { "$($_.Name)=$(Get-FileSha256 $_.FullName)" })
    $second = @(Get-ChildItem (Join-Path $builderTemp 'b') -Filter '*.json' | Sort-Object Name | ForEach-Object { "$($_.Name)=$(Get-FileSha256 $_.FullName)" })
    $committed = @($insightsFiles | ForEach-Object { "$($_.Name)=$(Get-FileSha256 $_.FullName)" })
    Assert ($first.Count -eq 8 -and ($first -join ';') -eq ($second -join ';')) 'builder writes 8 dashboards and its output is deterministic' "$($first.Count) files"
    Assert (($first -join ';') -eq ($committed -join ';')) 'dashboards\insights matches the builder (run Build-FinOpsDashboards.ps1 after editing a definition)'
    $titles = @($insightsFiles | ForEach-Object { (Get-Content $_.FullName -Raw | ConvertFrom-Json -Depth 100).title })
    Assert (@($titles | Where-Object { $_ -match '^FinOps \d - ' }).Count -eq 8 -and @($titles | Sort-Object -Unique).Count -eq 8) 'dashboard titles are numbered and unique' ($titles -join '; ')
    $lint = & {
        . (Join-Path $root 'dashboards/FinOpsDashboardEngine.ps1')
        Start-Dashboard 'lint' 'Lint' 'lint.json'
        Add-Parameter ([ordered]@{ kind = 'string'; id = (New-Id 'lint/p'); variableName = 'regions' })
        @(foreach ($text in "let last = 1; print last", "let regions = 1; print regions", "print format_number(1)") { try { Add-Query ([guid]::NewGuid()) $text | Out-Null; 'accepted' } catch { 'rejected' } })
    }
    Assert (($lint -join ',') -eq 'rejected,rejected,rejected') 'builder rejects reserved let names, redefined filters and format_number()' ($lint -join ',')
    $schemaCheck = $false
    if (Get-Command python -ErrorAction SilentlyContinue) { & python -c 'import jsonschema' 2>$null; $schemaCheck = $LASTEXITCODE -eq 0 }
    if ($schemaCheck) {
        $schemaErrors = foreach ($file in $insightsFiles) {
            $output = @(& python (Join-Path $root 'dashboards/validate_dashboard_schema.py') $file.FullName 2>&1)
            if ($LASTEXITCODE -ne 0 -or ($output -join ' ') -notmatch ': 0 schema error') { "$($file.Name): $($output -join ' ')" }
        }
        Assert (@($schemaErrors).Count -eq 0) 'all insights dashboards match the real-time dashboard schema (version 60)' (@($schemaErrors) -join ' | ')
    }
    else { Write-Host '  [SKIP] schema validation (python with jsonschema not found)' -ForegroundColor DarkGray }
}
finally { Remove-Item $builderTemp -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host 'Fabric capacity region (-FabricCapacityLocation)' -ForegroundColor Cyan
$choice = Resolve-FabricCapacityRegion -Requested '' -ExistingRegion '' -HubRegion 'westeurope' -CapacityName 'fc1'
Assert ($choice.Region -eq 'westeurope' -and $choice.Source -eq 'hub region') 'without -FabricCapacityLocation the capacity uses the hub region'
$choice = Resolve-FabricCapacityRegion -Requested 'North Europe' -ExistingRegion '' -HubRegion 'westeurope' -CapacityName 'fc1'
Assert ($choice.Region -eq 'northeurope' -and $choice.Source -eq '-FabricCapacityLocation') '-FabricCapacityLocation (display name accepted) puts the capacity in another region than the hub'
$choice = Resolve-FabricCapacityRegion -Requested '' -ExistingRegion 'UAE North' -HubRegion 'qatarcentral' -CapacityName 'fc1'
Assert ($choice.Region -eq 'uaenorth') 'a re-run without the parameter keeps the region of the existing capacity'
$moved = try { Resolve-FabricCapacityRegion -Requested 'northeurope' -ExistingRegion 'uaenorth' -HubRegion 'westeurope' -CapacityName 'fc1' | Out-Null; '' } catch { $_.Exception.Message }
Assert ($moved -match 'cannot move to northeurope' -and $moved -match '-FabricCapacityLocation uaenorth') 'an existing capacity is never moved to another region' $moved
Assert ((Get-FabricRegionProblem -Subscription 'x' -RegionName 'qatarcentral') -match 'only Power BI') 'a Power BI-only region (Qatar Central) is refused for the capacity'
$regionTests = & {
    $script:FabricSkuCatalog = @('westeurope', 'northeurope', 'austriaeast', 'qatarcentral', 'uaenorth', 'australiaeast') | ForEach-Object { [pscustomobject]@{ Sku = 'F2'; Region = $_ } }
    function Get-AzureRegions {
        @(@('westeurope', 52.37, 4.9), @('northeurope', 53.35, -6.26), @('austriaeast', 48.2, 16.37), @('qatarcentral', 25.55, 51.44), @('uaenorth', 25.27, 55.3), @('australiaeast', -33.86, 151.21)) |
            ForEach-Object { [pscustomobject]@{ name = $_[0]; metadata = [pscustomobject]@{ regionType = 'Physical'; latitude = [string]$_[1]; longitude = [string]$_[2] } } }
    }
    function Get-FabricQuota([string] $Subscription, [string] $RegionName) { $limit = if ($RegionName -eq 'westeurope') { 0 } else { 64 }; [pscustomobject]@{ Limit = $limit; Used = 0; Available = $limit } }
    function Get-HubRegionProblem([string] $Subscription, [string] $RegionName) { $null }
    function Get-ExistingHubCached { $null }
    function Get-ExistingFabricCapacity { $null }
    function Register-Providers { }
    function Write-Info { }
    [pscustomobject]@{
        Nearest  = @(Get-NearestFabricRegions -Subscription 'x' -From 'westeurope')
        Split    = Get-SuggestedHubRegion -Subscription 'x' -Group 'rg' -VnetRegion 'westeurope' -FabricRegion 'northeurope'
        Together = Get-SuggestedHubRegion -Subscription 'x' -Group 'rg' -VnetRegion 'westeurope' -FabricRegion ''
    }
}
$script:FabricSkuCatalog = $null
Assert (($regionTests.Nearest -join ',') -eq 'northeurope,uaenorth,australiaeast') 'suggested capacity regions: nearest first, without Power BI-only regions or regions without quota' ($regionTests.Nearest -join ',')
Assert ($regionTests.Split.Region -eq 'westeurope' -and $regionTests.Split.Reason -eq 'region of the virtual network') 'with -FabricCapacityLocation the hub stays in the virtual network region even without Fabric quota there' "$($regionTests.Split.Region) ($($regionTests.Split.Reason))"
Assert ($regionTests.Together.Region -eq 'northeurope') 'without -FabricCapacityLocation the hub moves with the capacity to the nearest region with quota, as before' $regionTests.Together.Region

Write-Host 'Fabric capacity mode (new or existing)' -ForegroundColor Cyan
$hubSub = '11111111-1111-1111-1111-111111111111'
$otherSub = '22222222-2222-2222-2222-222222222222'
$capacityId = { param($Sub, $Group, $Name) "/subscriptions/$Sub/resourceGroups/$Group/providers/Microsoft.Fabric/capacities/$Name" }
$generatedName = Get-DefaultFabricCapacityName -Hub 'finops-hub' -Subscription $hubSub -Group 'rg-hub'
Assert ((Split-ArmId (& $capacityId $otherSub 'rg-fabric' 'fabricprod')).ResourceGroup -eq 'rg-fabric' -and $null -eq (Split-ArmId 'fabricprod')) 'Azure resource IDs are split into subscription, resource group and name'
Assert (Test-SameArmId (& $capacityId $otherSub 'RG-Fabric' 'FabricProd') (& $capacityId $otherSub 'rg-fabric' 'fabricprod').ToUpperInvariant()) 'resource IDs are compared without case'
Assert (Test-UtilityCapacity -CapacityId (& $capacityId $hubSub 'rg-other' 'fccustom') -Tags @{ 'finops-utility-hub' = "$hubSub/RG-HUB" } -Subscription $hubSub -ResourceGroup 'rg-hub' -HubName 'finops-hub') 'a capacity tagged for this hub was created by the utility (removed with the hub)'
Assert (-not (Test-UtilityCapacity -CapacityId (& $capacityId $hubSub 'rg-hub' 'fcshared') -Tags @{ 'finops-utility-hub' = "$hubSub/rg-other-hub" } -Subscription $hubSub -ResourceGroup 'rg-hub' -HubName 'finops-hub')) 'a capacity tagged for another hub never is'
Assert (Test-UtilityCapacity -CapacityId (& $capacityId $hubSub 'rg-hub' 'fcanyname') -Tags $null -Subscription $hubSub -ResourceGroup 'rg-hub' -HubName 'finops-hub') 'an untagged capacity in the hub resource group (earlier versions) counts as created by the utility'
Assert (Test-UtilityCapacity -CapacityId (& $capacityId $hubSub 'rg-capacity' $generatedName) -Tags $null -Subscription $hubSub -ResourceGroup 'rg-hub' -HubName 'finops-hub') 'an untagged capacity with the generated name (earlier versions) counts as created by the utility'
Assert (-not (Test-UtilityCapacity -CapacityId (& $capacityId $otherSub 'rg-fabric' 'fabricprod') -Tags ([pscustomobject]@{ Owner = 'finance' }) -Subscription $hubSub -ResourceGroup 'rg-hub' -HubName 'finops-hub')) 'an existing customer capacity does not (it is never resized or removed)'
$usable = @(
    [pscustomobject]@{ id = 'g1'; displayName = 'fabricprod'; sku = 'F64'; region = 'West Europe'; state = 'Active'; azureResourceId = (& $capacityId $otherSub 'rg-fabric' 'fabricprod') }
    [pscustomobject]@{ id = 'g2'; displayName = 'fabricprod'; sku = 'F8'; region = 'North Europe'; state = 'Active'; azureResourceId = (& $capacityId $hubSub 'rg-dev' 'fabricprod') }
    [pscustomobject]@{ id = 'g3'; displayName = 'Trial'; sku = 'FT1'; region = 'West Europe'; state = 'Active'; azureResourceId = '' }
)
Assert (@(Find-FabricCapacityMatch -Capacities $usable -Name 'fabricprod').Count -eq 2) 'the name alone can match capacities in several subscriptions'
Assert ((@(Find-FabricCapacityMatch -Capacities $usable -Name 'FABRICPROD' -ResourceGroup 'RG-FABRIC') | ForEach-Object { $_.id }) -join ',' -eq 'g1') 'the resource group narrows the match (any case)'
Assert ((@(Find-FabricCapacityMatch -Capacities $usable -Name 'fabricprod' -Subscription $hubSub) | ForEach-Object { $_.id }) -join ',' -eq 'g2') 'the subscription narrows the match'
Assert (@(Find-FabricCapacityMatch -Capacities $usable -Name 'trial').Count -eq 0) 'capacities without an Azure resource (trials) are not used'
Assert ((Resolve-FabricCapacityMode -Mode 'Existing' -CapacityParameters $false -WorkspaceCapacity $null -WorkspaceCapacityOwned $false).Mode -eq 'Existing') '-FabricCapacityMode wins'
$keep = Resolve-FabricCapacityMode -Mode '' -CapacityParameters $false -WorkspaceCapacity $usable[0] -WorkspaceCapacityOwned $false
Assert ($keep.Mode -eq 'Existing' -and $keep.CapacityId -eq $usable[0].azureResourceId) 'a re-run without capacity parameters keeps the existing capacity the workspace is on'
Assert ((Resolve-FabricCapacityMode -Mode '' -CapacityParameters $false -WorkspaceCapacity $usable[0] -WorkspaceCapacityOwned $true).Mode -eq 'New') 'a capacity the utility created stays managed (New) on a re-run'
Assert ((Resolve-FabricCapacityMode -Mode '' -CapacityParameters $true -WorkspaceCapacity $usable[0] -WorkspaceCapacityOwned $false).CapacityId -eq '') 'capacity parameters ask for another capacity'
Assert ((Resolve-FabricCapacityMode -Mode '' -CapacityParameters $false -WorkspaceCapacity $null -WorkspaceCapacityOwned $false).Mode -eq 'New') 'a first deployment creates a new capacity by default'
$target = & $capacityId $otherSub 'rg-fabric' 'fabricprod'
$onCapacity = [pscustomobject]@{ id = 'w'; capacityId = 'g2' }
$sameRegion = [pscustomobject]@{ id = 'g4'; displayName = 'fcold'; region = 'West Europe'; state = 'Active'; azureResourceId = (& $capacityId $hubSub 'rg-hub' 'fcold') }
Assert ((Get-WorkspaceCapacityAction -Workspace $null -CurrentCapacity $null -TargetCapacityId $target -TargetRegion 'westeurope') -eq 'Create') 'no workspace yet: it is created on the capacity'
Assert ((Get-WorkspaceCapacityAction -Workspace ([pscustomobject]@{ id = 'w'; capacityId = '' }) -CurrentCapacity $null -TargetCapacityId $target -TargetRegion 'westeurope') -eq 'Assign') 'a workspace without a capacity is assigned'
Assert ((Get-WorkspaceCapacityAction -Workspace $onCapacity -CurrentCapacity $null -TargetCapacityId $target -TargetRegion 'westeurope') -eq 'Unknown') 'a workspace on a capacity the caller cannot use stops the run'
Assert ((Get-WorkspaceCapacityAction -Workspace $onCapacity -CurrentCapacity $usable[0] -TargetCapacityId $target.ToUpperInvariant() -TargetRegion 'westeurope') -eq 'Reuse') 'a workspace already on the capacity is reused'
Assert ((Get-WorkspaceCapacityAction -Workspace $onCapacity -CurrentCapacity $sameRegion -TargetCapacityId $target -TargetRegion 'westeurope') -eq 'Move') 'a workspace on another capacity in the same region moves'
Assert ((Get-WorkspaceCapacityAction -Workspace $onCapacity -CurrentCapacity $usable[1] -TargetCapacityId $target -TargetRegion 'westeurope') -eq 'OtherRegion') 'a workspace on a capacity in another region stops the run (Fabric cannot move an eventhouse across regions)'

Write-Host 'Guided setup: Fabric capacity question' -ForegroundColor Cyan
$guidedRun = {
    param([scriptblock] $Pick, $Workspace)
    $script:TenantId = 'tenant'
    $SubscriptionId = $hubSub; $ResourceGroupName = 'rg-hub'; $VirtualNetworkName = 'vnet-hub'; $VirtualNetworkResourceGroupName = 'rg-network'; $PrivateEndpointSubnetName = 'snet-pe'
    $VirtualNetworkSubscriptionId = ''; $Location = 'westeurope'; $NetworkMode = 'VNet'; $SkipPrivateDnsZones = $true; $PrivateDnsZoneResourceGroupName = ''
    $FabricCapacityMode = ''; $FabricCapacityName = ''; $FabricCapacityResourceGroupName = ''; $FabricCapacitySubscriptionId = ''; $FabricCapacityLocation = ''; $FabricWorkspaceName = ''
    $script:Seen = @()
    function Get-ArmList { @([pscustomobject]@{ subscriptionId = $hubSub; displayName = 'Hub'; state = 'Enabled'; tenantId = 'tenant' }, [pscustomobject]@{ subscriptionId = $otherSub; displayName = 'Data platform'; state = 'Enabled'; tenantId = 'tenant' }) }
    function Invoke-Arm { [pscustomobject]@{ StatusCode = 200; Content = [pscustomobject]@{ id = 'vnet'; location = 'westeurope'; properties = [pscustomobject]@{ subnets = @() } } } }
    function Find-FabricWorkspace { $Workspace }
    function Get-UsableFabricCapacity {
        @(
            [pscustomobject]@{ id = 'g1'; displayName = 'fabricprod'; sku = 'F64'; region = 'West Europe'; state = 'Active'; azureResourceId = "/subscriptions/$otherSub/resourceGroups/rg-fabric/providers/Microsoft.Fabric/capacities/fabricprod" }
            [pscustomobject]@{ id = 'g2'; displayName = 'fabricpaused'; sku = 'F8'; region = 'West Europe'; state = 'Inactive'; azureResourceId = "/subscriptions/$otherSub/resourceGroups/rg-fabric/providers/Microsoft.Fabric/capacities/fabricpaused" }
            [pscustomobject]@{ id = 'g3'; displayName = 'fabricqatar'; sku = 'F8'; region = 'Qatar Central'; state = 'Active'; azureResourceId = "/subscriptions/$otherSub/resourceGroups/rg-fabric/providers/Microsoft.Fabric/capacities/fabricqatar" }
            [pscustomobject]@{ id = 'g4'; displayName = 'fabrichubgroup'; sku = 'F2'; region = 'West Europe'; state = 'Active'; azureResourceId = "/subscriptions/$hubSub/resourceGroups/rg-hub/providers/Microsoft.Fabric/capacities/fabrichubgroup" }
        )
    }
    function Read-Selection([string] $Title, [object[]] $Items, [string[]] $Labels) { $script:Seen = $Labels; & $Pick $Items }
    function Get-ExistingFabricCapacity { $null }
    function Register-Providers { }
    function Get-AzureRegions { @([pscustomobject]@{ name = 'westeurope' }) }
    function Get-FabricRegionProblem { $null }
    function Read-Text([string] $Prompt, [string] $Default) { $Default }
    Invoke-GuidedSetup -CurrentSubscriptionId $hubSub 6>$null
}
$existingAnswer = & $guidedRun { param($Items) $Items[1] } $null
Assert ($existingAnswer['FabricCapacityMode'] -eq 'Existing' -and $existingAnswer['FabricCapacityName'] -eq 'fabricprod' -and $existingAnswer['FabricCapacityResourceGroupName'] -eq 'rg-fabric' -and $existingAnswer['FabricCapacitySubscriptionId'] -eq $otherSub -and -not $existingAnswer.ContainsKey('FabricCapacityLocation')) 'choosing an existing capacity answers its subscription, resource group and name, and skips the capacity region' (($existingAnswer.Keys | Sort-Object) -join ',')
Assert ($script:Seen.Count -eq 2 -and $script:Seen[0] -match 'new Fabric capacity' -and $script:Seen[1] -match 'fabricprod.*F64.*westeurope.*Data platform') 'only active capacities in all-Fabric regions outside the hub resource group are offered' ($script:Seen -join ' || ')
$newAnswer = & $guidedRun { param($Items) $Items[0] } $null
Assert ($newAnswer['FabricCapacityMode'] -eq 'New' -and -not $newAnswer.ContainsKey('FabricCapacityName')) 'choosing a new capacity keeps the new-capacity questions'
$keepAnswer = & $guidedRun { param($Items) throw 'no question expected' } ([pscustomobject]@{ id = 'w'; capacityId = 'g1' })
Assert (-not $keepAnswer.ContainsKey('FabricCapacityMode')) 'a re-run keeps the capacity the workspace is on without asking'

Write-Host 'Guided setup: network mode question' -ForegroundColor Cyan
$script:Answers = [System.Collections.Generic.Queue[string]]::new()
$script:Prompts = 0
function Read-Host([string] $Prompt) { $script:Prompts++; return $script:Answers.Dequeue() }
$noPolicy = [pscustomobject]@{ Checked = $true; Deny = @(); Audit = @(); Keys = @(); Error = '' }
$price = [pscustomobject]@{ PerHour = 0.05; PerGb = 0.045; Currency = 'USD' }
$script:Answers.Enqueue('')
Assert ((Read-NetworkMode -Policy $noPolicy -ExistingMode '' -Price $price) -eq 'VNet') 'no policy: Enter picks VNet (lowest cost)'
$script:Answers.Enqueue('2')
Assert ((Read-NetworkMode -Policy $noPolicy -ExistingMode '' -Price $price) -eq 'Private') 'no policy: 2 picks Private'
$script:Answers.Enqueue('')
Assert ((Read-NetworkMode -Policy $noPolicy -ExistingMode 'Private' -Price $price) -eq 'Private') 'existing Private hub: Enter keeps Private'
$audit = [pscustomobject]@{ Checked = $true; Deny = @(); Audit = @([pscustomobject]@{ Name = 'Subnets should be private' }); Keys = @('k'); Error = '' }
$script:Answers.Enqueue('')
Assert ((Read-NetworkMode -Policy $audit -ExistingMode '' -Price $price) -eq 'Private') 'audit policy: Enter picks Private (recommended)'
$deny = [pscustomobject]@{ Checked = $true; Deny = @([pscustomobject]@{ Name = 'Subnets should be private' }); Audit = @(); Keys = @('k'); Error = '' }
$before = $script:Prompts
Assert ((Read-NetworkMode -Policy $deny -ExistingMode 'VNet' -Price $price) -eq 'Private' -and $script:Prompts -eq $before) 'deny policy: Private without asking'
Remove-Item function:Read-Host

if ($live.Subscription -and $live.Group) {
    Write-Host 'Live, read-only Azure checks' -ForegroundColor Cyan
    $account = (Invoke-AzCli -Arguments @('account', 'show', '--output', 'json')).StdOut | ConvertFrom-Json
    $script:TenantId = $account.tenantId
    $policy = Get-NetworkModePolicy -Subscription $live.Subscription -ResourceGroup $live.Group -RegionName $live.Location -AddressPrefix '10.20.30.0/26'
    Assert $policy.Checked 'Azure Policy evaluated' $policy.Error
    if ($live.ExpectDeny) {
        Assert ($policy.Deny.Count -ge 1 -and @($policy.Deny | Where-Object BuiltIn).Count -ge 1) "deny of 'Subnets should be private' detected" ($policy | ConvertTo-Json -Depth 5 -Compress)
        $other = Get-NetworkModePolicy -Subscription $live.Subscription -ResourceGroup 'finops-v4-no-such-group' -RegionName $live.Location -AddressPrefix '10.20.30.0/26'
        Assert ($other.Checked -and $other.Deny.Count -eq 0) 'no deny for a resource group without the assignment'
    }
    $hub = Get-ExistingHub -Subscription $live.Subscription -ResourceGroup $live.Group
    Assert ($null -eq $hub -or $hub.Version) 'existing hub detection' "$(if ($hub) { "$($hub.Version) $($hub.NetworkMode)" })"
    $template = ConvertTo-Minified (Get-Content -Path (Join-Path $ToolkitFolder 'template.json') -Raw)
    $values = @{ hubName = 'finops-hub'; location = $live.Location; dataExplorerName = ''; fabricQueryUri = 'https://finopshub-validation.z0.kusto.fabric.microsoft.com'; fabricCapacityUnits = 2; enableManagedExports = $false; enablePublicAccess = $false; enableNatGateway = $true; storageSku = 'Premium_LRS'; tags = @{ SecurityControl = 'Ignore' } }
    $private = Invoke-TemplateValidation -Subscription $live.Subscription -ResourceGroup $live.Group -TemplateJson $template -Parameters $values
    Assert $private.Valid 'ARM preflight accepts the toolkit 15 template in Private mode' $private.Message
    $values['enableNatGateway'] = $false
    $vnet = Invoke-TemplateValidation -Subscription $live.Subscription -ResourceGroup $live.Group -TemplateJson $template -Parameters $values
    if ($live.ExpectDeny) { Assert (-not $vnet.Valid -and $vnet.Fatal -and $vnet.Codes -contains 'RequestDisallowedByPolicy') 'ARM preflight stops VNet mode on the policy denial' $vnet.Message }
    else { Assert $vnet.Valid 'ARM preflight accepts VNet mode' $vnet.Message }
    $nat = Get-NatGatewayPrice -RegionName $live.Location
    Assert ($nat -and $nat.PerHour -gt 0) 'NAT Gateway price' "$(if ($nat) { Format-NatGatewayCost $nat })"
    $latest = Get-LatestToolkitRelease
    Assert ($latest -and $latest.Version -ge [version]'15.0') 'latest FinOps toolkit release' "$(if ($latest) { $latest.Tag })"
    if ($live.QueryUri) {
        $liveTargets = @(@{ Name = 'FinOps toolkit'; Path = $toolkitDashboard; Repair = $true }) + @($insightsFiles | ForEach-Object { @{ Name = (Get-Content $_.FullName -Raw | ConvertFrom-Json -Depth 100).title; Path = $_.FullName; Repair = $false } })
        foreach ($item in $liveTargets) {
            $test = Test-FabricDashboardQueries -Path $item.Path -QueryUri $live.QueryUri -Repair:$item.Repair
            Assert ($test.Queries -gt 0 -and $test.Failed.Count -eq 0) "$($item.Name): every query runs against the hub ($($test.WithRows) of $($test.Queries) return data)" ("$($test.Passed) of $($test.Queries); " + (($test.Failed | ForEach-Object { "$($_.Name): $($_.Error)" }) -join '; '))
        }
    }
    if ($live.PortalZoneId) {
        $record = Invoke-Arm -Path "$($live.PortalZoneId)/A/portal?api-version=2024-06-01" -AllowNotFound
        if ($record) {
            $owner = Get-PortalRecordOwner -Record $record.Content
            Write-Host "    portal record: reusable=$($owner.Reusable) - $($owner.Reason)" -ForegroundColor DarkGray
            Assert ([bool]$owner.Reason) 'portal record owner traced'
        }
    }
}

Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $script:Passed, $script:Failures) -ForegroundColor $(if ($script:Failures) { 'Red' } else { 'Green' })
if ($script:Failures) { exit 1 }
