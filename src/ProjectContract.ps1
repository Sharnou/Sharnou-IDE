. (Join-Path $PSScriptRoot 'StrictJson.ps1')

Set-StrictMode -Version Latest

$script:SharnouProjectSchemaV2 = 'sharnou-project/2'
$script:SharnouProjectSchemaV1 = 'sharnou-project/1'
$script:SharnouProjectMigrationVersion = 'sies-ide-0.3.1'
$script:SharnouIdeRepository = 'https://github.com/Sharnou/Sharnou-IDE'
$script:SharnouEngineRepository = 'https://github.com/Sharnou/Sharnou-Engine'
$script:SharnouHonourWarRepository = 'https://github.com/Sharnou/Honour-War'

function Assert-SharnouJsonObject {
    param(
        [Parameter(Mandatory = $true)][object] $Value,
        [Parameter(Mandatory = $true)][string] $Label
    )
    if (-not ($Value -is [System.Collections.IDictionary])) {
        throw ("{0} must be a JSON object." -f $Label)
    }
}

function Assert-SharnouAllowedFields {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.Dictionary[string, object]] $Value,
        [Parameter(Mandatory = $true)][string[]] $Allowed,
        [Parameter(Mandatory = $true)][string] $Label
    )
    foreach ($key in $Value.Keys) {
        if (-not ($Allowed -ccontains [string]$key)) {
            throw ("{0} contains unsupported field '{1}'." -f $Label, $key)
        }
    }
}

function Assert-SharnouRequiredFields {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.Dictionary[string, object]] $Value,
        [Parameter(Mandatory = $true)][string[]] $Required,
        [Parameter(Mandatory = $true)][string] $Label
    )
    foreach ($name in $Required) {
        if (-not $Value.ContainsKey($name)) {
            throw ("{0} is missing required field '{1}'." -f $Label, $name)
        }
    }
}

function Get-SharnouRequiredString {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.Dictionary[string, object]] $Value,
        [Parameter(Mandatory = $true)][string] $Name,
        [Parameter(Mandatory = $true)][string] $Label
    )
    if (-not $Value.ContainsKey($Name)) {
        throw ("{0}.{1} is required." -f $Label, $Name)
    }
    $item = $Value[$Name]
    if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$item)) {
        throw ("{0}.{1} must be a non-empty string." -f $Label, $Name)
    }
    return [string]$item
}

function Assert-SharnouBoolean {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.Dictionary[string, object]] $Value,
        [Parameter(Mandatory = $true)][string] $Name,
        [Parameter(Mandatory = $true)][bool] $Expected,
        [Parameter(Mandatory = $true)][string] $Label
    )
    if (-not $Value.ContainsKey($Name) -or $Value[$Name] -isnot [bool] -or [bool]$Value[$Name] -ne $Expected) {
        throw ("{0}.{1} must be boolean {2}." -f $Label, $Name, $Expected.ToString().ToLowerInvariant())
    }
}

function Get-SharnouStringArray {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.Dictionary[string, object]] $Value,
        [Parameter(Mandatory = $true)][string] $Name,
        [Parameter(Mandatory = $true)][string] $Label
    )
    if (-not $Value.ContainsKey($Name)) {
        throw ("{0}.{1} is required." -f $Label, $Name)
    }
    $items = $Value[$Name]
    if ($items -isnot [System.Array]) {
        throw ("{0}.{1} must be an array." -f $Label, $Name)
    }
    foreach ($item in $items) {
        if ($item -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$item)) {
            throw ("{0}.{1} must contain only non-empty strings." -f $Label, $Name)
        }
    }
    return ,([string[]]$items)
}

function Assert-SharnouExactStringArray {
    param(
        [Parameter(Mandatory = $true)][System.Collections.Generic.Dictionary[string, object]] $Value,
        [Parameter(Mandatory = $true)][string] $Name,
        [Parameter(Mandatory = $true)][string[]] $Expected,
        [Parameter(Mandatory = $true)][string] $Label
    )
    $actual = Get-SharnouStringArray -Value $Value -Name $Name -Label $Label
    if ($actual.Count -ne $Expected.Count) {
        throw ("{0}.{1} must be exactly [{2}]." -f $Label, $Name, ($Expected -join ', '))
    }
    for ($i = 0; $i -lt $Expected.Count; $i++) {
        if ($actual[$i] -cne $Expected[$i]) {
            throw ("{0}.{1} must be exactly [{2}]." -f $Label, $Name, ($Expected -join ', '))
        }
    }
}

function Assert-SharnouUniqueStringArray {
    param(
        [Parameter(Mandatory = $true)][string[]] $Items,
        [Parameter(Mandatory = $true)][string] $Label
    )
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($item in $Items) {
        if (-not $seen.Add($item)) {
            throw ("{0} contains duplicate value '{1}'." -f $Label, $item)
        }
    }
}

