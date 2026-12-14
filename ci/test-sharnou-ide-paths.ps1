$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ideRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$ideEntry = Join-Path $ideRoot 'src/SharnouIDE.ps1'
$bridgeEntry = Join-Path $ideRoot 'src/EngineBridge.ps1'
$compiler = Join-Path $ideRoot 'src/Compile-Spp.ps1'
$projectFixture = Join-Path $ideRoot 'tests/fixtures/honour-war.project-v2.candidate.json'
$legacyFixture = Join-Path $ideRoot 'protocol/honour-war.spp.json'
$encoding = [Text.UTF8Encoding]::new($false, $true)

foreach ($required in @($ideEntry,$bridgeEntry,$compiler,$projectFixture,$legacyFixture)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "IDE integration test prerequisite missing: $required"
    }
}

$fixture = Join-Path ([IO.Path]::GetTempPath()) ('sharnou-ide-controller-' + [Guid]::NewGuid().ToString('N'))
$toolsRoot = Join-Path $fixture 'Tools/SharnouIDE'
$projectSourceRoot = Join-Path $toolsRoot 'project'
$manifestPath = Join-Path $toolsRoot 'honour-war.spp.json'
$sourcePath = Join-Path $projectSourceRoot 'main.spp'
$bytecodePath = Join-Path $fixture 'Build/Runtime/honour-war.sppc.json'
$receiptPath = Join-Path $fixture 'Build/Runtime/honour-war.sppc.receipt.json'

function Invoke-PowerShellScript {
    param([string]$ScriptPath,[string[]]$Arguments)
    $powerShellPath = Join-Path $PSHOME 'powershell.exe'
    & $powerShellPath -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $ScriptPath @Arguments 2>&1 | Out-Host
    return [int]$LASTEXITCODE
}

