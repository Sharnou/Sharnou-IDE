[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ProjectRoot,
    [string]$Source = 'Tools/SharnouIDE/honour-war.spp.json',
    [string]$Output = '.sharnou/honour-war.project.v2.json',
    [string]$Receipt = '.sharnou/honour-war.project.v1-to-v2.receipt.json'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ideRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
. (Join-Path $PSScriptRoot 'StrictJson.ps1')

function Assert-SharnouAllowedMembers {
    param([System.Collections.IDictionary]$Object, [string[]]$Allowed, [string]$Context)
    foreach ($key in $Object.Keys) {
        if ($Allowed -cnotcontains [string]$key) {
            throw "Unmapped $Context member '$key'; v1 migration fails closed."
        }
    }
}

function Get-SharnouRequiredString {
    param([System.Collections.IDictionary]$Object, [string]$Name, [string]$Context)
    if (-not $Object.Contains($Name) -or $Object[$Name] -isnot [string] -or
        [string]::IsNullOrWhiteSpace([string]$Object[$Name])) {
        throw "Required v1 string '$Context.$Name' is missing or invalid."
    }
    return [string]$Object[$Name]
}

function Get-SharnouSha256 {
    param([byte[]]$Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function ConvertTo-SharnouDeterministicJson {
    param([object]$Value)
    $json = ConvertTo-Json -InputObject $Value -Depth 32 -Compress
    return ($json + [string][char]10)
}

function Write-SharnouUtf8Stage {
    param([string]$Path, [string]$Text)
    $encoding = [System.Text.UTF8Encoding]::new($false, $true)
    [IO.File]::WriteAllText($Path, $Text, $encoding)
}

$root = [IO.Path]::GetFullPath($ProjectRoot)
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
    throw "Project root does not exist: $root"
}

$sourceFull = [IO.Path]::GetFullPath((Join-Path $root $Source))
$outputFull = [IO.Path]::GetFullPath((Join-Path $root $Output))
$receiptFull = [IO.Path]::GetFullPath((Join-Path $root $Receipt))

if ($sourceFull -eq $outputFull -or $sourceFull -eq $receiptFull -or $outputFull -eq $receiptFull) {
    throw 'Source, migrated output and receipt must be three distinct paths.'
}
if (-not (Test-Path -LiteralPath $sourceFull -PathType Leaf)) {
    throw "Legacy project manifest not found: $sourceFull"
}
if (Test-Path -LiteralPath $outputFull -or Test-Path -LiteralPath $receiptFull) {
    throw 'Migration output or receipt already exists; migration never overwrites existing files.'
}

$sourceBytes = [IO.File]::ReadAllBytes($sourceFull)
$sourceHash = Get-SharnouSha256 -Bytes $sourceBytes
$sourceDocument = Read-SharnouStrictJsonFile -LiteralPath $sourceFull
Assert-SharnouAllowedMembers -Object $sourceDocument -Allowed @(
    'schema', 'canonical_identity', 'project', 'ide', 'engine',
    'forbidden_active_dependencies', 'ide_migration', 'visual_format_policy',
    'content_pipeline', 'movement'
) -Context 'project'

if ((Get-SharnouRequiredString -Object $sourceDocument -Name 'schema' -Context 'project') -cne 'sharnou-project/1') {
    throw 'Only sharnou-project/1 can enter the v1-to-v2 migration.'
}

$identity = $sourceDocument['canonical_identity']
$project = $sourceDocument['project']
$ide = $sourceDocument['ide']
$engine = $sourceDocument['engine']
$visual = $sourceDocument['visual_format_policy']

foreach ($pair in @(
    @{ Object = $identity; Allowed = @('project_id', 'project_name', 'repository', 'canonical'); Context = 'canonical_identity' },
    @{ Object = $project; Allowed = @('id', 'name', 'genre'); Context = 'project' },
    @{ Object = $ide; Allowed = @('id', 'repository', 'mode'); Context = 'ide' },
    @{ Object = $engine; Allowed = @('id', 'name', 'source_repository', 'repository', 'runtime_relative', 'runtime_candidates', 'mode'); Context = 'engine' },
    @{ Object = $visual; Allowed = @('generated_raster_format', 'accepted_generated_raster_formats', 'rejected_generated_raster_formats'); Context = 'visual_format_policy' }
)) {
    if ($pair.Object -isnot [System.Collections.IDictionary]) {
        throw "$($pair.Context) must be an object."
    }
    Assert-SharnouAllowedMembers -Object $pair.Object -Allowed $pair.Allowed -Context $pair.Context
}

if ((Get-SharnouRequiredString -Object $identity -Name 'project_id' -Context 'canonical_identity') -cne 'honour-war' -or
    (Get-SharnouRequiredString -Object $project -Name 'id' -Context 'project') -cne 'honour-war') {
    throw 'This migration profile is restricted to canonical project honour-war.'
}
if ((Get-SharnouRequiredString -Object $identity -Name 'repository' -Context 'canonical_identity') -cne 'https://github.com/Sharnou/Honour-War') {
    throw 'Legacy canonical repository identity mismatch.'
}
if ((Get-SharnouRequiredString -Object $ide -Name 'id' -Context 'ide') -cne 'Sharnou-IDE' -or
    (Get-SharnouRequiredString -Object $ide -Name 'repository' -Context 'ide') -cne 'https://github.com/Sharnou/Sharnou-IDE') {
    throw 'Legacy IDE identity mismatch.'
}
if ((Get-SharnouRequiredString -Object $engine -Name 'id' -Context 'engine') -cne 'SharnouEngine') {
    throw 'Legacy Engine identity mismatch.'
}
if ((Get-SharnouMember -Object $identity -Name 'canonical') -ne $true) {
    throw 'Legacy project identity is not canonical.'
}
if ((Get-SharnouRequiredString -Object $project -Name 'name' -Context 'project') -cne 'Honour War') {
    throw 'Legacy project name does not match the canonical Honour War project.'
}

$runtimeCandidates = @()
if ($engine.Contains('runtime_candidates')) {
    if ($engine['runtime_candidates'] -isnot [array]) { throw 'Legacy engine.runtime_candidates must be an array.' }
    $runtimeCandidates = @($engine['runtime_candidates'])
} elseif ($engine.Contains('runtime_relative')) {
    if ($engine['runtime_relative'] -isnot [string]) { throw 'Legacy engine.runtime_relative must be a string.' }
    $runtimeCandidates = @([string]$engine['runtime_relative'])
} else {
    throw 'Legacy Engine runtime path is missing; migration cannot invent a runtime candidate.'
}
if ($runtimeCandidates.Count -eq 0) { throw 'Legacy Engine runtime candidate list is empty.' }
foreach ($candidate in $runtimeCandidates) {
    if ($candidate -isnot [string] -or -not (Test-SharnouRelativePath -Path $candidate)) {
        throw "Unsafe legacy Engine runtime path: $candidate"
    }
}

$rasterFormat = Get-SharnouRequiredString -Object $visual -Name 'generated_raster_format' -Context 'visual_format_policy'
if ($rasterFormat.ToLowerInvariant() -cne '.avif') {
    throw "Unsupported legacy raster policy '$rasterFormat'; no automatic format coercion is permitted."
}

$forbidden = @()
if ($sourceDocument.Contains('forbidden_active_dependencies')) {
    if ($sourceDocument['forbidden_active_dependencies'] -isnot [array]) {
        throw 'Legacy forbidden_active_dependencies must be an array.'
    }
    $forbidden = @($sourceDocument['forbidden_active_dependencies'])
}
if ($forbidden.Count -eq 0) {
    throw 'Legacy forbidden dependency policy is missing; migration will not fabricate it.'
}

$manifest = [ordered]@{
    schema = 'sharnou-project/2'
    canonical_identity = [ordered]@{
        project_id = 'honour-war'
        project_name = 'Honour War'
        repository = 'https://github.com/Sharnou/Honour-War'
        canonical = $true
    }
    project = [ordered]@{
        id = 'honour-war'
        name = 'Honour War'
        genre = (Get-SharnouRequiredString -Object $project -Name 'genre' -Context 'project')
    }
    ide = [ordered]@{
        id = 'Sharnou-IDE'
        repository = 'https://github.com/Sharnou/Sharnou-IDE'
        mode = 'optional-authoring-client'
    }
    engine = [ordered]@{
        id = 'SharnouEngine'
        name = 'Sharnou Engine'
        repository = 'https://github.com/Sharnou/Sharnou-Engine'
        mode = 'authoritative-game-runtime'
        runtime_candidates = $runtimeCandidates
    }
    asset_format_policy = [ordered]@{
        source_geometry_formats = @('.gltf', '.glb')
        source_texture_formats = @('.ktx2')
        source_geometry_role = 'AUTHORED_INTERCHANGE_AND_BOOTSTRAP_INPUT'
        source_texture_role = 'CANONICAL_3D_TEXTURE_INPUT_AND_COOK_CONTAINER'
        cooked_runtime_geometry = 'VERSIONED_SHARNOU_NATIVE_GEOMETRY_PACKAGE'
        cooked_runtime_texture = 'VERSIONED_ENGINE_NATIVE_OR_GPU_NATIVE_COOKED_TEXTURE'
        texture_pipeline_stages = @(
            'CONTAINER_VALIDATION',
            'FORMAT_TRANSCODE_OR_SELECTION',
            'MIP_AND_COLORSPACE_VALIDATION',
            'ENGINE_RESOURCE_CREATION',
            'GPU_UPLOAD'
        )
        runtime_2d_formats = @('.avif')
        runtime_raster_format = '.avif'
        avif_scope = @('RASTER', '2D', 'UI')
        conditional_source_model_intake = @('.fbx', '.obj')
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
        forbidden = $forbidden
    }
    project_schema_compatibility = [ordered]@{
        canonical_new_project_schema = 'sharnou-project/2'
        legacy_import_schema = 'sharnou-project/1'
        migration = 'EXPLICIT_DETERMINISTIC_NON_DESTRUCTIVE_V1_TO_V2'
        preserve_original = $true
        reject_unknown_major_versions = $true
        silent_coercion = $false
        bytecode_schema = 'sharnou-bytecode/1'
    }
}
if ($sourceDocument.Contains('movement')) {
    $manifest['movement'] = Get-SharnouRequiredString -Object $sourceDocument -Name 'movement' -Context 'project'
}
if ($sourceDocument.Contains('content_pipeline')) {
    if ($sourceDocument['content_pipeline'] -isnot [array]) { throw 'Legacy content_pipeline must be an array.' }
    $manifest['legacy_content_pipeline_reference'] = @($sourceDocument['content_pipeline'])
}
if ($sourceDocument.Contains('ide_migration')) {
    $migration = $sourceDocument['ide_migration']
    Assert-SharnouAllowedMembers -Object $migration -Allowed @('automatic_project_conversion', 'target', 'reject_non_sharnou_runtime_control') -Context 'ide_migration'
}

$outputJson = ConvertTo-SharnouDeterministicJson -Value $manifest
$outputBytes = [System.Text.UTF8Encoding]::new($false, $true).GetBytes($outputJson)
$outputHash = Get-SharnouSha256 -Bytes $outputBytes

$mapped = @(
    [ordered]@{ from = 'canonical_identity.project_id'; to = 'canonical_identity.project_id' },
    [ordered]@{ from = 'project.id'; to = 'project.id' },
    [ordered]@{ from = 'project.name'; to = 'project.name' },
    [ordered]@{ from = 'project.genre'; to = 'project.genre' },
    [ordered]@{ from = 'engine.runtime_relative|runtime_candidates'; to = 'engine.runtime_candidates' },
    [ordered]@{ from = 'forbidden_active_dependencies'; to = 'build_policy.forbidden' },
    [ordered]@{ from = 'visual_format_policy.generated_raster_format'; to = 'asset_format_policy.runtime_raster_format' }
)
$defaulted = @(
    [ordered]@{ field = 'ide.mode'; value = 'optional-authoring-client'; basis = 'coordinated optional-IDE product contract' },
    [ordered]@{ field = 'engine.repository'; value = 'https://github.com/Sharnou/Sharnou-Engine'; basis = 'canonical Sharnou Engine repository identity' },
    [ordered]@{ field = 'engine.mode'; value = 'authoritative-game-runtime'; basis = 'coordinated direct-Engine-launch contract' },
    [ordered]@{ field = 'asset_format_policy.source_geometry_formats'; value = @('.gltf', '.glb'); basis = 'shared Sharnou FileFormats and source/cooked asset contract' },
    [ordered]@{ field = 'asset_format_policy.source_texture_formats'; value = @('.ktx2'); basis = 'shared Sharnou FileFormats and source/cooked asset contract' },
    [ordered]@{ field = 'asset_format_policy.cooked_runtime_geometry'; value = 'VERSIONED_SHARNOU_NATIVE_GEOMETRY_PACKAGE'; basis = 'coordinated source/cooked asset contract' },
    [ordered]@{ field = 'asset_format_policy.cooked_runtime_texture'; value = 'VERSIONED_ENGINE_NATIVE_OR_GPU_NATIVE_COOKED_TEXTURE'; basis = 'coordinated source/cooked asset contract' },
    [ordered]@{ field = 'asset_format_policy.qualified_fbx_obj_importer_currently_established'; value = $false; basis = 'no independently qualified importer is established' }
)
$receiptObject = [ordered]@{
    schema = 'sharnou-project-migration-receipt/1'
    migration_version = 'spp-v1-to-v2/1'
    source_file_name = [IO.Path]::GetFileName($sourceFull)
    source_sha256 = $sourceHash
    output_file_name = [IO.Path]::GetFileName($outputFull)
    output_sha256 = $outputHash
    mapped_fields = $mapped
    defaulted_fields = $defaulted
    diagnostics = @(
        'Source v1 bytes are preserved unchanged.',
        'Migration output expresses the coordinated optional-IDE and Engine-authoritative product boundary.',
        'Asset role defaults come from the shared Sharnou source/cooked format contract; they do not establish importers, cookers, transcoders or GPU upload.',
        'The current v1 visual policy is mapped only to AVIF raster/2D/UI. FBX/OBJ remain conditional and unsupported until an importer is independently qualified.'
    )
}

$receiptJson = ConvertTo-SharnouDeterministicJson -Value $receiptObject
$outputDirectory = Split-Path -Parent $outputFull
$receiptDirectory = Split-Path -Parent $receiptFull
New-Item -ItemType Directory -Force -Path $outputDirectory, $receiptDirectory | Out-Null

$token = [Guid]::NewGuid().ToString('N')
$outputStage = Join-Path $outputDirectory ('.' + [IO.Path]::GetFileName($outputFull) + '.' + $token + '.stage')
$receiptStage = Join-Path $receiptDirectory ('.' + [IO.Path]::GetFileName($receiptFull) + '.' + $token + '.stage')
$outputPublished = $false
try {
    Write-SharnouUtf8Stage -Path $outputStage -Text $outputJson
    Write-SharnouUtf8Stage -Path $receiptStage -Text $receiptJson
    if (Test-Path -LiteralPath $outputFull -or Test-Path -LiteralPath $receiptFull) {
        throw 'Migration target appeared during execution; no existing file was replaced.'
    }
    [IO.File]::Move($outputStage, $outputFull)
    $outputPublished = $true
    [IO.File]::Move($receiptStage, $receiptFull)
} catch {
    if ($outputPublished -and (Test-Path -LiteralPath $outputFull)) {
        Remove-Item -LiteralPath $outputFull -Force
    }
    throw
} finally {
    foreach ($stage in @($outputStage, $receiptStage)) {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue }
    }
}

Write-Host 'PASS: non-destructive sharnou-project/1 -> sharnou-project/2 migration.'
Write-Host ("Source SHA-256: " + $sourceHash)
Write-Host ("Output SHA-256: " + $outputHash)
Write-Host ("Migrated project: " + $outputFull)
Write-Host ("Migration receipt: " + $receiptFull)
