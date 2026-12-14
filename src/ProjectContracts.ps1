# Versioned Sharnou project and IDE/Engine contract validation.
# Dot-source src/StrictJson.ps1 before loading this file.

function Get-SharnouMember {
    param(
        [Parameter(Mandatory = $true)][object]$Object,
        [Parameter(Mandatory = $true)][string]$Name,
        [switch]$Required
    )
    if ($Object -isnot [System.Collections.IDictionary]) {
        if ($Required) { throw "Expected an object while reading member '$Name'." }
        return $null
    }
    if (-not $Object.Contains($Name)) {
        if ($Required) { throw "Required member '$Name' is missing." }
        return $null
    }
    return ,$Object[$Name]
}

function Test-SharnouStringMember {
    param([object]$Object, [string]$Name, [string]$Expected, [System.Collections.Generic.List[string]]$Errors)
    $value = Get-SharnouMember -Object $Object -Name $Name
    if ($value -isnot [string] -or $value -cne $Expected) {
        $Errors.Add("Expected '$Name' = '$Expected'.")
    }
}

function Test-SharnouFalseMember {
    param([object]$Object, [string]$Name, [System.Collections.Generic.List[string]]$Errors)
    $value = Get-SharnouMember -Object $Object -Name $Name
    if ($value -isnot [bool] -or $value -ne $false) {
        $Errors.Add("Expected '$Name' = false.")
    }
}

function Test-SharnouArrayContains {
    param([object]$Value, [string]$Expected, [string]$Field, [System.Collections.Generic.List[string]]$Errors)
    if ($Value -isnot [array] -or @($Value | Where-Object { $_ -is [string] -and $_ -ceq $Expected }).Count -eq 0) {
        $Errors.Add("Expected '$Field' to contain '$Expected'.")
    }
}

function Test-SharnouAssetContractV2 {
    param([System.Collections.IDictionary]$Policy, [System.Collections.Generic.List[string]]$Errors)

    if ($Policy.Contains('source_geometry_formats')) {
        Test-SharnouArrayContains -Value $Policy['source_geometry_formats'] -Expected '.gltf' -Field 'asset_format_policy.source_geometry_formats' -Errors $Errors
        Test-SharnouArrayContains -Value $Policy['source_geometry_formats'] -Expected '.glb' -Field 'asset_format_policy.source_geometry_formats' -Errors $Errors
        Test-SharnouArrayContains -Value $Policy['source_texture_formats'] -Expected '.ktx2' -Field 'asset_format_policy.source_texture_formats' -Errors $Errors
        Test-SharnouArrayContains -Value $Policy['runtime_2d_formats'] -Expected '.avif' -Field 'asset_format_policy.runtime_2d_formats' -Errors $Errors
        Test-SharnouStringMember -Object $Policy -Name 'source_geometry_role' -Expected 'AUTHORED_INTERCHANGE_AND_BOOTSTRAP_INPUT' -Errors $Errors
        Test-SharnouStringMember -Object $Policy -Name 'source_texture_role' -Expected 'CANONICAL_3D_TEXTURE_INPUT_AND_COOK_CONTAINER' -Errors $Errors
        Test-SharnouStringMember -Object $Policy -Name 'cooked_runtime_geometry' -Expected 'VERSIONED_SHARNOU_NATIVE_GEOMETRY_PACKAGE' -Errors $Errors
        Test-SharnouStringMember -Object $Policy -Name 'cooked_runtime_texture' -Expected 'VERSIONED_ENGINE_NATIVE_OR_GPU_NATIVE_COOKED_TEXTURE' -Errors $Errors
        Test-SharnouStringMember -Object $Policy -Name 'source_asset_intake' -Expected 'registered-format-adapters-only' -Errors $Errors
        Test-SharnouStringMember -Object $Policy -Name 'unknown_input' -Expected 'preserve-for-inspection-only' -Errors $Errors

        if ((Get-SharnouMember -Object $Policy -Name 'preserve_original_sources') -ne $true) {
            $Errors.Add('asset_format_policy.preserve_original_sources must be true.')
        }
        if ((Get-SharnouMember -Object $Policy -Name 'silent_conversion') -ne $false) {
            $Errors.Add('asset_format_policy.silent_conversion must be false.')
        }
        if ((Get-SharnouMember -Object $Policy -Name 'qualified_fbx_obj_importer_currently_established') -ne $false) {
            $Errors.Add('FBX/OBJ importer status must remain false until separately qualified.')
        }
        Test-SharnouStringMember -Object $Policy -Name 'glTF_ktx2_extension' -Expected 'KHR_texture_basisu' -Errors $Errors
        return 'REGISTERED_SOURCE_AND_COOK_POLICY'
    }

    if ($Policy.Contains('accepted_input_formats') -or $Policy.Contains('automatic_conversion')) {
        return 'LEGACY_V2_POLICY_DRIFT'
    }

    $Errors.Add('asset_format_policy does not match a recognized sharnou-project/2 policy profile.')
    return 'UNKNOWN_POLICY_PROFILE'
}