function Assert-True {
    param([bool]$Condition,[string]$Message)
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

try {
    [void][IO.Directory]::CreateDirectory($projectSourceRoot)
    [IO.File]::Copy($projectFixture,$manifestPath,$true)
    $sourceText = '// sppVersion: 1' + [string][char]10 + 'project_bind honour-war' + [string][char]10
    [IO.File]::WriteAllText($sourcePath,$sourceText,$encoding)
    $manifestHashBefore = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash
    $sourceHashBefore = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash

    # validate is static and read-only: it must not create bytecode, receipts, directories or migration metadata.
    $exitCode = Invoke-PowerShellScript -ScriptPath $ideEntry -Arguments @('-ProjectRoot',$fixture,'-Command','validate')
    if ($exitCode -ne 0) { throw "SharnouIDE validate failed: $exitCode" }
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $fixture 'Build'))) 'validate must not create a Build directory.'
    Assert-True ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ceq $manifestHashBefore) 'validate must preserve project manifest bytes.'
    Assert-True ((Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash -ceq $sourceHashBefore) 'validate must preserve SPP source bytes.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $fixture '.sharnou'))) 'validate must not write legacy migration metadata.'

    # compile is a separate explicit mutation and publishes bytecode plus a hash-bound receipt.
    $exitCode = Invoke-PowerShellScript -ScriptPath $ideEntry -Arguments @(
        '-ProjectRoot',$fixture,'-Command','compile',
        '-SppSource','Tools/SharnouIDE/project/main.spp'
    )
    if ($exitCode -ne 0) { throw "SharnouIDE compile failed: $exitCode" }
    Assert-True (Test-Path -LiteralPath $bytecodePath -PathType Leaf) 'compile must publish bytecode at the requested project-relative destination.'
    Assert-True (Test-Path -LiteralPath $receiptPath -PathType Leaf) 'compile must publish a separate build receipt.'
    Assert-True ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ceq $manifestHashBefore) 'compile must not modify the project manifest.'
    Assert-True ((Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash -ceq $sourceHashBefore) 'compile must not modify SPP source.'
    $bytecode = Get-Content -LiteralPath $bytecodePath -Raw | ConvertFrom-Json
    if ($bytecode.source -cne 'Tools/SharnouIDE/project/main.spp') {
        throw 'SPP bytecode source identity must remain project-relative.'
    }

    # Explicit v1 migration writes v2 plus a receipt but preserves the original v1 bytes.
    $legacyPath = Join-Path $fixture 'protocol/honour-war.spp.json'
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $legacyPath))
    [IO.File]::Copy($legacyFixture,$legacyPath,$true)
    $legacyHashBefore = (Get-FileHash -LiteralPath $legacyPath -Algorithm SHA256).Hash
    $migratedPath = Join-Path $toolsRoot 'honour-war.v2.migrated.json'
    $migrationReceiptPath = Join-Path $toolsRoot 'honour-war.v2.migration-receipt.json'
    $exitCode = Invoke-PowerShellScript -ScriptPath $ideEntry -Arguments @(
        '-ProjectRoot',$fixture,'-Command','migrate',
        '-MigrationSource','protocol/honour-war.spp.json'
    )
    if ($exitCode -ne 0) { throw "SharnouIDE migrate failed: $exitCode" }
    Assert-True (Test-Path -LiteralPath $migratedPath -PathType Leaf) 'migrate must write a v2 output.'
    Assert-True (Test-Path -LiteralPath $migrationReceiptPath -PathType Leaf) 'migrate must write a deterministic receipt.'
    Assert-True ((Get-FileHash -LiteralPath $legacyPath -Algorithm SHA256).Hash -ceq $legacyHashBefore) 'migrate must preserve original v1 bytes.'
    . (Join-Path $ideRoot 'src/ProjectContract.ps1')
    $migrated = Test-SharnouProjectV2 -ManifestPath $migratedPath -ProjectRoot $fixture
    Assert-True ($migrated.Schema -ceq 'sharnou-project/2') 'migrated output must pass the IDE v2 validator.'

    # The independent legacy EngineBridge validation remains static-only and does not execute a runtime.
    $bridgeFixture = Join-Path $fixture 'engine-bridge-fixture'
    $bridgeTools = Join-Path $bridgeFixture 'Tools/SharnouIDE'
    [void][IO.Directory]::CreateDirectory($bridgeTools)
    $forbidden = @('Visual Studio','MSBuild','Windows SDK','CMake','vcpkg','Unity','Unreal Engine')
    $bridgeManifest = [ordered]@{
        schema = 'sharnou-project/2'
        canonical_identity = @{ project_id='honour-war'; canonical=$true }
        project = @{ id='honour-war'; name='Honour War' }
        ide = @{ id='Sharnou-IDE'; repository='https://github.com/Sharnou/Sharnou-IDE' }
        engine = @{ id='SharnouEngine'; repository='https://github.com/Sharnou/Sharnou-Engine'; runtime_candidates=@('Build/Runtime/SharnouEngine.exe') }
        asset_format_policy = @{
            accepted_input_formats='*'; automatic_conversion=$true
            runtime_3d_scene_formats=@('.gltf','.glb')
            runtime_3d_texture_formats=@('.ktx2')
            runtime_2d_formats=@('.avif')
        }
        build_policy = @{ network_downloads=$false; external_tool_bootstrap=$false; external_ide_authoring=$false }
        forbidden_project_dependencies = $forbidden
    }
    [IO.File]::WriteAllText(
        (Join-Path $bridgeTools 'honour-war.spp.json'),
        ($bridgeManifest | ConvertTo-Json -Depth 12),
        [Text.UTF8Encoding]::new($false)
    )
    $bridgeExit = Invoke-PowerShellScript -ScriptPath $bridgeEntry -Arguments @('-ProjectRoot',$bridgeFixture,'-Command','validate')
    if ($bridgeExit -ne 0) { throw "EngineBridge static validation fixture failed: $bridgeExit" }

    Write-Host 'PASS: IDE read-only validation, explicit compile, explicit v1 migration, and static EngineBridge paths.'
}
finally {
    if (Test-Path -LiteralPath $fixture -PathType Container) {
        Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
    }
}
