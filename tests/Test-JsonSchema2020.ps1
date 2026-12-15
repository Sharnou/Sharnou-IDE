param([string]$EvidenceDirectory = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8) {
    throw 'JSON Schema contract tests require x64 Windows PowerShell 5.1.'
}
. (Join-Path $PSScriptRoot '..\src\ProjectProtocol.ps1')
. (Join-Path $PSScriptRoot 'JsonSchema2020.ps1')

$script:Pass = 0
$script:Fail = 0
$script:Cases = [System.Collections.Generic.List[object]]::new()
function Record-Pass([string]$Name) {
    $script:Pass++
    $script:Cases.Add([ordered]@{ name=$Name; result='PASS'; detail='' })
    Write-Host ("PASS: {0}" -f $Name)
}
function Record-Fail([string]$Name,[string]$Detail) {
    $script:Fail++
    $script:Cases.Add([ordered]@{ name=$Name; result='FAIL'; detail=$Detail })
    Write-Host ("FAIL: {0} :: {1}" -f $Name,$Detail)
}
function Check([string]$Name,[scriptblock]$Action) {
    try { & $Action | Out-Null; Record-Pass $Name } catch { Record-Fail $Name $_.Exception.Message }
}
function CheckReject([string]$Name,[scriptblock]$Action) {
    $rejected = $false
    try { & $Action | Out-Null } catch { $rejected = $true }
    if ($rejected) { Record-Pass $Name } else { Record-Fail $Name 'Invalid instance/schema was unexpectedly accepted.' }
}
function Assert-SchemaValid($Instance,$Schema,[string]$Name) {
    $errors = @(Test-SharnouJsonSchema2020 -Instance $Instance -Schema $Schema)
    if ($errors.Count -gt 0) { throw ("{0}: {1}" -f $Name,($errors -join ' | ')) }
}
function Assert-SchemaInvalid($Instance,$Schema,[string]$Name) {
    $errors = @(Test-SharnouJsonSchema2020 -Instance $Instance -Schema $Schema)
    if ($errors.Count -eq 0) { throw ("{0}: invalid instance was accepted." -f $Name) }
}

$contractRoot = Join-Path $PSScriptRoot '..\contracts'
$v1SchemaPath = Join-Path $contractRoot 'sharnou-project-1.schema.json'
$v2SchemaPath = Join-Path $contractRoot 'sharnou-project-2.schema.json'
$bytecodeSchemaPath = Join-Path $contractRoot 'sharnou-bytecode-1.schema.json'
$serviceSchemaPath = Join-Path $contractRoot 'ide-project-spp-service-1.schema.json'
$v1Schema = Read-SharnouJsonFile $v1SchemaPath
$v2Schema = Read-SharnouJsonFile $v2SchemaPath
$bytecodeSchema = Read-SharnouJsonFile $bytecodeSchemaPath
$serviceSchema = Read-SharnouJsonFile $serviceSchemaPath
$fixtureRoot = Join-Path $PSScriptRoot 'fixtures'
$v1SimplePath = Join-Path $fixtureRoot 'honour-war-v1-ide-protocol.json'
$v1ManifestPath = Join-Path $fixtureRoot 'honour-war-v1-project-manifest.json'
$v2MainPath = Join-Path $fixtureRoot 'honour-war-main-project-v2.json'
$v2Pr17Path = Join-Path $fixtureRoot 'honour-war-pr17-project-v2.json'
$mainSppPath = Join-Path $fixtureRoot 'honour-war-main.spp'
$serviceRequestPath = Join-Path $fixtureRoot 'ide-spp-service-compile-request-v1.json'
$serviceResponsePath = Join-Path $fixtureRoot 'ide-spp-service-response-v1.json'