function Test-SharnouIntegrationV4 {
    param([System.Collections.IDictionary]$Integration, [System.Collections.Generic.List[string]]$Errors)

    $schema = Get-SharnouMember -Object $Integration -Name 'schema'
    if ($schema -ceq 'sharnou-ide-engine-integration/3') {
        return 'LEGACY_INTEGRATION_V3_DRIFT'
    }
    if ($schema -cne 'sharnou-ide-engine-integration/4') {
        $Errors.Add('Unsupported IDE/Engine integration schema; expected sharnou-ide-engine-integration/4.')
        return 'UNKNOWN_INTEGRATION_SCHEMA'
    }

    Test-SharnouStringMember -Object $Integration -Name 'project_id' -Expected 'honour-war' -Errors $Errors
    if ((Get-SharnouMember -Object $Integration -Name 'canonical') -ne $true) {
        $Errors.Add('Integration canonical flag must be true.')
    }

    $ide = Get-SharnouMember -Object $Integration -Name 'ide' -Required
    Test-SharnouStringMember -Object $ide -Name 'id' -Expected 'Sharnou-IDE' -Errors $Errors
    Test-SharnouStringMember -Object $ide -Name 'role' -Expected 'optional-authoring-migration-and-review-client' -Errors $Errors

    $engine = Get-SharnouMember -Object $Integration -Name 'engine' -Required
    Test-SharnouStringMember -Object $engine -Name 'id' -Expected 'SharnouEngine' -Errors $Errors
    Test-SharnouStringMember -Object $engine -Name 'role' -Expected 'authoritative-game-runtime' -Errors $Errors

    $asset = Get-SharnouMember -Object $Integration -Name 'asset_policy' -Required
    if ((Get-SharnouMember -Object $asset -Name 'registered_source_intake_only') -ne $true) {
        $Errors.Add('Integration must restrict intake to registered source adapters.')
    }
    Test-SharnouStringMember -Object $asset -Name 'conversion' -Expected 'explicit-cook-job-only' -Errors $Errors
    Test-SharnouArrayContains -Value (Get-SharnouMember -Object $asset -Name 'source_geometry_formats') -Expected '.gltf' -Field 'asset_policy.source_geometry_formats' -Errors $Errors
    Test-SharnouArrayContains -Value (Get-SharnouMember -Object $asset -Name 'source_geometry_formats') -Expected '.glb' -Field 'asset_policy.source_geometry_formats' -Errors $Errors
    Test-SharnouArrayContains -Value (Get-SharnouMember -Object $asset -Name 'source_texture_formats') -Expected '.ktx2' -Field 'asset_policy.source_texture_formats' -Errors $Errors
    Test-SharnouArrayContains -Value (Get-SharnouMember -Object $asset -Name 'raster_output_formats') -Expected '.avif' -Field 'asset_policy.raster_output_formats' -Errors $Errors
    if ((Get-SharnouMember -Object $asset -Name 'preserve_original_sources') -ne $true) {
        $Errors.Add('Integration must preserve original asset sources.')
    }
    if ((Get-SharnouMember -Object $asset -Name 'silent_conversion') -ne $false) {
        $Errors.Add('Integration silent_conversion must be false.')
    }
    Test-SharnouStringMember -Object $asset -Name 'unknown_input' -Expected 'preserve-for-inspection-only' -Errors $Errors

    $external = Get-SharnouMember -Object $Integration -Name 'external_tool_policy' -Required
    Test-SharnouFalseMember -Object $external -Name 'downloads' -Errors $Errors
    Test-SharnouFalseMember -Object $external -Name 'bootstrap' -Errors $Errors

    $launch = Get-SharnouMember -Object $Integration -Name 'launch_contract' -Required
    Test-SharnouFalseMember -Object $launch -Name 'ide_required_for_engine_launch' -Errors $Errors
    Test-SharnouStringMember -Object $launch -Name 'engine_direct_launch' -Expected 'required_target' -Errors $Errors
    Test-SharnouStringMember -Object $launch -Name 'player_executable' -Expected 'HonourWar.exe' -Errors $Errors
    Test-SharnouFalseMember -Object $launch -Name 'player_executable_requires_engine_or_ide' -Errors $Errors

    $projectPolicy = Get-SharnouMember -Object $Integration -Name 'project_schema_policy' -Required
    Test-SharnouStringMember -Object $projectPolicy -Name 'canonical_new_projects' -Expected 'sharnou-project/2' -Errors $Errors
    Test-SharnouStringMember -Object $projectPolicy -Name 'legacy_import' -Expected 'sharnou-project/1' -Errors $Errors
    Test-SharnouStringMember -Object $projectPolicy -Name 'migration' -Expected 'EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2' -Errors $Errors
    if ((Get-SharnouMember -Object $projectPolicy -Name 'preserve_original') -ne $true) {
        $Errors.Add('Project migration must preserve original v1 bytes.')
    }
    Test-SharnouFalseMember -Object $projectPolicy -Name 'silent_coercion' -Errors $Errors
    return 'OPTIONAL_IDE_INTEGRATION_V4'
}

