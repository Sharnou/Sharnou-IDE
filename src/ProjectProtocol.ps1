Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Repository-side SPP reference implementation and regression harness support.
# This PowerShell file is NOT shipped or invoked by SharnouEngine.exe.
$script:SharnouJsonMaxBytes = 1048576
$script:SharnouJsonMaxDepth = 64

function Read-SharnouJsonValue {
    param([Parameter(Mandatory=$true)]$State,[int]$Depth=0)
    if ($Depth -gt $script:SharnouJsonMaxDepth) { throw 'JSON nesting limit exceeded.' }
    while ($State.Index -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$State.Index])) { $State.Index++ }
    if ($State.Index -ge $State.Length) { throw 'Unexpected end of JSON input.' }
    $ch = $State.Text[$State.Index]
    if ($ch -eq '{') {
        $State.Index++
        $map = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        while ($true) {
            while ($State.Index -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$State.Index])) { $State.Index++ }
            if ($State.Index -ge $State.Length) { throw 'Unterminated JSON object.' }
            if ($State.Text[$State.Index] -eq '}') { $State.Index++; break }
            if ($State.Text[$State.Index] -ne '"') { throw ('Expected JSON object key at offset {0}.' -f $State.Index) }
            $key = Read-SharnouJsonString -State $State
            if ($map.ContainsKey($key)) { throw ('Duplicate JSON object key: {0}' -f $key) }
            while ($State.Index -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$State.Index])) { $State.Index++ }
            if ($State.Index -ge $State.Length -or $State.Text[$State.Index] -ne ':') { throw 'Expected colon after JSON object key.' }
            $State.Index++
            $value = Read-SharnouJsonValue -State $State -Depth ($Depth + 1)
            $map.Add($key,$value)
            while ($State.Index -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$State.Index])) { $State.Index++ }
            if ($State.Index -ge $State.Length) { throw 'Unterminated JSON object.' }
            if ($State.Text[$State.Index] -eq '}') { $State.Index++; break }
            if ($State.Text[$State.Index] -ne ',') { throw 'Expected comma or closing brace in JSON object.' }
            $State.Index++
            $probe = $State.Index
            while ($probe -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$probe])) { $probe++ }
            if ($probe -lt $State.Length -and $State.Text[$probe] -eq '}') { throw 'Trailing commas are not valid JSON.' }
        }
        return $map
    }
    if ($ch -eq '[') {
        $State.Index++
        $items = [System.Collections.Generic.List[object]]::new()
        while ($true) {
            while ($State.Index -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$State.Index])) { $State.Index++ }
            if ($State.Index -ge $State.Length) { throw 'Unterminated JSON array.' }
            if ($State.Text[$State.Index] -eq ']') { $State.Index++; break }
            $items.Add((Read-SharnouJsonValue -State $State -Depth ($Depth + 1)))
            while ($State.Index -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$State.Index])) { $State.Index++ }
            if ($State.Index -ge $State.Length) { throw 'Unterminated JSON array.' }
            if ($State.Text[$State.Index] -eq ']') { $State.Index++; break }
            if ($State.Text[$State.Index] -ne ',') { throw 'Expected comma or closing bracket in JSON array.' }
            $State.Index++
            $probe = $State.Index
            while ($probe -lt $State.Length -and [char]::IsWhiteSpace($State.Text[$probe])) { $probe++ }
            if ($probe -lt $State.Length -and $State.Text[$probe] -eq ']') { throw 'Trailing commas are not valid JSON.' }
        }
        return ,$items.ToArray()
    }
    if ($ch -eq '"') { return (Read-SharnouJsonString -State $State) }
    foreach ($literal in @('true','false','null')) {
        if ($State.Index + $literal.Length -le $State.Length -and $State.Text.Substring($State.Index,$literal.Length) -ceq $literal) {
            $State.Index += $literal.Length
            if ($literal -ceq 'true') { return $true }
            if ($literal -ceq 'false') { return $false }
            return $null
        }
    }
    $remaining = $State.Text.Substring($State.Index)
    $number = [regex]::Match($remaining,'^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?')
    if (-not $number.Success) { throw ('Invalid JSON value at offset {0}.' -f $State.Index) }
    $token = $number.Value
    $State.Index += $token.Length
    if ($State.Index -lt $State.Length -and $State.Text[$State.Index] -notin @(',',']','}',' ',[char]9,[char]10,[char]13)) {
        throw ('Invalid character after JSON number at offset {0}.' -f $State.Index)
    }
    [decimal]$decimalValue = 0
    if (-not [decimal]::TryParse($token,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$decimalValue)) {
        throw 'JSON number is outside the supported decimal range.'
    }
    return $decimalValue
}

function Read-SharnouJsonString {
    param([Parameter(Mandatory=$true)]$State)
    if ($State.Text[$State.Index] -ne '"') { throw 'Expected JSON string.' }
    $State.Index++
    $builder = [Text.StringBuilder]::new()
    while ($State.Index -lt $State.Length) {
        $ch = $State.Text[$State.Index]
        $State.Index++
        if ($ch -eq '"') { return $builder.ToString() }
        if ([int][char]$ch -lt 0x20) { throw 'Unescaped control character in JSON string.' }
        if ($ch -eq '\') {
            if ($State.Index -ge $State.Length) { throw 'Incomplete JSON escape.' }
            $esc = $State.Text[$State.Index]
            $State.Index++
            switch -CaseSensitive ($esc) {
                '"' { [void]$builder.Append('"') }
                '\' { [void]$builder.Append('\') }
                '/' { [void]$builder.Append('/') }
                'b' { [void]$builder.Append([char]8) }
                'f' { [void]$builder.Append([char]12) }
                'n' { [void]$builder.Append([char]10) }
                'r' { [void]$builder.Append([char]13) }
                't' { [void]$builder.Append([char]9) }
                'u' {
                    if ($State.Index + 4 -gt $State.Length) { throw 'Incomplete Unicode escape in JSON string.' }
                    $hex = $State.Text.Substring($State.Index,4)
                    if ($hex -notmatch '^[0-9A-Fa-f]{4}$') { throw 'Invalid Unicode escape in JSON string.' }
                    $code = [Convert]::ToInt32($hex,16)
                    $State.Index += 4
                    if ($code -ge 0xD800 -and $code -le 0xDBFF) {
                        if ($State.Index + 6 -gt $State.Length -or $State.Text.Substring($State.Index,2) -cne '\u') {
                            throw 'Unpaired high surrogate in JSON string.'
                        }
                        $lowHex = $State.Text.Substring($State.Index + 2,4)
                        if ($lowHex -notmatch '^[0-9A-Fa-f]{4}$') { throw 'Invalid low surrogate in JSON string.' }
                        $low = [Convert]::ToInt32($lowHex,16)
                        if ($low -lt 0xDC00 -or $low -gt 0xDFFF) { throw 'Unpaired high surrogate in JSON string.' }
                        [void]$builder.Append([char]$code)
                        [void]$builder.Append([char]$low)
                        $State.Index += 6
                    } elseif ($code -ge 0xDC00 -and $code -le 0xDFFF) {
                        throw 'Unpaired low surrogate in JSON string.'
                    } else {
                        [void]$builder.Append([char]$code)
                    }
                }
                default { throw ('Unsupported JSON escape: \{0}' -f $esc) }
            }
        } else {
            if ([char]::IsHighSurrogate($ch)) {
                if ($State.Index -ge $State.Length -or -not [char]::IsLowSurrogate($State.Text[$State.Index])) {
                    throw 'Unpaired high surrogate in JSON string.'
                }
                [void]$builder.Append($ch)
                [void]$builder.Append($State.Text[$State.Index])
                $State.Index++
            } elseif ([char]::IsLowSurrogate($ch)) {
                throw 'Unpaired low surrogate in JSON string.'
            } else {
                [void]$builder.Append($ch)
            }
        }
        if ($builder.Length -gt 262144) { throw 'JSON string length limit exceeded.' }
    }
    throw 'Unterminated JSON string.'
}

function Read-SharnouJsonFile {
    param([Parameter(Mandatory=$true)][string]$Path)
    $full = [IO.Path]::GetFullPath($Path)
    $bytes = [IO.File]::ReadAllBytes($full)
    if ($bytes.Length -gt $script:SharnouJsonMaxBytes) { throw 'JSON input exceeds the 1 MiB contract limit.' }
    if ($bytes.Length -ge 2 -and (($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) -or ($bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF))) {
        throw 'UTF-16 JSON input is not accepted; UTF-8 without BOM is required.'
    }
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        throw 'UTF-8 BOM is not accepted.'
    }
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    try { $text = $utf8.GetString($bytes) } catch { throw 'JSON input is not valid UTF-8.' }
    $state = [pscustomobject]@{ Text=$text; Index=0; Length=$text.Length }
    $value = Read-SharnouJsonValue -State $state -Depth 0
    while ($state.Index -lt $state.Length -and [char]::IsWhiteSpace($state.Text[$state.Index])) { $state.Index++ }
    if ($state.Index -ne $state.Length) { throw ('Trailing data after JSON value at offset {0}.' -f $state.Index) }
    return $value
}

function Assert-SharnouKeys {
    param($Object,[string[]]$Required,[string[]]$Allowed,[string]$Context)
    if ($Object -isnot [System.Collections.IDictionary]) { throw "$Context must be a JSON object." }
    foreach ($key in $Required) { if (-not $Object.ContainsKey($key)) { throw "$Context is missing required property '$key'." } }
    foreach ($key in $Object.Keys) { if ($Allowed -cnotcontains [string]$key) { throw "$Context contains unknown property '$key'." } }
}