function Get-SharnouCanonicalProjectRoot {
    param([Parameter(Mandatory = $true)][string] $ProjectRoot)

    $root = [IO.Path]::GetFullPath($ProjectRoot)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "Project root does not exist or is not a directory: $root"
    }
    $rootAttributes = [IO.File]::GetAttributes($root)
    if (($rootAttributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "Project root cannot be a symbolic link or reparse point: $root"
    }
    $volumeRoot = [IO.Path]::GetPathRoot($root)
    if ([string]::Equals($root, $volumeRoot, [StringComparison]::OrdinalIgnoreCase)) {
        return $volumeRoot
    }
    return $root.TrimEnd([char[]]@([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar))
}

function Resolve-SharnouProjectRelativePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string] $ProjectRoot,
        [Parameter(Mandatory = $true)][string] $RelativePath,
        [switch] $RequireExistingFile
    )

    if ([string]::IsNullOrWhiteSpace($RelativePath)) {
        throw "Project-relative path must not be empty."
    }
    if ($RelativePath.IndexOf([char]0) -ge 0) {
        throw "Project-relative path contains a NUL character."
    }
    if ([IO.Path]::IsPathRooted($RelativePath) -or
        $RelativePath -match '^[A-Za-z]:' -or
        $RelativePath -match '^[A-Za-z][A-Za-z0-9+.-]*:' -or
        $RelativePath.StartsWith('\\') -or
        $RelativePath.StartsWith('//')) {
        throw ("Rooted, drive-qualified, UNC or URI paths are forbidden: {0}" -f $RelativePath)
    }

    $decoded = [Uri]::UnescapeDataString($RelativePath)
    if ($decoded -match '(^|[\\/])\.\.([\\/]|$)' -or
        $RelativePath -match '(?i)%2f|%5c|%2e|%3a' -or
        $decoded -match '^[A-Za-z]:') {
        throw ("Encoded path traversal or root syntax is forbidden: {0}" -f $RelativePath)
    }

    $segments = @($RelativePath.Replace('\', '/').Split('/'))
    foreach ($segment in $segments) {
        if ([string]::IsNullOrWhiteSpace($segment) -or $segment -eq '.' -or $segment -eq '..') {
            throw ("Non-canonical or traversing path segment in '{0}'." -f $RelativePath)
        }
    }

    $root = Get-SharnouCanonicalProjectRoot -ProjectRoot $ProjectRoot
    $nativeRelative = $RelativePath.Replace('/', [string][IO.Path]::DirectorySeparatorChar)
    $full = [IO.Path]::GetFullPath([IO.Path]::Combine($root, $nativeRelative))
    $separator = [string][IO.Path]::DirectorySeparatorChar
    $prefix = if ($root.EndsWith($separator, [StringComparison]::Ordinal)) { $root } else { $root + $separator }
    if (-not $full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw ("Resolved path escapes the project root: {0}" -f $RelativePath)
    }

    $current = $root
    foreach ($segment in $segments) {
        $current = [IO.Path]::Combine($current, $segment)
        if (Test-Path -LiteralPath $current) {
            $attributes = [IO.File]::GetAttributes($current)
            if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw ("Project-relative path traverses a symbolic link or reparse point: {0}" -f $RelativePath)
            }
        }
    }

    if ($RequireExistingFile -and -not (Test-Path -LiteralPath $full -PathType Leaf)) {
        throw ("Referenced project file does not exist: {0}" -f $RelativePath)
    }
    return $full
}

function Get-SharnouSha256 {
    param([Parameter(Mandatory = $true)][string] $Path)

    $stream = [IO.File]::OpenRead($Path)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($stream)
        return ([BitConverter]::ToString($hash)).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
        $stream.Dispose()
    }
}