function Test-SharnouProjectContract {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ManifestPath,
        [Parameter(Mandatory = $true)][string]$IntegrationPath,
        [Parameter(Mandatory = $true)][string]$ProjectRoot
    )

    $errors = New-Object 'System.Collections.Generic.List[string]'
    $diagnostics = New-Object 'System.Collections.Generic.List[string]'
    $manifestProfile = 'UNREAD'
    $integrationProfile = 'UNREAD'

    try {
        $manifest = Read-SharnouStrictJsonFile -LiteralPath $ManifestPath
        $schema = Get-SharnouMember -Object $manifest -Name 'schema' -Required
        if ($schema -cne 'sharnou-project/2') {
            $errors.Add("Unsupported project schema '$schema'; expected sharnou-project/2.")
        }

        $identity = Get-SharnouMember -Object $manifest -Name 'canonical_identity' -Required
        Test-SharnouStringMember -Object $identity -Name 'project_id' -Expected 'honour-war' -Errors $errors
        Test-SharnouStringMember -Object $identity -Name 'repository' -Expected 'https://github.com/Sharnou/Honour-War' -Errors $errors
        if ((Get-SharnouMember -Object $identity -Name 'canonical') -ne $true) {
            $errors.Add('canonical_identity.canonical must be true.')
        }

        $project = Get-SharnouMember -Object $manifest -Name 'project' -Required
        Test-SharnouStringMember -Object $project -Name 'id' -Expected 'honour-war' -Errors $errors
        $projectName = Get-SharnouMember -Object $project -Name 'name'
        if ($projectName -isnot [string] -or [string]::IsNullOrWhiteSpace($projectName)) {
            $errors.Add('project.name must be a non-empty string.')
        }

        $ide = Get-SharnouMember -Object $manifest -Name 'ide' -Required
        Test-SharnouStringMember -Object $ide -Name 'id' -Expected 'Sharnou-IDE' -Errors $errors
        Test-SharnouStringMember -Object $ide -Name 'repository' -Expected 'https://github.com/Sharnou/Sharnou-IDE' -Errors $errors

        $engine = Get-SharnouMember -Object $manifest -Name 'engine' -Required
        Test-SharnouStringMember -Object $engine -Name 'id' -Expected 'SharnouEngine' -Errors $errors
        Test-SharnouStringMember -Object $engine -Name 'repository' -Expected 'https://github.com/Sharnou/Sharnou-Engine' -Errors $errors
        $runtimeCandidates = Get-SharnouMember -Object $engine -Name 'runtime_candidates' -Required
        if ($runtimeCandidates -isnot [array] -or $runtimeCandidates.Count -eq 0) {
            $errors.Add('engine.runtime_candidates must be a non-empty array.')
        } else {
            foreach ($candidate in $runtimeCandidates) {
                if ($candidate -isnot [string]) {
                    $errors.Add('Every engine.runtime_candidates entry must be a string.')
                } else {
                    try {
                        [void](Resolve-SharnouContainedPath -Root $ProjectRoot -RelativePath $candidate)
                    } catch {
                        $errors.Add($_.Exception.Message)
                    }
                }
            }
        }

        $build = Get-SharnouMember -Object $manifest -Name 'build_policy' -Required
        Test-SharnouFalseMember -Object $build -Name 'network_downloads' -Errors $errors
        Test-SharnouFalseMember -Object $build -Name 'external_tool_bootstrap' -Errors $errors
        Test-SharnouFalseMember -Object $build -Name 'external_ide_authoring' -Errors $errors
        $forbidden = Get-SharnouMember -Object $build -Name 'forbidden'
        if ($forbidden -isnot [array] -or $forbidden.Count -eq 0) {
            $errors.Add('build_policy.forbidden must be a non-empty array.')
        }

        $assetPolicy = Get-SharnouMember -Object $manifest -Name 'asset_format_policy' -Required
        $manifestProfile = Test-SharnouAssetContractV2 -Policy $assetPolicy -Errors $errors

        if ($manifestProfile -eq 'LEGACY_V2_POLICY_DRIFT') {
            $diagnostics.Add('REVISE: this sharnou-project/2 manifest still uses wildcard input acceptance and/or automatic conversion; it does not implement the registered-adapter and explicit-cook contract.')
        }
        if ((Get-SharnouMember -Object $ide -Name 'mode') -eq 'authoritative-and-exclusive') {
            $diagnostics.Add('REVISE: this manifest still describes Sharnou-IDE as exclusive/mandatory; the coordinated product contract makes the IDE optional.')
        }
    } catch {
        $errors.Add("Manifest validation failed: $($_.Exception.Message)")
    }

    try {
        $integration = Read-SharnouStrictJsonFile -LiteralPath $IntegrationPath
        $integrationProfile = Test-SharnouIntegrationV4 -Integration $integration -Errors $errors
        if ($integrationProfile -eq 'LEGACY_INTEGRATION_V3_DRIFT') {
            $diagnostics.Add('REVISE: integration schema v3 predates the optional-IDE and explicit source/cooked asset boundary in schema v4.')
        }
    } catch {
        $errors.Add("Integration validation failed: $($_.Exception.Message)")
    }

    $status = 'ACCEPT'
    if ($errors.Count -gt 0) {
        $status = 'FAIL'
    } elseif ($diagnostics.Count -gt 0 -or
              $manifestProfile -ne 'REGISTERED_SOURCE_AND_COOK_POLICY' -or
              $integrationProfile -ne 'OPTIONAL_IDE_INTEGRATION_V4') {
        $status = 'REVISE'
    }

    return [pscustomobject][ordered]@{
        status = $status
        manifest_profile = $manifestProfile
        integration_profile = $integrationProfile
        diagnostics = @($diagnostics.ToArray())
        errors = @($errors.ToArray())
    }
}
