param([string]$EvidenceDirectory = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8) {
    throw 'Extended IDE-SPP tests require x64 Windows PowerShell 5.1.'
}
. (Join-Path $PSScriptRoot '..\src\ProjectProtocol.ps1')

$pass = 0
$fail = 0
$cases = [System.Collections.Generic.List[object]]::new()
function Pass([string]$Name) {
    $script:pass++
    $script:cases.Add([ordered]@{ name=$Name; result='PASS'; detail='' })
    Write-Host ("PASS: {0}" -f $Name)
}
function Fail([string]$Name,[string]$Detail) {
    $script:fail++
    $script:cases.Add([ordered]@{ name=$Name; result='FAIL'; detail=$Detail })
    Write-Host ("FAIL: {0} :: {1}" -f $Name,$Detail)
}
function Check([string]$Name,[scriptblock]$Action) {
    try { & $Action; Pass $Name } catch { Fail $Name $_.Exception.Message }
}
function CheckReject([string]$Name,[string]$Expected,[scriptblock]$Action) {
    try {
        & $Action
        Fail $Name 'Input was unexpectedly accepted.'
    } catch {
        if ($_.Exception.Message -like ('*' + $Expected + '*')) { Pass $Name }
        else { Fail $Name ('Expected "{0}", received "{1}".' -f $Expected,$_.Exception.Message) }
    }
}
function Write-Utf8([string]$Path,[string]$Text) {
    [IO.File]::WriteAllText($Path,$Text,[Text.UTF8Encoding]::new($false))
}

$fixture = Join-Path $PSScriptRoot 'fixtures\honour-war-main.spp'
$root = Join-Path $env:TEMP ('spp-extended-' + [Guid]::NewGuid().ToString('N'))
$sourceDir = Join-Path $root 'Tools\SharnouIDE\project'
$assetDir = Join-Path $root 'assets\ui'
New-Item -ItemType Directory -Path $sourceDir -Force | Out-Null
New-Item -ItemType Directory -Path $assetDir -Force | Out-Null
$source = Join-Path $sourceDir 'full-game.spp'
Copy-Item -LiteralPath $fixture -Destination $source
$asset = Join-Path $assetDir 'player.avif'
$originalAssetBytes = [Text.Encoding]::ASCII.GetBytes('FIXTURE_ONLY_HASH_INPUT_NOT_AN_AVIF_IMAGE')
[IO.File]::WriteAllBytes($asset,$originalAssetBytes)

