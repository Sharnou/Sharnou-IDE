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
    $topAllowed = @('schema','canonical_identity','project','ide','engine','asset_format_policy','build_policy','movement','automation','generation','launch_contract','project_schema_compatibility')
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

    Assert-SharnouKeys -Object $Document.engine -Required @('id','repository') -Allowed @('id','repository','name','mode','runtime_candidates') -Context 'engine'
    if ($Document.engine.id -cne 'SharnouEngine' -or $Document.engine.repository -cne 'https://github.com/Sharnou/Sharnou-Engine') { throw 'Engine identity/repository mismatch.' }
    if ($Document.engine.ContainsKey('name')) { Assert-SharnouString -Value $Document.engine.name -Context 'engine.name' }
    if ($Document.engine.ContainsKey('mode')) { Assert-SharnouString -Value $Document.engine.mode -Context 'engine.mode' }
    if ($Document.engine.ContainsKey('runtime_candidates')) {
        Assert-SharnouStringArray -Value $Document.engine.runtime_candidates -Context 'engine.runtime_candidates' -MaxItems 16
        foreach ($candidate in $Document.engine.runtime_candidates) { Assert-SharnouRelativePath -Path $candidate -Context 'engine.runtime_candidates' }
    }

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

    $buildAllowed = @('network_downloads','external_tool_bootstrap','external_ide_authoring','forbidden')
    Assert-SharnouKeys -Object $Document.build_policy -Required @('network_downloads','external_tool_bootstrap','forbidden') -Allowed $buildAllowed -Context 'build_policy'
    foreach ($flag in @('network_downloads','external_tool_bootstrap','external_ide_authoring')) {
        if ($Document.build_policy.ContainsKey($flag) -and ($Document.build_policy[$flag] -isnot [bool] -or $Document.build_policy[$flag])) {
            throw ('build_policy.{0} must be false.' -f $flag)
        }
    }
    Assert-SharnouStringArray -Value $Document.build_policy.forbidden -Context 'build_policy.forbidden' -MaxItems 64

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
    param([string]$Operation,[string]$AssetPath,[string]$Root,[int]$Line,[switch]$VerifyAssets)
    $full = [IO.Path]::GetFullPath((Join-Path $Root ($AssetPath.Replace('/',[IO.Path]::DirectorySeparatorChar))))
    $prefix = $Root.TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw "Asset path escapes the project root: $AssetPath" }
    Assert-SharnouNoReparsePath -Root $Root -TargetPath $full
    $item = [ordered]@{ op=$Operation; asset=$AssetPath; line=$Line }
    if ($VerifyAssets) {
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Referenced asset is missing: $AssetPath" }
        $file = Get-Item -LiteralPath $full -Force
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Referenced asset is a reparse point: $AssetPath" }
        $item.asset_sha256 = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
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

function Test-SharnouBytecodeDocument {
    param([Parameter(Mandatory=$true)]$Document)
    if ($Document -isnot [System.Collections.IDictionary]) { throw 'Bytecode root must be an object.' }
    foreach ($key in @('schema','project_id','source','commands')) {
        if (-not $Document.Contains($key)) { throw ("Bytecode is missing required property '{0}'." -f $key) }
    }
    foreach ($key in $Document.Keys) {
        if (@('schema','project_id','source','commands') -cnotcontains [string]$key) { throw ("Bytecode contains unknown property '{0}'." -f $key) }
    }
    if ($Document.schema -cne 'sharnou-bytecode/1') { throw 'Unsupported bytecode schema.' }
    if ($Document.project_id -isnot [string] -or $Document.project_id -notmatch '^[a-z0-9][a-z0-9-]{0,63}
    param([string]$Source,[string]$ProjectRoot,[string]$ProjectId,[string]$Output,[switch]$VerifyAssets)
    $doc = ConvertFrom-SharnouSpp -Source $Source -ProjectRoot $ProjectRoot -ProjectId $ProjectId -VerifyAssets:$VerifyAssets
    [void](Test-SharnouBytecodeDocument -Document $doc)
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
    param([Parameter(Mandatory=$true)][string]$InputPath,[Parameter(Mandatory=$true)][string]$OutputPath)
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull -eq $outputFull) { throw 'Migration output must not overwrite the original source.' }
    $doc = Read-SharnouJsonFile -Path $inputFull
    if ($doc -isnot [System.Collections.IDictionary] -or $doc.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }
    # Supported legacy profile is schema-label-only. Structural remapping is
    # deliberately rejected until an authoritative legacy source fixture exists.
    $doc['schema'] = 'sharnou-project/2'
    [void](Test-SharnouProjectDocument -Document $doc)
    $json = ConvertTo-Json -InputObject $doc -Depth 20 -Compress
    $utf8 = [Text.UTF8Encoding]::new($false)
    $bytes = $utf8.GetBytes($json)
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-schema-label-only/1'
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@('schema')
        defaults=@()
        diagnostics=@()
        original_preserved=(Test-Path -LiteralPath $inputFull -PathType Leaf)
    }
}
) { throw 'Bytecode project_id is invalid.' }
    if ($Document.source -isnot [System.Collections.IDictionary]) { throw 'Bytecode source must be an object.' }
    if (-not $Document.source.Contains('path') -or -not $Document.source.Contains('sha256') -or $Document.source.Count -ne 2) {
        throw 'Bytecode source object must contain only path and sha256.'
    }
    Assert-SharnouRelativePath -Path $Document.source.path -Context 'bytecode source path'
    if ($Document.source.sha256 -isnot [string] -or $Document.source.sha256 -notmatch '^[a-f0-9]{64}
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
    param([Parameter(Mandatory=$true)][string]$InputPath,[Parameter(Mandatory=$true)][string]$OutputPath)
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull -eq $outputFull) { throw 'Migration output must not overwrite the original source.' }
    $doc = Read-SharnouJsonFile -Path $inputFull
    if ($doc -isnot [System.Collections.IDictionary] -or $doc.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }
    # Supported legacy profile is schema-label-only. Structural remapping is
    # deliberately rejected until an authoritative legacy source fixture exists.
    $doc['schema'] = 'sharnou-project/2'
    [void](Test-SharnouProjectDocument -Document $doc)
    $json = ConvertTo-Json -InputObject $doc -Depth 20 -Compress
    $utf8 = [Text.UTF8Encoding]::new($false)
    $bytes = $utf8.GetBytes($json)
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-schema-label-only/1'
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@('schema')
        defaults=@()
        diagnostics=@()
        original_preserved=(Test-Path -LiteralPath $inputFull -PathType Leaf)
    }
}
) { throw 'Bytecode source SHA-256 is invalid.' }
    if ($Document.commands -isnot [array] -or $Document.commands.Count -gt 10000) { throw 'Bytecode commands must be an array with at most 10,000 entries.' }
    foreach ($command in $Document.commands) {
        if ($command -isnot [System.Collections.IDictionary] -or -not $command.Contains('op') -or -not $command.Contains('line')) {
            throw 'Every bytecode command must be an object with op and line.'
        }
        if ($command.line -isnot [int] -and $command.line -isnot [long] -and $command.line -isnot [decimal]) { throw 'Bytecode command line must be an integer.' }
        if ([decimal]$command.line -lt 1 -or [decimal]::Truncate([decimal]$command.line) -ne [decimal]$command.line) { throw 'Bytecode command line must be a positive integer.' }
        $expected = switch -CaseSensitive ([string]$command.op) {
            'project_bind' { @('op','project','line') }
            'generate_content' { @('op','domain','line') }
            'actor_spawn' { @('op','actor','line') }
            'set_pos' { @('op','x','y','z','line') }
            'bind_mesh' { @('op','mesh','line') }
            'texture_asset' { if ($command.Contains('asset_sha256')) { @('op','asset','line','asset_sha256','asset_bytes') } else { @('op','asset','line') } }
            'texture_avif' { if ($command.Contains('asset_sha256')) { @('op','asset','line','asset_sha256','asset_bytes') } else { @('op','asset','line') } }
            default { throw ("Bytecode contains unsupported operation '{0}'." -f $command.op) }
        }
        if ($command.Count -ne $expected.Count) { throw ("Bytecode operation '{0}' contains missing or unknown properties." -f $command.op) }
        foreach ($key in $command.Keys) {
            if ($expected -cnotcontains [string]$key) { throw ("Bytecode operation '{0}' contains unknown property '{1}'." -f $command.op,$key) }
        }
        switch -CaseSensitive ([string]$command.op) {
            'project_bind' { if ($command.project -cne $Document.project_id) { throw 'Bytecode project binding mismatch.' } }
            'generate_content' { Assert-SharnouString -Value $command.domain -Context 'bytecode domain' -MaxLength 96 }
            'actor_spawn' { Assert-SharnouString -Value $command.actor -Context 'bytecode actor' -MaxLength 64 }
            'set_pos' {
                foreach ($axis in @('x','y','z')) {
                    $value = [double]$command[$axis]
                    if ([double]::IsNaN($value) -or [double]::IsInfinity($value) -or [math]::Abs($value) -gt 1000000) { throw 'Bytecode coordinate is non-finite or outside the allowed range.' }
                }
            }
            'bind_mesh' { Assert-SharnouString -Value $command.mesh -Context 'bytecode mesh' -MaxLength 128 }
            { $_ -in @('texture_asset','texture_avif') } {
                Assert-SharnouRelativePath -Path $command.asset -Context 'bytecode asset path'
                if ($command.op -ceq 'texture_avif' -and [IO.Path]::GetExtension($command.asset) -cne '.avif') { throw 'Bytecode texture_avif asset must use .avif.' }
                if ($command.Contains('asset_sha256')) {
                    if ($command.asset_sha256 -isnot [string] -or $command.asset_sha256 -notmatch '^[a-f0-9]{64}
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
    param([Parameter(Mandatory=$true)][string]$InputPath,[Parameter(Mandatory=$true)][string]$OutputPath)
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull -eq $outputFull) { throw 'Migration output must not overwrite the original source.' }
    $doc = Read-SharnouJsonFile -Path $inputFull
    if ($doc -isnot [System.Collections.IDictionary] -or $doc.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }
    # Supported legacy profile is schema-label-only. Structural remapping is
    # deliberately rejected until an authoritative legacy source fixture exists.
    $doc['schema'] = 'sharnou-project/2'
    [void](Test-SharnouProjectDocument -Document $doc)
    $json = ConvertTo-Json -InputObject $doc -Depth 20 -Compress
    $utf8 = [Text.UTF8Encoding]::new($false)
    $bytes = $utf8.GetBytes($json)
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-schema-label-only/1'
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@('schema')
        defaults=@()
        diagnostics=@()
        original_preserved=(Test-Path -LiteralPath $inputFull -PathType Leaf)
    }
}
) { throw 'Bytecode asset SHA-256 is invalid.' }
                    if ($command.asset_bytes -isnot [long] -and $command.asset_bytes -isnot [int] -and $command.asset_bytes -isnot [decimal]) { throw 'Bytecode asset byte length is invalid.' }
                    if ([decimal]$command.asset_bytes -lt 0 -or [decimal]::Truncate([decimal]$command.asset_bytes) -ne [decimal]$command.asset_bytes) { throw 'Bytecode asset byte length must be a non-negative integer.' }
                }
            }
        }
    }
    return $true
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
    param([Parameter(Mandatory=$true)][string]$InputPath,[Parameter(Mandatory=$true)][string]$OutputPath)
    $inputFull = [IO.Path]::GetFullPath($InputPath)
    $outputFull = [IO.Path]::GetFullPath($OutputPath)
    if ($inputFull -eq $outputFull) { throw 'Migration output must not overwrite the original source.' }
    $doc = Read-SharnouJsonFile -Path $inputFull
    if ($doc -isnot [System.Collections.IDictionary] -or $doc.schema -cne 'sharnou-project/1') { throw 'Migration accepts only sharnou-project/1.' }
    # Supported legacy profile is schema-label-only. Structural remapping is
    # deliberately rejected until an authoritative legacy source fixture exists.
    $doc['schema'] = 'sharnou-project/2'
    [void](Test-SharnouProjectDocument -Document $doc)
    $json = ConvertTo-Json -InputObject $doc -Depth 20 -Compress
    $utf8 = [Text.UTF8Encoding]::new($false)
    $bytes = $utf8.GetBytes($json)
    $sourceHash = (Get-FileHash -LiteralPath $inputFull -Algorithm SHA256).Hash.ToLowerInvariant()
    $outputHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)).Replace('-','').ToLowerInvariant()
    Write-SharnouAtomicUtf8 -Path $outputFull -Text $json
    return [ordered]@{
        schema='sharnou-project-migration-receipt/1'
        migration='sharnou-project/1-to-sharnou-project/2-schema-label-only/1'
        source_sha256=$sourceHash
        output_sha256=$outputHash
        mapped_fields=@('schema')
        defaults=@()
        diagnostics=@()
        original_preserved=(Test-Path -LiteralPath $inputFull -PathType Leaf)
    }
}