function Assert-SharnouString {
    param($Value,[string]$Context,[int]$MaxLength=512)
    if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value) -or $Value.Length -gt $MaxLength) {
        throw "$Context must be a non-empty string of at most $MaxLength characters."
    }
}

function Assert-SharnouStringArray {
    param($Value,[string]$Context,[int]$MaxItems=256)
    if ($Value -isnot [array] -or $Value.Count -gt $MaxItems) { throw "$Context must be an array with at most $MaxItems entries." }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $Value) {
        Assert-SharnouString -Value $item -Context $Context -MaxLength 512
        if (-not $seen.Add([string]$item)) { throw "$Context contains a duplicate entry: $item" }
    }
}

function Assert-SharnouRelativePath {
    param([string]$Path,[string]$Context)
    Assert-SharnouString -Value $Path -Context $Context -MaxLength 240
    if ($Path.Contains('\') -or $Path.StartsWith('/') -or $Path -match '^[A-Za-z]:' -or $Path -match '^[A-Za-z][A-Za-z0-9+.-]*:') {
        throw "$Context must be a normalized relative path using forward slashes."
    }
    $segments = $Path.Split('/')
    if ($segments.Count -gt 16) { throw "$Context exceeds the path-depth limit." }
    foreach ($segment in $segments) {
        if ([string]::IsNullOrEmpty($segment) -or $segment -eq '.' -or $segment -eq '..' -or $segment.EndsWith('.') -or $segment.EndsWith(' ')) {
            throw "$Context contains an unsafe path segment."
        }
        if ($segment.Length -gt 100 -or $segment -match '[<>:"|?*]' -or $segment -match '[\x00-\x1F]') {
            throw "$Context contains an invalid Windows path segment."
        }
        $baseName = ($segment -split '\.')[0]
        if ($baseName -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') { throw "$Context contains a reserved Windows device name." }
    }
}

function Test-SharnouProjectDocument {
    param([Parameter(Mandatory=$true)]$Document)
    $topAllowed = @('schema','canonical_identity','project','ide','engine','asset_format_policy','build_policy','authoring','movement','automation','generation','launch_contract','project_schema_compatibility')
    Assert-SharnouKeys -Object $Document -Required @('schema','canonical_identity','project','ide','engine','asset_format_policy','build_policy') -Allowed $topAllowed -Context 'Project'
    if ($Document.schema -cne 'sharnou-project/2') { throw 'Unsupported project schema; expected sharnou-project/2.' }

    Assert-SharnouKeys -Object $Document.canonical_identity -Required @('project_id','project_name','repository','canonical') -Allowed @('project_id','project_name','repository','canonical') -Context 'canonical_identity'
    Assert-SharnouString -Value $Document.canonical_identity.project_id -Context 'canonical_identity.project_id' -MaxLength 64
    if ($Document.canonical_identity.project_id -notmatch '^[a-z0-9][a-z0-9-]{0,63}$') { throw 'canonical_identity.project_id is not a canonical slug.' }
    Assert-SharnouString -Value $Document.canonical_identity.project_name -Context 'canonical_identity.project_name'
    if ($Document.canonical_identity.repository -notmatch '^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { throw 'canonical_identity.repository is not a canonical GitHub HTTPS URL.' }
    if ($Document.canonical_identity.canonical -isnot [bool] -or -not $Document.canonical_identity.canonical) { throw 'canonical_identity.canonical must be true.' }

    Assert-SharnouKeys -Object $Document.project -Required @('id','name') -Allowed @('id','name','genre') -Context 'project'
    if ($Document.project.id -cne $Document.canonical_identity.project_id) { throw 'Project ID and canonical identity disagree.' }
    Assert-SharnouString -Value $Document.project.name -Context 'project.name'
    if ($Document.project.ContainsKey('genre')) { Assert-SharnouString -Value $Document.project.genre -Context 'project.genre' }

    Assert-SharnouKeys -Object $Document.ide -Required @('id','repository') -Allowed @('id','repository','mode') -Context 'ide'
    if ($Document.ide.id -cne 'Sharnou-IDE' -or $Document.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE') { throw 'IDE identity/repository mismatch.' }
    if ($Document.ide.ContainsKey('mode')) { Assert-SharnouString -Value $Document.ide.mode -Context 'ide.mode' }

    Assert-SharnouKeys -Object $Document.engine -Required @('id','repository') -Allowed @('id','repository','name','mode','runtime_candidates','source_root','required_runtime_args') -Context 'engine'
    if ($Document.engine.id -cne 'SharnouEngine' -or $Document.engine.repository -cne 'https://github.com/Sharnou/Sharnou-Engine') { throw 'Engine identity/repository mismatch.' }
    if ($Document.engine.ContainsKey('name')) { Assert-SharnouString -Value $Document.engine.name -Context 'engine.name' }
    if ($Document.engine.ContainsKey('mode')) { Assert-SharnouString -Value $Document.engine.mode -Context 'engine.mode' }
    if ($Document.engine.ContainsKey('runtime_candidates')) {
        Assert-SharnouStringArray -Value $Document.engine.runtime_candidates -Context 'engine.runtime_candidates' -MaxItems 16
        foreach ($candidate in $Document.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'engine.runtime_candidates' }
    }
    if ($Document.engine.ContainsKey('source_root')) { Assert-SharnouRelativePath -Path $Document.engine.source_root -Context 'engine.source_root' }
    if ($Document.engine.ContainsKey('required_runtime_args')) { Assert-SharnouStringArray -Value $Document.engine.required_runtime_args -Context 'engine.required_runtime_args' -MaxItems 64 }

    $assetAllowed = @('accepted_input_formats','automatic_conversion','preserve_original_sources','runtime_3d_scene_formats','runtime_3d_texture_formats','runtime_2d_formats','runtime_raster_format','source_model_intake','source_asset_intake','unknown_input','glTF_ktx2_extension','source_geometry_formats','source_texture_formats','source_geometry_role','source_texture_role','cooked_runtime_geometry','cooked_runtime_texture','texture_pipeline_stages','avif_scope','conditional_source_model_intake','source_model_adapter_requirement','qualified_fbx_obj_importer_currently_established','silent_conversion')
    Assert-SharnouKeys -Object $Document.asset_format_policy -Required @('preserve_original_sources','source_asset_intake','unknown_input','glTF_ktx2_extension') -Allowed $assetAllowed -Context 'asset_format_policy'
    if ($Document.asset_format_policy.preserve_original_sources -isnot [bool] -or -not $Document.asset_format_policy.preserve_original_sources) { throw 'Original asset sources must be preserved.' }
    Assert-SharnouString -Value $Document.asset_format_policy.source_asset_intake -Context 'asset_format_policy.source_asset_intake'
    Assert-SharnouString -Value $Document.asset_format_policy.unknown_input -Context 'asset_format_policy.unknown_input'
    if ($Document.asset_format_policy.glTF_ktx2_extension -cne 'KHR_texture_basisu') { throw 'The glTF KTX2 extension contract is missing or incorrect.' }
    foreach ($key in @('runtime_3d_scene_formats','runtime_3d_texture_formats','runtime_2d_formats','source_model_intake','source_geometry_formats','source_texture_formats','conditional_source_model_intake','texture_pipeline_stages','avif_scope')) {
        if ($Document.asset_format_policy.ContainsKey($key)) { Assert-SharnouStringArray -Value $Document.asset_format_policy[$key] -Context ('asset_format_policy.' + $key) }
    }
    if ($Document.asset_format_policy.ContainsKey('accepted_input_formats')) {
        Assert-SharnouString -Value $Document.asset_format_policy.accepted_input_formats -Context 'asset_format_policy.accepted_input_formats'
        if ($Document.asset_format_policy.automatic_conversion -isnot [bool]) { throw 'asset_format_policy.automatic_conversion must be Boolean.' }
    }
    if ($Document.asset_format_policy.ContainsKey('silent_conversion') -and ($Document.asset_format_policy.silent_conversion -isnot [bool] -or $Document.asset_format_policy.silent_conversion)) { throw 'silent_conversion must be false.' }
    foreach ($key in @('runtime_raster_format','source_geometry_role','source_texture_role','cooked_runtime_geometry','cooked_runtime_texture','source_model_adapter_requirement')) {
        if ($Document.asset_format_policy.ContainsKey($key)) { Assert-SharnouString -Value $Document.asset_format_policy[$key] -Context ('asset_format_policy.' + $key) }
    }
    if ($Document.asset_format_policy.ContainsKey('source_geometry_role') -and $Document.asset_format_policy.source_geometry_role -cne 'AUTHORED_INTERCHANGE_AND_BOOTSTRAP_INPUT') { throw 'Unrecognized source geometry role.' }
    if ($Document.asset_format_policy.ContainsKey('source_texture_role') -and $Document.asset_format_policy.source_texture_role -cne 'CANONICAL_3D_TEXTURE_INPUT_AND_COOK_CONTAINER') { throw 'Unrecognized source texture role.' }
    if ($Document.asset_format_policy.ContainsKey('qualified_fbx_obj_importer_currently_established') -and $Document.asset_format_policy.qualified_fbx_obj_importer_currently_established -isnot [bool]) { throw 'qualified_fbx_obj_importer_currently_established must be Boolean.' }
    if ($Document.asset_format_policy.ContainsKey('runtime_3d_scene_formats') -and
        (@($Document.asset_format_policy.runtime_3d_scene_formats) -notcontains '.gltf' -or @($Document.asset_format_policy.runtime_3d_scene_formats) -notcontains '.glb')) {
        throw 'The baseline project must declare both .gltf and .glb scene inputs.'
    }
    if ($Document.asset_format_policy.ContainsKey('source_geometry_formats') -and
        (@($Document.asset_format_policy.source_geometry_formats) -notcontains '.gltf' -or @($Document.asset_format_policy.source_geometry_formats) -notcontains '.glb')) {
        throw 'The source geometry contract must declare both .gltf and .glb.'
    }
    if ($Document.asset_format_policy.ContainsKey('runtime_3d_texture_formats') -and @($Document.asset_format_policy.runtime_3d_texture_formats) -notcontains '.ktx2') { throw 'The baseline project must declare .ktx2.' }
    if ($Document.asset_format_policy.ContainsKey('source_texture_formats') -and @($Document.asset_format_policy.source_texture_formats) -notcontains '.ktx2') { throw 'The source texture contract must declare .ktx2.' }
    if ($Document.asset_format_policy.ContainsKey('runtime_2d_formats') -and @($Document.asset_format_policy.runtime_2d_formats) -notcontains '.avif') { throw 'The project must declare .avif as a 2D raster format.' }
    if ($Document.asset_format_policy.ContainsKey('cooked_runtime_geometry') -and $Document.asset_format_policy.cooked_runtime_geometry -cne 'VERSIONED_SHARNOU_NATIVE_GEOMETRY_PACKAGE') { throw 'Unrecognized cooked runtime geometry contract.' }
    if ($Document.asset_format_policy.ContainsKey('cooked_runtime_texture') -and $Document.asset_format_policy.cooked_runtime_texture -cne 'VERSIONED_ENGINE_NATIVE_OR_GPU_NATIVE_COOKED_TEXTURE') { throw 'Unrecognized cooked runtime texture contract.' }

    $buildAllowed = @('network_downloads','external_tool_bootstrap','external_ide_authoring','forbidden','legacy_mode','compiler_installation','runtime_policy','native_cpp_rebuild_note')
    Assert-SharnouKeys -Object $Document.build_policy -Required @('network_downloads','external_tool_bootstrap','forbidden') -Allowed $buildAllowed -Context 'build_policy'
    foreach ($flag in @('network_downloads','external_tool_bootstrap','external_ide_authoring')) {
        if ($Document.build_policy.ContainsKey($flag) -and ($Document.build_policy[$flag] -isnot [bool] -or $Document.build_policy[$flag])) {
            throw ('build_policy.{0} must be false.' -f $flag)
        }
    }
    Assert-SharnouStringArray -Value $Document.build_policy.forbidden -Context 'build_policy.forbidden' -MaxItems 64
    foreach ($key in @('legacy_mode','compiler_installation','runtime_policy','native_cpp_rebuild_note')) {
        if ($Document.build_policy.ContainsKey($key)) { Assert-SharnouString -Value $Document.build_policy[$key] -Context ('build_policy.' + $key) -MaxLength 512 }
    }
    if ($Document.ContainsKey('authoring')) {
        Assert-SharnouKeys -Object $Document.authoring -Required @() -Allowed @('command_examples','content_pipeline') -Context 'authoring'
        foreach ($key in @('command_examples','content_pipeline')) {
            if ($Document.authoring.ContainsKey($key)) { Assert-SharnouStringArray -Value $Document.authoring[$key] -Context ('authoring.' + $key) -MaxItems 256 }
        }
        if ($Document.authoring.Count -eq 0) { throw 'authoring must preserve at least one recognized authoring field.' }
    }
    if ($Document.ContainsKey('movement')) { Assert-SharnouString -Value $Document.movement -Context 'movement' }
    if ($Document.ContainsKey('automation')) {
        Assert-SharnouKeys -Object $Document.automation -Required @('automatic_jobs','automatic_legacy_ide_metadata_conversion','automatic_engine_handoff','daily_background_updates') -Allowed @('automatic_jobs','automatic_legacy_ide_metadata_conversion','automatic_engine_handoff','daily_background_updates') -Context 'automation'
        foreach ($flag in @('automatic_jobs','automatic_legacy_ide_metadata_conversion','automatic_engine_handoff','daily_background_updates')) {
            if ($Document.automation[$flag] -isnot [bool]) { throw ('automation.{0} must be Boolean.' -f $flag) }
        }
    }
    if ($Document.ContainsKey('generation')) {
        Assert-SharnouKeys -Object $Document.generation -Required @('mode','source','domains','output') -Allowed @('mode','source','domains','output') -Context 'generation'
        Assert-SharnouString -Value $Document.generation.mode -Context 'generation.mode'
        Assert-SharnouRelativePath -Path $Document.generation.source -Context 'generation.source'
        Assert-SharnouRelativePath -Path $Document.generation.output -Context 'generation.output'
        Assert-SharnouStringArray -Value $Document.generation.domains -Context 'generation.domains'
    }
    if ($Document.ContainsKey('launch_contract')) {
        Assert-SharnouKeys -Object $Document.launch_contract -Required @('development_entrypoint','direct_engine_launch_required','local_folder_workspace_required','ide_required_for_engine_launch','player_entrypoint','player_entrypoint_requires_engine_or_ide','qualification_status','implementation_gates') -Allowed @('development_entrypoint','direct_engine_launch_required','local_folder_workspace_required','ide_required_for_engine_launch','player_entrypoint','player_entrypoint_requires_engine_or_ide','qualification_status','implementation_gates') -Context 'launch_contract'
        if ($Document.launch_contract.development_entrypoint -cne 'SharnouEngine.exe' -or $Document.launch_contract.ide_required_for_engine_launch -ne $false -or $Document.launch_contract.player_entrypoint_requires_engine_or_ide -ne $false) {
            throw 'Launch contract must keep Engine direct launch and standalone player launch independent of the IDE.'
        }
        Assert-SharnouStringArray -Value $Document.launch_contract.implementation_gates -Context 'launch_contract.implementation_gates'
    }
    if ($Document.ContainsKey('project_schema_compatibility')) {
        Assert-SharnouKeys -Object $Document.project_schema_compatibility -Required @('canonical_new_project_schema','legacy_import_schema','legacy_migration','preserve_original','reject_unknown_major_versions','silent_coercion','bytecode_schema','bytecode_is_separate_contract','migration_implementation_status') -Allowed @('canonical_new_project_schema','legacy_import_schema','legacy_migration','preserve_original','reject_unknown_major_versions','silent_coercion','bytecode_schema','bytecode_is_separate_contract','migration_implementation_status') -Context 'project_schema_compatibility'
        if ($Document.project_schema_compatibility.canonical_new_project_schema -cne 'sharnou-project/2' -or $Document.project_schema_compatibility.bytecode_schema -cne 'sharnou-bytecode/1' -or $Document.project_schema_compatibility.silent_coercion -ne $false) {
            throw 'Project schema compatibility contract is inconsistent.'
        }
    }
    return $true
}

function Read-SharnouSppTokens {
    param([Parameter(Mandatory=$true)][string]$Text)
    if ($Text.Length -gt 1048576) { throw 'SPP source exceeds the 1 MiB limit.' }
    $tokens = [System.Collections.Generic.List[object]]::new()
    $line = 1
    $i = 0
    while ($i -lt $Text.Length) {
        $ch = $Text[$i]
        if ($ch -eq [char]10) { $line++; $i++; continue }
        if ([char]::IsWhiteSpace($ch)) { $i++; continue }
        if ($ch -eq '/' -and $i + 1 -lt $Text.Length -and $Text[$i+1] -eq '/') {
            while ($i -lt $Text.Length -and $Text[$i] -ne [char]10) { $i++ }
            continue
        }
        $tokenLine = $line
        if ($ch -eq '"') {
            $i++
            $b = [Text.StringBuilder]::new()
            $closed = $false
            while ($i -lt $Text.Length) {
                $c = $Text[$i]; $i++
                if ($c -eq '"') { $closed = $true; break }
                if ($c -eq [char]10 -or [int][char]$c -lt 0x20) { throw ('Line {0}: control/newline in quoted token.' -f $tokenLine) }
                if ($c -eq '\') {
                    if ($i -ge $Text.Length) { throw ('Line {0}: incomplete string escape.' -f $tokenLine) }
                    $e = $Text[$i]; $i++
                    switch -CaseSensitive ($e) {
                        '"' { [void]$b.Append('"') }
                        '\' { [void]$b.Append('\') }
                        'n' { [void]$b.Append([char]10) }
                        'r' { [void]$b.Append([char]13) }
                        't' { [void]$b.Append([char]9) }
                        default { throw ('Line {0}: unsupported string escape.' -f $tokenLine) }
                    }
                } else { [void]$b.Append($c) }
                if ($b.Length -gt 512) { throw ('Line {0}: quoted token exceeds 512 characters.' -f $tokenLine) }
            }
            if (-not $closed) { throw ('Line {0}: unterminated quoted token.' -f $tokenLine) }
            $tokens.Add([pscustomobject]@{ Value=$b.ToString(); Line=$tokenLine; Quoted=$true })
        } else {
            $start = $i
            while ($i -lt $Text.Length -and -not [char]::IsWhiteSpace($Text[$i])) {
                if ($Text[$i] -eq '"' -or ($Text[$i] -eq '/' -and $i + 1 -lt $Text.Length -and $Text[$i+1] -eq '/')) { break }
                $i++
            }
            if ($i -eq $start) { throw ('Line {0}: invalid token.' -f $line) }
            $value = $Text.Substring($start,$i-$start)
            if ($value.Length -gt 128) { throw ('Line {0}: token exceeds 128 characters.' -f $line) }
            $tokens.Add([pscustomobject]@{ Value=$value; Line=$tokenLine; Quoted=$false })
        }
        if ($tokens.Count -gt 20000) { throw 'SPP token count exceeds 20,000.' }
    }
    return ,$tokens.ToArray()
}

function Assert-SharnouNoReparsePath {
    param(
        [Parameter(Mandatory=$true)][string]$Root,
        [Parameter(Mandatory=$true)][string]$TargetPath,
        [switch]$RequireLeaf
    )
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
    $targetFull = [IO.Path]::GetFullPath($TargetPath)
    $prefix = $rootFull + [IO.Path]::DirectorySeparatorChar
    if (-not $targetFull.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Resolved path is outside the selected project root.'
    }
    if (-not (Test-Path -LiteralPath $rootFull -PathType Container)) { throw 'Selected project root does not exist as a directory.' }
    $rootItem = Get-Item -LiteralPath $rootFull -Force
    if (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Selected project root is a reparse point.' }
    $relative = $targetFull.Substring($prefix.Length)
    $segments = $relative -split '[\\/]'
    $current = $rootFull
    foreach ($segment in $segments) {
        if ([string]::IsNullOrEmpty($segment)) { throw 'Resolved path contains an empty segment.' }
        $current = Join-Path $current $segment
        if (-not (Test-Path -LiteralPath $current)) { break }
        $item = Get-Item -LiteralPath $current -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw ('Reparse point in project path is not permitted: {0}' -f $current)
        }
    }
    if ($RequireLeaf -and -not (Test-Path -LiteralPath $targetFull -PathType Leaf)) {
        throw 'Required project input is missing or is not an ordinary file.'
    }
}

function New-SharnouAssetCommand {
    param(
        [string]$Operation,
        [string]$AssetPath,
        [string]$Root,
        [int]$Line,
        [string]$ExpectedSha256 = '',
        [switch]$VerifyAssets
    )
    $full = [IO.Path]::GetFullPath((Join-Path $Root ($AssetPath.Replace('/',[IO.Path]::DirectorySeparatorChar))))
    $prefix = $Root.TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw "Asset path escapes the project root: $AssetPath" }
    Assert-SharnouNoReparsePath -Root $Root -TargetPath $full
    if (-not [string]::IsNullOrEmpty($ExpectedSha256) -and $ExpectedSha256 -notmatch '^[a-fA-F0-9]{64}

function ConvertFrom-SharnouSpp {
    param(
        [Parameter(Mandatory=$true)][string]$Source,
        [Parameter(Mandatory=$true)][string]$ProjectRoot,
        [Parameter(Mandatory=$true)][string]$ProjectId,
        [switch]$VerifyAssets
    )
    $sourceFull = [IO.Path]::GetFullPath($Source)
    $rootFull = [IO.Path]::GetFullPath($ProjectRoot).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
    $prefix = $rootFull + [IO.Path]::DirectorySeparatorChar
    if (-not $sourceFull.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'SPP source must be inside ProjectRoot.' }
    Assert-SharnouNoReparsePath -Root $rootFull -TargetPath $sourceFull -RequireLeaf
    $sourceBytes = [IO.File]::ReadAllBytes($sourceFull)
    if ($sourceBytes.Length -gt 1048576) { throw 'SPP source exceeds the 1 MiB limit.' }
    if ($sourceBytes.Length -ge 3 -and $sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF) { throw 'SPP UTF-8 BOM is not accepted.' }
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    try { $sourceText = $utf8.GetString($sourceBytes) } catch { throw 'SPP source is not valid UTF-8.' }
    $relativeSource = $sourceFull.Substring($prefix.Length).Replace('\','/')
    Assert-SharnouRelativePath -Path $relativeSource -Context 'SPP source path'
    $sourceHash = (Get-FileHash -LiteralPath $sourceFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $tokens = Read-SharnouSppTokens -Text $sourceText
    $commands = [System.Collections.Generic.List[object]]::new()
    $cursor = 0
    $grammarVersionSeen = $false
    $bound = $false
    $culture = [Globalization.CultureInfo]::InvariantCulture
    while ($cursor -lt $tokens.Count) {
        $op = [string]$tokens[$cursor].Value
        $lineNo = [int]$tokens[$cursor].Line
        $cursor++
        $args = [System.Collections.Generic.List[object]]::new()
        while ($cursor -lt $tokens.Count -and $tokens[$cursor].Line -eq $lineNo) { $args.Add($tokens[$cursor]); $cursor++ }
        $values = @($args | ForEach-Object { [string]$_.Value })
        if (-not $grammarVersionSeen -and $op -cne 'spp_version') { throw ("Line {0}: first SPP operation must declare spp_version 1." -f $lineNo) }
        if ($grammarVersionSeen -and -not $bound -and $commands.Count -eq 0 -and $op -cne 'project_bind' -and $op -cne 'spp_version') { throw ("Line {0}: project_bind must be the first operation after spp_version." -f $lineNo) }
        switch -CaseSensitive ($op) {
            'spp_version' {
                if ($grammarVersionSeen -or $commands.Count -gt 0 -or $values.Count -ne 1 -or $values[0] -cne '1') { throw ("Line {0}: exactly one initial 'spp_version 1' declaration is required." -f $lineNo) }
                $grammarVersionSeen = $true
            }
            'project_bind' {
                if ($bound) { throw ("Line {0}: project_bind may appear only once." -f $lineNo) }
                if ($values.Count -ne 1 -or $values[0] -cne $ProjectId) { throw ("Line {0}: project_bind must match canonical project id '{1}'." -f $lineNo,$ProjectId) }
                $bound = $true
                $commands.Add([ordered]@{ op='project_bind'; project=$values[0]; line=$lineNo })
            }
            'generate_content' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9 _/-]{0,95}$' -or $values[0] -match '(^|/)\.\.?(/|$)') { throw ("Line {0}: invalid generate_content domain." -f $lineNo) }
                $commands.Add([ordered]@{ op='generate_content'; domain=$values[0]; line=$lineNo })
            }
            'actor_spawn' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') { throw ("Line {0}: actor_spawn requires one valid actor id." -f $lineNo) }
                $commands.Add([ordered]@{ op='actor_spawn'; actor=$values[0]; line=$lineNo })
            }
            'set_pos' {
                if ($values.Count -ne 3) { throw ("Line {0}: set_pos requires exactly x y z." -f $lineNo) }
                $coords = [System.Collections.Generic.List[double]]::new()
                foreach ($value in $values) {
                    [double]$number = 0
                    if (-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,$culture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or [math]::Abs($number) -gt 1000000) {
                        throw ("Line {0}: invalid or out-of-range coordinate '{1}'." -f $lineNo,$value)
                    }
                    $coords.Add($number)
                }
                $commands.Add([ordered]@{ op='set_pos'; x=$coords[0]; y=$coords[1]; z=$coords[2]; line=$lineNo })
            }
            'bind_mesh' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$') { throw ("Line {0}: bind_mesh requires one valid mesh id." -f $lineNo) }
                $commands.Add([ordered]@{ op='bind_mesh'; mesh=$values[0]; line=$lineNo })
            }
            'texture_asset' {
                if ($values.Count -notin @(1,2)) { throw ("Line {0}: texture_asset requires a relative asset path and optional sha256:<64-hex> declaration." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_asset path'
                $expected = ''
                if ($values.Count -eq 2) {
                    if ($values[1] -notmatch '^sha256:([a-fA-F0-9]{64})
            'texture_avif' {
                if ($values.Count -notin @(1,2)) { throw ("Line {0}: texture_avif requires a .avif path and optional sha256:<64-hex> declaration." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_avif path'
                if ([IO.Path]::GetExtension($values[0]) -cne '.avif') { throw ("Line {0}: texture_avif requires a .avif asset." -f $lineNo) }
                $expected = ''
                if ($values.Count -eq 2) {
                    if ($values[1] -notmatch '^sha256:([a-fA-F0-9]{64})
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $grammarVersionSeen) { throw 'SPP source must declare spp_version 1.' }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        source_grammar='sharnou-spp/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.project -Required @('id','name','genre') -Allowed @('id','name','genre') -Context 'v1 project'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouString -Value $legacy.project.id -Context 'v1 project.id' -MaxLength 64
        Assert-SharnouString -Value $legacy.project.name -Context 'v1 project.name'
        Assert-SharnouString -Value $legacy.project.genre -Context 'v1 project.genre'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        if ($legacy.content_pipeline -notcontains 'FBX/OBJ intake') { throw 'Recovered v1 IDE protocol pipeline does not match the approved historical profile.' }
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.source_model_adapter_requirement=REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false','build_policy.legacy_mode=LEGACY_V1_IDE_PROTOCOL','build_policy.compiler_installation=UNSPECIFIED_IN_V1','build_policy.runtime_policy=UNSPECIFIED_IN_V1')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.project -Required @('id','name','genre') -Allowed @('id','name','genre') -Context 'v1 project'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        if ($legacy.authoring.content_pipeline -notcontains 'FBX/OBJ intake') { throw 'Recovered v1 project manifest pipeline does not match the approved historical profile.' }
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $compilerInstallation = 'UNSPECIFIED_IN_V1'
        $runtimePolicy = 'UNSPECIFIED_IN_V1'
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.source_model_adapter_requirement=REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false','build_policy.compiler_installation=UNSPECIFIED_IN_V1','build_policy.runtime_policy=UNSPECIFIED_IN_V1')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

) {
        throw 'Expected asset SHA-256 must contain exactly 64 hexadecimal characters.'
    }
    $item = [ordered]@{ op=$Operation; asset=$AssetPath; line=$Line }
    if (-not [string]::IsNullOrEmpty($ExpectedSha256)) { $item.expected_asset_sha256 = $ExpectedSha256.ToLowerInvariant() }
    if ($VerifyAssets -or -not [string]::IsNullOrEmpty($ExpectedSha256)) {
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Referenced asset is missing: $AssetPath" }
        $file = Get-Item -LiteralPath $full -Force
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Referenced asset is a reparse point: $AssetPath" }
        $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        if (-not [string]::IsNullOrEmpty($ExpectedSha256) -and $actual -cne $ExpectedSha256.ToLowerInvariant()) {
            throw ("Referenced asset SHA-256 mismatch for '{0}': expected {1}, observed {2}." -f $AssetPath,$ExpectedSha256.ToLowerInvariant(),$actual)
        }
        $item.asset_sha256 = $actual
        $item.asset_bytes = [long]$file.Length
    }
    return $item
}

function ConvertFrom-SharnouSpp {
    param(
        [Parameter(Mandatory=$true)][string]$Source,
        [Parameter(Mandatory=$true)][string]$ProjectRoot,
        [Parameter(Mandatory=$true)][string]$ProjectId,
        [switch]$VerifyAssets
    )
    $sourceFull = [IO.Path]::GetFullPath($Source)
    $rootFull = [IO.Path]::GetFullPath($ProjectRoot).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
    $prefix = $rootFull + [IO.Path]::DirectorySeparatorChar
    if (-not $sourceFull.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'SPP source must be inside ProjectRoot.' }
    Assert-SharnouNoReparsePath -Root $rootFull -TargetPath $sourceFull -RequireLeaf
    $sourceBytes = [IO.File]::ReadAllBytes($sourceFull)
    if ($sourceBytes.Length -gt 1048576) { throw 'SPP source exceeds the 1 MiB limit.' }
    if ($sourceBytes.Length -ge 3 -and $sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF) { throw 'SPP UTF-8 BOM is not accepted.' }
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    try { $sourceText = $utf8.GetString($sourceBytes) } catch { throw 'SPP source is not valid UTF-8.' }
    $relativeSource = $sourceFull.Substring($prefix.Length).Replace('\','/')
    Assert-SharnouRelativePath -Path $relativeSource -Context 'SPP source path'
    $sourceHash = (Get-FileHash -LiteralPath $sourceFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $tokens = Read-SharnouSppTokens -Text $sourceText
    $commands = [System.Collections.Generic.List[object]]::new()
    $cursor = 0
    $bound = $false
    $culture = [Globalization.CultureInfo]::InvariantCulture
    while ($cursor -lt $tokens.Count) {
        $op = [string]$tokens[$cursor].Value
        $lineNo = [int]$tokens[$cursor].Line
        $cursor++
        $args = [System.Collections.Generic.List[object]]::new()
        while ($cursor -lt $tokens.Count -and $tokens[$cursor].Line -eq $lineNo) { $args.Add($tokens[$cursor]); $cursor++ }
        $values = @($args | ForEach-Object { [string]$_.Value })
        if (-not $bound -and $commands.Count -eq 0 -and $op -cne 'project_bind') { throw ("Line {0}: first SPP operation must be project_bind." -f $lineNo) }
        switch -CaseSensitive ($op) {
            'project_bind' {
                if ($bound) { throw ("Line {0}: project_bind may appear only once." -f $lineNo) }
                if ($values.Count -ne 1 -or $values[0] -cne $ProjectId) { throw ("Line {0}: project_bind must match canonical project id '{1}'." -f $lineNo,$ProjectId) }
                $bound = $true
                $commands.Add([ordered]@{ op='project_bind'; project=$values[0]; line=$lineNo })
            }
            'generate_content' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9 _/-]{0,95}$' -or $values[0] -match '(^|/)\.\.?(/|$)') { throw ("Line {0}: invalid generate_content domain." -f $lineNo) }
                $commands.Add([ordered]@{ op='generate_content'; domain=$values[0]; line=$lineNo })
            }
            'actor_spawn' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') { throw ("Line {0}: actor_spawn requires one valid actor id." -f $lineNo) }
                $commands.Add([ordered]@{ op='actor_spawn'; actor=$values[0]; line=$lineNo })
            }
            'set_pos' {
                if ($values.Count -ne 3) { throw ("Line {0}: set_pos requires exactly x y z." -f $lineNo) }
                $coords = [System.Collections.Generic.List[double]]::new()
                foreach ($value in $values) {
                    [double]$number = 0
                    if (-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,$culture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or [math]::Abs($number) -gt 1000000) {
                        throw ("Line {0}: invalid or out-of-range coordinate '{1}'." -f $lineNo,$value)
                    }
                    $coords.Add($number)
                }
                $commands.Add([ordered]@{ op='set_pos'; x=$coords[0]; y=$coords[1]; z=$coords[2]; line=$lineNo })
            }
            'bind_mesh' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$') { throw ("Line {0}: bind_mesh requires one valid mesh id." -f $lineNo) }
                $commands.Add([ordered]@{ op='bind_mesh'; mesh=$values[0]; line=$lineNo })
            }
            'texture_asset' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_asset requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_asset path'
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_asset' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            'texture_avif' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_avif requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_avif path'
                if ([IO.Path]::GetExtension($values[0]) -cne '.avif') { throw ("Line {0}: texture_avif requires a .avif asset." -f $lineNo) }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_avif' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

) { throw ("Line {0}: malformed texture_asset expected SHA-256 declaration." -f $lineNo) }
                    $expected = $Matches[1]
                }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_asset' -AssetPath $values[0] -Root $rootFull -Line $lineNo -ExpectedSha256 $expected -VerifyAssets:$VerifyAssets))
            }
            'texture_avif' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_avif requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_avif path'
                if ([IO.Path]::GetExtension($values[0]) -cne '.avif') { throw ("Line {0}: texture_avif requires a .avif asset." -f $lineNo) }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_avif' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

) {
        throw 'Expected asset SHA-256 must contain exactly 64 hexadecimal characters.'
    }
    $item = [ordered]@{ op=$Operation; asset=$AssetPath; line=$Line }
    if (-not [string]::IsNullOrEmpty($ExpectedSha256)) { $item.expected_asset_sha256 = $ExpectedSha256.ToLowerInvariant() }
    if ($VerifyAssets -or -not [string]::IsNullOrEmpty($ExpectedSha256)) {
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Referenced asset is missing: $AssetPath" }
        $file = Get-Item -LiteralPath $full -Force
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Referenced asset is a reparse point: $AssetPath" }
        $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        if (-not [string]::IsNullOrEmpty($ExpectedSha256) -and $actual -cne $ExpectedSha256.ToLowerInvariant()) {
            throw ("Referenced asset SHA-256 mismatch for '{0}': expected {1}, observed {2}." -f $AssetPath,$ExpectedSha256.ToLowerInvariant(),$actual)
        }
        $item.asset_sha256 = $actual
        $item.asset_bytes = [long]$file.Length
    }
    return $item
}

function ConvertFrom-SharnouSpp {
    param(
        [Parameter(Mandatory=$true)][string]$Source,
        [Parameter(Mandatory=$true)][string]$ProjectRoot,
        [Parameter(Mandatory=$true)][string]$ProjectId,
        [switch]$VerifyAssets
    )
    $sourceFull = [IO.Path]::GetFullPath($Source)
    $rootFull = [IO.Path]::GetFullPath($ProjectRoot).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
    $prefix = $rootFull + [IO.Path]::DirectorySeparatorChar
    if (-not $sourceFull.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'SPP source must be inside ProjectRoot.' }
    Assert-SharnouNoReparsePath -Root $rootFull -TargetPath $sourceFull -RequireLeaf
    $sourceBytes = [IO.File]::ReadAllBytes($sourceFull)
    if ($sourceBytes.Length -gt 1048576) { throw 'SPP source exceeds the 1 MiB limit.' }
    if ($sourceBytes.Length -ge 3 -and $sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF) { throw 'SPP UTF-8 BOM is not accepted.' }
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    try { $sourceText = $utf8.GetString($sourceBytes) } catch { throw 'SPP source is not valid UTF-8.' }
    $relativeSource = $sourceFull.Substring($prefix.Length).Replace('\','/')
    Assert-SharnouRelativePath -Path $relativeSource -Context 'SPP source path'
    $sourceHash = (Get-FileHash -LiteralPath $sourceFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $tokens = Read-SharnouSppTokens -Text $sourceText
    $commands = [System.Collections.Generic.List[object]]::new()
    $cursor = 0
    $bound = $false
    $culture = [Globalization.CultureInfo]::InvariantCulture
    while ($cursor -lt $tokens.Count) {
        $op = [string]$tokens[$cursor].Value
        $lineNo = [int]$tokens[$cursor].Line
        $cursor++
        $args = [System.Collections.Generic.List[object]]::new()
        while ($cursor -lt $tokens.Count -and $tokens[$cursor].Line -eq $lineNo) { $args.Add($tokens[$cursor]); $cursor++ }
        $values = @($args | ForEach-Object { [string]$_.Value })
        if (-not $bound -and $commands.Count -eq 0 -and $op -cne 'project_bind') { throw ("Line {0}: first SPP operation must be project_bind." -f $lineNo) }
        switch -CaseSensitive ($op) {
            'project_bind' {
                if ($bound) { throw ("Line {0}: project_bind may appear only once." -f $lineNo) }
                if ($values.Count -ne 1 -or $values[0] -cne $ProjectId) { throw ("Line {0}: project_bind must match canonical project id '{1}'." -f $lineNo,$ProjectId) }
                $bound = $true
                $commands.Add([ordered]@{ op='project_bind'; project=$values[0]; line=$lineNo })
            }
            'generate_content' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9 _/-]{0,95}$' -or $values[0] -match '(^|/)\.\.?(/|$)') { throw ("Line {0}: invalid generate_content domain." -f $lineNo) }
                $commands.Add([ordered]@{ op='generate_content'; domain=$values[0]; line=$lineNo })
            }
            'actor_spawn' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') { throw ("Line {0}: actor_spawn requires one valid actor id." -f $lineNo) }
                $commands.Add([ordered]@{ op='actor_spawn'; actor=$values[0]; line=$lineNo })
            }
            'set_pos' {
                if ($values.Count -ne 3) { throw ("Line {0}: set_pos requires exactly x y z." -f $lineNo) }
                $coords = [System.Collections.Generic.List[double]]::new()
                foreach ($value in $values) {
                    [double]$number = 0
                    if (-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,$culture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or [math]::Abs($number) -gt 1000000) {
                        throw ("Line {0}: invalid or out-of-range coordinate '{1}'." -f $lineNo,$value)
                    }
                    $coords.Add($number)
                }
                $commands.Add([ordered]@{ op='set_pos'; x=$coords[0]; y=$coords[1]; z=$coords[2]; line=$lineNo })
            }
            'bind_mesh' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$') { throw ("Line {0}: bind_mesh requires one valid mesh id." -f $lineNo) }
                $commands.Add([ordered]@{ op='bind_mesh'; mesh=$values[0]; line=$lineNo })
            }
            'texture_asset' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_asset requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_asset path'
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_asset' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            'texture_avif' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_avif requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_avif path'
                if ([IO.Path]::GetExtension($values[0]) -cne '.avif') { throw ("Line {0}: texture_avif requires a .avif asset." -f $lineNo) }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_avif' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

) { throw ("Line {0}: malformed texture_avif expected SHA-256 declaration." -f $lineNo) }
                    $expected = $Matches[1]
                }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_avif' -AssetPath $values[0] -Root $rootFull -Line $lineNo -ExpectedSha256 $expected -VerifyAssets:$VerifyAssets))
            }
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

) {
        throw 'Expected asset SHA-256 must contain exactly 64 hexadecimal characters.'
    }
    $item = [ordered]@{ op=$Operation; asset=$AssetPath; line=$Line }
    if (-not [string]::IsNullOrEmpty($ExpectedSha256)) { $item.expected_asset_sha256 = $ExpectedSha256.ToLowerInvariant() }
    if ($VerifyAssets -or -not [string]::IsNullOrEmpty($ExpectedSha256)) {
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Referenced asset is missing: $AssetPath" }
        $file = Get-Item -LiteralPath $full -Force
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Referenced asset is a reparse point: $AssetPath" }
        $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        if (-not [string]::IsNullOrEmpty($ExpectedSha256) -and $actual -cne $ExpectedSha256.ToLowerInvariant()) {
            throw ("Referenced asset SHA-256 mismatch for '{0}': expected {1}, observed {2}." -f $AssetPath,$ExpectedSha256.ToLowerInvariant(),$actual)
        }
        $item.asset_sha256 = $actual
        $item.asset_bytes = [long]$file.Length
    }
    return $item
}

function ConvertFrom-SharnouSpp {
    param(
        [Parameter(Mandatory=$true)][string]$Source,
        [Parameter(Mandatory=$true)][string]$ProjectRoot,
        [Parameter(Mandatory=$true)][string]$ProjectId,
        [switch]$VerifyAssets
    )
    $sourceFull = [IO.Path]::GetFullPath($Source)
    $rootFull = [IO.Path]::GetFullPath($ProjectRoot).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
    $prefix = $rootFull + [IO.Path]::DirectorySeparatorChar
    if (-not $sourceFull.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'SPP source must be inside ProjectRoot.' }
    Assert-SharnouNoReparsePath -Root $rootFull -TargetPath $sourceFull -RequireLeaf
    $sourceBytes = [IO.File]::ReadAllBytes($sourceFull)
    if ($sourceBytes.Length -gt 1048576) { throw 'SPP source exceeds the 1 MiB limit.' }
    if ($sourceBytes.Length -ge 3 -and $sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF) { throw 'SPP UTF-8 BOM is not accepted.' }
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    try { $sourceText = $utf8.GetString($sourceBytes) } catch { throw 'SPP source is not valid UTF-8.' }
    $relativeSource = $sourceFull.Substring($prefix.Length).Replace('\','/')
    Assert-SharnouRelativePath -Path $relativeSource -Context 'SPP source path'
    $sourceHash = (Get-FileHash -LiteralPath $sourceFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $tokens = Read-SharnouSppTokens -Text $sourceText
    $commands = [System.Collections.Generic.List[object]]::new()
    $cursor = 0
    $bound = $false
    $culture = [Globalization.CultureInfo]::InvariantCulture
    while ($cursor -lt $tokens.Count) {
        $op = [string]$tokens[$cursor].Value
        $lineNo = [int]$tokens[$cursor].Line
        $cursor++
        $args = [System.Collections.Generic.List[object]]::new()
        while ($cursor -lt $tokens.Count -and $tokens[$cursor].Line -eq $lineNo) { $args.Add($tokens[$cursor]); $cursor++ }
        $values = @($args | ForEach-Object { [string]$_.Value })
        if (-not $bound -and $commands.Count -eq 0 -and $op -cne 'project_bind') { throw ("Line {0}: first SPP operation must be project_bind." -f $lineNo) }
        switch -CaseSensitive ($op) {
            'project_bind' {
                if ($bound) { throw ("Line {0}: project_bind may appear only once." -f $lineNo) }
                if ($values.Count -ne 1 -or $values[0] -cne $ProjectId) { throw ("Line {0}: project_bind must match canonical project id '{1}'." -f $lineNo,$ProjectId) }
                $bound = $true
                $commands.Add([ordered]@{ op='project_bind'; project=$values[0]; line=$lineNo })
            }
            'generate_content' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9 _/-]{0,95}$' -or $values[0] -match '(^|/)\.\.?(/|$)') { throw ("Line {0}: invalid generate_content domain." -f $lineNo) }
                $commands.Add([ordered]@{ op='generate_content'; domain=$values[0]; line=$lineNo })
            }
            'actor_spawn' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') { throw ("Line {0}: actor_spawn requires one valid actor id." -f $lineNo) }
                $commands.Add([ordered]@{ op='actor_spawn'; actor=$values[0]; line=$lineNo })
            }
            'set_pos' {
                if ($values.Count -ne 3) { throw ("Line {0}: set_pos requires exactly x y z." -f $lineNo) }
                $coords = [System.Collections.Generic.List[double]]::new()
                foreach ($value in $values) {
                    [double]$number = 0
                    if (-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,$culture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or [math]::Abs($number) -gt 1000000) {
                        throw ("Line {0}: invalid or out-of-range coordinate '{1}'." -f $lineNo,$value)
                    }
                    $coords.Add($number)
                }
                $commands.Add([ordered]@{ op='set_pos'; x=$coords[0]; y=$coords[1]; z=$coords[2]; line=$lineNo })
            }
            'bind_mesh' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$') { throw ("Line {0}: bind_mesh requires one valid mesh id." -f $lineNo) }
                $commands.Add([ordered]@{ op='bind_mesh'; mesh=$values[0]; line=$lineNo })
            }
            'texture_asset' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_asset requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_asset path'
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_asset' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            'texture_avif' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_avif requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_avif path'
                if ([IO.Path]::GetExtension($values[0]) -cne '.avif') { throw ("Line {0}: texture_avif requires a .avif asset." -f $lineNo) }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_avif' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

) { throw ("Line {0}: malformed texture_asset expected SHA-256 declaration." -f $lineNo) }
                    $expected = $Matches[1]
                }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_asset' -AssetPath $values[0] -Root $rootFull -Line $lineNo -ExpectedSha256 $expected -VerifyAssets:$VerifyAssets))
            }
            'texture_avif' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_avif requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_avif path'
                if ([IO.Path]::GetExtension($values[0]) -cne '.avif') { throw ("Line {0}: texture_avif requires a .avif asset." -f $lineNo) }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_avif' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

) {
        throw 'Expected asset SHA-256 must contain exactly 64 hexadecimal characters.'
    }
    $item = [ordered]@{ op=$Operation; asset=$AssetPath; line=$Line }
    if (-not [string]::IsNullOrEmpty($ExpectedSha256)) { $item.expected_asset_sha256 = $ExpectedSha256.ToLowerInvariant() }
    if ($VerifyAssets -or -not [string]::IsNullOrEmpty($ExpectedSha256)) {
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Referenced asset is missing: $AssetPath" }
        $file = Get-Item -LiteralPath $full -Force
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Referenced asset is a reparse point: $AssetPath" }
        $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        if (-not [string]::IsNullOrEmpty($ExpectedSha256) -and $actual -cne $ExpectedSha256.ToLowerInvariant()) {
            throw ("Referenced asset SHA-256 mismatch for '{0}': expected {1}, observed {2}." -f $AssetPath,$ExpectedSha256.ToLowerInvariant(),$actual)
        }
        $item.asset_sha256 = $actual
        $item.asset_bytes = [long]$file.Length
    }
    return $item
}

function ConvertFrom-SharnouSpp {
    param(
        [Parameter(Mandatory=$true)][string]$Source,
        [Parameter(Mandatory=$true)][string]$ProjectRoot,
        [Parameter(Mandatory=$true)][string]$ProjectId,
        [switch]$VerifyAssets
    )
    $sourceFull = [IO.Path]::GetFullPath($Source)
    $rootFull = [IO.Path]::GetFullPath($ProjectRoot).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
    $prefix = $rootFull + [IO.Path]::DirectorySeparatorChar
    if (-not $sourceFull.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'SPP source must be inside ProjectRoot.' }
    Assert-SharnouNoReparsePath -Root $rootFull -TargetPath $sourceFull -RequireLeaf
    $sourceBytes = [IO.File]::ReadAllBytes($sourceFull)
    if ($sourceBytes.Length -gt 1048576) { throw 'SPP source exceeds the 1 MiB limit.' }
    if ($sourceBytes.Length -ge 3 -and $sourceBytes[0] -eq 0xEF -and $sourceBytes[1] -eq 0xBB -and $sourceBytes[2] -eq 0xBF) { throw 'SPP UTF-8 BOM is not accepted.' }
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    try { $sourceText = $utf8.GetString($sourceBytes) } catch { throw 'SPP source is not valid UTF-8.' }
    $relativeSource = $sourceFull.Substring($prefix.Length).Replace('\','/')
    Assert-SharnouRelativePath -Path $relativeSource -Context 'SPP source path'
    $sourceHash = (Get-FileHash -LiteralPath $sourceFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $tokens = Read-SharnouSppTokens -Text $sourceText
    $commands = [System.Collections.Generic.List[object]]::new()
    $cursor = 0
    $bound = $false
    $culture = [Globalization.CultureInfo]::InvariantCulture
    while ($cursor -lt $tokens.Count) {
        $op = [string]$tokens[$cursor].Value
        $lineNo = [int]$tokens[$cursor].Line
        $cursor++
        $args = [System.Collections.Generic.List[object]]::new()
        while ($cursor -lt $tokens.Count -and $tokens[$cursor].Line -eq $lineNo) { $args.Add($tokens[$cursor]); $cursor++ }
        $values = @($args | ForEach-Object { [string]$_.Value })
        if (-not $bound -and $commands.Count -eq 0 -and $op -cne 'project_bind') { throw ("Line {0}: first SPP operation must be project_bind." -f $lineNo) }
        switch -CaseSensitive ($op) {
            'project_bind' {
                if ($bound) { throw ("Line {0}: project_bind may appear only once." -f $lineNo) }
                if ($values.Count -ne 1 -or $values[0] -cne $ProjectId) { throw ("Line {0}: project_bind must match canonical project id '{1}'." -f $lineNo,$ProjectId) }
                $bound = $true
                $commands.Add([ordered]@{ op='project_bind'; project=$values[0]; line=$lineNo })
            }
            'generate_content' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9 _/-]{0,95}$' -or $values[0] -match '(^|/)\.\.?(/|$)') { throw ("Line {0}: invalid generate_content domain." -f $lineNo) }
                $commands.Add([ordered]@{ op='generate_content'; domain=$values[0]; line=$lineNo })
            }
            'actor_spawn' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') { throw ("Line {0}: actor_spawn requires one valid actor id." -f $lineNo) }
                $commands.Add([ordered]@{ op='actor_spawn'; actor=$values[0]; line=$lineNo })
            }
            'set_pos' {
                if ($values.Count -ne 3) { throw ("Line {0}: set_pos requires exactly x y z." -f $lineNo) }
                $coords = [System.Collections.Generic.List[double]]::new()
                foreach ($value in $values) {
                    [double]$number = 0
                    if (-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,$culture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number) -or [math]::Abs($number) -gt 1000000) {
                        throw ("Line {0}: invalid or out-of-range coordinate '{1}'." -f $lineNo,$value)
                    }
                    $coords.Add($number)
                }
                $commands.Add([ordered]@{ op='set_pos'; x=$coords[0]; y=$coords[1]; z=$coords[2]; line=$lineNo })
            }
            'bind_mesh' {
                if ($values.Count -ne 1 -or $values[0] -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$') { throw ("Line {0}: bind_mesh requires one valid mesh id." -f $lineNo) }
                $commands.Add([ordered]@{ op='bind_mesh'; mesh=$values[0]; line=$lineNo })
            }
            'texture_asset' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_asset requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_asset path'
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_asset' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            'texture_avif' {
                if ($values.Count -ne 1) { throw ("Line {0}: texture_avif requires one relative asset path." -f $lineNo) }
                Assert-SharnouRelativePath -Path $values[0] -Context 'texture_avif path'
                if ([IO.Path]::GetExtension($values[0]) -cne '.avif') { throw ("Line {0}: texture_avif requires a .avif asset." -f $lineNo) }
                $commands.Add((New-SharnouAssetCommand -Operation 'texture_avif' -AssetPath $values[0] -Root $rootFull -Line $lineNo -VerifyAssets:$VerifyAssets))
            }
            default { throw ("Line {0}: unknown SPP operation '{1}'." -f $lineNo,$op) }
        }
        if ($commands.Count -gt 10000) { throw 'SPP command count exceeds 10,000.' }
    }
    if (-not $bound) { throw 'SPP source must contain project_bind for its canonical project.' }
    return [ordered]@{
        schema='sharnou-bytecode/1'
        project_id=$ProjectId
        source=[ordered]@{ path=$relativeSource; sha256=$sourceHash }
        commands=@($commands.ToArray())
    }
}

