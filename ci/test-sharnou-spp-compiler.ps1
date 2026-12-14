[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$compiler = Join-Path $repoRoot 'src/Compile-Spp.ps1'
. (Join-Path $repoRoot 'src/ProjectContract.ps1')

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('sharnou-spp-compiler-' + [Guid]::NewGuid().ToString('N'))
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$lf = [string][char]10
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
    if (-not $threw) { throw "ASSERTION FAILED: expected SPP rejection: $Message" }
}

function Write-SppBytes {
    param([string]$Path,[byte[]]$Bytes)
    $directory = [IO.Path]::GetDirectoryName($Path)
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($directory)
    }
    [IO.File]::WriteAllBytes($Path,$Bytes)
}

function Write-SppText {
    param([string]$Path,[string]$Text)
    Write-SppBytes -Path $Path -Bytes $script:utf8.GetBytes($Text)
}

function New-SppTestProject {
    param([string]$Root)

    [void][IO.Directory]::CreateDirectory($Root)
    [void][IO.Directory]::CreateDirectory((Join-Path $Root 'project'))
    [void][IO.Directory]::CreateDirectory((Join-Path $Root 'assets/textures'))
    [void][IO.Directory]::CreateDirectory((Join-Path $Root 'assets/ui'))

    # Opaque bytes exercise source-path and SHA-256 receipt logic only.
    # The SPP compiler does not claim to decode or validate these payloads.
    [IO.File]::WriteAllBytes((Join-Path $Root 'assets/textures/albedo map.ktx2'),[byte[]]@([byte]0x10,[byte]0x21,[byte]0x32,[byte]0x43))
    [IO.File]::WriteAllBytes((Join-Path $Root 'assets/ui/test image.avif'),[byte[]]@([byte]0x54,[byte]0x65,[byte]0x76,[byte]0x87))

    $source = @(
        '// sppVersion: 1'
        '// SPP compiler regression fixture'
        'project_bind honour-war'
        'generate_content "class progression" // inline comment'
        'actor_spawn player'
        'set_pos -1 0.25 1e2'
        'bind_mesh player_mesh'
        'texture_asset "assets/textures/albedo map.ktx2"'
        'texture_avif "assets/ui/test image.avif"'
        ''
    ) -join $script:lf
    $sourcePath = Join-Path $Root 'project/main.spp'
    Write-SppText -Path $sourcePath -Text $source
    return $sourcePath
}

function Invoke-SppCompile {
    param(
        [string]$Root,
        [string]$Source = 'project/main.spp',
        [string]$Output = 'Build/Runtime/honour-war.sppc.json',
        [string]$Receipt = 'Build/Runtime/honour-war.sppc.receipt.json'
    )
    & $script:compiler -ProjectRoot $Root -Source $Source -Output $Output -Receipt $Receipt -ProjectId 'honour-war'
}

