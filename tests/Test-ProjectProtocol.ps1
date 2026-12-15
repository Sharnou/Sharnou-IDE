param([string]$EvidenceDirectory = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'IDE-SPP-01 regression requires Windows.' }
if ($PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1) { throw 'IDE-SPP-01 regression requires Windows PowerShell 5.1.' }
if ([IntPtr]::Size -ne 8) { throw 'IDE-SPP-01 regression requires a 64-bit process.' }
. (Join-Path $PSScriptRoot '..\src\ProjectProtocol.ps1')

$script:Pass = 0
$script:Fail = 0
$script:Results = [System.Collections.Generic.List[object]]::new()

function Record-Pass([string]$Name) {
    $script:Pass++
    $script:Results.Add([ordered]@{ name=$Name; result='PASS'; detail='' })
    Write-Host ("PASS: {0}" -f $Name)
}
function Record-Fail([string]$Name,[string]$Detail) {
    $script:Fail++
    $script:Results.Add([ordered]@{ name=$Name; result='FAIL'; detail=$Detail })
    Write-Host ("FAIL: {0} :: {1}" -f $Name,$Detail)
}
function Run-Positive([string]$Name,[scriptblock]$Action) {
    try { & $Action | Out-Null; Record-Pass $Name } catch { Record-Fail $Name $_.Exception.Message }
}
function Run-Negative([string]$Name,[scriptblock]$Action) {
    $thrown = $false
    try { & $Action | Out-Null } catch { $thrown = $true }
    if ($thrown) { Record-Pass $Name } else { Record-Fail $Name 'Input was unexpectedly accepted.' }
}
function Run-NegativeExpected([string]$Name,[string]$ExpectedMessage,[scriptblock]$Action) {
    try {
        & $Action | Out-Null
        Record-Fail $Name 'Input was unexpectedly accepted.'
    } catch {
        if ($_.Exception.Message -like ('*' + $ExpectedMessage + '*')) {
            Record-Pass $Name
        } else {
            Record-Fail $Name ('Expected rejection reason "{0}", received "{1}".' -f $ExpectedMessage,$_.Exception.Message)
        }
    }
}
function Write-Utf8NoBom([string]$Path,[string]$Text) {
    [IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))
}
function New-ProjectCopy([string]$SourcePath,[string]$DestinationPath,[string]$OldValue,[string]$NewValue) {
    $text = [IO.File]::ReadAllText($SourcePath,[Text.Encoding]::UTF8)
    $text = $text.Replace($OldValue,$NewValue)
    Write-Utf8NoBom $DestinationPath $text
}
function New-TestRoot([string]$Base,[string]$SppText) {
    $root = Join-Path $Base ([Guid]::NewGuid().ToString('N'))
    $sourceDir = Join-Path $root 'Tools\SharnouIDE\project'
    $assetDir = Join-Path $root 'assets\ui'
    New-Item -ItemType Directory -Path $sourceDir -Force | Out-Null
    New-Item -ItemType Directory -Path $assetDir -Force | Out-Null
    Write-Utf8NoBom (Join-Path $sourceDir 'main.spp') $SppText
    # Opaque bytes exercise only path/length/hash handling; this is NOT an AVIF image.
    [IO.File]::WriteAllBytes((Join-Path $assetDir 'player.avif'),[Text.Encoding]::ASCII.GetBytes('FIXTURE_ONLY_HASH_INPUT_NOT_AN_AVIF_IMAGE'))
    return $root
}

$fixtureRoot = Join-Path $PSScriptRoot 'fixtures'
$mainPath = Join-Path $fixtureRoot 'honour-war-main-project-v2.json'
$pr17Path = Join-Path $fixtureRoot 'honour-war-pr17-project-v2.json'
$v1Path = Join-Path $fixtureRoot 'project-v1-schema-label-profile.json'
$mainSppPath = Join-Path $fixtureRoot 'honour-war-main.spp'
$schemaProjectPath = Join-Path $PSScriptRoot '..\contracts\sharnou-project-2.schema.json'
$schemaBytecodePath = Join-Path $PSScriptRoot '..\contracts\sharnou-bytecode-1.schema.json'

