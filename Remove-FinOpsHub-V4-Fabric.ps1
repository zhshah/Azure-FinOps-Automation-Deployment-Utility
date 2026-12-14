#Requires -Version 7.2

<#
.SYNOPSIS
    Removes a FinOps hub deployed by Deploy-FinOpsHub-V4-Fabric.ps1 (or version 3) and everything the deployment created.

.DESCRIPTION
    Finds and removes, in this order:
      1. Cost Management exports that write to the hub storage account, in every export scope.
      2. Role assignments the hub Data Factory identity received outside the hub resource group (Reader for the
         recommendation queries).
      3. The Fabric workspace with its eventhouse, KQL databases, real-time dashboard and workspace identity.
      4. Private endpoints in any resource group or subscription that connect to the hub storage account, Data Factory
         or Key Vault. Their records in the private DNS zones are removed with them.
      5. The hub resource group: storage, Data Factory, Key Vault, the hub network and NAT Gateway, workbooks,
         deployment scripts and the Fabric capacity when it is in that resource group.
      6. Soft-deleted Key Vaults of the hub (purged when purge protection is off), Fabric capacities the deployment created
         for this hub in another resource group, and the hub environment in .ftk/environments.local.md.
    A Fabric capacity is removed only when the deployment created it for this hub: tagged finops-utility-hub =
    <subscription>/<hub resource group>, or in the hub resource group. An existing capacity the hub used
    (-FabricCapacityMode Existing) is never removed; it is listed as kept.
    Private DNS zones and their virtual network links are shared infrastructure and are kept. Private endpoints left
    behind by earlier hub deployments (named pe-<resource>-<group> by these scripts, pointing to resources that no
    longer exist) are listed, and removed with -RemoveOrphanedPrivateEndpoints. Use -WhatIf to see what would be
    removed without removing anything.

.PARAMETER SubscriptionId
    Subscription of the FinOps hub.

.PARAMETER ResourceGroupName
    Resource group of the FinOps hub.

.PARAMETER FabricWorkspaceName
    Fabric workspace of the hub. Default: "FinOps hub - <resource group name>" (the deployment default).

.PARAMETER FabricCapacityName
    Name of a Fabric capacity outside the hub resource group that an earlier version created without the
    finops-utility-hub tag. Default: the name the deployment generates. It is removed only when it carries the tag for
    this hub or has the generated name; capacities with the tag are found without this parameter.

.PARAMETER FabricCapacityResourceGroupName
    Resource group of that Fabric capacity (see -FabricCapacityName).

.PARAMETER ExportScopes
    Scopes to search for the hub's Cost Management exports. Default: every enabled subscription in the tenant.

.PARAMETER AgentSettingsPath
    Folder with .ftk\environments.local.md (AI agent plugin settings). Default: the folder of this script.

.PARAMETER RemoveOrphanedPrivateEndpoints
    Also remove private endpoints of earlier FinOps hub deployments whose storage account, Data Factory or Key Vault no
    longer exists.

.PARAMETER Force
    Remove without asking for confirmation (required in non-interactive sessions).

.EXAMPLE
    ./Remove-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub -WhatIf

    Lists everything that would be removed.

.EXAMPLE
    ./Remove-FinOpsHub-V4-Fabric.ps1 -SubscriptionId 00000000-0000-0000-0000-000000000000 -ResourceGroupName rg-finops-hub -Force

