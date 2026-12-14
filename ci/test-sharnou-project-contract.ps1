[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
. (Join-Path $repoRoot 'src/ProjectContract.ps1')

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('sharnou-spp-v2-' + [Guid]::NewGuid().ToString('N'))
$encoding = [Text.UTF8Encoding]::new($false, $true)
$assertions = 0

function Assert-True {
    param([bool]$Condition,[string]$Message)
    $script:assertions++
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

function Assert-Throws {
    param([scriptblock]$Action,[string]$Message)
    $script:assertions++
    $threw = $false
    try { & $Action } catch { $threw = $true }
    if (-not $threw) { throw "ASSERTION FAILED: expected rejection: $Message" }
}

function Write-Utf8NoBom {
    param([string]$Path,[string]$Text)
    $directory = [IO.Path]::GetDirectoryName($Path)
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($directory)
    }
    [IO.File]::WriteAllText($Path,$Text,$script:encoding)
}

function Copy-ProjectFixture {
    param([string]$TargetRoot)
    [void][IO.Directory]::CreateDirectory($TargetRoot)
    $source = Join-Path $script:repoRoot 'tests/fixtures/honour-war.project-v2.candidate.json'
    $target = Join-Path $TargetRoot 'Tools/SharnouIDE/honour-war.spp.json'
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
    [IO.File]::Copy($source,$target,$true)
    return $target
}

try {
    [void][IO.Directory]::CreateDirectory($testRoot)

    # Strict JSON accepts valid UTF-8 JSON, case-distinct member names and valid surrogate pairs.
    $validPath = Join-Path $testRoot 'valid.json'
    Write-Utf8NoBom $validPath '{"a":1,"A":true,"text":"rocket \uD83D\uDE80","nested":[null,false,-1.25e+2]}'
    $parsed = Read-SharnouStrictJson -Path $validPath -RequireObjectRoot
    Assert-True ($parsed.ContainsKey('a') -and $parsed.ContainsKey('A')) 'JSON object member names are case-sensitive.'
    Assert-True ([bool]$parsed['A']) 'JSON boolean must remain a boolean.'
    Assert-True ($parsed['nested'].Length -eq 3) 'JSON arrays must preserve all elements.'
    Assert-True ($parsed['text'].IndexOf([char]0xD83D) -ge 0) 'Valid UTF-16 surrogate pair must be retained.'

    $badJsonCases = @(
        @{ Name='duplicate-key'; Text='{"a":1,"a":2}' },
        @{ Name='trailing-comma-object'; Text='{"a":1,}' },
        @{ Name='trailing-comma-array'; Text='{"a":[1,]}' },
        @{ Name='comment'; Text='{"a":1/*comment*/}' },
        @{ Name='NaN'; Text='{"a":NaN}' },
        @{ Name='leading-zero'; Text='{"a":01}' },
        @{ Name='incomplete-fraction'; Text='{"a":1.}' },
        @{ Name='incomplete-exponent'; Text='{"a":1e+}' },
        @{ Name='invalid-escape'; Text='{"a":"\q"}' },
        @{ Name='unpaired-surrogate'; Text='{"a":"\uD800"}' },
        @{ Name='trailing-data'; Text='{"a":1}false' }
    )
    $arabicIndicDigit = [string][char]0x0661
    $unicodeDigitPath = Join-Path $testRoot 'unicode-digit.json'
    Write-Utf8NoBom $unicodeDigitPath ('{"value":' + $arabicIndicDigit + '}')
    Assert-Throws { Read-SharnouStrictJson -Path $unicodeDigitPath } 'JSON numbers must use ASCII digits only'

    Write-Utf8NoBom $unicodeDigitPath ('{"value":1.' + $arabicIndicDigit + '}')
    Assert-Throws { Read-SharnouStrictJson -Path $unicodeDigitPath } 'JSON fraction digits must use ASCII only'
    Write-Utf8NoBom $unicodeDigitPath ('{"value":1e' + $arabicIndicDigit + '}')
    Assert-Throws { Read-SharnouStrictJson -Path $unicodeDigitPath } 'JSON exponent digits must use ASCII only'

    foreach ($case in $badJsonCases) {
        $path = Join-Path $testRoot ($case.Name + '.json')
        Write-Utf8NoBom $path $case.Text
        Assert-Throws { Read-SharnouStrictJson -Path $path } $case.Name
    }

    $bomPath = Join-Path $testRoot 'bom.json'
    [byte[]]$bomJson = @([byte]0xEF,[byte]0xBB,[byte]0xBF) + $encoding.GetBytes('{"a":1}')
    [IO.File]::WriteAllBytes($bomPath,$bomJson)
    Assert-Throws { Read-SharnouStrictJson -Path $bomPath } 'UTF-8 BOM'

    $invalidUtf8Path = Join-Path $testRoot 'invalid-utf8.json'
    [IO.File]::WriteAllBytes($invalidUtf8Path,[byte[]]@([byte]0x7B,[byte]0x22,[byte]0x78,[byte]0x22,[byte]0x3A,[byte]0xC3,[byte]0x28,[byte]0x7D))
    Assert-Throws { Read-SharnouStrictJson -Path $invalidUtf8Path } 'invalid UTF-8'

    $depthPath = Join-Path $testRoot 'depth.json'
    Write-Utf8NoBom $depthPath ((('[' * 10) + '0' + (']' * 10)))
    Assert-Throws { Read-SharnouStrictJson -Path $depthPath -MaximumDepth 4 } 'maximum nesting depth'


    $schemaPath = Join-Path $script:repoRoot 'schemas/sharnou-project-v2.schema.json'
    $schemaDocument = Read-SharnouStrictJson -Path $schemaPath -RequireObjectRoot
    Assert-True ($schemaDocument['$schema'] -eq 'https://json-schema.org/draft/2020-12/schema') 'The tracked v2 JSON Schema must itself be valid strict JSON.'

    # The mainline manifest is an explicitly recorded contract-drift fixture and must fail closed.
    $mainlineDriftRoot = Join-Path $testRoot 'v2-mainline-drift'
    [void][IO.Directory]::CreateDirectory($mainlineDriftRoot)
    $mainlineDriftPath = Join-Path $mainlineDriftRoot 'honour-war.spp.json'
    [IO.File]::Copy((Join-Path $script:repoRoot 'tests/fixtures/honour-war.project-v2.mainline-drift.json'),$mainlineDriftPath)
    Assert-Throws { Test-SharnouProjectV2 -ManifestPath $mainlineDriftPath -ProjectRoot $mainlineDriftRoot } 'current mainline contract drift must not be coerced into the approved candidate contract'

    # Version-2 project candidate is validated by the IDE itself, not by Engine rejection.
    $v2Root = Join-Path $testRoot 'v2-valid'
    $v2Manifest = Copy-ProjectFixture -TargetRoot $v2Root
    $v2Result = Test-SharnouProjectV2 -ManifestPath $v2Manifest -ProjectRoot $v2Root
    Assert-True ($v2Result.Disposition -eq 'STATIC_CONTRACT_VALID') 'Version-2 candidate must pass static IDE contract validation.'
    Assert-True ($v2Result.RuntimeExecutionPerformed -eq $false) 'Static validation must not imply runtime execution.'
    Assert-True ($v2Result.ManifestSha256 -match '^[0-9a-f]{64}$') 'Manifest SHA-256 must be recorded.'

    $unknownVersionRoot = Join-Path $testRoot 'v2-unknown-version'
    $unknownVersionManifest = Copy-ProjectFixture -TargetRoot $unknownVersionRoot
    $raw = [IO.File]::ReadAllText($unknownVersionManifest)
    Write-Utf8NoBom $unknownVersionManifest ($raw.Replace('"sharnou-project/2"','"sharnou-project/3"'))
    Assert-Throws { Test-SharnouProjectV2 -ManifestPath $unknownVersionManifest -ProjectRoot $unknownVersionRoot } 'unknown major schema'

    $unknownFieldRoot = Join-Path $testRoot 'v2-unknown-field'
    $unknownFieldManifest = Copy-ProjectFixture -TargetRoot $unknownFieldRoot
    $raw = [IO.File]::ReadAllText($unknownFieldManifest)
    Write-Utf8NoBom $unknownFieldManifest ($raw.Replace('"schema": "sharnou-project/2",','"schema": "sharnou-project/2",
  "unexpected": true,'))
    Assert-Throws { Test-SharnouProjectV2 -ManifestPath $unknownFieldManifest -ProjectRoot $unknownFieldRoot } 'unknown top-level field'

    $traversalRoot = Join-Path $testRoot 'v2-traversal'
    $traversalManifest = Copy-ProjectFixture -TargetRoot $traversalRoot
    $raw = [IO.File]::ReadAllText($traversalManifest)
    Write-Utf8NoBom $traversalManifest ($raw.Replace('Build/Runtime/SharnouEngine.exe','../outside/SharnouEngine.exe'))
    Assert-Throws { Test-SharnouProjectV2 -ManifestPath $traversalManifest -ProjectRoot $traversalRoot } 'traversing Engine candidate'

    # The legacy import is explicit, repeatable and non-destructive.
    $legacyFixture = Join-Path $script:repoRoot 'protocol/honour-war.spp.json'
    $legacyBytes = [IO.File]::ReadAllBytes($legacyFixture)
    $legacyHash = Get-SharnouSha256 -Path $legacyFixture

    $migrationRoot1 = Join-Path $testRoot 'migration-one'
    [void][IO.Directory]::CreateDirectory((Join-Path $migrationRoot1 'protocol'))
    [IO.File]::WriteAllBytes((Join-Path $migrationRoot1 'protocol/honour-war.spp.json'),$legacyBytes)
    $migration1 = Convert-SharnouProjectV1ToV2 -ProjectRoot $migrationRoot1 -SourceRelativePath 'protocol/honour-war.spp.json' -OutputRelativePath 'project/honour-war.v2.json' -ReceiptRelativePath 'project/honour-war.migration-receipt.json'
    Assert-True ($migration1.SourcePreserved) 'Migration must preserve the original v1 source bytes.'
    Assert-True ($migration1.OutputSha256 -match '^[0-9a-f]{64}$') 'Migration output must have a SHA-256.'
    $migratedPath1 = Join-Path $migrationRoot1 'project/honour-war.v2.json'
    $receiptPath1 = Join-Path $migrationRoot1 'project/honour-war.migration-receipt.json'
    $migratedValidation = Test-SharnouProjectV2 -ManifestPath $migratedPath1 -ProjectRoot $migrationRoot1
    $receipt1 = Read-SharnouStrictJson -Path $receiptPath1 -RequireObjectRoot
    Assert-True ($receipt1['source_sha256'] -eq $legacyHash) 'Receipt must bind exact source SHA-256.'
    Assert-True ($receipt1['output_sha256'] -eq $migration1.OutputSha256) 'Receipt must bind exact output SHA-256.'
    Assert-True ($receipt1['target_schema'] -eq 'sharnou-project/2') 'Receipt must identify v2 target schema.'
    Assert-True ($receipt1['warnings'].Length -ge 2) 'Legacy authority and Engine repository correction must be disclosed.'

    $migrationRoot2 = Join-Path $testRoot 'migration-two'
    [void][IO.Directory]::CreateDirectory((Join-Path $migrationRoot2 'protocol'))
    [IO.File]::WriteAllBytes((Join-Path $migrationRoot2 'protocol/honour-war.spp.json'),$legacyBytes)
    $migration2 = Convert-SharnouProjectV1ToV2 -ProjectRoot $migrationRoot2 -SourceRelativePath 'protocol/honour-war.spp.json' -OutputRelativePath 'project/honour-war.v2.json' -ReceiptRelativePath 'project/honour-war.migration-receipt.json'
    $migratedBytes1 = [IO.File]::ReadAllBytes((Join-Path $migrationRoot1 'project/honour-war.v2.json'))
    $migratedBytes2 = [IO.File]::ReadAllBytes((Join-Path $migrationRoot2 'project/honour-war.v2.json'))
    $receiptBytes1 = [IO.File]::ReadAllBytes((Join-Path $migrationRoot1 'project/honour-war.migration-receipt.json'))
    $receiptBytes2 = [IO.File]::ReadAllBytes((Join-Path $migrationRoot2 'project/honour-war.migration-receipt.json'))
    Assert-True ((Get-SharnouSha256 -Path (Join-Path $migrationRoot1 'project/honour-war.v2.json')) -ceq (Get-SharnouSha256 -Path (Join-Path $migrationRoot2 'project/honour-war.v2.json'))) 'Identical v1 source must yield byte-identical v2 output across workspaces.'
    Assert-True ((Get-SharnouSha256 -Path (Join-Path $migrationRoot1 'project/honour-war.migration-receipt.json')) -ceq (Get-SharnouSha256 -Path (Join-Path $migrationRoot2 'project/honour-war.migration-receipt.json'))) 'Identical v1 source must yield byte-identical migration receipts across workspaces.'

    $preserveRoot = Join-Path $testRoot 'migration-preserve'
    [void][IO.Directory]::CreateDirectory((Join-Path $preserveRoot 'protocol'))
    [IO.File]::WriteAllBytes((Join-Path $preserveRoot 'protocol/honour-war.spp.json'),$legacyBytes)
    [void][IO.Directory]::CreateDirectory((Join-Path $preserveRoot 'project'))
    $sentinel = Join-Path $preserveRoot 'project/honour-war.v2.json'
    [IO.File]::WriteAllText($sentinel,'KNOWN-GOOD',[Text.Encoding]::ASCII)
    Assert-Throws {
        Convert-SharnouProjectV1ToV2 -ProjectRoot $preserveRoot -SourceRelativePath 'protocol/honour-war.spp.json' -OutputRelativePath 'project/honour-war.v2.json' -ReceiptRelativePath 'project/honour-war.migration-receipt.json'
    } 'migration refuses to overwrite'
    Assert-True ([IO.File]::ReadAllText($sentinel) -ceq 'KNOWN-GOOD') 'Failed migration must preserve an existing output.'

    $unsafePaths = @('../outside.json','/rooted.json','C:\absolute.json','\\server\share.json','folder/%2e%2e/escape.json')
    foreach ($unsafe in $unsafePaths) {
        Assert-Throws { Resolve-SharnouProjectRelativePath -ProjectRoot $v2Root -RelativePath $unsafe } ("path " + $unsafe)
    }

    # Reparse-point containment is tested with a local junction when the Windows runner supports it.
    $outsideRoot = Join-Path $testRoot 'outside'
    [void][IO.Directory]::CreateDirectory($outsideRoot)
    [IO.File]::WriteAllText((Join-Path $outsideRoot 'secret.bin'),'fixture',[Text.Encoding]::ASCII)
    $junction = Join-Path $v2Root 'Junction'
    try {
        New-Item -ItemType Junction -Path $junction -Target $outsideRoot -ErrorAction Stop | Out-Null
        Assert-Throws { Resolve-SharnouProjectRelativePath -ProjectRoot $v2Root -RelativePath 'Junction/secret.bin' } 'junction escape'
    } catch {
        if ($_.Exception.Message -like 'ASSERTION FAILED:*') { throw }
        Write-Warning ("Junction creation unavailable on this runner; reparse-point runtime test deferred: {0}" -f $_.Exception.Message)
    }

    Write-Host ("PASS: SPP project contract tests - {0} assertions, 0 failures." -f $assertions)
    exit 0
}
finally {
    if (Test-Path -LiteralPath $testRoot -PathType Container) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