Run-Positive 'strict parser accepts project v2 schema JSON' { $null = Read-SharnouJsonFile $schemaProjectPath }
Run-Positive 'strict parser accepts bytecode schema JSON' { $null = Read-SharnouJsonFile $schemaBytecodePath }
Run-Positive 'current Honour War main project manifest validates' {
    $doc = Read-SharnouJsonFile $mainPath
    $null = Test-SharnouProjectDocument $doc
}
Run-Positive 'Honour War PR17 project-schema candidate validates' {
    $doc = Read-SharnouJsonFile $pr17Path
    $null = Test-SharnouProjectDocument $doc
}
Run-Negative 'unknown project major version rejected' {
    $bad = Join-Path $env:TEMP 'spp-unknown-version.json'
    New-ProjectCopy $mainPath $bad 'sharnou-project/2' 'sharnou-project/9'
    try { $doc=Read-SharnouJsonFile $bad; $null=Test-SharnouProjectDocument $doc } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'unknown top-level property rejected' {
    $bad = Join-Path $env:TEMP 'spp-unknown-property.json'
    $text = [IO.File]::ReadAllText($mainPath).TrimEnd()
    $text = $text.Substring(0,$text.Length-1) + ',"not_in_schema":true}'
    Write-Utf8NoBom $bad $text
    try { $doc=Read-SharnouJsonFile $bad; $null=Test-SharnouProjectDocument $doc } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'duplicate JSON object keys rejected' {
    $bad = Join-Path $env:TEMP 'spp-duplicate-key.json'
    Write-Utf8NoBom $bad '{"schema":"one","schema":"two"}'
    try { $null=Read-SharnouJsonFile $bad } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'JSON trailing comma rejected' {
    $bad = Join-Path $env:TEMP 'spp-trailing-comma.json'
    Write-Utf8NoBom $bad '{"a":1,}'
    try { $null=Read-SharnouJsonFile $bad } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'JSON trailing document data rejected' {
    $bad = Join-Path $env:TEMP 'spp-trailing-data.json'
    Write-Utf8NoBom $bad '{"a":1} {"b":2}'
    try { $null=Read-SharnouJsonFile $bad } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'UTF-8 BOM rejected' {
    $bad = Join-Path $env:TEMP 'spp-bom.json'
    [IO.File]::WriteAllBytes($bad,[byte[]](0xEF,0xBB,0xBF,0x7B,0x7D))
    try { $null=Read-SharnouJsonFile $bad } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'invalid UTF-8 rejected' {
    $bad = Join-Path $env:TEMP 'spp-invalid-utf8.json'
    [IO.File]::WriteAllBytes($bad,[byte[]](0xC3,0x28))
    try { $null=Read-SharnouJsonFile $bad } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'JSON number leading zero rejected' {
    $bad = Join-Path $env:TEMP 'spp-bad-number.json'
    Write-Utf8NoBom $bad '{"n":01}'
    try { $null=Read-SharnouJsonFile $bad } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'JSON nesting limit enforced' {
    $bad = Join-Path $env:TEMP 'spp-deep.json'
    Write-Utf8NoBom $bad (('[' * 70) + '0' + (']' * 70))
    try { $null=Read-SharnouJsonFile $bad } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'runtime candidate path traversal rejected' {
    $text = [IO.File]::ReadAllText($mainPath).Replace('Build/Runtime/SharnouEngine.exe','../outside.exe')
    $bad = Join-Path $env:TEMP 'spp-path-traversal.json'
    Write-Utf8NoBom $bad $text
    try { $doc=Read-SharnouJsonFile $bad; $null=Test-SharnouProjectDocument $doc } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'external download policy cannot be enabled' {
    $text = [IO.File]::ReadAllText($mainPath).Replace('"network_downloads": false','"network_downloads": true')
    $bad = Join-Path $env:TEMP 'spp-download-enabled.json'
    Write-Utf8NoBom $bad $text
    try { $doc=Read-SharnouJsonFile $bad; $null=Test-SharnouProjectDocument $doc } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}

# This fixture proves only the deliberately narrow schema-label-only legacy profile.
Run-Positive 'v1 schema-label profile migrates without overwriting source' {
    $temp = Join-Path $env:TEMP ('spp-migrate-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    try {
        $input = Join-Path $temp 'legacy.json'
        $output = Join-Path $temp 'migrated.json'
        Copy-Item -LiteralPath $v1Path -Destination $input
        $before = (Get-FileHash -LiteralPath $input -Algorithm SHA256).Hash
        $receipt = ConvertFrom-SharnouProjectV1ToV2 -InputPath $input -OutputPath $output
        $after = (Get-FileHash -LiteralPath $input -Algorithm SHA256).Hash
        if ($before -cne $after) { throw 'Migration modified the v1 source.' }
        if ($receipt.mapped_fields.Count -ne 1 -or $receipt.mapped_fields[0] -cne 'schema') { throw 'Migration receipt field map mismatch.' }
        $migrated = Read-SharnouJsonFile $output
        if ($migrated.schema -cne 'sharnou-project/2') { throw 'Migration output schema mismatch.' }
        $null = Test-SharnouProjectDocument $migrated
    } finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'migration refuses in-place overwrite' {
    ConvertFrom-SharnouProjectV1ToV2 -InputPath $v1Path -OutputPath $v1Path
}
Run-Negative 'migration refuses unknown v1 structure instead of coercing' {
    $temp = Join-Path $env:TEMP ('spp-v1-unknown-' + [Guid]::NewGuid().ToString('N'))
    Write-Utf8NoBom $temp '{"schema":"sharnou-project/1","legacyFields":{"unknown":true}}'
    try { $out = $temp + '.v2.json'; ConvertFrom-SharnouProjectV1ToV2 -InputPath $temp -OutputPath $out }
    finally { Remove-Item $temp -Force -ErrorAction SilentlyContinue; Remove-Item ($temp + '.v2.json') -Force -ErrorAction SilentlyContinue }
}

Run-Positive 'CLI validate is read-only and writes no build/migration outputs' {
    $temp = Join-Path $env:TEMP ('spp-readonly-' + [Guid]::NewGuid().ToString('N'))
    $meta = Join-Path $temp 'Tools\SharnouIDE'
    New-Item -ItemType Directory -Path $meta -Force | Out-Null
    $projectFile = Join-Path $meta 'honour-war.spp.json'
    $integrationFile = Join-Path $meta 'sharnou-ide-engine.integration.json'
    Copy-Item -LiteralPath $mainPath -Destination $projectFile
    Write-Utf8NoBom $integrationFile '{"schema":"sharnou-ide-engine-integration/3","project_id":"honour-war","ide":{"id":"Sharnou-IDE"},"engine":{"id":"SharnouEngine"}}'
    $projectHash = (Get-FileHash -LiteralPath $projectFile -Algorithm SHA256).Hash
    $integrationHash = (Get-FileHash -LiteralPath $integrationFile -Algorithm SHA256).Hash
    $stdout = Join-Path $env:TEMP ('spp-readonly-' + [Guid]::NewGuid().ToString('N') + '.out')
    $stderr = $stdout + '.err'
    $scriptPath = Join-Path $PSScriptRoot '..\src\SharnouIDE.ps1'
    $powershell = Join-Path $PSHOME 'powershell.exe'
    try {
        $proc = Start-Process -FilePath $powershell -ArgumentList @('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',$scriptPath,'-ProjectRoot',$temp,'-Command','validate') -Wait -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        if ($proc.ExitCode -ne 0) { throw ('validate returned {0}: {1}' -f $proc.ExitCode,[IO.File]::ReadAllText($stderr)) }
        if ((Get-FileHash -LiteralPath $projectFile -Algorithm SHA256).Hash -cne $projectHash) { throw 'validate modified project manifest bytes.' }
        if ((Get-FileHash -LiteralPath $integrationFile -Algorithm SHA256).Hash -cne $integrationHash) { throw 'validate modified integration contract bytes.' }
        if (Test-Path -LiteralPath (Join-Path $temp 'Build')) { throw 'validate created Build outputs.' }
        if (Test-Path -LiteralPath (Join-Path $temp '.sharnou')) { throw 'validate created migration output.' }
    } finally {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stdout -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stderr -Force -ErrorAction SilentlyContinue
    }
}

Run-Negative 'missing required project property rejected' {
    $bad = Join-Path $env:TEMP 'spp-missing-required.json'
    $text = [IO.File]::ReadAllText($mainPath).Replace('"project_name": "Honour War",' + [char]10 + '    ','')
    # Remove the property line without rewriting unrelated JSON semantics.
    $text = $text -replace '(?m)^\s*"project_name":\s*"Honour War",\s*\r?\n',''
    Write-Utf8NoBom $bad $text
    try { $doc=Read-SharnouJsonFile $bad; $null=Test-SharnouProjectDocument $doc } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Negative 'wrong project field type rejected' {
    $bad = Join-Path $env:TEMP 'spp-wrong-type.json'
    $text = [IO.File]::ReadAllText($mainPath).Replace('"id": "honour-war"','"id": 17')
    Write-Utf8NoBom $bad $text
    try { $doc=Read-SharnouJsonFile $bad; $null=Test-SharnouProjectDocument $doc } finally { Remove-Item $bad -Force -ErrorAction SilentlyContinue }
}
Run-Positive 'rooted and UNC runtime paths rejected' {
    foreach ($unsafe in @('C:/outside.exe','//server/share/outside.exe')) {
        $rejected = $false
        try { Assert-SharnouRelativePath -Path $unsafe -Context 'fixture path' } catch { $rejected = $true }
        if (-not $rejected) { throw ('Unsafe rooted/UNC path accepted: {0}' -f $unsafe) }
    }
}
Run-Positive 'reserved Windows device paths rejected' {
    foreach ($unsafe in @('assets/CON.avif','assets/NUL','assets/LPT1.dat')) {
        $rejected = $false
        try { Assert-SharnouRelativePath -Path $unsafe -Context 'fixture path' } catch { $rejected = $true }
        if (-not $rejected) { throw ('Reserved Windows path accepted: {0}' -f $unsafe) }
    }
}
Run-Positive 'alternate data stream paths rejected' {
    $rejected = $false
    try { Assert-SharnouRelativePath -Path 'assets/player.avif:stream' -Context 'fixture path' } catch { $rejected = $true }
    if (-not $rejected) { throw 'Alternate data stream path was accepted.' }
}

$spp = @'
 // exact fixture source; comments are permitted outside strings
project_bind honour-war
generate_content "characters"
generate_content "combat VFX metadata"
actor_spawn player
set_pos 0 1 0
bind_mesh character_mesh
texture_avif assets/ui/player.avif
'@
Run-Positive 'actual Honour War main SPP program compiles to bytecode v1' {
    $realRoot = New-TestRoot -Base $env:TEMP -SppText ([IO.File]::ReadAllText($mainSppPath,[Text.Encoding]::UTF8))
    try {
        $realSource = Join-Path $realRoot 'Tools\SharnouIDE\project\full-game.spp'
        Move-Item -LiteralPath (Join-Path $realRoot 'Tools\SharnouIDE\project\main.spp') -Destination $realSource
        $out = Join-Path $realRoot 'Build\honour-war.real.bytecode.json'
        $summary = ConvertTo-SharnouBytecodeFile -Source $realSource -ProjectRoot $realRoot -ProjectId honour-war -Output $out -VerifyAssets
        $bytecode = Read-SharnouJsonFile -Path $out
        if ($bytecode.schema -cne 'sharnou-bytecode/1' -or $bytecode.project_id -cne 'honour-war') { throw 'Honour War bytecode schema or project identity mismatch.' }
        if ($summary.command_count -ne 22 -or $bytecode.commands.Count -ne 22) { throw 'Honour War main SPP command count is not 22.' }
        if ($bytecode.source.sha256 -notmatch '^[a-f0-9]{64}        if ($bytecode.source.path -cne 'Tools/SharnouIDE/project/full-game.spp') { throw 'Bytecode did not bind the canonical Honour War SPP source path.' }
    } finally {
        Remove-Item -LiteralPath $realRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
$rootA = New-TestRoot -Base $env:TEMP -SppText $spp
$rootB = New-TestRoot -Base $env:TEMP -SppText $spp
try {
    $sourceA = Join-Path $rootA 'Tools\SharnouIDE\project\main.spp'
    $sourceB = Join-Path $rootB 'Tools\SharnouIDE\project\main.spp'
    Run-Positive 'SPP tokenizer and grammar accept quoted spaces and comments' {
        $doc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -VerifyAssets
        if ($doc.schema -cne 'sharnou-bytecode/1' -or $doc.commands.Count -ne 7) { throw 'Unexpected SPP bytecode command count/schema.' }
        if ($doc.source.path -match '^[A-Za-z]:|^/') { throw 'Bytecode contains absolute source path.' }
    }
    Run-Positive 'bytecode binds asset content SHA-256 and invalidates on byte changes' {
        $sourceDoc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
        $firstAsset = @($sourceDoc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
        $assetFile = Join-Path $rootA 'assets\ui\player.avif'
        try {
            [IO.File]::WriteAllBytes($assetFile,[Text.Encoding]::ASCII.GetBytes('CHANGED_FIXTURE_BYTES_NOT_AN_AVIF_IMAGE'))
            $secondDoc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
            $secondAsset = @($secondDoc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
            if ($firstAsset.asset_sha256 -ceq $secondAsset.asset_sha256) { throw 'Asset content change did not change its bytecode SHA-256.' }
            $secondAsset = @($secondDoc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
            if ($secondAsset.asset_sha256 -notmatch '^[a-f0-9]{64}        } finally {
            [IO.File]::WriteAllBytes($assetFile,[Text.Encoding]::ASCII.GetBytes('FIXTURE_ONLY_HASH_INPUT_NOT_AN_AVIF_IMAGE'))
        }
    }
    Run-Positive 'duplicate project binding is rejected' {
        $bad = Join-Path $rootA 'duplicate-bind.spp'
        Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "project_bind honour-war" + [char]10)
        $rejected = $false
        try { ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war | Out-Null } catch { $rejected = $true }
        if (-not $rejected) { throw 'Duplicate project_bind was accepted.' }
    }
    Run-Positive 'SPP source emits content-hash-bound bytecode' {
        $a = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output (Join-Path $rootA 'Build\honour-war.bytecode.json') -VerifyAssets
        if ($a.source_sha256 -notmatch '^[a-f0-9]{64}$' -or $a.output_sha256 -notmatch '^[a-f0-9]{64}$') { throw 'Missing source/output SHA-256.' }
    }
    Run-Positive 'unchanged relative inputs produce byte-identical cross-workspace bytecode' {
        $outA = Join-Path $rootA 'Build\same.json'
        $outB = Join-Path $rootB 'Build\same.json'
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output $outA -VerifyAssets
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceB -ProjectRoot $rootB -ProjectId 'honour-war' -Output $outB -VerifyAssets
        $hashA = (Get-FileHash -LiteralPath $outA -Algorithm SHA256).Hash
        $hashB = (Get-FileHash -LiteralPath $outB -Algorithm SHA256).Hash
        if ($hashA -cne $hashB) { throw 'Cross-workspace bytecode hashes differ.' }
        $bytes = [IO.File]::ReadAllText($outA)
        if ($bytes.Contains($rootA) -or $bytes.Contains($rootB)) { throw 'Bytecode leaked an absolute workspace path.' }
    }
    Run-Negative 'unknown SPP operation rejected' {
        $bad = Join-Path $rootA 'bad.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "unknown_op x" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP wrong arity rejected' {
        $bad = Join-Path $rootA 'bad-arity.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1 2" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP locale-dependent decimal comma rejected' {
        $bad = Join-Path $rootA 'bad-number.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1,5 2 3" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP project binding mismatch rejected' {
        $bad = Join-Path $rootA 'bad-project.spp'; Write-Utf8NoBom $bad ("project_bind another-game" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP asset traversal rejected' {
        $bad = Join-Path $rootA 'bad-path.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif ../../outside.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP missing referenced asset rejected when verification is enabled' {
        $bad = Join-Path $rootA 'missing-asset.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif assets/ui/missing.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
    }
    $outsideSourceRoot = Join-Path $env:TEMP ('spp-source-target-' + [Guid]::NewGuid().ToString('N'))
    $sourceJunction = Join-Path $rootA 'linked-source'
    New-Item -ItemType Directory -Path $outsideSourceRoot -Force | Out-Null
    $externalSource = Join-Path $outsideSourceRoot 'outside.spp'
    Write-Utf8NoBom $externalSource ("project_bind honour-war" + [char]10)
    New-Item -ItemType Junction -Path $sourceJunction -Target $outsideSourceRoot -ErrorAction Stop | Out-Null
    try {
        Run-NegativeExpected 'SPP source under a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source (Join-Path $sourceJunction 'outside.spp') -ProjectRoot $rootA -ProjectId honour-war
        }
    } finally {
        if ([IO.Directory]::Exists($sourceJunction)) { [IO.Directory]::Delete($sourceJunction,$false) }
        Remove-Item -LiteralPath $outsideSourceRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $outsideAssetRoot = Join-Path $env:TEMP ('spp-asset-target-' + [Guid]::NewGuid().ToString('N'))
    $assetJunction = Join-Path $rootA 'assets\linked-ui'
    New-Item -ItemType Directory -Path $outsideAssetRoot -Force | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $outsideAssetRoot 'player.avif'),[Text.Encoding]::ASCII.GetBytes('FIXTURE_BYTES_NOT_AVIF'))
    New-Item -ItemType Junction -Path $assetJunction -Target $outsideAssetRoot -ErrorAction Stop | Out-Null
    try {
        $junctionSpp = Join-Path $rootA 'junction-asset.spp'
        Write-Utf8NoBom $junctionSpp ("project_bind honour-war" + [char]10 + "texture_avif assets/linked-ui/player.avif" + [char]10)
        Run-NegativeExpected 'SPP asset below a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source $junctionSpp -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
        }
    } finally {
        if ([IO.Directory]::Exists($assetJunction)) { [IO.Directory]::Delete($assetJunction,$false) }
        Remove-Item -LiteralPath $outsideAssetRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    Run-Negative 'SPP source outside project root rejected' {
        $outside = Join-Path $env:TEMP ('outside-' + [Guid]::NewGuid().ToString('N') + '.spp')
        Write-Utf8NoBom $outside ("project_bind honour-war" + [char]10)
        try { ConvertFrom-SharnouSpp -Source $outside -ProjectRoot $rootA -ProjectId honour-war }
        finally { Remove-Item $outside -Force -ErrorAction SilentlyContinue }
    }
    Run-Positive 'failed SPP compile preserves prior output' {
        $output = Join-Path $rootA 'Build\known-good.json'
        New-Item -ItemType Directory -Path (Split-Path $output) -Force | Out-Null
        Write-Utf8NoBom $output 'KNOWN-GOOD-OUTPUT'
        $bad = Join-Path $rootA 'bad-preserve.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "not_supported x" + [char]10)
        try {
            ConvertTo-SharnouBytecodeFile -Source $bad -ProjectRoot $rootA -ProjectId honour-war -Output $output
            throw 'Unexpected compilation success.'
        } catch {
            if ($_.Exception.Message -eq 'Unexpected compilation success.') { throw }
        }
        if ([IO.File]::ReadAllText($output) -cne 'KNOWN-GOOD-OUTPUT') { throw 'Prior output was modified after failed compilation.' }
    }
} finally {
    Remove-Item -LiteralPath $rootA -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $rootB -Recurse -Force -ErrorAction SilentlyContinue
}

$resultText = if ($script:Fail -eq 0) { 'PASS' } else { 'FAIL' }
$report = [ordered]@{
    schema='sharnou-ide-spp-regression/1'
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
        foreach ($relative in @('src/ProjectProtocol.ps1','contracts/sharnou-project-2.schema.json','contracts/sharnou-bytecode-1.schema.json','tests/Test-ProjectProtocol.ps1','src/Compile-Spp.ps1','src/SharnouIDE.ps1','tests/fixtures/honour-war-main-project-v2.json','tests/fixtures/honour-war-pr17-project-v2.json','tests/fixtures/project-v1-schema-label-profile.json','tests/fixtures/honour-war-main.spp')) {
            $path = Join-Path $PSScriptRoot ('..\' + $relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
            $item = Get-Item -LiteralPath $path
            [ordered]@{ path=$relative; bytes=[long]$item.Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    )
    cases=$script:Results.ToArray()
    passed=$script:Pass
    failed=$script:Fail
    result=$resultText
}
if (-not [string]::IsNullOrWhiteSpace($EvidenceDirectory)) {
    New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
    $json = ConvertTo-Json -InputObject $report -Depth 12
    [IO.File]::WriteAllText((Join-Path $EvidenceDirectory 'ProjectProtocolRegression.json'),$json,[Text.UTF8Encoding]::new($false))
}
Write-Host ("TOTAL: {0} PASS / {1} FAIL" -f $script:Pass,$script:Fail)
if ($script:Fail -gt 0) { throw ('IDE-SPP-01 regression failed: {0} failed cases.' -f $script:Fail) }
) { throw 'Honour War bytecode source SHA-256 missing or invalid.' }
        if ($bytecode.source.path -cne 'Tools/SharnouIDE/project/full-game.spp') { throw 'Bytecode did not bind the canonical Honour War SPP source path.' }
    } finally {
        Remove-Item -LiteralPath $realRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
$rootA = New-TestRoot -Base $env:TEMP -SppText $spp
$rootB = New-TestRoot -Base $env:TEMP -SppText $spp
try {
    $sourceA = Join-Path $rootA 'Tools\SharnouIDE\project\main.spp'
    $sourceB = Join-Path $rootB 'Tools\SharnouIDE\project\main.spp'
    Run-Positive 'SPP tokenizer and grammar accept quoted spaces and comments' {
        $doc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -VerifyAssets
        if ($doc.schema -cne 'sharnou-bytecode/1' -or $doc.commands.Count -ne 7) { throw 'Unexpected SPP bytecode command count/schema.' }
        if ($doc.source.path -match '^[A-Za-z]:|^/') { throw 'Bytecode contains absolute source path.' }
    }
    Run-Positive 'bytecode binds asset content SHA-256 and invalidates on byte changes' {
        $sourceDoc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
        $firstAsset = @($sourceDoc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
        $assetFile = Join-Path $rootA 'assets\ui\player.avif'
        try {
            [IO.File]::WriteAllBytes($assetFile,[Text.Encoding]::ASCII.GetBytes('CHANGED_FIXTURE_BYTES_NOT_AN_AVIF_IMAGE'))
            $secondDoc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
            $secondAsset = @($secondDoc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
            if ($firstAsset.asset_sha256 -ceq $secondAsset.asset_sha256) { throw 'Asset content change did not change its bytecode SHA-256.' }
            [void](Test-SharnouBytecodeDocument -Document $secondDoc)
        } finally {
            [IO.File]::WriteAllBytes($assetFile,[Text.Encoding]::ASCII.GetBytes('FIXTURE_ONLY_HASH_INPUT_NOT_AN_AVIF_IMAGE'))
        }
    }
    Run-Positive 'duplicate project binding is rejected' {
        $bad = Join-Path $rootA 'duplicate-bind.spp'
        Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "project_bind honour-war" + [char]10)
        $rejected = $false
        try { ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war | Out-Null } catch { $rejected = $true }
        if (-not $rejected) { throw 'Duplicate project_bind was accepted.' }
    }
    Run-Positive 'SPP source emits content-hash-bound bytecode' {
        $a = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output (Join-Path $rootA 'Build\honour-war.bytecode.json') -VerifyAssets
        if ($a.source_sha256 -notmatch '^[a-f0-9]{64}$' -or $a.output_sha256 -notmatch '^[a-f0-9]{64}$') { throw 'Missing source/output SHA-256.' }
    }
    Run-Positive 'unchanged relative inputs produce byte-identical cross-workspace bytecode' {
        $outA = Join-Path $rootA 'Build\same.json'
        $outB = Join-Path $rootB 'Build\same.json'
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output $outA -VerifyAssets
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceB -ProjectRoot $rootB -ProjectId 'honour-war' -Output $outB -VerifyAssets
        $hashA = (Get-FileHash -LiteralPath $outA -Algorithm SHA256).Hash
        $hashB = (Get-FileHash -LiteralPath $outB -Algorithm SHA256).Hash
        if ($hashA -cne $hashB) { throw 'Cross-workspace bytecode hashes differ.' }
        $bytes = [IO.File]::ReadAllText($outA)
        if ($bytes.Contains($rootA) -or $bytes.Contains($rootB)) { throw 'Bytecode leaked an absolute workspace path.' }
    }
    Run-Negative 'unknown SPP operation rejected' {
        $bad = Join-Path $rootA 'bad.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "unknown_op x" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP wrong arity rejected' {
        $bad = Join-Path $rootA 'bad-arity.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1 2" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP locale-dependent decimal comma rejected' {
        $bad = Join-Path $rootA 'bad-number.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1,5 2 3" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP project binding mismatch rejected' {
        $bad = Join-Path $rootA 'bad-project.spp'; Write-Utf8NoBom $bad ("project_bind another-game" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP asset traversal rejected' {
        $bad = Join-Path $rootA 'bad-path.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif ../../outside.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP missing referenced asset rejected when verification is enabled' {
        $bad = Join-Path $rootA 'missing-asset.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif assets/ui/missing.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
    }
    $outsideSourceRoot = Join-Path $env:TEMP ('spp-source-target-' + [Guid]::NewGuid().ToString('N'))
    $sourceJunction = Join-Path $rootA 'linked-source'
    New-Item -ItemType Directory -Path $outsideSourceRoot -Force | Out-Null
    $externalSource = Join-Path $outsideSourceRoot 'outside.spp'
    Write-Utf8NoBom $externalSource ("project_bind honour-war" + [char]10)
    New-Item -ItemType Junction -Path $sourceJunction -Target $outsideSourceRoot -ErrorAction Stop | Out-Null
    try {
        Run-NegativeExpected 'SPP source under a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source (Join-Path $sourceJunction 'outside.spp') -ProjectRoot $rootA -ProjectId honour-war
        }
    } finally {
        if ([IO.Directory]::Exists($sourceJunction)) { [IO.Directory]::Delete($sourceJunction,$false) }
        Remove-Item -LiteralPath $outsideSourceRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $outsideAssetRoot = Join-Path $env:TEMP ('spp-asset-target-' + [Guid]::NewGuid().ToString('N'))
    $assetJunction = Join-Path $rootA 'assets\linked-ui'
    New-Item -ItemType Directory -Path $outsideAssetRoot -Force | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $outsideAssetRoot 'player.avif'),[Text.Encoding]::ASCII.GetBytes('FIXTURE_BYTES_NOT_AVIF'))
    New-Item -ItemType Junction -Path $assetJunction -Target $outsideAssetRoot -ErrorAction Stop | Out-Null
    try {
        $junctionSpp = Join-Path $rootA 'junction-asset.spp'
        Write-Utf8NoBom $junctionSpp ("project_bind honour-war" + [char]10 + "texture_avif assets/linked-ui/player.avif" + [char]10)
        Run-NegativeExpected 'SPP asset below a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source $junctionSpp -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
        }
    } finally {
        if ([IO.Directory]::Exists($assetJunction)) { [IO.Directory]::Delete($assetJunction,$false) }
        Remove-Item -LiteralPath $outsideAssetRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    Run-Negative 'SPP source outside project root rejected' {
        $outside = Join-Path $env:TEMP ('outside-' + [Guid]::NewGuid().ToString('N') + '.spp')
        Write-Utf8NoBom $outside ("project_bind honour-war" + [char]10)
        try { ConvertFrom-SharnouSpp -Source $outside -ProjectRoot $rootA -ProjectId honour-war }
        finally { Remove-Item $outside -Force -ErrorAction SilentlyContinue }
    }
    Run-Positive 'failed SPP compile preserves prior output' {
        $output = Join-Path $rootA 'Build\known-good.json'
        New-Item -ItemType Directory -Path (Split-Path $output) -Force | Out-Null
        Write-Utf8NoBom $output 'KNOWN-GOOD-OUTPUT'
        $bad = Join-Path $rootA 'bad-preserve.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "not_supported x" + [char]10)
        try {
            ConvertTo-SharnouBytecodeFile -Source $bad -ProjectRoot $rootA -ProjectId honour-war -Output $output
            throw 'Unexpected compilation success.'
        } catch {
            if ($_.Exception.Message -eq 'Unexpected compilation success.') { throw }
        }
        if ([IO.File]::ReadAllText($output) -cne 'KNOWN-GOOD-OUTPUT') { throw 'Prior output was modified after failed compilation.' }
    }
} finally {
    Remove-Item -LiteralPath $rootA -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $rootB -Recurse -Force -ErrorAction SilentlyContinue
}

$resultText = if ($script:Fail -eq 0) { 'PASS' } else { 'FAIL' }
$report = [ordered]@{
    schema='sharnou-ide-spp-regression/1'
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
        foreach ($relative in @('src/ProjectProtocol.ps1','contracts/sharnou-project-2.schema.json','contracts/sharnou-bytecode-1.schema.json','tests/Test-ProjectProtocol.ps1','src/Compile-Spp.ps1','src/SharnouIDE.ps1','tests/fixtures/honour-war-main-project-v2.json','tests/fixtures/honour-war-pr17-project-v2.json','tests/fixtures/project-v1-schema-label-profile.json','tests/fixtures/honour-war-main.spp')) {
            $path = Join-Path $PSScriptRoot ('..\' + $relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
            $item = Get-Item -LiteralPath $path
            [ordered]@{ path=$relative; bytes=[long]$item.Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    )
    cases=$script:Results.ToArray()
    passed=$script:Pass
    failed=$script:Fail
    result=$resultText
}
if (-not [string]::IsNullOrWhiteSpace($EvidenceDirectory)) {
    New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
    $json = ConvertTo-Json -InputObject $report -Depth 12
    [IO.File]::WriteAllText((Join-Path $EvidenceDirectory 'ProjectProtocolRegression.json'),$json,[Text.UTF8Encoding]::new($false))
}
Write-Host ("TOTAL: {0} PASS / {1} FAIL" -f $script:Pass,$script:Fail)
if ($script:Fail -gt 0) { throw ('IDE-SPP-01 regression failed: {0} failed cases.' -f $script:Fail) }
 -or $secondAsset.asset_bytes -lt 0) { throw 'Bytecode did not emit valid asset identity fields.' }
        } finally {
            [IO.File]::WriteAllBytes($assetFile,[Text.Encoding]::ASCII.GetBytes('FIXTURE_ONLY_HASH_INPUT_NOT_AN_AVIF_IMAGE'))
        }
    }
    Run-Positive 'duplicate project binding is rejected' {
        $bad = Join-Path $rootA 'duplicate-bind.spp'
        Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "project_bind honour-war" + [char]10)
        $rejected = $false
        try { ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war | Out-Null } catch { $rejected = $true }
        if (-not $rejected) { throw 'Duplicate project_bind was accepted.' }
    }
    Run-Positive 'SPP source emits content-hash-bound bytecode' {
        $a = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output (Join-Path $rootA 'Build\honour-war.bytecode.json') -VerifyAssets
        if ($a.source_sha256 -notmatch '^[a-f0-9]{64}$' -or $a.output_sha256 -notmatch '^[a-f0-9]{64}$') { throw 'Missing source/output SHA-256.' }
    }
    Run-Positive 'unchanged relative inputs produce byte-identical cross-workspace bytecode' {
        $outA = Join-Path $rootA 'Build\same.json'
        $outB = Join-Path $rootB 'Build\same.json'
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output $outA -VerifyAssets
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceB -ProjectRoot $rootB -ProjectId 'honour-war' -Output $outB -VerifyAssets
        $hashA = (Get-FileHash -LiteralPath $outA -Algorithm SHA256).Hash
        $hashB = (Get-FileHash -LiteralPath $outB -Algorithm SHA256).Hash
        if ($hashA -cne $hashB) { throw 'Cross-workspace bytecode hashes differ.' }
        $bytes = [IO.File]::ReadAllText($outA)
        if ($bytes.Contains($rootA) -or $bytes.Contains($rootB)) { throw 'Bytecode leaked an absolute workspace path.' }
    }
    Run-Negative 'unknown SPP operation rejected' {
        $bad = Join-Path $rootA 'bad.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "unknown_op x" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP wrong arity rejected' {
        $bad = Join-Path $rootA 'bad-arity.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1 2" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP locale-dependent decimal comma rejected' {
        $bad = Join-Path $rootA 'bad-number.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1,5 2 3" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP project binding mismatch rejected' {
        $bad = Join-Path $rootA 'bad-project.spp'; Write-Utf8NoBom $bad ("project_bind another-game" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP asset traversal rejected' {
        $bad = Join-Path $rootA 'bad-path.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif ../../outside.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP missing referenced asset rejected when verification is enabled' {
        $bad = Join-Path $rootA 'missing-asset.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif assets/ui/missing.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
    }
    $outsideSourceRoot = Join-Path $env:TEMP ('spp-source-target-' + [Guid]::NewGuid().ToString('N'))
    $sourceJunction = Join-Path $rootA 'linked-source'
    New-Item -ItemType Directory -Path $outsideSourceRoot -Force | Out-Null
    $externalSource = Join-Path $outsideSourceRoot 'outside.spp'
    Write-Utf8NoBom $externalSource ("project_bind honour-war" + [char]10)
    New-Item -ItemType Junction -Path $sourceJunction -Target $outsideSourceRoot -ErrorAction Stop | Out-Null
    try {
        Run-NegativeExpected 'SPP source under a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source (Join-Path $sourceJunction 'outside.spp') -ProjectRoot $rootA -ProjectId honour-war
        }
    } finally {
        if ([IO.Directory]::Exists($sourceJunction)) { [IO.Directory]::Delete($sourceJunction,$false) }
        Remove-Item -LiteralPath $outsideSourceRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $outsideAssetRoot = Join-Path $env:TEMP ('spp-asset-target-' + [Guid]::NewGuid().ToString('N'))
    $assetJunction = Join-Path $rootA 'assets\linked-ui'
    New-Item -ItemType Directory -Path $outsideAssetRoot -Force | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $outsideAssetRoot 'player.avif'),[Text.Encoding]::ASCII.GetBytes('FIXTURE_BYTES_NOT_AVIF'))
    New-Item -ItemType Junction -Path $assetJunction -Target $outsideAssetRoot -ErrorAction Stop | Out-Null
    try {
        $junctionSpp = Join-Path $rootA 'junction-asset.spp'
        Write-Utf8NoBom $junctionSpp ("project_bind honour-war" + [char]10 + "texture_avif assets/linked-ui/player.avif" + [char]10)
        Run-NegativeExpected 'SPP asset below a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source $junctionSpp -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
        }
    } finally {
        if ([IO.Directory]::Exists($assetJunction)) { [IO.Directory]::Delete($assetJunction,$false) }
        Remove-Item -LiteralPath $outsideAssetRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    Run-Negative 'SPP source outside project root rejected' {
        $outside = Join-Path $env:TEMP ('outside-' + [Guid]::NewGuid().ToString('N') + '.spp')
        Write-Utf8NoBom $outside ("project_bind honour-war" + [char]10)
        try { ConvertFrom-SharnouSpp -Source $outside -ProjectRoot $rootA -ProjectId honour-war }
        finally { Remove-Item $outside -Force -ErrorAction SilentlyContinue }
    }
    Run-Positive 'failed SPP compile preserves prior output' {
        $output = Join-Path $rootA 'Build\known-good.json'
        New-Item -ItemType Directory -Path (Split-Path $output) -Force | Out-Null
        Write-Utf8NoBom $output 'KNOWN-GOOD-OUTPUT'
        $bad = Join-Path $rootA 'bad-preserve.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "not_supported x" + [char]10)
        try {
            ConvertTo-SharnouBytecodeFile -Source $bad -ProjectRoot $rootA -ProjectId honour-war -Output $output
            throw 'Unexpected compilation success.'
        } catch {
            if ($_.Exception.Message -eq 'Unexpected compilation success.') { throw }
        }
        if ([IO.File]::ReadAllText($output) -cne 'KNOWN-GOOD-OUTPUT') { throw 'Prior output was modified after failed compilation.' }
    }
} finally {
    Remove-Item -LiteralPath $rootA -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $rootB -Recurse -Force -ErrorAction SilentlyContinue
}

$resultText = if ($script:Fail -eq 0) { 'PASS' } else { 'FAIL' }
$report = [ordered]@{
    schema='sharnou-ide-spp-regression/1'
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
        foreach ($relative in @('src/ProjectProtocol.ps1','contracts/sharnou-project-2.schema.json','contracts/sharnou-bytecode-1.schema.json','tests/Test-ProjectProtocol.ps1','src/Compile-Spp.ps1','src/SharnouIDE.ps1','tests/fixtures/honour-war-main-project-v2.json','tests/fixtures/honour-war-pr17-project-v2.json','tests/fixtures/project-v1-schema-label-profile.json','tests/fixtures/honour-war-main.spp')) {
            $path = Join-Path $PSScriptRoot ('..\' + $relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
            $item = Get-Item -LiteralPath $path
            [ordered]@{ path=$relative; bytes=[long]$item.Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    )
    cases=$script:Results.ToArray()
    passed=$script:Pass
    failed=$script:Fail
    result=$resultText
}
if (-not [string]::IsNullOrWhiteSpace($EvidenceDirectory)) {
    New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
    $json = ConvertTo-Json -InputObject $report -Depth 12
    [IO.File]::WriteAllText((Join-Path $EvidenceDirectory 'ProjectProtocolRegression.json'),$json,[Text.UTF8Encoding]::new($false))
}
Write-Host ("TOTAL: {0} PASS / {1} FAIL" -f $script:Pass,$script:Fail)
if ($script:Fail -gt 0) { throw ('IDE-SPP-01 regression failed: {0} failed cases.' -f $script:Fail) }
) { throw 'Honour War bytecode source SHA-256 missing or invalid.' }
        if ($bytecode.source.path -cne 'Tools/SharnouIDE/project/full-game.spp') { throw 'Bytecode did not bind the canonical Honour War SPP source path.' }
    } finally {
        Remove-Item -LiteralPath $realRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
$rootA = New-TestRoot -Base $env:TEMP -SppText $spp
$rootB = New-TestRoot -Base $env:TEMP -SppText $spp
try {
    $sourceA = Join-Path $rootA 'Tools\SharnouIDE\project\main.spp'
    $sourceB = Join-Path $rootB 'Tools\SharnouIDE\project\main.spp'
    Run-Positive 'SPP tokenizer and grammar accept quoted spaces and comments' {
        $doc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -VerifyAssets
        if ($doc.schema -cne 'sharnou-bytecode/1' -or $doc.commands.Count -ne 7) { throw 'Unexpected SPP bytecode command count/schema.' }
        if ($doc.source.path -match '^[A-Za-z]:|^/') { throw 'Bytecode contains absolute source path.' }
    }
    Run-Positive 'bytecode binds asset content SHA-256 and invalidates on byte changes' {
        $sourceDoc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
        $firstAsset = @($sourceDoc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
        $assetFile = Join-Path $rootA 'assets\ui\player.avif'
        try {
            [IO.File]::WriteAllBytes($assetFile,[Text.Encoding]::ASCII.GetBytes('CHANGED_FIXTURE_BYTES_NOT_AN_AVIF_IMAGE'))
            $secondDoc = ConvertFrom-SharnouSpp -Source $sourceA -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
            $secondAsset = @($secondDoc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
            if ($firstAsset.asset_sha256 -ceq $secondAsset.asset_sha256) { throw 'Asset content change did not change its bytecode SHA-256.' }
            [void](Test-SharnouBytecodeDocument -Document $secondDoc)
        } finally {
            [IO.File]::WriteAllBytes($assetFile,[Text.Encoding]::ASCII.GetBytes('FIXTURE_ONLY_HASH_INPUT_NOT_AN_AVIF_IMAGE'))
        }
    }
    Run-Positive 'duplicate project binding is rejected' {
        $bad = Join-Path $rootA 'duplicate-bind.spp'
        Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "project_bind honour-war" + [char]10)
        $rejected = $false
        try { ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war | Out-Null } catch { $rejected = $true }
        if (-not $rejected) { throw 'Duplicate project_bind was accepted.' }
    }
    Run-Positive 'SPP source emits content-hash-bound bytecode' {
        $a = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output (Join-Path $rootA 'Build\honour-war.bytecode.json') -VerifyAssets
        if ($a.source_sha256 -notmatch '^[a-f0-9]{64}$' -or $a.output_sha256 -notmatch '^[a-f0-9]{64}$') { throw 'Missing source/output SHA-256.' }
    }
    Run-Positive 'unchanged relative inputs produce byte-identical cross-workspace bytecode' {
        $outA = Join-Path $rootA 'Build\same.json'
        $outB = Join-Path $rootB 'Build\same.json'
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceA -ProjectRoot $rootA -ProjectId 'honour-war' -Output $outA -VerifyAssets
        $null = ConvertTo-SharnouBytecodeFile -Source $sourceB -ProjectRoot $rootB -ProjectId 'honour-war' -Output $outB -VerifyAssets
        $hashA = (Get-FileHash -LiteralPath $outA -Algorithm SHA256).Hash
        $hashB = (Get-FileHash -LiteralPath $outB -Algorithm SHA256).Hash
        if ($hashA -cne $hashB) { throw 'Cross-workspace bytecode hashes differ.' }
        $bytes = [IO.File]::ReadAllText($outA)
        if ($bytes.Contains($rootA) -or $bytes.Contains($rootB)) { throw 'Bytecode leaked an absolute workspace path.' }
    }
    Run-Negative 'unknown SPP operation rejected' {
        $bad = Join-Path $rootA 'bad.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "unknown_op x" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP wrong arity rejected' {
        $bad = Join-Path $rootA 'bad-arity.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1 2" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP locale-dependent decimal comma rejected' {
        $bad = Join-Path $rootA 'bad-number.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "set_pos 1,5 2 3" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP project binding mismatch rejected' {
        $bad = Join-Path $rootA 'bad-project.spp'; Write-Utf8NoBom $bad ("project_bind another-game" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP asset traversal rejected' {
        $bad = Join-Path $rootA 'bad-path.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif ../../outside.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war
    }
    Run-Negative 'SPP missing referenced asset rejected when verification is enabled' {
        $bad = Join-Path $rootA 'missing-asset.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "texture_avif assets/ui/missing.avif" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
    }
    $outsideSourceRoot = Join-Path $env:TEMP ('spp-source-target-' + [Guid]::NewGuid().ToString('N'))
    $sourceJunction = Join-Path $rootA 'linked-source'
    New-Item -ItemType Directory -Path $outsideSourceRoot -Force | Out-Null
    $externalSource = Join-Path $outsideSourceRoot 'outside.spp'
    Write-Utf8NoBom $externalSource ("project_bind honour-war" + [char]10)
    New-Item -ItemType Junction -Path $sourceJunction -Target $outsideSourceRoot -ErrorAction Stop | Out-Null
    try {
        Run-NegativeExpected 'SPP source under a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source (Join-Path $sourceJunction 'outside.spp') -ProjectRoot $rootA -ProjectId honour-war
        }
    } finally {
        if ([IO.Directory]::Exists($sourceJunction)) { [IO.Directory]::Delete($sourceJunction,$false) }
        Remove-Item -LiteralPath $outsideSourceRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $outsideAssetRoot = Join-Path $env:TEMP ('spp-asset-target-' + [Guid]::NewGuid().ToString('N'))
    $assetJunction = Join-Path $rootA 'assets\linked-ui'
    New-Item -ItemType Directory -Path $outsideAssetRoot -Force | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $outsideAssetRoot 'player.avif'),[Text.Encoding]::ASCII.GetBytes('FIXTURE_BYTES_NOT_AVIF'))
    New-Item -ItemType Junction -Path $assetJunction -Target $outsideAssetRoot -ErrorAction Stop | Out-Null
    try {
        $junctionSpp = Join-Path $rootA 'junction-asset.spp'
        Write-Utf8NoBom $junctionSpp ("project_bind honour-war" + [char]10 + "texture_avif assets/linked-ui/player.avif" + [char]10)
        Run-NegativeExpected 'SPP asset below a reparse-point directory rejected' 'Reparse point in project path' {
            ConvertFrom-SharnouSpp -Source $junctionSpp -ProjectRoot $rootA -ProjectId honour-war -VerifyAssets
        }
    } finally {
        if ([IO.Directory]::Exists($assetJunction)) { [IO.Directory]::Delete($assetJunction,$false) }
        Remove-Item -LiteralPath $outsideAssetRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    Run-Negative 'SPP source outside project root rejected' {
        $outside = Join-Path $env:TEMP ('outside-' + [Guid]::NewGuid().ToString('N') + '.spp')
        Write-Utf8NoBom $outside ("project_bind honour-war" + [char]10)
        try { ConvertFrom-SharnouSpp -Source $outside -ProjectRoot $rootA -ProjectId honour-war }
        finally { Remove-Item $outside -Force -ErrorAction SilentlyContinue }
    }
    Run-Positive 'failed SPP compile preserves prior output' {
        $output = Join-Path $rootA 'Build\known-good.json'
        New-Item -ItemType Directory -Path (Split-Path $output) -Force | Out-Null
        Write-Utf8NoBom $output 'KNOWN-GOOD-OUTPUT'
        $bad = Join-Path $rootA 'bad-preserve.spp'; Write-Utf8NoBom $bad ("project_bind honour-war" + [char]10 + "not_supported x" + [char]10)
        try {
            ConvertTo-SharnouBytecodeFile -Source $bad -ProjectRoot $rootA -ProjectId honour-war -Output $output
            throw 'Unexpected compilation success.'
        } catch {
            if ($_.Exception.Message -eq 'Unexpected compilation success.') { throw }
        }
        if ([IO.File]::ReadAllText($output) -cne 'KNOWN-GOOD-OUTPUT') { throw 'Prior output was modified after failed compilation.' }
    }
} finally {
    Remove-Item -LiteralPath $rootA -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $rootB -Recurse -Force -ErrorAction SilentlyContinue
}

$resultText = if ($script:Fail -eq 0) { 'PASS' } else { 'FAIL' }
$report = [ordered]@{
    schema='sharnou-ide-spp-regression/1'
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
        foreach ($relative in @('src/ProjectProtocol.ps1','contracts/sharnou-project-2.schema.json','contracts/sharnou-bytecode-1.schema.json','tests/Test-ProjectProtocol.ps1','src/Compile-Spp.ps1','src/SharnouIDE.ps1','tests/fixtures/honour-war-main-project-v2.json','tests/fixtures/honour-war-pr17-project-v2.json','tests/fixtures/project-v1-schema-label-profile.json','tests/fixtures/honour-war-main.spp')) {
            $path = Join-Path $PSScriptRoot ('..\' + $relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
            $item = Get-Item -LiteralPath $path
            [ordered]@{ path=$relative; bytes=[long]$item.Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    )
    cases=$script:Results.ToArray()
    passed=$script:Pass
    failed=$script:Fail
    result=$resultText
}
if (-not [string]::IsNullOrWhiteSpace($EvidenceDirectory)) {
    New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
    $json = ConvertTo-Json -InputObject $report -Depth 12
    [IO.File]::WriteAllText((Join-Path $EvidenceDirectory 'ProjectProtocolRegression.json'),$json,[Text.UTF8Encoding]::new($false))
}
Write-Host ("TOTAL: {0} PASS / {1} FAIL" -f $script:Pass,$script:Fail)
if ($script:Fail -gt 0) { throw ('IDE-SPP-01 regression failed: {0} failed cases.' -f $script:Fail) }