function Get-SharnouSha256Bytes {
    param([Parameter(Mandatory = $true)][byte[]] $Bytes)

    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($Bytes)
        return ([BitConverter]::ToString($hash)).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Test-SharnouProjectV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string] $ManifestPath,
        [Parameter(Mandatory = $true)][string] $ProjectRoot,
        [string] $ExpectedProjectId = 'honour-war'
    )

    $root = Get-SharnouCanonicalProjectRoot -ProjectRoot $ProjectRoot
    $manifestFull = [IO.Path]::GetFullPath($ManifestPath)
    $separator = [string][IO.Path]::DirectorySeparatorChar
    $rootPrefix = if ($root.EndsWith($separator, [StringComparison]::Ordinal)) { $root } else { $root + $separator }
    if (-not $manifestFull.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Project manifest must reside inside the project root."
    }
    $manifestRelative = $manifestFull.Substring($rootPrefix.Length).Replace([IO.Path]::DirectorySeparatorChar, '/')
    $manifestFull = Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $manifestRelative -RequireExistingFile
    $manifest = Read-SharnouStrictJson -Path $manifestFull -RequireObjectRoot

    $topAllowed = @(
        'schema','canonical_identity','project','ide','engine','asset_format_policy',
        'build_policy','movement','automation','generation','launch_contract',
        'project_schema_compatibility','migration_metadata'
    )
    Assert-SharnouAllowedFields -Value $manifest -Allowed $topAllowed -Label 'project manifest'
    Assert-SharnouRequiredFields -Value $manifest -Required @(
        'schema','canonical_identity','project','ide','engine','asset_format_policy',
        'build_policy','launch_contract','project_schema_compatibility'
    ) -Label 'project manifest'

    if ((Get-SharnouRequiredString -Value $manifest -Name 'schema' -Label 'project manifest') -cne $script:SharnouProjectSchemaV2) {
        throw "Unsupported project schema. New and saved projects must use sharnou-project/2."
    }

    $identity = $manifest['canonical_identity']
    Assert-SharnouJsonObject -Value $identity -Label 'canonical_identity'
    Assert-SharnouAllowedFields -Value $identity -Allowed @('project_id','project_name','repository','canonical') -Label 'canonical_identity'
    Assert-SharnouRequiredFields -Value $identity -Required @('project_id','project_name','repository','canonical') -Label 'canonical_identity'
    $projectId = Get-SharnouRequiredString -Value $identity -Name 'project_id' -Label 'canonical_identity'
    if ($projectId -cne $ExpectedProjectId) { throw "Project identity does not match the expected project id '$ExpectedProjectId'." }
    if ((Get-SharnouRequiredString -Value $identity -Name 'project_name' -Label 'canonical_identity') -cne 'Honour War') {
        throw "Canonical project name must be Honour War."
    }
    if ((Get-SharnouRequiredString -Value $identity -Name 'repository' -Label 'canonical_identity') -cne $script:SharnouHonourWarRepository) {
        throw "Canonical project repository does not match the approved Honour War repository."
    }
    Assert-SharnouBoolean -Value $identity -Name 'canonical' -Expected $true -Label 'canonical_identity'

    $project = $manifest['project']
    Assert-SharnouJsonObject -Value $project -Label 'project'
    Assert-SharnouAllowedFields -Value $project -Allowed @('id','name','genre') -Label 'project'
    Assert-SharnouRequiredFields -Value $project -Required @('id','name','genre') -Label 'project'
    if ((Get-SharnouRequiredString -Value $project -Name 'id' -Label 'project') -cne $projectId) {
        throw "project.id must match canonical_identity.project_id."
    }
    if ((Get-SharnouRequiredString -Value $project -Name 'name' -Label 'project') -cne 'Honour War') {
        throw "project.name must match the canonical project name."
    }
    [void](Get-SharnouRequiredString -Value $project -Name 'genre' -Label 'project')

    $ide = $manifest['ide']
    Assert-SharnouJsonObject -Value $ide -Label 'ide'
    Assert-SharnouAllowedFields -Value $ide -Allowed @('id','repository','mode') -Label 'ide'
    Assert-SharnouRequiredFields -Value $ide -Required @('id','repository','mode') -Label 'ide'
    if ((Get-SharnouRequiredString -Value $ide -Name 'id' -Label 'ide') -cne 'Sharnou-IDE' -or
        (Get-SharnouRequiredString -Value $ide -Name 'repository' -Label 'ide') -cne $script:SharnouIdeRepository) {
        throw "IDE identity or repository mismatch."
    }
    if ((Get-SharnouRequiredString -Value $ide -Name 'mode' -Label 'ide') -cne 'optional-authoring-client') {
        throw "Sharnou-IDE must remain an optional authoring client."
    }

    $engine = $manifest['engine']
    Assert-SharnouJsonObject -Value $engine -Label 'engine'
    Assert-SharnouAllowedFields -Value $engine -Allowed @('id','name','repository','mode','runtime_candidates') -Label 'engine'
    Assert-SharnouRequiredFields -Value $engine -Required @('id','name','repository','mode','runtime_candidates') -Label 'engine'
    if ((Get-SharnouRequiredString -Value $engine -Name 'id' -Label 'engine') -cne 'SharnouEngine' -or
        (Get-SharnouRequiredString -Value $engine -Name 'repository' -Label 'engine') -cne $script:SharnouEngineRepository) {
        throw "Engine identity or repository mismatch."
    }
    if ((Get-SharnouRequiredString -Value $engine -Name 'mode' -Label 'engine') -cne 'authoritative-game-runtime') {
        throw "SharnouEngine must remain the authoritative game runtime."
    }
    [void](Get-SharnouRequiredString -Value $engine -Name 'name' -Label 'engine')
    $runtimeCandidates = Get-SharnouStringArray -Value $engine -Name 'runtime_candidates' -Label 'engine'
    if ($runtimeCandidates.Count -lt 1) { throw "At least one Engine runtime candidate is required." }
    Assert-SharnouUniqueStringArray -Items $runtimeCandidates -Label 'engine.runtime_candidates'
    foreach ($candidate in $runtimeCandidates) {
        [void](Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $candidate)
    }

    $asset = $manifest['asset_format_policy']
    Assert-SharnouJsonObject -Value $asset -Label 'asset_format_policy'
    Assert-SharnouAllowedFields -Value $asset -Allowed @(
        'source_geometry_formats','source_texture_formats','source_geometry_role','source_texture_role',
        'cooked_runtime_geometry','cooked_runtime_texture','texture_pipeline_stages',
        'runtime_2d_formats','runtime_raster_format','avif_scope','conditional_source_model_intake',
        'source_model_adapter_requirement','qualified_fbx_obj_importer_currently_established',
        'source_asset_intake','unknown_input','preserve_original_sources','silent_conversion',
        'glTF_ktx2_extension'
    ) -Label 'asset_format_policy'
    Assert-SharnouRequiredFields -Value $asset -Required @(
        'source_geometry_formats','source_texture_formats','source_geometry_role','source_texture_role',
        'cooked_runtime_geometry','cooked_runtime_texture','texture_pipeline_stages',
        'runtime_2d_formats','runtime_raster_format','avif_scope','conditional_source_model_intake',
        'source_model_adapter_requirement','qualified_fbx_obj_importer_currently_established',
        'source_asset_intake','unknown_input','preserve_original_sources','silent_conversion',
        'glTF_ktx2_extension'
    ) -Label 'asset_format_policy'

    Assert-SharnouExactStringArray -Value $asset -Name 'source_geometry_formats' -Expected @('.gltf','.glb') -Label 'asset_format_policy'
    Assert-SharnouExactStringArray -Value $asset -Name 'source_texture_formats' -Expected @('.ktx2') -Label 'asset_format_policy'
    Assert-SharnouExactStringArray -Value $asset -Name 'runtime_2d_formats' -Expected @('.avif') -Label 'asset_format_policy'
    Assert-SharnouExactStringArray -Value $asset -Name 'conditional_source_model_intake' -Expected @('.fbx','.obj') -Label 'asset_format_policy'
    Assert-SharnouExactStringArray -Value $asset -Name 'texture_pipeline_stages' -Expected @(
        'CONTAINER_VALIDATION','FORMAT_TRANSCODE_OR_SELECTION','MIP_AND_COLORSPACE_VALIDATION',
        'ENGINE_RESOURCE_CREATION','GPU_UPLOAD'
    ) -Label 'asset_format_policy'
    $avifScope = Get-SharnouStringArray -Value $asset -Name 'avif_scope' -Label 'asset_format_policy'
    if ($avifScope.Count -ne 3 -or @($avifScope) -cnotcontains 'RASTER' -or @($avifScope) -cnotcontains '2D' -or @($avifScope) -cnotcontains 'UI') {
        throw "asset_format_policy.avif_scope must contain RASTER, 2D and UI only."
    }
    if ((Get-SharnouRequiredString -Value $asset -Name 'source_geometry_role' -Label 'asset_format_policy') -cne 'AUTHORED_INTERCHANGE_AND_BOOTSTRAP_INPUT' -or
        (Get-SharnouRequiredString -Value $asset -Name 'source_texture_role' -Label 'asset_format_policy') -cne 'CANONICAL_3D_TEXTURE_INPUT_AND_COOK_CONTAINER' -or
        (Get-SharnouRequiredString -Value $asset -Name 'cooked_runtime_geometry' -Label 'asset_format_policy') -cne 'VERSIONED_SHARNOU_NATIVE_GEOMETRY_PACKAGE' -or
        (Get-SharnouRequiredString -Value $asset -Name 'cooked_runtime_texture' -Label 'asset_format_policy') -cne 'VERSIONED_ENGINE_NATIVE_OR_GPU_NATIVE_COOKED_TEXTURE') {
        throw "Asset source/cooked-runtime boundary does not match the approved contract."
    }
    if ((Get-SharnouRequiredString -Value $asset -Name 'runtime_raster_format' -Label 'asset_format_policy') -cne '.avif' -or
        (Get-SharnouRequiredString -Value $asset -Name 'source_model_adapter_requirement' -Label 'asset_format_policy') -cne 'REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED' -or
        (Get-SharnouRequiredString -Value $asset -Name 'source_asset_intake' -Label 'asset_format_policy') -cne 'registered-format-adapters-only' -or
        (Get-SharnouRequiredString -Value $asset -Name 'unknown_input' -Label 'asset_format_policy') -cne 'preserve-for-inspection-only' -or
        (Get-SharnouRequiredString -Value $asset -Name 'glTF_ktx2_extension' -Label 'asset_format_policy') -cne 'KHR_texture_basisu') {
        throw "Asset intake, unknown-input or KHR_texture_basisu policy mismatch."
    }
    Assert-SharnouBoolean -Value $asset -Name 'qualified_fbx_obj_importer_currently_established' -Expected $false -Label 'asset_format_policy'
    Assert-SharnouBoolean -Value $asset -Name 'preserve_original_sources' -Expected $true -Label 'asset_format_policy'
    Assert-SharnouBoolean -Value $asset -Name 'silent_conversion' -Expected $false -Label 'asset_format_policy'

    $build = $manifest['build_policy']
    Assert-SharnouJsonObject -Value $build -Label 'build_policy'
    Assert-SharnouAllowedFields -Value $build -Allowed @('network_downloads','external_tool_bootstrap','external_ide_authoring','forbidden') -Label 'build_policy'
    Assert-SharnouRequiredFields -Value $build -Required @('network_downloads','external_tool_bootstrap','external_ide_authoring','forbidden') -Label 'build_policy'
    Assert-SharnouBoolean -Value $build -Name 'network_downloads' -Expected $false -Label 'build_policy'
    Assert-SharnouBoolean -Value $build -Name 'external_tool_bootstrap' -Expected $false -Label 'build_policy'
    Assert-SharnouBoolean -Value $build -Name 'external_ide_authoring' -Expected $false -Label 'build_policy'
    $forbidden = Get-SharnouStringArray -Value $build -Name 'forbidden' -Label 'build_policy'
    Assert-SharnouUniqueStringArray -Items $forbidden -Label 'build_policy.forbidden'
    foreach ($requiredTool in @('Visual Studio','MSBuild','Windows SDK','CMake','vcpkg','Unity','Unreal Engine','external programming-tool downloads')) {
        if (@($forbidden) -cnotcontains $requiredTool) {
            throw ("build_policy.forbidden is missing required restriction '{0}'." -f $requiredTool)
        }
    }

    $compat = $manifest['project_schema_compatibility']
    Assert-SharnouJsonObject -Value $compat -Label 'project_schema_compatibility'
    Assert-SharnouAllowedFields -Value $compat -Allowed @(
        'canonical_new_project_schema','legacy_import_schema','legacy_migration',
        'preserve_original','reject_unknown_major_versions','silent_coercion',
        'bytecode_schema','bytecode_is_separate_contract','migration_implementation_status'
    ) -Label 'project_schema_compatibility'
    Assert-SharnouRequiredFields -Value $compat -Required @(
        'canonical_new_project_schema','legacy_import_schema','legacy_migration',
        'preserve_original','reject_unknown_major_versions','silent_coercion',
        'bytecode_schema','bytecode_is_separate_contract','migration_implementation_status'
    ) -Label 'project_schema_compatibility'
    if ((Get-SharnouRequiredString -Value $compat -Name 'canonical_new_project_schema' -Label 'project_schema_compatibility') -cne 'sharnou-project/2' -or
        (Get-SharnouRequiredString -Value $compat -Name 'legacy_import_schema' -Label 'project_schema_compatibility') -cne 'sharnou-project/1' -or
        (Get-SharnouRequiredString -Value $compat -Name 'legacy_migration' -Label 'project_schema_compatibility') -cne 'EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2' -or
        (Get-SharnouRequiredString -Value $compat -Name 'bytecode_schema' -Label 'project_schema_compatibility') -cne 'sharnou-bytecode/1' -or
        (Get-SharnouRequiredString -Value $compat -Name 'migration_implementation_status' -Label 'project_schema_compatibility') -notin @('NOT_QUALIFIED','IMPLEMENTED_NOT_QUALIFIED')) {
        throw "Project schema compatibility policy is unsupported."
    }
    Assert-SharnouBoolean -Value $compat -Name 'preserve_original' -Expected $true -Label 'project_schema_compatibility'
    Assert-SharnouBoolean -Value $compat -Name 'reject_unknown_major_versions' -Expected $true -Label 'project_schema_compatibility'
    Assert-SharnouBoolean -Value $compat -Name 'silent_coercion' -Expected $false -Label 'project_schema_compatibility'
    Assert-SharnouBoolean -Value $compat -Name 'bytecode_is_separate_contract' -Expected $true -Label 'project_schema_compatibility'

    if ($manifest.ContainsKey('movement')) {
        if ($manifest['movement'] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$manifest['movement'])) {
            throw "movement must be a non-empty string when present."
        }
    }

    if ($manifest.ContainsKey('automation')) {
        $automation = $manifest['automation']
        Assert-SharnouJsonObject -Value $automation -Label 'automation'
        Assert-SharnouAllowedFields -Value $automation -Allowed @('automatic_jobs','automatic_legacy_ide_metadata_conversion','automatic_engine_handoff','daily_background_updates') -Label 'automation'
        Assert-SharnouRequiredFields -Value $automation -Required @('automatic_jobs','automatic_legacy_ide_metadata_conversion','automatic_engine_handoff','daily_background_updates') -Label 'automation'
        foreach ($name in @('automatic_jobs','automatic_legacy_ide_metadata_conversion','automatic_engine_handoff','daily_background_updates')) {
            if ($automation[$name] -isnot [bool]) { throw ("automation.{0} must be a boolean." -f $name) }
        }
    }

    if ($manifest.ContainsKey('migration_metadata')) {
        $migrationMetadata = $manifest['migration_metadata']
        Assert-SharnouJsonObject -Value $migrationMetadata -Label 'migration_metadata'
        Assert-SharnouAllowedFields -Value $migrationMetadata -Allowed @('imported_schema','legacy_content_pipeline') -Label 'migration_metadata'
        Assert-SharnouRequiredFields -Value $migrationMetadata -Required @('imported_schema','legacy_content_pipeline') -Label 'migration_metadata'
        if ((Get-SharnouRequiredString -Value $migrationMetadata -Name 'imported_schema' -Label 'migration_metadata') -cne 'sharnou-project/1') {
            throw "migration_metadata.imported_schema is unsupported."
        }
        [void](Get-SharnouStringArray -Value $migrationMetadata -Name 'legacy_content_pipeline' -Label 'migration_metadata')
    }

    if ($manifest.ContainsKey('launch_contract')) {
        $launch = $manifest['launch_contract']
        Assert-SharnouJsonObject -Value $launch -Label 'launch_contract'
        Assert-SharnouAllowedFields -Value $launch -Allowed @(
            'development_entrypoint','direct_engine_launch_required','local_folder_workspace_required',
            'ide_required_for_engine_launch','player_entrypoint','player_entrypoint_requires_engine_or_ide',
            'qualification_status','implementation_gates'
        ) -Label 'launch_contract'
        Assert-SharnouRequiredFields -Value $launch -Required @(
            'development_entrypoint','direct_engine_launch_required','local_folder_workspace_required',
            'ide_required_for_engine_launch','player_entrypoint','player_entrypoint_requires_engine_or_ide',
            'qualification_status','implementation_gates'
        ) -Label 'launch_contract'
        if ((Get-SharnouRequiredString -Value $launch -Name 'development_entrypoint' -Label 'launch_contract') -cne 'SharnouEngine.exe' -or
            (Get-SharnouRequiredString -Value $launch -Name 'player_entrypoint' -Label 'launch_contract') -cne 'HonourWar.exe' -or
            (Get-SharnouRequiredString -Value $launch -Name 'qualification_status' -Label 'launch_contract') -cne 'TARGET_NOT_YET_QUALIFIED') {
            throw "Launch contract target or qualification status mismatch."
        }
        Assert-SharnouBoolean -Value $launch -Name 'direct_engine_launch_required' -Expected $true -Label 'launch_contract'
        Assert-SharnouBoolean -Value $launch -Name 'local_folder_workspace_required' -Expected $true -Label 'launch_contract'
        Assert-SharnouBoolean -Value $launch -Name 'ide_required_for_engine_launch' -Expected $false -Label 'launch_contract'
        Assert-SharnouBoolean -Value $launch -Name 'player_entrypoint_requires_engine_or_ide' -Expected $false -Label 'launch_contract'
        $gates = Get-SharnouStringArray -Value $launch -Name 'implementation_gates' -Label 'launch_contract'
        Assert-SharnouUniqueStringArray -Items $gates -Label 'launch_contract.implementation_gates'
    }

    if ($manifest.ContainsKey('generation')) {
        $generation = $manifest['generation']
        Assert-SharnouJsonObject -Value $generation -Label 'generation'
        Assert-SharnouAllowedFields -Value $generation -Allowed @('mode','source','domains','output') -Label 'generation'
        Assert-SharnouRequiredFields -Value $generation -Required @('mode','source','domains','output') -Label 'generation'
        foreach ($pathField in @('source','output')) {
            $relative = Get-SharnouRequiredString -Value $generation -Name $pathField -Label 'generation'
            [void](Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $relative)
        }
        [void](Get-SharnouRequiredString -Value $generation -Name 'mode' -Label 'generation')
        $domains = Get-SharnouStringArray -Value $generation -Name 'domains' -Label 'generation'
        Assert-SharnouUniqueStringArray -Items $domains -Label 'generation.domains'
    }

    $manifestHash = Get-SharnouSha256 -Path $manifestFull
    return [pscustomobject]@{
        Disposition = 'STATIC_CONTRACT_VALID'
        Schema = $script:SharnouProjectSchemaV2
        ProjectId = $projectId
        ManifestPath = $manifestFull
        ManifestSha256 = $manifestHash
        RuntimeCandidates = $runtimeCandidates
        RuntimeExecutionPerformed = $false
    }
}