function Write-SharnouAtomicUtf8 {
    param([string]$Path,[string]$Text)
    $full = [IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $temp = Join-Path $dir ('.' + [IO.Path]::GetFileName($full) + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($temp,$Text,$utf8)
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $backup = $temp + '.backup'
            [IO.File]::Replace($temp,$full,$backup)
            if (Test-Path -LiteralPath $backup -PathType Leaf) { [IO.File]::Delete($backup) }
        } else {
            [IO.File]::Move($temp,$full)
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) }
    }
}

function ConvertTo-SharnouBytecodeFile {
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    $json = ConvertTo-Json -InputObject $doc -Depth 16 -Compress
    Write-SharnouAtomicUtf8 -Path $Output -Text $json
    return [pscustomobject]@{
        schema=$doc.schema
        project_id=$doc.project_id
        command_count=$doc.commands.Count
        source_path=$doc.source.path
        source_sha256=$doc.source.sha256
        output_sha256=(Get-FileHash -LiteralPath $Output -Algorithm SHA256).Hash.ToLowerInvariant()
        output_bytes=[long](Get-Item -LiteralPath $Output).Length
    }
}

function ConvertFrom-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$InputPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull.Equals($outputFull,[StringComparison]::OrdinalIgnoreCase)) { throw 'Migration output must not overwrite the original source.' }
    if (-not (Test-Path -LiteralPath $inputFull -PathType Leaf)) { throw 'Legacy v1 input file does not exist.' }
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $legacy = Read-SharnouJsonFile -Path $inputFull
    if ($legacy -isnot [System.Collections.IDictionary] -or $legacy.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }

    # Two exact historical Honour War v1 profiles have been recovered from
    # Git history. No generic v1 field coercion is permitted.
    if ($legacy.ContainsKey('forbidden_active_dependencies')) {
        $profile = 'honour-war-v1-ide-protocol/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Allowed @('schema','project','ide','engine','forbidden_active_dependencies','content_pipeline') -Context 'v1 IDE protocol'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_repository','runtime_relative') -Allowed @('id','source_repository','runtime_relative') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine' -or $legacy.engine.source_repository -cne 'https://github.com/Sharnou/Honour-War') { throw 'Historical v1 Engine project-repository identity mismatch.' }
        Assert-SharnouRelativePath -Path $legacy.engine.runtime_relative -Context 'v1 engine.runtime_relative'
        Assert-SharnouStringArray -Value $legacy.forbidden_active_dependencies -Context 'v1 forbidden_active_dependencies' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.content_pipeline -Context 'v1 content_pipeline' -MaxItems 128
        $projectRepository = [string]$legacy.engine.source_repository
        $runtimeCandidates = @([string]$legacy.engine.runtime_relative)
        $runtimeArgs = @()
        $sourceRoot = $null
        $movement = $null
        $commandExamples = @()
        $contentPipeline = @($legacy.content_pipeline)
        $forbidden = @($legacy.forbidden_active_dependencies)
        $legacyMode = 'LEGACY_V1_IDE_PROTOCOL'
        $nativeCppNote = ''
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_repository -> canonical_identity.repository','engine.runtime_relative -> engine.runtime_candidates[0]','forbidden_active_dependencies -> build_policy.forbidden','content_pipeline -> authoring.content_pipeline')
        $defaults = @('canonical_identity.canonical=true','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.name=Sharnou Engine','engine.mode=exclusive-runtime','engine.required_runtime_args=[]','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.network_downloads=false','build_policy.external_tool_bootstrap=false','build_policy.external_ide_authoring=false')
    } elseif ($legacy.ContainsKey('forbidden_project_dependencies')) {
        $profile = 'honour-war-v1-project-manifest/1'
        Assert-SharnouKeys -Object $legacy -Required @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Allowed @('schema','project','ide','engine','authoring','forbidden_project_dependencies','build_policy') -Context 'v1 project manifest'
        Assert-SharnouKeys -Object $legacy.engine -Required @('id','source_root','runtime_candidates','required_runtime_args') -Allowed @('id','source_root','runtime_candidates','required_runtime_args') -Context 'v1 Engine'
        Assert-SharnouKeys -Object $legacy.ide -Required @('id','repository','mode') -Allowed @('id','repository','mode') -Context 'v1 IDE'
        Assert-SharnouKeys -Object $legacy.authoring -Required @('movement','command_examples','content_pipeline') -Allowed @('movement','command_examples','content_pipeline') -Context 'v1 authoring'
        Assert-SharnouKeys -Object $legacy.build_policy -Required @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Allowed @('mode','network_downloads','external_tool_bootstrap','native_cpp_rebuild_note') -Context 'v1 build policy'
        if ($legacy.project.id -cne 'honour-war' -or $legacy.project.name -cne 'Honour War') { throw 'No approved migration identity map exists for this v1 project.' }
        if ($legacy.ide.id -cne 'Sharnou-IDE' -or $legacy.ide.repository -cne 'https://github.com/Sharnou/Sharnou-IDE' -or $legacy.ide.mode -cne 'authoritative') { throw 'Historical v1 IDE identity mismatch.' }
        if ($legacy.engine.id -cne 'SharnouEngine') { throw 'Historical v1 Engine identity mismatch.' }
        if ($legacy.build_policy.network_downloads -isnot [bool] -or $legacy.build_policy.network_downloads -or $legacy.build_policy.external_tool_bootstrap -isnot [bool] -or $legacy.build_policy.external_tool_bootstrap) { throw 'Historical v1 policy cannot enable downloads or external tool bootstrap.' }
        Assert-SharnouRelativePath -Path $legacy.engine.source_root -Context 'v1 engine.source_root'
        Assert-SharnouStringArray -Value $legacy.engine.runtime_candidates -Context 'v1 engine.runtime_candidates' -MaxItems 16
        if ($legacy.engine.runtime_candidates.Count -eq 0) { throw 'Historical v1 runtime_candidates must not be empty.' }
        foreach ($candidate in $legacy.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'v1 engine.runtime_candidates' }
        Assert-SharnouStringArray -Value $legacy.engine.required_runtime_args -Context 'v1 engine.required_runtime_args' -MaxItems 64
        Assert-SharnouString -Value $legacy.authoring.movement -Context 'v1 authoring.movement'
        Assert-SharnouStringArray -Value $legacy.authoring.command_examples -Context 'v1 authoring.command_examples' -MaxItems 64
        Assert-SharnouStringArray -Value $legacy.authoring.content_pipeline -Context 'v1 authoring.content_pipeline' -MaxItems 128
        Assert-SharnouStringArray -Value $legacy.forbidden_project_dependencies -Context 'v1 forbidden_project_dependencies' -MaxItems 64
        Assert-SharnouString -Value $legacy.build_policy.mode -Context 'v1 build_policy.mode'
        Assert-SharnouString -Value $legacy.build_policy.native_cpp_rebuild_note -Context 'v1 build_policy.native_cpp_rebuild_note' -MaxLength 512
        $projectRepository = 'https://github.com/Sharnou/Honour-War'
        $runtimeCandidates = @($legacy.engine.runtime_candidates)
        $runtimeArgs = @($legacy.engine.required_runtime_args)
        $sourceRoot = [string]$legacy.engine.source_root
        $movement = [string]$legacy.authoring.movement
        $commandExamples = @($legacy.authoring.command_examples)
        $contentPipeline = @($legacy.authoring.content_pipeline)
        $forbidden = @($legacy.forbidden_project_dependencies)
        $legacyMode = [string]$legacy.build_policy.mode
        $nativeCppNote = [string]$legacy.build_policy.native_cpp_rebuild_note
        $mapped = @('project -> project and canonical_identity','ide -> ide','engine.source_root -> engine.source_root','engine.runtime_candidates -> engine.runtime_candidates','engine.required_runtime_args -> engine.required_runtime_args','authoring.movement -> movement','authoring.command_examples -> authoring.command_examples','authoring.content_pipeline -> authoring.content_pipeline','forbidden_project_dependencies -> build_policy.forbidden','build_policy.mode -> build_policy.legacy_mode','build_policy.native_cpp_rebuild_note -> build_policy.native_cpp_rebuild_note')
        $defaults = @('canonical_identity.repository=https://github.com/Sharnou/Honour-War','canonical_identity.canonical=true','engine.name=Sharnou Engine','engine.repository=https://github.com/Sharnou/Sharnou-Engine','engine.mode=exclusive-runtime','asset_format_policy.preserve_original_sources=true','asset_format_policy.source_asset_intake=LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY','asset_format_policy.unknown_input=preserve-for-inspection-only','asset_format_policy.glTF_ktx2_extension=KHR_texture_basisu','asset_format_policy.conditional_source_model_intake=[.fbx,.obj]','asset_format_policy.qualified_fbx_obj_importer_currently_established=false','asset_format_policy.silent_conversion=false','build_policy.external_ide_authoring=false')
    } else {
        throw 'Unrecognized sharnou-project/1 profile. No fields were coerced or discarded.'
    }

    if ($legacy.project.id -cne 'honour-war' -or $projectRepository -cne 'https://github.com/Sharnou/Honour-War') { throw 'The recovered v1 adapters are limited to canonical Honour War.' }
    $forbiddenUnique = [System.Collections.Generic.List[string]]::new()
    $forbiddenSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $forbidden) { if ($forbiddenSet.Add([string]$entry)) { $forbiddenUnique.Add([string]$entry) } }

    $v2 = [ordered]@{
        schema='sharnou-project/2'
        canonical_identity=[ordered]@{ project_id=[string]$legacy.project.id; project_name=[string]$legacy.project.name; repository=$projectRepository; canonical=$true }
        project=[ordered]@{ id=[string]$legacy.project.id; name=[string]$legacy.project.name; genre=[string]$legacy.project.genre }
        ide=[ordered]@{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE'; mode='authoritative' }
        engine=[ordered]@{ id='SharnouEngine'; name='Sharnou Engine'; repository='https://github.com/Sharnou/Sharnou-Engine'; mode='exclusive-runtime'; runtime_candidates=@($runtimeCandidates) }
        asset_format_policy=[ordered]@{
            preserve_original_sources=$true
            source_asset_intake='LEGACY_V1_PRESERVED_FOR_INSPECTION_ONLY'
            unknown_input='preserve-for-inspection-only'
            glTF_ktx2_extension='KHR_texture_basisu'
            conditional_source_model_intake=@('.fbx','.obj')
            source_model_adapter_requirement='REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established=$false
            silent_conversion=$false
        }
        build_policy=[ordered]@{
            network_downloads=$false
            external_tool_bootstrap=$false
            external_ide_authoring=$false
            forbidden=@($forbiddenUnique.ToArray())
            legacy_mode=$legacyMode
            compiler_installation='UNSPECIFIED_IN_V1'
            runtime_policy='UNSPECIFIED_IN_V1'
        }
        project_schema_compatibility=[ordered]@{
            canonical_new_project_schema='sharnou-project/2'
            legacy_import_schema='sharnou-project/1'
            legacy_migration='EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original=$true
            reject_unknown_major_versions=$true
            silent_coercion=$false
            bytecode_schema='sharnou-bytecode/1'
            bytecode_is_separate_contract=$true
            migration_implementation_status='MAPPED_HISTORICAL_V1_PROFILE'
        }
    }
    if ($null -ne $sourceRoot) { $v2.engine['source_root'] = $sourceRoot }
    if ($runtimeArgs.Count -gt 0) { $v2.engine['required_runtime_args'] = @($runtimeArgs) }
    if (-not [string]::IsNullOrWhiteSpace($movement)) { $v2['movement'] = $movement }
    if ($commandExamples.Count -gt 0 -or $profile -eq 'honour-war-v1-ide-protocol/1') {
        $v2['authoring'] = [ordered]@{ content_pipeline=@($contentPipeline) }
        if ($commandExamples.Count -gt 0) { $v2.authoring['command_examples']=@($commandExamples) }
    }
    if (-not [string]::IsNullOrWhiteSpace($nativeCppNote)) { $v2.build_policy['native_cpp_rebuild_note']=$nativeCppNote }

    [void](Test-SharnouProjectDocument -Document $v2)
    $json = ConvertTo-Json -InputObject $v2 -Depth 24 -Compress
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed before migration output publication.' }
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    if ((Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHash) { throw 'Legacy source bytes changed during migration output publication.' }

    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-honour-war-adapters/2'
        profile=$profile
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@($mapped)
        defaults=@($defaults)
        diagnostics=@(
            'Historical authoring pipeline is preserved as metadata and does not qualify or enable an FBX/OBJ importer.',
            'The recovered v1 profiles contain no authoritative per-asset SHA-256 manifest.'
        )
        original_preserved=$true
    }
}