try {
    Check 'exact Honour War main SPP fixture compiles all 22 declared operations' {
        $summary = ConvertTo-SharnouBytecodeFile -Source $source -ProjectRoot $root -ProjectId 'honour-war' -Output (Join-Path $root 'Build\honour-war.bytecode.json') -VerifyAssets
        $bytecode = Read-SharnouJsonFile -Path (Join-Path $root 'Build\honour-war.bytecode.json')
        if ($summary.command_count -ne 22 -or $bytecode.commands.Count -ne 22) { throw 'Expected 22 bytecode operations.' }
        if ($bytecode.schema -cne 'sharnou-bytecode/1' -or $bytecode.project_id -cne 'honour-war') { throw 'Bytecode schema/project binding mismatch.' }
        if ($bytecode.source.path -cne 'Tools/SharnouIDE/project/full-game.spp') { throw 'Canonical relative source path was not preserved.' }
        if ($bytecode.source.sha256 -notmatch '^[a-f0-9]{64}$') { throw 'Bytecode source SHA-256 is invalid.' }
    }

    Check 'asset content hash is bound into bytecode and changes on input mutation' {
        $first = ConvertFrom-SharnouSpp -Source $source -ProjectRoot $root -ProjectId 'honour-war' -VerifyAssets
        $firstAsset = @($first.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
        try {
            [IO.File]::WriteAllBytes($asset,[Text.Encoding]::ASCII.GetBytes('CHANGED_FIXTURE_BYTES_NOT_AN_AVIF_IMAGE'))
            $second = ConvertFrom-SharnouSpp -Source $source -ProjectRoot $root -ProjectId 'honour-war' -VerifyAssets
            $secondAsset = @($second.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
            if ($firstAsset.asset_sha256 -ceq $secondAsset.asset_sha256) { throw 'Asset SHA-256 did not change after file mutation.' }
            if ($secondAsset.asset_sha256 -notmatch '^[a-f0-9]{64}$' -or $secondAsset.asset_bytes -lt 0) { throw 'Asset hash/length record is invalid.' }
        } finally {
            [IO.File]::WriteAllBytes($asset,$originalAssetBytes)
        }
    }

    Check 'declared SPP asset SHA-256 is verified and emitted in bytecode' {
        $expected = 'cec67411e9935eff5c9fd54fdb7e7639629b3968cc00c365f552a7122d3b89b2'
        $declaredSource = Join-Path $root 'declared-asset.spp'
        Write-Utf8 $declaredSource ("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "texture_avif assets/ui/player.avif sha256:" + $expected + [char]10)
        $doc = ConvertFrom-SharnouSpp -Source $declaredSource -ProjectRoot $root -ProjectId 'honour-war'
        $record = @($doc.commands | Where-Object { $_.op -eq 'texture_avif' })[0]
        if ($record.expected_asset_sha256 -cne $expected -or $record.asset_sha256 -cne $expected) { throw 'Expected and observed asset hashes were not bound.' }
        if ($record.asset_bytes -ne $originalAssetBytes.Length) { throw 'Asset byte length was not recorded.' }
    }

    CheckReject 'declared SPP asset SHA-256 mismatch is rejected' 'Referenced asset SHA-256 mismatch' {
        $declaredSource = Join-Path $root 'mismatched-asset.spp'
        $wrong = '0000000000000000000000000000000000000000000000000000000000000000'
        Write-Utf8 $declaredSource ("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "texture_avif assets/ui/player.avif sha256:" + $wrong + [char]10)
        ConvertFrom-SharnouSpp -Source $declaredSource -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'declared SPP asset hash requires the referenced asset to exist' 'Referenced asset is missing' {
        $declaredSource = Join-Path $root 'missing-declared-asset.spp'
        $expected = 'cec67411e9935eff5c9fd54fdb7e7639629b3968cc00c365f552a7122d3b89b2'
        Write-Utf8 $declaredSource ("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "texture_avif assets/ui/missing.avif sha256:" + $expected + [char]10)
        ConvertFrom-SharnouSpp -Source $declaredSource -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'malformed SPP asset SHA-256 declaration is rejected' 'malformed texture_avif expected SHA-256 declaration' {
        $declaredSource = Join-Path $root 'malformed-declared-asset.spp'
        Write-Utf8 $declaredSource ("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "texture_avif assets/ui/player.avif sha256:1234" + [char]10)
        ConvertFrom-SharnouSpp -Source $declaredSource -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'SPP source without a grammar version is rejected' 'first SPP operation must declare spp_version 1' {
        $bad = Join-Path $root 'missing-version.spp'
        Write-Utf8 $bad ("project_bind honour-war" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'unsupported SPP grammar version is rejected' 'exactly one initial' {
        $bad = Join-Path $root 'unsupported-version.spp'
        Write-Utf8 $bad ("spp_version 2" + [char]10 + "project_bind honour-war" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'SPP source cannot declare its grammar version twice' 'exactly one initial' {
        $bad = Join-Path $root 'duplicate-version.spp'
        Write-Utf8 $bad ("spp_version 1" + [char]10 + "spp_version 1" + [char]10 + "project_bind honour-war" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'duplicate project_bind rejected' 'project_bind may appear only once' {
        $bad = Join-Path $root 'duplicate-bind.spp'
        Write-Utf8 $bad ("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "project_bind honour-war" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'SPP requires project_bind as first operation after the version header' 'project_bind must be the first operation after spp_version' {
        $bad = Join-Path $root 'late-bind.spp'
        Write-Utf8 $bad ("spp_version 1" + [char]10 + "generate_content characters" + [char]10 + "project_bind honour-war" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'non-finite SPP coordinates rejected' 'invalid or out-of-range coordinate' {
        $bad = Join-Path $root 'nan.spp'
        Write-Utf8 $bad ("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "set_pos NaN 0 0" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $root -ProjectId 'honour-war'
    }

    CheckReject 'out-of-range SPP coordinates rejected' 'invalid or out-of-range coordinate' {
        $bad = Join-Path $root 'range.spp'
        Write-Utf8 $bad ("spp_version 1" + [char]10 + "project_bind honour-war" + [char]10 + "set_pos 1000001 0 0" + [char]10)
        ConvertFrom-SharnouSpp -Source $bad -ProjectRoot $root -ProjectId 'honour-war'
    }
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

$report = [ordered]@{
    schema='sharnou-ide-spp-extended-regression/1'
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
        foreach ($relative in @('src/ProjectProtocol.ps1','tests/Test-ProjectProtocol-Extended.ps1','tests/fixtures/honour-war-main.spp')) {
            $path = Join-Path $PSScriptRoot ('..\' + $relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
            $item = Get-Item -LiteralPath $path
            [ordered]@{ path=$relative; bytes=[long]$item.Length; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    )
    cases=$cases.ToArray()
    passed=$pass
    failed=$fail
    result=if ($fail -eq 0) { 'PASS' } else { 'FAIL' }
}
if (-not [string]::IsNullOrWhiteSpace($EvidenceDirectory)) {
    New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $EvidenceDirectory 'ProjectProtocolExtendedRegression.json'),(ConvertTo-Json -InputObject $report -Depth 10),[Text.UTF8Encoding]::new($false))
}
Write-Host ("TOTAL EXTENDED: {0} PASS / {1} FAIL" -f $pass,$fail)
if ($fail -gt 0) { throw ('Extended IDE-SPP regression failed: {0} failed cases.' -f $fail) }