Check 'all four contracts declare Draft 2020-12 and pass fail-closed schema-definition validation' {
    foreach ($schema in @($v1Schema,$v2Schema,$bytecodeSchema,$serviceSchema)) {
        if ($schema['$schema'] -cne 'https://json-schema.org/draft/2020-12/schema') { throw 'Wrong schema dialect.' }
        Assert-SharnouSchema2020Definition -Schema $schema -Root $schema
    }
}
Check 'historical v1 IDE-protocol snapshot validates against its oneOf schema' {
    $doc = Read-SharnouJsonFile $v1SimplePath
    Assert-SchemaValid $doc $v1Schema 'v1 IDE protocol'
}
Check 'historical v1 project-manifest snapshot validates against its oneOf schema' {
    $doc = Read-SharnouJsonFile $v1ManifestPath
    Assert-SchemaValid $doc $v1Schema 'v1 project manifest'
}
Check 'current Honour War v2 manifest validates against formal v2 schema' {
    $doc = Read-SharnouJsonFile $v2MainPath
    Assert-SchemaValid $doc $v2Schema 'current v2 manifest'
}
Check 'Honour War PR17 compatibility fixture validates against formal v2 schema' {
    $doc = Read-SharnouJsonFile $v2Pr17Path
    Assert-SchemaValid $doc $v2Schema 'PR17 v2 compatibility fixture'
}
Check 'in-process service compile request matches the typed request contract' {
    $request = Read-SharnouJsonFile $serviceRequestPath
    Assert-SchemaValid $request $serviceSchema 'service compile request'
}
Check 'service response binds request, operation, service version and in-process boundary' {
    $response = Read-SharnouJsonFile $serviceResponsePath
    Assert-SchemaValid $response $serviceSchema 'service response fixture'
}
CheckReject 'service request absolute Windows paths are rejected' {
    $request = Read-SharnouJsonFile $serviceRequestPath
    $request.source_path = 'C:/outside/main.spp'
    Assert-SchemaValid $request $serviceSchema 'absolute service source path'
}
CheckReject 'service request unknown fields are rejected' {
    $request = Read-SharnouJsonFile $serviceRequestPath
    $request['shell_command'] = 'powershell.exe'
    Assert-SchemaValid $request $serviceSchema 'unknown service request field'
}