try {
    [void][IO.Directory]::CreateDirectory($testRoot)

    $rootA = Join-Path $testRoot 'workspace-a'
    [void](New-SppTestProject -Root $rootA)
    Invoke-SppCompile -Root $rootA

    $bytecodeA = Join-Path $rootA 'Build/Runtime/honour-war.sppc.json'
    $receiptA = Join-Path $rootA 'Build/Runtime/honour-war.sppc.receipt.json'
    Assert-True (Test-Path -LiteralPath $bytecodeA -PathType Leaf) 'SPP compiler must publish bytecode.'
    Assert-True (Test-Path -LiteralPath $receiptA -PathType Leaf) 'SPP compiler must publish a separate build receipt.'

    $bytecode = Read-SharnouStrictJson -Path $bytecodeA -RequireObjectRoot
    $receipt = Read-SharnouStrictJson -Path $receiptA -RequireObjectRoot
    Assert-True ($bytecode['schema'] -ceq 'sharnou-bytecode/1') 'Bytecode schema must remain sharnou-bytecode/1.'
    Assert-True ($bytecode['source'] -ceq 'project/main.spp') 'Bytecode source identity must be project-relative.'
    Assert-True ($bytecode['commands'].Length -eq 7) 'All seven valid commands must be emitted.'
    Assert-True ($bytecode['commands'][1]['domain'] -ceq 'class progression') 'Quoted domain with spaces must be preserved.'
    Assert-True ($bytecode['commands'][2]['actor'] -ceq 'player') 'Actor identifier must be preserved.'
    Assert-True ([double]$bytecode['commands'][3]['z'] -eq 100.0) 'Invariant exponent numeric parsing must be correct.'
    Assert-True ($bytecode['commands'][5]['asset'] -ceq 'assets/textures/albedo map.ktx2') 'Quoted KTX2 path must be preserved.'
    Assert-True ($bytecode['commands'][6]['asset'] -ceq 'assets/ui/test image.avif') 'Quoted AVIF path must be preserved.'
    Assert-True ($receipt['schema'] -ceq 'sharnou-spp-build-receipt/1') 'Build receipt schema must be versioned.'
    Assert-True ($receipt['source']['path'] -ceq 'project/main.spp') 'Receipt source path must be relative.'
    Assert-True ($receipt['source']['sha256'] -match '^[0-9a-f]{64}$') 'Receipt must record source SHA-256.'
    Assert-True ($receipt['bytecode']['sha256'] -eq (Get-SharnouSha256 -Path $bytecodeA)) 'Receipt must bind actual bytecode SHA-256.'
    Assert-True ($receipt['asset_references'].Length -eq 2) 'Receipt must list both referenced assets.'
    Assert-True ($receipt['asset_references'][0]['sha256'] -match '^[0-9a-f]{64}$') 'Asset reference must carry a SHA-256.'
    $receiptText = [IO.File]::ReadAllText($receiptA)
    Assert-True ($receiptText.IndexOf($rootA,[StringComparison]::Ordinal) -lt 0) 'Receipt must not contain an absolute workspace path.'
    Assert-True (-not $receiptText.Contains('created_at')) 'Receipt must not contain a wall-clock timestamp.'

    # Repeated and cross-workspace builds must be deterministic.
    $firstBytecodeHash = Get-SharnouSha256 -Path $bytecodeA
    $firstReceiptHash = Get-SharnouSha256 -Path $receiptA
    Invoke-SppCompile -Root $rootA
    Assert-True ((Get-SharnouSha256 -Path $bytecodeA) -ceq $firstBytecodeHash) 'Repeated compilation must produce byte-identical bytecode.'
    Assert-True ((Get-SharnouSha256 -Path $receiptA) -ceq $firstReceiptHash) 'Repeated compilation must produce a byte-identical receipt.'

    $rootB = Join-Path $testRoot 'workspace-b'
    [void](New-SppTestProject -Root $rootB)
    Invoke-SppCompile -Root $rootB
    $bytecodeB = Join-Path $rootB 'Build/Runtime/honour-war.sppc.json'
    $receiptB = Join-Path $rootB 'Build/Runtime/honour-war.sppc.receipt.json'
    Assert-True ((Get-SharnouSha256 -Path $bytecodeB) -ceq $firstBytecodeHash) 'Cross-workspace compilation must produce identical bytecode.'
    Assert-True ((Get-SharnouSha256 -Path $receiptB) -ceq $firstReceiptHash) 'Cross-workspace compilation must produce identical build receipt.'

    $invalidCases = @(
        @{ Name='missing-header'; Text=('project_bind honour-war' + $lf) },
        @{ Name='unknown-version'; Text=('// sppVersion: 2' + $lf + 'project_bind honour-war' + $lf) },
        @{ Name='duplicate-bind'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'project_bind honour-war' + $lf) },
        @{ Name='bind-not-first'; Text=('// sppVersion: 1' + $lf + 'generate_content x' + $lf + 'project_bind honour-war' + $lf) },
        @{ Name='missing-bind'; Text=('// sppVersion: 1' + $lf + 'actor_spawn player' + $lf) },
        @{ Name='unknown-operation'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'spawn player' + $lf) },
        @{ Name='bad-arity'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'set_pos 1 2' + $lf) },
        @{ Name='unclosed-quote'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'generate_content "broken' + $lf) },
        @{ Name='bad-escape'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'generate_content "bad\q"' + $lf) },
        @{ Name='duplicate-actor'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'actor_spawn player' + $lf + 'actor_spawn player' + $lf) },
        @{ Name='nan-coordinate'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'set_pos NaN 0 0' + $lf) },
        @{ Name='leading-zero'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'set_pos 01 0 0' + $lf) },
        @{ Name='locale-number'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'set_pos 1,5 0 0' + $lf) },
        @{ Name='overflow-coordinate'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'set_pos 1e999 0 0' + $lf) },
        @{ Name='traversal-asset'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'texture_avif ../outside.avif' + $lf) },
        @{ Name='missing-asset'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'texture_avif assets/ui/missing.avif' + $lf) },
        @{ Name='wrong-asset-extension'; Text=('// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'texture_avif "assets/textures/albedo map.ktx2"' + $lf) },
        @{ Name='duplicate-version-header'; Text=('// sppVersion: 1' + $lf + '// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf) }
    )

    foreach ($case in $invalidCases) {
        $casePath = 'project/invalid.spp'
        Write-SppText -Path (Join-Path $rootA $casePath) -Text $case.Text
        Assert-Throws {
            Invoke-SppCompile -Root $rootA -Source $casePath -Output ('Build/Runtime/' + $case.Name + '.json') -Receipt ('Build/Runtime/' + $case.Name + '.receipt.json')
        } $case.Name
    }

    $knownGoodBytecodeHash = Get-SharnouSha256 -Path $bytecodeA
    $knownGoodReceiptHash = Get-SharnouSha256 -Path $receiptA
    $badMain = '// sppVersion: 1' + $lf + 'project_bind honour-war' + $lf + 'actor_spawn duplicate' + $lf + 'actor_spawn duplicate' + $lf
    Write-SppText -Path (Join-Path $rootA 'project/main.spp') -Text $badMain
    Assert-Throws { Invoke-SppCompile -Root $rootA } 'failed compile must reject before publication'
    Assert-True ((Get-SharnouSha256 -Path $bytecodeA) -ceq $knownGoodBytecodeHash) 'Failed compilation must preserve existing bytecode.'
    Assert-True ((Get-SharnouSha256 -Path $receiptA) -ceq $knownGoodReceiptHash) 'Failed compilation must preserve existing receipt.'

    $bomRoot = Join-Path $testRoot 'bom-project'
    [void](New-SppTestProject -Root $bomRoot)
    $bomSource = Join-Path $bomRoot 'project/main.spp'
    [byte[]]$bomBytes = @([byte]0xEF,[byte]0xBB,[byte]0xBF) + [IO.File]::ReadAllBytes($bomSource)
    [IO.File]::WriteAllBytes($bomSource,$bomBytes)
    Assert-Throws { Invoke-SppCompile -Root $bomRoot } 'UTF-8 BOM rejection'

    $crlfRoot = Join-Path $testRoot 'crlf-project'
    [void](New-SppTestProject -Root $crlfRoot)
    $crlfSource = Join-Path $crlfRoot 'project/main.spp'
    $crlfText = [IO.File]::ReadAllText($crlfSource).Replace($script:lf,([string][char]13 + $script:lf))
    [IO.File]::WriteAllText($crlfSource,$crlfText,[Text.Encoding]::ASCII)
    Assert-Throws { Invoke-SppCompile -Root $crlfRoot } 'CRLF rejection'

    Write-Host ("PASS: SPP compiler tests - {0} assertions, 0 failures." -f $assertions)
    exit 0
}
finally {
    if (Test-Path -LiteralPath $testRoot -PathType Container) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