function Add-SharnouUniqueListValue {
    param(
        [Parameter(Mandatory = $true)][object] $List,
        [Parameter(Mandatory = $true)][string] $Value
    )
    if ($List -isnot [System.Collections.Generic.List[string]]) {
        throw 'List must be a System.Collections.Generic.List[string].'
    }
    if (-not $List.Contains($Value)) {
        $List.Add($Value)
    }
}

function Convert-SharnouProjectV1ToV2 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string] $ProjectRoot,
        [Parameter(Mandatory = $true)][string] $SourceRelativePath,
        [Parameter(Mandatory = $true)][string] $OutputRelativePath,
        [Parameter(Mandatory = $true)][string] $ReceiptRelativePath
    )

    $root = Get-SharnouCanonicalProjectRoot -ProjectRoot $ProjectRoot
    $sourcePath = Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $SourceRelativePath -RequireExistingFile
    $outputPath = Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $OutputRelativePath
    $receiptPath = Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $ReceiptRelativePath

    if ([string]::Equals($sourcePath, $outputPath, [StringComparison]::OrdinalIgnoreCase) -or
        [string]::Equals($sourcePath, $receiptPath, [StringComparison]::OrdinalIgnoreCase) -or
        [string]::Equals($outputPath, $receiptPath, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Migration source, output and receipt paths must be distinct."
    }
    foreach ($target in @($outputPath, $receiptPath)) {
        if (Test-Path -LiteralPath $target) {
            throw ("Migration refuses to overwrite an existing file: {0}" -f $target)
        }
    }

    $legacy = Read-SharnouStrictJson -Path $sourcePath -RequireObjectRoot
    Assert-SharnouAllowedFields -Value $legacy -Allowed @(
        'schema','canonical_identity','project','ide','engine','forbidden_active_dependencies',
        'ide_migration','visual_format_policy','content_pipeline','movement'
    ) -Label 'legacy sharnou-project/1 document'
    Assert-SharnouRequiredFields -Value $legacy -Required @(
        'schema','canonical_identity','project','ide','engine','forbidden_active_dependencies',
        'ide_migration','visual_format_policy','content_pipeline','movement'
    ) -Label 'legacy sharnou-project/1 document'
    if ((Get-SharnouRequiredString -Value $legacy -Name 'schema' -Label 'legacy project') -cne $script:SharnouProjectSchemaV1) {
        throw "Only sharnou-project/1 can be migrated through this path."
    }

    $identity = $legacy['canonical_identity']
    $project = $legacy['project']
    $oldIde = $legacy['ide']
    $oldEngine = $legacy['engine']
    $oldMigration = $legacy['ide_migration']
    $oldVisual = $legacy['visual_format_policy']
    foreach ($entry in @(
        @{ Value = $identity; Name = 'legacy canonical_identity'; Allowed = @('project_id','project_name','repository') },
        @{ Value = $project; Name = 'legacy project'; Allowed = @('id','name','genre') },
        @{ Value = $oldIde; Name = 'legacy ide'; Allowed = @('id','repository','mode') },
        @{ Value = $oldEngine; Name = 'legacy engine'; Allowed = @('id','name','source_repository','runtime_relative') },
        @{ Value = $oldMigration; Name = 'legacy ide_migration'; Allowed = @('automatic_project_conversion','target','reject_non_sharnou_runtime_control') },
        @{ Value = $oldVisual; Name = 'legacy visual_format_policy'; Allowed = @('generated_raster_format','accepted_generated_raster_formats','rejected_generated_raster_formats') }
    )) {
        Assert-SharnouJsonObject -Value $entry.Value -Label $entry.Name
        Assert-SharnouAllowedFields -Value $entry.Value -Allowed $entry.Allowed -Label $entry.Name
    }

    Assert-SharnouRequiredFields -Value $identity -Required @('project_id','project_name','repository') -Label 'legacy canonical_identity'
    Assert-SharnouRequiredFields -Value $project -Required @('id','name','genre') -Label 'legacy project'
    Assert-SharnouRequiredFields -Value $oldIde -Required @('id','repository','mode') -Label 'legacy ide'
    Assert-SharnouRequiredFields -Value $oldEngine -Required @('id','name','source_repository','runtime_relative') -Label 'legacy engine'
    Assert-SharnouRequiredFields -Value $oldMigration -Required @('automatic_project_conversion','target','reject_non_sharnou_runtime_control') -Label 'legacy ide_migration'
    Assert-SharnouRequiredFields -Value $oldVisual -Required @('generated_raster_format','accepted_generated_raster_formats','rejected_generated_raster_formats') -Label 'legacy visual_format_policy'
    Assert-SharnouBoolean -Value $oldMigration -Name 'automatic_project_conversion' -Expected $true -Label 'legacy ide_migration'
    Assert-SharnouBoolean -Value $oldMigration -Name 'reject_non_sharnou_runtime_control' -Expected $true -Label 'legacy ide_migration'
    if ((Get-SharnouRequiredString -Value $oldMigration -Name 'target' -Label 'legacy ide_migration') -cne 'Sharnou-IDE SPP') {
        throw "Legacy migration target is unsupported."
    }
    if ((Get-SharnouRequiredString -Value $project -Name 'name' -Label 'legacy project') -cne 'Honour War' -or
        (Get-SharnouRequiredString -Value $identity -Name 'project_name' -Label 'legacy canonical_identity') -cne 'Honour War') {
        throw "Legacy project name is not the canonical Honour War name."
    }
    [void](Get-SharnouRequiredString -Value $project -Name 'genre' -Label 'legacy project')
    [void](Get-SharnouRequiredString -Value $oldEngine -Name 'name' -Label 'legacy engine')
    [void](Get-SharnouRequiredString -Value $oldEngine -Name 'source_repository' -Label 'legacy engine')
    $rejectedRaster = Get-SharnouStringArray -Value $oldVisual -Name 'rejected_generated_raster_formats' -Label 'legacy visual_format_policy'
    if ($rejectedRaster.Count -eq 0 -or @($rejectedRaster) -ccontains '.avif') {
        throw "Legacy rejected-raster policy is malformed."
    }

    $projectId = Get-SharnouRequiredString -Value $identity -Name 'project_id' -Label 'legacy canonical_identity'
    if ($projectId -cne 'honour-war' -or (Get-SharnouRequiredString -Value $project -Name 'id' -Label 'legacy project') -cne $projectId) {
        throw "Legacy project identity is not the canonical Honour War identity."
    }
    if ((Get-SharnouRequiredString -Value $identity -Name 'repository' -Label 'legacy canonical_identity') -cne $script:SharnouHonourWarRepository) {
        throw "Legacy project repository is not the canonical Honour War repository."
    }
    if ((Get-SharnouRequiredString -Value $oldIde -Name 'id' -Label 'legacy ide') -cne 'Sharnou-IDE' -or
        (Get-SharnouRequiredString -Value $oldIde -Name 'repository' -Label 'legacy ide') -cne $script:SharnouIdeRepository) {
        throw "Legacy IDE identity or repository mismatch."
    }
    if ((Get-SharnouRequiredString -Value $oldEngine -Name 'id' -Label 'legacy engine') -cne 'SharnouEngine') {
        throw "Legacy Engine identity mismatch."
    }
    $runtimeRelative = Get-SharnouRequiredString -Value $oldEngine -Name 'runtime_relative' -Label 'legacy engine'
    [void](Resolve-SharnouProjectRelativePath -ProjectRoot $root -RelativePath $runtimeRelative)

    if ((Get-SharnouRequiredString -Value $oldVisual -Name 'generated_raster_format' -Label 'legacy visual_format_policy') -cne '.avif') {
        throw "Legacy raster policy cannot be mapped safely; only AVIF is supported by this migration."
    }
    Assert-SharnouExactStringArray -Value $oldVisual -Name 'accepted_generated_raster_formats' -Expected @('.avif') -Label 'legacy visual_format_policy'
    $legacyForbidden = Get-SharnouStringArray -Value $legacy -Name 'forbidden_active_dependencies' -Label 'legacy project'
    $legacyContentPipeline = Get-SharnouStringArray -Value $legacy -Name 'content_pipeline' -Label 'legacy project'
    $movement = Get-SharnouRequiredString -Value $legacy -Name 'movement' -Label 'legacy project'

    $forbidden = New-Object 'System.Collections.Generic.List[string]'
    foreach ($item in $legacyForbidden) {
        Add-SharnouUniqueListValue -List $forbidden -Value $item
    }
    foreach ($item in @('Visual Studio','MSBuild','Windows SDK','CMake','vcpkg','Unity','Unreal Engine','external programming-tool downloads')) {
        Add-SharnouUniqueListValue -List $forbidden -Value $item
    }

    $v2 = [ordered]@{
        schema = $script:SharnouProjectSchemaV2
        canonical_identity = [ordered]@{
            project_id = 'honour-war'
            project_name = 'Honour War'
            repository = $script:SharnouHonourWarRepository
            canonical = $true
        }
        project = [ordered]@{
            id = [string]$project.id
            name = [string]$project.name
            genre = [string]$project.genre
        }
        ide = [ordered]@{
            id = 'Sharnou-IDE'
            repository = $script:SharnouIdeRepository
            mode = 'optional-authoring-client'
        }
        engine = [ordered]@{
            id = 'SharnouEngine'
            name = [string]$oldEngine.name
            repository = $script:SharnouEngineRepository
            mode = 'authoritative-game-runtime'
            runtime_candidates = @($runtimeRelative)
        }
        asset_format_policy = [ordered]@{
            source_geometry_formats = @('.gltf','.glb')
            source_texture_formats = @('.ktx2')
            source_geometry_role = 'AUTHORED_INTERCHANGE_AND_BOOTSTRAP_INPUT'
            source_texture_role = 'CANONICAL_3D_TEXTURE_INPUT_AND_COOK_CONTAINER'
            cooked_runtime_geometry = 'VERSIONED_SHARNOU_NATIVE_GEOMETRY_PACKAGE'
            cooked_runtime_texture = 'VERSIONED_ENGINE_NATIVE_OR_GPU_NATIVE_COOKED_TEXTURE'
            texture_pipeline_stages = @('CONTAINER_VALIDATION','FORMAT_TRANSCODE_OR_SELECTION','MIP_AND_COLORSPACE_VALIDATION','ENGINE_RESOURCE_CREATION','GPU_UPLOAD')
            runtime_2d_formats = @('.avif')
            runtime_raster_format = '.avif'
            avif_scope = @('RASTER','2D','UI')
            conditional_source_model_intake = @('.fbx','.obj')
            source_model_adapter_requirement = 'REGISTERED_SHARNOU_OWNED_IMPORTER_MUST_BE_INDEPENDENTLY_QUALIFIED'
            qualified_fbx_obj_importer_currently_established = $false
            source_asset_intake = 'registered-format-adapters-only'
            unknown_input = 'preserve-for-inspection-only'
            preserve_original_sources = $true
            silent_conversion = $false
            glTF_ktx2_extension = 'KHR_texture_basisu'
        }
        build_policy = [ordered]@{
            network_downloads = $false
            external_tool_bootstrap = $false
            external_ide_authoring = $false
            forbidden = @($forbidden.ToArray())
        }
        movement = $movement
        automation = [ordered]@{
            automatic_jobs = $false
            automatic_legacy_ide_metadata_conversion = $false
            automatic_engine_handoff = $false
            daily_background_updates = $false
        }
        launch_contract = [ordered]@{
            development_entrypoint = 'SharnouEngine.exe'
            direct_engine_launch_required = $true
            local_folder_workspace_required = $true
            ide_required_for_engine_launch = $false
            player_entrypoint = 'HonourWar.exe'
            player_entrypoint_requires_engine_or_ide = $false
            qualification_status = 'TARGET_NOT_YET_QUALIFIED'
            implementation_gates = @('#101','#102','#115','#118','#83','#88','#89','#76','#96')
        }
        project_schema_compatibility = [ordered]@{
            canonical_new_project_schema = 'sharnou-project/2'
            legacy_import_schema = 'sharnou-project/1'
            legacy_migration = 'EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
            preserve_original = $true
            reject_unknown_major_versions = $true
            silent_coercion = $false
            bytecode_schema = 'sharnou-bytecode/1'
            bytecode_is_separate_contract = $true
            migration_implementation_status = 'IMPLEMENTED_NOT_QUALIFIED'
        }
        migration_metadata = [ordered]@{
            imported_schema = 'sharnou-project/1'
            legacy_content_pipeline = @($legacyContentPipeline)
        }
    }

    $v2Json = ConvertTo-SharnouDeterministicJson -InputObject $v2
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    [byte[]]$v2Bytes = $utf8.GetBytes($v2Json)

    $defaults = @(
        'canonical_identity.canonical=true',
        'ide.mode=optional-authoring-client (DEC-005)',
        'engine.repository=https://github.com/Sharnou/Sharnou-Engine',
        'asset_format_policy source/cooked geometry and texture fields from DEC-001/DEC-002',
        'FBX/OBJ retained as conditional inputs with importer status false (DEC-003)',
        'explicit sharnou-project/2 and sharnou-bytecode/1 compatibility policy (DEC-004)',
        'direct Engine entry point and optional IDE launch contract (DEC-005)',
        'automatic job scheduling, conversion and Engine handoff disabled until separately implemented'
    )
    $mappings = @(
        [ordered]@{ from = 'canonical_identity.project_id'; to = 'canonical_identity.project_id' },
        [ordered]@{ from = 'canonical_identity.project_name'; to = 'canonical_identity.project_name' },
        [ordered]@{ from = 'canonical_identity.repository'; to = 'canonical_identity.repository' },
        [ordered]@{ from = 'project'; to = 'project' },
        [ordered]@{ from = 'ide.id/repository'; to = 'ide.id/repository' },
        [ordered]@{ from = 'ide.mode'; to = 'ide.mode (policy-corrected)' },
        [ordered]@{ from = 'engine.id/name/runtime_relative'; to = 'engine.id/name/runtime_candidates' },
        [ordered]@{ from = 'forbidden_active_dependencies'; to = 'build_policy.forbidden' },
        [ordered]@{ from = 'visual_format_policy'; to = 'asset_format_policy.runtime_2d_formats/avif_scope' },
        [ordered]@{ from = 'content_pipeline'; to = 'migration_metadata.legacy_content_pipeline' },
        [ordered]@{ from = 'movement'; to = 'movement' }
    )
    $warnings = @()
    $legacyEngineRepository = Get-SharnouRequiredString -Value $oldEngine -Name 'source_repository' -Label 'legacy engine'
    if ($legacyEngineRepository -cne $script:SharnouEngineRepository) {
        $warnings += 'Legacy engine.source_repository did not identify Sharnou-Engine; the v2 manifest uses the canonical Engine repository.'
    }
    if (@($legacyContentPipeline) -ccontains 'FBX/OBJ intake') {
        $warnings += 'Legacy FBX/OBJ intake text is retained only as migration metadata; no qualified active importer is established.'
    }
    if ((Get-SharnouRequiredString -Value $oldIde -Name 'mode' -Label 'legacy ide') -eq 'authoritative-and-exclusive') {
        $warnings += 'Legacy exclusive-IDE role was corrected to optional authoring client under DEC-005.'
    }

    $sourceSha = Get-SharnouSha256 -Path $sourcePath
    $outputSha = Get-SharnouSha256Bytes -Bytes $v2Bytes
    $receipt = [ordered]@{
        schema = 'sharnou-project-migration-receipt/1'
        migration_version = $script:SharnouProjectMigrationVersion
        source_schema = $script:SharnouProjectSchemaV1
        target_schema = $script:SharnouProjectSchemaV2
        source_sha256 = $sourceSha
        output_sha256 = $outputSha
        mapped_fields = $mappings
        defaults_applied = $defaults
        warnings = $warnings
        diagnostics = @()
    }
    $receiptJson = ConvertTo-SharnouDeterministicJson -InputObject $receipt
    $receiptBytes = $utf8.GetBytes($receiptJson)

    $outputDirectory = [IO.Path]::GetDirectoryName($outputPath)
    $receiptDirectory = [IO.Path]::GetDirectoryName($receiptPath)
    if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($outputDirectory)
    }
    if (-not (Test-Path -LiteralPath $receiptDirectory -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($receiptDirectory)
    }

    $outputStage = $outputPath + '.' + [Guid]::NewGuid().ToString('N') + '.stage'
    $receiptStage = $receiptPath + '.' + [Guid]::NewGuid().ToString('N') + '.stage'
    $outputPromoted = $false
    try {
        [IO.File]::WriteAllBytes($outputStage, $v2Bytes)
        [IO.File]::WriteAllBytes($receiptStage, $receiptBytes)
        if ((Test-Path -LiteralPath $outputPath) -or (Test-Path -LiteralPath $receiptPath)) {
            throw "Migration output or receipt appeared during staging; refusing to overwrite."
        }
        [IO.File]::Move($outputStage, $outputPath)
        $outputPromoted = $true
        [IO.File]::Move($receiptStage, $receiptPath)
    } catch {
        if ($outputPromoted -and (Test-Path -LiteralPath $outputPath -PathType Leaf)) {
            Remove-Item -LiteralPath $outputPath -Force -ErrorAction SilentlyContinue
        }
        throw
    } finally {
        foreach ($temporary in @($outputStage,$receiptStage)) {
            if (Test-Path -LiteralPath $temporary -PathType Leaf) {
                Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
            }
        }
    }

    return [pscustomobject]@{
        Disposition = 'MIGRATION_WRITTEN_NOT_QUALIFIED'
        SourceSha256 = $sourceSha
        OutputSha256 = $outputSha
        SourcePreserved = (Get-SharnouSha256 -Path $sourcePath) -ceq $sourceSha
        OutputPath = $outputPath
        ReceiptPath = $receiptPath
        RuntimeExecutionPerformed = $false
    }
}