CheckReject 'v1 unknown top-level fields fail closed under oneOf/additionalProperties' {
    $doc = Read-SharnouJsonFile $v1ManifestPath
    $doc['unmapped_new_field'] = $true
    Assert-SchemaValid $doc $v1Schema 'unknown legacy property'
}
CheckReject 'v1 unknown legacy build-policy field is rejected' {
    $doc = Read-SharnouJsonFile $v1ManifestPath
    $doc.build_policy['unknown_policy'] = 'must-not-be-coerced'
    Assert-SchemaValid $doc $v1Schema 'unknown legacy build policy'
}
CheckReject 'v2 wrong field type fails formal schema validation' {
    $doc = Read-SharnouJsonFile $v2MainPath
    $doc.project.id = 17
    Assert-SchemaValid $doc $v2Schema 'wrong v2 project id type'
}
CheckReject 'v2 unknown top-level property fails formal schema validation' {
    $doc = Read-SharnouJsonFile $v2MainPath
    $doc['not_in_project_contract'] = 'unexpected'
    Assert-SchemaValid $doc $v2Schema 'unknown v2 property'
}
CheckReject 'bytecode unknown command property fails formal schema validation' {
    $root = Join-Path $env:TEMP ('spp-schema-bytecode-' + [Guid]::NewGuid().ToString('N'))
    $projectPath = Join-Path $root 'Tools\SharnouIDE\project'
    $assetPath = Join-Path $root 'assets\ui'
    New-Item -ItemType Directory -Path $projectPath -Force | Out-Null
    New-Item -ItemType Directory -Path $assetPath -Force | Out-Null
    try {
        $source = Join-Path $projectPath 'main.spp'
        [IO.File]::WriteAllText($source,("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "actor_spawn player" + [char]10),[Text.UTF8Encoding]::new($false))
        $asset = Join-Path $assetPath 'player.avif'
        [IO.File]::WriteAllBytes($asset,[Text.Encoding]::ASCII.GetBytes('SCHEMA_TEST_ASSET_BYTES'))
        $output = Join-Path $root 'Build\output.json'
        $null = ConvertTo-SharnouBytecodeFile -Source $source -ProjectRoot $root -ProjectId 'honour-war' -Output $output
        $doc = Read-SharnouJsonFile $output
        $doc.commands[0]['unauthorized'] = $true
        Assert-SchemaValid $doc $bytecodeSchema 'unknown bytecode command property'
    } finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
}
CheckReject 'schema evaluator fails closed for unsupported validation keywords' {
    $unknownSchema = Read-SharnouJsonFile $v2SchemaPath
    $unknownSchema['patternProperties'] = @{}
    Assert-SharnouSchema2020Definition -Schema $unknownSchema -Root $unknownSchema
}
CheckReject 'schema evaluator refuses a non-2020-12 dialect' {
    $wrongDialect = Read-SharnouJsonFile $v2SchemaPath
    $wrongDialect['$schema'] = 'https://json-schema.org/draft/2019-09/schema'
    Test-SharnouJsonSchema2020 -Instance (Read-SharnouJsonFile $v2MainPath) -Schema $wrongDialect
}

$sourceRoot = Join-Path $env:TEMP ('spp-schema-migrate-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
try {
    foreach ($entry in @(
        [pscustomobject]@{ Name='v1 IDE protocol'; Path=$v1SimplePath; FileName='v1-ide-protocol.json'; Profile='honour-war-v1-ide-protocol/1' },
        [pscustomobject]@{ Name='v1 project manifest'; Path=$v1ManifestPath; FileName='v1-project-manifest.json'; Profile='honour-war-v1-project-manifest/1' }
    )) {
        Check ("{0} migrates through its explicit profile and validates as v2" -f $entry.Name) {
            $input = Join-Path $sourceRoot $entry.FileName
            $outputA = Join-Path $sourceRoot ($entry.Profile + '.v2-a.json')
            $outputB = Join-Path $sourceRoot ($entry.Profile + '.v2-b.json')
            Copy-Item -LiteralPath $entry.Path -Destination $input
            $before = (Get-FileHash -LiteralPath $input -Algorithm SHA256).Hash.ToLowerInvariant()
            $receiptA = ConvertFrom-SharnouProjectV1ToV2 -InputPath $input -OutputPath $outputA
            $receiptB = ConvertFrom-SharnouProjectV1ToV2 -InputPath $input -OutputPath $outputB
            $after = (Get-FileHash -LiteralPath $input -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($before -cne $after) { throw 'Migration modified original v1 source bytes.' }
            if ($receiptA.profile -cne $entry.Profile -or $receiptB.profile -cne $entry.Profile) { throw 'Migration selected the wrong explicit profile.' }
            if ($receiptA.output_sha256 -cne $receiptB.output_sha256) { throw 'Repeated migration output hashes differ.' }
            if ($receiptA.source_sha256 -cne $before -or -not $receiptA.original_preserved) { throw 'Migration receipt source identity/preservation fields mismatch.' }
            if ((Get-FileHash -LiteralPath $outputA -Algorithm SHA256).Hash.ToLowerInvariant() -cne $receiptA.output_sha256) { throw 'Receipt output hash does not match published bytes.' }
            if ((Get-FileHash -LiteralPath $outputB -Algorithm SHA256).Hash.ToLowerInvariant() -cne $receiptB.output_sha256) { throw 'Second receipt output hash does not match published bytes.' }
            $docA = Read-SharnouJsonFile $outputA
            $docB = Read-SharnouJsonFile $outputB
            Assert-SchemaValid $docA $v2Schema 'migrated v2 manifest'
            if ([IO.File]::ReadAllBytes($outputA).Length -ne [IO.File]::ReadAllBytes($outputB).Length) { throw 'Deterministic v2 output lengths differ.' }
            if ([IO.File]::ReadAllText($outputA) -cne [IO.File]::ReadAllText($outputB)) { throw 'Deterministic v2 output bytes differ.' }
            if ($docA.project_schema_compatibility.migration_implementation_status -cne 'MAPPED_HISTORICAL_V1_PROFILE') { throw 'V2 compatibility status missing.' }
            if ($receiptA.defaults.Count -eq 0 -or $receiptA.mapped_fields.Count -eq 0) { throw 'Migration receipt lacks auditable field map/defaults.' }
        }
    }
    CheckReject 'unsupported v1 structure is rejected instead of relabeled' {
        $input = Join-Path $sourceRoot 'unsupported-v1.json'
        $output = Join-Path $sourceRoot 'unsupported-v2.json'
        [IO.File]::WriteAllText($input,'{"schema":"sharnou-project/1","newField":"not-mapped"}',[Text.UTF8Encoding]::new($false))
        ConvertFrom-SharnouProjectV1ToV2 -InputPath $input -OutputPath $output
    }
    CheckReject 'v1 migration rejects in-place overwrite' {
        ConvertFrom-SharnouProjectV1ToV2 -InputPath $v1ManifestPath -OutputPath $v1ManifestPath
    }
} finally {
    Remove-Item -LiteralPath $sourceRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$realRoot = Join-Path $env:TEMP ('spp-schema-real-' + [Guid]::NewGuid().ToString('N'))
$realProject = Join-Path $realRoot 'Tools\SharnouIDE\project'
$realAssets = Join-Path $realRoot 'assets\ui'
New-Item -ItemType Directory -Path $realProject -Force | Out-Null
New-Item -ItemType Directory -Path $realAssets -Force | Out-Null
try {
    $realSource = Join-Path $realProject 'full-game.spp'
    Copy-Item -LiteralPath $mainSppPath -Destination $realSource
    [IO.File]::WriteAllBytes((Join-Path $realAssets 'player.avif'),[Text.Encoding]::ASCII.GetBytes('FIXTURE_ONLY_HASH_INPUT_NOT_AN_AVIF_IMAGE'))
    Check 'compiled real Honour War SPP bytecode validates against formal bytecode schema' {
        $output = Join-Path $realRoot 'Build\honour-war.bytecode.json'
        $null = ConvertTo-SharnouBytecodeFile -Source $realSource -ProjectRoot $realRoot -ProjectId 'honour-war' -Output $output -VerifyAssets
        $bytecode = Read-SharnouJsonFile $output
        Assert-SchemaValid $bytecode $bytecodeSchema 'compiled Honour War bytecode'
    }
} finally {
    Remove-Item -LiteralPath $realRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$scriptRoot = $PSScriptRoot
$inputsToHash = @(
    'src/ProjectProtocol.ps1',
    'contracts/sharnou-project-1.schema.json',
    'contracts/sharnou-project-2.schema.json',
    'contracts/sharnou-bytecode-1.schema.json',
    'contracts/ide-project-spp-service-1.schema.json',
    'tests/JsonSchema2020.ps1',
    'tests/Test-JsonSchema2020.ps1',
    'tests/fixtures/honour-war-v1-ide-protocol.json',
    'tests/fixtures/honour-war-v1-project-manifest.json',
    'tests/fixtures/honour-war-main-project-v2.json',
    'tests/fixtures/honour-war-pr17-project-v2.json',
    'tests/fixtures/ide-spp-service-compile-request-v1.json',
    'tests/fixtures/ide-spp-service-response-v1.json',
    'tests/fixtures/honour-war-main.spp'
)
$report = [ordered]@{
    schema='sharnou-ide-spp-json-schema-regression/1'
    host=[ordered]@{
        os=[Environment]::OSVersion.VersionString
        powershell=$PSVersionTable.PSVersion.ToString()
        process_architecture=[IntPtr]::Size * 8
        runner_os=$env:RUNNER_OS
        runner_image=$env:ImageOS
        source_commit=$env:GITHUB_SHA
        source_ref=$env:GITHUB_REF
    }
    inputs=@(
        foreach ($relative in $inputsToHash) {
            $path = Join-Path $scriptRoot ('..\' + $relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
            $item = Get-Item -LiteralPath $path
            [ordered]@{ path=$relative; bytes=[long]$item.Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    )
    cases=$script:Cases.ToArray()
    passed=$script:Pass
    failed=$script:Fail
    result=if ($script:Fail -eq 0) { 'PASS' } else { 'FAIL' }
}
if (-not [string]::IsNullOrWhiteSpace($EvidenceDirectory)) {
    New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $EvidenceDirectory 'JsonSchema2020Regression.json'),(ConvertTo-Json -InputObject $report -Depth 12),[Text.UTF8Encoding]::new($false))
}
Write-Host ("TOTAL JSON SCHEMA: {0} PASS / {1} FAIL" -f $script:Pass,$script:Fail)
if ($script:Fail -gt 0) { throw ('JSON Schema 2020-12 regression failed: {0} failed cases.' -f $script:Fail) }