.NOTES
    Solution developed by Zahir Hussain Shah, Senior Cloud & AI Solution Engineer, Microsoft Qatar.
    Uses the helper functions of Deploy-FinOpsHub-V4-Fabric.ps1, which must be in the same folder.
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F-]{36}$')][string] $SubscriptionId,
    [Parameter(Mandatory)][ValidateLength(1, 90)][string] $ResourceGroupName,
    [string] $FabricWorkspaceName,
    [string] $FabricCapacityName,
    [string] $FabricCapacityResourceGroupName,
    [string[]] $ExportScopes,
    [string] $AgentSettingsPath = $PSScriptRoot,
    [switch] $RemoveOrphanedPrivateEndpoints,
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Import-DeploymentFunctions {
    # Dot-sourcing in this function scope keeps the deployment script's parameters out of this script; the functions
    # are then copied to the script scope. Its $script: settings (API endpoints, token cache) land in this script.
    $deployScript = Join-Path $PSScriptRoot 'Deploy-FinOpsHub-V4-Fabric.ps1'
    if (-not (Test-Path $deployScript)) { throw "Deploy-FinOpsHub-V4-Fabric.ps1 must be in the same folder as this script ($PSScriptRoot)." }
    . $deployScript
    foreach ($name in @('Write-Step', 'Write-Info', 'Write-Ok', 'Write-Warn', 'Write-Rule', 'Get-Value', 'Invoke-AzCli', 'Test-NetworkError', 'Get-AccessToken', 'Get-ErrorText',
            'Invoke-Arm', 'Get-ArmList', 'Invoke-ResourceGraph', 'Wait-ArmAsyncOperation', 'Invoke-Fabric', 'Get-FabricList', 'Find-FabricWorkspace',
            'Get-DefaultExportScopes', 'Get-DefaultFabricCapacityName', 'New-DeterministicGuid', 'Test-CanPrompt', 'Read-YesNo', 'Get-PrivateLinkApiVersion',
            'Split-ArmId', 'Test-SameArmId', 'Get-CapacityOwnerTag', 'Test-UtilityCapacity', 'Get-ArmResourceIfReadable')) {
        Set-Item -Path "function:script:$name" -Value (Get-Item -Path "function:$name").ScriptBlock -WhatIf:$false -Confirm:$false
    }
}

function Wait-ResourceGroupDeletion([string] $Path, [int] $TimeoutMinutes = 60) {
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $lastPrint = Get-Date
    while (Invoke-Arm -Path $Path -AllowNotFound) {
        if ((Get-Date) -gt $deadline) { throw "The resource group was not deleted within $TimeoutMinutes minutes." }
        if (((Get-Date) - $lastPrint).TotalMinutes -ge 2) { Write-Info ("[{0:hh\:mm\:ss}] still deleting..." -f ((Get-Date) - $script:RunStart)); $lastPrint = Get-Date }
        Start-Sleep -Seconds 20
    }
}

function Remove-AgentEnvironment {
    # Removes the environments of this hub from .ftk/environments.local.md; the file is deleted when none remain.
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string[]])]
    param([string] $Folder, [string] $Subscription, [string] $ResourceGroup)
    $path = Join-Path $Folder '.ftk/environments.local.md'
    if (-not (Test-Path $path)) { return @() }
    $match = [regex]::Match((Get-Content -Path $path -Raw), '(?s)\A---\r?\n(?<yaml>.*?)\r?\n---[ \t]*(?:\r?\n(?<body>.*))?\z')
    if (-not $match.Success) { return @() }
    $default = ''
    $environments = [ordered]@{}
    $current = $null
    foreach ($line in ($match.Groups['yaml'].Value -split '\r?\n')) {
        if ($line -match '^default:\s*(?<value>.*?)\s*$') { $default = $Matches['value'].Trim('"', "'") }
        elseif ($line -match '^\s{2}(?<env>[^\s#][^:]*):\s*$') { $current = $Matches['env'].Trim('"', "'"); $environments[$current] = [ordered]@{} }
        elseif ($current -and $line -match '^\s{4}(?<key>[A-Za-z0-9_-]+):\s*(?<value>.*?)\s*$') { $environments[$current][$Matches['key']] = $Matches['value'].Trim('"', "'") }
    }
    $removed = @($environments.Keys | Where-Object {
            ([string]$environments[$_]['subscription']) -ieq $Subscription -and ([string]$environments[$_]['resource-group']) -ieq $ResourceGroup })
    if ($removed.Count -eq 0) { return @() }
    if (-not $PSCmdlet.ShouldProcess($path, "Remove AI agent plugin environment(s) $($removed -join ', ')")) { return $removed }
    foreach ($name in $removed) { $environments.Remove($name) }
    if ($environments.Count -eq 0) {
        Remove-Item -Path $path -Force
        $folderPath = Split-Path $path -Parent
        if (-not (Get-ChildItem -Path $folderPath -Force)) { Remove-Item -Path $folderPath -Force }
        return $removed
    }
    if ($default -notin $environments.Keys) { $default = @($environments.Keys)[0] }
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('---')
    $lines.Add("default: $default")
    $lines.Add('environments:')
    foreach ($environment in $environments.Keys) {
        $lines.Add("  ${environment}:")
        foreach ($key in $environments[$environment].Keys) { $lines.Add("    ${key}: $($environments[$environment][$key])") }
    }
    $lines.Add('---')
    $body = if ($match.Groups['body'].Success) { "`n" + $match.Groups['body'].Value.Trim() } else { '' }
    if (-not @($environments.Keys | Where-Object { ([string]$environments[$_]['cluster-uri']) -match 'kusto\.fabric\.microsoft\.com' }).Count) {
        $body = [regex]::Replace($body, '(?s)\r?\n?<!-- ftk-fabric-notes:start -->.*?<!-- ftk-fabric-notes:end -->', '').TrimEnd()
    }
    [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n" + $body + "`n"), [Text.UTF8Encoding]::new($false))
    return $removed
}

function Remove-ArmResource {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param([string] $Id, [string] $ApiVersion, [string] $Description)
    if (-not $PSCmdlet.ShouldProcess($Id, "Remove $Description")) { return $false }
    Wait-ArmAsyncOperation (Invoke-Arm -Method DELETE -Path "$Id`?api-version=$ApiVersion" -OkStatus 200, 202, 204 -AllowNotFound -RetryOnConflict) -TimeoutMinutes 20
    return $true
}

Import-DeploymentFunctions
$script:TotalSteps = 8
$script:RunStart = Get-Date
$logDirectory = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Force -Path $logDirectory -WhatIf:$false | Out-Null
$runStamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
Start-Transcript -Path (Join-Path $logDirectory "Remove-FinOpsHub-V4-Fabric-$runStamp.log") -UseMinimalHeader -WhatIf:$false | Out-Null
try {
    Write-Host ''
    Write-Rule
    Write-Host '    AZURE FINOPS WORKSPACE - REMOVAL (version 4)' -ForegroundColor Cyan
    Write-Host "    Hub resource group $ResourceGroupName, subscription $SubscriptionId$(if ($WhatIfPreference) { ' | -WhatIf: nothing is removed' })" -ForegroundColor Gray
    Write-Rule

    # --- 1. Discovery --------------------------------------------------------------------------------------
    Write-Step 'Finding what the deployment created'
    if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is not installed. See https://aka.ms/azcli.' }
    Invoke-AzCli -Arguments @('account', 'set', '--subscription', $SubscriptionId) | Out-Null
    $account = (Invoke-AzCli -Arguments @('account', 'show', '--output', 'json')).StdOut | ConvertFrom-Json
    $script:TenantId = $account.tenantId
    Write-Ok "Signed in as $($account.user.name) | subscription '$($account.name)' | tenant $($script:TenantId)"
    $groupPath = "/subscriptions/$SubscriptionId/resourcegroups/$ResourceGroupName`?api-version=2021-04-01"
    $groupExists = [bool](Invoke-Arm -Path $groupPath -AllowNotFound)
    $hubPrefix = "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/".ToLowerInvariant()
    $resources = @(if ($groupExists) { Get-ArmList "/subscriptions/$SubscriptionId/resourceGroups/$ResourceGroupName/resources?api-version=2021-04-01" })
    $hubResources = @($resources | Where-Object { (Get-Value $_ 'tags.ftk-tool' '') -eq 'FinOps hubs' })
    $factory = @($hubResources | Where-Object { $_.type -eq 'Microsoft.DataFactory/factories' }) | Select-Object -First 1
    $storage = @($hubResources | Where-Object { $_.type -eq 'Microsoft.Storage/storageAccounts' -and (Get-Value $_ 'kind' '') -eq 'BlockBlobStorage' }) | Select-Object -First 1
    $capacities = @($resources | Where-Object { $_.type -eq 'Microsoft.Fabric/capacities' })
    if ($groupExists) {
        Write-Ok "Resource group ${ResourceGroupName}: $($resources.Count) resource(s)$(if ($factory) { " | FinOps hub storage $(Get-Value $storage 'name' '?'), Data Factory $($factory.name)" } else { ' | no FinOps hub found in it' })$(if ($capacities.Count) { " | Fabric capacity $(@($capacities | ForEach-Object { $_.name }) -join ', ')" })"
    }
    else { Write-Info "Resource group $ResourceGroupName does not exist; looking for what is left elsewhere." }
    $factoryPrincipalId = ''
    if ($factory) { $factoryPrincipalId = [string](Get-Value (Invoke-Arm -Path "$($factory.id)?api-version=2018-06-01").Content 'identity.principalId' '') }

    # Fabric workspace (and its items, which go with it).
    if (-not $FabricWorkspaceName) { $FabricWorkspaceName = "FinOps hub - $ResourceGroupName" }
    $workspace = $null
    $workspaceItems = @()
    try {
        $workspace = Find-FabricWorkspace $FabricWorkspaceName
        if ($workspace) { $workspaceItems = @(Get-FabricList "/workspaces/$($workspace.id)/items") }
    }
    catch { Write-Warn "The Fabric workspace could not be checked: $($_.Exception.Message)" }
    if ($workspace) { Write-Ok "Fabric workspace '$FabricWorkspaceName' with $($workspaceItems.Count) item(s): $(@($workspaceItems | ForEach-Object { "$(Get-Value $_ 'displayName' '') ($(Get-Value $_ 'type' ''))" }) -join ', ')" }
    else { Write-Info "No Fabric workspace named '$FabricWorkspaceName'." }

    # Private endpoints outside the hub resource group that connect to hub resources.
    $endpointQuery = "resources | where type =~ 'microsoft.network/privateendpoints' " +
    "| mv-expand connection = array_concat(properties.privateLinkServiceConnections, properties.manualPrivateLinkServiceConnections) " +
    "| extend target = tolower(tostring(connection.properties.privateLinkServiceId)) | where target startswith '$hubPrefix' " +
    "| where tolower(resourceGroup) != '$($ResourceGroupName.ToLowerInvariant())' or subscriptionId !~ '$SubscriptionId' | distinct id, name, resourceGroup, subscriptionId, target"
    $endpoints = @(Invoke-ResourceGraph $endpointQuery)
    Write-Ok "Private endpoints to hub resources outside the hub resource group: $($endpoints.Count)$(if ($endpoints.Count) { " ($(@($endpoints | ForEach-Object { $_.name }) -join ', '))" })"

    # Cost Management exports that write to the hub storage account.
    if (-not $ExportScopes -or $ExportScopes.Count -eq 0) { $ExportScopes = Get-DefaultExportScopes }
    $exports = [System.Collections.Generic.List[object]]::new()
    foreach ($scope in $ExportScopes) {
        try {
            foreach ($export in @(Get-Value (Invoke-Arm -Path "$scope/providers/Microsoft.CostManagement/exports?api-version=2025-03-01" -MaxAttempts 4).Content 'value' @())) {
                $destination = ([string](Get-Value $export 'properties.deliveryInfo.destination.resourceId' '')).ToLowerInvariant()
                if ($destination.StartsWith($hubPrefix)) { $exports.Add([pscustomobject]@{ Scope = $scope; Id = [string]$export.id; Name = [string]$export.name }) }
            }
        }
        catch { Write-Warn "Exports in $scope could not be listed: $($_.Exception.Message)" }
    }
    # Script-block form: under -WhatIf, 'ForEach-Object <PropertyName>' only prints "What if" and returns nothing.
    Write-Ok "Cost Management exports to the hub storage: $($exports.Count) in $(@($exports | ForEach-Object { $_.Scope } | Sort-Object -Unique).Count) of $($ExportScopes.Count) scope(s)"

    # Role assignments of the hub Data Factory identity outside the hub resource group.
    $roleAssignments = @()
    if ($factoryPrincipalId) {
        $roleAssignments = @(foreach ($scope in $ExportScopes) {
                try {
                    Get-ArmList "$scope/providers/Microsoft.Authorization/roleAssignments?api-version=2022-04-01&`$filter=principalId eq '$factoryPrincipalId'" |
                        Where-Object { -not ([string](Get-Value $_ 'properties.scope' '')).ToLowerInvariant().StartsWith($hubPrefix) }
                }
                catch { Write-Verbose "Role assignments in $scope could not be listed: $($_.Exception.Message)" }
            })
    }
    Write-Ok "Role assignments of the hub Data Factory outside the hub resource group: $($roleAssignments.Count)"

    # Fabric capacities: those the deployment created for this hub outside its resource group (tagged
    # finops-utility-hub = <subscription>/<hub resource group>) are removed; an existing capacity the hub used is kept.
    $ownerTag = Get-CapacityOwnerTag -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName
    $hubName = if ($factory -and ([string]$factory.name) -match '^(?<hub>.+)-engine-[a-z0-9]+$') { $Matches['hub'] } else { 'finops-hub' }
    $externalCapacities = [System.Collections.Generic.List[object]]::new()
    $ownedQuery = "resources | where type =~ 'microsoft.fabric/capacities' | where tolower(tostring(tags['$($script:CapacityOwnerTagName)'])) == '$ownerTag' " +
    "| where not(subscriptionId =~ '$SubscriptionId' and resourceGroup =~ '$ResourceGroupName') | project id, name, resourceGroup, subscriptionId"
    foreach ($capacity in @(Invoke-ResourceGraph $ownedQuery)) { $externalCapacities.Add([pscustomobject]@{ Id = [string]$capacity.id; Name = [string]$capacity.name; ResourceGroup = (Split-ArmId $capacity.id).ResourceGroup }) }
    if ($FabricCapacityResourceGroupName -and $FabricCapacityResourceGroupName -ine $ResourceGroupName) {
        # Capacities created by earlier versions, before the tag: removed when they have the generated name for this hub.
        $capacityName = if ($FabricCapacityName) { $FabricCapacityName.ToLowerInvariant() } else { Get-DefaultFabricCapacityName -Hub $hubName -Subscription $SubscriptionId -Group $ResourceGroupName }
        $candidate = "/subscriptions/$SubscriptionId/resourceGroups/$FabricCapacityResourceGroupName/providers/Microsoft.Fabric/capacities/$capacityName"
        $found = Get-ArmResourceIfReadable -Id $candidate -ApiVersion '2023-11-01'
        $listed = @($externalCapacities | Where-Object { Test-SameArmId $_.Id $candidate }).Count -gt 0
        if (-not $found) { Write-Info "No Fabric capacity $capacityName in $FabricCapacityResourceGroupName." }
        elseif (-not $listed) {
            if (Test-UtilityCapacity -CapacityId $candidate -Tags (Get-Value $found 'tags') -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName -HubName $hubName) {
                $externalCapacities.Add([pscustomobject]@{ Id = $candidate; Name = $capacityName; ResourceGroup = $FabricCapacityResourceGroupName })
            }
            else { Write-Warn "Fabric capacity $capacityName ($FabricCapacityResourceGroupName) is kept: the deployment did not create it for this hub (no $($script:CapacityOwnerTagName) tag for it), so it can serve other workspaces. Delete it yourself if it is no longer needed." }
        }
    }
    foreach ($capacity in $externalCapacities) { Write-Ok "Fabric capacity created for this hub outside its resource group: $($capacity.Name) ($($capacity.ResourceGroup))" }
    if ($workspace -and (Get-Value $workspace 'capacityId' '')) {
        $workspaceCapacity = $null
        try { $workspaceCapacity = @(Get-FabricList '/capacities' | Where-Object { (Get-Value $_ 'id' '') -eq $workspace.capacityId }) | Select-Object -First 1 }
        catch { Write-Verbose "Fabric capacities could not be listed: $($_.Exception.Message)" }
        $workspaceCapacityId = [string](Get-Value $workspaceCapacity 'azureResourceId' '')
        $listed = @($externalCapacities | Where-Object { Test-SameArmId $_.Id $workspaceCapacityId }).Count -gt 0
        if (-not $workspaceCapacityId) { Write-Info "The workspace is on Fabric capacity $($workspace.capacityId), which the signed-in account cannot see; it is not removed." }
        elseif ($workspaceCapacityId.ToLowerInvariant().StartsWith($hubPrefix)) { Write-Info "The workspace's Fabric capacity $($workspaceCapacity.displayName) is in the hub resource group and is removed with it." }
        elseif (-not $listed) { Write-Ok "Fabric capacity of the workspace: $($workspaceCapacity.displayName) ($workspaceCapacityId) - kept: an existing capacity that the deployment did not create" }
    }

    # Private endpoints of earlier hub deployments (named by these scripts) whose target no longer exists.
    $orphanQuery = "resources | where type =~ 'microsoft.network/privateendpoints' and name startswith 'pe-' " +
    "| mv-expand connection = array_concat(properties.privateLinkServiceConnections, properties.manualPrivateLinkServiceConnections) " +
    "| extend target = tostring(connection.properties.privateLinkServiceId), groupId = tolower(tostring(connection.properties.groupIds[0])) " +
    "| where target matches regex @'(?i)/providers/microsoft\.(storage/storageaccounts|datafactory/factories|keyvault/vaults)/' " +
    "| extend expected = substring(strcat('pe-', tolower(split(target, '/')[8]), '-', groupId), 0, 60) | where tolower(name) == expected " +
    "| where tolower(target) !startswith '$hubPrefix' | project id, name, resourceGroup, subscriptionId, target"
    $orphans = @(foreach ($candidate in @(Invoke-ResourceGraph $orphanQuery)) {
            try { if (-not (Invoke-Arm -Path "$($candidate.target)?api-version=$(Get-PrivateLinkApiVersion $candidate.target)" -AllowNotFound -MaxAttempts 3)) { $candidate } }
            catch { Write-Verbose "Could not check $($candidate.target): $($_.Exception.Message)" }
        })
    if ($orphans.Count) { Write-Info "Private endpoints left by earlier FinOps hub deployments (their resource no longer exists): $($orphans.Count)$(if (-not $RemoveOrphanedPrivateEndpoints) { ' - kept; add -RemoveOrphanedPrivateEndpoints to remove them' })" }

    $nothing = -not $groupExists -and -not $workspace -and $endpoints.Count -eq 0 -and $exports.Count -eq 0 -and $roleAssignments.Count -eq 0 -and $externalCapacities.Count -eq 0 -and -not ($RemoveOrphanedPrivateEndpoints -and $orphans.Count)
    if ($nothing) { Write-Ok 'Nothing to remove.' }
    elseif (-not $WhatIfPreference -and -not $Force) {
        if (-not (Test-CanPrompt)) { throw 'Pass -Force to remove the FinOps hub in a non-interactive session (or -WhatIf to only list what would be removed).' }
        if (-not (Read-YesNo "Remove everything listed above$(if ($groupExists) { ", including resource group $ResourceGroupName and all resources in it" })?")) {
            Write-Host '    Cancelled. Nothing was removed.' -ForegroundColor Yellow
            return
        }
    }

    # --- 2. Exports -------------------------------------------------------------------------------------------
    Write-Step 'Cost Management exports'
    foreach ($export in $exports) { if (Remove-ArmResource -Id $export.Id -ApiVersion '2025-03-01' -Description 'Cost Management export') { Write-Ok "Removed export $($export.Name) ($($export.Scope))" } }
    if ($exports.Count -eq 0) { Write-Info 'None.' }

    # --- 3. Role assignments ---------------------------------------------------------------------------------
    Write-Step 'Role assignments outside the hub resource group'
    foreach ($assignment in $roleAssignments) { if (Remove-ArmResource -Id $assignment.id -ApiVersion '2022-04-01' -Description 'role assignment') { Write-Ok "Removed role assignment on $(Get-Value $assignment 'properties.scope' '')" } }
    if ($roleAssignments.Count -eq 0) { Write-Info 'None.' }

    # --- 4. Fabric workspace ----------------------------------------------------------------------------------
    Write-Step 'Fabric workspace'
    if ($workspace -and $PSCmdlet.ShouldProcess($FabricWorkspaceName, 'Remove Fabric workspace and all its items')) {
        Invoke-Fabric -Method DELETE -Path "/workspaces/$($workspace.id)" | Out-Null
        Write-Ok "Removed Fabric workspace '$FabricWorkspaceName' ($($workspaceItems.Count) item(s))"
    }
    elseif (-not $workspace) { Write-Info 'None.' }

    # --- 5. Private endpoints ---------------------------------------------------------------------------------
    Write-Step 'Private endpoints'
    $endpointList = @($endpoints)
    if ($RemoveOrphanedPrivateEndpoints) { $endpointList += @($orphans) }
    foreach ($endpoint in $endpointList) {
        if (Remove-ArmResource -Id $endpoint.id -ApiVersion '2024-05-01' -Description 'private endpoint (and its DNS records)') { Write-Ok "Removed private endpoint $($endpoint.name) ($($endpoint.resourceGroup))" }
    }
    if ($endpointList.Count -eq 0) { Write-Info 'None.' }

    # --- 6. Hub resource group ------------------------------------------------------------------------------
    Write-Step "Resource group $ResourceGroupName"
    if ($groupExists -and $PSCmdlet.ShouldProcess($ResourceGroupName, "Remove resource group and its $($resources.Count) resource(s)")) {
        Invoke-Arm -Method DELETE -Path $groupPath -OkStatus 200, 202 | Out-Null
        Write-Info 'Deleting (usually 5-20 minutes)...'
        Wait-ResourceGroupDeletion -Path $groupPath
        Write-Ok "Removed resource group $ResourceGroupName"
    }
    elseif (-not $groupExists) { Write-Info 'Already removed.' }

    # --- 7. Key Vault purge, external capacity, AI agent settings ------------------------------------------------
    Write-Step 'Soft-deleted Key Vaults, Fabric capacity and AI agent settings'
    $deletedVaults = @(Get-ArmList "/subscriptions/$SubscriptionId/providers/Microsoft.KeyVault/deletedVaults?api-version=2023-07-01" |
        Where-Object { ([string](Get-Value $_ 'properties.vaultId' '')).ToLowerInvariant().StartsWith($hubPrefix) })
    foreach ($vault in $deletedVaults) {
        if (Get-Value $vault 'properties.purgeProtectionEnabled' $false) { Write-Info "Key Vault $($vault.name) has purge protection; it is purged automatically after its retention period."; continue }
        if ($PSCmdlet.ShouldProcess($vault.name, 'Purge soft-deleted Key Vault')) {
            Wait-ArmAsyncOperation (Invoke-Arm -Method POST -Path "$($vault.id)/purge?api-version=2023-07-01" -OkStatus 200, 202) -TimeoutMinutes 20
            Write-Ok "Purged soft-deleted Key Vault $($vault.name)"
        }
    }
    foreach ($capacity in $externalCapacities) {
        if (Remove-ArmResource -Id $capacity.Id -ApiVersion '2023-11-01' -Description 'Fabric capacity created for this hub') { Write-Ok "Removed Fabric capacity $($capacity.Name) ($($capacity.ResourceGroup))" }
    }
    $removedEnvironments = @(Remove-AgentEnvironment -Folder $AgentSettingsPath -Subscription $SubscriptionId -ResourceGroup $ResourceGroupName)
    if ($removedEnvironments.Count) { Write-Ok "AI agent plugin settings: $(if ($WhatIfPreference) { 'would remove' } else { 'removed' }) environment(s) $($removedEnvironments -join ', ')" }
    if (-not $deletedVaults.Count -and $externalCapacities.Count -eq 0 -and -not $removedEnvironments.Count) { Write-Info 'Nothing to do.' }

    # --- 8. Verification --------------------------------------------------------------------------------------
    Write-Step 'Verification'
    if ($WhatIfPreference) { Write-Info '-WhatIf: nothing was removed.' }
    else {
        $left = [System.Collections.Generic.List[string]]::new()
        if (Invoke-Arm -Path $groupPath -AllowNotFound) { $left.Add("resource group $ResourceGroupName") }
        foreach ($endpoint in $endpointList) { if (Invoke-Arm -Path "$($endpoint.id)?api-version=2024-05-01" -AllowNotFound) { $left.Add("private endpoint $($endpoint.name)") } }
        foreach ($export in $exports) { if (Invoke-Arm -Path "$($export.Id)?api-version=2025-03-01" -AllowNotFound) { $left.Add("export $($export.Name)") } }
        if ($workspace -and (Find-FabricWorkspace $FabricWorkspaceName)) { $left.Add("Fabric workspace '$FabricWorkspaceName'") }
        foreach ($capacity in $externalCapacities) { if (Invoke-Arm -Path "$($capacity.Id)?api-version=2023-11-01" -AllowNotFound) { $left.Add("Fabric capacity $($capacity.Name)") } }
        if ($left.Count) { Write-Warn "Still present: $($left -join ', '). Re-run this script to finish." }
        else { Write-Ok 'Everything the deployment created is removed. Private DNS zones and their links are kept (shared infrastructure).' }
        if ($orphans.Count -and -not $RemoveOrphanedPrivateEndpoints) {
            Write-Info "$($orphans.Count) private endpoint(s) from earlier FinOps hub deployments point to resources that no longer exist:"
            foreach ($orphan in $orphans) { Write-Info "  $($orphan.name) ($($orphan.resourceGroup), subscription $($orphan.subscriptionId))" }
            Write-Info 'Remove them with -RemoveOrphanedPrivateEndpoints.'
        }
    }
}
catch {
    Write-Host ''
    Write-Host "REMOVAL FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Re-run the script after fixing the issue; it only removes what is still there.' -ForegroundColor Red
    throw
}
finally {
    Stop-Transcript -WhatIf:$false | Out-Null
}
